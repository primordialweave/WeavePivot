import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Live background status badge rendered inside the macOS 26 Liquid Glass satellite pearl
/// (`GlassEffectContainer` + `glassEffectID`, `ADR-024` Phase 3).
public enum IslandSatelliteBadgeModel: Sendable, Equatable {
    case activeTask(count: Int)
    case pasteQueue(count: Int)
    case mistActive
    case widget(widgetID: String, iconName: String, badgeText: String?, isUrgent: Bool)

    public var countText: String? {
        switch self {
        case .activeTask(let count) where count > 0:
            return "\(count)"
        case .pasteQueue(let count) where count > 0:
            return "\(count)"
        case .widget(_, _, let badgeText, _):
            guard let badgeText, !badgeText.isEmpty else { return nil }
            return badgeText
        default:
            return nil
        }
    }

    var iconName: JadeIconName {
        switch self {
        case .activeTask: .bolt
        case .pasteQueue: .queue
        case .mistActive: .mistVeil
        case .widget(_, let name, _, _): JadeIconName.resolve(name, fallback: .plugins)
        }
    }

    public var isTaskProgress: Bool {
        if case .activeTask = self { return true }
        return false
    }
}

/// Pure GPU-composited CoreAnimation「游龙玉丝（Jade Border Beam）」contour light (`ADR-024` Phase 3).
///
/// Animates twin celadon-jade comets along `shape.openRimPath()` directly inside WindowServer's GPU
/// compositor using `CAShapeLayer` `strokeStart`/`strokeEnd` keyframe groups:
/// - Zero SwiftUI body invalidations, zero `Timer`, zero `TimelineView`, zero `.repeatForever`.
/// - Strictly stops and removes all animations (`0.00%` idle CPU) whenever `isActive == false`.
/// - Honors `reduceMotion` and `flat` (Reduce Transparency / Increase Contrast) with a static crisp jade arc.
public struct IslandJadeBorderBeamLayerView: View, Animatable {
    public nonisolated static let defaultCycleDuration: CFTimeInterval = 2.15
    public nonisolated static let mediaPlaybackCycleDuration: CFTimeInterval = 1.35

    public var shape: NotchIslandShape
    public let isActive: Bool
    public let cycleDuration: CFTimeInterval
    public let reduceMotion: Bool
    public let flat: Bool
    public let accentColor: Color
    public let accentHighlightColor: Color

    public nonisolated init(
        shape: NotchIslandShape,
        isActive: Bool,
        cycleDuration: CFTimeInterval = IslandJadeBorderBeamLayerView.defaultCycleDuration,
        reduceMotion: Bool,
        flat: Bool,
        accentColor: Color = JadePalette.jade,
        accentHighlightColor: Color = JadePalette.highlight
    ) {
        self.shape = shape
        self.isActive = isActive
        self.cycleDuration = cycleDuration
        self.reduceMotion = reduceMotion
        self.flat = flat
        self.accentColor = accentColor
        self.accentHighlightColor = accentHighlightColor
    }

    public nonisolated var animatableData: AnimatablePair<
        AnimatablePair<CGFloat, CGFloat>,
        AnimatablePair<CGFloat, CGFloat>
    > {
        get {
            AnimatablePair(
                AnimatablePair(shape.width, shape.height),
                AnimatablePair(shape.earRadius, shape.bottomRadius)
            )
        }
        set {
            shape.width = newValue.first.first
            shape.height = newValue.first.second
            shape.earRadius = newValue.second.first
            shape.bottomRadius = newValue.second.second
        }
    }

    public var body: some View {
        IslandJadeBorderBeamRepresentable(
            shape: shape,
            isActive: isActive,
            cycleDuration: cycleDuration,
            reduceMotion: reduceMotion,
            flat: flat,
            accentColor: accentColor,
            accentHighlightColor: accentHighlightColor
        )
        .transaction { $0.animation = nil }
    }
}

private struct IslandJadeBorderBeamRepresentable: NSViewRepresentable {
    let shape: NotchIslandShape
    let isActive: Bool
    let cycleDuration: CFTimeInterval
    let reduceMotion: Bool
    let flat: Bool
    let accentColor: Color
    let accentHighlightColor: Color

    func makeNSView(context: Context) -> IslandJadeBorderBeamNSView {
        let view = IslandJadeBorderBeamNSView()
        view.update(
            shape: shape,
            isActive: isActive,
            cycleDuration: cycleDuration,
            reduceMotion: reduceMotion,
            flat: flat,
            accentColor: accentColor,
            accentHighlightColor: accentHighlightColor
        )
        return view
    }

    func updateNSView(_ nsView: IslandJadeBorderBeamNSView, context: Context) {
        nsView.update(
            shape: shape,
            isActive: isActive,
            cycleDuration: cycleDuration,
            reduceMotion: reduceMotion,
            flat: flat,
            accentColor: accentColor,
            accentHighlightColor: accentHighlightColor
        )
    }

    static func dismantleNSView(_ nsView: IslandJadeBorderBeamNSView, coordinator: ()) {
        nsView.stopAnimations()
    }
}

@MainActor
public final class IslandJadeBorderBeamNSView: NSView {
    private let trackLayer = CAShapeLayer()
    private let bloomCometLayer = CAShapeLayer()
    private let coreCometLayer = CAShapeLayer()

    private var lastShape: NotchIslandShape?
    private var lastBounds: CGRect = .zero
    private var isAnimatingBeam = false
    private var activeCycleDuration: CFTimeInterval = IslandJadeBorderBeamLayerView.defaultCycleDuration

    override public var isFlipped: Bool { true }

    override public init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor.clear.cgColor
        configureLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override public func hitTest(_ point: NSPoint) -> NSView? { nil }

    override public func layout() {
        super.layout()
        guard let shape = lastShape, !bounds.isEmpty, lastBounds != bounds else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let rimPath = shape.openRimPath(topClipY: 1.5).cgPath
        trackLayer.path = rimPath
        bloomCometLayer.path = rimPath
        coreCometLayer.path = rimPath
        trackLayer.frame = bounds
        bloomCometLayer.frame = bounds
        coreCometLayer.frame = bounds
        lastBounds = bounds
        CATransaction.commit()
    }

