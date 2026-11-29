import AppKit
import QuartzCore
import SwiftUI

/// Unified silhouette for Weave Island (WEAVE_ISLAND_SPEC section 2.2).
/// Supports concave top-shoulder ears when fused with a display notch, and continuous pill rounding
/// when detached on external notchless monitors.
public struct NotchIslandShape: InsettableShape {
    public var midX: CGFloat
    public var width: CGFloat
    public var height: CGFloat
    public var earRadius: CGFloat
    public var bottomRadius: CGFloat
    public var isNotchFused: Bool
    public var insetAmount: CGFloat = 0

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

    public var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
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
        let flare = max(0, min(earRadius, body.height))

        var path = Path()
        path.move(to: CGPoint(x: minX - flare, y: 0))
        if flare > 0 {
            path.addQuadCurve(to: CGPoint(x: minX, y: flare), control: CGPoint(x: minX, y: 0))
        }
        path.addLine(to: CGPoint(x: minX, y: maxY - corner))
        path.addQuadCurve(to: CGPoint(x: minX + corner, y: maxY), control: CGPoint(x: minX, y: maxY))
        path.addLine(to: CGPoint(x: maxX - corner, y: maxY))
        path.addQuadCurve(to: CGPoint(x: maxX, y: maxY - corner), control: CGPoint(x: maxX, y: maxY))
        path.addLine(to: CGPoint(x: maxX, y: flare))
        if flare > 0 {
            path.addQuadCurve(to: CGPoint(x: maxX + flare, y: 0), control: CGPoint(x: maxX, y: 0))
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
            // Inset inside the capsule bounds so the 1.25 pt stroke + soft glow stay within y >= 0
            // without clipping at the top edge of `IslandPanel` in `detachedCapsule` mode.
            let insetBody = body.insetBy(dx: 0.75, dy: 0.75)
            guard insetBody.width > 0, insetBody.height > 0 else { return Path() }
            let corner = max(0, min(bottomRadius, min(insetBody.width, insetBody.height) / 2))
            return Path(roundedRect: insetBody, cornerRadius: corner, style: .continuous)
        }

        let minX = body.minX
        let maxX = body.maxX
        let maxY = body.maxY
        let corner = max(0, min(bottomRadius, body.height / 2, body.width / 2))
        let flare = max(0, min(earRadius, body.height))
        let startY = min(max(0, topClipY), maxY - corner)

        var path = Path()
        if flare > 0, startY < flare {
            // Parameter t along the top-left quadratic curve P0=(minX-flare,0), P1=(minX,0), P2=(minX,flare):
            // y(t) = flare * t^2 => t = sqrt(startY / flare)
            let t = sqrt(startY / flare)
            let oneMinusT = 1 - t
            let startX = oneMinusT * oneMinusT * (minX - flare) + 2 * oneMinusT * t * minX + t * t * minX
            let ctrlX = minX
            let ctrlY = t * flare
            path.move(to: CGPoint(x: startX, y: startY))
            path.addQuadCurve(to: CGPoint(x: minX, y: flare), control: CGPoint(x: ctrlX, y: ctrlY))
        } else {
            path.move(to: CGPoint(x: minX, y: startY))
        }

        path.addLine(to: CGPoint(x: minX, y: maxY - corner))
        path.addQuadCurve(to: CGPoint(x: minX + corner, y: maxY), control: CGPoint(x: minX, y: maxY))
        path.addLine(to: CGPoint(x: maxX - corner, y: maxY))
        path.addQuadCurve(to: CGPoint(x: maxX, y: maxY - corner), control: CGPoint(x: maxX, y: maxY))

        if flare > 0, startY < flare {
            let t = sqrt(startY / flare)
            let oneMinusT = 1 - t
            let endX = oneMinusT * oneMinusT * (maxX + flare) + 2 * oneMinusT * t * maxX + t * t * maxX
            let ctrlX = maxX
            let ctrlY = t * flare
            path.addLine(to: CGPoint(x: maxX, y: flare))
            path.addQuadCurve(to: CGPoint(x: endX, y: startY), control: CGPoint(x: ctrlX, y: ctrlY))
        } else {
            path.addLine(to: CGPoint(x: maxX, y: startY))
        }
        return path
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

