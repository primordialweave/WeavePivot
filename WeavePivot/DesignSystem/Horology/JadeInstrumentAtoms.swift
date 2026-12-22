import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - 1. Countersunk Slotted Brass Screw (`一字沉头黄铜螺栓`)

public struct JadeInstrumentScrew: View {
    public let palette: JadeInstrumentPalette
    public let diameter: CGFloat
    public let slotAngle: Double

    public init(palette: JadeInstrumentPalette, diameter: CGFloat = 5.0, slotAngle: Double = -32) {
        self.palette = palette
        self.diameter = diameter
        self.slotAngle = slotAngle
    }

    public var body: some View {
        ZStack {
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.black.opacity(palette.isCeladon ? 0.28 : 0.90), palette.goldCream.opacity(0.28)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.78
                )
                .frame(width: diameter + 2.5, height: diameter + 2.5)

            Circle()
                .fill(Color.black.opacity(palette.isCeladon ? 0.34 : 0.94))
                .frame(width: diameter + 1.3, height: diameter + 1.3)

            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.92), location: 0.00),
                            .init(color: palette.goldCream, location: 0.24),
                            .init(color: palette.goldLight, location: 0.50),
                            .init(color: palette.goldMid, location: 0.78),
                            .init(color: palette.goldDeep, location: 1.00)
                        ],
                        center: UnitPoint(x: 0.28, y: 0.24),
                        startRadius: 0.15,
                        endRadius: diameter * 0.68
                    )
                )
                .frame(width: diameter, height: diameter)
                .overlay(Circle().strokeBorder(palette.goldBronzeShadow.opacity(0.55), lineWidth: 0.4))

            VStack(spacing: 0) {
                Rectangle().fill(palette.goldBronzeShadow.opacity(0.94)).frame(width: diameter * 0.78, height: 0.85)
                Rectangle().fill(palette.goldCream.opacity(0.68)).frame(width: diameter * 0.74, height: 0.40)
            }
            .rotationEffect(.degrees(slotAngle))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 2. Cabochon Gemstone Bearing (`三色宝石轴承 · 翡翠/琥珀/朱砂`)

public struct JadeInstrumentJewel: View {
    public let tone: JadeInstrumentJewelTone
    public let palette: JadeInstrumentPalette
    public let diameter: CGFloat
    public let lit: Bool
    public let colletRing: Bool

    public init(
        tone: JadeInstrumentJewelTone,
        palette: JadeInstrumentPalette,
        diameter: CGFloat = 9.0,
        lit: Bool = true,
        colletRing: Bool = true
    ) {
        self.tone = tone
        self.palette = palette
        self.diameter = diameter
        self.lit = lit
        self.colletRing = colletRing
    }

    public var body: some View {
        let colors = palette.jewelColors(for: tone)
        ZStack {
            if lit {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [colors.mid.opacity(0.54), colors.mid.opacity(0.0)],
                            center: .center,
                            startRadius: 0.4,
                            endRadius: diameter * 1.45
                        )
                    )
                    .frame(width: diameter * 2.7, height: diameter * 2.7)
            }
            if colletRing {
                Circle()
                    .fill(Color.black.opacity(palette.isCeladon ? 0.35 : 0.90))
                    .frame(width: diameter + 4.0, height: diameter + 4.0)
                Circle()
                    .fill(palette.conicGoldGradient)
                    .frame(width: diameter + 2.8, height: diameter + 2.8)
                    .overlay(Circle().strokeBorder(palette.goldBronzeShadow.opacity(0.70), lineWidth: 0.45))
            }
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: lit ? colors.highlight : palette.secondaryInk.opacity(0.45), location: 0.00),
                            .init(color: lit ? colors.mid : palette.tertiaryInk.opacity(0.55), location: 0.48),
                            .init(color: lit ? colors.deep : Color(red: 0.14, green: 0.15, blue: 0.17), location: 0.90),
                            .init(color: Color.black.opacity(0.70), location: 1.00)
                        ],
                        center: UnitPoint(x: 0.34, y: 0.28),
                        startRadius: 0.2,
                        endRadius: diameter * 0.65
                    )
                )
                .frame(width: diameter, height: diameter)
                .overlay {
                    if lit {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [colors.highlight.opacity(0.52), colors.highlight.opacity(0.0)],
                                    center: UnitPoint(x: 0.68, y: 0.74),
                                    startRadius: 0.1,
                                    endRadius: diameter * 0.42
                                )
                            )
                    }
                }
                .overlay {
                    Ellipse()
                        .fill(Color.white.opacity(lit ? 0.88 : 0.30))
                        .frame(width: diameter * 0.34, height: diameter * 0.18)
                        .rotationEffect(.degrees(-32))
                        .offset(x: -diameter * 0.16, y: -diameter * 0.20)
                }
        }
        .frame(width: colletRing ? diameter + 4.0 : diameter + 1.0, height: colletRing ? diameter + 4.0 : diameter + 1.0)
        .accessibilityHidden(true)
    }
}

