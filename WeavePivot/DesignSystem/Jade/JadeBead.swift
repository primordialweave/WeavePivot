import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Jade Bead Motion Mode

/// Motion mode for `JadeBead`, supporting calm static display and GPU-isolated breathing pulse.
public enum JadeBeadMotion: Equatable, Hashable, Sendable {
    /// Calm static cabochon jade bead (zero ongoing animation or idle GPU cost).
    case `static`
    /// Gentle living jade breathing pulse (synchronized core swell + luminous subsurface aura halo).
    /// Automatically degrades to a steady calm halo when `accessibilityReduceMotion` is enabled.
    case breathing(period: Double = 2.4)

    /// Standard calm jade breathing rhythm (`2.4 s` full inhale/exhale cycle).
    public static var breathing: Self { .breathing() }

    /// Whether this mode requests continuous breathing motion.
    public var isBreathing: Bool {
        if case .breathing = self { return true }
        return false
    }

    /// Clamped breathing cycle duration in seconds (`>= 0.8 s`), or `nil` when `.static`.
    public var cycleDuration: Double? {
        switch self {
        case .static:
            return nil
        case .breathing(let period):
            return max(0.8, period)
        }
    }
}

// MARK: - 3D Cabochon Jade Bead (`玉质珠子`)

/// Reusable 3D polished cabochon jade bead (`玉质珠子`) for all small circular indicators,
/// status beacons, legend dots, progress beads, and material orbs across WeavePivot.
///
/// Shares the exact 5-layer optical depth grammar of `JadeStoneSurface` / `JadeColorSwatch`
/// (pillowed vertical bevel, lower subsurface caustic pool, wet-polished specular crown,
/// directional rim catchlight, and grounded contact shadow), proportionally tuned so every
/// size from `4 pt` micro-dots to `28+ pt` showcase orbs reads as genuine translucent jade.
///
/// - Supports `JadeMaterial` (rendered in authentic mineral color via `material.spec`),
///   environment accent (`material: nil`), or any custom semantic `Color`.
/// - Supports both `.static` (zero animation overhead) and `.breathing` (GPU-isolated
///   opacity/scale leaf view respecting `accessibilityReduceMotion`).
/// - Preserves exact `size × size` layout bounds even while breathing (the luminous aura
///   renders in `.background` so replacing any `Circle().frame(width: s, height: s)` causes
///   zero layout shift).
public struct JadeBead: View {
    public enum Source: Sendable {
        /// Follows `@Environment(\.jadeAccentMaterial)`.
        case accent
        /// Authentic mineral color of a specific `JadeMaterial`.
        case material(JadeMaterial)
        /// Synthesized 5-layer cabochon optical spec from an arbitrary `Color`.
        case color(Color)
    }

    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public let source: Source
    public let size: CGFloat
    public let motion: JadeBeadMotion
    public let highlighted: Bool
    public let elevation: CGFloat

    /// Creates a 3D cabochon jade bead from a `JadeMaterial` (or `nil` to follow the active theme accent).
    public init(
        material: JadeMaterial? = nil,
        size: CGFloat = 7,
        motion: JadeBeadMotion = .static,
        highlighted: Bool = false,
        elevation: CGFloat = 0.85
    ) {
        self.source = material.map(Source.material) ?? .accent
        self.size = max(2, size)
        self.motion = motion
        self.highlighted = highlighted
        self.elevation = elevation
    }

    /// Creates a 3D cabochon jade bead from any semantic or custom `Color`.
    public init(
        color: Color,
        size: CGFloat = 7,
        motion: JadeBeadMotion = .static,
        highlighted: Bool = false,
        elevation: CGFloat = 0.85
    ) {
        self.source = .color(color)
        self.size = max(2, size)
        self.motion = motion
        self.highlighted = highlighted
        self.elevation = elevation
    }

    /// Synthesizes a 5-layer cabochon optical spec for any arbitrary `Color`
    /// using SwiftUI perceptual color mixing so even custom calendar/status hex colors
    /// gain genuine jade crown sheen, deep rounded belly, and warm subsurface caustic glow.
    public static func opticalSpec(for color: Color) -> JadeMaterial.OpticalSpec {
        JadeMaterial.OpticalSpec(
            crown: color.mix(with: .white, by: 0.34, in: .perceptual),
            body: color,
            deepEdge: color.mix(with: .black, by: 0.44, in: .perceptual),
            caustic: color.mix(with: .white, by: 0.48, in: .perceptual),
            rimLight: color.mix(with: .white, by: 0.80, in: .perceptual),
            castShadow: color.mix(with: .black, by: 0.22, in: .perceptual),
            foreground: .white,
            luster: 0.78,
            isLight: false
        )
    }

