import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
@testable import SnapCore

private let testdata = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../../../testdata").standardizedFileURL
private let smallExport = testdata.appending(path: "out/small")

private struct Expected: Decodable {
    let `case`: String
    let status: String
    let date: String
    let location: [Double]?
    let overlay: String?
}

private func zips(in folder: URL) throws -> [URL] {
    try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "zip" }
}

private func expected(in folder: URL) throws -> [String: Expected] {
    let answers = try JSONDecoder().decode([String: Expected].self,
                                           from: Data(contentsOf: folder.appending(path: "expected.json")))
    return Dictionary(uniqueKeysWithValues: answers.map { ($0.key.replacing(/-main\.\w+$/, with: ""), $0.value) })
}

private func verify(_ folder: URL) async throws {
    let export = try await SnapExport(zips: zips(in: folder))
    let answers = try expected(in: folder)
    #expect(export.memories.count == answers.count)
    #expect(export.missingParts.isEmpty)
    #expect(export.unknownFiles == 0)
    for memory in export.memories {
        let answer = try #require(answers[memory.id])
        let label = Comment(rawValue: answer.case)
        var status = "matched"
        for issue in memory.issues {
            if case .noHistoryRow = issue { status = "no-row" }
            if case .placeUnclear = issue { status = "place-unclear" }
        }
        #expect(status == answer.status, label)
        #expect(memory.date.formatted(.iso8601).hasPrefix(answer.date.prefix(19).replacing(" ", with: "T")), label)
        #expect(memory.place == answer.location.map { Place(latitude: $0[0], longitude: $0[1]) }, label)
        #expect(memory.issues.contains(.overlayUnreadable) == (answer.overlay == "broken"), label)
    }
}

private func properties(of jpeg: Data) throws -> [CFString: Any] {
    let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
    return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
}

@Test func matchesEveryTestCase() async throws {
    try await verify(smallExport)
}

/// Extra exports made by check.sh: a shifted ZIP clock and a large one.
@Test(arguments: ["shifted", "large"])
func matchesGeneratedExport(name: String) async throws {
    let folder = testdata.appending(path: "out/\(name)")
    guard FileManager.default.fileExists(atPath: folder.path) else { return }
    let clock = ContinuousClock()
    let elapsed = try await clock.measure { try await verify(folder) }
    print("\(name): \(elapsed)")
}

@Test func reportsMissingFirstZip() async throws {
    let second = try zips(in: smallExport).filter { $0.lastPathComponent.hasSuffix("-2.zip") }
    await #expect(throws: ExportError.missingHistory) { try await SnapExport(zips: second) }
}

@Test func opensLaterZipWithSavedHistory() async throws {
    let all = try await SnapExport(zips: zips(in: smallExport))
    let second = try zips(in: smallExport).filter { $0.lastPathComponent.hasSuffix("-2.zip") }
    let alone = try await SnapExport(zips: second, savedHistory: all.history)
    #expect(!alone.memories.isEmpty)
    #expect(alone.rowsWithoutFile > 0)
    for memory in alone.memories {
        let same = try #require(all.memories.first { $0.id == memory.id })
        #expect(memory.date == same.date)
        #expect(memory.place == same.place)
    }
}

/// The ZIPs of the first export are deleted by then, but its history is still saved.
@Test func newExportUsesItsOwnHistory() async throws {
    let first = try await SnapExport(zips: zips(in: testdata.appending(path: "out/large")))
    let second = try await SnapExport(zips: zips(in: smallExport), savedHistory: first.history)
    let alone = try await SnapExport(zips: zips(in: smallExport))
    #expect(second.history == alone.history)
    #expect(second.memories.map(\.date) == alone.memories.map(\.date))
    let newest = try #require(second.history.flatMap(SnapExport.newestDate))
    #expect(newest >= second.memories.map(\.date).max()!)
}

