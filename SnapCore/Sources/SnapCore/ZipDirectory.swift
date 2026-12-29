import Foundation

/// The list of files at the end of a ZIP, read in one go. ZIPFoundation visits every file in the archive to build
/// the same list, which takes half a minute on a phone with a large export.
struct ZipDirectory {
    struct Entry {
        let path: String
        let modified: Date
        let checksum: UInt32
        let isCompressed: Bool
        let compressedSize: UInt64
        let size: UInt64
        let headerOffset: UInt64
    }

    enum Failure: Error { case notComplete }

    private static let endSize = 22
    private static let max32 = UInt64(UInt32.max)

    let entries: [Entry]

    init(_ file: FileHandle) throws {
        let length = try file.seekToEnd()
        let tailStart = length - min(length, UInt64(Self.endSize + Int(UInt16.max) + 20))
        let tail = try Self.read(file, at: tailStart, count: Int(length - tailStart))
        guard let end = Self.findEnd(in: tail) else { throw Failure.notComplete }

        var size = UInt64(tail.uint32(end + 12)), start = UInt64(tail.uint32(end + 16))
        // Archives over 4 GB keep the real numbers in a second record.
        if end >= 20, tail.uint32(end - 20) == 0x0706_4B50 {
            let record = try Self.read(file, at: tail.uint64(end - 12), count: 56)
            guard record.uint32(0) == 0x0606_4B50 else { throw Failure.notComplete }
            size = record.uint64(40)
            start = record.uint64(48)
        }
        guard start <= length, size <= length - start else { throw Failure.notComplete }
        entries = try Self.parse(Self.read(file, at: start, count: Int(size)))
    }

    static func read(_ file: FileHandle, at offset: UInt64, count: Int) throws -> [UInt8] {
        try file.seek(toOffset: offset)
        let data = try file.read(upToCount: count) ?? Data()
        guard data.count == count else { throw Failure.notComplete }
        return [UInt8](data)
    }

    private static func findEnd(in tail: [UInt8]) -> Int? {
        guard tail.count >= endSize else { return nil }
        return (0...(tail.count - endSize)).reversed().first { position in
            tail[position] == 0x50 && tail.uint32(position) == 0x0605_4B50
                && position + endSize + Int(tail.uint16(position + 20)) == tail.count
        }
    }

    private static func parse(_ bytes: [UInt8]) throws -> [Entry] {
        var entries: [Entry] = []
        var position = 0
        while position < bytes.count {
            guard position + 46 <= bytes.count, bytes.uint32(position) == 0x0201_4B50 else { throw Failure.notComplete }
            let nameEnd = position + 46 + Int(bytes.uint16(position + 28))
            let extraEnd = nameEnd + Int(bytes.uint16(position + 30))
            let next = extraEnd + Int(bytes.uint16(position + 32))
            guard next <= bytes.count else { throw Failure.notComplete }

            // Numbers that do not fit are moved to the extra field, in this order.
            var numbers = [bytes.uint32(position + 24), bytes.uint32(position + 20), bytes.uint32(position + 42)].map(UInt64.init)
            var large = largeNumbers(in: bytes, from: nameEnd, to: extraEnd)[...]
            for index in numbers.indices where numbers[index] == max32 {
                if let number = large.popFirst() { numbers[index] = number }
            }
            let path = String(decoding: bytes[(position + 46)..<nameEnd], as: UTF8.self)
            if !path.hasSuffix("/") {
                entries.append(Entry(path: path, modified: date(bytes.uint16(position + 14), bytes.uint16(position + 12)),
                                     checksum: bytes.uint32(position + 16), isCompressed: bytes.uint16(position + 10) != 0,
                                     compressedSize: numbers[1], size: numbers[0], headerOffset: numbers[2]))
            }
            position = next
        }
        return entries
    }

    private static func largeNumbers(in bytes: [UInt8], from start: Int, to end: Int) -> [UInt64] {
        var position = start
        while position + 4 <= end {
            let size = Int(bytes.uint16(position + 2))
            guard position + 4 + size <= end else { return [] }
            if bytes.uint16(position) == 1 {
                return stride(from: position + 4, to: position + 4 + size / 8 * 8, by: 8).map(bytes.uint64)
            }
            position += 4 + size
        }
        return []
    }

    /// ZIPs have no time zone. Snapchat writes UTC, in steps of two seconds.
    private static func date(_ day: UInt16, _ time: UInt16) -> Date {
        var parts = tm()
        parts.tm_year = Int32(day >> 9) + 80
        parts.tm_mon = Int32(day >> 5 & 15) - 1
        parts.tm_mday = Int32(day & 31)
        parts.tm_hour = Int32(time >> 11)
        parts.tm_min = Int32(time >> 5 & 63)
        parts.tm_sec = Int32(time & 31) * 2
        return Date(timeIntervalSince1970: TimeInterval(timegm(&parts)))
    }
}

extension [UInt8] {
    func uint16(_ position: Int) -> UInt16 {
        UInt16(self[position]) | UInt16(self[position + 1]) << 8
    }

    func uint32(_ position: Int) -> UInt32 {
        UInt32(uint16(position)) | UInt32(uint16(position + 2)) << 16
    }

    func uint64(_ position: Int) -> UInt64 {
        UInt64(uint32(position)) | UInt64(uint32(position + 4)) << 32
    }
}