    public init(
        shape: NotchIslandShape,
        ambientActive: Bool,
        pulseToken: UInt64,
        reduceMotion: Bool,
        flat: Bool,
        increasedContrast: Bool
    ) {
        self.shape = shape
        self.ambientActive = ambientActive
        self.pulseToken = pulseToken
        self.reduceMotion = reduceMotion
        self.flat = flat
        self.increasedContrast = increasedContrast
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
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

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

        let warmGold = NSColor(srgbRed: 232.0 / 255.0, green: 198.0 / 255.0, blue: 126.0 / 255.0, alpha: 1).cgColor
        let amberGold = NSColor(srgbRed: 196.0 / 255.0, green: 148.0 / 255.0, blue: 70.0 / 255.0, alpha: 1).cgColor
        let brightSilk = NSColor(srgbRed: 255.0 / 255.0, green: 244.0 / 255.0, blue: 204.0 / 255.0, alpha: 1).cgColor

        baseGlowLayer.fillColor = nil
        baseGlowLayer.strokeColor = warmGold.copy(alpha: 0.20)
        baseGlowLayer.lineWidth = 3.2
        baseGlowLayer.lineCap = .round
        baseGlowLayer.lineJoin = .round
        root.addSublayer(baseGlowLayer)

        baseMaskLayer.fillColor = nil
        baseMaskLayer.strokeColor = NSColor.white.cgColor
        baseMaskLayer.lineWidth = 1.25
        baseMaskLayer.lineCap = .round
        baseMaskLayer.lineJoin = .round

        baseGradientLayer.startPoint = CGPoint(x: 0, y: 0.5)
        baseGradientLayer.endPoint = CGPoint(x: 1, y: 0.5)
        baseGradientLayer.colors = [
            amberGold.copy(alpha: 0.42) as Any,
            warmGold.copy(alpha: 0.76) as Any,
            amberGold.copy(alpha: 0.42) as Any
        ]
        baseGradientLayer.mask = baseMaskLayer
        root.addSublayer(baseGradientLayer)

        configureShimmerPair(
            glowGradient: shimmerGlowGradientLayer,
            glowMask: shimmerGlowMaskLayer,
            coreGradient: shimmerGradientLayer,
            coreMask: shimmerMaskLayer,
            brightSilk: brightSilk,
            warmGold: warmGold,
            in: root
        )
        configureShimmerPair(
            glowGradient: pulseGlowGradientLayer,
            glowMask: pulseGlowMaskLayer,
            coreGradient: pulseGradientLayer,
            coreMask: pulseMaskLayer,
            brightSilk: brightSilk,
            warmGold: warmGold,
            in: root
        )
        syncContentsScale()
    }