@Test func unfinishedDownloadDoesNotStopTheOthers() async throws {
    let good = try zips(in: smallExport)
    let half = FileManager.default.temporaryDirectory.appending(path: "mydata~1700000000000-9.zip")
    defer { try? FileManager.default.removeItem(at: half) }
    let data = try Data(contentsOf: good[0])
    try data.prefix(data.count / 2).write(to: half)

    let export = try await SnapExport(zips: [half] + good)
    #expect(export.failedZips == [half])
    #expect(export.zips == good)
    #expect(try await export.memories.count == expected(in: smallExport).count)
    await #expect(throws: ExportError.unreadable) { try await SnapExport(zips: [half]) }
}

@Test func findsGapsInZipSeries() {
    #expect(SnapExport.missingParts(in: ["mydata~1.zip", "mydata~1-2.zip", "mydata~1-4.zip"]) == [3])
    #expect(SnapExport.missingParts(in: ["mydata~1700000000000.zip"]) == [])
}

@Test func rendersEveryPhotoWithDateAndPlace() async throws {
    let export = try await SnapExport(zips: zips(in: smallExport))
    let answers = try expected(in: smallExport)
    let stockholm = try #require(TimeZone(identifier: "Europe/Stockholm"))
    let output = testdata.appending(path: "out/rendered")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

    for memory in export.memories where memory.kind == .photo {
        let label = Comment(rawValue: answers[memory.id]?.case ?? memory.id)
        let photo = try await export.data(for: memory.main)
        var overlay: Data?
        if let reference = memory.overlay { overlay = try await export.data(for: reference) }
        let jpeg = try PhotoRenderer.render(photo: photo, overlay: overlay, date: memory.date,
                                            place: memory.place, timeZone: stockholm)
        try jpeg.write(to: output.appending(path: "\(memory.id).jpg"))

        let tags = try properties(of: jpeg)
        #expect(tags[kCGImagePropertyPixelWidth] as? Int == 960, label)
        #expect(tags[kCGImagePropertyPixelHeight] as? Int == 1700, label)
        let exif = try #require(tags[kCGImagePropertyExifDictionary] as? [CFString: Any], label)
        let local = try #require(exif[kCGImagePropertyExifDateTimeOriginal] as? String, label)
        let offset = try #require(exif[kCGImagePropertyExifOffsetTimeOriginal] as? String, label)
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
        #expect(parser.date(from: local + offset) == memory.date, label)

        let gps = tags[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        if let place = memory.place {
            let sign: (CFString, String) -> Double = { gps?[$0] as? String == $1 ? -1 : 1 }
            let latitude = try #require(gps?[kCGImagePropertyGPSLatitude] as? Double, label)
            let longitude = try #require(gps?[kCGImagePropertyGPSLongitude] as? Double, label)
            #expect(abs(latitude * sign(kCGImagePropertyGPSLatitudeRef, "S") - place.latitude) < 0.0001, label)
            #expect(abs(longitude * sign(kCGImagePropertyGPSLongitudeRef, "W") - place.longitude) < 0.0001, label)
        } else {
            #expect(gps?[kCGImagePropertyGPSLatitude] == nil, label)
        }
    }
}

@Test func westernAndSouthernPlacesKeepTheirSign() async throws {
    let export = try await SnapExport(zips: zips(in: smallExport))
    let photo = try await export.data(for: try #require(export.memories.first { $0.kind == .photo }).main)
    let jpeg = try PhotoRenderer.render(photo: photo, overlay: nil, date: .now,
                                        place: Place(latitude: -33.86, longitude: -70.5))
    let gps = try #require(properties(of: jpeg)[kCGImagePropertyGPSDictionary] as? [CFString: Any])
    #expect(gps[kCGImagePropertyGPSLatitudeRef] as? String == "S")
    #expect(gps[kCGImagePropertyGPSLongitudeRef] as? String == "W")
}

@Test func overlayCoversPhotoAndStaysCentred() {
    let rect = PhotoRenderer.fill(CGSize(width: 828, height: 1548), over: CGSize(width: 960, height: 1700))
    #expect(rect.width == 960)
    #expect(rect.height >= 1700)
    #expect(abs(rect.midY - 850) < 0.001)
}

@Test func exportedZipKeepsNamesDatesAndContent() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).zip")
    defer { try? FileManager.default.removeItem(at: url) }
    let date = try #require(MemoryHistory.utcDate("2024-03-16 11:00:02"))
    let content = Data((0..<600_000).map { UInt8($0 % 251) })
    try await ZipExporter(url: url).add(content, name: "photo.jpg", date: date)

    let zip = try ZipSource(url: url)
    let item = try #require(await zip.items.first)
    #expect(item.path == "photo.jpg")
    #expect(item.modified == date)
    #expect(try await zip.data(at: "photo.jpg") == content)
}

