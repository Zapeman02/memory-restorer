import SnapCore
import UIKit

/// Finds photos that may be worth removing. Everything is done on the phone, and nothing is removed by itself.
@Observable
@MainActor
final class Suggestions {
    /// Between 0 and 1 while looking.
    private(set) var share: Double?
    private(set) var found: [String: PhotoSuggestion] = [:]
    /// Photos that have not been looked at.
    private(set) var unchecked = 0

    @ObservationIgnored private var reviews: Stored<[String: PhotoReview]>
    @ObservationIgnored private var search: Task<Void, Never>?

    init(_ name: String) { reviews = Stored(name, default: [:]) }

    /// The photos that are left, oldest first.
    func update(for ids: [String]) {
        found = PhotoReview.suggestions(among: ids, in: reviews.value)
        unchecked = ids.count { reviews.value[$0] == nil }
    }

    func find<Source: SwipeSource>(in source: Source) {
        guard search == nil else { return }
        search = Task {
            await look(through: source)
            share = nil
            search = nil
            source.updateSuggestions()
        }
    }

    func stop() { search?.cancel() }

    private func look<Source: SwipeSource>(through source: Source) async {
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        let photos = source.reviewable
        var reviewer = PhotoReviewer()
        var found: [String: PhotoReview] = [:]
        // Saved now and then, since writing the file for every photo is slow.
        func save() {
            reviews.value.merge(found) { _, new in new }
            found = [:]
        }
        defer { save() }
        let needed = needed(among: photos)
        for (index, photo) in photos.enumerated() {
            guard !Task.isCancelled else { return }
            share = Double(index) / Double(photos.count)
            guard needed.contains(photo.id), let picture = await source.picture(of: photo),
                  let review = try? await reviewer.review(picture, id: photo.id, date: photo.date) else { continue }
            if reviews.value[photo.id] == nil { found[photo.id] = review }
            if found.count >= 100 { save() }
        }
    }

    /// The new photos, and those before them that they are compared with.
    private func needed(among photos: [some SwipeItem]) -> Set<String> {
        var needed: Set<String> = [], nextNew: Date?
        for photo in photos.reversed() {
            if reviews.value[photo.id] == nil { nextNew = photo.date }
            if let nextNew, nextNew.timeIntervalSince(photo.date) <= PhotoReviewer.maxSecondsForCopies { needed.insert(photo.id) }
        }
        return needed
    }
}
