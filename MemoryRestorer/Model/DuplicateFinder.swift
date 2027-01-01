import AVFoundation
import Photos
import SnapCore
import UIKit

/// Finds memories that are already in Photos, for example saved from Snapchat by hand.
/// What cannot be read is never taken for something new.
struct DuplicateFinder {
    enum Detail: Int { case place, date, text, sound, resolution }

    struct Copy: Equatable {
        let assetID: String
        /// False when it has a place, text, sound or resolution that the saved memory would lack, or is a favourite.
        let isReplaceable: Bool
    }

    enum Match: Equatable {
        case same(Copy)
        /// The memory has something that the existing one lacks.
        case lacksDetails(Copy, Set<Detail>)
        /// The memory or something that looks like it could not be read.
        case unclear

        var copy: Copy? {
            switch self {
            case .same(let copy), .lacksDetails(let copy, _): copy
            case .unclear: nil
            }
        }
    }

    private struct Existing: Sendable {
        let asset: PHAsset
        let fingerprint: MediaFingerprint
    }

    private struct Pair {
        let memory: Memory
        let existing: Existing
        let distance: Double
        let lacksText: Bool
        let hasText: Bool
        let hasSound: Bool
        let pixelWidth: Int
    }

    private struct Print: Sendable {
        let memory: Memory
        let fingerprint: MemoryFingerprint
    }

    /// Tests replace this with one that fails. The second value tells whether it may be downloaded from iCloud.
    var videoFile: @Sendable (PHAsset, Bool) async -> AVAsset? = Self.requestVideo

    /// `step` is called with the finished share, between 0 and 1.
    /// Without `savesText`, a copy that lacks the text is as good as the memory.
    func find(_ memories: [Memory], in export: SnapExport, among assets: [PHAsset], savesText: Bool = true,
              step: @MainActor @Sendable (Double) async throws -> Void = { _ in }) async throws -> [Memory.ID: Match] {
        guard !memories.isEmpty else { return [:] }
        let (prints, unreadable) = try await Self.readAll(memories) { memory in
            (try? await export.fingerprint(of: memory)).map { Print(memory: memory, fingerprint: $0) }
        } step: { try await step(0.5 * $0) }

        let videos = prints.filter { $0.memory.kind == .video }
        let (existing, unread) = try await Self.readAll(Self.candidates(for: prints, among: assets)) { asset in
            await fingerprint(of: asset, lookingFor: videos).map { Existing(asset: asset, fingerprint: $0) }
        } step: { try await step(0.5 + 0.5 * $0) }

        var matches = Self.bestMatches(Self.pairs(prints, existing), savesText: savesText)
        for print in prints where matches[print.memory.id] == nil {
            let isUnclear = unread.contains { Self.mayBe(print, $0) }
                || existing.contains { Self.isTooBlankToTell(print, $0) }
            if isUnclear { matches[print.memory.id] = .unclear }
        }
        for memory in unreadable { matches[memory.id] = .unclear }
        return matches
    }

    /// Snapchat photos are tall and narrow, so most of the photo library can be skipped by shape alone.
    private static func candidates(for prints: [Print], among assets: [PHAsset]) -> [PHAsset] {
        let shapes = Set(prints.compactMap { shape(of: $0) })
        let blank = prints.filter { shape(of: $0) == nil }
        return assets.filter { asset in
            guard asset.pixelHeight > 0 else { return false }
            if blank.contains(where: { isSameKindAndLength($0, asset) && isSameDay($0.memory, asset) }) { return true }
            let shape = Double(asset.pixelWidth) / Double(asset.pixelHeight)
            guard shapes.contains(where: { abs(shape / $0 - 1) < 0.03 }) else { return false }
            return prints.contains { isSameKindAndLength($0, asset) }
        }
    }

    private static func shape(of print: Print) -> Double? {
        print.fingerprint.finished.aspectRatio ?? print.fingerprint.withoutOverlay?.aspectRatio
    }

    private static func isSameKindAndLength(_ print: Print, _ asset: PHAsset) -> Bool {
        switch print.memory.kind {
        case .photo: asset.mediaType == .image
        case .video: asset.mediaType == .video && print.fingerprint.finished.hasLength(asset.duration)
        }
    }

    private static func isSameDay(_ memory: Memory, _ asset: PHAsset) -> Bool {
        abs((asset.creationDate ?? .distantPast).timeIntervalSince(memory.date)) <= 24 * 3600
    }

    private static func mayBe(_ print: Print, _ asset: PHAsset) -> Bool {
        guard isSameKindAndLength(print, asset) else { return false }
        // Without a picture only the date can tell, or one broken photo would make every memory unclear.
        guard let poster = smallPicture(of: asset) else { return isSameDay(print.memory, asset) }
        return print.memory.kind == .video && mayBe(print, startingWith: poster, asset)
    }

    private static func mayBe(_ video: Print, startingWith poster: CGImage, _ asset: PHAsset) -> Bool {
        [video.fingerprint.finished, video.fingerprint.withoutOverlay].compactMap(\.self)
            .contains { $0.mayBeVideo(startingWith: poster, length: asset.duration) }
    }

    private static func isTooBlankToTell(_ print: Print, _ existing: Existing) -> Bool {
        isSameDay(print.memory, existing.asset)
            && print.fingerprint.finished.isTooBlankToTell(from: existing.fingerprint)
    }