    private var resolvedMaterial: JadeMaterial? {
        switch source {
        case .accent:
            return accentMaterial
        case .material(let material):
            return material
        case .color:
            return nil
        }
    }

    private var resolvedSpec: JadeMaterial.OpticalSpec {
        switch source {
        case .accent:
            // Authentic mineral tone keeps Mutton-Fat White & Obsidian Ink recognizable in both Light & Dark.
            return accentMaterial.spec
        case .material(let material):
            return material.spec
        case .color(let color):
            return Self.opticalSpec(for: color)
        }
    }

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    private var contrastRimColor: Color {
        guard let material = resolvedMaterial else { return .clear }
        let isDark = colorScheme == .dark
        if material == .muttonFatWhite && !isDark {
            return Color(red: 0.42, green: 0.62, blue: 0.55).opacity(0.36)
        }
        if material == .obsidianInk && isDark {
            return Color(red: 0.62, green: 0.84, blue: 0.78).opacity(0.42)
        }
        if material == .obsidianGold {
            return Color(red: 0.96, green: 0.82, blue: 0.50).opacity(isDark ? 0.58 : 0.46)
        }
        return .clear
    }

    public var body: some View {
        let spec = resolvedSpec
        let core = JadeBeadCore(
            spec: spec,
            size: size,
            highlighted: highlighted,
            elevation: elevation,
            flat: flat,
            contrastRimColor: contrastRimColor
        )

        if let period = motion.cycleDuration {
            JadeBeadBreathingDriver(
                size: size,
                auraColor: spec.isLight ? spec.body : spec.caustic,
                shadowColor: spec.castShadow,
                period: period,
                reduceMotion: reduceMotion,
                flat: flat
            ) {
                core
            }
        } else {
            core
        }
    }
}

// MARK: - Static Cabochon Bead Core (Size-Proportional 5-Layer Jade Optics)

private struct JadeBeadCore: View {
    let spec: JadeMaterial.OpticalSpec
    let size: CGFloat
    let highlighted: Bool
    let elevation: CGFloat
    let flat: Bool
    let contrastRimColor: Color

