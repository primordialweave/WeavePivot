import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Qingyin Horological Kinematics & Physics (`清音 · 器物即控件 / 形变即状态`)

/// Pure kinematic math for the `#1 清音` horological vinyl tourbillon, articulated tonearm,
/// tension soundstring standing wave, knurled crown fine-scrubbing, and compartment shutter morph.
/// Strictly UI-free so all physics and bounds can be deterministically unit-tested.
public enum CelestialTurntableKinematics: Sendable {
    /// Resting park angle (degrees) when paused or idle — tonearm lifts off the vinyl platter.
    public static let parkedTonearmDegrees: Double = -18.0
    /// Outer LP groove engagement angle (degrees) at track progress `0.0`.
    public static let outerGrooveTonearmDegrees: Double = 8.0
    /// Inner run-out groove angle (degrees) at track progress `1.0`.
    public static let innerGrooveTonearmDegrees: Double = 31.0
    /// Lifted park angle (degrees) used by compact celadon pills where resting clearance reads clearly at small scale.
    public static let compactParkedTonearmDegrees: Double = -14.0

    public static func tonearmAngleDegrees(
        isPlaying: Bool,
        isScrubbing: Bool,
        progress: Double
    ) -> Double {
        guard isPlaying || isScrubbing else { return parkedTonearmDegrees }
        let clamped = max(0.0, min(1.0, progress))
        return outerGrooveTonearmDegrees + clamped * (innerGrooveTonearmDegrees - outerGrooveTonearmDegrees)
    }

    /// Maps a drag location inside the square tourbillon coordinate box to a clamped `0...1` playback fraction.
    /// Dragging the stylus tip inward (leftward across the LP grooves) advances progress; outward rewinds.
    public static func scrubFraction(fromLocation point: CGPoint, inDialSize size: CGSize) -> Double {
        let width = max(1.0, Double(size.width))
        let nx = Double(point.x) / width
        let raw = 1.0 - (nx - 0.24) / 0.56
        return max(0.0, min(1.0, raw))
    }

    /// Returns the front and back 3D Y-axis rotation angles (in degrees) for the Qingyin vinyl ↔ lyrics flip deck.
    /// Honors Reduce Motion by staying at `0°` for a pure opacity crossfade.
    public static func flipFaceAngles(isFlipped: Bool, reduceMotion: Bool) -> (front: Double, back: Double) {
        guard !reduceMotion else { return (0, 0) }
        return isFlipped ? (180, 0) : (0, -180)
    }

    /// Computes vertical displacement (`-1...1` normalized) along the acoustic Tension Soundstring
    /// combining a Gaussian standing-wave envelope around `progress` with direct pointer pluck deflection.
    public static func soundstringDisplacement(
        normalizedX x: Double,
        progress: Double,
        isPlaying: Bool,
        phase: Double,
        pluckX: Double? = nil,
        pluckStrength: Double = 0
    ) -> Double {
        let clampedX = max(0.0, min(1.0, x))
        let endTaper = sin(clampedX * Double.pi)
        var displacement = 0.0

        if isPlaying {
            let p = max(0.08, min(0.92, progress))
            let dist = clampedX - p
            let envelope = exp(-(dist * dist) / (2.0 * 0.145 * 0.145))
            let primary = sin((clampedX - p) * 18.0 + phase)
            let harmonic = 0.34 * sin((clampedX - p) * 34.0 - phase * 1.45)
            displacement += (primary + harmonic) * envelope * endTaper
        }

        if let px = pluckX, abs(pluckStrength) > 0.001 {
            let clampedPluck = max(0.05, min(0.95, px))
            let tent: Double = clampedX <= clampedPluck
                ? clampedX / clampedPluck
                : (1.0 - clampedX) / max(0.05, 1.0 - clampedPluck)
            displacement += max(-1.0, min(1.0, pluckStrength)) * pow(max(0.0, tent), 1.35) * endTaper
        }

        return max(-1.0, min(1.0, displacement))
    }

    /// Computes fine-scrub target playback fraction after stepping the knurled champagne-gold crown by `detentSteps`.
    /// Each mechanical detent shifts by `stepSeconds` (default `3.0s`) clamped strictly within `[0, 1]`.
    public static func crownFineScrubFraction(
        currentFraction: Double,
        detentSteps: Double,
        duration: Double,
        stepSeconds: Double = 3.0
    ) -> Double {
        let base = max(0.0, min(1.0, currentFraction))
        guard duration.isFinite, duration > 0, detentSteps.isFinite else {
            return max(0.0, min(1.0, base + detentSteps * 0.02))
        }
        let deltaFraction = (detentSteps * stepSeconds) / duration
        return max(0.0, min(1.0, base + deltaFraction))
    }

    /// Computes the horizontal shutter coverage (`0...1`) and disc tuck offset for the Independent Compartment
    /// mechanical morph (`State 01 Active Playback ↔ State 02 Morphed Lyrics Aperture`).
    public static func compartmentShutterProgress(showsLyrics: Bool) -> Double {
        showsLyrics ? 1.0 : 0.0
    }
}

/// 120 Hz GPU-composited 3D Y-axis flip vessel (`正面黑胶陀飞轮 ↔ 背面墨玉词笺`) with Reduce Motion crossfade fallback.
/// Shared across `#1 清音`, `#3 月令`, and `#4 万象`.
struct CelestialFlipDeckContainer<Front: View, Back: View>: View {
    let isFlipped: Bool
    let reduceMotion: Bool
    @ViewBuilder let front: () -> Front
    @ViewBuilder let back: () -> Back

    var body: some View {
        let angles = CelestialTurntableKinematics.flipFaceAngles(
            isFlipped: isFlipped,
            reduceMotion: reduceMotion
        )
        ZStack {
            front()
                .opacity(isFlipped ? 0 : 1)
                .allowsHitTesting(!isFlipped)
                .accessibilityHidden(isFlipped)
                .rotation3DEffect(
                    .degrees(angles.front),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: 0.42
                )

            back()
                .opacity(isFlipped ? 1 : 0)
                .allowsHitTesting(isFlipped)
                .accessibilityHidden(!isFlipped)
                .rotation3DEffect(
                    .degrees(angles.back),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: 0.42
                )
        }
    }
}

// MARK: - Dual Material Optical Palette (`玄曜黑金 × 宋瓷青玉液态玻璃` · SSOT Adapter)

/// Unified material facade for **清音 (Qingyin)** bridging `JadeInstrumentPalette` (`HOROLOGY_INSTRUMENT_STANDARD` SSOT)
/// with turntable-specific obsidian/celadon platter, vinyl groove, and acoustic soundstring optical tokens.
struct QingyinInstrumentStyle: Equatable, Sendable {
    typealias SurfaceMode = JadeInstrumentSurfaceMode

    let palette: JadeInstrumentPalette
    let goldAmberGlow: Color
    let discBaseCenter: Color
    let discBaseMid: Color
    let discBaseEdge: Color
    let discGlazeTint: Color
    let grooveLight: Color
    let grooveShadow: Color
    let channelRimLight: Color
    let channelRimDark: Color
    let wireUnplayed: Color
    let tonearmShadow: Color

