import AppKit
import GameSyncCore
import ImageIO
import SwiftUI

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

/// Bounded in-memory cover image cache with off-main-thread ImageIO downsampling.
/// Supports both imported local covers (`local:<filename>`) and bundled demo covers (`covers/<id>.jpg`).
///
/// Unifies requests into two pixel buckets (`160` for Table/Board rows, `480` for Grid/Cards/Hero)
/// so switching views reuses already-decoded covers instead of decoding 4+ copies per game.
@MainActor
final class CoverImageCache {
    static let shared = CoverImageCache()

    private static let thumbnailBucket = 160
    private static let cardBucket = 480

    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 240
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
    private var auraColorCache: [String: Color] = [:]
    /// Bounded worker queue so fast scrolling never floods libdispatch with hundreds of concurrent ImageIO decodes.
    private static let decodeLimiter = DecodeConcurrencyLimiter(maxConcurrent: 4)

    private init() {}

    static func bucketSize(for requested: Int) -> Int {
        requested <= 200 ? thumbnailBucket : cardBucket
    }

    func auraColor(for resource: String?) -> Color {
        guard let resource, !resource.isEmpty else {
            return Color(red: 0.42, green: 0.49, blue: 0.68)
        }
        if let cached = auraColorCache[resource] {
            return cached
        }
        // Prefer an already-cached image to avoid synchronous disk I/O on the main thread.
        if let existing = cachedImage(for: resource, maxPixelSize: Self.thumbnailBucket),
           let sampled = Self.dominantAccentColor(from: existing) {
            auraColorCache[resource] = sampled
            return sampled
        }
        guard let url = Self.resolveURL(for: resource, coversDirectory: AppStoragePaths.coversDirectory),
              let decoded = Self.downsample(url: url, maxPixelSize: Self.thumbnailBucket),
              let sampled = Self.dominantAccentColor(from: NSImage(cgImage: decoded.cgImage, size: NSSize(width: decoded.cgImage.width, height: decoded.cgImage.height))) else {
            return Color(red: 0.42, green: 0.49, blue: 0.68)
        }
        auraColorCache[resource] = sampled
        return sampled
    }

    /// Synchronous memory-only lookup. Never touches disk or ImageIO on the main thread.
    /// When requesting a thumbnail bucket, also reuses an already-cached card image to avoid
    /// re-decoding when switching from Grid/Cards to Board/Table.
    func cachedImage(for resource: String?, maxPixelSize: Int = 480) -> NSImage? {
        guard let resource, !resource.isEmpty else { return nil }
        let bucket = Self.bucketSize(for: maxPixelSize)
        let key = "\(resource)@\(bucket)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        if bucket == Self.thumbnailBucket {
            let largerKey = "\(resource)@\(Self.cardBucket)" as NSString
            if let larger = cache.object(forKey: largerKey) {
                return larger
            }
        }
        return nil
    }

    /// Decodes a cover off `@MainActor` with cancellation support for fast scrolling.
    func loadImage(for resource: String?, maxPixelSize: Int = 480) async -> NSImage? {
        guard let resource, !resource.isEmpty else { return nil }
        if let existing = cachedImage(for: resource, maxPixelSize: maxPixelSize) {
            return existing
        }
        let bucket = Self.bucketSize(for: maxPixelSize)
        let key = "\(resource)@\(bucket)" as NSString
        let coversDir = AppStoragePaths.coversDirectory

        guard let result: DecodedCover = await Self.decodeLimiter.run({
            guard !Task.isCancelled else { return nil }
            guard let url = Self.resolveURL(for: resource, coversDirectory: coversDir) else {
                return nil
            }
            return Self.downsample(url: url, maxPixelSize: bucket)
        }) else {
            return nil
        }

        let image = NSImage(
            cgImage: result.cgImage,
            size: NSSize(width: result.cgImage.width, height: result.cgImage.height)
        )
        cache.setObject(image, forKey: key, cost: result.byteCost)
        return image
    }

    func clear() {
        cache.removeAllObjects()
        auraColorCache.removeAll()
    }

    private nonisolated static func resolveURL(
        for resource: String,
        coversDirectory: URL
    ) -> URL? {
        if resource.hasPrefix("local:") {
            let filename = String(resource.dropFirst("local:".count))
            let url = coversDirectory.appendingPathComponent(filename)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        return DemoLibrary.coverURL(for: resource)
    }

    private static func dominantAccentColor(from image: NSImage) -> Color? {
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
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
        let base = NSColor(srgbRed: rSum / wSum, green: gSum / wSum, blue: bSum / wSum, alpha: 1.0)
        var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        base.getHue(&h, saturation: &s, brightness: &br, alpha: &a)
        let boosted = NSColor(
            calibratedHue: h,
            saturation: min(0.85, max(0.38, s * 1.18)),
            brightness: min(0.92, max(0.55, br * 1.08)),
            alpha: 1.0
        )
        return Color(nsColor: boosted)
    }

    private nonisolated static func downsample(url: URL, maxPixelSize: Int) -> DecodedCover? {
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
        let byteCost = max(1, cgImage.bytesPerRow * cgImage.height)
        return DecodedCover(cgImage: cgImage, byteCost: byteCost)
    }
}

