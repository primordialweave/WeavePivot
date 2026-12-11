import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Authentic jade stone varieties mapping real mineral colors, translucency,
/// and luster types (油脂光泽 waxy vs. 冰种玻璃光泽 vitreous) to UI semantic roles.
public enum JadeMaterial: String, CaseIterable, Identifiable, Sendable {
    /// 羊脂白玉 — Warm mutton-fat white jade (waxy luster): default pills, pearl knobs, cards, dropdowns.
    case muttonFatWhite
    /// 冰种青玉 — Translucent ice celadon jade: active navigation lozenges, soft actions, folders, carved glyphs.
    case celadonJade
    /// 帝王绿翡翠 — Imperial emerald cabochon jade: prominent CTAs, active tabs, switches, checkboxes.
    case imperialEmerald
    /// 晴水蓝玉 — Clear blue-water jade: links, info accents, Settings accent #2.
    case blueWater
    /// 黄沁蜜玉 — Warm honey-amber jade: archives, favorites, Settings accent #3.
    case amberHoney
    /// 芙蓉粉玉 — Translucent hibiscus rose jade: pink tags, Settings accent #4.
    case roseHibiscus
    /// 春彩紫玉 — Translucent lavender violet jade: Settings accent #5.
    case lavenderViolet
    /// 朱砂红玉 — Cinnabar coral jade: PDF badges, red seals.
    case cinnabarRed
    /// 玄墨玉 — Obsidian ink jade: dark icon badges & dark accents.
    case obsidianInk
    /// 鎏金墨玉 — Hetian ink-black nephrite inlaid with warm champagne gold: Weave Island & Golden Weft signature stone.
    case obsidianGold

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .muttonFatWhite: "羊脂白玉"
        case .celadonJade: "冰种青玉"
        case .imperialEmerald: "帝王绿翡翠"
        case .blueWater: "晴水蓝玉"
        case .amberHoney: "黄沁蜜玉"
        case .roseHibiscus: "芙蓉粉玉"
        case .lavenderViolet: "春彩紫玉"
        case .cinnabarRed: "朱砂红玉"
        case .obsidianInk: "玄墨玉"
        case .obsidianGold: "鎏金墨玉"
        }
    }

    /// All 10 Design System jade stone varieties selectable in Appearance & Design System settings.
    public static let accentChoices: [JadeMaterial] = [
        .imperialEmerald,
        .celadonJade,
        .blueWater,
        .amberHoney,
        .roseHibiscus,
        .lavenderViolet,
        .cinnabarRed,
        .muttonFatWhite,
        .obsidianInk,
        .obsidianGold
    ]

    public struct OpticalSpec: Sendable {
        /// Sunlit upper dome color.
        public let crown: Color
        /// Core translucent body color.
        public let body: Color
        /// Deep rounded edge / bevel shadow color.
        public let deepEdge: Color
        /// Warm lower subsurface transmitted caustic glow color.
        public let caustic: Color
        /// Upper inner rim highlight color.
        public let rimLight: Color
        /// Colored ambient drop shadow cast onto underlying surface.
        public let castShadow: Color
        /// Contrasting foreground ink color on this stone.
        public let foreground: Color
        /// Specular crown opacity (higher = glassy ice jade, softer = waxy mutton-fat jade).
        public let luster: Double
        /// Whether this is a light/pale stone (uses darker ink & subtler inner depth).
        public let isLight: Bool

        public init(
            crown: Color,
            body: Color,
            deepEdge: Color,
            caustic: Color,
            rimLight: Color,
            castShadow: Color,
            foreground: Color,
            luster: Double,
            isLight: Bool
        ) {
            self.crown = crown
            self.body = body
            self.deepEdge = deepEdge
            self.caustic = caustic
            self.rimLight = rimLight
            self.castShadow = castShadow
            self.foreground = foreground
            self.luster = luster
            self.isLight = isLight
        }
    }

    public var spec: OpticalSpec {
        switch self {
        case .muttonFatWhite:
            return OpticalSpec(
                crown: Color(red: 0.992, green: 1.000, blue: 0.996),
                body: Color(red: 0.945, green: 0.984, blue: 0.968),
                deepEdge: Color(red: 0.775, green: 0.880, blue: 0.840),
                caustic: Color(red: 0.985, green: 1.000, blue: 0.992),
                rimLight: .white,
                castShadow: Color(red: 0.110, green: 0.420, blue: 0.320),
                foreground: JadePalette.ink,
                luster: 0.72,
                isLight: true
            )

        case .celadonJade:
            return OpticalSpec(
                crown: Color(red: 0.855, green: 0.985, blue: 0.922),
                body: Color(red: 0.655, green: 0.915, blue: 0.790),
                deepEdge: Color(red: 0.255, green: 0.695, blue: 0.505),
                caustic: Color(red: 0.900, green: 1.000, blue: 0.945),
                rimLight: .white,
                castShadow: Color(red: 0.100, green: 0.520, blue: 0.355),
                foreground: Color(red: 0.065, green: 0.345, blue: 0.245),
                luster: 0.66,
                isLight: true
            )

        case .imperialEmerald:
            return OpticalSpec(
                crown: Color(red: 0.220, green: 0.795, blue: 0.525),
                body: Color(red: 0.085, green: 0.615, blue: 0.390),
                deepEdge: Color(red: 0.032, green: 0.395, blue: 0.245),
                caustic: Color(red: 0.480, green: 0.960, blue: 0.725),
                rimLight: Color(red: 0.860, green: 1.000, blue: 0.935),
                castShadow: Color(red: 0.055, green: 0.460, blue: 0.285),
                foreground: .white,
                luster: 0.56,
                isLight: false
            )

        case .blueWater:
            return OpticalSpec(
                crown: Color(red: 0.385, green: 0.750, blue: 0.985),
                body: Color(red: 0.165, green: 0.545, blue: 0.885),
                deepEdge: Color(red: 0.075, green: 0.355, blue: 0.695),
                caustic: Color(red: 0.660, green: 0.910, blue: 1.000),
                rimLight: Color(red: 0.900, green: 0.975, blue: 1.000),
                castShadow: Color(red: 0.095, green: 0.390, blue: 0.740),
                foreground: .white,
                luster: 0.58,
                isLight: false
            )

        case .amberHoney:
            return OpticalSpec(
                crown: Color(red: 0.995, green: 0.845, blue: 0.415),
                body: Color(red: 0.915, green: 0.605, blue: 0.145),
                deepEdge: Color(red: 0.685, green: 0.365, blue: 0.035),
                caustic: Color(red: 1.000, green: 0.935, blue: 0.660),
                rimLight: Color(red: 1.000, green: 0.975, blue: 0.875),
                castShadow: Color(red: 0.740, green: 0.420, blue: 0.055),
                foreground: Color(red: 0.255, green: 0.125, blue: 0.020),
                luster: 0.58,
                isLight: false
            )

        case .roseHibiscus:
            return OpticalSpec(
                crown: Color(red: 0.995, green: 0.625, blue: 0.755),
                body: Color(red: 0.880, green: 0.385, blue: 0.560),
                deepEdge: Color(red: 0.665, green: 0.205, blue: 0.380),
                caustic: Color(red: 1.000, green: 0.815, blue: 0.885),
                rimLight: Color(red: 1.000, green: 0.935, blue: 0.960),
                castShadow: Color(red: 0.720, green: 0.245, blue: 0.425),
                foreground: .white,
                luster: 0.56,
                isLight: false
            )

        case .lavenderViolet:
            return OpticalSpec(
                crown: Color(red: 0.745, green: 0.610, blue: 0.985),
                body: Color(red: 0.540, green: 0.380, blue: 0.875),
                deepEdge: Color(red: 0.365, green: 0.220, blue: 0.685),
                caustic: Color(red: 0.865, green: 0.790, blue: 1.000),
                rimLight: Color(red: 0.955, green: 0.925, blue: 1.000),
                castShadow: Color(red: 0.405, green: 0.255, blue: 0.720),
                foreground: .white,
                luster: 0.56,
                isLight: false
            )

        case .cinnabarRed:
            return OpticalSpec(
                crown: Color(red: 0.975, green: 0.445, blue: 0.375),
                body: Color(red: 0.845, green: 0.235, blue: 0.175),
                deepEdge: Color(red: 0.615, green: 0.115, blue: 0.085),
                caustic: Color(red: 1.000, green: 0.675, blue: 0.610),
                rimLight: Color(red: 1.000, green: 0.900, blue: 0.880),
                castShadow: Color(red: 0.685, green: 0.155, blue: 0.115),
                foreground: .white,
                luster: 0.52,
                isLight: false
            )

        case .obsidianInk:
            return OpticalSpec(
                crown: Color(red: 0.215, green: 0.320, blue: 0.305),
                body: Color(red: 0.105, green: 0.175, blue: 0.165),
                deepEdge: Color(red: 0.045, green: 0.090, blue: 0.085),
                caustic: Color(red: 0.360, green: 0.575, blue: 0.515),
                rimLight: Color(red: 0.720, green: 0.860, blue: 0.820),
                castShadow: Color(red: 0.040, green: 0.090, blue: 0.080),
                foreground: Color(red: 0.880, green: 0.980, blue: 0.940),
                luster: 0.45,
                isLight: false
            )

        case .obsidianGold:
            return OpticalSpec(
                crown: Color(red: 0.315, green: 0.258, blue: 0.165),
                body: Color(red: 0.145, green: 0.122, blue: 0.092),
                deepEdge: Color(red: 0.058, green: 0.050, blue: 0.042),
                caustic: Color(red: 0.945, green: 0.785, blue: 0.445),
                rimLight: Color(red: 0.985, green: 0.905, blue: 0.695),
                castShadow: Color(red: 0.095, green: 0.070, blue: 0.030),
                foreground: Color(red: 0.975, green: 0.922, blue: 0.790),
                luster: 0.58,
                isLight: false
            )
        }
    }

    private static func adaptiveColor(
        light: (CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1.0)
        })
    }

    /// Returns the soft pale companion tint (ice-jade selection tone in Light, luminous dark jade aura in Dark)
    /// dynamically resolved via native macOS appearance providers for WCAG AA+ contrast in both themes.
    public var softSelectionSpec: OpticalSpec {
        switch self {
        case .imperialEmerald:
            return OpticalSpec(
                crown: Self.adaptiveColor(light: (0.880, 0.985, 0.935), dark: (0.125, 0.322, 0.259)),
                body: Self.adaptiveColor(light: (0.640, 0.910, 0.785), dark: (0.086, 0.239, 0.192)),
                deepEdge: Self.adaptiveColor(light: (0.285, 0.720, 0.545), dark: (0.047, 0.149, 0.122)),
                caustic: Self.adaptiveColor(light: (0.935, 1.000, 0.965), dark: (0.255, 0.640, 0.505)),
                rimLight: Self.adaptiveColor(light: (1.0, 1.0, 1.0), dark: (0.580, 0.920, 0.800)),
                castShadow: Self.adaptiveColor(light: (0.120, 0.545, 0.375), dark: (0.020, 0.090, 0.070)),
                foreground: Self.adaptiveColor(light: (0.090, 0.416, 0.310), dark: (0.720, 0.965, 0.875)),
                luster: 0.68,
                isLight: true
            )
        case .celadonJade:
            return OpticalSpec(
                crown: Self.adaptiveColor(light: (0.910, 0.992, 0.960), dark: (0.145, 0.345, 0.310)),
                body: Self.adaptiveColor(light: (0.745, 0.945, 0.865), dark: (0.102, 0.265, 0.238)),
                deepEdge: Self.adaptiveColor(light: (0.375, 0.760, 0.630), dark: (0.058, 0.175, 0.155)),
                caustic: Self.adaptiveColor(light: (0.955, 1.000, 0.980), dark: (0.360, 0.720, 0.635)),
                rimLight: Self.adaptiveColor(light: (1.0, 1.0, 1.0), dark: (0.685, 0.955, 0.895)),
                castShadow: Self.adaptiveColor(light: (0.165, 0.585, 0.460), dark: (0.028, 0.105, 0.092)),
                foreground: Self.adaptiveColor(light: (0.075, 0.385, 0.310), dark: (0.790, 0.980, 0.935)),
                luster: 0.70,
                isLight: true
            )
        case .muttonFatWhite:
            return OpticalSpec(
                crown: Self.adaptiveColor(light: (0.996, 0.992, 0.978), dark: (0.260, 0.285, 0.272)),
                body: Self.adaptiveColor(light: (0.945, 0.932, 0.895), dark: (0.195, 0.218, 0.208)),
                deepEdge: Self.adaptiveColor(light: (0.765, 0.740, 0.675), dark: (0.122, 0.140, 0.132)),
                caustic: Self.adaptiveColor(light: (1.000, 0.995, 0.980), dark: (0.520, 0.555, 0.525)),
                rimLight: Self.adaptiveColor(light: (1.0, 1.0, 1.0), dark: (0.865, 0.885, 0.855)),
                castShadow: Self.adaptiveColor(light: (0.480, 0.460, 0.395), dark: (0.055, 0.065, 0.060)),
                foreground: Self.adaptiveColor(light: (0.215, 0.235, 0.215), dark: (0.955, 0.950, 0.925)),
                luster: 0.72,
                isLight: true
            )
        case .obsidianInk:
            return OpticalSpec(
                crown: Self.adaptiveColor(light: (0.865, 0.905, 0.898), dark: (0.205, 0.255, 0.252)),
                body: Self.adaptiveColor(light: (0.755, 0.818, 0.808), dark: (0.148, 0.190, 0.188)),
                deepEdge: Self.adaptiveColor(light: (0.455, 0.545, 0.535), dark: (0.088, 0.118, 0.118)),
                caustic: Self.adaptiveColor(light: (0.915, 0.945, 0.940), dark: (0.420, 0.525, 0.515)),
                rimLight: Self.adaptiveColor(light: (1.0, 1.0, 1.0), dark: (0.745, 0.835, 0.825)),
                castShadow: Self.adaptiveColor(light: (0.165, 0.235, 0.228), dark: (0.030, 0.045, 0.045)),
                foreground: Self.adaptiveColor(light: (0.110, 0.185, 0.178), dark: (0.895, 0.950, 0.940)),
                luster: 0.56,
                isLight: true
            )
        case .blueWater:
            return OpticalSpec(
                crown: Self.adaptiveColor(light: (0.875, 0.960, 1.000), dark: (0.122, 0.255, 0.388)),
                body: Self.adaptiveColor(light: (0.685, 0.875, 0.990), dark: (0.086, 0.188, 0.298)),
                deepEdge: Self.adaptiveColor(light: (0.305, 0.625, 0.895), dark: (0.047, 0.114, 0.192)),
                caustic: Self.adaptiveColor(light: (0.925, 0.985, 1.000), dark: (0.320, 0.585, 0.875)),
                rimLight: Self.adaptiveColor(light: (1.0, 1.0, 1.0), dark: (0.650, 0.840, 1.000)),
                castShadow: Self.adaptiveColor(light: (0.155, 0.485, 0.800), dark: (0.024, 0.075, 0.145)),
                foreground: Self.adaptiveColor(light: (0.085, 0.305, 0.565), dark: (0.760, 0.905, 1.000)),
                luster: 0.66,
                isLight: true
            )
        case .amberHoney:
            return OpticalSpec(
                crown: Self.adaptiveColor(light: (1.000, 0.965, 0.840), dark: (0.355, 0.250, 0.095)),
                body: Self.adaptiveColor(light: (0.990, 0.865, 0.570), dark: (0.265, 0.185, 0.068)),
                deepEdge: Self.adaptiveColor(light: (0.845, 0.565, 0.155), dark: (0.165, 0.110, 0.035)),
                caustic: Self.adaptiveColor(light: (1.000, 0.980, 0.900), dark: (0.820, 0.580, 0.190)),
                rimLight: Self.adaptiveColor(light: (1.0, 1.0, 1.0), dark: (1.000, 0.860, 0.540)),
                castShadow: Self.adaptiveColor(light: (0.780, 0.490, 0.090), dark: (0.120, 0.075, 0.020)),
                foreground: Self.adaptiveColor(light: (0.415, 0.225, 0.030), dark: (1.000, 0.880, 0.590)),
                luster: 0.66,
                isLight: true
            )
        case .roseHibiscus:
            return OpticalSpec(
                crown: Self.adaptiveColor(light: (1.000, 0.915, 0.945), dark: (0.365, 0.155, 0.235)),
                body: Self.adaptiveColor(light: (0.990, 0.760, 0.845), dark: (0.275, 0.110, 0.175)),
                deepEdge: Self.adaptiveColor(light: (0.835, 0.415, 0.575), dark: (0.175, 0.065, 0.110)),
                caustic: Self.adaptiveColor(light: (1.000, 0.950, 0.970), dark: (0.845, 0.420, 0.580)),
                rimLight: Self.adaptiveColor(light: (1.0, 1.0, 1.0), dark: (1.000, 0.760, 0.855)),
                castShadow: Self.adaptiveColor(light: (0.760, 0.310, 0.485), dark: (0.140, 0.045, 0.085)),
                foreground: Self.adaptiveColor(light: (0.480, 0.145, 0.285), dark: (1.000, 0.815, 0.890)),
                luster: 0.66,
                isLight: true
            )
        case .lavenderViolet:
            return OpticalSpec(
                crown: Self.adaptiveColor(light: (0.940, 0.910, 1.000), dark: (0.235, 0.175, 0.388)),
                body: Self.adaptiveColor(light: (0.820, 0.745, 0.985), dark: (0.175, 0.125, 0.298)),
                deepEdge: Self.adaptiveColor(light: (0.545, 0.415, 0.855), dark: (0.110, 0.075, 0.195)),
                caustic: Self.adaptiveColor(light: (0.965, 0.945, 1.000), dark: (0.590, 0.460, 0.900)),
                rimLight: Self.adaptiveColor(light: (1.0, 1.0, 1.0), dark: (0.845, 0.775, 1.000)),
                castShadow: Self.adaptiveColor(light: (0.465, 0.320, 0.785), dark: (0.080, 0.050, 0.150)),
                foreground: Self.adaptiveColor(light: (0.285, 0.175, 0.555), dark: (0.875, 0.825, 1.000)),
                luster: 0.66,
                isLight: true
            )
        case .cinnabarRed:
            return OpticalSpec(
                crown: Self.adaptiveColor(light: (1.000, 0.910, 0.895), dark: (0.385, 0.145, 0.130)),
                body: Self.adaptiveColor(light: (0.985, 0.735, 0.695), dark: (0.285, 0.102, 0.090)),
                deepEdge: Self.adaptiveColor(light: (0.820, 0.350, 0.290), dark: (0.180, 0.060, 0.055)),
                caustic: Self.adaptiveColor(light: (1.000, 0.945, 0.930), dark: (0.875, 0.375, 0.320)),
                rimLight: Self.adaptiveColor(light: (1.0, 1.0, 1.0), dark: (1.000, 0.735, 0.700)),
                castShadow: Self.adaptiveColor(light: (0.730, 0.235, 0.180), dark: (0.145, 0.045, 0.040)),
                foreground: Self.adaptiveColor(light: (0.480, 0.115, 0.085), dark: (1.000, 0.790, 0.760)),
                luster: 0.64,
                isLight: true
            )
        case .obsidianGold:
            return OpticalSpec(
                crown: Self.adaptiveColor(light: (0.985, 0.955, 0.880), dark: (0.295, 0.232, 0.125)),
                body: Self.adaptiveColor(light: (0.945, 0.875, 0.720), dark: (0.205, 0.160, 0.088)),
                deepEdge: Self.adaptiveColor(light: (0.760, 0.605, 0.310), dark: (0.118, 0.092, 0.050)),
                caustic: Self.adaptiveColor(light: (1.000, 0.975, 0.910), dark: (0.865, 0.685, 0.335)),
                rimLight: Self.adaptiveColor(light: (1.0, 1.0, 1.0), dark: (0.985, 0.885, 0.625)),
                castShadow: Self.adaptiveColor(light: (0.520, 0.395, 0.165), dark: (0.085, 0.060, 0.022)),
                foreground: Self.adaptiveColor(light: (0.265, 0.180, 0.048), dark: (0.980, 0.905, 0.705)),
                luster: 0.64,
                isLight: true
            )
        }
    }

    /// Pure sRGB pale translucent ice-jade glaze for 3-layer `JadeIcon` `.frontGlass` and
    /// high-contrast `.deepMark` ink. Intentionally non-adaptive so Obsidian Dark icons retain
    /// crisp 3-layer depth (saturated back jade -> moon-ivory -> frosted ice-jade glass) and
    /// >= 6.5:1 mark contrast in both live Dark windows and offscreen `ImageRenderer` proofs.
    var iconGlassSpec: OpticalSpec {
        switch self {
        case .imperialEmerald:
            return OpticalSpec(
                crown: Color(red: 0.880, green: 0.985, blue: 0.935),
                body: Color(red: 0.640, green: 0.910, blue: 0.785),
                deepEdge: Color(red: 0.285, green: 0.720, blue: 0.545),
                caustic: Color(red: 0.935, green: 1.000, blue: 0.965),
                rimLight: .white,
                castShadow: Color(red: 0.120, green: 0.545, blue: 0.375),
                foreground: Color(red: 0.090, green: 0.416, blue: 0.310),
                luster: 0.68,
                isLight: true
            )
        case .celadonJade:
            return OpticalSpec(
                crown: Color(red: 0.910, green: 0.992, blue: 0.960),
                body: Color(red: 0.745, green: 0.945, blue: 0.865),
                deepEdge: Color(red: 0.375, green: 0.760, blue: 0.630),
                caustic: Color(red: 0.955, green: 1.000, blue: 0.980),
                rimLight: .white,
                castShadow: Color(red: 0.165, green: 0.585, blue: 0.460),
                foreground: Color(red: 0.075, green: 0.385, blue: 0.310),
                luster: 0.70,
                isLight: true
            )
        case .muttonFatWhite:
            return OpticalSpec(
                crown: Color(red: 0.996, green: 0.992, blue: 0.978),
                body: Color(red: 0.945, green: 0.932, blue: 0.895),
                deepEdge: Color(red: 0.765, green: 0.740, blue: 0.675),
                caustic: Color(red: 1.000, green: 0.995, blue: 0.980),
                rimLight: .white,
                castShadow: Color(red: 0.480, green: 0.460, blue: 0.395),
                foreground: Color(red: 0.215, green: 0.235, blue: 0.215),
                luster: 0.72,
                isLight: true
            )
        case .obsidianInk:
            return OpticalSpec(
                crown: Color(red: 0.865, green: 0.905, blue: 0.898),
                body: Color(red: 0.755, green: 0.818, blue: 0.808),
                deepEdge: Color(red: 0.455, green: 0.545, blue: 0.535),
                caustic: Color(red: 0.915, green: 0.945, blue: 0.940),
                rimLight: .white,
                castShadow: Color(red: 0.165, green: 0.235, blue: 0.228),
                foreground: Color(red: 0.110, green: 0.185, blue: 0.178),
                luster: 0.56,
                isLight: true
            )
        case .blueWater:
            return OpticalSpec(
                crown: Color(red: 0.875, green: 0.960, blue: 1.000),
                body: Color(red: 0.685, green: 0.875, blue: 0.990),
                deepEdge: Color(red: 0.305, green: 0.625, blue: 0.895),
                caustic: Color(red: 0.925, green: 0.985, blue: 1.000),
                rimLight: .white,
                castShadow: Color(red: 0.155, green: 0.485, blue: 0.800),
                foreground: Color(red: 0.085, green: 0.305, blue: 0.565),
                luster: 0.66,
                isLight: true
            )
        case .amberHoney:
            return OpticalSpec(
                crown: Color(red: 1.000, green: 0.965, blue: 0.840),
                body: Color(red: 0.990, green: 0.865, blue: 0.570),
                deepEdge: Color(red: 0.845, green: 0.565, blue: 0.155),
                caustic: Color(red: 1.000, green: 0.980, blue: 0.900),
                rimLight: .white,
                castShadow: Color(red: 0.780, green: 0.490, blue: 0.090),
                foreground: Color(red: 0.415, green: 0.225, blue: 0.030),
                luster: 0.66,
                isLight: true
            )
        case .roseHibiscus:
            return OpticalSpec(
                crown: Color(red: 1.000, green: 0.915, blue: 0.945),
                body: Color(red: 0.990, green: 0.760, blue: 0.845),
                deepEdge: Color(red: 0.835, green: 0.415, blue: 0.575),
                caustic: Color(red: 1.000, green: 0.950, blue: 0.970),
                rimLight: .white,
                castShadow: Color(red: 0.760, green: 0.310, blue: 0.485),
                foreground: Color(red: 0.480, green: 0.145, blue: 0.285),
                luster: 0.66,
                isLight: true
            )
        case .lavenderViolet:
            return OpticalSpec(
                crown: Color(red: 0.940, green: 0.910, blue: 1.000),
                body: Color(red: 0.820, green: 0.745, blue: 0.985),
                deepEdge: Color(red: 0.545, green: 0.415, blue: 0.855),
                caustic: Color(red: 0.965, green: 0.945, blue: 1.000),
                rimLight: .white,
                castShadow: Color(red: 0.465, green: 0.320, blue: 0.785),
                foreground: Color(red: 0.285, green: 0.175, blue: 0.555),
                luster: 0.66,
                isLight: true
            )
        case .cinnabarRed:
            return OpticalSpec(
                crown: Color(red: 1.000, green: 0.910, blue: 0.895),
                body: Color(red: 0.985, green: 0.735, blue: 0.695),
                deepEdge: Color(red: 0.820, green: 0.350, blue: 0.290),
                caustic: Color(red: 1.000, green: 0.945, blue: 0.930),
                rimLight: .white,
                castShadow: Color(red: 0.730, green: 0.235, blue: 0.180),
                foreground: Color(red: 0.480, green: 0.115, blue: 0.085),
                luster: 0.64,
                isLight: true
            )
        case .obsidianGold:
            return OpticalSpec(
                crown: Color(red: 0.992, green: 0.958, blue: 0.865),
                body: Color(red: 0.955, green: 0.850, blue: 0.610),
                deepEdge: Color(red: 0.745, green: 0.545, blue: 0.205),
                caustic: Color(red: 1.000, green: 0.975, blue: 0.905),
                rimLight: .white,
                castShadow: Color(red: 0.580, green: 0.410, blue: 0.110),
                foreground: Color(red: 0.235, green: 0.155, blue: 0.038),
                luster: 0.66,
                isLight: true
            )
        }
    }

    /// Appearance-aware icon `.backJade` stone spec. Keeps saturated jewel tones luminous in
    /// Obsidian Dark while preventing pale (`.muttonFatWhite`/`.celadonJade`) and deep
    /// (`.obsidianInk` / `.obsidianGold`) stones from glaring or disappearing into dark backgrounds.
    public func resolvedIconBackSpec(for colorScheme: ColorScheme) -> OpticalSpec {
        guard colorScheme == .dark else { return spec }
        switch self {
        case .muttonFatWhite:
            return OpticalSpec(
                crown: Color(red: 0.810, green: 0.880, blue: 0.852),
                body: Color(red: 0.625, green: 0.725, blue: 0.692),
                deepEdge: Color(red: 0.365, green: 0.480, blue: 0.448),
                caustic: Color(red: 0.890, green: 0.945, blue: 0.922),
                rimLight: Color(red: 0.955, green: 0.985, blue: 0.972),
                castShadow: Color(red: 0.015, green: 0.045, blue: 0.038),
                foreground: Color(red: 0.110, green: 0.180, blue: 0.165),
                luster: 0.56,
                isLight: true
            )
        case .celadonJade:
            return OpticalSpec(
                crown: Color(red: 0.340, green: 0.820, blue: 0.655),
                body: Color(red: 0.180, green: 0.665, blue: 0.505),
                deepEdge: Color(red: 0.095, green: 0.455, blue: 0.345),
                caustic: Color(red: 0.580, green: 0.955, blue: 0.815),
                rimLight: Color(red: 0.885, green: 0.995, blue: 0.955),
                castShadow: Color(red: 0.020, green: 0.100, blue: 0.075),
                foreground: .white,
                luster: 0.58,
                isLight: false
            )
        case .obsidianInk:
            return OpticalSpec(
                crown: Color(red: 0.320, green: 0.455, blue: 0.435),
                body: Color(red: 0.210, green: 0.320, blue: 0.308),
                deepEdge: Color(red: 0.460, green: 0.635, blue: 0.600),
                caustic: Color(red: 0.490, green: 0.695, blue: 0.640),
                rimLight: Color(red: 0.780, green: 0.900, blue: 0.865),
                castShadow: Color(red: 0.010, green: 0.028, blue: 0.025),
                foreground: Color(red: 0.918, green: 0.961, blue: 0.941),
                luster: 0.46,
                isLight: false
            )
        case .obsidianGold:
            return OpticalSpec(
                crown: Color(red: 0.965, green: 0.835, blue: 0.525),
                body: Color(red: 0.815, green: 0.635, blue: 0.285),
                deepEdge: Color(red: 0.515, green: 0.365, blue: 0.125),
                caustic: Color(red: 0.995, green: 0.915, blue: 0.685),
                rimLight: Color(red: 1.000, green: 0.965, blue: 0.855),
                castShadow: Color(red: 0.080, green: 0.055, blue: 0.015),
                foreground: Color(red: 0.165, green: 0.110, blue: 0.028),
                luster: 0.60,
                isLight: true
            )
        default:
            return spec
        }
    }

    /// Appearance-aware stone spec: preserves Song Celadon in `.light` and maps pale stones
    /// (`.muttonFatWhite` & `.celadonJade`) onto sculpted smoked obsidian / dark ice-jade in `.dark`.
    public func resolvedSpec(for colorScheme: ColorScheme) -> OpticalSpec {
        guard colorScheme == .dark else { return spec }
        switch self {
        case .muttonFatWhite:
            return OpticalSpec(
                crown: Color(red: 0.137, green: 0.224, blue: 0.200),
                body: Color(red: 0.094, green: 0.161, blue: 0.145),
                deepEdge: Color(red: 0.043, green: 0.082, blue: 0.075),
                caustic: Color(red: 0.204, green: 0.392, blue: 0.337),
                rimLight: Color(red: 0.560, green: 0.820, blue: 0.740),
                castShadow: Color(red: 0.015, green: 0.040, blue: 0.035),
                foreground: Color(red: 0.918, green: 0.961, blue: 0.941),
                luster: 0.34,
                isLight: false
            )
        case .celadonJade:
            return resolvedSoftSelectionSpec(for: .dark)
        default:
            return spec
        }
    }

    /// High-contrast destructive / error ink adapted for both Song Celadon Light and Obsidian Dark.
    public static func destructiveForeground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 1.000, green: 0.560, blue: 0.520)
            : JadeMaterial.cinnabarRed.spec.deepEdge
    }

    /// Appearance-aware soft selection spec: translucent dark luminous jade in `.dark` with >= 6.5:1 text contrast.
    public func resolvedSoftSelectionSpec(for colorScheme: ColorScheme) -> OpticalSpec {
        guard colorScheme == .dark else { return softSelectionSpec }
        switch self {
        case .imperialEmerald:
            return OpticalSpec(
                crown: Color(red: 0.125, green: 0.322, blue: 0.259),
                body: Color(red: 0.086, green: 0.239, blue: 0.192),
                deepEdge: Color(red: 0.047, green: 0.149, blue: 0.122),
                caustic: Color(red: 0.255, green: 0.640, blue: 0.505),
                rimLight: Color(red: 0.580, green: 0.920, blue: 0.800),
                castShadow: Color(red: 0.020, green: 0.090, blue: 0.070),
                foreground: Color(red: 0.720, green: 0.965, blue: 0.875),
                luster: 0.36,
                isLight: false
            )
        case .celadonJade:
            return OpticalSpec(
                crown: Color(red: 0.145, green: 0.345, blue: 0.310),
                body: Color(red: 0.102, green: 0.265, blue: 0.238),
                deepEdge: Color(red: 0.058, green: 0.175, blue: 0.155),
                caustic: Color(red: 0.360, green: 0.720, blue: 0.635),
                rimLight: Color(red: 0.685, green: 0.955, blue: 0.895),
                castShadow: Color(red: 0.028, green: 0.105, blue: 0.092),
                foreground: Color(red: 0.790, green: 0.980, blue: 0.935),
                luster: 0.38,
                isLight: false
            )
        case .muttonFatWhite:
            return OpticalSpec(
                crown: Color(red: 0.260, green: 0.285, blue: 0.272),
                body: Color(red: 0.195, green: 0.218, blue: 0.208),
                deepEdge: Color(red: 0.122, green: 0.140, blue: 0.132),
                caustic: Color(red: 0.520, green: 0.555, blue: 0.525),
                rimLight: Color(red: 0.865, green: 0.885, blue: 0.855),
                castShadow: Color(red: 0.055, green: 0.065, blue: 0.060),
                foreground: Color(red: 0.955, green: 0.950, blue: 0.925),
                luster: 0.38,
                isLight: false
            )
        case .obsidianInk:
            return OpticalSpec(
                crown: Color(red: 0.205, green: 0.255, blue: 0.252),
                body: Color(red: 0.148, green: 0.190, blue: 0.188),
                deepEdge: Color(red: 0.088, green: 0.118, blue: 0.118),
                caustic: Color(red: 0.420, green: 0.525, blue: 0.515),
                rimLight: Color(red: 0.745, green: 0.835, blue: 0.825),
                castShadow: Color(red: 0.030, green: 0.045, blue: 0.045),
                foreground: Color(red: 0.895, green: 0.950, blue: 0.940),
                luster: 0.34,
                isLight: false
            )
        case .blueWater:
            return OpticalSpec(
                crown: Color(red: 0.122, green: 0.255, blue: 0.388),
                body: Color(red: 0.086, green: 0.188, blue: 0.298),
                deepEdge: Color(red: 0.047, green: 0.114, blue: 0.192),
                caustic: Color(red: 0.320, green: 0.585, blue: 0.875),
                rimLight: Color(red: 0.650, green: 0.840, blue: 1.000),
                castShadow: Color(red: 0.024, green: 0.075, blue: 0.145),
                foreground: Color(red: 0.760, green: 0.905, blue: 1.000),
                luster: 0.36,
                isLight: false
            )
        case .amberHoney:
            return OpticalSpec(
                crown: Color(red: 0.355, green: 0.250, blue: 0.095),
                body: Color(red: 0.265, green: 0.185, blue: 0.068),
                deepEdge: Color(red: 0.165, green: 0.110, blue: 0.035),
                caustic: Color(red: 0.820, green: 0.580, blue: 0.190),
                rimLight: Color(red: 1.000, green: 0.860, blue: 0.540),
                castShadow: Color(red: 0.120, green: 0.075, blue: 0.020),
                foreground: Color(red: 1.000, green: 0.880, blue: 0.590),
                luster: 0.36,
                isLight: false
            )
        case .roseHibiscus:
            return OpticalSpec(
                crown: Color(red: 0.365, green: 0.155, blue: 0.235),
                body: Color(red: 0.275, green: 0.110, blue: 0.175),
                deepEdge: Color(red: 0.175, green: 0.065, blue: 0.110),
                caustic: Color(red: 0.845, green: 0.420, blue: 0.580),
                rimLight: Color(red: 1.000, green: 0.760, blue: 0.855),
                castShadow: Color(red: 0.140, green: 0.045, blue: 0.085),
                foreground: Color(red: 1.000, green: 0.815, blue: 0.890),
                luster: 0.36,
                isLight: false
            )
        case .lavenderViolet:
            return OpticalSpec(
                crown: Color(red: 0.235, green: 0.175, blue: 0.388),
                body: Color(red: 0.175, green: 0.125, blue: 0.298),
                deepEdge: Color(red: 0.110, green: 0.075, blue: 0.195),
                caustic: Color(red: 0.590, green: 0.460, blue: 0.900),
                rimLight: Color(red: 0.845, green: 0.775, blue: 1.000),
                castShadow: Color(red: 0.080, green: 0.050, blue: 0.150),
                foreground: Color(red: 0.875, green: 0.825, blue: 1.000),
                luster: 0.36,
                isLight: false
            )
        case .cinnabarRed:
            return OpticalSpec(
                crown: Color(red: 0.385, green: 0.145, blue: 0.130),
                body: Color(red: 0.285, green: 0.102, blue: 0.090),
                deepEdge: Color(red: 0.180, green: 0.060, blue: 0.055),
                caustic: Color(red: 0.875, green: 0.375, blue: 0.320),
                rimLight: Color(red: 1.000, green: 0.735, blue: 0.700),
                castShadow: Color(red: 0.145, green: 0.045, blue: 0.040),
                foreground: Color(red: 1.000, green: 0.790, blue: 0.760),
                luster: 0.36,
                isLight: false
            )
        case .obsidianGold:
            return OpticalSpec(
                crown: Color(red: 0.295, green: 0.232, blue: 0.125),
                body: Color(red: 0.205, green: 0.160, blue: 0.088),
                deepEdge: Color(red: 0.118, green: 0.092, blue: 0.050),
                caustic: Color(red: 0.865, green: 0.685, blue: 0.335),
                rimLight: Color(red: 0.985, green: 0.885, blue: 0.625),
                castShadow: Color(red: 0.085, green: 0.060, blue: 0.022),
                foreground: Color(red: 0.980, green: 0.905, blue: 0.705),
                luster: 0.42,
                isLight: false
            )
        }
    }
}

extension EnvironmentValues {
    /// Active primary jade material selected by the user (defaults to 帝王绿翡翠).
    @Entry public var jadeAccentMaterial: JadeMaterial = .imperialEmerald
}
