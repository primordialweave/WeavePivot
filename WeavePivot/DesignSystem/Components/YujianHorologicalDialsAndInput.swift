import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Sculpted Brass Vernier Caliper Ruler (`1×1` 蚀刻游标刻度尺 + 滚花滑块指针)

struct YujianVernierRuler: View {
    let progress: Double
    let style: YujianInstrumentStyle
    let reduceMotion: Bool

    private var clamped: Double { max(0.0, min(1.0, progress)) }

    var body: some View {
        GeometryReader { proxy in
            let w = max(24, proxy.size.width)
            let h = max(12, proxy.size.height)
            let inset: CGFloat = 5
            let usable = max(10, w - inset * 2)
            let cursorX = inset + usable * CGFloat(clamped)

            ZStack(alignment: .leading) {
                Canvas { context, size in
                    let trackY = size.height - 3.6
                    // Milled dark track line + twin brushed-gold vernier baseline rail
                    var darkRail = Path()
                    darkRail.move(to: CGPoint(x: inset, y: trackY + 1.0))
                    darkRail.addLine(to: CGPoint(x: size.width - inset, y: trackY + 1.0))
                    context.stroke(darkRail, with: .color(Color.black.opacity(0.85)), lineWidth: 1.5)

                    var goldRail = Path()
                    goldRail.move(to: CGPoint(x: inset, y: trackY))
                    goldRail.addLine(to: CGPoint(x: size.width - inset, y: trackY))
                    context.stroke(
                        goldRail,
                        with: .linearGradient(
                            Gradient(colors: [style.goldDeep, style.goldLight, style.goldMid, style.goldDeep]),
                            startPoint: CGPoint(x: inset, y: trackY),
                            endPoint: CGPoint(x: size.width - inset, y: trackY)
                        ),
                        lineWidth: 0.95
                    )

                    // Dense watchmaker caliper graduations above the brass rail
                    let tickCount = 36
                    for idx in 0...tickCount {
                        let t = CGFloat(idx) / CGFloat(tickCount)
                        let x = inset + usable * t
                        let isMajor = idx % 9 == 0
                        let isMed = idx % 3 == 0
                        let tickH: CGFloat = isMajor ? 5.6 : (isMed ? 3.5 : 2.0)
                        var tick = Path()
                        tick.move(to: CGPoint(x: x, y: trackY - 0.5))
                        tick.addLine(to: CGPoint(x: x, y: trackY - 0.5 - tickH))
                        context.stroke(
                            tick,
                            with: .color(isMajor ? style.goldLight.opacity(0.86) : style.goldMid.opacity(isMed ? 0.54 : 0.30)),
                            lineWidth: isMajor ? 0.8 : 0.5
                        )
                    }
                }
                .allowsHitTesting(false)

                // Sculpted 3D knurled brass caliper thimble + fine index needle rising into the scale
                ZStack(alignment: .bottom) {
                    // Fine upper index pointer needle
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [style.goldCream, style.goldMid],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 1.3, height: 11.5)
                        .offset(y: -1.5)

                    // Diamond-knurled cylindrical brass slider barrel
                    RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: style.goldCream, location: 0.00),
                                    .init(color: style.goldMid, location: 0.45),
                                    .init(color: style.goldBronzeShadow, location: 1.00)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 7.4, height: 9.2)
                        .overlay {
                            Canvas { ctx, sz in
                                var hatch = Path()
                                var y: CGFloat = 1.2
                                while y < sz.height - 1 {
                                    hatch.move(to: CGPoint(x: 1, y: y))
                                    hatch.addLine(to: CGPoint(x: sz.width - 1, y: y + 2.2))
                                    hatch.move(to: CGPoint(x: sz.width - 1, y: y))
                                    hatch.addLine(to: CGPoint(x: 1, y: y + 2.2))
                                    y += 2.2
                                }
                                ctx.stroke(hatch, with: .color(style.goldBronzeShadow.opacity(0.65)), lineWidth: 0.48)
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                                .strokeBorder(style.goldCream.opacity(0.55), lineWidth: 0.5)
                        )
                        .shadow(color: Color.black.opacity(0.80), radius: 1.8, x: 0, y: 1.3)
                }
                .offset(x: cursorX - 3.7, y: 0.5)
                .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: clamped)
            }
            .frame(width: w, height: h)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Skeletonized Horological Watch-Dial Counter (`2×1` 半月玄石夹板 + 镂空金齿游标眼)

struct YujianSkeletonWatchDial: View {
    let activeCount: Int
    let totalCount: Int
    let completionFraction: Double
    let style: YujianInstrumentStyle
    let reduceMotion: Bool

    private var counterLabel: String {
        "\(activeCount)/\(totalCount)"
    }

