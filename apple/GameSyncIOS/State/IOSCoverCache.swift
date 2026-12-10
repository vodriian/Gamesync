import Foundation
import GameSyncCore
import ImageIO
import UIKit

enum IOSStoragePaths {
    static var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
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

/// Bounded downsampled UIImage cache for smooth 120 Hz scrolling on iPhone and iPad.
@MainActor
final class IOSCoverCache {
    static let shared = IOSCoverCache()

    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 350
        cache.totalCostLimit = 80 * 1024 * 1024
        return cache
    }()

    private init() {}

    func image(for resource: String?, maxPixelSize: Int = 560) -> UIImage? {
        guard let resource, !resource.isEmpty else { return nil }
        let key = "\(resource)@\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let resolvedURL: URL?
        if resource.hasPrefix("local:") {
            let filename = String(resource.dropFirst("local:".count))
            let url = IOSStoragePaths.coversDirectory.appendingPathComponent(filename)
            resolvedURL = FileManager.default.fileExists(atPath: url.path) ? url : nil
        } else {
            resolvedURL = DemoLibrary.coverURL(for: resource)
        }

        guard let url = resolvedURL,
              let downsampled = Self.downsample(url: url, maxPixelSize: maxPixelSize) else {
            return nil
        }
        cache.setObject(downsampled, forKey: key, cost: maxPixelSize * maxPixelSize * 4)
        return downsampled
    }

    func clear() {
        cache.removeAllObjects()
    }

    private static func downsample(url: URL, maxPixelSize: Int) -> UIImage? {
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
        return UIImage(cgImage: cgImage)
    }
}
