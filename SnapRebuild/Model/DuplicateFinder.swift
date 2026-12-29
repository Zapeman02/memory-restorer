import AVFoundation
import Photos
import SnapCore
import UIKit

/// Finds memories that are already in Photos, for example saved from Snapchat by hand.
struct DuplicateFinder {
    struct Match {
        let assetID: String
        /// The memory has a place, text, date, sound or resolution that the existing one lacks.
        let memoryHasMore: Bool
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
        let hasSound: Bool
        let pixelWidth: Int
    }

    /// `step` is called with the finished share, between 0 and 1.
    static func find(_ memories: [Memory], in export: SnapExport, among assets: [PHAsset],
                     step: @MainActor @Sendable (Double) async throws -> Void) async throws -> [Memory.ID: Match] {
        var prints: [(Memory, MemoryFingerprint)] = []
        for batch in memories.batches(of: 4) {
            prints += try await concurrently(batch) { memory in
                (try? await export.fingerprint(of: memory)).map { (memory, $0) }
            }
            try await step(0.5 * Double(prints.count) / Double(memories.count))
        }

        // Snapchat photos are tall and narrow, so most of the photo library can be skipped by shape alone.
        let shapes = Set(prints.compactMap { $0.1.finished.aspectRatio ?? $0.1.withoutOverlay?.aspectRatio })
        let candidates = assets.filter { asset in
            guard asset.pixelHeight > 0 else { return false }
            let shape = Double(asset.pixelWidth) / Double(asset.pixelHeight)
            guard shapes.contains(where: { abs(shape / $0 - 1) < 0.03 }) else { return false }
            return asset.mediaType == .image || prints.contains { $0.1.finished.hasLength(asset.duration) }
        }
        let videos = prints.filter { $0.0.kind == .video }.flatMap { [$0.1.finished, $0.1.withoutOverlay].compactMap(\.self) }
        var existing: [Existing] = []
        for (index, batch) in candidates.batches(of: 4).enumerated() {
            existing += try await concurrently(batch) { asset in
                await fingerprint(of: asset, lookingFor: videos).map { Existing(asset: asset, fingerprint: $0) }
            }
            try await step(0.5 + 0.5 * min(Double((index + 1) * 4) / Double(candidates.count), 1))
        }
        return bestMatches(pairs(prints, existing))
    }

    private static func pairs(_ prints: [(Memory, MemoryFingerprint)], _ existing: [Existing]) -> [Pair] {
        prints.flatMap { memory, print in
            existing.compactMap { photo in
                let finished = print.finished.distance(to: photo.fingerprint)
                let plain = print.withoutOverlay?.distance(to: photo.fingerprint)
                guard let distance = [finished, plain].compactMap(\.self).min() else { return nil }
                return Pair(memory: memory, existing: photo, distance: distance,
                            lacksText: plain.map { $0 < finished ?? .infinity } ?? false,
                            hasSound: print.finished.hasSound, pixelWidth: print.pixelWidth)
            }
        }
    }

    /// Each existing photo stands for one memory only, so similar photos from a burst are all kept.
    private static func bestMatches(_ pairs: [Pair]) -> [Memory.ID: Match] {
        var matches: [Memory.ID: Match] = [:]
        var usedAssets: Set<String> = []
        for pair in pairs.sorted(by: { $0.distance < $1.distance }) where matches[pair.memory.id] == nil {
            let asset = pair.existing.asset
            guard usedAssets.insert(asset.localIdentifier).inserted else { continue }
            let knowsDate = !pair.memory.issues.contains(.noHistoryRow)
            let isWrongDate = abs((asset.creationDate ?? .distantPast).timeIntervalSince(pair.memory.date)) > 24 * 3600
            let memoryHasMore = pair.lacksText
                || pair.hasSound && !pair.existing.fingerprint.hasSound
                || pair.memory.place != nil && asset.location == nil
                || knowsDate && isWrongDate
                || Double(pair.pixelWidth) > Double(asset.pixelWidth) * 1.1
            matches[pair.memory.id] = Match(assetID: asset.localIdentifier, memoryHasMore: memoryHasMore)
        }
        return matches
    }

    private static func fingerprint(of asset: PHAsset, lookingFor videos: [MediaFingerprint]) async -> MediaFingerprint? {
        guard asset.mediaType == .video else { return smallPicture(of: asset).map(MediaFingerprint.init(photo:)) }
        if let video = await videoFile(of: asset, downloads: false) { return try? await MediaFingerprint(video: video) }
        // Only in iCloud. The small picture is always on the phone and rules out nearly every other video.
        guard let poster = smallPicture(of: asset),
              videos.contains(where: { $0.mayBeVideo(startingWith: poster, length: asset.duration) }),
              let video = await videoFile(of: asset, downloads: true) else { return nil }
        return try? await MediaFingerprint(video: video)
    }

    private static func videoFile(of asset: PHAsset, downloads: Bool) async -> AVURLAsset? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = downloads
        // A smaller version is enough to compare with.
        if downloads { options.deliveryMode = .mediumQualityFormat }
        options.version = .current
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                continuation.resume(returning: video as? AVURLAsset)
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

    private static func concurrently<Input: Sendable, Output: Sendable>(
        _ inputs: ArraySlice<Input>, _ work: @escaping @Sendable (Input) async -> Output?
    ) async throws -> [Output] {
        await withTaskGroup(of: Output?.self) { group in
            for input in inputs { group.addTask { await work(input) } }
            return await group.reduce(into: []) { if let output = $1 { $0.append(output) } }
        }
    }
}

private extension Array {
    func batches(of size: Int) -> [ArraySlice<Element>] {
        stride(from: 0, to: count, by: size).map { self[$0..<Swift.min($0 + size, count)] }
    }
}
