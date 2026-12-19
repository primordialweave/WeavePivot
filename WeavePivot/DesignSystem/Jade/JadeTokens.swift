import AppKit
import os
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Core design tokens for the Liquid Celadon Glass (`青玉`) & Obsidian Jade (`玄墨`) component system.
/// Dynamically resolves Light (`青玉`), Dark (`玄墨`), and macOS Increase Contrast appearances via native `NSColor` providers.
public enum JadePalette {
    /// Pure sRGB color components with WCAG 2.1 relative luminance and contrast ratio calculation.
    public struct SRGB: Sendable, Equatable {
        public let red: CGFloat
        public let green: CGFloat
        public let blue: CGFloat

        public init(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        private static func linearize(_ channel: CGFloat) -> Double {
            let c = Double(min(max(channel, 0), 1))
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }

        public var relativeLuminance: Double {
            0.2126 * Self.linearize(red) + 0.7152 * Self.linearize(green) + 0.0722 * Self.linearize(blue)
        }

        public func contrastRatio(with other: SRGB) -> Double {
            let l1 = max(relativeLuminance, other.relativeLuminance)
            let l2 = min(relativeLuminance, other.relativeLuminance)
            return (l1 + 0.05) / (l2 + 0.05)
        }

        public var nsColor: NSColor {
            NSColor(srgbRed: red, green: green, blue: blue, alpha: 1.0)
        }

        public var color: Color {
            Color(red: Double(red), green: Double(green), blue: Double(blue))
        }
    }

    /// Adaptive semantic token identifiers supporting deterministic Light / Dark / Increase-Contrast resolution.
    public enum AdaptiveToken: String, CaseIterable, Sendable {
        case ink
        case secondaryInk
        case muted
        case deep
        case highlight
        case selectionTop
        case selectionBottom
        case selectionStroke
        case selectedCardTop
        case selectedCardBottom
        case milky
        case pearl
        case celadonMist
        case recessedWell
        case divider
        case linkBlue
        case error
    }

    /// Deterministically resolves the exact sRGB tuple for a semantic `JadePalette` token across
    /// Light (`青玉`), Dark (`玄墨`), and Increase Contrast (`增强对比度`) modes.
    public static func resolvedSRGB(
        for token: AdaptiveToken,
        isDark: Bool,
        highContrast: Bool
    ) -> SRGB {
        switch (token, isDark, highContrast) {
        // Warm Ink & Text Hierarchy (WCAG AA+ standard; WCAG AAA 8.3:1–18.4:1 under Increase Contrast)
        case (.ink, false, false): SRGB(0.110, 0.180, 0.165)
        case (.ink, false, true): SRGB(0.039, 0.086, 0.075)
        case (.ink, true, false): SRGB(0.918, 0.961, 0.941)
        case (.ink, true, true): SRGB(0.973, 0.996, 0.988)

        case (.secondaryInk, false, false): SRGB(0.228, 0.329, 0.310)
        case (.secondaryInk, false, true): SRGB(0.102, 0.196, 0.176)
        case (.secondaryInk, true, false): SRGB(0.659, 0.776, 0.737)
        case (.secondaryInk, true, true): SRGB(0.824, 0.918, 0.886)

        case (.muted, false, false): SRGB(0.333, 0.439, 0.420)
        case (.muted, false, true): SRGB(0.180, 0.294, 0.271)
        case (.muted, true, false): SRGB(0.510, 0.643, 0.600)
        case (.muted, true, true): SRGB(0.686, 0.816, 0.776)

        // Selected & Accent Jade Ink
        case (.deep, false, false): SRGB(0.090, 0.416, 0.310)
        case (.deep, false, true): SRGB(0.035, 0.310, 0.220)
        case (.deep, true, false): SRGB(0.447, 0.890, 0.753)
        case (.deep, true, true): SRGB(0.565, 0.957, 0.835)

        case (.highlight, false, false): SRGB(0.640, 0.945, 0.785)
        case (.highlight, false, true): SRGB(0.490, 0.880, 0.690)
        case (.highlight, true, false): SRGB(0.357, 0.847, 0.686)
        case (.highlight, true, true): SRGB(0.520, 0.940, 0.790)

        // Soft Celadon Selection & Aura
        case (.selectionTop, false, false): SRGB(0.855, 0.985, 0.915)
        case (.selectionTop, false, true): SRGB(0.790, 0.955, 0.875)
        case (.selectionTop, true, false): SRGB(0.110, 0.278, 0.227)
        case (.selectionTop, true, true): SRGB(0.145, 0.345, 0.282)

        case (.selectionBottom, false, false): SRGB(0.595, 0.895, 0.745)
        case (.selectionBottom, false, true): SRGB(0.510, 0.845, 0.680)
        case (.selectionBottom, true, false): SRGB(0.075, 0.204, 0.169)
        case (.selectionBottom, true, true): SRGB(0.098, 0.267, 0.220)

        case (.selectionStroke, false, false): SRGB(0.200, 0.710, 0.480)
        case (.selectionStroke, false, true): SRGB(0.055, 0.455, 0.298)
        case (.selectionStroke, true, false): SRGB(0.320, 0.790, 0.620)
        case (.selectionStroke, true, true): SRGB(0.480, 0.920, 0.765)

        case (.selectedCardTop, false, false): SRGB(0.925, 0.992, 0.958)
        case (.selectedCardTop, false, true): SRGB(0.875, 0.975, 0.925)
        case (.selectedCardTop, true, false): SRGB(0.098, 0.224, 0.188)
        case (.selectedCardTop, true, true): SRGB(0.129, 0.290, 0.243)

        case (.selectedCardBottom, false, false): SRGB(0.855, 0.968, 0.912)
        case (.selectedCardBottom, false, true): SRGB(0.795, 0.940, 0.870)
        case (.selectedCardBottom, true, false): SRGB(0.071, 0.169, 0.141)
        case (.selectedCardBottom, true, true): SRGB(0.098, 0.231, 0.192)

        // Warm Porcelain-Jade (Light) & Smoked Obsidian-Jade (Dark) Surfaces
        case (.milky, false, false): SRGB(0.975, 0.998, 0.988)
        case (.milky, false, true): SRGB(1.000, 1.000, 1.000)
        case (.milky, true, false): SRGB(0.082, 0.149, 0.133)
        case (.milky, true, true): SRGB(0.047, 0.090, 0.082)

        case (.pearl, false, false): SRGB(0.915, 0.975, 0.952)
        case (.pearl, false, true): SRGB(0.955, 0.985, 0.972)
        case (.pearl, true, false): SRGB(0.063, 0.118, 0.106)
        case (.pearl, true, true): SRGB(0.031, 0.063, 0.055)

        case (.celadonMist, false, false): SRGB(0.865, 0.952, 0.918)
        case (.celadonMist, false, true): SRGB(0.915, 0.965, 0.945)
        case (.celadonMist, true, false): SRGB(0.043, 0.086, 0.078)
        case (.celadonMist, true, true): SRGB(0.016, 0.039, 0.035)

        case (.recessedWell, false, false): SRGB(0.840, 0.935, 0.898)
        case (.recessedWell, false, true): SRGB(0.885, 0.945, 0.920)
        case (.recessedWell, true, false): SRGB(0.031, 0.063, 0.055)
        case (.recessedWell, true, true): SRGB(0.008, 0.020, 0.018)

        case (.divider, false, false): SRGB(0.110, 0.460, 0.340)
        case (.divider, false, true): SRGB(0.055, 0.355, 0.255)
        case (.divider, true, false): SRGB(0.369, 0.788, 0.655)
        case (.divider, true, true): SRGB(0.510, 0.894, 0.769)

        case (.linkBlue, false, false): SRGB(0.085, 0.510, 0.925)
        case (.linkBlue, false, true): SRGB(0.000, 0.345, 0.725)
        case (.linkBlue, true, false): SRGB(0.435, 0.729, 1.000)
        case (.linkBlue, true, true): SRGB(0.580, 0.824, 1.000)

        case (.error, false, false): SRGB(0.796, 0.212, 0.165)
        case (.error, false, true): SRGB(0.620, 0.098, 0.067)
        case (.error, true, false): SRGB(0.957, 0.420, 0.376)
        case (.error, true, true): SRGB(1.000, 0.565, 0.525)
        }
    }