    private var gearRotationDegrees: Double {
        Double(activeCount * 17 + totalCount * 29)
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Canvas { context, size in
                    let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let outerR = min(size.width, size.height) * 0.49
                    let bezelW = max(4.2, outerR * 0.155)
                    let innerR = outerR - bezelW
                    let dialRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)

                    // 1. Deep seated shadow ring beneath watch bezel
                    context.fill(
                        Path(ellipseIn: CGRect(x: c.x - outerR - 1.5, y: c.y - outerR - 0.2, width: (outerR + 1.5) * 2, height: (outerR + 1.5) * 2)),
                        with: .color(Color.black.opacity(0.84))
                    )

                    // 2. Sculpted 3D coined/fluted champagne-gold outer watch bezel
                    context.fill(
                        Path(ellipseIn: CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)),
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: style.goldCream, location: 0.00),
                                .init(color: style.goldLight, location: 0.26),
                                .init(color: style.goldMid, location: 0.55),
                                .init(color: style.goldDeep, location: 0.84),
                                .init(color: style.goldLight, location: 1.00)
                            ]),
                            startPoint: CGPoint(x: c.x - outerR, y: c.y - outerR),
                            endPoint: CGPoint(x: c.x + outerR, y: c.y + outerR)
                        )
                    )

                    // Crisp 60-tooth coin-edge bezel fluting
                    let knurlCount = 60
                    for i in 0..<knurlCount {
                        let a = (Double(i) / Double(knurlCount)) * .pi * 2.0
                        var notch = Path()
                        notch.move(to: CGPoint(x: c.x + cos(a) * (outerR - bezelW * 0.62), y: c.y + sin(a) * (outerR - bezelW * 0.62)))
                        notch.addLine(to: CGPoint(x: c.x + cos(a) * outerR, y: c.y + sin(a) * outerR))
                        context.stroke(notch, with: .color(style.goldBronzeShadow.opacity(0.42)), lineWidth: 0.65)
                    }

                    // Inner chamfered gold step ring leading down into the movement cavity
                    context.stroke(
                        Path(ellipseIn: CGRect(x: c.x - innerR - 0.9, y: c.y - innerR - 0.9, width: (innerR + 0.9) * 2, height: (innerR + 0.9) * 2)),
                        with: .color(style.goldCream.opacity(0.75)),
                        lineWidth: 1.0
                    )

                    // 3. Deep obsidian movement cavity floor (right skeleton cutout base)
                    context.fill(
                        Path(ellipseIn: dialRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                Color(red: 0.055, green: 0.058, blue: 0.068),
                                Color(red: 0.022, green: 0.024, blue: 0.030),
                                Color(red: 0.010, green: 0.011, blue: 0.015)
                            ]),
                            center: CGPoint(x: c.x + innerR * 0.25, y: c.y),
                            startRadius: 2,
                            endRadius: innerR * 1.15
                        )
                    )

                    // 4. Recessed multi-layered 3D brass movement gear train + movement bridges inside the right skeleton cavity
                    context.drawLayer { layer in
                        layer.clip(to: Path(ellipseIn: dialRect))
                        let rot = gearRotationDegrees * .pi / 180.0

                        // Subtle recessed dark movement bridge plate behind gears
                        Self.drawSkeletonGear(
                            in: &layer,
                            center: CGPoint(x: c.x + innerR * 0.56, y: c.y - innerR * 0.14),
                            radius: innerR * 0.34,
                            teeth: 14,
                            rotation: -rot * 1.25,
                            style: style,
                            depthAlpha: 0.72
                        )
                        Self.drawSkeletonGear(
                            in: &layer,
                            center: CGPoint(x: c.x + innerR * 0.36, y: c.y + innerR * 0.44),
                            radius: innerR * 0.36,
                            teeth: 14,
                            rotation: rot,
                            style: style,
                            depthAlpha: 0.95
                        )
                        Self.drawSkeletonGear(
                            in: &layer,
                            center: CGPoint(x: c.x + innerR * 0.18, y: c.y - innerR * 0.34),
                            radius: innerR * 0.24,
                            teeth: 10,
                            rotation: rot * 1.4,
                            style: style,
                            depthAlpha: 0.88
                        )

                        // 5. SIGNATURE S-CURVED MATTE OBSIDIAN HALF-DIAL BRIDGE COVERING LEFT HALF (Exact Prototype Image 3!)
                        var halfBridge = Path()
                        halfBridge.move(to: CGPoint(x: c.x + innerR * 0.06, y: c.y - innerR * 1.05))
                        halfBridge.addCurve(
                            to: CGPoint(x: c.x + innerR * 0.34, y: c.y),
                            control1: CGPoint(x: c.x + innerR * 0.06, y: c.y - innerR * 0.44),
                            control2: CGPoint(x: c.x + innerR * 0.36, y: c.y - innerR * 0.30)
                        )
                        halfBridge.addCurve(
                            to: CGPoint(x: c.x + innerR * 0.02, y: c.y + innerR * 1.05),
                            control1: CGPoint(x: c.x + innerR * 0.32, y: c.y + innerR * 0.34),
                            control2: CGPoint(x: c.x + innerR * 0.04, y: c.y + innerR * 0.54)
                        )
                        halfBridge.addLine(to: CGPoint(x: c.x - innerR * 1.1, y: c.y + innerR * 1.05))
                        halfBridge.addLine(to: CGPoint(x: c.x - innerR * 1.1, y: c.y - innerR * 1.05))
                        halfBridge.closeSubpath()

                        // Drop shadow cast by the obsidian dial plate down onto the exposed brass gears
                        layer.drawLayer { shadowCtx in
                            shadowCtx.translateBy(x: 2.2, y: 1.6)
                            shadowCtx.fill(halfBridge, with: .color(Color.black.opacity(0.82)))
                        }

                        // Matte anodized slate-obsidian left dial plate
                        layer.fill(
                            halfBridge,
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color(red: 0.165, green: 0.174, blue: 0.190),
                                    Color(red: 0.110, green: 0.116, blue: 0.130),
                                    Color(red: 0.082, green: 0.088, blue: 0.100)
                                ]),
                                startPoint: CGPoint(x: c.x - innerR, y: c.y - innerR),
                                endPoint: CGPoint(x: c.x + innerR * 0.3, y: c.y + innerR)
                            )
                        )

                        // Fine chamfered edge highlight tracing the S-curved cutout contour
                        var cutoutLip = Path()
                        cutoutLip.move(to: CGPoint(x: c.x + innerR * 0.06, y: c.y - innerR * 1.02))
                        cutoutLip.addCurve(
                            to: CGPoint(x: c.x + innerR * 0.34, y: c.y),
                            control1: CGPoint(x: c.x + innerR * 0.06, y: c.y - innerR * 0.44),
                            control2: CGPoint(x: c.x + innerR * 0.36, y: c.y - innerR * 0.30)
                        )
                        cutoutLip.addCurve(
                            to: CGPoint(x: c.x + innerR * 0.02, y: c.y + innerR * 1.02),
                            control1: CGPoint(x: c.x + innerR * 0.32, y: c.y + innerR * 0.34),
                            control2: CGPoint(x: c.x + innerR * 0.04, y: c.y + innerR * 0.54)
                        )
                        layer.stroke(cutoutLip, with: .color(Color.white.opacity(0.16)), lineWidth: 0.85)
                    }

                    // 6. 60-tick precision gold chapter scale + 12 bold radial hour batons
                    let tickOuter = innerR - 1.5
                    for i in 0..<60 {
                        let a = (Double(i) / 60.0) * .pi * 2.0 - .pi / 2.0
                        let isHour = i % 5 == 0
                        let len: CGFloat = isHour ? max(4.2, innerR * 0.18) : max(1.8, innerR * 0.08)
                        var tick = Path()
                        tick.move(to: CGPoint(x: c.x + cos(a) * (tickOuter - len), y: c.y + sin(a) * (tickOuter - len)))
                        tick.addLine(to: CGPoint(x: c.x + cos(a) * tickOuter, y: c.y + sin(a) * tickOuter))
                        context.stroke(
                            tick,
                            with: .color(isHour ? style.goldLight.opacity(0.92) : style.goldMid.opacity(0.42)),
                            lineWidth: isHour ? 1.15 : 0.55
                        )
                    }

                    // 7. Sculpted 3D open-worked luminous brushed-gold watchmaker hand sweeping across right skeleton quadrant
                    let progressNorm = totalCount > 0 ? max(0.0, min(1.0, Double(activeCount) / Double(totalCount))) : 0.6
                    let mainAngle = (28.0 + 78.0 * (1.0 - progressNorm)) * .pi / 180.0 - .pi / 2.0
                    let tipDist = innerR * 0.78
                    let tailDist = innerR * 0.25
                    let perpX = -sin(mainAngle)
                    let perpY = cos(mainAngle)

                    // Cast shadow of hand onto dial plate
                    var handShadow = Path()
                    handShadow.move(to: CGPoint(x: c.x + cos(mainAngle) * tipDist + 1.2, y: c.y + sin(mainAngle) * tipDist + 1.6))
                    handShadow.addLine(to: CGPoint(x: c.x + perpX * 2.1 + 1.2, y: c.y + perpY * 2.1 + 1.6))
                    handShadow.addLine(to: CGPoint(x: c.x - cos(mainAngle) * tailDist + 1.2, y: c.y - sin(mainAngle) * tailDist + 1.6))
                    handShadow.addLine(to: CGPoint(x: c.x - perpX * 2.1 + 1.2, y: c.y - perpY * 2.1 + 1.6))
                    handShadow.closeSubpath()
                    context.fill(handShadow, with: .color(Color.black.opacity(0.68)))

                    var hand = Path()
                    hand.move(to: CGPoint(x: c.x + cos(mainAngle) * tipDist, y: c.y + sin(mainAngle) * tipDist))
                    hand.addLine(to: CGPoint(x: c.x + perpX * 2.2, y: c.y + perpY * 2.2))
                    hand.addLine(to: CGPoint(x: c.x - cos(mainAngle) * tailDist, y: c.y - sin(mainAngle) * tailDist))
                    hand.addLine(to: CGPoint(x: c.x - perpX * 2.2, y: c.y - perpY * 2.2))
                    hand.closeSubpath()
                    context.fill(
                        hand,
                        with: .linearGradient(
                            Gradient(colors: [style.goldCream, style.goldLight, style.goldMid]),
                            startPoint: CGPoint(x: c.x - cos(mainAngle) * tailDist, y: c.y - sin(mainAngle) * tailDist),
                            endPoint: CGPoint(x: c.x + cos(mainAngle) * tipDist, y: c.y + sin(mainAngle) * tipDist)
                        )
                    )

                    // Center brass arbor boss + subtle dark pinion dot
                    let capR: CGFloat = max(3.2, innerR * 0.115)
                    context.fill(
                        Path(ellipseIn: CGRect(x: c.x - capR, y: c.y - capR, width: capR * 2, height: capR * 2)),
                        with: .radialGradient(
                            Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep]),
                            center: CGPoint(x: c.x - capR * 0.3, y: c.y - capR * 0.3),
                            startRadius: 0.2,
                            endRadius: capR * 1.2
                        )
                    )
                    let holeR = capR * 0.36
                    context.fill(
                        Path(ellipseIn: CGRect(x: c.x - holeR, y: c.y - holeR, width: holeR * 2, height: holeR * 2)),
                        with: .color(style.goldBronzeShadow)
                    )
                }

                // Crisp left-quadrant counter (`3/5`) seated on the matte obsidian bridge plate with clear arbor separation
                Text(counterLabel)
                    .font(.system(size: max(10.8, side * 0.162), weight: .regular, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(style.primaryInk)
                    .shadow(color: Color.black.opacity(0.65), radius: 1.5, x: 0, y: 1)
                    .offset(x: -side * 0.205)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: activeCount)
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: totalCount)
        }
    }

    private static func drawSkeletonGear(
        in context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        teeth: Int,
        rotation: Double,
        style: YujianInstrumentStyle,
        depthAlpha: Double
    ) {
        let toothDepth = max(2.0, radius * 0.22)
        let baseR = radius - toothDepth
        var gear = Path()
        let steps = teeth * 4
        for i in 0..<steps {
            let a = rotation + (Double(i) / Double(steps)) * .pi * 2.0
            let isOuter = (i % 4 == 1) || (i % 4 == 2)
            let r = isOuter ? radius : baseR
            let pt = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
            if i == 0 { gear.move(to: pt) } else { gear.addLine(to: pt) }
        }
        gear.closeSubpath()

        // Cast shadow behind gear wheel
        var gearShadow = gear
        gearShadow = gearShadow.applying(CGAffineTransform(translationX: 1.0, y: 1.4))
        context.stroke(gearShadow, with: .color(Color.black.opacity(0.75 * depthAlpha)), lineWidth: 2.0)

        // Solid brass gear ring + chamfered tooth outline
        context.stroke(
            gear,
            with: .linearGradient(
                Gradient(colors: [style.goldCream.opacity(depthAlpha), style.goldMid.opacity(depthAlpha), style.goldDeep.opacity(depthAlpha)]),
                startPoint: CGPoint(x: center.x - radius, y: center.y - radius),
                endPoint: CGPoint(x: center.x + radius, y: center.y + radius)
            ),
            lineWidth: 1.45
        )

        let innerRim = baseR * 0.72
        context.stroke(
            Path(ellipseIn: CGRect(x: center.x - innerRim, y: center.y - innerRim, width: innerRim * 2, height: innerRim * 2)),
            with: .color(style.goldMid.opacity(0.85 * depthAlpha)),
            lineWidth: 1.15
        )
        for s in 0..<5 {
            let a = rotation + Double(s) * (.pi * 2.0 / 5.0)
            var spoke = Path()
            spoke.move(to: CGPoint(x: center.x + cos(a) * (innerRim * 0.28), y: center.y + sin(a) * (innerRim * 0.28)))
            spoke.addLine(to: CGPoint(x: center.x + cos(a) * innerRim, y: center.y + sin(a) * innerRim))
            context.stroke(spoke, with: .color(style.goldLight.opacity(0.76 * depthAlpha)), lineWidth: 1.05)
        }
        // Sculpted brass hub + tiny warm watchmaker jewel pivot
        let hubR = max(2.0, baseR * 0.26)
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - hubR, y: center.y - hubR, width: hubR * 2, height: hubR * 2)),
            with: .color(style.goldLight.opacity(depthAlpha))
        )
        let jewelR = hubR * 0.42
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - jewelR, y: center.y - jewelR, width: jewelR * 2, height: jewelR * 2)),
            with: .color(style.goldBronzeShadow.opacity(0.9))
        )
    }
}

