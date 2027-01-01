import CoreGraphics
import Foundation

public enum ExportError: Error, Equatable {
    case missingHistory
    case noMemories
    case unreadable
}

/// An opened Snapchat export: every memory, matched, plus access to its media.
public struct SnapExport: Sendable {
    public let memories: [Memory]
    public let zips: [URL]
    /// ZIPs that could not be opened, usually because the download was not finished.
    public let failedZips: [URL]
    /// Numbers missing from the ZIP series, such as 2 when only parts 1 and 3 were chosen.
    public let missingParts: [Int]
    /// Files under memories/ that could not be understood.
    public let unknownFiles: Int
    /// Rows in the history without media here: in a ZIP that was not chosen, or deleted from Snapchat.
    public let rowsWithoutFile: Int
    /// Only the first ZIP has this. Keep it to open the other ZIPs on their own.
    public let history: Data?

    private let sources: [ZipSource]

    public init(zips: [URL], savedHistory: Data? = nil, stored: [Memory] = [],
                progress: @Sendable (Double) async -> Void = { _ in }) async throws {
        var sources: [ZipSource] = [], opened: [URL] = [], failed: [URL] = []
        for (index, zip) in zips.enumerated() {
            await progress(Double(index) / Double(zips.count))
            if let source = try? ZipSource(url: zip) {
                sources.append(source)
                opened.append(zip)
            } else {
                failed.append(zip)
            }
        }
        guard !sources.isEmpty || !stored.isEmpty else { throw ExportError.unreadable }
        var history: Data?
        var files: [String: MediaFile] = [:]
        var overlays: [String: MediaReference] = [:]
        var unknown = 0

        for (index, source) in sources.enumerated() {
            for item in await source.items {
                if item.path.hasSuffix("memories_history.json") {
                    history = try await source.data(at: item.path)
                } else if let name = MediaName(path: item.path) {
                    let reference = MediaReference(source: .zip(index, path: item.path), size: Int64(item.size), checksum: item.checksum)
                    if name.isOverlay {
                        overlays[name.stem] = reference
                    } else {
                        files[name.stem] = MediaFile(stem: name.stem, day: name.day, kind: name.kind,
                                                     zipDate: item.modified, main: reference)
                    }
                } else if item.path.hasPrefix("memories/") {
                    unknown += 1
                }
            }
        }

        for memory in stored { files[memory.id] = nil }
        guard !files.isEmpty || !stored.isEmpty else { throw ExportError.noMemories }
        let finalHistory = history ?? savedHistory
        guard finalHistory != nil || files.isEmpty else { throw ExportError.missingHistory }

        let rows = try finalHistory.map(MemoryHistory.parse) ?? []
        let matcher = MemoryMatcher(rows: rows)
        let offset = matcher.clockOffset(for: Array(files.values))
        var memories = stored
        memories.reserveCapacity(stored.count + files.count)
        for file in files.values {
            let match = matcher.match(file, offset: offset)
            var issues = [match.issue].compactMap(\.self)
            var overlay = overlays.removeValue(forKey: file.stem)
            if let reference = overlay {
                if try await !Self.isReadableImage(reference, in: sources) {
                    issues.append(.overlayUnreadable)
                    overlay = nil
                }
            }
            memories.append(Memory(kind: file.kind, clips: [Clip(id: file.stem, main: file.main, overlay: overlay)],
                                   date: match.date, place: match.place, issues: issues))
        }

        self.sources = sources
        self.zips = opened
        failedZips = failed
        self.history = finalHistory
        rowsWithoutFile = max(rows.count - memories.count, 0)
        self.memories = Self.withoutCopies(memories.sorted { ($0.date, $0.id) < ($1.date, $1.id) })
        missingParts = zips.isEmpty ? [] : Self.missingParts(in: zips.map(\.lastPathComponent))
        unknownFiles = unknown + overlays.count
    }

    public static func newestDate(inHistory history: Data) -> Date? {
        (try? MemoryHistory.parse(history))?.map(\.date).max()
    }

