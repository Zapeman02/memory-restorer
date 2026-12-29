import AVFoundation
import CoreImage

/// One or more clips played as one video, with their overlays drawn on top.
public struct PreparedVideo: @unchecked Sendable {
    public let asset: AVAsset
    /// Nil when no clip has an overlay, and then nothing has to be re-encoded.
    public let videoComposition: AVVideoComposition?
    /// When each clip ends, in seconds. The last one lasts to the end of the video.
    public let clipEnds: [Double]
}

public enum VideoRenderer {
    public enum Failure: Error { case noVideo, cannotExport }

    public struct Source: @unchecked Sendable {
        let file: URL
        let overlay: CGImage?

        public init(file: URL, overlay: CGImage?) {
            self.file = file
            self.overlay = overlay
        }
    }

    public static func prepare(_ sources: [Source]) async throws -> PreparedVideo {
        let asset: AVAsset
        var ends: [CMTime] = []
        if sources.count == 1 {
            asset = AVURLAsset(url: sources[0].file)
            ends = [.positiveInfinity]
        } else {
            (asset, ends) = try await join(sources.map(\.file))
        }
        guard sources.contains(where: { $0.overlay != nil }) else {
            return PreparedVideo(asset: asset, videoComposition: nil, clipEnds: ends.map(\.seconds))
        }

        let overlays = sources.map { $0.overlay.map { CIImage(cgImage: $0) } }
        let composition = try await AVVideoComposition.videoComposition(with: asset) { [ends] request in
            let photo = request.sourceImage
            let index = ends.firstIndex { request.compositionTime < $0 } ?? ends.count - 1
            guard let overlay = overlays[index] else { return request.finish(with: photo, context: nil) }
            let target = PhotoRenderer.fill(overlay.extent.size, over: photo.extent.size)
            let scale = target.width / overlay.extent.width
            let placed = overlay
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .transformed(by: CGAffineTransform(translationX: photo.extent.minX + target.minX,
                                                   y: photo.extent.minY + target.minY))
            request.finish(with: placed.composited(over: photo).cropped(to: photo.extent), context: nil)
        }
        return PreparedVideo(asset: asset, videoComposition: composition, clipEnds: ends.map(\.seconds))
    }

    /// Writes an MP4 with date and place. The picture is copied as it is unless there is text to draw.
    public static func export(_ video: PreparedVideo, date: Date, place: Place?, to file: URL) async throws {
        var presets = [AVAssetExportPresetHEVCHighestQuality, AVAssetExportPresetHighestQuality]
        if video.videoComposition == nil { presets.insert(AVAssetExportPresetPassthrough, at: 0) }
        for preset in presets {
            try? FileManager.default.removeItem(at: file)
            guard let session = AVAssetExportSession(asset: video.asset, presetName: preset) else { continue }
            session.videoComposition = video.videoComposition
            session.metadata = metadata(date: date, place: place)
            do {
                try await session.export(to: file, as: .mp4)
                try setCreationDate(date, in: file)
                return
            } catch {
                try Task.checkCancellation()
            }
        }
        throw Failure.cannotExport
    }

    static func pixelWidth(of asset: AVAsset) async throws -> Int {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideo }
        let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
        return Int(abs(size.applying(transform).width))
    }

    static func firstFrame(of file: URL, maxPixels: Int) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
        return try await generator.image(at: .zero).image
    }

    private static func join(_ files: [URL]) async throws -> (AVAsset, [CMTime]) {
        let composition = AVMutableComposition()
        guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw Failure.noVideo }
        var audio: AVMutableCompositionTrack?
        var ends: [CMTime] = [], cursor = CMTime.zero
        for file in files {
            let asset = AVURLAsset(url: file)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideo }
            let range = try await track.load(.timeRange)
            if cursor == .zero { video.preferredTransform = try await track.load(.preferredTransform) }
            try video.insertTimeRange(range, of: track, at: cursor)
            if let sound = try await asset.loadTracks(withMediaType: .audio).first {
                audio = audio ?? composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                let soundRange = try await sound.load(.timeRange).intersection(range)
                try audio?.insertTimeRange(soundRange, of: sound, at: cursor)
            }
            cursor = cursor + range.duration
            ends.append(cursor)
        }
        return (composition, ends)
    }

    private static func metadata(date: Date, place: Place?) -> [AVMetadataItem] {
        let created = AVMutableMetadataItem()
        created.identifier = .commonIdentifierCreationDate
        created.value = date.formatted(.iso8601) as NSString
        guard let place else { return [created] }
        let location = AVMutableMetadataItem()
        location.identifier = .commonIdentifierLocation
        location.value = String(format: "%+09.5f%+010.5f/", place.latitude, place.longitude) as NSString
        return [created, location]
    }

    /// Other apps read the date from the movie header, where the export has written today's date.
    static func setCreationDate(_ date: Date, in file: URL) throws {
        let handle = try FileHandle(forUpdating: file)
        defer { try? handle.close() }
        let length = try handle.seekToEnd()
        guard let moov = try findBox("moov", in: handle, from: 0, to: length),
              let header = try findBox("mvhd", in: handle, from: moov.start, to: moov.end) else { return }
        let seconds = UInt64(max(date.timeIntervalSince1970 + 2_082_844_800, 0))
        try handle.seek(toOffset: header.start)
        let isLong = try handle.read(upToCount: 1)?.first == 1
        try handle.seek(toOffset: header.start + 4)
        let bytes = isLong ? withUnsafeBytes(of: seconds.bigEndian) { Data($0) }
                           : withUnsafeBytes(of: UInt32(truncatingIfNeeded: seconds).bigEndian) { Data($0) }
        try handle.write(contentsOf: bytes)
    }

    private static func findBox(_ name: String, in handle: FileHandle, from start: UInt64,
                                to end: UInt64) throws -> (start: UInt64, end: UInt64)? {
        var position = start
        while position + 8 <= end {
            try handle.seek(toOffset: position)
            guard let head = try handle.read(upToCount: 16), head.count >= 8 else { return nil }
            var size = head.prefix(4).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            var headLength: UInt64 = 8
            if size == 1, head.count == 16 {
                size = head.suffix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                headLength = 16
            }
            if size == 0 { size = end - position }
            guard size >= headLength else { return nil }
            if head[head.startIndex + 4..<head.startIndex + 8] == Data(name.utf8) {
                return (position + headLength, position + size)
            }
            position += size
        }
        return nil
    }
}
