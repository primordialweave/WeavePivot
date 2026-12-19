import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Eclipse Theme Toggle Phase Model (Pure C² Quintic Math, Unit-Testable)

/// Pure C²-continuous choreography for the circular Celadon Jade Solar Eclipse Light/Dark theme switch.
///
/// Maps a single continuous `progress` scalar (`0.0 = Celadon Light / Sun`, `1.0 = Obsidian Dark / Moon`)
/// through four seamlessly joined C² quintic (`6t⁵ - 15t⁴ + 10t³`) phases faithfully mirroring the
/// Solar Eclipse transformation while harmonizing with WeavePivot's `朝阳玉轮` (`.brightness`) and
/// `玄月静息` (`.focusQuiet`) iconography:
/// - `0.00`: Settled Celadon Light — carved `.inset` jade trough matching `JadeIconGroup`, circular
///   3D porcelain-celadon cabochon orb docked left with a sculpted two-layer Sun & 8 rounded rays,
///   quiet bi-arc Crescent Moon silhouette resting on the right.
/// - `0.00 → 0.34`: Departure & Compression — right ghost fades cleanly, circular jade orb glides
///   toward center with subtle volume-conserving transit stretch, 8 sun rays twist by 22.5° and pull
///   smoothly into the swelling solar disc as the trough deepens.
/// - `0.34 → 0.66`: Center Total Solar Eclipse — orb dwells gracefully at dead center as an exact
///   circle breathing gently in deep smoked-obsidian jade; pitch-dark umbra disc ringed by a razor-bright
///   white-gold/celadon (or champagne-gold on `.obsidianGold`) corona ring with a sweeping diamond-ring
///   flare & 4-point star glint.
/// - `0.66 → 1.00`: Crescent Birth & Dock — analytic bi-arc crescent unfolds organically out of the
///   glowing corona limb as its companion 4-point star (`✦`) awakens, orb docks right and left ghost
///   Sun softly blooms in.
/// - `1.00`: Settled Obsidian Dark — smoked-obsidian (or `.obsidianGold` champagne-bevel) `.inset`
///   trough, circular dark-jade cabochon orb docked right with luminous crescent moon, 4-point star,
///   and subsurface caustic belly glow.
public struct JadeEclipseTogglePhaseState: Equatable, Sendable {
    /// Clamped normalized progress (`0 = Light/Sun`, `1 = Dark/Moon`).
    public let progress: CGFloat
    /// Thumb horizontal travel (`0 = left Sun dock`, `0.5 = center Eclipse`, `1 = right Moon dock`).
    /// Permits a tiny bounded `±0.016` elastic magnetic dock cushion when driven by a micro-bounced spring.
    public let thumbPosition: CGFloat
    /// Subtle optical breath of the circular jade orb during center totality (`1.0` at rest, up to `1.055`).
    public let thumbScale: CGFloat
    /// Liquid-jade velocity stretch along X (`>= 1.0`) during transit, exact `1.0` at endpoints & totality.
    public let thumbStretchX: CGFloat
    /// Volume-conserving squash along Y (`<= 1.0`) paired with `thumbStretchX`.
    public let thumbSquashY: CGFloat
    /// Track & orb darkness mix (`0 = translucent celadon jade`, `1 = smoked obsidian jade`).
    public let darkMix: CGFloat
    /// Opacity of the carved Sun glyph inside the orb (peaks at `progress == 0`).
    public let sunStrength: CGFloat
    /// Outward radial extension of the 8 sun rays (`0 = retracted into eclipse disc`, `1 = fully bloomed`).
    public let sunRayExtension: CGFloat
    /// Rotation angle in radians for silky orbital twist of sun rays as they bloom/retract.
    public let sunRayTwist: CGFloat
    /// Totality eclipse corona ring & dark occulting disc intensity (`0` at endpoints, `1` at `progress == 0.5`).
    public let eclipseIntensity: CGFloat
    /// Diamond-ring bright flare & 4-point glint intensity along the eclipse rim.
    public let diamondFlareIntensity: CGFloat
    /// Polar angle (radians) of the sweeping diamond-ring specular glint around the eclipse rim.
    public let diamondFlareAngle: CGFloat
    /// Opacity of the glowing Crescent Moon glyph inside the orb (peaks at `progress == 1`).
    public let moonStrength: CGFloat
    /// Analytic bi-arc crescent fullness (`0 = razor-thin corona crescent`, `1 = full `玄月静息` crescent`).
    public let moonCrescentCarve: CGFloat
    /// Opacity of the companion 4-point star (`✦`) nestled in the settled crescent hollow (`0` at light/eclipse, `1` at dark).
    public let moonStarStrength: CGFloat
    /// Opacity of the inactive faint Sun outline in the left track slot (visible in settled Dark).
    public let ghostSunOpacity: CGFloat
    /// Opacity of the inactive faint Moon outline in the right track slot (visible in settled Light).
    public let ghostMoonOpacity: CGFloat

    /// Deterministic C² evaluation for any continuous `progress` (supports slight spring overshoot beyond `[0, 1]`).
    public static func evaluate(progress rawProgress: CGFloat) -> JadeEclipseTogglePhaseState {
        let p = clamp(rawProgress, 0, 1)

        // Bounded elastic magnetic dock cushion (clamps extreme out-of-range inputs cleanly,
        // while preserving tiny spring micro-settle inside [-0.12, 1.12]).
        let overshoot: CGFloat
        if rawProgress < 0 {
            overshoot = rawProgress > -0.12 ? max(-0.016, rawProgress * 0.25) : 0
        } else if rawProgress > 1 {
            overshoot = rawProgress < 1.12 ? min(0.016, (rawProgress - 1.0) * 0.25) : 0
        } else {
            overshoot = 0
        }

        // C² quintic travel blended with cubic center dwell so the circular orb glides briskly
        // to dead center, lingers gracefully across the totality corona, then docks smoothly.
        let quintic = smootherstep(0.0, 1.0, p)
        let centeredDelta = p - 0.5
        let dwellCurve = 0.5 + 4.0 * centeredDelta * centeredDelta * centeredDelta
        let baseThumbPos = clamp(quintic * 0.66 + dwellCurve * 0.34, 0, 1)
        let thumbPosition = baseThumbPos + overshoot

        // Smooth transit velocity pulse: exact 0 at p = 0.0, 0.5 (pure circle), and 1.0; peaks at 0.25 & 0.75.
        let lobeWave = sin(p * .pi * 2.0)
        let transitPulse = lobeWave * lobeWave
        let thumbStretchX = 1.0 + 0.048 * transitPulse
        let thumbSquashY = 1.0 - 0.024 * transitPulse

        // Broad, unmistakable center totality bell peaking at p = 0.5, strictly 0 at both endpoints.
        let distFromCenter = abs(p - 0.5) * 2.0
        let eclipseBell = pow(max(0, 1.0 - smootherstep(0.0, 0.88, distFromCenter)), 1.15)
        let coronaCore = pow(max(0, 1.0 - smootherstep(0.0, 0.72, distFromCenter)), 1.35)

        // Jewel-like optical breath at center totality.
        let thumbScale = 1.0 + 0.055 * coronaCore

        // Surface luminance shift: stays bright celadon near light, deepens across center totality,
        // settles into sculpted smoked-obsidian jade.
        let darkMix = smootherstep(0.08, 0.78, p)

        // Sun rays retract inward with a graceful 22.5° twist; core swells seamlessly into eclipse umbra.
        let sunStrength = 1.0 - smootherstep(0.24, 0.46, p)
        let sunRayExtension = 1.0 - smootherstep(0.05, 0.40, p)
        let sunRayTwist = (1.0 - sunRayExtension) * (.pi / 8.0)

        // Crescent Moon unfolds organically out of the glowing eclipse rim across p ∈ [0.54, 0.92].
        let moonStrength = smootherstep(0.54, 0.80, p)
        let moonCrescentCarve = smootherstep(0.50, 0.92, p)
        // Companion quiet 4-point star (`✦`) blooms softly as the crescent docks into dark mode.
        let moonStarStrength = smootherstep(0.68, 0.96, p)

        // Diamond-ring specular flare sweeps smoothly along the right/lower-right rim during totality.
        let diamondFlareIntensity = pow(max(0, 1.0 - smootherstep(0.0, 0.62, distFromCenter)), 1.25)
        let diamondFlareAngle = -.pi * 0.58 + (p - 0.5) * (.pi * 1.45)

        // Opposite track ghost outlines fade out immediately on departure and bloom softly once docked.
        let ghostMoonOpacity = 1.0 - smootherstep(0.0, 0.22, p)
        let ghostSunOpacity = smootherstep(0.78, 1.0, p)

        return JadeEclipseTogglePhaseState(
            progress: p,
            thumbPosition: thumbPosition,
            thumbScale: thumbScale,
            thumbStretchX: thumbStretchX,
            thumbSquashY: thumbSquashY,
            darkMix: darkMix,
            sunStrength: sunStrength,
            sunRayExtension: sunRayExtension,
            sunRayTwist: sunRayTwist,
            eclipseIntensity: eclipseBell,
            diamondFlareIntensity: diamondFlareIntensity,
            diamondFlareAngle: diamondFlareAngle,
            moonStrength: moonStrength,
            moonCrescentCarve: moonCrescentCarve,
            moonStarStrength: moonStarStrength,
            ghostSunOpacity: ghostSunOpacity,
            ghostMoonOpacity: ghostMoonOpacity
        )
    }

