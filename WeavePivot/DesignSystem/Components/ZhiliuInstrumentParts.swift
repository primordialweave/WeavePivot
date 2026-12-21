import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Zhiliu (织流) Horological Jacquard Loom & Brass Shuttle Parts (`Horology/` SSOT)

/// Shared filter vernier mode for `2×2` Master Jacquard Loom Console and Independent Compartment.
enum ZhiliuDeckFilterMode: Int, CaseIterable, Equatable, Sendable {
    case all = 0
    case pinned = 1
}

/// Sculpted double-pointed weaver's shuttle geometry (`鎏金织梭`轮廓) used across the loom escapement wheel,
/// live transit track, and micro track triggers. Conforms to `InsettableShape` for razor-sharp `.strokeBorder`.
struct ZhiliuShuttleShape: InsettableShape {
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> ZhiliuShuttleShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount * 0.85)
        let w = r.width
        let h = r.height
        guard w > 2, h > 2 else { return Path(r) }
        let midY = r.midY
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: midY))
        p.addCurve(
            to: CGPoint(x: r.maxX, y: midY),
            control1: CGPoint(x: r.minX + w * 0.26, y: r.minY),
            control2: CGPoint(x: r.maxX - w * 0.26, y: r.minY)
        )
        p.addCurve(
            to: CGPoint(x: r.minX, y: midY),
            control1: CGPoint(x: r.maxX - w * 0.26, y: r.maxY),
            control2: CGPoint(x: r.minX + w * 0.26, y: r.maxY)
        )
        p.closeSubpath()
        return p
    }
}

// MARK: - 1. Jacquard Loom Escapement Wheel (`步进织轮表盘`)

/// CNC graduated watchmaker loom wheel with 48/60-tick double-stepped brass bezel, fine radial warp lattice,
/// curved serial step-pearl indicator arc, sculpted 3D central brass shuttle (or engraved workflow icon / step
/// cadence readout), and strictly circular 4-layer static corona when executing (`0%` idle CPU, zero `.clear`).
struct ZhiliuLoomEscapementWheel: View {
    let diameter: CGFloat
    let palette: JadeInstrumentPalette
    var tickCount: Int = 48
    var isRunning: Bool = false
    var stepTotal: Int = 0
    var activeStepIndex: Int? = nil
    var centerIcon: JadeIconName? = nil
    var centerReadout: String? = nil
    var showOuterCoronaSpace: Bool = false

    var body: some View {
        ZStack {
            Canvas { ctx, sz in
                let side = min(sz.width, sz.height)
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                // Reserve corona headroom when requested so State 01 <-> State 02 has zero diameter jump
                // and bloomR never exceeds 0.496 * side (zero square Canvas clipping).
                let outerR = side * (showOuterCoronaSpace ? 0.436 : 0.484)
                let bezelW = max(2.8, outerR * 0.19)
                let innerR = outerR - bezelW

                // 1. Static 4-layer warm-amber circular corona during active execution (0% CPU, zero square clip)
                if isRunning && showOuterCoronaSpace {
                    let glowColor = palette.amberMid
                    let bloomR = side * 0.496
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: c.x - bloomR, y: c.y - bloomR, width: bloomR * 2, height: bloomR * 2)),
                        with: .radialGradient(
                            Gradient(stops: [
                                .init(color: glowColor.opacity(0.0), location: 0.70),
                                .init(color: palette.amberHighlight.opacity(0.76), location: 0.85),
                                .init(color: glowColor.opacity(0.42), location: 0.92),
                                .init(color: glowColor.opacity(0.0), location: 1.00)
                            ]),
                            center: c,
                            startRadius: 0,
                            endRadius: bloomR
                        )
                    )
                }

