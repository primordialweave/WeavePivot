import AppKit
import os
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Renders the user-selected window backdrop (`山水意境` / `竹影留白` / `青瓷釉面` / `纯净渐变`)
/// automatically matching 青玉 (Light) and 玄墨 (Dark), with opaque accessibility fallback.
public struct JadeWallpaper: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAppearance) private var appearance

    public let alignment: Alignment
    public var backdropOverride: WindowBackdropStyle?
    public var isThumbnail: Bool
    public var useGPULayer: Bool

    public init(
        alignment: Alignment = .center,
        backdropOverride: WindowBackdropStyle? = nil,
        isThumbnail: Bool = false,
        useGPULayer: Bool = false
    ) {
        self.alignment = alignment
        self.backdropOverride = backdropOverride
        self.isThumbnail = isThumbnail
        self.useGPULayer = useGPULayer
    }

    private final class CGImageBox: @unchecked Sendable {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private static let imageCacheLock = OSAllocatedUnfairLock(initialState: [String: NSImage]())
    nonisolated(unsafe) private static let fullBackdropCache: NSCache<NSString, CGImageBox> = {
        let cache = NSCache<NSString, CGImageBox>()
        cache.countLimit = 4
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()
    nonisolated(unsafe) private static let thumbnailBackdropCache: NSCache<NSString, CGImageBox> = {
        let cache = NSCache<NSString, CGImageBox>()
        cache.countLimit = 12
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    nonisolated private static func approximateByteCost(of image: CGImage) -> Int {
        max(1, image.bytesPerRow * image.height)
    }

    public static func cachedBackdropImage(named name: String) -> NSImage? {
        if let existing = imageCacheLock.withLock({ $0[name] }) {
            return existing
        }
        guard let loaded = NSImage(named: NSImage.Name(name)) else { return nil }
        imageCacheLock.withLock { cache in
            if cache.count >= 8 {
                cache.removeAll(keepingCapacity: true)
            }
            cache[name] = loaded
        }
        return loaded
    }

    /// Returns a cached pre-decoded `CGImage` for `name` (zero repeated HEIC decode on theme transitions),
    /// bounded via `NSCache` so inactive wallpapers automatically evict under memory pressure.
    public static func cachedBackdropCGImage(named name: String) -> CGImage? {
        let key = name as NSString
        if let existing = fullBackdropCache.object(forKey: key) {
            return existing.image
        }
        guard let nsImage = cachedBackdropImage(named: name) else { return nil }
        var rect = CGRect(origin: .zero, size: nsImage.size)
        guard let sourceCG = nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return nil
        }
        let decoded = forceDecodeBGRA(sourceCG, maxPixelDimension: nil)
        fullBackdropCache.setObject(CGImageBox(decoded), forKey: key, cost: approximateByteCost(of: decoded))
        return decoded
    }

    /// Returns a compact Retina-crisp downsampled `CGImage` (`≤ 360 px`) for Settings thumbnail cards,
    /// avoiding synchronous 2K+ full-res BGRA decoding and multi-megabyte GPU texture uploads for 44–68 pt previews.
    public static func cachedBackdropThumbnailCGImage(named name: String, maxPixelDimension: Int = 360) -> CGImage? {
        let key = name as NSString
        if let existing = thumbnailBackdropCache.object(forKey: key) {
            return existing.image
        }
        if let full = fullBackdropCache.object(forKey: key)?.image {
            let thumb = forceDecodeBGRA(full, maxPixelDimension: maxPixelDimension)
            thumbnailBackdropCache.setObject(CGImageBox(thumb), forKey: key, cost: approximateByteCost(of: thumb))
            return thumb
        }
        guard let nsImage = cachedBackdropImage(named: name) else { return nil }
        var rect = CGRect(origin: .zero, size: nsImage.size)
        guard let sourceCG = nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return nil
        }
        let thumb = forceDecodeBGRA(sourceCG, maxPixelDimension: maxPixelDimension)
        thumbnailBackdropCache.setObject(CGImageBox(thumb), forKey: key, cost: approximateByteCost(of: thumb))
        return thumb
    }

    /// Pre-decodes a backdrop asset into native BGRA8888 off the main thread so the first Hub open
    /// and first Light <-> Dark theme flip incur zero synchronous HEIC decoding cost.
    @MainActor
    public static func prewarmBackdrop(
        style: WindowBackdropStyle,
        isDark: Bool,
        priority: TaskPriority = .utility
    ) {
        guard let name = style.assetName(isDark: isDark) else { return }
        let key = name as NSString
        if fullBackdropCache.object(forKey: key) != nil { return }
        Task.detached(priority: priority) {
            let cacheKey = name as NSString
            if fullBackdropCache.object(forKey: cacheKey) != nil { return }
            guard let sourceCG = loadBackdropSourceCGImage(named: name) else { return }
            let decoded = forceDecodeBGRA(sourceCG, maxPixelDimension: nil)
            fullBackdropCache.setObject(CGImageBox(decoded), forKey: cacheKey, cost: approximateByteCost(of: decoded))
        }
    }

    /// Pre-decodes compact thumbnails for all backdrop styles off the main thread when Settings settles,
    /// keeping the very first visit to the Appearance tab stall-free without contending with Portal flights.
    nonisolated private static let thumbnailPrewarmInFlightLock = OSAllocatedUnfairLock(initialState: false)

    @MainActor
    public static func prewarmAllBackdropThumbnails(maxPixelDimension: Int = 360) {
        let shouldStart = thumbnailPrewarmInFlightLock.withLock { inFlight -> Bool in
            if inFlight { return false }
            inFlight = true
            return true
        }
        guard shouldStart else { return }

        var missingNames: [String] = []
        for style in WindowBackdropStyle.allCases {
            for isDark in [false, true] {
                guard let name = style.assetName(isDark: isDark) else { continue }
                if thumbnailBackdropCache.object(forKey: name as NSString) != nil { continue }
                missingNames.append(name)
            }
        }
        guard !missingNames.isEmpty else {
            thumbnailPrewarmInFlightLock.withLock { $0 = false }
            return
        }

        Task(priority: .background) { @MainActor in
            defer {
                thumbnailPrewarmInFlightLock.withLock { $0 = false }
            }
            for name in missingNames {
                guard !Task.isCancelled else { return }
                await JadeTransitionActivity.shared.waitUntilTransitionsSettle(pollIntervalMs: 60, maxWaitMs: 1_500)
                guard !Task.isCancelled else { return }
                let cacheKey = name as NSString
                if thumbnailBackdropCache.object(forKey: cacheKey) != nil { continue }
                await Task.detached(priority: .background) {
                    let key = name as NSString
                    if thumbnailBackdropCache.object(forKey: key) != nil { return }
                    let sourceCG = fullBackdropCache.object(forKey: key)?.image
                        ?? loadBackdropSourceCGImage(named: name)
                    guard let sourceCG else { return }
                    let thumb = forceDecodeBGRA(sourceCG, maxPixelDimension: maxPixelDimension)
                    thumbnailBackdropCache.setObject(
                        CGImageBox(thumb),
                        forKey: key,
                        cost: approximateByteCost(of: thumb)
                    )
                }.value
            }
        }
    }

    nonisolated private static func loadBackdropSourceCGImage(named name: String) -> CGImage? {
        guard let nsImage = NSImage(named: NSImage.Name(name)) else { return nil }
        var rect = CGRect(origin: .zero, size: nsImage.size)
        return nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    nonisolated private static func forceDecodeBGRA(_ sourceCG: CGImage, maxPixelDimension: Int?) -> CGImage {
        let srcWidth = sourceCG.width
        let srcHeight = sourceCG.height
        guard srcWidth > 0, srcHeight > 0 else { return sourceCG }

        let targetWidth: Int
        let targetHeight: Int
        if let maxDim = maxPixelDimension, max(srcWidth, srcHeight) > maxDim {
            let scale = Double(maxDim) / Double(max(srcWidth, srcHeight))
            targetWidth = max(1, Int((Double(srcWidth) * scale).rounded()))
            targetHeight = max(1, Int((Double(srcHeight) * scale).rounded()))
        } else {
            targetWidth = srcWidth
            targetHeight = srcHeight
        }

        guard let ctx = CGContext(
                  data: nil,
                  width: targetWidth,
                  height: targetHeight,
                  bitsPerComponent: 8,
                  bytesPerRow: targetWidth * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else {
            return sourceCG
        }
        ctx.interpolationQuality = .medium
        ctx.draw(sourceCG, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        return ctx.makeImage() ?? sourceCG
    }

    public var body: some View {
        let style = backdropOverride ?? appearance.backdropStyle
        let isDark = colorScheme == .dark
        let highContrast = contrast == .increased
        let cgImage: CGImage? = {
            guard !forceOpaqueFallback, !reduceTransparency, !highContrast,
                  let assetName = style.assetName(isDark: isDark) else {
                return nil
            }
            return isThumbnail
                ? Self.cachedBackdropThumbnailCGImage(named: assetName)
                : Self.cachedBackdropCGImage(named: assetName)
        }()

        Group {
            if useGPULayer && !isThumbnail {
                JadeGPUWallpaperLayerRepresentable(
                    cgImage: cgImage,
                    isDark: isDark,
                    highContrast: highContrast
                )
            } else {
                GeometryReader { proxy in
                    if let cgImage {
                        Image(decorative: cgImage, scale: 1.0)
                            .resizable()
                            .interpolation(.medium)
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
                            .clipped()
                    } else {
                        LinearGradient(
                            colors: isDark
                                ? [
                                    Color(red: 0.055, green: 0.118, blue: 0.104),
                                    Color(red: 0.039, green: 0.086, blue: 0.078),
                                    Color(red: 0.027, green: 0.063, blue: 0.059)
                                ]
                                : [JadePalette.milky, JadePalette.pearl, JadePalette.celadonMist],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Pure WindowServer GPU `CALayer.contents` / `CAGradientLayer` host for live window wallpapers,
/// eliminating 21 MB CPU `rgba64_image_mark` / `ripc_DrawShading` full-window `CABackingStore`
/// rasterization (~42 ms on Hub + ~28 ms on Settings) on every Light <-> Dark theme flip.
private struct JadeGPUWallpaperLayerRepresentable: NSViewRepresentable {
    let cgImage: CGImage?
    let isDark: Bool
    let highContrast: Bool

    @MainActor
    final class WallpaperLayerView: NSView {
        private let gradientLayer = CAGradientLayer()
        private var lastImage: CGImage?
        private var lastIsDark: Bool?
        private var lastHighContrast: Bool?
        private var showingImage = false

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.masksToBounds = true
            layer?.contentsGravity = .resizeAspectFill

            gradientLayer.startPoint = CGPoint(x: 0.0, y: 0.0)
            gradientLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
            gradientLayer.isHidden = true
            layer?.addSublayer(gradientLayer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            if !gradientLayer.isHidden, gradientLayer.frame != bounds {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                gradientLayer.frame = bounds
                CATransaction.commit()
            }
        }

        func update(cgImage: CGImage?, isDark: Bool, highContrast: Bool) {
            guard let layer else { return }
            if let cgImage {
                guard !showingImage || lastImage !== cgImage else { return }
                showingImage = true
                lastImage = cgImage
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                gradientLayer.isHidden = true
                layer.contents = cgImage
                CATransaction.commit()
            } else {
                guard showingImage || lastIsDark != isDark || lastHighContrast != highContrast else { return }
                showingImage = false
                lastImage = nil
                lastIsDark = isDark
                lastHighContrast = highContrast
                let colors: [CGColor] = if isDark {
                    [
                        CGColor(srgbRed: 0.055, green: 0.118, blue: 0.104, alpha: 1.0),
                        CGColor(srgbRed: 0.039, green: 0.086, blue: 0.078, alpha: 1.0),
                        CGColor(srgbRed: 0.027, green: 0.063, blue: 0.059, alpha: 1.0),
                    ]
                } else {
                    [
                        JadePalette.resolvedSRGB(for: .milky, isDark: false, highContrast: highContrast).nsColor.cgColor,
                        JadePalette.resolvedSRGB(for: .pearl, isDark: false, highContrast: highContrast).nsColor.cgColor,
                        JadePalette.resolvedSRGB(for: .celadonMist, isDark: false, highContrast: highContrast).nsColor.cgColor,
                    ]
                }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.contents = nil
                gradientLayer.frame = bounds
                gradientLayer.colors = colors
                gradientLayer.isHidden = false
                CATransaction.commit()
            }
        }
    }

    func makeNSView(context: Context) -> WallpaperLayerView {
        let view = WallpaperLayerView()
        view.update(cgImage: cgImage, isDark: isDark, highContrast: highContrast)
        return view
    }

    func updateNSView(_ nsView: WallpaperLayerView, context: Context) {
        nsView.update(cgImage: cgImage, isDark: isDark, highContrast: highContrast)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WallpaperLayerView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

/// Renders runtime Dock / Switcher / Preview app icons using bundled high-res assets and native drawing.
@MainActor
public enum JadeAppIconRenderer {
    private static var cache: [String: NSImage] = [:]
    private static var lastAppliedKey: String?
    private static var deferredApplyTask: Task<Void, Never>?

    /// Updates `NSApp?.applicationIconImage` only when the resolved icon style actually changed,
    /// avoiding redundant Dock IPC during unrelated appearance updates.
    public static func applyApplicationIconIfChanged(style: AppIconStyle, isDark: Bool) {
        deferredApplyTask?.cancel()
        deferredApplyTask = nil
        let effectiveStyle: AppIconStyle = style == .followTheme
            ? (isDark ? .obsidian : .celadon)
            : style
        let key = effectiveStyle.rawValue
        guard lastAppliedKey != key else { return }
        if let icon = image(for: style, isDark: isDark) {
            NSApp?.applicationIconImage = icon
            lastAppliedKey = key
        }
    }

    /// Coalesces Dock icon IPC after a live theme transition settles so rapid Light <-> Dark
    /// switches never stall the main thread (~15–20 ms Mach IPC to Dock) during animation frames.
    public static func scheduleApplicationIconUpdateIfChanged(
        style: AppIconStyle,
        isDark: Bool,
        delayMilliseconds: Int = 760
    ) {
        let effectiveStyle: AppIconStyle = style == .followTheme
            ? (isDark ? .obsidian : .celadon)
            : style
        let key = effectiveStyle.rawValue
        guard lastAppliedKey != key else {
            deferredApplyTask?.cancel()
            deferredApplyTask = nil
            return
        }
        deferredApplyTask?.cancel()
        deferredApplyTask = Task { @MainActor in
            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            }
            await JadeTransitionActivity.shared.waitUntilTransitionsSettle(pollIntervalMs: 80, maxWaitMs: 1_500)
            guard !Task.isCancelled else { return }
            applyApplicationIconIfChanged(style: style, isDark: isDark)
        }
    }

    public static func image(for style: AppIconStyle, isDark: Bool) -> NSImage? {
        let effectiveStyle: AppIconStyle = style == .followTheme
            ? (isDark ? .obsidian : .celadon)
            : style
        let cacheKey = effectiveStyle.rawValue
        if let cached = cache[cacheKey] { return cached }

        let result: NSImage?
        switch effectiveStyle {
        case .celadon, .followTheme:
            result = NSImage(named: NSImage.Name("brand-app-icon-light"))
                ?? NSImage(named: NSImage.Name("brand-jade-mark"))
        case .obsidian:
            result = NSImage(named: NSImage.Name("brand-app-icon-dark"))
                ?? NSImage(named: NSImage.Name("brand-jade-mark"))
        case .ivory:
            result = makeIvoryJadeIcon()
        }
        if let result { cache[cacheKey] = result }
        return result
    }

    private static func makeIvoryJadeIcon() -> NSImage? {
        let size = NSSize(width: 512, height: 512)
        return NSImage(size: size, flipped: false) { bounds in
            let rect = bounds.insetBy(dx: 28, dy: 28)
            let squircle = NSBezierPath(roundedRect: rect, xRadius: 108, yRadius: 108)
            let gradient = NSGradient(
                starting: NSColor(srgbRed: 0.988, green: 0.968, blue: 0.922, alpha: 1),
                ending: NSColor(srgbRed: 0.929, green: 0.892, blue: 0.816, alpha: 1)
            )
            gradient?.draw(in: squircle, angle: -90)
            NSColor(srgbRed: 0.788, green: 0.675, blue: 0.408, alpha: 0.52).setStroke()
            squircle.lineWidth = 5
            squircle.stroke()

            if let mark = NSImage(named: NSImage.Name("brand-weavepivot-mark-primary"))
                ?? NSImage(named: NSImage.Name("brand-jade-mark")) {
                let markRect = rect.insetBy(dx: 76, dy: 76)
                mark.draw(in: markRect, from: .zero, operation: .sourceOver, fraction: 0.96)
            }
            return true
        }
    }
}

/// Brand four-fold Song-celadon ruyi knot & satin-gold pivot emblem for the full-height sidebar.
public struct JadeBrandMark: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAppearance) private var appearance

    public var styleOverride: AppIconStyle?

    public init(styleOverride: AppIconStyle? = nil) {
        self.styleOverride = styleOverride
    }

    public var body: some View {
        let activeStyle = styleOverride ?? appearance.appIconStyle
        let isDark = colorScheme == .dark
        if activeStyle != .followTheme,
           let iconImage = JadeAppIconRenderer.image(for: activeStyle, isDark: isDark) {
            Image(nsImage: iconImage)
                .resizable()
                .scaledToFit()
                .accessibilityHidden(true)
        } else if let image = NSImage(named: NSImage.Name("brand-jade-mark"))
            ?? NSImage(named: NSImage.Name("brand-weavepivot-mark-primary")) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .accessibilityHidden(true)
        } else {
            JadeIcon(name: .brand, size: 44, style: .relief)
        }
    }
}

#if DEBUG || WEAVE_DEV_UI
/// Bridges legacy `WeaveSystemIcon` identifiers onto the 212-icon Liquid-Glass Jade system (Debug/Gallery compatibility only).
extension WeaveSystemIcon {
    public var jadeIcon: JadeIconName {
        switch self {
        case .clipboardHistory: .clipboard
        case .clipboardCopy: .copy
        case .clipboardPaste: .clipboard
        case .clipboardSearch: .search
        case .clipboardPin: .pin
        case .clipboardClear: .trash
        case .captureStart: .capture
        case .captureRegion: .capture
        case .captureWindow: .layoutSplit
        case .capturePreview: .eye
        case .captureAnnotate: .pencil
        case .captureExtractText: .ocr
        case .archiveBrowse: .archive
        case .archiveCompress: .archive
        case .archiveExtract: .unarchive
        case .archiveDestination: .folderOpen
        case .archiveEncrypted: .shield
        case .fileOpen: .document
        case .fileFolder: .files
        case .fileImport: .download
        case .fileExport: .export
        case .fileReveal: .openExternal
        case .fileLink: .link
        case .flowStart: .play
        case .flowPause: .pause
        case .flowStop: .stop
        case .flowRepeat: .refresh
        case .flowAddStep: .plus
        case .flowSuccess: .checkCircle
        case .flowFailure: .errorCircle
        }
    }
}
#endif

