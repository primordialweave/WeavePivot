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
private enum DormantGoldRimPalette {
    static let burnishedGoldRGB: (CGFloat, CGFloat, CGFloat) = (181.0 / 255.0, 126.0 / 255.0, 34.0 / 255.0)
    static let richWarmGoldRGB: (CGFloat, CGFloat, CGFloat) = (216.0 / 255.0, 162.0 / 255.0, 54.0 / 255.0)
    static let bronzeUnderCasingRGB: (CGFloat, CGFloat, CGFloat) = (78.0 / 255.0, 50.0 / 255.0, 10.0 / 255.0)
    static let deepGoldTrailRGB: (CGFloat, CGFloat, CGFloat) = (196.0 / 255.0, 130.0 / 255.0, 24.0 / 255.0)
    static let luminousGoldRGB: (CGFloat, CGFloat, CGFloat) = (255.0 / 255.0, 230.0 / 255.0, 153.0 / 255.0)

    static let baseLineWidth: CGFloat = 1.5
    static let highContrastFlatLineWidth: CGFloat = 1.75
    static let underCasingLineWidth: CGFloat = 2.6
    static let shimmerGlowLineWidth: CGFloat = 3.4
    static let shimmerCoreLineWidth: CGFloat = 2.0

    static let sideAlpha: CGFloat = 0.88
    static let centerAlpha: CGFloat = 0.96
    static let underCasingAlpha: CGFloat = 0.28

    static func cgColor(_ rgb: (CGFloat, CGFloat, CGFloat), alpha: CGFloat = 1.0) -> CGColor {
        NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: alpha).cgColor
    }

    static func swiftUIColor(_ rgb: (CGFloat, CGFloat, CGFloat), opacity: Double = 1.0) -> Color {
        Color(red: rgb.0, green: rgb.1, blue: rgb.2, opacity: opacity)
    }
}

/// GPU-composited CoreAnimation ambient gold silk shimmer (`ISL-MT-23`).
/// Runs the repeating 5.4 s sweep + one-shot 1.2 s pulse purely inside WindowServer's compositor
/// using `CAGradientLayer` masked by `CAShapeLayer(openRimPath)` — zero timers, zero SwiftUI body
/// invalidations, and near-0% idle CPU in WeavePivot.
public struct DormantGoldRimLayerView: NSViewRepresentable {
    public let shape: NotchIslandShape
    public let ambientActive: Bool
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
    private let baseGlowLayer = CAShapeLayer()
    private let baseGradientLayer = CAGradientLayer()
    private let baseMaskLayer = CAShapeLayer()
    private let shimmerGlowGradientLayer = CAGradientLayer()
    private let shimmerGlowMaskLayer = CAShapeLayer()
    private let shimmerGradientLayer = CAGradientLayer()
    private let shimmerMaskLayer = CAShapeLayer()
    private let pulseGlowGradientLayer = CAGradientLayer()
    private let pulseGlowMaskLayer = CAShapeLayer()
    private let pulseGradientLayer = CAGradientLayer()
    private let pulseMaskLayer = CAShapeLayer()

