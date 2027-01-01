import Foundation
import Observation
import SnapCore

struct MonthSection: Identifiable {
    let id: Date
    let memories: [Memory]
}

struct ImportedZip: Identifiable {
    let url: URL
    let isReadable: Bool

    var id: URL { url }
    var name: String { url.lastPathComponent }
    var isInApp: Bool { ZipStore.contains(url) }
    var size: Int64 { Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
}

/// The opened export and everything the views show from it.
@MainActor @Observable
final class Library {
    enum Phase { case start, opening, importing, moving, summary, browsing }

    private(set) var phase = Phase.start
    /// True while ZIPs that are only in iCloud Drive have to be downloaded.
    private(set) var downloadsZips = false
    /// How much of the ZIPs has been read, between 0 and 1.
    private(set) var openedShare = 0.0
    private(set) var export: SnapExport?
    private(set) var album: [Memory] = []
    private(set) var sections: [MonthSection] = []
    private(set) var unsure: [Memory] = []
    private(set) var removed: [Memory] = []
    /// Still in the album, but the user wants to decide later. Oldest first.
    private(set) var maybe: [Memory] = []
    private(set) var timeline: Timeline?
    /// Set while looking for videos that were cut into pieces, between 0 and 1.
    private(set) var joinedShare: Double?
    /// Set while videos are moved into the app, between 0 and 1.
    private(set) var movedShare: Double?
    private(set) var thumbnails: ThumbnailStore?
    var openError: OpenError?
    var newestFirst = true { didSet { arrange() } }

    let suggestions = Suggestions("memoryReviews")
    var removalHistory: RemovalHistory { history.value }
    private var history = Stored("memoryRemovals", default: RemovalHistory())

    private var memories: [Memory] = []
    private var splitVideos = Stored("splitVideos", default: SplitVideos())
    private var joining: Task<Void, Never>?
    private var edits = Stored<[String: Edit]>("edits", default: [:])
    /// True for kept and false for removed. Memories not decided yet are missing.
    private var decisions = Stored<[String: Bool]>("decisions", default: [:])
    private var postponed = Stored<Set<Memory.ID>>("postponed", default: [])
    /// Removed for good, so they stay away even if their ZIP is imported again.
    private var emptied = Stored<Set<Memory.ID>>("emptied", default: [])
    private var savedNames = Stored<Set<String>>("savedNames", default: [])
    private var finished = Stored("finished", default: false)
    private var savedHistory = Stored<Data?>("history", default: nil)
    /// Videos kept in the app because their ZIP is deleted.
    private var storedVideos = Stored<[VideoItem]>("videos", default: [])
    private var zips: [URL] = []
    private var openFiles: [URL] = []

    enum OpenError: Identifiable {
        case missingHistory, noMemories, unreadable, notDeleted, notMoved
        var id: Self { self }
    }

    private(set) var imports: [ImportedZip] = []

    /// Opens what was imported earlier. Runs once, at launch.
    func restore() async {
        guard phase == .start else { return }
        let remembered = ExportBookmarks.load() + ZipStore.all()
        if !remembered.isEmpty || !storedVideos.value.isEmpty { await load(remembered, during: .opening) }
        if export != nil { phase = .browsing }
        openError = nil
    }

    /// Opens more ZIPs together with the ones already imported.
    func add(_ urls: [URL]) async {
        let names = Set(zips.map(\.lastPathComponent))
        await load(zips + urls.filter { !names.contains($0.lastPathComponent) })
    }

    /// Forgets the ZIP but leaves the file alone.
    func removeImport(_ zip: ImportedZip) async {
        guard zip.isReadable else { return imports.removeAll { $0.id == zip.id } }
        if zip.isInApp { _ = await ZipStore.delete(zip.url) }
        await reopen(zips.filter { $0 != zip.url })
    }

    var hasZipsInFiles: Bool { zips.contains { !ZipStore.contains($0) } }

