import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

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

private struct JadeSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeIconHovered) private var envHovered
    @Environment(\.jadeAppearance) private var appearance

    let tier: JadeSurfaceTier
    let radius: CGFloat
    let selected: Bool
    let hovered: Bool
    let filigree: Bool
    let skipTopLeftCornerFiligree: Bool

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
        let isDark = colorScheme == .dark
        let accentSpec = accentMaterial.resolvedSpec(for: colorScheme)
        let softSpec = accentMaterial.resolvedSoftSelectionSpec(for: colorScheme)
        let stoneCardSpec = JadeMaterial.muttonFatWhite.resolvedSpec(for: colorScheme)
        let showFiligree = filigree && appearance.showsFiligree
        let shellFactor = appearance.surfaceTranslucency.shellOpacityFactor
        let cardFactor = appearance.surfaceTranslucency.cardOpacityFactor

        switch tier {
        case .floatingGlass:
            let glassSurface = content
                .nativeJadeGlass(
                    in: shape,
                    tint: isDark ? JadePalette.milky.opacity(0.45) : JadePalette.milky.opacity(0.24),
                    interactive: false
                )
                .overlay {
                    if showFiligree {
                        JadeFiligreeBorder(
                            tier: .floatingGlass,
                            radius: resolvedRadius,
                            selected: selected,
                            hovered: hovered,
                            skipTopLeftCornerFlourish: skipTopLeftCornerFiligree
                        )
                        .clipShape(shape)
                    }
                }
            if flat {
                glassSurface
                    .shadow(color: (isDark ? Color.black : JadePalette.deep).opacity(isDark ? 0.34 : 0.10), radius: 8, y: 3)
            } else {
                glassSurface
            }

        case .shell:
            let topOpacity = flat ? 1.0 : min(0.98, (isDark ? 0.84 : 0.80) * shellFactor)
            let midOpacity = flat ? 1.0 : min(0.96, (isDark ? 0.78 : 0.70) * shellFactor)
            let botOpacity = flat ? 1.0 : min(0.95, (isDark ? 0.74 : 0.66) * shellFactor)
            let shellGradient = LinearGradient(
                stops: [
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
                    ZStack {
                        if flat {
                            shape.fill(shellGradient)
                        } else {
                            shape.fill(
                                shellGradient
                                    .shadow(.inner(color: .white.opacity(isDark ? 0.14 : 0.85), radius: 2.5, x: 0, y: 2))
                                    .shadow(.inner(color: (isDark ? Color.black : JadePalette.deep).opacity(isDark ? 0.36 : 0.08), radius: 4, x: 0, y: -2.5))
                            )
                        }
                    }
                    .shadow(color: (isDark ? Color.black : JadePalette.deep).opacity(flat ? (isDark ? 0.30 : 0.08) : (isDark ? 0.42 : 0.13)), radius: 11, y: 4.5)
                    .shadow(color: (isDark ? Color.black : JadePalette.deep).opacity(flat ? 0 : (isDark ? 0.22 : 0.06)), radius: 2, y: 1)
                }
                .overlay {
                    ZStack {
                        bevelStroke(shape: shape, highlighted: false, isDark: isDark, accentSpec: accentSpec)
                        if showFiligree {
                            JadeFiligreeBorder(
                                tier: .shell,
                                radius: resolvedRadius,
                                selected: selected,
                                hovered: hovered,
                                skipTopLeftCornerFlourish: skipTopLeftCornerFiligree
                            )
                            .clipShape(shape)
                        }
                    }
                }

        case .card:
            let activeHover = hovered || envHovered
            let cardTopOp = flat ? 1.0 : min(0.99, (isDark ? (activeHover ? 0.96 : 0.90) : (activeHover ? 0.99 : 0.95)) * cardFactor)
            let cardBotOp = flat ? 1.0 : min(0.98, (isDark ? (activeHover ? 0.92 : 0.86) : (activeHover ? 0.94 : 0.88)) * cardFactor)
            let cardGradient = LinearGradient(
                colors: selected
                    ? [
                        softSpec.crown.opacity(flat ? 1.0 : 0.96),
                        softSpec.body.opacity(flat ? (isDark ? 0.92 : 0.45) : (isDark ? 0.84 : 0.36))
                    ]
                    : [
                        stoneCardSpec.crown.opacity(cardTopOp),
                        stoneCardSpec.body.opacity(cardBotOp)
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            content
                .background {
                    ZStack {
                        if flat {
                            shape.fill(cardGradient)
                        } else {
                            shape.fill(
                                cardGradient
                                    .shadow(
                                        .inner(
                                            color: .white.opacity(isDark ? 0.13 : 0.92),
                                            radius: 2.2,
                                            x: 0,
                                            y: 1.8
                                        )
                                    )
                                    .shadow(
                                        .inner(
                                            color: (selected ? softSpec.deepEdge : stoneCardSpec.deepEdge)
                                                .opacity(isDark ? 0.50 : (selected ? 0.24 : 0.26)),
                                            radius: 3.4,
                                            x: 0,
                                            y: -2.2
                                        )
                                    )
                            )
                        }

                        if !flat && selected {
                            RadialGradient(
                                colors: [softSpec.caustic.opacity(isDark ? 0.28 : 0.45), .clear],
                                center: UnitPoint(x: 0.5, y: 1.0),
                                startRadius: 2,
                                endRadius: 110
                            )
                            .clipShape(shape)
                        }
                    }
                    .shadow(
                        color: (selected ? accentSpec.castShadow : (isDark ? Color.black : JadePalette.deep))
                            .opacity(flat ? (isDark ? 0.28 : 0.08) : (selected ? (isDark ? 0.36 : 0.24) : (activeHover ? (isDark ? 0.34 : 0.17) : (isDark ? 0.26 : 0.12)))),
                        radius: selected ? 9.5 : (activeHover ? 8.0 : 5.5),
                        y: selected ? 4 : (activeHover ? 3.4 : 2.5)
                    )
                    .shadow(
                        color: (isDark ? Color.black : JadePalette.deep).opacity(flat ? 0 : (isDark ? 0.22 : 0.06)),
                        radius: 1.6,
                        y: 1
                    )
                }
                .overlay {
                    ZStack {
                        bevelStroke(shape: shape, highlighted: selected, isDark: isDark, accentSpec: accentSpec)
                        if showFiligree {
                            JadeFiligreeBorder(
                                tier: .card,
                                radius: resolvedRadius,
                                selected: selected,
                                hovered: activeHover,
                                skipTopLeftCornerFlourish: skipTopLeftCornerFiligree
                            )
                            .clipShape(shape)
                        }
                    }
                }
                .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: activeHover)
                .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: selected)

        case .inset:
            let insetGradient = LinearGradient(
                colors: flat
                    ? (isDark
                        ? [JadePalette.recessedWell, JadePalette.celadonMist]
                        : [JadePalette.pearl, JadePalette.milky])
                    : (isDark
                        ? [JadePalette.recessedWell.opacity(0.86), JadePalette.celadonMist.opacity(0.76)]
                        : [JadePalette.recessedWell.opacity(0.56), JadePalette.milky.opacity(0.62)]),
                startPoint: .top,
                endPoint: .bottom
            )
            content
                .background {
                    if flat {
                        shape.fill(insetGradient)
                    } else {
                        shape.fill(
                            insetGradient
                                .shadow(.inner(color: (isDark ? Color.black : JadePalette.deep).opacity(isDark ? 0.45 : 0.13), radius: 3.2, x: 0, y: 2.0))
                                .shadow(.inner(color: .white.opacity(isDark ? 0.08 : 0.85), radius: 2.0, x: 0, y: -1.5))
                        )
                    }
                }
                .overlay {
                    ZStack {
                        shape.strokeBorder(
                            LinearGradient(
                                colors: flat
                                    ? [JadePalette.deep.opacity(0.35), JadePalette.deep.opacity(0.35)]
                                    : (isDark
                                        ? [Color.black.opacity(0.42), .white.opacity(0.14)]
                                        : [JadePalette.deep.opacity(0.14), .white.opacity(0.88)]),
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.9
                        )
                        if showFiligree {
                            JadeFiligreeBorder(
                                tier: .inset,
                                radius: resolvedRadius,
                                selected: selected,
                                hovered: hovered,
                                skipTopLeftCornerFlourish: skipTopLeftCornerFiligree
                            )
                            .clipShape(shape)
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
        isDark: Bool,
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
                            ]),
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

    public init(
        shape: Surface,
        tint: Color? = JadePalette.pearl.opacity(0.32),
        interactive: Bool = false
    ) {
        self.shape = shape
        self.tint = tint
        self.interactive = interactive
    }

    private var flat: Bool {
        forceOpaqueFallback
            || reduceTransparency
            || contrast == .increased
            || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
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
            let base = tint.map { Glass.regular.tint($0) } ?? Glass.regular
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
        let highContrast = contrast == .increased || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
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

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let spec = accentMaterial.resolvedSpec(for: colorScheme)
        let deepInk = isDark ? spec.caustic : spec.deepEdge
        let midJade = isDark ? spec.crown : spec.body
        let crownJade = isDark ? spec.rimLight : spec.crown
        let cornerRadius = radius
        let activeTier = tier
        let isSelected = selected
        let isHovered = hovered
        let skipTopLeft = skipTopLeftCornerFlourish
        let isFlat = flat
        let compactPlaque = isTitlePlaque

        Canvas { ctx, size in
            let w = size.width
            let h = size.height

            // Compact inset wells (`JadeTextField`, `JadeSegmentedControl`, `JadeIconGroup`) stay crisp without filigree.
            if compactPlaque {
                guard w >= 34, h >= 18 else { return }
            } else if activeTier == .inset {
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

            // Reduce Transparency / Increased Contrast: quiet crisp inner hairline on outer structural tiers only.
            if isFlat {
                if compactPlaque || activeTier == .floatingGlass || activeTier == .shell {
                    let framePath = Path(roundedRect: innerRect, cornerRadius: innerR, style: .continuous)
                    ctx.stroke(framePath, with: .color(deepInk.opacity(0.24)), style: StrokeStyle(lineWidth: 0.85))
                }
                return
            }

            let emphasisBoost: Double = isSelected ? 1.45 : (isHovered ? 1.20 : 1.0)
            let edgeOpacity: Double = if compactPlaque { 0.42 } else {
                switch activeTier {
                case .floatingGlass: 0.28
                case .shell: 0.22
                case .card: min(0.38, 0.19 * emphasisBoost)
                case .inset: 0.16
                }
            }
            let midOpacity: Double = if compactPlaque { 0.20 } else {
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
            case .inset: w >= 160 && h >= 110
            }

            if showCorners {
                let arcOpacity: Double = switch activeTier {
                case .floatingGlass: 0.34
                case .shell: 0.26
                case .card: min(0.42, 0.24 * emphasisBoost)
                case .inset: 0.18
                }
                let beadRadius: CGFloat = switch activeTier {
                case .floatingGlass: 1.65
                case .shell: 1.45
                case .card: 1.30
                case .inset: 1.10
                }
                let arcStyle = StrokeStyle(lineWidth: activeTier == .floatingGlass ? 0.95 : 0.82, lineCap: .round)

                func drawCornerFlourish(cx: CGFloat, cy: CGFloat, startDeg: Double, endDeg: Double, diagX: CGFloat, diagY: CGFloat) {
                    var arc = Path()
                    arc.addArc(
                        center: CGPoint(x: cx, y: cy),
                        radius: cornerR,
                        startAngle: .degrees(startDeg),
                        endAngle: .degrees(endDeg),
                        clockwise: false
                    )
                    ctx.stroke(arc, with: .color(midJade.opacity(arcOpacity)), style: arcStyle)

                    guard activeTier != .inset else { return }
                    let midDist = cornerR + cornerGap * 0.5
                    let bx = cx + diagX * midDist * 0.7071
                    let by = cy + diagY * midDist * 0.7071
                    var bead = Path()
                    bead.move(to: CGPoint(x: bx, y: by - beadRadius))
                    bead.addLine(to: CGPoint(x: bx + beadRadius, y: by))
                    bead.addLine(to: CGPoint(x: bx, y: by + beadRadius))
                    bead.addLine(to: CGPoint(x: bx - beadRadius, y: by))
                    bead.closeSubpath()
                    ctx.fill(bead, with: .color(midJade.opacity(arcOpacity * 1.28)))
                }

                if !skipTopLeft {
                    drawCornerFlourish(cx: cornerOffset + cornerR, cy: cornerOffset + cornerR, startDeg: 186, endDeg: 264, diagX: -1, diagY: -1)
                }
                drawCornerFlourish(cx: w - cornerOffset - cornerR, cy: cornerOffset + cornerR, startDeg: 276, endDeg: 354, diagX: 1, diagY: -1)
                drawCornerFlourish(cx: w - cornerOffset - cornerR, cy: h - cornerOffset - cornerR, startDeg: 6, endDeg: 84, diagX: 1, diagY: 1)
                drawCornerFlourish(cx: cornerOffset + cornerR, cy: h - cornerOffset - cornerR, startDeg: 96, endDeg: 174, diagX: -1, diagY: 1)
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
                    ctx.fill(outer, with: .color(.white.opacity(0.62)))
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
        Text(title)
            .font((size == .compact ? typography.micro : typography.control).weight(.semibold))
            .foregroundStyle(JadePalette.ink)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, size == .compact ? 9 : 14)
            .padding(.vertical, size == .compact ? 3 : 6)
            .frame(maxWidth: maxWidth)
            .background {
                shape.fill(JadePalette.pearl)
            }
            .overlay {
                ZStack {
                    shape.strokeBorder(JadePalette.secondaryInk.opacity(colorScheme == .dark ? 0.48 : 0.32), lineWidth: 0.8)
                    if appearance.showsFiligree {
                        JadeFiligreeBorder(tier: .inset, radius: radius, isTitlePlaque: true)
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
        skipTopLeftCornerFiligree: Bool = false
    ) -> some View {
        modifier(
            JadeSurfaceModifier(
                tier: tier,
                radius: radius,
                selected: selected,
                hovered: hovered,
                filigree: filigree,
                skipTopLeftCornerFiligree: skipTopLeftCornerFiligree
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
                skipTopLeftCornerFiligree: false
            )
        )
    }

    public func nativeJadeGlass<Surface: InsettableShape>(
        in shape: Surface,
        tint: Color? = JadePalette.pearl.opacity(0.30),
        interactive: Bool = false
    ) -> some View {
        modifier(NativeJadeGlass(shape: shape, tint: tint, interactive: interactive))
    }
}