// MARK: - 3. Knurled Brushed-Gold Crown / Thumbwheel (`三纹滚花表冠`)

public enum JadeInstrumentKnurlPattern: Equatable, Sendable {
    case verticalDiamond
    case verticalRibs
    case horizontalRibs
}

public struct JadeInstrumentKnurledWheel: View {
    public let width: CGFloat
    public let height: CGFloat
    public let pattern: JadeInstrumentKnurlPattern
    public let showsStemCollar: Bool
    public let palette: JadeInstrumentPalette
    public let tooltip: String
    public let action: @MainActor () -> Void

    @State private var isPressed = false

    public init(
        width: CGFloat,
        height: CGFloat,
        pattern: JadeInstrumentKnurlPattern,
        showsStemCollar: Bool = false,
        palette: JadeInstrumentPalette,
        tooltip: String,
        action: @escaping @MainActor () -> Void
    ) {
        self.width = width
        self.height = height
        self.pattern = pattern
        self.showsStemCollar = showsStemCollar
        self.palette = palette
        self.tooltip = tooltip
        self.action = action
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(3.8, min(width, height) * 0.30), style: .continuous)
        let isVerticalCyl = pattern == .verticalDiamond || pattern == .horizontalRibs
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            Group {
                if showsStemCollar && pattern == .verticalRibs {
                    VStack(spacing: -0.6) {
                        flutedDrum(shape: shape, isVerticalCyl: false)
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [palette.goldBronzeShadow, palette.goldLight, palette.goldMid, palette.goldBronzeShadow],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: width * 0.54, height: 3.4)
                    }
                } else if showsStemCollar && pattern == .horizontalRibs {
                    HStack(spacing: -0.6) {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [palette.goldBronzeShadow, palette.goldMid, palette.goldDeep, palette.goldBronzeShadow],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 3.2, height: height * 0.72)
                        flutedDrum(shape: shape, isVerticalCyl: true)
                    }
                } else {
                    flutedDrum(shape: shape, isVerticalCyl: isVerticalCyl)
                }
            }
            .scaleEffect(isPressed ? 0.94 : 1.0)
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
    }

    private func flutedDrum(shape: RoundedRectangle, isVerticalCyl: Bool) -> some View {
        shape
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: palette.goldBronzeShadow, location: 0.00),
                        .init(color: palette.goldLight, location: 0.18),
                        .init(color: palette.goldCream, location: 0.34),
                        .init(color: palette.goldLight, location: 0.56),
                        .init(color: palette.goldMid, location: 0.78),
                        .init(color: palette.goldBronzeShadow, location: 1.00)
                    ],
                    startPoint: isVerticalCyl ? .top : .leading,
                    endPoint: isVerticalCyl ? .bottom : .trailing
                )
            )
            .frame(width: width, height: height)
            .overlay {
                Canvas { ctx, sz in
                    switch pattern {
                    case .verticalDiamond:
                        var dark = Path()
                        var light = Path()
                        var y: CGFloat = -sz.width
                        while y < sz.height + sz.width {
                            dark.move(to: CGPoint(x: 0, y: y))
                            dark.addLine(to: CGPoint(x: sz.width, y: y + sz.width))
                            dark.move(to: CGPoint(x: sz.width, y: y))
                            dark.addLine(to: CGPoint(x: 0, y: y + sz.width))
                            light.move(to: CGPoint(x: 0, y: y + 0.9))
                            light.addLine(to: CGPoint(x: sz.width, y: y + sz.width + 0.9))
                            y += 2.5
                        }
                        ctx.stroke(dark, with: .color(palette.goldBronzeShadow.opacity(0.74)), lineWidth: 0.66)
                        ctx.stroke(light, with: .color(palette.goldCream.opacity(0.46)), lineWidth: 0.44)
                    case .verticalRibs:
                        var dark = Path()
                        var light = Path()
                        var x: CGFloat = 1.5
                        while x < sz.width - 1.2 {
                            dark.move(to: CGPoint(x: x, y: 0.4))
                            dark.addLine(to: CGPoint(x: x, y: sz.height - 0.4))
                            light.move(to: CGPoint(x: x + 0.82, y: 0.4))
                            light.addLine(to: CGPoint(x: x + 0.82, y: sz.height - 0.4))
                            x += 2.1
                        }
                        ctx.stroke(dark, with: .color(palette.goldBronzeShadow.opacity(0.84)), lineWidth: 0.78)
                        ctx.stroke(light, with: .color(palette.goldCream.opacity(0.58)), lineWidth: 0.48)
                    case .horizontalRibs:
                        var dark = Path()
                        var light = Path()
                        var y: CGFloat = 1.8
                        while y < sz.height - 1.4 {
                            dark.move(to: CGPoint(x: 0.5, y: y))
                            dark.addLine(to: CGPoint(x: sz.width - 0.5, y: y))
                            light.move(to: CGPoint(x: 0.5, y: y + 0.88))
                            light.addLine(to: CGPoint(x: sz.width - 0.5, y: y + 0.88))
                            y += 2.35
                        }
                        ctx.stroke(dark, with: .color(palette.goldBronzeShadow.opacity(0.84)), lineWidth: 0.78)
                        ctx.stroke(light, with: .color(palette.goldCream.opacity(0.56)), lineWidth: 0.48)
                    }
                }
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder(palette.goldCream.opacity(0.68), lineWidth: 0.62))
            .shadow(color: palette.dropShadow.opacity(0.76), radius: 2.2, y: 1.3)
    }
}

