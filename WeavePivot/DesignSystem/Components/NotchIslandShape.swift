import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Unified $G^2$-continuous superellipse silhouette for Weave Island 2.0 (`WEAVE_ISLAND_SPEC §2.2`, `ADR-024`).
/// Uses smooth cubic Bézier superellipse transitions for both concave top-shoulder ears and bottom corners
/// (eliminating the abrupt curvature break of quadratic Bézier arcs) when fused with a display notch,
/// and continuous squircle rounding when detached on external notchless monitors.
public struct NotchIslandShape: InsettableShape, Equatable {
    public var midX: CGFloat
    public var width: CGFloat
    public var height: CGFloat
    public var earRadius: CGFloat
    public var bottomRadius: CGFloat
    public var isNotchFused: Bool
    public var insetAmount: CGFloat = 0

    /// Cubic handle factor for $G^2$-smooth concave top-shoulder ears and squircle bottom corners.
    private static let earHandleFactor: CGFloat = 0.62
    private static let cornerHandleFactor: CGFloat = 0.66

    public init(
        midX: CGFloat,
        width: CGFloat,
        height: CGFloat,
        earRadius: CGFloat,
        bottomRadius: CGFloat,
        isNotchFused: Bool = true,
        insetAmount: CGFloat = 0
    ) {
        self.midX = midX
        self.width = width
        self.height = height
        self.earRadius = earRadius
        self.bottomRadius = bottomRadius
        self.isNotchFused = isNotchFused
        self.insetAmount = insetAmount
    }

    public nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(width, height), AnimatablePair(earRadius, bottomRadius)) }
        set {
            width = newValue.first.first
            height = newValue.first.second
            earRadius = newValue.second.first
            bottomRadius = newValue.second.second
        }
    }

    public var bodyRect: CGRect {
        let effectiveWidth = max(0, width - insetAmount * 2)
        let effectiveHeight = max(0, height - insetAmount * (isNotchFused ? 1 : 2))
        let topY = isNotchFused ? 0 : insetAmount
        return CGRect(x: midX - effectiveWidth / 2, y: topY, width: effectiveWidth, height: effectiveHeight)
    }

    public func inset(by amount: CGFloat) -> NotchIslandShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let body = bodyRect
        guard body.width > 0, body.height > 0 else { return Path() }

        if !isNotchFused {
            let corner = max(0, min(bottomRadius, min(body.width, body.height) / 2))
            return Path(roundedRect: body, cornerRadius: corner, style: .continuous)
        }

        let minX = body.minX
        let maxX = body.maxX
        let maxY = body.maxY
        let corner = max(0, min(bottomRadius, body.height / 2, body.width / 2))
        let flare = max(0, min(earRadius, max(0, body.height - corner * 0.5)))
        let eK = Self.earHandleFactor
        let cK = Self.cornerHandleFactor
        let cornerLead = min(corner * 1.18, body.width * 0.48, max(0, body.height - flare))

        var path = Path()
        path.move(to: CGPoint(x: minX - flare, y: 0))
        if flare > 0 {
            path.addCurve(
                to: CGPoint(x: minX, y: flare),
                control1: CGPoint(x: minX - flare * (1 - eK), y: 0),
                control2: CGPoint(x: minX, y: flare * (1 - eK))
            )
        }
        path.addLine(to: CGPoint(x: minX, y: maxY - cornerLead))
        if cornerLead > 0 {
            path.addCurve(
                to: CGPoint(x: minX + cornerLead, y: maxY),
                control1: CGPoint(x: minX, y: maxY - cornerLead * (1 - cK)),
                control2: CGPoint(x: minX + cornerLead * (1 - cK), y: maxY)
            )
        }
        path.addLine(to: CGPoint(x: maxX - cornerLead, y: maxY))
        if cornerLead > 0 {
            path.addCurve(
                to: CGPoint(x: maxX, y: maxY - cornerLead),
                control1: CGPoint(x: maxX - cornerLead * (1 - cK), y: maxY),
                control2: CGPoint(x: maxX, y: maxY - cornerLead * (1 - cK))
            )
        }
        path.addLine(to: CGPoint(x: maxX, y: flare))
        if flare > 0 {
            path.addCurve(
                to: CGPoint(x: maxX + flare, y: 0),
                control1: CGPoint(x: maxX, y: flare * (1 - eK)),
                control2: CGPoint(x: maxX + flare * (1 - eK), y: 0)
            )
        }
        path.closeSubpath()
        return path
    }

    /// Open stroke path tracing only the visible left/bottom/right perimeter for `notchFused`
    /// (starting & ending at `y = topClipY` without closing across the top hardware bezel seam),
    /// or the full continuous capsule path when detached (`ISL-MT-23`).
    public func openRimPath(topClipY: CGFloat = 1.5) -> Path {
        let body = bodyRect
        guard body.width > 0, body.height > 0 else { return Path() }

        if !isNotchFused {
            let insetBody = body.insetBy(dx: 0.75, dy: 0.75)
            guard insetBody.width > 0, insetBody.height > 0 else { return Path() }
            let corner = max(0, min(bottomRadius, min(insetBody.width, insetBody.height) / 2))
            return Path(roundedRect: insetBody, cornerRadius: corner, style: .continuous)
        }

        let minX = body.minX
        let maxX = body.maxX
        let maxY = body.maxY
        let corner = max(0, min(bottomRadius, body.height / 2, body.width / 2))
        let flare = max(0, min(earRadius, max(0, body.height - corner * 0.5)))
        let eK = Self.earHandleFactor
        let cK = Self.cornerHandleFactor
        let cornerLead = min(corner * 1.18, body.width * 0.48, max(0, body.height - flare))
        let startY = min(max(0, topClipY), max(0, maxY - cornerLead))

        var path = Path()
        if flare > 0, startY < flare {
            let p0 = CGPoint(x: minX - flare, y: 0)
            let p1 = CGPoint(x: minX - flare * (1 - eK), y: 0)
            let p2 = CGPoint(x: minX, y: flare * (1 - eK))
            let p3 = CGPoint(x: minX, y: flare)
            let t = Self.cubicT(forTargetY: startY, y0: p0.y, y1: p1.y, y2: p2.y, y3: p3.y)
            let (_, rightSeg) = Self.splitCubic(p0: p0, p1: p1, p2: p2, p3: p3, at: t)
            path.move(to: rightSeg.0)
            path.addCurve(to: rightSeg.3, control1: rightSeg.1, control2: rightSeg.2)
        } else {
            path.move(to: CGPoint(x: minX, y: startY))
        }

        path.addLine(to: CGPoint(x: minX, y: maxY - cornerLead))
        if cornerLead > 0 {
            path.addCurve(
                to: CGPoint(x: minX + cornerLead, y: maxY),
                control1: CGPoint(x: minX, y: maxY - cornerLead * (1 - cK)),
                control2: CGPoint(x: minX + cornerLead * (1 - cK), y: maxY)
            )
        }
        path.addLine(to: CGPoint(x: maxX - cornerLead, y: maxY))
        if cornerLead > 0 {
            path.addCurve(
                to: CGPoint(x: maxX, y: maxY - cornerLead),
                control1: CGPoint(x: maxX - cornerLead * (1 - cK), y: maxY),
                control2: CGPoint(x: maxX, y: maxY - cornerLead * (1 - cK))
            )
        }

        if flare > 0, startY < flare {
            let p0 = CGPoint(x: maxX, y: flare)
            let p1 = CGPoint(x: maxX, y: flare * (1 - eK))
            let p2 = CGPoint(x: maxX + flare * (1 - eK), y: 0)
            let p3 = CGPoint(x: maxX + flare, y: 0)
            // Descending Y from flare -> 0; solve symmetrically on inverted Y.
            let t = 1 - Self.cubicT(forTargetY: startY, y0: p3.y, y1: p2.y, y2: p1.y, y3: p0.y)
            let (leftSeg, _) = Self.splitCubic(p0: p0, p1: p1, p2: p2, p3: p3, at: t)
            path.addLine(to: leftSeg.0)
            path.addCurve(to: leftSeg.3, control1: leftSeg.1, control2: leftSeg.2)
        } else {
            path.addLine(to: CGPoint(x: maxX, y: startY))
        }
        return path
    }

    /// Monotonic cubic Y solver via 10-step bisection (< 0.002 pt precision).
    private static func cubicT(forTargetY target: CGFloat, y0: CGFloat, y1: CGFloat, y2: CGFloat, y3: CGFloat) -> CGFloat {
        var low: CGFloat = 0
        var high: CGFloat = 1
        for _ in 0..<10 {
            let mid = (low + high) * 0.5
            let u = 1 - mid
            let y = u * u * u * y0 + 3 * u * u * mid * y1 + 3 * u * mid * mid * y2 + mid * mid * mid * y3
            if y < target {
                low = mid
            } else {
                high = mid
            }
        }
        return (low + high) * 0.5
    }

    /// Exact De Casteljau cubic split returning `(leftHalf, rightHalf)`.
    private static func splitCubic(
        p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint, at t: CGFloat
    ) -> ((CGPoint, CGPoint, CGPoint, CGPoint), (CGPoint, CGPoint, CGPoint, CGPoint)) {
        func lerp(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        let q0 = lerp(p0, p1)
        let q1 = lerp(p1, p2)
        let q2 = lerp(p2, p3)
        let r0 = lerp(q0, q1)
        let r1 = lerp(q1, q2)
        let s = lerp(r0, r1)
        return ((p0, q0, r0, s), (s, r1, q2, p3))
    }
}

