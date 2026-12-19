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

        let midAlpha: Double = {
            if flat { return 1.0 }
            switch surfaceStyle {
            case .obsidianGlass: return min(0.99, max(0.82, 0.93 + translucencyOpacityOffset))
            case .pureObsidian: return 0.99
            case .celadonLustre: return min(0.99, max(0.81, 0.93 + translucencyOpacityOffset))
            }
        }()
        let bottomAlpha: Double = {
            if flat { return 1.0 }
            switch surfaceStyle {
            case .obsidianGlass: return min(0.98, max(0.79, 0.91 + translucencyOpacityOffset))
            case .pureObsidian: return 0.99
            case .celadonLustre: return min(0.98, max(0.78, 0.91 + translucencyOpacityOffset))
            }
        }()

        // Seamless vertical gradient stops: physical notch collar (`0...safeAreaTop`) stays 100% pure `#000000`
        // (`ADR-015`) and melts smoothly downward into each persona's distinct optical mood with zero hard cut line.
        let bodyTopColor: Color = {
            if shape.isNotchFused {
                return .black
            }
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 8.0 / 255.0, green: 10.0 / 255.0, blue: 15.0 / 255.0, opacity: midAlpha)
            case .pureObsidian:
                return Color(red: 2.0 / 255.0, green: 2.0 / 255.0, blue: 3.0 / 255.0, opacity: 0.99)
            case .celadonLustre:
                return Color(red: 13.0 / 255.0, green: 10.0 / 255.0, blue: 7.0 / 255.0, opacity: midAlpha)
            }
        }()
        let bodyMidColor: Color = {
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 10.0 / 255.0, green: 14.0 / 255.0, blue: 22.0 / 255.0, opacity: midAlpha)
            case .pureObsidian:
                return Color(red: 3.0 / 255.0, green: 3.0 / 255.0, blue: 4.0 / 255.0, opacity: 0.99)
            case .celadonLustre:
                return Color(red: 19.0 / 255.0, green: 15.0 / 255.0, blue: 11.0 / 255.0, opacity: midAlpha)
            }
        }()
        let bodyBottomColor: Color = {
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 19.0 / 255.0, green: 27.0 / 255.0, blue: 42.0 / 255.0, opacity: bottomAlpha)
            case .pureObsidian:
                return Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 13.0 / 255.0, opacity: 0.99)
            case .celadonLustre:
                if rimPalette == .followAccent {
                    return Color(red: 18.0 / 255.0, green: 16.0 / 255.0, blue: 16.0 / 255.0)
                        .mix(with: accentColor, by: 0.16, in: .perceptual)
                        .opacity(bottomAlpha)
                }
                return Color(red: 38.0 / 255.0, green: 27.0 / 255.0, blue: 15.0 / 255.0, opacity: bottomAlpha)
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
        let glazeTopColor: Color = isPureDormantNotch ? .black : bodyTopColor
        let glazeMidColor: Color = isPureDormantNotch ? .black : bodyMidColor
        let glazeBottomColor: Color = isPureDormantNotch ? .black : bodyBottomColor
        let stealthMidHold: CGFloat = surfaceStyle == .pureObsidian ? 0.44 : 0.0

        ZStack(alignment: .topLeading) {
            // Keep elevation shadow, native Liquid Glass, obsidian glaze, and notch collar continuously mounted
            // across `dormant ↔ compact ↔ expanded` with `IslandMidXPinEffect(midX: shape.midX)` so opening and
            // closing morph every layer in 120 Hz pixel lockstep with `DormantGoldRimAnimatableView` instead of
            // inserting/removing full-size body rectangles via opacity fade.
            if !flat {
                if useGPUAmbientGoldRim {
                    IslandGPUElevationShadowAnimatableView(
                        midX: shape.midX,
                        minY: bodyStartY,
                        width: bodyBox.width,
                        height: bodyHeight,
                        cornerRadius: effectiveCorner,
                        isVisible: showElevationShadow
                    )
                } else {
                    bodyRoundedRect
                        .fill(Color.black.opacity(0.28))
                        .frame(width: bodyBox.width, height: bodyHeight)
                        .shadow(color: Color.black.opacity(0.34), radius: 13, x: 0, y: 7)
                        .offset(y: bodyStartY)
                        .modifier(IslandMidXPinEffect(midX: shape.midX))
                        .opacity(showElevationShadow ? 1 : 0)
                }
            }

            // Native macOS 26 untinted Liquid Glass inside a `GlassEffectContainer` for topological morphing.
            // On the live GPU path (`useGPUAmbientGoldRim`), keep `GlassEffectContainer` at a constant full-canvas
            // frame and clip it via `IslandAnimatedRoundedClipShape` so 120 Hz open/collapse morphs incur zero
            // `NSWindow._layoutViewTree` reflows and stay in strict phase lockstep with glaze/rim/Wukong (`MOT-09`).
            if !flat && surfaceStyle != .pureObsidian {
                if useGPUAmbientGoldRim {
                    GlassEffectContainer(spacing: 12) {
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .glassEffect(.regular, in: Rectangle())
                            .glassEffectID("weave.island.glassBody", in: glassMorphNamespace)
                    }
                    .clipShape(
                        IslandAnimatedRoundedClipShape(
                            midX: shape.midX,
                            minY: bodyStartY,
                            width: bodyBox.width,
                            height: bodyHeight,
                            cornerRadius: effectiveCorner,
                            topExtend: 0
                        )
                    )
                    .opacity(showGlassBody ? (surfaceStyle == .celadonLustre ? 0.88 : 0.84) : 0)
                } else {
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
            }

            // Seamless top-black vertical optical body glaze (pure `#000000` in dormant notch-fused state,
            // smoothly easing from `#000000` across `0...safeAreaTop` down into each persona's lower glass hue).
            // When `useGPUAmbientGoldRim` is active, a fixed-frame `Animatable` `CAGradientLayer` host updates
            // geometry directly on the GPU without animating SwiftUI `.frame()` at 120 Hz.
        let resolvedAccentColor: Color = rimPalette == .followAccent ? accentColor : JadeObsidianPalette.champagne
        let resolvedAccentHighlight: Color = rimPalette == .followAccent ? accentHighlightColor : JadeObsidianPalette.champagneBright
        let sheenStrength: Double = switch surfaceStyle {
        case .obsidianGlass: 0.03
        case .pureObsidian: 0.0
        case .celadonLustre: 0.14
        }
        let perimeterRimColor: Color = switch surfaceStyle {
        case .obsidianGlass:
            flat ? JadeObsidianPalette.flatOpaqueBorder : Color(red: 0.78, green: 0.86, blue: 0.98).opacity(0.11)
        case .pureObsidian:
            flat ? JadeObsidianPalette.flatOpaqueBorder : Color.white.opacity(0.06)
        case .celadonLustre:
            resolvedAccentHighlight.opacity(flat ? 0.54 : 0.24)
        }
        let perimeterRimWidth: CGFloat = switch surfaceStyle {
        case .obsidianGlass: flat ? 1.0 : 0.65
        case .pureObsidian: flat ? 0.95 : 0.65
        case .celadonLustre: flat ? 1.1 : 0.85
        }
        if useGPUAmbientGoldRim {
            IslandGPUBodyGlazeAnimatableView(
                midX: shape.midX,
                minY: bodyStartY,
                width: bodyBox.width,
                height: bodyHeight,
                cornerRadius: effectiveCorner,
                sheenOpacity: showSheen ? 1 : 0,
                collarHoldHeight: shape.isNotchFused ? max(0, safeAreaTop + 1.5) : 0,
                minimumBlackHoldFraction: stealthMidHold,
                glazeTopColor: glazeTopColor,
                glazeMidColor: glazeMidColor,
                glazeBottomColor: glazeBottomColor,
                sheenBottomColor: flat ? .clear : resolvedAccentColor.opacity(sheenStrength),
                sheenMidColor: flat ? .clear : resolvedAccentHighlight.opacity(sheenStrength * 0.42),
                celadonBorderColor: nil,
                fallbackRimColor: perimeterRimColor,
                fallbackRimWidth: perimeterRimWidth
            )
        } else {
            let collarFraction = bodyHeight > 1
                ? min(0.44, max(stealthMidHold, shape.isNotchFused ? (safeAreaTop + 1.5) / bodyHeight : 0.0))
                : 0.0
            let midFraction = min(0.78, max(collarFraction + 0.22, 0.56))
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: glazeTopColor, location: 0.0),
                        .init(color: glazeTopColor, location: Double(collarFraction)),
                        .init(color: glazeMidColor, location: Double(midFraction)),
                        .init(color: glazeBottomColor, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                if !flat && sheenStrength > 0.001 {
                    LinearGradient(
                        colors: [
                            resolvedAccentColor.opacity(sheenStrength),
                            resolvedAccentHighlight.opacity(sheenStrength * 0.42),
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
                expandedJadeRimOverlay(flat: flat, bodyRoundedRect: bodyRoundedRect)
                    .opacity(showSheen ? 1 : 0)
            }
            .offset(y: bodyStartY)
            .modifier(IslandMidXPinEffect(midX: shape.midX))
        }

            // Pure `#000000` notch collar drawn ON TOP across all states (including dormant) so the concave
            // top-shoulder ears and `0...safeAreaTop` hardware bezel seam vanish into `#000000` with zero
            // branch swaps or `.mask` offscreen passes.
            if shape.isNotchFused && safeAreaTop > 0 {
                let collarHeight = min(shape.height, safeAreaTop + 1)
                let collarBottomRadius: CGFloat = (shape.height <= safeAreaTop + 2) ? shape.bottomRadius : 0
                let collarShape = NotchIslandShape(
                    midX: shape.midX,
                    width: shape.width,
                    height: collarHeight,
                    earRadius: shape.earRadius,
                    bottomRadius: collarBottomRadius,
                    isNotchFused: true
                )
                if useGPUAmbientGoldRim {
                    IslandNotchCollarAnimatableView(shape: collarShape)
                } else {
                    collarShape.fill(Color.black)
                }
            }

            // Song-dynasty etched filigree inside expanded Island shell (bottom corners + side weave nodes;
            // fades cleanly below the `#000000` notch collar and leaves bottom-center open for the Ruyi staff).
            // Uses hardware `RoundedRectangle` clip (no custom `Shape` `RBLayer` mask allocation at 120 Hz).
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
                .transaction { $0.animation = nil }
                .clipShape(bodyRoundedRect)
                .offset(y: bodyStartY)
                .modifier(IslandMidXPinEffect(midX: shape.midX))
            }

            if useGPUAmbientGoldRim {
                // Keep `DormantGoldRimAnimatableView` continuously mounted on the live GPU path so
                // toggling `showMediaGoldBeam` / `showJadeBeam` on Frame 0 of collapse never cold-mounts
                // the gold rim directly at the final dormant size without spring interpolation.
                dormantGoldRimOverlay(flat: flat)
            } else if showDormantGoldRim {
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
        let resolvedAccentHighlight: Color = rimPalette == .followAccent ? accentHighlightColor : JadeObsidianPalette.champagneBright
        let rimColor: Color = switch surfaceStyle {
        case .obsidianGlass:
            flat ? JadeObsidianPalette.flatOpaqueBorder : Color(red: 0.78, green: 0.86, blue: 0.98).opacity(0.11)
        case .pureObsidian:
            flat ? JadeObsidianPalette.flatOpaqueBorder : Color.white.opacity(0.06)
        case .celadonLustre:
            resolvedAccentHighlight.opacity(flat ? 0.54 : 0.24)
        }
        let lineWidth: CGFloat = switch surfaceStyle {
        case .obsidianGlass: flat ? 1.0 : 0.65
        case .pureObsidian: flat ? 0.95 : 0.65
        case .celadonLustre: flat ? 1.1 : 0.85
        }
        bodyRoundedRect
            .strokeBorder(rimColor, lineWidth: lineWidth)
    }

    @ViewBuilder
    private func dormantGoldRimOverlay(flat: Bool) -> some View {
        let isBottomLipOnly = showSheen
        let effectiveRimVisible = showDormantGoldRim && !(isBottomLipOnly && surfaceStyle == .pureObsidian)
        let burnishedGold = rimPalette == .followAccent
            ? accentColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.burnishedGoldRGB)
        let richWarmGold = rimPalette == .followAccent
            ? accentHighlightColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.richWarmGoldRGB)
        let fineGold = rimPalette == .followAccent
            ? accentColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.fineGoldRGB)
        let fineGoldCrown = rimPalette == .followAccent
            ? accentHighlightColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.fineGoldCrownRGB)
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

        if useGPUAmbientGoldRim {
            DormantGoldRimAnimatableView(
                shape: shape,
                ambientActive: effectiveRimVisible && goldRimAmbientActive,
                ambientCycleDuration: goldRimAmbientCycleDuration,
                pulseToken: goldRimPulseToken,
                reduceMotion: reduceMotion,
                flat: flat,
                increasedContrast: contrast == .increased,
                rimPalette: rimPalette,
                accentColor: accentColor,
                accentHighlightColor: accentHighlightColor,
                isVisible: effectiveRimVisible,
                isBottomLipOnly: isBottomLipOnly
            )
        } else if effectiveRimVisible {
            let glowBleed = DormantGoldRimPalette.glowBleed
            let localShape = NotchIslandShape(
                midX: glowBleed + rimFrameWidth / 2,
                width: rimShape.width,
                height: rimShape.height,
                earRadius: rimShape.earRadius,
                bottomRadius: rimShape.bottomRadius,
                isNotchFused: rimShape.isNotchFused
            )
            let targetPath = isBottomLipOnly
                ? localShape.bottomLipPath()
                : localShape.openRimPath(topClipY: 1.5)

            let baseStroke = isBottomLipOnly
                ? LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: burnishedGold.opacity(0.42), location: 0.06),
                        .init(color: fineGold.opacity(0.88), location: 0.22),
                        .init(color: fineGoldCrown.opacity(0.98), location: 0.50),
                        .init(color: fineGold.opacity(0.88), location: 0.78),
                        .init(color: burnishedGold.opacity(0.42), location: 0.94),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                : LinearGradient(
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
                    .init(color: deepGoldTrail.opacity(0.36), location: leadLoc),
                    .init(color: luminousGold.opacity(0.52), location: shimmerPos),
                    .init(color: deepGoldTrail.opacity(0.34), location: trailLoc),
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
                    .init(color: deepGoldTrail.opacity(0.88), location: leadLoc),
                    .init(color: luminousGold.opacity(1.0), location: shimmerPos),
                    .init(color: deepGoldTrail.opacity(0.85), location: trailLoc),
                    .init(color: .clear, location: endLoc),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            ZStack(alignment: .topLeading) {
                if isBottomLipOnly {
                    targetPath
                        .stroke(
                            baseStroke,
                            style: StrokeStyle(
                                lineWidth: (flat && contrast == .increased)
                                    ? DormantGoldRimPalette.bottomLipHighContrastLineWidth
                                    : DormantGoldRimPalette.bottomLipLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                } else if flat {
                    targetPath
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
                    targetPath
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
                    targetPath
                        .stroke(
                            bronzeUnderCasing,
                            style: StrokeStyle(
                                lineWidth: DormantGoldRimPalette.underCasingLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                    targetPath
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
                    if !flat && !isBottomLipOnly {
                        targetPath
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
                    targetPath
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
            // Pure-GPU solid obsidian fill + crisp champagne rim stroke (zero CPU `ripc_DrawShading` or `.shadow(.inner)`).
            shape
                .fill(Color(red: 0.108, green: 0.102, blue: 0.095))
                .overlay(
                    shape.strokeBorder(
                        Color(red: 0.93, green: 0.81, blue: 0.56).opacity(0.20),
                        lineWidth: 0.85
                    )
                )
        }
    }
}

/// Non-animating canvas box (`EmptyAnimatableData` `Layout`) that places its child at exact
/// `(midX - contentWidth / 2, minY)` with size `(contentWidth, contentHeight)` inside the constant
/// `panelFrame`. Both position and size snap atomically on frame 0 with ZERO 120 Hz layout invalidation
/// while `IslandAnimatedRoundedClipShape` clips smoothly on the GPU.
public struct IslandNonAnimatingCanvasBox: Layout {
    public let canvasWidth: CGFloat
    public let canvasHeight: CGFloat
    public let midX: CGFloat
    public let minY: CGFloat
    public let contentWidth: CGFloat
    public let contentHeight: CGFloat

    public init(
        canvasWidth: CGFloat,
        canvasHeight: CGFloat,
        midX: CGFloat,
        minY: CGFloat,
        contentWidth: CGFloat,
        contentHeight: CGFloat
    ) {
        self.canvasWidth = canvasWidth
        self.canvasHeight = canvasHeight
        self.midX = midX
        self.minY = minY
        self.contentWidth = contentWidth
        self.contentHeight = contentHeight
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        CGSize(width: max(0, canvasWidth), height: max(0, canvasHeight))
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let resolvedWidth = max(0, contentWidth)
        let resolvedHeight = max(0, contentHeight)
        let origin = CGPoint(
            x: bounds.minX + midX - resolvedWidth * 0.5,
            y: bounds.minY + minY
        )
        let childProposal = ProposedViewSize(width: resolvedWidth, height: resolvedHeight)
        for subview in subviews {
            subview.place(at: origin, anchor: .topLeading, proposal: childProposal)
        }
    }

    public func explicitAlignment(
        of guide: HorizontalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        nil
    }

    public func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        nil
    }
}

/// Pure render-phase animatable clip silhouette in canvas coordinates (`nonisolated` for Swift 6.2 `SE-0470`).
/// Keeps `midX` non-animating (pinned to the physical hardware notch center in lockstep with `NotchIslandShape`,
/// `DormantGoldRimAnimatableView`, `IslandGPUBodyGlazeAnimatableView`, and `IslandNonAnimatingCanvasBox`) while animating
/// `minY`, `width`, `height`, `cornerRadius`, and `topExtend` at 120 Hz without changing the `ProposedViewSize` of the clipped subtree.
public struct IslandAnimatedRoundedClipShape: Shape {
    public let midX: CGFloat
    public var minY: CGFloat
    public var width: CGFloat
    public var height: CGFloat
    public var cornerRadius: CGFloat
    public var topExtend: CGFloat

    public init(
        midX: CGFloat,
        minY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        topExtend: CGFloat
    ) {
        self.midX = midX
        self.minY = minY
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
        self.topExtend = topExtend
    }

    public var animatableData: AnimatablePair<
        CGFloat,
        AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>
    > {
        get {
            AnimatablePair(
                minY,
                AnimatablePair(AnimatablePair(width, height), AnimatablePair(cornerRadius, topExtend))
            )
        }
        set {
            minY = newValue.first
            width = newValue.second.first.first
            height = newValue.second.first.second
            cornerRadius = newValue.second.second.first
            topExtend = newValue.second.second.second
        }
    }

    public func path(in rect: CGRect) -> Path {
        let resolvedWidth = max(0, width)
        let resolvedHeight = max(0, height + topExtend)
        let clipRect = CGRect(
            x: midX - resolvedWidth * 0.5,
            y: minY - topExtend,
            width: resolvedWidth,
            height: resolvedHeight
        )
        let clampedRadius = min(max(0, cornerRadius), min(clipRect.width, clipRect.height) * 0.5)
        return Path(roundedRect: clipRect, cornerRadius: clampedRadius, style: .continuous)
    }
}

/// Pure-GPU `CALayer.shadowPath` elevation shadow for `IslandObsidianSurface`.
/// Eliminates SwiftUI `.shadow(radius: 13)` offscreen `RBLayer` blur texture reallocations and
/// `RB::SharedSurfaceGroup::wait_for_allocations` `mach_msg` stalls during 120 Hz spring morphs.
/// Not `@MainActor`-isolated to satisfy Swift 6.2 `SE-0470` (`Animatable` conformance).
struct IslandGPUElevationShadowAnimatableView: View, Animatable {
    let midX: CGFloat
    var minY: CGFloat
    var width: CGFloat
    var height: CGFloat
    var cornerRadius: CGFloat
    let isVisible: Bool

    nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(
                AnimatablePair(width, height),
                AnimatablePair(minY, cornerRadius)
            )
        }
        set {
            width = newValue.first.first
            height = newValue.first.second
            minY = newValue.second.first
            cornerRadius = newValue.second.second
        }
    }

    var body: some View {
            IslandGPUElevationShadowRepresentable(
                midX: midX,
                minY: minY,
                width: width,
                height: height,
                cornerRadius: cornerRadius,
                isVisible: isVisible
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .transaction { $0.animation = nil }
    }
}

private struct IslandGPUElevationShadowRepresentable: NSViewRepresentable {
    let midX: CGFloat
    let minY: CGFloat
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let isVisible: Bool

    func makeNSView(context: Context) -> IslandGPUElevationShadowNSView {
        let view = IslandGPUElevationShadowNSView()
        view.update(
            midX: midX,
            minY: minY,
            width: width,
            height: height,
            cornerRadius: cornerRadius,
            isVisible: isVisible
        )
        return view
    }

    func updateNSView(_ nsView: IslandGPUElevationShadowNSView, context: Context) {
        nsView.update(
            midX: midX,
            minY: minY,
            width: width,
            height: height,
            cornerRadius: cornerRadius,
            isVisible: isVisible
        )
    }
}

@MainActor
private final class IslandGPUElevationShadowNSView: NSView {
    private let shadowLayer = CALayer()
    private var lastRect: CGRect = .zero
    private var lastCornerRadius: CGFloat = -1
    private var lastVisible: Bool?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        shadowLayer.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor
        shadowLayer.cornerCurve = .continuous
        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowOpacity = 0.34
        shadowLayer.shadowRadius = 13
        shadowLayer.shadowOffset = CGSize(width: 0, height: 7)
        shadowLayer.isHidden = true
        layer?.addSublayer(shadowLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(
        midX: CGFloat,
        minY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        isVisible: Bool
    ) {
        let w = max(0, width)
        let h = max(0, height)
        let rect = CGRect(x: midX - w * 0.5, y: minY, width: w, height: h)
        let clampedCorner = min(max(0, cornerRadius), min(w, h) * 0.5)
        let effectiveVisible = isVisible && w > 1 && h > 1

        if rect == lastRect,
           abs(clampedCorner - lastCornerRadius) < 0.05,
           effectiveVisible == lastVisible {
            return
        }
        lastRect = rect
        lastCornerRadius = clampedCorner
        lastVisible = effectiveVisible

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadowLayer.isHidden = !effectiveVisible
        if effectiveVisible {
            shadowLayer.frame = rect
            shadowLayer.cornerRadius = clampedCorner
            shadowLayer.shadowPath = CGPath(
                roundedRect: CGRect(origin: .zero, size: rect.size),
                cornerWidth: clampedCorner,
                cornerHeight: clampedCorner,
                transform: nil
            )
        }
        CATransaction.commit()
    }
}

/// Pure-GPU `CAShapeLayer` `#000000` notch collar for `IslandObsidianSurface`.
/// Replaces SwiftUI `NotchIslandShape.fill(Color.black)` (which allocates and submits an `RBLayer`
/// Metal texture on every 120 Hz morph tick) with a direct `CAShapeLayer.path` vector update.
/// Not `@MainActor`-isolated to satisfy Swift 6.2 `SE-0470` (`Animatable` conformance).
struct IslandNotchCollarAnimatableView: View, Animatable {
    var shape: NotchIslandShape

    nonisolated var animatableData: NotchIslandShape.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    var body: some View {
        IslandNotchCollarRepresentable(shape: shape)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .transaction { $0.animation = nil }
    }
}

private struct IslandNotchCollarRepresentable: NSViewRepresentable {
    let shape: NotchIslandShape

    func makeNSView(context: Context) -> IslandNotchCollarNSView {
        let view = IslandNotchCollarNSView()
        view.update(shape: shape)
        return view
    }

    func updateNSView(_ nsView: IslandNotchCollarNSView, context: Context) {
        nsView.update(shape: shape)
    }
}

@MainActor
private final class IslandNotchCollarNSView: NSView {
    private let collarLayer = CAShapeLayer()
    private var lastShape: NotchIslandShape?
    private var lastBounds: CGRect = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        collarLayer.fillColor = NSColor.black.cgColor
        collarLayer.strokeColor = nil
        layer?.addSublayer(collarLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard let shape = lastShape, !bounds.isEmpty, lastBounds != bounds else { return }
        lastBounds = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        collarLayer.frame = bounds
        collarLayer.path = shape.path(in: bounds).cgPath
        CATransaction.commit()
    }

    func update(shape: NotchIslandShape) {
        if lastShape == shape && lastBounds == bounds { return }
        lastShape = shape
        lastBounds = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        collarLayer.frame = bounds
        collarLayer.path = shape.path(in: bounds).cgPath
        CATransaction.commit()
    }
}

/// Fixed-frame pure-GPU `CALayer` + `CAGradientLayer` body glaze host for `IslandObsidianSurface`.
/// Keeps its `NSView` fixed at full canvas size and updates `CALayer` geometry directly inside
/// `CATransaction.setDisableActions(true)`, eliminating 120 Hz SwiftUI `.frame()` layout passes
/// (`NSWindow._layoutViewTree`) and `RBLayer` clip mask reallocations.
/// Not `@MainActor`-isolated to satisfy Swift 6.2 `SE-0470` (`Animatable` conformance).
struct IslandGPUBodyGlazeAnimatableView: View, Animatable {
    let midX: CGFloat
    var minY: CGFloat
    var width: CGFloat
    var height: CGFloat
    var cornerRadius: CGFloat
    var sheenOpacity: CGFloat
    let collarHoldHeight: CGFloat
    let minimumBlackHoldFraction: CGFloat
    let glazeTopColor: Color
    let glazeMidColor: Color
    let glazeBottomColor: Color
    let sheenBottomColor: Color
    let sheenMidColor: Color
    let celadonBorderColor: Color?
    let fallbackRimColor: Color?
    let fallbackRimWidth: CGFloat

    nonisolated var animatableData: AnimatablePair<
        AnimatablePair<CGFloat, CGFloat>,
        AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>
    > {
        get {
            AnimatablePair(
                AnimatablePair(width, height),
                AnimatablePair(AnimatablePair(minY, cornerRadius), sheenOpacity)
            )
        }
        set {
            width = newValue.first.first
            height = newValue.first.second
            minY = newValue.second.first.first
            cornerRadius = newValue.second.first.second
            sheenOpacity = newValue.second.second
        }
    }

    var body: some View {
        IslandGPUBodyGlazeRepresentable(
            midX: midX,
            minY: minY,
            width: width,
            height: height,
            cornerRadius: cornerRadius,
            sheenOpacity: sheenOpacity,
            collarHoldHeight: collarHoldHeight,
            minimumBlackHoldFraction: minimumBlackHoldFraction,
            glazeTopColor: glazeTopColor,
            glazeMidColor: glazeMidColor,
            glazeBottomColor: glazeBottomColor,
            sheenBottomColor: sheenBottomColor,
            sheenMidColor: sheenMidColor,
            celadonBorderColor: celadonBorderColor,
            fallbackRimColor: fallbackRimColor,
            fallbackRimWidth: fallbackRimWidth
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .transaction { $0.animation = nil }
    }
}

private struct IslandGPUBodyGlazeRepresentable: NSViewRepresentable {
    let midX: CGFloat
    let minY: CGFloat
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let sheenOpacity: CGFloat
    let collarHoldHeight: CGFloat
    let minimumBlackHoldFraction: CGFloat
    let glazeTopColor: Color
    let glazeMidColor: Color
    let glazeBottomColor: Color
    let sheenBottomColor: Color
    let sheenMidColor: Color
    let celadonBorderColor: Color?
    let fallbackRimColor: Color?
    let fallbackRimWidth: CGFloat

    func makeNSView(context: Context) -> IslandGPUBodyGlazeNSView {
        let view = IslandGPUBodyGlazeNSView()
        view.update(
            midX: midX,
            minY: minY,
            width: width,
            height: height,
            cornerRadius: cornerRadius,
            sheenOpacity: sheenOpacity,
            collarHoldHeight: collarHoldHeight,
            minimumBlackHoldFraction: minimumBlackHoldFraction,
            glazeTopColor: glazeTopColor,
            glazeMidColor: glazeMidColor,
            glazeBottomColor: glazeBottomColor,
            sheenBottomColor: sheenBottomColor,
            sheenMidColor: sheenMidColor,
            celadonBorderColor: celadonBorderColor,
            fallbackRimColor: fallbackRimColor,
            fallbackRimWidth: fallbackRimWidth
        )
        return view
    }

    func updateNSView(_ nsView: IslandGPUBodyGlazeNSView, context: Context) {
        nsView.update(
            midX: midX,
            minY: minY,
            width: width,
            height: height,
            cornerRadius: cornerRadius,
            sheenOpacity: sheenOpacity,
            collarHoldHeight: collarHoldHeight,
            minimumBlackHoldFraction: minimumBlackHoldFraction,
            glazeTopColor: glazeTopColor,
            glazeMidColor: glazeMidColor,
            glazeBottomColor: glazeBottomColor,
            sheenBottomColor: sheenBottomColor,
            sheenMidColor: sheenMidColor,
            celadonBorderColor: celadonBorderColor,
            fallbackRimColor: fallbackRimColor,
            fallbackRimWidth: fallbackRimWidth
        )
    }
}

@MainActor
private final class IslandGPUBodyGlazeNSView: NSView {
    private let bodyLayer = CAGradientLayer()
    private let sheenLayer = CAGradientLayer()
    private let celadonBorderLayer = CALayer()
    private let rimBorderLayer = CALayer()

    private var lastRect: CGRect = .zero
    private var lastCornerRadius: CGFloat = -1
    private var lastSheenOpacity: CGFloat = -1
    private var lastCollarHoldHeight: CGFloat = -1
    private var lastMinBlackHold: CGFloat = -1
    private var lastGlazeTopColor: Color?
    private var lastGlazeMidColor: Color?
    private var lastGlazeBottomColor: Color?
    private var lastSheenBottomColor: Color?
    private var lastSheenMidColor: Color?
    private var lastCeladonBorderColor: Color?
    private var lastFallbackRimColor: Color?
    private var lastFallbackRimWidth: CGFloat = -1

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false

        // `self.layer` is already top-down flipped (`isFlipped == true`), so `bodyLayer` inherits top-down
        // coordinates (`contentsAreFlipped() == true`, `y = 0` top -> `y = 1` bottom) without double-flipping.
        bodyLayer.masksToBounds = true
        bodyLayer.cornerCurve = .continuous
        bodyLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        bodyLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        bodyLayer.locations = [0.0, 0.14, 0.56, 1.0]

        sheenLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        sheenLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        sheenLayer.locations = [0.0, 0.5, 1.0]
        bodyLayer.addSublayer(sheenLayer)

        celadonBorderLayer.cornerCurve = .continuous
        celadonBorderLayer.borderWidth = 3.0
        celadonBorderLayer.isHidden = true
        bodyLayer.addSublayer(celadonBorderLayer)

        rimBorderLayer.cornerCurve = .continuous
        rimBorderLayer.isHidden = true
        bodyLayer.addSublayer(rimBorderLayer)

        layer?.addSublayer(bodyLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(
        midX: CGFloat,
        minY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        sheenOpacity: CGFloat,
        collarHoldHeight: CGFloat,
        minimumBlackHoldFraction: CGFloat,
        glazeTopColor: Color,
        glazeMidColor: Color,
        glazeBottomColor: Color,
        sheenBottomColor: Color,
        sheenMidColor: Color,
        celadonBorderColor: Color?,
        fallbackRimColor: Color?,
        fallbackRimWidth: CGFloat
    ) {
        let w = max(0, width)
        let h = max(0, height)
        let rect = CGRect(x: midX - w * 0.5, y: minY, width: w, height: h)
        let clampedCorner = min(max(0, cornerRadius), min(w, h) * 0.5)
        let clampedOpacity = min(1, max(0, sheenOpacity))

        let geomChanged = rect != lastRect
            || abs(clampedCorner - lastCornerRadius) >= 0.05
            || abs(collarHoldHeight - lastCollarHoldHeight) >= 0.2
            || abs(minimumBlackHoldFraction - lastMinBlackHold) >= 0.005
        let opacityChanged = abs(clampedOpacity - lastSheenOpacity) >= 0.005
        let colorsChanged = glazeTopColor != lastGlazeTopColor
            || glazeMidColor != lastGlazeMidColor
            || glazeBottomColor != lastGlazeBottomColor
            || sheenBottomColor != lastSheenBottomColor
            || sheenMidColor != lastSheenMidColor
            || celadonBorderColor != lastCeladonBorderColor
            || fallbackRimColor != lastFallbackRimColor
            || abs(fallbackRimWidth - lastFallbackRimWidth) >= 0.01

        guard geomChanged || opacityChanged || colorsChanged else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if colorsChanged {
            lastGlazeTopColor = glazeTopColor
            lastGlazeMidColor = glazeMidColor
            lastGlazeBottomColor = glazeBottomColor
            lastSheenBottomColor = sheenBottomColor
            lastSheenMidColor = sheenMidColor
            lastCeladonBorderColor = celadonBorderColor
            lastFallbackRimColor = fallbackRimColor
            lastFallbackRimWidth = fallbackRimWidth

            let topCG = NSColor(glazeTopColor).usingColorSpace(.sRGB)?.cgColor ?? NSColor.black.cgColor
            let midCG = NSColor(glazeMidColor).usingColorSpace(.sRGB)?.cgColor ?? NSColor.black.cgColor
            let botCG = NSColor(glazeBottomColor).usingColorSpace(.sRGB)?.cgColor ?? NSColor.black.cgColor
            bodyLayer.colors = [topCG, topCG, midCG, botCG]

            let sheenBotCG = NSColor(sheenBottomColor).usingColorSpace(.sRGB)?.cgColor ?? NSColor.clear.cgColor
            let sheenMidCG = NSColor(sheenMidColor).usingColorSpace(.sRGB)?.cgColor ?? NSColor.clear.cgColor
            sheenLayer.colors = [sheenBotCG, sheenMidCG, NSColor.clear.cgColor]

            if let celadonBorderColor {
                celadonBorderLayer.borderColor = NSColor(celadonBorderColor).usingColorSpace(.sRGB)?.cgColor
            } else {
                celadonBorderLayer.borderColor = nil
            }

            if let fallbackRimColor {
                rimBorderLayer.borderColor = NSColor(fallbackRimColor).usingColorSpace(.sRGB)?.cgColor
                rimBorderLayer.borderWidth = fallbackRimWidth
            } else {
                rimBorderLayer.borderColor = nil
            }
        }

        if geomChanged {
            lastRect = rect
            lastCornerRadius = clampedCorner
            lastCollarHoldHeight = collarHoldHeight
            lastMinBlackHold = minimumBlackHoldFraction
            bodyLayer.isHidden = w < 0.5 || h < 0.5
            bodyLayer.frame = rect
            bodyLayer.cornerRadius = clampedCorner

            let collarFraction = h > 1
                ? min(0.44, max(minimumBlackHoldFraction, collarHoldHeight / h))
                : 0.0
            let midFraction = min(0.78, max(collarFraction + 0.22, 0.56))
            bodyLayer.locations = [
                NSNumber(value: 0.0),
                NSNumber(value: Double(collarFraction)),
                NSNumber(value: Double(midFraction)),
                NSNumber(value: 1.0)
            ]

            let localBounds = CGRect(origin: .zero, size: rect.size)
            let sheenHeight = h * 0.5
            sheenLayer.frame = CGRect(x: 0, y: h - sheenHeight, width: w, height: sheenHeight)
            celadonBorderLayer.frame = localBounds
            celadonBorderLayer.cornerRadius = clampedCorner
            rimBorderLayer.frame = localBounds
            rimBorderLayer.cornerRadius = clampedCorner
        }

        if opacityChanged || colorsChanged {
            lastSheenOpacity = clampedOpacity
            let opacityFloat = Float(clampedOpacity)
            sheenLayer.isHidden = opacityFloat <= 0.002
            sheenLayer.opacity = opacityFloat
            let showCeladon = celadonBorderColor != nil && opacityFloat > 0.002
            celadonBorderLayer.isHidden = !showCeladon
            celadonBorderLayer.opacity = opacityFloat
            let showRim = fallbackRimColor != nil && opacityFloat > 0.002
            rimBorderLayer.isHidden = !showRim
            rimBorderLayer.opacity = opacityFloat
        }

        CATransaction.commit()
    }
}

