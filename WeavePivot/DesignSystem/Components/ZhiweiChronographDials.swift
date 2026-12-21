import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - 1×1 Pocket Chronograph (`1×1 掌中司辰` — Top Knurled Crown + Tachymeter + Digital `24:18`)

/// Concave obsidian-gold pocket chronograph matching Prototype Image 3 `1×1`:
/// - Protruding top diamond-knurled brushed-brass chronograph pusher crown (tapping physically depresses & starts/pauses timer!)
/// - Conic-brushed gold bezel framing a recessed tachymeter chapter track (`60 TACHYMETRE 400 … 65`)
/// - 12 sculpted gold baton hour markers & crisp tabular timer readout (`24:18`)
struct ZhiweiPocketChronograph1x1: View {
    let displayText: String
    let progress: Double
    let isRunning: Bool
    let isAlert: Bool
    let style: ZhiweiInstrumentStyle
    let reduceMotion: Bool
    let tooltip: String
    let onToggleTimer: () -> Void

    @State private var isCrownPressed = false

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let crownH = max(8.5, h * 0.088)
            let dialD = min(w * 0.86, (h - crownH) * 0.96)

            VStack(spacing: -2.0) {
                // Top protruding knurled brushed-brass stopwatch pusher crown + turned stem neck
                VStack(spacing: 0) {
                    ZhiweiKnurledCrownCap(
                        width: max(15, dialD * 0.205),
                        height: crownH * 0.84,
                        style: style
                    )
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [style.goldDeep, style.goldCream, style.goldBronzeShadow],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(7, dialD * 0.095), height: max(3.5, crownH * 0.36))
                }
                .offset(y: isCrownPressed ? 2.2 : 0)
                .zIndex(1)