/// Single source of truth for dormant gold rim colors and stroke weights (`ADR-021`, `CLP-12`, `ISL-MT-23`).
/// Tuned for clear legibility along both vertical notch sides and bottom edge over bright white apps
/// and light menu bars while remaining refined and seamless on dark wallpapers.
public enum DormantGoldRimPalette {
    public static let burnishedGoldRGB: (CGFloat, CGFloat, CGFloat) = (181.0 / 255.0, 126.0 / 255.0, 34.0 / 255.0)
    public static let richWarmGoldRGB: (CGFloat, CGFloat, CGFloat) = (216.0 / 255.0, 162.0 / 255.0, 54.0 / 255.0)
    public static let bronzeUnderCasingRGB: (CGFloat, CGFloat, CGFloat) = (78.0 / 255.0, 50.0 / 255.0, 10.0 / 255.0)
    public static let deepGoldTrailRGB: (CGFloat, CGFloat, CGFloat) = (196.0 / 255.0, 130.0 / 255.0, 24.0 / 255.0)
    public static let luminousGoldRGB: (CGFloat, CGFloat, CGFloat) = (255.0 / 255.0, 230.0 / 255.0, 153.0 / 255.0)

    public static let baseLineWidth: CGFloat = 1.5
    public static let highContrastFlatLineWidth: CGFloat = 1.75
    public static let underCasingLineWidth: CGFloat = 2.6
    public static let baseHaloLineWidth: CGFloat = 3.0
    public static let shimmerGlowLineWidth: CGFloat = 5.0
    public static let shimmerCoreLineWidth: CGFloat = 2.2
    public static let glowBleed: CGFloat = 16.0

    public static let sideAlpha: CGFloat = 0.88
    public static let centerAlpha: CGFloat = 0.96
    public static let underCasingAlpha: CGFloat = 0.28
    public static let baseHaloStrokeAlpha: CGFloat = 0.42
    public static let baseHaloShadowRadius: CGFloat = 8.5
    public static let baseHaloShadowOpacity: Float = 0.82
    public static let shimmerHaloShadowRadius: CGFloat = 10.0
    public static let shimmerHaloShadowOpacity: Float = 0.90

    /// Calm idle golden silk sweep period (seconds).
    public static let ambientDefaultDuration: CFTimeInterval = 5.4
    /// Accelerated golden silk sweep period while audio playback is active (seconds).
    public static let ambientMediaPlaybackDuration: CFTimeInterval = 1.65

    public static func cgColor(_ rgb: (CGFloat, CGFloat, CGFloat), alpha: CGFloat = 1.0) -> CGColor {
        NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha).cgColor
    }

    public static func swiftUIColor(_ rgb: (CGFloat, CGFloat, CGFloat), opacity: Double = 1.0) -> Color {
        Color(red: rgb.0, green: rgb.1, blue: rgb.2, opacity: opacity)
    }
}

/// GPU-composited CoreAnimation ambient gold silk shimmer (`ISL-MT-23`).
/// Runs the repeating sweep (5.4 s calm / 1.65 s audio playback) + one-shot 1.2 s pulse purely inside
/// WindowServer's compositor using `CAGradientLayer` masked by `CAShapeLayer(openRimPath)` — zero timers,
/// zero SwiftUI body invalidations, and near-0% idle CPU in WeavePivot.
public struct DormantGoldRimLayerView: NSViewRepresentable {
    public let shape: NotchIslandShape
    public let ambientActive: Bool
    public let ambientCycleDuration: CFTimeInterval
    public let pulseToken: UInt64
    public let reduceMotion: Bool
    public let flat: Bool
    public let increasedContrast: Bool
    public let rimPalette: IslandRimPaletteMode
    public let accentColor: Color
    public let accentHighlightColor: Color

    public init(
        shape: NotchIslandShape,
        ambientActive: Bool,
        ambientCycleDuration: CFTimeInterval = DormantGoldRimPalette.ambientDefaultDuration,
        pulseToken: UInt64,
        reduceMotion: Bool,
        flat: Bool,
        increasedContrast: Bool,
        rimPalette: IslandRimPaletteMode = .goldenWeft,
        accentColor: Color = JadePalette.jade,
        accentHighlightColor: Color = JadePalette.highlight
    ) {
        self.shape = shape
        self.ambientActive = ambientActive
        self.ambientCycleDuration = ambientCycleDuration
        self.pulseToken = pulseToken
        self.reduceMotion = reduceMotion
        self.flat = flat
        self.increasedContrast = increasedContrast
        self.rimPalette = rimPalette
        self.accentColor = accentColor
        self.accentHighlightColor = accentHighlightColor
    }

    public func makeNSView(context: Context) -> DormantGoldRimNSView {
        let view = DormantGoldRimNSView()
        view.update(
            shape: shape,
            ambientActive: ambientActive,
            ambientCycleDuration: ambientCycleDuration,
            pulseToken: pulseToken,
            reduceMotion: reduceMotion,
            flat: flat,
            increasedContrast: increasedContrast,
            rimPalette: rimPalette,
            accentColor: accentColor,
            accentHighlightColor: accentHighlightColor,
            isInitialMount: true
        )
        return view
    }

    public func updateNSView(_ nsView: DormantGoldRimNSView, context: Context) {
        nsView.update(
            shape: shape,
            ambientActive: ambientActive,
            ambientCycleDuration: ambientCycleDuration,
            pulseToken: pulseToken,
            reduceMotion: reduceMotion,
            flat: flat,
            increasedContrast: increasedContrast,
            rimPalette: rimPalette,
            accentColor: accentColor,
            accentHighlightColor: accentHighlightColor,
            isInitialMount: false
        )
    }