@Test func fingerprintSurvivesRecompressionButTellsPhotosApart() async throws {
    let export = try await SnapExport(zips: zips(in: smallExport))
    let photos = export.memories.filter { $0.kind == .photo }
    var originals: [MediaFingerprint] = [], copies: [MediaFingerprint] = []
    for memory in photos {
        originals.append(try await export.fingerprint(of: memory).finished)
        let small = try await export.preview(memory, maxPixels: 700)
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, small, [kCGImageDestinationLossyCompressionQuality: 0.4] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        copies.append(MediaFingerprint(photo: try PhotoRenderer.preview(photo: output as Data, overlay: nil, maxPixels: 256)))
    }
    for (first, original) in originals.enumerated() {
        for (second, copy) in copies.enumerated() {
            #expect((original.distance(to: copy) != nil) == (first == second), "\(photos[first].id) \(photos[second].id)")
        }
    }
}

private struct ExpectedSplit: Decodable {
    let joined: [[String]]
    let unclear: [[String]]
}

private func openSplitExport() async throws -> (SnapExport, ExpectedSplit) {
    let folder = testdata.appending(path: "out/split")
    let expected = try JSONDecoder().decode(ExpectedSplit.self, from: Data(contentsOf: folder.appending(path: "expected.json")))
    return (try await SnapExport(zips: zips(in: folder)), expected)
}

@Test func joinsCutVideosOnlyWhenTheOrderIsClear() async throws {
    let (export, expected) = try await openSplitExport()
    let candidates = ClipJoiner.candidates(among: export.videos)
    #expect(candidates.map(\.count) == [3, 3, 6, 2])
    var joined: [[String]] = [], unclear: [Set<String>] = []
    for candidate in candidates {
        for group in try await export.findSplitVideos(among: candidate) {
            switch group {
            case .joined(let ids): joined.append(ids)
            case .unclear(let ids): unclear.append(Set(ids))
            }
        }
    }
    // The first clip is there twice, so either copy will do.
    #expect(joined.map { $0.map { String($0.dropLast()) } } == expected.joined.map { $0.map { String($0.dropLast()) } })
    #expect(unclear == expected.unclear.map(Set.init))
}

@Test func joinedVideoKeepsLengthTextDateAndPlace() async throws {
    let (export, expected) = try await openSplitExport()
    let clips = expected.joined[0].compactMap { id in export.videos.first { $0.id.dropLast() == id.dropLast() } }
    let video = Memory.joining(clips)
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mp4")
    defer { try? FileManager.default.removeItem(at: file) }
    try await export.writeFinishedVideo(video, to: file)
    try await checkVideo(file, of: video, seconds: 24, size: CGSize(width: 540, height: 960))

    // The caption bar darkens the middle of the picture.
    let output = testdata.appending(path: "out/rendered")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: output.appending(path: "joined.mp4"))
    try FileManager.default.copyItem(at: file, to: output.appending(path: "joined.mp4"))
}

@Test func videosKeepTheirShapeWithAndWithoutText() async throws {
    let export = try await SnapExport(zips: zips(in: smallExport))
    #expect(export.videos.count == 3)
    let output = testdata.appending(path: "out/rendered")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    for video in export.videos {
        let file = output.appending(path: "\(video.id).mp4")
        try await export.writeFinishedVideo(video, to: file)
        try await checkVideo(file, of: video, seconds: 3, size: CGSize(width: 960, height: 1700))
    }
}