    var mode: SurfaceMode { palette.mode }
    var shellTop: Color { palette.shellTop }
    var shellMid: Color { palette.shellMid }
    var shellBottom: Color { palette.shellBottom }
    var bezelStrokeOuter: Color { palette.bezelOuter }
    var bezelStrokeInner: Color { palette.bezelInner }
    var goldCream: Color { palette.goldCream }
    var goldLight: Color { palette.goldLight }
    var goldMid: Color { palette.goldMid }
    var goldDeep: Color { palette.goldDeep }
    var channelTop: Color { palette.wellTop }
    var channelBottom: Color { palette.wellBottom }
    var primaryInk: Color { palette.primaryInk }
    var secondaryInk: Color { palette.secondaryInk }
    var tertiaryInk: Color { palette.tertiaryInk }
    var reduceTransparency: Bool { palette.reduceTransparency }

    var isCeladon: Bool { palette.isCeladon }
    var isDark: Bool { palette.isDark }

    static func resolve(
        deckPalette: JadeDeckPalette,
        islandSurfaceStyle: IslandSurfaceStyle,
        ambientHex: String?,
        reduceTransparency: Bool
    ) -> QingyinInstrumentStyle {
        let parsedAmbient = ambientHex.flatMap(Self.color(fromHex:))
        if deckPalette.isObsidianGold {
            let glazeTint = parsedAmbient ?? Color(red: 0.22, green: 0.50, blue: 0.42)
            return QingyinInstrumentStyle(
                palette: .obsidianGold(
                    islandSurfaceStyle: islandSurfaceStyle,
                    reduceTransparency: reduceTransparency
                ),
                goldAmberGlow: Color(red: 0.98, green: 0.82, blue: 0.46),
                discBaseCenter: Color(red: 0.058, green: 0.064, blue: 0.066),
                discBaseMid: Color(red: 0.028, green: 0.032, blue: 0.035),
                discBaseEdge: Color(red: 0.016, green: 0.018, blue: 0.021),
                discGlazeTint: glazeTint,
                grooveLight: Color.white.opacity(0.082),
                grooveShadow: Color.black.opacity(0.56),
                channelRimLight: Color.white.opacity(0.14),
                channelRimDark: Color.black.opacity(0.84),
                wireUnplayed: Color(red: 0.72, green: 0.74, blue: 0.76).opacity(0.38),
                tonearmShadow: Color.black.opacity(0.72)
            )
        }

        if deckPalette.isDark {
            return QingyinInstrumentStyle(
                palette: .celadon(colorScheme: .dark, reduceTransparency: reduceTransparency),
                goldAmberGlow: Color(red: 0.98, green: 0.84, blue: 0.50),
                discBaseCenter: Color(red: 0.27, green: 0.41, blue: 0.37),
                discBaseMid: Color(red: 0.17, green: 0.29, blue: 0.26),
                discBaseEdge: Color(red: 0.12, green: 0.22, blue: 0.19),
                discGlazeTint: Color(red: 0.48, green: 0.80, blue: 0.70),
                grooveLight: Color(red: 0.82, green: 0.96, blue: 0.91).opacity(0.14),
                grooveShadow: Color.black.opacity(0.32),
                channelRimLight: Color.white.opacity(0.18),
                channelRimDark: Color.black.opacity(0.52),
                wireUnplayed: Color(red: 0.76, green: 0.82, blue: 0.78).opacity(0.40),
                tonearmShadow: Color.black.opacity(0.46)
            )
        }

        return QingyinInstrumentStyle(
            palette: .celadon(colorScheme: .light, reduceTransparency: reduceTransparency),
            goldAmberGlow: Color(red: 0.96, green: 0.82, blue: 0.46),
            discBaseCenter: Color(red: 0.805, green: 0.900, blue: 0.868),
            discBaseMid: Color(red: 0.690, green: 0.822, blue: 0.780),
            discBaseEdge: Color(red: 0.605, green: 0.758, blue: 0.712),
            discGlazeTint: Color(red: 0.50, green: 0.74, blue: 0.66),
            grooveLight: Color.white.opacity(0.42),
            grooveShadow: Color(red: 0.28, green: 0.45, blue: 0.40).opacity(0.18),
            channelRimLight: Color.white.opacity(0.90),
            channelRimDark: Color(red: 0.34, green: 0.50, blue: 0.45).opacity(0.28),
            wireUnplayed: Color(red: 0.66, green: 0.56, blue: 0.38).opacity(0.68),
            tonearmShadow: Color(red: 0.20, green: 0.33, blue: 0.30).opacity(0.26)
        )
    }

    static func color(fromHex hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

// MARK: - 0% CPU WindowServer GPU Vinyl Spinner (`ADR-024`, `MOTION_STANDARD.md`)

/// Pure GPU-composited CoreAnimation vinyl spinner (`ADR-024`, `MOTION_STANDARD.md`).
///
/// Rasterizes the static vinyl platter once per visual `renderKey` into a Retina `CGImage` on a
/// standalone `CALayer` and runs `CABasicAnimation(keyPath: "transform.rotation.z")` directly inside
/// WindowServer's compositor:
/// - Zero SwiftUI `.repeatForever`, zero `TimelineView`, zero `Timer`, zero `UpdateCycle` wakeups.
/// - Freezes smoothly at the exact presentation angle on pause/flip and resumes seamlessly without snapping back to `0°`.
/// - Auto-stops whenever detached from a window (`0.00%` off-screen CPU/GPU).
struct IsolatedVinylRotationLayer<Content: View>: View {
    let diameter: CGFloat
    let renderKey: Int
    let shouldSpin: Bool
    let duration: Double
    @ViewBuilder let content: () -> Content

    var body: some View {
        CoreAnimationVinylSpinRepresentable(
            diameter: diameter,
            renderKey: renderKey,
            shouldSpin: shouldSpin,
            duration: duration,
            content: content
        )
        .frame(width: diameter, height: diameter)
        .transaction { $0.animation = nil }
    }
}

private struct CoreAnimationVinylSpinRepresentable<Content: View>: NSViewRepresentable {
    let diameter: CGFloat
    let renderKey: Int
    let shouldSpin: Bool
    let duration: Double
    let content: () -> Content

    func makeNSView(context: Context) -> CoreAnimationVinylSpinNSView {
        let view = CoreAnimationVinylSpinNSView(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        view.update(
            diameter: diameter,
            renderKey: renderKey,
            shouldSpin: shouldSpin,
            duration: duration,
            renderImage: { scale in rasterizeContent(scale: scale) }
        )
        return view
    }

    func updateNSView(_ nsView: CoreAnimationVinylSpinNSView, context: Context) {
        nsView.update(
            diameter: diameter,
            renderKey: renderKey,
            shouldSpin: shouldSpin,
            duration: duration,
            renderImage: { scale in rasterizeContent(scale: scale) }
        )
    }

    static func dismantleNSView(_ nsView: CoreAnimationVinylSpinNSView, coordinator: ()) {
        nsView.stopAnimation()
    }

    @MainActor
    private func rasterizeContent(scale: CGFloat) -> CGImage? {
        guard diameter > 1 else { return nil }
        let renderer = ImageRenderer(
            content: content()
                .frame(width: diameter, height: diameter)
        )
        renderer.proposedSize = ProposedViewSize(width: diameter, height: diameter)
        renderer.scale = max(1, scale)
        renderer.isOpaque = false
        return renderer.cgImage
    }
}

@MainActor
private final class CoreAnimationVinylSpinNSView: NSView {
    private static let spinAnimationKey = "weave.qingyin.vinylSpin"

    private let discLayer = CALayer()
    private var lastRenderKey: Int?
    private var lastRenderedScale: CGFloat = 0
    private var desiredSpin = false
    private var isSpinning = false
    private var spinDuration: Double = 14
    private var pausedAngleRadians: Double = 0
    private var lastRenderer: ((CGFloat) -> CGImage?)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor.clear.cgColor

        discLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        discLayer.contentsGravity = .resizeAspect
        discLayer.masksToBounds = false
        discLayer.backgroundColor = NSColor.clear.cgColor
        layer?.addSublayer(discLayer)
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
        discLayer.bounds = CGRect(origin: .zero, size: size)
        discLayer.position = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            let currentScale = effectiveBackingScale
            if abs(currentScale - lastRenderedScale) > 0.01, let render = lastRenderer {
                applyRenderedImage(render(currentScale), scale: currentScale)
            }
        }
        syncAnimation()
    }

    func update(
        diameter: CGFloat,
        renderKey: Int,
        shouldSpin: Bool,
        duration: Double,
        renderImage: @escaping (CGFloat) -> CGImage?
    ) {
        lastRenderer = renderImage
        let scale = effectiveBackingScale
        if lastRenderKey != renderKey || abs(scale - lastRenderedScale) > 0.01 || discLayer.contents == nil {
            lastRenderKey = renderKey
            applyRenderedImage(renderImage(scale), scale: scale)
        }

        if abs(discLayer.bounds.width - diameter) > 0.25 || abs(discLayer.bounds.height - diameter) > 0.25 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            discLayer.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            discLayer.position = CGPoint(x: diameter * 0.5, y: diameter * 0.5)
            CATransaction.commit()
        }

        desiredSpin = shouldSpin
        spinDuration = duration
        syncAnimation()
    }

