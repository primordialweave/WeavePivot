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

    /// Bottom-only fine-gold lip path tracing the bottom-left corner curve, horizontal bottom edge,
    /// and bottom-right corner curve — omitting the vertical walls and top ears so expanded panels
    /// carry a single signature warm gold horizon instead of a full-perimeter glowing box.
    public func bottomLipPath(inset: CGFloat = 0.75) -> Path {
        let body = bodyRect
        guard body.width > inset * 2, body.height > inset * 2 else { return Path() }

        let minX = body.minX + inset
        let maxX = body.maxX - inset
        let maxY = body.maxY - inset
        let effectiveWidth = maxX - minX
        let effectiveHeight = max(1, body.height - inset * (isNotchFused ? 1 : 2))
        let corner = max(0, min(bottomRadius - inset, effectiveHeight / 2, effectiveWidth / 2))
        let cK = Self.cornerHandleFactor
        let cornerLead = min(corner * 1.18, effectiveWidth * 0.48, max(0, effectiveHeight * 0.75))

        var path = Path()
        if cornerLead > 0 {
            path.move(to: CGPoint(x: minX, y: maxY - cornerLead))
            path.addCurve(
                to: CGPoint(x: minX + cornerLead, y: maxY),
                control1: CGPoint(x: minX, y: maxY - cornerLead * (1 - cK)),
                control2: CGPoint(x: minX + cornerLead * (1 - cK), y: maxY)
            )
            path.addLine(to: CGPoint(x: maxX - cornerLead, y: maxY))
            path.addCurve(
                to: CGPoint(x: maxX, y: maxY - cornerLead),
                control1: CGPoint(x: maxX - cornerLead * (1 - cK), y: maxY),
                control2: CGPoint(x: maxX, y: maxY - cornerLead * (1 - cK))
            )
        } else {
            path.move(to: CGPoint(x: minX, y: maxY))
            path.addLine(to: CGPoint(x: maxX, y: maxY))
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
    public static let fineGoldRGB: (CGFloat, CGFloat, CGFloat) = (223.0 / 255.0, 190.0 / 255.0, 122.0 / 255.0)
    public static let fineGoldCrownRGB: (CGFloat, CGFloat, CGFloat) = (245.0 / 255.0, 226.0 / 255.0, 182.0 / 255.0)
    public static let bronzeUnderCasingRGB: (CGFloat, CGFloat, CGFloat) = (78.0 / 255.0, 50.0 / 255.0, 10.0 / 255.0)
    public static let deepGoldTrailRGB: (CGFloat, CGFloat, CGFloat) = (196.0 / 255.0, 130.0 / 255.0, 24.0 / 255.0)
    public static let luminousGoldRGB: (CGFloat, CGFloat, CGFloat) = (255.0 / 255.0, 230.0 / 255.0, 153.0 / 255.0)

    public static let baseLineWidth: CGFloat = 1.5
    public static let bottomLipLineWidth: CGFloat = 1.15
    public static let bottomLipHighContrastLineWidth: CGFloat = 1.6
    public static let highContrastFlatLineWidth: CGFloat = 1.75
    public static let underCasingLineWidth: CGFloat = 2.2
    public static let baseHaloLineWidth: CGFloat = 2.4
    public static let shimmerGlowLineWidth: CGFloat = 3.6
    public static let shimmerCoreLineWidth: CGFloat = 1.8
    public static let glowBleed: CGFloat = 16.0

    public static let sideAlpha: CGFloat = 0.88
    public static let centerAlpha: CGFloat = 0.96
    public static let underCasingAlpha: CGFloat = 0.22
    public static let baseHaloStrokeAlpha: CGFloat = 0.16
    public static let baseHaloShadowRadius: CGFloat = 3.0
    public static let baseHaloShadowOpacity: Float = 0.34
    public static let shimmerHaloShadowRadius: CGFloat = 4.5
    public static let shimmerHaloShadowOpacity: Float = 0.48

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
    public let isVisible: Bool
    public let isBottomLipOnly: Bool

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
        accentHighlightColor: Color = JadePalette.highlight,
        isVisible: Bool = true,
        isBottomLipOnly: Bool = false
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
        self.isVisible = isVisible
        self.isBottomLipOnly = isBottomLipOnly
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
            isVisible: isVisible,
            isBottomLipOnly: isBottomLipOnly,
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
            isVisible: isVisible,
            isBottomLipOnly: isBottomLipOnly,
            isInitialMount: false
        )
    }

    public static func dismantleNSView(_ nsView: DormantGoldRimNSView, coordinator: ()) {
        nsView.stopAnimations()
    }
}

