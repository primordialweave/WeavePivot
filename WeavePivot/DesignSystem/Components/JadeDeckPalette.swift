import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Unified dual-palette semantic token resolver for all 7 plugin Deck views (`ADR-030`, `ADR-039`).
///
/// - Under `.obsidianGold` (Weave Island & Golden Weft): returns the exact `JadeObsidianPalette` tokens
///   so Weave Island preserves 100% pixel-identical Obsidian Gold optics.
/// - Under `.celadon` (Menu Bar Control Center, pinned plugin popovers, main window Hub pages): resolves
///   true Liquid Celadon Jade Light (`青玉·浅色`) and Dark (`玄墨·深色`) semantic surfaces and inks
///   automatically following `colorScheme`, `jadeAccentMaterial`, and `accessibilityReduceTransparency`.
public struct JadeDeckPalette: Sendable {
    public let isObsidianGold: Bool
    public let isDark: Bool

    /// Primary decorative/interactive accent (champagne gold on Island; active jade crown in Celadon).
    public let accent: Color
    /// Brighter highlight accent for selected labels, active meters, and glowing edges.
    public let accentBright: Color
    /// Secondary warm metallic/emerald accent.
    public let burnishedAccent: Color

    /// Primary, secondary, and tertiary text inks.
    public let primaryInk: Color
    public let secondaryInk: Color
    public let tertiaryInk: Color

    /// High-contrast glyph color placed on top of a filled accent button/orb.
    public let onAccentGlyph: Color

    /// Semantic status tones.
    public let emeraldGlow: Color
    public let amberGlow: Color
    public let cinnabar: Color
    public let blueWater: Color
    public let lavenderGlow: Color

    /// Surface fills & subtle cell chrome.
    public let tileFill: Color
    public let wellTop: Color
    public let wellBottom: Color
    public let subtleCellFill: Color
    public let subtleCellStroke: Color
    public let hoverCellFill: Color
    public let hoverCellStroke: Color
    public let hairline: Color
    public let glassOverlayFill: Color

    /// Material passed to `JadeIcon` when tinting decorative/active glyphs.
    public let iconAccentMaterial: JadeMaterial
    public let iconNeutralMaterial: JadeMaterial
    /// Multiplier for decorative ambient color washes (1.0 on Glass/Lustre, 0.45 on Pure Obsidian, 0.0 when Reduce Transparency is on).
    public let ambientWashMultiplier: Double