    /// Resolves an explicit pure-SwiftUI sRGB `Color` directly from `(isDark, highContrast)` without
    /// routing through an AppKit dynamic `NSColor(name: nil)` provider (so `@Environment(\.colorScheme)`
    /// flips remain 100% accurate even before `NSApp?.appearance` / `NSWindow.appearance` settles).
    public static func resolvedColor(
        _ token: AdaptiveToken,
        isDark: Bool,
        highContrast: Bool = false
    ) -> Color {
        resolvedSRGB(for: token, isDark: isDark, highContrast: highContrast).color
    }

    private static func adaptive(_ token: AdaptiveToken) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [
                .accessibilityHighContrastDarkAqua,
                .accessibilityHighContrastAqua,
                .darkAqua,
                .aqua,
            ])
            let isDark = (match == .darkAqua || match == .accessibilityHighContrastDarkAqua)
            let isAppearanceHC = (match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua)
            let highContrast = isAppearanceHC || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            return resolvedSRGB(for: token, isDark: isDark, highContrast: highContrast).nsColor
        })
    }

    // MARK: - Warm Ink & Text Hierarchy (WCAG AA+ on Both 青玉 Light & 玄墨 Dark, AAA under Increase Contrast)
    /// Primary headings & key content — Light `#1C2E2A` (~13.5:1), Dark `#EAF5F0` (~13.8:1).
    public static let ink = adaptive(.ink)
    /// Form labels, body copy & subtle controls — Light `#3A544F` (~7.8:1), Dark `#A8C6BC` (~7.6:1).
    public static let secondaryInk = adaptive(.secondaryInk)
    /// Subtitles, metadata, timestamps & counts — Light `#55706B` (~5.1:1), Dark `#82A499` (~5.3:1).
    public static let muted = adaptive(.muted)

    // MARK: - Luminous Cabochon Jade Gem (3D Prominent Controls)
    public static let gemTop = Color(red: 0.205, green: 0.775, blue: 0.505)
    public static let gemMid = Color(red: 0.090, green: 0.615, blue: 0.388)
    public static let gemBottom = Color(red: 0.048, green: 0.470, blue: 0.295)
    public static let gemInnerGlow = Color(red: 0.520, green: 0.940, blue: 0.720)
    public static let gemShadow = Color(red: 0.055, green: 0.440, blue: 0.275)

    // MARK: - Selected & Accent Jade Ink
    public static let jade = gemMid
    /// Refined celadon ink — Light `#176A4F` (~6.2:1), Dark `#72E3C0` (~9.5:1).
    public static let deep = adaptive(.deep)
    public static let highlight = adaptive(.highlight)

    // MARK: - Soft Celadon Selection & Aura
    public static let selectionTop = adaptive(.selectionTop)
    public static let selectionBottom = adaptive(.selectionBottom)
    public static let selectionStroke = adaptive(.selectionStroke)
    public static let selectedCardTop = adaptive(.selectedCardTop)
    public static let selectedCardBottom = adaptive(.selectedCardBottom)

    // MARK: - Warm Porcelain-Jade (Light) & Smoked Obsidian-Jade (Dark) Surfaces
    public static let milky = adaptive(.milky)
    public static let pearl = adaptive(.pearl)
    public static let celadonMist = adaptive(.celadonMist)
    public static let recessedWell = adaptive(.recessedWell)
    public static let divider = adaptive(.divider)

    // MARK: - Semantic Accents
    public static let starGold = Color(red: 0.965, green: 0.705, blue: 0.070)
    public static let linkBlue = adaptive(.linkBlue)
    public static let error = adaptive(.error)
    public static let zipTop = Color(red: 0.995, green: 0.835, blue: 0.365)
    public static let zipBottom = Color(red: 0.865, green: 0.495, blue: 0.055)
    public static let pdfRed = Color(red: 0.925, green: 0.255, blue: 0.175)

    // MARK: - Palette-Aware Semantic Resolvers (`.celadon` Workbench <-> `.obsidianGold` Island)
    public static func ink(for palette: JadeSurfacePalette) -> Color {
        palette == .obsidianGold ? JadeObsidianPalette.primaryInk : ink
    }

    public static func secondaryInk(for palette: JadeSurfacePalette) -> Color {
        palette == .obsidianGold ? JadeObsidianPalette.secondaryInk : secondaryInk
    }

    public static func muted(for palette: JadeSurfacePalette) -> Color {
        palette == .obsidianGold ? JadeObsidianPalette.tertiaryInk : muted
    }

    public static func hairline(for palette: JadeSurfacePalette) -> Color {
        palette == .obsidianGold ? JadeObsidianPalette.champagne.opacity(0.24) : divider.opacity(0.24)
    }

    public static func recessedFill(for palette: JadeSurfacePalette) -> Color {
        palette == .obsidianGold ? JadeObsidianPalette.wellBottom : recessedWell
    }
}

