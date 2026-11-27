import SwiftUI

/// Core design tokens for the Liquid Celadon Glass & sculpted warm jade component system.
/// Derived from the seven jade prototype references in `design/`.
enum JadePalette {
    // MARK: - Warm Ink & Text Hierarchy (Softened for Long-Session Comfort, WCAG AA+)
    /// Primary headings & key content — warm ink-jade `#1C2E2A` (~13.5:1 on milky jade).
    static let ink = Color(red: 0.110, green: 0.180, blue: 0.165)
    /// Form labels, body copy & subtle controls — calm celadon slate `#3A544F` (~7.8:1).
    static let secondaryInk = Color(red: 0.228, green: 0.329, blue: 0.310)
    /// Subtitles, metadata, timestamps & counts — gentle misty ink `#55706B` (~5.1:1, AA).
    static let muted = Color(red: 0.333, green: 0.439, blue: 0.420)

    // MARK: - Luminous Cabochon Jade Gem (3D Prominent Controls)
    static let gemTop = Color(red: 0.205, green: 0.775, blue: 0.505)
    static let gemMid = Color(red: 0.090, green: 0.615, blue: 0.388)
    static let gemBottom = Color(red: 0.048, green: 0.470, blue: 0.295)
    static let gemInnerGlow = Color(red: 0.520, green: 0.940, blue: 0.720)
    static let gemShadow = Color(red: 0.055, green: 0.440, blue: 0.275)

    // MARK: - Selected & Accent Jade Ink
    static let jade = gemMid
    /// Refined deep celadon for selected labels & icons `#176A4F` (~6.2:1 on light jade).
    static let deep = Color(red: 0.090, green: 0.416, blue: 0.310)
    static let highlight = Color(red: 0.640, green: 0.945, blue: 0.785)

    // MARK: - Soft Celadon Selection & Aura
    static let selectionTop = Color(red: 0.855, green: 0.985, blue: 0.915)
    static let selectionBottom = Color(red: 0.595, green: 0.895, blue: 0.745)
    static let selectionStroke = Color(red: 0.200, green: 0.710, blue: 0.480)
    static let selectedCardTop = Color(red: 0.925, green: 0.992, blue: 0.958)
    static let selectedCardBottom = Color(red: 0.855, green: 0.968, blue: 0.912)

    // MARK: - Warm Porcelain-Jade Surfaces
    static let milky = Color(red: 0.975, green: 0.998, blue: 0.988)
    static let pearl = Color(red: 0.915, green: 0.975, blue: 0.952)
    static let celadonMist = Color(red: 0.865, green: 0.952, blue: 0.918)
    static let recessedWell = Color(red: 0.840, green: 0.935, blue: 0.898)
    static let divider = Color(red: 0.110, green: 0.460, blue: 0.340)

    // MARK: - Semantic Accents
    static let starGold = Color(red: 0.965, green: 0.705, blue: 0.070)
    static let linkBlue = Color(red: 0.085, green: 0.510, blue: 0.925)
    static let zipTop = Color(red: 0.995, green: 0.835, blue: 0.365)
    static let zipBottom = Color(red: 0.865, green: 0.495, blue: 0.055)
    static let pdfRed = Color(red: 0.925, green: 0.255, blue: 0.175)
}

/// Comfortable desktop typography scale backed by macOS native system fonts
/// (PingFang SC for Simplified Chinese, SF Pro for Latin/digits, SF Mono for code).
enum JadeTypography {
    static let brandTitle = Font.system(size: 23, weight: .semibold)
    static let brandSubtitle = Font.system(size: 13.5, weight: .medium)
    static let panelTitle = Font.system(size: 21, weight: .semibold)
    static let sectionHeader = Font.system(size: 17, weight: .semibold)
    static let navItem = Font.system(size: 16.5, weight: .regular)
    static let navItemSelected = Font.system(size: 16.5, weight: .semibold)
    static let cardTitle = Font.system(size: 16.5, weight: .medium)
    static let cardTitleProminent = Font.system(size: 18.5, weight: .semibold)
    static let body = Font.system(size: 16.5, weight: .regular)
    static let label = Font.system(size: 15.5, weight: .regular)
    static let control = Font.system(size: 15.5, weight: .medium)
    static let controlCompact = Font.system(size: 14.5, weight: .medium)
    static let caption = Font.system(size: 14, weight: .regular)
    static let captionMedium = Font.system(size: 14, weight: .medium)
    static let micro = Font.system(size: 13, weight: .medium)
    static let code = Font.system(size: 15.5, weight: .regular, design: .monospaced)
}

/// Interruptible motion curves that automatically collapse when Reduce Motion is enabled.
enum JadeMotion {
    static let interactive = Animation.spring(duration: 0.22, bounce: 0.16)
    static let selection = Animation.spring(duration: 0.26, bounce: 0.14)
    static let hover = Animation.easeOut(duration: 0.14)

    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}

/// Unified multi-column grid proportions shared across all seven workspace pages,
/// anchored to the Files page (`文件`):
/// - 3-column pages (`文件`, `剪贴板`, `织流`, `设置`, `截图`): `[leadingColumnRatio, .infinity, trailingColumnRatio]`
/// - 2-column pages (`织台`, `工具箱`): `[.infinity, trailingColumnRatio]`
enum JadeLayout {
    static let columnSpacing: CGFloat = 10
    static let leadingColumnRatio: CGFloat = 0.156
    static let trailingColumnRatio: CGFloat = 0.264
}

/// Visual elevation tiers balancing native macOS 26 Liquid Glass with sculpted porcelain-jade clarity.
enum JadeSurfaceTier {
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
    @Entry var jadeForceOpaqueFallback = false
}
