import AppKit
import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

/// Configurable encoding & post-processing options for captured images (`CAP-P0-05`, `CAP-P1-02`, `CAP-P1-07`).
public struct CaptureOutputOptions: Codable, Sendable, Equatable {
    public var format: ImageOutputFormat
    public var compressionQuality: Double
    public var downscaleRetinaTo1x: Bool
    public var stripMetadata: Bool
    public var convertToSRGB: Bool
    public var showsCursor: Bool
    public var hideDesktopIcons: Bool

    public init(
        format: ImageOutputFormat = .png,
        compressionQuality: Double = 0.88,
        downscaleRetinaTo1x: Bool = false,
        stripMetadata: Bool = false,
        convertToSRGB: Bool = false,
        showsCursor: Bool = false,
        hideDesktopIcons: Bool = false
    ) {
        self.format = format
        self.compressionQuality = min(1.0, max(0.1, compressionQuality))
        self.downscaleRetinaTo1x = downscaleRetinaTo1x
        self.stripMetadata = stripMetadata
        self.convertToSRGB = convertToSRGB
        self.showsCursor = showsCursor
        self.hideDesktopIcons = hideDesktopIcons
    }
}

/// Instant frozen screen snapshot captured across all active displays at hotkey press (`CAP-P0-01`).
public struct CaptureFrozenSnapshot: Sendable {
    public let displays: [CaptureDisplayGeometry]
    public let framesByDisplayID: [CGDirectDisplayID: CGImage]
    public let windowHints: [CaptureWindowHint]
    public let capturedAt: Date

    public init(
        displays: [CaptureDisplayGeometry],
        framesByDisplayID: [CGDirectDisplayID: CGImage],
        windowHints: [CaptureWindowHint] = [],
        capturedAt: Date = Date()
    ) {
        self.displays = displays
        self.framesByDisplayID = framesByDisplayID
        self.windowHints = windowHints
        self.capturedAt = capturedAt
    }

    public func covers(plan: CaptureCompositionPlan) -> Bool {
        !plan.slices.isEmpty && plan.slices.allSatisfy { framesByDisplayID[$0.displayID] != nil }
    }
}

/// Output of a completed screen capture holding exact geometry, encoded bytes, CGImage, and real source app attribution.
public struct CaptureOutput: Sendable {
    public let region: CaptureRegion
    public let pngData: Data
    public let cgImage: CGImage
    public let format: ImageOutputFormat
    public let sourceBundleID: String?

    public init(
        region: CaptureRegion,
        pngData: Data,
        cgImage: CGImage,
        format: ImageOutputFormat = .png,
        sourceBundleID: String? = nil
    ) {
        self.region = region
        self.pngData = pngData
        self.cgImage = cgImage
        self.format = format
        self.sourceBundleID = sourceBundleID
    }
}

/// Errors thrown during live ScreenCaptureKit region capture.
public enum CaptureBrokerError: Error, LocalizedError, Sendable {
    case permissionDenied
    case displayNotFound(CGDirectDisplayID)
    case windowNotFound(CGWindowID)
    case encodingFailed
    case stitchingFailed
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required."
        case .displayNotFound:
            return "Target display is no longer available."
        case .windowNotFound:
            return "Target window is no longer available."
        case .encodingFailed:
            return "Unable to encode captured image."
        case .stitchingFailed:
            return "Unable to stitch multi-display capture."
        case .cancelled:
            return "Capture was cancelled."
        }
    }
}

/// Protocol abstracting macOS Screen Recording TCC checks so tests and smoke runs avoid TCC prompts.
public protocol ScreenCapturePermissionProviding: Sendable {
    func currentPermissionState() -> PermissionState
    @MainActor func requestPermission() -> Bool
    @MainActor func openScreenRecordingSettings()
}

/// Protocol abstracting region, frozen-frame, independent window, and multi-display capture over ScreenCaptureKit or test doubles.
public protocol ScreenRegionCapturing: Sendable {
    func capture(region: CaptureRegion) async throws -> CaptureOutput
    func captureFrozenDisplays(
        displays: [CaptureDisplayGeometry],
        showsCursor: Bool,
        hideDesktopIcons: Bool
    ) async throws -> CaptureFrozenSnapshot?
    func captureComposition(
        plan: CaptureCompositionPlan,
        options: CaptureOutputOptions
    ) async throws -> CaptureOutput
    func captureWindow(
        windowID: CGWindowID,
        backingScaleFactor: CGFloat,
        options: CaptureOutputOptions
    ) async throws -> CaptureOutput
}