/// Canonical single source of truth for Pure Neutral Obsidian & Fine Gold (`玄曜细金`, `ADR-030` V4.4) surfaces,
/// typography inks, and sculpted Jade optical specs across Weave Island, Golden Weft, and Obsidian Bento decks.
/// Uses a zero-green-cast neutral crystal foundation so translucent Bento cards naturally inherit each Island
/// surface persona's top-black seamless vertical gradient (Obsidian Glass / Pure Black / Gilded Glow).
public enum JadeObsidianPalette {
    // MARK: - Deterministic sRGB Tuples (WCAG AAA/AA Contrast Verified; Pure Neutral Obsidian)
    public static let champagneBrightSRGB = JadePalette.SRGB(0.961, 0.886, 0.714) // #F5E2B6
    public static let champagneSRGB = JadePalette.SRGB(0.886, 0.757, 0.478)       // #E2C17A
    public static let burnishedGoldSRGB = JadePalette.SRGB(0.776, 0.612, 0.306)   // #C69C4E
    public static let antiqueBronzeSRGB = JadePalette.SRGB(0.498, 0.384, 0.188)   // #7F6230

    public static let primaryInkSRGB = JadePalette.SRGB(0.957, 0.961, 0.969)      // #F4F5F7
    public static let secondaryInkSRGB = JadePalette.SRGB(0.714, 0.733, 0.769)    // #B6BBC4
    public static let tertiaryInkSRGB = JadePalette.SRGB(0.580, 0.604, 0.647)     // #949AA5
    public static let obsidianGlyphSRGB = JadePalette.SRGB(0.078, 0.063, 0.039)   // #14100A

    public static let shellSRGB = JadePalette.SRGB(0.043, 0.047, 0.059)           // #0B0C0F
    public static let tileSRGB = JadePalette.SRGB(0.114, 0.118, 0.133)            // #1D1E22
    public static let tileHoverSRGB = JadePalette.SRGB(0.145, 0.153, 0.173)       // #25272C
    public static let wellTopSRGB = JadePalette.SRGB(0.090, 0.094, 0.106)         // #17181B
    public static let wellBottomSRGB = JadePalette.SRGB(0.067, 0.071, 0.082)      // #111215
    public static let controlCrownSRGB = JadePalette.SRGB(0.165, 0.173, 0.192)    // #2A2C31
    public static let controlBodySRGB = JadePalette.SRGB(0.125, 0.133, 0.149)     // #202226
    public static let controlDeepSRGB = JadePalette.SRGB(0.082, 0.086, 0.098)     // #151619
    public static let controlHoverCrownSRGB = JadePalette.SRGB(0.204, 0.212, 0.235) // #34363C
    public static let controlHoverBodySRGB = JadePalette.SRGB(0.157, 0.165, 0.184)  // #282A2F

    public static let emeraldGlowSRGB = JadePalette.SRGB(0.285, 0.875, 0.615)
    public static let amberGlowSRGB = JadePalette.SRGB(0.985, 0.755, 0.285)
    public static let cinnabarSRGB = JadePalette.SRGB(0.945, 0.355, 0.275)
    public static let blueWaterSRGB = JadePalette.SRGB(0.385, 0.765, 0.990)
    public static let lavenderGlowSRGB = JadePalette.SRGB(0.765, 0.635, 0.990)

    // MARK: - Refined Low-Saturation Fine Gold Accents
    public static let champagneBright = Color(red: 0.961, green: 0.886, blue: 0.714)
    public static let champagne = Color(red: 0.886, green: 0.757, blue: 0.478)
    public static let burnishedGold = Color(red: 0.776, green: 0.612, blue: 0.306)
    public static let antiqueBronze = Color(red: 0.498, green: 0.384, blue: 0.188)

    // MARK: - Crisp Neutral Alabaster Typography Hierarchy
    public static let primaryInk = Color(red: 0.957, green: 0.961, blue: 0.969)
    public static let secondaryInk = Color(red: 0.714, green: 0.733, blue: 0.769)
    public static let tertiaryInk = Color(red: 0.580, green: 0.604, blue: 0.647)
    public static let obsidianGlyph = Color(red: 0.078, green: 0.063, blue: 0.039)

    // MARK: - Pure Neutral Obsidian Surfaces & Translucent Crystal Slabs
    public static let voidBlack = Color.black
    public static let shell = Color(red: 0.043, green: 0.047, blue: 0.059)
    public static let tile = Color(red: 0.114, green: 0.118, blue: 0.133)
    public static let tileHover = Color(red: 0.145, green: 0.153, blue: 0.173)
    /// Translucent neutral dark crystal card surface that subtly inherits the shell gradient beneath it.
    public static let tileTranslucent = Color(red: 0.180, green: 0.188, blue: 0.204).opacity(0.46)
    public static let tileTranslucentHover = Color(red: 0.220, green: 0.231, blue: 0.251).opacity(0.54)
    public static let wellTranslucent = Color(red: 0.145, green: 0.153, blue: 0.169).opacity(0.42)
    public static let controlTranslucent = Color(red: 0.204, green: 0.212, blue: 0.231).opacity(0.54)
    public static let controlTranslucentHover = Color(red: 0.247, green: 0.259, blue: 0.282).opacity(0.64)

    public static let stackUnderLip = Color(red: 0.078, green: 0.082, blue: 0.094)
    public static let drawerWell = Color(red: 0.071, green: 0.075, blue: 0.086)
    public static let badgeObsidian = Color(red: 0.133, green: 0.137, blue: 0.153)

    public static let wellTop = Color(red: 0.090, green: 0.094, blue: 0.106)
    public static let wellBottom = Color(red: 0.067, green: 0.071, blue: 0.082)
    public static let controlCrown = Color(red: 0.165, green: 0.173, blue: 0.192)
    public static let controlBody = Color(red: 0.125, green: 0.133, blue: 0.149)
    public static let controlDeep = Color(red: 0.082, green: 0.086, blue: 0.098)
    public static let controlHoverCrown = Color(red: 0.204, green: 0.212, blue: 0.235)
    public static let controlHoverBody = Color(red: 0.157, green: 0.165, blue: 0.184)

    /// Whisper-quiet macOS 26 neutral specular hairline separating obsidian surfaces without gold outlines.
    public static let specularRim = Color(red: 0.945, green: 0.957, blue: 0.980).opacity(0.09)
    public static let specularRimHover = Color(red: 0.945, green: 0.957, blue: 0.980).opacity(0.16)
    public static let flatOpaqueBorder = Color(red: 0.235, green: 0.247, blue: 0.275)