    private func configureLayers() {
        guard let root = layer else { return }

        trackLayer.fillColor = nil
        trackLayer.lineCap = .round
        trackLayer.lineJoin = .round
        trackLayer.lineWidth = 1.4
        trackLayer.shadowOffset = .zero
        trackLayer.shadowRadius = 7.5
        root.addSublayer(trackLayer)

        bloomCometLayer.fillColor = nil
        bloomCometLayer.lineCap = .round
        bloomCometLayer.lineJoin = .round
        bloomCometLayer.lineWidth = 4.8
        bloomCometLayer.shadowOffset = .zero
        bloomCometLayer.shadowRadius = 9.5
        root.addSublayer(bloomCometLayer)

        coreCometLayer.fillColor = nil
        coreCometLayer.lineCap = .round
        coreCometLayer.lineJoin = .round
        coreCometLayer.lineWidth = 2.0
        root.addSublayer(coreCometLayer)
    }

    public func update(
        shape: NotchIslandShape,
        isActive: Bool,
        cycleDuration: CFTimeInterval = IslandJadeBorderBeamLayerView.defaultCycleDuration,
        reduceMotion: Bool,
        flat: Bool,
        accentColor: Color,
        accentHighlightColor: Color
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if !isActive {
            stopAnimationsLocked()
            trackLayer.isHidden = true
            bloomCometLayer.isHidden = true
            coreCometLayer.isHidden = true
            CATransaction.commit()
            return
        }

        let bodyNS = NSColor(accentColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.16, green: 0.62, blue: 0.49, alpha: 1)
        let crownNS = NSColor(accentHighlightColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.40, green: 0.82, blue: 0.69, alpha: 1)

        if lastShape != shape || lastBounds != bounds {
            let rimPath = shape.openRimPath(topClipY: 1.5).cgPath
            trackLayer.path = rimPath
            bloomCometLayer.path = rimPath
            coreCometLayer.path = rimPath
            trackLayer.frame = bounds
            bloomCometLayer.frame = bounds
            coreCometLayer.frame = bounds
            lastShape = shape
            lastBounds = bounds
        }

        trackLayer.isHidden = false
        trackLayer.strokeColor = bodyNS.withAlphaComponent(flat ? 0.85 : 0.36).cgColor
        trackLayer.lineWidth = flat ? 1.75 : 1.4
        trackLayer.shadowColor = crownNS.cgColor
        trackLayer.shadowOpacity = flat ? 0 : 0.62

        if flat || reduceMotion {
            stopAnimationsLocked()
            bloomCometLayer.isHidden = true
            coreCometLayer.isHidden = false
            coreCometLayer.strokeColor = crownNS.withAlphaComponent(flat ? 0.96 : 0.86).cgColor
            coreCometLayer.strokeStart = 0.24
            coreCometLayer.strokeEnd = 0.76
            CATransaction.commit()
            return
        }

        bloomCometLayer.isHidden = false
        coreCometLayer.isHidden = false
        bloomCometLayer.strokeColor = bodyNS.withAlphaComponent(0.72).cgColor
        bloomCometLayer.shadowColor = crownNS.cgColor
        bloomCometLayer.shadowOpacity = 0.92
        coreCometLayer.strokeColor = crownNS.withAlphaComponent(0.96).cgColor

        let clampedDuration = max(0.55, cycleDuration)
        if !isAnimatingBeam || abs(activeCycleDuration - clampedDuration) > 0.01 {
            startCometAnimationsLocked(duration: clampedDuration)
        }

        CATransaction.commit()
    }

    public func stopAnimations() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stopAnimationsLocked()
        CATransaction.commit()
    }

    private func startCometAnimationsLocked(duration: CFTimeInterval) {
        isAnimatingBeam = true
        activeCycleDuration = duration
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)

        bloomCometLayer.removeAnimation(forKey: "weave.jadeBorderBeam.bloom")
        coreCometLayer.removeAnimation(forKey: "weave.jadeBorderBeam.core")

        // Outer soft bloom comet glides cleanly along the full curved superellipse perimeter.
        let bloomStart = CAKeyframeAnimation(keyPath: "strokeStart")
        bloomStart.values = [0.0, 0.0, 0.74, 1.0]
        bloomStart.keyTimes = [0.0, 0.14, 0.86, 1.0]
        bloomStart.timingFunctions = [ease, ease, ease]

        let bloomEnd = CAKeyframeAnimation(keyPath: "strokeEnd")
        bloomEnd.values = [0.0, 0.28, 1.0, 1.0]
        bloomEnd.keyTimes = [0.0, 0.18, 0.86, 1.0]
        bloomEnd.timingFunctions = [ease, ease, ease]

        let bloomOpacity = CAKeyframeAnimation(keyPath: "opacity")
        bloomOpacity.values = [0.0, 1.0, 1.0, 0.0]
        bloomOpacity.keyTimes = [0.0, 0.12, 0.88, 1.0]

        let bloomGroup = CAAnimationGroup()
        bloomGroup.animations = [bloomStart, bloomEnd, bloomOpacity]
        bloomGroup.duration = duration
        bloomGroup.repeatCount = .infinity
        bloomGroup.isRemovedOnCompletion = false
        bloomCometLayer.add(bloomGroup, forKey: "weave.jadeBorderBeam.bloom")

        // Inner luminous core comet rides slightly tighter inside the bloom envelope.
        let coreStart = CAKeyframeAnimation(keyPath: "strokeStart")
        coreStart.values = [0.0, 0.05, 0.82, 1.0]
        coreStart.keyTimes = [0.0, 0.16, 0.88, 1.0]
        coreStart.timingFunctions = [ease, ease, ease]

        let coreEnd = CAKeyframeAnimation(keyPath: "strokeEnd")
        coreEnd.values = [0.0, 0.22, 0.98, 1.0]
        coreEnd.keyTimes = [0.0, 0.18, 0.86, 1.0]
        coreEnd.timingFunctions = [ease, ease, ease]

        let coreOpacity = CAKeyframeAnimation(keyPath: "opacity")
        coreOpacity.values = [0.0, 1.0, 1.0, 0.0]
        coreOpacity.keyTimes = [0.0, 0.10, 0.90, 1.0]

        let coreGroup = CAAnimationGroup()
        coreGroup.animations = [coreStart, coreEnd, coreOpacity]
        coreGroup.duration = duration
        coreGroup.repeatCount = .infinity
        coreGroup.isRemovedOnCompletion = false
        coreCometLayer.add(coreGroup, forKey: "weave.jadeBorderBeam.core")
    }

    private func stopAnimationsLocked() {
        isAnimatingBeam = false
        bloomCometLayer.removeAnimation(forKey: "weave.jadeBorderBeam.bloom")
        coreCometLayer.removeAnimation(forKey: "weave.jadeBorderBeam.core")
        bloomCometLayer.strokeStart = 0
        bloomCometLayer.strokeEnd = 0
        coreCometLayer.strokeStart = 0
        coreCometLayer.strokeEnd = 0
    }
}

