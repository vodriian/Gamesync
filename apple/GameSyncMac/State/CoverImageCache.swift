import AppKit
import GameSyncCore
import ImageIO

/// Bounded in-memory cover image cache with ImageIO downsampling so scrolling
/// thousands of covers never decodes full JPEGs on the main UI layout pass.
@MainActor
final class CoverImageCache {
    static let shared = CoverImageCache()

    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 400
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()

    private init() {}

    func image(for resource: String?, maxPixelSize: Int = 640) -> NSImage? {
        guard let resource, !resource.isEmpty else { return nil }
        let key = "\(resource)@\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let url = DemoLibrary.coverURL(for: resource) else { return nil }
        guard let downsampled = Self.downsample(url: url, maxPixelSize: maxPixelSize) else {
            return nil
        }
        let estimatedBytes = maxPixelSize * maxPixelSize * 4
        cache.setObject(downsampled, forKey: key, cost: estimatedBytes)
        return downsampled
    }

    private static func downsample(url: URL, maxPixelSize: Int) -> NSImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