    private func configureShimmerPair(
        glowGradient: CAGradientLayer,
        glowMask: CAShapeLayer,
        coreGradient: CAGradientLayer,
        coreMask: CAShapeLayer,
        brightSilk: CGColor,
        warmGold: CGColor,
        in root: CALayer
    ) {
        glowMask.fillColor = nil
        glowMask.strokeColor = NSColor.white.cgColor
        glowMask.lineWidth = 4.0
        glowMask.lineCap = .round
        glowMask.lineJoin = .round

        glowGradient.startPoint = CGPoint(x: 0, y: 0.5)
        glowGradient.endPoint = CGPoint(x: 1, y: 0.5)
        glowGradient.colors = [
            NSColor.clear.cgColor,
            brightSilk.copy(alpha: 0.36) as Any,
            warmGold.copy(alpha: 0.22) as Any,
            NSColor.clear.cgColor
        ]
        glowGradient.locations = [0.0, 0.1, 0.2, 0.3]
        glowGradient.opacity = 0
        glowGradient.mask = glowMask
        root.addSublayer(glowGradient)

        coreMask.fillColor = nil
        coreMask.strokeColor = NSColor.white.cgColor
        coreMask.lineWidth = 1.8
        coreMask.lineCap = .round
        coreMask.lineJoin = .round

        coreGradient.startPoint = CGPoint(x: 0, y: 0.5)
        coreGradient.endPoint = CGPoint(x: 1, y: 0.5)
        coreGradient.colors = [
            NSColor.clear.cgColor,
            brightSilk.copy(alpha: 0.98) as Any,
            warmGold.copy(alpha: 0.62) as Any,
            NSColor.clear.cgColor
        ]
        coreGradient.locations = [0.0, 0.1, 0.2, 0.3]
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
        let geomKey = "\(rimShape.width)-\(rimShape.height)-\(rimShape.earRadius)-\(rimShape.bottomRadius)-\(rimShape.isNotchFused)-\(flat)-\(increasedContrast)"
        if geomKey != cachedGeometryKey {
            cachedGeometryKey = geomKey
            let cgPath = localShape.openRimPath(topClipY: 1.5).cgPath
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            baseGlowLayer.frame = layerBounds
            baseGlowLayer.path = cgPath
            baseGlowLayer.isHidden = flat

            baseGradientLayer.frame = layerBounds
            baseMaskLayer.frame = layerBounds
            baseMaskLayer.path = cgPath
            baseMaskLayer.lineWidth = (flat && increasedContrast) ? 1.5 : 1.25

            let warmGold = NSColor(srgbRed: 232.0 / 255.0, green: 198.0 / 255.0, blue: 126.0 / 255.0, alpha: 1).cgColor
            let amberGold = NSColor(srgbRed: 196.0 / 255.0, green: 148.0 / 255.0, blue: 70.0 / 255.0, alpha: 1).cgColor
            let brightSilk = NSColor(srgbRed: 255.0 / 255.0, green: 244.0 / 255.0, blue: 204.0 / 255.0, alpha: 1).cgColor
            if flat {
                let solid = increasedContrast ? brightSilk : warmGold
                baseGradientLayer.colors = [solid, solid, solid]
            } else {
                baseGradientLayer.colors = [
                    amberGold.copy(alpha: 0.42) as Any,
                    warmGold.copy(alpha: 0.76) as Any,
                    amberGold.copy(alpha: 0.42) as Any
                ]
            }

            for (glowGrad, glowMask, coreGrad, coreMask) in [
                (shimmerGlowGradientLayer, shimmerGlowMaskLayer, shimmerGradientLayer, shimmerMaskLayer),
                (pulseGlowGradientLayer, pulseGlowMaskLayer, pulseGradientLayer, pulseMaskLayer)
            ] {
                glowGrad.frame = layerBounds
                glowGrad.isHidden = flat
                glowMask.frame = layerBounds
                glowMask.path = cgPath

                coreGrad.frame = layerBounds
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
            // Seed baseline without replaying an already-consumed historical pulse when returning to `.dormant`.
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
        locAnim.fromValue = [-0.28, -0.04, 0.04, 0.24]
        locAnim.toValue = [0.76, 1.00, 1.08, 1.28]
        locAnim.duration = 5.4
        locAnim.repeatCount = .infinity
        locAnim.timingFunction = CAMediaTimingFunction(name: .linear)
        locAnim.isRemovedOnCompletion = false

        let opAnim = CAKeyframeAnimation(keyPath: "opacity")
        opAnim.values = [0.0, 0.55, 0.0]
        opAnim.keyTimes = [0.0, 0.5, 1.0]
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
        locAnim.fromValue = [-0.28, -0.04, 0.04, 0.24]
        locAnim.toValue = [0.76, 1.00, 1.08, 1.28]
        locAnim.duration = 1.2
        locAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        let opAnim = CAKeyframeAnimation(keyPath: "opacity")
        opAnim.values = [0.0, 1.0, 0.0]
        opAnim.keyTimes = [0.0, 0.5, 1.0]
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

/// Obsidian-celadon island surface preserving a strict `#000000` solid collar across `0...safeAreaTop`,
/// optional native macOS 26 untinted Liquid Glass below the collar (never `Glass.regular.tint(...)`
/// so `NSView.cacheDisplay` stays safe), `JadeMaterial` accent sheen/rim tinting, and optional
/// synchronous main-thread `SIG-01` ink bloom while `blur > 0.05`.
public struct IslandObsidianSurface: View, Animatable {
    public var shape: NotchIslandShape
    public var bloomAmount: CGFloat
    public let safeAreaTop: CGFloat
    public let canvasHeight: CGFloat
    public let showSheen: Bool
    public let showDormantGoldRim: Bool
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

    public init(
        shape: NotchIslandShape,
        bloomAmount: CGFloat,
        safeAreaTop: CGFloat,
        canvasHeight: CGFloat,
        showSheen: Bool,
        showDormantGoldRim: Bool = false,
        goldShimmerPhase: Double = 0,
        goldShimmerIntensity: Double = 0,
        useGPUAmbientGoldRim: Bool = false,
        goldRimAmbientActive: Bool = false,
        goldRimPulseToken: UInt64 = 0,
        reduceMotion: Bool,
        reduceTransparency: Bool,
        accentColor: Color = WeaveColorToken.jadePrimary.color,
        accentHighlightColor: Color = WeaveColorToken.jadeHover.color
    ) {
        self.shape = shape
        self.bloomAmount = bloomAmount
        self.safeAreaTop = safeAreaTop
        self.canvasHeight = canvasHeight
        self.showSheen = showSheen
        self.showDormantGoldRim = showDormantGoldRim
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

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        let blur = max(0, InkBloomSpec.maxBlurRadius * min(max(bloomAmount, 0), 1))
        let isInkBlooming = InkBloomSpec.shouldRenderCanvas(blurRadius: blur, reduceMotion: reduceMotion)
        let enableNativeGlass = showSheen && !flat && !isInkBlooming

        let baseOpacity = flat ? 1.0 : (enableNativeGlass ? 0.84 : 0.91)
        let deepOpacity = flat ? 1.0 : (enableNativeGlass ? 0.90 : 0.95)
        let obsidian = Color(red: 11.0 / 255.0, green: 23.0 / 255.0, blue: 20.0 / 255.0, opacity: baseOpacity)
        let obsidianDeep = Color(red: 7.0 / 255.0, green: 15.0 / 255.0, blue: 13.0 / 255.0, opacity: deepOpacity)
        let safeCanvasHeight = max(canvasHeight, 1)
        let gradientStops: [Gradient.Stop] = safeAreaTop > 0 ? [
            .init(color: .black, location: 0),
            .init(color: .black, location: min(1, safeAreaTop / safeCanvasHeight)),
            .init(color: obsidian, location: min(1, (safeAreaTop + 26) / safeCanvasHeight)),
            .init(color: obsidianDeep, location: 1)
        ] : [
            .init(color: obsidian, location: 0),
            .init(color: obsidianDeep, location: 1)
        ]

        let bodyBox = shape.bodyRect
        let glassCorner = shape.isNotchFused ? shape.bottomRadius : min(shape.bottomRadius, min(bodyBox.width, bodyBox.height) / 2)

        ZStack(alignment: .topLeading) {
            // Native macOS 26 untinted Liquid Glass strictly framed to the island body rect & clipped to `shape`
            // so the glass refraction never bleeds across transparent margins of the fixed panel canvas.
            // Untinted `.glassEffect(.regular, in: ...)` avoids macOS 27.2.1 `cacheDisplay` zeroing.
            if enableNativeGlass && bodyBox.width > 0 && bodyBox.height > 0 {
                let collarTop = shape.isNotchFused ? safeAreaTop : 0
                let glassHeight = max(0, bodyBox.maxY - collarTop)
                if glassHeight > 0 {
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
                        .opacity(0.68)
                        .offset(x: bodyBox.minX, y: shape.isNotchFused ? collarTop : bodyBox.minY)
                        .clipShape(shape)
                }
            }

            Rectangle()
                .fill(LinearGradient(stops: gradientStops, startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottom) {
                    if showSheen && !flat {
                        LinearGradient(
                            colors: [
                                accentColor.opacity(0.11),
                                Color.clear
                            ],
                            startPoint: .bottom,
                            endPoint: .center
                        )
                    }
                }
                .overlay(alignment: .top) {
                    if showSheen && !flat {
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.05),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 16)
                        .padding(.top, shape.isNotchFused ? safeAreaTop : 0)
                    }
                }
                // Gradient dithering is never pure #000000; solid fill locks the notch collar (ADR-015).
                .overlay(alignment: .top) {
                    if safeAreaTop > 0 && shape.isNotchFused {
                        Color.black.frame(height: safeAreaTop)
                    }
                }
                .mask { inkMask }

            if showSheen {
                shape
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.12),
                                accentHighlightColor.opacity(0.38),
                                accentColor.opacity(0.56)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                    .mask(alignment: .top) {
                        Rectangle().padding(.top, shape.isNotchFused ? safeAreaTop + 1 : 0)
                    }
                    .opacity(Double(1 - min(max(bloomAmount, 0), 1)))
            } else if showDormantGoldRim {
                dormantGoldRimOverlay(flat: flat)
            }
        }
        .accessibilityHidden(true)
    }

    /// Subtle shimmering warm-gold silk thread framing the dormant Weave Island (`ADR-021`, `CLP-12`).
    /// Keeps the top `y = 0` notch hardware seam strictly black while tracing an outward halo around
    /// the sides & bottom arc so the 1.25 pt thread clears the opaque camera bezel on notched displays,
    /// and constrains the shimmer gradient strictly to the silhouette's local bounding box (not the 588 pt canvas).
    @ViewBuilder
    private func dormantGoldRimOverlay(flat: Bool) -> some View {
        let warmGold = Color(red: 232.0 / 255.0, green: 198.0 / 255.0, blue: 126.0 / 255.0)
        let amberGold = Color(red: 196.0 / 255.0, green: 148.0 / 255.0, blue: 70.0 / 255.0)
        let brightSilk = Color(red: 255.0 / 255.0, green: 244.0 / 255.0, blue: 204.0 / 255.0)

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
                increasedContrast: contrast == .increased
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
                colors: [
                    amberGold.opacity(0.42),
                    warmGold.opacity(0.76),
                    amberGold.opacity(0.42)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            let shimmerPos = min(1.0, max(0.0, goldShimmerPhase))
            let glintIntensity = reduceMotion ? 0.0 : min(1.0, max(0.0, goldShimmerIntensity))
            let startLoc = max(0.0, shimmerPos - 0.24)
            let trailLoc = min(1.0, shimmerPos + 0.08)
            let endLoc = min(1.0, shimmerPos + 0.24)
            let shimmerGrad = LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: startLoc),
                    .init(color: brightSilk.opacity(0.98), location: shimmerPos),
                    .init(color: warmGold.opacity(0.62), location: trailLoc),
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
                            contrast == .increased ? brightSilk : warmGold,
                            style: StrokeStyle(lineWidth: contrast == .increased ? 1.5 : 1.25, lineCap: .round, lineJoin: .round)
                        )
                } else {
                    openPath
                        .stroke(
                            warmGold.opacity(0.20),
                            style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
                        )
                    openPath
                        .stroke(
                            baseStroke,
                            style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round)
                        )
                }

