import Foundation

public struct Place: Codable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public enum MediaKind: Sendable {
    case photo, video
}

/// Points at one file, inside one of the export's ZIPs or on its own.
public struct MediaReference: Hashable, Sendable {
    enum Source: Hashable {
        case zip(Int, path: String)
        case file(URL)
    }

    let source: Source
    public let size: Int64
    let checksum: UInt32

    init(source: Source, size: Int64, checksum: UInt32 = 0) {
        self.source = source
        self.size = size
        self.checksum = checksum
    }

    public init(file: URL) {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        self.init(source: .file(file), size: Int64(size))
    }
}

/// A photo, or a video or part of one, with the text that belongs on it.
public struct Clip: Identifiable, Hashable, Sendable {
    public let id: String
    public let main: MediaReference
    public let overlay: MediaReference?

    public init(id: String, main: MediaReference, overlay: MediaReference?) {
        self.id = id
        self.main = main
        self.overlay = overlay
    }
}

public enum Issue: Codable, Hashable, Sendable {
    /// Only the day is known, from the file name.
    case noHistoryRow
    case placeUnclear([Place])
    case overlayUnreadable
    case clipOrderUnclear
}

public struct Memory: Identifiable, Hashable, Sendable {
    public let kind: MediaKind
    /// More than one for a video that Snapchat had cut into pieces.
    public let clips: [Clip]
    public var date: Date
    public var place: Place?
    public var issues: [Issue]

    public init(kind: MediaKind, clips: [Clip], date: Date, place: Place?, issues: [Issue]) {
        precondition(!clips.isEmpty)
        self.kind = kind
        self.clips = clips
        self.date = date
        self.place = place
        self.issues = issues
    }

    /// A video that has been moved out of its ZIP.
    public init(storedVideo id: String, file: URL, overlay: URL?, date: Date, place: Place?,
                issues: [Issue] = []) {
        let clip = Clip(id: id, main: MediaReference(file: file), overlay: overlay.map { MediaReference(file: $0) })
        self.init(kind: .video, clips: [clip], date: date, place: place, issues: issues)
    }

    public var id: String { clips[0].id }
    public var main: MediaReference { clips[0].main }
    public var overlay: MediaReference? { clips[0].overlay }
    public var hasOverlay: Bool { clips.contains { $0.overlay != nil } }
    public var size: Int64 { clips.reduce(0) { $0 + $1.main.size + ($1.overlay?.size ?? 0) } }

    public var withoutText: Memory {
        Memory(kind: kind, clips: clips.map { Clip(id: $0.id, main: $0.main, overlay: nil) }, date: date, place: place, issues: issues)
    }

    /// One video out of several, in the given order.
    public static func joining(_ videos: [Memory], issues: [Issue] = []) -> Memory {
        let earliest = videos.min { $0.date < $1.date } ?? videos[0]
        return Memory(kind: .video, clips: videos.flatMap(\.clips), date: earliest.date, place: earliest.place,
                      issues: earliest.issues + issues)
    }
}

struct HistoryRow: Sendable {
    let date: Date
    let kind: MediaKind
    let place: Place?
}

struct MediaFile: Sendable {
    let stem: String
    let day: Date
    let kind: MediaKind
    let zipDate: Date
    let main: MediaReference
}
