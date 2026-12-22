import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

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
    var glazeUpperMeltColor: Color? = nil
    let glazeMidColor: Color
    let glazeBottomColor: Color
    let sheenBottomColor: Color
    let sheenMidColor: Color
    var sheenHeightFraction: CGFloat = 0.50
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
            glazeUpperMeltColor: glazeUpperMeltColor ?? glazeMidColor,
            glazeMidColor: glazeMidColor,
            glazeBottomColor: glazeBottomColor,
            sheenBottomColor: sheenBottomColor,
            sheenMidColor: sheenMidColor,
            sheenHeightFraction: sheenHeightFraction,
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
    let glazeUpperMeltColor: Color
    let glazeMidColor: Color
    let glazeBottomColor: Color
    let sheenBottomColor: Color
    let sheenMidColor: Color
    let sheenHeightFraction: CGFloat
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
            glazeUpperMeltColor: glazeUpperMeltColor,
            glazeMidColor: glazeMidColor,
            glazeBottomColor: glazeBottomColor,
            sheenBottomColor: sheenBottomColor,
            sheenMidColor: sheenMidColor,
            sheenHeightFraction: sheenHeightFraction,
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
            glazeUpperMeltColor: glazeUpperMeltColor,
            glazeMidColor: glazeMidColor,
            glazeBottomColor: glazeBottomColor,
            sheenBottomColor: sheenBottomColor,
            sheenMidColor: sheenMidColor,
            sheenHeightFraction: sheenHeightFraction,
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
    private var lastSheenHeightFraction: CGFloat = -1
    private var lastGlazeTopColor: Color?
    private var lastGlazeUpperMeltColor: Color?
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
        bodyLayer.locations = [0.0, 0.14, 0.28, 0.58, 1.0]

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
        glazeUpperMeltColor: Color,
        glazeMidColor: Color,
        glazeBottomColor: Color,
        sheenBottomColor: Color,
        sheenMidColor: Color,
        sheenHeightFraction: CGFloat,
        celadonBorderColor: Color?,
        fallbackRimColor: Color?,
        fallbackRimWidth: CGFloat
    ) {
        let w = max(0, width)
        let h = max(0, height)
        let rect = CGRect(x: midX - w * 0.5, y: minY, width: w, height: h)
        let clampedCorner = min(max(0, cornerRadius), min(w, h) * 0.5)
        let clampedOpacity = min(1, max(0, sheenOpacity))
        let clampedSheenFrac = min(0.85, max(0.25, sheenHeightFraction))

        let geomChanged = rect != lastRect
            || abs(clampedCorner - lastCornerRadius) >= 0.05
            || abs(collarHoldHeight - lastCollarHoldHeight) >= 0.2
            || abs(minimumBlackHoldFraction - lastMinBlackHold) >= 0.005
            || abs(clampedSheenFrac - lastSheenHeightFraction) >= 0.005
        let opacityChanged = abs(clampedOpacity - lastSheenOpacity) >= 0.005
        let colorsChanged = glazeTopColor != lastGlazeTopColor
            || glazeUpperMeltColor != lastGlazeUpperMeltColor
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
            lastGlazeUpperMeltColor = glazeUpperMeltColor
            lastGlazeMidColor = glazeMidColor
            lastGlazeBottomColor = glazeBottomColor
            lastSheenBottomColor = sheenBottomColor
            lastSheenMidColor = sheenMidColor
            lastCeladonBorderColor = celadonBorderColor
            lastFallbackRimColor = fallbackRimColor
            lastFallbackRimWidth = fallbackRimWidth

            let topCG = NSColor(glazeTopColor).usingColorSpace(.sRGB)?.cgColor ?? NSColor.black.cgColor
            let upperCG = NSColor(glazeUpperMeltColor).usingColorSpace(.sRGB)?.cgColor ?? topCG
            let midCG = NSColor(glazeMidColor).usingColorSpace(.sRGB)?.cgColor ?? NSColor.black.cgColor
            let botCG = NSColor(glazeBottomColor).usingColorSpace(.sRGB)?.cgColor ?? NSColor.black.cgColor
            bodyLayer.colors = [topCG, topCG, upperCG, midCG, botCG]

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
            lastSheenHeightFraction = clampedSheenFrac
            bodyLayer.isHidden = w < 0.5 || h < 0.5
            bodyLayer.frame = rect
            bodyLayer.cornerRadius = clampedCorner

            let collarFraction = h > 1
                ? min(0.46, max(minimumBlackHoldFraction, collarHoldHeight / h))
                : 0.0
            let upperMeltFraction = min(0.62, max(collarFraction + 0.14, 0.28))
            let midFraction = min(0.84, max(upperMeltFraction + 0.18, 0.58))
            bodyLayer.locations = [
                NSNumber(value: 0.0),
                NSNumber(value: Double(collarFraction)),
                NSNumber(value: Double(upperMeltFraction)),
                NSNumber(value: Double(midFraction)),
                NSNumber(value: 1.0)
            ]

            let localBounds = CGRect(origin: .zero, size: rect.size)
            let sheenHeight = h * clampedSheenFrac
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