/// Unified procedural Ruyi Jingu Bang (`如意金箍棒`) vector renderer shared by Weave Island's
/// conserved bottom spine, Golden Weft's parabolic/flat spanning beam & dual end-hoops, and auxiliary
/// fulcrum/warning props (`ADR-029`, `ADR-030`).
///
/// Design grammar (consistent across every scale from 2.2 pt dormant needle to 4.4 pt Weft beam):
/// - **Shaft**: Deep obsidian-iron cylinder with an inlaid warm cinnabar-lacquer core and a crisp
///   champagne-gold dorsal specular ridge + grounded drop shadow.
/// - **Dual End-Hoops**: Symmetrical sculpted golden ferrules — flared golden pommel dome, raised
///   outer collar ring, engraved obsidian-bronze barrel with double Ruyi cloud-scroll relief, and
///   stepped inner clamping gold rings.
public enum RuyiStaffCanvasRenderer {
    public static let champagneGold = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
    public static let burnishedGold = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)
    public static let antiqueBronze = Color(red: 146.0 / 255.0, green: 108.0 / 255.0, blue: 46.0 / 255.0)
    public static let obsidianIron = Color(red: 26.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0)
    public static let cinnabarLacquer = Color(red: 126.0 / 255.0, green: 42.0 / 255.0, blue: 33.0 / 255.0)
    public static let emberSheen = Color(red: 204.0 / 255.0, green: 98.0 / 255.0, blue: 62.0 / 255.0)
    public static let deepBronzeBarrel = Color(red: 54.0 / 255.0, green: 40.0 / 255.0, blue: 22.0 / 255.0)

    /// Draws a straight Ruyi Jingu Bang between two endpoints with unified cinnabar-obsidian shaft
    /// and symmetrical sculpted golden end-hoops (`如意云纹双金箍头`).
    public static func drawStraightStaff(
        in ctx: inout GraphicsContext,
        from a: CGPoint,
        to b: CGPoint,
        shaftThickness: CGFloat,
        ferruleLength: CGFloat,
        ferruleRadius: CGFloat,
        opacity: Double = 1.0,
        showCloudScroll: Bool = true
    ) {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = hypot(dx, dy)
        guard length > 4 else { return }
        let angle = atan2(dy, dx)
        let mid = CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
        let clampedFerruleLen = min(ferruleLength, length * 0.34)
        let halfShaft = max(2, length * 0.5 - clampedFerruleLen * 0.35)
        let halfThick = shaftThickness * 0.5

        ctx.drawLayer { layer in
            layer.opacity = opacity
            layer.translateBy(x: mid.x, y: mid.y)
            layer.rotate(by: .radians(Double(angle)))

            // 1. Soft grounded shadow so the staff reads crisply against both obsidian shell and light wallpapers.
            let shadowRect = CGRect(
                x: -length * 0.5 - 1.0,
                y: -halfThick + 1.1,
                width: length + 2.0,
                height: shaftThickness + 1.8
            )
            layer.fill(
                Path(roundedRect: shadowRect, cornerRadius: (shaftThickness + 1.8) * 0.5),
                with: .color(Color.black.opacity(0.42))
            )

            // 2. Central obsidian-iron & warm cinnabar-lacquer cylindrical shaft (`玄铁暗朱漆棒身`).
            let shaftRect = CGRect(x: -halfShaft, y: -halfThick, width: halfShaft * 2, height: shaftThickness)
            let shaftPath = Path(roundedRect: shaftRect, cornerRadius: halfThick)
            layer.fill(
                shaftPath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: emberSheen.opacity(0.95), location: 0.0),
                        .init(color: cinnabarLacquer, location: 0.34),
                        .init(color: obsidianIron, location: 0.78),
                        .init(color: antiqueBronze.opacity(0.65), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: 0, y: -halfThick),
                    endPoint: CGPoint(x: 0, y: halfThick)
                )
            )
            // Subtle warm golden collar sheen along the shaft center & dorsal specular ridge.
            var ridge = Path()
            ridge.move(to: CGPoint(x: -halfShaft + 2, y: -halfThick * 0.42))
            ridge.addLine(to: CGPoint(x: halfShaft - 2, y: -halfThick * 0.42))
            layer.stroke(
                ridge,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: burnishedGold.opacity(0.55), location: 0.0),
                        .init(color: champagneGold.opacity(0.92), location: 0.5),
                        .init(color: burnishedGold.opacity(0.55), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: -halfShaft, y: 0),
                    endPoint: CGPoint(x: halfShaft, y: 0)
                ),
                style: StrokeStyle(lineWidth: max(0.65, shaftThickness * 0.24), lineCap: .round)
            )

            // 3. Delicate central gold filigree node rings when staff span is wide enough (`>= 72 pt`).
            if length >= 72 {
                let nodeOffset = min(14.0, halfShaft * 0.22)
                for sign in [-1.0, 1.0] {
                    let nx = CGFloat(sign) * nodeOffset
                    let ringRect = CGRect(
                        x: nx - 0.9,
                        y: -halfThick - 0.35,
                        width: 1.8,
                        height: shaftThickness + 0.7
                    )
                    layer.fill(
                        Path(roundedRect: ringRect, cornerRadius: 0.9),
                        with: .linearGradient(
                            Gradient(colors: [champagneGold, burnishedGold, antiqueBronze]),
                            startPoint: CGPoint(x: nx, y: ringRect.minY),
                            endPoint: CGPoint(x: nx, y: ringRect.maxY)
                        )
                    )
                }
            }

            // 4. Symmetrical sculpted golden end-hoops anchored cleanly at both ends.
            let endAnchorX = length * 0.5 - clampedFerruleLen * 0.48
            drawSculptedGoldenEndHoop(
                in: &layer,
                center: CGPoint(x: -endAnchorX, y: 0),
                tangentRadians: 0,
                pointsLeftOutward: true,
                length: clampedFerruleLen,
                radius: ferruleRadius,
                opacity: 1.0,
                showCloudScroll: showCloudScroll
            )
            drawSculptedGoldenEndHoop(
                in: &layer,
                center: CGPoint(x: endAnchorX, y: 0),
                tangentRadians: 0,
                pointsLeftOutward: false,
                length: clampedFerruleLen,
                radius: ferruleRadius,
                opacity: 1.0,
                showCloudScroll: showCloudScroll
            )
        }
    }

    /// Draws the conserved Ruyi Jingu Bang morphing smoothly between its resting cinnabar-lacquer
    /// needle (`morphProgress == 0`) and a recessed obsidian-gold progress gauge (`morphProgress == 1`)
    /// framed on both ends by the sculpted golden cloud-scroll end-hoops (`金箍变尺`).
    public static func drawProgressStaff(
        in ctx: inout GraphicsContext,
        from a: CGPoint,
        to b: CGPoint,
        morphProgress: CGFloat,
        fillProgress: CGFloat,
        fillColors: [Color],
        isMuted: Bool = false,
        shaftThickness: CGFloat,
        ferruleLength: CGFloat,
        ferruleRadius: CGFloat,
        opacity: Double = 1.0
    ) {
        let m = min(1.0, max(0.0, morphProgress))
        if m <= 0.01 {
            drawStraightStaff(
                in: &ctx,
                from: a,
                to: b,
                shaftThickness: shaftThickness,
                ferruleLength: ferruleLength,
                ferruleRadius: ferruleRadius,
                opacity: opacity,
                showCloudScroll: true
            )
            return
        }

        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = hypot(dx, dy)
        guard length > 4 else { return }
        let f = min(1.0, max(0.0, fillProgress))
        let angle = atan2(dy, dx)
        let mid = CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
        let clampedFerruleLen = min(ferruleLength, length * 0.34)
        let halfShaft = max(2, length * 0.5 - clampedFerruleLen * 0.35)
        let endAnchorX = length * 0.5 - clampedFerruleLen * 0.48
        let innerHalfSpan = max(4, endAnchorX - clampedFerruleLen * 0.38)
        let innerSpan = innerHalfSpan * 2.0
        let halfThick = shaftThickness * 0.5

        ctx.drawLayer { layer in
            layer.opacity = opacity
            layer.translateBy(x: mid.x, y: mid.y)
            layer.rotate(by: .radians(Double(angle)))

            // 1. Grounded drop shadow
            let shadowRect = CGRect(
                x: -length * 0.5 - 1.0,
                y: -halfThick + 1.1,
                width: length + 2.0,
                height: shaftThickness + 1.8
            )
            layer.fill(
                Path(roundedRect: shadowRect, cornerRadius: (shaftThickness + 1.8) * 0.5),
                with: .color(Color.black.opacity(0.44))
            )

            // 2. Resting cinnabar-obsidian shaft cross-fading out as the gauge opens (`1 - m`)
            if m < 0.99 {
                layer.drawLayer { needleLayer in
                    needleLayer.opacity = Double(1.0 - m)
                    let shaftRect = CGRect(x: -halfShaft, y: -halfThick, width: halfShaft * 2, height: shaftThickness)
                    needleLayer.fill(
                        Path(roundedRect: shaftRect, cornerRadius: halfThick),
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: emberSheen.opacity(0.95), location: 0.0),
                                .init(color: cinnabarLacquer, location: 0.34),
                                .init(color: obsidianIron, location: 0.78),
                                .init(color: antiqueBronze.opacity(0.65), location: 1.0)
                            ]),
                            startPoint: CGPoint(x: 0, y: -halfThick),
                            endPoint: CGPoint(x: 0, y: halfThick)
                        )
                    )
                }
            }

            // 3. Recessed obsidian-bronze gauge channel & quarter-tick relief (`m`)
            layer.drawLayer { gaugeLayer in
                gaugeLayer.opacity = Double(m)
                let trackRect = CGRect(x: -innerHalfSpan, y: -halfThick, width: innerSpan, height: shaftThickness)
                let trackPath = Path(roundedRect: trackRect, cornerRadius: halfThick)
                gaugeLayer.fill(
                    trackPath,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.06, green: 0.055, blue: 0.065).opacity(0.96),
                            Color(red: 0.13, green: 0.11, blue: 0.09).opacity(0.92)
                        ]),
                        startPoint: CGPoint(x: 0, y: -halfThick),
                        endPoint: CGPoint(x: 0, y: halfThick)
                    )
                )
                gaugeLayer.stroke(
                    trackPath,
                    with: .color(burnishedGold.opacity(0.38)),
                    style: StrokeStyle(lineWidth: 0.65)
                )

                // Subtle 25% / 50% / 75% inscribed bronze graduation notches along the recessed channel
                if innerSpan >= 84 {
                    for frac in [0.25 as CGFloat, 0.50 as CGFloat, 0.75 as CGFloat] {
                        let tx = -innerHalfSpan + innerSpan * frac
                        var tick = Path()
                        tick.move(to: CGPoint(x: tx, y: -halfThick * 0.62))
                        tick.addLine(to: CGPoint(x: tx, y: halfThick * 0.62))
                        gaugeLayer.stroke(
                            tick,
                            with: .color(burnishedGold.opacity(0.24)),
                            style: StrokeStyle(lineWidth: 0.65, lineCap: .round)
                        )
                    }
                }

                // 4. Active progress fill + dorsal champagne specular ridge + glowing frontier bead
                if isMuted {
                    gaugeLayer.fill(trackPath, with: .color(antiqueBronze.opacity(0.16)))
                } else if f > 0.004 {
                    let fillWidth = max(shaftThickness, innerSpan * f)
                    let fillEndX = min(innerHalfSpan, -innerHalfSpan + fillWidth)
                    let gradientColors = fillColors.isEmpty ? [burnishedGold, champagneGold] : fillColors

                    gaugeLayer.drawLayer { clippedFill in
                        clippedFill.clip(to: trackPath)
                        let fillRect = CGRect(
                            x: -innerHalfSpan,
                            y: -halfThick,
                            width: fillWidth,
                            height: shaftThickness
                        )
                        clippedFill.fill(
                            Path(roundedRect: fillRect, cornerRadius: halfThick),
                            with: .linearGradient(
                                Gradient(colors: gradientColors),
                                startPoint: CGPoint(x: -innerHalfSpan, y: 0),
                                endPoint: CGPoint(x: fillEndX, y: 0)
                            )
                        )

                        // Dorsal champagne specular sheen along filled rod section
                        if fillWidth > 6 {
                            var ridge = Path()
                            ridge.move(to: CGPoint(x: -innerHalfSpan + 2, y: -halfThick * 0.36))
                            ridge.addLine(to: CGPoint(x: fillEndX - 1.5, y: -halfThick * 0.36))
                            clippedFill.stroke(
                                ridge,
                                with: .color(Color.white.opacity(0.56)),
                                style: StrokeStyle(lineWidth: max(0.75, shaftThickness * 0.20), lineCap: .round)
                            )
                        }
                    }

                    // Luminous champagne spark bead at active progress frontier
                    if f > 0.03 && f < 0.985 {
                        let glowR = halfThick * 1.45
                        let glowRect = CGRect(
                            x: fillEndX - glowR,
                            y: -glowR,
                            width: glowR * 2,
                            height: glowR * 2
                        )
                        gaugeLayer.fill(
                            Path(ellipseIn: glowRect),
                            with: .radialGradient(
                                Gradient(colors: [champagneGold.opacity(0.72), .clear]),
                                center: CGPoint(x: fillEndX, y: 0),
                                startRadius: 0.3,
                                endRadius: glowR
                            )
                        )
                        let coreR = max(1.1, halfThick * 0.42)
                        gaugeLayer.fill(
                            Path(ellipseIn: CGRect(x: fillEndX - coreR, y: -coreR, width: coreR * 2, height: coreR * 2)),
                            with: .color(Color.white.opacity(0.92))
                        )
                    }
                }
            }

            // 5. Symmetrical sculpted golden cloud-scroll Ruyi end-hoops framing BOTH sides of the progress bar.
            drawSculptedGoldenEndHoop(
                in: &layer,
                center: CGPoint(x: -endAnchorX, y: 0),
                tangentRadians: 0,
                pointsLeftOutward: true,
                length: clampedFerruleLen,
                radius: ferruleRadius,
                opacity: 1.0,
                showCloudScroll: true
            )
            drawSculptedGoldenEndHoop(
                in: &layer,
                center: CGPoint(x: endAnchorX, y: 0),
                tangentRadians: 0,
                pointsLeftOutward: false,
                length: clampedFerruleLen,
                radius: ferruleRadius,
                opacity: 1.0,
                showCloudScroll: true
            )
        }
    }

    /// Draws the curved/flat Golden Weft Ruyi Jingu Bang beam with unified shaft metallurgy and
    /// tangent-aligned sculpted golden end-hoops (`金纬 · 如意金箍横梁`).
    public static func drawCurvedWeftStaff(
        in ctx: inout GraphicsContext,
        path: Path,
        startX: CGFloat,
        endX: CGFloat,
        leftEnd: CGPoint,
        leftTangent: CGFloat,
        rightEnd: CGPoint,
        rightTangent: CGFloat,
        usesRuyiStaff: Bool,
        shaftThickness: CGFloat = 4.0,
        ferruleLength: CGFloat = 34.0,
        ferruleRadius: CGFloat = 5.4,
        opacity: Double = 1.0
    ) {
        let start = CGPoint(x: startX, y: 0)
        let end = CGPoint(x: endX, y: 0)

        let outerShadow = GraphicsContext.Shading.linearGradient(
            Gradient(stops: [
                .init(color: .clear, location: 0.0),
                .init(color: Color.black.opacity(0.38), location: 0.04),
                .init(color: Color.black.opacity(0.38), location: 0.96),
                .init(color: .clear, location: 1.0)
            ]),
            startPoint: start,
            endPoint: end
        )

        let mainShaft = GraphicsContext.Shading.linearGradient(
            Gradient(stops: usesRuyiStaff ? [
                .init(color: burnishedGold, location: 0.0),
                .init(color: burnishedGold, location: 0.04),
                .init(color: obsidianIron, location: 0.09),
                .init(color: cinnabarLacquer, location: 0.24),
                .init(color: emberSheen.opacity(0.92), location: 0.50),
                .init(color: cinnabarLacquer, location: 0.76),
                .init(color: obsidianIron, location: 0.91),
                .init(color: burnishedGold, location: 0.96),
                .init(color: burnishedGold, location: 1.0)
            ] : [
                .init(color: burnishedGold, location: 0.0),
                .init(color: deepBronzeBarrel, location: 0.16),
                .init(color: burnishedGold.opacity(0.94), location: 0.50),
                .init(color: deepBronzeBarrel, location: 0.84),
                .init(color: burnishedGold, location: 1.0)
            ]),
            startPoint: start,
            endPoint: end
        )

        let dorsalSheen = GraphicsContext.Shading.linearGradient(
            Gradient(stops: [
                .init(color: champagneGold.opacity(0.88), location: 0.0),
                .init(color: burnishedGold.opacity(0.76), location: 0.25),
                .init(color: champagneGold.opacity(0.96), location: 0.50),
                .init(color: burnishedGold.opacity(0.76), location: 0.75),
                .init(color: champagneGold.opacity(0.88), location: 1.0)
            ]),
            startPoint: start,
            endPoint: end
        )

        ctx.drawLayer { layer in
            layer.opacity = opacity
            layer.stroke(
                path.offsetBy(dx: 0, dy: 1.8),
                with: outerShadow,
                style: StrokeStyle(lineWidth: shaftThickness + 2.2, lineCap: .round)
            )
            layer.stroke(
                path,
                with: mainShaft,
                style: StrokeStyle(lineWidth: shaftThickness, lineCap: .round)
            )
            layer.stroke(
                path.offsetBy(dx: 0, dy: -shaftThickness * 0.24),
                with: dorsalSheen,
                style: StrokeStyle(lineWidth: max(0.9, shaftThickness * 0.26), lineCap: .round)
            )

            drawSculptedGoldenEndHoop(
                in: &layer,
                center: leftEnd,
                tangentRadians: leftTangent,
                pointsLeftOutward: true,
                length: ferruleLength,
                radius: ferruleRadius,
                opacity: 1.0,
                showCloudScroll: true
            )
            drawSculptedGoldenEndHoop(
                in: &layer,
                center: rightEnd,
                tangentRadians: rightTangent,
                pointsLeftOutward: false,
                length: ferruleLength,
                radius: ferruleRadius,
                opacity: 1.0,
                showCloudScroll: true
            )
        }
    }

    /// Sculpted Ruyi Jingu Bang Golden End-Hoop (`如意金箍棒双端云纹箍头`), parametrically scaled
    /// so every staff instance (Island bottom bar, dormant needle, Golden Weft beam, audio string)
    /// shares identical silhouette proportions and metallurgy.
    public static func drawSculptedGoldenEndHoop(
        in ctx: inout GraphicsContext,
        center: CGPoint,
        tangentRadians: CGFloat,
        pointsLeftOutward: Bool,
        length: CGFloat,
        radius: CGFloat,
        opacity: Double = 1.0,
        showCloudScroll: Bool = true
    ) {
        let l = max(6.0, length)
        let r = max(1.6, radius)

        ctx.drawLayer { layer in
            layer.opacity = opacity
            layer.translateBy(x: center.x, y: center.y)
            layer.rotate(by: .radians(Double(tangentRadians)))
            if !pointsLeftOutward {
                layer.scaleBy(x: -1.0, y: 1.0)
            }
            // Local frame after mirror: `-X` points outward toward tip, `+X` points inward along shaft.
            let goldCylinder = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [
                    .init(color: champagneGold, location: 0.0),
                    .init(color: burnishedGold, location: 0.44),
                    .init(color: antiqueBronze, location: 0.85),
                    .init(color: burnishedGold.opacity(0.86), location: 1.0)
                ]),
                startPoint: CGPoint(x: 0, y: -r * 1.16),
                endPoint: CGPoint(x: 0, y: r * 1.16)
            )
            let bronzeBarrel = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [
                    .init(color: burnishedGold.opacity(0.95), location: 0.0),
                    .init(color: deepBronzeBarrel, location: 0.30),
                    .init(color: obsidianIron, location: 0.72),
                    .init(color: antiqueBronze, location: 1.0)
                ]),
                startPoint: CGPoint(x: 0, y: -r * 0.90),
                endPoint: CGPoint(x: 0, y: r * 0.90)
            )

            // Soft drop shadow beneath the ferrule assembly.
            let shadowHull = Path(
                roundedRect: CGRect(x: -l * 0.56, y: -r * 0.86 + 0.9, width: l * 1.12, height: r * 2.02),
                cornerRadius: r * 0.85
            )
            layer.fill(shadowHull, with: .color(Color.black.opacity(0.38)))

            // 1. Outermost domed golden pommel tip + raised outer relief collar (`外端金顶冠 + 浮雕金箍环`).
            let pommelTip = Path(
                roundedRect: CGRect(x: -l * 0.55, y: -r * 0.82, width: l * 0.14, height: r * 1.64),
                cornerRadius: r * 0.48
            )
            let outerFlange = Path(
                roundedRect: CGRect(x: -l * 0.44, y: -r * 1.08, width: l * 0.13, height: r * 2.16),
                cornerRadius: min(l * 0.06, r * 0.42)
            )
            layer.fill(pommelTip, with: goldCylinder)
            layer.fill(outerFlange, with: goldCylinder)

            // 2. Central engraved bronze-obsidian sleeve (`鎏金如意云纹箍身`).
            let sleeveRect = CGRect(x: -l * 0.33, y: -r * 0.86, width: l * 0.56, height: r * 1.72)
            let sleevePath = Path(roundedRect: sleeveRect, cornerRadius: max(1.0, r * 0.34))
            layer.fill(sleevePath, with: bronzeBarrel)
            layer.stroke(sleevePath, with: .color(burnishedGold.opacity(0.84)), lineWidth: max(0.55, r * 0.14))

            // Engraved double Ruyi cloud-scroll motif when ferrule is large enough to resolve cleanly.
            if showCloudScroll && l >= 12.0 {
                var scroll = Path()
                scroll.move(to: CGPoint(x: -l * 0.25, y: r * 0.28))
                scroll.addCurve(
                    to: CGPoint(x: -l * 0.04, y: -r * 0.26),
                    control1: CGPoint(x: -l * 0.19, y: -r * 0.62),
                    control2: CGPoint(x: -l * 0.10, y: r * 0.56)
                )
                scroll.addCurve(
                    to: CGPoint(x: l * 0.16, y: r * 0.24),
                    control1: CGPoint(x: l * 0.03, y: -r * 0.58),
                    control2: CGPoint(x: l * 0.10, y: r * 0.56)
                )
                layer.stroke(
                    scroll,
                    with: .color(champagneGold.opacity(0.92)),
                    style: StrokeStyle(lineWidth: max(0.75, r * 0.20), lineCap: .round)
                )
            }

            // 3. Raised mid collar + stepped inner clamping gold rings (`束棒双金箍环`).
            let midCollar = Path(
                roundedRect: CGRect(x: -l * 0.08, y: -r * 1.00, width: l * 0.085, height: r * 2.00),
                cornerRadius: max(0.7, r * 0.28)
            )
            let innerFlange = Path(
                roundedRect: CGRect(x: l * 0.22, y: -r * 1.04, width: l * 0.115, height: r * 2.08),
                cornerRadius: max(0.8, r * 0.34)
            )
            let innerTaper = Path(
                roundedRect: CGRect(x: l * 0.32, y: -r * 0.74, width: l * 0.13, height: r * 1.48),
                cornerRadius: max(0.7, r * 0.32)
            )
            for ring in [midCollar, innerFlange, innerTaper] {
                layer.fill(ring, with: goldCylinder)
                layer.stroke(ring, with: .color(Color.white.opacity(0.28)), lineWidth: max(0.35, r * 0.08))
            }
        }
    }
}