    /// Moves the ZIPs out of Files, one at a time. Those that cannot be moved stay in Files and keep working.
    func moveZipsIntoApp() async {
        phase = .moving
        joining?.cancel()
        await joining?.value
        var moved: [URL] = []
        var hasFailed = false
        for (index, zip) in zips.enumerated() {
            openedShare = Double(index) / Double(zips.count)
            if !ZipStore.contains(zip), let file = try? await ZipStore.move(zip) {
                moved.append(file)
            } else {
                hasFailed = hasFailed || !ZipStore.contains(zip)
                moved.append(zip)
            }
        }
        await reopen(moved)
        if hasFailed { openError = .notMoved }
    }

    private func reopen(_ left: [URL]) async {
        ExportBookmarks.save(left)
        export = nil
        if !left.isEmpty || !storedVideos.value.isEmpty { await load(left, during: .opening) }
        if export == nil { close() } else { phase = .browsing }
    }

    private func load(_ urls: [URL], during loading: Phase = .importing) async {
        let previous = phase
        openFiles += urls.filter { !openFiles.contains($0) && $0.startAccessingSecurityScopedResource() }
        downloadsZips = urls.contains(where: Self.isOnlyInCloud)
        openedShare = 0
        phase = loading
        joining?.cancel()
        do {
            let export = try await Self.read(urls, savedHistory: savedHistory.value,
                                              stored: storedVideos.value.compactMap(VideoStore.memory)) { [weak self] share in
                await self?.setOpenedShare(share)
            }
            ExportBookmarks.save(export.zips)
            savedHistory.value = export.history
            zips = export.zips
            imports = urls.map { ImportedZip(url: $0, isReadable: export.zips.contains($0)) }
            show(export)
            phase = .summary
        } catch {
            openError = switch error {
            case ExportError.missingHistory: .missingHistory
            case ExportError.noMemories: .noMemories
            default: .unreadable
            }
            if zips.isEmpty { closeFiles() }
            phase = previous
        }
    }

    func startBrowsing() {
        phase = .browsing
    }

    private func close() {
        joining?.cancel()
        closeFiles()
        export = nil
        thumbnails = nil
        memories = []
        arrange()
        phase = .start
    }

    func resolve(_ memory: Memory, date: Date, place: Place?) {
        edits.value[memory.id] = Edit(date: date, place: place)
        arrange()
    }

    /// The pieces of a video whose order is unclear.
    func pieces(of memory: Memory) -> [Memory] {
        memory.clips.compactMap { clip in memories.first { $0.id == clip.id } }
    }

    /// Nil keeps the pieces as separate videos.
    func resolveClips(of memory: Memory, order: [Memory.ID]?) {
        splitVideos.value.resolve(memory.clips.map(\.id), order: order)
        arrange()
    }