@MainActor
public final class DormantGoldRimNSView: NSView {
    private let baseOuterHaloLayer = CAShapeLayer()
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
    private var pulseActiveUntil: CFTimeInterval = 0
    private var activeAmbientDuration: CFTimeInterval = DormantGoldRimPalette.ambientDefaultDuration
    private var cachedGeometryKey: String = ""
    private var cachedPaletteKey: String = ""
    private var cachedRimRect: CGRect = .zero
    private var cachedLocalBounds: CGRect = .zero
    private var cachedCGPath: CGPath?
    private var cachedFlat = false
    private var cachedVisible: Bool?
    private var shimmerGeometryDirty = true
    private var pulseGeometryDirty = true

    /// Testable invariant: none of the live gold-rim sublayers may carry an unpathed `shadowRadius`
    /// offscreen Gaussian blur (which stalls 120 Hz spring collapses and causes glowing rim ghosting).
    public var hasUnpathedOffscreenShadow: Bool {
        let inspected: [CALayer] = [
            baseOuterHaloLayer,
            baseHaloLayer,
            baseGlowLayer,
            baseGradientLayer,
            shimmerGlowHostLayer,
            shimmerGlowGradientLayer,
            shimmerGradientLayer,
            pulseGlowHostLayer,
            pulseGlowGradientLayer,
            pulseGradientLayer
        ]
        return inspected.contains { $0.shadowOpacity > 0 && $0.shadowPath == nil }
    }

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
            baseOuterHaloLayer,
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

        // Pure-GPU layered soft vector halos (zero unpathed `shadowRadius` offscreen Gaussian blur,
        // eliminating 1360×720 alpha blur stalls and trailing rim afterimages during 120 Hz collapses).
        baseOuterHaloLayer.fillColor = nil
        baseOuterHaloLayer.strokeColor = richWarmGold.copy(alpha: 0.14)
        baseOuterHaloLayer.lineWidth = 7.6
        baseOuterHaloLayer.lineCap = .round
        baseOuterHaloLayer.lineJoin = .round
        baseOuterHaloLayer.shadowOpacity = 0
        root.addSublayer(baseOuterHaloLayer)

        baseHaloLayer.fillColor = nil
        baseHaloLayer.strokeColor = richWarmGold.copy(alpha: 0.28)
        baseHaloLayer.lineWidth = 4.0
        baseHaloLayer.lineCap = .round
        baseHaloLayer.lineJoin = .round
        baseHaloLayer.shadowOpacity = 0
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
        glowHost.shadowOpacity = 0