                // Concave chronograph dial body
                ZStack {
                    Canvas { ctx, sz in
                        let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                        let outerR = min(sz.width, sz.height) * 0.49
                        let bezelW = max(3.6, outerR * 0.095)
                        let tachyOuterR = outerR - bezelW
                        let dialInnerR = tachyOuterR * 0.77

                        // Grounded shadow + conic-brushed champagne-gold outer case rim
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: c.x - outerR - 1.2, y: c.y - outerR + 1.8, width: (outerR + 1.2) * 2, height: (outerR + 1.2) * 2)),
                            with: .color(Color.black.opacity(0.88))
                        )
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)),
                            with: .conicGradient(
                                Gradient(stops: [
                                    .init(color: style.goldCream, location: 0.00),
                                    .init(color: style.goldDeep, location: 0.18),
                                    .init(color: style.goldLight, location: 0.36),
                                    .init(color: style.goldBronzeShadow, location: 0.58),
                                    .init(color: style.goldCream, location: 0.80),
                                    .init(color: style.goldCream, location: 1.00)
                                ]),
                                center: c,
                                angle: .degrees(-45)
                            )
                        )

                        // Dark tachymeter bezel channel + etched scale numerals (`60`, `400`, `300`, `200`, `140`, `100`, `80`, `70`)
                        let tachyRect = CGRect(x: c.x - tachyOuterR, y: c.y - tachyOuterR, width: tachyOuterR * 2, height: tachyOuterR * 2)
                        ctx.fill(Path(ellipseIn: tachyRect), with: .color(Color(red: 0.055, green: 0.058, blue: 0.068)))

                        let tachyMidR = (tachyOuterR + dialInnerR) * 0.50
                        let tachyMarks: [(Double, String)] = [
                            (0, "60"), (44, "400"), (84, "240"), (124, "180"),
                            (162, "120"), (204, "100"), (248, "85"), (292, "75"), (330, "65")
                        ]
                        for (deg, text) in tachyMarks {
                            let rad = (deg - 90.0) * .pi / 180.0
                            let pt = CGPoint(x: c.x + cos(rad) * tachyMidR, y: c.y + sin(rad) * tachyMidR)
                            // Flip lower hemisphere labels 180° so `120` / `100` read right-side-up around bottom arc!
                            let isBottomArc = deg > 110 && deg < 255
                            let textRot = isBottomArc ? (rad - .pi / 2.0) : (rad + .pi / 2.0)
                            ctx.drawLayer { tCtx in
                                tCtx.translateBy(x: pt.x, y: pt.y)
                                tCtx.rotate(by: .radians(textRot))
                                tCtx.draw(
                                    Text(text)
                                        .font(.system(size: max(4.6, outerR * 0.108), weight: .medium, design: .rounded))
                                        .foregroundStyle(style.warmGoldInk.opacity(0.84)),
                                    at: .zero
                                )
                            }
                        }

                        // Fine tachymeter perimeter ticks
                        for i in 0..<60 {
                            let a = (Double(i) / 60.0) * .pi * 2.0 - .pi / 2.0
                            let isMajor = i % 5 == 0
                            let len: CGFloat = isMajor ? 2.6 : 1.3
                            var tk = Path()
                            tk.move(to: CGPoint(x: c.x + cos(a) * (dialInnerR + 0.8), y: c.y + sin(a) * (dialInnerR + 0.8)))
                            tk.addLine(to: CGPoint(x: c.x + cos(a) * (dialInnerR + 0.8 + len), y: c.y + sin(a) * (dialInnerR + 0.8 + len)))
                            ctx.stroke(tk, with: .color(style.goldMid.opacity(isMajor ? 0.65 : 0.30)), lineWidth: 0.5)
                        }

                        // Deep recessed concave matte-obsidian inner dial
                        let innerRect = CGRect(x: c.x - dialInnerR, y: c.y - dialInnerR, width: dialInnerR * 2, height: dialInnerR * 2)
                        ctx.fill(
                            Path(ellipseIn: innerRect),
                            with: .radialGradient(
                                Gradient(colors: [
                                    Color(red: 0.145, green: 0.152, blue: 0.168),
                                    Color(red: 0.062, green: 0.066, blue: 0.078),
                                    Color(red: 0.028, green: 0.032, blue: 0.040)
                                ]),
                                center: CGPoint(x: c.x, y: c.y + dialInnerR * 0.22),
                                startRadius: 2,
                                endRadius: dialInnerR * 1.05
                            )
                        )
                        ctx.stroke(Path(ellipseIn: innerRect), with: .color(style.goldMid.opacity(0.72)), lineWidth: 0.95)

                        // Progress arc etched smoothly around the inner bezel ring when running
                        if isRunning || progress > 0.02 {
                            var prog = Path()
                            prog.addArc(
                                center: c,
                                radius: dialInnerR - 1.2,
                                startAngle: .degrees(-90),
                                endAngle: .degrees(-90 + 360 * max(0.04, min(1.0, progress))),
                                clockwise: false
                            )
                            ctx.stroke(
                                prog,
                                with: .color(isAlert ? style.amberMid : style.goldCream.opacity(0.88)),
                                style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                            )
                        }

                        // 12 sculpted 3D applied brushed-gold baton hour indices (slightly shorter at 3 & 9 for `24:18` clearance)
                        for i in 0..<12 {
                            let a = (Double(i) / 12.0) * .pi * 2.0 - .pi / 2.0
                            let isCard = i % 3 == 0
                            let isHorizontalCard = (i == 3 || i == 9)
                            let len: CGFloat = isHorizontalCard ? dialInnerR * 0.13 : (isCard ? dialInnerR * 0.19 : dialInnerR * 0.14)
                            let p0 = CGPoint(x: c.x + cos(a) * (dialInnerR - 3.0 - len), y: c.y + sin(a) * (dialInnerR - 3.0 - len))
                            let p1 = CGPoint(x: c.x + cos(a) * (dialInnerR - 3.0), y: c.y + sin(a) * (dialInnerR - 3.0))
                            var baton = Path()
                            baton.move(to: p0)
                            baton.addLine(to: p1)
                            ctx.stroke(
                                baton.applying(CGAffineTransform(translationX: 0.6, y: 0.9)),
                                with: .color(Color.black.opacity(0.80)),
                                style: StrokeStyle(lineWidth: isCard ? 1.85 : 1.15, lineCap: .round)
                            )
                            ctx.stroke(
                                baton,
                                with: .color(isCard ? style.goldLight : style.goldMid.opacity(0.86)),
                                style: StrokeStyle(lineWidth: isCard ? 1.65 : 1.0, lineCap: .round)
                            )
                            ctx.stroke(
                                baton,
                                with: .color(style.goldCream.opacity(0.90)),
                                style: StrokeStyle(lineWidth: isCard ? 0.60 : 0.40, lineCap: .round)
                            )
                        }

                        // Subtle arched sapphire crystal optical glaze sweeping top-left quadrant (zero .clear!)
                        ctx.drawLayer { glCtx in
                            glCtx.clip(to: Path(ellipseIn: innerRect))
                            let arcRect = CGRect(x: c.x - dialInnerR * 1.15, y: c.y - dialInnerR * 1.35, width: dialInnerR * 2.1, height: dialInnerR * 1.45)
                            glCtx.fill(
                                Path(ellipseIn: arcRect),
                                with: .linearGradient(
                                    Gradient(colors: [Color.white.opacity(0.085), Color.white.opacity(0.018), Color.white.opacity(0.0)]),
                                    startPoint: CGPoint(x: c.x - dialInnerR * 0.6, y: c.y - dialInnerR),
                                    endPoint: CGPoint(x: c.x + dialInnerR * 0.2, y: c.y + dialInnerR * 0.05)
                                )
                            )
                        }
                    }

                    // Crisp watchmaker tabular time readout (`24:18`) with generous breathing room inside baton markers
                    Text(displayText)
                        .font(.system(size: max(12.5, dialD * 0.175), weight: .regular, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isAlert ? style.amberHighlight : style.goldCream)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(width: dialD, height: dialD)
            }
            .frame(width: w, height: h)
            .contentShape(Circle())
            .jadeCursor(.pointer)
            .jadeTooltip(tooltip)
            .accessibilityLabel(tooltip)
            .onTapGesture {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                onToggleTimer()
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                            isCrownPressed = true
                        }
                    }
                    .onEnded { _ in
                        withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                            isCrownPressed = false
                        }
                    }
            )
        }
    }
}

// MARK: - Swiss Tri-Compax Chronograph Dial (`2×1` · `1×2` · `2×2` · `独立知微舱 State 01 ↔ State 02 暖琥珀审批环`)

enum ZhiweiChronographCrownPlacement: Equatable, Sendable {
    case none
    case rightWithPushers
    case topLeftAngled
}

/// Authentic Swiss Tri-Compax 3-subdial chronograph dial with recessed subdials, baton indices,
/// tapered brushed-gold watch hands, optional tachymeter chapter track, optional digital `24:18` readout,
/// optional date/cycle window (`25`/`20`), and State 02 static warm-amber Approval Halo (`0 fps` idle!).
struct ZhiweiTriCompaxChronograph: View {
    let displayText: String?
    let dateWindowText: String?
    let progress: Double
    let isRunning: Bool
    let isApprovalAlert: Bool
    let showsTachymeter: Bool
    let crownPlacement: ZhiweiChronographCrownPlacement
    let style: ZhiweiInstrumentStyle
    let reduceMotion: Bool
    let onCrownTap: () -> Void
    var onDialTap: (() -> Void)? = nil

    @State private var isCrownPressed = false

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let dialSide = crownPlacement == .none ? side : side * 0.94