    /// Memories that have not been swiped yet, oldest first. Nil means both photos and videos.
    func undecided(_ kind: MediaKind?, from start: Date, through end: Date) -> [Memory] {
        (album + unsure)
            .filter { kind == nil || $0.kind == kind }
            // Pieces of the same video should not be swiped one by one.
            .filter { joinedShare == nil || $0.kind == .photo }
            .filter { decision(on: $0) == nil && $0.date >= start && $0.date <= end }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    var reviewable: [Memory] {
        (album + unsure).filter { $0.kind == .photo }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    func picture(of memory: Memory) async -> ReviewPicture? {
        guard let export, let shown = try? await export.preview(memory, maxPixels: 480) else { return nil }
        let bare = memory.hasOverlay ? try? await export.preview(memory, maxPixels: 480, withOverlay: false) : nil
        return ReviewPicture(shown: shown, bare: bare)
    }

    /// Nil forgets the decision. Call `arrange` when done, since it is too slow for every swipe.
    func decide(_ memory: Memory, _ decision: Decision?) {
        // Only when a ZIP has been imported again after it was deleted.
        if decision != .remove, history.value.contains(memory.id) { history.value.forget(memory.id) }
        decisions.value[memory.id] = switch decision {
        case .keep: true
        case .remove: false
        case .maybe, nil: nil
        }
        if decision == .maybe {
            postponed.value.insert(memory.id)
        } else if postponed.value.contains(memory.id) {
            postponed.value.remove(memory.id)
        }
    }

    func decision(on memory: Memory) -> Decision? {
        if let isKept = decisions.value[memory.id] { return isKept ? .keep : .remove }
        return postponed.value.contains(memory.id) ? .maybe : nil
    }

    /// Forgets the removed memories for good. Those inside a ZIP take up space there until the ZIP is deleted.
    func emptyRemoved() {
        history.value = allRemoved
        let ids = Set(removed.flatMap(\.clips).map(\.id))
        emptied.value.formUnion(ids)
        let stored = storedVideos.value.map(\.id).filter(ids.contains)
        storedVideos.value.removeAll { ids.contains($0.id) }
        stored.forEach(VideoStore.delete)
        arrange()
    }

    func remove(_ ids: Set<Memory.ID>) {
        decisions.value.merge(ids.map { ($0, false) }) { _, new in new }
        arrange()
    }

    var zipSize: Int64 {
        imports.filter(\.isReadable).reduce(0) { $0 + $1.size }
    }

    var hasZips: Bool { !zips.isEmpty }

    var lacksZips: Bool { imports.contains { !$0.isReadable } || export?.missingParts.isEmpty == false }

    /// Videos in the app that are in Photos now.
    func storedSize(savedNames: Set<String>) -> Int64 {
        let needed = neededVideos(savedNames: savedNames)
        return storedVideos.value.filter { !needed.contains($0.id) }.compactMap(VideoStore.memory).reduce(0) { $0 + $1.size }
    }

    var count: Int { album.count + unsure.count }

    /// True once every memory has been saved or removed. Stays true when the ZIPs are deleted.
    var isFinished: Bool { finished.value }

    /// The date of the newest memory in the last export, also after its ZIPs are deleted.
    var newestInExport: Date? { savedHistory.value.flatMap(SnapExport.newestDate) }

    func noteSaved(_ names: Set<String>) {
        savedNames.value.formUnion(names)
        arrange()
    }

    func unsaved(savedNames: Set<String>) -> Int {
        (album + unsure).count { !$0.isSaved(in: savedNames) }
    }

    /// The videos that are neither saved nor removed, piece by piece.
    private func neededVideos(savedNames: Set<String>) -> Set<Memory.ID> {
        let videos = (album + unsure).filter { $0.kind == .video && !$0.isSaved(in: savedNames) }
        return Set(videos.flatMap(\.clips).map(\.id))
    }

    /// Permanently deletes the ZIPs, one at a time to need little free space. Videos that are not saved are first
    /// moved into the app. Returns false if something went wrong. The ZIPs that are left are then untouched.
    func deleteZips(savedNames: Set<String>) async -> Bool {
        joining?.cancel()
        await joining?.value
        guard let export else { return false }
        // The removed ones disappear together with their ZIP.
        history.value = allRemoved
        var left = zips
        let needed = neededVideos(savedNames: savedNames)
        let stored = Set(storedVideos.value.map(\.id))
        let moving = export.videos.filter { needed.contains($0.id) && !stored.contains($0.id) }
        var moved = 0
        movedShare = 0
        do {
            try await VideoStore.moveOverlaysIntoApp(moving, from: export)
            for (index, zip) in zips.enumerated() {
                let videos = export.videos(inZip: index).filter { needed.contains($0.id) && !stored.contains($0.id) }
                for video in videos {
                    try await VideoStore.moveIntoApp(video, from: export)
                    moved += 1
                    movedShare = Double(moved) / Double(moving.count)
                }
                storedVideos.value += videos.map(VideoItem.init)
                await export.closeZip(index)
                guard await ZipStore.delete(zip) else { throw CocoaError(.fileWriteUnknown) }
                left.removeFirst()
            }
            let finished = stored.subtracting(needed)
            storedVideos.value.removeAll { finished.contains($0.id) }
            finished.forEach(VideoStore.delete)
        } catch {}
        movedShare = nil
        zips = left
        await reopen(left)
        return left.isEmpty
    }

    /// Lets tests and simulator runs skip the file picker.
    func openLaunchExport() async {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "emptiesAlbum") { try? await LibrarySaver.emptyAlbum() }
        guard let folder = UserDefaults.standard.string(forKey: "export") else { return }
        let files = try? FileManager.default.contentsOfDirectory(at: URL(filePath: folder), includingPropertiesForKeys: nil)
        await add((files ?? []).filter { $0.pathExtension == "zip" })
        #endif
    }

    private func setOpenedShare(_ share: Double) {
        openedShare = share
    }

    private func show(_ export: SnapExport) {
        self.export = export
        thumbnails = ThumbnailStore(export: export)
        memories = export.memories
        arrange()
        joining = Task { await joinSplitVideos(in: export) }
    }

    private func joinSplitVideos(in export: SnapExport) async {
        let candidates = ClipJoiner.candidates(among: export.videos).filter { !splitVideos.value.isChecked($0) } + outdatedSplitVideos(in: export)
        guard !candidates.isEmpty else { return joinedShare = nil }
        for (index, videos) in candidates.enumerated() {
            joinedShare = Double(index) / Double(candidates.count)
            guard let groups = try? await export.findSplitVideos(among: videos) else { break }
            splitVideos.value.record(groups, for: videos)
        }
        // When cancelled, a newer search may already be running.
        guard !Task.isCancelled else { return }
        splitVideos.value.finishUpdate()
        joinedShare = nil
        arrange()
    }

    /// Removed ones are left alone, since their pieces would come back.
    private func outdatedSplitVideos(in export: SnapExport) -> [[Memory]] {
        let groups = splitVideos.value.outdated
        guard !groups.isEmpty else { return [] }
        let videos = Dictionary(uniqueKeysWithValues: export.videos.map { ($0.id, $0) })
        return groups.compactMap { group in
            let pieces = group.compactMap { videos[$0] }
            return pieces.count == group.count && decisions.value[Memory.joining(pieces).id] == nil ? pieces : nil
        }
    }

    func arrange() {
        let edited = splitVideos.value.apply(to: memories.filter { !emptied.value.contains($0.id) }).map(applyEdit)
        removed = edited.filter { decisions.value[$0.id] == false }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
        let current = edited.filter { decisions.value[$0.id] != false }
        maybe = current.filter { decision(on: $0) == .maybe }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        unsure = current.filter { !$0.issues.isEmpty }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        let ascending = current.filter(\.issues.isEmpty).sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        album = newestFirst ? ascending.reversed() : ascending

        timeline = Timeline(sortedDates: edited.map(\.date).sorted())
        if !edited.isEmpty, !finished.value, unsaved(savedNames: savedNames.value) == 0 { finished.value = true }

        let calendar = Calendar.current
        let months = Dictionary(grouping: album) { calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        sections = months.map { MonthSection(id: $0.key, memories: $0.value) }
            .sorted { newestFirst ? $0.id > $1.id : $0.id < $1.id }
    }

    private func applyEdit(to memory: Memory) -> Memory {
        guard let edit = edits.value[memory.id] else { return memory }
        var memory = memory
        memory.date = edit.date
        memory.place = edit.place
        memory.issues.removeAll { $0 != .clipOrderUnclear }
        return memory
    }

    private func closeFiles() {
        openFiles.forEach { $0.stopAccessingSecurityScopedResource() }
        openFiles = []
        zips = []
        imports = []
    }

    private nonisolated static func isOnlyInCloud(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        return values?.isUbiquitousItem == true && values?.ubiquitousItemDownloadingStatus == .notDownloaded
    }

    private nonisolated static func read(_ urls: [URL], savedHistory: Data?, stored: [Memory],
                                         progress: @escaping @Sendable (Double) async -> Void) async throws -> SnapExport {
        // A coordinated read makes iCloud Drive download the file first. For other files it only takes time.
        for url in urls where isOnlyInCloud(url) {
            NSFileCoordinator().coordinate(readingItemAt: url, error: nil) { _ in }
        }
        return try await SnapExport(zips: urls, savedHistory: savedHistory, stored: stored, progress: progress)
    }
}