public extension ScreenRegionCapturing {
    func captureFrozenDisplays(
        displays: [CaptureDisplayGeometry],
        showsCursor: Bool
    ) async throws -> CaptureFrozenSnapshot? {
        try await captureFrozenDisplays(displays: displays, showsCursor: showsCursor, hideDesktopIcons: false)
    }

    func captureFrozenDisplays(
        displays: [CaptureDisplayGeometry],
        showsCursor: Bool,
        hideDesktopIcons: Bool
    ) async throws -> CaptureFrozenSnapshot? {
        nil
    }

    func captureWindow(
        windowID: CGWindowID,
        backingScaleFactor: CGFloat,
        options: CaptureOutputOptions
    ) async throws -> CaptureOutput {
        throw CaptureBrokerError.windowNotFound(windowID)
    }

    func captureComposition(
        plan: CaptureCompositionPlan,
        options: CaptureOutputOptions
    ) async throws -> CaptureOutput {
        if plan.slices.count == 1, let only = plan.slices.first {
            let raw = try await capture(region: only.singleDisplayRegion)
            return try SystemScreenCaptureBroker.finalizeOutput(
                cgImage: raw.cgImage,
                region: raw.region,
                options: options,
                sourceBundleID: raw.sourceBundleID
            )
        }

        var sliceImages: [(slice: CaptureCompositionSlice, image: CGImage)] = []
        sliceImages.reserveCapacity(plan.slices.count)
        var resolvedSource: String?
        for slice in plan.slices {
            try Task.checkCancellation()
            let piece = try await capture(region: slice.singleDisplayRegion)
            if resolvedSource == nil { resolvedSource = piece.sourceBundleID }
            sliceImages.append((slice, piece.cgImage))
        }
        guard let stitched = CaptureImageCompositor.stitch(plan: plan, sliceImages: sliceImages) else {
            throw CaptureBrokerError.stitchingFailed
        }
        return try SystemScreenCaptureBroker.finalizeOutput(
            cgImage: stitched,
            region: plan.primaryRegion,
            options: options,
            sourceBundleID: resolvedSource
        )
    }
}

/// Live macOS TCC permission provider for Screen Recording.
public struct SystemScreenCapturePermissionProvider: ScreenCapturePermissionProviding {
    public init() {}

    public func currentPermissionState() -> PermissionState {
        CGPreflightScreenCaptureAccess() ? .granted : .notDetermined
    }

    @MainActor
    public func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    @MainActor
    public func openScreenRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}

/// Immutable per-task payload wrapping non-Sendable ScreenCaptureKit request objects that are constructed once
/// on the caller task and exclusively consumed by a single `SCScreenshotManager.captureImage` call.
private struct ScreenCaptureTaskRequest: @unchecked Sendable {
    let filter: SCContentFilter
    let config: SCStreamConfiguration
}

/// Live ScreenCaptureKit implementation of `ScreenRegionCapturing` using `SCScreenshotManager`,
/// supporting concurrent multi-display GPU freeze frames (`CAP-P0-01`), cross-display stitching (`CAP-P0-02`),
/// configurable format/1x/sRGB output (`CAP-P0-05`), and real source-app attribution.
public struct SystemScreenCaptureBroker: ScreenRegionCapturing {
    public init() {}

    public func capture(region: CaptureRegion) async throws -> CaptureOutput {
        let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = shareable.displays.first(where: { $0.displayID == region.displayID }) else {
            throw CaptureBrokerError.displayNotFound(region.displayID)
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excludedOwnWindows = shareable.windows.filter { $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: excludedOwnWindows)
        let config = SCStreamConfiguration()
        config.sourceRect = region.displayLocalSourceRect
        config.width = region.pixelWidth
        config.height = region.pixelHeight
        config.scalesToFit = true
        config.showsCursor = false

        let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let pngData = try Self.encodePNG(from: cgImage)
        let hints = Self.snapshotOnScreenWindowHints(displays: [
            CaptureDisplayGeometry(
                displayID: region.displayID,
                framePoints: CGRect(origin: .zero, size: CGSize(width: CGFloat(display.width), height: CGFloat(display.height))),
                backingScaleFactor: region.backingScaleFactor
            )
        ])
        let sourceBundleID = CaptureSelectionGeometry.resolveSourceBundleID(
            for: region.globalPointsRect,
            windows: hints,
            excludingBundleID: Bundle.main.bundleIdentifier
        )
        return CaptureOutput(
            region: region,
            pngData: pngData,
            cgImage: cgImage,
            format: .png,
            sourceBundleID: sourceBundleID
        )
    }

    /// Filters out own app windows and (optionally) Finder desktop icon windows without modifying Finder preferences (`CAP-P1-02`).
    private static func excludedWindows(
        from shareable: SCShareableContent,
        hideDesktopIcons: Bool
    ) -> [SCWindow] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return shareable.windows.filter { win in
            if win.owningApplication?.processID == ownPID {
                return true
            }
            if hideDesktopIcons,
               win.owningApplication?.bundleIdentifier == "com.apple.finder",
               win.windowLayer < 0 {
                // Keep the wallpaper window (title nil / Desktop Picture) while hiding desktop icon overlay windows.
                let title = (win.title ?? "").lowercased()
                if title.contains("desktop") || win.windowLayer == Int(CGWindowLevelForKey(.desktopIconWindow)) {
                    return true
                }
            }
            return false
        }
    }