                // 2. Grounded contact shadow halo
                let shadowR = outerR + 1.4
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - shadowR, y: c.y - shadowR + 1.2, width: shadowR * 2, height: shadowR * 2)),
                    with: .color(palette.dropShadow.opacity(palette.isCeladon ? 0.34 : 0.72))
                )

                // 3. Outer CNC lathe-turned 18K champagne-gold stepped bezel
                let outerRect = CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)
                ctx.fill(
                    Path(ellipseIn: outerRect),
                    with: .conicGradient(
                        Gradient(stops: [
                            .init(color: palette.goldCream, location: 0.00),
                            .init(color: palette.goldDeep, location: 0.18),
                            .init(color: palette.goldLight, location: 0.36),
                            .init(color: palette.goldBronzeShadow, location: 0.56),
                            .init(color: palette.goldCream, location: 0.76),
                            .init(color: palette.goldMid, location: 0.90),
                            .init(color: palette.goldCream, location: 1.00)
                        ]),
                        center: c,
                        angle: .degrees(-42)
                    )
                )

                // Recessed dark / celadon graduation track inside outer lip
                let trackOuterR = outerR - max(1.4, outerR * 0.048)
                let collarOuterR = innerR + max(2.2, outerR * 0.072)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - trackOuterR, y: c.y - trackOuterR, width: trackOuterR * 2, height: trackOuterR * 2)),
                    with: .color(palette.isCeladon ? (palette.isDark ? Color(red: 0.055, green: 0.105, blue: 0.098) : palette.wellTop) : Color(red: 0.028, green: 0.031, blue: 0.040))
                )

                // Fine 48/60 graduation ticks
                let ticks = max(24, tickCount)
                let majorStride = max(1, ticks / 12)
                for i in 0..<ticks {
                    let angle = (Double(i) / Double(ticks)) * .pi * 2.0 - .pi / 2.0
                    let isMaj = i % majorStride == 0
                    let r0 = collarOuterR + 0.5
                    let r1 = r0 + max(1.2, trackOuterR - collarOuterR - 1.1) * (isMaj ? 0.84 : 0.46)
                    var tk = Path()
                    tk.move(to: CGPoint(x: c.x + cos(angle) * r0, y: c.y + sin(angle) * r0))
                    tk.addLine(to: CGPoint(x: c.x + cos(angle) * r1, y: c.y + sin(angle) * r1))
                    let strokeColor: Color = isRunning && isMaj
                        ? palette.amberHighlight.opacity(0.95)
                        : (isMaj ? palette.goldCream.opacity(0.90) : palette.goldMid.opacity(0.44))
                    ctx.stroke(tk, with: .color(strokeColor), lineWidth: isMaj ? 0.80 : 0.42)
                }

                // Inner chamfered brushed-gold collar ring
                let collarRect = CGRect(x: c.x - collarOuterR, y: c.y - collarOuterR, width: collarOuterR * 2, height: collarOuterR * 2)
                ctx.fill(
                    Path(ellipseIn: collarRect),
                    with: .conicGradient(
                        Gradient(colors: [palette.goldCream, palette.goldMid, palette.goldDeep, palette.goldLight, palette.goldCream]),
                        center: c,
                        angle: .degrees(-32)
                    )
                )

                // 4. Recessed inner loom chamber face (velvet obsidian or glazed Song celadon dish)
                let wellRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
                ctx.fill(
                    Path(ellipseIn: wellRect),
                    with: .radialGradient(
                        Gradient(stops: palette.isCeladon
                            ? (palette.isDark
                                ? [
                                    .init(color: Color(red: 0.145, green: 0.228, blue: 0.214), location: 0.00),
                                    .init(color: Color(red: 0.088, green: 0.148, blue: 0.140), location: 0.62),
                                    .init(color: Color(red: 0.052, green: 0.095, blue: 0.088), location: 1.00)
                                ]
                                : [
                                    .init(color: Color(red: 0.968, green: 0.990, blue: 0.984), location: 0.00),
                                    .init(color: Color(red: 0.862, green: 0.928, blue: 0.908), location: 0.64),
                                    .init(color: Color(red: 0.755, green: 0.855, blue: 0.824), location: 1.00)
                                ])
                            : [
                                .init(color: Color(red: 0.092, green: 0.098, blue: 0.112), location: 0.00),
                                .init(color: Color(red: 0.044, green: 0.048, blue: 0.058), location: 0.66),
                                .init(color: Color(red: 0.018, green: 0.020, blue: 0.026), location: 1.00)
                            ]),
                        center: CGPoint(x: c.x - innerR * 0.18, y: c.y - innerR * 0.20),
                        startRadius: 1,
                        endRadius: innerR * 1.15
                    )
                )

                // 5. Fine CNC radial warp-spokes & inner concentric loom thread ring
                let guideR = innerR * 0.72
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: c.x - guideR, y: c.y - guideR, width: guideR * 2, height: guideR * 2)),
                    with: .color(palette.goldMid.opacity(palette.isCeladon && !palette.isDark ? 0.36 : 0.26)),
                    lineWidth: 0.55
                )

                var spokes = Path()
                for i in 0..<8 {
                    let a = (Double(i) / 8.0) * .pi * 2.0 + .pi / 8.0
                    spokes.move(to: CGPoint(x: c.x + cos(a) * innerR * 0.44, y: c.y + sin(a) * innerR * 0.44))
                    spokes.addLine(to: CGPoint(x: c.x + cos(a) * innerR * 0.94, y: c.y + sin(a) * innerR * 0.94))
                }
                ctx.stroke(
                    spokes,
                    with: .color(palette.goldMid.opacity(palette.isCeladon && !palette.isDark ? 0.24 : 0.16)),
                    lineWidth: 0.48
                )

                // 6. Curved serial step-pearl indicator arc along lower hemisphere when steps are present
                let clampedSteps = min(6, max(0, stepTotal))
                if clampedSteps > 0 && innerR >= 16 {
                    let arcR = innerR * 0.72
                    let spanDeg: Double = min(116, Double(clampedSteps - 1) * 24)
                    let startDeg: Double = 90 + spanDeg * 0.5
                    let endDeg: Double = 90 - spanDeg * 0.5

                    if clampedSteps > 1 {
                        var arcPath = Path()
                        arcPath.addArc(
                            center: c,
                            radius: arcR,
                            startAngle: .degrees(endDeg),
                            endAngle: .degrees(startDeg),
                            clockwise: false
                        )
                        ctx.stroke(
                            arcPath,
                            with: .color((isRunning ? palette.emeraldMid : palette.goldMid).opacity(0.62)),
                            lineWidth: 0.9
                        )
                    }

                    for idx in 0..<clampedSteps {
                        let t = clampedSteps == 1 ? 0.5 : Double(idx) / Double(clampedSteps - 1)
                        let deg = startDeg - t * (startDeg - endDeg)
                        let rad = deg * .pi / 180.0
                        let px = c.x + cos(rad) * arcR
                        let py = c.y + sin(rad) * arcR
                        let pr: CGFloat = max(1.7, min(2.7, innerR * 0.088))
                        let beadRect = CGRect(x: px - pr, y: py - pr, width: pr * 2, height: pr * 2)

                        let isDoneStep = isRunning && (activeStepIndex ?? 0) > idx
                        let isActiveStep = isRunning && (activeStepIndex ?? 0) == idx
                        if isDoneStep {
                            ctx.fill(
                                Path(ellipseIn: beadRect),
                                with: .radialGradient(
                                    Gradient(colors: [palette.emeraldHighlight, palette.emeraldMid, palette.emeraldDeep]),
                                    center: CGPoint(x: px - pr * 0.3, y: py - pr * 0.3),
                                    startRadius: 0.1,
                                    endRadius: pr * 1.2
                                )
                            )
                        } else if isActiveStep {
                            let haloR = pr * 2.1
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: px - haloR, y: py - haloR, width: haloR * 2, height: haloR * 2)),
                                with: .radialGradient(
                                    Gradient(colors: [palette.amberHighlight.opacity(0.75), palette.amberMid.opacity(0.0)]),
                                    center: CGPoint(x: px, y: py),
                                    startRadius: 0.1,
                                    endRadius: haloR
                                )
                            )
                            ctx.fill(
                                Path(ellipseIn: beadRect),
                                with: .radialGradient(
                                    Gradient(colors: [palette.goldCream, palette.amberHighlight, palette.goldMid]),
                                    center: CGPoint(x: px - pr * 0.25, y: py - pr * 0.25),
                                    startRadius: 0.1,
                                    endRadius: pr * 1.2
                                )
                            )
                        } else {
                            ctx.fill(
                                Path(ellipseIn: beadRect),
                                with: .radialGradient(
                                    Gradient(colors: [palette.goldCream, palette.goldLight, palette.goldDeep]),
                                    center: CGPoint(x: px - pr * 0.28, y: py - pr * 0.28),
                                    startRadius: 0.1,
                                    endRadius: pr * 1.2
                                )
                            )
                        }
                    }
                }

                // 7. Outer crisp specular lip
                ctx.stroke(Path(ellipseIn: outerRect), with: .color(palette.goldCream.opacity(0.72)), lineWidth: 0.68)
                ctx.stroke(Path(ellipseIn: wellRect), with: .color(Color.black.opacity(palette.isCeladon ? 0.22 : 0.84)), lineWidth: 0.9)
            }

            // Center emblem: Live numeric readout / Engraved workflow icon / 3D Brushed-Gold Shuttle Spindle
            if let centerReadout, !centerReadout.isEmpty {
                VStack(spacing: diameter >= 42 ? 1.5 : 0) {
                    Text(centerReadout)
                        .font(.system(size: max(9.5, diameter * (diameter < 36 ? 0.30 : 0.22)), weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isRunning ? palette.amberHighlight : (palette.isCeladon && !palette.isDark ? palette.primaryInk : palette.goldCream))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    if diameter >= 42 {
                        ZhiliuShuttleShape()
                            .fill(palette.brushedGoldVertical)
                            .frame(width: max(12, diameter * 0.26), height: max(4.2, diameter * 0.085))
                            .overlay(ZhiliuShuttleShape().strokeBorder(palette.goldCream.opacity(0.78), lineWidth: 0.45))
                    }
                }
                .offset(y: stepTotal > 0 ? -diameter * 0.03 : 0)
            } else if let centerIcon {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: palette.isCeladon && !palette.isDark
                                    ? [palette.raisedCardTop, palette.shellMid]
                                    : [palette.shellTop.opacity(0.95), palette.wellTop],
                                center: UnitPoint(x: 0.34, y: 0.28),
                                startRadius: 1,
                                endRadius: diameter * 0.24
                            )
                        )
                        .frame(width: diameter * 0.40, height: diameter * 0.40)
                        .overlay(Circle().strokeBorder(palette.conicGoldGradient, lineWidth: 0.9))

                    JadeIcon(
                        name: centerIcon,
                        size: max(11, diameter * 0.21),
                        style: .engraved,
                        monochromeColor: isRunning
                            ? palette.emeraldHighlight
                            : (palette.isCeladon && !palette.isDark ? palette.warmGoldInk : palette.goldCream)
                    )
                }
                .offset(y: stepTotal > 0 ? -diameter * 0.04 : 0)
            } else {
                // Sculpted 3D Brushed-Gold Weaver's Shuttle angled inside the loom wheel
                sculptedCentralShuttle(length: diameter * 0.48, thickness: max(7.2, diameter * 0.165))
                    .rotationEffect(.degrees(isRunning ? -18 : -34))
            }
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
    }

    private func sculptedCentralShuttle(length: CGFloat, thickness: CGFloat) -> some View {
        ZStack {
            ZhiliuShuttleShape()
                .fill(palette.dropShadow.opacity(0.65))
                .frame(width: length, height: thickness)
                .offset(y: 1.4)

            ZhiliuShuttleShape()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: palette.goldCream, location: 0.00),
                            .init(color: palette.goldLight, location: 0.28),
                            .init(color: palette.goldMid, location: 0.68),
                            .init(color: palette.goldDeep, location: 1.00)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: length, height: thickness)
                .overlay(
                    ZhiliuShuttleShape()
                        .strokeBorder(palette.goldCream.opacity(0.84), lineWidth: 0.55)
                )

            // Recessed central weft bobbin eye (`梭眼`)
            Capsule(style: .continuous)
                .fill(palette.wellTop)
                .frame(width: length * 0.34, height: thickness * 0.34)
                .overlay(
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: isRunning
                                    ? [palette.emeraldHighlight, palette.emeraldMid]
                                    : [palette.goldCream.opacity(0.85), palette.goldDeep],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .padding(0.9)
                )
        }
    }
}

