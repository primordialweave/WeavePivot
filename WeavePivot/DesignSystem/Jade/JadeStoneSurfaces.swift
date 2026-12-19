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

// MARK: - Authentic 5-Layer 3D Cabochon Obsidian Gold Surface (`3D 蛋面鎏金墨玉`)

/// Genuine 5-layer 3D cabochon gemstone renderer (`JadeStoneSurface`) tuned for Obsidian Gold (`鎏金墨玉`).
/// Shares the exact optical depth grammar of the Workbench's Celadon Jade stones:
/// 5-stop pillowed dome gradient, `.plusLighter` lower subsurface caustic glow pool, wet-polished specular crown,
/// directional bevel catchlight, and grounded cast shadow — dressed in pure velvet obsidian & molten imperial gold.
public struct JadeObsidianSculptedSurface<Surface: InsettableShape>: View {
    public enum Tone: Sendable {
        /// 3D Imperial Gold cabochon (or full 3D semantic jade gemstone when `tint` is e.g. `.imperialEmerald`).
        case prominent
        /// 3D Gold-Infused Translucent Obsidian cabochon with warm subsurface caustic glow.
        case soft
        /// 3D Polished Black Nephrite cabochon (Obsidian mirror twin of `.muttonFatWhite`).
        case regular
        /// Clean rest state that materializes a 3D polished obsidian-gold cabochon on hover.
        case quiet
        /// 3D Cinnabar Red Jade cabochon (`朱砂红玉`).
        case destructive
    }

    public let shape: Surface
    public let tone: Tone
    public var tint: JadeMaterial? = nil
    public var hovered: Bool = false
    public var pressed: Bool = false
    public var elevation: CGFloat = 0.88

    public init(
        shape: Surface,
        tone: Tone,
        tint: JadeMaterial? = nil,
        hovered: Bool = false,
        pressed: Bool = false,
        elevation: CGFloat = 0.88
    ) {
        self.shape = shape
        self.tone = tone
        self.tint = tint
        self.hovered = hovered
        self.pressed = pressed
        self.elevation = elevation
    }

    private var resolvedTintMaterial: JadeMaterial? {
        guard let tint, tint != .obsidianGold, tint != .muttonFatWhite, tint != .obsidianInk else {
            return nil
        }
        return tint
    }

    /// Optimal foreground ink paired with this 3D gemstone tone & semantic tint for WCAG AA+ contrast.
    public static func foregroundColor(
        for tone: Tone,
        tint: JadeMaterial? = nil,
        hovered: Bool = false
    ) -> Color {
        let semantic: JadeMaterial? = {
            guard let tint, tint != .obsidianGold, tint != .muttonFatWhite, tint != .obsidianInk else {
                return nil
            }
            return tint
        }()
        switch tone {
        case .prominent:
            if let semantic {
                return semantic.resolvedSpec(for: .dark).foreground
            }
            return JadeObsidianPalette.obsidianGlyph
        case .soft:
            if let semantic {
                return semantic.resolvedSoftSelectionSpec(for: .dark).foreground
            }
            return JadeObsidianPalette.champagneBright
        case .regular:
            return hovered ? JadeObsidianPalette.champagneBright : JadeObsidianPalette.primaryInk
        case .quiet:
            if hovered {
                return semantic.map(JadeObsidianPalette.accentColor(for:)) ?? JadeObsidianPalette.champagneBright
            }
            return JadeObsidianPalette.secondaryInk
        case .destructive:
            return JadeMaterial.cinnabarRed.resolvedSpec(for: .dark).foreground
        }
    }