    public static let warmWash = Color(red: 0.945, green: 0.957, blue: 0.980).opacity(0.06)
    public static let warmWashHover = Color(red: 0.945, green: 0.957, blue: 0.980).opacity(0.11)
    public static let goldWash = Color(red: 0.886, green: 0.757, blue: 0.478).opacity(0.15)
    public static let goldWashActive = Color(red: 0.886, green: 0.757, blue: 0.478).opacity(0.24)

    // MARK: - Harmonized Jewel Semantic Accents on Pure Obsidian
    public static let emeraldGlow = Color(red: 0.285, green: 0.875, blue: 0.615)
    public static let amberGlow = Color(red: 0.985, green: 0.755, blue: 0.285)
    public static let cinnabar = Color(red: 0.945, green: 0.355, blue: 0.275)
    public static let blueWater = Color(red: 0.385, green: 0.765, blue: 0.990)
    public static let lavenderGlow = Color(red: 0.765, green: 0.635, blue: 0.990)

    // MARK: - Authentic 5-Layer 3D Cabochon Jade Optical Specs (`蛋面细金玄曜`)

    /// Refined satin-gold cabochon gem (`细金主钮`): unique focal primary CTA without harsh plastic glare.
    public static let prominentGoldSpec = JadeMaterial.OpticalSpec(
        crown: Color(red: 0.961, green: 0.875, blue: 0.651),
        body: Color(red: 0.835, green: 0.682, blue: 0.369),
        deepEdge: Color(red: 0.541, green: 0.396, blue: 0.133),
        caustic: Color(red: 0.976, green: 0.898, blue: 0.663),
        rimLight: Color(red: 0.992, green: 0.961, blue: 0.875),
        castShadow: Color(red: 0.510, green: 0.357, blue: 0.082),
        foreground: Color(red: 0.078, green: 0.063, blue: 0.039),
        luster: 0.54,
        isLight: false
    )

    /// Restrained low-saturation gold-tinted neutral obsidian selection lozenge (`浅金玄曜选态`).
    public static let softGoldObsidianSpec = JadeMaterial.OpticalSpec(
        crown: Color(red: 0.212, green: 0.196, blue: 0.153),
        body: Color(red: 0.149, green: 0.141, blue: 0.118),
        deepEdge: Color(red: 0.086, green: 0.086, blue: 0.082),
        caustic: Color(red: 0.886, green: 0.757, blue: 0.478),
        rimLight: Color(red: 0.961, green: 0.886, blue: 0.714),
        castShadow: Color(red: 0.047, green: 0.047, blue: 0.051),
        foreground: Color(red: 0.961, green: 0.886, blue: 0.714),
        luster: 0.42,
        isLight: false
    )

    /// Pure neutral obsidian secondary control (`素曜次钮`): calm, crisp, zero green cast or gold glare.
    public static let regularObsidianSpec = JadeMaterial.OpticalSpec(
        crown: Color(red: 0.184, green: 0.192, blue: 0.212),
        body: Color(red: 0.125, green: 0.133, blue: 0.149),
        deepEdge: Color(red: 0.078, green: 0.082, blue: 0.094),
        caustic: Color(red: 0.745, green: 0.769, blue: 0.812),
        rimLight: Color(red: 0.882, green: 0.898, blue: 0.925),
        castShadow: .black,
        foreground: Color(red: 0.957, green: 0.961, blue: 0.969),
        luster: 0.34,
        isLight: false
    )

    /// Hovered lift for neutral obsidian secondary controls.
    public static let regularObsidianHoverSpec = JadeMaterial.OpticalSpec(
        crown: Color(red: 0.227, green: 0.239, blue: 0.263),
        body: Color(red: 0.161, green: 0.169, blue: 0.188),
        deepEdge: Color(red: 0.098, green: 0.102, blue: 0.118),
        caustic: Color(red: 0.886, green: 0.788, blue: 0.569),
        rimLight: Color(red: 0.949, green: 0.914, blue: 0.824),
        castShadow: .black,
        foreground: Color(red: 0.961, green: 0.886, blue: 0.714),
        luster: 0.42,
        isLight: false
    )

    /// Plump 3D Champagne-Ivory Pearl bead (`羊脂金珠`) for slider thumbs & switch knobs on Obsidian Gold tracks.
    public static let pearlGoldKnobSpec = JadeMaterial.OpticalSpec(
        crown: Color(red: 1.000, green: 0.992, blue: 0.969),
        body: Color(red: 0.945, green: 0.885, blue: 0.745),
        deepEdge: Color(red: 0.675, green: 0.530, blue: 0.245),
        caustic: Color(red: 1.000, green: 0.965, blue: 0.865),
        rimLight: .white,
        castShadow: Color(red: 0.080, green: 0.055, blue: 0.020),
        foreground: Color(red: 0.075, green: 0.052, blue: 0.018),
        luster: 0.76,
        isLight: true
    )

    /// Resolves a harmonious accent color on dark obsidian for a given `JadeMaterial`.
    public static func accentColor(for material: JadeMaterial) -> Color {
        switch material {
        case .obsidianGold, .muttonFatWhite, .obsidianInk:
            return champagne
        case .imperialEmerald, .celadonJade:
            return emeraldGlow
        case .blueWater:
            return blueWater
        case .amberHoney:
            return amberGlow
        case .cinnabarRed:
            return cinnabar
        case .lavenderViolet:
            return lavenderGlow
        case .roseHibiscus:
            return Color(red: 0.975, green: 0.540, blue: 0.670)
        }
    }
}

/// Canonical spacing grid (`4 / 8 / 12 / 16 / 24 / 32 pt`) in the `Jade*` namespace.
public enum JadeSpacing {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 24
    public static let xl: CGFloat = 32
}

/// Canonical continuous corner radii (`8 / 12 / 16 / 24 pt`, ADR-003) in the `Jade*` namespace.
public enum JadeRadius {
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 24
}

/// Pure, `Sendable` SwiftUI `@Environment`-driven typography scale (`EnvironmentValues.jadeTypography`).
/// Eliminates global lock reads inside SwiftUI views and triggers automatic view invalidation when
/// `InterfaceFontScale` or `CodeFontScale` changes.
public struct JadeTypographyScale: Sendable, Equatable {
    public static let minScale: CGFloat = 0.82
    public static let maxScale: CGFloat = 1.35

    public var uiScale: CGFloat
    public var codeScale: CGFloat