// MARK: - 4. Sculpted Brass Micro-Latch Switch (`实体黄铜滑闩`)

public struct JadeInstrumentBrassLatch: View {
    public let isOn: Bool
    public let palette: JadeInstrumentPalette
    public let width: CGFloat
    public let height: CGFloat
    public let reduceMotion: Bool

    public init(
        isOn: Bool,
        palette: JadeInstrumentPalette,
        width: CGFloat = 34,
        height: CGFloat = 17,
        reduceMotion: Bool = false
    ) {
        self.isOn = isOn
        self.palette = palette
        self.width = width
        self.height = height
        self.reduceMotion = reduceMotion
    }

    public var body: some View {
        let knobD = height - 3.6
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        stops: isOn
                            ? [
                                .init(color: palette.goldDeep.opacity(0.78), location: 0.00),
                                .init(color: palette.goldMid.opacity(0.82), location: 0.55),
                                .init(color: palette.goldLight.opacity(0.88), location: 1.00)
                            ]
                            : [
                                .init(color: palette.wellTop, location: 0.00),
                                .init(color: palette.wellBottom, location: 1.00)
                            ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: width, height: height)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: isOn
                                    ? [palette.goldBronzeShadow, palette.goldCream.opacity(0.85)]
                                    : [palette.bezelInner, Color.white.opacity(palette.isDark ? 0.18 : 0.90)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.85
                        )
                )

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.95), location: 0.00),
                                .init(color: palette.goldCream, location: 0.25),
                                .init(color: palette.goldLight, location: 0.55),
                                .init(color: palette.goldMid, location: 0.82),
                                .init(color: palette.goldDeep, location: 1.00)
                            ],
                            center: UnitPoint(x: 0.30, y: 0.26),
                            startRadius: 0.2,
                            endRadius: knobD * 0.65
                        )
                    )
                    .frame(width: knobD, height: knobD)
                Circle()
                    .strokeBorder(palette.goldBronzeShadow.opacity(0.42), lineWidth: 0.5)
                    .frame(width: knobD * 0.64, height: knobD * 0.64)
            }
            .overlay(Circle().strokeBorder(palette.goldCream.opacity(0.78), lineWidth: 0.55))
            .shadow(color: palette.dropShadow.opacity(0.68), radius: 2.0, y: 1.2)
            .padding(.horizontal, 1.8)
        }
        .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isOn)
        .allowsHitTesting(false)
    }
}

