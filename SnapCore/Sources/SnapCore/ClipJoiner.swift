import AVFoundation

/// Snapchat cuts older videos into ten second clips without saying which belong together.
/// Clips are joined when the last frame of one continues in the first frame of the next, in the order they were taken.
/// When several clips look alike, the times decide, as long as they follow each other without a gap.
public enum ClipJoiner {
    public enum Group: Equatable, Sendable {
        case joined([Memory.ID])
        /// They seem to belong together, but the order cannot be told. For example when nothing moves.
        case unclear([Memory.ID])
    }

    public struct ClipInfo: Sendable {
        let id: Memory.ID
        let date: Date
        let duration: Double
        let size: CGSize
        let created: Date
        let first: Fingerprint
        let last: Fingerprint
    }

    private struct Seam {
        let from: Int
        let to: Int
        let difference: Double
    }

    private static let maxGap: TimeInterval = 12
    private static let fullClip = 9.4...10.7
    private static let maxDifference = 10.0
    private static let maxTimeError: TimeInterval = 2

    /// Videos taken close enough in time to be worth opening.
    public static func candidates(among videos: [Memory]) -> [[Memory]] {
        let dated = videos.filter { $0.kind == .video && !$0.issues.contains(.noHistoryRow) }.sorted { $0.date < $1.date }
        var groups: [[Memory]] = []
        for video in dated {
            if let last = groups.last?.last, video.date.timeIntervalSince(last.date) <= maxGap {
                groups[groups.count - 1].append(video)
            } else {
                groups.append([video])
            }
        }
        return groups.filter { $0.count > 1 }
    }

    public static func info(of video: Memory, in file: URL) async throws -> ClipInfo {
        let asset = AVURLAsset(url: file)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw VideoRenderer.Failure.noVideo }
        let (range, rate) = try await track.load(.timeRange, .nominalFrameRate)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 256, height: 256)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let halfFrame = CMTime(seconds: 0.5 / Double(max(rate, 1)), preferredTimescale: 60_000)
        let first = try await generator.image(at: range.start + halfFrame).image
        let last = try await generator.image(at: range.end - halfFrame).image
        let created = try await asset.load(.creationDate)?.load(.dateValue)
        guard let firstPrint = Fingerprint(first, minContrast: 0), let lastPrint = Fingerprint(last, minContrast: 0)
        else { throw VideoRenderer.Failure.noVideo }
        return ClipInfo(id: video.id, date: video.date, duration: range.duration.seconds, size: CGSize(width: first.width, height: first.height),
                        created: created ?? .distantPast, first: firstPrint, last: lastPrint)
    }

    /// Clips that are not in any group are videos of their own.
    public static func groups(_ clips: [ClipInfo]) -> [Group] {
        var seams: [Seam] = []
        for from in clips.indices where fullClip.contains(clips[from].duration) {
            for to in clips.indices where to != from && clips[to].size == clips[from].size {
                let difference = clips[from].last.difference(to: clips[to].first)
                if difference <= maxDifference { seams.append(Seam(from: from, to: to, difference: difference)) }
            }
        }
        return components(of: seams).flatMap { members -> [Group] in
            let own = seams.filter { members.contains($0.from) }
            let byTime = members.sorted {
                (clips[$0].date, clips[$0].created, clips[$0].id) < (clips[$1].date, clips[$1].created, clips[$1].id)
            }
            if let order = order(members, own), zip(order, order.dropFirst()).allSatisfy({ clips[$0].date <= clips[$1].date }) {
                return [.joined(order.map { clips[$0].id })]
            }
            guard let videos = videos(byTime, clips, own) else { return [.unclear(byTime.map { clips[$0].id })] }
            return videos.filter { $0.count > 1 }.map { .joined($0.map { clips[$0].id }) }
        }
    }

    /// Clips that look alike, divided into videos by their times. Nil when the times do not settle it.
    private static func videos(_ byTime: [Int], _ clips: [ClipInfo], _ seams: [Seam]) -> [[Int]]? {
        var videos = [[byTime[0]]]
        for (from, to) in zip(byTime, byTime.dropFirst()) {
            let gap = clips[to].date.timeIntervalSince(clips[from].date)
            guard gap > 0 else { return nil }
            // Only the last clip of a video is shorter than the others.
            guard fullClip.contains(clips[from].duration) else {
                videos.append([to])
                continue
            }
            // The time can be when a clip started or when it ended.
            let isNext = [from, to].contains { abs(gap - clips[$0].duration) <= maxTimeError }
            guard isNext, seams.contains(where: { $0.from == from && $0.to == to }) else { return nil }
            videos[videos.count - 1].append(to)
        }
        return videos
    }

    /// The only order in which every seam is clearly the best one, or nil.
    private static func order(_ members: Set<Int>, _ seams: [Seam]) -> [Int]? {
        var next: [Int: Seam] = [:], previous: [Int: Seam] = [:]
        for seam in seams.sorted(by: { $0.difference < $1.difference }) where next[seam.from] == nil && previous[seam.to] == nil {
            next[seam.from] = seam
            previous[seam.to] = seam
        }
        // A video that ends where it started also gets a seam from its end to its start.
        if next.count == members.count, let weakest = next.values.max(by: { $0.difference < $1.difference }) {
            next[weakest.from] = nil
            previous[weakest.to] = nil
        }
        let starts = members.filter { previous[$0] == nil }
        guard starts.count == 1, let start = starts.first, next.count == members.count - 1 else { return nil }
        for seam in next.values {
            let rivals = seams.filter { ($0.from == seam.from) != ($0.to == seam.to) }
            guard rivals.allSatisfy({ $0.difference >= max(seam.difference * 2, seam.difference + 3) }) else { return nil }
        }
        var order = [start]
        while let seam = next[order[order.count - 1]] { order.append(seam.to) }
        return order.count == members.count ? order : nil
    }

    private static func components(of seams: [Seam]) -> [Set<Int>] {
        var components: [Set<Int>] = []
        for seam in seams {
            let touching = components.filter { $0.contains(seam.from) || $0.contains(seam.to) }
            components.removeAll { touching.contains($0) }
            components.append(touching.reduce(into: [seam.from, seam.to]) { $0.formUnion($1) })
        }
        return components
    }
}