    private static func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        min(max(value, lower), upper)
    }

    /// Perlin C² quintic smootherstep (`6t⁵ - 15t⁴ + 10t³`): zero first and second derivative at endpoints.
    private static func smootherstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        guard edge1 > edge0 else { return x < edge0 ? 0 : 1 }
        let t = clamp((x - edge0) / (edge1 - edge0), 0, 1)
        return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
    }
}

// MARK: - Size Presets

/// Sizing presets for `JadeEclipseThemeToggle` aligned with `JadeIconGroup` and settings showcases.
public enum JadeEclipseToggleSize: Sendable {
    /// Compact top-bar pill (`70 × 37 pt`) — exact `37 pt` outer height and `2.5 pt` inset padding
    /// match with `JadeIconGroup` (`32 + 2.5 × 2`), housing a `32 pt` circular porcelain-jade orb.
    case compact
    /// Standard showcase pill (`82 × 42 pt`) for Settings & Design System Gallery.
    case regular
    /// Hero demonstration pill (`118 × 60 pt`) for rich preview contexts.
    case hero

    public var dimensions: CGSize {
        switch self {
        case .compact: CGSize(width: 70, height: 37)
        case .regular: CGSize(width: 82, height: 42)
        case .hero: CGSize(width: 118, height: 60)
        }
    }
}

// MARK: - Nonisolated Animatable Scalar Bridge (Swift 6.2 SE-0470 Safe)

/// Independent single-scalar `Animatable` wrapper using a **nonisolated** conformance
/// (matching `JadeIconSystem.JadeAnimatableScalar`), ensuring SwiftUI's nonisolated `AttributeGraph`
/// always recognizes `Animatable` under Swift 6.2 SE-0470 and runs each channel (`progress`,
/// `hoverAmount`, `pressAmount`) on its own uninterrupted 120 Hz spring curve with 0% idle CPU.
public struct JadeEclipseAnimatableScalar<Content: View>: View, Animatable {
    public nonisolated var value: CGFloat
    private let content: (CGFloat) -> Content

    public nonisolated var animatableData: CGFloat {
        get { value }
        set { value = newValue }
    }

    public init(value: CGFloat, @ViewBuilder content: @escaping (CGFloat) -> Content) {
        self.value = value
        self.content = content
    }

    public var body: some View {
        content(value)
    }
}

// MARK: - Exposed Snapshot Renderer (Unit Tests & Visual Proofs)

/// Exposed for deterministic visual proofs & unit snapshot tests at arbitrary `progress ∈ [0, 1]`.
public struct JadeEclipseToggleSnapshotView: View {
    public let progress: CGFloat
    public let size: JadeEclipseToggleSize
    public let accent: JadeMaterial
    public let surfacePalette: JadeSurfacePalette
    public let reduceTransparency: Bool
    public let increasedContrast: Bool

    public init(
        progress: CGFloat,
        size: JadeEclipseToggleSize = .hero,
        accent: JadeMaterial = .celadonJade,
        surfacePalette: JadeSurfacePalette = .celadon,
        reduceTransparency: Bool = false,
        increasedContrast: Bool = false
    ) {
        self.progress = progress
        self.size = size
        self.accent = accent
        self.surfacePalette = surfacePalette
        self.reduceTransparency = reduceTransparency
        self.increasedContrast = increasedContrast
    }

    public var body: some View {
        JadeEclipseToggleCanvas(
            progress: progress,
            hoverAmount: 0,
            pressAmount: 0,
            accent: accent,
            surfacePalette: surfacePalette,
            flat: reduceTransparency || increasedContrast,
            size: size.dimensions
        )
    }
}

// MARK: - Pure Synchronous Circular Celadon-Jade Canvas Renderer (Zero Idle CPU)

/// Pure synchronous `Canvas` view rendering the Circular Celadon-Jade Solar Eclipse theme switch.
///
/// Strictly adheres to `MOTION_STANDARD.md` V3.0 & `JADE_UI_STANDARD.md`:
/// - Driven externally by independent nonisolated `JadeEclipseAnimatableScalar` bridges -> 0% idle CPU.
/// - Zero `TimelineView`, zero `Timer`, zero `CADisplayLink`, zero `Canvas(rendersAsynchronously: true)`,
///   zero `.shadow(.inner)`, zero `GlassEffectContainer: Animatable`.
/// - Trough fill & rim mirror `.jadeSurface(.inset)` across Celadon Light, Obsidian Dark, Obsidian Gold,
///   and flat (`reduceTransparency || forceOpaqueFallback || increasedContrast`) modes.
/// - Active & ghost icons unify with WeavePivot's `JadeIcon` geometry (`朝阳玉轮` + `玄月静息`).
private struct JadeEclipseToggleCanvas: View {
    let progress: CGFloat
    let hoverAmount: CGFloat
    let pressAmount: CGFloat
    let accent: JadeMaterial
    let surfacePalette: JadeSurfacePalette
    let flat: Bool
    let size: CGSize

    private var isObsidianGold: Bool {
        surfacePalette == .obsidianGold
    }

    /// Exact inset padding matching `JadeIconGroup` (`2.5 pt` at `37 pt` compact height -> `32 pt` orb).
    private func insetPadding(for canvasSize: CGSize) -> CGFloat {
        max(2.5, canvasSize.height * (2.5 / 37.0))
    }

