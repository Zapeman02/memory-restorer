import AVFoundation
import CoreLocation
import Photos
import SnapCore
import Testing
import UIKit
@testable import MemoryRestorer

private let smallExport = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../testdata/out/small").standardizedFileURL

@MainActor
@Test func savesDatesAndPlacesWithoutDuplicates() async throws {
    let zips = try FileManager.default.contentsOfDirectory(at: smallExport, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "zip" }
    let export = try await SnapExport(zips: zips)
    let memories = export.memories
    let albumName = "Test \(UUID())"

    // The first round stops halfway, as if the app was closed. The second one saves the rest.
    for round in [Array(memories.prefix(memories.count / 2)), memories] {
        let saver = try await LibrarySaver(albumName: albumName)
        for memory in round where await !saver.contains(memory.fileName) {
            try await saver.save(memory, from: export)
        }
    }

    let album = try #require(LibrarySaver.findAlbum(named: albumName))
    let assets = PHAsset.fetchAssets(in: album, options: nil)
    #expect(assets.count == memories.count)
    for index in 0..<assets.count {
        let asset = assets.object(at: index)
        let name = PHAssetResource.assetResources(for: asset).first?.originalFilename
        let memory = try #require(memories.first { $0.fileName == name })
        #expect(asset.creationDate == memory.date)
        #expect((asset.mediaType == .video) == (memory.kind == .video))
        #expect((asset.location == nil) == (memory.place == nil))
        if let place = memory.place, let location = asset.location {
            #expect(abs(location.coordinate.latitude - place.latitude) < 0.0001)
            #expect(abs(location.coordinate.longitude - place.longitude) < 0.0001)
        }
    }
}

@MainActor
@Test func findsPhotosSavedByHandAndTellsWhichHaveMore() async throws {
    let zips = try FileManager.default.contentsOfDirectory(at: smallExport, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "zip" }
    let export = try await SnapExport(zips: zips)
    let photos = export.memories.filter { $0.kind == .photo }
    let withPlace = photos.filter { $0.place != nil && $0.issues.isEmpty }
    let complete = withPlace[0], placeless = withPlace[1], wrongDate = withPlace[2]
    let captioned = try #require(photos.last { $0.overlay != nil && $0.place != nil && $0.id != placeless.id
        && $0.id != wrongDate.id && $0.date < Date(timeIntervalSince1970: 1_590_000_000) })

    let complete2 = try await saveByHand(complete, from: export, date: complete.date, place: complete.place)
    let placeless2 = try await saveByHand(placeless, from: export, date: placeless.date, place: nil)
    let wrongDate2 = try await saveByHand(wrongDate, from: export, date: .now, place: wrongDate.place)
    let captioned2 = try await saveByHand(captioned, from: export, date: captioned.date, place: captioned.place, withOverlay: false)

    let assets = [complete2, placeless2, wrongDate2, captioned2]
    let matches = try await DuplicateFinder().find(photos, in: export, among: assets)
    #expect(matches.count == 4)
    #expect(matches[complete.id] == .same(.init(assetID: complete2.localIdentifier, isReplaceable: true)))
    #expect(matches[placeless.id] == .lacksDetails(.init(assetID: placeless2.localIdentifier, isReplaceable: true), [.place]))
    #expect(matches[wrongDate.id] == .lacksDetails(.init(assetID: wrongDate2.localIdentifier, isReplaceable: true), [.date]))
    #expect(matches[captioned.id] == .lacksDetails(.init(assetID: captioned2.localIdentifier, isReplaceable: true), [.text]))
}

/// Recompressed and without a recognisable name, like a photo saved from Snapchat.
@MainActor
private func saveByHand(_ memory: Memory, from export: SnapExport, date: Date, place: Place?,
                        withOverlay: Bool = true) async throws -> PHAsset {
    let image = try await export.preview(memory, maxPixels: 1700, withOverlay: withOverlay)
    let jpeg = try #require(UIImage(cgImage: image).jpegData(compressionQuality: 0.5))
    let albumName = "By hand \(UUID())"
    try await LibrarySaver(albumName: albumName).save(jpeg, name: "IMG_1.jpg", date: date, place: place)
    let album = try #require(LibrarySaver.findAlbum(named: albumName))
    return try #require(PHAsset.fetchAssets(in: album, options: nil).firstObject)
}