    public init(uiScale: Double = 1.0, codeScale: Double = 1.0) {
        self.uiScale = min(Self.maxScale, max(Self.minScale, CGFloat(uiScale)))
        self.codeScale = min(Self.maxScale, max(Self.minScale, CGFloat(codeScale)))
    }

    public init(preferences: AppearancePreferences) {
        self.init(
            uiScale: preferences.fontScale.multiplier,
            codeScale: preferences.codeFontScale.multiplier
        )
    }

    public static let standard = JadeTypographyScale()

    public var brandTitle: Font { .system(size: 23 * uiScale, weight: .semibold) }
    public var brandSubtitle: Font { .system(size: 13.5 * uiScale, weight: .medium) }
    public var panelTitle: Font { .system(size: 21 * uiScale, weight: .semibold) }
    public var sectionHeader: Font { .system(size: 17 * uiScale, weight: .semibold) }
    public var navItem: Font { .system(size: 16.5 * uiScale, weight: .regular) }
    public var navItemSelected: Font { .system(size: 16.5 * uiScale, weight: .semibold) }
    public var cardTitle: Font { .system(size: 16.5 * uiScale, weight: .medium) }
    public var cardTitleProminent: Font { .system(size: 18.5 * uiScale, weight: .semibold) }
    public var body: Font { .system(size: 16.5 * uiScale, weight: .regular) }
    public var label: Font { .system(size: 15.5 * uiScale, weight: .regular) }
    public var control: Font { .system(size: 15.5 * uiScale, weight: .medium) }
    public var controlCompact: Font { .system(size: 14.5 * uiScale, weight: .medium) }
    public var caption: Font { .system(size: 14 * uiScale, weight: .regular) }
    public var captionMedium: Font { .system(size: 14 * uiScale, weight: .medium) }
    public var micro: Font { .system(size: 13 * uiScale, weight: .medium) }
    /// Compact `12 pt` caption tuned for dense Weave Island notch compartments (`WEAVE_ISLAND_SPEC.md`).
    public var islandCaption: Font { .system(size: 12 * uiScale, weight: .regular) }
    /// Compact `11 pt` label tuned for physical notch wings and floating micro-badges (`WEAVE_ISLAND_SPEC.md`).
    public var islandCompact: Font { .system(size: 11 * uiScale, weight: .medium) }
    public var islandCompactDigits: Font { .system(size: 11 * uiScale, weight: .medium).monospacedDigit() }
    public var code: Font { .system(size: 15.5 * codeScale, weight: .regular, design: .monospaced) }

    /// Resolves effective point sizes for verification & layout math.
    public func pointSize(base: CGFloat, isCode: Bool = false) -> CGFloat {
        base * (isCode ? codeScale : uiScale)
    }
}

/// Comfortable desktop typography scale backed by macOS native system fonts
/// (PingFang SC for Simplified Chinese, SF Pro for Latin/digits, SF Mono for code).
/// Prefer `@Environment(\.jadeTypography)` inside SwiftUI views for automatic invalidation;
/// static accessors remain synchronized with `JadeAppearanceRuntime` for AppKit / non-View call sites.
public enum JadeTypography {
    private static let scaleLock = OSAllocatedUnfairLock(initialState: JadeTypographyScale.standard)

    public static func configureScales(uiScale: Double, codeScale: Double) {
        let updated = JadeTypographyScale(uiScale: uiScale, codeScale: codeScale)
        scaleLock.withLock { $0 = updated }
    }

    public static var currentScale: JadeTypographyScale {
        scaleLock.withLock { $0 }
    }

    public static var currentUIScale: CGFloat {
        currentScale.uiScale
    }

    public static var currentCodeScale: CGFloat {
        currentScale.codeScale
    }

    public static var brandTitle: Font { currentScale.brandTitle }
    public static var brandSubtitle: Font { currentScale.brandSubtitle }
    public static var panelTitle: Font { currentScale.panelTitle }
    public static var sectionHeader: Font { currentScale.sectionHeader }
    public static var navItem: Font { currentScale.navItem }
    public static var navItemSelected: Font { currentScale.navItemSelected }
    public static var cardTitle: Font { currentScale.cardTitle }
    public static var cardTitleProminent: Font { currentScale.cardTitleProminent }
    public static var body: Font { currentScale.body }
    public static var label: Font { currentScale.label }
    public static var control: Font { currentScale.control }
    public static var controlCompact: Font { currentScale.controlCompact }
    public static var caption: Font { currentScale.caption }
    public static var captionMedium: Font { currentScale.captionMedium }
    public static var micro: Font { currentScale.micro }
    public static var islandCaption: Font { currentScale.islandCaption }
    public static var islandCompact: Font { currentScale.islandCompact }
    public static var islandCompactDigits: Font { currentScale.islandCompactDigits }
    public static var code: Font { currentScale.code }
}

/// Single-source Frequency × Spatial Tiered Motion tokens (MOTION_STANDARD V3.0).
/// Every preset is an interruptible `Spring(duration:bounce:)` aligned to Tier 0–3:
/// - Tier 0 (`instant`): 0 ms for 100+/day high-frequency keyboard/context/scroll actions.
/// - Tier 1 (`micro` / `tactile` / `selection`): 110–160 ms, zero overshoot (subtle 0.08 only on tactile toggles/presses).
/// - Tier 2 (`deckSwitch` / `surfaceEnter` / `surfaceExit` / `spatial`): 135–240 ms, strictly critically damped (`bounce: 0.0`).
/// - Tier 3 (`Hero`): Signature Golden Weft, iPhone-like Window Portal, Weave Island morph, and circular theme reveal.
public enum JadeMotion {
    private static let rhythmLock = OSAllocatedUnfairLock(initialState: MotionRhythm.spring)

    public static func configureRhythm(_ rhythm: MotionRhythm) {
        rhythmLock.withLock { $0 = rhythm }
    }

    public static var currentRhythm: MotionRhythm {
        rhythmLock.withLock { $0 }
    }

    /// Tier 0 instant transition (`0 ms`, zero animation) for high-frequency actions.
    public static let instant: Animation? = nil

    public enum Preset: String, CaseIterable, Sendable {
        case hover, interactive, selection, page, enter, sheet, exit, spatial

        public var milliseconds: Int {
            switch self {
            case .hover: 110
            case .interactive: 150
            case .selection: 160
            case .page: 170
            case .enter: 200
            case .sheet: 200
            case .exit: 135
            case .spatial: 240
            }
        }