    var body: some View {
        Canvas { ctx, canvasSize in
            let state = JadeEclipseTogglePhaseState.evaluate(progress: progress)
            drawJadeInsetTrack(in: &ctx, size: canvasSize, state: state)
            drawGhostSlots(in: &ctx, size: canvasSize, state: state)
            drawCircularJadeOrb(in: &ctx, size: canvasSize, state: state)
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: 1. Carved `.inset` Jade Trough (Exact Parity with `JadeIconGroup`)

    private func drawJadeInsetTrack(
        in ctx: inout GraphicsContext,
        size: CGSize,
        state: JadeEclipseTogglePhaseState
    ) {
        let d = state.darkMix
        let strokeInset: CGFloat = 0.55
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: strokeInset, dy: strokeInset)
        let radius = rect.height * 0.5
        let pill = Path(roundedRect: rect, cornerRadius: radius)

        // Exact `.jadeSurface(.inset)` 3-stop vertical trough fills:
        // - Celadon Light: JadePalette.recessedWell (0.840, 0.935, 0.898) -> milky (0.975, 0.998, 0.988)
        // - Obsidian Dark: black@0.36 -> recessedWell (0.031, 0.063, 0.055) -> celadonMist (0.043, 0.086, 0.078)
        // - Obsidian Gold: velvet obsidian (0.034..0.072) with champagne-gold silk bevel
        let lightStop0 = flat ? rgb(0.935, 0.985, 0.964) : rgb(0.840, 0.935, 0.898)
        let lightStop1 = flat ? rgb(0.955, 0.991, 0.976) : rgb(0.840, 0.935, 0.898)
        let lightStop2 = rgb(0.975, 0.998, 0.988)
        let lightA0: CGFloat = flat ? 1.0 : 0.72
        let lightA1: CGFloat = flat ? 1.0 : 0.60
        let lightA2: CGFloat = flat ? 1.0 : 0.70

        let darkStop0: (CGFloat, CGFloat, CGFloat) = isObsidianGold
            ? (flat ? rgb(0.046, 0.046, 0.045) : rgb(0.034, 0.034, 0.033))
            : (flat ? rgb(0.031, 0.063, 0.055) : rgb(0.006, 0.014, 0.012))
        let darkStop1: (CGFloat, CGFloat, CGFloat) = isObsidianGold
            ? (flat ? rgb(0.057, 0.056, 0.055) : rgb(0.048, 0.048, 0.046))
            : rgb(0.031, 0.063, 0.055)
        let darkStop2: (CGFloat, CGFloat, CGFloat) = isObsidianGold
            ? (flat ? rgb(0.068, 0.067, 0.065) : rgb(0.072, 0.071, 0.069))
            : rgb(0.043, 0.086, 0.078)
        let darkA0: CGFloat = flat ? 1.0 : (isObsidianGold ? 0.96 : 0.70)
        let darkA1: CGFloat = flat ? 1.0 : (isObsidianGold ? 0.94 : 0.88)
        let darkA2: CGFloat = flat ? 1.0 : (isObsidianGold ? 0.90 : 0.80)

        let topColor = mixColor(lightStop0, darkStop0, t: d, alpha: lerp(lightA0, darkA0, d))
        let midColor = mixColor(lightStop1, darkStop1, t: d, alpha: lerp(lightA1, darkA1, d))
        let bottomColor = mixColor(lightStop2, darkStop2, t: d, alpha: lerp(lightA2, darkA2, d))

        ctx.fill(
            pill,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: topColor, location: 0.00),
                    .init(color: midColor, location: 0.22),
                    .init(color: bottomColor, location: 1.00),
                ]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            )
        )

        // Subtle recessed inner well glaze (zero `.shadow(.inner)`, disabled in flat mode).
        if !flat {
            let channelRect = rect.insetBy(dx: 1.15, dy: 1.15)
            let channelPill = Path(roundedRect: channelRect, cornerRadius: channelRect.height * 0.5)
            let innerTop = mixColor(
                rgb(0.090, 0.416, 0.310),
                isObsidianGold ? rgb(0.0, 0.0, 0.0) : rgb(0.0, 0.02, 0.02),
                t: d,
                alpha: lerp(0.10, 0.34, d)
            )
            let innerBottom = mixColor(
                rgb(1.0, 1.0, 1.0),
                isObsidianGold ? rgb(0.922, 0.784, 0.494) : rgb(0.45, 0.82, 0.72),
                t: d,
                alpha: lerp(0.55, isObsidianGold ? 0.14 : 0.10, d)
            )
            ctx.stroke(
                channelPill,
                with: .linearGradient(
                    Gradient(colors: [innerTop, Color.clear, innerBottom]),
                    startPoint: CGPoint(x: channelRect.midX, y: channelRect.minY),
                    endPoint: CGPoint(x: channelRect.midX, y: channelRect.maxY)
                ),
                lineWidth: max(0.95, size.height * 0.030)
            )
        }

        // Atmospheric corona wash breathing inside the recessed trough during center totality.
        if state.eclipseIntensity > 0.01 && !flat {
            let glowCenter = CGPoint(x: rect.midX, y: rect.midY)
            let glowRadius = rect.height * 1.02
            let warmCorona = Color(
                red: isObsidianGold ? 0.995 : 1.00,
                green: isObsidianGold ? 0.880 : 0.86,
                blue: isObsidianGold ? 0.560 : 0.50,
                opacity: Double(0.30 * state.eclipseIntensity)
            )
            let accentCorona = isObsidianGold
                ? Color(red: 0.922, green: 0.784, blue: 0.494, opacity: Double(0.18 * state.eclipseIntensity))
                : Color(red: 0.42, green: 0.88, blue: 0.74, opacity: Double(0.18 * state.eclipseIntensity))
            ctx.drawLayer { layer in
                layer.clip(to: pill)
                layer.fill(
                    Path(ellipseIn: CGRect(
                        x: glowCenter.x - glowRadius,
                        y: glowCenter.y - glowRadius,
                        width: glowRadius * 2,
                        height: glowRadius * 2
                    )),
                    with: .radialGradient(
                        Gradient(colors: [warmCorona, accentCorona, Color.clear]),
                        center: glowCenter,
                        startRadius: 0,
                        endRadius: glowRadius
                    )
                )
            }
        }

        // Exact `.jadeSurface(.inset)` outer stroke:
        // - Obsidian Gold: champagne-gold silk diagonal bevel (brightened softly on hover).
        // - Celadon Light/Dark: top-to-bottom recessed lip (`deep@0.14 -> white@0.88` light; `black@0.42 -> white@0.14` dark).
        if isObsidianGold && d > 0.35 {
            let goldFactor = clamp((d - 0.35) / 0.65, 0, 1)
            let hoverBoost = hoverAmount * 0.16
            if flat {
                ctx.stroke(
                    pill,
                    with: .color(Color(red: 0.922, green: 0.784, blue: 0.494, opacity: Double(0.62 * goldFactor))),
                    lineWidth: 1.05
                )
            } else {
                let c0 = Color(red: 0.995, green: 0.918, blue: 0.720, opacity: Double((0.50 + hoverBoost) * goldFactor))
                let c1 = Color(red: 0.922, green: 0.784, blue: 0.494, opacity: Double((0.38 + hoverBoost * 0.85) * goldFactor))
                let c2 = Color(red: 0.740, green: 0.565, blue: 0.285, opacity: Double((0.42 + hoverBoost * 0.95) * goldFactor))
                ctx.stroke(
                    pill,
                    with: .linearGradient(
                        Gradient(colors: [c0, c1, c2]),
                        startPoint: CGPoint(x: rect.minX, y: rect.minY),
                        endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                    ),
                    lineWidth: 1.05
                )
            }
        } else {
            let hoverBoost = hoverAmount * 0.10
            let rimTop: Color
            let rimBottom: Color
            if flat {
                rimTop = mixColor(rgb(0.090, 0.416, 0.310), rgb(0.282, 0.722, 0.588), t: d, alpha: 0.38)
                rimBottom = rimTop
            } else {
                rimTop = mixColor(
                    rgb(0.090, 0.416, 0.310),
                    rgb(0.0, 0.0, 0.0),
                    t: d,
                    alpha: lerp(0.15 + hoverBoost * 0.6, 0.44, d)
                )
                rimBottom = mixColor(
                    rgb(1.0, 1.0, 1.0),
                    rgb(1.0, 1.0, 1.0),
                    t: d,
                    alpha: lerp(0.88 + hoverBoost * 0.6, 0.16 + hoverBoost, d)
                )
            }
            ctx.stroke(
                pill,
                with: .linearGradient(
                    Gradient(colors: [rimTop, rimBottom]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                ),
                lineWidth: flat ? 1.0 : 0.92
            )
        }
    }

    // MARK: 2. Unified Inactive Ghost Celestial Slots (Exact `朝阳玉轮` & `玄月静息` Silhouettes)

    private func drawGhostSlots(
        in ctx: inout GraphicsContext,
        size: CGSize,
        state: JadeEclipseTogglePhaseState
    ) {
        let pad = insetPadding(for: size)
        let orbDiameter = size.height - pad * 2.0
        let leftCenter = CGPoint(x: pad + orbDiameter * 0.5, y: size.height * 0.5)
        let rightCenter = CGPoint(x: size.width - pad - orbDiameter * 0.5, y: size.height * 0.5)
        // Matched optical radius with active glyphs inside the orb so active & ghost icons feel one family.
        let glyphRadius = orbDiameter * 0.262
        let strokeW = max(1.22, glyphRadius * 0.155)

        // Left slot: sculpted hollow `朝阳玉轮` Sun visible when docked in Dark mode.
        if state.ghostSunOpacity > 0.01 {
            let inkRGB = isObsidianGold ? rgb(0.922, 0.824, 0.608) : rgb(0.760, 0.915, 0.862)
            let baseAlpha = flat ? 0.68 : 0.54
            let strokeColor = Color(
                red: Double(inkRGB.0),
                green: Double(inkRGB.1),
                blue: Double(inkRGB.2),
                opacity: Double(state.ghostSunOpacity) * baseAlpha
            )
            let tintFill = Color(
                red: Double(inkRGB.0),
                green: Double(inkRGB.1),
                blue: Double(inkRGB.2),
                opacity: Double(state.ghostSunOpacity) * (flat ? 0.14 : 0.11)
            )
            let coreR = glyphRadius * 0.50
            let coreRect = CGRect(
                x: leftCenter.x - coreR,
                y: leftCenter.y - coreR,
                width: coreR * 2,
                height: coreR * 2
            )
            ctx.fill(Path(ellipseIn: coreRect), with: .color(tintFill))
            ctx.stroke(Path(ellipseIn: coreRect), with: .color(strokeColor), lineWidth: strokeW)

            let rayInner = glyphRadius * 0.76
            let rayOuter = glyphRadius * 0.99
            var rays = Path()
            for idx in 0..<8 {
                let angle = CGFloat(idx) * (.pi / 4.0)
                let ca = cos(angle)
                let sa = sin(angle)
                rays.move(to: CGPoint(x: leftCenter.x + ca * rayInner, y: leftCenter.y + sa * rayInner))
                rays.addLine(to: CGPoint(x: leftCenter.x + ca * rayOuter, y: leftCenter.y + sa * rayOuter))
            }
            ctx.stroke(rays, with: .color(strokeColor), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
        }

        // Right slot: exact `玄月静息` bi-arc Crescent Moon + quiet star whisper visible when docked in Light mode.
        if state.ghostMoonOpacity > 0.01 {
            let inkRGB = rgb(0.110, 0.340, 0.278)
            let baseAlpha = flat ? 0.66 : 0.50
            let strokeColor = Color(
                red: Double(inkRGB.0),
                green: Double(inkRGB.1),
                blue: Double(inkRGB.2),
                opacity: Double(state.ghostMoonOpacity) * baseAlpha
            )
            let tintFill = Color(
                red: Double(inkRGB.0),
                green: Double(inkRGB.1),
                blue: Double(inkRGB.2),
                opacity: Double(state.ghostMoonOpacity) * (flat ? 0.13 : 0.09)
            )
            let crescent = biArcCrescentPath(center: rightCenter, radius: glyphRadius * 0.90, carve: 1.0)
            ctx.fill(crescent, with: .color(tintFill))
            ctx.stroke(
                crescent,
                with: .color(strokeColor),
                style: StrokeStyle(lineWidth: strokeW, lineCap: .round, lineJoin: .round)
            )

            // Whisper-delicate companion 4-point star echoing `.focusQuiet`.
            let starCenter = CGPoint(
                x: rightCenter.x + glyphRadius * 0.50,
                y: rightCenter.y - glyphRadius * 0.44
            )
            let star = fourPointStarPath(center: starCenter, radius: glyphRadius * 0.24)
            ctx.fill(
                star,
                with: .color(Color(
                    red: Double(inkRGB.0),
                    green: Double(inkRGB.1),
                    blue: Double(inkRGB.2),
                    opacity: Double(state.ghostMoonOpacity) * (flat ? 0.56 : 0.42)
                ))
            )
        }
    }

    // MARK: 3. Circular 5-Layer 3D Porcelain/Obsidian Jade Cabochon Orb + Eclipse Morph

    private func drawCircularJadeOrb(
        in ctx: inout GraphicsContext,
        size: CGSize,
        state: JadeEclipseTogglePhaseState
    ) {
        let d = state.darkMix
        let pad = insetPadding(for: size)
        let baseDiameter = size.height - pad * 2.0
        let pressScale: CGFloat = lerp(1.0, 0.945, pressAmount)
        let hoverScale: CGFloat = lerp(1.0, 1.022, hoverAmount * (1.0 - pressAmount))
        let combinedScale = state.thumbScale * pressScale * hoverScale

        // True circular orb at rest & totality; subtle liquid-jade micro-stretch during peak transit.
        let orbW = baseDiameter * combinedScale * state.thumbStretchX
        let orbH = baseDiameter * combinedScale * state.thumbSquashY

        let minCenterX = pad + baseDiameter * 0.5
        let maxCenterX = size.width - pad - baseDiameter * 0.5
        let centerX = lerp(minCenterX, maxCenterX, state.thumbPosition)
        let centerY = size.height * 0.5

        let orbRect = CGRect(
            x: centerX - orbW * 0.5,
            y: centerY - orbH * 0.5,
            width: orbW,
            height: orbH
        )
        let orbPath = Path(ellipseIn: orbRect)

        // Resolve harmonized Porcelain-Jade Light cabochon and Sculpted Smoked/Obsidian-Gold Dark cabochon.
        let lightPalette = resolvedLightJadeOrbColors()
        let darkPalette = resolvedDarkJadeOrbColors()
        let eclipseDarken = state.eclipseIntensity * 0.64
        let effectiveDark = clamp(d + eclipseDarken * (1.0 - d * 0.44), 0, 1)

        // Layer 0: Grounded colored jade cast shadow (matches JadeStoneSurface castShadow optics).
        if !flat {
            let shadowRGB = mixRGB(lightPalette.castShadow, darkPalette.castShadow, t: effectiveDark)
            let lightShadowOpacity = lerp(lerp(0.20, 0.28, hoverAmount), 0.14, pressAmount)
            let shadowAlpha = Double(lerp(lightShadowOpacity, 0.50, effectiveDark))
            ctx.drawLayer { shadowLayer in
                shadowLayer.addFilter(
                    .shadow(
                        color: Color(
                            red: Double(shadowRGB.0),
                            green: Double(shadowRGB.1),
                            blue: Double(shadowRGB.2),
                            opacity: shadowAlpha
                        ),
                        radius: max(2.2, size.height * 0.088),
                        x: 0,
                        y: max(1.1, size.height * 0.040)
                    )
                )
                shadowLayer.fill(orbPath, with: .color(Color.black.opacity(0.001)))
            }
        }

        // Layer 1: 5-stop pillowed 3D cabochon jade stone dome gradient.
        let topLip = mixColor(lightPalette.topLip, darkPalette.topLip, t: effectiveDark, alpha: flat ? 1.0 : 0.99)
        let crown = mixColor(lightPalette.crown, darkPalette.crown, t: effectiveDark, alpha: flat ? 1.0 : 0.98)
        let body = mixColor(lightPalette.body, darkPalette.body, t: effectiveDark, alpha: flat ? 1.0 : 0.97)
        let lowerBody = mixColor(lightPalette.lowerBody, darkPalette.lowerBody, t: effectiveDark, alpha: flat ? 1.0 : 0.98)
        let deepEdge = mixColor(lightPalette.deepEdge, darkPalette.deepEdge, t: effectiveDark, alpha: flat ? 1.0 : 0.99)

        ctx.fill(
            orbPath,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: topLip, location: 0.00),
                    .init(color: crown, location: 0.22),
                    .init(color: body, location: 0.58),
                    .init(color: lowerBody, location: 0.86),
                    .init(color: deepEdge, location: 1.00),
                ]),
                startPoint: CGPoint(x: orbRect.midX, y: orbRect.minY),
                endPoint: CGPoint(x: orbRect.midX, y: orbRect.maxY)
            )
        )

        // Clipped cabochon interior: subsurface caustic pool, wet specular crown, and celestial morph.
        ctx.drawLayer { orbLayer in
            orbLayer.clip(to: orbPath)

            if !flat {
                // Layer 2: Lower subsurface transmitted caustic glow pool ("水头" translucent belly glow).
                let baseCaustic = mixRGB(lightPalette.caustic, darkPalette.caustic, t: effectiveDark)
                let coronaTint = isObsidianGold ? rgb(0.995, 0.875, 0.560) : rgb(1.00, 0.87, 0.54)
                let causticRGB: (CGFloat, CGFloat, CGFloat) = state.eclipseIntensity > 0.05
                    ? mixRGB(baseCaustic, coronaTint, t: state.eclipseIntensity * 0.72)
                    : baseCaustic
                let causticPeak = Double(
                    lerp(lerp(0.50, 0.64, hoverAmount), lerp(0.36, 0.50, hoverAmount), effectiveDark)
                        + state.eclipseIntensity * 0.20
                )
                let causticCenter = CGPoint(x: orbRect.midX, y: orbRect.maxY + orbH * 0.05)
                let causticRadius = max(orbW, orbH) * 0.66
                orbLayer.fill(
                    Path(ellipseIn: CGRect(
                        x: causticCenter.x - causticRadius,
                        y: causticCenter.y - causticRadius,
                        width: causticRadius * 2,
                        height: causticRadius * 2
                    )),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(
                                color: Color(
                                    red: Double(causticRGB.0),
                                    green: Double(causticRGB.1),
                                    blue: Double(causticRGB.2),
                                    opacity: causticPeak
                                ),
                                location: 0.0
                            ),
                            .init(
                                color: Color(
                                    red: Double(causticRGB.0),
                                    green: Double(causticRGB.1),
                                    blue: Double(causticRGB.2),
                                    opacity: causticPeak * 0.32
                                ),
                                location: 0.50
                            ),
                            .init(color: Color.clear, location: 1.0),
                        ]),
                        center: causticCenter,
                        startRadius: 0,
                        endRadius: causticRadius
                    )
                )

                // Layer 3: Wet-polished cabochon specular crown sheen at top dome.
                let crownCenter = CGPoint(x: orbRect.midX, y: orbRect.minY + orbH * 0.16)
                let crownPeak = Double(lerp(0.72, 0.36, pressAmount) * lerp(1.0, 0.36, effectiveDark))
                let crownRect = CGRect(
                    x: orbRect.minX + orbW * 0.15,
                    y: orbRect.minY + orbH * 0.04,
                    width: orbW * 0.70,
                    height: orbH * 0.42
                )
                orbLayer.fill(
                    Path(ellipseIn: crownRect),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color.white.opacity(crownPeak), location: 0.0),
                            .init(color: Color.white.opacity(crownPeak * 0.28), location: 0.52),
                            .init(color: Color.clear, location: 1.0),
                        ]),
                        center: crownCenter,
                        startRadius: 0,
                        endRadius: orbW * 0.40
                    )
                )
            }

            // Centerpiece celestial morph inside the circular jade orb.
            let glyphCenter = CGPoint(x: centerX, y: centerY)
            let glyphRadius = baseDiameter * 0.274
            drawCelestialMorph(
                in: &orbLayer,
                center: glyphCenter,
                radius: glyphRadius,
                lightPalette: lightPalette,
                darkPalette: darkPalette,
                state: state
            )
        }

        // Layer 4: Sculpted jade bevel catch-light border (porcelain white / champagne gold / eclipse corona).
        let darkRimTopRGB = isObsidianGold ? rgb(0.995, 0.918, 0.720) : rgb(0.720, 0.935, 0.875)
        let rimTop = mixColor(
            rgb(1.0, 1.0, 1.0),
            darkRimTopRGB,
            t: effectiveDark,
            alpha: flat ? 0.78 : lerp(0.96, isObsidianGold ? 0.62 : 0.52, effectiveDark) + hoverAmount * 0.12
        )
        let rimMid: Color
        if state.eclipseIntensity > 0.04 {
            rimMid = Color(
                red: 1.0,
                green: 0.90,
                blue: 0.60,
                opacity: Double(0.28 + 0.64 * state.eclipseIntensity)
            )
        } else if isObsidianGold && effectiveDark > 0.5 {
            rimMid = Color(red: 0.922, green: 0.784, blue: 0.494, opacity: Double(flat ? 0.55 : 0.34))
        } else {
            rimMid = mixColor(
                lightPalette.deepEdge,
                darkPalette.caustic,
                t: effectiveDark,
                alpha: flat ? 0.58 : lerp(0.28, 0.22, effectiveDark)
            )
        }
        let rimBotRGB = mixRGB(lightPalette.caustic, darkPalette.caustic, t: effectiveDark)
        let rimBot = Color(
            red: Double(rimBotRGB.0),
            green: Double(rimBotRGB.1),
            blue: Double(rimBotRGB.2),
            opacity: Double(flat ? 0.68 : lerp(0.74, isObsidianGold ? 0.62 : 0.48, effectiveDark))
        )
        ctx.stroke(
            orbPath,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: rimTop, location: 0.0),
                    .init(color: rimMid, location: 0.50),
                    .init(color: rimBot, location: 1.0),
                ]),
                startPoint: CGPoint(x: orbRect.midX, y: orbRect.minY),
                endPoint: CGPoint(x: orbRect.midX, y: orbRect.maxY)
            ),
            lineWidth: max(1.0, size.height * 0.030)
        )
    }

    // MARK: 4. Continuous Celestial Morph (`朝阳玉轮` Sun <-> Solar Eclipse Corona <-> `玄月静息` Crescent)

    private func drawCelestialMorph(
        in ctx: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        lightPalette: JadeOrbPalette,
        darkPalette: JadeOrbPalette,
        state: JadeEclipseTogglePhaseState
    ) {
        // 1. Total Solar Eclipse: 3-band luminous white-gold/celadon (or champagne-gold) corona,
        //    velvet ink-jade umbra, and orbiting 4-point diamond-ring glint.
        if state.eclipseIntensity > 0.01 {
            let e = state.eclipseIntensity
            let discRadius = radius * lerp(0.82, 0.94, e)

            // Outer warm imperial-gold + soft celadon atmospheric corona halo.
            let haloRadius = discRadius * 2.30
            let outerMistColor = isObsidianGold
                ? Color(red: 0.922, green: 0.784, blue: 0.494, opacity: Double(0.24 * e))
                : Color(red: 0.52, green: 0.94, blue: 0.82, opacity: Double(0.18 * e))
            ctx.fill(
                Path(ellipseIn: CGRect(
                    x: center.x - haloRadius,
                    y: center.y - haloRadius,
                    width: haloRadius * 2,
                    height: haloRadius * 2
                )),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: Color.clear, location: 0.30),
                        .init(color: Color(red: 1.0, green: 0.95, blue: 0.76, opacity: Double(0.90 * e)), location: 0.43),
                        .init(color: Color(red: 0.99, green: 0.80, blue: 0.44, opacity: Double(0.46 * e)), location: 0.60),
                        .init(color: outerMistColor, location: 0.78),
                        .init(color: Color.clear, location: 1.0),
                    ]),
                    center: center,
                    startRadius: 0,
                    endRadius: haloRadius
                )
            )

            // Deep occulting umbra disc.
            let discRect = CGRect(
                x: center.x - discRadius,
                y: center.y - discRadius,
                width: discRadius * 2,
                height: discRadius * 2
            )
            let umbraCore = isObsidianGold
                ? Color(red: 0.025, green: 0.024, blue: 0.022, opacity: Double(0.99 * e))
                : Color(red: 0.018, green: 0.038, blue: 0.035, opacity: Double(0.99 * e))
            let umbraEdge = isObsidianGold
                ? Color(red: 0.070, green: 0.062, blue: 0.048, opacity: Double(0.96 * e))
                : Color(red: 0.055, green: 0.098, blue: 0.090, opacity: Double(0.96 * e))
            ctx.fill(
                Path(ellipseIn: discRect),
                with: .radialGradient(
                    Gradient(colors: [umbraCore, umbraEdge]),
                    center: center,
                    startRadius: 0,
                    endRadius: discRadius
                )
            )

            // Razor-crisp conic corona ring rotating in sync with the diamond-ring glint.
            let ringStroke = max(1.30, radius * 0.22)
            let coolArc = isObsidianGold
                ? Color(red: 0.960, green: 0.855, blue: 0.610, opacity: Double(0.84 * e))
                : Color(red: 0.68, green: 0.96, blue: 0.86, opacity: Double(0.72 * e))
            ctx.stroke(
                Path(ellipseIn: discRect),
                with: .conicGradient(
                    Gradient(colors: [
                        Color(red: 1.00, green: 0.99, blue: 0.93, opacity: Double(1.00 * e)),
                        Color(red: 1.00, green: 0.84, blue: 0.48, opacity: Double(0.88 * e)),
                        coolArc,
                        Color(red: 1.00, green: 0.99, blue: 0.93, opacity: Double(1.00 * e)),
                    ]),
                    center: center,
                    angle: .radians(Double(state.diamondFlareAngle))
                ),
                lineWidth: ringStroke
            )

            // Orbiting diamond-ring bloom + sculpted 4-point diamond star glint.
            if state.diamondFlareIntensity > 0.01 {
                let f = state.diamondFlareIntensity
                let flareCenter = CGPoint(
                    x: center.x + cos(state.diamondFlareAngle) * discRadius,
                    y: center.y + sin(state.diamondFlareAngle) * discRadius
                )
                let flareRadius = discRadius * 0.82
                ctx.fill(
                    Path(ellipseIn: CGRect(
                        x: flareCenter.x - flareRadius,
                        y: flareCenter.y - flareRadius,
                        width: flareRadius * 2,
                        height: flareRadius * 2
                    )),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color.white.opacity(Double(1.00 * f)),
                            Color(red: 1.0, green: 0.90, blue: 0.56, opacity: Double(0.76 * f)),
                            Color.clear,
                        ]),
                        center: flareCenter,
                        startRadius: 0,
                        endRadius: flareRadius
                    )
                )

                // Sculpted 4-point diamond glint unified with WeavePivot's `✦` star grammar.
                let star = fourPointStarPath(
                    center: flareCenter,
                    radius: discRadius * 0.54 * f,
                    rotation: state.diamondFlareAngle
                )
                ctx.fill(star, with: .color(Color.white.opacity(Double(0.96 * f))))
            }
        }

        // 2. Active Sculpted `朝阳玉轮` Sun (Two-layer jade sun disc + inner luminous pearl + 8 rounded rays).
        if state.sunStrength > 0.01 {
            let s = state.sunStrength
            let sunInkTop = mixColor(
                lightPalette.glyphHighlight,
                rgb(1.00, 0.93, 0.68),
                t: state.eclipseIntensity * 0.80,
                alpha: s
            )
            let sunInkBot = mixColor(
                lightPalette.foreground,
                rgb(0.96, 0.78, 0.36),
                t: state.eclipseIntensity * 0.82,
                alpha: s
            )
            let rayColor = mixColor(
                lightPalette.foreground,
                rgb(1.00, 0.88, 0.56),
                t: state.eclipseIntensity * 0.82,
                alpha: s
            )

            // Outer sculpted solar disc swelling smoothly into the eclipse umbra as rays pull in.
            let coreRadius = radius * lerp(0.90, 0.52, state.sunRayExtension)
            let coreRect = CGRect(
                x: center.x - coreRadius,
                y: center.y - coreRadius,
                width: coreRadius * 2,
                height: coreRadius * 2
            )
            ctx.fill(
                Path(ellipseIn: coreRect),
                with: .linearGradient(
                    Gradient(colors: [sunInkTop, sunInkBot]),
                    startPoint: CGPoint(x: coreRect.midX, y: coreRect.minY),
                    endPoint: CGPoint(x: coreRect.midX, y: coreRect.maxY)
                )
            )

            // Luminous inner porcelain-glass core mirroring `.brightness`'s `.frontGlass(core)` craft.
            if state.sunRayExtension > 0.08 && !flat {
                let innerPearlR = coreRadius * 0.54
                let innerRect = CGRect(
                    x: center.x - innerPearlR,
                    y: center.y - innerPearlR - coreRadius * 0.05,
                    width: innerPearlR * 2,
                    height: innerPearlR * 2
                )
                let pearlAlpha = Double(s * state.sunRayExtension)
                ctx.fill(
                    Path(ellipseIn: innerRect),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color.white.opacity(0.76 * pearlAlpha), location: 0.0),
                            .init(
                                color: Color(
                                    red: Double(lightPalette.caustic.0),
                                    green: Double(lightPalette.caustic.1),
                                    blue: Double(lightPalette.caustic.2),
                                    opacity: 0.36 * pearlAlpha
                                ),
                                location: 0.72
                            ),
                            .init(color: Color.clear, location: 1.0),
                        ]),
                        center: CGPoint(x: center.x, y: center.y - innerPearlR * 0.22),
                        startRadius: 0,
                        endRadius: innerPearlR * 1.15
                    )
                )
            }

            // 8 bold round-capped capsule rays matching `.brightness` visual weight.
            if state.sunRayExtension > 0.02 {
                let rayInner = coreRadius + radius * 0.23
                let rayLength = radius * 0.28 * state.sunRayExtension
                let rayOuter = rayInner + rayLength
                let strokeW = max(1.48, radius * 0.195)
                var rays = Path()
                for idx in 0..<8 {
                    let angle = CGFloat(idx) * (.pi / 4.0) + state.sunRayTwist
                    let ca = cos(angle)
                    let sa = sin(angle)
                    rays.move(to: CGPoint(x: center.x + ca * rayInner, y: center.y + sa * rayInner))
                    rays.addLine(to: CGPoint(x: center.x + ca * rayOuter, y: center.y + sa * rayOuter))
                }
                ctx.stroke(
                    rays,
                    with: .color(rayColor),
                    style: StrokeStyle(lineWidth: strokeW, lineCap: .round)
                )
            }
        }

        // 3. Active Sculpted `玄月静息` Crescent Moon + Companion 4-Point Star (`✦`).
        //    Uses exact analytic bi-arc intersection geometry (zero `.destinationOut` haze).
        if state.moonStrength > 0.01 {
            let m = state.moonStrength
            let moonRadius = radius * 0.94

            // Soft moonlight halo hugging the lit left crescent limb.
            if !flat {
                let glowCenter = CGPoint(x: center.x - moonRadius * 0.24, y: center.y + moonRadius * 0.10)
                let glowR = moonRadius * 1.72
                let haloPrimary = isObsidianGold
                    ? Color(red: 0.995, green: 0.918, blue: 0.720, opacity: Double(0.32 * m))
                    : Color(red: 0.920, green: 0.990, blue: 0.955, opacity: Double(0.28 * m))
                let haloSecondary = Color(
                    red: Double(darkPalette.caustic.0),
                    green: Double(darkPalette.caustic.1),
                    blue: Double(darkPalette.caustic.2),
                    opacity: Double(0.18 * m)
                )
                ctx.fill(
                    Path(ellipseIn: CGRect(
                        x: glowCenter.x - glowR,
                        y: glowCenter.y - glowR,
                        width: glowR * 2,
                        height: glowR * 2
                    )),
                    with: .radialGradient(
                        Gradient(colors: [haloPrimary, haloSecondary, Color.clear]),
                        center: glowCenter,
                        startRadius: 0,
                        endRadius: glowR
                    )
                )
            }

            let crescent = biArcCrescentPath(
                center: center,
                radius: moonRadius,
                carve: state.moonCrescentCarve
            )

            // Two-tone luminous ivory / warm champagne pearl fill matching `.focusQuiet`'s `.frontGlass(crescent)`.
            let moonTop = Color(
                red: Double(darkPalette.glyphHighlight.0),
                green: Double(darkPalette.glyphHighlight.1),
                blue: Double(darkPalette.glyphHighlight.2),
                opacity: Double(m)
            )
            let moonBot = Color(
                red: Double(darkPalette.foreground.0),
                green: Double(darkPalette.foreground.1),
                blue: Double(darkPalette.foreground.2),
                opacity: Double(m)
            )
            ctx.fill(
                crescent,
                with: .linearGradient(
                    Gradient(colors: [moonTop, moonBot]),
                    startPoint: CGPoint(x: center.x - moonRadius * 0.6, y: center.y - moonRadius),
                    endPoint: CGPoint(x: center.x + moonRadius * 0.6, y: center.y + moonRadius)
                )
            )

            // Subtle wet-glass bevel edge highlight around the crescent rim.
            if !flat {
                ctx.stroke(
                    crescent,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.white.opacity(Double(0.78 * m)),
                            Color.white.opacity(Double(0.14 * m)),
                        ]),
                        startPoint: CGPoint(x: center.x - moonRadius, y: center.y - moonRadius),
                        endPoint: CGPoint(x: center.x + moonRadius, y: center.y + moonRadius)
                    ),
                    style: StrokeStyle(lineWidth: max(0.55, radius * 0.065), lineJoin: .round)
                )
            }

            // Quiet 4-point companion star (`✦`) blossoming inside the crescent hollow on settle.
            if state.moonStarStrength > 0.01 {
                let st = state.moonStarStrength
                let starCenter = CGPoint(
                    x: center.x + moonRadius * 0.50,
                    y: center.y - moonRadius * 0.44
                )
                let starRadius = moonRadius * lerp(0.10, 0.28, st)
                let starPath = fourPointStarPath(center: starCenter, radius: starRadius)
                ctx.fill(
                    starPath,
                    with: .color(Color(
                        red: Double(darkPalette.glyphHighlight.0),
                        green: Double(darkPalette.glyphHighlight.1),
                        blue: Double(darkPalette.glyphHighlight.2),
                        opacity: Double(0.95 * st)
                    ))
                )
            }
        }
    }

    // MARK: Unified Analytic Geometry Helpers (`玄月静息` Bi-Arc Crescent & `✦` 4-Point Star)

    /// Exact analytic circle-circle intersection crescent mirroring `JadeIconPathsActions.swift` (`.focusQuiet`).
    ///
    /// - `carve = 0`: razor-luminous eclipse-limb crescent hugging the corona rim.
    /// - `carve = 1`: full plump `玄月静息` Song-jade crescent (`offset / outerR == 1.9 / 6.5 ≈ 0.292`).
    private func biArcCrescentPath(center: CGPoint, radius outerR: CGFloat, carve: CGFloat) -> Path {
        let clampedCarve = clamp(carve, 0, 1)
        let aBot: CGFloat = 35.0 * .pi / 180.0
        let aTop: CGFloat = 285.0 * .pi / 180.0
        let pBot = CGPoint(x: center.x + outerR * cos(aBot), y: center.y + outerR * sin(aBot))
        let pTop = CGPoint(x: center.x + outerR * cos(aTop), y: center.y + outerR * sin(aTop))
        let mid = CGPoint(x: (pBot.x + pTop.x) * 0.5, y: (pBot.y + pTop.y) * 0.5)
        let chordLen = hypot(pBot.x - pTop.x, pBot.y - pTop.y)
        guard chordLen > 0.001 else { return Path() }

        let nx = (pBot.y - pTop.y) / chordLen
        let ny = -(pBot.x - pTop.x) / chordLen

        // Smoothly morphs from thin corona crescent (`-0.44r`) to exact `.focusQuiet` fullness (`+0.292r`).
        let offset = outerR * lerp(-0.44, 0.292, clampedCarve)
        let innerC = CGPoint(x: mid.x + nx * offset, y: mid.y + ny * offset)
        let innerR = hypot(pTop.x - innerC.x, pTop.y - innerC.y)
        let innerStart = atan2(pTop.y - innerC.y, pTop.x - innerC.x)
        let innerEnd = atan2(pBot.y - innerC.y, pBot.x - innerC.x)

        return Path { p in
            p.addArc(
                center: center,
                radius: outerR,
                startAngle: .radians(Double(aBot)),
                endAngle: .radians(Double(aTop)),
                clockwise: false
            )
            p.addArc(
                center: innerC,
                radius: innerR,
                startAngle: .radians(Double(innerStart)),
                endAngle: .radians(Double(innerEnd)),
                clockwise: true
            )
            p.closeSubpath()
        }
    }

    /// Sculpted 4-point diamond star (`✦`) matching `.focusQuiet` (`control = ±0.22r`).
    private func fourPointStarPath(
        center: CGPoint,
        radius r: CGFloat,
        rotation: CGFloat = 0
    ) -> Path {
        guard r > 0.1 else { return Path() }
        let raw = Path { p in
            p.move(to: CGPoint(x: 0, y: -r))
            p.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: r * 0.22, y: -r * 0.22))
            p.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: r * 0.22, y: r * 0.22))
            p.addQuadCurve(to: CGPoint(x: -r, y: 0), control: CGPoint(x: -r * 0.22, y: r * 0.22))
            p.addQuadCurve(to: CGPoint(x: 0, y: -r), control: CGPoint(x: -r * 0.22, y: -r * 0.22))
            p.closeSubpath()
        }
        var transform = CGAffineTransform(translationX: center.x, y: center.y)
        if abs(rotation) > 0.0001 {
            transform = transform.rotated(by: rotation)
        }
        return raw.applying(transform)
    }

    // MARK: Jade Orb Palette Resolvers (Harmonized with `JadeStoneSurface` & `JadeObsidianSculptedSurface`)

    private struct JadeOrbPalette {
        let topLip: (CGFloat, CGFloat, CGFloat)
        let crown: (CGFloat, CGFloat, CGFloat)
        let body: (CGFloat, CGFloat, CGFloat)
        let lowerBody: (CGFloat, CGFloat, CGFloat)
        let deepEdge: (CGFloat, CGFloat, CGFloat)
        let caustic: (CGFloat, CGFloat, CGFloat)
        let castShadow: (CGFloat, CGFloat, CGFloat)
        let glyphHighlight: (CGFloat, CGFloat, CGFloat)
        let foreground: (CGFloat, CGFloat, CGFloat)
    }

    /// Luminous porcelain-celadon cabochon orb in Light mode — harmonizes directly with `JadeIconGroup`
    /// (`muttonFatWhite` porcelain balance delicately infused with the active `JadeMaterial` accent).
    private func resolvedLightJadeOrbColors() -> JadeOrbPalette {
        switch accent {
        case .blueWater:
            return JadeOrbPalette(
                topLip: (0.992, 0.998, 1.000),
                crown: (0.942, 0.978, 1.000),
                body: (0.855, 0.935, 0.992),
                lowerBody: (0.728, 0.865, 0.968),
                deepEdge: (0.612, 0.798, 0.935),
                caustic: (0.945, 0.988, 1.000),
                castShadow: (0.145, 0.440, 0.740),
                glyphHighlight: (0.165, 0.505, 0.845),
                foreground: (0.075, 0.295, 0.560)
            )
        case .amberHoney:
            return JadeOrbPalette(
                topLip: (1.000, 0.995, 0.978),
                crown: (0.996, 0.970, 0.900),
                body: (0.978, 0.916, 0.768),
                lowerBody: (0.928, 0.822, 0.598),
                deepEdge: (0.865, 0.735, 0.468),
                caustic: (1.000, 0.982, 0.912),
                castShadow: (0.580, 0.390, 0.110),
                glyphHighlight: (0.795, 0.520, 0.080),
                foreground: (0.455, 0.255, 0.032)
            )
        case .roseHibiscus:
            return JadeOrbPalette(
                topLip: (1.000, 0.990, 0.994),
                crown: (0.995, 0.948, 0.965),
                body: (0.975, 0.875, 0.912),
                lowerBody: (0.920, 0.768, 0.828),
                deepEdge: (0.862, 0.678, 0.752),
                caustic: (1.000, 0.960, 0.976),
                castShadow: (0.580, 0.260, 0.405),
                glyphHighlight: (0.785, 0.310, 0.505),
                foreground: (0.465, 0.135, 0.275)
            )
        case .lavenderViolet:
            return JadeOrbPalette(
                topLip: (0.994, 0.990, 1.000),
                crown: (0.958, 0.942, 0.998),
                body: (0.895, 0.862, 0.985),
                lowerBody: (0.802, 0.752, 0.945),
                deepEdge: (0.725, 0.662, 0.905),
                caustic: (0.972, 0.960, 1.000),
                castShadow: (0.395, 0.275, 0.680),
                glyphHighlight: (0.475, 0.345, 0.820),
                foreground: (0.265, 0.165, 0.545)
            )
        case .cinnabarRed:
            return JadeOrbPalette(
                topLip: (1.000, 0.990, 0.988),
                crown: (0.995, 0.944, 0.935),
                body: (0.972, 0.865, 0.848),
                lowerBody: (0.915, 0.752, 0.724),
                deepEdge: (0.855, 0.658, 0.625),
                caustic: (1.000, 0.958, 0.950),
                castShadow: (0.600, 0.235, 0.190),
                glyphHighlight: (0.810, 0.295, 0.245),
                foreground: (0.495, 0.135, 0.105)
            )
        case .obsidianGold:
            return JadeOrbPalette(
                topLip: (1.000, 0.994, 0.972),
                crown: (0.988, 0.964, 0.898),
                body: (0.948, 0.898, 0.772),
                lowerBody: (0.872, 0.790, 0.618),
                deepEdge: (0.795, 0.692, 0.490),
                caustic: (1.000, 0.980, 0.918),
                castShadow: (0.460, 0.355, 0.165),
                glyphHighlight: (0.695, 0.515, 0.195),
                foreground: (0.355, 0.235, 0.068)
            )
        default:
            // Signature Porcelain-Celadon Jade (`温润青玉珠` — harmonizes directly with `JadeIconGroup`
            // `.muttonFatWhite` & `.celadonJade` / `.imperialEmerald` surfaces without clashing neon green).
            return JadeOrbPalette(
                topLip: (0.994, 1.000, 0.998),
                crown: (0.950, 0.990, 0.976),
                body: (0.870, 0.956, 0.924),
                lowerBody: (0.758, 0.895, 0.845),
                deepEdge: (0.665, 0.840, 0.778),
                caustic: (0.952, 1.000, 0.980),
                castShadow: (0.090, 0.416, 0.310),
                glyphHighlight: (0.145, 0.565, 0.425),
                foreground: (0.055, 0.345, 0.255)
            )
        }
    }

    /// Sculpted Smoked-Obsidian Jade / Velvet Obsidian-Gold cabochon orb in Dark mode.
    private func resolvedDarkJadeOrbColors() -> JadeOrbPalette {
        if isObsidianGold || accent == .obsidianGold {
            // Exact `JadeObsidianPalette.regularObsidianSpec` ink-nephrite + liquid champagne gold caustic.
            return JadeOrbPalette(
                topLip: (0.245, 0.232, 0.206),
                crown: (0.172, 0.162, 0.144),
                body: (0.106, 0.100, 0.090),
                lowerBody: (0.068, 0.064, 0.058),
                deepEdge: (0.044, 0.041, 0.037),
                caustic: (0.945, 0.815, 0.525),
                castShadow: (0.015, 0.012, 0.008),
                glyphHighlight: (1.000, 0.968, 0.878),
                foreground: (0.940, 0.835, 0.595)
            )
        }

        // Accent-harmonized subsurface caustic inside smoked dark-nephrite jade cabochon.
        let causticAccent: (CGFloat, CGFloat, CGFloat) = switch accent {
        case .blueWater: (0.360, 0.720, 0.960)
        case .amberHoney: (0.920, 0.735, 0.360)
        case .roseHibiscus: (0.920, 0.545, 0.695)
        case .lavenderViolet: (0.695, 0.595, 0.960)
        case .cinnabarRed: (0.920, 0.495, 0.445)
        default: (0.320, 0.745, 0.620)
        }

        return JadeOrbPalette(
            topLip: (0.205, 0.345, 0.304),
            crown: (0.138, 0.258, 0.228),
            body: (0.088, 0.184, 0.162),
            lowerBody: (0.055, 0.125, 0.112),
            deepEdge: (0.036, 0.086, 0.078),
            caustic: causticAccent,
            castShadow: (0.008, 0.030, 0.026),
            glyphHighlight: (1.000, 0.996, 0.985),
            foreground: (0.895, 0.972, 0.946)
        )
    }

    // MARK: Scalar & Color Helpers

    private func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
        (r, g, b)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    private func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        min(max(value, lower), upper)
    }

    private func mixRGB(
        _ a: (CGFloat, CGFloat, CGFloat),
        _ b: (CGFloat, CGFloat, CGFloat),
        t: CGFloat
    ) -> (CGFloat, CGFloat, CGFloat) {
        let clamped = clamp(t, 0, 1)
        return (
            lerp(a.0, b.0, clamped),
            lerp(a.1, b.1, clamped),
            lerp(a.2, b.2, clamped)
        )
    }

    private func mixColor(
        _ a: (CGFloat, CGFloat, CGFloat),
        _ b: (CGFloat, CGFloat, CGFloat),
        t: CGFloat,
        alpha: CGFloat
    ) -> Color {
        let mixed = mixRGB(a, b, t: t)
        return Color(
            red: Double(mixed.0),
            green: Double(mixed.1),
            blue: Double(mixed.2),
            opacity: Double(clamp(alpha, 0, 1))
        )
    }
}

