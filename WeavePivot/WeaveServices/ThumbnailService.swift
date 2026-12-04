import AVFoundation
import CoreGraphics
import CryptoKit
import Darwin
import Foundation
import ImageIO
import PDFKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Asynchronous thumbnailing service for images, videos, PDFs, and previewable documents with bounded
/// LRU memory cache and optional disk cache under `~/Library/Caches/WeavePivot/Thumbnails/`
/// (`DESK-01`, `CLIP-01`, `PRD §5`).
public actor ThumbnailService {
    public enum Mode: Sendable, Equatable {
        case persistent(cacheDirectory: URL)
        case memoryOnly
    }

    public static let standardPixelSizes = [320, 640, 1280]

    private static let excludedFileExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg", "iso",
        "app", "bundle", "kext", "plugin", "framework", "xpc"
    ]
    private static let previewablePackageExtensions: Set<String> = [
        "pages", "numbers", "key", "rtfd", "playground", "scnassets"
    ]
    private static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "avi", "webm", "ts", "mts", "m2ts", "flv", "wmv", "ogv", "3gp"
    ]

    public let mode: Mode
    public let maxEntries: Int

    private var cacheGeneration: UInt64 = 0
    private var memoryCache: [String: Data] = [:]
    private var lruOrder: [String] = []
    private var failedKeys: Set<String> = []

    public init(mode: Mode, maxEntries: Int = 128) {
        self.mode = mode
        self.maxEntries = max(8, maxEntries)
    }

    /// Returns `true` when an asset is eligible for visual content thumbnail generation.
    /// Archives, bundles, and missing external references are excluded so bespoke Jade glyphs stay intact.
    public static func supportsThumbnail(for asset: WeaveAsset) -> Bool {
        switch asset.kind {
        case .image:
            return asset.sourceAvailability != .missingExternalFile
        case .file:
            guard asset.sourceAvailability != .missingExternalFile else { return false }
            let ext = resolvedFileExtension(for: asset)
            if !ext.isEmpty, excludedFileExtensions.contains(ext) {
                return false
            }
            return true
        case .text, .link:
            return false
        }
    }

    private static func resolvedFileExtension(for asset: WeaveAsset) -> String {
        switch asset.payloadLocation {
        case .externalReference(_, let lastKnownPath):
            let ext = URL(fileURLWithPath: lastKnownPath).pathExtension.lowercased()
            if !ext.isEmpty { return ext }
        case .managedBlob(_, let ext):
            let cleaned = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            if !cleaned.isEmpty { return cleaned }
        case .inlineText:
            break
        }
        return URL(fileURLWithPath: asset.defaultDisplayTitle).pathExtension.lowercased()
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

    /// Streams and downsamples an image file directly from disk via ImageIO without loading full uncompressed pixels.
    public static func downsample(url: URL, maxPixelSize: Int = 320) -> CGImage? {
        guard maxPixelSize > 0,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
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

    /// Returns cached or freshly generated PNG thumbnail bytes for images, videos, PDFs, and previewable files.
    public func thumbnailData(
        for asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        maxPixelSize: Int = 320
    ) async -> Data? {
        guard Self.supportsThumbnail(for: asset) else { return nil }

        let key = Self.cacheKey(for: asset, maxPixelSize: maxPixelSize)
        if let cached = memoryCache[key] {
            touchLRU(key)
            return cached
        }
        if failedKeys.contains(key) {
            return nil
        }

        if repository.mode != .memoryOnly, case .persistent(let cacheDir) = mode {
            let diskURL = cacheDir.appendingPathComponent("\(key).png")
            if let diskData = try? Data(contentsOf: diskURL), !diskData.isEmpty {
                insertMemory(diskData, forKey: key)
                return diskData
            }
        }

        let generation = cacheGeneration
        let outcome = await renderThumbnailCGImage(
            for: asset,
            repository: repository,
            maxPixelSize: maxPixelSize
        )
        guard generation == cacheGeneration else { return nil }

        guard let cgImage = outcome.image,
              let pngData = Self.encodePNG(from: cgImage) else {
            if outcome.cacheFailure {
                recordFailedKey(key)
            }
            return nil
        }

        failedKeys.remove(key)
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
        failedKeys.removeAll()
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
            failedKeys.remove(key)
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
                .filter { Self.supportsThumbnail(for: $0) }
                .flatMap { asset in pixelSizes.map { Self.cacheKey(for: asset, maxPixelSize: $0) } }
        )
        for key in Array(memoryCache.keys) where !validKeys.contains(key) {
            memoryCache.removeValue(forKey: key)
        }
        lruOrder.removeAll { !validKeys.contains($0) }
        failedKeys = failedKeys.intersection(validKeys)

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

    private struct RenderOutcome: Sendable {
        let image: CGImage?
        let cacheFailure: Bool
    }

    private func renderThumbnailCGImage(
        for asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        maxPixelSize: Int
    ) async -> RenderOutcome {
        switch asset.payloadLocation {
        case .inlineText:
            return RenderOutcome(image: nil, cacheFailure: true)

        case .managedBlob(let blobID, let ext):
            guard let data = try? await repository.readManagedBlob(id: blobID, fileExtension: ext),
                  !data.isEmpty else {
                return RenderOutcome(image: nil, cacheFailure: false)
            }
            let normalizedExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            if asset.kind == .image {
                return RenderOutcome(
                    image: Self.downsample(data: data, maxPixelSize: maxPixelSize),
                    cacheFailure: true
                )
            }
            if normalizedExt == "pdf" || UTType(filenameExtension: normalizedExt)?.conforms(to: .pdf) == true {
                if let document = PDFDocument(data: data) {
                    return RenderOutcome(
                        image: Self.renderPDFThumbnail(document: document, maxPixelSize: maxPixelSize),
                        cacheFailure: true
                    )
                }
                return RenderOutcome(image: nil, cacheFailure: true)
            }
            if UTType(filenameExtension: normalizedExt)?.conforms(to: .image) == true {
                return RenderOutcome(
                    image: Self.downsample(data: data, maxPixelSize: maxPixelSize),
                    cacheFailure: true
                )
            }
            return RenderOutcome(image: nil, cacheFailure: true)

        case .externalReference(let bookmarkData, let lastKnownPath):
            guard let resolvedURL = DeskDragProviderFactory.resolveExternalURL(
                bookmarkData: bookmarkData,
                lastKnownPath: lastKnownPath
            ) else {
                return RenderOutcome(image: nil, cacheFailure: false)
            }
            guard case .success(let validatedURL) = PathSafetyGuard.validateIncomingFileURL(resolvedURL),
                  FileManager.default.fileExists(atPath: validatedURL.path) else {
                return RenderOutcome(image: nil, cacheFailure: false)
            }
            let values = try? validatedURL.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .contentTypeKey, .fileSizeKey])
            let ext = validatedURL.pathExtension.lowercased()
            if Self.excludedFileExtensions.contains(ext) {
                return RenderOutcome(image: nil, cacheFailure: true)
            }
            if values?.isDirectory == true {
                let isPreviewablePackage = (values?.isPackage == true) && Self.previewablePackageExtensions.contains(ext)
                guard isPreviewablePackage else {
                    return RenderOutcome(image: nil, cacheFailure: true)
                }
            }

            let utType = values?.contentType ?? UTType(filenameExtension: ext)
            let isImage = asset.kind == .image || (utType?.conforms(to: .image) == true)
            let isVideo = Self.videoExtensions.contains(ext)
                || (utType?.conforms(to: .movie) == true)
                || (utType?.conforms(to: .video) == true)
            let isPDF = ext == "pdf" || (utType?.conforms(to: .pdf) == true)

            if isImage {
                let fileSize = Int64(values?.fileSize ?? 0)
                if fileSize == 0 || fileSize <= 64 * 1024 * 1024,
                   let direct = Self.downsample(url: validatedURL, maxPixelSize: maxPixelSize) {
                    return RenderOutcome(image: direct, cacheFailure: false)
                }
                let qlImage = await Self.renderQuickLookThumbnail(at: validatedURL, maxPixelSize: maxPixelSize)
                return RenderOutcome(image: qlImage, cacheFailure: true)
            }

            if isVideo {
                if let frame = await Self.renderVideoThumbnail(at: validatedURL, maxPixelSize: maxPixelSize) {
                    return RenderOutcome(image: frame, cacheFailure: false)
                }
                let qlImage = await Self.renderQuickLookThumbnail(at: validatedURL, maxPixelSize: maxPixelSize)
                return RenderOutcome(image: qlImage, cacheFailure: true)
            }

            if isPDF {
                if let document = PDFDocument(url: validatedURL),
                   let pageImage = Self.renderPDFThumbnail(document: document, maxPixelSize: maxPixelSize) {
                    return RenderOutcome(image: pageImage, cacheFailure: false)
                }
                let qlImage = await Self.renderQuickLookThumbnail(at: validatedURL, maxPixelSize: maxPixelSize)
                return RenderOutcome(image: qlImage, cacheFailure: true)
            }

            let qlImage = await Self.renderQuickLookThumbnail(at: validatedURL, maxPixelSize: maxPixelSize)
            return RenderOutcome(image: qlImage, cacheFailure: true)
        }
    }

    /// Renders page 1 of a PDF document directly into a bounded `CGContext` (zero AppKit UI dependency).
    private static func renderPDFThumbnail(document: PDFDocument, maxPixelSize: Int) -> CGImage? {
        guard let page = document.page(at: 0), maxPixelSize > 0 else { return nil }
        let pageRect = page.bounds(for: .mediaBox)
        guard pageRect.width > 0, pageRect.height > 0 else { return nil }
        let scale = min(CGFloat(maxPixelSize) / max(pageRect.width, pageRect.height), 4.0)
        let width = max(1, Int((pageRect.width * scale).rounded()))
        let height = max(1, Int((pageRect.height * scale).rounded()))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.saveGState()
        context.scaleBy(x: CGFloat(width) / pageRect.width, y: CGFloat(height) / pageRect.height)
        context.translateBy(x: -pageRect.origin.x, y: -pageRect.origin.y)
        page.draw(with: .mediaBox, to: context)
        context.restoreGState()
        return context.makeImage()
    }

    /// Extracts a single orientation-corrected poster frame from a local video without loading the file into RAM.
    private static func renderVideoThumbnail(at url: URL, maxPixelSize: Int) async -> CGImage? {
        guard maxPixelSize > 0 else { return nil }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        let targetTime: CMTime
        if let duration = try? await asset.load(.duration),
           duration.isNumeric, duration.seconds.isFinite, duration.seconds > 0.2 {
            targetTime = CMTime(seconds: min(1.0, duration.seconds * 0.12), preferredTimescale: 600)
        } else {
            targetTime = .zero
        }

        if let result = try? await generator.image(at: targetTime) {
            return result.image
        }
        if targetTime != .zero, let fallback = try? await generator.image(at: .zero) {
            return fallback.image
        }
        return nil
    }

    /// Requests a true content thumbnail from macOS `QLThumbnailGenerator`, rejecting generic file icons.
    private static func renderQuickLookThumbnail(at url: URL, maxPixelSize: Int) async -> CGImage? {
        guard maxPixelSize > 0 else { return nil }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: maxPixelSize, height: maxPixelSize),
            scale: 1.0,
            representationTypes: .thumbnail
        )
        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                guard let representation,
                      representation.type == .thumbnail || representation.type == .lowQualityThumbnail else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: representation.cgImage)
            }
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

    private func recordFailedKey(_ key: String) {
        if failedKeys.count >= maxEntries * 2 {
            failedKeys.removeAll(keepingCapacity: true)
        }
        failedKeys.insert(key)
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
        let blobPart = asset.payloadLocation.ownedBlobID?.uuidString ?? ""
        let material = "\(asset.id.uuidString)|\(asset.contentFingerprint)|\(blobPart)|\(maxPixelSize)"
        let digest = SHA256.hash(data: Data(material.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