    /// Concurrently freezes all displays before any selection overlay appears (`CAP-P0-01`, `CAP-P1-02`).
    public func captureFrozenDisplays(
        displays: [CaptureDisplayGeometry],
        showsCursor: Bool = false,
        hideDesktopIcons: Bool = false
    ) async throws -> CaptureFrozenSnapshot? {
        guard !displays.isEmpty else { return nil }
        try Task.checkCancellation()

        let windowHints = Self.snapshotOnScreenWindowHints(displays: displays)
        let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()

        let excluded = Self.excludedWindows(from: shareable, hideDesktopIcons: hideDesktopIcons)
        let displayByID = Dictionary(uniqueKeysWithValues: shareable.displays.map { ($0.displayID, $0) })

        let requests: [(CGDirectDisplayID, ScreenCaptureTaskRequest)] = displays.compactMap { geometry in
            guard let scDisplay = displayByID[geometry.displayID] else { return nil }
            let filter = SCContentFilter(display: scDisplay, excludingWindows: excluded)
            let config = SCStreamConfiguration()
            config.sourceRect = CGRect(origin: .zero, size: geometry.framePoints.size)
            config.width = max(1, Int((geometry.framePoints.width * geometry.backingScaleFactor).rounded()))
            config.height = max(1, Int((geometry.framePoints.height * geometry.backingScaleFactor).rounded()))
            config.scalesToFit = true
            config.showsCursor = showsCursor
            return (geometry.displayID, ScreenCaptureTaskRequest(filter: filter, config: config))
        }

        let frames = try await withThrowingTaskGroup(of: (CGDirectDisplayID, CGImage).self) { group in
            for (displayID, request) in requests {
                group.addTask {
                    try Task.checkCancellation()
                    let image = try await SCScreenshotManager.captureImage(
                        contentFilter: request.filter,
                        configuration: request.config
                    )
                    return (displayID, image)
                }
            }

            var collected: [CGDirectDisplayID: CGImage] = [:]
            for try await (id, image) in group {
                collected[id] = image
            }
            return collected
        }

        guard !frames.isEmpty else { return nil }
        return CaptureFrozenSnapshot(
            displays: displays,
            framesByDisplayID: frames,
            windowHints: windowHints
        )
    }

    /// Captures a single desktop-independent window with transparent rounded corners and crisp shadow (`CAP-P1-01`).
    public func captureWindow(
        windowID: CGWindowID,
        backingScaleFactor: CGFloat,
        options: CaptureOutputOptions
    ) async throws -> CaptureOutput {
        try Task.checkCancellation()
        let shareable = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let scWindow = shareable.windows.first(where: { $0.windowID == windowID }) else {
            throw CaptureBrokerError.windowNotFound(windowID)
        }
        let scale = max(1.0, backingScaleFactor)
        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        let config = SCStreamConfiguration()
        let frame = scWindow.frame
        config.width = max(1, Int((frame.width * scale).rounded()))
        config.height = max(1, Int((frame.height * scale).rounded()))
        config.scalesToFit = false
        config.showsCursor = options.showsCursor
        config.ignoreShadowsSingleWindow = false
        config.shouldBeOpaque = false

        let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let displayID = shareable.displays.first(where: { $0.frame.intersects(frame) })?.displayID
            ?? CGMainDisplayID()
        let region = CaptureRegion(
            displayID: displayID,
            globalPointsRect: frame,
            displayLocalSourceRect: CGRect(origin: .zero, size: frame.size),
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            backingScaleFactor: scale
        )
        return try Self.finalizeOutput(
            cgImage: cgImage,
            region: region,
            options: options,
            sourceBundleID: scWindow.owningApplication?.bundleIdentifier
        )
    }

