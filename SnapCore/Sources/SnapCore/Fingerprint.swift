import AVFoundation
import CoreGraphics
import Foundation

/// A tiny version of a photo, used to recognise the same photo after scaling and recompression.
public struct Fingerprint: Sendable {
    private static let side = 32
    private static let maxHashDifference = 12
    private static let maxDistance = 5.0
    /// Nearly blank photos all look alike, so they are never compared.
    private static let minContrast = 6.0

    public let aspectRatio: Double
    private let pixels: [UInt8]
    private let hash: UInt64
    let isBlank: Bool

    /// Nil for nearly blank photos.
    public init?(_ image: CGImage) {
        self.init(image, minContrast: Self.minContrast)
    }

    init?(_ image: CGImage, minContrast: Double) {
        let side = Self.side
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return nil }

        // Average brightness in a 9 x 8 grid. Each bit tells whether brightness rises to the right.
        var grid = [Double](repeating: 0, count: 72), counts = grid
        for y in 0..<side {
            for x in 0..<side {
                let start = (y * side + x) * 4
                let cell = y * 8 / side * 9 + x * 9 / side
                grid[cell] += (Double(pixels[start]) + Double(pixels[start + 1]) + Double(pixels[start + 2])) / 3
                counts[cell] += 1
            }
        }
        for cell in grid.indices { grid[cell] /= counts[cell] }
        let mean = grid.reduce(0, +) / 72
        let contrast = (grid.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / 72).squareRoot()
        guard contrast >= minContrast else { return nil }

        var hash: UInt64 = 0
        for y in 0..<8 {
            for x in 0..<8 where grid[y * 9 + x] < grid[y * 9 + x + 1] { hash |= 1 << UInt64(y * 8 + x) }
        }
        self.hash = hash
        self.pixels = pixels
        isBlank = contrast < Self.minContrast
        aspectRatio = Double(image.width) / Double(image.height)
    }

    /// The average colour difference, or nil when it is not the same photo.
    public func distance(to other: Fingerprint) -> Double? {
        guard (hash ^ other.hash).nonzeroBitCount <= Self.maxHashDifference,
              abs(aspectRatio / other.aspectRatio - 1) < 0.03 else { return nil }
        let distance = difference(to: other)
        return distance <= Self.maxDistance ? distance : nil
    }

    /// Whether it may be the same photo, also when both are blank.
    func looksLike(_ other: Fingerprint) -> Bool { difference(to: other) <= Self.maxDistance }

    /// The average colour difference, between 0 and 255.
    func difference(to other: Fingerprint) -> Double {
        var sum = 0
        for index in pixels.indices where index % 4 != 3 { sum += abs(Int(pixels[index]) - Int(other.pixels[index])) }
        return Double(sum) / Double(Self.side * Self.side * 3)
    }
}

/// Fingerprints of a photo, or of several moments in a video. Recompression changes every pixel a little,
/// so videos are the same when they are equally long and look alike at every moment.
public struct MediaFingerprint: Sendable {
    private static let moments = [0.1, 0.3, 0.5, 0.7, 0.9]
    private static let maxLengthDifference = 0.35
    private static let maxPosterDifference = 15.0

    /// Nil for a photo.
    private let duration: Double?
    /// Nil where there is no picture.
    private let pictures: [Fingerprint?]
    /// Nil where the picture is nearly blank.
    private var frames: [Fingerprint?] { pictures.map { $0?.isBlank == false ? $0 : nil } }
    /// The first picture of a video, or nil when it is nearly blank.
    private let start: Fingerprint?
    public let hasSound: Bool

    public var aspectRatio: Double? { frames.compactMap(\.self).first?.aspectRatio }

    public init(photo: CGImage) {
        duration = nil
        start = nil
        hasSound = false
        pictures = [Fingerprint(photo, minContrast: 0)]
    }

