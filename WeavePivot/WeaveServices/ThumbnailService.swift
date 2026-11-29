import CoreGraphics
import CryptoKit
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Asynchronous ImageIO downsampling service with bounded LRU memory cache and optional disk cache
/// under `~/Library/Caches/WeavePivot/Thumbnails/` (`DESK-01`, `CLIP-01`, `PRD §5`).
public actor ThumbnailService {
    public enum Mode: Sendable, Equatable {
        case persistent(cacheDirectory: URL)
        case memoryOnly
    }

    public static let standardPixelSizes = [320, 640, 1280]

    public let mode: Mode
    public let maxEntries: Int

    private var cacheGeneration: UInt64 = 0
    private var memoryCache: [String: Data] = [:]
    private var lruOrder: [String] = []

    public init(mode: Mode, maxEntries: Int = 128) {
        self.mode = mode
        self.maxEntries = max(8, maxEntries)
    }

    public static func defaultCacheDirectory() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return caches
            .appendingPathComponent("WeavePivot", isDirectory: true)
            .appendingPathComponent("Thumbnails", isDirectory: true)
    }

    /// Downsamples raw encoded image data into a `CGImage` whose longest edge is at most `maxPixelSize`.
    public static func downsample(data: Data, maxPixelSize: Int = 320) -> CGImage? {
        guard !data.isEmpty, maxPixelSize > 0 else { return nil }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Encodes a downsampled `CGImage` to compact PNG data for Swift-6-safe transfer across actor boundaries.
    public static func encodePNG(from image: CGImage) -> Data? {
        let mutable = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutable,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutable as Data
    }

    /// Returns cached or freshly downsampled PNG bytes for image assets (or nil for non-image payloads).
    public func thumbnailData(
        for asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        maxPixelSize: Int = 320
    ) async -> Data? {
        guard asset.kind == .image else { return nil }

        let key = Self.cacheKey(for: asset, maxPixelSize: maxPixelSize)
        if let cached = memoryCache[key] {
            touchLRU(key)
            return cached
        }

        if repository.mode != .memoryOnly, case .persistent(let cacheDir) = mode {
            let diskURL = cacheDir.appendingPathComponent("\(key).png")
            if let diskData = try? Data(contentsOf: diskURL), !diskData.isEmpty {
                insertMemory(diskData, forKey: key)
                return diskData
            }
        }

        let generation = cacheGeneration
        guard let rawImageData = await loadSourceImageData(for: asset, repository: repository),
              generation == cacheGeneration else {
            return nil
        }
        guard let cgImage = Self.downsample(data: rawImageData, maxPixelSize: maxPixelSize),
              let pngData = Self.encodePNG(from: cgImage) else {
            return nil
        }

        insertMemory(pngData, forKey: key)
        if repository.mode != .memoryOnly, case .persistent(let cacheDir) = mode {
            writeDiskCache(pngData, key: key, directory: cacheDir)
        }
        return pngData
    }

    public func cachedCount() -> Int {
        memoryCache.count
    }

    public func clearMemoryCache() {
        cacheGeneration &+= 1
        memoryCache.removeAll()
        lruOrder.removeAll()
    }

    /// Removes memory and non-symlink disk thumbnails matching deleted assets (`DATA-01`, `ADR-009`).
    public func removeThumbnails(
        for assets: [WeaveAsset],
        pixelSizes: [Int] = ThumbnailService.standardPixelSizes
    ) {
        guard !assets.isEmpty else { return }
        cacheGeneration &+= 1
        let keys = assets.flatMap { asset in
            pixelSizes.map { Self.cacheKey(for: asset, maxPixelSize: $0) }
        }
        let keySet = Set(keys)
        for key in keySet {
            memoryCache.removeValue(forKey: key)
        }
        lruOrder.removeAll { keySet.contains($0) }

        guard case .persistent(let cacheDir) = mode else { return }
        for key in keySet {
            let fileURL = cacheDir.appendingPathComponent("\(key).png")
            Self.removeRegularFileIfPresent(at: fileURL)
        }
    }

    /// Reconciles disk & memory thumbnails against active repository assets, removing unreferenced orphans.
    @discardableResult
    public func reconcileOrphanedThumbnails(
        keeping validAssets: [WeaveAsset],
        pixelSizes: [Int] = ThumbnailService.standardPixelSizes
    ) -> Int {
        cacheGeneration &+= 1
        let validKeys = Set(
            validAssets
                .filter { $0.kind == .image }
                .flatMap { asset in pixelSizes.map { Self.cacheKey(for: asset, maxPixelSize: $0) } }
        )
        for key in Array(memoryCache.keys) where !validKeys.contains(key) {
            memoryCache.removeValue(forKey: key)
        }
        lruOrder.removeAll { !validKeys.contains($0) }

        guard case .persistent(let cacheDir) = mode,
              let entries = try? FileManager.default.contentsOfDirectory(
                  at: cacheDir,
                  includingPropertiesForKeys: nil,
                  options: [.skipsSubdirectoryDescendants]
              ) else {
            return 0
        }

        var removed = 0
        for fileURL in entries where fileURL.pathExtension.lowercased() == "png" {
            let stem = fileURL.deletingPathExtension().lastPathComponent
            guard !validKeys.contains(stem) else { continue }
            if Self.removeRegularFileIfPresent(at: fileURL) {
                removed += 1
            }
        }
        return removed
    }

    public func purgeAllThumbnails() {
        clearMemoryCache()
        guard case .persistent(let cacheDir) = mode,
              let entries = try? FileManager.default.contentsOfDirectory(
                  at: cacheDir,
                  includingPropertiesForKeys: nil,
                  options: [.skipsSubdirectoryDescendants]
              ) else {
            return
        }
        for fileURL in entries where fileURL.pathExtension.lowercased() == "png" {
            _ = Self.removeRegularFileIfPresent(at: fileURL)
        }
    }

    @discardableResult
    private static func removeRegularFileIfPresent(at url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG else {
            return false
        }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }

    private func loadSourceImageData(
        for asset: WeaveAsset,
        repository: SQLiteAssetRepository
    ) async -> Data? {
        switch asset.payloadLocation {
        case .inlineText:
            return nil
        case .managedBlob(let blobID, let ext):
            return try? await repository.readManagedBlob(id: blobID, fileExtension: ext)
        case .externalReference(let bookmarkData, let lastKnownPath):
            guard let url = DeskDragProviderFactory.resolveExternalURL(
                bookmarkData: bookmarkData,
                lastKnownPath: lastKnownPath
            ) else {
                return nil
            }
            guard case .success(let validated) = PathSafetyGuard.validateIncomingFileURL(url) else {
                return nil
            }
            let attrs = try? FileManager.default.attributesOfItem(atPath: validated.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            guard size > 0, size <= 25 * 1024 * 1024 else { return nil }
            return try? Data(contentsOf: validated, options: [.mappedIfSafe])
        }
    }

    private func insertMemory(_ data: Data, forKey key: String) {
        memoryCache[key] = data
        touchLRU(key)
        while lruOrder.count > maxEntries, let oldest = lruOrder.first {
            lruOrder.removeFirst()
            memoryCache.removeValue(forKey: oldest)
        }
    }

    private func touchLRU(_ key: String) {
        lruOrder.removeAll { $0 == key }
        lruOrder.append(key)
    }

    private func writeDiskCache(_ data: Data, key: String, directory: URL) {
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let target = directory.appendingPathComponent("\(key).png")
        try? data.write(to: target, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    }

    private static func cacheKey(for asset: WeaveAsset, maxPixelSize: Int) -> String {
        let material = "\(asset.id.uuidString)|\(asset.contentFingerprint)|\(maxPixelSize)"
        let digest = SHA256.hash(data: Data(material.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