// MARK: - Public Control: JadeEclipseThemeToggle

/// Signature Circular Celadon-Jade Solar Eclipse Light ↔ Dark theme switch.
///
/// Clicking toggles immediately between Celadon Light and Obsidian Dark, passing the exact
/// screen-space click origin so `JadeWindowThemeTransitionCoordinator` launches its synchronized
/// golden-celadon corona wavefront reveal right from the orb.
///
/// Supports:
/// - True 120 Hz per-frame SwiftUI interpolation via nonisolated `JadeEclipseAnimatableScalar` bridges
///   (immune to Swift 6.2 SE-0470 `@MainActor Animatable` conformance rejection).
/// - Independent spring channels for `progress` (780 ms eclipse sweep), `hover` (110 ms), and `press` (150 ms).
/// - Interruptible rapid clicking with velocity-preserving mid-flight retargeting.
/// - Full system adaptation across `jadeSurfacePalette` (`.celadon` & `.obsidianGold`), all 10 `JadeMaterial`
///   accents, keyboard focus ring (`.jadeFocusRing`), `accessibilityReduceMotion`, `MotionRhythm.reduced`,
///   `accessibilityReduceTransparency`, `jadeForceOpaqueFallback`, and `colorSchemeContrast == .increased`.
public struct JadeEclipseThemeToggle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    /// Resolved dark state (`false = Celadon Light`, `true = Obsidian Dark`).
    public let isDark: Bool
    /// Visual sizing preset (`.compact` = `70 × 37 pt` matching `JadeIconGroup`, `.regular`, `.hero`).
    public let size: JadeEclipseToggleSize
    /// Localized accessibility label and tooltip title.
    public let title: String
    /// Localized accessibility value describing the active theme state.
    public let stateValue: String
    /// Tooltip placement edge (`nil` disables tooltip).
    public let tooltipPlacement: JadeTooltipPlacement?
    /// Invoked on activation with the new target `isDark` boolean and exact screen-space origin (if available).
    public let onToggle: (Bool, CGPoint?) -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @FocusState private var isFocused: Bool

    public init(
        isDark: Bool,
        size: JadeEclipseToggleSize = .compact,
        title: String,
        stateValue: String = "",
        tooltipPlacement: JadeTooltipPlacement? = .bottom,
        onToggle: @escaping (Bool, CGPoint?) -> Void
    ) {
        self.isDark = isDark
        self.size = size
        self.title = title
        self.stateValue = stateValue
        self.tooltipPlacement = tooltipPlacement
        self.onToggle = onToggle
    }

    public var body: some View {
        let dims = size.dimensions
        let flat = reduceTransparency || forceOpaqueFallback || colorSchemeContrast == .increased
        let targetProgress: CGFloat = isDark ? 1.0 : 0.0
        let targetHover: CGFloat = isHovered ? 1.0 : 0.0
        let targetPress: CGFloat = isPressed ? 1.0 : 0.0

        let progressAnimation = JadeMotion.resolveSpring(
            JadeMotion.Hero.eclipseToggleSpring,
            reduceMotion: reduceMotion
        )
        let hoverAnimation = JadeMotion.resolve(
            JadeMotion.Preset.hover.animation,
            reduceMotion: reduceMotion
        )
        let pressAnimation = JadeMotion.resolve(
            JadeMotion.Preset.interactive.animation,
            reduceMotion: reduceMotion
        )

        let button = Button {
            onToggle(!isDark, currentClickOriginInScreen())
        } label: {
            JadeEclipseAnimatableScalar(value: targetHover) { interpolatedHover in
                JadeEclipseAnimatableScalar(value: targetPress) { interpolatedPress in
                    JadeEclipseAnimatableScalar(value: targetProgress) { interpolatedProgress in
                        JadeEclipseToggleCanvas(
                            progress: interpolatedProgress,
                            hoverAmount: interpolatedHover,
                            pressAmount: interpolatedPress,
                            accent: accentMaterial,
                            surfacePalette: surfacePalette,
                            flat: flat,
                            size: dims
                        )
                    }
                    .animation(progressAnimation, value: targetProgress)
                }
                .animation(pressAnimation, value: targetPress)
            }
            .animation(hoverAnimation, value: targetHover)
            .contentShape(Capsule())
        }
        .buttonStyle(EclipsePressTrackingButtonStyle(isPressed: $isPressed))
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Capsule(), outset: 2)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
        .accessibilityLabel(title)
        .accessibilityValue(stateValue)
        .accessibilityAddTraits(.isButton)

        if let tooltipPlacement {
            button.jadeTooltip(title, placement: tooltipPlacement)
        } else {
            button
        }
    }

    private func currentClickOriginInScreen() -> CGPoint? {
        if let event = NSApp?.currentEvent,
           event.type == .leftMouseUp || event.type == .leftMouseDown {
            return NSEvent.mouseLocation
        }
        return nil
    }
}