/// Sculpted Obsidian-Gold Monkey Hair Clone satellite (`猴毛分身`状态灵珠, `ADR-024` / `ADR-030`).
///
/// Replaces the legacy translucent gray glass bridge capsule + white glass orb with a self-contained
/// obsidian-gold Wukong Hair Clone medallion (miniature twin ears, golden fillet, curled golden hair
/// tail, delicate golden silk tether to the island rim, and high-contrast status glyph + optional
/// corner count pill) that remains razor-sharp on both light and dark desktop wallpapers.
public struct IslandLiquidSatelliteOverlay: View {
    public let islandRect: CGRect
    public let satelliteRect: CGRect?
    public let badge: IslandSatelliteBadgeModel?
    public let surfaceStyle: IslandSurfaceStyle
    public let accentColor: Color
    public let accentHighlightColor: Color
    public let reduceMotion: Bool
    public let reduceTransparency: Bool
    public let accessibilityLabel: String?
    public let onTap: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @State private var isHovered = false

    private static let champagneGold = RuyiStaffCanvasRenderer.champagneGold
    private static let burnishedGold = RuyiStaffCanvasRenderer.burnishedGold
    private static let antiqueBronze = RuyiStaffCanvasRenderer.antiqueBronze
    private static let nephriteCrown = Color(red: 46.0 / 255.0, green: 42.0 / 255.0, blue: 37.0 / 255.0)
    private static let nephriteBody = Color(red: 21.0 / 255.0, green: 19.0 / 255.0, blue: 18.0 / 255.0)
    private static let obsidianVoid = Color(red: 9.0 / 255.0, green: 8.5 / 255.0, blue: 8.5 / 255.0)
    private static let cinnabarUrgent = Color(red: 224.0 / 255.0, green: 86.0 / 255.0, blue: 59.0 / 255.0)

