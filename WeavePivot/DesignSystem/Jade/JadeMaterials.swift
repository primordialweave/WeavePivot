import SwiftUI

/// Authentic jade stone varieties mapping real mineral colors, translucency,
/// and luster types (油脂光泽 waxy vs. 冰种玻璃光泽 vitreous) to UI semantic roles.
enum JadeMaterial: String, CaseIterable, Identifiable, Sendable {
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

    var id: String { rawValue }

    var displayName: String {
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
        }
    }

    /// Accent stone varieties selectable in Settings (`色彩风格`).
    static let accentChoices: [JadeMaterial] = [
        .imperialEmerald, .blueWater, .amberHoney, .roseHibiscus, .lavenderViolet
    ]

    struct OpticalSpec: Sendable {
        /// Sunlit upper dome color.
        let crown: Color
        /// Core translucent body color.
        let body: Color
        /// Deep rounded edge / bevel shadow color.
        let deepEdge: Color
        /// Warm lower subsurface transmitted caustic glow color.
        let caustic: Color
        /// Upper inner rim highlight color.
        let rimLight: Color
        /// Colored ambient drop shadow cast onto underlying surface.
        let castShadow: Color
        /// Contrasting foreground ink color on this stone.
        let foreground: Color
        /// Specular crown opacity (higher = glassy ice jade, softer = waxy mutton-fat jade).
        let luster: Double
        /// Whether this is a light/pale stone (uses darker ink & subtler inner depth).
        let isLight: Bool
    }

    var spec: OpticalSpec {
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
        }
    }

    /// Returns the soft pale companion tint (ice-jade selection tone) derived from this accent material.
    var softSelectionSpec: OpticalSpec {
        switch self {
        case .imperialEmerald, .celadonJade, .muttonFatWhite, .obsidianInk:
            return JadeMaterial.celadonJade.spec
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
        }
    }
}

extension EnvironmentValues {
    /// Active primary jade material selected by the user (defaults to 帝王绿翡翠).
    @Entry var jadeAccentMaterial: JadeMaterial = .imperialEmerald
}
