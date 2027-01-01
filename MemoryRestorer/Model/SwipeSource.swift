import SnapCore
import SwiftUI

enum Decision: String, Codable { case keep, remove, maybe }

protocol SwipeItem: Identifiable where ID == String {
    var date: Date { get }
    var kind: MediaKind { get }
    var size: Int64 { get }
}

extension Memory: SwipeItem {}

/// Something to swipe through: the memories from Snapchat, or everything else in Photos.
@MainActor
protocol SwipeSource: AnyObject, Observable {
    associatedtype Item: SwipeItem
    associatedtype Card: View
    associatedtype Small: View

    var removed: [Item] { get }
    /// What has been deleted for good.
    var removalHistory: RemovalHistory { get }
    static var sizeTitle: LocalizedStringKey { get }
    var maybe: [Item] { get }
    var timeline: Timeline? { get }

    /// Items without a decision, oldest first. Nil means both photos and videos.
    func undecided(_ kind: MediaKind?, from start: Date, through end: Date) -> [Item]
    func decision(on item: Item) -> Decision?
    /// Nil forgets the decision. Call `arrange` when done, since it is too slow for every swipe.
    func decide(_ item: Item, _ decision: Decision?)
    func arrange()

    var suggestions: Suggestions { get }
    /// The photos that are not removed, oldest first.
    var reviewable: [Item] { get }
    /// A small version, or nil when there is none.
    func picture(of item: Item) async -> ReviewPicture?

    func card(_ item: Item, isActive: Bool) -> Card
    func thumbnail(_ item: Item) -> Small
}

extension SwipeSource {
    var allRemoved: RemovalHistory { removalHistory.adding(removed) }

    func updateSuggestions() { suggestions.update(for: reviewable.map(\.id)) }
}

/// The dates there is something to choose from.
struct Timeline {
    let bounds: ClosedRange<Date>
    /// Newest first, and only those with something in them.
    let years: [DateInterval]

    /// Nil when there is nothing.
    init?(sortedDates dates: [Date]) {
        guard let first = dates.first, let last = dates.last else { return nil }
        bounds = first...last
        var years: [DateInterval] = [], index = 0
        while index < dates.count, let year = Calendar.current.dateInterval(of: .year, for: dates[index]) {
            years.insert(year, at: 0)
            index = dates[index...].firstIndex { $0 >= year.end } ?? dates.count
        }
        self.years = years
    }
}
