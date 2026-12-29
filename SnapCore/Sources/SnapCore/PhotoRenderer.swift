import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum PhotoRenderer {
    public enum Failure: Error {
        case unreadablePhoto, cannotEncode
    }

    /// The finished JPEG. Without an overlay the original pixels are kept and only metadata is added.
    public static func render(photo: Data, overlay: Data?, date: Date, place: Place?,
                              timeZone: TimeZone = .current) throws -> Data {
        let tags = tags(date: date, place: place, timeZone: timeZone)
        if overlay == nil, let tagged = addTags(tags, to: photo) { return tagged }

        let image = try preview(photo: photo, overlay: overlay, maxPixels: nil)
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Failure.cannotEncode }
        var properties: [CFString: Any] = tags
        properties[kCGImageDestinationLossyCompressionQuality] = 0.93
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.cannotEncode }
        return output as Data
    }

    /// The photo with its overlay, scaled down when `maxPixels` is set.
    public static func preview(photo: Data, overlay: Data?, maxPixels: Int?) throws -> CGImage {
        guard let base = decode(photo, maxPixels: maxPixels) else { throw Failure.unreadablePhoto }
        return try compose(base, overlay: overlay, maxPixels: maxPixels)
    }

    static func compose(_ base: CGImage, overlay: Data?, maxPixels: Int?) throws -> CGImage {
        guard let overlay = overlay.flatMap({ decode($0, maxPixels: maxPixels) }) else { return base }

        let size = CGSize(width: base.width, height: base.height)
        let baseSpace = base.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        guard let space = baseSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure.cannotEncode }
        context.interpolationQuality = .high
        context.draw(base, in: CGRect(origin: .zero, size: size))
        context.draw(overlay, in: fill(CGSize(width: overlay.width, height: overlay.height), over: size))
        guard let result = context.makeImage() else { throw Failure.cannotEncode }
        return result
    }

    /// Covers the photo and keeps the overlay's proportions, cropping what sticks out.
    static func fill(_ overlay: CGSize, over photo: CGSize) -> CGRect {
        let scale = max(photo.width / overlay.width, photo.height / overlay.height)
        let size = CGSize(width: overlay.width * scale, height: overlay.height * scale)
        return CGRect(x: (photo.width - size.width) / 2, y: (photo.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    static func pixelWidth(of photo: Data) -> Int {
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return 0 }
        return properties[kCGImagePropertyPixelWidth] as? Int ?? 0
    }

    static func canDecode(_ image: Data) -> Bool {
        decode(image, maxPixels: 64) != nil
    }

    private static func decode(_ data: Data, maxPixels: Int?) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        options[kCGImageSourceThumbnailMaxPixelSize] = maxPixels ?? fullSize(of: source)
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func fullSize(of source: CGImageSource) -> Int? {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let sides = [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight].compactMap { properties?[$0] as? Int }
        return sides.max()
    }

    private static func tags(date: Date, place: Place?, timeZone: TimeZone) -> [CFString: Any] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let local = formatter.string(from: date)
        formatter.dateFormat = "xxx"
        let offset = formatter.string(from: date)

        var tags: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: local,
                kCGImagePropertyExifDateTimeDigitized: local,
                kCGImagePropertyExifOffsetTimeOriginal: offset,
                kCGImagePropertyExifOffsetTimeDigitized: offset,
            ],
        ]
        if let place {
            tags[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: abs(place.latitude),
                kCGImagePropertyGPSLatitudeRef: place.latitude < 0 ? "S" : "N",
                kCGImagePropertyGPSLongitude: abs(place.longitude),
                kCGImagePropertyGPSLongitudeRef: place.longitude < 0 ? "W" : "E",
            ] as [CFString: Any]
        }
        return tags
    }

    private static func addTags(_ tags: [CFString: Any], to photo: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil),
              CGImageSourceGetType(source) == UTType.jpeg.identifier as CFString else { return nil }
        let metadata = CGImageMetadataCreateMutable()
        for (dictionary, values) in tags {
            for (key, value) in values as? [CFString: Any] ?? [:] {
                guard CGImageMetadataSetValueMatchingImageProperty(metadata, dictionary, key, value as CFTypeRef)
                else { return nil }
            }
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        let options = [kCGImageDestinationMetadata: metadata, kCGImageDestinationMergeMetadata: true] as CFDictionary
        return CGImageDestinationCopyImageSource(destination, source, options, nil) ? output as Data : nil
    }
}
