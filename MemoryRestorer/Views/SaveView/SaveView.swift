import SnapCore
import SwiftUI

struct SaveView: View {
    /// Nil means the whole album.
    let selected: [Memory]?

    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var job = SaveJob()
    @State private var makesZips = false
    @State private var includesPhotos = false
    @State private var includesUnsure = false
    @State private var skipsDuplicates = true
    @AppStorage("savesText") private var savesText = true
    @State private var isPickingFolder = false
    @State private var asksToDelete = false
    @State private var foundMissing = false

    var body: some View {
        NavigationStack {
            Group {
                if let share = library.movedShare {
                    moving(share)
                } else {
                    switch job.state {
                    case .idle: options
                    case .comparing, .running: running
                    case .finished: finished
                    case .noAccess:
                        NoPhotoAccess(reason: "Allow full access in Settings. It is needed to avoid saving the same photo twice.")
                    case .noSpace: noSpace
                    case .failed: failure
                    }
                }
            }
            .padding(24)
            .navigationTitle("Save")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isWorking {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                }
            }
        }
        .interactiveDismissDisabled(isWorking)
        .onChange(of: scenePhase) { job.isInBackground = scenePhase == .background }
        .onChange(of: job.state) {
            // Anything found or unclear needs a look first, since deleting the ZIPs closes this view.
            asksToDelete = job.state == .finished && job.savedNames.map(canFreeUp) == true && !job.needsLook
        }
        .onChange(of: job.savedNames) { if let names = job.savedNames { library.noteSaved(names) } }
        .alert("Nothing was deleted", isPresented: $foundMissing) {} message: {
            Text("Some memories are no longer in Photos. Save again before you delete the ZIP files.")
        }
    }

    private var isWorking: Bool { job.state == .comparing || job.state == .running || library.movedShare != nil }

    private var waitsForVideos: Bool { library.joinedShare != nil && memories.contains { $0.kind == .video } }

    private var memories: [Memory] {
        if let selected { return selected }
        guard includesUnsure else { return library.album }
        // Pieces in an unclear order are saved one by one instead of as a video that may be wrong.
        return library.album + library.unsure.flatMap {
            $0.issues.contains(.clipOrderUnclear) ? library.pieces(of: $0) : [$0]
        }
    }

    private var contents: SaveJob.Contents {
        if selected != nil { return .selection }
        return includesPhotos ? .everything : .snapchat
    }

    private var options: some View {
        VStack(spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Where do you want to save?").font(.title2.bold())
                    option(zips: false, "photo.on.rectangle.angled", "The Photos app", "Saved on this phone among your other photos")
                    option(zips: true, "doc.zipper", "ZIP files", "A backup for a computer or cloud storage")
                    if makesZips, selected == nil {
                        Text("What should be included?").font(.title2.bold()).padding(.top, 8)
                        Picker("What should be included?", selection: $includesPhotos) {
                            Text("Only Snapchat").tag(false)
                            Text("Everything").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    if selected == nil, !library.unsure.isEmpty {
                        Toggle("Include \(library.unsure.count) unsure", isOn: $includesUnsure).tint(.green).padding(.trailing, 2)
                    }
                    if !makesZips {
                        Toggle("Skip what I already have in Photos", isOn: $skipsDuplicates).tint(.green).padding(.trailing, 2)
                    }
                    if memories.contains(where: \.hasOverlay) {
                        Toggle("Include the text from Snapchat", isOn: $savesText).tint(.green).padding(.trailing, 2)
                        if !savesText {
                            Text("Photos and videos are saved without text and drawings. The text is gone for good if you delete the ZIP files afterwards.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    explanation
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            if waitsForVideos, let share = library.joinedShare {
                ProgressView(value: share) { Text("Joining split videos first").font(.footnote) }.tint(.brand)
            }
            Button(makesZips ? "Choose a folder and start" : "Save to Photos", action: start)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(memories.isEmpty && !includesPhotos || waitsForVideos)
        }
        .fileImporter(isPresented: $isPickingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result { makeZips(in: folder) }
        }
    }

    /// Says exactly what the button does.
    private var explanation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("This is what happens").font(.headline)
            if !makesZips {
                step("plus.rectangle.on.rectangle", "\(memories.count) memories are added to the album Snapchat Memories in Photos.")
            } else if includesPhotos, selected == nil {
                step("doc.zipper", "Everything in Photos is copied, together with the Snapchat memories that are not there yet. Hidden photos are not included.")
                step("clock", "This can take hours. Photos that are only in iCloud are downloaded first.")
            } else {
                step("doc.zipper", "\(memories.count) memories are copied.")
            }
            if makesZips {
                step("folder", "You choose the folder. Each year gets one ZIP with photos and one with videos, split into parts if it is over 4 GB.")
                if job.hasFinishedZips(contents) {
                    step("checkmark.circle", "ZIP files that are already done are skipped.")
                    Button("Start over with every year") { job.forgetFinishedZips(contents) }.font(.subheadline.bold())
                }
            }
            if !(makesZips && includesPhotos) {
                step("internaldrive", "Needs about \(neededBytes.formatted(.byteCount(style: .file))) of free space.")
                if !hasSpace {
                    step("exclamationmark.triangle.fill", "There may not be enough free space on this phone.").foregroundStyle(.orange)
                }
            } else {
                step("internaldrive", "Needs about as much free space as your photos take up.")
            }
            step("lock", "Nothing is deleted.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
    }

    private func step(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text).font(.subheadline) } icon: { Image(systemName: symbol).frame(width: 24) }
    }

    private func start() {
        guard makesZips else {
            guard let export = library.export else { return }
            job.savesText = savesText
            return job.start(memories, from: export, to: .photos(check: skipsDuplicates ? .everything : .ownAlbum))
        }
        #if DEBUG
        // Lets tests skip the folder picker.
        if let folder = UserDefaults.standard.string(forKey: "backupFolder") { return makeZips(in: URL(filePath: folder)) }
        #endif
        isPickingFolder = true
    }

    private func makeZips(in folder: URL) {
        guard let export = library.export else { return }
        job.savesText = savesText
        job.start(memories, from: export, to: .zips(folder: folder, contents: contents))
    }

    private func option(zips: Bool, _ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        let isChosen = makesZips == zips
        return Button { makesZips = zips } label: {
            HStack(spacing: 16) {
                Image(systemName: symbol).font(.title2).frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer()
                if isChosen { Image(systemName: "checkmark").bold() }
            }
            .padding(16)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(isChosen ? Color.brand : .clear, lineWidth: 3)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var running: some View {
        VStack(spacing: 20) {
            Spacer()
            if job.state == .comparing {
                Text("Looking for what you already have").font(.title.bold()).multilineTextAlignment(.center)
                ProgressView(value: job.comparedShare).tint(.brand)
            } else {
                Text("\(job.handled) of \(job.total)").font(.largeTitle.bold()).monospacedDigit()
                ProgressView(value: Double(job.handled), total: Double(max(job.total, 1))).tint(.brand)
                Text(makesZips ? "Copying to ZIP files" : "Adding to Photos").font(.headline)
                if let timeLeft = job.timeLeft {
                    Text("About \(max(timeLeft, .seconds(60)).formatted(.units(allowed: [.hours, .minutes], width: .wide))) left")
                        .foregroundStyle(.secondary)
                }
            }
            Text("Keep the app open. If you leave, it continues when you come back.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(job.isPaused ? "Continue" : "Pause") { job.isPaused.toggle() }
                .buttonStyle(PrimaryButtonStyle())
            Button("Cancel") { job.cancel() }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var finished: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(spacing: 12) {
                    if makesZips || job.saved > 0 {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 72)).foregroundStyle(.black, Color.brand)
                    }
                    if makesZips {
                        Text("\(job.zipCount) ZIP files ready").font(.title.bold())
                        Text("\(job.saved) photos and videos are in the folder you chose.").foregroundStyle(.secondary)
                    } else {
                        Text(job.saved > 0 ? "\(job.saved) memories added to Photos" : "Nothing new was saved")
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                    }
                    if job.skipped > 0 { Text("\(job.skipped) were already saved").foregroundStyle(.secondary) }
                    if !job.existing.isEmpty {
                        NavigationLink { DuplicatesView(job: job, memories: job.existing, title: "Already in Photos") } label: {
                            Label("\(job.existing.count) already in Photos", systemImage: "square.on.square")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    if !job.replaceable.isEmpty {
                        NavigationLink { ReplaceView(job: job) } label: {
                            Label("Get better versions of \(job.replaceable.count)", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Text("They are in Photos already, but something is missing, such as the place or text. Nothing is changed until you choose.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    if !job.unclear.isEmpty {
                        NavigationLink { DuplicatesView(job: job, memories: job.unclear, title: "Could not be compared") } label: {
                            Label("\(job.unclear.count) could not be compared", systemImage: "questionmark.circle")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Text("They were not saved, since Photos may already have them. If they are in iCloud, try again with a better connection.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    if !job.extraCopies.isEmpty {
                        Button("Remove \(job.extraCopies.count) extra copies") { Task { await job.deleteExtraCopies() } }
                            .buttonStyle(SecondaryButtonStyle())
                        Text("These are in Photos twice. The copy in the album Snapchat Memories is kept. iOS asks before anything is removed.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    if job.failed > 0 { Text("\(job.failed) could not be saved").foregroundStyle(.red) }
                }
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            if makesZips {
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            } else {
                if let savedNames = job.savedNames {
                    if canFreeUp(savedNames) {
                        deletion(savedNames: savedNames)
                    } else if library.hasZips {
                        progress(savedNames: savedNames)
                    }
                }
                if library.isFinished { CleanPrompt() }
                Button("Open Photos") { if let url = URL(string: "photos-redirect://") { openURL(url) } }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private func moving(_ share: Double) -> some View {
        VStack(spacing: 20) {
            Text("Moving videos into the app").font(.title.bold()).multilineTextAlignment(.center)
            ProgressView(value: share).tint(.brand)
            Text("Each ZIP is deleted once its videos are safe.").foregroundStyle(.secondary)
        }
    }

    /// Deleting the ZIPs too early would lose what is left in them.
    private func canFreeUp(_ savedNames: Set<String>) -> Bool {
        library.hasZips ? library.unsaved(savedNames: savedNames) == 0 : library.storedSize(savedNames: savedNames) > 0
    }

    private func progress(savedNames: Set<String>) -> some View {
        let count = library.count
        return VStack(spacing: 4) {
            Text("\(count - library.unsaved(savedNames: savedNames)) of \(count) memories are saved").font(.headline)
            Text("The rest stay in the app until you save or remove them.").font(.footnote).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.bottom, 8)
    }

    /// Shown both on the page and in the question, since deleting the ZIPs closes this view.
    private var checkFirst: Text {
        Text("Look through your memories in Photos before you delete anything at Snapchat or cancel your storage there.")
    }

    private func deletion(savedNames: Set<String>) -> some View {
        let size = library.zipSize + library.storedSize(savedNames: savedNames)
        return VStack(spacing: 8) {
            Text(library.hasZips ? "Everything is saved. You can delete the ZIP files." : "The saved videos are still in the app too")
                .font(.headline)
                .multilineTextAlignment(.center)
            checkFirst.font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Free up \(size.formatted(.byteCount(style: .file)))", role: .destructive) {
                asksToDelete = true
            }
            .buttonStyle(SecondaryButtonStyle())
            .foregroundStyle(.red)
        }
        .padding(.bottom, 8)
        .alert(library.hasZips ? "Delete the ZIP files you used?" : "Delete the saved videos from the app?", isPresented: $asksToDelete) {
            Button("Delete", role: .destructive) {
                Task {
                    // Something can have been deleted from Photos since it was saved.
                    let savedNames = await job.namesInPhotos()
                    guard canFreeUp(savedNames) else {
                        foundMissing = true
                        return job.reset()
                    }
                    UIApplication.shared.isIdleTimerDisabled = true
                    defer { UIApplication.shared.isIdleTimerDisabled = false }
                    let isDone = await library.deleteZips(savedNames: savedNames)
                    dismiss()
                    if !isDone { library.openError = .notDeleted }
                }
            }
            Button("Not now", role: .cancel) {}
        } message: {
            checkFirst + Text(verbatim: "\n\n") + Text("What you saved stays in Photos. Everything under Removed is lost. This cannot be undone.")
        }
    }

    private var noSpace: some View {
        VStack(spacing: 16) {
            ContentUnavailableView("The space ran out", systemImage: "internaldrive",
                                   description: Text("The finished ZIP files are fine. Move them away or free up space, then continue with the years that are left."))
            Button("Continue") { job.reset() }.buttonStyle(PrimaryButtonStyle())
        }
    }

    private var failure: some View {
        ContentUnavailableView("Could not save", systemImage: "exclamationmark.triangle.fill",
                               description: Text("Check that there is enough free space and try again."))
    }

    private var neededBytes: Int64 {
        memories.reduce(0) { $0 + $1.size }
    }

    private var hasSpace: Bool {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage, free > 0 else { return true }
        return free > neededBytes + neededBytes / 5
    }
}