            ZStack {
                // Optional protruding knurled crown & chronograph pushers
                if crownPlacement == .topLeftAngled {
                    // Compartment top-left 10 o'clock knurled brass crown (`proto-comp.png` signature!)
                    ZhiweiKnurledCrownCap(width: max(12, dialSide * 0.145), height: max(8.5, dialSide * 0.088), style: style)
                        .rotationEffect(.degrees(-56))
                        .offset(
                            x: -dialSide * (isCrownPressed ? 0.39 : 0.415),
                            y: -dialSide * (isCrownPressed ? 0.23 : 0.255)
                        )
                        .onTapGesture { triggerCrown() }
                } else if crownPlacement == .rightWithPushers {
                    // 2×2 Master Console: authentic sculpted 2 & 4 o'clock mushroom pump pushers + 3 o'clock ribbed winding crown!
                    ZhiweiChronoPumpPusher(width: max(8.5, dialSide * 0.105), height: max(6.8, dialSide * 0.075), style: style)
                        .rotationEffect(.degrees(58))
                        .offset(x: dialSide * 0.405, y: -dialSide * 0.228)
                        .onTapGesture { triggerCrown() }

                    ZhiweiKnurledCrownCap(width: max(11.5, dialSide * 0.135), height: max(7.8, dialSide * 0.085), style: style)
                        .rotationEffect(.degrees(90))
                        .offset(x: dialSide * (isCrownPressed ? 0.445 : 0.472), y: 0)
                        .onTapGesture { triggerCrown() }

                    ZhiweiChronoPumpPusher(width: max(8.5, dialSide * 0.105), height: max(6.8, dialSide * 0.075), style: style)
                        .rotationEffect(.degrees(122))
                        .offset(x: dialSide * 0.405, y: dialSide * 0.228)
                        .onTapGesture { triggerCrown() }
                }

                // Main Circular Chronograph Body
                ZStack {
                    Canvas { ctx, sz in
                        let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                        let outerR = min(sz.width, sz.height) * 0.438
                        let bezelW = max(3.6, outerR * (showsTachymeter ? 0.085 : 0.115))
                        let chapterOuterR = outerR - bezelW
                        let dialR = showsTachymeter ? chapterOuterR * 0.80 : chapterOuterR

                        // Grounded shadow + State 02 Incandescent 4-Layer Static Warm-Amber Approval Corona (100% circular, zero box-clip!)
                        if isApprovalAlert {
                            let bloomR = min(sz.width, sz.height) * 0.498
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: c.x - bloomR, y: c.y - bloomR, width: bloomR * 2, height: bloomR * 2)),
                                with: .radialGradient(
                                    Gradient(stops: [
                                        .init(color: style.amberHighlight.opacity(0.95), location: 0.72),
                                        .init(color: style.amberMid.opacity(0.82), location: 0.84),
                                        .init(color: style.amberDeep.opacity(0.42), location: 0.92),
                                        .init(color: style.amberMid.opacity(0.0), location: 1.00)
                                    ]),
                                    center: c,
                                    startRadius: outerR * 0.68,
                                    endRadius: bloomR
                                )
                            )
                        } else {
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: c.x - outerR - 1.5, y: c.y - outerR + 2.0, width: (outerR + 1.5) * 2, height: (outerR + 1.5) * 2)),
                                with: .color(Color.black.opacity(0.88))
                            )
                        }

                        // Conic-brushed champagne-gold outer bezel (or incandescent blazing white-gold/amber ring in State 02)
                        let outerRect = CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)
                        ctx.fill(
                            Path(ellipseIn: outerRect),
                            with: .conicGradient(
                                Gradient(stops: isApprovalAlert
                                    ? [
                                        .init(color: Color.white.opacity(0.98), location: 0.00),
                                        .init(color: style.amberHighlight, location: 0.18),
                                        .init(color: style.amberMid, location: 0.36),
                                        .init(color: Color.white.opacity(0.96), location: 0.54),
                                        .init(color: style.amberMid, location: 0.74),
                                        .init(color: style.amberHighlight, location: 0.88),
                                        .init(color: Color.white.opacity(0.98), location: 1.00)
                                    ]
                                    : [
                                        .init(color: style.goldCream, location: 0.00),
                                        .init(color: style.goldDeep, location: 0.16),
                                        .init(color: style.goldLight, location: 0.34),
                                        .init(color: style.goldBronzeShadow, location: 0.56),
                                        .init(color: style.goldCream, location: 0.78),
                                        .init(color: style.goldCream, location: 1.00)
                                    ]),
                                center: c,
                                angle: .degrees(-45)
                            )
                        )
                        if isApprovalAlert {
                            ctx.stroke(Path(ellipseIn: outerRect.insetBy(dx: 0.8, dy: 0.8)), with: .color(Color.white.opacity(0.85)), lineWidth: 1.4)
                        }

                        // Optional tachymeter chapter track (`2×2`)
                        if showsTachymeter {
                            ctx.fill(Path(ellipseIn: CGRect(x: c.x - chapterOuterR, y: c.y - chapterOuterR, width: chapterOuterR * 2, height: chapterOuterR * 2)), with: .color(Color(red: 0.052, green: 0.056, blue: 0.066)))
                            let midR = (chapterOuterR + dialR) * 0.50
                            for (deg, lbl) in [(0.0, "60"), (42.0, "400"), (84.0, "300"), (130.0, "200"), (180.0, "120"), (235.0, "90"), (295.0, "70")] {
                                let rad = (deg - 90.0) * .pi / 180.0
                                let pt = CGPoint(x: c.x + cos(rad) * midR, y: c.y + sin(rad) * midR)
                                let isBottomArc = deg > 110 && deg < 255
                                let textRot = isBottomArc ? (rad - .pi / 2.0) : (rad + .pi / 2.0)
                                ctx.drawLayer { lCtx in
                                    lCtx.translateBy(x: pt.x, y: pt.y)
                                    lCtx.rotate(by: .radians(textRot))
                                    lCtx.draw(
                                        Text(lbl).font(.system(size: max(4.5, outerR * 0.095), weight: .medium, design: .rounded)).foregroundStyle(style.warmGoldInk.opacity(0.84)),
                                        at: .zero
                                    )
                                }
                            }
                        }

                        // Matte obsidian enamel dial base
                        let dialRect = CGRect(x: c.x - dialR, y: c.y - dialR, width: dialR * 2, height: dialR * 2)
                        ctx.fill(
                            Path(ellipseIn: dialRect),
                            with: .radialGradient(
                                Gradient(colors: [
                                    isApprovalAlert ? Color(red: 0.19, green: 0.125, blue: 0.065) : Color(red: 0.135, green: 0.142, blue: 0.156),
                                    Color(red: 0.042, green: 0.046, blue: 0.056)
                                ]),
                                center: c,
                                startRadius: 2,
                                endRadius: dialR * 1.05
                            )
                        )
                        ctx.stroke(
                            Path(ellipseIn: dialRect),
                            with: .color(isApprovalAlert ? Color.white.opacity(0.95) : style.goldMid.opacity(0.75)),
                            lineWidth: isApprovalAlert ? 2.0 : 0.9
                        )

                        // Inner State 02 glowing amber optical rim wash spilling onto the chapter ticks
                        if isApprovalAlert {
                            ctx.stroke(
                                Path(ellipseIn: dialRect.insetBy(dx: 2.2, dy: 2.2)),
                                with: .color(style.amberHighlight.opacity(0.72)),
                                lineWidth: 3.4
                            )
                            ctx.stroke(
                                Path(ellipseIn: dialRect.insetBy(dx: 5.5, dy: 5.5)),
                                with: .color(style.amberMid.opacity(0.28)),
                                lineWidth: 5.0
                            )
                        }

                        // 60 fine perimeter seconds ticks + 12 sculpted gold hour batons
                        for i in 0..<60 {
                            let a = (Double(i) / 60.0) * .pi * 2.0 - .pi / 2.0
                            let isHour = i % 5 == 0
                            let len: CGFloat = isHour ? dialR * 0.15 : dialR * 0.07
                            var tk = Path()
                            tk.move(to: CGPoint(x: c.x + cos(a) * (dialR - 2.0 - len), y: c.y + sin(a) * (dialR - 2.0 - len)))
                            tk.addLine(to: CGPoint(x: c.x + cos(a) * (dialR - 2.0), y: c.y + sin(a) * (dialR - 2.0)))
                            ctx.stroke(
                                tk,
                                with: .color(isHour ? style.goldCream : style.goldMid.opacity(0.48)),
                                style: StrokeStyle(lineWidth: isHour ? 1.35 : 0.5, lineCap: .round)
                            )
                        }

                        // Three recessed Tri-Compax chronograph subdials with concentric snailed guilloché lathe grooves!
                        let subR = dialR * 0.215
                        let hasDateWithDisplay = (displayText != nil && dateWindowText != nil && !(dateWindowText?.isEmpty ?? true))
                        let subOffsets: [(CGFloat, CGFloat, Double)] = if hasDateWithDisplay {
                            [(-0.37, 0.14, -45), (0.35, 0.27, 130), (-0.02, 0.44, -90 + progress * 360)]
                        } else if displayText != nil {
                            [(-0.38, 0.14, -45), (0.38, 0.14, 120), (0.0, 0.44, -90 + progress * 360)]
                        } else {
                            [(0.0, -0.39, -90 + progress * 360), (-0.39, 0.0, 35), (0.0, 0.39, 150)]
                        }
                        for (ox, oy, handDeg) in subOffsets {
                            let sc = CGPoint(x: c.x + dialR * ox, y: c.y + dialR * oy)
                            let sRect = CGRect(x: sc.x - subR, y: sc.y - subR, width: subR * 2, height: subR * 2)
                            ctx.fill(
                                Path(ellipseIn: sRect),
                                with: .radialGradient(
                                    Gradient(colors: [Color(red: 0.055, green: 0.058, blue: 0.070), Color(red: 0.018, green: 0.020, blue: 0.026)]),
                                    center: sc,
                                    startRadius: 0.5,
                                    endRadius: subR * 1.05
                                )
                            )
                            // Concentric snailed guilloché lathe grooves inside recessed subdial
                            for ringFrac in [0.42, 0.62, 0.80] as [CGFloat] {
                                let rr = subR * ringFrac
                                ctx.stroke(
                                    Path(ellipseIn: CGRect(x: sc.x - rr, y: sc.y - rr, width: rr * 2, height: rr * 2)),
                                    with: .color(Color.white.opacity(0.045)),
                                    lineWidth: 0.35
                                )
                            }
                            // Beveled gold-chamfer subdial perimeter
                            ctx.stroke(
                                Path(ellipseIn: sRect),
                                with: .linearGradient(
                                    Gradient(colors: [style.goldBronzeShadow.opacity(0.85), style.goldCream.opacity(0.62)]),
                                    startPoint: CGPoint(x: sRect.minX, y: sRect.minY),
                                    endPoint: CGPoint(x: sRect.maxX, y: sRect.maxY)
                                ),
                                lineWidth: 0.72
                            )
                            // Micro ticks inside subdial with cardinal weight hierarchy
                            for ti in 0..<12 {
                                let ta = (Double(ti) / 12.0) * .pi * 2.0
                                let isSubCard = ti % 3 == 0
                                let tickLen: CGFloat = isSubCard ? 2.4 : 1.4
                                var st = Path()
                                st.move(to: CGPoint(x: sc.x + cos(ta) * (subR - 0.6 - tickLen), y: sc.y + sin(ta) * (subR - 0.6 - tickLen)))
                                st.addLine(to: CGPoint(x: sc.x + cos(ta) * (subR - 0.6), y: sc.y + sin(ta) * (subR - 0.6)))
                                ctx.stroke(st, with: .color(isSubCard ? style.goldCream.opacity(0.76) : style.goldMid.opacity(0.42)), lineWidth: isSubCard ? 0.58 : 0.38)
                            }
                            // Tapered miniature gold subdial hand + cast shadow + raised pinion
                            let hr = handDeg * .pi / 180.0
                            var sh = Path()
                            sh.move(to: CGPoint(x: sc.x - cos(hr) * 1.5, y: sc.y - sin(hr) * 1.5))
                            sh.addLine(to: CGPoint(x: sc.x + cos(hr) * (subR * 0.74), y: sc.y + sin(hr) * (subR * 0.74)))
                            ctx.stroke(sh.applying(CGAffineTransform(translationX: 0.5, y: 0.7)), with: .color(Color.black.opacity(0.80)), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                            ctx.stroke(sh, with: .color(style.goldCream), style: StrokeStyle(lineWidth: 0.85, lineCap: .round))
                            ctx.fill(Path(ellipseIn: CGRect(x: sc.x - 1.25, y: sc.y - 1.25, width: 2.5, height: 2.5)), with: .color(style.goldCream))
                        }

                        // Optional recessed beveled date / cycle aperture window at 3 o'clock (`25` / `20`)
                        if let dateWindowText, !dateWindowText.isEmpty {
                            let wRect = hasDateWithDisplay
                                ? CGRect(x: c.x + dialR * 0.31, y: c.y - 4.8, width: 13.5, height: 9.6)
                                : CGRect(x: c.x + dialR * 0.28, y: c.y - 5.5, width: 14, height: 11)
                            ctx.fill(Path(roundedRect: wRect, cornerRadius: 1.4), with: .color(Color(red: 0.024, green: 0.028, blue: 0.036)))
                            ctx.stroke(
                                Path(roundedRect: wRect, cornerRadius: 1.4),
                                with: .linearGradient(
                                    Gradient(colors: [style.goldDeep, style.goldCream]),
                                    startPoint: CGPoint(x: wRect.minX, y: wRect.minY),
                                    endPoint: CGPoint(x: wRect.maxX, y: wRect.maxY)
                                ),
                                lineWidth: 0.72
                            )
                            ctx.draw(
                                Text(dateWindowText).font(.system(size: hasDateWithDisplay ? 5.8 : 6.4, weight: .semibold)).monospacedDigit().foregroundStyle(style.goldCream),
                                at: CGPoint(x: wRect.midX, y: wRect.midY)
                            )
                        }

                        // Dual-faceted Dauphine watchmaker gold hour & minute hands
                        let hourAngle = (-142.0 + progress * 30.0) * .pi / 180.0
                        let minAngle = (-36.0 + progress * 140.0) * .pi / 180.0
                        drawDauphineHand(in: &ctx, center: c, angle: hourAngle, length: dialR * 0.50, baseWidth: 2.0, lightColor: style.goldCream, darkColor: style.goldDeep)
                        drawDauphineHand(in: &ctx, center: c, angle: minAngle, length: dialR * 0.74, baseWidth: 1.55, lightColor: Color.white.opacity(0.95), darkColor: style.goldMid)

                        // Central stepped brass pivot boss
                        let bossR: CGFloat = max(2.6, dialR * 0.078)
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: c.x - bossR + 0.5, y: c.y - bossR + 0.9, width: bossR * 2, height: bossR * 2)),
                            with: .color(Color.black.opacity(0.85))
                        )
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: c.x - bossR, y: c.y - bossR, width: bossR * 2, height: bossR * 2)),
                            with: .radialGradient(
                                Gradient(colors: [Color.white.opacity(0.92), style.goldCream, style.goldMid, style.goldDeep]),
                                center: CGPoint(x: c.x - 0.8, y: c.y - 0.8),
                                startRadius: 0.15,
                                endRadius: bossR * 1.25
                            )
                        )

                        // Subtle arched anti-reflective sapphire crystal glass reflection over upper-left dial crescent
                        ctx.drawLayer { glCtx in
                            glCtx.clip(to: Path(ellipseIn: dialRect))
                            let arcRect = CGRect(x: c.x - dialR * 1.15, y: c.y - dialR * 1.38, width: dialR * 2.1, height: dialR * 1.48)
                            glCtx.fill(
                                Path(ellipseIn: arcRect),
                                with: .linearGradient(
                                    Gradient(colors: [Color.white.opacity(0.072), Color.white.opacity(0.015), Color.white.opacity(0.0)]),
                                    startPoint: CGPoint(x: c.x - dialR * 0.6, y: c.y - dialR),
                                    endPoint: CGPoint(x: c.x + dialR * 0.2, y: c.y + dialR * 0.05)
                                )
                            )
                        }
                    }

                    // Crisp tabular timer display (`24:18`) seated in upper dial quadrant (Compartment & 2×2)
                    if let displayText, !displayText.isEmpty {
                        Text(displayText)
                            .font(.system(size: max(9.5, dialSide * 0.118), weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isApprovalAlert ? style.amberHighlight : style.goldCream)
                            .contentTransition(.numericText())
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color(red: 0.04, green: 0.044, blue: 0.052).opacity(0.76), in: RoundedRectangle(cornerRadius: 3))
                            .offset(y: -dialSide * 0.165)
                    }
                }
                .frame(width: dialSide, height: dialSide)
                .contentShape(Circle())
                .jadeCursor(.pointer)
                .onTapGesture {
                    if let onDialTap {
                        onDialTap()
                    } else {
                        triggerCrown()
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }

    private func triggerCrown() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
            isCrownPressed = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                isCrownPressed = false
            }
        }
        onCrownTap()
    }

    private func drawDauphineHand(
        in ctx: inout GraphicsContext,
        center: CGPoint,
        angle: Double,
        length: CGFloat,
        baseWidth: CGFloat,
        lightColor: Color,
        darkColor: Color
    ) {
        let perp = angle + .pi / 2.0
        let tip = CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length)
        let tail = CGPoint(x: center.x - cos(angle) * 5.0, y: center.y - sin(angle) * 5.0)
        let leftBase = CGPoint(x: center.x + cos(perp) * baseWidth, y: center.y + sin(perp) * baseWidth)
        let rightBase = CGPoint(x: center.x - cos(perp) * baseWidth, y: center.y - sin(perp) * baseWidth)

        var full = Path()
        full.move(to: tail)
        full.addLine(to: leftBase)
        full.addLine(to: tip)
        full.addLine(to: rightBase)
        full.closeSubpath()
        ctx.fill(full.applying(CGAffineTransform(translationX: 0.9, y: 1.5)), with: .color(Color.black.opacity(0.78)))

        // Faceted Dauphine watch hand: bright upper-left bevel + shaded lower-right bevel
        var leftFacet = Path()
        leftFacet.move(to: tail)
        leftFacet.addLine(to: leftBase)
        leftFacet.addLine(to: tip)
        leftFacet.closeSubpath()
        ctx.fill(leftFacet, with: .color(lightColor))

        var rightFacet = Path()
        rightFacet.move(to: tail)
        rightFacet.addLine(to: tip)
        rightFacet.addLine(to: rightBase)
        rightFacet.closeSubpath()
        ctx.fill(rightFacet, with: .color(darkColor))
    }
}