    public static func isReadable(_ zip: URL) -> Bool {
        (try? ZipSource(url: zip)) != nil
    }

    public var videos: [Memory] { memories.filter { $0.kind == .video } }

    /// `zip` is the position in the list the export was opened with.
    public func videos(inZip zip: Int) -> [Memory] {
        videos.filter {
            if case .zip(zip, _) = $0.main.source { true } else { false }
        }
    }

    /// Fails if the written file does not match the checksum in the ZIP.
    public func extract(_ reference: MediaReference, to url: URL) async throws {
        switch reference.source {
        case .zip(let zip, let path): try await sources[zip].extract(path, to: url)
        case .file(let file): try FileManager.default.copyItem(at: file, to: url)
        }
    }

    public func closeZip(_ zip: Int) async {
        await sources[zip].close()
    }

    public func data(for reference: MediaReference) async throws -> Data {
        switch reference.source {
        case .zip(let zip, let path): try await sources[zip].data(at: path)
        case .file(let file): try Data(contentsOf: file)
        }
    }

    /// Known formats are recognised without unpacking the file. Others get a chance to be opened by the system.
    private static func isReadableImage(_ reference: MediaReference, in sources: [ZipSource]) async throws -> Bool {
        guard case .zip(let zip, let path) = reference.source else { return true }
        if ImageHeader.isKnown(try await prefix(of: reference, in: sources)) { return true }
        guard let data = try? await sources[zip].data(at: path) else { return false }
        return PhotoRenderer.canDecode(data)
    }

    private static func prefix(of reference: MediaReference, in sources: [ZipSource]) async throws -> Data {
        guard case .zip(let zip, let path) = reference.source else { return Data() }
        return try await sources[zip].prefix(at: path, count: 12)
    }

    /// The same video can be in the export twice, byte for byte, with the same date.
    private static func withoutCopies(_ memories: [Memory]) -> [Memory] {
        struct Content: Hashable {
            let size: Int64
            let checksum: UInt32
            let date: Date
        }
        var seen: Set<Content> = []
        return memories.filter { memory in
            guard memory.kind == .video, memory.main.checksum != 0 else { return true }
            return seen.insert(Content(size: memory.main.size, checksum: memory.main.checksum, date: memory.date)).inserted
        }
    }

    static func missingParts(in names: [String]) -> [Int] {
        let numbers = Set(names.map { name in
            name.firstMatch(of: /-(\d{1,3})\.zip$/).flatMap { Int($0.1) } ?? 1
        })
        return (1...(numbers.max() ?? 1)).filter { !numbers.contains($0) }
    }
}

/// "memories/2024-03-16_<UUID>-main.jpg" or "...-overlay.png".
struct MediaName {
    let stem: String
    let day: Date
    let isOverlay: Bool
    let kind: MediaKind

    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    /// Split by hand, since a regular expression made this the slowest part of opening an export.
    init?(path: String) {
        let folders = path.split(separator: "/")
        guard folders.count >= 2, folders[folders.count - 2] == "memories", let file = folders.last,
              let dot = file.lastIndex(of: ".") else { return nil }
        var parts = file[..<dot].split(separator: "-")
        // A number at the end is only there when Snapchat had several files with the same name.
        if let last = parts.last, parts.count > 1, last.allSatisfy(\.isNumber), ["main", "overlay"].contains(parts[parts.count - 2]) {
            parts.removeLast()
        }
        guard let role = parts.last, role == "main" || role == "overlay",
              let day = MemoryHistory.utcDate("\(file.prefix(10)) 12:00:00"),
              file.dropFirst(10).first == "_" else { return nil }
        stem = String(file[..<role.startIndex].dropLast())
        guard stem.count > 11 else { return nil }
        self.day = day
        isOverlay = role == "overlay"
        kind = Self.videoExtensions.contains(file[file.index(after: dot)...].lowercased()) ? .video : .photo
    }
}