private func checkVideo(_ file: URL, of memory: Memory, seconds: Double, size: CGSize) async throws {
    let asset = AVURLAsset(url: file)
    #expect(abs(try await asset.load(.duration).seconds - seconds) < 0.2)
    let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
    #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
    let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
    let shown = natural.applying(transform)
    #expect(CGSize(width: abs(shown.width), height: abs(shown.height)) == size)
    let created = try #require(try await asset.load(.creationDate)?.load(.dateValue))
    #expect(abs(created.timeIntervalSince(memory.date)) < 1)
    let items = try await asset.load(.metadata)
    let location = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierLocation).first
        ?? items.first { $0.commonKey == .commonKeyLocation }
    let text = try await location?.load(.stringValue)
    #expect((text != nil) == (memory.place != nil), "\(items.map { String(describing: $0.identifier) })")
}

@Test func storedVideosWorkWithoutZips() async throws {
    let export = try await SnapExport(zips: zips(in: smallExport))
    let video = try #require(export.videos.first)
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mp4")
    defer { try? FileManager.default.removeItem(at: file) }
    try await export.extract(video.main, to: file)
    let stored = Memory(storedVideo: video.id, file: file, overlay: nil, date: video.date, place: video.place)
    let alone = try await SnapExport(zips: [], stored: [stored])
    #expect(alone.memories == [stored])
    let together = try await SnapExport(zips: zips(in: smallExport), stored: [stored])
    #expect(together.memories.count == export.memories.count)
}

@Test func recognisesTheSameVideoAfterRecompression() async throws {
    let small = try await SnapExport(zips: zips(in: smallExport))
    let (split, _) = try await openSplitExport()
    let memories = [(small, small.videos), (split, split.videos.filter { $0.date > Date(timeIntervalSince1970: 1_570_000_000) })]
    var prints: [MemoryFingerprint] = [], copies: [MediaFingerprint] = []
    for (export, videos) in memories {
        for video in videos {
            prints.append(try await export.fingerprint(of: video))
            copies.append(try await recompressed(video, from: export))
        }
    }
    #expect(prints.count == 5)
    for (own, print) in prints.enumerated() {
        for (other, copy) in copies.enumerated() {
            #expect((print.finished.distance(to: copy) != nil) == (own == other), "\(own) and \(other)")
        }
    }
    // Saved without its text, it is still the same video.
    let captioned = try #require(small.videos.firstIndex { $0.hasOverlay })
    let plain = try await recompressed(small.videos[captioned], from: small, withOverlay: false)
    #expect(prints[captioned].withoutOverlay?.distance(to: plain) != nil)
}

/// Smaller and with lower quality, like a video saved from Snapchat.
private func recompressed(_ memory: Memory, from export: SnapExport, withOverlay: Bool = true) async throws -> MediaFingerprint {
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mp4")
    defer { try? FileManager.default.removeItem(at: file) }
    return try await export.withFiles(of: memory) { files in
        let video = try await export.prepareVideo(memory, files: files, withOverlay: withOverlay)
        let session = try #require(AVAssetExportSession(asset: video.asset, presetName: AVAssetExportPresetMediumQuality))
        session.videoComposition = video.videoComposition
        try await session.export(to: file, as: .mp4)
        return try await MediaFingerprint(video: AVURLAsset(url: file))
    }
}