/// Sculpted mushroom pump-pusher (2 o'clock & 4 o'clock chronograph start/reset pushers).
struct ZhiweiChronoPumpPusher: View {
    let width: CGFloat
    let height: CGFloat
    let style: ZhiweiInstrumentStyle

    var body: some View {
        VStack(spacing: -0.5) {
            RoundedRectangle(cornerRadius: 2.0, style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: style.goldDeep, location: 0.00),
                            .init(color: style.goldCream, location: 0.30),
                            .init(color: style.goldLight, location: 0.62),
                            .init(color: style.goldBronzeShadow, location: 1.00)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: width, height: height * 0.56)
                .overlay(RoundedRectangle(cornerRadius: 2.0, style: .continuous).strokeBorder(style.goldCream.opacity(0.55), lineWidth: 0.45))

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [style.goldBronzeShadow, style.goldLight, style.goldDeep],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: width * 0.52, height: height * 0.48)
        }
        .shadow(color: Color.black.opacity(0.80), radius: 1.8, x: 0, y: 1.1)
    }
}

/// Sculpted vertical-fluted brushed champagne-gold stopwatch pusher crown cap with paired shadow/specular ridges.
struct ZhiweiKnurledCrownCap: View {
    let width: CGFloat
    let height: CGFloat
    let style: ZhiweiInstrumentStyle

