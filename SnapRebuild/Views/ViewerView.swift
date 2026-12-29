import SnapCore
import SwiftUI

struct ViewerView: View {
    @State private var memories: [Memory]
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var current: Memory.ID?
    @State private var showsOverlay = true
    @State private var pull = 0.0
    @State private var saver: LibrarySaver?
    @State private var savedIDs: Set<Memory.ID> = []
    @State private var isSaving = false
    @State private var saveFailed = false

    init(memories: [Memory], start: Memory) {
        _memories = State(initialValue: memories)
        _current = State(initialValue: start.id)
    }

    var body: some View {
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
        .alert("Could not save", isPresented: $saveFailed) {} message: {
            Text("Check that the app has full access to Photos and that there is free space.")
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
            Button { Task { await saveCurrent() } } label: {
                Label(isSaved ? "Saved" : "Save", systemImage: isSaved ? "checkmark" : "square.and.arrow.down")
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
        guard let export = library.export, let memory = memories.first(where: { $0.id == current }) else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let saver = if let saver { saver } else { try await LibrarySaver() }
            self.saver = saver
            if await !saver.contains(memory.fileName) { try await saver.save(memory, from: export) }
            savedIDs.insert(memory.id)
        } catch {
            saveFailed = true
        }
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

/// A photo, or the first frame of a video.
struct StillPicture: View {
    let memory: Memory
    var showsOverlay = true
    var maxPixels = 2600
    @Environment(Library.self) private var library
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                ProgressView()
            }
        }
        .task(id: showsOverlay) {
            image = try? await library.export?.preview(memory, maxPixels: maxPixels, withOverlay: showsOverlay)
        }
    }
}

private extension Place {
    var mapURL: URL? { URL(string: "https://maps.apple.com/?ll=\(latitude),\(longitude)&q=\(latitude),\(longitude)") }
}