// MARK: - 2. Tactile Brushed-Brass Micro Shuttle Trigger (`黄铜微梭触发器`)

/// Replaces generic flat `▶` play buttons on every Zhiliu workflow channel.
struct ZhiliuBrassShuttleTrigger: View {
    let palette: JadeInstrumentPalette
    let isHovered: Bool
    let isRunning: Bool
    var width: CGFloat = 22
    var height: CGFloat = 11.5
    var reduceMotion: Bool = false

    var body: some View {
        ZStack {
            // Milled slot bed beneath shuttle
            Capsule(style: .continuous)
                .fill(palette.wellTop)
                .frame(width: width + 4, height: height + 3.5)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: palette.isCeladon
                                    ? [palette.bezelInner, Color.white.opacity(palette.isDark ? 0.16 : 0.88)]
                                    : [Color.black.opacity(0.92), palette.goldMid.opacity(0.28)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.72
                        )
                )

            // 3D chamfered brass weaver's shuttle gliding slightly forward on hover
            ZStack {
                ZhiliuShuttleShape()
                    .fill(palette.brushedGoldVertical)
                    .frame(width: width, height: height)
                    .overlay(
                        ZhiliuShuttleShape()
                            .strokeBorder(
                                isHovered ? palette.goldCream : palette.goldLight.opacity(0.75),
                                lineWidth: isHovered ? 0.75 : 0.55
                            )
                    )
                    .shadow(color: palette.dropShadow.opacity(0.68), radius: 1.8, y: 1.0)

                // Authentic elongated milled bobbin slit carrying fine weft filament (`梭眼长槽`, never an eye-dot)
                Capsule(style: .continuous)
                    .fill(palette.wellTop)
                    .frame(width: width * 0.46, height: max(2.3, height * 0.24))
                    .overlay(
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: isRunning
                                        ? [palette.emeraldHighlight, palette.emeraldMid]
                                        : (isHovered
                                            ? [palette.goldCream, palette.goldLight]
                                            : [palette.goldMid.opacity(0.85), palette.goldBronzeShadow]),
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .padding(0.55)
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(palette.goldBronzeShadow.opacity(0.55), lineWidth: 0.35)
                    )
            }
            .offset(x: isHovered ? 1.8 : 0)
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isHovered)
        }
        .frame(width: width + 5, height: height + 4)
        .allowsHitTesting(false)
    }
}

