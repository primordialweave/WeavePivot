import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - 3D Cabochon Sculpted Jade Stone Surface

/// Renders a plump, rounded, translucent 3D polished jade stone (`蛋面玉石 / 雕玉`)
/// for any `JadeMaterial` and `InsettableShape`.
///
/// Five optical layers give authentic stone roundness & depth:
/// 1. Pillowed stone volume gradient with pure-GPU multi-stop top-lip light & bottom belly roll-off
/// 2. Lower subsurface caustic glow pool (light refracting through translucent jade)
/// 3. Softly blurred inset cabochon specular crown (wet-polished rounded bevel sheen)
/// 4. Delicate directional rim catch-light
/// 5. Grounded contact shadow + colored transmitted caustic shadow
public struct JadeStoneSurface<Surface: InsettableShape>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public let shape: Surface
    private let materialSource: JadeMaterial?
    private let explicitSpec: JadeMaterial.OpticalSpec?
    public var hovered = false
    public var pressed = false
    public var elevation: CGFloat = 1.0

    public init(
        shape: Surface,
        material: JadeMaterial,
        hovered: Bool = false,
        pressed: Bool = false,
        elevation: CGFloat = 1.0
    ) {
        self.shape = shape
        self.materialSource = material
        self.explicitSpec = nil
        self.hovered = hovered
        self.pressed = pressed
        self.elevation = elevation
    }

    public init(
        shape: Surface,
        spec: JadeMaterial.OpticalSpec,
        hovered: Bool = false,
        pressed: Bool = false,
        elevation: CGFloat = 1.0
    ) {
        self.shape = shape
        self.materialSource = nil
        self.explicitSpec = spec
        self.hovered = hovered
        self.pressed = pressed
        self.elevation = elevation
    }

    private var spec: JadeMaterial.OpticalSpec {
        if let materialSource { return materialSource.resolvedSpec(for: colorScheme) }
        return explicitSpec ?? JadeMaterial.muttonFatWhite.resolvedSpec(for: colorScheme)
    }

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    public var body: some View {
        let spec = self.spec
        let flat = self.flat
        let castOpacity = flat ? 0.10 : ((pressed ? 0.15 : (hovered ? 0.36 : 0.25)) * elevation)
        return ZStack {
            // 1. Pillowed 3D jade body rendered with a single-pass 4-stop vertical bevel gradient
            // plus one analytic shape shadow (zero `.shadow(.inner)` / ZStack offscreen Gaussian blurs).
            if flat {
                shape.fill(
                    spec.isLight
                        ? spec.crown.mix(with: spec.body, by: 0.65, in: .perceptual)
                        : spec.body
                )
                .shadow(
                    color: spec.castShadow.opacity(castOpacity),
                    radius: 4.5 * elevation,
                    y: 2.2 * elevation
                )
            } else {
                let topLip = spec.crown.mix(
                    with: spec.rimLight,
                    by: pressed ? 0.14 : (spec.isLight ? 0.36 : 0.26),
                    in: .perceptual
                )
                let lowerBody = spec.isLight
                    ? spec.body.mix(with: spec.deepEdge, by: pressed ? 0.34 : 0.28, in: .perceptual)
                    : spec.body.mix(with: spec.deepEdge, by: pressed ? 0.62 : 0.50, in: .perceptual)
                let bottomBevel = spec.isLight
                    ? spec.body.mix(with: spec.deepEdge, by: 0.44, in: .perceptual)
                    : spec.deepEdge
                shape.fill(
                    LinearGradient(
                        stops: [
                            .init(color: topLip, location: 0.0),
                            .init(color: spec.crown, location: 0.18),
                            .init(color: spec.body, location: 0.58),
                            .init(color: lowerBody, location: 0.88),
                            .init(color: bottomBevel, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(
                    color: spec.castShadow.opacity(castOpacity),
                    radius: 4.5 * elevation,
                    y: 2.2 * elevation
                )
            }

            if !flat {
                // 2. Subsurface caustic glow pool. Fill the stone directly, without a separate clip.
                let causticPeak = spec.isLight ? (hovered ? 0.62 : 0.48) : (hovered ? 0.42 : 0.32)
                shape.fill(
                    EllipticalGradient(
                        stops: [
                            .init(color: spec.caustic.opacity(causticPeak), location: 0.0),
                            .init(color: spec.caustic.opacity(causticPeak * 0.35), location: 0.48),
                            .init(color: .clear, location: 1.0)
                        ],
                        center: UnitPoint(x: 0.5, y: 1.08),
                        startRadiusFraction: 0.02,
                        endRadiusFraction: 0.78
                    )
                )
                .blendMode(spec.isLight ? .normal : .plusLighter)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                // 3. Soft cabochon specular crown (wet-polished rounded bevel sheen, zero offscreen blur)
                let crownPeak = pressed ? spec.luster * 0.48 : spec.luster * 0.84
                shape.fill(
                    EllipticalGradient(
                        stops: [
                            .init(color: .white.opacity(crownPeak), location: 0.0),
                            .init(color: .white.opacity(spec.luster * 0.24), location: 0.52),
                            .init(color: .clear, location: 1.0)
                        ],
                        center: UnitPoint(x: 0.5, y: 0.14),
                        startRadiusFraction: 0.0,
                        endRadiusFraction: 0.54
                    )
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .overlay {
            // 4. Delicate sculpted jade bevel edge catch-light
            shape.strokeBorder(
                LinearGradient(
                    stops: flat
                        ? [
                            .init(color: spec.deepEdge.opacity(0.68), location: 0),
                            .init(color: spec.deepEdge.opacity(0.68), location: 1)
                        ]
                        : [
                            .init(color: spec.rimLight.opacity(spec.isLight ? 0.96 : 0.82), location: 0.0),
                            .init(color: .white.opacity(spec.isLight ? 0.40 : 0.22), location: 0.46),
                            .init(color: spec.caustic.opacity(spec.isLight ? 0.62 : 0.54), location: 1.0)
                        ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: flat ? 1.15 : 0.95
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Convenience Aliases (Connected to Active Accent Jade Material)

/// Prominent 3D cabochon jade gem surface (automatically uses the active `jadeAccentMaterial`,
/// defaulting to 帝王绿翡翠 `.imperialEmerald`).
public struct JadeGemSurface<Surface: InsettableShape>: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial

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
        JadeStoneSurface(
            shape: shape,
            material: material ?? accentMaterial,
            hovered: hovered,
            pressed: pressed,
            elevation: 1.05
        )
    }
}

/// Plump 3D translucent celadon/ice-jade selection lozenge for sidebar, nav rails, and soft segments.
public struct JadeSelectionLozenge: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial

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
        let activeSpec = (material ?? accentMaterial).resolvedSoftSelectionSpec(for: colorScheme)
        JadeStoneSurface(
            shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
            spec: activeSpec,
            hovered: hovered,
            pressed: false,
            elevation: 0.85
        )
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
}

private struct JadeSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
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
        case .inset: return min(20, max(6, scaled))
        }
    }

    func body(content: Content) -> some View {
        let resolvedRadius = effectiveRadius
        let shape = RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
        let isObsidianGold = surfacePalette == .obsidianGold
        let isDark = isObsidianGold || colorScheme == .dark
        let effectiveScheme: ColorScheme = isDark ? .dark : .light
        let accentSpec = accentMaterial.resolvedSpec(for: effectiveScheme)
        let softSpec = accentMaterial.resolvedSoftSelectionSpec(for: effectiveScheme)
        let stoneCardSpec: JadeMaterial.OpticalSpec = isObsidianGold
            ? JadeMaterial.OpticalSpec(
                crown: Color(red: 0.148, green: 0.139, blue: 0.128),
                body: Color(red: 0.098, green: 0.092, blue: 0.086),
                deepEdge: Color(red: 0.036, green: 0.033, blue: 0.031),
                caustic: Color(red: 0.945, green: 0.785, blue: 0.445),
                rimLight: Color(red: 0.985, green: 0.905, blue: 0.695),
                castShadow: .black,
                foreground: Color(red: 0.975, green: 0.945, blue: 0.885),
                luster: 0.44,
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
                : (isDark ? JadePalette.milky.opacity(0.45) : JadePalette.milky.opacity(0.24))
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
                            usesPolishedGold: false,
                            isDark: colorScheme == .dark,
                            flat: flat,
                            spec: accentMaterial.resolvedSpec(for: colorScheme)
                        )
                    }
                }
            if flat {
                glassSurface
                    .shadow(color: (isDark ? Color.black : JadePalette.deep).opacity(isDark ? 0.34 : 0.10), radius: 8, y: 3)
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
                        .init(color: Color(red: 0.122, green: 0.113, blue: 0.103).opacity(topOpacity), location: 0.0),
                        .init(color: Color(red: 0.086, green: 0.081, blue: 0.076).opacity(midOpacity), location: 0.62),
                        .init(color: Color(red: 0.056, green: 0.052, blue: 0.049).opacity(botOpacity), location: 1.0)
                    ]
                    : [
                        .init(color: JadePalette.milky.opacity(topOpacity), location: 0.0),
                        .init(color: JadePalette.pearl.opacity(midOpacity), location: 0.62),
                        .init(color: JadePalette.celadonMist.opacity(botOpacity), location: 1.0)
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            content
                .clipShape(shape)
                .background {
                    shape.fill(shellGradient)
                        .shadow(
                            color: (isDark ? Color.black : JadePalette.deep)
                                .opacity(flat ? (isDark ? 0.30 : 0.08) : (isDark ? 0.44 : 0.14)),
                            radius: 9.5,
                            y: 4.0
                        )
                }
                .overlay {
                    ZStack {
                        bevelStroke(shape: shape, highlighted: false, activeHover: hovered, isDark: isDark, isObsidianGold: isObsidianGold, accentSpec: accentSpec)
                        if showFiligree {
                            JadeFiligreeCanvas(
                                tier: .shell,
                                radius: resolvedRadius,
                                selected: selected,
                                hovered: hovered,
                                skipTopLeftCornerFlourish: skipTopLeftCornerFiligree,
                                isTitlePlaque: false,
                                allowsCompactInset: false,
                                usesPolishedGold: false,
                                isDark: colorScheme == .dark,
                                flat: flat,
                                spec: accentMaterial.resolvedSpec(for: colorScheme)
                            )
                        }
                    }
                }

        case .card:
            let activeHover = hovered || envHovered
            let cardTopOp = flat ? 1.0 : min(0.99, (isDark ? (activeHover ? 0.97 : 0.92) : (activeHover ? 0.99 : 0.95)) * cardFactor)
            let cardBotOp = flat ? 1.0 : min(0.98, (isDark ? (activeHover ? 0.94 : 0.88) : (activeHover ? 0.94 : 0.88)) * cardFactor)
            let hoverCrown = isObsidianGold && activeHover
                ? Color(red: 0.178, green: 0.164, blue: 0.145)
                : stoneCardSpec.crown
            let hoverBody = isObsidianGold && activeHover
                ? Color(red: 0.118, green: 0.110, blue: 0.099)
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
                                color: (selected ? accentSpec.castShadow : (isDark ? Color.black : JadePalette.deep))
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
                        bevelStroke(shape: shape, highlighted: selected, activeHover: activeHover, isDark: isDark, isObsidianGold: isObsidianGold, accentSpec: accentSpec)
                        if showFiligree {
                            JadeFiligreeCanvas(
                                tier: .card,
                                radius: resolvedRadius,
                                selected: selected,
                                hovered: activeHover,
                                skipTopLeftCornerFlourish: skipTopLeftCornerFiligree,
                                isTitlePlaque: false,
                                allowsCompactInset: false,
                                usesPolishedGold: false,
                                isDark: colorScheme == .dark,
                                flat: flat,
                                spec: accentMaterial.resolvedSpec(for: colorScheme)
                            )
                        }
                    }
                }
                .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: activeHover)
                .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: selected)

        case .inset:
            let usesGoldWidgetRim = isObsidianGold && allowsCompactFiligree
            let gold = JadeMaterial.obsidianGold.resolvedSoftSelectionSpec(for: .dark)
            let isEmphasized = selected || hovered || envHovered
            let insetGradient = LinearGradient(
                stops: isObsidianGold
                    ? (flat
                        ? [
                            .init(color: Color(red: 0.060, green: 0.056, blue: 0.053), location: 0.0),
                            .init(color: Color(red: 0.084, green: 0.078, blue: 0.072), location: 1.0)
                        ]
                        : [
                            .init(color: Color(red: 0.042, green: 0.039, blue: 0.036).opacity(0.95), location: 0.0),
                            .init(color: Color(red: 0.056, green: 0.052, blue: 0.049).opacity(0.92), location: 0.20),
                            .init(color: Color(red: 0.082, green: 0.077, blue: 0.071).opacity(0.88), location: 1.0)
                        ])
                    : (flat
                        ? (isDark
                            ? [
                                .init(color: JadePalette.recessedWell, location: 0.0),
                                .init(color: JadePalette.celadonMist, location: 1.0)
                            ]
                            : [
                                .init(color: JadePalette.pearl, location: 0.0),
                                .init(color: JadePalette.milky, location: 1.0)
                            ])
                        : (isDark
                            ? [
                                .init(color: Color.black.opacity(0.36), location: 0.0),
                                .init(color: JadePalette.recessedWell.opacity(0.88), location: 0.18),
                                .init(color: JadePalette.celadonMist.opacity(0.78), location: 1.0)
                            ]
                            : [
                                .init(color: JadePalette.recessedWell.opacity(0.68), location: 0.0),
                                .init(color: JadePalette.recessedWell.opacity(0.56), location: 0.22),
                                .init(color: JadePalette.milky.opacity(0.66), location: 1.0)
                            ])),
                startPoint: .top,
                endPoint: .bottom
            )
            content
                .background {
                    shape.fill(insetGradient)
                }
                .overlay {
                    ZStack {
                        if usesGoldWidgetRim {
                            // The rim keeps small widgets readable independently of the ornament preference.
                            if flat {
                                shape.strokeBorder(gold.crown.opacity(0.84), lineWidth: 1.2)
                            } else {
                                shape.strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            gold.caustic.opacity(isEmphasized ? 0.94 : 0.78),
                                            gold.crown.opacity(isEmphasized ? 0.87 : 0.74),
                                            gold.crown.opacity(isEmphasized ? 0.78 : 0.62)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1.2
                                )
                            }
                        } else {
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: flat
                                        ? (isObsidianGold
                                            ? [Color(red: 0.88, green: 0.72, blue: 0.39).opacity(0.32), Color(red: 0.88, green: 0.72, blue: 0.39).opacity(0.32)]
                                            : [JadePalette.deep.opacity(0.35), JadePalette.deep.opacity(0.35)])
                                        : (isObsidianGold
                                            ? [Color.black.opacity(0.56), Color(red: 0.965, green: 0.845, blue: 0.565).opacity(0.18)]
                                            : (isDark
                                                ? [Color.black.opacity(0.42), .white.opacity(0.14)]
                                                : [JadePalette.deep.opacity(0.14), .white.opacity(0.88)])),
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.9
                            )
                        }
                        if showFiligree {
                            JadeFiligreeCanvas(
                                tier: .inset,
                                radius: resolvedRadius,
                                selected: selected,
                                hovered: hovered,
                                skipTopLeftCornerFlourish: skipTopLeftCornerFiligree,
                                isTitlePlaque: false,
                                allowsCompactInset: allowsCompactFiligree,
                                usesPolishedGold: usesGoldWidgetRim,
                                isDark: colorScheme == .dark,
                                flat: flat,
                                spec: usesGoldWidgetRim ? gold : accentMaterial.resolvedSpec(for: colorScheme)
                            )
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
        isObsidianGold: Bool,
        accentSpec: JadeMaterial.OpticalSpec
    ) -> some View {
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
            let goldChampagne = Color(red: 0.965, green: 0.875, blue: 0.665)
            let goldAntique = Color(red: 0.875, green: 0.720, blue: 0.420)
            shape.strokeBorder(
                LinearGradient(
                    stops: flat
                        ? (isObsidianGold
                            ? [.init(color: goldAntique.opacity(0.40), location: 0), .init(color: goldAntique.opacity(0.40), location: 1)]
                            : [.init(color: JadePalette.deep.opacity(0.45), location: 0), .init(color: JadePalette.deep.opacity(0.45), location: 1)])
                        : (isObsidianGold
                            ? [
                                .init(color: goldChampagne.opacity(activeHover ? 0.36 : 0.22), location: 0.0),
                                .init(color: Color.white.opacity(activeHover ? 0.11 : 0.065), location: 0.48),
                                .init(color: goldAntique.opacity(activeHover ? 0.25 : 0.15), location: 0.84),
                                .init(color: goldChampagne.opacity(activeHover ? 0.22 : 0.13), location: 1.0)
                            ]
                            : (isDark
                                ? [
                                    .init(color: .white.opacity(0.20), location: 0.0),
                                    .init(color: .white.opacity(0.08), location: 0.48),
                                    .init(color: JadePalette.highlight.opacity(0.22), location: 0.84),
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
                lineWidth: 1.0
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
            .jadeCursor(.pointer)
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

    @Environment(\.jadeAccentMaterial) private var accentMaterial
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
        let strokeColor: Color = params.usesSystemFocusIndicator
            ? Color(nsColor: .keyboardFocusIndicatorColor)
            : accentMaterial.spec.body.opacity(0.90)
        content
            .focusEffectDisabled()
            .overlay {
                if isFocused {
                    shape
                        .strokeBorder(strokeColor, lineWidth: params.lineWidth)
                        .shadow(
                            color: params.usesSystemFocusIndicator ? .clear : accentMaterial.spec.body.opacity(0.28),
                            radius: params.shadowRadius
                        )
                        .padding(-outset)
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
struct JadeFiligreeBorder: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    let tier: JadeSurfaceTier
    let radius: CGFloat
    var selected: Bool = false
    var hovered: Bool = false
    var skipTopLeftCornerFlourish: Bool = false
    var isTitlePlaque: Bool = false
    var allowsCompactInset: Bool = false
    var usesPolishedGold: Bool = false

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    var body: some View {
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
        let deepInk = polishedGold ? spec.body : (isDark ? spec.caustic : spec.deepEdge)
        let midJade = polishedGold ? spec.caustic : (isDark ? spec.crown : spec.body)
        let crownJade = polishedGold || isDark ? spec.rimLight : spec.crown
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
                    ctx.stroke(framePath, with: .color(deepInk.opacity(polishedGold ? 0.52 : 0.24)), style: StrokeStyle(lineWidth: 0.85))
                }
                return
            }

            let emphasisBoost: Double = isSelected ? 1.45 : (isHovered ? 1.20 : 1.0)
            let edgeOpacity: Double = if polishedGold { 0.52 } else if compactPlaque { 0.42 } else {
                switch activeTier {
                case .floatingGlass: 0.28
                case .shell: 0.22
                case .card: min(0.38, 0.19 * emphasisBoost)
                case .inset: 0.16
                }
            }
            let midOpacity: Double = if polishedGold { 0.30 } else if compactPlaque { 0.20 } else {
                switch activeTier {
                case .floatingGlass: 0.09
                case .shell: 0.07
                case .card: min(0.16, 0.065 * emphasisBoost)
                case .inset: 0.05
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
                case .floatingGlass: 0.34
                case .shell: 0.26
                case .card: min(0.42, 0.24 * emphasisBoost)
                case .inset: polishedGold ? 0.68 : 0.18
                }
                let beadRadius: CGFloat = switch activeTier {
                case .floatingGlass: 1.65
                case .shell: 1.45
                case .card: 1.30
                case .inset: 1.10
                }
                let arcStyle = StrokeStyle(lineWidth: activeTier == .floatingGlass ? 0.95 : 0.82, lineCap: .round)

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
                    ctx.fill(beadsPath, with: .color(midJade.opacity(arcOpacity * 1.28)))
                }
            }

            // 3. Top-center & Bottom-center Endless-Weave Finials (`盘长织结印`)
            let showHorizontalKnots: Bool = if compactPlaque { w >= 58 } else {
                switch activeTier {
                case .floatingGlass: w >= 124 && h >= 44
                case .shell: w >= 156 && h >= 116
                case .card: w >= 184 && h >= 104
                case .inset: false
                }
            }

            if showHorizontalKnots {
                let knotHalfW: CGFloat = compactPlaque ? 5.8 : (activeTier == .card ? 8.8 : 10.5)
                let knotHalfH: CGFloat = compactPlaque ? 1.65 : (activeTier == .card ? 2.3 : 2.8)
                let knotOpacity: Double = if compactPlaque { 0.63 } else {
                    switch activeTier {
                    case .floatingGlass: 0.44
                    case .shell: 0.34
                    case .card: min(0.46, 0.30 * emphasisBoost)
                    case .inset: 0.0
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
                    ctx.fill(outer, with: .color((polishedGold ? spec.rimLight : .white).opacity(0.62)))
                    ctx.stroke(outer, with: .color(midJade.opacity(knotOpacity)), style: StrokeStyle(lineWidth: 0.85, lineJoin: .round))

                    var core = Path()
                    let cw = knotHalfW * 0.28
                    let ch = knotHalfH * 0.48
                    core.move(to: CGPoint(x: mx - cw, y: y))
                    core.addLine(to: CGPoint(x: mx, y: y - ch))
                    core.addLine(to: CGPoint(x: mx + cw, y: y))
                    core.addLine(to: CGPoint(x: mx, y: y + ch))
                    core.closeSubpath()
                    ctx.fill(core, with: .color(midJade.opacity(knotOpacity * 1.15)))

                    let beadOffset = knotHalfW + 4.8
                    let beadR: CGFloat = compactPlaque ? 0.8 : (activeTier == .card ? 1.0 : 1.18)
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
                            ctx.stroke(wing, with: .color(crownJade.opacity(knotOpacity * 0.82)), style: StrokeStyle(lineWidth: 0.85, lineCap: .round))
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
            case .inset: false
            }

            if showVerticalNodes {
                let nodeOpacity: Double = switch activeTier {
                case .floatingGlass: 0.40
                case .shell: 0.30
                case .card: min(0.42, 0.28 * emphasisBoost)
                case .inset: 0.0
                }
                func drawVerticalWeaveNode(x: CGFloat) {
                    let my = h / 2
                    var diamond = Path()
                    diamond.move(to: CGPoint(x: x, y: my - 7.8))
                    diamond.addLine(to: CGPoint(x: x + 2.3, y: my))
                    diamond.addLine(to: CGPoint(x: x, y: my + 7.8))
                    diamond.addLine(to: CGPoint(x: x - 2.3, y: my))
                    diamond.closeSubpath()
                    ctx.fill(diamond, with: .color(.white.opacity(0.60)))
                    ctx.stroke(diamond, with: .color(midJade.opacity(nodeOpacity)), style: StrokeStyle(lineWidth: 0.82, lineJoin: .round))

                    ctx.fill(
                        Path(ellipseIn: CGRect(x: x - 1.05, y: my - 1.05, width: 2.1, height: 2.1)),
                        with: .color(midJade.opacity(nodeOpacity * 1.15))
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
        let warmGold = Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0)

        Text(title)
            .font((size == .compact ? typography.micro : typography.control).weight(.semibold))
            .foregroundStyle(isObsidianGold ? Color(red: 0.96, green: 0.91, blue: 0.80) : JadePalette.ink)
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
                                Color(red: 0.115, green: 0.108, blue: 0.098),
                                Color(red: 0.072, green: 0.068, blue: 0.064)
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
                        shape.strokeBorder(warmGold.opacity(0.62), lineWidth: 0.85)
                        RoundedRectangle(cornerRadius: max(4, radius - 1.8), style: .continuous)
                            .strokeBorder(warmGold.opacity(0.24), lineWidth: 0.45)
                            .padding(1.8)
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
