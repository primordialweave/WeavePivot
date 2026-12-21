import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - 1. CNC Chamfered Chassis Shape (`支持 45° 表冠斜切`)

public struct JadeInstrumentChamferShape: InsettableShape {
    public let cornerRadius: CGFloat
    public let chamferTopRight: CGFloat
    public var insetAmount: CGFloat = 0

    public init(cornerRadius: CGFloat, chamferTopRight: CGFloat = 0, insetAmount: CGFloat = 0) {
        self.cornerRadius = cornerRadius
        self.chamferTopRight = chamferTopRight
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> JadeInstrumentChamferShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 4, r.height > 4 else { return Path(r) }
        let cr = min(cornerRadius, min(r.width, r.height) * 0.45)
        let ch = max(0, min(chamferTopRight - insetAmount * 0.4, min(r.width, r.height) * 0.35))
        guard ch > 2 else {
            return Path(roundedRect: r, cornerRadius: cr, style: cr >= 28 ? .circular : .continuous)
        }

        var p = Path()
        p.move(to: CGPoint(x: r.minX + cr, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - ch, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + ch))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cr))
        p.addArc(center: CGPoint(x: r.maxX - cr, y: r.maxY - cr), radius: cr, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + cr, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX + cr, y: r.maxY - cr), radius: cr, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + cr))
        p.addArc(center: CGPoint(x: r.minX + cr, y: r.minY + cr), radius: cr, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

// MARK: - 2. Obsidian Gold Watchmaker Chassis (`织岛 Bento & 独立舱统一玄曜外壳`)

/// Canonical bead-blasted anodized obsidian chassis with champagne-gold chamfer rim, optional 45° CNC crown bevel,
/// optional double-gold stadium compartment rim, and countersunk corner screws (`0%` idle CPU, zero `.shadow(.inner)`).
public struct JadeInstrumentObsidianShell: View {
    public let palette: JadeInstrumentPalette
    public let cornerRadius: CGFloat
    public let chamferTopRight: CGFloat
    public let showsCornerScrews: Bool
    public let doubleGoldRim: Bool
    public let grainSeed: UInt64

    public init(
        palette: JadeInstrumentPalette,
        cornerRadius: CGFloat = 20,
        chamferTopRight: CGFloat = 0,
        showsCornerScrews: Bool = true,
        doubleGoldRim: Bool = false,
        grainSeed: UInt64 = 0x5765_6176_6550
    ) {
        self.palette = palette
        self.cornerRadius = cornerRadius
        self.chamferTopRight = chamferTopRight
        self.showsCornerScrews = showsCornerScrews
        self.doubleGoldRim = doubleGoldRim
        self.grainSeed = grainSeed
    }

    public var body: some View {
        let outerShape = JadeInstrumentChamferShape(cornerRadius: cornerRadius, chamferTopRight: chamferTopRight)
        let innerShape = JadeInstrumentChamferShape(
            cornerRadius: max(2, cornerRadius - (doubleGoldRim ? 4.0 : 2.6)),
            chamferTopRight: chamferTopRight > 0 ? max(0, chamferTopRight - 2.6) : 0
        )

        ZStack {
            outerShape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: palette.shellTop, location: 0.00),
                            .init(color: palette.shellMid, location: 0.48),
                            .init(color: palette.shellBottom, location: 1.00)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            if !palette.reduceTransparency {
                outerShape
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.068), location: 0.00),
                                .init(color: Color.white.opacity(0.016), location: 0.42),
                                .init(color: Color.white.opacity(0.0), location: 0.85)
                            ],
                            center: UnitPoint(x: 0.26, y: 0.14),
                            startRadius: 4,
                            endRadius: 260
                        )
                    )

                Canvas { ctx, sz in
                    var hairlines = Path()
                    var y: CGFloat = 3.0
                    while y < sz.height - 3 {
                        hairlines.move(to: CGPoint(x: 4, y: y))
                        hairlines.addLine(to: CGPoint(x: sz.width - 4, y: y))
                        y += 3.5
                    }
                    ctx.stroke(hairlines, with: .color(Color.white.opacity(0.013)), lineWidth: 0.5)

                    var seed = grainSeed
                    for _ in 0..<150 {
                        seed = seed &* 6364136223846793005 &+ 1442695040888963407
                        let rx = CGFloat((seed >> 16) & 0xFFFF) / 65535.0
                        seed = seed &* 6364136223846793005 &+ 1442695040888963407
                        let ry = CGFloat((seed >> 16) & 0xFFFF) / 65535.0
                        let bright = (seed & 1) == 0
                        ctx.fill(
                            Path(CGRect(x: rx * sz.width, y: ry * sz.height, width: 0.9, height: 0.9)),
                            with: .color(bright ? Color.white.opacity(0.024) : Color.black.opacity(0.048))
                        )
                    }
                }
                .clipShape(outerShape)
            }

            outerShape
                .strokeBorder(palette.conicGoldGradient, lineWidth: doubleGoldRim ? 1.95 : 1.55)
                .opacity(doubleGoldRim ? 0.96 : 0.90)

            outerShape
                .strokeBorder(
                    LinearGradient(
                        colors: [palette.goldCream.opacity(0.72), palette.goldCream.opacity(0.0), palette.goldLight.opacity(0.0), palette.goldLight.opacity(0.32)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.72
                )

            innerShape
                .strokeBorder(Color.black.opacity(0.88), lineWidth: doubleGoldRim ? 2.4 : 1.5)
                .padding(doubleGoldRim ? 2.0 : 1.55)

            innerShape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            palette.goldCream.opacity(doubleGoldRim ? 0.72 : 0.30),
                            palette.goldMid.opacity(doubleGoldRim ? 0.52 : 0.20),
                            palette.goldLight.opacity(doubleGoldRim ? 0.58 : 0.24)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: doubleGoldRim ? 0.90 : 0.58
                )
                .padding(doubleGoldRim ? 4.3 : 2.9)

            if showsCornerScrews {
                VStack {
                    HStack {
                        JadeInstrumentScrew(palette: palette, diameter: 4.8, slotAngle: -32)
                        Spacer(minLength: 0)
                        if chamferTopRight < 4 {
                            JadeInstrumentScrew(palette: palette, diameter: 4.8, slotAngle: 42)
                        }
                    }
                    Spacer(minLength: 0)
                    HStack {
                        JadeInstrumentScrew(palette: palette, diameter: 4.8, slotAngle: 28)
                        Spacer(minLength: 0)
                        JadeInstrumentScrew(palette: palette, diameter: 4.8, slotAngle: -48)
                    }
                }
                .padding(6.2)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 3. Thick-Rimmed Song Celadon Liquid Glass Shell (`控制中心 & 菜单栏下拉统一宋瓷青玉壳`)

/// Canonical Song Dynasty Longquan Celadon (`宋瓷青玉` Light / `玄墨青玉` Dark) sculpted porcelain shell.
/// Works seamlessly across `Circle` (`1×1` zero-text orbs), `Capsule` (`2×1` pills), and `RoundedRectangle`
/// (`4×1` sliders, `2×2`/`4×2` cards, Control Center drill-down cards, and standalone menu-bar dropdown popovers).
public struct JadeInstrumentCeladonShell<ShellShape: InsettableShape>: View {
    public let shape: ShellShape
    public let palette: JadeInstrumentPalette
    public let isHighlighted: Bool
    public let brushedGoldOutline: Bool
    public let showsCornerBolts: Bool
    public let boltDiameter: CGFloat
    public let rimThickness: CGFloat

    public init(
        shape: ShellShape,
        palette: JadeInstrumentPalette,
        isHighlighted: Bool = false,
        brushedGoldOutline: Bool = false,
        showsCornerBolts: Bool = false,
        boltDiameter: CGFloat = 6.6,
        rimThickness: CGFloat = 4.6
    ) {
        self.shape = shape
        self.palette = palette
        self.isHighlighted = isHighlighted
        self.brushedGoldOutline = brushedGoldOutline
        self.showsCornerBolts = showsCornerBolts
        self.boltDiameter = boltDiameter
        self.rimThickness = rimThickness
    }

    public var body: some View {
        let isDark = palette.isDark

        ZStack {
            // 1. Primary Song Celadon porcelain glaze body
            shape
                .fill(
                    LinearGradient(
                        stops: isHighlighted
                            ? [
                                .init(color: palette.raisedCardTop, location: 0.00),
                                .init(color: palette.shellTop, location: 0.50),
                                .init(color: palette.shellMid, location: 1.00)
                            ]
                            : [
                                .init(color: palette.shellTop, location: 0.00),
                                .init(color: palette.shellMid, location: 0.52),
                                .init(color: palette.shellBottom, location: 1.00)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // 2. Thick translucent glazed porcelain rim & top-left overhead caustic sheen
            if !palette.reduceTransparency {
                shape
                    .strokeBorder(
                        LinearGradient(
                            stops: isDark
                                ? [
                                    .init(color: Color.white.opacity(0.15), location: 0.00),
                                    .init(color: Color(red: 0.22, green: 0.42, blue: 0.37).opacity(0.16), location: 0.55),
                                    .init(color: Color(red: 0.58, green: 0.86, blue: 0.78).opacity(0.18), location: 1.00)
                                ]
                                : [
                                    .init(color: Color.white.opacity(0.84), location: 0.00),
                                    .init(color: Color(red: 0.72, green: 0.86, blue: 0.82).opacity(0.46), location: 0.55),
                                    .init(color: Color(red: 0.60, green: 0.78, blue: 0.73).opacity(0.56), location: 1.00)
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: rimThickness
                    )

                shape
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.10 : 0.62),
                                Color.white.opacity(isDark ? 0.025 : 0.16),
                                Color.white.opacity(0.0)
                            ],
                            center: UnitPoint(x: 0.22, y: 0.14),
                            startRadius: 3,
                            endRadius: 190
                        )
                    )
            }

            // 3. Outer specular rim or conic 18K brushed champagne-gold outline
            if brushedGoldOutline {
                shape
                    .strokeBorder(palette.conicGoldGradient, lineWidth: 1.65)
                    .opacity(0.95)
            } else {
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                palette.bezelOuter,
                                palette.bezelInner,
                                Color.white.opacity(isDark ? 0.18 : 0.86)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.1
                    )
            }

            // 4. Inner glazed double-bevel catchlight fillet
            shape
                .inset(by: max(2.2, rimThickness * 0.78))
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDark ? 0.12 : 0.82),
                            palette.bezelInner.opacity(0.46),
                            Color.white.opacity(isDark ? 0.09 : 0.64)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.78
                )

            if showsCornerBolts {
                VStack {
                    HStack {
                        JadeInstrumentScrew(palette: palette, diameter: boltDiameter, slotAngle: -36)
                        Spacer(minLength: 0)
                        JadeInstrumentScrew(palette: palette, diameter: boltDiameter, slotAngle: 42)
                    }
                    Spacer(minLength: 0)
                    HStack {
                        JadeInstrumentScrew(palette: palette, diameter: boltDiameter, slotAngle: 30)
                        Spacer(minLength: 0)
                        JadeInstrumentScrew(palette: palette, diameter: boltDiameter, slotAngle: -44)
                    }
                }
                .padding(9.5)
            }
        }
        .shadow(
            color: palette.dropShadow.opacity(isHighlighted ? 0.56 : 0.42),
            radius: isHighlighted ? 4.2 : 3.0,
            y: isHighlighted ? 2.0 : 1.4
        )
        .allowsHitTesting(false)
    }
}

