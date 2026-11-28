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
                dormantGoldRimOverlay
            }
        }
        .accessibilityHidden(true)
    }

    /// Subtle 1 pt shimmering warm-gold silk thread framing the dormant Weave Island (`ADR-021`, `CLP-12`).
    /// Keeps the top `y = 0` notch hardware seam cleanly black while tracing the sides & bottom arc.
    @ViewBuilder
    private var dormantGoldRimOverlay: some View {
        let warmGold = Color(red: 223.0 / 255.0, green: 190.0 / 255.0, blue: 122.0 / 255.0)
        let amberGold = Color(red: 184.0 / 255.0, green: 139.0 / 255.0, blue: 66.0 / 255.0)
        let brightSilk = Color(red: 255.0 / 255.0, green: 240.0 / 255.0, blue: 196.0 / 255.0)
        let baseStroke = LinearGradient(
            colors: [
                amberGold.opacity(0.24),
                warmGold.opacity(0.46),
                amberGold.opacity(0.24)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        let shimmerPos = min(1.0, max(0.0, goldShimmerPhase))
        let glintIntensity = reduceMotion ? 0.0 : min(1.0, max(0.0, goldShimmerIntensity))

        ZStack {
            shape
                .stroke(baseStroke, lineWidth: 1.0)

            if glintIntensity > 0.01 {
                let startLoc = max(0.0, shimmerPos - 0.22)
                let endLoc = min(1.0, shimmerPos + 0.22)
                let shimmerGrad = LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .clear, location: startLoc),
                        .init(color: brightSilk.opacity(0.92 * glintIntensity), location: shimmerPos),
                        .init(color: warmGold.opacity(0.42 * glintIntensity), location: min(1.0, shimmerPos + 0.08)),
                        .init(color: .clear, location: endLoc),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                shape
                    .stroke(shimmerGrad, lineWidth: 1.35)
                    .shadow(color: warmGold.opacity(0.42 * glintIntensity), radius: 2.5, y: 0.5)
            }
        }
        .mask(alignment: .top) {
            Rectangle().padding(.top, shape.isNotchFused ? 1.5 : 0)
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