/// Overlays are named .png but are mostly WebP, so only the content can be trusted.
enum ImageHeader {
    static func isKnown(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        let isWebP = bytes.starts(with: Array("RIFF".utf8)) && bytes.dropFirst(8).starts(with: Array("WEBP".utf8))
        return isWebP || bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) || bytes.starts(with: [0xFF, 0xD8])
    }
}

extension SnapExport {
    public func finishedPhoto(_ memory: Memory) async throws -> Data {
        try await PhotoRenderer.render(photo: data(for: memory.main), overlay: overlay(of: memory),
                                       date: memory.date, place: memory.place)
    }

    /// For a video, its first frame.
    public func preview(_ memory: Memory, maxPixels: Int, withOverlay: Bool = true) async throws -> CGImage {
        let overlay = withOverlay ? try await overlay(of: memory) : nil
        if memory.kind == .video {
            let frame = try await withFiles(of: memory.clips.prefix(1)) {
                try await VideoRenderer.firstFrame(of: $0[0], maxPixels: maxPixels)
            }
            return try PhotoRenderer.compose(frame, overlay: overlay, maxPixels: maxPixels)
        }
        let photo = try await data(for: memory.main)
        try Task.checkCancellation()
        return try PhotoRenderer.preview(photo: photo, overlay: overlay, maxPixels: maxPixels)
    }

    /// Calls `body` with the video's clips as files. Files taken from a ZIP are removed afterwards.
    public func withFiles<Result: Sendable>(of memory: Memory, isolation: isolated (any Actor)? = #isolation,
                                            _ body: ([URL]) async throws -> Result) async throws -> Result {
        try await withFiles(of: memory.clips[...], isolation: isolation, body)
    }

    private func withFiles<Result: Sendable>(of clips: ArraySlice<Clip>, isolation: isolated (any Actor)? = #isolation,
                                             _ body: ([URL]) async throws -> Result) async throws -> Result {
        let folder = FileManager.default.temporaryDirectory.appending(path: "clips-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var files: [URL] = []
        for clip in clips {
            if case .file(let file) = clip.main.source {
                files.append(file)
            } else {
                let file = folder.appending(path: "\(files.count).mp4")
                try await extract(clip.main, to: file)
                files.append(file)
            }
        }
        return try await body(files)
    }

    /// Ready to play or export. `files` come from `withFiles`.
    public func prepareVideo(_ memory: Memory, files: [URL], withOverlay: Bool = true) async throws -> PreparedVideo {
        var sources: [VideoRenderer.Source] = []
        for (clip, file) in zip(memory.clips, files) {
            var overlay: CGImage?
            if withOverlay, let reference = clip.overlay {
                overlay = try PhotoRenderer.preview(photo: await data(for: reference), overlay: nil, maxPixels: nil)
            }
            sources.append(VideoRenderer.Source(file: file, overlay: overlay))
        }
        return try await VideoRenderer.prepare(sources)
    }

    public func writeFinishedVideo(_ memory: Memory, to file: URL) async throws {
        try await withFiles(of: memory) { files in
            let video = try await prepareVideo(memory, files: files)
            try await VideoRenderer.export(video, date: memory.date, place: memory.place, to: file)
        }
    }

    /// Calls `body` with the finished MP4 and removes it afterwards.
    public func withFinishedVideo(_ memory: Memory, isolation: isolated (any Actor)? = #isolation,
                                  _ body: (URL) async throws -> Void) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        try await writeFinishedVideo(memory, to: file)
        try await body(file)
    }

    /// Looks for videos that Snapchat has cut into pieces among videos taken at about the same time.
    public func findSplitVideos(among candidates: [Memory]) async throws -> [ClipJoiner.Group] {
        var clips: [ClipJoiner.ClipInfo] = []
        for video in candidates {
            try Task.checkCancellation()
            let info = try? await withFiles(of: video) { try await ClipJoiner.info(of: video, in: $0[0]) }
            if let info { clips.append(info) }
        }
        try Task.checkCancellation()
        return ClipJoiner.groups(clips)
    }

    private func overlay(of memory: Memory) async throws -> Data? {
        guard let reference = memory.overlay else { return nil }
        return try await data(for: reference)
    }
}