    public static func dismantleNSView(_ nsView: DormantGoldRimNSView, coordinator: ()) {
        nsView.stopAnimations()
    }
}

@MainActor
public final class DormantGoldRimNSView: NSView {
    private let baseHaloLayer = CAShapeLayer()
    private let baseGlowLayer = CAShapeLayer()
    private let baseGradientLayer = CAGradientLayer()
    private let baseMaskLayer = CAShapeLayer()
    private let shimmerGlowHostLayer = CALayer()
    private let shimmerGlowGradientLayer = CAGradientLayer()
    private let shimmerGlowMaskLayer = CAShapeLayer()
    private let shimmerGradientLayer = CAGradientLayer()
    private let shimmerMaskLayer = CAShapeLayer()
    private let pulseGlowHostLayer = CALayer()
    private let pulseGlowGradientLayer = CAGradientLayer()
    private let pulseGlowMaskLayer = CAShapeLayer()
    private let pulseGradientLayer = CAGradientLayer()
    private let pulseMaskLayer = CAShapeLayer()

    private var lastPulseToken: UInt64 = 0
    private var isAmbientRunning = false
    private var activeAmbientDuration: CFTimeInterval = DormantGoldRimPalette.ambientDefaultDuration
    private var cachedGeometryKey: String = ""

