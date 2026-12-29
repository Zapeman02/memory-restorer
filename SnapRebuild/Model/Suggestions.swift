import SnapCore
import UIKit

/// Finds photos that may be worth removing. Everything is done on the phone, and nothing is removed by itself.
@Observable
@MainActor
final class Suggestions {
    /// Between 0 and 1 while looking.
    private(set) var share: Double?
    private(set) var flaws: [String: PhotoFlaw] = [:]
    /// Photos that have not been looked at.
    private(set) var unchecked = 0

    @ObservationIgnored private var reviews: Stored<[String: PhotoReview]>
    @ObservationIgnored private var search: Task<Void, Never>?

    init(_ name: String) { reviews = Stored(name, default: [:]) }

    /// The photos that are left, oldest first.
    func update(for ids: [String]) {
        flaws = PhotoReview.flaws(of: ids, in: reviews.value)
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
        for (index, photo) in photos.enumerated() {
            guard !Task.isCancelled else { return }
            share = Double(index) / Double(photos.count)
            let isNew = reviews.value[photo.id] == nil
            // The one before a new photo is needed for comparing them.
            let isBeforeNew = index + 1 < photos.count && reviews.value[photos[index + 1].id] == nil
            guard isNew || isBeforeNew, let picture = await source.picture(of: photo),
                  let review = try? await reviewer.review(picture, id: photo.id, date: photo.date) else { continue }
            if isNew { found[photo.id] = review }
            if found.count >= 100 { save() }
        }
    }
}
