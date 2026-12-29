import SnapCore
import UIKit

@MainActor
final class ThumbnailStore {
    private static let maxPixels = 480
    private let export: SnapExport
    private let cache = NSCache<NSString, UIImage>()

    init(export: SnapExport) {
        self.export = export
        cache.totalCostLimit = 150 << 20
    }

    func cached(_ memory: Memory) -> UIImage? {
        cache.object(forKey: memory.id as NSString)
    }

    func load(_ memory: Memory) async -> UIImage? {
        if let image = cached(memory) { return image }
        // Cells that only flash by while scrolling are cancelled before any work is done.
        try? await Task.sleep(for: .milliseconds(40))
        guard !Task.isCancelled,
              let image = try? await export.preview(memory, maxPixels: Self.maxPixels) else { return nil }
        let thumbnail = UIImage(cgImage: image)
        cache.setObject(thumbnail, forKey: memory.id as NSString, cost: image.bytesPerRow * image.height)
        return thumbnail
    }
}
