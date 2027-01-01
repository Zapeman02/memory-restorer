import Observation
import SnapCore

/// Counts what was removed, also after it has been deleted for good.
struct RemovalHistory: Codable {
    private struct Entry: Codable {
        let isVideo: Bool
        let size: Int64
    }

    private var entries: [String: Entry] = [:]

    init(_ items: [some SwipeItem] = [Memory]()) { add(items) }

    mutating func add(_ items: [some SwipeItem]) {
        for item in items { entries[item.id] = Entry(isVideo: item.kind == .video, size: item.size) }
    }

    /// For something that was put back.
    mutating func forget(_ id: String) { entries[id] = nil }

    func contains(_ id: String) -> Bool { entries[id] != nil }

    /// Nothing is counted twice, since items keep their id.
    func adding(_ items: [some SwipeItem]) -> RemovalHistory {
        var all = self
        all.add(items)
        return all
    }

    var isEmpty: Bool { entries.isEmpty }
    var photos: Int { entries.values.count { !$0.isVideo } }
    var videos: Int { entries.values.count { $0.isVideo } }
    var size: Int64 { entries.values.reduce(0) { $0 + $1.size } }
}

/// What has been deleted from Photos. Shared, since the total is also shown outside the clean up.
@Observable
@MainActor
final class PhotoRemovals {
    static let shared = PhotoRemovals()

    private var stored = Stored("photoRemovals", default: RemovalHistory())
    var history: RemovalHistory {
        get { stored.value }
        set { stored.value = newValue }
    }

    private init() {}
}