    var body: some View {
        let rimWidth = min(0.95, max(0.45, size * 0.085))
        let shadowRadius = min(4.5, max(0.9, size * 0.20)) * elevation
        let shadowY = min(2.2, max(0.35, size * 0.08)) * elevation
        let castOpacity = flat ? 0.10 : ((highlighted ? 0.36 : 0.24) * elevation)
        let isMicro = size <= 10

        ZStack {
            // 1. Pillowed 3D jade body (single-pass 5-stop vertical bevel + analytic shadow)
            if flat {
                Circle()
                    .fill(
                        spec.isLight
                            ? spec.crown.mix(with: spec.body, by: 0.65, in: .perceptual)
                            : spec.body
                    )
                    .shadow(
                        color: spec.castShadow.opacity(castOpacity),
                        radius: shadowRadius,
                        y: shadowY
                    )
            } else {
                let topLip = spec.crown.mix(
                    with: spec.rimLight,
                    by: spec.isLight ? 0.36 : 0.28,
                    in: .perceptual
                )
                let lowerBody = spec.isLight
                    ? spec.body.mix(with: spec.deepEdge, by: 0.28, in: .perceptual)
                    : spec.body.mix(with: spec.deepEdge, by: 0.50, in: .perceptual)
                let bottomBevel = spec.isLight
                    ? spec.body.mix(with: spec.deepEdge, by: 0.44, in: .perceptual)
                    : spec.deepEdge
                Circle()
                    .fill(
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
                        radius: shadowRadius,
                        y: shadowY
                    )
            }

            if !flat {
                // 2. Lower subsurface caustic glow pool
                let causticPeak = spec.isLight
                    ? (highlighted ? 0.62 : 0.48)
                    : (highlighted ? 0.48 : 0.36)
                Circle()
                    .fill(
                        EllipticalGradient(
                            stops: [
                                .init(color: spec.caustic.opacity(causticPeak), location: 0.0),
                                .init(color: spec.caustic.opacity(causticPeak * 0.35), location: 0.48),
                                .init(color: .clear, location: 1.0)
                            ],
                            center: UnitPoint(x: 0.5, y: 1.06),
                            startRadiusFraction: 0.02,
                            endRadiusFraction: 0.78
                        )
                    )
                    .blendMode(spec.isLight ? .normal : .plusLighter)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                // 3. Wet-polished cabochon specular crown
                let crownPeak = min(0.95, spec.luster * (isMicro ? 0.96 : 0.84))
                Circle()
                    .fill(
                        EllipticalGradient(
                            stops: [
                                .init(color: .white.opacity(crownPeak), location: 0.0),
                                .init(color: .white.opacity(spec.luster * 0.28), location: 0.52),
                                .init(color: .clear, location: 1.0)
                            ],
                            center: UnitPoint(x: isMicro ? 0.42 : 0.5, y: isMicro ? 0.22 : 0.14),
                            startRadiusFraction: 0.0,
                            endRadiusFraction: isMicro ? 0.52 : 0.54
                        )
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            // 4. Delicate directional bevel rim catch-light
            Circle()
                .strokeBorder(
                    LinearGradient(
                        stops: flat
                            ? [
                                .init(color: spec.deepEdge.opacity(0.68), location: 0),
                                .init(color: spec.deepEdge.opacity(0.68), location: 1)
                            ]
                            : [
                                .init(color: spec.rimLight.opacity(spec.isLight ? 0.96 : 0.84), location: 0.0),
                                .init(color: .white.opacity(spec.isLight ? 0.40 : 0.24), location: 0.46),
                                .init(color: spec.caustic.opacity(spec.isLight ? 0.62 : 0.54), location: 1.0)
                            ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: flat ? max(0.75, rimWidth) : rimWidth
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay {
            if contrastRimColor != .clear {
                Circle()
                    .strokeBorder(contrastRimColor, lineWidth: min(0.9, max(0.5, rimWidth)))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - WindowServer GPU-Composited Breathing Driver (0% App CPU)

/// Pure CoreAnimation breathing driver (`NSViewRepresentable` + `CAGradientLayer` + `CABasicAnimation`).
///
/// Runs the continuous breathing halo & specular luster swell entirely inside WindowServer's
/// GPU compositor — zero SwiftUI `.repeatForever`, zero `TimelineView`, zero `Timer`, and zero
/// macOS 26 `UpdateCycle` / `NSHostingView.layout()` CPU wakeups (see `HANDOFF.MD`).
/// Automatically stops whenever detached from a window (`window == nil`) or when
/// `accessibilityReduceMotion` is enabled.
private struct JadeBeadBreathingDriver<Core: View>: View {
    let size: CGFloat
    let auraColor: Color
    let shadowColor: Color
    let period: Double
    let reduceMotion: Bool
    let flat: Bool
    let core: () -> Core

    @Environment(\.jadeWarmTabActivity) private var warmTabActivity

    var body: some View {
        let haloDiameter = max(size * 2.35, size + 6)
        let shouldAnimate = !reduceMotion && warmTabActivity.isActive
        core()
            .background {
                if !flat {
                    JadeBeadBreathingAuraRepresentable(
                        diameter: haloDiameter,
                        auraColor: auraColor,
                        shadowColor: shadowColor,
                        period: period,
                        shouldAnimate: shouldAnimate
                    )
                    .frame(width: haloDiameter, height: haloDiameter)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .overlay {
                if !flat && !reduceMotion {
                    JadeBeadBreathingLusterRepresentable(
                        diameter: size,
                        glintColor: auraColor,
                        period: period,
                        shouldAnimate: shouldAnimate
                    )
                    .frame(width: size, height: size)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .frame(width: size, height: size)
    }
}

private struct JadeBeadBreathingAuraRepresentable: NSViewRepresentable {
    let diameter: CGFloat
    let auraColor: Color
    let shadowColor: Color
    let period: Double
    let shouldAnimate: Bool

    func makeNSView(context: Context) -> JadeBeadBreathingLayerNSView {
        let view = JadeBeadBreathingLayerNSView(kind: .aura, frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        view.configure(
            diameter: diameter,
            primaryColor: NSColor(auraColor),
            secondaryColor: NSColor(shadowColor),
            period: period,
            shouldAnimate: shouldAnimate
        )
        return view
    }

    func updateNSView(_ nsView: JadeBeadBreathingLayerNSView, context: Context) {
        nsView.configure(
            diameter: diameter,
            primaryColor: NSColor(auraColor),
            secondaryColor: NSColor(shadowColor),
            period: period,
            shouldAnimate: shouldAnimate
        )
    }

    static func dismantleNSView(_ nsView: JadeBeadBreathingLayerNSView, coordinator: ()) {
        nsView.stopAnimations()
    }
}

private struct JadeBeadBreathingLusterRepresentable: NSViewRepresentable {
    let diameter: CGFloat
    let glintColor: Color
    let period: Double
    let shouldAnimate: Bool

    func makeNSView(context: Context) -> JadeBeadBreathingLayerNSView {
        let view = JadeBeadBreathingLayerNSView(kind: .luster, frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        view.configure(
            diameter: diameter,
            primaryColor: NSColor(glintColor),
            secondaryColor: .white,
            period: period,
            shouldAnimate: shouldAnimate
        )
        return view
    }

    func updateNSView(_ nsView: JadeBeadBreathingLayerNSView, context: Context) {
        nsView.configure(
            diameter: diameter,
            primaryColor: NSColor(glintColor),
            secondaryColor: .white,
            period: period,
            shouldAnimate: shouldAnimate
        )
    }

    static func dismantleNSView(_ nsView: JadeBeadBreathingLayerNSView, coordinator: ()) {
        nsView.stopAnimations()
    }
}

@MainActor
private final class JadeBeadBreathingLayerNSView: NSView {
    enum Kind {
        case aura
        case luster
    }

    private static let breathAnimationKey = "weave.jadeBead.breath"

    private let kind: Kind
    private let gradientLayer = CAGradientLayer()
    private var desiredAnimate = false
    private var isAnimating = false
    private var activePeriod: Double = 2.4

    init(kind: Kind, frame frameRect: NSRect) {
        self.kind = kind
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor.clear.cgColor

        gradientLayer.type = .radial
        gradientLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        gradientLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        gradientLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        gradientLayer.masksToBounds = false
        gradientLayer.backgroundColor = NSColor.clear.cgColor
        layer?.addSublayer(gradientLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.bounds = CGRect(origin: .zero, size: size)
        gradientLayer.position = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        if kind == .luster {
            gradientLayer.cornerRadius = min(size.width, size.height) * 0.5
            gradientLayer.masksToBounds = true
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncAnimations()
    }

    func configure(
        diameter: CGFloat,
        primaryColor: NSColor,
        secondaryColor: NSColor,
        period: Double,
        shouldAnimate: Bool
    ) {
        let clampedPeriod = max(0.8, period)
        let periodChanged = abs(activePeriod - clampedPeriod) > 0.01
        activePeriod = clampedPeriod
        desiredAnimate = shouldAnimate

        let resolvedPrimary = primaryColor.usingColorSpace(.sRGB) ?? primaryColor
        let resolvedSecondary = secondaryColor.usingColorSpace(.sRGB) ?? secondaryColor

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch kind {
        case .aura:
            gradientLayer.colors = [
                resolvedPrimary.withAlphaComponent(0.64).cgColor,
                resolvedSecondary.withAlphaComponent(0.24).cgColor,
                NSColor.clear.cgColor
            ]
            gradientLayer.locations = [0.0, 0.52, 1.0]
            gradientLayer.opacity = shouldAnimate ? 0.56 : 0.42
        case .luster:
            gradientLayer.colors = [
                NSColor.white.withAlphaComponent(0.46).cgColor,
                resolvedPrimary.withAlphaComponent(0.22).cgColor,
                NSColor.clear.cgColor
            ]
            gradientLayer.locations = [0.0, 0.55, 1.0]
            gradientLayer.opacity = 0.0
        }
        if diameter > 0 {
            gradientLayer.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            gradientLayer.position = CGPoint(x: bounds.width * 0.5, y: bounds.height * 0.5)
            if kind == .luster {
                gradientLayer.cornerRadius = diameter * 0.5
                gradientLayer.masksToBounds = true
            }
        }
        CATransaction.commit()

        if periodChanged && isAnimating {
            stopAnimations()
        }
        syncAnimations()
    }

    func stopAnimations() {
        gradientLayer.removeAnimation(forKey: Self.breathAnimationKey)
        isAnimating = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.transform = CATransform3DIdentity
        gradientLayer.opacity = (kind == .aura && !desiredAnimate) ? 0.42 : 0.0
        CATransaction.commit()
    }

    private func syncAnimations() {
        let canRun = desiredAnimate && window != nil
        if !canRun {
            if isAnimating {
                stopAnimations()
            }
            return
        }
        guard !isAnimating else { return }

        let group = CAAnimationGroup()
        group.duration = activePeriod * 0.5
        group.autoreverses = true
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        group.isRemovedOnCompletion = false

        let scale = CABasicAnimation(keyPath: "transform.scale")
        let opacity = CABasicAnimation(keyPath: "opacity")

        switch kind {
        case .aura:
            scale.fromValue = 0.76
            scale.toValue = 1.24
            opacity.fromValue = 0.28
            opacity.toValue = 0.90
        case .luster:
            scale.fromValue = 0.88
            scale.toValue = 1.04
            opacity.fromValue = 0.0
            opacity.toValue = 0.42
        }

        group.animations = [scale, opacity]
        gradientLayer.add(group, forKey: Self.breathAnimationKey)
        isAnimating = true
    }
}