    func stopAnimation() {
        desiredSpin = false
        syncAnimation()
    }

    private var effectiveBackingScale: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
    }

    private func applyRenderedImage(_ image: CGImage?, scale: CGFloat) {
        lastRenderedScale = scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        discLayer.contentsScale = scale
        discLayer.contents = image
        CATransaction.commit()
    }

    private func syncAnimation() {
        let shouldRun = desiredSpin && window != nil && spinDuration > 0
        if shouldRun {
            if isSpinning && discLayer.animation(forKey: Self.spinAnimationKey) != nil {
                return
            }
            let anim = CABasicAnimation(keyPath: "transform.rotation.z")
            anim.fromValue = pausedAngleRadians
            anim.toValue = pausedAngleRadians - (Double.pi * 2.0)
            anim.duration = spinDuration
            anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(name: .linear)
            anim.isRemovedOnCompletion = false
            discLayer.add(anim, forKey: Self.spinAnimationKey)
            isSpinning = true
        } else {
            guard isSpinning || discLayer.animation(forKey: Self.spinAnimationKey) != nil else { return }
            if let currentAngle = discLayer.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double,
               currentAngle.isFinite
            {
                pausedAngleRadians = currentAngle.truncatingRemainder(dividingBy: Double.pi * 2.0)
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            discLayer.removeAnimation(forKey: Self.spinAnimationKey)
            discLayer.setValue(pausedAngleRadians, forKeyPath: "transform.rotation.z")
            CATransaction.commit()
            isSpinning = false
        }
    }
}

// MARK: - Precision Machined Chapter Bezel Ring (`60 / 36 / 24 齿拉丝香槟金刻度表圈`)

enum QingyinBezelVariant: Int, Equatable, Sendable {
    case none
    case sculptedGoldRing // Compartment & 1x1 gold rim frame
    case horologicalGraduated // 1x1 & 2x2 thick brushed gold chapter bezel with 60/36 etched ticks
}

private struct QingyinChapterBezelRing: View, Equatable {
    let diameter: CGFloat
    let platterDiameter: CGFloat
    let bezelDiameter: CGFloat
    let variant: QingyinBezelVariant
    let style: QingyinInstrumentStyle

    var body: some View {
        let isLarge = diameter >= 120
        let tickCount = isLarge ? 60 : 36
        let outerR = bezelDiameter * 0.5
        let wellR = platterDiameter * 0.525

        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)

            // Carved obsidian / celadon well beneath the disc with directional machined bevel
            let wellRect = CGRect(x: center.x - wellR, y: center.y - wellR, width: wellR * 2, height: wellR * 2)
            context.fill(
                Path(ellipseIn: wellRect),
                with: .radialGradient(
                    Gradient(colors: style.isCeladon
                        ? [style.channelTop.opacity(0.68), style.channelTop.opacity(0.28)]
                        : [Color.black.opacity(0.92), Color.black.opacity(0.58)]),
                    center: center,
                    startRadius: wellR * 0.70,
                    endRadius: wellR * 1.04
                )
            )

            switch variant {
            case .none:
                let subtleRect = CGRect(
                    x: center.x - platterDiameter * 0.515,
                    y: center.y - platterDiameter * 0.515,
                    width: platterDiameter * 1.03,
                    height: platterDiameter * 1.03
                )
                context.stroke(
                    Path(ellipseIn: subtleRect),
                    with: .linearGradient(
                        Gradient(colors: [style.channelRimDark, style.channelRimLight]),
                        startPoint: CGPoint(x: subtleRect.minX, y: subtleRect.minY),
                        endPoint: CGPoint(x: subtleRect.maxX, y: subtleRect.maxY)
                    ),
                    lineWidth: 1.05
                )

            case .sculptedGoldRing:
                let ringRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
                context.stroke(
                    Path(ellipseIn: ringRect),
                    with: .conicGradient(
                        Gradient(stops: [
                            .init(color: style.goldMid, location: 0.00),
                            .init(color: style.goldLight, location: 0.14),
                            .init(color: style.goldDeep, location: 0.34),
                            .init(color: style.goldMid, location: 0.52),
                            .init(color: style.goldLight, location: 0.68),
                            .init(color: style.goldDeep, location: 0.88),
                            .init(color: style.goldMid, location: 1.00)
                        ]),
                        center: center
                    ),
                    lineWidth: isLarge ? 2.2 : 1.6
                )
                let innerR = outerR - (isLarge ? 3.4 : 2.4)
                let innerRect = CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)
                context.stroke(
                    Path(ellipseIn: innerRect),
                    with: .color(style.goldDeep.opacity(0.62)),
                    lineWidth: 0.75
                )

            case .horologicalGraduated:
                // Refined, slim brushed champagne-gold chapter bezel matching Image 2 (1×1 & 2×2)
                let bezelBandWidth: CGFloat = isLarge ? 5.2 : 3.3
                let midR = outerR - bezelBandWidth * 0.5
                let bandRect = CGRect(x: center.x - midR, y: center.y - midR, width: midR * 2, height: midR * 2)

                // Recessed dark seating bevel around the brass bezel
                let seatR = outerR + 0.55
                context.stroke(
                    Path(ellipseIn: CGRect(x: center.x - seatR, y: center.y - seatR, width: seatR * 2, height: seatR * 2)),
                    with: .color(Color.black.opacity(0.84)),
                    lineWidth: 1.25
                )

