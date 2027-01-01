import AVFoundation
import CoreLocation
import Photos
import SnapCore
import Testing
import UIKit
@testable import MemoryRestorer

/// Every test makes pictures of its own, since the simulator's Photos keeps what earlier runs saved.
@MainActor
@Suite(.serialized)
struct SaveJobTests {
    private let albumName = "Test \(UUID())"
    private let folder = URL.temporaryDirectory.appending(path: "media-\(UUID())")

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    @Test(arguments: [true, false])
    func savesOnlyWhatIsNew(together: Bool) async throws {
        let oldPhoto = try photo(), oldVideo = try await video(), newPhoto = try photo(), newVideo = try await video()
        try await addByHand(oldPhoto)
        try await addByHand(oldVideo)
        let memories = [oldPhoto, oldVideo, newPhoto, newVideo]

        #expect(try await save(memories, together: together) == Outcome(saved: 2, existing: 2, added: 2))
        #expect(try await save(memories, together: together) == Outcome(existing: 4))
    }

    @Test(arguments: [true, false])
    func neverSavesWhatCannotBeRead(together: Bool) async throws {
        let oldVideo = try await video(), newVideo = try await video(), broken = try photo()
        try await addByHand(oldVideo)
        try Data("not a photo".utf8).write(to: folder.appending(path: "\(broken.id).jpg"))
        let finder = DuplicateFinder { _, _ in nil }

        #expect(try await save([oldVideo, newVideo, broken], together: together, finder: finder)
            == Outcome(saved: 1, unclear: 2, added: 1))
        // The ZIPs must stay as long as something is unclear.
        let job = try await run([oldVideo, newVideo], finder: finder)
        #expect(job.needsLook)
        #expect(await job.namesInPhotos() == [newVideo.fileName])
    }

    @Test func readsAVideoAgainWhenItFails() async throws {
        let old = try await video()
        let copy = try await addByHand(old)
        let failures = Failures(2)
        let finder = DuplicateFinder { asset, downloads in
            if asset.localIdentifier == copy, await failures.next() { return nil }
            return await DuplicateFinder().videoFile(asset, downloads)
        }
        #expect(try await save([old], finder: finder) == Outcome(existing: 1))
    }

    @Test func readsVideosThatAreNotFiles() async throws {
        let old = try await video()
        try await addByHand(old)
        let finder = DuplicateFinder { asset, downloads in
            guard let file = await DuplicateFinder().videoFile(asset, downloads) else { return nil }
            let composition = AVMutableComposition()
            guard let length = try? await file.load(.duration) else { return nil }
            try? await composition.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: file, at: .zero)
            return composition
        }
        #expect(try await save([old], finder: finder) == Outcome(existing: 1))
    }

    @Test func findsWhatTheUserPutInTheAlbum() async throws {
        let old = try photo()
        try await addByHand(old, album: albumName)
        #expect(try await save([old]) == Outcome(existing: 1))
    }

    @Test(arguments: [true, false])
    func neverSavesASecondCopyWithoutAsking(together: Bool) async throws {
        let first = try photo(), second = try await video()
        try await addByHand(first, place: nil)
        try await addByHand(second, place: nil)
        #expect(try await save([first, second], together: together) == Outcome(replaceable: 2))
    }

    @Test func savesTheBetterOneWhenTheUserChoosesIt() async throws {
        let memory = try photo()
        let copy = try await addByHand(memory, place: nil)
        let job = try await run([memory])
        #expect(job.replaceable.map(\.copyID) == [copy] && job.replaceable.first?.missing == [.place])
        // Until the user has chosen, the ZIPs are needed.
        #expect(job.needsLook)
        #expect(await job.namesInPhotos() == [])
        job.keepOld()
        #expect(job.replaceable.isEmpty && job.existing.count == 1)
        #expect(await job.namesInPhotos() == [memory.fileName])

        // With both there, the old one is offered for removal.
        #expect(try await run([memory], check: .nothing).saved == 1)
        let second = try await run([memory])
        #expect(second.saved == 0 && second.existing.count == 1 && second.extraCopies == [copy])
    }

    @Test func removesOnlyOldCopiesThatWereReplaced() async throws {
        let memory = try photo(), broken = try photo()
        let copy = try await addByHand(memory, place: nil)
        try await addByHand(broken, place: nil)
        let export = try await SnapExport(zips: [], stored: [memory, broken])
        var deleted: [[String]] = []
        let job = SaveJob(albumName: albumName) { deleted.append($0) }
        await job.run([memory, broken], from: export, to: .photos(check: .everything))
        #expect(job.replaceable.count == 2 && deleted.isEmpty)
        try Data("not a photo".utf8).write(to: folder.appending(path: "\(broken.id).jpg"))
        await job.replace(from: export)
        #expect(job.saved == 1 && job.failed == 1)
        #expect(deleted == [[copy]])
        #expect(job.extraCopies.isEmpty)
    }

    @Test func keepsOfferingTheOldCopyWhenTheUserSaysNo() async throws {
        let memory = try photo()
        let copy = try await addByHand(memory, place: nil)
        let export = try await SnapExport(zips: [], stored: [memory])
        let job = SaveJob(albumName: albumName) { _ in throw CancellationError() }
        await job.run([memory], from: export, to: .photos(check: .everything))
        await job.replace(from: export)
        #expect(job.saved == 1 && job.extraCopies == [copy])
    }

    @Test func neverOffersToReplaceABetterCopy() async throws {
        let small = try photo(scale: 0.5)
        try await addByHand(small, data: picture(small.id, scale: 1).jpegData(compressionQuality: 0.9), place: nil)
        #expect(try await save([small]) == Outcome(existing: 1))
    }

    @Test func neverOffersToRemoveAFavouriteOrTheOnlyOneWithAPlace() async throws {
        let favourite = try photo()
        try await makeFavourite(addByHand(favourite))
        #expect(try await run([favourite]).saved == 0)
        try await expectNothingToRemove(favourite)

        var placeless = try photo()
        try await addByHand(placeless)
        placeless.place = nil
        #expect(try await run([placeless]).saved == 0)
        try await expectNothingToRemove(placeless)
    }

    /// Saved anyway, so that the album has one too.
    private func expectNothingToRemove(_ memory: Memory) async throws {
        #expect(try await run([memory], check: .nothing).saved == 1)
        let job = try await run([memory])
        #expect(job.existing.count == 1 && job.extraCopies.isEmpty)
    }

    private nonisolated func makeFavourite(_ assetID: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else { return }
            PHAssetChangeRequest(for: asset).isFavorite = true
        }
    }

    @Test func keepsBlankPhotosUnclearOnlyOnTheSameDay() async throws {
        let day = Date(timeIntervalSince1970: Double.random(in: 1_000_000_000...1_400_000_000).rounded())
        let black = try photo(colour: .black, date: day), other = try photo(colour: .black, date: day.addingTimeInterval(86400 * 30))
        let white = try photo(colour: .white, date: day), colourful = try photo(date: day)
        try await addByHand(black)
        #expect(try await save([black, other, white, colourful]) == Outcome(saved: 3, unclear: 1, added: 3))
    }

    @Test func doesNotTakeAPhotoForAVideo() async throws {
        let old = try await video()
        try await addByHand(old)
        let still = try photo(like: old.id), other = try await video()
        #expect(try await save([still, other]) == Outcome(saved: 2, added: 2))
    }

    @Test func tellsVideosApartByLengthAndEveryMoment() async throws {
        let old = try await video()
        try await addByHand(old)
        let longer = try await video(like: old.id, date: old.date, frames: 40)
        let otherEnding = try await video(like: old.id, date: old.date, ending: "other")
        #expect(try await save([longer, otherEnding], together: false) == Outcome(saved: 2, added: 2))
        #expect(try await save([old]) == Outcome(existing: 1))
    }

    /// Two alike from a burst are both wanted, although only one of them is in Photos.
    @Test func countsEachExistingPhotoOnce() async throws {
        let first = try photo(), second = try photo(like: first.id, date: first.date)
        try await addByHand(first)
        #expect(try await save([first, second]) == Outcome(saved: 1, existing: 1, added: 1))
    }

    @Test func replacesACopyWithLowerResolution() async throws {
        let memory = try photo()
        let copy = try await addByHand(memory, data: picture(memory.id, scale: 0.5).jpegData(compressionQuality: 0.9))
        let job = try await run([memory])
        #expect(job.saved == 0 && job.replaceable.map(\.copyID) == [copy] && job.replaceable.first?.missing == [.resolution])
    }

    @Test func findsAVideoWithAnotherDate() async throws {
        let video = try await video()
        var later = video
        later.date += 86400 * 40
        let copy = try await addByHand(later)
        let job = try await run([video])
        #expect(job.saved == 0 && job.replaceable.map(\.copyID) == [copy] && job.replaceable.first?.missing == [.date])
    }

    @Test func opensOnlyVideosThatMayBeTheSame() async throws {
        let wanted = try await video()
        var other = try await video()
        other.date = wanted.date + 86400 * 40
        let copy = try await addByHand(wanted)
        let otherCopy = try await addByHand(other)
        let opened = Opened()
        let finder = DuplicateFinder { asset, downloads in
            await opened.add(asset.localIdentifier)
            return await DuplicateFinder().videoFile(asset, downloads)
        }
        #expect(try await save([wanted], finder: finder) == Outcome(existing: 1))
        // Earlier runs can have left videos from the same day, which are opened too.
        let ids = await opened.ids
        #expect(ids.contains(copy) && !ids.contains(otherCopy))
    }

    @Test func forgetsWhatIsNoLongerInPhotos() async throws {
        let memory = try photo()
        let copy = try await addByHand(memory)
        let job = try await run([memory])
        #expect(await job.namesInPhotos() == [memory.fileName])
        #expect(LibrarySaver.exists(copy))
        #expect(!LibrarySaver.exists("deleted"))
    }

    /// The same kind of test for colours that are equally bright.
    @Test func tellsBlankPhotosApartByColour() async throws {
        let day = Date(timeIntervalSince1970: Double.random(in: 1_000_000_000...1_400_000_000).rounded())
        let red = try photo(colour: UIColor(red: 0.8, green: 0, blue: 0, alpha: 1), date: day)
        let green = try photo(colour: UIColor(red: 0, green: 0.8, blue: 0, alpha: 1), date: day)
        try await addByHand(red)
        #expect(try await save([green, red]) == Outcome(saved: 1, unclear: 1, added: 1))
    }

    @Test func savesAgainWhenTheUserInsists() async throws {
        let memory = try photo()
        #expect(try await save([memory]) == Outcome(saved: 1, added: 1))
        #expect(try await save([memory], check: .ownAlbum) == Outcome(existing: 1))
        #expect(try await save([memory], check: .nothing) == Outcome(saved: 1, added: 1))
    }

    // MARK: With or without text

    @Test(arguments: [MediaKind.photo, .video])
    func savesWithoutTextAndOffersTheTextLater(kind: MediaKind) async throws {
        let memory = try withText(kind == .photo ? photo() : await video())
        #expect(try await save([memory], savesText: false) == Outcome(saved: 1, added: 1))
        #expect(try await save([memory], savesText: false) == Outcome(existing: 1))
        let plain = try lastSaved()

        let export = try await SnapExport(zips: [], stored: [memory])
        var deleted: [[String]] = []
        let job = SaveJob(albumName: albumName) { deleted.append($0) }
        await job.run([memory], from: export, to: .photos(check: .everything))
        #expect(job.saved == 0 && job.replaceable.map(\.copyID) == [plain] && job.replaceable.first?.missing == [.text])
        await job.replace(from: export)
        #expect(job.saved == 1 && deleted == [[plain]])
        #expect(try await save([memory]).saved == 0)
    }

    @Test func keepsTheOneWithoutTextWhenTheOtherCannotBeSaved() async throws {
        let memory = try withText(photo())
        #expect(try await save([memory], savesText: false) == Outcome(saved: 1, added: 1))
        let export = try await SnapExport(zips: [], stored: [memory])
        var deleted: [[String]] = []
        let job = SaveJob(albumName: albumName) { deleted.append($0) }
        await job.run([memory], from: export, to: .photos(check: .everything))
        try Data("not a photo".utf8).write(to: folder.appending(path: "\(memory.id).jpg"))
        await job.replace(from: export)
        #expect(job.failed == 1 && deleted.isEmpty)
    }

    @Test func aCopyWithoutTextIsEnoughWhenTextIsNotWanted() async throws {
        let memory = try withText(photo())
        try await addByHand(memory)
        #expect(try await save([memory], savesText: false) == Outcome(existing: 1))
        #expect(try await save([memory]) == Outcome(replaceable: 1))
    }

    @Test func neverOffersToRemoveTheOneWithText() async throws {
        let memory = try withText(photo())
        let finished = try await SnapExport(zips: [], stored: [memory]).finishedPhoto(memory)
        try await addByHand(memory, data: finished, place: nil)
        #expect(try await save([memory], savesText: false) == Outcome(existing: 1))
        #expect(try await save([memory], check: .nothing, savesText: false) == Outcome(saved: 1, added: 1))
        let job = try await run([memory], savesText: false)
        #expect(job.existing.count == 1 && job.extraCopies.isEmpty)
    }

    @Test func keepsTheZipsUntilTheTextIsSaved() async throws {
        let memory = try withText(photo()), broken = try withText(photo())
        #expect(try await save([memory, broken], savesText: false).saved == 2)
        let export = try await SnapExport(zips: [], stored: [memory, broken])
        let job = SaveJob(albumName: albumName) { _ in }
        await job.run([memory, broken], from: export, to: .photos(check: .everything))
        #expect(job.replaceable.count == 2 && job.savedNames == [])
        try Data("not a photo".utf8).write(to: folder.appending(path: "\(broken.id).jpg"))
        await job.replace(from: export)
        #expect(job.replaceable.map(\.id) == [broken.id] && job.savedNames == [memory.fileName])
        job.keepOld()
        #expect(job.savedNames == [memory.fileName, broken.fileName])
    }

    // MARK: Following up and telling similar ones apart

    @Test func remembersTheRestAfterReplacing() async throws {
        let same = try photo(), worse = try photo(), day = Date(timeIntervalSince1970: 1_234_567_890)
        let black = try photo(colour: .black, date: day)
        try await addByHand(same)
        try await addByHand(worse, place: nil)
        try await addByHand(black)
        let memories = [same, worse, black]
        let export = try await SnapExport(zips: [], stored: memories)
        let job = SaveJob(albumName: albumName) { _ in }
        await job.run(memories, from: export, to: .photos(check: .everything))
        await job.replace(from: export)
        #expect(job.saved == 1 && job.replaceable.isEmpty)
        #expect(job.existing.map(\.id) == [same.id] && job.unclear.map(\.id) == [black.id])
        #expect(job.savedNames == [same.fileName, worse.fileName])

        job.startSavingAnyway(job.unclear, from: export)
        while job.state != .finished || job.saved == 0 || !job.unclear.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(job.savedNames == Set(memories.map(\.fileName)) && job.existing.count == 1)
    }

    @Test func replacingCanBeCancelled() async throws {
        let memory = try photo()
        try await addByHand(memory, place: nil)
        let export = try await SnapExport(zips: [], stored: [memory])
        var deleted = false
        let job = SaveJob(albumName: albumName) { _ in deleted = true }
        await job.run([memory], from: export, to: .photos(check: .everything))
        job.startReplacing(from: export)
        job.cancel()
        while job.state != .idle { try await Task.sleep(for: .milliseconds(20)) }
        #expect(job.saved == 0 && !deleted)
    }

    @Test func aSimilarOneFromAnEarlierExportIsNotACopy() async throws {
        let first = try photo(named: "2012-03-04_\(UUID())")
        #expect(try await save([first]).saved == 1)
        let second = try photo(like: first.id, date: first.date, named: "2012-03-04_\(UUID())")
        #expect(try await save([second]) == Outcome(saved: 1, added: 1))
        let job = try await run([second])
        #expect(job.existing.count == 1 && job.extraCopies.isEmpty)
    }

    @Test func aCopyOfASimilarOneIsNotACopyOfThis() async throws {
        let wanted = try photo(), alike = try photo(like: wanted.id, date: wanted.date, mark: true)
        try await addByHand(alike)
        let export = try await SnapExport(zips: [], stored: [wanted, alike])
        let job = SaveJob(albumName: albumName)
        await job.run([wanted], from: export, to: .photos(check: .everything))
        #expect(job.saved == 1 && job.existing.isEmpty)
    }

    @Test func neverOffersToRemoveTheOnlyOneWithAPlaceWhenItWasFilledInLater() async throws {
        let memory = try photo()
        var placeless = memory
        placeless.place = nil
        #expect(try await run([placeless]).saved == 1)
        try await addByHand(memory)
        let job = try await run([memory])
        #expect(job.existing.count == 1 && job.extraCopies.isEmpty)
    }

    // MARK: Helpers

    private func withText(_ memory: Memory) throws -> Memory {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let text = UIGraphicsImageRenderer(size: CGSize(width: 720, height: 1280), format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 400, width: 720, height: 400))
        }
        let file = folder.appending(path: "\(memory.id)-overlay.png")
        try #require(text.pngData()).write(to: file)
        return Memory(kind: memory.kind, clips: [Clip(id: memory.id, main: memory.main, overlay: MediaReference(file: file))],
                      date: memory.date, place: memory.place, issues: memory.issues)
    }

    private func lastSaved() throws -> String {
        let assets = PHAsset.fetchAssets(in: try #require(LibrarySaver.findAlbum(named: albumName)), options: nil)
        return try #require(assets.lastObject).localIdentifier
    }

    private struct Outcome: Equatable {
        var saved = 0, existing = 0, unclear = 0, replaceable = 0, failed = 0
        /// How many more there are in Photos.
        var added = 0
    }

    private actor Opened {
        private(set) var ids: Set<String> = []
        func add(_ id: String) { ids.insert(id) }
    }

    private actor Failures {
        private var left: Int
        init(_ count: Int) { left = count }
        func next() -> Bool {
            left -= 1
            return left >= 0
        }
    }

    private func save(_ memories: [Memory], together: Bool = true, finder: DuplicateFinder = DuplicateFinder(),
                      check: SaveJob.Check = .everything, savesText: Bool = true) async throws -> Outcome {
        let before = LibrarySaver.allAssets().count
        var outcome = Outcome()
        for group in together ? [memories] : memories.map({ [$0] }) {
            let job = try await run(group, finder: finder, check: check, savesText: savesText)
            outcome.saved += job.saved
            outcome.existing += job.existing.count
            outcome.unclear += job.unclear.count
            outcome.replaceable += job.replaceable.count
            outcome.failed += job.failed
        }
        outcome.added = LibrarySaver.allAssets().count - before
        return outcome
    }

    private func run(_ memories: [Memory], finder: DuplicateFinder = DuplicateFinder(),
                     check: SaveJob.Check = .everything, savesText: Bool = true) async throws -> SaveJob {
        let export = try await SnapExport(zips: [], stored: memories)
        let job = SaveJob(finder: finder, albumName: albumName)
        job.savesText = savesText
        await job.run(memories, from: export, to: .photos(check: check))
        #expect(job.state == .finished)
        return job
    }

    private func photo(like id: String? = nil, scale: Double = 1, colour: UIColor? = nil, date: Date? = nil,
                       named name: String = UUID().uuidString, mark: Bool = false) throws -> Memory {
        var image = picture(id ?? name, scale: scale, colour: colour)
        if mark {
            let plain = image
            image = UIGraphicsImageRenderer(size: plain.size, format: plain.imageRendererFormat).image { context in
                plain.draw(at: .zero)
                UIColor.gray.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
            }
        }
        let file = folder.appending(path: "\(name).jpg")
        try #require(image.jpegData(compressionQuality: 0.95)).write(to: file)
        return memory(name, .photo, file, date)
    }

    private func video(like id: String? = nil, date: Date? = nil, frames: Int = 30, ending: String? = nil) async throws -> Memory {
        let name = UUID().uuidString
        let file = folder.appending(path: "\(name).mp4")
        let size = CGSize(width: 360, height: 640)
        let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        try #require(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let start = try #require(pixelBuffer(of: picture(id ?? name, scale: 1), size: size))
        let end = try ending.map { try #require(pixelBuffer(of: picture($0, scale: 1), size: size)) } ?? start
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(frame * 10 < frames * 8 ? start : end, withPresentationTime: CMTime(value: Int64(frame), timescale: 10))
        }
        input.markAsFinished()
        await writer.finishWriting()
        try #require(writer.status == .completed)
        return memory(name, .video, file, date)
    }

    private func memory(_ id: String, _ kind: MediaKind, _ file: URL, _ date: Date?) -> Memory {
        Memory(kind: kind, clips: [Clip(id: id, main: MediaReference(file: file), overlay: nil)],
               date: date ?? Date(timeIntervalSince1970: Double.random(in: 1_000_000_000...1_700_000_000).rounded()),
               place: Place(latitude: 59.3, longitude: 18), issues: [])
    }

    /// The same colours every time for the same seed.
    private func picture(_ seed: String, scale: Double, colour: UIColor? = nil) -> UIImage {
        var state = seed.utf8.reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1) }
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 33 % 1000) / 1000
        }
        let size = CGSize(width: 720 * scale, height: 1280 * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cell = CGSize(width: size.width / 4, height: size.height / 6)
            for index in 0..<24 {
                (colour ?? UIColor(red: next(), green: next(), blue: next(), alpha: 1)).setFill()
                context.fill(CGRect(x: Double(index % 4) * cell.width, y: Double(index / 4) * cell.height,
                                    width: cell.width + 1, height: cell.height + 1))
            }
        }
    }

    private func pixelBuffer(of image: UIImage, size: CGSize) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, nil, &buffer)
        guard let buffer, let image = image.cgImage else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        context?.draw(image, in: CGRect(origin: .zero, size: size))
        return buffer
    }

    /// Recompressed and with another name, as if it was saved from Snapchat.
    @discardableResult
    private func addByHand(_ memory: Memory, data: Data? = nil, place: Place? = Place(latitude: 59.3, longitude: 18),
                           album: String = "By hand \(UUID())") async throws -> String {
        let saver = try await LibrarySaver(albumName: album)
        let name = "IMG_\(UUID().uuidString.prefix(4))"
        let export = try await SnapExport(zips: [], stored: [memory])
        switch memory.kind {
        case .photo:
            let image = UIImage(data: try await export.data(for: memory.main))
            let jpeg = try #require(data ?? image?.jpegData(compressionQuality: 0.5))
            try await saver.save(jpeg, name: "\(name).jpg", date: memory.date, place: place)
        case .video:
            try await saver.save(Memory(kind: .video, clips: [Clip(id: name, main: memory.main, overlay: nil)],
                                        date: memory.date, place: place, issues: []), from: export)
        }
        let assets = PHAsset.fetchAssets(in: try #require(LibrarySaver.findAlbum(named: album)), options: nil)
        return try #require(assets.lastObject).localIdentifier
    }
}
