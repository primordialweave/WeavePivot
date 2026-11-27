import SwiftUI

// MARK: - 3D Cabochon Sculpted Jade Stone Surface

/// Renders a plump, rounded, translucent 3D polished jade stone (`蛋面玉石 / 雕玉`)
/// for any `JadeMaterial` and `InsettableShape`.
///
/// Five optical layers give authentic stone roundness & depth:
/// 1. Pillowed stone volume gradient with native `.shadow(.inner)` top-lip light & bottom belly roll-off
/// 2. Lower subsurface caustic glow pool (light refracting through translucent jade)
/// 3. Softly blurred inset cabochon specular crown (wet-polished rounded bevel sheen)
/// 4. Delicate directional rim catch-light
/// 5. Grounded contact shadow + colored transmitted caustic shadow
struct JadeStoneSurface<Surface: InsettableShape>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    let shape: Surface
    let spec: JadeMaterial.OpticalSpec
    var hovered = false
    var pressed = false
    var elevation: CGFloat = 1.0

    init(
        shape: Surface,
        material: JadeMaterial,
        hovered: Bool = false,
        pressed: Bool = false,
        elevation: CGFloat = 1.0
    ) {
        self.shape = shape
        self.spec = material.spec
        self.hovered = hovered
        self.pressed = pressed
        self.elevation = elevation
    }

    init(
        shape: Surface,
        spec: JadeMaterial.OpticalSpec,
        hovered: Bool = false,
        pressed: Bool = false,
        elevation: CGFloat = 1.0
    ) {
        self.shape = shape
        self.spec = spec
        self.hovered = hovered
        self.pressed = pressed
        self.elevation = elevation
    }

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    var body: some View {
        ZStack {
            // 1. Pillowed 3D jade body with true inner rounded curvature shadows
            if flat {
                shape.fill(
                    spec.isLight
                        ? spec.crown.mix(with: spec.body, by: 0.65, in: .perceptual)
                        : spec.body
                )
            } else {
                shape.fill(
                    LinearGradient(
                        stops: [
                            .init(color: spec.crown, location: 0.0),
                            .init(color: spec.body, location: 0.56),
                            .init(color: spec.isLight ? spec.body.mix(with: spec.deepEdge, by: 0.34, in: .perceptual) : spec.deepEdge, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .shadow(
                        .inner(
                            color: spec.rimLight.opacity(spec.isLight ? 0.96 : 0.72),
                            radius: pressed ? 1.5 : 2.6,
                            x: 0,
                            y: pressed ? 1.0 : 2.0
                        )
                    )
                    .shadow(
                        .inner(
                            color: spec.deepEdge.opacity(spec.isLight ? 0.38 : 0.62),
                            radius: pressed ? 4.4 : 3.6,
                            x: 0,
                            y: pressed ? -1.8 : -2.8
                        )
                    )
                    .shadow(
                        .inner(
                            color: spec.deepEdge.opacity(spec.isLight ? 0.14 : 0.24),
                            radius: 2.2,
                            x: -1.4,
                            y: 0
                        )
                    )
                )
            }

            if !flat {
                // 2. Subsurface caustic glow pool (internal light refraction in translucent jade)
                GeometryReader { proxy in
                    let w = proxy.size.width
                    let h = proxy.size.height
                    let causticPeak = spec.isLight ? (hovered ? 0.62 : 0.48) : (hovered ? 0.42 : 0.32)
                    RadialGradient(
                        stops: [
                            .init(color: spec.caustic.opacity(causticPeak), location: 0.0),
                            .init(color: spec.caustic.opacity(causticPeak * 0.35), location: 0.48),
                            .init(color: .clear, location: 1.0)
                        ],
                        center: UnitPoint(x: 0.5, y: 1.08),
                        startRadius: 1,
                        endRadius: max(w * 0.52, h * 0.78)
                    )
                    .blendMode(spec.isLight ? .normal : .plusLighter)

                    // 3. Softly blurred inset cabochon specular crown (creates thick rounded lip)
                    let crownInsetX = max(3, min(w * 0.10, 9))
                    let crownHeight = max(4, h * 0.38)
                    Capsule()
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: .white.opacity(pressed ? spec.luster * 0.48 : spec.luster * 0.86), location: 0.0),
                                    .init(color: .white.opacity(spec.luster * 0.22), location: 0.50),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: max(4, w - crownInsetX * 2), height: crownHeight)
                        .blur(radius: min(2.0, max(0.8, h * 0.042)))
                        .position(x: w / 2, y: 1.6 + crownHeight / 2)
                }
                .clipShape(shape)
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
        // 5. Dual-layer grounded shadow: colored transmitted caustic bloom + tight physical contact
        .shadow(
            color: spec.castShadow.opacity(flat ? 0.10 : ((pressed ? 0.16 : (hovered ? 0.34 : 0.26)) * elevation)),
            radius: (pressed ? 3 : (hovered ? 8.5 : 6.5)) * elevation,
            y: (pressed ? 1.2 : (hovered ? 4.2 : 3.2)) * elevation
        )
        .shadow(
            color: spec.deepEdge.opacity(flat ? 0 : (0.16 * elevation)),
            radius: 1.6 * elevation,
            y: 1.0 * elevation
        )
    }
}

// MARK: - Convenience Aliases (Connected to Active Accent Jade Material)

/// Prominent 3D cabochon jade gem surface (automatically uses the active `jadeAccentMaterial`,
/// defaulting to 帝王绿翡翠 `.imperialEmerald`).
struct JadeGemSurface<Surface: InsettableShape>: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let shape: Surface
    var material: JadeMaterial? = nil
    var hovered = false
    var pressed = false

    var body: some View {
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
struct JadeSelectionLozenge: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let radius: CGFloat
    var material: JadeMaterial? = nil
    var hovered = false

    var body: some View {
        let activeSpec = (material ?? accentMaterial).softSelectionSpec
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

private struct JadeSurfaceModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let tier: JadeSurfaceTier
    let radius: CGFloat
    let selected: Bool
    let hovered: Bool

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let accentSpec = accentMaterial.spec
        let softSpec = accentMaterial.softSelectionSpec

        switch tier {
        case .floatingGlass:
            content.nativeJadeGlass(in: shape, tint: JadePalette.milky.opacity(0.46), interactive: false)

        case .shell:
            content
                .background {
                    ZStack {
                        shape.fill(
                            LinearGradient(
                                stops: [
                                    .init(color: JadePalette.milky.opacity(flat ? 1.0 : 0.80), location: 0.0),
                                    .init(color: JadePalette.pearl.opacity(flat ? 1.0 : 0.70), location: 0.62),
                                    .init(color: JadePalette.celadonMist.opacity(flat ? 1.0 : 0.66), location: 1.0)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .shadow(.inner(color: .white.opacity(flat ? 0 : 0.85), radius: 2.5, x: 0, y: 2))
                            .shadow(.inner(color: JadePalette.deep.opacity(flat ? 0 : 0.08), radius: 4, x: 0, y: -2.5))
                        )
                    }
                    .shadow(color: JadePalette.deep.opacity(flat ? 0.08 : 0.13), radius: 11, y: 4.5)
                    .shadow(color: JadePalette.deep.opacity(flat ? 0 : 0.06), radius: 2, y: 1)
                }
                .overlay {
                    bevelStroke(shape: shape, highlighted: false, accentSpec: accentSpec)
                }

        case .card:
            content
                .background {
                    ZStack {
                        shape.fill(
                            LinearGradient(
                                colors: selected
                                    ? [
                                        softSpec.crown.opacity(flat ? 1.0 : 0.96),
                                        softSpec.body.opacity(flat ? 0.45 : 0.36)
                                    ]
                                    : [
                                        JadeMaterial.muttonFatWhite.spec.crown.opacity(flat ? 1.0 : (hovered ? 0.99 : 0.95)),
                                        JadeMaterial.muttonFatWhite.spec.body.opacity(flat ? 1.0 : (hovered ? 0.94 : 0.88))
                                    ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            // Rounded porcelain-jade pillow bevel inside cards
                            .shadow(
                                .inner(
                                    color: .white.opacity(flat ? 0 : 0.92),
                                    radius: 2.2,
                                    x: 0,
                                    y: 1.8
                                )
                            )
                            .shadow(
                                .inner(
                                    color: (selected ? softSpec.deepEdge : JadeMaterial.muttonFatWhite.spec.deepEdge)
                                        .opacity(flat ? 0 : (selected ? 0.24 : 0.26)),
                                    radius: 3.4,
                                    x: 0,
                                    y: -2.2
                                )
                            )
                        )

                        if !flat && selected {
                            // Soft lower subsurface glow on selected jade cards
                            RadialGradient(
                                colors: [softSpec.caustic.opacity(0.45), .clear],
                                center: UnitPoint(x: 0.5, y: 1.0),
                                startRadius: 2,
                                endRadius: 110
                            )
                            .clipShape(shape)
                        }
                    }
                    .shadow(
                        color: (selected ? accentSpec.castShadow : JadePalette.deep)
                            .opacity(flat ? 0.08 : (selected ? 0.24 : (hovered ? 0.16 : 0.12))),
                        radius: selected ? 9.5 : (hovered ? 7.5 : 5.5),
                        y: selected ? 4 : (hovered ? 3.2 : 2.5)
                    )
                    .shadow(
                        color: JadePalette.deep.opacity(flat ? 0 : 0.06),
                        radius: 1.6,
                        y: 1
                    )
                }
                .overlay {
                    bevelStroke(shape: shape, highlighted: selected, accentSpec: accentSpec)
                }

        case .inset:
            content
                .background {
                    shape.fill(
                        LinearGradient(
                            colors: flat
                                ? [JadePalette.pearl, JadePalette.milky]
                                : [JadePalette.recessedWell.opacity(0.56), JadePalette.milky.opacity(0.62)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .shadow(.inner(color: JadePalette.deep.opacity(flat ? 0 : 0.13), radius: 3.2, x: 0, y: 2.0))
                        .shadow(.inner(color: .white.opacity(flat ? 0 : 0.85), radius: 2.0, x: 0, y: -1.5))
                    )
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: flat
                                ? [JadePalette.deep.opacity(0.35), JadePalette.deep.opacity(0.35)]
                                : [JadePalette.deep.opacity(0.14), .white.opacity(0.88)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
        }
    }

    @ViewBuilder
    private func bevelStroke(
        shape: RoundedRectangle,
        highlighted: Bool,
        accentSpec: JadeMaterial.OpticalSpec
    ) -> some View {
        if highlighted {
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        accentSpec.crown.opacity(0.95),
                        accentSpec.body.opacity(0.90),
                        accentSpec.caustic.opacity(0.82)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.6
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            shape.strokeBorder(
                LinearGradient(
                    stops: flat
                        ? [.init(color: JadePalette.deep.opacity(0.45), location: 0), .init(color: JadePalette.deep.opacity(0.45), location: 1)]
                        : [
                            .init(color: .white.opacity(0.96), location: 0.0),
                            .init(color: .white.opacity(0.54), location: 0.48),
                            .init(color: JadePalette.highlight.opacity(0.42), location: 0.84),
                            .init(color: .white.opacity(0.84), location: 1.0)
                        ],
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

struct NativeJadeGlass<Surface: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    let shape: Surface
    var tint: Color = JadePalette.pearl.opacity(0.32)
    var interactive = false

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    func body(content: Content) -> some View {
        if flat {
            content
                .background(JadePalette.milky, in: shape)
                .overlay {
                    shape.strokeBorder(JadePalette.deep.opacity(0.45), lineWidth: 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        } else {
            let finish = interactive ? Glass.regular.interactive() : Glass.regular
            content
                .background(tint, in: shape)
                .glassEffect(finish, in: shape)
                .overlay {
                    shape.strokeBorder(.white.opacity(0.68), lineWidth: 0.85)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        }
    }
}

// MARK: - Tactile Press & Hover Button Style

struct JadePressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    var scale: CGFloat = 0.972

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1.0)
            .brightness(configuration.isPressed ? -0.02 : 0)
            .opacity(isEnabled ? 1.0 : 0.48)
            .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

// MARK: - View Extensions

extension View {
    func jadeSurface(
        _ tier: JadeSurfaceTier,
        radius: CGFloat = 19,
        selected: Bool = false,
        hovered: Bool = false
    ) -> some View {
        modifier(JadeSurfaceModifier(tier: tier, radius: radius, selected: selected, hovered: hovered))
    }

    func jadePanel(radius: CGFloat = 19, strong: Bool = false, selected: Bool = false) -> some View {
        modifier(JadeSurfaceModifier(tier: strong ? .card : .shell, radius: radius, selected: selected, hovered: false))
    }

    func nativeJadeGlass<Surface: InsettableShape>(
        in shape: Surface,
        tint: Color = JadePalette.pearl.opacity(0.30),
        interactive: Bool = false
    ) -> some View {
        modifier(NativeJadeGlass(shape: shape, tint: tint, interactive: interactive))
    }
}