private struct EclipsePressTrackingButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in
                isPressed = pressed
            }
    }
}

/// Plain-`CALayer` (`CALayer.contents`) live host for `JadeEclipseThemeToggle` that bypasses macOS 26
/// SwiftUI `Canvas` `RBLayer` triple-buffer VSync stalls (`RB::SharedSurfaceGroup::wait_for_allocations` ->
/// `-[CAContext waitForCommitId:timeout:]`, which otherwise blocks the main thread for 10–14 ms/frame
/// across the 1,030 ms `eclipseToggleSpring`) while keeping 100% pixel parity with `JadeEclipseToggleCanvas`.
public struct JadeIsolatedEclipseThemeToggle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.displayScale) private var displayScale

    public let isDark: Bool
    public let size: JadeEclipseToggleSize
    public let title: String
    public let stateValue: String
    public let tooltipPlacement: JadeTooltipPlacement?
    public let onToggle: (Bool, CGPoint?) -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @FocusState private var isFocused: Bool

    public init(
        isDark: Bool,
        size: JadeEclipseToggleSize = .compact,
        title: String,
        stateValue: String = "",
        tooltipPlacement: JadeTooltipPlacement? = .bottom,
        onToggle: @escaping (Bool, CGPoint?) -> Void
    ) {
        self.isDark = isDark
        self.size = size
        self.title = title
        self.stateValue = stateValue
        self.tooltipPlacement = tooltipPlacement
        self.onToggle = onToggle
    }

    public var body: some View {
        let dims = size.dimensions
        let flat = reduceTransparency || forceOpaqueFallback || colorSchemeContrast == .increased
        let targetProgress: CGFloat = isDark ? 1.0 : 0.0
        let targetHover: CGFloat = isHovered ? 1.0 : 0.0
        let targetPress: CGFloat = isPressed ? 1.0 : 0.0

        let progressAnimation = JadeMotion.resolveSpring(
            JadeMotion.Hero.eclipseToggleSpring,
            reduceMotion: reduceMotion
        )
        let hoverAnimation = JadeMotion.resolve(
            JadeMotion.Preset.hover.animation,
            reduceMotion: reduceMotion
        )
        let pressAnimation = JadeMotion.resolve(
            JadeMotion.Preset.interactive.animation,
            reduceMotion: reduceMotion
        )

        let button = Button {
            onToggle(!isDark, currentClickOriginInScreen())
        } label: {
            JadeEclipseAnimatableScalar(value: targetHover) { interpolatedHover in
                JadeEclipseAnimatableScalar(value: targetPress) { interpolatedPress in
                    JadeEclipseAnimatableScalar(value: targetProgress) { interpolatedProgress in
                        JadeEclipseCALayerCanvasRepresentable(
                            progress: interpolatedProgress,
                            hoverAmount: interpolatedHover,
                            pressAmount: interpolatedPress,
                            accent: accentMaterial,
                            surfacePalette: surfacePalette,
                            flat: flat,
                            size: dims,
                            displayScale: max(1.0, min(3.0, displayScale))
                        )
                        .frame(width: dims.width, height: dims.height)
                    }
                    .animation(progressAnimation, value: targetProgress)
                }
                .animation(pressAnimation, value: targetPress)
            }
            .animation(hoverAnimation, value: targetHover)
            .contentShape(Capsule())
        }
        .buttonStyle(EclipsePressTrackingButtonStyle(isPressed: $isPressed))
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Capsule(), outset: 2)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
        .accessibilityLabel(title)
        .accessibilityValue(stateValue)
        .accessibilityAddTraits(.isButton)

        if let tooltipPlacement {
            button.jadeTooltip(title, placement: tooltipPlacement)
        } else {
            button
        }
    }

    private func currentClickOriginInScreen() -> CGPoint? {
        if let event = NSApp?.currentEvent,
           event.type == .leftMouseUp || event.type == .leftMouseDown {
            return NSEvent.mouseLocation
        }
        return nil
    }
}