                // Warm satin brushed champagne-gold chapter ring (silky metallic sheen, zero plastic white glare)
                context.stroke(
                    Path(ellipseIn: bandRect),
                    with: .conicGradient(
                        Gradient(stops: [
                            .init(color: style.goldMid, location: 0.00),
                            .init(color: style.goldLight, location: 0.13),
                            .init(color: style.goldMid, location: 0.25),
                            .init(color: style.goldDeep, location: 0.38),
                            .init(color: style.goldMid, location: 0.52),
                            .init(color: style.goldLight, location: 0.66),
                            .init(color: style.goldDeep, location: 0.84),
                            .init(color: style.goldMid, location: 1.00)
                        ]),
                        center: center
                    ),
                    lineWidth: bezelBandWidth
                )

                // Whisper-thin machined outer & inner chamfers
                let outerChamferR = outerR - 0.35
                context.stroke(
                    Path(ellipseIn: CGRect(x: center.x - outerChamferR, y: center.y - outerChamferR, width: outerChamferR * 2, height: outerChamferR * 2)),
                    with: .linearGradient(
                        Gradient(colors: [style.goldLight.opacity(0.70), style.goldMid.opacity(0.25), Color.black.opacity(0.55)]),
                        startPoint: CGPoint(x: center.x - outerChamferR, y: center.y - outerChamferR),
                        endPoint: CGPoint(x: center.x + outerChamferR, y: center.y + outerChamferR)
                    ),
                    lineWidth: 0.65
                )

                let innerLipR = outerR - bezelBandWidth + 0.20
                context.stroke(
                    Path(ellipseIn: CGRect(x: center.x - innerLipR, y: center.y - innerLipR, width: innerLipR * 2, height: innerLipR * 2)),
                    with: .color(Color.black.opacity(0.82)),
                    lineWidth: 1.15
                )

                // Hairline laser-etched chapter ticks (refined thin dark-bronze engravings)
                var minorTicks = Path()
                var majorTicks = Path()
                let majorStep = isLarge ? 5 : 3
                let tOut = outerR - 0.70
                let tMinorIn = outerR - bezelBandWidth * 0.56
                let tMajorIn = outerR - bezelBandWidth * 0.84
                for idx in 0..<tickCount {
                    let angle = (Double(idx) / Double(tickCount)) * 2.0 * .pi - .pi * 0.5
                    let cosA = cos(angle)
                    let sinA = sin(angle)
                    let isMajor = idx % majorStep == 0
                    let rIn = isMajor ? tMajorIn : tMinorIn
                    let p0 = CGPoint(x: center.x + CGFloat(cosA) * rIn, y: center.y + CGFloat(sinA) * rIn)
                    let p1 = CGPoint(x: center.x + CGFloat(cosA) * tOut, y: center.y + CGFloat(sinA) * tOut)
                    if isMajor {
                        majorTicks.move(to: p0)
                        majorTicks.addLine(to: p1)
                    } else {
                        minorTicks.move(to: p0)
                        minorTicks.addLine(to: p1)
                    }
                }
                context.stroke(minorTicks, with: .color(Color(red: 0.14, green: 0.10, blue: 0.04).opacity(0.42)), lineWidth: 0.42)
                context.stroke(majorTicks, with: .color(Color(red: 0.10, green: 0.07, blue: 0.03).opacity(0.68)), lineWidth: 0.68)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

// MARK: - Anisotropic Obsidian-Glaze / Frosted Song-Celadon Vinyl Platter (Zero Album Cover Art)

/// Pure material vinyl disc rendered once per visual key into Retina `CGImage` and spun on GPU.
/// - Obsidian mode: deep lacquered vinyl grooves with subtle radial celadon/album-dominant glaze sheen
///   and machined champagne-gold center spindle & concentric inner ring (zero generic album cover).
/// - Celadon mode: frosted translucent Song-dynasty celadon jade vinyl with soft concentric ceramic ridges
///   and a warm brushed champagne-gold center pin.
struct QingyinSpinningVinylPlatter: View, Equatable {
    let platterDiameter: CGFloat
    let shouldSpin: Bool
    let isPlaying: Bool
    let style: QingyinInstrumentStyle
    let showOuterGoldRim: Bool
    let useLargeGoldHub: Bool
    let showInnerGoldRing: Bool
    let spinDuration: Double

    init(
        platterDiameter: CGFloat,
        shouldSpin: Bool,
        isPlaying: Bool,
        style: QingyinInstrumentStyle,
        showOuterGoldRim: Bool = false,
        useLargeGoldHub: Bool = false,
        showInnerGoldRing: Bool = true,
        spinDuration: Double = 14.0
    ) {
        self.platterDiameter = platterDiameter
        self.shouldSpin = shouldSpin
        self.isPlaying = isPlaying
        self.style = style
        self.showOuterGoldRim = showOuterGoldRim
        self.useLargeGoldHub = useLargeGoldHub
        self.showInnerGoldRing = showInnerGoldRing
        self.spinDuration = spinDuration
    }