        public var bounce: Double {
            switch self {
            case .hover: 0.0
            case .interactive: 0.08
            case .selection: 0.0
            case .page: 0.0
            case .enter: 0.0
            case .sheet: 0.0
            case .exit: 0.0
            case .spatial: 0.0
            }
        }

        public var springSpec: Spring {
            Spring(duration: Double(milliseconds) / 1000.0, bounce: bounce)
        }

        public var animation: Animation {
            .spring(springSpec)
        }
    }

    /// Tier 3 Signature Hero Physics tokens — 100% preserved expressive brand curves.
    public enum Hero {
        /// Golden Weft hanging strip drop-in (`340 ms`, `bounce: 0.16`).
        public static let weftRevealSpring = Spring(duration: 0.34, bounce: 0.16)
        /// Golden Weft hanging strip fast clean retract (`170 ms`, `bounce: 0.0`).
        public static let weftDismissSpring = Spring(duration: 0.17, bounce: 0.0)
        public static let weftReveal = Animation.spring(weftRevealSpring)
        public static let weftDismiss = Animation.spring(weftDismissSpring)

        /// Cross-window iPhone-style portal launch spring (`360 ms`, subtle `0.14` lift).
        public static let portalOpenSpring = Spring(duration: 0.36, bounce: 0.14)
        /// Asymmetric critically-damped cross-window portal return spring (`250 ms`, zero wobble on dock-in).
        public static let portalCloseSpring = Spring(duration: 0.25, bounce: 0.0)
        public static let portalOpen = Animation.spring(portalOpenSpring)
        public static let portalClose = Animation.spring(portalCloseSpring)

        /// Origin-anchored circular eclipse theme reveal (`680 ms`, synchronized with `eclipseToggleSpring`).
        public static let themeRevealSpring = Spring(duration: 0.68, bounce: 0.0)
        /// Solar Eclipse circular celadon-jade switch choreography (`780 ms`, silky glide with center totality spotlight & micro dock cushion).
        public static let eclipseToggleSpring = Spring(duration: 0.78, bounce: 0.03)
        /// Lightweight secondary-window theme crossfade (`380 ms`, critically damped).
        public static let themeCrossfadeSpring = Spring(duration: 0.38, bounce: 0.0)
        public static let themeReveal = Animation.spring(themeRevealSpring)
        public static let eclipseToggle = Animation.spring(eclipseToggleSpring)
        public static let themeCrossfade = Animation.spring(themeCrossfadeSpring)

        /// Grid-to-List layout morph item flight (`response: 0.62, dampingFraction: 0.74` ≡ `duration: 0.62, bounce: 0.26`).
        public static let layoutMorphFlightSpring = Spring(duration: 0.62, bounce: 0.26)
        /// Grid-to-List layout morph control & header transition (`response: 0.40, dampingFraction: 0.80` ≡ `duration: 0.40, bounce: 0.20`).
        public static let layoutMorphControlSpring = Spring(duration: 0.40, bounce: 0.20)
        /// Grid-to-List tactile card press spring (`response: 0.26, dampingFraction: 0.70` ≡ `duration: 0.26, bounce: 0.30`).
        public static let layoutMorphPressSpring = Spring(duration: 0.26, bounce: 0.30)
        /// Per-item stagger interval (`55 ms`, forward for Grid → List, reversed for List → Grid).
        public static let layoutMorphStaggerNanoseconds: UInt64 = 55_000_000
        public static let layoutMorphFlight = Animation.spring(layoutMorphFlightSpring)
        public static let layoutMorphControl = Animation.spring(layoutMorphControlSpring)
        public static let layoutMorphPress = Animation.spring(layoutMorphPressSpring)
    }

    // MARK: V3.0 Tier 1–2 Canonical Semantic Aliases

    /// Tier 1 crisp micro feedback for non-scrolling hover highlights and state tints (`110 ms`, `bounce: 0.0`).
    public static let micro = Preset.hover.animation
    /// Tier 1 tactile control feedback for toggles, checkboxes, and press releases (`150 ms`, `bounce: 0.08`).
    public static let tactile = Preset.interactive.animation
    /// Tier 1 single-frame gliding highlight/selection rail (`160 ms`, `bounce: 0.0`, zero overshoot).
    public static let selectionFrame = Preset.selection.animation
    /// Tier 1 non-scrolling async thumbnail cross-reveal (`110 ms`, `bounce: 0.0`; `0 ms` during active scroll).
    public static let thumbnailReveal = Preset.hover.animation
    /// Tier 2 single-source warm tab & Settings deck enter spring (`170 ms`, `bounce: 0.0`).
    /// Perceptual duration `170 ms` (+ `16 ms` stagger), opacity `122 ms`, CA settling `~292 ms`.
    public static let deckEnterSpring = Preset.page.springSpec
    /// Tier 2 single-source warm tab & Settings deck exit spring (`105 ms`, `bounce: 0.0`).
    /// Perceptual duration `105 ms`, opacity `89 ms`, CA settling `~200 ms`, park clock `~121 ms`.
    public static let deckExitSpring = Spring(duration: 0.105, bounce: 0.0)
    /// Asymmetric start stagger for incoming warm deck pages so outgoing text clears before incoming peaks.
    public static let deckEnterDelay: Double = 0.016
    /// Tier 2 warm tab & compartment deck transition (`170 ms`, `bounce: 0.0`).
    public static let deckSwitch = Animation.spring(deckEnterSpring)
    /// Tier 2 anchored floating surface entrance for popovers, dropdown menus, toasts, and banners (`200 ms`, `bounce: 0.0`).
    public static let surfaceEnter = Preset.sheet.animation
    /// Tier 2 asymmetric fast exit for menus, popovers, and toasts (`135 ms`, `bounce: 0.0`).
    public static let surfaceExit = Preset.exit.animation
    /// Tier 2 directional sibling preview paging (`240 ms`, critically damped, zero overshoot).
    public static let heroPageSpring = Spring(duration: 0.24, bounce: 0.0)
    public static let heroPage = Animation.spring(heroPageSpring)

    // MARK: V3.2 Drag Lifecycle & Distance-Scaled Layout Flight Tokens

    /// Drag pickup lift (`140 ms`, `bounce: 0.0`).
    public static let dragLiftSpring = Spring(duration: 0.14, bounce: 0.0)
    /// Drag hover-reorder displacement (`170 ms`, `bounce: 0.0`).
    public static let dragReorderSpring = Spring(duration: 0.17, bounce: 0.0)
    /// Drag drop settle (`220 ms`, restrained `bounce: 0.10`).
    public static let dragSettleSpring = Spring(duration: 0.22, bounce: 0.10)
    /// Drag cancel/invalid return (`260 ms`, `bounce: 0.0`, supports C¹ initial velocity).
    public static let dragReturnSpring = Spring(duration: 0.26, bounce: 0.0)
    public static let dragLift = Animation.spring(dragLiftSpring)
    public static let dragReorder = Animation.spring(dragReorderSpring)
    public static let dragSettle = Animation.spring(dragSettleSpring)
    public static let dragReturn = Animation.spring(dragReturnSpring)