@Test func splitZipKeepsEverythingAndReplacesNothing() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let date = Date(timeIntervalSince1970: 1_600_000_000)
    let photo = folder.appending(path: "0.heic"), video = folder.appending(path: "1.mov")
    try Data(repeating: 1, count: 600).write(to: photo)
    try Data(repeating: 2, count: 300).write(to: video)

    func write(_ maxSize: Int64) async throws -> [String] {
        let writer = SplitZipWriter(folder: folder, name: "Photos 2020", maxSize: maxSize)
        // Cameras start over with IMG_0001, so the same name can appear many times.
        for _ in 1...3 { try await writer.add([photo, video], named: "IMG_0001", date: date) }
        return try await writer.finish().map(\.lastPathComponent)
    }
    #expect(try await write(1 << 20) == ["Photos 2020.zip"])
    #expect(try await write(1 << 20) == ["Photos 2020 (2).zip"])
    #expect(try await write(2000) == ["Photos 2020 part 1.zip", "Photos 2020 part 2.zip"])

    let whole = try ZipSource(url: folder.appending(path: "Photos 2020.zip"))
    #expect(Set(await whole.items.map(\.path)) == ["IMG_0001.heic", "IMG_0001.mov", "IMG_0001 2.heic", "IMG_0001 2.mov",
                                                   "IMG_0001 3.heic", "IMG_0001 3.mov"])
    #expect(await whole.items.allSatisfy { $0.modified == date })

    let cancelled = SplitZipWriter(folder: folder, name: "Photos 2021")
    try await cancelled.add([photo], named: "IMG_0002", date: date)
    await cancelled.discard()
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 6)
}

@Test func readsMediaNames() throws {
    let id = "2024-03-16_0A1B2C3D-0000-4000-8000-1234567890AB"
    let photo = try #require(MediaName(path: "memories/\(id)-main.jpg"))
    #expect(photo.stem == id && !photo.isOverlay && photo.kind == .photo)
    #expect(photo.day == MemoryHistory.utcDate("2024-03-16 12:00:00"))
    let overlay = try #require(MediaName(path: "mydata/memories/\(id)-overlay-2.png"))
    #expect(overlay.stem == id && overlay.isOverlay)
    #expect(MediaName(path: "memories/\(id)-main.MP4")?.kind == .video)
    for path in ["memories/\(id).jpg", "memories/\(id)-main", "chat_media/\(id)-main.jpg", "memories/2024-03-16_-main.jpg",
                 "memories/readme.txt", "memories/\(id)-thumbnail.jpg", "\(id)-main.jpg", "memories/main.jpg"] {
        #expect(MediaName(path: path) == nil, "\(path)")
    }
}

