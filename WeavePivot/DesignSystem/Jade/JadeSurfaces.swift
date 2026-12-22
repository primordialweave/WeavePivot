import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Convenience Aliases (Connected to Active Accent Jade Material)

/// Prominent 3D cabochon jade gem surface (automatically uses the active `jadeAccentMaterial`,
/// defaulting to 帝王绿翡翠 `.imperialEmerald`; switches to sculpted Obsidian Gold light-jade when `jadeSurfacePalette == .obsidianGold`).
public struct JadeGemSurface<Surface: InsettableShape>: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let shape: Surface
    public var material: JadeMaterial? = nil
    public var hovered = false
    public var pressed = false

    public init(
        shape: Surface,
        material: JadeMaterial? = nil,
        hovered: Bool = false,
        pressed: Bool = false
    ) {
        self.shape = shape
        self.material = material
        self.hovered = hovered
        self.pressed = pressed
    }

    public var body: some View {
        let resolvedMaterial = material ?? accentMaterial
        if surfacePalette == .obsidianGold {
            JadeObsidianSculptedSurface(
                shape: shape,
                tone: .prominent,
                tint: resolvedMaterial,
                hovered: hovered,
                pressed: pressed
            )
        } else {
            JadeStoneSurface(
                shape: shape,
                material: resolvedMaterial,
                hovered: hovered,
                pressed: pressed,
                elevation: 1.05
            )
        }
    }
}

/// Plump 3D translucent celadon/ice-jade selection lozenge for sidebar, nav rails, and soft segments.
/// Automatically switches to sculpted Obsidian Gold soft highlight inside `.obsidianGold` hosts.
public struct JadeSelectionLozenge: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let radius: CGFloat
    public var material: JadeMaterial? = nil
    public var hovered = false

    public init(
        radius: CGFloat,
        material: JadeMaterial? = nil,
        hovered: Bool = false
    ) {
        self.radius = radius
        self.material = material
        self.hovered = hovered
    }

    public var body: some View {
        let resolvedMaterial = material ?? accentMaterial
        if surfacePalette == .obsidianGold {
            JadeObsidianSculptedSurface(
                shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                tone: .soft,
                tint: resolvedMaterial,
                hovered: hovered
            )
        } else {
            let activeSpec = resolvedMaterial.resolvedSoftSelectionSpec(for: colorScheme)
            JadeStoneSurface(
                shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                spec: activeSpec,
                hovered: hovered,
                pressed: false,
                elevation: 0.85
            )
        }
    }
}

// MARK: - Sculpted Porcelain-Jade & Liquid Glass Surface Modifiers

/// Palette family for the 5-layer Jade surface hierarchy (`.floatingGlass` / `.shell` / `.card` / `.inset`).
/// - `.celadon`: Song-dynasty Mutton-Fat & Celadon Jade surfaces across Desk, Flow, and Settings windows.
/// - `.obsidianGold`: Sculpted Hetian Ink-Nephrite inlaid with Warm Champagne Gold (`鎏金墨玉`),
///   used inside Weave Island & Golden Weft for genuine 5-layer Jade depth with zero green tint.
public enum JadeSurfacePalette: String, Sendable, Equatable {
    case celadon
    case obsidianGold
}

extension EnvironmentValues {
    /// Active surface material palette for `.jadeSurface(...)` containers (defaults to `.celadon`).
    @Entry public var jadeSurfacePalette: JadeSurfacePalette = .celadon
    /// Active Weave Island surface persona (`obsidianGlass` / `pureObsidian` / `celadonLustre`)
    /// propagated into Island Bento `.inset` tiles and Deck views so cards stay visually unified with the shell.
    @Entry public var islandSurfaceStyle: IslandSurfaceStyle = .obsidianGlass
}

/// Deterministic optical tokens for `.obsidianGold` `.inset` Bento tiles driven by Island Appearance settings
/// (`IslandSurfaceStyle` × `SurfaceTranslucencyLevel` × `jadeAccentMaterial` × accessibility fallback).
public struct JadeObsidianInsetOptics: Sendable {
    public let fillOpacity: Double
    public let accentGlazeOpacity: Double
    public let topSpecularOpacity: Double
    public let strokeColor: Color
    public let strokeWidth: CGFloat
    public let ambientWashMultiplier: Double

    public static func resolve(
        surfaceStyle: IslandSurfaceStyle,
        translucency: SurfaceTranslucencyLevel,
        accentMaterial: JadeMaterial,
        hovered: Bool,
        selected: Bool,
        flat: Bool,
        highContrast: Bool
    ) -> JadeObsidianInsetOptics {
        let accentRim = accentMaterial == .obsidianGold
            ? JadeObsidianPalette.champagne
            : JadeObsidianPalette.accentColor(for: accentMaterial)

        if flat {
            let stroke = selected
                ? accentRim.opacity(0.92)
                : JadeObsidianPalette.flatOpaqueBorder.opacity(highContrast ? 0.95 : 0.78)
            return JadeObsidianInsetOptics(
                fillOpacity: 1.0,
                accentGlazeOpacity: 0.0,
                topSpecularOpacity: 0.0,
                strokeColor: stroke,
                strokeWidth: selected ? 1.05 : 0.95,
                ambientWashMultiplier: 0.0
            )
        }

        let delta: Double = switch translucency {
        case .airy: -0.14
        case .warm: 0.0
        case .solid: 0.18
        }

        switch surfaceStyle {
        case .pureObsidian:
            let subtleDelta = delta * 0.28
            let baseAlpha = min(0.99, max(0.88, (hovered ? 0.97 : 0.94) + subtleDelta))
            let stroke: Color = if selected {
                accentRim.opacity(0.82)
            } else if hovered {
                Color.white.opacity(0.15)
            } else {
                Color.white.opacity(0.08)
            }
            return JadeObsidianInsetOptics(
                fillOpacity: baseAlpha,
                accentGlazeOpacity: 0.0,
                topSpecularOpacity: hovered ? 0.08 : 0.04,
                strokeColor: stroke,
                strokeWidth: selected ? 1.05 : 0.65,
                ambientWashMultiplier: 0.40
            )

        case .celadonLustre:
            let baseAlpha = min(0.88, max(0.38, (hovered ? 0.64 : 0.56) + delta))
            let celadonEdge = accentMaterial == .obsidianGold
                ? Color(red: 108.0 / 255.0, green: 214.0 / 255.0, blue: 178.0 / 255.0)
                : accentRim
            let stroke: Color = if selected {
                celadonEdge.opacity(0.88)
            } else if hovered {
                celadonEdge.opacity(0.44)
            } else {
                celadonEdge.opacity(0.28)
            }
            return JadeObsidianInsetOptics(
                fillOpacity: baseAlpha,
                accentGlazeOpacity: hovered ? 0.22 : 0.16,
                topSpecularOpacity: hovered ? 0.36 : 0.28,
                strokeColor: stroke,
                strokeWidth: selected ? 1.1 : 0.80,
                ambientWashMultiplier: 1.0
            )

        case .obsidianGlass:
            let baseAlpha = min(0.84, max(0.32, (hovered ? 0.56 : 0.48) + delta))
            let stroke: Color = if selected {
                accentRim.opacity(0.82)
            } else if hovered {
                Color(red: 0.84, green: 0.92, blue: 1.0).opacity(0.28)
            } else {
                Color(red: 0.80, green: 0.89, blue: 1.0).opacity(0.17)
            }
            return JadeObsidianInsetOptics(
                fillOpacity: baseAlpha,
                accentGlazeOpacity: 0.0,
                topSpecularOpacity: hovered ? 0.32 : 0.24,
                strokeColor: stroke,
                strokeWidth: selected ? 1.05 : 0.75,
                ambientWashMultiplier: 1.0
            )
        }
    }
}