    public init(
        islandRect: CGRect,
        satelliteRect: CGRect?,
        badge: IslandSatelliteBadgeModel?,
        surfaceStyle: IslandSurfaceStyle,
        accentColor: Color,
        accentHighlightColor: Color,
        reduceMotion: Bool,
        reduceTransparency: Bool,
        accessibilityLabel: String? = nil,
        onTap: @escaping () -> Void
    ) {
        self.islandRect = islandRect
        self.satelliteRect = satelliteRect
        self.badge = badge
        self.surfaceStyle = surfaceStyle
        self.accentColor = accentColor
        self.accentHighlightColor = accentHighlightColor
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.accessibilityLabel = accessibilityLabel
        self.onTap = onTap
    }

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased

        ZStack(alignment: .topLeading) {
            // Delicate golden hair-silk tether linking the island's trailing rim to the Monkey Hair Clone.
            // Zero gray glass bridge capsules overlapping the island edge.
            if let rect = satelliteRect, badge != nil {
                hairSilkTether(from: CGPoint(x: islandRect.maxX - 0.5, y: rect.midY), to: CGPoint(x: rect.minX + 1.5, y: rect.midY))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if let rect = satelliteRect, let badge {
                Button(action: onTap) {
                    monkeyHairCloneBody(badge: badge, size: rect.width, flat: flat)
                }
                .buttonStyle(JadePressableStyle(scale: 0.91))
                .focusEffectDisabled()
                .accessibilityLabel(accessibilityLabel ?? badge.countText ?? "")
                .onHover { hovering in
                    withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                        isHovered = hovering
                    }
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .scale(scale: 0.58).combined(with: .opacity).combined(with: .offset(x: -12)),
                            removal: .scale(scale: 0.52).combined(with: .opacity).combined(with: .offset(x: -12))
                        )
                )
                .position(x: rect.midX, y: rect.midY)
            }
        }
        .animation(
            JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion),
            value: satelliteRect != nil
        )
        .animation(
            JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion),
            value: badge
        )
    }

    private func hairSilkTether(from start: CGPoint, to end: CGPoint) -> some View {
        let width = max(4, end.x - start.x)
        let height: CGFloat = 12
        return Canvas(rendersAsynchronously: false) { ctx, size in
            let midY = size.height * 0.5
            var strand = Path()
            strand.move(to: CGPoint(x: 0, y: midY))
            strand.addCurve(
                to: CGPoint(x: size.width, y: midY),
                control1: CGPoint(x: size.width * 0.34, y: midY - 2.6),
                control2: CGPoint(x: size.width * 0.68, y: midY + 2.2)
            )
            ctx.stroke(
                strand,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Self.antiqueBronze.opacity(0.22), location: 0.0),
                        .init(color: Self.champagneGold.opacity(0.86), location: 0.55),
                        .init(color: Self.burnishedGold.opacity(0.45), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: 0, y: midY),
                    endPoint: CGPoint(x: size.width, y: midY)
                ),
                style: StrokeStyle(lineWidth: 1.15, lineCap: .round)
            )
            let sparkRect = CGRect(x: size.width * 0.46 - 1.1, y: midY - 1.5, width: 2.2, height: 2.2)
            ctx.fill(Path(ellipseIn: sparkRect), with: .color(Self.champagneGold.opacity(0.92)))
        }
        .frame(width: width, height: height)
        .position(x: (start.x + end.x) * 0.5, y: start.y)
    }

    @ViewBuilder
    private func monkeyHairCloneBody(
        badge: IslandSatelliteBadgeModel,
        size: CGFloat,
        flat: Bool
    ) -> some View {
        let isUrgent: Bool = {
            if case .widget(_, _, _, let urgent) = badge { return urgent }
            return false
        }()
        let haloTint: Color = isUrgent ? Self.cinnabarUrgent : Self.burnishedGold
        let visualSize = size + 6

        ZStack {
            // Sculpted Monkey Hair Clone silhouette (`猴毛分身`: ears, obsidian-jade head orb, mini golden fillet, curled hair wisp).
            Canvas(rendersAsynchronously: false) { ctx, canvasSize in
                let cx = canvasSize.width * 0.5
                let cy = canvasSize.height * 0.53
                let r = size * 0.45

                // 1. Subtle golden aura behind clone.
                if !flat {
                    let auraR = r * 1.48
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: cx - auraR, y: cy - auraR, width: auraR * 2, height: auraR * 2)),
                        with: .radialGradient(
                            Gradient(colors: [
                                haloTint.opacity(isHovered ? 0.34 : 0.22),
                                Self.champagneGold.opacity(0.08),
                                .clear
                            ]),
                            center: CGPoint(x: cx, y: cy),
                            startRadius: r * 0.55,
                            endRadius: auraR
                        )
                    )
                }

                // 2. Curled golden monkey-hair tail wisp sweeping gracefully from lower-left (`金丝猴毛飘尾`).
                var tail = Path()
                tail.move(to: CGPoint(x: cx - r * 0.72, y: cy + r * 0.48))
                tail.addCurve(
                    to: CGPoint(x: cx - r * 1.24, y: cy + r * 0.14),
                    control1: CGPoint(x: cx - r * 1.05, y: cy + r * 0.76),
                    control2: CGPoint(x: cx - r * 1.32, y: cy + r * 0.42)
                )
                ctx.stroke(
                    tail,
                    with: .linearGradient(
                        Gradient(colors: [Self.antiqueBronze, Self.burnishedGold, Self.champagneGold]),
                        startPoint: CGPoint(x: cx - r * 0.72, y: cy + r * 0.48),
                        endPoint: CGPoint(x: cx - r * 1.24, y: cy + r * 0.14)
                    ),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                )

                // 3. Twin miniature monkey ears flanking the obsidian orb (`灵猴双小耳`).
                for sign in [-1.0, 1.0] {
                    let sx = CGFloat(sign)
                    let earCenter = CGPoint(x: cx + sx * (r * 0.96), y: cy - r * 0.08)
                    let earRect = CGRect(x: earCenter.x - 2.7, y: earCenter.y - 3.3, width: 5.4, height: 6.6)
                    let earPath = Path(ellipseIn: earRect)
                    ctx.fill(
                        earPath,
                        with: .linearGradient(
                            Gradient(colors: [Self.nephriteCrown, Self.obsidianVoid]),
                            startPoint: CGPoint(x: earRect.midX, y: earRect.minY),
                            endPoint: CGPoint(x: earRect.midX, y: earRect.maxY)
                        )
                    )
                    ctx.stroke(earPath, with: .color(Self.burnishedGold.opacity(0.86)), lineWidth: 0.75)

                    let innerRect = earRect.insetBy(dx: 1.4, dy: 1.8)
                    ctx.fill(Path(ellipseIn: innerRect), with: .color(Self.burnishedGold.opacity(0.32)))
                }

                // 4. Deep obsidian-gold nephrite core medallion (`玄墨玉分身主珠` — zero white glass washout).
                let orbRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
                let orbPath = Path(ellipseIn: orbRect)
                ctx.fill(
                    orbPath,
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Self.nephriteCrown, location: 0.0),
                            .init(color: Self.nephriteBody, location: 0.56),
                            .init(color: Self.obsidianVoid, location: 1.0)
                        ]),
                        center: CGPoint(x: cx, y: cy - r * 0.34),
                        startRadius: 1.0,
                        endRadius: r * 1.15
                    )
                )
                ctx.stroke(
                    orbPath,
                    with: .linearGradient(
                        Gradient(colors: [
                            Self.champagneGold.opacity(isHovered ? 0.98 : 0.88),
                            haloTint.opacity(0.76),
                            Self.antiqueBronze.opacity(0.68)
                        ]),
                        startPoint: CGPoint(x: cx, y: orbRect.minY),
                        endPoint: CGPoint(x: cx, y: orbRect.maxY)
                    ),
                    lineWidth: flat ? 1.25 : 1.05
                )

                // 5. Miniature 3D Burnished-Gold Tightening Fillet (`迷你鎏金紧箍儿`) crowning the top arc.
                var fillet = Path()
                fillet.move(to: CGPoint(x: cx - r * 0.78, y: cy - r * 0.62))
                fillet.addQuadCurve(
                    to: CGPoint(x: cx + r * 0.78, y: cy - r * 0.62),
                    control: CGPoint(x: cx, y: cy - r * 1.06)
                )
                ctx.stroke(
                    fillet,
                    with: .linearGradient(
                        Gradient(colors: [Self.antiqueBronze, Self.champagneGold, Self.burnishedGold, Self.antiqueBronze]),
                        startPoint: CGPoint(x: cx - r * 0.78, y: cy - r * 0.8),
                        endPoint: CGPoint(x: cx + r * 0.78, y: cy - r * 0.8)
                    ),
                    style: StrokeStyle(lineWidth: 2.1, lineCap: .round)
                )
                // Twin inward Ruyi fillet curl tips at the crown center.
                for sign in [-1.0, 1.0] {
                    let sx = CGFloat(sign)
                    var curl = Path()
                    curl.move(to: CGPoint(x: cx + sx * 2.5, y: cy - r * 0.86))
                    curl.addQuadCurve(
                        to: CGPoint(x: cx + sx * 0.55, y: cy - r * 1.16),
                        control: CGPoint(x: cx + sx * 2.1, y: cy - r * 1.22)
                    )
                    ctx.stroke(
                        curl,
                        with: .color(Self.champagneGold),
                        style: StrokeStyle(lineWidth: 1.05, lineCap: .round)
                    )
                }
            }
            .frame(width: visualSize, height: visualSize)

            // Centered sculpted Obsidian-Gold status icon inside the clone's nephrite face.
            JadeIcon(
                name: badge.iconName,
                size: badge.countText == nil ? 13.5 : 12.5,
                style: .duoJade,
                material: isUrgent ? .cinnabarRed : .obsidianGold,
                active: true
            )
            .offset(y: 1.0)

            // Crisp corner count badge when carrying tasks or paste queue counts (never crowds the icon).
            if let countText = badge.countText {
                Text(countText)
                    .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(Self.champagneGold)
                    .contentTransition(.numericText())
                    .padding(.horizontal, 3.5)
                    .frame(minWidth: 13, minHeight: 13)
                    .background(
                        Capsule(style: .circular)
                            .fill(Self.obsidianVoid)
                            .overlay(
                                Capsule(style: .circular)
                                    .strokeBorder(Self.burnishedGold.opacity(0.86), lineWidth: 0.75)
                            )
                    )
                    .offset(x: size * 0.36, y: size * 0.34)
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(isHovered && !reduceMotion ? 1.08 : 1.0)
        .shadow(color: Color.black.opacity(flat ? 0.12 : 0.48), radius: isHovered ? 9 : 6, y: 2.5)
        .contentShape(Circle())
    }
}