@MainActor
@Test func findsVideosSavedByHand() async throws {
    let zips = try FileManager.default.contentsOfDirectory(at: smallExport, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "zip" }
    let export = try await SnapExport(zips: zips)
    let video = try #require(export.videos.first { $0.place != nil })
    let albumName = "By hand \(UUID())"
    try await LibrarySaver(albumName: albumName).save(video, from: export)
    let album = try #require(LibrarySaver.findAlbum(named: albumName))
    let asset = try #require(PHAsset.fetchAssets(in: album, options: nil).firstObject)

    let matches = try await DuplicateFinder().find(export.memories, in: export, among: [asset])
    #expect(matches.keys.map(\.self) == [video.id])
    #expect(matches[video.id] == .same(.init(assetID: asset.localIdentifier, isReplaceable: true)))

    // Videos that are only in iCloud are first compared by this picture.
    let poster = try #require(DuplicateFinder.smallPicture(of: asset))
    for other in export.videos {
        let print = try await export.fingerprint(of: other).finished
        #expect(print.mayBeVideo(startingWith: poster, length: asset.duration) == (other.id == video.id))
    }
}

@MainActor
@Test func prefersTheVideoWithSound() async throws {
    let zips = try FileManager.default.contentsOfDirectory(at: smallExport, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "zip" }
    let export = try await SnapExport(zips: zips)
    var video: Memory?
    for candidate in export.videos where video == nil {
        if try await export.fingerprint(of: candidate).finished.hasSound { video = candidate }
    }
    let memory = try #require(video)
    let file = URL.temporaryDirectory.appending(path: "\(UUID()).mp4")
    try await export.withFinishedVideo(memory) { original in
        let silent = AVMutableComposition()
        let asset = AVURLAsset(url: original)
        let source = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let track = try #require(silent.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
        try await track.insertTimeRange(source.load(.timeRange), of: source, at: .zero)
        track.preferredTransform = try await source.load(.preferredTransform)
        let session = try #require(AVAssetExportSession(asset: silent, presetName: AVAssetExportPresetPassthrough))
        // A track does not keep its file open, so the asset has to live until here.
        try await session.export(to: file, as: .mp4)
        withExtendedLifetime(asset) {}
    }
    let assetID = try #require(try addToPhotos(file, like: memory))
    let asset = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject)
    let matches = try await DuplicateFinder().find([memory], in: export, among: [asset])
    #expect(matches[memory.id] == .lacksDetails(.init(assetID: assetID, isReplaceable: true), [.sound]))
}

@MainActor
@Test func backsUpPhotosAndMemoriesOncePerYear() async throws {
    let zips = try FileManager.default.contentsOfDirectory(at: smallExport, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "zip" }
    let export = try await SnapExport(zips: zips)
    let photos = export.memories.filter { $0.kind == .photo }
    let memories = Array(photos.prefix(3)) + export.videos.prefix(1), other = photos[8]
    let asset = try await saveByHand(other, from: export, date: other.date, place: other.place)
    let items = memories.map(BackupItem.memory) + [.asset(asset)]
    let names = Set(items.map { item in
        "Snapchat \(Calendar.current.component(.year, from: item.date)) \(item.isVideo ? "videos" : "photos").zip"
    })

    let folder = URL.temporaryDirectory.appending(path: "\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let job = SaveJob()
    job.forgetFinishedZips(.snapchat)
    try await job.saveToZips(items, .snapchat, from: export, in: folder)
    #expect(job.saved == 5 && job.failed == 0)
    let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
    #expect(files == names)

    // The second time every year is done, so nothing is written.
    let again = SaveJob()
    try await again.saveToZips(items, .snapchat, from: export, in: folder)
    #expect(again.saved == 0 && again.skipped == 5)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == files.count)
    again.forgetFinishedZips(.snapchat)
}

/// Not on the main actor, since Photos makes the change on a thread of its own.
private nonisolated func addToPhotos(_ video: URL, like memory: Memory) throws -> String? {
    var id: String?
    try PHPhotoLibrary.shared().performChangesAndWait {
        let request = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: video)
        request?.creationDate = memory.date
        request?.location = memory.place.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        id = request?.placeholderForCreatedAsset?.localIdentifier
    }
    return id
}
