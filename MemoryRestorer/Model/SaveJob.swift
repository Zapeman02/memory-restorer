import Observation
import SnapCore
import UIKit

@MainActor @Observable
final class SaveJob {
    enum Destination {
        case photos(check: Check)
        /// Two ZIPs per year in the folder, for photos and videos. Those that were finished earlier are skipped.
        case zips(folder: URL, contents: Contents)
    }
    /// What in Photos counts as already saved.
    enum Check { case everything, ownAlbum, nothing }
    enum Contents: String { case selection, snapchat, everything }
    enum State { case idle, comparing, running, finished, noAccess, noSpace, failed }
    private enum Failure: Error { case noSpace }

    private(set) var state = State.idle
    private(set) var total = 0
    private(set) var saved = 0
    private(set) var skipped = 0
    private(set) var failed = 0
    /// Memories left out because Photos already has them.
    private(set) var existing: [Memory] = []
    /// Memories left out because it could not be told whether Photos has them.
    private(set) var unclear: [Memory] = []
    /// Memories that Photos has with less information. Nothing is done with them until the user has chosen.
    struct Replaceable: Identifiable {
        let memory: Memory
        let copyID: String
        let missing: Set<DuplicateFinder.Detail>
        var id: Memory.ID { memory.id }
    }
    private(set) var replaceable: [Replaceable] = []
    /// Other copies in Photos of memories that the album has, with no more information than those.
    private(set) var extraCopies: [String] = []
    /// Where a memory was found outside the album, by its file name.
    private var foundElsewhere: [String: String] = [:]
    private var savedNow: Set<Memory.ID> = []
    private var isFollowUp = false
    private(set) var comparedShare = 0.0
    private(set) var zipCount = 0
    /// Every file name in the Photos album once saving there is finished.
    private(set) var savedNames: Set<String>?
    /// Without it, photos and videos are saved without what was written or drawn on them in Snapchat.
    var savesText = true
    var isPaused = false
    var isInBackground = false

    private let finder: DuplicateFinder
    private let albumName: String
    /// Tests replace this, since iOS asks the user.
    private let delete: ([String]) async throws -> Void
    private var task: Task<Void, Never>?
    /// How many items each finished ZIP had, so it is made again when something has been added to it.
    private var finishedZips = Stored<[String: Int]>("finishedZips", default: [:])
    private var workTime = Duration.zero
    private var workDone: Int64 = 0
    private var workTotal: Int64 = 0

    init(finder: DuplicateFinder = DuplicateFinder(), albumName: String = LibrarySaver.albumName,
         delete: @escaping ([String]) async throws -> Void = LibrarySaver.delete) {
        self.finder = finder
        self.albumName = albumName
        self.delete = delete
    }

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

    var handled: Int { saved + skipped + failed + (isFollowUp ? 0 : existing.count + unclear.count + replaceable.count) }

    /// True when the user has something to look at before the ZIPs can go.
    var needsLook: Bool { !unclear.isEmpty || !replaceable.isEmpty || !extraCopies.isEmpty || !foundElsewhere.isEmpty }

    func start(_ memories: [Memory], from export: SnapExport, to destination: Destination) {
        task = Task { await run(memories, from: export, to: destination) }
    }

    /// Saves some of what the last run left out.
    func startSavingAnyway(_ memories: [Memory], from export: SnapExport) {
        task = Task { await run(memories, from: export, to: .photos(check: .nothing), isFollowUp: true) }
    }

    func startReplacing(from export: SnapExport) {
        task = Task { await replace(from: export) }
    }