    private static let ambientLocationKey = "weave.goldRim.ambientLocations"
    private static let ambientOpacityKey = "weave.goldRim.ambientOpacity"
    private static let pulseLocationKey = "weave.goldRim.pulseLocations"
    private static let pulseOpacityKey = "weave.goldRim.pulseOpacity"

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        setupSublayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override var isFlipped: Bool { true }
    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncContentsScale()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncContentsScale()
    }

    private func syncContentsScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let allLayers: [CALayer] = [
            baseHaloLayer,
            baseGlowLayer,
            baseGradientLayer,
            baseMaskLayer,
            shimmerGlowHostLayer,
            shimmerGlowGradientLayer,
            shimmerGlowMaskLayer,
            shimmerGradientLayer,
            shimmerMaskLayer,
            pulseGlowHostLayer,
            pulseGlowGradientLayer,
            pulseGlowMaskLayer,
            pulseGradientLayer,
            pulseMaskLayer
        ]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = scale
        for sublayer in allLayers {
            sublayer.contentsScale = scale
        }
        CATransaction.commit()
    }

    private func setupSublayers() {
        guard let root = layer else { return }

        let burnishedGold = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.burnishedGoldRGB)
        let richWarmGold = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.richWarmGoldRGB)
        let bronzeUnderCasing = DormantGoldRimPalette.cgColor(
            DormantGoldRimPalette.bronzeUnderCasingRGB,
            alpha: DormantGoldRimPalette.underCasingAlpha
        )
        let deepGoldTrail = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.deepGoldTrailRGB)
        let luminousGold = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.luminousGoldRGB)

        baseHaloLayer.fillColor = nil
        baseHaloLayer.strokeColor = richWarmGold.copy(alpha: DormantGoldRimPalette.baseHaloStrokeAlpha)
        baseHaloLayer.lineWidth = DormantGoldRimPalette.baseHaloLineWidth
        baseHaloLayer.lineCap = .round
        baseHaloLayer.lineJoin = .round
        baseHaloLayer.shadowColor = richWarmGold
        baseHaloLayer.shadowOffset = .zero
        baseHaloLayer.shadowRadius = DormantGoldRimPalette.baseHaloShadowRadius
        baseHaloLayer.shadowOpacity = DormantGoldRimPalette.baseHaloShadowOpacity
        root.addSublayer(baseHaloLayer)

        baseGlowLayer.fillColor = nil
        baseGlowLayer.strokeColor = bronzeUnderCasing
        baseGlowLayer.lineWidth = DormantGoldRimPalette.underCasingLineWidth
        baseGlowLayer.lineCap = .round
        baseGlowLayer.lineJoin = .round
        root.addSublayer(baseGlowLayer)

        baseMaskLayer.fillColor = nil
        baseMaskLayer.strokeColor = NSColor.white.cgColor
        baseMaskLayer.lineWidth = DormantGoldRimPalette.baseLineWidth
        baseMaskLayer.lineCap = .round
        baseMaskLayer.lineJoin = .round

        baseGradientLayer.startPoint = CGPoint(x: 0, y: 0.5)
        baseGradientLayer.endPoint = CGPoint(x: 1, y: 0.5)
        baseGradientLayer.colors = [
            burnishedGold.copy(alpha: DormantGoldRimPalette.sideAlpha) as Any,
            richWarmGold.copy(alpha: DormantGoldRimPalette.centerAlpha) as Any,
            burnishedGold.copy(alpha: DormantGoldRimPalette.sideAlpha) as Any
        ]
        baseGradientLayer.locations = [0.0, 0.5, 1.0]
        baseGradientLayer.mask = baseMaskLayer
        root.addSublayer(baseGradientLayer)

        configureShimmerPair(
            glowHost: shimmerGlowHostLayer,
            glowGradient: shimmerGlowGradientLayer,
            glowMask: shimmerGlowMaskLayer,
            coreGradient: shimmerGradientLayer,
            coreMask: shimmerMaskLayer,
            deepGoldTrail: deepGoldTrail,
            luminousGold: luminousGold,
            in: root
        )
        configureShimmerPair(
            glowHost: pulseGlowHostLayer,
            glowGradient: pulseGlowGradientLayer,
            glowMask: pulseGlowMaskLayer,
            coreGradient: pulseGradientLayer,
            coreMask: pulseMaskLayer,
            deepGoldTrail: deepGoldTrail,
            luminousGold: luminousGold,
            in: root
        )
        syncContentsScale()
    }

    private func configureShimmerPair(
        glowHost: CALayer,
        glowGradient: CAGradientLayer,
        glowMask: CAShapeLayer,
        coreGradient: CAGradientLayer,
        coreMask: CAShapeLayer,
        deepGoldTrail: CGColor,
        luminousGold: CGColor,
        in root: CALayer
    ) {
        glowHost.masksToBounds = false
        glowHost.shadowColor = luminousGold
        glowHost.shadowOffset = .zero
        glowHost.shadowRadius = DormantGoldRimPalette.shimmerHaloShadowRadius
        glowHost.shadowOpacity = DormantGoldRimPalette.shimmerHaloShadowOpacity

        glowMask.fillColor = nil
        glowMask.strokeColor = NSColor.white.cgColor
        glowMask.lineWidth = DormantGoldRimPalette.shimmerGlowLineWidth
        glowMask.lineCap = .butt
        glowMask.lineJoin = .round

        glowGradient.startPoint = CGPoint(x: 0, y: 0.5)
        glowGradient.endPoint = CGPoint(x: 1, y: 0.5)
        glowGradient.colors = [
            NSColor.clear.cgColor,
            deepGoldTrail.copy(alpha: 0.48) as Any,
            luminousGold.copy(alpha: 0.64) as Any,
            deepGoldTrail.copy(alpha: 0.44) as Any,
            NSColor.clear.cgColor
        ]
        glowGradient.locations = [0.0, 0.08, 0.16, 0.24, 0.32]
        glowGradient.opacity = 0
        glowGradient.mask = glowMask
        glowHost.addSublayer(glowGradient)
        root.addSublayer(glowHost)

        coreMask.fillColor = nil
        coreMask.strokeColor = NSColor.white.cgColor
        coreMask.lineWidth = DormantGoldRimPalette.shimmerCoreLineWidth
        coreMask.lineCap = .round
        coreMask.lineJoin = .round

        coreGradient.startPoint = CGPoint(x: 0, y: 0.5)
        coreGradient.endPoint = CGPoint(x: 1, y: 0.5)
        coreGradient.colors = [
            NSColor.clear.cgColor,
            deepGoldTrail.copy(alpha: 0.92) as Any,
            luminousGold.copy(alpha: 1.0) as Any,
            deepGoldTrail.copy(alpha: 0.88) as Any,
            NSColor.clear.cgColor
        ]
        coreGradient.locations = [0.0, 0.08, 0.16, 0.24, 0.32]
        coreGradient.opacity = 0
        coreGradient.mask = coreMask
        root.addSublayer(coreGradient)
    }

    func update(
        shape: NotchIslandShape,
        ambientActive: Bool,
        ambientCycleDuration: CFTimeInterval = DormantGoldRimPalette.ambientDefaultDuration,
        pulseToken: UInt64,
        reduceMotion: Bool,
        flat: Bool,
        increasedContrast: Bool,
        rimPalette: IslandRimPaletteMode = .goldenWeft,
        accentColor: Color = JadePalette.jade,
        accentHighlightColor: Color = JadePalette.highlight,
        isInitialMount: Bool = false
    ) {
        let outset: CGFloat = shape.isNotchFused ? 1.5 : 0
        let rimShape = NotchIslandShape(
            midX: shape.midX,
            width: shape.width + outset * 2,
            height: shape.height + outset,
            earRadius: shape.earRadius,
            bottomRadius: shape.bottomRadius + outset,
            isNotchFused: shape.isNotchFused
        )
        let rimBody = rimShape.bodyRect
        let rimExpandX = rimShape.isNotchFused ? rimShape.earRadius : 0
        let rimFrameWidth = max(1, rimBody.width + rimExpandX * 2)
        let rimFrameHeight = max(1, rimBody.height)
        let rimOffsetX = rimBody.minX - rimExpandX
        let rimOffsetY = rimBody.minY
        let glowBleed = DormantGoldRimPalette.glowBleed
        let rimRect = CGRect(
            x: rimOffsetX - glowBleed,
            y: rimOffsetY,
            width: rimFrameWidth + glowBleed * 2,
            height: rimFrameHeight + glowBleed
        )
        let localBounds = CGRect(origin: .zero, size: rimRect.size)
        let localShape = NotchIslandShape(
            midX: glowBleed + rimFrameWidth / 2,
            width: rimShape.width,
            height: rimShape.height,
            earRadius: rimShape.earRadius,
            bottomRadius: rimShape.bottomRadius,
            isNotchFused: rimShape.isNotchFused
        )

        let bodyNS = NSColor(accentColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.16, green: 0.68, blue: 0.48, alpha: 1)
        let crownNS = NSColor(accentHighlightColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.56, green: 0.92, blue: 0.78, alpha: 1)
        let paletteSig = rimPalette == .goldenWeft
            ? "gold"
            : String(format: "acc-%.2f-%.2f-%.2f-%.2f", bodyNS.redComponent, bodyNS.greenComponent, crownNS.redComponent, crownNS.greenComponent)
        let geomKey = "\(rimShape.midX)-\(rimShape.width)-\(rimShape.height)-\(rimShape.earRadius)-\(rimShape.bottomRadius)-\(rimShape.isNotchFused)-\(flat)-\(increasedContrast)-\(paletteSig)"
        if geomKey != cachedGeometryKey {
            cachedGeometryKey = geomKey
            let cgPath = localShape.openRimPath(topClipY: 1.5).cgPath
            let sideCG: CGColor
            let centerCG: CGColor
            let underCG: CGColor
            let trailCG: CGColor
            let luminousCG: CGColor
            if rimPalette == .followAccent {
                sideCG = bodyNS.cgColor
                centerCG = crownNS.cgColor
                underCG = bodyNS.withAlphaComponent(DormantGoldRimPalette.underCasingAlpha).cgColor
                trailCG = bodyNS.cgColor
                luminousCG = NSColor(
                    srgbRed: min(1, crownNS.redComponent * 0.72 + 0.28),
                    green: min(1, crownNS.greenComponent * 0.72 + 0.28),
                    blue: min(1, crownNS.blueComponent * 0.72 + 0.28),
                    alpha: 1
                ).cgColor
            } else {
                sideCG = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.burnishedGoldRGB)
                centerCG = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.richWarmGoldRGB)
                underCG = DormantGoldRimPalette.cgColor(
                    DormantGoldRimPalette.bronzeUnderCasingRGB,
                    alpha: DormantGoldRimPalette.underCasingAlpha
                )
                trailCG = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.deepGoldTrailRGB)
                luminousCG = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.luminousGoldRGB)
            }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            baseHaloLayer.frame = rimRect
            baseHaloLayer.path = cgPath
            baseHaloLayer.strokeColor = centerCG.copy(alpha: DormantGoldRimPalette.baseHaloStrokeAlpha)
            baseHaloLayer.shadowColor = centerCG
            baseHaloLayer.isHidden = flat

            baseGlowLayer.frame = rimRect
            baseGlowLayer.path = cgPath
            baseGlowLayer.strokeColor = underCG
            baseGlowLayer.isHidden = flat

            baseGradientLayer.frame = rimRect
            baseMaskLayer.frame = localBounds
            baseMaskLayer.path = cgPath
            baseMaskLayer.lineWidth = (flat && increasedContrast)
                ? DormantGoldRimPalette.highContrastFlatLineWidth
                : DormantGoldRimPalette.baseLineWidth

            if flat {
                let solid = increasedContrast ? sideCG : centerCG
                baseGradientLayer.colors = [solid, solid, solid]
            } else {
                baseGradientLayer.colors = [
                    sideCG.copy(alpha: DormantGoldRimPalette.sideAlpha) as Any,
                    centerCG.copy(alpha: DormantGoldRimPalette.centerAlpha) as Any,
                    sideCG.copy(alpha: DormantGoldRimPalette.sideAlpha) as Any
                ]
            }

            for (glowHost, glowGrad, glowMask, coreGrad, coreMask) in [
                (shimmerGlowHostLayer, shimmerGlowGradientLayer, shimmerGlowMaskLayer, shimmerGradientLayer, shimmerMaskLayer),
                (pulseGlowHostLayer, pulseGlowGradientLayer, pulseGlowMaskLayer, pulseGradientLayer, pulseMaskLayer)
            ] {
                glowHost.frame = rimRect
                glowHost.isHidden = flat
                glowHost.shadowColor = luminousCG

                glowGrad.frame = localBounds
                glowGrad.isHidden = flat
                glowGrad.colors = [
                    NSColor.clear.cgColor,
                    trailCG.copy(alpha: 0.48) as Any,
                    luminousCG.copy(alpha: 0.64) as Any,
                    trailCG.copy(alpha: 0.44) as Any,
                    NSColor.clear.cgColor
                ]
                glowMask.frame = localBounds
                glowMask.path = cgPath

                coreGrad.frame = rimRect
                coreGrad.colors = [
                    NSColor.clear.cgColor,
                    trailCG.copy(alpha: 0.88) as Any,
                    luminousCG.copy(alpha: 1.0) as Any,
                    trailCG.copy(alpha: 0.88) as Any,
                    NSColor.clear.cgColor
                ]
                coreMask.frame = localBounds
                coreMask.path = cgPath
            }
            CATransaction.commit()
        }

        if reduceMotion {
            lastPulseToken = pulseToken
            stopAnimations()
            return
        }

        let wantAmbient = ambientActive
        let clampedDuration = max(0.6, ambientCycleDuration)
        let durationChanged = abs(activeAmbientDuration - clampedDuration) > 0.01
        if wantAmbient != isAmbientRunning || (wantAmbient && durationChanged) {
            if wantAmbient {
                startAmbientAnimation(duration: clampedDuration)
            } else {
                stopAmbientAnimation()
            }
        }

        if isInitialMount {
            lastPulseToken = pulseToken
        } else if pulseToken != lastPulseToken {
            lastPulseToken = pulseToken
            if pulseToken > 0 {
                triggerPulseAnimation()
            }
        }
    }

    func stopAnimations() {
        isAmbientRunning = false
        for target in [shimmerGradientLayer, shimmerGlowGradientLayer, pulseGradientLayer, pulseGlowGradientLayer] {
            target.removeAllAnimations()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            target.opacity = 0
            CATransaction.commit()
        }
    }

    private func startAmbientAnimation(duration: CFTimeInterval) {
        isAmbientRunning = true
        activeAmbientDuration = duration
        let isAccelerated = duration < 3.0

        let locAnim = CABasicAnimation(keyPath: "locations")
        locAnim.fromValue = [-0.42, -0.24, -0.14, -0.04, 0.14]
        locAnim.toValue = [0.86, 1.04, 1.14, 1.24, 1.42]
        locAnim.duration = duration
        locAnim.repeatCount = .infinity
        locAnim.timingFunction = CAMediaTimingFunction(name: .linear)
        locAnim.isRemovedOnCompletion = false

        let opAnim = CAKeyframeAnimation(keyPath: "opacity")
        opAnim.values = isAccelerated ? [0.0, 0.88, 0.98, 0.88, 0.0] : [0.0, 0.78, 0.85, 0.78, 0.0]
        opAnim.keyTimes = [0.0, 0.13, 0.5, 0.87, 1.0]
        opAnim.duration = duration
        opAnim.repeatCount = .infinity
        opAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        opAnim.isRemovedOnCompletion = false

        for target in [shimmerGradientLayer, shimmerGlowGradientLayer] {
            target.removeAnimation(forKey: Self.ambientLocationKey)
            target.removeAnimation(forKey: Self.ambientOpacityKey)
            target.add(locAnim, forKey: Self.ambientLocationKey)
            target.add(opAnim, forKey: Self.ambientOpacityKey)
        }
    }

    private func stopAmbientAnimation() {
        isAmbientRunning = false
        for target in [shimmerGradientLayer, shimmerGlowGradientLayer] {
            target.removeAnimation(forKey: Self.ambientLocationKey)
            target.removeAnimation(forKey: Self.ambientOpacityKey)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            target.opacity = 0
            CATransaction.commit()
        }
    }

    private func triggerPulseAnimation() {
        let locAnim = CABasicAnimation(keyPath: "locations")
        locAnim.fromValue = [-0.42, -0.24, -0.14, -0.04, 0.14]
        locAnim.toValue = [0.86, 1.04, 1.14, 1.24, 1.42]
        locAnim.duration = 1.2
        locAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        let opAnim = CAKeyframeAnimation(keyPath: "opacity")
        opAnim.values = [0.0, 0.92, 1.0, 0.92, 0.0]
        opAnim.keyTimes = [0.0, 0.12, 0.5, 0.88, 1.0]
        opAnim.duration = 1.2
        opAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        for target in [pulseGradientLayer, pulseGlowGradientLayer] {
            target.removeAnimation(forKey: Self.pulseLocationKey)
            target.removeAnimation(forKey: Self.pulseOpacityKey)
            target.add(locAnim, forKey: Self.pulseLocationKey)
            target.add(opAnim, forKey: Self.pulseOpacityKey)
        }
    }
}