// MARK: - iPhone-Style Edit Mode Jiggle (`MOT-04` / `MOT-05` Compliant)

/// Subtle edit-mode rock (`±0.55°–0.85°` gentle sway staggered per tile, zero idle cost when inactive,
/// paused immediately while dragging, and strictly disabled under Reduce Motion).
private struct JadeEditJiggleModifier: ViewModifier {
    let isActive: Bool
    let seed: Int
    let amplitudeDegrees: Double
    let reduceMotion: Bool

    @State private var angleDegrees: Double = 0
    @State private var verticalBob: CGFloat = 0
    @State private var staggerTask: Task<Void, Never>?

    private var shouldJiggle: Bool {
        isActive && !reduceMotion
    }

    private var signedAmplitude: Double {
        let magnitude = max(0.3, min(1.8, amplitudeDegrees))
        return (seed & 1) == 0 ? magnitude : -magnitude
    }

    private var halfPeriodSeconds: Double {
        0.36 + Double(abs(seed) % 5) * 0.035
    }

    private var staggerMilliseconds: Int {
        (abs(seed) % 7) * 45
    }

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(angleDegrees))
            .offset(y: verticalBob)
            .onAppear {
                syncJiggleState(active: shouldJiggle)
            }
            .onChange(of: shouldJiggle) { _, active in
                syncJiggleState(active: active)
            }
            .onDisappear {
                staggerTask?.cancel()
                staggerTask = nil
                angleDegrees = 0
                verticalBob = 0
            }
    }

    private func syncJiggleState(active: Bool) {
        staggerTask?.cancel()
        staggerTask = nil

        guard active else {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                angleDegrees = 0
                verticalBob = 0
            }
            return
        }

        let target = signedAmplitude
        let bob: CGFloat = (seed & 2) == 0 ? 0.3 : -0.3
        let period = halfPeriodSeconds
        let delayMs = staggerMilliseconds

        withAnimation(.easeOut(duration: 0.14)) {
            angleDegrees = -target
            verticalBob = -bob
        }
        staggerTask = Task { @MainActor in
            if delayMs > 0 {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: period).repeatForever(autoreverses: true)) {
                angleDegrees = target
                verticalBob = bob
            }
        }
    }
}

public extension View {
    /// Applies a gentle edit-mode left-right rock that staggers per `seed`,
    /// settles smoothly to rest when inactive, and disables cleanly when `reduceMotion` is enabled.
    func jadeEditJiggle(
        isActive: Bool,
        seed: Int,
        amplitudeDegrees: Double = 0.85,
        reduceMotion: Bool
    ) -> some View {
        modifier(
            JadeEditJiggleModifier(
                isActive: isActive,
                seed: seed,
                amplitudeDegrees: amplitudeDegrees,
                reduceMotion: reduceMotion
            )
        )
    }
}