// MARK: - 5. Multi-Stop Mechanical Vernier Switch (`多档机械游标`)

public struct JadeInstrumentVernierSwitch: View {
    public let labels: [String]
    public let selectedIndex: Int
    public let palette: JadeInstrumentPalette
    public let showsGraduationScale: Bool
    public let reduceMotion: Bool
    public let onSelect: @MainActor (Int) -> Void

    public init(
        labels: [String],
        selectedIndex: Int,
        palette: JadeInstrumentPalette,
        showsGraduationScale: Bool = true,
        reduceMotion: Bool = false,
        onSelect: @escaping @MainActor (Int) -> Void
    ) {
        self.labels = labels
        self.selectedIndex = selectedIndex
        self.palette = palette
        self.showsGraduationScale = showsGraduationScale
        self.reduceMotion = reduceMotion
        self.onSelect = onSelect
    }

    public var body: some View {
        let count = max(2, labels.count)
        let clamped = min(count - 1, max(0, selectedIndex))

        VStack(spacing: 3) {
            GeometryReader { proxy in
                let w = max(56, proxy.size.width)
                let thumbW: CGFloat = palette.isCeladon ? 24 : 11
                let usable = max(1, w - thumbW - 4)
                let x = 2 + thumbW * 0.5 + usable * (CGFloat(clamped) / CGFloat(max(1, count - 1)))

                ZStack(alignment: .leading) {
                    JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: palette, overhangHeight: 3)
                        .frame(width: w, height: palette.isCeladon ? 7.6 : 6.0)

                    Capsule(style: .continuous)
                        .fill(LinearGradient(colors: [palette.goldCream, palette.goldMid], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, x), height: palette.isCeladon ? 3.0 : 2.2)
                        .padding(.leading, 2)

                    Group {
                        if palette.isCeladon {
                            Capsule(style: .continuous)
                                .fill(palette.brushedGoldVertical)
                                .frame(width: thumbW, height: 11.5)
                                .overlay(Capsule(style: .continuous).strokeBorder(palette.goldCream.opacity(0.85), lineWidth: 0.65))
                                .shadow(color: palette.dropShadow.opacity(0.55), radius: 2.0, y: 1.2)
                        } else {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [palette.goldCream, palette.goldLight, palette.goldDeep],
                                        center: UnitPoint(x: 0.30, y: 0.26),
                                        startRadius: 0.2,
                                        endRadius: thumbW * 0.65
                                    )
                                )
                                .frame(width: thumbW, height: thumbW)
                                .shadow(color: Color.black.opacity(0.85), radius: 2.0, y: 1.2)
                        }
                    }
                    .position(x: x, y: proxy.size.height * 0.5)
                    .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: clamped)
                }
                .contentShape(Rectangle().inset(by: -4))
                .jadeCursor(.pointer)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onEnded { g in
                            let ratio = min(1.0, max(0.0, g.location.x / max(1, w)))
                            let target = Int((ratio * Double(count - 1)).rounded())
                            if target != clamped {
                                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                onSelect(target)
                            }
                        }
                )
            }
            .frame(height: 13)

            if showsGraduationScale {
                Canvas { ctx, sz in
                    let ticks = 18
                    let span = max(8, sz.width - 8)
                    for i in 0...ticks {
                        let x = 4 + (CGFloat(i) / CGFloat(ticks)) * span
                        let isMaj = i % 3 == 0
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: 0))
                        p.addLine(to: CGPoint(x: x, y: isMaj ? sz.height : sz.height * 0.5))
                        ctx.stroke(p, with: .color(palette.goldMid.opacity(isMaj ? 0.72 : 0.36)), lineWidth: isMaj ? 0.68 : 0.42)
                    }
                }
                .frame(height: 5)
                .allowsHitTesting(false)
            }

            HStack(spacing: 2) {
                ForEach(Array(labels.enumerated()), id: \.offset) { idx, text in
                    Button {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        onSelect(idx)
                    } label: {
                        Text(text)
                            .font(.system(size: 7.4, weight: idx == clamped ? .bold : .medium, design: .rounded))
                            .tracking(0.35)
                            .foregroundStyle(idx == clamped ? (palette.isCeladon ? palette.primaryInk : palette.goldCream) : palette.secondaryInk.opacity(0.82))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    if idx < labels.count - 1 { Spacer(minLength: 0) }
                }
            }
        }
    }
}