private struct JadeSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.jadeIconHovered) private var envHovered
    @Environment(\.jadeAppearance) private var appearance

    let tier: JadeSurfaceTier
    let radius: CGFloat
    let selected: Bool
    let hovered: Bool
    let filigree: Bool
    let skipTopLeftCornerFiligree: Bool
    let allowsCompactFiligree: Bool

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    private var effectiveRadius: CGFloat {
        let scaled = radius * CGFloat(appearance.cornerSoftness.radiusMultiplier)
        switch tier {
        case .floatingGlass: return min(26, max(12, scaled))
        case .shell: return min(25, max(14, scaled))
        case .card: return min(22, max(8, scaled))
        case .inset:
            let upper: CGFloat = surfacePalette == .obsidianGold ? 24 : 20
            return min(upper, max(6, scaled))
        }
    }

    func body(content: Content) -> some View {
        let resolvedRadius = effectiveRadius
        let shape = RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
        let isObsidianGold = surfacePalette == .obsidianGold
        let isDark = isObsidianGold || colorScheme == .dark
        let hc = contrast == .increased
        let milkyColor = JadePalette.resolvedColor(.milky, isDark: isDark, highContrast: hc)
        let pearlColor = JadePalette.resolvedColor(.pearl, isDark: isDark, highContrast: hc)
        let celadonMistColor = JadePalette.resolvedColor(.celadonMist, isDark: isDark, highContrast: hc)
        let recessedWellColor = JadePalette.resolvedColor(.recessedWell, isDark: isDark, highContrast: hc)
        let deepColor = JadePalette.resolvedColor(.deep, isDark: isDark, highContrast: hc)
        let effectiveScheme: ColorScheme = isDark ? .dark : .light
        let accentSpec = accentMaterial.resolvedSpec(for: effectiveScheme)
        let softSpec = accentMaterial.resolvedSoftSelectionSpec(for: effectiveScheme)
        let stoneCardSpec: JadeMaterial.OpticalSpec = isObsidianGold
            ? JadeMaterial.OpticalSpec(
                crown: Color(red: 0.137, green: 0.141, blue: 0.161),
                body: Color(red: 0.114, green: 0.118, blue: 0.133),
                deepEdge: Color(red: 0.071, green: 0.075, blue: 0.086),
                caustic: JadeObsidianPalette.champagne,
                rimLight: JadeObsidianPalette.champagneBright,
                castShadow: .black,
                foreground: JadeObsidianPalette.primaryInk,
                luster: 0.36,
                isLight: false
            )
            : JadeMaterial.muttonFatWhite.resolvedSpec(for: effectiveScheme)
        let showFiligree = filigree && appearance.showsFiligree
        let shellFactor = appearance.surfaceTranslucency.shellOpacityFactor
        let cardFactor = appearance.surfaceTranslucency.cardOpacityFactor

        switch tier {
        case .floatingGlass:
            let glassTint: Color = isObsidianGold
                ? Color(red: 0.125, green: 0.108, blue: 0.088).opacity(0.48)
                : (isDark ? milkyColor.opacity(0.45) : milkyColor.opacity(0.24))
            let glassSurface = content
                .nativeJadeGlass(
                    in: shape,
                    tint: glassTint,
                    interactive: false
                )
                .overlay {
                    if showFiligree {
                        JadeFiligreeCanvas(
                            tier: .floatingGlass,
                            radius: resolvedRadius,
                            selected: selected,
                            hovered: hovered,
                            skipTopLeftCornerFlourish: skipTopLeftCornerFiligree,
                            isTitlePlaque: false,
                            allowsCompactInset: false,
                            usesPolishedGold: isObsidianGold,
                            isDark: isDark,
                            flat: flat,
                            spec: accentSpec
                        )
                    }
                }
            if flat {
                glassSurface
                    .shadow(color: (isDark ? Color.black : deepColor).opacity(isDark ? 0.34 : 0.10), radius: 8, y: 3)
            } else {
                glassSurface
            }

        case .shell:
            let topOpacity = flat ? 1.0 : min(0.98, (isDark ? 0.88 : 0.80) * shellFactor)
            let midOpacity = flat ? 1.0 : min(0.96, (isDark ? 0.82 : 0.70) * shellFactor)
            let botOpacity = flat ? 1.0 : min(0.95, (isDark ? 0.78 : 0.66) * shellFactor)
            let shellGradient = LinearGradient(
                stops: isObsidianGold
                    ? [
                        .init(color: Color(red: 0.086, green: 0.090, blue: 0.106).opacity(topOpacity), location: 0.0),
                        .init(color: Color(red: 0.063, green: 0.067, blue: 0.078).opacity(midOpacity), location: 0.62),
                        .init(color: Color(red: 0.043, green: 0.047, blue: 0.059).opacity(botOpacity), location: 1.0)
                    ]
                    : [
                        .init(color: milkyColor.opacity(topOpacity), location: 0.0),
                        .init(color: pearlColor.opacity(midOpacity), location: 0.62),
                        .init(color: celadonMistColor.opacity(botOpacity), location: 1.0)
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            content
                .clipShape(shape)
                .background {
                    shape.fill(shellGradient)
                        .shadow(
                            color: (isDark ? Color.black : deepColor)
                                .opacity(flat ? (isDark ? 0.30 : 0.08) : (isDark ? 0.44 : 0.14)),
                            radius: 9.5,
                            y: 4.0
                        )
                }
                .overlay {
                    ZStack {
                        bevelStroke(shape: shape, highlighted: false, activeHover: hovered, isDark: isDark, highContrast: hc, isObsidianGold: isObsidianGold, accentSpec: accentSpec)
                        if showFiligree {
                            JadeFiligreeCanvas(
                                tier: .shell,
                                radius: resolvedRadius,
                                selected: selected,
                                hovered: hovered,
                                skipTopLeftCornerFlourish: skipTopLeftCornerFiligree,
                                isTitlePlaque: false,
                                allowsCompactInset: false,
                                usesPolishedGold: isObsidianGold,
                                isDark: isDark,
                                flat: flat,
                                spec: accentSpec
                            )
                        }
                    }
                }

        case .card:
            let activeHover = hovered || envHovered
            let cardTopOp = flat ? 1.0 : min(0.99, (isDark ? (activeHover ? 0.97 : 0.92) : (activeHover ? 0.99 : 0.95)) * cardFactor)
            let cardBotOp = flat ? 1.0 : min(0.98, (isDark ? (activeHover ? 0.94 : 0.88) : (activeHover ? 0.94 : 0.88)) * cardFactor)
            let hoverCrown = isObsidianGold && activeHover
                ? Color(red: 0.165, green: 0.173, blue: 0.196)
                : stoneCardSpec.crown
            let hoverBody = isObsidianGold && activeHover
                ? Color(red: 0.133, green: 0.141, blue: 0.161)
                : stoneCardSpec.body
            let cardGradient = LinearGradient(
                colors: selected
                    ? [
                        softSpec.crown.opacity(flat ? 1.0 : 0.96),
                        softSpec.body.opacity(flat ? (isDark ? 0.92 : 0.45) : (isDark ? 0.86 : 0.36))
                    ]
                    : [
                        hoverCrown.opacity(cardTopOp),
                        hoverBody.opacity(cardBotOp)
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            content
                .background {
                    // Single analytic shadow directly on the filled shape (zero `.shadow(.inner)`
                    // and zero offscreen `ZStack` shadow rasterization while scrolling dense grids).
                    ZStack {
                        shape.fill(cardGradient)
                            .shadow(
                                color: (selected ? accentSpec.castShadow : (isDark ? Color.black : deepColor))
                                    .opacity(flat ? (isDark ? 0.28 : 0.08) : (selected ? (isDark ? 0.42 : 0.26) : (activeHover ? (isDark ? 0.38 : 0.18) : (isDark ? 0.28 : 0.12)))),
                                radius: 6.5,
                                y: 3.0
                            )

                        if !flat && (selected || (isObsidianGold && activeHover)) {
                            shape.fill(
                                RadialGradient(
                                    colors: [
                                        softSpec.caustic.opacity(selected ? (isDark ? 0.28 : 0.45) : 0.11),
                                        .clear
                                    ],
                                    center: UnitPoint(x: 0.5, y: 1.0),
                                    startRadius: 2,
                                    endRadius: 115
                                )
                            )
                        }
                    }
                }
                .overlay {
                    ZStack {
                        bevelStroke(shape: shape, highlighted: selected, activeHover: activeHover, isDark: isDark, highContrast: hc, isObsidianGold: isObsidianGold, accentSpec: accentSpec)
                        if showFiligree {
                            JadeFiligreeCanvas(
                                tier: .card,
                                radius: resolvedRadius,
                                selected: selected,
                                hovered: activeHover,
                                skipTopLeftCornerFlourish: skipTopLeftCornerFiligree,
                                isTitlePlaque: false,
                                allowsCompactInset: false,
                                usesPolishedGold: isObsidianGold,
                                isDark: isDark,
                                flat: flat,
                                spec: accentSpec
                            )
                        }
                    }
                }
                .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: activeHover)
                .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: selected)

        case .inset:
            let isHovered = hovered || envHovered
            let insetGradient = LinearGradient(
                stops: isObsidianGold
                    ? [
                        .init(color: JadeObsidianPalette.tile, location: 0.0),
                        .init(color: JadeObsidianPalette.wellTop, location: 1.0)
                    ]
                    : (flat
                        ? (isDark
                            ? [
                                .init(color: recessedWellColor, location: 0.0),
                                .init(color: celadonMistColor, location: 1.0)
                            ]
                            : [
                                .init(color: pearlColor, location: 0.0),
                                .init(color: milkyColor, location: 1.0)
                            ])
                        : (isDark
                            ? [
                                .init(color: Color.black.opacity(0.36), location: 0.0),
                                .init(color: recessedWellColor.opacity(0.88), location: 0.18),
                                .init(color: celadonMistColor.opacity(0.78), location: 1.0)
                            ]
                            : [
                                .init(color: recessedWellColor.opacity(0.68), location: 0.0),
                                .init(color: recessedWellColor.opacity(0.56), location: 0.22),
                                .init(color: milkyColor.opacity(0.66), location: 1.0)
                            ])),
                startPoint: .top,
                endPoint: .bottom
            )
            let insetOptics = isObsidianGold
                ? JadeObsidianInsetOptics.resolve(
                    surfaceStyle: islandSurfaceStyle,
                    translucency: appearance.surfaceTranslucency,
                    accentMaterial: accentMaterial,
                    hovered: isHovered,
                    selected: selected,
                    flat: flat,
                    highContrast: hc
                )
                : nil
            content
                .background {
                    if isObsidianGold, let insetOptics {
                        let accentRim = accentMaterial == .obsidianGold
                            ? JadeObsidianPalette.champagne
                            : JadeObsidianPalette.accentColor(for: accentMaterial)
                        if flat {
                            shape.fill(isHovered ? JadeObsidianPalette.tileHover : JadeObsidianPalette.tile)
                        } else if islandSurfaceStyle == .pureObsidian {
                            shape.fill(
                                Color(red: 0.072, green: 0.075, blue: 0.086)
                                    .opacity(insetOptics.fillOpacity)
                            )
                        } else if islandSurfaceStyle == .celadonLustre {
                            let celadonGlaze = accentMaterial == .obsidianGold
                                ? Color(red: 108.0 / 255.0, green: 214.0 / 255.0, blue: 178.0 / 255.0)
                                : accentRim
                            shape.fill(
                                LinearGradient(
                                    colors: [
                                        celadonGlaze.opacity(insetOptics.accentGlazeOpacity),
                                        Color(red: 0.055, green: 0.110, blue: 0.095).opacity(insetOptics.fillOpacity)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .background(
                                shape.fill(
                                    Color(red: 0.058, green: 0.095, blue: 0.086)
                                        .opacity(insetOptics.fillOpacity)
                                )
                            )
                        } else {
                            shape.fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.092, green: 0.112, blue: 0.148).opacity(min(0.92, insetOptics.fillOpacity + 0.06)),
                                        Color(red: 0.072, green: 0.092, blue: 0.124).opacity(insetOptics.fillOpacity)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }
                    } else {
                        shape.fill(insetGradient)
                    }
                }
                .overlay {
                    ZStack {
                        if isObsidianGold, let insetOptics {
                            shape.strokeBorder(
                                insetOptics.strokeColor,
                                lineWidth: insetOptics.strokeWidth
                            )
                            if !flat && insetOptics.topSpecularOpacity > 0 {
                                let topTint = islandSurfaceStyle == .celadonLustre
                                    ? (accentMaterial == .obsidianGold
                                        ? Color(red: 144.0 / 255.0, green: 232.0 / 255.0, blue: 200.0 / 255.0)
                                        : JadeObsidianPalette.accentColor(for: accentMaterial))
                                    : Color(red: 0.88, green: 0.94, blue: 1.0)
                                shape.strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            topTint.opacity(insetOptics.topSpecularOpacity),
                                            .clear
                                        ],
                                        startPoint: .top,
                                        endPoint: .center
                                    ),
                                    lineWidth: islandSurfaceStyle == .pureObsidian ? 0.55 : 0.80
                                )
                            }
                        } else {
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: flat
                                        ? [deepColor.opacity(0.35), deepColor.opacity(0.35)]
                                        : (isDark
                                            ? [Color.black.opacity(0.42), .white.opacity(0.14)]
                                            : [deepColor.opacity(0.14), .white.opacity(0.88)]),
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.9
                            )
                            if showFiligree {
                                JadeFiligreeCanvas(
                                    tier: .inset,
                                    radius: resolvedRadius,
                                    selected: selected,
                                    hovered: hovered,
                                    skipTopLeftCornerFlourish: skipTopLeftCornerFiligree,
                                    isTitlePlaque: false,
                                    allowsCompactInset: allowsCompactFiligree,
                                    usesPolishedGold: false,
                                    isDark: isDark,
                                    flat: flat,
                                    spec: accentSpec
                                )
                            }
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
        }
    }

    @ViewBuilder
    private func bevelStroke(
        shape: RoundedRectangle,
        highlighted: Bool,
        activeHover: Bool,
        isDark: Bool,
        highContrast: Bool,
        isObsidianGold: Bool,
        accentSpec: JadeMaterial.OpticalSpec
    ) -> some View {
        let deepColor = JadePalette.resolvedColor(.deep, isDark: isDark, highContrast: highContrast)
        let highlightColor = JadePalette.resolvedColor(.highlight, isDark: isDark, highContrast: highContrast)
        if highlighted {
            shape.strokeBorder(
                LinearGradient(
                    colors: isObsidianGold
                        ? [
                            accentSpec.rimLight.opacity(0.88),
                            accentSpec.caustic.opacity(0.72),
                            accentSpec.rimLight.opacity(0.52)
                        ]
                        : [
                            accentSpec.crown.opacity(0.95),
                            accentSpec.body.opacity(0.90),
                            accentSpec.caustic.opacity(0.82)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isObsidianGold ? 1.25 : 1.6
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            shape.strokeBorder(
                LinearGradient(
                    stops: flat
                        ? (isObsidianGold
                            ? [.init(color: JadeObsidianPalette.flatOpaqueBorder.opacity(0.85), location: 0), .init(color: JadeObsidianPalette.flatOpaqueBorder.opacity(0.85), location: 1)]
                            : [.init(color: deepColor.opacity(0.45), location: 0), .init(color: deepColor.opacity(0.45), location: 1)])
                        : (isObsidianGold
                            ? [
                                .init(color: Color(red: 0.925, green: 0.961, blue: 0.945).opacity(activeHover ? 0.16 : 0.10), location: 0.0),
                                .init(color: Color.white.opacity(activeHover ? 0.08 : 0.045), location: 0.50),
                                .init(color: JadeObsidianPalette.champagne.opacity(activeHover ? 0.16 : 0.07), location: 1.0)
                            ]
                            : (isDark
                                ? [
                                    .init(color: .white.opacity(0.20), location: 0.0),
                                    .init(color: .white.opacity(0.08), location: 0.48),
                                    .init(color: highlightColor.opacity(0.22), location: 0.84),
                                    .init(color: .white.opacity(0.14), location: 1.0)
                                ]
                                : [
                                    .init(color: .white.opacity(0.96), location: 0.0),
                                    .init(color: .white.opacity(0.54), location: 0.48),
                                    .init(color: JadePalette.highlight.opacity(0.42), location: 0.84),
                                    .init(color: .white.opacity(0.84), location: 1.0)
                                ])),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isObsidianGold ? (flat ? 0.95 : 0.75) : 1.0
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Native macOS 26 Liquid Glass + Rounded Jade Bevel

public struct NativeJadeGlass<Surface: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public let shape: Surface
    public var tint: Color?
    public var interactive: Bool
    public var variant: Glass

    public init(
        shape: Surface,
        tint: Color? = JadePalette.pearl.opacity(0.32),
        interactive: Bool = false,
        variant: Glass = .regular
    ) {
        self.shape = shape
        self.tint = tint
        self.interactive = interactive
        self.variant = variant
    }

    private var flat: Bool {
        forceOpaqueFallback
            || reduceTransparency
            || contrast == .increased
    }

    public func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        if flat {
            content
                .background(JadePalette.milky, in: shape)
                .overlay {
                    shape.strokeBorder(JadePalette.deep.opacity(0.45), lineWidth: 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        } else {
            let base = tint.map { variant.tint($0) } ?? variant
            let finish = interactive ? base.interactive() : base
            content
                .glassEffect(finish, in: shape)
                .overlay {
                    shape.strokeBorder(.white.opacity(isDark ? 0.18 : 0.72), lineWidth: 0.9)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        }
    }
}

// MARK: - Tactile Press & Hover Button Style

public struct JadePressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    public var scale: CGFloat

    public init(scale: CGFloat = 0.972) {
        self.scale = scale
    }

    public func makeBody(configuration: Configuration) -> some View {
        let shouldScale = configuration.isPressed && isEnabled && !reduceMotion
        let shouldDim = configuration.isPressed && isEnabled && reduceMotion
        configuration.label
            .scaleEffect(shouldScale ? scale : 1.0)
            .brightness(configuration.isPressed && isEnabled ? -0.02 : 0)
            .opacity(isEnabled ? (shouldDim ? 0.86 : 1.0) : 0.48)
            .animation(
                JadeMotion.resolve(
                    configuration.isPressed
                        ? .timingCurve(0.23, 1.0, 0.32, 1.0, duration: 0.11)
                        : JadeMotion.interactive,
                    reduceMotion: reduceMotion
                ),
                value: configuration.isPressed
            )
    }
}

// MARK: - Custom Jade Keyboard Focus Ring (System Focus Indicator under Increase Contrast)

/// Suppresses the default macOS focus halo on custom-framed inputs/controls and draws either:
/// - Standard contrast: refined Liquid Celadon Jade focus ring matching the control's exact shape.
/// - Increase Contrast (`contrast == .increased` or `accessibilityDisplayShouldIncreaseContrast`):
///   crisp `2.5 pt` `NSColor.keyboardFocusIndicatorColor` border with zero diffused shadow (`P2-21`).
public struct JadeFocusRingModifier<Surface: InsettableShape>: ViewModifier {
    public struct ResolvedParameters: Sendable, Equatable {
        public let usesSystemFocusIndicator: Bool
        public let lineWidth: CGFloat
        public let shadowRadius: CGFloat
    }

    public static func resolvedParameters(highContrast: Bool) -> ResolvedParameters {
        ResolvedParameters(
            usesSystemFocusIndicator: highContrast,
            lineWidth: highContrast ? 2.5 : 1.8,
            shadowRadius: highContrast ? 0 : 3.5
        )
    }

    /// Minimum symmetric bleed (`pt`) a clipping `ScrollView` needs around its inner content
    /// (paired with equal negative outer padding on the `ScrollView`) so focused controls keep
    /// their entire focus stroke and soft halo unclipped on all four edges.
    public static func scrollViewportBleed(outset: CGFloat = 2) -> CGFloat {
        let standard = resolvedParameters(highContrast: false)
        let highContrast = resolvedParameters(highContrast: true)
        let halo = max(standard.shadowRadius, highContrast.lineWidth)
        return ceil(outset + halo + 1)
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let isFocused: Bool
    public let shape: Surface
    public var outset: CGFloat = 2

    public init(isFocused: Bool, shape: Surface, outset: CGFloat = 2) {
        self.isFocused = isFocused
        self.shape = shape
        self.outset = outset
    }

    public func body(content: Content) -> some View {
        let highContrast = contrast == .increased
        let params = Self.resolvedParameters(highContrast: highContrast)
        let ringColor: Color = {
            if params.usesSystemFocusIndicator {
                return Color(nsColor: .keyboardFocusIndicatorColor)
            }
            if surfacePalette == .obsidianGold {
                let focusTint = accentMaterial == .obsidianGold
                    ? JadeObsidianPalette.champagne
                    : JadeObsidianPalette.accentColor(for: accentMaterial)
                return focusTint.opacity(0.94)
            }
            if colorScheme == .dark {
                return accentMaterial.resolvedSpec(for: .dark).caustic.opacity(0.95)
            }
            return accentMaterial.spec.body.opacity(0.92)
        }()
        let glowColor: Color = {
            if params.usesSystemFocusIndicator {
                return .clear
            }
            if surfacePalette == .obsidianGold {
                let focusTint = accentMaterial == .obsidianGold
                    ? JadeObsidianPalette.champagne
                    : JadeObsidianPalette.accentColor(for: accentMaterial)
                return focusTint.opacity(0.22)
            }
            return ringColor.opacity(colorScheme == .dark ? 0.34 : 0.28)
        }()
        content
            .focusEffectDisabled()
            .overlay {
                if isFocused {
                    shape
                        .strokeBorder(ringColor, lineWidth: params.lineWidth)
                        .shadow(
                            color: glowColor,
                            radius: params.shadowRadius
                        )
                        .padding(outset > 0 ? -outset : 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isFocused)
    }
}

/// Eager equal-width multi-column grid layout replacing `LazyVGrid` on bounded pages/lists
/// (<= 200 items) so macOS 26 scrolling never instantiates cells synchronously mid-frame.
public struct JadeUniformGridLayout: Layout {
    public enum Columns: Sendable, Equatable {
        case fixed(Int)
        case adaptive(minWidth: CGFloat)
    }

    public var columns: Columns
    public var columnSpacing: CGFloat
    public var rowSpacing: CGFloat

    public init(
        _ columns: Columns,
        columnSpacing: CGFloat = 10,
        rowSpacing: CGFloat = 10
    ) {
        self.columns = columns
        self.columnSpacing = columnSpacing
        self.rowSpacing = rowSpacing
    }

    private func metrics(for availableWidth: CGFloat) -> (count: Int, itemWidth: CGFloat) {
        switch columns {
        case .fixed(let fixedCount):
            let count = max(1, fixedCount)
            let width = availableWidth.isFinite && availableWidth > 0 ? availableWidth : CGFloat(count) * 120
            let itemWidth = max(1, (width - CGFloat(count - 1) * columnSpacing) / CGFloat(count))
            return (count, itemWidth)
        case .adaptive(let minWidth):
            let clampedMin = max(1, minWidth)
            let width = availableWidth.isFinite && availableWidth > 0 ? availableWidth : clampedMin
            let count = max(1, Int(floor((width + columnSpacing) / (clampedMin + columnSpacing))))
            let itemWidth = max(1, (width - CGFloat(count - 1) * columnSpacing) / CGFloat(count))
            return (count, itemWidth)
        }
    }

    public struct Cache {
        var measuredWidth: CGFloat = -1
        var subviewCount: Int = 0
        var columnCount: Int = 1
        var itemWidth: CGFloat = 1
        var rowHeights: [CGFloat] = []
        var totalHeight: CGFloat = 0
    }

    public func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    public func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.measuredWidth = -1
        cache.subviewCount = 0
        cache.rowHeights.removeAll(keepingCapacity: true)
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard !subviews.isEmpty else { return CGSize(width: proposal.width ?? 0, height: 0) }
        let fallbackWidth: CGFloat = {
            switch columns {
            case .fixed(let count): return CGFloat(max(1, count)) * 140 + CGFloat(max(0, count - 1)) * columnSpacing
            case .adaptive(let minWidth): return minWidth * 4 + columnSpacing * 3
            }
        }()
        let availableWidth = proposal.width ?? fallbackWidth
        if cache.subviewCount == subviews.count,
           abs(cache.measuredWidth - availableWidth) <= 0.5,
           !cache.rowHeights.isEmpty {
            return CGSize(width: availableWidth, height: cache.totalHeight)
        }
        let (columnCount, itemWidth) = metrics(for: availableWidth)
        let itemProposal = ProposedViewSize(width: itemWidth, height: nil)
        var totalHeight: CGFloat = 0
        var rowHeight: CGFloat = 0
        var rowHeights: [CGFloat] = []
        rowHeights.reserveCapacity((subviews.count + columnCount - 1) / columnCount)

        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(itemProposal)
            rowHeight = max(rowHeight, size.height)
            let isRowEnd = (index + 1).isMultiple(of: columnCount) || index == subviews.count - 1
            if isRowEnd {
                rowHeights.append(rowHeight)
                totalHeight += rowHeight
                if index != subviews.count - 1 {
                    totalHeight += rowSpacing
                }
                rowHeight = 0
            }
        }
        cache.measuredWidth = availableWidth
        cache.subviewCount = subviews.count
        cache.columnCount = columnCount
        cache.itemWidth = itemWidth
        cache.rowHeights = rowHeights
        cache.totalHeight = totalHeight
        return CGSize(width: availableWidth, height: totalHeight)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard !subviews.isEmpty else { return }
        let canReuseCache = cache.subviewCount == subviews.count
            && abs(cache.measuredWidth - bounds.width) <= 0.5
            && !cache.rowHeights.isEmpty
        let columnCount: Int
        let itemWidth: CGFloat
        if canReuseCache {
            columnCount = cache.columnCount
            itemWidth = cache.itemWidth
        } else {
            (columnCount, itemWidth) = metrics(for: bounds.width)
        }
        let itemProposal = ProposedViewSize(width: itemWidth, height: nil)
        var y = bounds.minY
        var rowStart = 0
        var rowIndex = 0

        while rowStart < subviews.count {
            let rowEnd = min(rowStart + columnCount, subviews.count)
            let rowHeight: CGFloat
            if canReuseCache, rowIndex < cache.rowHeights.count {
                rowHeight = cache.rowHeights[rowIndex]
            } else {
                var measured: CGFloat = 0
                for idx in rowStart..<rowEnd {
                    measured = max(measured, subviews[idx].sizeThatFits(itemProposal).height)
                }
                rowHeight = measured
            }
            for idx in rowStart..<rowEnd {
                let col = idx - rowStart
                let x = bounds.minX + CGFloat(col) * (itemWidth + columnSpacing)
                subviews[idx].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: itemProposal
                )
            }
            y += rowHeight + rowSpacing
            rowStart = rowEnd
            rowIndex += 1
        }
    }
}

// MARK: - Song-Dynasty Celadon Filigree Surface Border (`宋式青玉嵌丝边饰`)

/// Tier- and geometry-aware vector filigree motif etched directly onto `.floatingGlass`, `.shell`,
/// `.card`, and sizable `.inset` surfaces: double jade hairline, corner scroll arcs with inset
/// jade diamond pins, top/bottom endless-weave knots (`盘长织结`), and mid-edge vertical weave nodes.
public struct JadeFiligreeBorder: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public let tier: JadeSurfaceTier
    public let radius: CGFloat
    public var selected: Bool = false
    public var hovered: Bool = false
    public var skipTopLeftCornerFlourish: Bool = false
    public var isTitlePlaque: Bool = false
    public var allowsCompactInset: Bool = false
    public var usesPolishedGold: Bool = false

    public init(
        tier: JadeSurfaceTier,
        radius: CGFloat,
        selected: Bool = false,
        hovered: Bool = false,
        skipTopLeftCornerFlourish: Bool = false,
        isTitlePlaque: Bool = false,
        allowsCompactInset: Bool = false,
        usesPolishedGold: Bool = false
    ) {
        self.tier = tier
        self.radius = radius
        self.selected = selected
        self.hovered = hovered
        self.skipTopLeftCornerFlourish = skipTopLeftCornerFlourish
        self.isTitlePlaque = isTitlePlaque
        self.allowsCompactInset = allowsCompactInset
        self.usesPolishedGold = usesPolishedGold
    }

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    public var body: some View {
        let spec = usesPolishedGold
            ? JadeMaterial.obsidianGold.resolvedSoftSelectionSpec(for: .dark)
            : accentMaterial.resolvedSpec(for: colorScheme)
        JadeFiligreeCanvas(
            tier: tier,
            radius: radius,
            selected: selected,
            hovered: hovered,
            skipTopLeftCornerFlourish: skipTopLeftCornerFlourish,
            isTitlePlaque: isTitlePlaque,
            allowsCompactInset: allowsCompactInset,
            usesPolishedGold: usesPolishedGold,
            isDark: colorScheme == .dark,
            flat: flat,
            spec: spec
        )
    }
}

/// Environment-free vector filigree canvas so `.jadeSurface` avoids 5 redundant `@Environment`
/// attribute-graph edges per card/inset and batches corner arcs & diamond beads into unified paths.
private struct JadeFiligreeCanvas: View {
    let tier: JadeSurfaceTier
    let radius: CGFloat
    let selected: Bool
    let hovered: Bool
    let skipTopLeftCornerFlourish: Bool
    let isTitlePlaque: Bool
    let allowsCompactInset: Bool
    let usesPolishedGold: Bool
    let isDark: Bool
    let flat: Bool
    let spec: JadeMaterial.OpticalSpec

    var body: some View {
        let polishedGold = usesPolishedGold
        let deepInk = polishedGold ? JadeObsidianPalette.burnishedGold : (isDark ? spec.caustic : spec.deepEdge)
        let midJade = polishedGold ? JadeObsidianPalette.champagne : (isDark ? spec.crown : spec.body)
        let crownJade = polishedGold ? JadeObsidianPalette.champagneBright : (isDark ? spec.rimLight : spec.crown)
        let knotInteriorFill: Color = polishedGold
            ? JadeObsidianPalette.wellBottom.opacity(0.88)
            : (isDark ? spec.deepEdge.opacity(0.76) : Color.white.opacity(0.62))
        let cornerRadius = radius
        let activeTier = tier
        let isSelected = selected
        let isHovered = hovered
        let skipTopLeft = skipTopLeftCornerFlourish
        let isFlat = flat
        let compactPlaque = isTitlePlaque
        let compactInset = allowsCompactInset

        Canvas { ctx, size in
            let w = size.width
            let h = size.height

            // Compact inset wells (`JadeTextField`, `JadeSegmentedControl`, `JadeIconGroup`) stay crisp without filigree.
            if compactPlaque {
                guard w >= 34, h >= 18 else { return }
            } else if activeTier == .inset && !compactInset {
                guard w >= 150, h >= 104 else { return }
            } else {
                guard w >= 68, h >= 44 else { return }
            }

            let inset: CGFloat = if compactPlaque { 2.5 } else {
                switch activeTier {
                case .floatingGlass: min(w, h) >= 56 ? 4.5 : 3.0
                case .shell: 4.0
                case .card: 3.2
                case .inset: 3.5
                }
            }
            let innerRect = CGRect(x: inset, y: inset, width: w - inset * 2, height: h - inset * 2)
            guard innerRect.width > 16, innerRect.height > 16 else { return }
            let innerR = max(5, cornerRadius - inset)

            // Reduce Transparency / Increased Contrast: quiet crisp inner hairline.
            if isFlat {
                if compactPlaque || (polishedGold && compactInset) || activeTier == .floatingGlass || activeTier == .shell {
                    let framePath = Path(roundedRect: innerRect, cornerRadius: innerR, style: .continuous)
                    ctx.stroke(framePath, with: .color(deepInk.opacity(polishedGold ? 0.44 : 0.24)), style: StrokeStyle(lineWidth: 0.82))
                }
                return
            }

            let emphasisBoost: Double = isSelected ? 1.45 : (isHovered ? 1.20 : 1.0)
            let edgeOpacity: Double = if compactPlaque { polishedGold ? 0.46 : 0.42 } else {
                switch activeTier {
                case .floatingGlass: polishedGold ? 0.36 : 0.28
                case .shell: polishedGold ? 0.30 : 0.22
                case .card: polishedGold ? min(0.44, 0.28 * emphasisBoost) : min(0.38, 0.19 * emphasisBoost)
                case .inset: polishedGold ? min(0.42, (compactInset ? 0.32 : 0.24) * emphasisBoost) : 0.16
                }
            }
            let midOpacity: Double = if compactPlaque { polishedGold ? 0.22 : 0.20 } else {
                switch activeTier {
                case .floatingGlass: polishedGold ? 0.13 : 0.09
                case .shell: polishedGold ? 0.10 : 0.07
                case .card: polishedGold ? min(0.18, 0.095 * emphasisBoost) : min(0.16, 0.065 * emphasisBoost)
                case .inset: polishedGold ? min(0.16, (compactInset ? 0.11 : 0.075) * emphasisBoost) : 0.05
                }
            }
            let lineWidth: CGFloat = switch activeTier {
            case .floatingGlass: 0.80
            case .shell: 0.75
            case .card: isSelected ? 0.80 : 0.70
            case .inset: 0.65
            }

            // 1. Etched inner celadon filigree hairline tracing the rounded perimeter
            let framePath = Path(roundedRect: innerRect, cornerRadius: innerR, style: .continuous)
            ctx.stroke(
                framePath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: midJade.opacity(edgeOpacity), location: 0.0),
                        .init(color: deepInk.opacity(midOpacity * 1.35), location: 0.22),
                        .init(color: deepInk.opacity(midOpacity), location: 0.50),
                        .init(color: deepInk.opacity(midOpacity * 1.45), location: 0.78),
                        .init(color: midJade.opacity(edgeOpacity * 1.05), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: w, y: h)
                ),
                style: StrokeStyle(lineWidth: lineWidth)
            )

            // 2. Four-corner filigree double-arc + inset jade diamond pin
            let cornerGap: CGFloat = switch activeTier {
            case .floatingGlass: 3.5
            case .shell: 3.2
            case .card: 2.8
            case .inset: 2.8
            }
            let cornerOffset = inset + cornerGap
            let cornerR = max(5, cornerRadius - cornerOffset)
            let showCorners: Bool = switch activeTier {
            case .floatingGlass: w >= 88 && h >= 50
            case .shell: w >= 110 && h >= 72
            case .card: w >= 96 && h >= 52
            case .inset: (polishedGold && compactInset) || (w >= 160 && h >= 110)
            }

            if showCorners {
                let arcOpacity: Double = switch activeTier {
                case .floatingGlass: polishedGold ? 0.40 : 0.34
                case .shell: polishedGold ? 0.34 : 0.26
                case .card: polishedGold ? min(0.48, 0.32 * emphasisBoost) : min(0.42, 0.24 * emphasisBoost)
                case .inset: polishedGold ? min(0.48, 0.38 * emphasisBoost) : 0.18
                }
                let beadRadius: CGFloat = switch activeTier {
                case .floatingGlass: 1.65
                case .shell: 1.45
                case .card: 1.30
                case .inset: 1.15
                }
                let arcStyle = StrokeStyle(lineWidth: activeTier == .floatingGlass ? 0.95 : 0.80, lineCap: .round)

                var arcsPath = Path()
                var beadsPath = Path()
                let drawBeads = activeTier != .inset || polishedGold
                let midDist = cornerR + cornerGap * 0.5

                func addCornerFlourish(cx: CGFloat, cy: CGFloat, startDeg: Double, endDeg: Double, diagX: CGFloat, diagY: CGFloat) {
                    arcsPath.addArc(
                        center: CGPoint(x: cx, y: cy),
                        radius: cornerR,
                        startAngle: .degrees(startDeg),
                        endAngle: .degrees(endDeg),
                        clockwise: false
                    )
                    guard drawBeads else { return }
                    let bx = cx + diagX * midDist * 0.7071
                    let by = cy + diagY * midDist * 0.7071
                    beadsPath.move(to: CGPoint(x: bx, y: by - beadRadius))
                    beadsPath.addLine(to: CGPoint(x: bx + beadRadius, y: by))
                    beadsPath.addLine(to: CGPoint(x: bx, y: by + beadRadius))
                    beadsPath.addLine(to: CGPoint(x: bx - beadRadius, y: by))
                    beadsPath.closeSubpath()
                }

                if !skipTopLeft {
                    addCornerFlourish(cx: cornerOffset + cornerR, cy: cornerOffset + cornerR, startDeg: 186, endDeg: 264, diagX: -1, diagY: -1)
                }
                addCornerFlourish(cx: w - cornerOffset - cornerR, cy: cornerOffset + cornerR, startDeg: 276, endDeg: 354, diagX: 1, diagY: -1)
                addCornerFlourish(cx: w - cornerOffset - cornerR, cy: h - cornerOffset - cornerR, startDeg: 6, endDeg: 84, diagX: 1, diagY: 1)
                addCornerFlourish(cx: cornerOffset + cornerR, cy: h - cornerOffset - cornerR, startDeg: 96, endDeg: 174, diagX: -1, diagY: 1)

                ctx.stroke(arcsPath, with: .color(midJade.opacity(arcOpacity)), style: arcStyle)
                if drawBeads {
                    ctx.fill(beadsPath, with: .color(crownJade.opacity(min(0.72, arcOpacity * 1.24))))
                }
            }

            // 3. Top-center & Bottom-center Endless-Weave Finials (`盘长织结印`)
            let showHorizontalKnots: Bool = if compactPlaque { w >= 58 } else {
                switch activeTier {
                case .floatingGlass: w >= 124 && h >= 44
                case .shell: w >= 156 && h >= 116
                case .card: w >= 184 && h >= 104
                case .inset: compactInset && w >= 184 && h >= 88
                }
            }

            if showHorizontalKnots {
                let knotHalfW: CGFloat = compactPlaque ? 5.8 : (activeTier == .inset ? 7.6 : (activeTier == .card ? 8.8 : 10.5))
                let knotHalfH: CGFloat = compactPlaque ? 1.65 : (activeTier == .inset ? 2.0 : (activeTier == .card ? 2.3 : 2.8))
                let knotOpacity: Double = if compactPlaque { 0.63 } else {
                    switch activeTier {
                    case .floatingGlass: polishedGold ? 0.50 : 0.44
                    case .shell: polishedGold ? 0.42 : 0.34
                    case .card: polishedGold ? min(0.54, 0.38 * emphasisBoost) : min(0.46, 0.30 * emphasisBoost)
                    case .inset: min(0.48, 0.36 * emphasisBoost)
                    }
                }
                let wingStart = knotHalfW + 9.0
                let wingEnd = min(w * 0.24, knotHalfW + 21.0)

                func drawHorizontalWeaveKnot(y: CGFloat) {
                    let mx = w / 2
                    var outer = Path()
                    outer.move(to: CGPoint(x: mx - knotHalfW, y: y))
                    outer.addLine(to: CGPoint(x: mx, y: y - knotHalfH))
                    outer.addLine(to: CGPoint(x: mx + knotHalfW, y: y))
                    outer.addLine(to: CGPoint(x: mx, y: y + knotHalfH))
                    outer.closeSubpath()
                    ctx.fill(outer, with: .color(knotInteriorFill))
                    ctx.stroke(outer, with: .color(midJade.opacity(knotOpacity)), style: StrokeStyle(lineWidth: 0.85, lineJoin: .round))

                    var core = Path()
                    let cw = knotHalfW * 0.28
                    let ch = knotHalfH * 0.48
                    core.move(to: CGPoint(x: mx - cw, y: y))
                    core.addLine(to: CGPoint(x: mx, y: y - ch))
                    core.addLine(to: CGPoint(x: mx + cw, y: y))
                    core.addLine(to: CGPoint(x: mx, y: y + ch))
                    core.closeSubpath()
                    ctx.fill(core, with: .color(crownJade.opacity(min(0.85, knotOpacity * 1.18))))

                    let beadOffset = knotHalfW + 4.8
                    let beadR: CGFloat = compactPlaque ? 0.8 : (activeTier == .card || activeTier == .inset ? 1.0 : 1.18)
                    for dir in [-1.0, 1.0] {
                        let bx = mx + CGFloat(dir) * beadOffset
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: bx - beadR, y: y - beadR, width: beadR * 2, height: beadR * 2)),
                            with: .color(midJade.opacity(knotOpacity * 0.86))
                        )
                        if wingEnd > wingStart + 3 {
                            var wing = Path()
                            wing.move(to: CGPoint(x: mx + CGFloat(dir) * wingStart, y: y))
                            wing.addLine(to: CGPoint(x: mx + CGFloat(dir) * wingEnd, y: y))
                            ctx.stroke(wing, with: .color(crownJade.opacity(knotOpacity * 0.80)), style: StrokeStyle(lineWidth: 0.85, lineCap: .round))
                        }
                    }
                }
                drawHorizontalWeaveKnot(y: inset)
                drawHorizontalWeaveKnot(y: h - inset)
            }

            // 4. Left & Right Mid-Edge Vertical Warp-Weft Nodes (`左右织纬菱节`)
            let showVerticalNodes: Bool = switch activeTier {
            case .floatingGlass: h >= 220
            case .shell: h >= 260
            case .card: h >= 240
            case .inset: compactInset && h >= 220
            }

            if showVerticalNodes {
                let nodeOpacity: Double = switch activeTier {
                case .floatingGlass: polishedGold ? 0.44 : 0.40
                case .shell: polishedGold ? 0.36 : 0.30
                case .card: polishedGold ? min(0.48, 0.34 * emphasisBoost) : min(0.42, 0.28 * emphasisBoost)
                case .inset: min(0.42, 0.32 * emphasisBoost)
                }
                func drawVerticalWeaveNode(x: CGFloat) {
                    let my = h / 2
                    var diamond = Path()
                    diamond.move(to: CGPoint(x: x, y: my - 7.8))
                    diamond.addLine(to: CGPoint(x: x + 2.3, y: my))
                    diamond.addLine(to: CGPoint(x: x, y: my + 7.8))
                    diamond.addLine(to: CGPoint(x: x - 2.3, y: my))
                    diamond.closeSubpath()
                    ctx.fill(diamond, with: .color(knotInteriorFill))
                    ctx.stroke(diamond, with: .color(midJade.opacity(nodeOpacity)), style: StrokeStyle(lineWidth: 0.82, lineJoin: .round))

                    ctx.fill(
                        Path(ellipseIn: CGRect(x: x - 1.05, y: my - 1.05, width: 2.1, height: 2.1)),
                        with: .color(crownJade.opacity(min(0.85, nodeOpacity * 1.18)))
                    )
                    for dir in [-1.0, 1.0] {
                        let by = my + CGFloat(dir) * 12.4
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: x - 1.0, y: by - 1.0, width: 2.0, height: 2.0)),
                            with: .color(midJade.opacity(nodeOpacity * 0.80))
                        )
                    }
                }
                drawVerticalWeaveNode(x: inset)
                drawVerticalWeaveNode(x: w - inset)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The same title treatment for asset windows, inspectors and hanging cards.
public struct JadeAssetTitlePlaque: View {
    public enum Size {
        case compact
        case standard
    }

    @Environment(\.jadeAppearance) private var appearance
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeTypography) private var typography

    public let title: String
    public var size: Size = .standard
    public var maxWidth: CGFloat? = nil

    public init(title: String, size: Size = .standard, maxWidth: CGFloat? = nil) {
        self.title = title
        self.size = size
        self.maxWidth = maxWidth
    }

    public var body: some View {
        let radius: CGFloat = size == .compact ? 7 : 9
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let isObsidianGold = surfacePalette == .obsidianGold

        Text(title)
            .font((size == .compact ? typography.micro : typography.control).weight(.semibold))
            .foregroundStyle(isObsidianGold ? JadeObsidianPalette.primaryInk : JadePalette.ink)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, size == .compact ? 9 : 14)
            .padding(.vertical, size == .compact ? 3 : 6)
            .frame(maxWidth: maxWidth)
            .background {
                if isObsidianGold {
                    shape.fill(
                        LinearGradient(
                            colors: [
                                JadeObsidianPalette.controlBody,
                                JadeObsidianPalette.wellBottom
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                } else {
                    shape.fill(JadePalette.pearl)
                }
            }
            .overlay {
                ZStack {
                    if isObsidianGold {
                        shape.strokeBorder(JadeObsidianPalette.champagne.opacity(0.48), lineWidth: 0.85)
                        if appearance.showsFiligree {
                            JadeFiligreeBorder(tier: .inset, radius: radius, isTitlePlaque: true, usesPolishedGold: true)
                        }
                    } else {
                        shape.strokeBorder(JadePalette.secondaryInk.opacity(colorScheme == .dark ? 0.48 : 0.32), lineWidth: 0.8)
                        if appearance.showsFiligree {
                            JadeFiligreeBorder(tier: .inset, radius: radius, isTitlePlaque: true)
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

// MARK: - View Extensions

extension View {
    public func jadeFocusRing<Surface: InsettableShape>(
        _ isFocused: Bool,
        in shape: Surface,
        outset: CGFloat = 2
    ) -> some View {
        modifier(JadeFocusRingModifier(isFocused: isFocused, shape: shape, outset: outset))
    }

    public func jadeSurface(
        _ tier: JadeSurfaceTier,
        radius: CGFloat = 19,
        selected: Bool = false,
        hovered: Bool = false,
        filigree: Bool = true,
        skipTopLeftCornerFiligree: Bool = false,
        allowsCompactFiligree: Bool = false
    ) -> some View {
        modifier(
            JadeSurfaceModifier(
                tier: tier,
                radius: radius,
                selected: selected,
                hovered: hovered,
                filigree: filigree,
                skipTopLeftCornerFiligree: skipTopLeftCornerFiligree,
                allowsCompactFiligree: allowsCompactFiligree
            )
        )
    }

    public func jadeObsidianWell(
        radius: CGFloat = 11,
        tint: Color? = nil,
        highlighted: Bool = false
    ) -> some View {
        modifier(JadeObsidianWellModifier(radius: radius, tint: tint, highlighted: highlighted))
    }

    public func jadePanel(radius: CGFloat = 19, strong: Bool = false, selected: Bool = false) -> some View {
        modifier(
            JadeSurfaceModifier(
                tier: strong ? .card : .shell,
                radius: radius,
                selected: selected,
                hovered: false,
                filigree: true,
                skipTopLeftCornerFiligree: false,
                allowsCompactFiligree: false
            )
        )
    }

    public func nativeJadeGlass<Surface: InsettableShape>(
        in shape: Surface,
        tint: Color? = JadePalette.pearl.opacity(0.30),
        interactive: Bool = false,
        variant: Glass = .regular
    ) -> some View {
        modifier(NativeJadeGlass(shape: shape, tint: tint, interactive: interactive, variant: variant))
    }
}