    /// The only way to save, for one memory as well as for all of them.
    /// A follow-up keeps what the last run found about the other memories.
    func run(_ memories: [Memory], from export: SnapExport, to destination: Destination, isFollowUp: Bool = false) async {
        self.isFollowUp = isFollowUp
        total = memories.count
        workTime = .zero
        workDone = 0
        workTotal = memories.reduce(0) { $0 + $1.size }
        zipCount = 0
        saved = 0
        skipped = 0
        failed = 0
        savedNames = nil
        if !isFollowUp {
            existing = []
            unclear = []
            replaceable = []
            extraCopies = []
            foundElsewhere = [:]
        }
        savedNow = []
        comparedShare = 0
        isPaused = false
        state = .running
        UIApplication.shared.isIdleTimerDisabled = true
        do {
            switch destination {
            case .photos(let check):
                try await saveToPhotos(memories, from: export, check: check)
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

    func reset() {
        state = .idle
    }

    func cancel() {
        task?.cancel()
    }

    /// Saves the better versions and then removes the old ones. If the user says no to iOS, the old ones are left as extra copies.
    func replace(from export: SnapExport) async {
        let items = replaceable
        await run(items.map(\.memory), from: export, to: .photos(check: .nothing), isFollowUp: true)
        guard state == .finished else { return }
        await deleteCopies(items.filter { savedNow.contains($0.id) }.map(\.copyID))
    }

    func keepOld() {
        for item in replaceable {
            existing.append(item.memory)
            foundElsewhere[item.memory.fileName] = item.copyID
        }
        replaceable = []
        savedNames?.formUnion(existing.map(\.fileName))
    }

    func deleteExtraCopies() async {
        await deleteCopies(extraCopies)
    }

    private func deleteCopies(_ ids: [String]) async {
        guard !ids.isEmpty, (try? await delete(ids)) != nil else { return }
        extraCopies.removeAll(where: ids.contains)
    }

    /// What is in Photos at this moment, since the user can have deleted something there after saving.
    /// Those that wait for the user to choose a version are not among them, so their ZIPs are kept.
    func namesInPhotos() async -> Set<String> {
        guard let saver = try? await LibrarySaver(albumName: albumName) else { return [] }
        return await saver.savedNames.union(foundElsewhere.filter { LibrarySaver.exists($0.value) }.keys)
            .subtracting(replaceable.map(\.memory.fileName))
    }

    private func findDuplicates(_ memories: [Memory], in export: SnapExport,
                                with saver: LibrarySaver) async throws -> [Memory.ID: DuplicateFinder.Match] {
        state = .comparing
        defer { state = .running }
        let others = await saver.otherAssets(than: export.memories + memories)
        let minutes = Set(others.compactMap(\.creationDate).map(Self.minute))
        // Those in the album only need a look when there may be one more of them, taken at the same time.
        var wanted: [Memory] = []
        for memory in memories {
            let isInAlbum = await saver.contains(memory.fileName)
            let lacksText = savesText ? await saver.copyWithoutText(of: memory) != nil : false
            let minute = Self.minute(memory.date)
            if !isInAlbum || lacksText || (minute - 1...minute + 1).contains(where: minutes.contains) { wanted.append(memory) }
        }
        return try await finder.find(wanted + rivals(of: wanted, in: export), in: export, among: others, savesText: savesText) { share in
            comparedShare = share
            try await waitUntilActive()
        }
    }

    /// Others taken at the same time. They can look alike, and a copy in Photos may be of one of them instead.
    private func rivals(of memories: [Memory], in export: SnapExport) -> [Memory] {
        let ids = Set(memories.flatMap(\.clips).map(\.id))
        let minutes = Set(memories.map { Self.minute($0.date) }.flatMap { [$0 - 1, $0, $0 + 1] })
        return export.memories.filter { !ids.contains($0.id) && minutes.contains(Self.minute($0.date)) }
    }

    private func noteSaved(_ memory: Memory) {
        saved += 1
        savedNow.insert(memory.id)
        existing.removeAll { $0.id == memory.id }
        unclear.removeAll { $0.id == memory.id }
        foundElsewhere[memory.fileName] = nil
        extraCopies += replaceable.filter { $0.id == memory.id }.map(\.copyID)
        replaceable.removeAll { $0.id == memory.id }
    }

    private static func minute(_ date: Date) -> Int { Int(date.timeIntervalSince1970 / 60) }

    private func saveToPhotos(_ memories: [Memory], from export: SnapExport, check: Check) async throws {
        let saver = try await LibrarySaver(albumName: albumName)
        let matches = check == .everything ? try await findDuplicates(memories, in: export, with: saver) : [:]
        for memory in memories {
            try await waitUntilActive()
            let match = matches[memory.id]
            if check != .nothing, savesText, let copyID = await saver.copyWithoutText(of: memory) {
                workTotal -= memory.size
                if case .same(let copy) = match {
                    existing.append(memory)
                    foundElsewhere[memory.fileName] = copy.assetID
                } else {
                    replaceable.append(Replaceable(memory: memory, copyID: copyID, missing: [.text]))
                }
                continue
            }
            if check != .nothing, await saver.contains(memory.fileName) {
                existing.append(memory)
                workTotal -= memory.size
                if let copy = match?.copy, copy.isReplaceable, await saver.hasNoLess(memory, than: copy.assetID) {
                    extraCopies.append(copy.assetID)
                }
                continue
            }
            switch match {
            case .lacksDetails(let copy, let missing) where copy.isReplaceable:
                replaceable.append(Replaceable(memory: memory, copyID: copy.assetID, missing: missing))
                workTotal -= memory.size
                continue
            case .same(let copy), .lacksDetails(let copy, _):
                existing.append(memory)
                foundElsewhere[memory.fileName] = copy.assetID
                workTotal -= memory.size
                continue
            case .unclear:
                unclear.append(memory)
                workTotal -= memory.size
                continue
            case nil:
                break
            }
            // Photos refuses changes when the app is suspended mid-save.
            guard try await tryTwice(size: memory.size, { try await saver.save(memory, withText: savesText, from: export) }) != nil else {
                failed += 1
                continue
            }
            noteSaved(memory)
        }
        savedNames = await namesInPhotos()
    }

    /// Memories that already are in Photos are only included once.
    private func backupItems(_ memories: [Memory], _ contents: Contents, from export: SnapExport) async throws -> [BackupItem] {
        guard contents == .everything else { return memories.map(backupItem) }
        let saver = try await LibrarySaver(albumName: albumName)
        let matches = try await findDuplicates(memories, in: export, with: saver)
        let savedNames = await saver.savedNames
        var missing: [Memory] = []
        for memory in memories {
            if case .same = matches[memory.id] { continue }
            let lacksText = savesText ? await saver.copyWithoutText(of: memory) != nil : false
            if lacksText || !memory.isSaved(in: savedNames) { missing.append(memory) }
        }
        return missing.map(backupItem) + LibrarySaver.allAssets().map(BackupItem.asset)
    }

    private func backupItem(_ memory: Memory) -> BackupItem { .memory(savesText ? memory : memory.withoutText) }

    func saveToZips(_ items: [BackupItem], _ contents: Contents, from export: SnapExport, in folder: URL) async throws {
        let isScoped = folder.startAccessingSecurityScopedResource()
        defer { if isScoped { folder.stopAccessingSecurityScopedResource() } }
        total = items.count
        workTotal = items.reduce(0) { $0 + $1.estimatedSize }
        let source = (contents == .everything ? "Everything" : "Snapchat") + (savesText ? "" : " without text")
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
