import Observation
import SnapCore
import UIKit

@MainActor @Observable
final class SaveJob {
    enum Destination {
        case photos(skipsDuplicates: Bool)
        /// Two ZIPs per year in the folder, for photos and videos. Those that were finished earlier are skipped.
        case zips(folder: URL, contents: Contents)
    }
    enum Contents: String { case selection, snapchat, everything }
    enum State { case idle, comparing, running, finished, noAccess, noSpace, failed }
    private enum Failure: Error { case noSpace }

    private(set) var state = State.idle
    private(set) var total = 0
    private(set) var saved = 0
    private(set) var skipped = 0
    private(set) var failed = 0
    /// Memories left out because Photos already has them.
    private(set) var duplicates: [Memory] = []
    /// Photos that were already there but had less information than the memory saved now.
    private(set) var olderCopies: [String] = []
    private(set) var comparedShare = 0.0
    private(set) var zipCount = 0
    /// Every file name in the Photos album once saving there is finished.
    private(set) var savedNames: Set<String>?
    var isPaused = false
    var isInBackground = false

    private var task: Task<Void, Never>?
    /// How many items each finished ZIP had, so it is made again when something has been added to it.
    private var finishedZips = Stored<[String: Int]>("finishedZips", default: [:])
    private var workTime = Duration.zero
    private var workDone: Int64 = 0
    private var workTotal: Int64 = 0

    /// Nil until enough is done to tell.
    var timeLeft: Duration? {
        guard workTime > .seconds(5), workDone > 0 else { return nil }
        return workTime * (Double(max(workTotal - workDone, 0)) / Double(workDone))
    }

    func hasFinishedZips(_ contents: Contents) -> Bool {
        finishedZips.value.keys.contains { $0.hasPrefix(contents.rawValue) }
    }

    func forgetFinishedZips(_ contents: Contents) {
        finishedZips.value = finishedZips.value.filter { !$0.key.hasPrefix(contents.rawValue) }
    }

    var handled: Int { saved + skipped + failed + duplicates.count }