// MARK: - 3. Serial Weft-Filament Step Chain (`串行经纬算子珠链`)

/// Renders a workflow's serial operator chain (`A —●— B —●— C`) along a taut brushed champagne-gold wire.
/// Supports both ready-state operator wells/beads and live Compartment State 02 shuttle-in-transit telemetry.
struct ZhiliuSerialWeftChain: View {
    enum Density {
        case microBeads
        case iconWells(wellSize: CGFloat, iconSize: CGFloat)
        case liveTransit(activeIndex: Int, totalSteps: Int)
    }

    let stepIcons: [String]
    let totalSteps: Int
    let maxVisible: Int
    let density: Density
    let palette: JadeInstrumentPalette

    var body: some View {
        switch density {
        case .microBeads:
            microBeadsStrip
        case .iconWells(let wellSize, let iconSize):
            iconWellsStrip(wellSize: wellSize, iconSize: iconSize)
        case .liveTransit(let activeIndex, let total):
            liveTransitStrip(activeIndex: activeIndex, totalSteps: max(1, total))
        }
    }

    private var microBeadsStrip: some View {
        let count = min(maxVisible, max(1, totalSteps))
        return HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { idx in
                if idx > 0 {
                    Rectangle()
                        .fill(LinearGradient(colors: [palette.goldDeep, palette.goldLight, palette.goldDeep], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 6, height: 0.9)
                }
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [palette.goldCream, palette.goldMid, palette.goldDeep],
                            center: UnitPoint(x: 0.30, y: 0.28),
                            startRadius: 0.1,
                            endRadius: 3.0
                        )
                    )
                    .frame(width: 4.5, height: 4.5)
                    .overlay(Circle().strokeBorder(palette.goldBronzeShadow.opacity(0.6), lineWidth: 0.4))
            }
            if totalSteps > count {
                Text("+\(totalSteps - count)")
                    .font(.system(size: 7.8, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.tertiaryInk)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.leading, 3)
            }
        }
        .allowsHitTesting(false)
    }

    private func iconWellsStrip(wellSize: CGFloat, iconSize: CGFloat) -> some View {
        let displayed = Array(stepIcons.prefix(maxVisible))
        return HStack(spacing: 0) {
            if displayed.isEmpty {
                microBeadsStrip
            } else {
                ForEach(Array(displayed.enumerated()), id: \.offset) { idx, rawIcon in
                    if idx > 0 {
                        // Taut brushed champagne-gold weft filament linking serial steps
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [palette.goldDeep.opacity(0.70), palette.goldLight.opacity(0.90), palette.goldDeep.opacity(0.70)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 6, height: 1.0)
                    }
                    let icon = JadeIconName.resolve(rawIcon, fallback: .flow)
                    ZStack {
                        RoundedRectangle(cornerRadius: max(3.5, wellSize * 0.28), style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: palette.isCeladon
                                        ? [palette.raisedCardTop, palette.shellMid]
                                        : [palette.shellTop, palette.wellTop],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: max(3.5, wellSize * 0.28), style: .continuous)
                                    .strokeBorder(palette.goldMid.opacity(palette.isCeladon ? 0.50 : 0.36), lineWidth: 0.65)
                            )
                        JadeIcon(
                            name: icon,
                            size: iconSize,
                            style: .engraved,
                            monochromeColor: palette.isCeladon && !palette.isDark ? palette.primaryInk.opacity(0.86) : palette.goldCream.opacity(0.90)
                        )
                    }
                    .frame(width: wellSize, height: wellSize)
                }
                if totalSteps > displayed.count {
                    Text("+\(totalSteps - displayed.count)")
                        .font(.system(size: 8.0, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.leading, 3.5)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func liveTransitStrip(activeIndex: Int, totalSteps: Int) -> some View {
        let nodeCount = min(5, max(1, totalSteps))
        let clampedActive = min(nodeCount - 1, max(0, activeIndex))

        return HStack(spacing: 0) {
            ForEach(0..<nodeCount, id: \.self) { idx in
                if idx > 0 {
                    let wireLit = idx <= clampedActive
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: wireLit
                                    ? [palette.emeraldMid, palette.goldCream, palette.amberHighlight]
                                    : [palette.goldDeep.opacity(0.45), palette.goldMid.opacity(0.32)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(maxWidth: .infinity, minHeight: wireLit ? 1.8 : 1.1, maxHeight: wireLit ? 1.8 : 1.1)
                }

                let rawIcon = idx < stepIcons.count ? stepIcons[idx] : "flow"
                let icon = JadeIconName.resolve(rawIcon, fallback: .flow)

                if idx < clampedActive {
                    // Completed step: seated emerald cabochon jewel with engraved tick
                    ZStack {
                        JadeInstrumentJewel(tone: .emerald, palette: palette, diameter: 14, lit: true, colletRing: true)
                        JadeIcon(name: icon, size: 7.5, style: .engraved, monochromeColor: Color.white.opacity(0.95))
                    }
                } else if idx == clampedActive {
                    // Active step: 3D Brass Shuttle mid-flight atop warm amber glow
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [palette.amberMid.opacity(0.55), palette.amberMid.opacity(0.0)],
                                    center: .center,
                                    startRadius: 2,
                                    endRadius: 17
                                )
                            )
                            .frame(width: 34, height: 34)

                        ZhiliuShuttleShape()
                            .fill(palette.brushedGoldVertical)
                            .frame(width: 32, height: 18)
                            .overlay(ZhiliuShuttleShape().strokeBorder(palette.goldCream, lineWidth: 0.85))
                            .shadow(color: palette.dropShadow.opacity(0.75), radius: 2.5, y: 1.4)

                        JadeIcon(name: icon, size: 9.5, style: .engraved, monochromeColor: palette.goldBronzeShadow)
                    }
                } else {
                    // Pending step: hollow recessed brass collet ring
                    ZStack {
                        Circle()
                            .fill(palette.wellTop)
                            .frame(width: 17, height: 17)
                            .overlay(Circle().strokeBorder(palette.goldMid.opacity(0.58), lineWidth: 0.9))
                        JadeIcon(name: icon, size: 8.5, style: .engraved, monochromeColor: palette.secondaryInk.opacity(0.72))
                    }
                }
            }
        }
        .frame(height: 28)
        .allowsHitTesting(false)
    }
}

// MARK: - 4. Machined Recessed Weft-Track Workflow Channel (`沉槽经纬金轨`)

/// Tactile recessed horological channel carrying one serial workflow (`status jewel + title + weft chain + brass shuttle`).
struct ZhiliuWeftTrackChannel: View {
    let item: JadeFlowDeckItem
    let palette: JadeInstrumentPalette
    let isHovered: Bool
    var showStepIcons: Bool = true
    var maxStepIcons: Int = 3
    var showDuration: Bool = true
    var compact: Bool = false
    var reduceMotion: Bool = false
    let resolveText: (String) -> String
    let action: () -> Void

    var body: some View {
        let isRunning = item.lastRunState == .running
        let radius: CGFloat = compact ? 9 : 11
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            HStack(spacing: compact ? 5.5 : 7) {
                leadingStatusMarker

                Text(resolveText(item.name))
                    .font(.system(size: compact ? 10.2 : 10.8, weight: .semibold))
                    .foregroundStyle(isRunning ? (palette.isCeladon && !palette.isDark ? palette.primaryInk : palette.goldCream) : palette.primaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if showStepIcons {
                    ZhiliuSerialWeftChain(
                        stepIcons: item.stepIconNames,
                        totalSteps: item.stepCount,
                        maxVisible: maxStepIcons,
                        density: compact ? .microBeads : .iconWells(wellSize: 15, iconSize: 8.5),
                        palette: palette
                    )
                }

                if showDuration, let duration = item.lastRunDurationLabel, !duration.isEmpty, !isHovered {
                    Text(duration)
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                }

                ZhiliuBrassShuttleTrigger(
                    palette: palette,
                    isHovered: isHovered,
                    isRunning: isRunning,
                    width: compact ? 17 : 21,
                    height: compact ? 9.5 : 11,
                    reduceMotion: reduceMotion
                )
            }
            .padding(.horizontal, compact ? 7 : 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                ZStack {
                    JadeInstrumentRecessedWell(
                        shape: shape,
                        palette: palette,
                        overhangHeight: compact ? 4.0 : 5.5
                    )

                    if isRunning {
                        shape
                            .strokeBorder(palette.emeraldMid.opacity(0.72), lineWidth: 1.0)
                    } else if isHovered {
                        shape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [palette.goldCream.opacity(0.82), palette.goldMid.opacity(0.42)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.95
                            )
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .accessibilityLabel(resolveText(item.name))
    }

    @ViewBuilder
    private var leadingStatusMarker: some View {
        if let state = item.lastRunState {
            switch state {
            case .running:
                JadeInstrumentJewel(tone: .emerald, palette: palette, diameter: compact ? 6.5 : 7.5, lit: true, colletRing: true)
            case .succeeded:
                JadeInstrumentJewel(tone: .emerald, palette: palette, diameter: compact ? 6.0 : 6.8, lit: true, colletRing: false)
            case .failed:
                JadeInstrumentJewel(tone: .cinnabar, palette: palette, diameter: compact ? 6.0 : 6.8, lit: true, colletRing: false)
            case .cancelled:
                JadeInstrumentJewel(tone: .amber, palette: palette, diameter: compact ? 6.0 : 6.8, lit: true, colletRing: false)
            }
        } else if item.isPinned {
            // Solid brass retention stud for pinned workflows with no run history yet
            Circle()
                .fill(
                    RadialGradient(
                        colors: [palette.goldCream, palette.goldLight, palette.goldDeep],
                        center: UnitPoint(x: 0.30, y: 0.26),
                        startRadius: 0.1,
                        endRadius: 4.0
                    )
                )
                .frame(width: compact ? 6.0 : 6.8, height: compact ? 6.0 : 6.8)
                .overlay(Circle().strokeBorder(palette.goldBronzeShadow.opacity(0.65), lineWidth: 0.5))
        } else {
            // Quiet hollow brass eyelet
            Circle()
                .strokeBorder(palette.goldMid.opacity(0.68), lineWidth: 1.0)
                .frame(width: compact ? 6.0 : 6.8, height: compact ? 6.0 : 6.8)
        }
    }
}

// MARK: - 5. Cinnabar-Inset CNC Emergency Stop Shuttle Latch (`止梭推闩`)

/// Deployed on the trailing flank of Compartment State 02 to immediately cancel an active workflow run.
struct ZhiliuStopShuttleLatch: View {
    let label: String
    let palette: JadeInstrumentPalette
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        let cageShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let rockerShape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)

        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    // CNC chamfered brushed-brass protection cage
                    cageShape
                        .fill(palette.brushedGoldVertical)
                        .overlay(cageShape.strokeBorder(palette.goldCream.opacity(0.84), lineWidth: 0.8))
                        .shadow(color: palette.dropShadow.opacity(0.75), radius: 2.5, y: 1.4)

                    // Milled recess & 3D dual-beveled Cinnabar enamel stop paddle
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .fill(palette.wellTop)
                        .padding(3.5)

                    rockerShape
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: palette.cinnabarHighlight, location: 0.00),
                                    .init(color: palette.cinnabarMid, location: 0.42),
                                    .init(color: palette.cinnabarDeep, location: 1.00)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay {
                            // Milled horizontal finger-grip ridges
                            VStack(spacing: 2.6) {
                                ForEach(0..<3, id: \.self) { _ in
                                    Rectangle()
                                        .fill(Color.black.opacity(0.32))
                                        .frame(width: 14, height: 0.9)
                                        .overlay(
                                            Rectangle()
                                                .fill(Color.white.opacity(0.30))
                                                .frame(height: 0.45)
                                                .offset(y: 0.65)
                                        )
                                }
                            }
                        }
                        .overlay(
                            rockerShape.strokeBorder(
                                isHovered ? palette.cinnabarHighlight : palette.goldCream.opacity(0.45),
                                lineWidth: 0.75
                            )
                        )
                        .padding(5.5)
                }
                .frame(width: 38, height: 34)
                .scaleEffect(isPressed ? 0.94 : 1.0)

                Text(label)
                    .font(.system(size: 7.8, weight: .bold, design: .rounded))
                    .tracking(0.65)
                    .foregroundStyle(palette.cinnabarHighlight)
                    .lineLimit(1)
            }
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        .accessibilityLabel(label)
    }
}