// MARK: - 6. CNC Graduated Watch Bezel Ring (`车床刻度表圈`)

public struct JadeInstrumentBezelRing: View {
    public let palette: JadeInstrumentPalette
    public let diameter: CGFloat
    public let tickCount: Int
    public let doubleStepped: Bool
    public let coronaTone: JadeInstrumentJewelTone?
    public let showOuterCoronaSpace: Bool

    public init(
        palette: JadeInstrumentPalette,
        diameter: CGFloat,
        tickCount: Int = 48,
        doubleStepped: Bool = true,
        coronaTone: JadeInstrumentJewelTone? = nil,
        showOuterCoronaSpace: Bool = false
    ) {
        self.palette = palette
        self.diameter = diameter
        self.tickCount = tickCount
        self.doubleStepped = doubleStepped
        self.coronaTone = coronaTone
        self.showOuterCoronaSpace = showOuterCoronaSpace
    }

    public var body: some View {
        Canvas { ctx, sz in
            let side = min(sz.width, sz.height)
            let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
            let outerR = side * (showOuterCoronaSpace ? 0.436 : 0.485)
            let bezelW = max(2.8, outerR * (doubleStepped ? 0.20 : 0.12))
            let innerR = outerR - bezelW
            let outerRect = CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)

            if let tone = coronaTone, showOuterCoronaSpace {
                let jewel = palette.jewelColors(for: tone)
                let bloomR = side * 0.496
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - bloomR, y: c.y - bloomR, width: bloomR * 2, height: bloomR * 2)),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: jewel.mid.opacity(0.0), location: 0.70),
                            .init(color: jewel.highlight.opacity(0.70), location: 0.85),
                            .init(color: jewel.mid.opacity(0.36), location: 0.92),
                            .init(color: jewel.mid.opacity(0.0), location: 1.00)
                        ]),
                        center: c,
                        startRadius: 0,
                        endRadius: bloomR
                    )
                )
            }

            ctx.fill(
                Path(ellipseIn: outerRect),
                with: .conicGradient(
                    Gradient(colors: [palette.goldCream, palette.goldDeep, palette.goldLight, palette.goldBronzeShadow, palette.goldCream]),
                    center: c,
                    angle: .degrees(-42)
                )
            )
            if doubleStepped {
                let trackOuterR = outerR - max(1.3, outerR * 0.045)
                let collarOuterR = innerR + max(2.0, outerR * 0.072)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - trackOuterR, y: c.y - trackOuterR, width: trackOuterR * 2, height: trackOuterR * 2)),
                    with: .color(palette.isCeladon ? (palette.isDark ? Color(red: 0.055, green: 0.105, blue: 0.098) : palette.wellTop) : Color(red: 0.028, green: 0.031, blue: 0.040))
                )
                for i in 0..<max(12, tickCount) {
                    let a = (Double(i) / Double(max(12, tickCount))) * .pi * 2.0 - .pi / 2.0
                    let isMaj = i % max(1, tickCount / 12) == 0
                    let r0 = collarOuterR + 0.5
                    let r1 = r0 + max(1.1, trackOuterR - collarOuterR - 1.0) * (isMaj ? 0.84 : 0.45)
                    var tk = Path()
                    tk.move(to: CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0))
                    tk.addLine(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
                    ctx.stroke(tk, with: .color(isMaj ? palette.goldCream.opacity(0.88) : palette.goldMid.opacity(0.44)), lineWidth: isMaj ? 0.76 : 0.40)
                }
                let collarRect = CGRect(x: c.x - collarOuterR, y: c.y - collarOuterR, width: collarOuterR * 2, height: collarOuterR * 2)
                ctx.fill(
                    Path(ellipseIn: collarRect),
                    with: .conicGradient(
                        Gradient(colors: [palette.goldCream, palette.goldMid, palette.goldDeep, palette.goldLight, palette.goldCream]),
                        center: c,
                        angle: .degrees(-32)
                    )
                )
            }

            // Sculpted recessed chamber face (porcelain dish on Celadon / velvet obsidian well on Obsidian Gold)
            let wellRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
            ctx.fill(
                Path(ellipseIn: wellRect),
                with: .radialGradient(
                    Gradient(stops: palette.isCeladon
                        ? (palette.isDark
                            ? [
                                .init(color: Color(red: 0.145, green: 0.228, blue: 0.214), location: 0.00),
                                .init(color: Color(red: 0.088, green: 0.148, blue: 0.140), location: 0.64),
                                .init(color: Color(red: 0.052, green: 0.095, blue: 0.088), location: 1.00)
                            ]
                            : [
                                .init(color: Color(red: 0.972, green: 0.992, blue: 0.986), location: 0.00),
                                .init(color: Color(red: 0.868, green: 0.932, blue: 0.912), location: 0.64),
                                .init(color: Color(red: 0.755, green: 0.855, blue: 0.824), location: 1.00)
                            ])
                        : [
                            .init(color: Color(red: 0.095, green: 0.102, blue: 0.116), location: 0.00),
                            .init(color: Color(red: 0.044, green: 0.048, blue: 0.058), location: 0.66),
                            .init(color: Color(red: 0.018, green: 0.020, blue: 0.026), location: 1.00)
                        ]),
                    center: CGPoint(x: c.x - innerR * 0.18, y: c.y - innerR * 0.20),
                    startRadius: 1,
                    endRadius: innerR * 1.15
                )
            )

            if let tone = coronaTone {
                let jewel = palette.jewelColors(for: tone)
                ctx.stroke(
                    Path(ellipseIn: wellRect.insetBy(dx: 0.8, dy: 0.8)),
                    with: .color(jewel.mid.opacity(0.62)),
                    lineWidth: 1.05
                )
            }

            ctx.stroke(Path(ellipseIn: outerRect), with: .color(palette.goldCream.opacity(0.72)), lineWidth: 0.68)
            ctx.stroke(Path(ellipseIn: wellRect), with: .color(Color.black.opacity(palette.isCeladon ? 0.22 : 0.84)), lineWidth: 0.85)
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
    }
}