@Test func opensOverlaysInFormatsThatAreNotRecognised() async throws {
    let export = try await SnapExport(zips: zips(in: smallExport))
    let image = try await export.preview(try #require(export.memories.first { $0.kind == .photo }), maxPixels: 300)
    for format in ["public.heic", "public.tiff", "com.compuserve.gif"] {
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, format as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        #expect(!ImageHeader.isKnown((output as Data).prefix(12)))
        #expect(PhotoRenderer.canDecode(output as Data), "\(format)")
    }
    #expect(!PhotoRenderer.canDecode(Data("not an image".utf8)))
    #expect(!PhotoRenderer.canDecode(Data()))
}

@Test func placesCloserThan20MetresAreTheSame() {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let here = Place(latitude: 59.3293, longitude: 18.0686)
    /// One degree of latitude is about 111 km.
    func match(metres: Double?) -> MemoryMatcher.Match {
        let other = metres.map { Place(latitude: here.latitude + $0 / 111_320, longitude: here.longitude) }
        let rows = [HistoryRow(date: date, kind: .photo, place: here),
                    HistoryRow(date: date + 1, kind: .photo, place: other)]
        let main = MediaReference(file: URL(filePath: "/photo.jpg"))
        return MemoryMatcher(rows: rows).match(MediaFile(stem: "photo", day: date, kind: .photo, zipDate: date, main: main), offset: 0)
    }
    #expect(match(metres: 15).place == here)
    #expect(match(metres: 15).issue == nil)
    #expect(match(metres: 25).issue != nil)
    #expect(match(metres: nil).issue != nil)
}

private func flaws(of ids: [String], in reviews: [String: PhotoReview]) -> [String: PhotoFlaw] {
    PhotoReview.suggestions(among: ids, in: reviews).mapValues(\.flaw)
}

private func review(_ score: Float, twin: String? = nil, isUtility: Bool = false, isBlank: Bool = false, hasText: Bool = false) -> PhotoReview {
    PhotoReview(score: score, isUtility: isUtility, isBlank: isBlank, hasText: hasText, twin: twin)
}

@Test func suggestsBadPhotosButKeepsTheBestOfSimilarOnes() {
    let reviews = ["a": review(0.2), "b": review(0.6, twin: "a"), "c": review(0.1, twin: "b"), "d": review(-0.2),
                   "e": review(-0.8), "f": review(0.5, isUtility: true), "g": review(0, isBlank: true)]
    let ids = ["a", "b", "c", "d", "e", "f", "g", "not reviewed"]
    #expect(flaws(of: ids, in: reviews) == ["a": .similar, "c": .similar, "e": .poor, "f": .utility, "g": .blank])
    // When the others are gone, the last one is not similar to anything.
    #expect(flaws(of: ["c"], in: reviews).isEmpty)
}

@Test func findsBlurryAndSimilarPhotos() async throws {
    let file = URL(filePath: "/System/Library/Desktop Pictures/.thumbnails/Tree.heic")
    guard let photo = CIImage(contentsOf: file) else { return }
    let area = photo.extent
    func image(_ image: CIImage) throws -> CGImage { try #require(CIContext().createCGImage(image, from: image.extent)) }
    let sharp = try image(photo)
    let moved = try image(photo.cropped(to: area.insetBy(dx: 6, dy: 6)))
    let blurry = try image(photo.clampedToExtent().applyingGaussianBlur(sigma: 6).cropped(to: area))
    let blank = try image(CIImage(color: .gray).cropped(to: area))

    var reviewer = PhotoReviewer()
    var reviews: [String: PhotoReview] = [:]
    let photos = [("sharp", sharp, 0.0), ("moved", moved, 5), ("blurry", blurry, 10), ("blank", blank, 15), ("later", moved, 100_000)]
    for (id, photo, seconds) in photos {
        reviews[id] = try await reviewer.review(ReviewPicture(shown: photo), id: id, date: Date(timeIntervalSince1970: seconds))
    }
    let found = flaws(of: photos.map(\.0), in: reviews)
    #expect(found["blurry"] == .poor)
    #expect(found["blank"] == .blank)
    #expect(found["later"] == nil)
    #expect([found["sharp"], found["moved"]].count { $0 == .similar } == 1)
}

@Test func suggestsTheCopyWithoutText() async throws {
    let export = try await SnapExport(zips: zips(in: smallExport))
    let memory = try #require(export.memories.first { $0.kind == .photo && $0.hasOverlay && $0.issues.isEmpty })
    let other = try #require(export.memories.first { $0.kind == .photo && !$0.hasOverlay })
    let bare = try await export.preview(memory, maxPixels: 480, withOverlay: false)
    let withText = try await ReviewPicture(shown: export.preview(memory, maxPixels: 480), bare: bare)
    let between = try await ReviewPicture(shown: export.preview(other, maxPixels: 480))

    // An hour and another photo lie between, and the one with text can be saved first as well.
    for order in [["without", "other", "with"], ["with", "other", "without"]] {
        var reviewer = PhotoReviewer()
        var reviews: [String: PhotoReview] = [:]
        for (index, id) in order.enumerated() {
            let picture = id == "with" ? withText : id == "other" ? between : ReviewPicture(shown: bare)
            reviews[id] = try await reviewer.review(picture, id: id, date: Date(timeIntervalSince1970: Double(index) * 1800))
        }
        let found = flaws(of: order, in: reviews)
        #expect(found["without"] == .lacksText)
        #expect(PhotoReview.suggestions(among: order, in: reviews)["without"]?.better == "with")
        #expect(found["with"] != .similar && found["with"] != .lacksText)
        #expect(found["other"] != .similar && found["other"] != .lacksText)
        #expect(flaws(of: ["without", "other"], in: reviews)["without"] != .lacksText)
    }
}