    var body: some View {
        let renderKey: Int = {
            var hasher = Hasher()
            hasher.combine(Int((platterDiameter * 10).rounded()))
            hasher.combine(style.mode)
            hasher.combine(style.discGlazeTint)
            hasher.combine(style.goldMid)
            hasher.combine(showOuterGoldRim)
            hasher.combine(useLargeGoldHub)
            hasher.combine(showInnerGoldRing)
            hasher.combine(style.reduceTransparency)
            return hasher.finalize()
        }()

        IsolatedVinylRotationLayer(
            diameter: platterDiameter,
            renderKey: renderKey,
            shouldSpin: shouldSpin,
            duration: spinDuration
        ) {
            ZStack {
                Canvas { context, size in
                    let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let radius = min(size.width, size.height) * 0.5
                    let discRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    let discPath = Path(ellipseIn: discRect)

                    // 1. Base material body (velvety obsidian lacquer / translucent Song frosted celadon)
                    context.fill(
                        discPath,
                        with: .radialGradient(
                            Gradient(colors: [style.discBaseCenter, style.discBaseMid, style.discBaseEdge]),
                            center: CGPoint(x: center.x - radius * 0.18, y: center.y - radius * 0.20),
                            startRadius: radius * 0.05,
                            endRadius: radius * 1.06
                        )
                    )

                    // 2. Silky wide anisotropic bowtie celadon/album glaze sheen (soft 10:30 & 4:30 wedges)
                    if !style.reduceTransparency {
                        let glazeOpacity: Double = style.isCeladon ? 0.22 : 0.34
                        context.fill(
                            discPath,
                            with: .conicGradient(
                                Gradient(stops: [
                                    .init(color: .clear, location: 0.00),
                                    .init(color: style.discGlazeTint.opacity(glazeOpacity * 0.30), location: 0.05),
                                    .init(color: style.discGlazeTint.opacity(glazeOpacity), location: 0.13),
                                    .init(color: style.discGlazeTint.opacity(glazeOpacity * 0.35), location: 0.22),
                                    .init(color: .clear, location: 0.31),
                                    .init(color: .clear, location: 0.49),
                                    .init(color: style.discGlazeTint.opacity(glazeOpacity * 0.28), location: 0.56),
                                    .init(color: style.discGlazeTint.opacity(glazeOpacity * 0.85), location: 0.64),
                                    .init(color: style.discGlazeTint.opacity(glazeOpacity * 0.28), location: 0.72),
                                    .init(color: .clear, location: 0.81),
                                    .init(color: .clear, location: 1.00)
                                ]),
                                center: center,
                                angle: .degrees(-22)
                            )
                        )
                    }

                    // 3. Soft matte-silk anisotropic bowtie reflection (natural vinyl sheen, zero harsh digital slices)
                    context.fill(
                        discPath,
                        with: .conicGradient(
                            Gradient(stops: [
                                .init(color: .clear, location: 0.00),
                                .init(color: Color.white.opacity(style.isCeladon ? 0.14 : 0.03), location: 0.05),
                                .init(color: Color.white.opacity(style.isCeladon ? 0.36 : 0.145), location: 0.125),
                                .init(color: (style.isCeladon ? Color.white : style.goldLight).opacity(style.isCeladon ? 0.18 : 0.075), location: 0.185),
                                .init(color: .clear, location: 0.27),
                                .init(color: Color.black.opacity(style.isCeladon ? 0.04 : 0.28), location: 0.38),
                                .init(color: .clear, location: 0.49),
                                .init(color: Color.white.opacity(style.isCeladon ? 0.12 : 0.03), location: 0.56),
                                .init(color: (style.isCeladon ? Color.white : style.goldLight).opacity(style.isCeladon ? 0.26 : 0.115), location: 0.635),
                                .init(color: .clear, location: 0.73),
                                .init(color: Color.black.opacity(style.isCeladon ? 0.04 : 0.30), location: 0.87),
                                .init(color: .clear, location: 1.00)
                            ]),
                            center: center,
                            angle: .degrees(-22)
                        )
                    )

                    // 4. Ultra-dense high-frequency LP micro-grooves (42 hairlines on large platters)
                    let grooveCount = platterDiameter >= 110 ? 42 : (platterDiameter >= 68 ? 24 : 11)
                    let innerStart = radius * 0.34
                    let outerEnd = radius * 0.96
                    if outerEnd > innerStart {
                        for idx in 0..<grooveCount {
                            let t = Double(idx) / Double(max(1, grooveCount - 1))
                            let r = innerStart + CGFloat(t) * (outerEnd - innerStart)
                            let gRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                            let isTrackGap = (grooveCount >= 24 && (idx == grooveCount / 3 || idx == (grooveCount * 2) / 3))
                            let strokeColor: Color
                            let lineWidth: CGFloat
                            if isTrackGap {
                                strokeColor = style.isCeladon ? style.grooveShadow.opacity(0.65) : Color.black.opacity(0.70)
                                lineWidth = 0.70
                            } else if idx.isMultiple(of: 2) {
                                let amp = 0.55 + 0.45 * sin(Double(idx) * 1.37)
                                strokeColor = style.grooveLight.opacity(amp)
                                lineWidth = platterDiameter >= 110 ? 0.38 : 0.42
                            } else {
                                strokeColor = style.grooveShadow
                                lineWidth = platterDiameter >= 110 ? 0.40 : 0.44
                            }
                            context.stroke(
                                Path(ellipseIn: gRect),
                                with: .color(strokeColor),
                                lineWidth: lineWidth
                            )
                        }
                    }

                    // 5. Center dead-wax medallion (pure lacquer / translucent milky-jade — zero album cover art)
                    let labelR = radius * 0.31
                    let labelRect = CGRect(x: center.x - labelR, y: center.y - labelR, width: labelR * 2, height: labelR * 2)
                    if style.isCeladon {
                        // Frosted milky-white translucent Song porcelain center label (`Image 3`)
                        context.fill(
                            Path(ellipseIn: labelRect),
                            with: .radialGradient(
                                Gradient(colors: style.isDark
                                    ? [Color(red: 0.30, green: 0.44, blue: 0.40).opacity(0.75), style.discBaseMid]
                                    : [Color(red: 0.945, green: 0.978, blue: 0.968), Color(red: 0.875, green: 0.935, blue: 0.916)]),
                                center: CGPoint(x: center.x - labelR * 0.22, y: center.y - labelR * 0.22),
                                startRadius: 0,
                                endRadius: labelR * 1.12
                            )
                        )
                        context.stroke(
                            Path(ellipseIn: labelRect),
                            with: .linearGradient(
                                Gradient(colors: [style.grooveShadow.opacity(0.55), Color.white.opacity(style.isDark ? 0.18 : 0.75)]),
                                startPoint: CGPoint(x: labelRect.minX, y: labelRect.minY),
                                endPoint: CGPoint(x: labelRect.maxX, y: labelRect.maxY)
                            ),
                            lineWidth: 0.65
                        )
                    } else {
                        // Seamless velvety matte-black dead-wax core with a single whisper-fine gold ring
                        context.fill(
                            Path(ellipseIn: labelRect),
                            with: .radialGradient(
                                Gradient(colors: [Color(red: 0.075, green: 0.088, blue: 0.086), Color(red: 0.022, green: 0.025, blue: 0.028)]),
                                center: CGPoint(x: center.x - labelR * 0.24, y: center.y - labelR * 0.24),
                                startRadius: 0,
                                endRadius: labelR * 1.10
                            )
                        )
                        if showInnerGoldRing {
                            context.stroke(
                                Path(ellipseIn: labelRect),
                                with: .linearGradient(
                                    Gradient(colors: [style.goldLight.opacity(0.46), style.goldDeep.opacity(0.28)]),
                                    startPoint: CGPoint(x: labelRect.minX, y: labelRect.minY),
                                    endPoint: CGPoint(x: labelRect.maxX, y: labelRect.maxY)
                                ),
                                lineWidth: 0.62
                            )
                        }
                    }

                    // 6. Machined champagne-gold center spindle (delicate pin, or larger brushed hub on 2×1)
                    let pinR: CGFloat = useLargeGoldHub
                        ? max(7.0, radius * 0.26)
                        : (style.isCeladon ? max(2.0, radius * 0.052) : max(1.7, radius * 0.044))
                    let collarR = pinR * (useLargeGoldHub ? 1.12 : 1.45)
                    context.fill(
                        Path(ellipseIn: CGRect(x: center.x - collarR + 0.4, y: center.y - collarR + 0.7, width: collarR * 2, height: collarR * 2)),
                        with: .color(style.isCeladon ? style.tonearmShadow.opacity(0.50) : Color.black.opacity(0.75))
                    )
                    let pinRect = CGRect(x: center.x - pinR, y: center.y - pinR, width: pinR * 2, height: pinR * 2)
                    context.fill(
                        Path(ellipseIn: pinRect),
                        with: .radialGradient(
                            Gradient(colors: [style.goldLight, style.goldMid, style.goldDeep]),
                            center: CGPoint(x: center.x - pinR * 0.30, y: center.y - pinR * 0.30),
                            startRadius: 0,
                            endRadius: pinR * 1.18
                        )
                    )
                    if useLargeGoldHub {
                        let microCenterR = max(1.4, pinR * 0.18)
                        context.fill(
                            Path(ellipseIn: CGRect(x: center.x - microCenterR, y: center.y - microCenterR, width: microCenterR * 2, height: microCenterR * 2)),
                            with: .color(Color.black.opacity(0.45))
                        )
                    }
                    context.stroke(
                        Path(ellipseIn: pinRect),
                        with: .color(style.goldDeep.opacity(0.65)),
                        lineWidth: 0.45
                    )

                    // 7. Outer disc edge rim (translucent frosted edge on Celadon, recessed sheen on Obsidian)
                    let rimRect = discRect.insetBy(dx: 0.55, dy: 0.55)
                    context.stroke(
                        Path(ellipseIn: rimRect),
                        with: .linearGradient(
                            Gradient(colors: showOuterGoldRim
                                ? [style.goldLight.opacity(0.78), style.goldDeep.opacity(0.45), style.goldMid.opacity(0.68)]
                                : (style.isCeladon
                                    ? [Color.white.opacity(style.isDark ? 0.28 : 0.90), style.discGlazeTint.opacity(0.28), style.grooveShadow.opacity(0.85)]
                                    : [Color.white.opacity(0.18), style.goldMid.opacity(0.12), Color.black.opacity(0.65)])),
                            startPoint: CGPoint(x: rimRect.minX, y: rimRect.minY),
                            endPoint: CGPoint(x: rimRect.maxX, y: rimRect.maxY)
                        ),
                        lineWidth: showOuterGoldRim ? 0.95 : (style.isCeladon ? 1.15 : 0.8)
                    )
                }
            }
            .frame(width: platterDiameter, height: platterDiameter)
        }
        .shadow(
            color: style.isCeladon
                ? style.tonearmShadow.opacity(0.42)
                : (isPlaying ? style.discGlazeTint.opacity(0.14) : Color.black.opacity(0.48)),
            radius: platterDiameter >= 100 ? 6 : 3.0,
            y: style.isCeladon ? 3.5 : 2
        )
    }
}

// MARK: - Articulated S-Curved Champagne-Gold Tonearm (`拉丝香槟金 S 形唱臂`)

/// Precision horological S-curved satin champagne-gold tonearm with frosted/machined gimbal pedestal,
/// counterweight cylinder, beveled rectangular headshell, subtle warm stylus sheen, and soft cast shadow.
struct QingyinArticulatedTonearmView: View {
    let canvasSize: CGFloat
    let pivotNormalized: CGPoint
    let armLength: CGFloat
    let angleDegrees: Double
    let isEngaged: Bool
    let isScrubbing: Bool
    let style: QingyinInstrumentStyle
    let reduceMotion: Bool

