#if DEBUG || WEAVE_DEV_UI
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Song-dynasty quatrefoil begonia window lattice shape (`海棠花窗纹`).
/// Conforms to `InsettableShape` so it can be passed directly to `.weaveGlassSurface(in: BegoniaWindowShape())`.
public struct BegoniaWindowShape: InsettableShape, Sendable {
    private var insetAmount: CGFloat = 0
    private let notchFactor: CGFloat

    public init(notchFactor: CGFloat = 0.20) {
        self.notchFactor = min(max(notchFactor, 0.10), 0.30)
    }

    public func inset(by amount: CGFloat) -> BegoniaWindowShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 4, r.height > 4 else {
            return Path(roundedRect: r, cornerRadius: 4)
        }
        let c = min(r.width, r.height) * notchFactor
        let step = c * 0.42
        var path = Path()

        // Top edge (left -> right)
        path.move(to: CGPoint(x: r.minX + c, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))

        // Top-right inward-stepped begonia cusp
        path.addQuadCurve(
            to: CGPoint(x: r.maxX - step, y: r.minY + step),
            control: CGPoint(x: r.maxX - c, y: r.minY + step)
        )
        path.addQuadCurve(
            to: CGPoint(x: r.maxX, y: r.minY + c),
            control: CGPoint(x: r.maxX - step, y: r.minY + c)
        )

        // Right edge
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))

        // Bottom-right cusp
        path.addQuadCurve(
            to: CGPoint(x: r.maxX - step, y: r.maxY - step),
            control: CGPoint(x: r.maxX - step, y: r.maxY - c)
        )
        path.addQuadCurve(
            to: CGPoint(x: r.maxX - c, y: r.maxY),
            control: CGPoint(x: r.maxX - c, y: r.maxY - step)
        )

        // Bottom edge
        path.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))

        // Bottom-left cusp
        path.addQuadCurve(
            to: CGPoint(x: r.minX + step, y: r.maxY - step),
            control: CGPoint(x: r.minX + c, y: r.maxY - step)
        )
        path.addQuadCurve(
            to: CGPoint(x: r.minX, y: r.maxY - c),
            control: CGPoint(x: r.minX + step, y: r.maxY - c)
        )

        // Left edge
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + c))

        // Top-left cusp
        path.addQuadCurve(
            to: CGPoint(x: r.minX + step, y: r.minY + step),
            control: CGPoint(x: r.minX + step, y: r.minY + c)
        )
        path.addQuadCurve(
            to: CGPoint(x: r.minX + c, y: r.minY),
            control: CGPoint(x: r.minX + c, y: r.minY + step)
        )

        path.closeSubpath()
        return path
    }
}

/// Liquid Glass begonia medallion (`海棠液态玻璃徽章`) framing an icon or brand emblem.
public struct BegoniaMedallion<Content: View>: View {
    private let size: CGFloat
    private let tinted: Bool
    private let content: Content

    public init(
        size: CGFloat = 56,
        tinted: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.size = size
        self.tinted = tinted
        self.content = content()
    }

    public var body: some View {
        let shape = BegoniaWindowShape()
        content
            .frame(width: size, height: size)
            .weaveGlassSurface(in: shape, tinted: tinted, interactive: false)
            .overlay(
                shape.strokeBorder(JadePalette.ink.opacity(0.12), lineWidth: 0.75)
            )
    }
}

