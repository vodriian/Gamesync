import AppKit
import GameSyncCore
import ImageIO

/// Resolves app-managed storage paths for macOS (`~/Library/Application Support/GameSync/`).
/// Kept separate from the legacy Rust app's `app.GameSync.GameSync` directory so imports stay non-destructive.
enum AppStoragePaths {
    static var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("GameSync", isDirectory: true)
    }

    static var databaseURL: URL {
        rootDirectory.appendingPathComponent("library.sqlite")
    }

    static var coversDirectory: URL {
        rootDirectory.appendingPathComponent("Covers", isDirectory: true)
    }

    static func ensureDirectoriesExist() throws {
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: coversDirectory, withIntermediateDirectories: true)
    }
}

/// Bounded in-memory cover image cache with ImageIO downsampling.
/// Supports both imported local covers (`local:<filename>`) and bundled demo covers (`covers/<id>.jpg`).
@MainActor
final class CoverImageCache {
    static let shared = CoverImageCache()

    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 500
        cache.totalCostLimit = 112 * 1024 * 1024
        return cache
    }()

    private init() {}

    func image(for resource: String?, maxPixelSize: Int = 640) -> NSImage? {
        guard let resource, !resource.isEmpty else { return nil }
        let key = "\(resource)@\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let resolvedURL: URL?
        if resource.hasPrefix("local:") {
            let filename = String(resource.dropFirst("local:".count))
            let url = AppStoragePaths.coversDirectory.appendingPathComponent(filename)
            resolvedURL = FileManager.default.fileExists(atPath: url.path) ? url : nil
        } else {
            resolvedURL = DemoLibrary.coverURL(for: resource)
        }

        guard let url = resolvedURL,
              let downsampled = Self.downsample(url: url, maxPixelSize: maxPixelSize) else {
            return nil
        }
        let estimatedBytes = maxPixelSize * maxPixelSize * 4
        cache.setObject(downsampled, forKey: key, cost: estimatedBytes)
        return downsampled
    }

    func clear() {
        cache.removeAllObjects()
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