// MARK: - Semicircular Watch-Arc Counter Dial (`独立玉笺舱半弧制表盘`)

struct YujianSemiArcGauge: View {
    let activeCount: Int
    let completionFraction: Double
    let style: YujianInstrumentStyle
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { proxy in
            let w = max(60, proxy.size.width)
            let h = max(40, proxy.size.height)
            let radius = min(w * 0.47, h * 0.88)
            let center = CGPoint(x: w * 0.5, y: h - 3.5)

            ZStack {
                Canvas { context, _ in
                    // 1. Deeply recessed outer arched housing moat around the semicircular bezel
                    var outerMoat = Path()
                    outerMoat.addArc(center: center, radius: radius + 4.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                    outerMoat.closeSubpath()
                    context.fill(outerMoat, with: .color(Color.black.opacity(0.74)))

                    // 2. Outer dark graduated scale floor
                    var dome = Path()
                    dome.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                    dome.closeSubpath()
                    context.fill(
                        dome,
                        with: .radialGradient(
                            Gradient(colors: [
                                Color(red: 0.145, green: 0.154, blue: 0.170),
                                Color(red: 0.088, green: 0.094, blue: 0.106),
                                Color(red: 0.042, green: 0.046, blue: 0.055)
                            ]),
                            center: CGPoint(x: center.x, y: center.y - radius * 0.16),
                            startRadius: 4,
                            endRadius: radius
                        )
                    )

                    // 3. Elevated central brushed charcoal-slate semicircular bridge dome (`半弧盘心`)
                    let midR = radius * 0.58
                    var innerDome = Path()
                    innerDome.addArc(center: center, radius: midR, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                    innerDome.closeSubpath()
                    context.fill(
                        innerDome,
                        with: .linearGradient(
                            Gradient(colors: [
                                Color(red: 0.185, green: 0.196, blue: 0.214),
                                Color(red: 0.118, green: 0.125, blue: 0.140),
                                Color(red: 0.082, green: 0.088, blue: 0.100)
                            ]),
                            startPoint: CGPoint(x: center.x, y: center.y - midR),
                            endPoint: CGPoint(x: center.x, y: center.y)
                        )
                    )

                    // 4. Sculpted brushed champagne-gold outer arch bezel + inner bridge arch rim
                    var outerArc = Path()
                    outerArc.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                    context.stroke(
                        outerArc,
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: style.goldMid, location: 0.00),
                                .init(color: style.goldCream, location: 0.36),
                                .init(color: style.goldLight, location: 0.64),
                                .init(color: style.goldDeep, location: 1.00)
                            ]),
                            startPoint: CGPoint(x: center.x - radius, y: center.y),
                            endPoint: CGPoint(x: center.x + radius, y: center.y)
                        ),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )

                    var innerArc = Path()
                    innerArc.addArc(center: center, radius: midR, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                    context.stroke(innerArc, with: .color(Color.white.opacity(0.18)), lineWidth: 0.9)

                    // Subtle recessed horizontal baseline chord
                    var baseChord = Path()
                    baseChord.move(to: CGPoint(x: center.x - radius - 2, y: center.y))
                    baseChord.addLine(to: CGPoint(x: center.x + radius + 2, y: center.y))
                    context.stroke(baseChord, with: .color(style.goldMid.opacity(0.42)), lineWidth: 0.9)

                    // 5. Dense 60-graduation horological watch ticks spanning 180°
                    let tickOuter = radius - 3.4
                    for i in 0...60 {
                        let deg = 180.0 - (Double(i) / 60.0) * 180.0
                        let rad = deg * .pi / 180.0
                        let isMajor = i % 10 == 0
                        let isMedium = i % 5 == 0
                        let len: CGFloat = isMajor ? 9.2 : (isMedium ? 6.4 : 3.6)
                        var tick = Path()
                        tick.move(to: CGPoint(x: center.x + cos(rad) * (tickOuter - len), y: center.y - sin(rad) * (tickOuter - len)))
                        tick.addLine(to: CGPoint(x: center.x + cos(rad) * tickOuter, y: center.y - sin(rad) * tickOuter))
                        context.stroke(
                            tick,
                            with: .color(isMajor ? style.goldCream.opacity(0.95) : style.goldMid.opacity(isMedium ? 0.72 : 0.42)),
                            lineWidth: isMajor ? 1.15 : 0.62
                        )
                    }

                    // 6. Sculpted 12 o'clock brass keystone triangle
                    var keystone = Path()
                    keystone.move(to: CGPoint(x: center.x - 3.4, y: center.y - radius - 4.2))
                    keystone.addLine(to: CGPoint(x: center.x + 3.4, y: center.y - radius - 4.2))
                    keystone.addLine(to: CGPoint(x: center.x, y: center.y - radius - 0.2))
                    keystone.closeSubpath()
                    context.fill(keystone, with: .color(style.goldLight))

                    // 7. Faceted 3D tapered champagne-gold reserve needle with cast shadow onto dial face
                    let activeRatio = max(0.10, min(0.90, 1.0 - completionFraction))
                    let needleDeg = 180.0 - activeRatio * 180.0
                    let needleRad = needleDeg * .pi / 180.0
                    let ux = cos(needleRad)
                    let uy = -sin(needleRad)
                    let px = -uy
                    let py = ux
                    let nStart = midR * 0.66
                    let nTip = radius - 4.0

                    // Cast shadow beneath needle
                    var needleShadow = Path()
                    needleShadow.move(to: CGPoint(x: center.x + ux * nTip + 1.0, y: center.y + uy * nTip + 1.8))
                    needleShadow.addLine(to: CGPoint(x: center.x + ux * nStart + px * 2.0 + 1.0, y: center.y + uy * nStart + py * 2.0 + 1.8))
                    needleShadow.addLine(to: CGPoint(x: center.x + ux * nStart - px * 2.0 + 1.0, y: center.y + uy * nStart - py * 2.0 + 1.8))
                    needleShadow.closeSubpath()
                    context.fill(needleShadow, with: .color(Color.black.opacity(0.72)))

                    // Solid tapered gold diamond needle
                    var needle = Path()
                    needle.move(to: CGPoint(x: center.x + ux * nTip, y: center.y + uy * nTip))
                    needle.addLine(to: CGPoint(x: center.x + ux * nStart + px * 1.9, y: center.y + uy * nStart + py * 1.9))
                    needle.addLine(to: CGPoint(x: center.x + ux * nStart - px * 1.9, y: center.y + uy * nStart - py * 1.9))
                    needle.closeSubpath()
                    context.fill(
                        needle,
                        with: .linearGradient(
                            Gradient(colors: [style.goldMid, style.goldCream]),
                            startPoint: CGPoint(x: center.x + ux * nStart, y: center.y + uy * nStart),
                            endPoint: CGPoint(x: center.x + ux * nTip, y: center.y + uy * nTip)
                        )
                    )
                }

                // Clean satin champagne-gold numeral centered inside the brushed inner bridge dome
                Text("\(activeCount)")
                    .font(.system(size: max(20, radius * 0.44), weight: .light, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(
                        LinearGradient(
                            colors: [style.goldCream, style.goldMid],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: Color.black.opacity(0.65), radius: 2, x: 0, y: 1.2)
                    .position(x: center.x, y: center.y - radius * 0.28)
            }
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: activeCount)
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: completionFraction)
        }
    }
}