        glowMask.fillColor = nil
        glowMask.strokeColor = NSColor.white.cgColor
        glowMask.lineWidth = DormantGoldRimPalette.shimmerGlowLineWidth + 2.2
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
        isVisible: Bool = true,
        isBottomLipOnly: Bool = false,
        isInitialMount: Bool = false
    ) {
        if cachedVisible != isVisible {
            cachedVisible = isVisible
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.opacity = isVisible ? 1.0 : 0.0
            CATransaction.commit()
        }
        let outset: CGFloat = (shape.isNotchFused && !isBottomLipOnly) ? 1.5 : 0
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

        let bodyNS = rimPalette == .followAccent
            ? (NSColor(accentColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.16, green: 0.68, blue: 0.48, alpha: 1))
            : nil
        let crownNS = rimPalette == .followAccent
            ? (NSColor(accentHighlightColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.56, green: 0.92, blue: 0.78, alpha: 1))
            : nil
        let paletteSig: String
        if let bodyNS, let crownNS {
            paletteSig = "acc-\(Int((bodyNS.redComponent * 255).rounded()))-\(Int((bodyNS.greenComponent * 255).rounded()))-\(Int((crownNS.redComponent * 255).rounded()))-\(Int((crownNS.greenComponent * 255).rounded()))-\(flat)-\(increasedContrast)-\(isBottomLipOnly)"
        } else {
            paletteSig = "gold-\(flat)-\(increasedContrast)-\(isBottomLipOnly)"
        }
        let geomKey = "\(rimShape.midX)-\(rimShape.width)-\(rimShape.height)-\(rimShape.earRadius)-\(rimShape.bottomRadius)-\(rimShape.isNotchFused)-\(flat)-\(increasedContrast)-\(isBottomLipOnly)"

        let paletteChanged = paletteSig != cachedPaletteKey
        let geomChanged = geomKey != cachedGeometryKey

        if paletteChanged || geomChanged {
            CATransaction.begin()
            CATransaction.setDisableActions(true)

            if paletteChanged {
                cachedPaletteKey = paletteSig
                let sideCG: CGColor
                let centerCG: CGColor
                let fineCG: CGColor
                let fineCrownCG: CGColor
                let underCG: CGColor
                let trailCG: CGColor
                let luminousCG: CGColor
                if let bodyNS, let crownNS {
                    sideCG = bodyNS.cgColor
                    centerCG = crownNS.cgColor
                    fineCG = bodyNS.cgColor
                    fineCrownCG = crownNS.cgColor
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
                    fineCG = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.fineGoldRGB)
                    fineCrownCG = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.fineGoldCrownRGB)
                    underCG = DormantGoldRimPalette.cgColor(
                        DormantGoldRimPalette.bronzeUnderCasingRGB,
                        alpha: DormantGoldRimPalette.underCasingAlpha
                    )
                    trailCG = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.deepGoldTrailRGB)
                    luminousCG = DormantGoldRimPalette.cgColor(DormantGoldRimPalette.luminousGoldRGB)
                }

                let suppressOuterHalo = flat || isBottomLipOnly
                baseOuterHaloLayer.strokeColor = centerCG.copy(alpha: 0.08)
                baseOuterHaloLayer.isHidden = suppressOuterHalo

                baseHaloLayer.strokeColor = centerCG.copy(alpha: 0.16)
                baseHaloLayer.isHidden = suppressOuterHalo

                baseGlowLayer.strokeColor = underCG
                baseGlowLayer.isHidden = suppressOuterHalo

                if isBottomLipOnly {
                    baseMaskLayer.lineWidth = (flat && increasedContrast)
                        ? DormantGoldRimPalette.bottomLipHighContrastLineWidth
                        : DormantGoldRimPalette.bottomLipLineWidth
                    if flat {
                        let solid = increasedContrast ? fineCrownCG : fineCG
                        baseGradientLayer.colors = [
                            NSColor.clear.cgColor,
                            solid.copy(alpha: 0.75) as Any,
                            solid,
                            solid.copy(alpha: 0.75) as Any,
                            NSColor.clear.cgColor
                        ]
                        baseGradientLayer.locations = [0.0, 0.07, 0.50, 0.93, 1.0]
                    } else {
                        baseGradientLayer.colors = [
                            NSColor.clear.cgColor,
                            sideCG.copy(alpha: 0.42) as Any,
                            fineCG.copy(alpha: 0.88) as Any,
                            fineCrownCG.copy(alpha: 0.98) as Any,
                            fineCG.copy(alpha: 0.88) as Any,
                            sideCG.copy(alpha: 0.42) as Any,
                            NSColor.clear.cgColor
                        ]
                        baseGradientLayer.locations = [0.0, 0.06, 0.22, 0.50, 0.78, 0.94, 1.0]
                    }
                } else {
                    baseMaskLayer.lineWidth = (flat && increasedContrast)
                        ? DormantGoldRimPalette.highContrastFlatLineWidth
                        : DormantGoldRimPalette.baseLineWidth

                    if flat {
                        let solid = increasedContrast ? sideCG : centerCG
                        baseGradientLayer.colors = [solid, solid, solid]
                        baseGradientLayer.locations = [0.0, 0.5, 1.0]
                    } else {
                        baseGradientLayer.colors = [
                            sideCG.copy(alpha: DormantGoldRimPalette.sideAlpha) as Any,
                            centerCG.copy(alpha: DormantGoldRimPalette.centerAlpha) as Any,
                            sideCG.copy(alpha: DormantGoldRimPalette.sideAlpha) as Any
                        ]
                        baseGradientLayer.locations = [0.0, 0.5, 1.0]
                    }
                }

                let glowColors: [Any] = [
                    NSColor.clear.cgColor,
                    trailCG.copy(alpha: 0.36) as Any,
                    luminousCG.copy(alpha: 0.52) as Any,
                    trailCG.copy(alpha: 0.34) as Any,
                    NSColor.clear.cgColor
                ]
                let coreColors: [Any] = [
                    NSColor.clear.cgColor,
                    trailCG.copy(alpha: 0.85) as Any,
                    luminousCG.copy(alpha: 1.0) as Any,
                    trailCG.copy(alpha: 0.85) as Any,
                    NSColor.clear.cgColor
                ]
                for (_, glowGrad, coreGrad) in [
                    (shimmerGlowHostLayer, shimmerGlowGradientLayer, shimmerGradientLayer),
                    (pulseGlowHostLayer, pulseGlowGradientLayer, pulseGradientLayer)
                ] {
                    glowGrad.colors = glowColors
                    coreGrad.colors = coreColors
                }
            }

            if geomChanged {
                cachedGeometryKey = geomKey
                cachedRimRect = rimRect
                cachedLocalBounds = localBounds
                cachedFlat = flat || isBottomLipOnly
                let cgPath = isBottomLipOnly
                    ? localShape.bottomLipPath().cgPath
                    : localShape.openRimPath(topClipY: 1.5).cgPath
                cachedCGPath = cgPath

                baseOuterHaloLayer.frame = rimRect
                baseOuterHaloLayer.path = cgPath

                baseHaloLayer.frame = rimRect
                baseHaloLayer.path = cgPath

                baseGlowLayer.frame = rimRect
                baseGlowLayer.path = cgPath

                baseGradientLayer.frame = rimRect
                if isBottomLipOnly, localBounds.width > 1 {
                    let bleedFraction = min(0.45, max(0, glowBleed / localBounds.width))
                    baseGradientLayer.startPoint = CGPoint(x: bleedFraction, y: 0.5)
                    baseGradientLayer.endPoint = CGPoint(x: 1.0 - bleedFraction, y: 0.5)
                } else {
                    baseGradientLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
                    baseGradientLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
                }
                baseMaskLayer.frame = localBounds
                baseMaskLayer.path = cgPath

                // Defer updating inactive shimmer/pulse mask CGPaths until they actually animate so 120 Hz
                // spring morphs only touch the visible base rim masks while keeping direct sublayer frames aligned.
                if isAmbientRunning {
                    syncShimmerGeometry()
                } else {
                    shimmerGeometryDirty = true
                    shimmerGlowHostLayer.frame = rimRect
                    shimmerGradientLayer.frame = rimRect
                    shimmerGlowHostLayer.isHidden = true
                    shimmerGradientLayer.isHidden = true
                }

                if CACurrentMediaTime() < pulseActiveUntil {
                    syncPulseGeometry()
                } else {
                    pulseGeometryDirty = true
                    pulseGlowHostLayer.frame = rimRect
                    pulseGradientLayer.frame = rimRect
                    pulseGlowHostLayer.isHidden = true
                    pulseGradientLayer.isHidden = true
                }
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

    private func syncShimmerGeometry() {
        guard let cgPath = cachedCGPath else { return }
        shimmerGeometryDirty = false
        shimmerGlowHostLayer.frame = cachedRimRect
        shimmerGlowHostLayer.isHidden = cachedFlat
        shimmerGlowGradientLayer.frame = cachedLocalBounds
        shimmerGlowGradientLayer.isHidden = cachedFlat
        shimmerGlowMaskLayer.frame = cachedLocalBounds
        shimmerGlowMaskLayer.path = cgPath
        shimmerGradientLayer.frame = cachedRimRect
        shimmerGradientLayer.isHidden = false
        shimmerMaskLayer.frame = cachedLocalBounds
        shimmerMaskLayer.path = cgPath
    }

    private func syncPulseGeometry() {
        guard let cgPath = cachedCGPath else { return }
        pulseGeometryDirty = false
        pulseGlowHostLayer.frame = cachedRimRect
        pulseGlowHostLayer.isHidden = cachedFlat
        pulseGlowGradientLayer.frame = cachedLocalBounds
        pulseGlowGradientLayer.isHidden = cachedFlat
        pulseGlowMaskLayer.frame = cachedLocalBounds
        pulseGlowMaskLayer.path = cgPath
        pulseGradientLayer.frame = cachedRimRect
        pulseGradientLayer.isHidden = false
        pulseMaskLayer.frame = cachedLocalBounds
        pulseMaskLayer.path = cgPath
    }

    func stopAnimations() {
        isAmbientRunning = false
        pulseActiveUntil = 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for target in [shimmerGradientLayer, shimmerGlowGradientLayer, pulseGradientLayer, pulseGlowGradientLayer] {
            target.removeAllAnimations()
            target.opacity = 0
        }
        shimmerGlowHostLayer.isHidden = true
        shimmerGradientLayer.isHidden = true
        pulseGlowHostLayer.isHidden = true
        pulseGradientLayer.isHidden = true
        CATransaction.commit()
    }

    private func startAmbientAnimation(duration: CFTimeInterval) {
        isAmbientRunning = true
        activeAmbientDuration = duration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if shimmerGeometryDirty {
            syncShimmerGeometry()
        } else {
            shimmerGlowHostLayer.isHidden = cachedFlat
            shimmerGradientLayer.isHidden = false
        }
        CATransaction.commit()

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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for target in [shimmerGradientLayer, shimmerGlowGradientLayer] {
            target.removeAnimation(forKey: Self.ambientLocationKey)
            target.removeAnimation(forKey: Self.ambientOpacityKey)
            target.opacity = 0
        }
        shimmerGlowHostLayer.isHidden = true
        shimmerGradientLayer.isHidden = true
        CATransaction.commit()
    }

    private func triggerPulseAnimation() {
        pulseActiveUntil = CACurrentMediaTime() + 1.25
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if pulseGeometryDirty {
            syncPulseGeometry()
        } else {
            pulseGlowHostLayer.isHidden = cachedFlat
            pulseGradientLayer.isHidden = false
        }
        CATransaction.commit()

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
/// Prevents horizontal drift on frame 0 when `IslandPanel.setFrame` repositions synchronously on detached
/// leading/trailing displays while keeping center-anchored notch morphing in pixel lockstep.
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
/// spring transaction as `NotchIslandShape` (deliberately excluding `midX` so `panel.setFrame` canvas
/// shifts stay centered on the anchor with zero horizontal drift) while keeping the underlying
/// `NSView` frame fixed to the full canvas.
struct DormantGoldRimAnimatableView: View, Animatable {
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
    var isVisible: Bool = true
    var isBottomLipOnly: Bool = false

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
            accentHighlightColor: accentHighlightColor,
            isVisible: isVisible,
            isBottomLipOnly: isBottomLipOnly
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .transaction { $0.animation = nil }
    }
}