    var body: some View {
        let capShape = RoundedRectangle(cornerRadius: 2.2, style: .continuous)
        ZStack {
            capShape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: style.goldDeep, location: 0.00),
                            .init(color: style.goldCream, location: 0.28),
                            .init(color: style.goldLight, location: 0.56),
                            .init(color: style.goldBronzeShadow, location: 1.00)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: width, height: height)
                .overlay {
                    Canvas { ctx, sz in
                        var darkRibs = Path()
                        var lightRibs = Path()
                        var x: CGFloat = 1.8
                        while x < sz.width - 1.4 {
                            darkRibs.move(to: CGPoint(x: x, y: 0.5))
                            darkRibs.addLine(to: CGPoint(x: x, y: sz.height - 0.5))
                            lightRibs.move(to: CGPoint(x: x + 0.85, y: 0.6))
                            lightRibs.addLine(to: CGPoint(x: x + 0.85, y: sz.height - 0.6))
                            x += 2.2
                        }
                        ctx.stroke(darkRibs, with: .color(style.goldBronzeShadow.opacity(0.75)), lineWidth: 0.72)
                        ctx.stroke(lightRibs, with: .color(style.goldCream.opacity(0.45)), lineWidth: 0.48)
                    }
                    .clipShape(capShape)
                }
                .overlay(capShape.strokeBorder(style.goldCream.opacity(0.62), lineWidth: 0.55))
        }
        .shadow(color: Color.black.opacity(0.80), radius: 2.0, x: 0, y: 1.2)
    }
}

