import AVFoundation
import CoreGraphics
import CoreText
import CryptoKit
import Darwin
import Foundation
import ImageIO
import PDFKit
import QuickLookThumbnailing
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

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

    public nonisolated let mode: Mode
    public nonisolated let maxEntries: Int
    public let maxDiskBytes: Int64
    public let maxDiskFiles: Int
    public let maxConcurrentRenders: Int

    private var cacheGeneration: UInt64 = 0
    private var keyEpochs: [String: UInt64] = [:]
    private var memoryCache: [String: Data] = [:]
    private var lruOrder: [String] = []
    private var failedKeys: Set<String> = []
    private var inFlightTasks: [String: Task<Data?, Never>] = [:]
    private var activeRenderCount: Int = 0
    private var renderWaiters: [CheckedContinuation<Void, Never>] = []
    private var diskWritesSinceSweep: Int = 0

    public init(
        mode: Mode,
        maxEntries: Int = 128,
        maxDiskBytes: Int64 = 128 * 1024 * 1024,
        maxDiskFiles: Int = 2_000,
        maxConcurrentRenders: Int = 4
    ) {
        self.mode = mode
        self.maxEntries = max(8, maxEntries)
        self.maxDiskBytes = max(1024 * 1024, maxDiskBytes)
        self.maxDiskFiles = max(32, maxDiskFiles)
        self.maxConcurrentRenders = max(1, min(8, maxConcurrentRenders))
    }

    /// Returns `true` when an external file path is eligible for visual content thumbnail generation.
    public static func supportsFilePathThumbnail(_ path: String) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        if !ext.isEmpty, excludedFileExtensions.contains(ext) {
            return false
        }
        return true
    }

    /// Returns `true` when an asset is eligible for visual content thumbnail generation.
    /// Archives, bundles, and missing external references are excluded so bespoke Jade glyphs stay intact.
    public static func supportsThumbnail(for asset: WeaveAsset) -> Bool {
        switch asset.kind {
        case .image:
            return asset.sourceAvailability != .missingExternalFile
        case .file:
            guard asset.sourceAvailability != .missingExternalFile else { return false }
            if asset.isMultiFileBundle {
                return asset.allExternalFilePaths.prefix(8).contains(where: { Self.supportsFilePathThumbnail($0) })
            }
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

    /// Eagerly decompresses encoded PNG/JPEG/HEIC thumbnail bytes into a ready-to-composite `CGImage`
    /// so AppKit / SwiftUI never stall the main thread lazily decoding pixels on Frame 0.
    public static func decodeEagerCGImage(from data: Data) -> CGImage? {
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary)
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

    /// Returns a pre-decoded `CGImage` thumbnail (pixels already decompressed off the main thread).
    public func decodedThumbnailCGImage(
        for asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        maxPixelSize: Int = 320
    ) async -> CGImage? {
        guard let data = await thumbnailData(for: asset, repository: repository, maxPixelSize: maxPixelSize) else {
            return nil
        }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Self.decodeEagerCGImage(from: data))
            }
        }
    }

    /// Returns a pre-decoded `CGImage` thumbnail for a local file path (pixels decompressed off the main thread).
    public func decodedThumbnailCGImage(
        forFilePath path: String,
        maxPixelSize: Int = 240
    ) async -> CGImage? {
        guard let data = await thumbnailData(forFilePath: path, maxPixelSize: maxPixelSize) else {
            return nil
        }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Self.decodeEagerCGImage(from: data))
            }
        }
    }

    /// Returns cached or freshly generated PNG thumbnail bytes for images, videos, PDFs, and previewable files.
    /// Deduplicates concurrent requests for the same key and offloads decoding off the actor executor (`P2-15`).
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

        if let existingTask = inFlightTasks[key] {
            return await existingTask.value
        }

        let generation = cacheGeneration
        let keyEpoch = keyEpochs[key] ?? 0
        let repoMode = repository.mode
        let serviceMode = mode

        let task = Task<Data?, Never> { [self] in
            await self.acquireRenderSlot()
            defer {
                self.releaseRenderSlot()
            }

            if repoMode != .memoryOnly, case .persistent(let cacheDir) = serviceMode {
                let diskURL = cacheDir.appendingPathComponent("\(key).png")
                let diskData: Data? = await Task.detached(priority: .utility) {
                    guard let data = WeaveBoundaryDiagnostics.run(
                        domain: .thumbnail,
                        operation: "diskCache.read",
                        suppressNotFound: true,
                        { try Data(contentsOf: diskURL) }
                    ), !data.isEmpty else { return nil }
                    WeaveBoundaryDiagnostics.run(
                        domain: .thumbnail,
                        operation: "diskCache.touchMTime",
                        suppressNotFound: true
                    ) {
                        try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: diskURL.path)
                    }
                    return data
                }.value
                if let diskData {
                    return self.commitThumbnail(
                        diskData,
                        forKey: key,
                        generation: generation,
                        keyEpoch: keyEpoch,
                        writeToDisk: false,
                        cacheDirectory: nil
                    )
                }
            }

            let outcome = await Self.renderThumbnailCGImageOffActor(
                for: asset,
                repository: repository,
                maxPixelSize: maxPixelSize
            )
            let pngData: Data? = await Task.detached(priority: .utility) {
                guard let cgImage = outcome.image else { return nil }
                return Self.encodePNG(from: cgImage)
            }.value

            guard let pngData else {
                self.finishFailedThumbnail(
                    forKey: key,
                    generation: generation,
                    keyEpoch: keyEpoch,
                    cacheFailure: outcome.cacheFailure
                )
                return nil
            }

            let cacheDir: URL? = if outcome.allowsDiskCache, repoMode != .memoryOnly,
                                  case .persistent(let dir) = serviceMode {
                dir
            } else {
                nil
            }
            return self.commitThumbnail(
                pngData,
                forKey: key,
                generation: generation,
                keyEpoch: keyEpoch,
                writeToDisk: cacheDir != nil,
                cacheDirectory: cacheDir
            )
        }

        inFlightTasks[key] = task
        let result = await task.value
        if inFlightTasks[key] == task {
            inFlightTasks.removeValue(forKey: key)
        }
        return result
    }

    /// Returns cached or freshly generated PNG thumbnail bytes for a single external file path
    /// (used to populate fanned real previews inside multi-file `folioSlipcase` cards and Inspector lists).
    /// Strictly bounded to in-memory LRU cache (`writeToDisk: false`) so transient bundle entries never orphan disk files.
    public func thumbnailData(
        forFilePath path: String,
        maxPixelSize: Int = 240
    ) async -> Data? {
        guard maxPixelSize > 0, Self.supportsFilePathThumbnail(path) else { return nil }
        let key = Self.filePathCacheKey(for: path, maxPixelSize: maxPixelSize)
        if let cached = memoryCache[key] {
            touchLRU(key)
            return cached
        }
        if failedKeys.contains(key) {
            return nil
        }
        if let existingTask = inFlightTasks[key] {
            return await existingTask.value
        }

        let generation = cacheGeneration
        let keyEpoch = keyEpochs[key] ?? 0
        let url = URL(fileURLWithPath: path)

        let task = Task<Data?, Never> { [self] in
            await self.acquireRenderSlot()
            defer {
                self.releaseRenderSlot()
            }
            let outcome = await Self.renderExternalURLThumbnailOffActor(
                url: url,
                forceImage: false,
                maxPixelSize: maxPixelSize
            )
            let pngData: Data? = await Task.detached(priority: .utility) {
                guard let cgImage = outcome.image else { return nil }
                return Self.encodePNG(from: cgImage)
            }.value
            guard let pngData else {
                self.finishFailedThumbnail(
                    forKey: key,
                    generation: generation,
                    keyEpoch: keyEpoch,
                    cacheFailure: outcome.cacheFailure
                )
                return nil
            }
            return self.commitThumbnail(
                pngData,
                forKey: key,
                generation: generation,
                keyEpoch: keyEpoch,
                writeToDisk: false,
                cacheDirectory: nil
            )
        }

        inFlightTasks[key] = task
        let result = await task.value
        if inFlightTasks[key] == task {
            inFlightTasks.removeValue(forKey: key)
        }
        return result
    }

    private func acquireRenderSlot() async {
        if activeRenderCount < maxConcurrentRenders {
            activeRenderCount += 1
            return
        }
        await withCheckedContinuation { continuation in
            renderWaiters.append(continuation)
        }
        // Slot ownership is transferred directly by `releaseRenderSlot()`, keeping
        // `activeRenderCount <= maxConcurrentRenders` strictly invariant across actor reentrancy.
    }

    private func releaseRenderSlot() {
        if !renderWaiters.isEmpty {
            let next = renderWaiters.removeFirst()
            next.resume()
        } else {
            activeRenderCount = max(0, activeRenderCount - 1)
        }
    }

    private func commitThumbnail(
        _ data: Data,
        forKey key: String,
        generation: UInt64,
        keyEpoch: UInt64,
        writeToDisk: Bool,
        cacheDirectory: URL?
    ) -> Data? {
        guard generation == cacheGeneration, (keyEpochs[key] ?? 0) == keyEpoch else {
            return nil
        }
        failedKeys.remove(key)
        insertMemory(data, forKey: key)
        if writeToDisk, let cacheDirectory {
            diskWritesSinceSweep += 1
            let shouldSweep = diskWritesSinceSweep >= 16
            if shouldSweep { diskWritesSinceSweep = 0 }
            let maxBytes = maxDiskBytes
            let maxFiles = maxDiskFiles
            Task.detached(priority: .utility) {
                Self.writeDiskCacheOffActor(data, key: key, directory: cacheDirectory)
                if shouldSweep {
                    Self.enforceDiskCacheLimit(in: cacheDirectory, maxBytes: maxBytes, maxFiles: maxFiles)
                }
            }
        }
        return data
    }

    private func finishFailedThumbnail(
        forKey key: String,
        generation: UInt64,
        keyEpoch: UInt64,
        cacheFailure: Bool
    ) {
        guard generation == cacheGeneration, (keyEpochs[key] ?? 0) == keyEpoch else { return }
        if cacheFailure {
            recordFailedKey(key)
        }
    }

    public func cachedCount() -> Int {
        memoryCache.count
    }

    public func clearMemoryCache() {
        cacheGeneration &+= 1
        keyEpochs.removeAll()
        for (_, task) in inFlightTasks { task.cancel() }
        inFlightTasks.removeAll()
        memoryCache.removeAll()
        lruOrder.removeAll()
        failedKeys.removeAll()
    }

    /// Removes memory and non-symlink disk thumbnails matching deleted assets (`DATA-01`, `ADR-009`).
    /// Uses per-key epoch invalidation so unrelated in-flight thumbnails are never discarded (`P2-15`).
    public func removeThumbnails(
        for assets: [WeaveAsset],
        pixelSizes: [Int] = ThumbnailService.standardPixelSizes
    ) {
        guard !assets.isEmpty else { return }
        let assetKeys = assets.flatMap { asset in
            pixelSizes.map { Self.cacheKey(for: asset, maxPixelSize: $0) }
        }
        let bundlePixelSizes = Set(pixelSizes + [240])
        let bundleKeys = assets.filter(\.isMultiFileBundle).flatMap { asset in
            asset.allExternalFilePaths.flatMap { path in
                bundlePixelSizes.map { Self.filePathCacheKey(for: path, maxPixelSize: $0) }
            }
        }
        let keySet = Set(assetKeys + bundleKeys)
        for key in keySet {
            if let existingTask = inFlightTasks.removeValue(forKey: key) {
                keyEpochs[key, default: 0] &+= 1
                existingTask.cancel()
            } else {
                keyEpochs.removeValue(forKey: key)
            }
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

    /// Enforces bounded disk cache size and file count by evicting oldest-modified `.png` entries (`P2-15`).
    @discardableResult
    public func enforceDiskCacheLimitNow() -> Int {
        guard case .persistent(let cacheDir) = mode else { return 0 }
        return Self.enforceDiskCacheLimit(in: cacheDir, maxBytes: maxDiskBytes, maxFiles: maxDiskFiles)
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
              let entries = WeaveBoundaryDiagnostics.run(
                domain: .thumbnail,
                operation: "diskCache.listForReconcile",
                suppressNotFound: true,
                {
                    try FileManager.default.contentsOfDirectory(
                        at: cacheDir,
                        includingPropertiesForKeys: nil,
                        options: [.skipsSubdirectoryDescendants]
                    )
                }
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
              let entries = WeaveBoundaryDiagnostics.run(
                domain: .thumbnail,
                operation: "diskCache.listForPurge",
                suppressNotFound: true,
                {
                    try FileManager.default.contentsOfDirectory(
                        at: cacheDir,
                        includingPropertiesForKeys: nil,
                        options: [.skipsSubdirectoryDescendants]
                    )
                }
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
        return WeaveBoundaryDiagnostics.run(
            domain: .thumbnail,
            operation: "diskCache.removeFile",
            suppressNotFound: true,
            { try FileManager.default.removeItem(at: url) }
        ) != nil
    }

    private struct RenderOutcome: Sendable {
        let image: CGImage?
        let cacheFailure: Bool
        let allowsDiskCache: Bool

        init(image: CGImage?, cacheFailure: Bool, allowsDiskCache: Bool = true) {
            self.image = image
            self.cacheFailure = cacheFailure
            self.allowsDiskCache = allowsDiskCache
        }
    }

    private static func renderThumbnailCGImageOffActor(
        for asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        maxPixelSize: Int
    ) async -> RenderOutcome {
        await Task.detached(priority: .utility) {
            switch asset.payloadLocation {
            case .inlineText:
                return RenderOutcome(image: nil, cacheFailure: true)

            case .managedBlob(let blobID, let ext):
                let normalizedExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
                if Self.excludedFileExtensions.contains(normalizedExt) {
                    return RenderOutcome(image: nil, cacheFailure: true)
                }
                let utType = UTType(filenameExtension: normalizedExt)
                let isImage = asset.kind == .image || (utType?.conforms(to: .image) == true)
                let isPDF = normalizedExt == "pdf" || (utType?.conforms(to: .pdf) == true)

                if isImage {
                    guard let data = await WeaveBoundaryDiagnostics.runAsync(
                        domain: .thumbnail,
                        operation: "render.readManagedImageBlob",
                        { try await repository.readManagedBlob(id: blobID, fileExtension: ext) }
                    ),
                          !data.isEmpty else {
                        return RenderOutcome(image: nil, cacheFailure: false)
                    }
                    return RenderOutcome(
                        image: Self.downsample(data: data, maxPixelSize: maxPixelSize),
                        cacheFailure: true
                    )
                }
                if isPDF {
                    guard let data = await WeaveBoundaryDiagnostics.runAsync(
                        domain: .thumbnail,
                        operation: "render.readManagedPDFBlob",
                        { try await repository.readManagedBlob(id: blobID, fileExtension: ext) }
                    ),
                          !data.isEmpty else {
                        return RenderOutcome(image: nil, cacheFailure: false)
                    }
                    if let document = PDFDocument(data: data) {
                        return RenderOutcome(
                            image: Self.renderPDFThumbnail(document: document, maxPixelSize: maxPixelSize),
                            cacheFailure: true
                        )
                    }
                    return RenderOutcome(image: nil, cacheFailure: true)
                }
                guard let blobURL = await repository.managedBlobURL(id: blobID, fileExtension: ext) else {
                    return RenderOutcome(image: nil, cacheFailure: false)
                }
                return await Self.renderExternalURLThumbnail(
                    url: blobURL,
                    forceImage: false,
                    maxPixelSize: maxPixelSize
                )

            case .externalReference(let bookmarkData, let lastKnownPath):
                guard let resolvedURL = ExternalAssetHelpers.resolveExternalURL(
                    bookmarkData: bookmarkData,
                    lastKnownPath: lastKnownPath
                ) else {
                    return RenderOutcome(image: nil, cacheFailure: false)
                }
                return await Self.renderExternalURLThumbnail(
                    url: resolvedURL,
                    forceImage: asset.kind == .image,
                    maxPixelSize: maxPixelSize
                )
            }
        }.value
    }

    private static func renderExternalURLThumbnailOffActor(
        url: URL,
        forceImage: Bool,
        maxPixelSize: Int
    ) async -> RenderOutcome {
        await Task.detached(priority: .utility) {
            await Self.renderExternalURLThumbnail(
                url: url,
                forceImage: forceImage,
                maxPixelSize: maxPixelSize
            )
        }.value
    }

    private static func renderExternalURLThumbnail(
        url: URL,
        forceImage: Bool,
        maxPixelSize: Int
    ) async -> RenderOutcome {
        guard case .success(let validatedURL) = PathSafetyGuard.validateIncomingFileURL(url),
              FileManager.default.fileExists(atPath: validatedURL.path) else {
            return RenderOutcome(image: nil, cacheFailure: false)
        }
        let values = WeaveBoundaryDiagnostics.run(
            domain: .thumbnail,
            operation: "render.externalResourceValues",
            suppressNotFound: true,
            {
                try validatedURL.resourceValues(forKeys: [
                    .isDirectoryKey, .isRegularFileKey, .isPackageKey, .contentTypeKey, .fileSizeKey
                ])
            }
        )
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
        let isImage = forceImage || (utType?.conforms(to: .image) == true)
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

        let isAmbiguousTransport = Self.hasAmbiguousTransportExtension(ext)
        let isTransportStream = isAmbiguousTransport && SourceFileReader.isMPEGTransportStream(at: validatedURL)
        let sourceLanguage = values?.isRegularFile == true && !isTransportStream
            ? SourceCodeLanguage.infer(fromPath: validatedURL.path)
            : nil
        if let sourceLanguage, sourceLanguage != .html,
           let sourceThumbnail = Self.renderSourceThumbnail(at: validatedURL, maxPixelSize: maxPixelSize) {
            return RenderOutcome(image: sourceThumbnail, cacheFailure: false, allowsDiskCache: false)
        }

        // Quick Look also treats these extensions as video. Only ask for a video frame after checking the bytes.
        if isAmbiguousTransport && !isTransportStream {
            return RenderOutcome(image: nil, cacheFailure: false)
        }
        if isVideo {
            if let frame = await Self.renderVideoThumbnail(at: validatedURL, maxPixelSize: maxPixelSize) {
                return RenderOutcome(image: frame, cacheFailure: false)
            }
            let qlImage = await Self.renderQuickLookThumbnail(at: validatedURL, maxPixelSize: maxPixelSize)
            return RenderOutcome(image: qlImage, cacheFailure: false)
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
        if qlImage == nil, sourceLanguage == .html,
           let sourceThumbnail = Self.renderSourceThumbnail(at: validatedURL, maxPixelSize: maxPixelSize) {
            return RenderOutcome(image: sourceThumbnail, cacheFailure: false, allowsDiskCache: false)
        }
        if sourceLanguage != nil {
            return RenderOutcome(image: qlImage, cacheFailure: false, allowsDiskCache: false)
        }
        return RenderOutcome(image: qlImage, cacheFailure: true)
    }

    /// Draws a bounded source excerpt locally. Keep markup as literal text.
    private static func renderSourceThumbnail(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard maxPixelSize > 0, !Task.isCancelled,
              let source = SourceFileReader.readUTF8(at: url, byteLimit: 8_192, allowPrefix: true) else { return nil }
        let lines = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .drop(while: { $0.allSatisfy(\.isWhitespace) })
            .prefix(9)
        guard !lines.isEmpty, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

        let width = min(maxPixelSize, 640)
        let height = max(1, Int(Double(width) * 0.70))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let inset = bounds.width * 0.055
        let fontSize = bounds.width * 0.053
        context.setFillColor(red: 0.98, green: 0.99, blue: 0.985, alpha: 1)
        context.fill(bounds)
        context.clip(to: bounds.insetBy(dx: inset, dy: inset * 0.63))
        context.textMatrix = .identity

        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Menlo" as CFString, fontSize, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(
                red: 0.12, green: 0.23, blue: 0.21, alpha: 1
            )
        ]
        for (index, sourceLine) in lines.enumerated() {
            let text = String(sourceLine.prefix(128)).replacingOccurrences(of: "\t", with: "    ")
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            context.textPosition = CGPoint(x: inset, y: bounds.height - inset - fontSize * (1 + 1.17 * CGFloat(index)))
            CTLineDraw(line, context)
        }
        return context.makeImage()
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
    /// Uses unbounded keyframe tolerances and respects non-zero video track start timestamps (common in
    /// ScreenCaptureKit, QuickTime, OBS, and mobile recordings).
    private static func renderVideoThumbnail(at url: URL, maxPixelSize: Int) async -> CGImage? {
        guard maxPixelSize > 0 else { return nil }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity

        var startTime: CMTime = .zero
        var durationSeconds: Double = 0
        if let tracks = await WeaveBoundaryDiagnostics.runAsync(
            domain: .thumbnail,
            operation: "video.loadTracks",
            { try await asset.loadTracks(withMediaType: .video) }
        ),
           let videoTrack = tracks.first,
           let range = await WeaveBoundaryDiagnostics.runAsync(
            domain: .thumbnail,
            operation: "video.loadTrackTimeRange",
            { try await videoTrack.load(.timeRange) }
           ) {
            if range.start.isNumeric, range.start.seconds.isFinite, range.start.seconds >= 0 {
                startTime = range.start
            }
            if range.duration.isNumeric, range.duration.seconds.isFinite, range.duration.seconds > 0 {
                durationSeconds = range.duration.seconds
            }
        }
        if durationSeconds <= 0,
           let assetDuration = await WeaveBoundaryDiagnostics.runAsync(
            domain: .thumbnail,
            operation: "video.loadDuration",
            { try await asset.load(.duration) }
           ),
           assetDuration.isNumeric, assetDuration.seconds.isFinite, assetDuration.seconds > 0 {
            durationSeconds = assetDuration.seconds
        }

        var candidateTimes: [CMTime] = []
        if durationSeconds > 0.2 {
            let offset = CMTime(seconds: min(1.0, durationSeconds * 0.12), preferredTimescale: 600)
            candidateTimes.append(CMTimeAdd(startTime, offset))
        }
        if !candidateTimes.contains(startTime) {
            candidateTimes.append(startTime)
        }
        if !candidateTimes.contains(.zero) {
            candidateTimes.append(.zero)
        }

        return await extractFirstVideoFrame(candidateTimes: candidateTimes) { time in
            try await generator.image(at: time).image
        }
    }

    static func extractFirstVideoFrame(
        candidateTimes: [CMTime],
        imageAt: (CMTime) async throws -> CGImage
    ) async -> CGImage? {
        var lastFrameError: (any Error)?
        for time in candidateTimes {
            if Task.isCancelled {
                return nil
            }
            do {
                return try await imageAt(time)
            } catch {
                if error is CancellationError || Task.isCancelled {
                    return nil
                }
                lastFrameError = error
            }
        }
        if let lastFrameError {
            WeaveBoundaryDiagnostics.record(lastFrameError, domain: .thumbnail, operation: "video.generateFrame")
        }
        return nil
    }

    /// Requests a true content thumbnail from macOS `QLThumbnailGenerator`, rejecting generic file icons.
    private static func renderQuickLookThumbnail(at url: URL, maxPixelSize: Int) async -> CGImage? {
        guard maxPixelSize > 0 else { return nil }
        let pointSide = max(1, (maxPixelSize + 1) / 2)
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: pointSide, height: pointSide),
            scale: 2.0,
            representationTypes: .thumbnail
        )
        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, error in
                if representation == nil, let error {
                    WeaveBoundaryDiagnostics.record(
                        error,
                        domain: .thumbnail,
                        operation: "quickLook.generateRepresentation",
                        suppressNotFound: true
                    )
                }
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

    private static func writeDiskCacheOffActor(_ data: Data, key: String, directory: URL) {
        WeaveBoundaryDiagnostics.run(domain: .thumbnail, operation: "diskCache.createDirectory") {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        let target = directory.appendingPathComponent("\(key).png")
        WeaveBoundaryDiagnostics.run(domain: .thumbnail, operation: "diskCache.writeFile") {
            try data.write(to: target, options: .atomic)
        }
        WeaveBoundaryDiagnostics.run(domain: .thumbnail, operation: "diskCache.setPermissions", suppressNotFound: true) {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        }
    }

    @discardableResult
    private static func enforceDiskCacheLimit(in directory: URL, maxBytes: Int64, maxFiles: Int) -> Int {
        guard let entries = WeaveBoundaryDiagnostics.run(
            domain: .thumbnail,
            operation: "diskCache.listForEviction",
            suppressNotFound: true,
            {
                try FileManager.default.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                    options: [.skipsSubdirectoryDescendants]
                )
            }
        ) else {
            return 0
        }

        struct DiskEntry {
            let url: URL
            let size: Int64
            let mtime: Date
        }

        var items: [DiskEntry] = []
        var totalBytes: Int64 = 0
        for url in entries where url.pathExtension.lowercased() == "png" {
            let values = WeaveBoundaryDiagnostics.run(
                domain: .thumbnail,
                operation: "diskCache.entryResourceValues",
                suppressNotFound: true,
                { try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) }
            )
            let size = Int64(values?.fileSize ?? 0)
            let mtime = values?.contentModificationDate ?? .distantPast
            items.append(DiskEntry(url: url, size: size, mtime: mtime))
            totalBytes += size
        }

        guard items.count > maxFiles || totalBytes > maxBytes else { return 0 }
        items.sort { $0.mtime < $1.mtime }

        var removed = 0
        var remainingFiles = items.count
        for item in items {
            if remainingFiles <= maxFiles && totalBytes <= maxBytes {
                break
            }
            if Self.removeRegularFileIfPresent(at: item.url) {
                removed += 1
                remainingFiles -= 1
                totalBytes = max(0, totalBytes - item.size)
            }
        }
        return removed
    }

    private static func cacheKey(for asset: WeaveAsset, maxPixelSize: Int) -> String {
        let blobPart = asset.payloadLocation.ownedBlobID?.uuidString ?? ""
        let sourcePath: String
        switch asset.payloadLocation {
        case let .externalReference(_, path): sourcePath = path
        case .managedBlob: sourcePath = "/file.\(resolvedFileExtension(for: asset))"
        case .inlineText: sourcePath = ""
        }
        let variant = asset.kind == .file ? sourceCacheVariant(path: sourcePath) : ""
        let material = "\(asset.id.uuidString)|\(asset.contentFingerprint)|\(blobPart)|\(maxPixelSize)\(variant)"
        let digest = SHA256.hash(data: Data(material.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func filePathCacheKey(for path: String, maxPixelSize: Int) -> String {
        let material = "filepath|\(path)|\(maxPixelSize)\(sourceCacheVariant(path: path))"
        let digest = SHA256.hash(data: Data(material.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func sourceCacheVariant(path: String) -> String {
        guard let language = SourceCodeLanguage.infer(fromPath: path), language != .html else { return "" }
        return "|source-v1"
    }

    private static func hasAmbiguousTransportExtension(_ ext: String) -> Bool {
        ext == "ts" || ext == "mts"
    }
}