/// Non-animating horizontal center pin (`EmptyAnimatableData`) that anchors a morphing Island layer
/// strictly to `midX` while allowing its child's `width` / `height` to spring-animate symmetrically.
/// Prevents `±38 pt` horizontal drift on frame 0 when `IslandPanel.setFrame` widens/narrows synchronously
/// between dormant (`630 pt`) and elastic expanded (`706+ pt`) canvases.
public struct IslandMidXPinEffect: GeometryEffect {
    public var midX: CGFloat

    public init(midX: CGFloat) {
        self.midX = midX
    }

    public nonisolated var animatableData: EmptyAnimatableData {
        get { EmptyAnimatableData() }
        set {}
    }

    public func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: midX - size.width * 0.5, y: 0))
    }
}

/// Isolated `Animatable` leaf bridge for `DormantGoldRimLayerView` (contains zero `GlassEffectContainer`,
/// honoring `MOT-09`). Interpolates `(width, height, earRadius, bottomRadius)` on the exact same SwiftUI
/// spring transaction as `NotchIslandShape` (deliberately excluding `midX` so `panel.setFrame` canvas-width
/// changes stay centered on the physical notch with zero horizontal drift) while keeping the underlying
/// `NSView` frame fixed to the full canvas.
private struct DormantGoldRimAnimatableView: View, Animatable {
    var shape: NotchIslandShape
    let ambientActive: Bool
    let ambientCycleDuration: CFTimeInterval
    let pulseToken: UInt64
    let reduceMotion: Bool
    let flat: Bool
    let increasedContrast: Bool
    let rimPalette: IslandRimPaletteMode
    let accentColor: Color
    let accentHighlightColor: Color

    nonisolated var animatableData: AnimatablePair<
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

    var body: some View {
        DormantGoldRimLayerView(
            shape: shape,
            ambientActive: ambientActive,
            ambientCycleDuration: ambientCycleDuration,
            pulseToken: pulseToken,
            reduceMotion: reduceMotion,
            flat: flat,
            increasedContrast: increasedContrast,
            rimPalette: rimPalette,
            accentColor: accentColor,
            accentHighlightColor: accentHighlightColor
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .transaction { $0.animation = nil }
    }
}

/// Obsidian-celadon Weave Island 2.0 surface (`ADR-015`, `ADR-024`):
/// - Strictly preserves `#000000` solid collar across `0...safeAreaTop` on notched displays with a smooth
///   feathered collar transition into the body below.
/// - Supports three one-click personas (`obsidianGlass` / `pureObsidian` / `celadonLustre`) linked to
///   `SurfaceTranslucencyLevel`, `showsFiligree`, and all 9 `JadeMaterial` varieties.
/// - Mounts untinted macOS 26 `.glassEffect(.regular)` continuously while expanded (zero 120 ms glass pop-in,
///   never calls `Glass.regular.tint(...)` so `NSView.cacheDisplay` stays safe).
/// - Renders soft downward ambient elevation shadow + interactive `cursorSpecularX` jade rim tracking.
/// - Intentionally does NOT conform to `Animatable` so SwiftUI delegates `.frame`, `.offset`,
///   `RoundedRectangle`, `GlassEffectContainer`, and `NotchIslandShape` collar morphing directly to
///   CoreAnimation / WindowServer GPU instead of re-evaluating `body` 35× on CPU at 120 Hz.
public struct IslandObsidianSurface: View {
    public var shape: NotchIslandShape
    public var bloomAmount: CGFloat
    public let safeAreaTop: CGFloat
    public let canvasHeight: CGFloat
    public let showSheen: Bool
    public let surfaceStyle: IslandSurfaceStyle
    public let translucency: SurfaceTranslucencyLevel
    public let showsFiligree: Bool
    /// Normalized cursor horizontal position `0...1` along the island width when hovered & open (`nil` when idle).
    public let cursorSpecularX: CGFloat?
    public let showDormantGoldRim: Bool
    public let rimPalette: IslandRimPaletteMode
    public let goldShimmerPhase: Double
    public let goldShimmerIntensity: Double
    public let useGPUAmbientGoldRim: Bool
    public let goldRimAmbientActive: Bool
    public let goldRimAmbientCycleDuration: CFTimeInterval
    public let goldRimPulseToken: UInt64
    public let reduceMotion: Bool
    public let reduceTransparency: Bool
    public let accentColor: Color
    public let accentHighlightColor: Color

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Namespace private var glassMorphNamespace

