import Compression
import Foundation
import ZIPFoundation

/// Owns one open ZIP. An actor, since a file has a single position.
actor ZipSource {
    private struct DamagedFile: Error {}

    private static let chunkSize = 1 << 18

    private let entries: [String: ZipDirectory.Entry]
    private var file: FileHandle?

    init(url: URL) throws {
        let file = try FileHandle(forReadingFrom: url)
        self.file = file
        entries = Dictionary(try ZipDirectory(file).entries.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var items: [ZipDirectory.Entry] { Array(entries.values) }

    func data(at path: String) throws -> Data {
        var data = Data()
        try read(path) { data.append($0) }
        return data
    }

    func extract(_ path: String, to url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }
        try read(path) { try output.write(contentsOf: $0) }
    }

    /// Lets go of the file, so that deleting it frees the space.
    func close() {
        try? file?.close()
        file = nil
    }

    func prefix(at path: String, count: Int) throws -> Data {
        let (file, entry) = try open(path)
        return try ContentReader(file, entry, chunkSize: 512).readData(ofLength: count) ?? Data()
    }

    /// Fails if the content does not match the checksum in the ZIP.
    private func read(_ path: String, _ receive: (Data) throws -> Void) throws {
        let (file, entry) = try open(path)
        let reader = try ContentReader(file, entry, chunkSize: Self.chunkSize)
        var checksum: CRC32 = 0
        while let chunk = try reader.readData(ofLength: Self.chunkSize), !chunk.isEmpty {
            checksum = chunk.crc32(checksum: checksum)
            try receive(chunk)
        }
        guard checksum == entry.checksum else { throw DamagedFile() }
    }

    /// Leaves the file at the start of the content.
    private func open(_ path: String) throws -> (FileHandle, ZipDirectory.Entry) {
        guard let file, let entry = entries[path] else { throw CocoaError(.fileNoSuchFile) }
        let header = try ZipDirectory.read(file, at: entry.headerOffset, count: 30)
        guard header.uint32(0) == 0x0403_4B50 else { throw DamagedFile() }
        try file.seek(toOffset: entry.headerOffset + 30 + UInt64(header.uint16(26)) + UInt64(header.uint16(28)))
        return (file, entry)
    }
}

/// Reads one file inside a ZIP from the current position, unpacked.
private final class ContentReader {
    private var left: UInt64
    private let file: FileHandle
    private var filter: InputFilter<Data>?

    init(_ file: FileHandle, _ entry: ZipDirectory.Entry, chunkSize: Int) throws {
        self.file = file
        left = entry.compressedSize
        guard entry.isCompressed else { return }
        filter = try InputFilter(.decompress, using: .zlib, bufferCapacity: chunkSize) { [unowned self] count in
            try readRaw(count)
        }
    }

    func readData(ofLength count: Int) throws -> Data? {
        if let filter { return try filter.readData(ofLength: count) }
        return try readRaw(count)
    }

    private func readRaw(_ count: Int) throws -> Data? {
        guard left > 0 else { return nil }
        let data = try file.read(upToCount: Int(min(UInt64(count), left)))
        left -= UInt64(data?.count ?? 0)
        return data
    }
}