    var body: some View {
        let pivotPoint = CGPoint(x: canvasSize * pivotNormalized.x, y: canvasSize * pivotNormalized.y)
        let pivotAnchor = UnitPoint(x: pivotNormalized.x, y: pivotNormalized.y)
        let gimbalR = max(3.8, canvasSize * 0.056)
        let wandWidth = max(1.3, canvasSize * 0.0175)
        let shadowOffset = style.isCeladon ? CGSize(width: 2.6, height: 4.2) : CGSize(width: 1.5, height: 2.4)

        Canvas { context, _ in
            // Graceful horological S-curve geometry in local pivot coordinates
            let cwStart = CGPoint(x: 0, y: -gimbalR * 0.50)
            let cwEnd = CGPoint(x: gimbalR * 0.42, y: -gimbalR * 1.62)

            let sMid1 = CGPoint(x: armLength * 0.05, y: armLength * 0.44)
            let sMid2 = CGPoint(x: -armLength * 0.05, y: armLength * 0.74)
            let elbow = CGPoint(x: -armLength * 0.24, y: armLength * 0.87)
            let headshellEnd = CGPoint(x: -armLength * 0.37, y: armLength * 0.99)

            // Oriented beveled rectangular headshell cartridge polygon
            let hsDx = headshellEnd.x - elbow.x
            let hsDy = headshellEnd.y - elbow.y
            let hsLen = max(1, hypot(hsDx, hsDy))
            let ux = hsDx / hsLen
            let uy = hsDy / hsLen
            let nx = -uy
            let ny = ux
            let hsHalfW = max(1.9, wandWidth * 1.38)
            var headshellPoly = Path()
            headshellPoly.move(to: CGPoint(x: elbow.x + nx * hsHalfW * 0.82, y: elbow.y + ny * hsHalfW * 0.82))
            headshellPoly.addLine(to: CGPoint(x: headshellEnd.x + nx * hsHalfW, y: headshellEnd.y + ny * hsHalfW))
            headshellPoly.addLine(to: CGPoint(x: headshellEnd.x - nx * hsHalfW, y: headshellEnd.y - ny * hsHalfW))
            headshellPoly.addLine(to: CGPoint(x: elbow.x - nx * hsHalfW * 0.82, y: elbow.y - ny * hsHalfW * 0.82))
            headshellPoly.closeSubpath()

            func armCurvePath() -> Path {
                var path = Path()
                path.move(to: .zero)
                path.addCurve(to: elbow, control1: sMid1, control2: sMid2)
                return path
            }

            // 1. Soft physical cast shadow onto the obsidian/celadon platter (gimbal + wand + headshell)
            context.drawLayer { shadowCtx in
                shadowCtx.addFilter(.blur(radius: style.isCeladon ? 2.6 : 1.7))
                shadowCtx.translateBy(x: pivotPoint.x + shadowOffset.width, y: pivotPoint.y + shadowOffset.height)
                let gShadowR = gimbalR * 1.25
                shadowCtx.fill(
                    Path(ellipseIn: CGRect(x: -gShadowR, y: -gShadowR, width: gShadowR * 2, height: gShadowR * 2)),
                    with: .color(style.tonearmShadow.opacity(0.68))
                )
                shadowCtx.stroke(
                    armCurvePath(),
                    with: .color(style.tonearmShadow),
                    style: StrokeStyle(lineWidth: wandWidth * 1.25, lineCap: .round)
                )
                shadowCtx.fill(headshellPoly, with: .color(style.tonearmShadow))
            }

            // 2. Metallic brushed champagne-gold tonearm assembly
            context.translateBy(x: pivotPoint.x, y: pivotPoint.y)

            // Circular frosted celadon glass pedestal (`Image 3`) / machined obsidian collar (`Image 1 & 2`)
            let pedestalR = gimbalR * (style.isCeladon ? 1.56 : 1.32)
            let pedestalRect = CGRect(x: -pedestalR, y: -pedestalR, width: pedestalR * 2, height: pedestalR * 2)
            context.fill(
                Path(ellipseIn: pedestalRect),
                with: .radialGradient(
                    Gradient(colors: style.isCeladon
                        ? [style.discBaseCenter.opacity(0.82), style.discBaseMid.opacity(0.62)]
                        : [Color(red: 0.068, green: 0.070, blue: 0.078), Color.black.opacity(0.86)]),
                    center: CGPoint(x: -pedestalR * 0.25, y: -pedestalR * 0.25),
                    startRadius: 0,
                    endRadius: pedestalR * 1.05
                )
            )
            context.stroke(
                Path(ellipseIn: pedestalRect),
                with: .linearGradient(
                    Gradient(colors: style.isCeladon
                        ? [Color.white.opacity(style.isDark ? 0.24 : 0.86), style.grooveShadow.opacity(0.8)]
                        : [style.goldMid.opacity(0.38), Color.black.opacity(0.75)]),
                    startPoint: CGPoint(x: -pedestalR, y: -pedestalR),
                    endPoint: CGPoint(x: pedestalR, y: pedestalR)
                ),
                lineWidth: 0.8
            )

            // Stepped knurled counterweight cylinder behind pivot
            var cwPath = Path()
            cwPath.move(to: cwStart)
            cwPath.addLine(to: cwEnd)
            context.stroke(
                cwPath,
                with: .linearGradient(
                    Gradient(colors: [style.goldDeep, style.goldLight, style.goldMid, style.goldDeep]),
                    startPoint: CGPoint(x: cwStart.x - 3.5, y: cwStart.y),
                    endPoint: CGPoint(x: cwEnd.x + 3.5, y: cwEnd.y)
                ),
                style: StrokeStyle(lineWidth: wandWidth * 2.55, lineCap: .butt)
            )
            let cwMid = CGPoint(x: (cwStart.x + cwEnd.x) * 0.56, y: (cwStart.y + cwEnd.y) * 0.56)
            var cwRing = Path()
            cwRing.move(to: CGPoint(x: cwMid.x - wandWidth * 1.2, y: cwMid.y - wandWidth * 0.38))
            cwRing.addLine(to: CGPoint(x: cwMid.x + wandWidth * 1.2, y: cwMid.y + wandWidth * 0.38))
            context.stroke(cwRing, with: .color(Color.black.opacity(0.42)), lineWidth: 0.7)

            // Slender 3D tubular brass S-wand (dark bronze outer -> satin gold -> fine upper-left highlight)
            let curve = armCurvePath()
            context.stroke(
                curve,
                with: .color(style.goldDeep.opacity(0.88)),
                style: StrokeStyle(lineWidth: wandWidth * 1.28, lineCap: .round)
            )
            context.stroke(
                curve,
                with: .linearGradient(
                    Gradient(colors: [style.goldDeep, style.goldLight, style.goldMid, style.goldLight, style.goldDeep]),
                    startPoint: CGPoint(x: -wandWidth, y: 0),
                    endPoint: CGPoint(x: elbow.x + wandWidth, y: elbow.y)
                ),
                style: StrokeStyle(lineWidth: wandWidth * 0.96, lineCap: .round)
            )
            context.drawLayer { specCtx in
                specCtx.translateBy(x: -0.35, y: -0.35)
                specCtx.stroke(
                    curve,
                    with: .color(style.goldLight.opacity(0.75)),
                    style: StrokeStyle(lineWidth: max(0.45, wandWidth * 0.25), lineCap: .round)
                )
            }

            // Sculpted beveled rectangular headshell block
            context.fill(
                headshellPoly,
                with: .linearGradient(
                    Gradient(colors: [style.goldLight, style.goldMid, style.goldDeep]),
                    startPoint: CGPoint(x: elbow.x + nx * hsHalfW, y: elbow.y + ny * hsHalfW),
                    endPoint: CGPoint(x: headshellEnd.x - nx * hsHalfW, y: headshellEnd.y - ny * hsHalfW)
                )
            )
            context.stroke(
                headshellPoly,
                with: .linearGradient(
                    Gradient(colors: [style.goldLight.opacity(0.82), style.goldDeep.opacity(0.85)]),
                    startPoint: elbow,
                    endPoint: headshellEnd
                ),
                lineWidth: 0.6
            )

            // Delicate curved golden finger-lift wire extending cleanly from headshell side
            let spurBase = CGPoint(x: (elbow.x + headshellEnd.x) * 0.54 - nx * hsHalfW * 0.65, y: (elbow.y + headshellEnd.y) * 0.54 - ny * hsHalfW * 0.65)
            let spurTip = CGPoint(x: spurBase.x - nx * wandWidth * 1.85 + ux * wandWidth * 1.3, y: spurBase.y - ny * wandWidth * 1.85 + uy * wandWidth * 1.3)
            var spur = Path()
            spur.move(to: spurBase)
            spur.addQuadCurve(
                to: spurTip,
                control: CGPoint(x: (spurBase.x + spurTip.x) * 0.5 + ux * wandWidth * 0.6, y: (spurBase.y + spurTip.y) * 0.5 + uy * wandWidth * 0.6)
            )
            context.stroke(
                spur,
                with: .color(style.goldMid.opacity(0.92)),
                style: StrokeStyle(lineWidth: max(0.65, wandWidth * 0.36), lineCap: .round)
            )

            // Subtle warm amber groove glint ONLY in Obsidian mode (zero blinding LED blob; zero glow in Song Celadon per Image 3)
            if !style.isCeladon && (isEngaged || isScrubbing) {
                let glintCenter = CGPoint(x: headshellEnd.x + ux * 1.2, y: headshellEnd.y + uy * 1.2)
                let haloR = max(4.2, wandWidth * 2.8)
                context.fill(
                    Path(ellipseIn: CGRect(x: glintCenter.x - haloR, y: glintCenter.y - haloR, width: haloR * 2, height: haloR * 2)),
                    with: .radialGradient(
                        Gradient(colors: [style.goldAmberGlow.opacity(0.42), style.goldAmberGlow.opacity(0.10), .clear]),
                        center: glintCenter,
                        startRadius: 0,
                        endRadius: haloR
                    )
                )
                let dotR = max(0.85, wandWidth * 0.40)
                context.fill(
                    Path(ellipseIn: CGRect(x: glintCenter.x - dotR, y: glintCenter.y - dotR, width: dotR * 2, height: dotR * 2)),
                    with: .color(style.goldLight)
                )
            }

            // Two-tier satin-brushed gimbal bearing turret (warm brushed brass, zero plastic white glare)
            let outerGimbal = CGRect(x: -gimbalR, y: -gimbalR, width: gimbalR * 2, height: gimbalR * 2)
            context.fill(
                Path(ellipseIn: outerGimbal),
                with: .conicGradient(
                    Gradient(stops: [
                        .init(color: style.goldMid, location: 0.00),
                        .init(color: style.goldLight, location: 0.16),
                        .init(color: style.goldDeep, location: 0.38),
                        .init(color: style.goldMid, location: 0.55),
                        .init(color: style.goldLight, location: 0.74),
                        .init(color: style.goldDeep, location: 0.90),
                        .init(color: style.goldMid, location: 1.00)
                    ]),
                    center: .zero
                )
            )
            context.stroke(
                Path(ellipseIn: outerGimbal),
                with: .linearGradient(
                    Gradient(colors: [style.goldLight.opacity(0.75), Color.black.opacity(style.isCeladon ? 0.20 : 0.62)]),
                    startPoint: CGPoint(x: -gimbalR, y: -gimbalR),
                    endPoint: CGPoint(x: gimbalR, y: gimbalR)
                ),
                lineWidth: 0.75
            )

            let innerRingR = gimbalR * 0.64
            context.stroke(
                Path(ellipseIn: CGRect(x: -innerRingR, y: -innerRingR, width: innerRingR * 2, height: innerRingR * 2)),
                with: .color(Color.black.opacity(style.isCeladon ? 0.20 : 0.56)),
                lineWidth: 0.7
            )

            let capR = gimbalR * 0.38
            let capRect = CGRect(x: -capR, y: -capR, width: capR * 2, height: capR * 2)
            context.fill(
                Path(ellipseIn: capRect),
                with: .radialGradient(
                    Gradient(colors: [style.goldLight, style.goldMid, style.goldDeep]),
                    center: CGPoint(x: -capR * 0.30, y: -capR * 0.30),
                    startRadius: 0,
                    endRadius: capR * 1.15
                )
            )
            context.stroke(
                Path(ellipseIn: capRect),
                with: .color(style.goldDeep.opacity(0.60)),
                lineWidth: 0.45
            )
        }
        .frame(width: canvasSize, height: canvasSize)
        .rotationEffect(.degrees(angleDegrees), anchor: pivotAnchor)
        .animation(
            isScrubbing ? nil : JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion),
            value: angleDegrees
        )
    }
}