// MARK: - Control Center Song Celadon Porcelain Chronograph Dial (`控制中心 2×2 青瓷司辰盘`)

struct ZhiweiCeladonChronographDial: View {
    let progress: Double
    let diameter: CGFloat
    let style: ZhiweiInstrumentStyle

    var body: some View {
        Canvas { ctx, sz in
            let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
            let outerR = min(sz.width, sz.height) * 0.48
            let rimW = max(4.4, outerR * 0.158)
            let innerR = outerR - rimW

            // Soft celadon ambient cast shadow
            ctx.fill(
                Path(ellipseIn: CGRect(x: c.x - outerR + 0.8, y: c.y - outerR + 2.8, width: outerR * 2, height: outerR * 2)),
                with: .color(style.dropShadow.opacity(style.isDark ? 0.64 : 0.44))
            )

            // Glossy translucent Song celadon outer glass bezel ring
            let outerRect = CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)
            ctx.fill(
                Path(ellipseIn: outerRect),
                with: .linearGradient(
                    Gradient(colors: style.isDark
                        ? [Color(red: 0.30, green: 0.47, blue: 0.42), Color(red: 0.11, green: 0.21, blue: 0.19)]
                        : [Color(red: 0.96, green: 0.99, blue: 0.98), Color(red: 0.66, green: 0.82, blue: 0.77)]),
                    startPoint: CGPoint(x: c.x - outerR, y: c.y - outerR),
                    endPoint: CGPoint(x: c.x + outerR, y: c.y + outerR)
                )
            )
            ctx.stroke(Path(ellipseIn: outerRect), with: .color(Color.white.opacity(style.isDark ? 0.28 : 0.94)), lineWidth: 1.0)

            // Concave pale celadon porcelain dial face
            let innerRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
            ctx.drawLayer { layer in
                layer.clip(to: Path(ellipseIn: innerRect))
                layer.fill(
                    Path(ellipseIn: innerRect),
                    with: .radialGradient(
                        Gradient(colors: style.isDark
                            ? [Color(red: 0.24, green: 0.38, blue: 0.34), Color(red: 0.11, green: 0.21, blue: 0.18)]
                            : [Color(red: 0.96, green: 0.988, blue: 0.976), Color(red: 0.85, green: 0.925, blue: 0.900)]),
                        center: CGPoint(x: c.x - innerR * 0.22, y: c.y - innerR * 0.22),
                        startRadius: 1,
                        endRadius: innerR * 1.15
                    )
                )
                // Soft inner upper-left dish wall shadow
                layer.stroke(
                    Path(ellipseIn: innerRect.offsetBy(dx: 1.5, dy: 1.8)),
                    with: .color(style.isDark ? Color.black.opacity(0.42) : Color(red: 0.38, green: 0.58, blue: 0.52).opacity(0.32)),
                    lineWidth: 2.8
                )
            }
            ctx.stroke(Path(ellipseIn: innerRect), with: .color(style.isDark ? Color.black.opacity(0.40) : Color(red: 0.45, green: 0.65, blue: 0.59).opacity(0.48)), lineWidth: 0.9)

            // 60 micro ticks + 12 brushed champagne-gold baton indices
            for i in 0..<60 {
                let a = (Double(i) / 60.0) * .pi * 2.0 - .pi / 2.0
                let isHour = i % 5 == 0
                let len: CGFloat = isHour ? innerR * 0.17 : innerR * 0.08
                var tk = Path()
                tk.move(to: CGPoint(x: c.x + cos(a) * (innerR - 2.2 - len), y: c.y + sin(a) * (innerR - 2.2 - len)))
                tk.addLine(to: CGPoint(x: c.x + cos(a) * (innerR - 2.2), y: c.y + sin(a) * (innerR - 2.2)))
                ctx.stroke(
                    tk,
                    with: .color(isHour ? style.goldMid : style.secondaryInk.opacity(0.38)),
                    style: StrokeStyle(lineWidth: isHour ? 1.45 : 0.55, lineCap: .round)
                )
            }

            // Brushed champagne-gold paired 3D watch hands (12 o'clock upright pointer + progress sweep hand) with soft porcelain shadow
            let uprightAngle = -90.0 * .pi / 180.0
            let sweepAngle = (-90.0 + max(0.08, progress) * 360.0) * .pi / 180.0
            let upTip = CGPoint(x: c.x + cos(uprightAngle) * (innerR * 0.64), y: c.y + sin(uprightAngle) * (innerR * 0.64))
            var upHand = Path()
            upHand.move(to: c)
            upHand.addLine(to: upTip)
            ctx.stroke(upHand.applying(CGAffineTransform(translationX: 1.2, y: 1.8)), with: .color(style.dropShadow.opacity(0.52)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            ctx.stroke(upHand, with: .color(style.goldMid), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            ctx.stroke(upHand, with: .color(style.goldCream.opacity(0.85)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))

            let swTip = CGPoint(x: c.x + cos(sweepAngle) * (innerR * 0.50), y: c.y + sin(sweepAngle) * (innerR * 0.50))
            var swHand = Path()
            swHand.move(to: c)
            swHand.addLine(to: swTip)
            ctx.stroke(swHand.applying(CGAffineTransform(translationX: 1.0, y: 1.6)), with: .color(style.dropShadow.opacity(0.42)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            ctx.stroke(swHand, with: .color(style.goldLight), style: StrokeStyle(lineWidth: 1.55, lineCap: .round))

            // Raised brushed-gold central arbor jewel
            let capR: CGFloat = max(3.6, innerR * 0.12)
            ctx.fill(
                Path(ellipseIn: CGRect(x: c.x - capR + 0.6, y: c.y - capR + 1.2, width: capR * 2, height: capR * 2)),
                with: .color(style.dropShadow.opacity(0.50))
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: c.x - capR, y: c.y - capR, width: capR * 2, height: capR * 2)),
                with: .radialGradient(
                    Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep]),
                    center: CGPoint(x: c.x - 1, y: c.y - 1),
                    startRadius: 0.2,
                    endRadius: capR * 1.2
                )
            )
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

// MARK: - Control Center 4×2 Sculpted Celadon Rotary Medallion (`控制中心 4×2 车床青玉旋钮`)

struct ZhiweiCeladonRotaryMedallion: View {
    let progress: Double
    let diameter: CGFloat
    let style: ZhiweiInstrumentStyle

    var body: some View {
        Canvas { ctx, sz in
            let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
            let outerR = min(sz.width, sz.height) * 0.48
            let innerR = outerR * 0.76

            ctx.fill(
                Path(ellipseIn: CGRect(x: c.x - outerR + 0.8, y: c.y - outerR + 2.8, width: outerR * 2, height: outerR * 2)),
                with: .color(style.dropShadow.opacity(style.isDark ? 0.65 : 0.46))
            )

            // Outer translucent celadon porcelain collar
            let outerRect = CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)
            ctx.fill(
                Path(ellipseIn: outerRect),
                with: .linearGradient(
                    Gradient(colors: style.isDark
                        ? [Color(red: 0.28, green: 0.44, blue: 0.40), Color(red: 0.11, green: 0.21, blue: 0.19)]
                        : [Color(red: 0.95, green: 0.985, blue: 0.975), Color(red: 0.68, green: 0.83, blue: 0.78)]),
                    startPoint: CGPoint(x: c.x - outerR, y: c.y - outerR),
                    endPoint: CGPoint(x: c.x + outerR, y: c.y + outerR)
                )
            )
            ctx.stroke(Path(ellipseIn: outerRect), with: .color(Color.white.opacity(style.isDark ? 0.25 : 0.92)), lineWidth: 1.0)

            // Conically-brushed Song celadon inner rotary cap (exact `proto-cc` `02 | WIDE CELADON TELEMETRY BAR`!)
            let innerRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
            ctx.fill(
                Path(ellipseIn: innerRect),
                with: .conicGradient(
                    Gradient(stops: style.isDark
                        ? [
                            .init(color: Color(red: 0.30, green: 0.48, blue: 0.42), location: 0.00),
                            .init(color: Color(red: 0.15, green: 0.28, blue: 0.25), location: 0.25),
                            .init(color: Color(red: 0.34, green: 0.54, blue: 0.48), location: 0.50),
                            .init(color: Color(red: 0.14, green: 0.26, blue: 0.23), location: 0.75),
                            .init(color: Color(red: 0.30, green: 0.48, blue: 0.42), location: 1.00)
                        ]
                        : [
                            .init(color: Color(red: 0.93, green: 0.98, blue: 0.96), location: 0.00),
                            .init(color: Color(red: 0.68, green: 0.83, blue: 0.78), location: 0.25),
                            .init(color: Color(red: 0.92, green: 0.975, blue: 0.955), location: 0.50),
                            .init(color: Color(red: 0.64, green: 0.80, blue: 0.75), location: 0.75),
                            .init(color: Color(red: 0.93, green: 0.98, blue: 0.96), location: 1.00)
                        ]),
                    center: c,
                    angle: .degrees(-35)
                )
            )
            ctx.stroke(Path(ellipseIn: innerRect), with: .color(Color.white.opacity(style.isDark ? 0.25 : 0.85)), lineWidth: 0.85)

            // Engraved brushed-gold indicator notch on rotary dial
            let angle = (-90.0 + progress * 240.0) * .pi / 180.0
            var notch = Path()
            notch.move(to: CGPoint(x: c.x + cos(angle) * (innerR * 0.32), y: c.y + sin(angle) * (innerR * 0.32)))
            notch.addLine(to: CGPoint(x: c.x + cos(angle) * (innerR * 0.82), y: c.y + sin(angle) * (innerR * 0.82)))
            ctx.stroke(notch, with: .color(style.goldMid), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

// MARK: - Control Center 2×1 Miniature Fluted Gold Pomodoro Medallion (`控制中心番茄钟微缩金表`)

struct ZhiweiMiniGoldChronoBadge: View {
    let displayText: String
    let isRunning: Bool
    let diameter: CGFloat
    let style: ZhiweiInstrumentStyle

    var body: some View {
        ZStack {
            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let outerR = min(sz.width, sz.height) * 0.48
                let faceR = outerR * 0.82

                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - outerR + 0.5, y: c.y - outerR + 1.5, width: outerR * 2, height: outerR * 2)),
                    with: .color(style.dropShadow.opacity(0.55))
                )

                // Fluted coin-edge brushed-gold bezel
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)),
                    with: .conicGradient(
                        Gradient(colors: [style.goldCream, style.goldDeep, style.goldLight, style.goldMid, style.goldCream]),
                        center: c,
                        angle: .degrees(-40)
                    )
                )
                for i in 0..<28 {
                    let a = (Double(i) / 28.0) * .pi * 2.0
                    var fl = Path()
                    fl.move(to: CGPoint(x: c.x + cos(a) * faceR, y: c.y + sin(a) * faceR))
                    fl.addLine(to: CGPoint(x: c.x + cos(a) * outerR, y: c.y + sin(a) * outerR))
                    ctx.stroke(fl, with: .color(style.goldBronzeShadow.opacity(0.52)), lineWidth: 0.65)
                }

                // Warm brushed champagne-gold inner medallion face
                let faceRect = CGRect(x: c.x - faceR, y: c.y - faceR, width: faceR * 2, height: faceR * 2)
                ctx.fill(
                    Path(ellipseIn: faceRect),
                    with: .radialGradient(
                        Gradient(colors: [style.goldCream, style.goldLight, style.goldMid]),
                        center: CGPoint(x: c.x - faceR * 0.2, y: c.y - faceR * 0.2),
                        startRadius: 0.5,
                        endRadius: faceR * 1.1
                    )
                )
                ctx.stroke(Path(ellipseIn: faceRect), with: .color(style.goldBronzeShadow.opacity(0.50)), lineWidth: 0.6)
            }

            Text(displayText)
                .font(.system(size: max(7.0, diameter * 0.222), weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(red: 0.14, green: 0.10, blue: 0.04))
                .lineLimit(1)
                .minimumScaleFactor(0.68)
                .padding(.horizontal, 3.5)
        }
        .frame(width: diameter, height: diameter)
    }
}
