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
}

/// Obsidian-celadon island surface preserving a strict `#000000` solid collar across `0...safeAreaTop`
/// and optional synchronous main-thread `SIG-01` ink bloom while `blur > 0.05`.
public struct IslandObsidianSurface: View, Animatable {
    public var shape: NotchIslandShape
    public var bloomAmount: CGFloat
    public let safeAreaTop: CGFloat
    public let canvasHeight: CGFloat
    public let showSheen: Bool
    public let reduceMotion: Bool
    public let reduceTransparency: Bool

    public init(
        shape: NotchIslandShape,
        bloomAmount: CGFloat,
        safeAreaTop: CGFloat,
        canvasHeight: CGFloat,
        showSheen: Bool,
        reduceMotion: Bool,
        reduceTransparency: Bool
    ) {
        self.shape = shape
        self.bloomAmount = bloomAmount
        self.safeAreaTop = safeAreaTop
        self.canvasHeight = canvasHeight
        self.showSheen = showSheen
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
    }

    public nonisolated var animatableData: NotchIslandShape.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    public var body: some View {
        let baseOpacity = reduceTransparency ? 1.0 : 0.91
        let obsidian = Color(red: 11.0 / 255.0, green: 23.0 / 255.0, blue: 20.0 / 255.0, opacity: baseOpacity)
        let obsidianDeep = Color(red: 7.0 / 255.0, green: 15.0 / 255.0, blue: 13.0 / 255.0, opacity: reduceTransparency ? 1.0 : 0.95)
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

        ZStack {
            Rectangle()
                .fill(LinearGradient(stops: gradientStops, startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottom) {
                    if showSheen && !reduceTransparency {
                        LinearGradient(
                            colors: [
                                WeaveColorToken.jadePrimary.color.opacity(0.09),
                                Color.clear
                            ],
                            startPoint: .bottom,
                            endPoint: .center
                        )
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
                                Color.white.opacity(0.10),
                                WeaveColorToken.jadePrimary.color.opacity(0.54)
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
            }
        }
        .accessibilityHidden(true)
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