    private var resolvedSpec: JadeMaterial.OpticalSpec? {
        switch tone {
        case .prominent:
            if let semantic = resolvedTintMaterial {
                return semantic.resolvedSpec(for: .dark)
            }
            return JadeObsidianPalette.prominentGoldSpec

        case .soft:
            if let semantic = resolvedTintMaterial {
                let raw = semantic.resolvedSoftSelectionSpec(for: .dark)
                // Preserve glossy dark-gem subsurface caustic optics (`isLight: false`) inside dark Obsidian hosts.
                return JadeMaterial.OpticalSpec(
                    crown: raw.crown,
                    body: raw.body,
                    deepEdge: raw.deepEdge,
                    caustic: raw.caustic,
                    rimLight: raw.rimLight,
                    castShadow: raw.castShadow,
                    foreground: raw.foreground,
                    luster: 0.56,
                    isLight: false
                )
            }
            return JadeObsidianPalette.softGoldObsidianSpec

        case .regular:
            if let semantic = resolvedTintMaterial {
                let accent = JadeObsidianPalette.accentColor(for: semantic)
                let base = hovered ? JadeObsidianPalette.regularObsidianHoverSpec : JadeObsidianPalette.regularObsidianSpec
                return JadeMaterial.OpticalSpec(
                    crown: base.crown.mix(with: accent, by: hovered ? 0.18 : 0.10, in: .perceptual),
                    body: base.body.mix(with: accent, by: hovered ? 0.12 : 0.06, in: .perceptual),
                    deepEdge: base.deepEdge,
                    caustic: accent,
                    rimLight: accent.mix(with: .white, by: 0.45, in: .perceptual),
                    castShadow: base.castShadow,
                    foreground: base.foreground,
                    luster: base.luster,
                    isLight: false
                )
            }
            return hovered ? JadeObsidianPalette.regularObsidianHoverSpec : JadeObsidianPalette.regularObsidianSpec

        case .quiet:
            guard hovered else { return nil }
            if let semantic = resolvedTintMaterial {
                let raw = semantic.resolvedSoftSelectionSpec(for: .dark)
                return JadeMaterial.OpticalSpec(
                    crown: raw.crown,
                    body: raw.body,
                    deepEdge: raw.deepEdge,
                    caustic: raw.caustic,
                    rimLight: raw.rimLight,
                    castShadow: raw.castShadow,
                    foreground: raw.foreground,
                    luster: 0.46,
                    isLight: false
                )
            }
            return JadeObsidianPalette.softGoldObsidianSpec

        case .destructive:
            return JadeMaterial.cinnabarRed.resolvedSpec(for: .dark)
        }
    }

    public var body: some View {
        if tone == .regular, resolvedTintMaterial == nil {
            let fill: Color = pressed
                ? JadeObsidianPalette.wellTranslucent
                : (hovered ? JadeObsidianPalette.controlTranslucentHover : JadeObsidianPalette.controlTranslucent)
            ZStack {
                shape.fill(fill)
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(hovered ? 0.15 : 0.10),
                            hovered ? JadeObsidianPalette.specularRimHover : JadeObsidianPalette.specularRim
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            }
        } else if let spec = resolvedSpec {
            JadeStoneSurface(
                shape: shape,
                spec: spec,
                hovered: hovered,
                pressed: pressed,
                elevation: tone == .prominent || tone == .destructive ? max(elevation, 0.96) : min(elevation, 0.56)
            )
        } else {
            shape.fill(Color.clear)
        }
    }
}

/// Shared sculpted obsidian-glass recessed well modifier for nested sub-cards inside Weave Island decks.
/// Uses pure velvet ink-obsidian (`R >= B`, zero brown mud) with carved top shadow and subtle gold bottom lip.
public struct JadeObsidianWellModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public let radius: CGFloat
    public var tint: Color? = nil
    public var highlighted: Bool = false

    public init(radius: CGFloat = 11, tint: Color? = nil, highlighted: Bool = false) {
        self.radius = radius
        self.tint = tint
        self.highlighted = highlighted
    }

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let hasAccentBorder = highlighted || tint != nil
        let borderTint = tint ?? JadeObsidianPalette.champagne
        content
            .background {
                ZStack {
                    shape.fill(
                        flat
                            ? AnyShapeStyle(JadeObsidianPalette.wellBottom)
                            : AnyShapeStyle(
                                LinearGradient(
                                    stops: [
                                        .init(color: Color.black.opacity(0.62), location: 0.0),
                                        .init(color: JadeObsidianPalette.wellBottom.opacity(0.96), location: 0.22),
                                        .init(color: JadeObsidianPalette.wellTop.opacity(0.94), location: 1.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
                    if let tint, !flat {
                        shape.fill(
                            RadialGradient(
                                colors: [tint.opacity(highlighted ? 0.16 : 0.09), .clear],
                                center: .top,
                                startRadius: 4,
                                endRadius: 120
                            )
                        )
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: flat
                            ? [
                                hasAccentBorder ? borderTint.opacity(0.45) : JadeObsidianPalette.flatOpaqueBorder,
                                hasAccentBorder ? borderTint.opacity(0.45) : JadeObsidianPalette.flatOpaqueBorder
                            ]
                            : (hasAccentBorder
                                ? [
                                    Color.black.opacity(0.58),
                                    borderTint.opacity(highlighted ? 0.28 : 0.14),
                                    borderTint.opacity(highlighted ? 0.46 : 0.24)
                                ]
                                : [
                                    Color.black.opacity(0.42),
                                    JadeObsidianPalette.specularRim,
                                    JadeObsidianPalette.specularRim
                                ]),
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: highlighted ? 0.95 : 0.75
                )
                .allowsHitTesting(false)
            }
            .clipShape(shape)
    }
}