    public init(video: AVAsset, composition: AVVideoComposition? = nil) async throws {
        let generator = AVAssetImageGenerator(asset: video)
        generator.appliesPreferredTrackTransform = true
        generator.videoComposition = composition
        generator.maximumSize = CGSize(width: 256, height: 256)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let length = try await video.load(.duration).seconds
        var pictures: [Fingerprint?] = []
        for moment in Self.moments {
            let time = CMTime(seconds: length * moment, preferredTimescale: 600)
            pictures.append(Fingerprint(try await generator.image(at: time).image, minContrast: 0))
        }
        duration = length
        self.pictures = pictures
        start = Fingerprint(try await generator.image(at: .zero).image)
        var hasSound = false
        for track in try await video.loadTracks(withMediaType: .audio) where !hasSound {
            hasSound = try await track.load(.segments).contains { !$0.isEmpty }
        }
        self.hasSound = hasSound
    }

    /// The average colour difference, or nil when it is not the same photo or video.
    public func distance(to other: MediaFingerprint) -> Double? {
        let frames = frames, others = other.frames
        guard Self.isSameLength(duration, other.duration), frames.count == others.count else { return nil }
        var distances: [Double] = []
        for (own, their) in zip(frames, others) {
            // A moment that is blank in only one of them is too close to the limit to tell.
            guard let own, let their else { continue }
            guard let distance = own.distance(to: their) else { return nil }
            distances.append(distance)
        }
        guard distances.count * 2 > frames.count else { return nil }
        return distances.reduce(0, +) / Double(distances.count)
    }

    /// True when they look alike, but too much is blank to say that they are the same.
    public func isTooBlankToTell(from other: MediaFingerprint) -> Bool {
        guard Self.isSameLength(duration, other.duration), pictures.count == other.pictures.count,
              distance(to: other) == nil else { return false }
        return zip(pictures, other.pictures).allSatisfy { own, their in
            guard let own, let their else { return true }
            return own.looksLike(their)
        }
    }

    /// A quick look at the length and first picture, to tell whether a video is worth downloading.
    public func mayBeVideo(startingWith poster: CGImage, length: Double) -> Bool {
        guard hasLength(length) else { return false }
        guard let start, let poster = Fingerprint(poster) else { return true }
        return start.difference(to: poster) <= Self.maxPosterDifference
    }

    public func hasLength(_ seconds: Double) -> Bool {
        Self.isSameLength(duration, seconds)
    }

    private static func isSameLength(_ first: Double?, _ second: Double?) -> Bool {
        guard let first, let second else { return first == nil && second == nil }
        return abs(first - second) <= maxLengthDifference
    }
}

/// What is needed to look for a memory among other photos and videos.
public struct MemoryFingerprint: Sendable {
    public let finished: MediaFingerprint
    /// Nil when the memory has no overlay.
    public let withoutOverlay: MediaFingerprint?
    public let pixelWidth: Int
}

extension SnapExport {
    public func fingerprint(of memory: Memory) async throws -> MemoryFingerprint {
        switch memory.kind {
        case .photo: try await photoFingerprint(of: memory)
        case .video: try await videoFingerprint(of: memory)
        }
    }

    private func photoFingerprint(of memory: Memory) async throws -> MemoryFingerprint {
        let photo = try await data(for: memory.main)
        let plain = MediaFingerprint(photo: try PhotoRenderer.preview(photo: photo, overlay: nil, maxPixels: 256))
        let width = PhotoRenderer.pixelWidth(of: photo)
        guard memory.hasOverlay else { return MemoryFingerprint(finished: plain, withoutOverlay: nil, pixelWidth: width) }
        let finished = MediaFingerprint(photo: try await preview(memory, maxPixels: 256))
        return MemoryFingerprint(finished: finished, withoutOverlay: plain, pixelWidth: width)
    }

    private func videoFingerprint(of memory: Memory) async throws -> MemoryFingerprint {
        try await withFiles(of: memory) { files in
            let video = try await prepareVideo(memory, files: files)
            let plain = try await MediaFingerprint(video: video.asset)
            let width = try await VideoRenderer.pixelWidth(of: video.asset)
            guard let composition = video.videoComposition else {
                return MemoryFingerprint(finished: plain, withoutOverlay: nil, pixelWidth: width)
            }
            let finished = try await MediaFingerprint(video: video.asset, composition: composition)
            return MemoryFingerprint(finished: finished, withoutOverlay: plain, pixelWidth: width)
        }
    }
}
