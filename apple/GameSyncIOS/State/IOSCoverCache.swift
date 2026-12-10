import Foundation
import GameSyncCore
import ImageIO
import SwiftUI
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

    static var mediaCacheDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("GameSync/MediaCache", isDirectory: true)
    }

    static func ensureDirectoriesExist() throws {
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: coversDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mediaCacheDirectory, withIntermediateDirectories: true)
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
    private var auraColorCache: [String: Color] = [:]

    private init() {}

    func auraColor(for resource: String?) -> Color {
        guard let resource, !resource.isEmpty else {
            return Color(red: 0.42, green: 0.49, blue: 0.68)
        }
        if let cached = auraColorCache[resource] {
            return cached
        }
        guard let img = image(for: resource, maxPixelSize: 64),
              let sampled = Self.dominantAccentColor(from: img) else {
            return Color(red: 0.42, green: 0.49, blue: 0.68)
        }
        auraColorCache[resource] = sampled
        return sampled
    }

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
        auraColorCache.removeAll()
    }

    private static func dominantAccentColor(from image: UIImage) -> Color? {
        guard let cgImage = image.cgImage else { return nil }
        let side = 12
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Weight more saturated mid-tone pixels higher so dark margins or white logos don't wash out the aura.
        var rSum = 0.0, gSum = 0.0, bSum = 0.0, wSum = 0.0
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let r = Double(bytes[i]) / 255.0
            let g = Double(bytes[i + 1]) / 255.0
            let b = Double(bytes[i + 2]) / 255.0
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let sat = maxC > 0 ? (maxC - minC) / maxC : 0
            let luma = 0.299 * r + 0.587 * g + 0.114 * b
            let midToneBonus = (luma > 0.15 && luma < 0.88) ? 1.0 : 0.25
            let weight = (0.15 + sat * sat * 2.4) * midToneBonus
            rSum += r * weight
            gSum += g * weight
            bSum += b * weight
            wSum += weight
        }
        guard wSum > 0 else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        UIColor(red: rSum / wSum, green: gSum / wSum, blue: bSum / wSum, alpha: 1.0)
            .getHue(&h, saturation: &s, brightness: &br, alpha: &a)
        let boosted = UIColor(
            hue: h,
            saturation: min(0.85, max(0.38, s * 1.18)),
            brightness: min(0.92, max(0.55, br * 1.08)),
            alpha: 1.0
        )
        return Color(uiColor: boosted)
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

/// Persistent disk + memory cache for remote screenshots and trailer thumbnails on iOS.
@MainActor
final class IOSRemoteMediaCache {
    static let shared = IOSRemoteMediaCache()

    private let memoryCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 180
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    private init() {
        try? FileManager.default.createDirectory(at: IOSStoragePaths.mediaCacheDirectory, withIntermediateDirectories: true)
    }

    func cachedImage(for urlString: String, maxPixelSize: Int = 720) -> UIImage? {
        let key = "\(urlString)@\(maxPixelSize)" as NSString
        return memoryCache.object(forKey: key)
    }

    func loadImage(for urlString: String, maxPixelSize: Int = 720) async -> UIImage? {
        let key = "\(urlString)@\(maxPixelSize)" as NSString
        if let existing = memoryCache.object(forKey: key) {
            return existing
        }
        guard let remoteURL = URL(string: urlString) else { return nil }
        let diskURL = Self.diskURL(for: urlString)

        if FileManager.default.fileExists(atPath: diskURL.path),
           let decoded = await Self.downsampleAsync(url: diskURL, maxPixelSize: maxPixelSize) {
            memoryCache.setObject(decoded, forKey: key, cost: maxPixelSize * maxPixelSize * 4)
            return decoded
        }

        guard let (data, response) = try? await URLSession.shared.data(from: remoteURL),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              !data.isEmpty else {
            return nil
        }

        try? FileManager.default.createDirectory(at: IOSStoragePaths.mediaCacheDirectory, withIntermediateDirectories: true)
        try? data.write(to: diskURL, options: .atomic)

        guard let decoded = await Self.downsampleAsync(url: diskURL, maxPixelSize: maxPixelSize) else {
            return nil
        }
        memoryCache.setObject(decoded, forKey: key, cost: maxPixelSize * maxPixelSize * 4)
        return decoded
    }

    private static func diskURL(for urlString: String) -> URL {
        var h1: UInt64 = 0xcbf29ce484222325
        var h2: UInt64 = 0x84222325cbf29ce4
        for b in urlString.utf8 {
            h1 ^= UInt64(b)
            h1 &*= 0x100000001b3
            h2 &*= 0x100000001b3
            h2 ^= UInt64(b)
        }
        let name = String(format: "%016llx%016llx.img", h1, h2)
        return IOSStoragePaths.mediaCacheDirectory.appendingPathComponent(name)
    }

    private nonisolated static func downsampleAsync(url: URL, maxPixelSize: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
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
        }.value
    }
}

struct IOSCachedRemoteImage: View {
    let urlString: String
    var maxPixelSize: Int = 720

    @State private var loadedImage: UIImage?

    var body: some View {
        let resolved = loadedImage ?? IOSRemoteMediaCache.shared.cachedImage(for: urlString, maxPixelSize: maxPixelSize)
        Group {
            if let resolved {
                Image(uiImage: resolved)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(.secondarySystemGroupedBackground)
                    Image(systemName: "photo")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .task(id: urlString) {
            if IOSRemoteMediaCache.shared.cachedImage(for: urlString, maxPixelSize: maxPixelSize) == nil {
                loadedImage = await IOSRemoteMediaCache.shared.loadImage(for: urlString, maxPixelSize: maxPixelSize)
            }
        }
    }
}