                if !flat {
                    openPath
                        .stroke(
                            shimmerGrad,
                            style: StrokeStyle(lineWidth: 4.0, lineCap: .round, lineJoin: .round)
                        )
                        .opacity(glintIntensity * 0.36)
                }
                openPath
                    .stroke(
                        shimmerGrad,
                        style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                    )
                    .opacity(glintIntensity)
            }
            .frame(width: rimFrameWidth + glowBleed * 2, height: rimFrameHeight + glowBleed, alignment: .topLeading)
            .offset(x: rimOffsetX - glowBleed, y: rimOffsetY)
        }
    }

    @ViewBuilder
    private var inkMask: some View {
        let blur = max(0, InkBloomSpec.maxBlurRadius * min(max(bloomAmount, 0), 1))
        if InkBloomSpec.shouldRenderCanvas(blurRadius: blur, reduceMotion: reduceMotion) {
            // Strictly synchronous main-thread Canvas; `rendersAsynchronously: true` is unsafe in SwiftUI.
            Canvas(rendersAsynchronously: false) { context, size in
                let outline = shape.path(in: CGRect(origin: .zero, size: size))
                let topProtect = shape.isNotchFused ? safeAreaTop : 0
                let guardBand = topProtect > 0 ? blur : 0

                var wet = context
                wet.clip(to: Path(CGRect(x: 0, y: topProtect, width: size.width, height: max(0, size.height - topProtect))))
                wet.drawLayer { layer in
                    layer.addFilter(.alphaThreshold(min: Double(0.5 - 0.3 * min(max(bloomAmount, 0), 1)), color: .black))
                    layer.addFilter(.blur(radius: blur))
                    layer.drawLayer { ink in
                        ink.clip(
                            to: Path(
                                CGRect(
                                    x: 0,
                                    y: topProtect + guardBand,
                                    width: size.width,
                                    height: max(0, size.height - topProtect - guardBand)
                                )
                            )
                        )
                        ink.fill(outline, with: .color(.black))
                    }
                }
                context.fill(outline, with: .color(.black))
            }
            .transition(.identity)
        } else {
            shape.fill(.black).transition(.identity)
        }
    }
}
