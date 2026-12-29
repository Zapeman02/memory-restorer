import Foundation

/// Writes one ZIP, or several when it grows too large for cloud services. Files only get their final name in `finish`,
/// so an interrupted ZIP is never mistaken for a complete one. Existing files are never replaced.
public actor SplitZipWriter {
    private let folder: URL
    private let name: String
    private let maxSize: Int64
    private var parts: [URL] = []
    private var current: ZipExporter?
    private var currentSize: Int64 = 0
    private var usedNames: Set<String> = []

    public init(folder: URL, name: String, maxSize: Int64 = 4 << 30) {
        self.folder = folder
        self.name = name
        self.maxSize = maxSize
    }

    /// Files added together keep the same base name, like the photo and the video of a Live Photo.
    public func add(_ files: [URL], named baseName: String, date: Date) async throws {
        let sizes = try files.map { Int64(try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        let size = sizes.reduce(0, +)
        if current == nil || currentSize > 0 && currentSize + size > maxSize { try startPart() }
        let uniqueName = unique(baseName)
        for file in files {
            try await current?.add(file: file, name: "\(uniqueName).\(file.pathExtension)", date: date)
        }
        currentSize += size
    }

    public func finish() throws -> [URL] {
        current = nil
        var base = name, attempt = 1
        while !finalURLs(base).allSatisfy({ !FileManager.default.fileExists(atPath: $0.path) }) {
            attempt += 1
            base = "\(name) (\(attempt))"
        }
        let finished = finalURLs(base)
        for (part, file) in zip(parts, finished) { try FileManager.default.moveItem(at: part, to: file) }
        parts = []
        return finished
    }

    public func discard() {
        current = nil
        for part in parts { try? FileManager.default.removeItem(at: part) }
        parts = []
    }

    private func startPart() throws {
        let part = folder.appending(path: "\(name) \(UUID().uuidString.prefix(8)).unfinished")
        current = try ZipExporter(url: part)
        parts.append(part)
        currentSize = 0
    }

    private func finalURLs(_ base: String) -> [URL] {
        guard parts.count > 1 else { return parts.map { _ in folder.appending(path: "\(base).zip") } }
        return parts.indices.map { folder.appending(path: "\(base) part \($0 + 1).zip") }
    }

    private func unique(_ baseName: String) -> String {
        var name = baseName, number = 1
        while !usedNames.insert(name.lowercased()).inserted {
            number += 1
            name = "\(baseName) \(number)"
        }
        return name
    }
}