    func start(_ memories: [Memory], from export: SnapExport, to destination: Destination) {
        total = memories.count
        workTime = .zero
        workDone = 0
        workTotal = memories.reduce(0) { $0 + $1.size }
        zipCount = 0
        saved = 0
        skipped = 0
        failed = 0
        savedNames = nil
        duplicates = []
        olderCopies = []
        comparedShare = 0
        isPaused = false
        state = .running
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            do {
                switch destination {
                case .photos(let skipsDuplicates):
                    try await saveToPhotos(memories, from: export, skipsDuplicates: skipsDuplicates)
                case .zips(let folder, let contents):
                    let items = try await backupItems(memories, contents, from: export)
                    try await saveToZips(items, contents, from: export, in: folder)
                }
                state = .finished
            } catch is CancellationError {
                state = .idle
            } catch LibrarySaver.Failure.noAccess {
                state = .noAccess
            } catch Failure.noSpace {
                state = .noSpace
            } catch {
                state = .failed
            }
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    func reset() {
        state = .idle
    }

    func cancel() {
        task?.cancel()
    }

    func deleteOlderCopies() async {
        guard (try? await LibrarySaver.delete(olderCopies)) != nil else { return }
        olderCopies = []
    }

    private func findDuplicates(_ memories: [Memory], in export: SnapExport,
                                with saver: LibrarySaver) async throws -> [Memory.ID: DuplicateFinder.Match] {
        state = .comparing
        defer { state = .running }
        var unsaved: [Memory] = []
        for memory in memories where await !saver.contains(memory.fileName) { unsaved.append(memory) }
        return try await DuplicateFinder.find(unsaved, in: export, among: saver.otherAssets()) { share in
            comparedShare = share
            try await waitUntilActive()
        }
    }

    private func saveToPhotos(_ memories: [Memory], from export: SnapExport, skipsDuplicates: Bool) async throws {
        let saver = try await LibrarySaver()
        let matches = skipsDuplicates ? try await findDuplicates(memories, in: export, with: saver) : [:]
        for memory in memories {
            try await waitUntilActive()
            if await saver.contains(memory.fileName) {
                skipped += 1
                workTotal -= memory.size
                continue
            }
            let match = matches[memory.id]
            if let match, !match.memoryHasMore {
                duplicates.append(memory)
                workTotal -= memory.size
                continue
            }
            // Photos refuses changes when the app is suspended mid-save.
            guard try await tryTwice(size: memory.size, { try await saver.save(memory, from: export) }) != nil else {
                failed += 1
                continue
            }
            saved += 1
            if let match { olderCopies.append(match.assetID) }
        }
        savedNames = await saver.savedNames.union(duplicates.map(\.fileName))
    }

    /// Memories that already are in Photos are only included once.
    private func backupItems(_ memories: [Memory], _ contents: Contents, from export: SnapExport) async throws -> [BackupItem] {
        guard contents == .everything else { return memories.map(BackupItem.memory) }
        let saver = try await LibrarySaver()
        let matches = try await findDuplicates(memories, in: export, with: saver)
        let savedNames = await saver.savedNames
        let missing = memories.filter { !$0.isSaved(in: savedNames) && matches[$0.id]?.memoryHasMore != false }
        return missing.map(BackupItem.memory) + LibrarySaver.allAssets().map(BackupItem.asset)
    }

    func saveToZips(_ items: [BackupItem], _ contents: Contents, from export: SnapExport, in folder: URL) async throws {
        let isScoped = folder.startAccessingSecurityScopedResource()
        defer { if isScoped { folder.stopAccessingSecurityScopedResource() } }
        total = items.count
        workTotal = items.reduce(0) { $0 + $1.estimatedSize }
        let source = contents == .everything ? "Everything" : "Snapchat"
        let groups = Dictionary(grouping: items) { item in
            "\(source) \(Calendar.current.component(.year, from: item.date)) \(item.isVideo ? "videos" : "photos")"
        }
        for (name, items) in groups.sorted(by: { $0.key < $1.key }) {
            let key = "\(contents.rawValue)-\(name)"
            if contents != .selection, finishedZips.value[key] == items.count {
                skipped += items.count
                workTotal -= items.reduce(0) { $0 + $1.estimatedSize }
                continue
            }
            let writer = SplitZipWriter(folder: folder, name: name)
            let failedBefore = failed
            do {
                for item in items.sorted(by: { $0.date < $1.date }) {
                    try await add(item, to: writer, in: folder, from: export)
                }
                zipCount += try await writer.finish().count
            } catch {
                await writer.discard()
                throw error
            }
            // A ZIP where something is missing is not finished, so it is made again next time.
            if contents != .selection, failed == failedBefore { finishedZips.value[key] = items.count }
        }
    }

    private func add(_ item: BackupItem, to writer: SplitZipWriter, in folder: URL, from export: SnapExport) async throws {
        try await waitUntilActive()
        guard hasSpace(for: item, in: folder) else { throw Failure.noSpace }
        let temporary = URL.temporaryDirectory.appending(path: "backup-\(UUID())")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let files = try await tryTwice(size: item.estimatedSize) {
            try? FileManager.default.removeItem(at: temporary)
            try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
            return try await item.write(to: temporary, from: export)
        }
        guard let files else { return failed += 1 }
        // A ZIP that could not be written to is damaged, so this stops the whole job.
        try await writer.add(files, named: item.baseName, date: item.date)
        saved += 1
    }

    /// The file exists twice for a moment, and iOS needs some space of its own.
    private func hasSpace(for item: BackupItem, in folder: URL) -> Bool {
        [folder, .temporaryDirectory].allSatisfy { place in
            let values = try? place.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            guard let free = values?.volumeAvailableCapacityForImportantUsage, free > 0 else { return true }
            return free > item.estimatedSize * 2 + 300 << 20
        }
    }

    /// Work that fails because the app left the screen gets a second chance. Returns nil if it fails again.
    private func tryTwice<Result: Sendable>(size: Int64, _ work: () async throws -> Result) async throws -> Result? {
        let start = ContinuousClock.now
        defer {
            workTime += ContinuousClock.now - start
            workDone += size
        }
        if let result = try? await work() { return result }
        try await waitUntilActive()
        return try? await work()
    }

    private func waitUntilActive() async throws {
        try Task.checkCancellation()
        while isPaused || isInBackground { try await Task.sleep(for: .milliseconds(200)) }
    }
}

extension Memory {
    var fileName: String {
        switch kind {
        case .photo: "\(id).jpg"
        case .video: clips.count > 1 ? "\(id)-joined.mp4" : "\(id).mp4"
        }
    }

    /// A joined video also counts as saved when every piece of it is.
    func isSaved(in names: Set<String>) -> Bool {
        names.contains(fileName) || kind == .video && clips.allSatisfy { names.contains("\($0.id).mp4") }
    }
}
