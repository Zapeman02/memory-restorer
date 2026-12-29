import CoreLocation
import Foundation

/// Pairs media files with history rows. The export has no shared ID, so the ZIP timestamp is the only link.
struct MemoryMatcher {
    struct Match {
        let date: Date
        let place: Place?
        let issue: Issue?
    }

    private static let window: TimeInterval = 2
    /// Places closer than this count as the same, in metres.
    private static let samePlace: CLLocationDistance = 20
    private let rows: [MediaKind: [HistoryRow]]

    init(rows: [HistoryRow]) {
        self.rows = Dictionary(grouping: rows.sorted { $0.date < $1.date }, by: \.kind)
    }

    /// The ZIP clock can be off by whole hours, so pick the shift that lines up the most files.
    func clockOffset(for files: [MediaFile]) -> TimeInterval {
        let offsets = (-14...14).sorted { abs($0) < abs($1) }.map { TimeInterval($0 * 3600) }
        var best = (offset: TimeInterval(0), hits: -1)
        for offset in offsets {
            let hits = files.count { !candidates(for: $0, offset: offset).isEmpty }
            if hits > best.hits { best = (offset, hits) }
        }
        return best.offset
    }

    func match(_ file: MediaFile, offset: TimeInterval) -> Match {
        let stamp = file.zipDate - offset
        let found = candidates(for: file, offset: offset)
        guard let nearest = found.min(by: { distance($0, stamp) < distance($1, stamp) }) else {
            return Match(date: file.day, place: nil, issue: .noHistoryRow)
        }
        let places = Set(found.map(\.place))
        guard places.count > 1, !areClose(places) else { return Match(date: nearest.date, place: nearest.place, issue: nil) }
        var suggestions: [Place] = []
        for case let place? in found.map(\.place) where !suggestions.contains(place) { suggestions.append(place) }
        return Match(date: nearest.date, place: nil, issue: .placeUnclear(suggestions))
    }

    private func areClose(_ places: Set<Place?>) -> Bool {
        let known = places.compactMap { $0.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) } }
        guard known.count == places.count else { return false }
        return known.allSatisfy { place in known.allSatisfy { $0.distance(from: place) < Self.samePlace } }
    }

    private func distance(_ row: HistoryRow, _ stamp: Date) -> TimeInterval {
        abs(row.date.timeIntervalSince(stamp))
    }

    private func candidates(for file: MediaFile, offset: TimeInterval) -> ArraySlice<HistoryRow> {
        guard let rows = rows[file.kind] else { return [] }
        let stamp = file.zipDate - offset
        var low = 0, high = rows.count
        while low < high {
            let middle = (low + high) / 2
            if rows[middle].date < stamp - Self.window { low = middle + 1 } else { high = middle }
        }
        return rows[low...].prefix { $0.date <= stamp + Self.window }
    }
}
