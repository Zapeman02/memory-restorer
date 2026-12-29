import Foundation
import ZIPFoundation

/// Writes finished photos to a new ZIP, one at a time.
public actor ZipExporter {
    private let archive: Archive

    public init(url: URL) throws {
        archive = try Archive(url: url, accessMode: .create)
    }

    public func add(_ photo: Data, name: String, date: Date) throws {
        try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(photo.count),
                             modificationDate: date, bufferSize: 1 << 18) { position, size in
            photo.subdata(in: Int(position)..<Int(position) + size)
        }
    }

    public func add(file: URL, name: String, date: Date) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(try handle.seekToEnd()),
                             modificationDate: date, bufferSize: 1 << 18) { position, size in
            try handle.seek(toOffset: UInt64(position))
            return try handle.read(upToCount: size) ?? Data()
        }
    }
}
