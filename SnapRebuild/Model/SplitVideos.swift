import SnapCore

/// What is known about videos that Snapchat had cut into pieces. Kept between launches.
struct SplitVideos: Codable {
    private(set) var checked: Set<Memory.ID> = []
    private(set) var joined: [[Memory.ID]] = []
    private(set) var unclear: [[Memory.ID]] = []
    /// Nil before the times were used.
    private var rules: Int?

    private static let currentRules = 1

    /// Those that were unclear with older rules and may be clear now.
    var outdated: [[Memory.ID]] { rules == Self.currentRules ? [] : unclear }

    mutating func finishUpdate() { rules = Self.currentRules }

    func isChecked(_ videos: [Memory]) -> Bool {
        videos.allSatisfy { checked.contains($0.id) }
    }

    mutating func record(_ groups: [ClipJoiner.Group], for videos: [Memory]) {
        let ids = Set(videos.map(\.id))
        forget(ids)
        checked.formUnion(ids)
        for group in groups {
            switch group {
            case .joined(let order): joined.append(order)
            case .unclear(let guess): unclear.append(guess)
            }
        }
    }

    /// The user's own answer. Nil keeps the clips as separate videos.
    mutating func resolve(_ clips: [Memory.ID], order: [Memory.ID]?) {
        forget(Set(clips))
        if let order { joined.append(order) }
    }

    /// Replaces the pieces with whole videos. A video with a missing piece is left in pieces.
    func apply(to memories: [Memory]) -> [Memory] {
        let videos = Dictionary(uniqueKeysWithValues: memories.filter { $0.kind == .video }.map { ($0.id, $0) })
        var whole: [Memory] = []
        for (groups, issues) in [(joined, []), (unclear, [Issue.clipOrderUnclear])] {
            for group in groups {
                let pieces = group.compactMap { videos[$0] }
                if pieces.count == group.count { whole.append(.joining(pieces, issues: issues)) }
            }
        }
        let used = Set(whole.flatMap(\.clips).map(\.id))
        return memories.filter { !used.contains($0.id) } + whole
    }

    private mutating func forget(_ ids: Set<Memory.ID>) {
        joined.removeAll { !ids.isDisjoint(with: $0) }
        unclear.removeAll { !ids.isDisjoint(with: $0) }
    }
}