    private static func pairs(_ prints: [Print], _ existing: [Existing]) -> [Pair] {
        prints.flatMap { item in
            let memory = item.memory, print = item.fingerprint
            return existing.compactMap { photo -> Pair? in
                guard (photo.asset.mediaType == .video) == (memory.kind == .video) else { return nil }
                let finished = print.finished.distance(to: photo.fingerprint)
                let plain = print.withoutOverlay?.distance(to: photo.fingerprint)
                guard let distance = [finished, plain].compactMap(\.self).min() else { return nil }
                let lacksText = plain.map { $0 < finished ?? .infinity } ?? false
                return Pair(memory: memory, existing: photo, distance: distance,
                            lacksText: lacksText, hasText: memory.hasOverlay && !lacksText,
                            hasSound: print.finished.hasSound, pixelWidth: print.pixelWidth)
            }
        }
    }

    /// Each existing photo stands for one memory only, so similar photos from a burst are all kept.
    private static func bestMatches(_ pairs: [Pair], savesText: Bool) -> [Memory.ID: Match] {
        var matches: [Memory.ID: Match] = [:]
        var usedAssets: Set<String> = []
        for pair in pairs.sorted(by: { $0.distance < $1.distance }) where matches[pair.memory.id] == nil {
            let asset = pair.existing.asset
            guard usedAssets.insert(asset.localIdentifier).inserted else { continue }
            let knowsDate = !pair.memory.issues.contains(.noHistoryRow)
            var missing: Set<Detail> = []
            if savesText && pair.lacksText { missing.insert(.text) }
            if pair.hasSound && !pair.existing.fingerprint.hasSound { missing.insert(.sound) }
            if pair.memory.place != nil && asset.location == nil { missing.insert(.place) }
            if knowsDate && !isSameDay(pair.memory, asset) { missing.insert(.date) }
            if Double(pair.pixelWidth) > Double(asset.pixelWidth) * 1.1 { missing.insert(.resolution) }
            let assetHasMore = asset.isFavorite
                || !savesText && pair.hasText
                || !pair.hasSound && pair.existing.fingerprint.hasSound
                || pair.memory.place == nil && asset.location != nil
                || Double(asset.pixelWidth) > Double(pair.pixelWidth) * 1.1
            let copy = Copy(assetID: asset.localIdentifier, isReplaceable: !assetHasMore)
            matches[pair.memory.id] = missing.isEmpty ? .same(copy) : .lacksDetails(copy, missing)
        }
        return matches
    }

    /// Nil when it could not be read.
    private func fingerprint(of asset: PHAsset, lookingFor videos: [Print]) async -> MediaFingerprint? {
        guard asset.mediaType == .video else { return Self.smallPicture(of: asset).map(MediaFingerprint.init(photo:)) }
        // The small picture is always on the phone and rules out nearly every other video, which saves opening or
        // downloading it. Those from the same day are always opened.
        if let poster = Self.smallPicture(of: asset),
           !videos.contains(where: { Self.isSameDay($0.memory, asset) || Self.mayBe($0, startingWith: poster, asset) }) {
            return MediaFingerprint(photo: poster)
        }
        if let video = await videoFile(asset, false), let print = try? await MediaFingerprint(video: video) { return print }
        guard let video = await videoFile(asset, true) else { return nil }
        return try? await MediaFingerprint(video: video)
    }

    /// Not always a file: slow motion and edited videos are put together by Photos.
    private static func requestVideo(_ asset: PHAsset, downloads: Bool) async -> AVAsset? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = downloads
        // A smaller version is enough to compare with.
        if downloads { options.deliveryMode = .mediumQualityFormat }
        options.version = .current
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                // Photos hands it over and does not touch it again.
                nonisolated(unsafe) let video = video
                continuation.resume(returning: video)
            }
        }
    }

    static func smallPicture(of asset: PHAsset) -> CGImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        var result: CGImage?
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 256, height: 256),
                                              contentMode: .aspectFit, options: options) { image, _ in
            result = image?.cgImage
        }
        return result
    }

    /// Several at a time. Those that fail are read once more on their own, since the phone can only decode a few videos at once.
    private static func readAll<Input: Sendable, Output: Sendable>(
        _ inputs: [Input], _ read: @escaping @Sendable (Input) async -> Output?,
        step: (Double) async throws -> Void
    ) async throws -> (read: [Output], unread: [Input]) {
        var outputs: [Output] = [], failed: [Input] = [], unread: [Input] = []
        for (index, batch) in inputs.batches(of: 4).enumerated() {
            let results = await withTaskGroup(of: (Input, Output?).self) { group in
                for input in batch { group.addTask { (input, await read(input)) } }
                return await group.reduce(into: []) { $0.append($1) }
            }
            for (input, output) in results {
                if let output { outputs.append(output) } else { failed.append(input) }
            }
            try await step(min(Double((index + 1) * 4) / Double(inputs.count), 1))
        }
        for input in failed {
            try await step(1)
            if let output = await read(input) { outputs.append(output) } else { unread.append(input) }
        }
        return (outputs, unread)
    }
}

private extension Array {
    func batches(of size: Int) -> [ArraySlice<Element>] {
        stride(from: 0, to: count, by: size).map { self[$0..<Swift.min($0 + size, count)] }
    }
}