    public init(
        shape: NotchIslandShape,
        bloomAmount: CGFloat = 0,
        safeAreaTop: CGFloat,
        canvasHeight: CGFloat,
        showSheen: Bool,
        surfaceStyle: IslandSurfaceStyle = .obsidianGlass,
        translucency: SurfaceTranslucencyLevel = .warm,
        showsFiligree: Bool = true,
        cursorSpecularX: CGFloat? = nil,
        showDormantGoldRim: Bool = false,
        rimPalette: IslandRimPaletteMode = .goldenWeft,
        goldShimmerPhase: Double = 0,
        goldShimmerIntensity: Double = 0,
        useGPUAmbientGoldRim: Bool = false,
        goldRimAmbientActive: Bool = false,
        goldRimAmbientCycleDuration: CFTimeInterval = DormantGoldRimPalette.ambientDefaultDuration,
        goldRimPulseToken: UInt64 = 0,
        reduceMotion: Bool,
        reduceTransparency: Bool,
        accentColor: Color = JadePalette.jade,
        accentHighlightColor: Color = JadePalette.highlight
    ) {
        self.shape = shape
        self.bloomAmount = bloomAmount
        self.safeAreaTop = safeAreaTop
        self.canvasHeight = canvasHeight
        self.showSheen = showSheen
        self.surfaceStyle = surfaceStyle
        self.translucency = translucency
        self.showsFiligree = showsFiligree
        self.cursorSpecularX = cursorSpecularX
        self.showDormantGoldRim = showDormantGoldRim
        self.rimPalette = rimPalette
        self.goldShimmerPhase = goldShimmerPhase
        self.goldShimmerIntensity = goldShimmerIntensity
        self.useGPUAmbientGoldRim = useGPUAmbientGoldRim
        self.goldRimAmbientActive = goldRimAmbientActive
        self.goldRimAmbientCycleDuration = goldRimAmbientCycleDuration
        self.goldRimPulseToken = goldRimPulseToken
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.accentColor = accentColor
        self.accentHighlightColor = accentHighlightColor
    }

    private var translucencyOpacityOffset: Double {
        switch translucency {
        case .airy: -0.10
        case .warm: 0.0
        case .solid: 0.12
        }
    }

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        // ADR-015 + MOTION_STANDARD V2.0: Notch-docked dormant remains #000000 pure optical black;
        // notchless floating capsules and expanded below-collar island surfaces morph via Liquid Glass.
        let enableNativeGlass = (showSheen || !shape.isNotchFused) && !flat && surfaceStyle != .pureObsidian
        let bodyBox = shape.bodyRect
        let glassCorner = shape.isNotchFused ? shape.bottomRadius : min(shape.bottomRadius, min(bodyBox.width, bodyBox.height) / 2)

        let baseAlpha: Double = {
            if flat { return 1.0 }
            switch surfaceStyle {
            case .obsidianGlass: return min(0.92, max(0.68, 0.78 + translucencyOpacityOffset))
            case .pureObsidian: return min(0.99, max(0.94, 0.97 + translucencyOpacityOffset * 0.35))
            case .celadonLustre: return min(0.90, max(0.64, 0.74 + translucencyOpacityOffset))
            }
        }()
        let deepAlpha: Double = {
            if flat { return 1.0 }
            switch surfaceStyle {
            case .obsidianGlass: return min(0.95, max(0.74, 0.85 + translucencyOpacityOffset))
            case .pureObsidian: return 0.99
            case .celadonLustre: return min(0.93, max(0.70, 0.81 + translucencyOpacityOffset))
            }
        }()

