import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Unified Horological & Song Celadon Craft Palette (`HOROLOGY_INSTRUMENT_STANDARD` SSOT)

/// Canonical surface mode for all WeavePivot tactile instruments ("Object is Control, Deformation is State").
public enum JadeInstrumentSurfaceMode: Equatable, Sendable {
    /// Weave Island Bento (`1×1 · 2×1 · 1×2 · 2×2`) & Notch-Fused Independent Compartments (`鎏金玄曜`).
    case obsidianGold
    /// Menu Bar Control Center & Standalone Menu-Bar Dropdowns in Light Mode (`宋瓷青玉 · 龙泉冰青`).
    case celadonLight
    /// Menu Bar Control Center & Standalone Menu-Bar Dropdowns in Dark Mode (`宋瓷青玉 · 玄墨青玉`).
    case celadonDark
}

/// Three canonical horological gemstone bearing tones across all instruments.
public enum JadeInstrumentJewelTone: Equatable, Sendable {
    case emerald
    case amber
    case cinnabar
}

/// **Single Source of Truth (SSOT)** material & optical token palette for every WeavePivot horological instrument
/// (Qingyin, Yujian, Yueling, Zhiwei, Lianxing, Control Center System Tiles, In-Place Dropdowns, Pinned Popovers,
/// and all future built-in or external `.weaveplugin` decks).
///
/// Optical Invariant (`HOROLOGY-01`): Bright/colored radial optical glows MUST always terminate at same-hue
/// `.opacity(0.0)` — never `Color.clear` (`rgba(0,0,0,0)`), preventing grey banding on Song Celadon porcelain.
public struct JadeInstrumentPalette: Equatable, Sendable {
    public let mode: JadeInstrumentSurfaceMode
    public let reduceTransparency: Bool

    // Chassis / Porcelain Shell
    public let shellTop: Color
    public let shellMid: Color
    public let shellBottom: Color
    public let bezelOuter: Color
    public let bezelInner: Color
    public let wellTop: Color
    public let wellBottom: Color
    public let raisedCardTop: Color
    public let raisedCardBottom: Color

    // Canonical 5-Stop Lathe-Turned Champagne Gold (`#E2C17A` family)
    public let goldCream: Color
    public let goldLight: Color
    public let goldMid: Color
    public let goldDeep: Color
    public let goldBronzeShadow: Color

    // Canonical 3-Tone Cabochon Gemstones
    public let emeraldHighlight: Color
    public let emeraldMid: Color
    public let emeraldDeep: Color
    public let amberHighlight: Color
    public let amberMid: Color
    public let amberDeep: Color
    public let cinnabarHighlight: Color
    public let cinnabarMid: Color
    public let cinnabarDeep: Color

    // Typography, Filigree Silk Rules & Grounded Contact Shadows
    public let primaryInk: Color
    public let secondaryInk: Color
    public let tertiaryInk: Color
    public let warmGoldInk: Color
    public let silkRule: Color
    public let dropShadow: Color

    public var isObsidianGold: Bool { mode == .obsidianGold }
    public var isCeladon: Bool { mode != .obsidianGold }
    public var isDark: Bool { mode != .celadonLight }

    /// Standard 18K brushed champagne-gold angular sweep for bezels, collets, and active focus rims.
    public var conicGoldGradient: AngularGradient {
        AngularGradient(
            stops: [
                .init(color: goldCream, location: 0.00),
                .init(color: goldLight, location: 0.14),
                .init(color: goldDeep, location: 0.30),
                .init(color: goldCream, location: 0.48),
                .init(color: goldMid, location: 0.66),
                .init(color: goldBronzeShadow, location: 0.80),
                .init(color: goldCream, location: 0.92),
                .init(color: goldCream, location: 1.00)
            ],
            center: .center,
            angle: .degrees(-42)
        )
    }