// MARK: - 7. Shared Diamond-Knurled Counterweight Slider (`滚花香槟金配重滑槽`)

public struct JadeInstrumentCounterweightSlider: View {
    public let value: Double
    public let isEnabled: Bool
    public let palette: JadeInstrumentPalette
    public let trackHeight: CGFloat
    public let knobWidth: CGFloat
    public let knobHeight: CGFloat
    public let accessibilityLabel: String
    public let onChanged: @MainActor (Double) -> Void

    @State private var lastDetentBucket: Int = -1

    public init(
        value: Double,
        isEnabled: Bool = true,
        palette: JadeInstrumentPalette,
        trackHeight: CGFloat = 11,
        knobWidth: CGFloat = 34,
        knobHeight: CGFloat = 16.5,
        accessibilityLabel: String,
        onChanged: @escaping @MainActor (Double) -> Void
    ) {
        self.value = min(1.0, max(0.0, value))
        self.isEnabled = isEnabled
        self.palette = palette
        self.trackHeight = trackHeight
        self.knobWidth = knobWidth
        self.knobHeight = knobHeight
        self.accessibilityLabel = accessibilityLabel
        self.onChanged = onChanged
    }

    public var body: some View {
        VStack(spacing: 3) {
            GeometryReader { proxy in
                let w = max(60, proxy.size.width)
                let h = max(knobHeight, proxy.size.height)
                let usable = max(1, w - knobWidth - 4)
                let clamped = min(1.0, max(0.0, value))
                let cx = 2 + knobWidth * 0.5 + usable * clamped

                ZStack(alignment: .leading) {
                    JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: palette, overhangHeight: 4.5)
                        .frame(width: w, height: trackHeight)

                    // Solid gold lead rod trailing behind the counterweight block
                    Capsule(style: .continuous)
                        .fill(palette.brushedGoldVertical)
                        .frame(width: max(6, cx), height: max(3.4, trackHeight * 0.36))
                        .padding(.leading, 3)

                    // Flanged diamond-knurled champagne-gold cylindrical counterweight block
                    knurledCounterweightBlock
                        .position(x: cx, y: h * 0.5)
                }
                .frame(width: w, height: h)
                .contentShape(Rectangle().inset(by: -5))
                .jadeCursor(isEnabled ? .grab : .automatic)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            guard isEnabled else { return }
                            let ratio = min(1.0, max(0.0, (g.location.x - knobWidth * 0.5 - 2) / usable))
                            let bucket = Int((ratio * 20).rounded())
                            if bucket != lastDetentBucket {
                                lastDetentBucket = bucket
                                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            }
                            onChanged(ratio)
                        }
                        .onEnded { _ in
                            lastDetentBucket = -1
                        }
                )
            }
            .frame(height: knobHeight)

            // Micro-etched calibration ticks along the lower bevel
            Canvas { ctx, sz in
                let count = 20
                let span = max(10, sz.width - 14)
                for i in 0...count {
                    let x = 7 + (CGFloat(i) / CGFloat(count)) * span
                    let isMaj = i % 5 == 0
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: isMaj ? sz.height : sz.height * 0.52))
                    ctx.stroke(
                        p,
                        with: .color(palette.goldMid.opacity(isMaj ? 0.65 : 0.32)),
                        lineWidth: isMaj ? 0.72 : 0.45
                    )
                }
            }
            .frame(height: 5.0)
            .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(Int((value * 100).rounded()))%")
    }

    private var knurledCounterweightBlock: some View {
        let shape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        return shape
            .fill(palette.brushedGoldVertical)
            .frame(width: knobWidth, height: knobHeight)
            .overlay {
                Canvas { ctx, sz in
                    let inner = CGRect(x: 3.2, y: 0.8, width: max(4, sz.width - 6.4), height: max(2, sz.height - 1.6))
                    ctx.clip(to: Path(inner))
                    var dark = Path()
                    var light = Path()
                    var x: CGFloat = -sz.height
                    while x < sz.width + sz.height {
                        dark.move(to: CGPoint(x: x, y: 0))
                        dark.addLine(to: CGPoint(x: x + sz.height, y: sz.height))
                        dark.move(to: CGPoint(x: x + sz.height, y: 0))
                        dark.addLine(to: CGPoint(x: x, y: sz.height))
                        light.move(to: CGPoint(x: x + 0.85, y: 0))
                        light.addLine(to: CGPoint(x: x + sz.height + 0.85, y: sz.height))
                        x += 2.3
                    }
                    ctx.stroke(dark, with: .color(palette.goldBronzeShadow.opacity(0.72)), lineWidth: 0.65)
                    ctx.stroke(light, with: .color(palette.goldCream.opacity(0.46)), lineWidth: 0.44)
                }
                .clipShape(shape)
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [palette.goldCream.opacity(0.92), palette.goldBronzeShadow.opacity(0.84)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.80
                )
            )
            .shadow(color: palette.dropShadow.opacity(0.62), radius: 2.6, y: 1.6)
    }
}