// MARK: - 6. Bespoke Jacquard Loom Plate Mist Shutter (`提花织板双开迷雾闭闸`)

/// Mechanical privacy deformation for Zhiliu ("Deformation is State"): dual CNC grooved Jacquard plates close
/// flush across a horizontal champagne-gold weft seam, locked by a central brass loom-shuttle seal medallion.
struct ZhiliuMistShutterView: View {
    let palette: JadeInstrumentPalette
    let cornerRadius: CGFloat
    let caption: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GeometryReader { proxy in
            let w = max(56, proxy.size.width)
            let h = max(56, proxy.size.height)
            let showCaption = h >= 104 && w >= 120
            let sealD = max(34, min(62, min(w, h) * 0.44))

            ZStack {
                if palette.isCeladon {
                    JadeInstrumentCeladonShell(shape: shape, palette: palette, brushedGoldOutline: true)
                } else {
                    JadeInstrumentObsidianShell(palette: palette, cornerRadius: cornerRadius, showsCornerScrews: true)
                }

                // Dual closing grooved Jacquard plates meeting at horizontal gold shuttle seam
                VStack(spacing: 2.5) {
                    jacquardShutterPlate(isTop: true)
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [palette.goldDeep, palette.goldCream, palette.goldMid, palette.goldDeep],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 1.6)
                    jacquardShutterPlate(isTop: false)
                }
                .padding(palette.isCeladon ? 10 : 12)
                .allowsHitTesting(false)

                // Central circular double-bezel Brass Shuttle Privacy Seal
                VStack(spacing: showCaption ? 5 : 0) {
                    ZStack {
                        Circle()
                            .fill(palette.conicGoldGradient)
                            .frame(width: sealD, height: sealD)
                            .shadow(color: palette.dropShadow.opacity(0.68), radius: 3.2, y: 1.8)

                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: palette.isCeladon
                                        ? [palette.raisedCardTop, palette.wellTop]
                                        : [palette.shellTop, palette.wellTop],
                                    center: UnitPoint(x: 0.32, y: 0.28),
                                    startRadius: 1,
                                    endRadius: sealD * 0.54
                                )
                            )
                            .frame(width: sealD - 5.2, height: sealD - 5.2)
                            .overlay(Circle().strokeBorder(palette.goldBronzeShadow.opacity(0.60), lineWidth: 0.7))

                        JadeIcon(
                            name: .mistVeil,
                            size: max(13, sealD * 0.36),
                            style: .engraved,
                            monochromeColor: palette.isCeladon && !palette.isDark ? palette.warmGoldInk : palette.goldCream
                        )
                    }

                    if showCaption {
                        Text(caption)
                            .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                            .tracking(0.55)
                            .foregroundStyle(palette.isCeladon ? palette.secondaryInk : palette.warmGoldInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                    }
                }
            }
            .frame(width: w, height: h)
            .clipShape(shape)
        }
        .accessibilityLabel(caption)
    }

    private func jacquardShutterPlate(isTop: Bool) -> some View {
        let plateShape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return plateShape
            .fill(
                LinearGradient(
                    colors: isTop
                        ? [palette.raisedCardTop, palette.shellMid]
                        : [palette.shellTop, palette.shellBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                // Fine vertical milled warp-thread grooves across the Jacquard shutter plate
                Canvas { ctx, sz in
                    var lines = Path()
                    var x: CGFloat = 7
                    while x < sz.width - 5 {
                        lines.move(to: CGPoint(x: x, y: 3))
                        lines.addLine(to: CGPoint(x: x, y: sz.height - 3))
                        x += 7.5
                    }
                    ctx.stroke(lines, with: .color(palette.silkRule.opacity(0.85)), lineWidth: 0.6)
                }
                .clipShape(plateShape)
            }
            .overlay(plateShape.strokeBorder(palette.silkRule, lineWidth: 0.72))
    }
}