    /// Standard vertical brushed champagne-gold gradient for bars, rails, and mechanical clasps.
    public var brushedGoldVertical: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: goldCream, location: 0.00),
                .init(color: goldLight, location: 0.26),
                .init(color: goldMid, location: 0.66),
                .init(color: goldDeep, location: 0.92),
                .init(color: goldBronzeShadow, location: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Resolves gemstone (highlight, mid, deep) triplet for a given semantic bearing tone.
    public func jewelColors(for tone: JadeInstrumentJewelTone) -> (highlight: Color, mid: Color, deep: Color) {
        switch tone {
        case .emerald: (emeraldHighlight, emeraldMid, emeraldDeep)
        case .amber: (amberHighlight, amberMid, amberDeep)
        case .cinnabar: (cinnabarHighlight, cinnabarMid, cinnabarDeep)
        }
    }

    // MARK: - Canonical Factories

    public static func obsidianGold(
        islandSurfaceStyle: IslandSurfaceStyle = .obsidianGlass,
        reduceTransparency: Bool = false
    ) -> JadeInstrumentPalette {
        let shellTop: Color = switch islandSurfaceStyle {
        case .pureObsidian: Color(red: 0.142, green: 0.148, blue: 0.162)
        case .celadonLustre: Color(red: 0.088, green: 0.132, blue: 0.120)
        case .obsidianGlass: Color(red: 0.126, green: 0.132, blue: 0.146)
        }
        let shellMid: Color = switch islandSurfaceStyle {
        case .pureObsidian: Color(red: 0.096, green: 0.102, blue: 0.114)
        case .celadonLustre: Color(red: 0.060, green: 0.096, blue: 0.086)
        case .obsidianGlass: Color(red: 0.084, green: 0.090, blue: 0.102)
        }
        let shellBottom: Color = switch islandSurfaceStyle {
        case .pureObsidian: Color(red: 0.056, green: 0.060, blue: 0.070)
        case .celadonLustre: Color(red: 0.038, green: 0.066, blue: 0.060)
        case .obsidianGlass: Color(red: 0.050, green: 0.055, blue: 0.064)
        }

        return JadeInstrumentPalette(
            mode: .obsidianGold,
            reduceTransparency: reduceTransparency,
            shellTop: shellTop,
            shellMid: shellMid,
            shellBottom: shellBottom,
            bezelOuter: Color(red: 0.925, green: 0.822, blue: 0.585),
            bezelInner: Color(red: 0.545, green: 0.435, blue: 0.232),
            wellTop: Color(red: 0.024, green: 0.027, blue: 0.034),
            wellBottom: Color(red: 0.058, green: 0.062, blue: 0.072),
            raisedCardTop: Color(red: 0.155, green: 0.160, blue: 0.176),
            raisedCardBottom: Color(red: 0.084, green: 0.088, blue: 0.100),
            goldCream: Color(red: 0.992, green: 0.946, blue: 0.816),
            goldLight: Color(red: 0.925, green: 0.818, blue: 0.578),
            goldMid: Color(red: 0.782, green: 0.646, blue: 0.390),
            goldDeep: Color(red: 0.468, green: 0.362, blue: 0.186),
            goldBronzeShadow: Color(red: 0.232, green: 0.172, blue: 0.082),
            emeraldHighlight: Color(red: 0.740, green: 0.985, blue: 0.848),
            emeraldMid: Color(red: 0.205, green: 0.775, blue: 0.478),
            emeraldDeep: Color(red: 0.072, green: 0.368, blue: 0.212),
            amberHighlight: Color(red: 1.000, green: 0.922, blue: 0.668),
            amberMid: Color(red: 0.955, green: 0.665, blue: 0.235),
            amberDeep: Color(red: 0.580, green: 0.312, blue: 0.065),
            cinnabarHighlight: Color(red: 1.000, green: 0.745, blue: 0.690),
            cinnabarMid: Color(red: 0.825, green: 0.235, blue: 0.188),
            cinnabarDeep: Color(red: 0.430, green: 0.080, blue: 0.068),
            primaryInk: Color(red: 0.935, green: 0.928, blue: 0.902),
            secondaryInk: Color(red: 0.695, green: 0.680, blue: 0.635),
            tertiaryInk: Color(red: 0.495, green: 0.482, blue: 0.452),
            warmGoldInk: Color(red: 0.920, green: 0.828, blue: 0.618),
            silkRule: Color(red: 0.845, green: 0.720, blue: 0.465).opacity(0.25),
            dropShadow: Color.black.opacity(0.86)
        )
    }

    public static func celadon(
        colorScheme: ColorScheme,
        reduceTransparency: Bool = false
    ) -> JadeInstrumentPalette {
        if colorScheme == .dark {
            return JadeInstrumentPalette(
                mode: .celadonDark,
                reduceTransparency: reduceTransparency,
                shellTop: Color(red: 0.154, green: 0.226, blue: 0.214),
                shellMid: Color(red: 0.114, green: 0.175, blue: 0.165),
                shellBottom: Color(red: 0.082, green: 0.132, blue: 0.124),
                bezelOuter: Color(red: 0.680, green: 0.875, blue: 0.828).opacity(0.38),
                bezelInner: Color(red: 0.048, green: 0.088, blue: 0.082).opacity(0.72),
                wellTop: Color(red: 0.056, green: 0.098, blue: 0.092),
                wellBottom: Color(red: 0.115, green: 0.178, blue: 0.168),
                raisedCardTop: Color(red: 0.175, green: 0.252, blue: 0.238),
                raisedCardBottom: Color(red: 0.126, green: 0.192, blue: 0.182),
                goldCream: Color(red: 0.990, green: 0.942, blue: 0.805),
                goldLight: Color(red: 0.922, green: 0.816, blue: 0.580),
                goldMid: Color(red: 0.780, green: 0.646, blue: 0.394),
                goldDeep: Color(red: 0.472, green: 0.366, blue: 0.192),
                goldBronzeShadow: Color(red: 0.248, green: 0.186, blue: 0.090),
                emeraldHighlight: Color(red: 0.760, green: 0.985, blue: 0.865),
                emeraldMid: Color(red: 0.248, green: 0.788, blue: 0.525),
                emeraldDeep: Color(red: 0.088, green: 0.402, blue: 0.250),
                amberHighlight: Color(red: 1.000, green: 0.928, blue: 0.700),
                amberMid: Color(red: 0.945, green: 0.685, blue: 0.290),
                amberDeep: Color(red: 0.560, green: 0.335, blue: 0.090),
                cinnabarHighlight: Color(red: 1.000, green: 0.758, blue: 0.710),
                cinnabarMid: Color(red: 0.835, green: 0.272, blue: 0.218),
                cinnabarDeep: Color(red: 0.445, green: 0.095, blue: 0.080),
                primaryInk: Color(red: 0.925, green: 0.960, blue: 0.946),
                secondaryInk: Color(red: 0.675, green: 0.778, blue: 0.745),
                tertiaryInk: Color(red: 0.490, green: 0.602, blue: 0.572),
                warmGoldInk: Color(red: 0.925, green: 0.832, blue: 0.618),
                silkRule: Color(red: 0.680, green: 0.835, blue: 0.790).opacity(0.22),
                dropShadow: Color.black.opacity(0.58)
            )
        }

        // Song Dynasty Longquan Celadon Liquid Glass (`宋瓷青玉 · 龙泉冰青`)
        return JadeInstrumentPalette(
            mode: .celadonLight,
            reduceTransparency: reduceTransparency,
            shellTop: Color(red: 0.936, green: 0.970, blue: 0.960),
            shellMid: Color(red: 0.885, green: 0.936, blue: 0.922),
            shellBottom: Color(red: 0.826, green: 0.900, blue: 0.880),
            bezelOuter: Color.white.opacity(0.95),
            bezelInner: Color(red: 0.550, green: 0.722, blue: 0.672).opacity(0.54),
            wellTop: Color(red: 0.720, green: 0.822, blue: 0.794),
            wellBottom: Color(red: 0.858, green: 0.918, blue: 0.902),
            raisedCardTop: Color(red: 0.972, green: 0.990, blue: 0.985),
            raisedCardBottom: Color(red: 0.908, green: 0.950, blue: 0.938),
            goldCream: Color(red: 0.994, green: 0.958, blue: 0.848),
            goldLight: Color(red: 0.928, green: 0.832, blue: 0.618),
            goldMid: Color(red: 0.780, green: 0.652, blue: 0.408),
            goldDeep: Color(red: 0.522, green: 0.408, blue: 0.215),
            goldBronzeShadow: Color(red: 0.338, green: 0.256, blue: 0.125),
            emeraldHighlight: Color(red: 0.780, green: 0.985, blue: 0.880),
            emeraldMid: Color(red: 0.245, green: 0.768, blue: 0.515),
            emeraldDeep: Color(red: 0.098, green: 0.435, blue: 0.275),
            amberHighlight: Color(red: 1.000, green: 0.932, blue: 0.710),
            amberMid: Color(red: 0.915, green: 0.672, blue: 0.285),
            amberDeep: Color(red: 0.572, green: 0.358, blue: 0.100),
            cinnabarHighlight: Color(red: 1.000, green: 0.758, blue: 0.710),
            cinnabarMid: Color(red: 0.825, green: 0.270, blue: 0.210),
            cinnabarDeep: Color(red: 0.455, green: 0.102, blue: 0.085),
            primaryInk: Color(red: 0.112, green: 0.172, blue: 0.180),
            secondaryInk: Color(red: 0.278, green: 0.382, blue: 0.370),
            tertiaryInk: Color(red: 0.432, green: 0.530, blue: 0.510),
            warmGoldInk: Color(red: 0.552, green: 0.436, blue: 0.230),
            silkRule: Color(red: 0.420, green: 0.565, blue: 0.525).opacity(0.24),
            dropShadow: Color(red: 0.160, green: 0.275, blue: 0.255).opacity(0.24)
        )
    }

    public static func resolve(
        surfacePalette: JadeSurfacePalette,
        colorScheme: ColorScheme,
        islandSurfaceStyle: IslandSurfaceStyle = .obsidianGlass,
        reduceTransparency: Bool = false
    ) -> JadeInstrumentPalette {
        switch surfacePalette {
        case .obsidianGold:
            obsidianGold(islandSurfaceStyle: islandSurfaceStyle, reduceTransparency: reduceTransparency)
        case .celadon:
            celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        }
    }
}