private struct JadeEclipseCALayerCanvasRepresentable: NSViewRepresentable {
    let progress: CGFloat
    let hoverAmount: CGFloat
    let pressAmount: CGFloat
    let accent: JadeMaterial
    let surfacePalette: JadeSurfacePalette
    let flat: Bool
    let size: CGSize
    let displayScale: CGFloat

    @MainActor
    final class LayerCanvasView: NSView {
        private var renderer: ImageRenderer<JadeEclipseToggleCanvas>?
        private var lastKey: RenderKey?
        private var restingLightImage: (key: StyleKey, image: CGImage)?
        private var restingDarkImage: (key: StyleKey, image: CGImage)?

        struct StyleKey: Equatable {
            let accent: JadeMaterial
            let surfacePalette: JadeSurfacePalette
            let flat: Bool
            let widthTenths: Int
            let heightTenths: Int
            let scaleTenths: Int
        }

        struct RenderKey: Equatable {
            let progressMilli: Int
            let hoverMilli: Int
            let pressMilli: Int
            let style: StyleKey
        }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.contentsGravity = .resize
            layer?.masksToBounds = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func update(
            progress: CGFloat,
            hoverAmount: CGFloat,
            pressAmount: CGFloat,
            accent: JadeMaterial,
            surfacePalette: JadeSurfacePalette,
            flat: Bool,
            size: CGSize,
            displayScale: CGFloat
        ) {
            let resolvedScale = window?.backingScaleFactor ?? displayScale
            let styleKey = StyleKey(
                accent: accent,
                surfacePalette: surfacePalette,
                flat: flat,
                widthTenths: Int((size.width * 10).rounded()),
                heightTenths: Int((size.height * 10).rounded()),
                scaleTenths: Int((resolvedScale * 10).rounded())
            )
            let renderKey = RenderKey(
                progressMilli: Int((progress * 1000).rounded()),
                hoverMilli: Int((hoverAmount * 500).rounded()),
                pressMilli: Int((pressAmount * 500).rounded()),
                style: styleKey
            )
            guard renderKey != lastKey else { return }
            lastKey = renderKey

            if renderKey.hoverMilli == 0 && renderKey.pressMilli == 0 {
                if renderKey.progressMilli == 0,
                   let cached = restingLightImage, cached.key == styleKey {
                    applyContents(cached.image, scale: resolvedScale)
                    return
                }
                if renderKey.progressMilli == 1000,
                   let cached = restingDarkImage, cached.key == styleKey {
                    applyContents(cached.image, scale: resolvedScale)
                    return
                }
            }

            let canvas = JadeEclipseToggleCanvas(
                progress: progress,
                hoverAmount: hoverAmount,
                pressAmount: pressAmount,
                accent: accent,
                surfacePalette: surfacePalette,
                flat: flat,
                size: size
            )
            let activeRenderer: ImageRenderer<JadeEclipseToggleCanvas>
            if let existing = renderer {
                existing.content = canvas
                activeRenderer = existing
            } else {
                let created = ImageRenderer(content: canvas)
                renderer = created
                activeRenderer = created
            }
            if abs(activeRenderer.scale - resolvedScale) > 0.01 {
                activeRenderer.scale = resolvedScale
            }
            guard let cgImage = activeRenderer.cgImage else { return }
            if renderKey.hoverMilli == 0 && renderKey.pressMilli == 0 {
                if renderKey.progressMilli == 0 {
                    restingLightImage = (styleKey, cgImage)
                } else if renderKey.progressMilli == 1000 {
                    restingDarkImage = (styleKey, cgImage)
                }
            }
            applyContents(cgImage, scale: resolvedScale)
        }

        private func applyContents(_ image: CGImage, scale: CGFloat) {
            guard let layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if abs(layer.contentsScale - scale) > 0.01 {
                layer.contentsScale = scale
            }
            layer.contents = image
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> LayerCanvasView {
        let view = LayerCanvasView(frame: CGRect(origin: .zero, size: size))
        view.update(
            progress: progress,
            hoverAmount: hoverAmount,
            pressAmount: pressAmount,
            accent: accent,
            surfacePalette: surfacePalette,
            flat: flat,
            size: size,
            displayScale: displayScale
        )
        return view
    }

    func updateNSView(_ nsView: LayerCanvasView, context: Context) {
        nsView.update(
            progress: progress,
            hoverAmount: hoverAmount,
            pressAmount: pressAmount,
            accent: accent,
            surfacePalette: surfacePalette,
            flat: flat,
            size: size,
            displayScale: displayScale
        )
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LayerCanvasView, context: Context) -> CGSize? {
        size
    }
}
