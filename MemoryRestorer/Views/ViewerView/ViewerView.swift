import SnapCore
import SwiftUI

struct ViewerView: View {
    @State private var memories: [Memory]
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    private let start: Memory.ID
    @State private var current: Memory.ID?
    /// What is shown is also what is saved.
    @State private var showsOverlay = UserDefaults.standard.object(forKey: "savesText") as? Bool ?? true
    @State private var pull = 0.0
    @Environment(\.scenePhase) private var scenePhase
    @State private var job = SaveJob()
    @State private var savedIDs: Set<Memory.ID> = []
    @State private var copyIDs: Set<Memory.ID> = []
    /// Waits for an answer to whether it should be saved although Photos has it, or may have it.
    @State private var asksToSaveAnyway = false
    @State private var asksToReplace = false
    @State private var isSaving = false
    @State private var saveFailed = false

    init(memories: [Memory], start: Memory) {
        _memories = State(initialValue: memories)
        self.start = start.id
    }

    var body: some View {
        pages
        .alert("Could not save", isPresented: $saveFailed) {} message: {
            Text("Check that the app has full access to Photos and that there is free space.")
        }
        .alert(job.unclear.isEmpty ? "Already in Photos" : "Could not be compared", isPresented: $asksToSaveAnyway,
               presenting: (job.existing + job.unclear).first) { memory in
            Button("OK", role: .cancel) {}
            if !job.extraCopies.isEmpty { Button("Remove the extra copy") { Task { await job.deleteExtraCopies() } } }
            Button("Save anyway") { Task { await save(memory, check: .nothing) } }
        } message: { _ in
            if !job.unclear.isEmpty {
                Text("It was not saved, since Photos may already have it. If it is in iCloud, try again with a better connection.")
            } else if !job.extraCopies.isEmpty {
                Text("It is there twice, so nothing was saved.")
            } else {
                Text("The same photo or video is already there, so nothing was saved.")
            }
        }
        .alert("Already in Photos", isPresented: $asksToReplace, presenting: job.replaceable.first) { item in
            Button("Keep the one I have", role: .cancel) { job.keepOld() }
            Button("Replace with this one") { Task { await replace(item.memory) } }
        } message: { item in
            Text("The one in Photos lacks: \(item.missing.names)")
        }
    }

    private var pages: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(memories) { memory in
                    Group {
                        if memory.kind == .video {
                            VideoPlayerView(memory: memory, isActive: current == memory.id, showsOverlay: showsOverlay)
                        } else {
                            StillPicture(memory: memory, showsOverlay: showsOverlay)
                        }
                    }
                        .containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current)
        // Given from the start, the position is not always scrolled to, and the buttons are then for another picture than the one shown.
        .onAppear { if current == nil { current = start } }
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
        .offset(y: pull)
        .scaleEffect(1 - min(abs(pull) / 2500, 0.15))
        .gesture(DirectionalPan(axis: .vertical, action: pullToClose))
        .background(.black.opacity(1 - min(abs(pull) / 500, 0.7)), ignoresSafeAreaEdges: .all)
        .safeAreaInset(edge: .top) { header.opacity(1 - min(abs(pull) / 120, 1)) }
        .safeAreaInset(edge: .bottom) { actions.opacity(1 - min(abs(pull) / 120, 1)) }
        .presentationBackground(.clear)
        .sensoryFeedback(.success, trigger: savedIDs.count)
        .sensoryFeedback(.impact, trigger: memories.count)
        // It can have been deleted from Photos in the meantime.
        .onChange(of: scenePhase) {
            guard scenePhase == .active, !isSaving else { return }
            savedIDs = []
            copyIDs = []
        }
        .preferredColorScheme(.dark)
    }

    private var actions: some View {
        HStack {
            Button("Delete", systemImage: "trash", action: removeCurrent)
                .labelStyle(.iconOnly)
                .frame(width: 52, height: 52)
                .background(.ultraThinMaterial, in: .circle)
            Spacer()
            let isSaved = current.map(savedIDs.contains) ?? false
            let hasCopy = !isSaved && current.map(copyIDs.contains) ?? false
            Button { Task { await saveCurrent() } } label: {
                Label(isSaved ? "Saved" : hasCopy ? "Already in Photos" : "Save",
                      systemImage: isSaved || hasCopy ? "checkmark" : "square.and.arrow.down")
                    .font(.headline)
                    .opacity(isSaving ? 0 : 1)
                    .overlay { if isSaving { ProgressView() } }
                    .padding(.horizontal, 20)
                    .frame(height: 52)
                    .background(.ultraThinMaterial, in: .capsule)
            }
            .disabled(isSaved || isSaving)
        }
        .font(.title3)
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
    }

    private func removeCurrent() {
        guard let index = memories.firstIndex(where: { $0.id == current }) else { return }
        let next = index + 1 < memories.count ? memories[index + 1].id : index > 0 ? memories[index - 1].id : nil
        library.remove([memories[index].id])
        guard let next else { return dismiss() }
        withAnimation {
            memories.remove(at: index)
            current = next
        }
    }

    private func saveCurrent() async {
        guard let memory = memories.first(where: { $0.id == current }) else { return }
        await save(memory, check: .everything)
    }

    private func save(_ memory: Memory, check: SaveJob.Check) async {
        guard let export = library.export else { return }
        isSaving = true
        defer { isSaving = false }
        job.savesText = showsOverlay
        await job.run([memory], from: export, to: .photos(check: check))
        if job.saved > 0 {
            savedIDs.insert(memory.id)
        } else if !job.replaceable.isEmpty {
            copyIDs.insert(memory.id)
            asksToReplace = true
        } else if job.existing.isEmpty, job.unclear.isEmpty {
            saveFailed = true
        } else {
            if job.unclear.isEmpty { copyIDs.insert(memory.id) }
            asksToSaveAnyway = true
        }
    }

    private func replace(_ memory: Memory) async {
        guard let export = library.export else { return }
        isSaving = true
        defer { isSaving = false }
        await job.replace(from: export)
        if job.saved > 0 { savedIDs.insert(memory.id) } else { saveFailed = true }
    }

    private func pullToClose(_ pan: UIPanGestureRecognizer) {
        let distance = pan.translation(in: pan.view).y
        let speed = pan.velocity(in: pan.view).y
        switch pan.state {
        case .changed:
            pull = distance
        case .ended where abs(distance) > 120 || abs(speed) > 900:
            dismiss()
        case .ended, .cancelled, .failed:
            withAnimation(.spring(duration: 0.3)) { pull = 0 }
        default:
            break
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: .circle)
            Spacer()
            if let memory = memories.first(where: { $0.id == current }) {
                VStack(spacing: 2) {
                    Text(memory.date, format: .dateTime.day().month(.wide).year()).font(.headline)
                    Text(memory.date, format: .dateTime.hour().minute()).font(.subheadline)
                    if let place = memory.place, let url = place.mapURL {
                        Link(destination: url) { Label("Show on map", systemImage: "mappin") }.font(.subheadline)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 16))
                Spacer()
                Button(showsOverlay ? "Hide text" : "Show text",
                       systemImage: showsOverlay ? "textformat" : "textformat.alt") { showsOverlay.toggle() }
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: .circle)
                    .opacity(!memory.hasOverlay ? 0 : 1)
                    .disabled(!memory.hasOverlay)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
    }
}

private extension Place {
    var mapURL: URL? { URL(string: "https://maps.apple.com/?ll=\(latitude),\(longitude)&q=\(latitude),\(longitude)") }
}