// MARK: - 4. Recessed CNC Pocket Well (`统一铣槽凹腔`)

/// Sculpted recessed pocket (Song Celadon concave porcelain dish or milled Obsidian trench) with top overhang shadow
/// and crisp bottom specular catchlight — strictly zero `.shadow(.inner)`.
public struct JadeInstrumentRecessedWell<WellShape: InsettableShape>: View {
    public let shape: WellShape
    public let palette: JadeInstrumentPalette
    public let overhangHeight: CGFloat

    public init(
        shape: WellShape,
        palette: JadeInstrumentPalette,
        overhangHeight: CGFloat = 10
    ) {
        self.shape = shape
        self.palette = palette
        self.overhangHeight = overhangHeight
    }

    public var body: some View {
        ZStack {
            shape
                .fill(
                    LinearGradient(
                        colors: [palette.wellTop, palette.wellBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            if overhangHeight > 0 {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [
                            palette.dropShadow.opacity(palette.isCeladon ? (palette.isDark ? 0.52 : 0.22) : 0.78),
                            palette.wellTop.opacity(0.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: overhangHeight)
                    Spacer(minLength: 0)
                }
                .clipShape(shape)
            }

            shape
                .strokeBorder(
                    LinearGradient(
                        colors: palette.isCeladon
                            ? [palette.bezelInner, Color.white.opacity(palette.isDark ? 0.16 : 0.90)]
                            : [Color.black.opacity(0.94), palette.goldMid.opacity(0.28)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.95
                )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 5. Unified Mechanical Mist Privacy Shutter (`迷雾闭闸标准件`)

public enum JadeInstrumentMistShutterStyle: Equatable, Sendable {
    case louver
    case iris
    case armoredDualLeaf
}

/// Reusable physical Mist Shield privacy deformation shutter ("Deformation is State") for any card or dropdown.
/// Adapts smoothly to any container footprint via `GeometryReader` at `0%` idle CPU.
public struct JadeInstrumentMistShutter: View {
    public let style: JadeInstrumentMistShutterStyle
    public let palette: JadeInstrumentPalette
    public let cornerRadius: CGFloat
    public let caption: String?

    public init(
        style: JadeInstrumentMistShutterStyle = .iris,
        palette: JadeInstrumentPalette,
        cornerRadius: CGFloat = 20,
        caption: String? = nil
    ) {
        self.style = style
        self.palette = palette
        self.cornerRadius = cornerRadius
        self.caption = caption
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GeometryReader { proxy in
            let w = max(56, proxy.size.width)
            let h = max(56, proxy.size.height)
            let showCaption = (caption?.isEmpty == false) && h >= 92

            ZStack {
                if palette.isCeladon {
                    JadeInstrumentCeladonShell(shape: shape, palette: palette, brushedGoldOutline: true)
                } else {
                    JadeInstrumentObsidianShell(palette: palette, cornerRadius: cornerRadius, showsCornerScrews: true)
                }

                switch style {
                case .louver:
                    louverBlades(width: w, height: h)
                case .armoredDualLeaf:
                    armoredLeaves(width: w, height: h)
                case .iris:
                    EmptyView()
                }

                VStack(spacing: showCaption ? 5 : 0) {
                    centralSeal(diameter: max(36, min(68, min(w, h) * 0.50)))
                    if showCaption, let caption {
                        Text(caption)
                            .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                            .tracking(0.55)
                            .foregroundStyle(palette.isCeladon ? palette.secondaryInk : palette.warmGoldInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                    }
                }
                .padding(8)
            }
            .frame(width: w, height: h)
            .clipShape(shape)
        }
        .accessibilityLabel(caption ?? "")
    }

    private func louverBlades(width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(LinearGradient(colors: [palette.raisedCardTop, palette.shellBottom], startPoint: .top, endPoint: .bottom))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.silkRule, lineWidth: 0.65)
                    )
            }
        }
        .padding(11)
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }

    private func armoredLeaves(width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 2.5) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(LinearGradient(colors: [palette.raisedCardTop, palette.shellBottom], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.silkRule, lineWidth: 0.7))
            Rectangle()
                .fill(palette.brushedGoldVertical)
                .frame(height: 1.5)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(LinearGradient(colors: [palette.shellTop, palette.wellTop], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.silkRule, lineWidth: 0.7))
        }
        .padding(10)
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }

    private func centralSeal(diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(palette.conicGoldGradient)
                .frame(width: diameter, height: diameter)
                .shadow(color: palette.dropShadow.opacity(0.65), radius: 3, y: 1.6)
            Circle()
                .fill(
                    RadialGradient(
                        colors: palette.isCeladon
                            ? [palette.raisedCardTop, palette.wellTop]
                            : [palette.shellTop, palette.wellTop],
                        center: UnitPoint(x: 0.34, y: 0.28),
                        startRadius: 1,
                        endRadius: diameter * 0.52
                    )
                )
                .frame(width: diameter - 5.0, height: diameter - 5.0)
                .overlay(Circle().strokeBorder(palette.goldBronzeShadow.opacity(0.55), lineWidth: 0.7))
            JadeIcon(
                name: .mistVeil,
                size: max(12, diameter * 0.36),
                style: .engraved,
                monochromeColor: palette.isCeladon ? (palette.isDark ? palette.goldCream : palette.warmGoldInk) : palette.goldCream
            )
        }
    }
}