    /// Deterministic distance-scaled duration for critically-damped layout/capture flights (V3.2).
    /// Short shifts snap cleanly (`~200 ms`); longer diagonal flights glide naturally (`<= 310 ms`)
    /// without feeling sluggish or overshooting.
    public static func distanceScaledDuration(
        distance: CGFloat,
        base: TimeInterval = 0.19,
        slopePerPoint: TimeInterval = 0.00028,
        minDuration: TimeInterval = 0.20,
        maxDuration: TimeInterval = 0.31
    ) -> TimeInterval {
        let clampedDistance = max(0, Double(distance))
        let raw = base + clampedDistance * slopePerPoint
        return min(maxDuration, max(minDuration, raw))
    }

    /// Distance-scaled critically damped spring for zero-reflow GPU FLIP flights (`PAT-FLIP`).
    public static func layoutFlightSpring(distance: CGFloat) -> Spring {
        Spring(
            duration: distanceScaledDuration(distance: distance),
            bounce: 0.0
        )
    }

    /// Distance-scaled critically damped animation for zero-reflow GPU FLIP flights (`PAT-FLIP`).
    public static func layoutFlight(distance: CGFloat) -> Animation {
        .spring(layoutFlightSpring(distance: distance))
    }

    // MARK: Backward-Compatible Token Aliases

    /// Tier 1 hover micro feedback (`110 ms`, `bounce: 0.0`).
    public static let hover = micro
    /// Tier 1 tactile control feedback (`150 ms`, `bounce: 0.08`).
    public static let interactive = tactile
    /// Tier 1 GPU-offset segmented thumb & sidebar selection (`160 ms`, `bounce: 0.0`, zero overshoot).
    public static let selection = Preset.selection.animation
    /// Tier 2 critically damped warm-deck page crossfade (`170 ms`, `bounce: 0.0`).
    public static let page = deckSwitch
    /// Tier 2 entrance for banners, floating action bars, and toasts (`200 ms`, `bounce: 0.0`).
    public static let enter = Preset.enter.animation
    /// Tier 2 anchored floating surface reveal for popovers, dropdowns, and quick-zoom panels (`200 ms`, `bounce: 0.0`).
    public static let sheet = surfaceEnter
    /// Tier 2 fast asymmetric dismiss (`135 ms`, `bounce: 0.0`).
    public static let exit = surfaceExit
    /// Tier 2–3 structural displacement for drawers and layout transitions (`240 ms`, `bounce: 0.0`).
    public static let spatial = Preset.spatial.animation
    /// Tier 3 Golden Weft hanging strip drop-in (`340 ms`, `bounce: 0.16`).
    public static let weftReveal = Hero.weftReveal
    /// Tier 3 Golden Weft hanging strip retract (`170 ms`, `bounce: 0.0`).
    public static let weftDismiss = Hero.weftDismiss
    /// Legacy `.verticalSharedAxis` incoming page settle (`200 ms`, critically damped).
    /// Primary Hub & Settings tabs use `deckEnterSpring` (`170 ms`) via `.layeredDepthDissolve()`.
    public static let pageEnterSpring = Spring(duration: 0.20, bounce: 0.0)
    /// Legacy `.verticalSharedAxis` outgoing page clear (`110 ms`, critically damped).
    /// Primary Hub & Settings tabs use `deckExitSpring` (`105 ms`) via `.layeredDepthDissolve()`.
    public static let pageExitSpring = Spring(duration: 0.11, bounce: 0.0)
    public static let pageEnter = Animation.spring(pageEnterSpring)
    public static let pageExit = Animation.spring(pageExitSpring)
    /// Origin-anchored circular theme reveal (`380 ms`, critically damped smooth radial glide).
    public static let themeRevealSpring = Hero.themeRevealSpring
    /// Lightweight secondary-window theme crossfade (`220 ms`, critically damped).
    public static let themeCrossfadeSpring = Hero.themeCrossfadeSpring
    public static let themeReveal = Hero.themeReveal
    public static let themeCrossfade = Hero.themeCrossfade
    /// Cross-window portal launch spring (`360 ms`, subtle `0.14` lift matching iPhone-style app launch).
    public static let portalOpenSpring = Hero.portalOpenSpring
    /// Asymmetric critically-damped cross-window portal return spring (`250 ms`, zero wobble on dock-in).
    public static let portalCloseSpring = Hero.portalCloseSpring
    public static let portalOpen = Hero.portalOpen
    public static let portalClose = Hero.portalClose

    public static func resolve(
        _ animation: Animation,
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil
    ) -> Animation? {
        guard !reduceMotion else { return nil }
        let activeRhythm = rhythm ?? currentRhythm
        switch activeRhythm {
        case .spring:
            return animation
        case .snappy:
            return animation.speed(1.0 / MotionRhythm.snappy.durationScale)
        case .reduced:
            return nil
        }
    }

    /// Resolves a `Spring` with optional normalized C¹ initial velocity (`units / second` relative to target delta).
    public static func resolveSpring(
        _ spring: Spring,
        reduceMotion: Bool,
        initialVelocity: Double = 0,
        rhythm: MotionRhythm? = nil
    ) -> Animation? {
        guard !reduceMotion else { return nil }
        let activeRhythm = rhythm ?? currentRhythm
        switch activeRhythm {
        case .reduced:
            return nil
        case .spring:
            if abs(initialVelocity) > 0.001 {
                return .interpolatingSpring(spring, initialVelocity: initialVelocity)
            }
            return .spring(spring)
        case .snappy:
            let scaled = Spring(
                duration: spring.duration * MotionRhythm.snappy.durationScale,
                bounce: spring.bounce * 0.55
            )
            if abs(initialVelocity) > 0.001 {
                return .interpolatingSpring(scaled, initialVelocity: initialVelocity)
            }
            return .spring(scaled)
        }
    }