private struct DecodedCover: Sendable {
    let cgImage: CGImage
    let byteCost: Int
}

/// Limits concurrent off-main-thread ImageIO decodes and drops cancelled tasks before decoding.
private actor DecodeConcurrencyLimiter {
    private let maxConcurrent: Int
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(maxConcurrent: Int) {
        self.maxConcurrent = maxConcurrent
    }

    func run<T: Sendable>(_ work: @escaping @Sendable () -> T?) async -> T? {
        if Task.isCancelled { return nil }
        await acquire()
        defer { release() }
        if Task.isCancelled { return nil }
        return await Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return nil }
            return work()
        }.value
    }

    private func acquire() async {
        if active < maxConcurrent {
            active += 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func release() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            active = max(0, active - 1)
        }
    }
}

/// Persistent disk + memory cache for remote screenshots and trailer thumbnails so About never re-downloads images.
@MainActor
final class RemoteMediaImageCache {
    static let shared = RemoteMediaImageCache()

    private let memoryCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 80
        cache.totalCostLimit = 36 * 1024 * 1024
        return cache
    }()

    private init() {
        try? FileManager.default.createDirectory(at: AppStoragePaths.mediaCacheDirectory, withIntermediateDirectories: true)
    }

    func cachedImage(for urlString: String, maxPixelSize: Int = 720) -> NSImage? {
        let key = "\(urlString)@\(maxPixelSize)" as NSString
        return memoryCache.object(forKey: key)
    }

    func loadImage(for urlString: String, maxPixelSize: Int = 720) async -> NSImage? {
        let key = "\(urlString)@\(maxPixelSize)" as NSString
        if let existing = memoryCache.object(forKey: key) {
            return existing
        }
        guard let remoteURL = URL(string: urlString) else { return nil }
        let diskURL = Self.diskURL(for: urlString)

        if FileManager.default.fileExists(atPath: diskURL.path),
           let decoded = await Self.downsampleAsync(url: diskURL, maxPixelSize: maxPixelSize) {
            let image = NSImage(cgImage: decoded.cgImage, size: NSSize(width: decoded.cgImage.width, height: decoded.cgImage.height))
            memoryCache.setObject(image, forKey: key, cost: decoded.byteCost)
            return image
        }

        guard let (data, response) = try? await URLSession.shared.data(from: remoteURL),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              !data.isEmpty else {
            return nil
        }

        try? FileManager.default.createDirectory(at: AppStoragePaths.mediaCacheDirectory, withIntermediateDirectories: true)
        try? data.write(to: diskURL, options: .atomic)

        guard let decoded = await Self.downsampleAsync(url: diskURL, maxPixelSize: maxPixelSize) else {
            return nil
        }
        let image = NSImage(cgImage: decoded.cgImage, size: NSSize(width: decoded.cgImage.width, height: decoded.cgImage.height))
        memoryCache.setObject(image, forKey: key, cost: decoded.byteCost)
        return image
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
        return AppStoragePaths.mediaCacheDirectory.appendingPathComponent(name)
    }

    private nonisolated static func downsampleAsync(url: URL, maxPixelSize: Int) async -> (cgImage: CGImage, byteCost: Int)? {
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
            let byteCost = max(1, cgImage.bytesPerRow * cgImage.height)
            return (cgImage, byteCost)
        }.value
    }
}

struct CachedRemoteImage: View {
    let urlString: String
    var maxPixelSize: Int = 720

    @State private var loadedImage: NSImage?

    var body: some View {
        let resolved = loadedImage ?? RemoteMediaImageCache.shared.cachedImage(for: urlString, maxPixelSize: maxPixelSize)
        Group {
            if let resolved {
                Image(nsImage: resolved)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(nsColor: .controlBackgroundColor)
                    Image(systemName: "photo")
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .task(id: urlString) {
            if RemoteMediaImageCache.shared.cachedImage(for: urlString, maxPixelSize: maxPixelSize) == nil {
                loadedImage = await RemoteMediaImageCache.shared.loadImage(for: urlString, maxPixelSize: maxPixelSize)
            }
        }
    }
}