/// Song-dynasty scholar's frame corner brackets (`宋式玉线攒边回纹折角`).
/// Draws subtle `1pt` geometric corner returns at all 4 corners without interfering with content readability.
public struct JadeCornerFrame: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let armLength: CGFloat
    private let inset: CGFloat
    private let opacity: Double

    public init(armLength: CGFloat = 16, inset: CGFloat = 10, opacity: Double = 0.16) {
        self.armLength = armLength
        self.inset = inset
        self.opacity = opacity
    }

    public var body: some View {
        Canvas { context, size in
            guard size.width > (inset + armLength) * 2,
                  size.height > (inset + armLength) * 2 else { return }
            let strokeColor = JadePalette.ink.opacity(reduceTransparency ? opacity * 0.7 : opacity)
            let style = StrokeStyle(lineWidth: 1.0, lineCap: .square, lineJoin: .miter)
            let step: CGFloat = 4.5

            let corners: [(CGPoint, CGFloat, CGFloat)] = [
                (CGPoint(x: inset, y: inset), 1, 1),
                (CGPoint(x: size.width - inset, y: inset), -1, 1),
                (CGPoint(x: inset, y: size.height - inset), 1, -1),
                (CGPoint(x: size.width - inset, y: size.height - inset), -1, -1)
            ]

            for (origin, dx, dy) in corners {
                var outer = Path()
                outer.move(to: CGPoint(x: origin.x + dx * armLength, y: origin.y))
                outer.addLine(to: origin)
                outer.addLine(to: CGPoint(x: origin.x, y: origin.y + dy * armLength))
                context.stroke(outer, with: .color(strokeColor), style: style)

                // Stepped inner return (`回纹折钩`)
                var inner = Path()
                inner.move(to: CGPoint(x: origin.x + dx * (step * 2.1), y: origin.y + dy * step))
                inner.addLine(to: CGPoint(x: origin.x + dx * step, y: origin.y + dy * step))
                inner.addLine(to: CGPoint(x: origin.x + dx * step, y: origin.y + dy * (step * 2.1)))
                context.stroke(inner, with: .color(strokeColor.opacity(0.75)), style: style)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Traditional endless-weave lozenge divider (`如意盘长结细线分隔`).
/// Echoes "织枢" (WeavePivot) with a central geometric weave knot flanked by subtle hairlines.
public struct RuyiKnotDivider: View {
    private let knotSize: CGFloat

    public init(knotSize: CGFloat = 8) {
        self.knotSize = knotSize
    }

    public var body: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [JadePalette.ink.opacity(0.02), JadePalette.ink.opacity(0.11)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.75)

            Canvas { context, size in
                let midX = size.width / 2
                let midY = size.height / 2
                let r = min(size.width, size.height) * 0.44
                var diamond = Path()
                diamond.move(to: CGPoint(x: midX, y: midY - r))
                diamond.addLine(to: CGPoint(x: midX + r, y: midY))
                diamond.addLine(to: CGPoint(x: midX, y: midY + r))
                diamond.addLine(to: CGPoint(x: midX - r, y: midY))
                diamond.closeSubpath()
                context.stroke(diamond, with: .color(JadePalette.ink.opacity(0.24)), lineWidth: 0.9)

                let inner = r * 0.45
                let dotRect = CGRect(x: midX - inner / 2, y: midY - inner / 2, width: inner, height: inner)
                context.fill(Path(ellipseIn: dotRect), with: .color(JadePalette.ink.opacity(0.22)))
            }
            .frame(width: knotSize + 4, height: knotSize + 4)

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [JadePalette.ink.opacity(0.11), JadePalette.ink.opacity(0.02)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.75)
        }
        .frame(height: knotSize + 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Miniature carved vermilion maker's seal (`朱砂闲章`, DESIGN_SYSTEM.md `color.accent.seal`).
/// Reserved strictly as a single restrained cultural stamp (never used for error states or body text).
public struct CinnabarSealBadge: View {
    private let character: String
    private let size: CGFloat

    public init(_ character: String = "枢", size: CGFloat = 18) {
        self.character = character
        self.size = size
    }

    public var body: some View {
        let sealColor = WeaveColorToken.accentSeal.color
        let shape = RoundedRectangle(cornerRadius: 3.5, style: .continuous)
        Text(character)
            .font(.system(size: size * 0.56, weight: .bold, design: .serif))
            .foregroundStyle(sealColor)
            .frame(width: size, height: size)
            .background(sealColor.opacity(0.08), in: shape)
            .overlay(
                shape.strokeBorder(sealColor.opacity(0.68), lineWidth: 1)
            )
            .accessibilityHidden(true)
    }
}

/// Ambient celadon-glaze & subtle water-ring backdrop (`天青釉水波底衬`) behind floating Liquid Glass panes.
/// Gives macOS 26 `.glassEffect()` genuine optical depth to refract without intruding on reading surfaces.
public struct CeladonAmbientBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    public init() {}

    public var body: some View {
        let plainMode = reduceTransparency || colorSchemeContrast == .increased
        ZStack {
            WeaveColorToken.surfaceCanvas.color

            if !plainMode {
                RadialGradient(
                    colors: [
                        WeaveColorToken.jadePrimary.color.opacity(colorScheme == .dark ? 0.13 : 0.14),
                        Color.clear
                    ],
                    center: .topLeading,
                    startRadius: 20,
                    endRadius: 520
                )

                RadialGradient(
                    colors: [
                        WeaveColorToken.surfacePanelSubtle.color.opacity(colorScheme == .dark ? 0.36 : 0.75),
                        Color.clear
                    ],
                    center: .bottomTrailing,
                    startRadius: 40,
                    endRadius: 620
                )

                // Whisper-subtle traditional concentric water rings (`曲水环纹`)
                Canvas { context, size in
                    let stroke = JadePalette.ink.opacity(colorScheme == .dark ? 0.035 : 0.03)
                    let center = CGPoint(x: size.width * 0.86, y: size.height * 0.14)
                    for idx in 1...4 {
                        let radius = CGFloat(idx) * 58
                        let rect = CGRect(
                            x: center.x - radius,
                            y: center.y - radius,
                            width: radius * 2,
                            height: radius * 2
                        )
                        context.stroke(Path(ellipseIn: rect), with: .color(stroke), lineWidth: 0.75)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