// MARK: - Mechanical Louver Mist Privacy Shutter + Authentic Seal-Script Gold Latch (`迷雾闭闸态`)

struct YujianMistLouverShutter: View {
    let style: YujianInstrumentStyle
    let cornerRadius: CGFloat
    let slatCount: Int
    var showsCornerScrews: Bool = false

    var body: some View {
        let outerShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let midRadius = max(8, cornerRadius - 4.5)
        let midShape = RoundedRectangle(cornerRadius: midRadius, style: .continuous)
        let innerRadius = max(6, cornerRadius - 9.5)

        ZStack {
            // 1. Thick frosted double-stepped Song Celadon Liquid Glass housing (or Obsidian CNC housing)
            if style.isCeladon {
                outerShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: style.shellTop, location: 0.00),
                                .init(color: style.shellMid, location: 0.50),
                                .init(color: style.shellBottom, location: 1.00)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        outerShape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [style.bezelOuter, style.bezelInner, Color.white.opacity(style.isDark ? 0.14 : 0.72)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.3
                            )
                    )
                    // Stepped inner glass moat framing the louver bay (exact Image 1 double rim)
                    .overlay(
                        midShape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        style.louverShadow.opacity(0.55),
                                        Color.white.opacity(style.isDark ? 0.16 : 0.86)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.0
                            )
                            .padding(5.0)
                    )
            } else {
                YujianObsidianChassis(style: style, cornerRadius: cornerRadius, showsCornerScrews: showsCornerScrews)
            }

            // 2. Overlapping sculpted porcelain / obsidian louver blades + central vertical guide rail
            GeometryReader { proxy in
                let w = max(24, proxy.size.width)
                let h = max(24, proxy.size.height)
                let bayInset: CGFloat = style.isCeladon ? 10.5 : 12.0
                let bayRect = CGRect(x: bayInset, y: bayInset, width: max(12, w - bayInset * 2), height: max(12, h - bayInset * 2))
                let sealDiameter = min(40, max(28, min(bayRect.width, bayRect.height) * 0.33))

                ZStack {
                    Canvas { context, _ in
                        let bayPath = Path(roundedRect: bayRect, cornerRadius: innerRadius)
                        context.fill(bayPath, with: .color(style.louverShadow))

                        context.drawLayer { layer in
                            layer.clip(to: bayPath)
                            let count = max(4, slatCount)
                            let gap: CGFloat = 1.65
                            let slatH = (bayRect.height - gap * CGFloat(count - 1)) / CGFloat(count)
                            for idx in 0..<count {
                                let y0 = bayRect.minY + CGFloat(idx) * (slatH + gap)
                                let rect = CGRect(x: bayRect.minX, y: y0, width: bayRect.width, height: slatH)

                                // Creamy sculpted porcelain / matte obsidian slat body
                                layer.fill(
                                    Path(roundedRect: rect, cornerRadius: 1.5),
                                    with: .linearGradient(
                                        Gradient(stops: [
                                            .init(color: style.louverTop, location: 0.00),
                                            .init(color: style.louverTop.opacity(0.95), location: 0.62),
                                            .init(color: style.louverMid, location: 0.88),
                                            .init(color: style.louverShadow.opacity(0.68), location: 1.00)
                                        ]),
                                        startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                        endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                                    )
                                )

                                // Bright glazed upper bevel highlight on every slat
                                var topEdge = Path()
                                topEdge.move(to: CGPoint(x: rect.minX + 1, y: rect.minY + 0.65))
                                topEdge.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.minY + 0.65))
                                layer.stroke(
                                    topEdge,
                                    with: .color(style.isCeladon ? Color.white.opacity(style.isDark ? 0.22 : 0.90) : style.goldMid.opacity(0.20)),
                                    lineWidth: 0.9
                                )
                            }

                            // Delicate central recessed vertical parting spine
                            let spineW: CGFloat = 2.0
                            let spineRect = CGRect(x: bayRect.midX - spineW * 0.5, y: bayRect.minY, width: spineW, height: bayRect.height)
                            layer.fill(Path(spineRect), with: .color(style.louverShadow.opacity(0.82)))
                            var spineHi = Path()
                            spineHi.move(to: CGPoint(x: bayRect.midX + spineW * 0.5 + 0.4, y: bayRect.minY))
                            spineHi.addLine(to: CGPoint(x: bayRect.midX + spineW * 0.5 + 0.4, y: bayRect.maxY))
                            layer.stroke(
                                spineHi,
                                with: .color(style.isCeladon ? Color.white.opacity(style.isDark ? 0.22 : 0.78) : style.goldMid.opacity(0.24)),
                                lineWidth: 0.7
                            )
                        }

                        // Deep recessed shadow perimeter rim around louver bay
                        context.stroke(
                            bayPath,
                            with: .linearGradient(
                                Gradient(colors: [
                                    style.louverShadow.opacity(0.95),
                                    style.isCeladon ? Color.white.opacity(style.isDark ? 0.20 : 0.88) : style.goldMid.opacity(0.32)
                                ]),
                                startPoint: CGPoint(x: bayRect.midX, y: bayRect.minY),
                                endPoint: CGPoint(x: bayRect.midX, y: bayRect.maxY)
                            ),
                            lineWidth: 1.25
                        )
                    }

                    // 3. Central Sculpted Champagne-Gold Engraved Seal-Script Latch (`香槟金篆印锁闩`)
                    YujianGoldSealLatch(style: style, diameter: sealDiameter)
                        .position(x: bayRect.midX, y: bayRect.midY)
                }
            }
            .allowsHitTesting(false)
        }
        .clipShape(outerShape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mist Privacy Shutter")
    }
}

