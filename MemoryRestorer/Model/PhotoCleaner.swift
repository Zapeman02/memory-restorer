import Photos
import SnapCore
import SwiftUI

struct PhotoItem: SwipeItem {
    let asset: PHAsset
    let date: Date

    var id: String { asset.localIdentifier }
    var kind: MediaKind { asset.mediaType == .video ? .video : .photo }
    var size: Int64 { BackupItem.asset(asset).estimatedSize }
}

/// Lets the user go through everything in Photos except what this app saved there. Nothing is deleted until the user asks.
@Observable
@MainActor
final class PhotoCleaner: SwipeSource {
    enum State { case loading, noAccess, ready }

    private(set) var state = State.loading
    private(set) var removed: [PhotoItem] = []
    private(set) var maybe: [PhotoItem] = []
    private(set) var timeline: Timeline?
    private var undecided: [PhotoItem] = []

    static var sizeTitle: LocalizedStringKey { "Size, about" }

    let suggestions = Suggestions("photoReviews")
    var removalHistory: RemovalHistory { PhotoRemovals.shared.history }

    /// Oldest first.
    @ObservationIgnored private var items: [PhotoItem] = []
    @ObservationIgnored private var decisions = Stored<[String: Decision]>("photoDecisions", default: [:])

    func load() async {
        guard await PHPhotoLibrary.requestAuthorization(for: .readWrite) == .authorized else { return state = .noAccess }
        items = await Self.fetch()
        arrange()
        state = .ready
    }

    private nonisolated static func fetch() async -> [PhotoItem] {
        var own: Set<String> = []
        if let album = LibrarySaver.findAlbum(named: LibrarySaver.albumName) {
            PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in own.insert(asset.localIdentifier) }
        }
        return LibrarySaver.allAssets()
            .filter { !own.contains($0.localIdentifier) && $0.mediaType != .audio }
            .map { PhotoItem(asset: $0, date: $0.creationDate ?? $0.modificationDate ?? .distantPast) }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    func arrange() {
        removed = items.filter { decisions.value[$0.id] == .remove }.reversed()
        maybe = items.filter { decisions.value[$0.id] == .maybe }
        undecided = items.filter { decisions.value[$0.id] == nil }
        timeline = Timeline(sortedDates: items.map(\.date))
    }

    func undecided(_ kind: MediaKind?, from start: Date, through end: Date) -> [PhotoItem] {
        undecided.filter { (kind == nil || $0.kind == kind) && $0.date >= start && $0.date <= end }
    }

    func decision(on item: PhotoItem) -> Decision? { decisions.value[item.id] }

    func decide(_ item: PhotoItem, _ decision: Decision?) { decisions.value[item.id] = decision }

    /// iOS asks the user first. Returns false if the user said no.
    func deleteRemoved() async -> Bool {
        let ids = removed.map(\.id)
        // The sizes are only known while the photos are there.
        let updated = allRemoved
        guard (try? await LibrarySaver.delete(ids)) != nil else { return false }
        PhotoRemovals.shared.history = updated
        let deleted = Set(ids)
        items.removeAll { deleted.contains($0.id) }
        decisions.value = decisions.value.filter { !deleted.contains($0.key) }
        arrange()
        return true
    }

    var reviewable: [PhotoItem] { items.filter { $0.kind == .photo && decisions.value[$0.id] != .remove } }

    func picture(of item: PhotoItem) async -> ReviewPicture? {
        await PhotoPicture.small(item.asset, maxPixels: 480)?.cgImage.map { ReviewPicture(shown: $0) }
    }

    func card(_ item: PhotoItem, isActive: Bool) -> some View { PhotoCard(item: item, isActive: isActive) }
    func thumbnail(_ item: PhotoItem) -> some View { PhotoThumbnail(item: item) }
}
