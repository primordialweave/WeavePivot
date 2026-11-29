import AppKit
import SwiftUI

/// Core design tokens for the Liquid Celadon Glass & sculpted warm jade component system.
/// Promoted from `poc/jade-workspace/` into the production `WeavePivot` app.
public enum JadePalette {
    // MARK: - Warm Ink & Text Hierarchy (Softened for Long-Session Comfort, WCAG AA+)
    /// Primary headings & key content — warm ink-jade `#1C2E2A` (~13.5:1 on milky jade).
    public static let ink = Color(red: 0.110, green: 0.180, blue: 0.165)
    /// Form labels, body copy & subtle controls — calm celadon slate `#3A544F` (~7.8:1).
    public static let secondaryInk = Color(red: 0.228, green: 0.329, blue: 0.310)
    /// Subtitles, metadata, timestamps & counts — gentle misty ink `#55706B` (~5.1:1, AA).
    public static let muted = Color(red: 0.333, green: 0.439, blue: 0.420)

    // MARK: - Luminous Cabochon Jade Gem (3D Prominent Controls)
    public static let gemTop = Color(red: 0.205, green: 0.775, blue: 0.505)
    public static let gemMid = Color(red: 0.090, green: 0.615, blue: 0.388)
    public static let gemBottom = Color(red: 0.048, green: 0.470, blue: 0.295)
    public static let gemInnerGlow = Color(red: 0.520, green: 0.940, blue: 0.720)
    public static let gemShadow = Color(red: 0.055, green: 0.440, blue: 0.275)

    // MARK: - Selected & Accent Jade Ink
    public static let jade = gemMid
    /// Refined deep celadon for selected labels & icons `#176A4F` (~6.2:1 on light jade).
    public static let deep = Color(red: 0.090, green: 0.416, blue: 0.310)
    public static let highlight = Color(red: 0.640, green: 0.945, blue: 0.785)

    // MARK: - Soft Celadon Selection & Aura
    public static let selectionTop = Color(red: 0.855, green: 0.985, blue: 0.915)
    public static let selectionBottom = Color(red: 0.595, green: 0.895, blue: 0.745)
    public static let selectionStroke = Color(red: 0.200, green: 0.710, blue: 0.480)
    public static let selectedCardTop = Color(red: 0.925, green: 0.992, blue: 0.958)
    public static let selectedCardBottom = Color(red: 0.855, green: 0.968, blue: 0.912)

    // MARK: - Warm Porcelain-Jade Surfaces
    public static let milky = Color(red: 0.975, green: 0.998, blue: 0.988)
    public static let pearl = Color(red: 0.915, green: 0.975, blue: 0.952)
    public static let celadonMist = Color(red: 0.865, green: 0.952, blue: 0.918)
    public static let recessedWell = Color(red: 0.840, green: 0.935, blue: 0.898)
    public static let divider = Color(red: 0.110, green: 0.460, blue: 0.340)

    // MARK: - Semantic Accents
    public static let starGold = Color(red: 0.965, green: 0.705, blue: 0.070)
    public static let linkBlue = Color(red: 0.085, green: 0.510, blue: 0.925)
    public static let zipTop = Color(red: 0.995, green: 0.835, blue: 0.365)
    public static let zipBottom = Color(red: 0.865, green: 0.495, blue: 0.055)
    public static let pdfRed = Color(red: 0.925, green: 0.255, blue: 0.175)
}

/// Comfortable desktop typography scale backed by macOS native system fonts
/// (PingFang SC for Simplified Chinese, SF Pro for Latin/digits, SF Mono for code).
public enum JadeTypography {
    public static let brandTitle = Font.system(size: 23, weight: .semibold)
    public static let brandSubtitle = Font.system(size: 13.5, weight: .medium)
    public static let panelTitle = Font.system(size: 21, weight: .semibold)
    public static let sectionHeader = Font.system(size: 17, weight: .semibold)
    public static let navItem = Font.system(size: 16.5, weight: .regular)
    public static let navItemSelected = Font.system(size: 16.5, weight: .semibold)
    public static let cardTitle = Font.system(size: 16.5, weight: .medium)
    public static let cardTitleProminent = Font.system(size: 18.5, weight: .semibold)
    public static let body = Font.system(size: 16.5, weight: .regular)
    public static let label = Font.system(size: 15.5, weight: .regular)
    public static let control = Font.system(size: 15.5, weight: .medium)
    public static let controlCompact = Font.system(size: 14.5, weight: .medium)
    public static let caption = Font.system(size: 14, weight: .regular)
    public static let captionMedium = Font.system(size: 14, weight: .medium)
    public static let micro = Font.system(size: 13, weight: .medium)
    public static let code = Font.system(size: 15.5, weight: .regular, design: .monospaced)
}