struct YujianGoldSealLatch: View {
    let style: YujianInstrumentStyle
    let diameter: CGFloat

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let r = min(size.width, size.height) * 0.46

            // Soft feathered multi-pass cast shadow onto the closed louver blades
            for pass in 0..<2 {
                let offY = CGFloat(pass + 1) * 1.4
                let grow = CGFloat(pass) * 1.0
                context.fill(
                    Path(ellipseIn: CGRect(x: c.x - r - grow, y: c.y - r + offY, width: (r + grow) * 2, height: (r + grow) * 2)),
                    with: .color(style.dropShadow.opacity((style.isCeladon ? 0.42 : 0.72) - Double(pass) * 0.16))
                )
            }

            // Thick chamfered brushed champagne-gold medallion body
            let outerRect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
            context.fill(
                Path(ellipseIn: outerRect),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: style.goldCream, location: 0.00),
                        .init(color: style.goldLight, location: 0.28),
                        .init(color: style.goldMid, location: 0.62),
                        .init(color: style.goldDeep, location: 1.00)
                    ]),
                    startPoint: CGPoint(x: c.x - r, y: c.y - r),
                    endPoint: CGPoint(x: c.x + r, y: c.y + r)
                )
            )
            context.stroke(Path(ellipseIn: outerRect), with: .color(style.goldCream.opacity(0.75)), lineWidth: 0.75)

            // Recessed inner circular seal bed with warm bronze shadow lip
            let innerR = r * 0.78
            let innerRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
            context.fill(
                Path(ellipseIn: innerRect),
                with: .linearGradient(
                    Gradient(colors: [style.goldMid, style.goldLight]),
                    startPoint: CGPoint(x: c.x - innerR, y: c.y - innerR),
                    endPoint: CGPoint(x: c.x + innerR, y: c.y + innerR)
                )
            )
            context.stroke(Path(ellipseIn: innerRect), with: .color(style.goldDeep.opacity(0.84)), lineWidth: 0.9)

            // Authentic dense classical Chinese seal-script fretwork (`篆印印文` — symmetric maze lock pattern)
            let b = innerR * 0.64
            let s = b * 0.50
            var seal = Path()
            // Outer rounded-corner seal border
            seal.addRoundedRect(in: CGRect(x: c.x - b, y: c.y - b, width: b * 2, height: b * 2), cornerSize: CGSize(width: 2.0, height: 2.0))
            // Central vertical & horizontal spine
            seal.move(to: CGPoint(x: c.x, y: c.y - b))
            seal.addLine(to: CGPoint(x: c.x, y: c.y + b))
            // Upper-left & upper-right nested spiral strokes
            seal.move(to: CGPoint(x: c.x - b * 0.72, y: c.y - b * 0.68))
            seal.addLine(to: CGPoint(x: c.x - s * 0.35, y: c.y - b * 0.68))
            seal.addLine(to: CGPoint(x: c.x - s * 0.35, y: c.y - s * 0.32))
            seal.addLine(to: CGPoint(x: c.x - b * 0.72, y: c.y - s * 0.32))
            seal.move(to: CGPoint(x: c.x + b * 0.72, y: c.y - b * 0.68))
            seal.addLine(to: CGPoint(x: c.x + s * 0.35, y: c.y - b * 0.68))
            seal.addLine(to: CGPoint(x: c.x + s * 0.35, y: c.y - s * 0.32))
            seal.addLine(to: CGPoint(x: c.x + b * 0.72, y: c.y - s * 0.32))
            // Middle locking crossbars
            seal.move(to: CGPoint(x: c.x - b * 0.74, y: c.y))
            seal.addLine(to: CGPoint(x: c.x + b * 0.74, y: c.y))
            // Lower-left & lower-right spiral hooks
            seal.move(to: CGPoint(x: c.x - b * 0.72, y: c.y + s * 0.34))
            seal.addLine(to: CGPoint(x: c.x - s * 0.35, y: c.y + s * 0.34))
            seal.addLine(to: CGPoint(x: c.x - s * 0.35, y: c.y + b * 0.68))
            seal.addLine(to: CGPoint(x: c.x - b * 0.72, y: c.y + b * 0.68))
            seal.move(to: CGPoint(x: c.x + b * 0.72, y: c.y + s * 0.34))
            seal.addLine(to: CGPoint(x: c.x + s * 0.35, y: c.y + s * 0.34))
            seal.addLine(to: CGPoint(x: c.x + s * 0.35, y: c.y + b * 0.68))
            seal.addLine(to: CGPoint(x: c.x + b * 0.72, y: c.y + b * 0.68))

            // Subtle engraved highlight offset right beneath bronze incision
            context.stroke(
                seal.applying(CGAffineTransform(translationX: 0.35, y: 0.45)),
                with: .color(style.goldCream.opacity(0.42)),
                style: StrokeStyle(lineWidth: max(0.7, diameter * 0.026), lineCap: .square, lineJoin: .miter)
            )
            context.stroke(
                seal,
                with: .color(style.goldBronzeShadow.opacity(0.86)),
                style: StrokeStyle(lineWidth: max(0.75, diameter * 0.028), lineCap: .square, lineJoin: .miter)
            )
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