    private var lastPulseToken: UInt64 = 0
    private var isAmbientRunning = false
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
            baseGlowLayer,
            baseGradientLayer,
            baseMaskLayer,
            shimmerGlowGradientLayer,
            shimmerGlowMaskLayer,
            shimmerGradientLayer,
            shimmerMaskLayer,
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
            glowGradient: shimmerGlowGradientLayer,
            glowMask: shimmerGlowMaskLayer,
            coreGradient: shimmerGradientLayer,
            coreMask: shimmerMaskLayer,
            deepGoldTrail: deepGoldTrail,
            luminousGold: luminousGold,
            in: root
        )
        configureShimmerPair(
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
        glowGradient: CAGradientLayer,
        glowMask: CAShapeLayer,
        coreGradient: CAGradientLayer,
        coreMask: CAShapeLayer,
        deepGoldTrail: CGColor,
        luminousGold: CGColor,
        in root: CALayer
    ) {
        glowMask.fillColor = nil
        glowMask.strokeColor = NSColor.white.cgColor
        glowMask.lineWidth = DormantGoldRimPalette.shimmerGlowLineWidth
        glowMask.lineCap = .butt
        glowMask.lineJoin = .round

        glowGradient.startPoint = CGPoint(x: 0, y: 0.5)
        glowGradient.endPoint = CGPoint(x: 1, y: 0.5)
        glowGradient.colors = [
            NSColor.clear.cgColor,
            deepGoldTrail.copy(alpha: 0.34) as Any,
            luminousGold.copy(alpha: 0.42) as Any,
            deepGoldTrail.copy(alpha: 0.30) as Any,
            NSColor.clear.cgColor
        ]
        glowGradient.locations = [0.0, 0.08, 0.16, 0.24, 0.32]
        glowGradient.opacity = 0
        glowGradient.mask = glowMask
        root.addSublayer(glowGradient)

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
        let glowBleed: CGFloat = 6
        let layerBounds = CGRect(x: 0, y: 0, width: rimFrameWidth + glowBleed * 2, height: rimFrameHeight + glowBleed)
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
        let geomKey = "\(rimShape.width)-\(rimShape.height)-\(rimShape.earRadius)-\(rimShape.bottomRadius)-\(rimShape.isNotchFused)-\(flat)-\(increasedContrast)-\(paletteSig)"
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
            baseGlowLayer.frame = layerBounds
            baseGlowLayer.path = cgPath
            baseGlowLayer.strokeColor = underCG
            baseGlowLayer.isHidden = flat

            baseGradientLayer.frame = layerBounds
            baseMaskLayer.frame = layerBounds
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

            for (glowGrad, glowMask, coreGrad, coreMask) in [
                (shimmerGlowGradientLayer, shimmerGlowMaskLayer, shimmerGradientLayer, shimmerMaskLayer),
                (pulseGlowGradientLayer, pulseGlowMaskLayer, pulseGradientLayer, pulseMaskLayer)
            ] {
                glowGrad.frame = layerBounds
                glowGrad.isHidden = flat
                glowGrad.colors = [
                    NSColor.clear.cgColor,
                    trailCG.copy(alpha: 0.34) as Any,
                    luminousCG.copy(alpha: 0.42) as Any,
                    trailCG.copy(alpha: 0.30) as Any,
                    NSColor.clear.cgColor
                ]
                glowMask.frame = layerBounds
                glowMask.path = cgPath

                coreGrad.frame = layerBounds
                coreGrad.colors = [
                    NSColor.clear.cgColor,
                    trailCG.copy(alpha: 0.88) as Any,
                    luminousCG.copy(alpha: 1.0) as Any,
                    trailCG.copy(alpha: 0.88) as Any,
                    NSColor.clear.cgColor
                ]
                coreMask.frame = layerBounds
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
        if wantAmbient != isAmbientRunning {
            if wantAmbient {
                startAmbientAnimation()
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

    private func startAmbientAnimation() {
        isAmbientRunning = true
        let locAnim = CABasicAnimation(keyPath: "locations")
        locAnim.fromValue = [-0.42, -0.24, -0.14, -0.04, 0.14]
        locAnim.toValue = [0.86, 1.04, 1.14, 1.24, 1.42]
        locAnim.duration = 5.4
        locAnim.repeatCount = .infinity
        locAnim.timingFunction = CAMediaTimingFunction(name: .linear)
        locAnim.isRemovedOnCompletion = false

        let opAnim = CAKeyframeAnimation(keyPath: "opacity")
        opAnim.values = [0.0, 0.78, 0.85, 0.78, 0.0]
        opAnim.keyTimes = [0.0, 0.13, 0.5, 0.87, 1.0]
        opAnim.duration = 5.4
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

/// Obsidian-celadon Weave Island 2.0 surface (`ADR-015`, `ADR-024`):
/// - Strictly preserves `#000000` solid collar across `0...safeAreaTop` on notched displays with a smooth
///   feathered collar transition into the body below.
/// - Supports three one-click personas (`obsidianGlass` / `pureObsidian` / `celadonLustre`) linked to
///   `SurfaceTranslucencyLevel`, `showsFiligree`, and all 9 `JadeMaterial` varieties.
/// - Mounts untinted macOS 26 `.glassEffect(.regular)` continuously while expanded (zero 120 ms glass pop-in,
///   never calls `Glass.regular.tint(...)` so `NSView.cacheDisplay` stays safe).
/// - Renders soft downward ambient elevation shadow + interactive `cursorSpecularX` jade rim tracking.
public struct IslandObsidianSurface: View, Animatable {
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
        self.goldRimPulseToken = goldRimPulseToken
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.accentColor = accentColor
        self.accentHighlightColor = accentHighlightColor
    }

    public nonisolated var animatableData: NotchIslandShape.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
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

        let safeCanvasHeight = max(canvasHeight, 1)
        let collarRatio = min(1, safeAreaTop / safeCanvasHeight)
        let featherEndRatio = min(1, (safeAreaTop + 14) / safeCanvasHeight)
        let gradientStops: [Gradient.Stop] = (safeAreaTop > 0 && shape.isNotchFused) ? [
            .init(color: .black, location: 0),
            .init(color: .black, location: collarRatio),
            .init(color: bodyTopColor, location: featherEndRatio),
            .init(color: bodyBottomColor, location: 1)
        ] : [
            .init(color: bodyTopColor, location: 0),
            .init(color: bodyBottomColor, location: 1)
        ]

        ZStack(alignment: .topLeading) {
            // Soft ambient downward elevation shadow below the notch collar (zero `.mask` offscreen pass).
            if showSheen && !flat && bodyBox.width > 0 && bodyBox.height > safeAreaTop + 8 {
                let collarTop = shape.isNotchFused ? (safeAreaTop + 4) : bodyBox.minY
                let shadowHeight = max(0, bodyBox.maxY - collarTop)
                if shadowHeight > 0 {
                    UnevenRoundedRectangle(
                        topLeadingRadius: shape.isNotchFused ? 0 : glassCorner,
                        bottomLeadingRadius: glassCorner,
                        bottomTrailingRadius: glassCorner,
                        topTrailingRadius: shape.isNotchFused ? 0 : glassCorner,
                        style: .continuous
                    )
                    .fill(Color.black.opacity(0.28))
                    .frame(width: bodyBox.width, height: shadowHeight)
                    .shadow(color: Color.black.opacity(0.34), radius: 13, x: 0, y: 7)
                    .offset(x: bodyBox.minX, y: collarTop)
                }
            }

            // Native macOS 26 untinted Liquid Glass framed strictly to the below-collar island body
            // (or notchless floating capsule) inside a `GlassEffectContainer` for topological morphing.
            // Never calls `.tint(...)` so `NSView.cacheDisplay` stays safe.
            if enableNativeGlass && bodyBox.width > 0 && bodyBox.height > 0 {
                let collarTop = shape.isNotchFused ? safeAreaTop : 0
                let glassHeight = max(0, bodyBox.maxY - collarTop)
                if glassHeight > 0 {
                    GlassEffectContainer(spacing: 12) {
                        Color.clear
                            .frame(width: bodyBox.width, height: glassHeight)
                            .glassEffect(
                                .regular,
                                in: UnevenRoundedRectangle(
                                    topLeadingRadius: shape.isNotchFused ? 0 : glassCorner,
                                    bottomLeadingRadius: glassCorner,
                                    bottomTrailingRadius: glassCorner,
                                    topTrailingRadius: shape.isNotchFused ? 0 : glassCorner,
                                    style: .continuous
                                )
                            )
                            .glassEffectID("weave.island.glassBody", in: glassMorphNamespace)
                    }
                    .opacity(surfaceStyle == .celadonLustre ? 0.88 : 0.84)
                    .offset(x: bodyBox.minX, y: shape.isNotchFused ? collarTop : bodyBox.minY)
                    .clipShape(shape)
                }
            }

            // Smoked obsidian-celadon optical body glaze + soft collar feathering.
            // Fast path (`ADR-015`): when dormant & notch-fused (`!showSheen && shape.isNotchFused`),
            // the entire surface is #000000 pure optical black — render directly as a GPU CAShapeLayer
            // instead of wrapping a LinearGradient Rectangle in `.clipShape(shape)` (which creates an
            // RBLayer SharedSurfaceGroup that synchronously blocks on CA::Context::synchronize per frame).
            if !showSheen && shape.isNotchFused {
                shape.fill(Color.black)
            } else if !showSheen {
                shape.fill(LinearGradient(stops: gradientStops, startPoint: .top, endPoint: .bottom))
            } else {
                Rectangle()
                    .fill(LinearGradient(stops: gradientStops, startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .bottom) {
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
                        }
                    }
                    .overlay {
                        // Subtle Fresnel jade inner glow for `.celadonLustre` (layered translucent strokes, zero offscreen `.blur`/`.mask`).
                        if !flat && surfaceStyle == .celadonLustre {
                            let collarFrac = shape.isNotchFused
                                ? min(0.95, max(0.0, (safeAreaTop + 2) / max(1, canvasHeight)))
                                : 0.0
                            let glowGradient = LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .clear, location: collarFrac),
                                    .init(color: accentHighlightColor.opacity(0.14), location: min(1, collarFrac + 0.06)),
                                    .init(color: accentHighlightColor.opacity(0.22), location: 1)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            ZStack {
                                shape.stroke(glowGradient, lineWidth: 7)
                                shape.stroke(glowGradient, lineWidth: 3)
                            }
                        }
                    }
                    .overlay(alignment: .bottom) {
                        // Delicate Eastern filigree hairline motif near bottom arc when `.celadonLustre` + `showsFiligree`.
                        if !flat && surfaceStyle == .celadonLustre && showsFiligree && bodyBox.height > safeAreaTop + 34 {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [.clear, accentHighlightColor.opacity(0.45), .clear],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: min(bodyBox.width * 0.46, 160), height: 1)
                                .offset(x: bodyBox.midX - min(bodyBox.width * 0.46, 160) / 2, y: -(canvasHeight - bodyBox.maxY) - 4)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        }
                    }
                    // Gradient dithering is never exact `#000000`; solid fill locks hardware notch collar (`ADR-015`).
                    .overlay(alignment: .top) {
                        if safeAreaTop > 0 && shape.isNotchFused {
                            Color.black.frame(height: safeAreaTop)
                        }
                    }
                    .clipShape(shape)
            }

            if showSheen {
                expandedJadeRimOverlay(flat: flat, bodyBox: bodyBox)
            } else if showDormantGoldRim {
                dormantGoldRimOverlay(flat: flat)
            }
        }
        .accessibilityHidden(true)
    }

    /// Optical jade rim with optional interactive pointer specular tracking (`青玉拂光`).
    @ViewBuilder
    private func expandedJadeRimOverlay(flat: Bool, bodyBox: CGRect) -> some View {
        let baseRimColors: [Color] = {
            switch surfaceStyle {
            case .obsidianGlass:
                [
                    Color.white.opacity(flat ? 0.22 : 0.14),
                    accentHighlightColor.opacity(flat ? 0.55 : 0.34),
                    accentColor.opacity(flat ? 0.65 : 0.50)
                ]
            case .pureObsidian:
                [
                    Color.white.opacity(0.10),
                    Color.white.opacity(0.16),
                    accentHighlightColor.opacity(0.24)
                ]
            case .celadonLustre:
                [
                    Color.white.opacity(0.20),
                    accentHighlightColor.opacity(0.55),
                    accentColor.opacity(0.72)
                ]
            }
        }()

        let collarFrac = shape.isNotchFused
            ? min(0.95, max(0.0, (safeAreaTop + 1) / max(1, canvasHeight)))
            : 0.0
        let rimStops: [Gradient.Stop] = {
            if collarFrac > 0.001 {
                let midFrac = collarFrac + (1.0 - collarFrac) * 0.5
                return [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: collarFrac),
                    .init(color: baseRimColors[0], location: min(1.0, collarFrac + 0.015)),
                    .init(color: baseRimColors[1], location: midFrac),
                    .init(color: baseRimColors[2], location: 1.0)
                ]
            }
            return [
                .init(color: baseRimColors[0], location: 0.0),
                .init(color: baseRimColors[1], location: 0.5),
                .init(color: baseRimColors[2], location: 1.0)
            ]
        }()

        ZStack(alignment: .topLeading) {
            shape
                .stroke(
                    LinearGradient(
                        stops: rimStops,
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: surfaceStyle == .pureObsidian ? 0.85 : 1.0
                )

            // Interactive specular glint gliding smoothly along the lower jade rim under the cursor.
            if !flat, !reduceMotion, let rawX = cursorSpecularX, bodyBox.width > 20 {
                let focus = min(0.95, max(0.05, Double(rawX)))
                let startLoc = max(0, focus - 0.20)
                let endLoc = min(1, focus + 0.20)
                shape
                    .stroke(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .clear, location: startLoc),
                                .init(color: accentHighlightColor.opacity(0.85), location: focus),
                                .init(color: .clear, location: endLoc),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: UnitPoint(x: bodyBox.minX / max(bodyBox.maxX, 1), y: 1),
                            endPoint: UnitPoint(x: 1, y: 1)
                        ),
                        lineWidth: 1.4
                    )
                    .mask(alignment: .top) {
                        Rectangle().padding(.top, shape.isNotchFused ? safeAreaTop + 2 : 0)
                    }
            }
        }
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
            let glowBleed: CGFloat = 6
            DormantGoldRimLayerView(
                shape: shape,
                ambientActive: goldRimAmbientActive,
                pulseToken: goldRimPulseToken,
                reduceMotion: reduceMotion,
                flat: flat,
                increasedContrast: contrast == .increased,
                rimPalette: rimPalette,
                accentColor: accentColor,
                accentHighlightColor: accentHighlightColor
            )
            .frame(width: rimFrameWidth + glowBleed * 2, height: rimFrameHeight + glowBleed, alignment: .topLeading)
            .offset(x: rimOffsetX - glowBleed, y: rimOffsetY)
            .allowsHitTesting(false)
        } else {
            let glowBleed: CGFloat = 6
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
                    .init(color: deepGoldTrail.opacity(0.34), location: leadLoc),
                    .init(color: luminousGold.opacity(0.42), location: shimmerPos),
                    .init(color: deepGoldTrail.opacity(0.30), location: trailLoc),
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
            let stoneGradient = LinearGradient(
                colors: [
                    Color(red: 0.136, green: 0.128, blue: 0.118),
                    Color(red: 0.090, green: 0.085, blue: 0.080)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            shape
                .fill(
                    stoneGradient
                        .shadow(.inner(color: Color(red: 0.985, green: 0.895, blue: 0.685).opacity(0.14), radius: 1.8, x: 0, y: 1.2))
                        .shadow(.inner(color: .black.opacity(0.55), radius: 2.8, x: 0, y: -1.6))
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color(red: 0.965, green: 0.875, blue: 0.665).opacity(0.20),
                                Color.white.opacity(0.05),
                                Color(red: 0.875, green: 0.720, blue: 0.420).opacity(0.13)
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