        let bodyTopColor: Color = {
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 9.0 / 255.0, green: 9.0 / 255.0, blue: 11.0 / 255.0, opacity: max(0.88, baseAlpha))
            case .pureObsidian:
                return Color(red: 6.0 / 255.0, green: 6.0 / 255.0, blue: 8.0 / 255.0, opacity: baseAlpha)
            case .celadonLustre:
                return Color(red: 15.0 / 255.0, green: 13.0 / 255.0, blue: 10.0 / 255.0, opacity: max(0.86, baseAlpha))
            }
        }()
        let bodyBottomColor: Color = {
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 7.0 / 255.0, green: 7.0 / 255.0, blue: 9.0 / 255.0, opacity: max(0.93, deepAlpha))
            case .pureObsidian:
                return Color(red: 5.0 / 255.0, green: 5.0 / 255.0, blue: 7.0 / 255.0, opacity: deepAlpha)
            case .celadonLustre:
                return Color(red: 11.0 / 255.0, green: 9.0 / 255.0, blue: 8.0 / 255.0, opacity: max(0.92, deepAlpha))
            }
        }()

        let bodyStartY = bodyBox.minY
        let bodyHeight = max(0, bodyBox.height)
        let effectiveCorner = min(glassCorner, min(bodyBox.width, bodyHeight) / 2)
        let bodyRoundedRect = RoundedRectangle(cornerRadius: effectiveCorner, style: .continuous)
        let belowCollarHeight = max(0, bodyBox.maxY - (shape.isNotchFused ? safeAreaTop : bodyBox.minY))
        let isPureDormantNotch = !showSheen && shape.isNotchFused
        let showGlassBody = enableNativeGlass && bodyBox.width > 0 && belowCollarHeight > 0 && bodyHeight > 0
        let showElevationShadow = showSheen && !flat && bodyBox.width > 0 && bodyBox.height > safeAreaTop + 8
        let collarStopLoc = bodyHeight > 0 ? min(0.95, safeAreaTop / bodyHeight) : 0
        let belowCollarStops: [Gradient.Stop] = isPureDormantNotch
            ? [
                .init(color: .black, location: 0),
                .init(color: .black, location: 1)
            ]
            : (shape.isNotchFused && safeAreaTop > 0
                ? [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: collarStopLoc),
                    .init(color: bodyTopColor, location: min(1.0, (safeAreaTop + 14.0) / max(bodyHeight, 1))),
                    .init(color: bodyBottomColor, location: 1)
                ]
                : [
                    .init(color: bodyTopColor, location: 0),
                    .init(color: bodyBottomColor, location: 1)
                ])

        ZStack(alignment: .topLeading) {
            // Keep elevation shadow, native Liquid Glass, obsidian glaze, and notch collar continuously mounted
            // across `dormant ↔ compact ↔ expanded` with `IslandMidXPinEffect(midX: shape.midX)` so opening and
            // closing morph every layer in 120 Hz pixel lockstep with `DormantGoldRimAnimatableView` instead of
            // inserting/removing full-size body rectangles via opacity fade.
            if !flat {
                bodyRoundedRect
                    .fill(Color.black.opacity(0.28))
                    .frame(width: bodyBox.width, height: bodyHeight)
                    .shadow(color: Color.black.opacity(0.34), radius: 13, x: 0, y: 7)
                    .offset(y: bodyStartY)
                    .modifier(IslandMidXPinEffect(midX: shape.midX))
                    .opacity(showElevationShadow ? 1 : 0)
            }

            // Native macOS 26 untinted Liquid Glass inside a `GlassEffectContainer` for topological morphing.
            // Kept continuously mounted at `.opacity(0)` while dormant so open/close expands and retracts the
            // glass silhouette with the rim; never calls `.tint(...)` so `NSView.cacheDisplay` stays safe.
            if !flat && surfaceStyle != .pureObsidian {
                GlassEffectContainer(spacing: 12) {
                    Color.clear
                        .frame(width: bodyBox.width, height: bodyHeight)
                        .glassEffect(.regular, in: bodyRoundedRect)
                        .glassEffectID("weave.island.glassBody", in: glassMorphNamespace)
                }
                .opacity(showGlassBody ? (surfaceStyle == .celadonLustre ? 0.88 : 0.84) : 0)
                .offset(y: bodyStartY)
                .modifier(IslandMidXPinEffect(midX: shape.midX))
            }

            // Smoked obsidian-celadon optical body glaze (pure `#000000` in dormant notch-fused state).
            // Continuously mounted so `.frame` / `cornerRadius` morph smoothly in lockstep with the gold rim.
            ZStack {
                LinearGradient(stops: belowCollarStops, startPoint: .top, endPoint: .bottom)
                if !flat {
                    let sheenStrength: Double = switch surfaceStyle {
                    case .obsidianGlass: 0.16
                    case .pureObsidian: 0.03
                    case .celadonLustre: 0.34
                    }
                    LinearGradient(
                        colors: [
                            accentColor.opacity(sheenStrength),
                            accentHighlightColor.opacity(sheenStrength * 0.45),
                            Color.clear
                        ],
                        startPoint: .bottom,
                        endPoint: .center
                    )
                    .opacity(showSheen ? 1 : 0)
                }
            }
            .frame(width: bodyBox.width, height: bodyHeight)
            .clipShape(bodyRoundedRect)
            .overlay {
                if !flat && surfaceStyle == .celadonLustre {
                    bodyRoundedRect
                        .strokeBorder(accentHighlightColor.opacity(0.16), lineWidth: 3)
                        .opacity(showSheen ? 1 : 0)
                }
            }
            .overlay {
                if !showDormantGoldRim {
                    expandedJadeRimOverlay(flat: flat, bodyRoundedRect: bodyRoundedRect)
                        .opacity(showSheen ? 1 : 0)
                }
            }
            .offset(y: bodyStartY)
            .modifier(IslandMidXPinEffect(midX: shape.midX))

            // Pure `#000000` notch collar drawn ON TOP across all states (including dormant) so the concave
            // top-shoulder ears and `0...safeAreaTop` hardware bezel seam vanish into `#000000` with zero
            // branch swaps or `.mask` offscreen passes.
            if shape.isNotchFused && safeAreaTop > 0 {
                let collarHeight = min(shape.height, safeAreaTop + 1)
                let collarBottomRadius: CGFloat = (shape.height <= safeAreaTop + 2) ? shape.bottomRadius : 0
                NotchIslandShape(
                    midX: shape.midX,
                    width: shape.width,
                    height: collarHeight,
                    earRadius: shape.earRadius,
                    bottomRadius: collarBottomRadius,
                    isNotchFused: true
                )
                .fill(Color.black)
            }

            // Song-dynasty etched filigree inside expanded Island shell (bottom corners + side weave nodes;
            // fades cleanly below the `#000000` notch collar and leaves bottom-center open for the Ruyi staff).
            if !flat && showsFiligree && showSheen && bodyBox.height > safeAreaTop + 56 {
                IslandShellFiligreeOverlay(
                    width: bodyBox.width,
                    height: bodyHeight,
                    cornerRadius: effectiveCorner,
                    collarTop: shape.isNotchFused ? safeAreaTop : 0,
                    deepColor: rimPalette == .followAccent ? accentColor : JadeObsidianPalette.burnishedGold,
                    midColor: rimPalette == .followAccent ? accentHighlightColor : JadeObsidianPalette.champagne,
                    crownColor: rimPalette == .followAccent ? accentHighlightColor : JadeObsidianPalette.champagneBright,
                    opacityScale: surfaceStyle == .celadonLustre ? 1.15 : (surfaceStyle == .pureObsidian ? 0.85 : 1.0)
                )
                .frame(width: bodyBox.width, height: bodyHeight)
                .offset(y: bodyStartY)
                .modifier(IslandMidXPinEffect(midX: shape.midX))
            }

            if showDormantGoldRim {
                dormantGoldRimOverlay(flat: flat)
            }
        }
        .accessibilityHidden(true)
    }

    /// Pure-GPU solid `CALayer` fallback border rim when the unified gold rim is hidden
    /// (`strokeBorder(Color)` compiles directly to `CALayer.borderColor` with zero CPU
    /// `PaintShapeLayer` backing-store synchronization during 120 Hz spring morphs).
    @ViewBuilder
    private func expandedJadeRimOverlay(
        flat: Bool,
        bodyRoundedRect: RoundedRectangle
    ) -> some View {
        let rimColor: Color = switch surfaceStyle {
        case .obsidianGlass:
            RuyiStaffCanvasRenderer.burnishedGold.opacity(flat ? 0.58 : 0.40)
        case .pureObsidian:
            RuyiStaffCanvasRenderer.burnishedGold.opacity(0.20)
        case .celadonLustre:
            accentHighlightColor.opacity(flat ? 0.64 : 0.54)
        }
        bodyRoundedRect
            .strokeBorder(
                rimColor,
                lineWidth: surfaceStyle == .pureObsidian ? 0.85 : 1.0
            )
    }

    @ViewBuilder
    private func dormantGoldRimOverlay(flat: Bool) -> some View {
        let burnishedGold = rimPalette == .followAccent
            ? accentColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.burnishedGoldRGB)
        let richWarmGold = rimPalette == .followAccent
            ? accentHighlightColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.richWarmGoldRGB)
        let bronzeUnderCasing = rimPalette == .followAccent
            ? accentColor.opacity(DormantGoldRimPalette.underCasingAlpha)
            : DormantGoldRimPalette.swiftUIColor(
                DormantGoldRimPalette.bronzeUnderCasingRGB,
                opacity: DormantGoldRimPalette.underCasingAlpha
            )
        let deepGoldTrail = rimPalette == .followAccent
            ? accentColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.deepGoldTrailRGB)
        let luminousGold = rimPalette == .followAccent
            ? accentHighlightColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.luminousGoldRGB)

        let outset: CGFloat = shape.isNotchFused ? 1.5 : 0
        let rimShape = NotchIslandShape(
            midX: shape.midX,
            width: shape.width + outset * 2,
            height: shape.height + outset,
            earRadius: shape.earRadius,
            bottomRadius: shape.bottomRadius + outset,
            isNotchFused: shape.isNotchFused
        )
        let rimBody = rimShape.bodyRect
        let rimExpandX = rimShape.isNotchFused ? rimShape.earRadius : 0
        let rimFrameWidth = max(1, rimBody.width + rimExpandX * 2)
        let rimFrameHeight = max(1, rimBody.height)
        let rimOffsetX = rimBody.minX - rimExpandX
        let rimOffsetY = rimBody.minY

        if useGPUAmbientGoldRim {
            DormantGoldRimAnimatableView(
                shape: shape,
                ambientActive: goldRimAmbientActive,
                ambientCycleDuration: goldRimAmbientCycleDuration,
                pulseToken: goldRimPulseToken,
                reduceMotion: reduceMotion,
                flat: flat,
                increasedContrast: contrast == .increased,
                rimPalette: rimPalette,
                accentColor: accentColor,
                accentHighlightColor: accentHighlightColor
            )
        } else {
            let glowBleed = DormantGoldRimPalette.glowBleed
            let localShape = NotchIslandShape(
                midX: glowBleed + rimFrameWidth / 2,
                width: rimShape.width,
                height: rimShape.height,
                earRadius: rimShape.earRadius,
                bottomRadius: rimShape.bottomRadius,
                isNotchFused: rimShape.isNotchFused
            )
            let openPath = localShape.openRimPath(topClipY: 1.5)

            let baseStroke = LinearGradient(
                stops: [
                    .init(color: burnishedGold.opacity(DormantGoldRimPalette.sideAlpha), location: 0.0),
                    .init(color: richWarmGold.opacity(DormantGoldRimPalette.centerAlpha), location: 0.5),
                    .init(color: burnishedGold.opacity(DormantGoldRimPalette.sideAlpha), location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            let shimmerPos = min(1.0, max(0.0, goldShimmerPhase))
            let glintIntensity = reduceMotion ? 0.0 : min(1.0, max(0.0, goldShimmerIntensity))
            let startLoc = max(0.0, shimmerPos - 0.28)
            let leadLoc = max(startLoc, shimmerPos - 0.10)
            let trailLoc = min(1.0, shimmerPos + 0.10)
            let endLoc = min(1.0, max(trailLoc, shimmerPos + 0.28))
            let shimmerGlowGrad = LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: startLoc),
                    .init(color: deepGoldTrail.opacity(0.48), location: leadLoc),
                    .init(color: luminousGold.opacity(0.64), location: shimmerPos),
                    .init(color: deepGoldTrail.opacity(0.44), location: trailLoc),
                    .init(color: .clear, location: endLoc),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            let shimmerCoreGrad = LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: startLoc),
                    .init(color: deepGoldTrail.opacity(0.92), location: leadLoc),
                    .init(color: luminousGold.opacity(1.0), location: shimmerPos),
                    .init(color: deepGoldTrail.opacity(0.88), location: trailLoc),
                    .init(color: .clear, location: endLoc),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            ZStack(alignment: .topLeading) {
                if flat {
                    openPath
                        .stroke(
                            contrast == .increased ? burnishedGold : richWarmGold,
                            style: StrokeStyle(
                                lineWidth: contrast == .increased
                                    ? DormantGoldRimPalette.highContrastFlatLineWidth
                                    : DormantGoldRimPalette.baseLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                } else {
                    openPath
                        .stroke(
                            richWarmGold.opacity(DormantGoldRimPalette.baseHaloStrokeAlpha),
                            style: StrokeStyle(
                                lineWidth: DormantGoldRimPalette.baseHaloLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .shadow(
                            color: richWarmGold.opacity(Double(DormantGoldRimPalette.baseHaloShadowOpacity)),
                            radius: DormantGoldRimPalette.baseHaloShadowRadius,
                            x: 0,
                            y: 0
                        )
                    openPath
                        .stroke(
                            bronzeUnderCasing,
                            style: StrokeStyle(
                                lineWidth: DormantGoldRimPalette.underCasingLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                    openPath
                        .stroke(
                            baseStroke,
                            style: StrokeStyle(
                                lineWidth: DormantGoldRimPalette.baseLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                }

                if glintIntensity > 0.001 {
                    if !flat {
                        openPath
                            .stroke(
                                shimmerGlowGrad,
                                style: StrokeStyle(
                                    lineWidth: DormantGoldRimPalette.shimmerGlowLineWidth,
                                    lineCap: .butt,
                                    lineJoin: .round
                                )
                            )
                            .shadow(
                                color: luminousGold.opacity(Double(DormantGoldRimPalette.shimmerHaloShadowOpacity)),
                                radius: DormantGoldRimPalette.shimmerHaloShadowRadius,
                                x: 0,
                                y: 0
                            )
                            .opacity(glintIntensity)
                    }
                    openPath
                        .stroke(
                            shimmerCoreGrad,
                            style: StrokeStyle(
                                lineWidth: DormantGoldRimPalette.shimmerCoreLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .opacity(glintIntensity)
                }
            }
            .frame(width: rimFrameWidth + glowBleed * 2, height: rimFrameHeight + glowBleed, alignment: .topLeading)
            .offset(x: rimOffsetX - glowBleed, y: rimOffsetY)
        }
    }
}

/// Recessed obsidian-jade surface slot used inside Weave Island 2.0 (`ADR-024`).
/// Replaces flat `Color.white.opacity(0.06)` boxes with layered obsidian depth, subtle top specular lip,
/// bottom jade under-glow, and explicit `if flat` high-contrast / Reduce Transparency protection.
public struct IslandObsidianSlotBackground: View {
    public let cornerRadius: CGFloat
    public let accentColor: Color
    public let accentHighlight: Color
    public let isHighlighted: Bool
    public let isCapsule: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public init(
        cornerRadius: CGFloat = 12,
        accentColor: Color = JadePalette.jade,
        accentHighlight: Color = JadePalette.highlight,
        isHighlighted: Bool = false,
        isCapsule: Bool = false
    ) {
        self.cornerRadius = cornerRadius
        self.accentColor = accentColor
        self.accentHighlight = accentHighlight
        self.isHighlighted = isHighlighted
        self.isCapsule = isCapsule
    }

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        if isCapsule {
            slotView(shape: Capsule(style: .continuous), flat: flat)
        } else {
            slotView(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), flat: flat)
        }
    }

    @ViewBuilder
    private func slotView<S: InsettableShape>(shape: S, flat: Bool) -> some View {
        if flat {
            shape
                .fill(
                    isHighlighted
                        ? Color(red: 44.0 / 255.0, green: 36.0 / 255.0, blue: 22.0 / 255.0)
                        : Color(red: 22.0 / 255.0, green: 21.0 / 255.0, blue: 20.0 / 255.0)
                )
                .overlay(
                    shape.strokeBorder(
                        isHighlighted ? accentHighlight.opacity(0.85) : Color(red: 0.92, green: 0.76, blue: 0.44).opacity(0.26),
                        lineWidth: isHighlighted ? 1.1 : 0.8
                    )
                )
        } else if isHighlighted {
            JadeSelectionLozenge(
                radius: isCapsule ? 100 : cornerRadius,
                material: .obsidianGold
            )
        } else {
            // Pure-GPU carved obsidian gradient + crisp rim stroke (zero `.shadow(.inner)` offscreen blurs).
            let stoneGradient = LinearGradient(
                stops: [
                    .init(color: Color(red: 0.165, green: 0.153, blue: 0.136), location: 0.0),
                    .init(color: Color(red: 0.128, green: 0.120, blue: 0.111), location: 0.24),
                    .init(color: Color(red: 0.088, green: 0.083, blue: 0.078), location: 0.82),
                    .init(color: Color(red: 0.068, green: 0.064, blue: 0.060), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            shape
                .fill(stoneGradient)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color(red: 0.965, green: 0.875, blue: 0.665).opacity(0.24),
                                Color.white.opacity(0.06),
                                Color(red: 0.875, green: 0.720, blue: 0.420).opacity(0.14)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                )
        }
    }
}