// MARK: - Glowing Recessed Engraving Slot Composer (`暖金内壁微光刻字槽`)

struct YujianEngravingSlotComposer: View {
    @Binding var text: String
    let placeholder: String
    let fontSize: CGFloat
    let style: YujianInstrumentStyle
    var capsuleStyle: Bool = false
    var showPreviewCaretGlow: Bool = false
    let onSubmit: () -> Void
    let onCancel: () -> Void

    var body: some View {
        let radius: CGFloat = capsuleStyle ? 16 : 8
        let textNSColor: NSColor = style.isCeladon && !style.isDark
            ? NSColor(style.primaryInk)
            : NSColor(style.goldCream)
        let placeholderNSColor: NSColor = style.isCeladon && !style.isDark
            ? NSColor(style.tertiaryInk)
            : NSColor(style.goldMid.opacity(0.55))
        let insertionNSColor = NSColor(style.goldAmberGlow)

        HStack(spacing: 4) {
            if showPreviewCaretGlow && !text.isEmpty {
                // Luminous warm-gold engraving text + glowing golden caret for static preview / proof showcase
                HStack(spacing: 1) {
                    Text(text)
                        .font(.system(size: fontSize, weight: .regular))
                        .foregroundStyle(style.goldCream)
                        .shadow(color: style.goldAmberGlow.opacity(0.45), radius: 3, x: 0, y: 0)
                        .lineLimit(1)
                    Rectangle()
                        .fill(style.goldCream)
                        .frame(width: 1.2, height: fontSize + 2)
                        .shadow(color: style.goldAmberGlow.opacity(0.95), radius: 4, x: 0, y: 0)
                }
                Spacer(minLength: 0)
            } else {
                YujianAutoFocusTextField(
                    text: $text,
                    placeholder: placeholder,
                    fontSize: fontSize,
                    textColor: textNSColor,
                    placeholderColor: placeholderNSColor,
                    insertionColor: insertionNSColor,
                    onSubmit: onSubmit,
                    onCancel: onCancel
                )
                .frame(minWidth: 0, maxWidth: .infinity)
                .frame(height: fontSize + 7)
                .jadeCursor(.text)
            }
        }
        .padding(.horizontal, capsuleStyle ? 13 : 8)
        .padding(.vertical, capsuleStyle ? 5 : 3.5)
        .background {
            YujianRecessedWell(style: style, cornerRadius: radius, warmGlow: true)
        }
        .shadow(
            color: style.goldAmberGlow.opacity(style.isDark ? 0.34 : 0.18),
            radius: 7,
            x: 0,
            y: 1.5
        )
    }
}