    public static func resolve(
        surfacePalette: JadeSurfacePalette,
        colorScheme: ColorScheme,
        accentMaterial: JadeMaterial,
        reduceTransparency: Bool = false,
        islandSurfaceStyle: IslandSurfaceStyle = .obsidianGlass
    ) -> JadeDeckPalette {
        if surfacePalette == .obsidianGold {
            let followsCustomAccent = accentMaterial != .obsidianGold
                && accentMaterial != .muttonFatWhite
                && accentMaterial != .obsidianInk
            let customSpec = followsCustomAccent ? accentMaterial.resolvedSpec(for: .dark) : nil
            let resolvedAccent = followsCustomAccent
                ? JadeObsidianPalette.accentColor(for: accentMaterial)
                : JadeObsidianPalette.champagne
            let resolvedAccentBright = customSpec?.rimLight ?? JadeObsidianPalette.champagneBright
            let resolvedBurnished = customSpec?.body ?? JadeObsidianPalette.burnishedGold
            let resolvedOnAccent = customSpec?.foreground ?? JadeObsidianPalette.obsidianGlyph
            let resolvedIconAccent: JadeMaterial = followsCustomAccent ? accentMaterial : .obsidianGold
            let celadonSubtleAccent = accentMaterial == .obsidianGold
                ? Color(red: 108.0 / 255.0, green: 214.0 / 255.0, blue: 178.0 / 255.0)
                : resolvedAccent
            let subtleStroke: Color = switch islandSurfaceStyle {
            case .celadonLustre: celadonSubtleAccent.opacity(0.24)
            case .pureObsidian: Color.white.opacity(0.08)
            case .obsidianGlass: Color(red: 0.82, green: 0.90, blue: 1.0).opacity(0.15)
            }
            let subtleFill: Color = switch islandSurfaceStyle {
            case .celadonLustre: celadonSubtleAccent.opacity(0.075)
            case .pureObsidian: Color.white.opacity(0.030)
            case .obsidianGlass: Color(red: 0.88, green: 0.94, blue: 1.0).opacity(0.055)
            }
            let ambientMultiplier: Double = if reduceTransparency {
                0.0
            } else if islandSurfaceStyle == .pureObsidian {
                0.40
            } else {
                1.0
            }

            return JadeDeckPalette(
                isObsidianGold: true,
                isDark: true,
                accent: resolvedAccent,
                accentBright: resolvedAccentBright,
                burnishedAccent: resolvedBurnished,
                primaryInk: JadeObsidianPalette.primaryInk,
                secondaryInk: JadeObsidianPalette.secondaryInk,
                tertiaryInk: JadeObsidianPalette.tertiaryInk,
                onAccentGlyph: resolvedOnAccent,
                emeraldGlow: JadeObsidianPalette.emeraldGlow,
                amberGlow: JadeObsidianPalette.amberGlow,
                cinnabar: JadeObsidianPalette.cinnabar,
                blueWater: JadeObsidianPalette.blueWater,
                lavenderGlow: JadeObsidianPalette.lavenderGlow,
                tileFill: JadeObsidianPalette.tile,
                wellTop: JadeObsidianPalette.wellTop,
                wellBottom: JadeObsidianPalette.wellBottom,
                subtleCellFill: subtleFill,
                subtleCellStroke: subtleStroke,
                hoverCellFill: resolvedAccent.opacity(0.11),
                hoverCellStroke: resolvedAccent.opacity(0.30),
                hairline: islandSurfaceStyle == .celadonLustre
                    ? celadonSubtleAccent.opacity(0.22)
                    : Color(red: 0.925, green: 0.961, blue: 0.945).opacity(0.11),
                glassOverlayFill: reduceTransparency ? JadeObsidianPalette.tile.opacity(0.96) : Color.black.opacity(0.30),
                iconAccentMaterial: resolvedIconAccent,
                iconNeutralMaterial: .muttonFatWhite,
                ambientWashMultiplier: ambientMultiplier
            )
        }

        let isDark = colorScheme == .dark
        let effectiveAccent: JadeMaterial = accentMaterial == .obsidianGold ? .imperialEmerald : accentMaterial
        let accentSpec = effectiveAccent.resolvedSpec(for: colorScheme)
        let emeraldSpec = JadeMaterial.imperialEmerald.resolvedSpec(for: colorScheme)
        let amberSpec = JadeMaterial.amberHoney.resolvedSpec(for: colorScheme)
        let cinnabarSpec = JadeMaterial.cinnabarRed.resolvedSpec(for: colorScheme)
        let blueSpec = JadeMaterial.blueWater.resolvedSpec(for: colorScheme)
        let lavenderSpec = JadeMaterial.lavenderViolet.resolvedSpec(for: colorScheme)

        let primaryAccent = isDark ? accentSpec.crown : accentSpec.body
        let brightAccent = isDark ? accentSpec.rimLight : accentSpec.deepEdge

        return JadeDeckPalette(
            isObsidianGold: false,
            isDark: isDark,
            accent: primaryAccent,
            accentBright: brightAccent,
            burnishedAccent: accentSpec.deepEdge,
            primaryInk: JadePalette.ink(for: .celadon),
            secondaryInk: JadePalette.secondaryInk(for: .celadon),
            tertiaryInk: JadePalette.muted(for: .celadon),
            onAccentGlyph: accentSpec.foreground,
            emeraldGlow: isDark ? emeraldSpec.crown : emeraldSpec.body,
            amberGlow: isDark ? amberSpec.crown : amberSpec.body,
            cinnabar: isDark ? cinnabarSpec.crown : cinnabarSpec.body,
            blueWater: isDark ? blueSpec.crown : blueSpec.body,
            lavenderGlow: isDark ? lavenderSpec.crown : lavenderSpec.body,
            tileFill: isDark
                ? (reduceTransparency ? JadePalette.milky : JadePalette.pearl.opacity(0.88))
                : (reduceTransparency ? JadePalette.milky : JadePalette.milky.opacity(0.92)),
            wellTop: isDark ? JadePalette.recessedWell : JadePalette.celadonMist.opacity(0.55),
            wellBottom: isDark ? JadePalette.pearl : JadePalette.recessedWell,
            subtleCellFill: isDark
                ? JadePalette.deep.opacity(0.09)
                : JadePalette.deep.opacity(0.048),
            subtleCellStroke: isDark
                ? JadePalette.deep.opacity(0.22)
                : JadePalette.deep.opacity(0.14),
            hoverCellFill: isDark
                ? primaryAccent.opacity(0.18)
                : primaryAccent.opacity(0.11),
            hoverCellStroke: isDark
                ? primaryAccent.opacity(0.42)
                : primaryAccent.opacity(0.32),
            hairline: JadePalette.deep.opacity(isDark ? 0.22 : 0.14),
            glassOverlayFill: isDark
                ? JadePalette.milky.opacity(reduceTransparency ? 0.94 : 0.72)
                : JadePalette.milky.opacity(reduceTransparency ? 0.95 : 0.78),
            iconAccentMaterial: effectiveAccent,
            iconNeutralMaterial: isDark ? .celadonJade : .imperialEmerald,
            ambientWashMultiplier: reduceTransparency ? 0.0 : 1.0
        )
    }
}

/// Maps `JadeDeclarativeTone` into a semantic `JadeMaterial` for Control Center tiles and Deck accents.
public extension JadeDeclarativeTone {
    func resolvedJadeMaterial(fallbackAccent: JadeMaterial) -> JadeMaterial {
        switch self {
        case .jade: .celadonJade
        case .emerald: fallbackAccent == .obsidianGold ? .imperialEmerald : fallbackAccent
        case .amber: .amberHoney
        case .blue: .blueWater
        case .muted: .muttonFatWhite
        case .destructive: .cinnabarRed
        }
    }
}