    /// Analytical state `(value, velocity)` of a critically damped spring (`bounce == 0`, `mass = 1`,
    /// `ω = 2π / duration`) at elapsed time `t >= 0` moving from `from` to `to` with `initialVelocity`
    /// in raw value units per second. Used for exact C¹ velocity continuity when retargeting mid-flight.
    public static func evaluateCriticallyDampedSpring(
        from: Double,
        to: Double,
        duration: Double,
        elapsed: Double,
        initialVelocity: Double = 0
    ) -> (value: Double, velocity: Double) {
        let safeDuration = max(0.04, duration)
        let t = max(0.0, elapsed)
        let omega = (2.0 * Double.pi) / safeDuration
        let delta = from - to
        let decay = exp(-omega * t)
        let b = initialVelocity + omega * delta
        let value = to + (delta + b * t) * decay
        let velocity = (initialVelocity - omega * b * t) * decay
        return (value, velocity)
    }

    /// Normalizes a raw instantaneous velocity (units/sec) into `CASpringAnimation.initialVelocity`
    /// (fraction of remaining distance per second, clamped to `[-12, 12]` for numerical stability).
    public static func normalizedCASpringVelocity(
        rawVelocity: Double,
        from: Double,
        to: Double,
        clampLimit: Double = 12.0
    ) -> CGFloat {
        let distance = to - from
        guard abs(distance) > 1e-5, abs(rawVelocity) > 1e-5 else { return 0 }
        let normalized = rawVelocity / distance
        return CGFloat(min(clampLimit, max(-clampLimit, normalized)))
    }

    /// Converts a perceptual `Spring(duration:bounce:)` into an exact WindowServer `CASpringAnimation`
    /// (`mass = 1`, `stiffness = (2π/T)²`, `damping = 4π(1-b)/T`), running at locked 120 Hz on the GPU
    /// with 0.0 ms main-thread per-frame work. Returns `nil` under `reduceMotion` or `.reduced` rhythm.
    public static func makeCASpringAnimation(
        keyPath: String,
        spring: Spring,
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        initialVelocity: CGFloat = 0
    ) -> CASpringAnimation? {
        guard !reduceMotion else { return nil }
        let activeRhythm = rhythm ?? currentRhythm
        guard activeRhythm != .reduced else { return nil }

        let durationScale = activeRhythm == .snappy ? MotionRhythm.snappy.durationScale : 1.0
        let bounceScale = activeRhythm == .snappy ? 0.55 : 1.0
        let effectiveDuration = max(0.08, spring.duration * durationScale)
        let effectiveBounce = min(0.85, max(-0.85, spring.bounce * bounceScale))

        let twoPi = 2.0 * Double.pi
        let stiffness = pow(twoPi / effectiveDuration, 2.0)
        let damping: Double = effectiveBounce >= 0
            ? (4.0 * Double.pi * (1.0 - effectiveBounce)) / effectiveDuration
            : (4.0 * Double.pi) / (effectiveDuration * (1.0 + effectiveBounce))

        let anim = CASpringAnimation(keyPath: keyPath)
        anim.mass = 1.0
        anim.stiffness = CGFloat(stiffness)
        anim.damping = CGFloat(damping)
        anim.initialVelocity = initialVelocity
        anim.duration = anim.settlingDuration
        return anim
    }

    public static func revealTransition(reduceMotion: Bool, offsetY: CGFloat = 5) -> AnyTransition {
        guard !reduceMotion, currentRhythm != .reduced else { return .identity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: offsetY)),
            removal: .opacity
        )
    }

    public static func scaleRevealTransition(reduceMotion: Bool, scale: CGFloat = 0.97) -> AnyTransition {
        guard !reduceMotion, currentRhythm != .reduced else { return .identity }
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
    /// Exact concentric width for the collapsed sidebar rail (`[8, 90]`, center `49 pt`) so macOS 26+
    /// `.unified` native traffic lights (`[19, 79]`, center `49 pt`) sit centered with symmetric `6.5 pt` filigree clearance.
    public static let compactSidebarWidth: CGFloat = 82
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

extension InterfaceFontStyle {
    public var swiftUIDesign: Font.Design {
        switch self {
        case .system: .default
        case .rounded: .rounded
        case .serif: .serif
        case .monospaced: .monospaced
        }
    }
}

extension AppearanceThemeMode {
    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .celadonLight: .light
        case .obsidianDark: .dark
        case .system: nil
        }
    }

    public var nsAppearance: NSAppearance? {
        switch self {
        case .celadonLight: NSAppearance(named: .aqua)
        case .obsidianDark: NSAppearance(named: .darkAqua)
        case .system: nil
        }
    }

    public func resolvedColorScheme(systemScheme: ColorScheme) -> ColorScheme {
        switch self {
        case .celadonLight: .light
        case .obsidianDark: .dark
        case .system: systemScheme
        }
    }
}

/// Shared runtime bridge so AppKit-hosted floating overlays (`JadeMenu`, `JadePopover`, `JadeTooltip`,
/// `JadeToastPresenter`) stay synchronized with user `AppearancePreferences` and resolved theme.
@MainActor
public final class JadeAppearanceRuntime {
    public static let shared = JadeAppearanceRuntime()
    public var preferences: AppearancePreferences = .defaults
    public var resolvedColorScheme: ColorScheme = .light
    public var language: ShellLanguage = .system

    private init() {}

    public func syncLanguage(_ language: ShellLanguage) {
        self.language = language
    }

    public func sync(preferences: AppearancePreferences, systemIsDark: Bool) {
        self.preferences = preferences
        self.resolvedColorScheme = switch preferences.themeMode {
        case .celadonLight: .light
        case .obsidianDark: .dark
        case .system: systemIsDark ? .dark : .light
        }
        JadeTypography.configureScales(
            uiScale: preferences.fontScale.multiplier,
            codeScale: preferences.codeFontScale.multiplier
        )
        JadeMotion.configureRhythm(preferences.motionRhythm)
    }
}

private struct JadeTypographyScaleOverrideKey: EnvironmentKey {
    static let defaultValue: JadeTypographyScale? = nil
}

extension EnvironmentValues {
    @Entry public var jadeForceOpaqueFallback = false
    @Entry public var jadeAppearance: AppearancePreferences = .defaults
    @Entry public var jadeLanguage: ShellLanguage = .system

    /// `@Environment`-driven `JadeTypographyScale`. Automatically derives from `jadeAppearance`
    /// unless explicitly overridden via `.environment(\.jadeTypography, ...)`.
    public var jadeTypography: JadeTypographyScale {
        get {
            self[JadeTypographyScaleOverrideKey.self] ?? JadeTypographyScale(preferences: jadeAppearance)
        }
        set {
            self[JadeTypographyScaleOverrideKey.self] = newValue
        }
    }
}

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