// MARK: - Hover-Scoped 1×1 Scroll-Wheel Controller (`0%` Idle Cost, `BKD-12` Compliant)

@MainActor
final class YujianSlipWheelController {
    private var monitor: Any?
    private var accumulatedDelta: CGFloat = 0
    var onStep: ((Int) -> Void)?

    isolated deinit {
        stop()
    }

    func setActive(_ active: Bool) {
        if active {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self else { return event }
                return self.handleScroll(event)
            }
        } else {
            stop()
        }
    }

    private func handleScroll(_ event: NSEvent) -> NSEvent? {
        guard !event.modifierFlags.contains(.control), event.momentumPhase.isEmpty else {
            return event
        }
        let dy = event.scrollingDeltaY
        guard abs(dy) > 0.001, abs(dy) >= abs(event.scrollingDeltaX) * 0.85 else {
            return event
        }
        if event.hasPreciseScrollingDeltas {
            accumulatedDelta += dy
            let threshold: CGFloat = 18
            if abs(accumulatedDelta) >= threshold {
                let step = accumulatedDelta > 0 ? -1 : 1
                accumulatedDelta = 0
                onStep?(step)
            }
        } else {
            accumulatedDelta = 0
            onStep?(dy > 0 ? -1 : 1)
        }
        return nil
    }

    func stop() {
        accumulatedDelta = 0
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

// MARK: - Auto-Focusing Inline NSTextField (Stays Inside IslandPanel & Control Center Popover)

struct YujianAutoFocusTextField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let fontSize: CGFloat
    let textColor: NSColor
    let placeholderColor: NSColor
    let insertionColor: NSColor
    let onSubmit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> YujianInlineKeyTextField {
        let field = YujianInlineKeyTextField()
        field.delegate = context.coordinator
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingHead
        field.cell?.isScrollable = true
        field.font = .systemFont(ofSize: fontSize, weight: .regular)
        field.textColor = textColor
        field.insertionColor = insertionColor
        field.stringValue = text
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: placeholderColor,
                .font: NSFont.systemFont(ofSize: fontSize, weight: .regular)
            ]
        )
        return field
    }

    func updateNSView(_ nsView: YujianInlineKeyTextField, context: Context) {
        context.coordinator.parent = self
        nsView.textColor = textColor
        nsView.insertionColor = insertionColor
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        nsView.requestInitialFocusIfNeeded()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: YujianAutoFocusTextField

        init(_ parent: YujianAutoFocusTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                parent.onSubmit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancel()
                return true
            }
            return false
        }
    }
}