    public func captureComposition(
        plan: CaptureCompositionPlan,
        options: CaptureOutputOptions
    ) async throws -> CaptureOutput {
        try Task.checkCancellation()
        let displays = plan.slices.map {
            CaptureDisplayGeometry(
                displayID: $0.displayID,
                framePoints: $0.displayFramePoints,
                backingScaleFactor: $0.backingScaleFactor
            )
        }
        let windowHints = Self.snapshotOnScreenWindowHints(displays: displays)
        let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()

        let excludedOwnWindows = Self.excludedWindows(from: shareable, hideDesktopIcons: options.hideDesktopIcons)
        let displayByID = Dictionary(uniqueKeysWithValues: shareable.displays.map { ($0.displayID, $0) })

        var requests: [(Int, CaptureCompositionSlice, ScreenCaptureTaskRequest)] = []
        requests.reserveCapacity(plan.slices.count)
        for (index, slice) in plan.slices.enumerated() {
            guard let scDisplay = displayByID[slice.displayID] else {
                throw CaptureBrokerError.displayNotFound(slice.displayID)
            }
            let filter = SCContentFilter(display: scDisplay, excludingWindows: excludedOwnWindows)
            let config = SCStreamConfiguration()
            config.sourceRect = slice.displayLocalSourceRect
            config.width = slice.sourcePixelWidth
            config.height = slice.sourcePixelHeight
            config.scalesToFit = true
            config.showsCursor = options.showsCursor
            requests.append((index, slice, ScreenCaptureTaskRequest(filter: filter, config: config)))
        }

        let sliceImages: [(slice: CaptureCompositionSlice, image: CGImage)] = try await withThrowingTaskGroup(
            of: (Int, CaptureCompositionSlice, CGImage).self
        ) { group in
            for (index, slice, request) in requests {
                group.addTask {
                    try Task.checkCancellation()
                    let image = try await SCScreenshotManager.captureImage(
                        contentFilter: request.filter,
                        configuration: request.config
                    )
                    return (index, slice, image)
                }
            }

            var indexed: [(Int, CaptureCompositionSlice, CGImage)] = []
            for try await entry in group {
                indexed.append(entry)
            }
            return indexed.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) }
        }

        guard let stitched = CaptureImageCompositor.stitch(plan: plan, sliceImages: sliceImages) else {
            throw CaptureBrokerError.stitchingFailed
        }

        let sourceBundleID = CaptureSelectionGeometry.resolveSourceBundleID(
            for: plan.globalPointsRect,
            windows: windowHints,
            excludingBundleID: Bundle.main.bundleIdentifier
        )

        return try Self.finalizeOutput(
            cgImage: stitched,
            region: plan.primaryRegion,
            options: options,
            sourceBundleID: sourceBundleID
        )
    }

    /// Applies optional 1× Retina downscaling, sRGB conversion, and ImageIO encoding (`CAP-P0-05`).
    public static func finalizeOutput(
        cgImage: CGImage,
        region: CaptureRegion,
        options: CaptureOutputOptions = CaptureOutputOptions(),
        sourceBundleID: String? = nil
    ) throws -> CaptureOutput {
        var workingImage = cgImage
        var effectiveRegion = region

        if options.downscaleRetinaTo1x, region.backingScaleFactor > 1.01 {
            let targetW = max(1, Int((CGFloat(cgImage.width) / region.backingScaleFactor).rounded()))
            let targetH = max(1, Int((CGFloat(cgImage.height) / region.backingScaleFactor).rounded()))
            if targetW < cgImage.width || targetH < cgImage.height,
               let downscaled = resize(
                workingImage,
                width: targetW,
                height: targetH,
                forceSRGB: options.convertToSRGB
               ) {
                workingImage = downscaled
                effectiveRegion = CaptureRegion(
                    displayID: region.displayID,
                    globalPointsRect: region.globalPointsRect,
                    displayLocalSourceRect: region.displayLocalSourceRect,
                    pixelWidth: downscaled.width,
                    pixelHeight: downscaled.height,
                    backingScaleFactor: 1.0
                )
            }
        } else if options.convertToSRGB,
                  let srgbConverted = convertToSRGBIfNeeded(workingImage) {
            workingImage = srgbConverted
        }

        let encoded = try encodeImage(
            from: workingImage,
            format: options.format,
            compressionQuality: options.compressionQuality,
            stripMetadata: options.stripMetadata
        )
        return CaptureOutput(
            region: effectiveRegion,
            pngData: encoded,
            cgImage: workingImage,
            format: options.format,
            sourceBundleID: sourceBundleID
        )
    }

    /// Encodes a `CGImage` directly into PNG/JPEG/HEIC/TIFF with configurable quality (`CAP-P0-05`).
    public static func encodeImage(
        from cgImage: CGImage,
        format: ImageOutputFormat = .png,
        compressionQuality: Double = 0.88,
        stripMetadata: Bool = false
    ) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            format.utType.identifier as CFString,
            1,
            nil
        ) else {
            throw CaptureBrokerError.encodingFailed
        }
        var properties: [CFString: Any] = [:]
        if format.supportsLossyQuality {
            properties[kCGImageDestinationLossyCompressionQuality] = min(1.0, max(0.1, compressionQuality))
        }
        if stripMetadata {
            properties[kCGImageDestinationEmbedThumbnail] = false
        }
        CGImageDestinationAddImage(destination, cgImage, properties.isEmpty ? nil : properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw CaptureBrokerError.encodingFailed
        }
        return data as Data
    }

    public static func encodePNG(from cgImage: CGImage) throws -> Data {
        try encodeImage(from: cgImage, format: .png)
    }

    /// Collects front-to-back on-screen window hints in AppKit global point coordinates (zero extra TCC prompt).
    public static func snapshotOnScreenWindowHints(displays: [CaptureDisplayGeometry]) -> [CaptureWindowHint] {
        guard let primaryMaxY = primaryDisplayQuartzHeight(from: displays),
              let rawList = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
              ) as? [[String: Any]] else {
            return []
        }

        var bundleCache: [pid_t: String] = [:]
        var hints: [CaptureWindowHint] = []
        hints.reserveCapacity(rawList.count)

        for entry in rawList {
            let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            guard layer == 0 else { continue }
            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let quartzRect = CGRect(dictionaryRepresentation: boundsDict),
                  quartzRect.size.width > 1,
                  quartzRect.size.height > 1 else {
                continue
            }
            let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
            guard alpha > 0.01 else { continue }

            let windowID = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value ?? 0
            let pid = pid_t((entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0)
            let ownerName = entry[kCGWindowOwnerName as String] as? String
            let bundleID: String?
            if let cached = bundleCache[pid] {
                bundleID = cached.isEmpty ? nil : cached
            } else {
                let resolved = pid > 0 ? NSRunningApplication(processIdentifier: pid)?.bundleIdentifier : nil
                bundleCache[pid] = resolved ?? ""
                bundleID = resolved
            }

            // Convert Quartz global coordinates (top-left of primary display, Y down) -> AppKit global (bottom-left of primary, Y up).
            let appKitY = primaryMaxY - quartzRect.maxY
            let appKitRect = CGRect(
                x: quartzRect.minX,
                y: appKitY,
                width: quartzRect.width,
                height: quartzRect.height
            )
            hints.append(
                CaptureWindowHint(
                    windowID: windowID,
                    ownerBundleID: bundleID,
                    ownerName: ownerName,
                    frameGlobalPoints: appKitRect,
                    layer: layer
                )
            )
        }
        return hints
    }

    private static func primaryDisplayQuartzHeight(from displays: [CaptureDisplayGeometry]) -> CGFloat? {
        if let originDisplay = displays.first(where: {
            abs($0.framePoints.origin.x) < 0.5 && abs($0.framePoints.origin.y) < 0.5
        }) {
            return originDisplay.framePoints.height
        }
        return displays.first?.framePoints.maxY
    }

    private static func resize(
        _ image: CGImage,
        width: Int,
        height: Int,
        forceSRGB: Bool
    ) -> CGImage? {
        let colorSpace: CGColorSpace = forceSRGB
            ? (CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB())
            : ImageConversionService.safe8BitRGBColorSpace(for: image)
        guard let ctx = CGContext(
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
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    private static func convertToSRGBIfNeeded(_ image: CGImage) -> CGImage? {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        if image.colorSpace?.name == CGColorSpace.sRGB {
            return image
        }
        guard let ctx = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage()
    }
}

/// Safe non-TCC capture broker used during `--smoke` automated verification and headless runs.
public struct NoOpAutomatedCaptureBroker: ScreenCapturePermissionProviding, ScreenRegionCapturing {
    public init() {}

    public func currentPermissionState() -> PermissionState {
        .notDetermined
    }

    @MainActor
    public func requestPermission() -> Bool {
        false
    }

    @MainActor
    public func openScreenRecordingSettings() {}

    public func capture(region: CaptureRegion) async throws -> CaptureOutput {
        throw CaptureBrokerError.permissionDenied
    }
}