// MARK: - Complete Horological Vinyl Tourbillon Module (`掌中陀飞轮 / 玄仪唱盘`)

struct CelestialVinylTourbillonView: View {
    let diameter: CGFloat
    let isPlaying: Bool
    let isIdle: Bool
    let vinylSpinning: Bool
    let isScrubbing: Bool
    let progressFraction: Double
    let hasKnownDuration: Bool
    let supportsSeek: Bool
    let reduceMotion: Bool
    let style: QingyinInstrumentStyle
    let bezelVariant: QingyinBezelVariant
    let showsTonearm: Bool
    let showBezelProgressArc: Bool
    let trackSwapOffset: CGFloat
    let onTogglePlayPause: () -> Void
    let onScrubChanged: ((Double) -> Void)?
    let onScrubEnded: ((Double) -> Void)?

    @State private var isPlatterHovered = false
    @State private var isTonearmHovered = false

    private var platterDiameter: CGFloat {
        switch bezelVariant {
        case .none: diameter * 0.94
        case .sculptedGoldRing: diameter * 0.90
        case .horologicalGraduated: diameter * 0.88
        }
    }

    private var bezelDiameter: CGFloat { diameter * 0.965 }
    private var clampedProgress: Double { max(0.0, min(1.0, progressFraction)) }