/// Interruptible motion curves that automatically collapse when Reduce Motion is enabled.
public enum JadeMotion {
    enum Preset: String, CaseIterable {
        case interactive, selection, hover

        var milliseconds: Int {
            switch self {
            case .interactive: 180
            case .selection: 240
            case .hover: 140
            }
        }

        var bounce: Double? {
            switch self {
            case .interactive: 0.14
            case .selection: 0.12
            case .hover: nil
            }
        }

        var animation: Animation {
            let duration = Double(milliseconds) / 1000
            if let bounce { return .spring(duration: duration, bounce: bounce) }
            return .timingCurve(0.23, 1.0, 0.32, 1.0, duration: duration)
        }
    }

    public static let interactive = Preset.interactive.animation
    public static let selection = Preset.selection.animation
    public static let hover = Preset.hover.animation
    /// Critically damped page / view-mode transition (`210 ms`, zero overshoot).
    public static let page = Animation.spring(duration: 0.21, bounce: 0.0)
    /// Crisp entrance spring for banners, floating action bars, and inspector panels (`230 ms`).
    public static let enter = Animation.spring(duration: 0.23, bounce: 0.08)

    public static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }

    public static func revealTransition(reduceMotion: Bool, offsetY: CGFloat = 5) -> AnyTransition {
        guard !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: offsetY)),
            removal: .opacity
        )
    }

    public static func scaleRevealTransition(reduceMotion: Bool, scale: CGFloat = 0.97) -> AnyTransition {
        guard !reduceMotion else { return .identity }
        return .opacity.combined(with: .scale(scale: scale))
    }
}

/// Unified multi-column grid proportions shared across all workspace pages (anchored to Files):
/// - 3-column pages: `[leadingColumnRatio, .infinity, trailingColumnRatio]`
/// - 2-column pages: `[.infinity, trailingColumnRatio]`
public enum JadeLayout {
    public static let windowDefaultWidth: CGFloat = 1380
    public static let windowDefaultHeight: CGFloat = 840
    public static let windowMinWidth: CGFloat = 1020
    public static let windowMinHeight: CGFloat = 620
    public static let sidebarWidth: CGFloat = 158
    public static let windowInset: CGFloat = 8
    public static let columnSpacing: CGFloat = 10
    public static let leadingColumnRatio: CGFloat = 0.156
    public static let trailingColumnRatio: CGFloat = 0.264
}

/// Visual elevation tiers balancing native macOS 26 Liquid Glass with sculpted porcelain-jade clarity.
public enum JadeSurfaceTier: String, CaseIterable, Sendable {
    /// Translucent outer column/workspace container floating over the misty mountain wallpaper.
    case shell
    /// Crisp elevated porcelain-jade content card (asset tile, flow node, tool card, clipboard row).
    case card
    /// Softly carved recessed jade well (text preview, dotted flow canvas, grouped list container).
    case inset
    /// Native macOS 26 Liquid Glass layer with warm celadon tint and sculpted specular bevel.
    case floatingGlass
}

extension EnvironmentValues {
    @Entry public var jadeForceOpaqueFallback = false
}

/// Misty celadon mountain window backdrop with automatic opaque fallback under
/// Reduce Transparency or Increased Contrast.
public struct JadeWallpaper: View {
    private static let cachedLandscapeImage: NSImage? = NSImage(named: NSImage.Name("bg-celadon-landscape-window-light"))

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public let alignment: Alignment

    public init(alignment: Alignment = .center) {
        self.alignment = alignment
    }

    public var body: some View {
        GeometryReader { proxy in
            if !forceOpaqueFallback, !reduceTransparency, contrast != .increased,
               let image = Self.cachedLandscapeImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.medium)
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
                    .clipped()
            } else {
                LinearGradient(
                    colors: [JadePalette.milky, JadePalette.pearl, JadePalette.celadonMist],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Brand four-fold Song-celadon ruyi knot & satin-gold pivot emblem for the full-height sidebar.
public struct JadeBrandMark: View {
    public init() {}

    public var body: some View {
        if let image = NSImage(named: NSImage.Name("brand-jade-mark"))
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

/// Bridges legacy `WeaveSystemIcon` & `WeaveFeatureIcon` identifiers onto the 121-icon Liquid-Glass Jade system.
extension WeaveSystemIcon {
    var jadeIcon: JadeIconName {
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
        case .flowFailure: .warning
        }
    }
}

extension WeaveFeatureIcon {
    var jadeIcon: JadeIconName {
        switch self {
        case .islandHub: .brand
        case .weaveDesk: .desk
        case .weaveFlow: .flow
        case .quickCollect: .download
        case .captureToDesk: .capture
        case .clipboardToFlow: .clipboard
        case .flowPresets: .presets
        case .flowResults: .checkCircle
        }
    }
}