final class YujianInlineKeyTextField: NSTextField {
    var insertionColor: NSColor = JadeObsidianPalette.champagneBrightSRGB.nsColor
    private var didRequestInitialFocus = false
    private var didAcquirePanelKey = false
    private weak var acquiredPanel: (any JadeKeyAcquiringPanel)?

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            releaseAcquiredPanelKeyIfNeeded()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            requestInitialFocusIfNeeded()
        } else {
            didRequestInitialFocus = false
            releaseAcquiredPanelKeyIfNeeded()
        }
    }

    func requestInitialFocusIfNeeded() {
        guard !didRequestInitialFocus, window != nil else { return }
        didRequestInitialFocus = true
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            if let acquiring = window as? any JadeKeyAcquiringPanel {
                if !window.isKeyWindow {
                    acquiring.acquireKeyForInlineInput()
                    self.didAcquirePanelKey = true
                    self.acquiredPanel = acquiring
                }
            } else if let panel = window as? NSPanel, panel.canBecomeKey, !panel.isKeyWindow {
                panel.makeKey()
            }
            window.makeFirstResponder(self)
            if let editor = self.currentEditor() as? NSTextView {
                editor.insertionPointColor = self.insertionColor
                editor.selectedRange = NSRange(location: editor.string.count, length: 0)
            }
        }
    }

    private func releaseAcquiredPanelKeyIfNeeded() {
        guard didAcquirePanelKey else { return }
        didAcquirePanelKey = false
        let panel = acquiredPanel
        acquiredPanel = nil
        panel?.releaseKeyForInlineInput()
    }
}