    private var tonearmAngle: Double {
        CelestialTurntableKinematics.tonearmAngleDegrees(
            isPlaying: isPlaying,
            isScrubbing: isScrubbing,
            progress: clampedProgress
        )
    }

    private var canDragTonearm: Bool {
        showsTonearm && supportsSeek && hasKnownDuration && !isIdle && onScrubChanged != nil && onScrubEnded != nil
    }

    var body: some View {
        ZStack {
            // Layer 1: Machined chapter bezel / carved well
            QingyinChapterBezelRing(
                diameter: diameter,
                platterDiameter: platterDiameter,
                bezelDiameter: bezelDiameter,
                variant: bezelVariant,
                style: style
            )
            .equatable()
            .allowsHitTesting(false)

            // Layer 2: Subtle golden progress arc on bezel (when enabled)
            if showBezelProgressArc && hasKnownDuration && !isIdle && clampedProgress > 0.002 {
                Circle()
                    .trim(from: 0, to: clampedProgress)
                    .stroke(
                        LinearGradient(
                            colors: [style.goldMid, style.goldLight],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: diameter >= 120 ? 1.8 : 1.4, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: bezelDiameter, height: bezelDiameter)
                    .allowsHitTesting(false)
            }

            // Layer 3: Direct tactile vinyl platter (tap platter itself to Play / Pause with damped press feedback)
            Button(action: onTogglePlayPause) {
                ZStack {
                    QingyinSpinningVinylPlatter(
                        platterDiameter: platterDiameter,
                        shouldSpin: vinylSpinning,
                        isPlaying: isPlaying,
                        style: style,
                        showOuterGoldRim: bezelVariant == .none && !style.isCeladon
                    )
                    .equatable()

                    if isPlatterHovered {
                        Circle()
                            .fill(style.isCeladon ? style.shellTop.opacity(0.84) : Color.black.opacity(0.58))
                            .frame(
                                width: max(20, platterDiameter * 0.26),
                                height: max(20, platterDiameter * 0.26)
                            )
                            .overlay(
                                Circle().strokeBorder(style.goldLight.opacity(0.65), lineWidth: 0.8)
                            )
                            .overlay {
                                JadeIcon(
                                    name: isPlaying ? .pause : .play,
                                    size: max(9, platterDiameter * 0.115),
                                    style: .engraved,
                                    monochromeColor: style.isCeladon ? style.goldDeep : style.goldLight
                                )
                            }
                            .transition(.opacity.combined(with: .scale(scale: 0.88)))
                    }
                }
                .offset(x: trackSwapOffset)
                .opacity(trackSwapOffset == 0 ? 1.0 : 0.74)
                .contentShape(Circle())
            }
            .buttonStyle(JadePressableStyle(scale: 0.968))
            .focusEffectDisabled()
            .onHover { hovering in
                withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                    isPlatterHovered = hovering
                }
            }

            // Layer 4: Articulated S-curved champagne-gold tonearm
            if showsTonearm {
                QingyinArticulatedTonearmView(
                    canvasSize: diameter,
                    pivotNormalized: CGPoint(x: 0.865, y: 0.165),
                    armLength: diameter * 0.57,
                    angleDegrees: tonearmAngle,
                    isEngaged: isPlaying && !isIdle,
                    isScrubbing: isScrubbing,
                    style: style,
                    reduceMotion: reduceMotion
                )
                .allowsHitTesting(false)
            }

            // Layer 5: Direct Tonearm Drag-to-Scrub Zone (taps < 4pt pass straight through to Play/Pause)
            if canDragTonearm {
                Color.clear
                    .frame(width: diameter * 0.42, height: diameter * 0.80)
                    .contentShape(Rectangle())
                    .position(x: diameter * 0.78, y: diameter * 0.50)
                    .jadeCursor(.grabbing, isActive: isScrubbing)
                    .jadeCursor(.grab, isActive: isTonearmHovered && !isScrubbing)
                    .onHover { hovering in
                        isTonearmHovered = hovering
                    }
                    .onTapGesture(perform: onTogglePlayPause)
                    .gesture(
                        DragGesture(minimumDistance: 4, coordinateSpace: .named("weave.media.tourbillon"))
                            .onChanged { value in
                                let fraction = CelestialTurntableKinematics.scrubFraction(
                                    fromLocation: value.location,
                                    inDialSize: CGSize(width: diameter, height: diameter)
                                )
                                onScrubChanged?(fraction)
                            }
                            .onEnded { value in
                                let fraction = CelestialTurntableKinematics.scrubFraction(
                                    fromLocation: value.location,
                                    inDialSize: CGSize(width: diameter, height: diameter)
                                )
                                onScrubEnded?(fraction)
                            }
                    )
            }
        }
        .frame(width: diameter, height: diameter)
        .coordinateSpace(name: "weave.media.tourbillon")
    }
}

// MARK: - Stable App Icon Cache (Zero Redundant Disk / NSWorkspace Reads)

@MainActor
final class MediaDeckImageCache {
    static let shared = MediaDeckImageCache()

    private let appIconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 32
        return cache
    }()

    func appIcon(for path: String) -> NSImage? {
        let key = path as NSString
        if let cached = appIconCache.object(forKey: key) {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: path)
        appIconCache.setObject(icon, forKey: key)
        return icon
    }
}
