import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Shared Horological Astrolabe Art Helpers (`镂空双云月相窗 · 车床金圈 · 十二黄道宫符`)

private enum YuelingMoonphaseArt {
    /// Draws a 4-point celestial compass star (`✦`) for luxury Swiss watchmaker starfields.
    static func drawCompassStar(in context: inout GraphicsContext, at pt: CGPoint, radius: CGFloat, color: Color) {
        var star = Path()
        let inner = radius * 0.26
        for i in 0..<8 {
            let a = Double(i) * (.pi / 4.0) - .pi / 2.0
            let r = (i % 2 == 0) ? radius : inner
            let p = CGPoint(x: pt.x + cos(a) * r, y: pt.y + sin(a) * r)
            if i == 0 { star.move(to: p) } else { star.addLine(to: p) }
        }
        star.closeSubpath()
        context.fill(star, with: .color(color))
    }

    /// Draws an authentic sculpted lunar sphere with layered irregular lunar maria (Seas of Tranquility & Serenity)
    /// and subtle crater rim highlights so the moon reads like engraved gold / dark slate relief rather than flat dots.
    static func drawSculptedMoon(
        in layer: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        isLit: Bool,
        style: YuelingInstrumentStyle
    ) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        layer.drawLayer { moonCtx in
            moonCtx.clip(to: Path(ellipseIn: rect))
            if isLit {
                moonCtx.fill(
                    Path(ellipseIn: rect),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldLight, location: 0.42),
                            .init(color: style.goldMid, location: 0.78),
                            .init(color: style.goldDeep, location: 1.00)
                        ]),
                        center: CGPoint(x: center.x - radius * 0.26, y: center.y - radius * 0.28),
                        startRadius: 0.5,
                        endRadius: radius * 1.15
                    )
                )
            } else {
                moonCtx.fill(
                    Path(ellipseIn: rect),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 0.26, green: 0.27, blue: 0.30), location: 0.00),
                            .init(color: Color(red: 0.14, green: 0.15, blue: 0.17), location: 0.55),
                            .init(color: Color(red: 0.075, green: 0.082, blue: 0.095), location: 1.00)
                        ]),
                        center: CGPoint(x: center.x - radius * 0.24, y: center.y - radius * 0.24),
                        startRadius: 0.5,
                        endRadius: radius * 1.1
                    )
                )
            }

            // Multi-scale irregular lunar maria washes (realistic astronomical selenography)
            let maria: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)] = [
                (-0.34, -0.20, 0.44, 0.32, 0.22),
                (0.18, -0.26, 0.38, 0.28, 0.26),
                (0.32, 0.06, 0.42, 0.36, 0.28),
                (-0.14, 0.18, 0.46, 0.30, 0.20),
                (-0.44, 0.24, 0.26, 0.22, 0.18),
                (0.08, 0.40, 0.28, 0.20, 0.22),
                (-0.04, -0.44, 0.24, 0.16, 0.16),
                (0.24, -0.04, 0.16, 0.16, 0.34)
            ]
            for (mx, my, mw, mh, alpha) in maria {
                let rRect = CGRect(
                    x: center.x + radius * mx - radius * mw * 0.5,
                    y: center.y + radius * my - radius * mh * 0.5,
                    width: radius * mw,
                    height: radius * mh
                )
                moonCtx.fill(
                    Path(ellipseIn: rRect),
                    with: .color(isLit ? style.goldDeep.opacity(alpha) : Color.black.opacity(alpha * 1.25))
                )
            }

            // Crisp micro-crater catchlight rims
            let microCraters: [(CGFloat, CGFloat, CGFloat)] = [(-0.22, -0.10, 0.13), (0.14, 0.18, 0.11), (-0.06, 0.34, 0.09)]
            for (cx, cy, cr) in microCraters {
                let crR = radius * cr
                let cRect = CGRect(x: center.x + radius * cx - crR, y: center.y + radius * cy - crR, width: crR * 2, height: crR * 2)
                moonCtx.stroke(
                    Path(ellipseIn: cRect),
                    with: .color(isLit ? style.goldCream.opacity(0.36) : Color.white.opacity(0.09)),
                    lineWidth: 0.45
                )
            }
        }
        // Subtle moonshine rim outline
        layer.stroke(
            Path(ellipseIn: rect),
            with: .color(isLit ? style.goldCream.opacity(0.80) : Color.white.opacity(0.16)),
            lineWidth: isLit ? 0.65 : 0.55
        )
    }

    /// Renders the signature Swiss twin-cloud scalloped moonphase cutout (`上弧月相窗`) with
    /// selenographic cratered gold & shadow moons, 4-point compass stars, and double-bevel filigree rim.
    static func drawTwinCloudWindow(
        in context: inout GraphicsContext,
        center: CGPoint,
        dialRadius: CGFloat,
        lunarPhase: Double,
        style: YuelingInstrumentStyle
    ) {
        let winR = dialRadius * 0.80
        let midY = center.y + dialRadius * 0.04
        let cloudR = winR * 0.50

        var aperture = Path()
        aperture.addArc(
            center: center,
            radius: winR,
            startAngle: .degrees(196),
            endAngle: .degrees(344),
            clockwise: false
        )
        aperture.addArc(
            center: CGPoint(x: center.x + winR * 0.48, y: midY + cloudR * 0.62),
            radius: cloudR,
            startAngle: .degrees(-18),
            endAngle: .degrees(-152),
            clockwise: true
        )
        aperture.addArc(
            center: CGPoint(x: center.x - winR * 0.48, y: midY + cloudR * 0.62),
            radius: cloudR,
            startAngle: .degrees(-28),
            endAngle: .degrees(-162),
            clockwise: true
        )
        aperture.closeSubpath()

        // Deep midnight enamel sky inside the recessed moonphase window
        context.drawLayer { layer in
            layer.clip(to: aperture)
            let skyRect = CGRect(x: center.x - winR, y: center.y - winR, width: winR * 2, height: winR * 1.45)
            layer.fill(
                Path(skyRect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color(red: 0.082, green: 0.088, blue: 0.110),
                        Color(red: 0.022, green: 0.025, blue: 0.034)
                    ]),
                    center: CGPoint(x: center.x, y: center.y - winR * 0.32),
                    startRadius: 2,
                    endRadius: winR
                )
            )

            // 4-point compass sparkle stars & pinpoint dust
            drawCompassStar(in: &layer, at: CGPoint(x: center.x + winR * 0.08, y: center.y - winR * 0.62), radius: max(1.8, winR * 0.085), color: style.goldCream.opacity(0.92))
            drawCompassStar(in: &layer, at: CGPoint(x: center.x - winR * 0.11, y: center.y - winR * 0.46), radius: max(1.3, winR * 0.055), color: style.goldLight.opacity(0.75))
            let stars: [(CGFloat, CGFloat, CGFloat)] = [(0.56, -0.44, 0.8), (-0.58, -0.48, 0.75), (0.00, -0.34, 0.65)]
            for (sx, sy, sr) in stars {
                let pt = CGPoint(x: center.x + winR * sx, y: center.y + winR * sy)
                layer.fill(Path(ellipseIn: CGRect(x: pt.x - sr, y: pt.y - sr, width: sr * 2, height: sr * 2)), with: .color(style.goldCream.opacity(0.80)))
            }

            // Counter-positioned sculpted selenographic moons gliding smoothly with true offline `lunarPhase`
            let phaseShift = (lunarPhase - 0.35) * 0.42
            let moonR = winR * 0.37
            let litCenter = CGPoint(x: center.x - winR * (0.33 - phaseShift * 0.4), y: center.y - winR * 0.25)
            let darkCenter = CGPoint(x: center.x + winR * (0.35 + phaseShift * 0.4), y: center.y - winR * 0.23)

            drawSculptedMoon(in: &layer, center: darkCenter, radius: moonR, isLit: false, style: style)
            drawSculptedMoon(in: &layer, center: litCenter, radius: moonR, isLit: true, style: style)

            // Recessed upper arch bevel drop shadow inside the moonphase well
            layer.stroke(
                aperture.applying(CGAffineTransform(translationX: 0, y: 1.4)),
                with: .color(Color.black.opacity(0.75)),
                lineWidth: 2.2
            )
        }

        // Sculpted double-bevel brushed-gold filigree rim outlining the twin-cloud cutout
        context.stroke(
            aperture,
            with: .linearGradient(
                Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep, style.goldLight]),
                startPoint: CGPoint(x: center.x - winR, y: center.y - winR),
                endPoint: CGPoint(x: center.x + winR, y: center.y + winR * 0.3)
            ),
            lineWidth: 1.35
        )
    }

    /// Draws an authentic CNC lathe-turned conical brushed-gold watchmaker bezel studded with countersunk brass rivets.
    static func drawRivetedGoldBezel(
        in context: inout GraphicsContext,
        center: CGPoint,
        outerR: CGFloat,
        bezelW: CGFloat,
        rivetCount: Int,
        meetingDayFractions: [Double],
        style: YuelingInstrumentStyle
    ) {
        let innerR = outerR - bezelW
        // Grounded deep shadow halo cast onto obsidian plate
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - outerR - 1.5, y: center.y - outerR + 1.8, width: (outerR + 1.5) * 2, height: (outerR + 1.5) * 2)),
            with: .color(Color.black.opacity(0.88))
        )

        // Anisotropic conical brushed champagne-gold outer ring (catches specular sheen at opposite diagonals!)
        let outerRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
        context.fill(
            Path(ellipseIn: outerRect),
            with: .conicGradient(
                Gradient(stops: [
                    .init(color: style.goldLight, location: 0.00),
                    .init(color: style.goldDeep, location: 0.16),
                    .init(color: style.goldCream, location: 0.32),
                    .init(color: style.goldMid, location: 0.48),
                    .init(color: style.goldBronzeShadow, location: 0.62),
                    .init(color: style.goldLight, location: 0.78),
                    .init(color: style.goldCream, location: 0.90),
                    .init(color: style.goldLight, location: 1.00)
                ]),
                center: center,
                angle: .degrees(-48)
            )
        )

        // Fine concentric lathe-turning bevel steps along the brass bezel face
        let outerLipR = outerR - 0.8
        context.stroke(Path(ellipseIn: CGRect(x: center.x - outerLipR, y: center.y - outerLipR, width: outerLipR * 2, height: outerLipR * 2)), with: .color(style.goldCream.opacity(0.70)), lineWidth: 0.75)
        let groove1 = outerR - bezelW * 0.22
        let groove2 = innerR + bezelW * 0.18
        for gr in [groove1, groove2] {
            context.stroke(Path(ellipseIn: CGRect(x: center.x - gr, y: center.y - gr, width: gr * 2, height: gr * 2)), with: .color(style.goldBronzeShadow.opacity(0.35)), lineWidth: 0.6)
        }

        // Sharp inner chamfer wall dropping down into the dark enamel dial
        context.stroke(
            Path(ellipseIn: CGRect(x: center.x - innerR - 0.8, y: center.y - innerR - 0.8, width: (innerR + 0.8) * 2, height: (innerR + 0.8) * 2)),
            with: .color(style.goldBronzeShadow.opacity(0.92)),
            lineWidth: 1.5
        )

        // Countersunk 3D brass rivets around the bezel ring (meeting pins pop brighter!)
        let midR = (outerR + innerR) * 0.5
        let rivetR = max(1.4, bezelW * 0.21)
        let activeSlots: Set<Int> = Set(meetingDayFractions.map { frac in
            Int((frac * Double(rivetCount)).rounded()) % max(1, rivetCount)
        })
        for i in 0..<rivetCount {
            let a = (Double(i) / Double(rivetCount)) * .pi * 2.0 - .pi / 2.0
            let p = CGPoint(x: center.x + cos(a) * midR, y: center.y + sin(a) * midR)
            let isHot = activeSlots.contains(i)
            let rr = isHot ? rivetR * 1.15 : rivetR
            // Countersunk socket dimple
            let sockR = rr * 1.28
            context.fill(Path(ellipseIn: CGRect(x: p.x - sockR, y: p.y - sockR + 0.4, width: sockR * 2, height: sockR * 2)), with: .color(style.goldBronzeShadow.opacity(0.88)))
            // Sculpted hemispherical brass rivet dome
            context.fill(
                Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2)),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: isHot ? Color.white.opacity(0.98) : style.goldCream, location: 0.00),
                        .init(color: isHot ? style.goldCream : style.goldLight, location: 0.38),
                        .init(color: style.goldMid, location: 0.72),
                        .init(color: style.goldDeep, location: 1.00)
                    ]),
                    center: CGPoint(x: p.x - rr * 0.32, y: p.y - rr * 0.32),
                    startRadius: 0.1,
                    endRadius: rr * 1.28
                )
            )
        }
    }
}

// MARK: - 1×1 Lunar Astrolabe Seal (`单印浑天月相仪`)

struct YuelingAstrolabeSeal1x1: View {
    let dayNumber: String
    let monthShort: String
    let lunarPhase: Double
    let meetingFractions: [Double]
    let style: YuelingInstrumentStyle

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Canvas { context, size in
                    let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let outerR = min(size.width, size.height) * 0.49
                    let bezelW = max(5.6, outerR * 0.178)
                    let innerR = outerR - bezelW

                    YuelingMoonphaseArt.drawRivetedGoldBezel(
                        in: &context,
                        center: c,
                        outerR: outerR,
                        bezelW: bezelW,
                        rivetCount: 12,
                        meetingDayFractions: meetingFractions,
                        style: style
                    )

                    // Matte obsidian enamel dial body with recessed upper bevel shadow
                    let dialRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
                    context.fill(
                        Path(ellipseIn: dialRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                Color(red: 0.155, green: 0.163, blue: 0.178),
                                Color(red: 0.078, green: 0.084, blue: 0.096),
                                Color(red: 0.036, green: 0.039, blue: 0.048)
                            ]),
                            center: CGPoint(x: c.x, y: c.y + innerR * 0.28),
                            startRadius: 2,
                            endRadius: innerR * 1.15
                        )
                    )
                    context.stroke(Path(ellipseIn: dialRect.insetBy(dx: 0.8, dy: 0.8)), with: .color(Color.black.opacity(0.85)), lineWidth: 2.0)

                    // Twin-cloud upper lunar phase cutout window
                    YuelingMoonphaseArt.drawTwinCloudWindow(
                        in: &context,
                        center: c,
                        dialRadius: innerR,
                        lunarPhase: lunarPhase,
                        style: style
                    )

                    // Turned brass center arbor cap beneath cloud cusp
                    let pinR = max(2.0, innerR * 0.072)
                    context.fill(
                        Path(ellipseIn: CGRect(x: c.x - pinR, y: c.y - pinR + 1.8, width: pinR * 2, height: pinR * 2)),
                        with: .radialGradient(
                            Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep]),
                            center: CGPoint(x: c.x - 0.8, y: c.y + 0.8),
                            startRadius: 0.2,
                            endRadius: pinR * 1.2
                        )
                    )
                }

                // Precision engraved warm champagne-gold date (`20` / `DEC`) inside lower enamel field
                VStack(spacing: -1) {
                    Text(dayNumber.isEmpty ? "20" : dayNumber)
                        .font(.system(size: max(14, side * 0.195), weight: .regular, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(style.warmGoldInk)
                    Text(monthShort.uppercased())
                        .font(.system(size: max(7.0, side * 0.082), weight: .medium, design: .rounded))
                        .tracking(0.85)
                        .foregroundStyle(style.warmGoldInk.opacity(0.76))
                }
                .offset(y: side * 0.19)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 2×1 Left Half-Cropped Moonphase Dial (`日晷半隐月相盘`)

struct YuelingHalfCroppedMoonDial: View {
    let lunarPhase: Double
    let solarProgress: Double
    let style: YuelingInstrumentStyle

    var body: some View {
        Canvas { context, size in
            let r = min(size.height * 0.46, size.width * 0.94)
            let c = CGPoint(x: 2.0, y: size.height * 0.5)
            let bezelW = max(4.6, r * 0.135)
            let innerR = r - bezelW
            let trackInnerR = innerR * 0.78

            // Outer chamfered conic-brushed gold bezel arc + grounded shadow
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - r - 1.5, y: c.y - r + 1.5, width: (r + 1.5) * 2, height: (r + 1.5) * 2)),
                with: .color(Color.black.opacity(0.86))
            )
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                with: .conicGradient(
                    Gradient(stops: [
                        .init(color: style.goldCream, location: 0.00),
                        .init(color: style.goldDeep, location: 0.25),
                        .init(color: style.goldLight, location: 0.55),
                        .init(color: style.goldMid, location: 0.80),
                        .init(color: style.goldCream, location: 1.00)
                    ]),
                    center: c,
                    angle: .degrees(-40)
                )
            )

            // Dark lunar dial face + inner fine track chapter ring
            let dialRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
            context.fill(
                Path(ellipseIn: dialRect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color(red: 0.16, green: 0.17, blue: 0.19),
                        Color(red: 0.048, green: 0.052, blue: 0.064)
                    ]),
                    center: CGPoint(x: c.x + innerR * 0.3, y: c.y),
                    startRadius: 2,
                    endRadius: innerR
                )
            )
            context.stroke(
                Path(ellipseIn: CGRect(x: c.x - trackInnerR, y: c.y - trackInnerR, width: trackInnerR * 2, height: trackInnerR * 2)),
                with: .color(style.goldMid.opacity(0.42)),
                lineWidth: 0.65
            )

            // Outer radial sundial graduation ticks inside the chapter band
            for i in 0..<36 {
                let a = (Double(i) / 36.0) * .pi * 2.0
                let isMajor = i % 3 == 0
                let len: CGFloat = isMajor ? 5.6 : 2.8
                var tick = Path()
                tick.move(to: CGPoint(x: c.x + cos(a) * (innerR - 1.4 - len), y: c.y + sin(a) * (innerR - 1.4 - len)))
                tick.addLine(to: CGPoint(x: c.x + cos(a) * (innerR - 1.4), y: c.y + sin(a) * (innerR - 1.4)))
                context.stroke(tick, with: .color(isMajor ? style.goldLight.opacity(0.88) : style.goldMid.opacity(0.42)), lineWidth: isMajor ? 0.95 : 0.5)
            }

            // Textured dark lunar backdrop + sculpted anisotropic brushed-gold moon emerging inside half-dial
            context.drawLayer { layer in
                layer.clip(to: Path(ellipseIn: CGRect(x: c.x - trackInnerR, y: c.y - trackInnerR, width: trackInnerR * 2, height: trackInnerR * 2)))
                // Subtle dark cratered selenographic shadow moon behind the gold disc
                YuelingMoonphaseArt.drawSculptedMoon(
                    in: &layer,
                    center: CGPoint(x: c.x + trackInnerR * 0.25, y: c.y),
                    radius: trackInnerR * 0.85,
                    isLit: false,
                    style: style
                )
                let moonR = innerR * 0.58
                let moonRect = CGRect(x: c.x - moonR * 0.54, y: c.y - moonR, width: moonR * 2, height: moonR * 2)
                layer.fill(
                    Path(ellipseIn: moonRect),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldLight, location: 0.30),
                            .init(color: style.goldMid, location: 0.68),
                            .init(color: style.goldDeep, location: 1.00)
                        ]),
                        startPoint: CGPoint(x: moonRect.minX, y: moonRect.minY),
                        endPoint: CGPoint(x: moonRect.maxX, y: moonRect.maxY)
                    )
                )
                layer.stroke(Path(ellipseIn: moonRect), with: .color(style.goldCream.opacity(0.75)), lineWidth: 0.7)
            }

            // Tapered watchmaker dagger sundial hand angled gracefully upward-right across the arc
            let angle = (-48.0 + solarProgress * 30.0) * .pi / 180.0
            let perp = angle + .pi / 2.0
            let tip = CGPoint(x: c.x + cos(angle) * (innerR * 0.94), y: c.y + sin(angle) * (innerR * 0.94))
            var dagger = Path()
            dagger.move(to: CGPoint(x: c.x + cos(perp) * 1.9, y: c.y + sin(perp) * 1.9))
            dagger.addLine(to: tip)
            dagger.addLine(to: CGPoint(x: c.x - cos(perp) * 1.9, y: c.y - sin(perp) * 1.9))
            dagger.closeSubpath()
            context.fill(dagger.applying(CGAffineTransform(translationX: 1.0, y: 1.8)), with: .color(Color.black.opacity(0.72)))
            context.fill(dagger, with: .color(style.goldCream))

            // Concentric stepped brass pivot arbor boss
            let hubR: CGFloat = 4.6
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - hubR, y: c.y - hubR, width: hubR * 2, height: hubR * 2)),
                with: .radialGradient(
                    Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep]),
                    center: CGPoint(x: c.x - 1, y: c.y - 1),
                    startRadius: 0.2,
                    endRadius: hubR * 1.2
                )
            )
            context.fill(Path(ellipseIn: CGRect(x: c.x - 1.6, y: c.y - 1.6, width: 3.2, height: 3.2)), with: .color(style.goldBronzeShadow))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 1×2 Top Miniature Lunar Seal (`竖式顶部微缩月相印`)

struct YuelingVerticalMoonSeal: View {
    let lunarPhase: Double
    let style: YuelingInstrumentStyle

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = min(size.width, size.height) * 0.48
            let innerR = outerR - 4.0

            // Grounded shadow & sculpted double-rimmed bezel
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - outerR - 1.2, y: c.y - outerR + 1.6, width: (outerR + 1.2) * 2, height: (outerR + 1.2) * 2)),
                with: .color(Color.black.opacity(0.88))
            )
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)),
                with: .conicGradient(
                    Gradient(colors: [style.goldCream, style.goldDeep, style.goldLight, style.goldMid, style.goldCream]),
                    center: c,
                    angle: .degrees(-45)
                )
            )
            let darkRingR = outerR - 1.5
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - darkRingR, y: c.y - darkRingR, width: darkRingR * 2, height: darkRingR * 2)),
                with: .color(Color(red: 0.068, green: 0.072, blue: 0.085))
            )

            // Four cardinal micro brushed-gold studs
            for i in 0..<4 {
                let a = Double(i) * (.pi / 2.0)
                let p = CGPoint(x: c.x + cos(a) * (outerR - 2.6), y: c.y + sin(a) * (outerR - 2.6))
                context.fill(Path(ellipseIn: CGRect(x: p.x - 1.25, y: p.y - 1.25, width: 2.5, height: 2.5)), with: .color(style.goldCream))
            }

            // Inner deep textured lunar chamber with sculpted selenographic dark moon + conically-brushed gold disc
            let chamberRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
            context.drawLayer { layer in
                layer.clip(to: Path(ellipseIn: chamberRect))
                layer.fill(Path(ellipseIn: chamberRect), with: .color(Color(red: 0.036, green: 0.040, blue: 0.050)))
                YuelingMoonphaseArt.drawSculptedMoon(
                    in: &layer,
                    center: CGPoint(x: c.x + innerR * 0.20, y: c.y),
                    radius: innerR * 0.78,
                    isLit: false,
                    style: style
                )

                let discR = innerR * 0.66
                let offsetX = CGFloat((lunarPhase - 0.5) * 3.5)
                let discCenter = CGPoint(x: c.x - innerR * 0.14 + offsetX, y: c.y)
                let discRect = CGRect(x: discCenter.x - discR, y: discCenter.y - discR, width: discR * 2, height: discR * 2)
                layer.fill(
                    Path(ellipseIn: discRect.offsetBy(dx: 1.5, dy: 1.2)),
                    with: .color(Color.black.opacity(0.70))
                )
                layer.fill(
                    Path(ellipseIn: discRect),
                    with: .conicGradient(
                        Gradient(stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldMid, location: 0.25),
                            .init(color: style.goldCream, location: 0.52),
                            .init(color: style.goldDeep, location: 0.78),
                            .init(color: style.goldCream, location: 1.00)
                        ]),
                        center: discCenter,
                        angle: .degrees(-35)
                    )
                )
                layer.stroke(Path(ellipseIn: discRect), with: .color(style.goldCream.opacity(0.75)), lineWidth: 0.65)
            }
            context.stroke(Path(ellipseIn: chamberRect), with: .color(style.goldMid.opacity(0.60)), lineWidth: 0.7)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 2×2 Master Zodiac & Constellation Astrolabe (`2×2 浑天月相总仪`)

struct YuelingMasterZodiacAstrolabe: View {
    let lunarPhase: Double
    let solarProgress: Double
    let meetingFractions: [Double]
    let style: YuelingInstrumentStyle

    private static let zodiacGlyphs = ["♈︎", "♉︎", "♊︎", "♋︎", "♌︎", "♍︎", "♎︎", "♏︎", "♐︎", "♑︎", "♒︎", "♓︎"]

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = min(size.width, size.height) * 0.49
            let bezelW = max(5.4, outerR * 0.132)
            let zodiacOuterR = outerR - bezelW
            let zodiacInnerR = zodiacOuterR * 0.76

            YuelingMoonphaseArt.drawRivetedGoldBezel(
                in: &context,
                center: c,
                outerR: outerR,
                bezelW: bezelW,
                rivetCount: 12,
                meetingDayFractions: meetingFractions,
                style: style
            )

            // Outer midnight-slate zodiac chapter band
            let zodiacRect = CGRect(x: c.x - zodiacOuterR, y: c.y - zodiacOuterR, width: zodiacOuterR * 2, height: zodiacOuterR * 2)
            context.fill(
                Path(ellipseIn: zodiacRect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color(red: 0.138, green: 0.146, blue: 0.162),
                        Color(red: 0.052, green: 0.058, blue: 0.070)
                    ]),
                    center: c,
                    startRadius: zodiacInnerR * 0.5,
                    endRadius: zodiacOuterR
                )
            )

            // 12 radial zodiac sector dividers + 12 authentic tangent-rotated astronomical zodiac glyphs
            let glyphR = (zodiacOuterR + zodiacInnerR) * 0.50
            let glyphFontSize = max(5.6, (zodiacOuterR - zodiacInnerR) * 0.62)
            for i in 0..<12 {
                let a = (Double(i) / 12.0) * .pi * 2.0 - .pi / 2.0
                var div = Path()
                div.move(to: CGPoint(x: c.x + cos(a) * zodiacInnerR, y: c.y + sin(a) * zodiacInnerR))
                div.addLine(to: CGPoint(x: c.x + cos(a) * zodiacOuterR, y: c.y + sin(a) * zodiacOuterR))
                context.stroke(div, with: .color(style.goldMid.opacity(0.36)), lineWidth: 0.55)

                let midA = a + .pi / 12.0
                let gp = CGPoint(x: c.x + cos(midA) * glyphR, y: c.y + sin(midA) * glyphR)
                context.drawLayer { gCtx in
                    gCtx.translateBy(x: gp.x, y: gp.y)
                    gCtx.rotate(by: .radians(midA + .pi / 2.0))
                    gCtx.draw(
                        Text(Self.zodiacGlyphs[i])
                            .font(.system(size: glyphFontSize, weight: .regular))
                            .foregroundStyle(style.goldLight.opacity(0.84)),
                        at: .zero
                    )
                }
            }

            // Inner brass ring separating zodiac chapter band from central starfield & moonphase
            let innerRect = CGRect(x: c.x - zodiacInnerR, y: c.y - zodiacInnerR, width: zodiacInnerR * 2, height: zodiacInnerR * 2)
            context.fill(Path(ellipseIn: innerRect), with: .color(Color(red: 0.044, green: 0.048, blue: 0.060)))
            context.stroke(Path(ellipseIn: innerRect), with: .color(style.goldMid.opacity(0.82)), lineWidth: 0.95)

            // Celestial ecliptic arc + lower multi-cluster constellation web with compass stars
            let constNodes: [(CGFloat, CGFloat)] = [
                (-0.56, 0.20), (-0.30, 0.44), (-0.06, 0.34), (0.16, 0.56), (0.44, 0.32), (0.28, 0.14), (0.58, 0.08)
            ]
            var starWeb = Path()
            for idx in 0..<(constNodes.count - 1) {
                let a = constNodes[idx]
                let b = constNodes[idx + 1]
                starWeb.move(to: CGPoint(x: c.x + zodiacInnerR * a.0, y: c.y + zodiacInnerR * a.1))
                starWeb.addLine(to: CGPoint(x: c.x + zodiacInnerR * b.0, y: c.y + zodiacInnerR * b.1))
            }
            context.stroke(starWeb, with: .color(style.goldMid.opacity(0.40)), lineWidth: 0.55)
            for (idx, node) in constNodes.enumerated() {
                let p = CGPoint(x: c.x + zodiacInnerR * node.0, y: c.y + zodiacInnerR * node.1)
                if idx == 1 || idx == 4 {
                    YuelingMoonphaseArt.drawCompassStar(in: &context, at: p, radius: 2.3, color: style.goldCream.opacity(0.92))
                } else {
                    context.fill(Path(ellipseIn: CGRect(x: p.x - 1.0, y: p.y - 1.0, width: 2.0, height: 2.0)), with: .color(style.goldCream.opacity(0.85)))
                }
            }

            // Twin-cloud upper lunar phase cutout inside the inner astrolabe circle
            YuelingMoonphaseArt.drawTwinCloudWindow(
                in: &context,
                center: c,
                dialRadius: zodiacInnerR * 0.98,
                lunarPhase: lunarPhase,
                style: style
            )

            // Tapered watchmaker dagger astrolabe hands with cast shadows
            let mainAngle = (-44.0 + solarProgress * 20.0) * .pi / 180.0
            let secAngle = (142.0 + solarProgress * 16.0) * .pi / 180.0
            let perp = mainAngle + .pi / 2.0
            let mainTip = CGPoint(x: c.x + cos(mainAngle) * (zodiacOuterR * 0.92), y: c.y + sin(mainAngle) * (zodiacOuterR * 0.92))
            let tail = CGPoint(x: c.x - cos(mainAngle) * 7.0, y: c.y - sin(mainAngle) * 7.0)
            var mainDagger = Path()
            mainDagger.move(to: tail)
            mainDagger.addLine(to: CGPoint(x: c.x + cos(perp) * 1.8, y: c.y + sin(perp) * 1.8))
            mainDagger.addLine(to: mainTip)
            mainDagger.addLine(to: CGPoint(x: c.x - cos(perp) * 1.8, y: c.y - sin(perp) * 1.8))
            mainDagger.closeSubpath()
            context.fill(mainDagger.applying(CGAffineTransform(translationX: 1.1, y: 1.6)), with: .color(Color.black.opacity(0.75)))
            context.fill(mainDagger, with: .color(style.goldCream))

            var secHand = Path()
            secHand.move(to: c)
            secHand.addLine(to: CGPoint(x: c.x + cos(secAngle) * (zodiacInnerR * 0.76), y: c.y + sin(secAngle) * (zodiacInnerR * 0.76)))
            context.stroke(secHand, with: .color(style.goldLight.opacity(0.92)), style: StrokeStyle(lineWidth: 1.05, lineCap: .round))

            // Stepped brushed-gold center arbor jewel cap
            let capR: CGFloat = 4.0
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - capR, y: c.y - capR, width: capR * 2, height: capR * 2)),
                with: .radialGradient(
                    Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep]),
                    center: CGPoint(x: c.x - 1, y: c.y - 1),
                    startRadius: 0.2,
                    endRadius: capR * 1.2
                )
            )
            context.stroke(Path(ellipseIn: CGRect(x: c.x - capR, y: c.y - capR, width: capR * 2, height: capR * 2)), with: .color(style.goldBronzeShadow), lineWidth: 0.55)
            context.fill(Path(ellipseIn: CGRect(x: c.x - 1.3, y: c.y - 1.3, width: 2.6, height: 2.6)), with: .color(style.goldBronzeShadow))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Independent Compartment Large 24h Astrolabe ↔ Solar Eclipse Corona Ring (`独立月令舱大浑仪 ↔ 日蚀光环`)

struct YuelingCompartmentAstrolabe: View {
    let isEclipseLocked: Bool
    let lunarPhase: Double
    let solarProgress: Double
    let meetingFractions: [Double]
    let style: YuelingInstrumentStyle
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            if isEclipseLocked {
                eclipseCoronaBody
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                openAstrolabeBody
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isEclipseLocked)
    }

    // State 01: 3-Ring Watchmaker Bezel (Recessed Dark 12-Rivet Channel) + 24h Rotated Numerals + Radially Brushed 3D Gold Crescent (Exact Image 2 Top!)
    private var openAstrolabeBody: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = min(size.width, size.height) * 0.49
            let rivetTrackOuterR = outerR - 2.6
            let rivetTrackInnerR = outerR - max(10.0, outerR * 0.145)
            let chapterOuterR = rivetTrackInnerR - 1.8
            let innerR = chapterOuterR * 0.79

            // 1. Grounded drop shadow & outer conic-brushed gold bezel wall
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - outerR - 1.8, y: c.y - outerR + 2.2, width: (outerR + 1.8) * 2, height: (outerR + 1.8) * 2)),
                with: .color(Color.black.opacity(0.88))
            )
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)),
                with: .conicGradient(
                    Gradient(stops: [
                        .init(color: style.goldCream, location: 0.00),
                        .init(color: style.goldDeep, location: 0.18),
                        .init(color: style.goldLight, location: 0.36),
                        .init(color: style.goldBronzeShadow, location: 0.56),
                        .init(color: style.goldCream, location: 0.78),
                        .init(color: style.goldCream, location: 1.00)
                    ]),
                    center: c,
                    angle: .degrees(-45)
                )
            )

            // 2. Recessed matte-obsidian perimeter rivet track (`proto-comp.png` signature!)
            let trackRect = CGRect(x: c.x - rivetTrackOuterR, y: c.y - rivetTrackOuterR, width: rivetTrackOuterR * 2, height: rivetTrackOuterR * 2)
            context.fill(Path(ellipseIn: trackRect), with: .color(Color(red: 0.068, green: 0.072, blue: 0.082)))

            // 12 sculpted 3D brushed-gold dome rivets seated inside the dark recessed perimeter track
            let rivetMidR = (rivetTrackOuterR + rivetTrackInnerR) * 0.5
            let rivetR = max(2.0, (rivetTrackOuterR - rivetTrackInnerR) * 0.30)
            for i in 0..<12 {
                let a = (Double(i) / 12.0) * .pi * 2.0 - .pi / 2.0
                let p = CGPoint(x: c.x + cos(a) * rivetMidR, y: c.y + sin(a) * rivetMidR)
                context.fill(Path(ellipseIn: CGRect(x: p.x - rivetR - 0.6, y: p.y - rivetR + 0.6, width: (rivetR + 0.6) * 2, height: (rivetR + 0.6) * 2)), with: .color(Color.black.opacity(0.90)))
                context.fill(
                    Path(ellipseIn: CGRect(x: p.x - rivetR, y: p.y - rivetR, width: rivetR * 2, height: rivetR * 2)),
                    with: .radialGradient(
                        Gradient(colors: [style.goldCream, style.goldLight, style.goldMid, style.goldDeep]),
                        center: CGPoint(x: p.x - rivetR * 0.3, y: p.y - rivetR * 0.3),
                        startRadius: 0.2,
                        endRadius: rivetR * 1.25
                    )
                )
            }

            // Inner stepped brushed-gold bezel lip separating rivet channel from 24h chapter ring
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - rivetTrackInnerR, y: c.y - rivetTrackInnerR, width: rivetTrackInnerR * 2, height: rivetTrackInnerR * 2)),
                with: .linearGradient(
                    Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep, style.goldLight]),
                    startPoint: CGPoint(x: c.x - rivetTrackInnerR, y: c.y - rivetTrackInnerR),
                    endPoint: CGPoint(x: c.x + rivetTrackInnerR, y: c.y + rivetTrackInnerR)
                )
            )

            // 3. Dark obsidian 24-hour chapter band + fine ticks + 12 tangentially rotated even hour numerals (`24, 2, 4 ... 22`)
            let chapterRect = CGRect(x: c.x - chapterOuterR, y: c.y - chapterOuterR, width: chapterOuterR * 2, height: chapterOuterR * 2)
            context.fill(Path(ellipseIn: chapterRect), with: .color(Color(red: 0.056, green: 0.060, blue: 0.072)))

            let tickR = chapterOuterR - 1.2
            for i in 0..<96 {
                // Leave crisp quiet breathing cutouts directly behind each of the 12 even numerals (`i % 8 == 0`)
                let m = i % 8
                if m == 0 || m == 1 || m == 7 { continue }
                let a = (Double(i) / 96.0) * .pi * 2.0 - .pi / 2.0
                let isOddHour = m == 4
                let tickLen: CGFloat = isOddHour ? 4.4 : 2.3
                var t = Path()
                t.move(to: CGPoint(x: c.x + cos(a) * (tickR - tickLen), y: c.y + sin(a) * (tickR - tickLen)))
                t.addLine(to: CGPoint(x: c.x + cos(a) * tickR, y: c.y + sin(a) * tickR))
                context.stroke(t, with: .color(isOddHour ? style.goldLight.opacity(0.84) : style.goldMid.opacity(0.44)), lineWidth: isOddHour ? 0.85 : 0.45)
            }

            let numR = (chapterOuterR + innerR) * 0.50
            for slot in 0..<12 {
                let hour = slot == 0 ? 24 : slot * 2
                let a = (Double(slot) / 12.0) * .pi * 2.0 - .pi / 2.0
                let pt = CGPoint(x: c.x + cos(a) * numR, y: c.y + sin(a) * numR)
                let uprightAngle = (slot >= 4 && slot <= 8) ? (a - .pi / 2.0) : (a + .pi / 2.0)
                context.drawLayer { nCtx in
                    nCtx.translateBy(x: pt.x, y: pt.y)
                    nCtx.rotate(by: .radians(uprightAngle))
                    nCtx.draw(
                        Text("\(hour)")
                            .font(.system(size: 5.8, weight: .medium, design: .rounded))
                            .foregroundStyle(style.warmGoldInk.opacity(0.86)),
                        at: .zero
                    )
                }
            }

            // 4. Inner deep midnight starfield & polar astrolabe coordinate filigree grid
            let innerRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
            context.fill(
                Path(ellipseIn: innerRect),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 0.115, green: 0.122, blue: 0.140), Color(red: 0.028, green: 0.032, blue: 0.040)]),
                    center: c,
                    startRadius: 2,
                    endRadius: innerR
                )
            )
            context.stroke(Path(ellipseIn: innerRect), with: .color(style.goldMid.opacity(0.82)), lineWidth: 0.95)

            for mult in [0.42, 0.72] as [CGFloat] {
                let rr = innerR * mult
                context.stroke(
                    Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                    with: .color(style.goldMid.opacity(0.25)),
                    lineWidth: 0.55
                )
            }
            for spokeIdx in 0..<8 {
                let a = Double(spokeIdx) * (.pi / 4.0)
                var spoke = Path()
                spoke.move(to: c)
                spoke.addLine(to: CGPoint(x: c.x + cos(a) * innerR, y: c.y + sin(a) * innerR))
                context.stroke(spoke, with: .color(style.goldMid.opacity(0.22)), lineWidth: 0.5)
            }

            // Twin slender celestial pointers tipped with 4-point compass stars (`✦`)
            for (deg, lenF) in [(-42.0, 0.80), (14.0, 0.66)] as [(Double, CGFloat)] {
                let a = deg * .pi / 180.0
                let tip = CGPoint(x: c.x + cos(a) * (innerR * lenF), y: c.y + sin(a) * (innerR * lenF))
                var ptr = Path()
                ptr.move(to: c)
                ptr.addLine(to: tip)
                context.stroke(ptr, with: .color(style.goldLight.opacity(0.84)), lineWidth: 0.9)
                YuelingMoonphaseArt.drawCompassStar(in: &context, at: tip, radius: 3.6, color: style.goldCream)
            }

            // 5. Sculpted 3D Radially-Brushed Champagne-Gold Crescent Moon with soft cast shadow
            let crescentR = innerR * 0.85
            let shadowOffset = crescentR * (0.58 + CGFloat(sin(lunarPhase * .pi) * 0.08))
            // Grounded shadow cast onto the celestial coordinate grid below
            context.drawLayer { layer in
                let sc = CGPoint(x: c.x + 2.0, y: c.y + 2.4)
                let outerCircle = Path(ellipseIn: CGRect(x: sc.x - crescentR, y: sc.y - crescentR, width: crescentR * 2, height: crescentR * 2))
                let cutoutCircle = Path(ellipseIn: CGRect(x: sc.x - crescentR + shadowOffset, y: sc.y - crescentR, width: crescentR * 2, height: crescentR * 2))
                layer.clip(to: outerCircle)
                var mask = Path()
                mask.addRect(CGRect(x: sc.x - crescentR * 1.3, y: sc.y - crescentR * 1.3, width: crescentR * 2.6, height: crescentR * 2.6))
                mask.addPath(cutoutCircle)
                layer.clip(to: mask, style: FillStyle(eoFill: true))
                layer.fill(outerCircle, with: .color(Color.black.opacity(0.70)))
            }
            // Radially-brushed 3D brushed gold crescent body + curved metallic lathe striation lines
            context.drawLayer { layer in
                let outerCircle = Path(ellipseIn: CGRect(x: c.x - crescentR, y: c.y - crescentR, width: crescentR * 2, height: crescentR * 2))
                let cutoutCircle = Path(ellipseIn: CGRect(x: c.x - crescentR + shadowOffset, y: c.y - crescentR, width: crescentR * 2, height: crescentR * 2))
                layer.clip(to: outerCircle)
                var mask = Path()
                mask.addRect(CGRect(x: c.x - crescentR * 1.3, y: c.y - crescentR * 1.3, width: crescentR * 2.6, height: crescentR * 2.6))
                mask.addPath(cutoutCircle)
                layer.clip(to: mask, style: FillStyle(eoFill: true))

                layer.fill(
                    outerCircle,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldLight, location: 0.24),
                            .init(color: style.goldMid, location: 0.56),
                            .init(color: style.goldDeep, location: 0.88),
                            .init(color: style.goldLight, location: 1.00)
                        ]),
                        startPoint: CGPoint(x: c.x - crescentR, y: c.y - crescentR),
                        endPoint: CGPoint(x: c.x + crescentR * 0.2, y: c.y + crescentR)
                    )
                )
                // Delicate brushed-metal satin striation arcs following the crescent body
                for step in stride(from: 0.48, through: 0.96, by: 0.07) {
                    let sr = crescentR * step
                    layer.stroke(
                        Path(ellipseIn: CGRect(x: c.x - sr, y: c.y - sr, width: sr * 2, height: sr * 2)),
                        with: .color(style.goldBronzeShadow.opacity(0.16)),
                        lineWidth: 0.5
                    )
                }
                // Bright concave beveled inner specular lip
                layer.stroke(cutoutCircle, with: .color(style.goldCream.opacity(0.85)), lineWidth: 1.2)
            }

            // Central astrolabe brass arbor boss
            let bossR: CGFloat = 3.8
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - bossR, y: c.y - bossR, width: bossR * 2, height: bossR * 2)),
                with: .radialGradient(
                    Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep]),
                    center: CGPoint(x: c.x - 1, y: c.y - 1),
                    startRadius: 0.2,
                    endRadius: bossR * 1.3
                )
            )
            context.stroke(Path(ellipseIn: CGRect(x: c.x - bossR, y: c.y - bossR, width: bossR * 2, height: bossR * 2)), with: .color(style.goldBronzeShadow), lineWidth: 0.5)
        }
    }

    // State 02: 4-Step Lathe-Turned Brass Bezel + Asymmetric 10:30 Diamond-Ring Solar Eclipse Corona (Exact Image 2 Bottom!)
    private var eclipseCoronaBody: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = min(size.width, size.height) * 0.49
            let bezelW = max(11.5, outerR * 0.215)
            let coronaOuterR = outerR - bezelW
            let occulterR = coronaOuterR * 0.72

            // 1. Grounded shadow + 4-step conical lathe-turned brushed champagne-gold outer ring
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - outerR - 1.8, y: c.y - outerR + 2.0, width: (outerR + 1.8) * 2, height: (outerR + 1.8) * 2)),
                with: .color(Color.black.opacity(0.88))
            )
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)),
                with: .conicGradient(
                    Gradient(stops: [
                        .init(color: style.goldCream, location: 0.00),
                        .init(color: style.goldDeep, location: 0.16),
                        .init(color: style.goldCream, location: 0.34),
                        .init(color: style.goldMid, location: 0.50),
                        .init(color: style.goldBronzeShadow, location: 0.66),
                        .init(color: style.goldLight, location: 0.82),
                        .init(color: style.goldCream, location: 1.00)
                    ]),
                    center: c,
                    angle: .degrees(-50)
                )
            )

            // 4 subtle silky concentric lathe-turned brass steps (smooth satin watchmaker finish)
            for stepFrac in [0.22, 0.48, 0.74] as [CGFloat] {
                let gr = outerR - bezelW * stepFrac
                context.stroke(Path(ellipseIn: CGRect(x: c.x - gr, y: c.y - gr, width: gr * 2, height: gr * 2)), with: .color(style.goldBronzeShadow.opacity(0.32)), lineWidth: 0.85)
                let hr = gr - 0.85
                context.stroke(Path(ellipseIn: CGRect(x: c.x - hr, y: c.y - hr, width: hr * 2, height: hr * 2)), with: .color(style.goldCream.opacity(0.28)), lineWidth: 0.50)
            }

            // 4 elongated luminous diamond-lozenge cardinal pips at 12, 3, 6, 9 o'clock (exact Image 2 detail!)
            let pipR = outerR - bezelW * 0.50
            for i in 0..<4 {
                let a = Double(i) * (.pi / 2.0) - .pi / 2.0
                let p = CGPoint(x: c.x + cos(a) * pipR, y: c.y + sin(a) * pipR)
                context.drawLayer { dCtx in
                    dCtx.translateBy(x: p.x, y: p.y)
                    dCtx.rotate(by: .radians(a))
                    var lozenge = Path()
                    lozenge.move(to: CGPoint(x: -3.4, y: 0))
                    lozenge.addLine(to: CGPoint(x: 0, y: -1.6))
                    lozenge.addLine(to: CGPoint(x: 3.4, y: 0))
                    lozenge.addLine(to: CGPoint(x: 0, y: 1.6))
                    lozenge.closeSubpath()
                    dCtx.fill(lozenge, with: .color(Color.white.opacity(0.95)))
                }
            }

            // 2. Deep pitch-obsidian solar eclipse shadow valley (`0 fps` static optical corona bloom)
            let wellRect = CGRect(x: c.x - coronaOuterR, y: c.y - coronaOuterR, width: coronaOuterR * 2, height: coronaOuterR * 2)
            context.fill(Path(ellipseIn: wellRect), with: .color(Color(red: 0.018, green: 0.015, blue: 0.013)))

            // Narrow blazing fiery-amber solar corona radiating from the moon edge out into true pitch-black shadow valley
            context.fill(
                Path(ellipseIn: wellRect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: style.goldCream.opacity(0.92), location: 0.00),
                        .init(color: style.eclipseAmber.opacity(0.76), location: 0.14),
                        .init(color: Color(red: 0.68, green: 0.34, blue: 0.08).opacity(0.38), location: 0.36),
                        .init(color: Color(red: 0.22, green: 0.11, blue: 0.03).opacity(0.14), location: 0.64),
                        .init(color: Color(red: 0.02, green: 0.015, blue: 0.013).opacity(0.0), location: 0.92)
                    ]),
                    center: c,
                    startRadius: occulterR * 0.97,
                    endRadius: coronaOuterR
                )
            )

            // 72 varied-length delicate golden coronal rays & astronomical eclipse ticks radiating into dark valley
            for i in 0..<72 {
                let a = (Double(i) / 72.0) * .pi * 2.0
                let isCardinal = i % 18 == 0
                let isMajor = i % 6 == 0
                let organic = CGFloat(sin(Double(i) * 1.7) * 1.4)
                let len: CGFloat = (isCardinal ? 8.5 : (isMajor ? 6.0 : 3.2)) + organic
                var tick = Path()
                tick.move(to: CGPoint(x: c.x + cos(a) * (occulterR + 1.0), y: c.y + sin(a) * (occulterR + 1.0)))
                tick.addLine(to: CGPoint(x: c.x + cos(a) * (occulterR + 1.0 + len), y: c.y + sin(a) * (occulterR + 1.0 + len)))
                context.stroke(tick, with: .color(style.goldCream.opacity(isMajor ? 0.64 : 0.26)), lineWidth: isMajor ? 0.80 : 0.45)
            }

            // Asymmetric 10:30 o'clock "Diamond Ring" blazing white-gold solar prominence flare (`proto-comp.png` signature!)
            let flareAngle = -132.0 * .pi / 180.0
            let flarePt = CGPoint(x: c.x + cos(flareAngle) * occulterR, y: c.y + sin(flareAngle) * occulterR)
            context.drawLayer { fCtx in
                fCtx.clip(to: Path(ellipseIn: wellRect))
                let bloomR = coronaOuterR * 0.46
                fCtx.fill(
                    Path(ellipseIn: CGRect(x: flarePt.x - bloomR, y: flarePt.y - bloomR, width: bloomR * 2, height: bloomR * 2)),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color.white.opacity(0.96), location: 0.00),
                            .init(color: style.goldCream.opacity(0.72), location: 0.22),
                            .init(color: style.eclipseAmber.opacity(0.32), location: 0.50),
                            .init(color: style.eclipseAmber.opacity(0.0), location: 1.00)
                        ]),
                        center: flarePt,
                        startRadius: 0.5,
                        endRadius: bloomR
                    )
                )
            }

            // 3. Pure obsidian occulting moon disc encircled by crisp white-gold solar rim
            let occRect = CGRect(x: c.x - occulterR, y: c.y - occulterR, width: occulterR * 2, height: occulterR * 2)
            context.fill(
                Path(ellipseIn: occRect),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 0.040, green: 0.036, blue: 0.038), Color(red: 0.010, green: 0.010, blue: 0.012)]),
                    center: c,
                    startRadius: 2,
                    endRadius: occulterR
                )
            )
            context.stroke(Path(ellipseIn: occRect), with: .color(style.eclipseAmber.opacity(0.32)), lineWidth: 6.5)
            context.stroke(Path(ellipseIn: occRect), with: .color(style.eclipseAmber.opacity(0.68)), lineWidth: 2.8)
            context.stroke(
                Path(ellipseIn: occRect),
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.99), style.goldCream, style.eclipseAmber, style.goldCream]),
                    startPoint: CGPoint(x: c.x - occulterR, y: c.y - occulterR),
                    endPoint: CGPoint(x: c.x + occulterR, y: c.y + occulterR)
                ),
                lineWidth: 1.65
            )
        }
    }
}

// MARK: - Song Celadon Concave Porcelain Moonphase Bowl (`控制中心 2×2 / 4×2 宋瓷青玉月相盘`)

struct YuelingCeladonMoonBowl: View {
    let lunarPhase: Double
    let diameter: CGFloat
    let showsSundialTicks: Bool
    let style: YuelingInstrumentStyle

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = min(size.width, size.height) * 0.48
            let rimW = max(3.4, outerR * 0.135)
            let innerR = outerR - rimW

            // 1. Soft celadon ambient drop shadow + subtle lower-right jade caustic glow pooled on porcelain surface
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - outerR + 1.0, y: c.y - outerR + 3.0, width: outerR * 2, height: outerR * 2)),
                with: .color(style.dropShadow.opacity(style.isDark ? 0.64 : 0.48))
            )

            // 2. Sculpted thick translucent Song Guan-Ware celadon outer glass wall
            let outerRect = CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)
            context.fill(
                Path(ellipseIn: outerRect),
                with: .linearGradient(
                    Gradient(stops: style.isDark
                        ? [
                            .init(color: Color(red: 0.32, green: 0.49, blue: 0.44), location: 0.00),
                            .init(color: Color(red: 0.20, green: 0.34, blue: 0.30), location: 0.48),
                            .init(color: Color(red: 0.11, green: 0.22, blue: 0.19), location: 1.00)
                        ]
                        : [
                            .init(color: Color(red: 0.97, green: 0.995, blue: 0.985), location: 0.00),
                            .init(color: Color(red: 0.80, green: 0.91, blue: 0.87), location: 0.52),
                            .init(color: Color(red: 0.64, green: 0.81, blue: 0.76), location: 1.00)
                        ]),
                    startPoint: CGPoint(x: c.x - outerR, y: c.y - outerR),
                    endPoint: CGPoint(x: c.x + outerR, y: c.y + outerR)
                )
            )
            context.stroke(
                Path(ellipseIn: outerRect),
                with: .linearGradient(
                    Gradient(colors: [
                        Color.white.opacity(style.isDark ? 0.34 : 0.96),
                        style.isDark ? Color.black.opacity(0.45) : Color(red: 0.46, green: 0.66, blue: 0.60).opacity(0.55)
                    ]),
                    startPoint: CGPoint(x: c.x - outerR, y: c.y - outerR),
                    endPoint: CGPoint(x: c.x + outerR, y: c.y + outerR)
                ),
                lineWidth: 1.1
            )

            // 3. True Concave Porcelain Dish Interior (top-left inner rim cast shadow, lower-right luminous caustic pool!)
            let innerRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
            context.drawLayer { bowlCtx in
                bowlCtx.clip(to: Path(ellipseIn: innerRect))
                // Base concave porcelain gradient (lit warmly toward lower-right caustic wall, cool celadon shadow upper-left)
                bowlCtx.fill(
                    Path(ellipseIn: innerRect),
                    with: .radialGradient(
                        Gradient(stops: style.isDark
                            ? [
                                .init(color: Color(red: 0.28, green: 0.45, blue: 0.40), location: 0.00),
                                .init(color: Color(red: 0.16, green: 0.29, blue: 0.26), location: 0.62),
                                .init(color: Color(red: 0.08, green: 0.17, blue: 0.15), location: 1.00)
                            ]
                            : [
                                .init(color: Color(red: 0.94, green: 0.985, blue: 0.968), location: 0.00),
                                .init(color: Color(red: 0.79, green: 0.90, blue: 0.865), location: 0.60),
                                .init(color: Color(red: 0.62, green: 0.79, blue: 0.74), location: 1.00)
                            ]),
                        center: CGPoint(x: c.x - innerR * 0.26, y: c.y - innerR * 0.26),
                        startRadius: 1,
                        endRadius: innerR * 1.15
                    )
                )
                // Soft inner concave top-left crescent wall shadow
                bowlCtx.stroke(
                    Path(ellipseIn: innerRect.offsetBy(dx: 1.8, dy: 2.0)),
                    with: .color(style.isDark ? Color.black.opacity(0.45) : Color(red: 0.36, green: 0.56, blue: 0.51).opacity(0.38)),
                    lineWidth: 3.4
                )
                // Soft overhead glass dome highlight reflection inside the glaze (fades white -> white.opacity(0), NEVER .clear!)
                let sheenCenter = CGPoint(x: c.x - innerR * 0.28, y: c.y - innerR * 0.34)
                let sheenR = innerR * 0.72
                bowlCtx.fill(
                    Path(ellipseIn: CGRect(x: sheenCenter.x - sheenR, y: sheenCenter.y - sheenR, width: sheenR * 2, height: sheenR * 2)),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color.white.opacity(style.isDark ? 0.16 : 0.62), location: 0.00),
                            .init(color: Color.white.opacity(style.isDark ? 0.05 : 0.24), location: 0.45),
                            .init(color: Color.white.opacity(0.0), location: 1.00)
                        ]),
                        center: sheenCenter,
                        startRadius: 1,
                        endRadius: sheenR
                    )
                )
            }
            context.stroke(
                Path(ellipseIn: innerRect),
                with: .linearGradient(
                    Gradient(colors: [
                        style.isDark ? Color.black.opacity(0.50) : Color(red: 0.42, green: 0.62, blue: 0.56).opacity(0.55),
                        Color.white.opacity(style.isDark ? 0.22 : 0.88)
                    ]),
                    startPoint: CGPoint(x: c.x - innerR, y: c.y - innerR),
                    endPoint: CGPoint(x: c.x + innerR, y: c.y + innerR)
                ),
                lineWidth: 1.0
            )

            // 4. Precision golden sundial graduation arc along right & bottom inner rim (exact `proto-cc.png` 2×2!)
            if showsSundialTicks {
                let tickR = innerR - 2.2
                var arcPath = Path()
                arcPath.addArc(center: c, radius: tickR, startAngle: .degrees(-80), endAngle: .degrees(116), clockwise: false)
                context.stroke(arcPath, with: .color(style.goldDeep.opacity(0.35)), lineWidth: 0.55)
                for i in 0...28 {
                    let deg = -80.0 + (Double(i) / 28.0) * 196.0
                    let rad = deg * .pi / 180.0
                    let isMajor = i % 7 == 0
                    let len: CGFloat = isMajor ? 4.6 : 2.3
                    var tick = Path()
                    tick.move(to: CGPoint(x: c.x + cos(rad) * (tickR - len), y: c.y + sin(rad) * (tickR - len)))
                    tick.addLine(to: CGPoint(x: c.x + cos(rad) * tickR, y: c.y + sin(rad) * tickR))
                    context.stroke(tick, with: .color(style.goldDeep.opacity(isMajor ? 0.75 : 0.46)), lineWidth: isMajor ? 0.85 : 0.5)
                }
                // Balancing micro cardinal tick at 9 o'clock (exact `proto-cc.png` detail)
                var leftTick = Path()
                leftTick.move(to: CGPoint(x: c.x - tickR, y: c.y))
                leftTick.addLine(to: CGPoint(x: c.x - tickR + 4.4, y: c.y))
                context.stroke(leftTick, with: .color(style.goldDeep.opacity(0.65)), lineWidth: 0.75)
            }

            // 5. Sculpted 3D Beveled Brushed Champagne-Gold Crescent Moon seated inside the concave porcelain bowl
            let moonR = innerR * 0.69
            let cutShift = moonR * 0.52
            let crescentOrigin = CGPoint(x: c.x + innerR * 0.05, y: c.y + innerR * 0.05)

            // Multi-pass soft porcelain drop shadow cast by the 3D gold crescent onto the curved celadon glaze
            for (dx, dy, alpha) in [(2.2, 3.2, 0.20), (1.3, 1.9, 0.32)] as [(CGFloat, CGFloat, Double)] {
                context.drawLayer { layer in
                    let sc = CGPoint(x: crescentOrigin.x + dx, y: crescentOrigin.y + dy)
                    let shOuter = Path(ellipseIn: CGRect(x: sc.x - moonR, y: sc.y - moonR, width: moonR * 2, height: moonR * 2))
                    let shCut = Path(ellipseIn: CGRect(x: sc.x - moonR - cutShift * 0.74, y: sc.y - moonR - cutShift * 0.54, width: moonR * 1.96, height: moonR * 1.96))
                    layer.clip(to: shOuter)
                    var mask = Path()
                    mask.addRect(CGRect(x: sc.x - moonR * 1.4, y: sc.y - moonR * 1.4, width: moonR * 2.8, height: moonR * 2.8))
                    mask.addPath(shCut)
                    layer.clip(to: mask, style: FillStyle(eoFill: true))
                    layer.fill(shOuter, with: .color(style.dropShadow.opacity(style.isDark ? alpha * 1.6 : alpha * 1.15)))
                }
            }

            // 3D Domed Brushed Champagne-Gold Crescent Moon with bright inner bevel ridge & warm bronze rim
            context.drawLayer { layer in
                let moonOuter = Path(ellipseIn: CGRect(x: crescentOrigin.x - moonR, y: crescentOrigin.y - moonR, width: moonR * 2, height: moonR * 2))
                let moonCut = Path(ellipseIn: CGRect(x: crescentOrigin.x - moonR - cutShift * 0.74, y: crescentOrigin.y - moonR - cutShift * 0.54, width: moonR * 1.96, height: moonR * 1.96))
                layer.clip(to: moonOuter)
                var mask = Path()
                mask.addRect(CGRect(x: crescentOrigin.x - moonR * 1.4, y: crescentOrigin.y - moonR * 1.4, width: moonR * 2.8, height: moonR * 2.8))
                mask.addPath(moonCut)
                layer.clip(to: mask, style: FillStyle(eoFill: true))

                layer.fill(
                    moonOuter,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldLight, location: 0.30),
                            .init(color: style.goldMid, location: 0.68),
                            .init(color: style.goldDeep, location: 0.94),
                            .init(color: style.goldLight, location: 1.00)
                        ]),
                        startPoint: CGPoint(x: crescentOrigin.x - moonR * 0.35, y: crescentOrigin.y - moonR * 0.45),
                        endPoint: CGPoint(x: crescentOrigin.x + moonR, y: crescentOrigin.y + moonR)
                    )
                )
                // Crisp sunlit catchlight along the upper concave bevel edge of the gold crescent
                layer.stroke(moonCut, with: .color(style.goldCream.opacity(0.90)), lineWidth: 1.25)
                // Warm bronze bevel along the lower outer rim of the gold crescent
                layer.stroke(moonOuter, with: .color(style.goldDeep.opacity(0.65)), lineWidth: 1.1)
            }

            // 6. Wet Song celadon upper-left specular glass sheen arc + opposite subtle bounce rim
            var wetArc = Path()
            wetArc.addArc(center: c, radius: outerR * 0.88, startAngle: .degrees(194), endAngle: .degrees(266), clockwise: false)
            context.stroke(wetArc, with: .color(Color.white.opacity(style.isDark ? 0.32 : 0.92)), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
            var bounceArc = Path()
            bounceArc.addArc(center: c, radius: outerR * 0.88, startAngle: .degrees(24), endAngle: .degrees(78), clockwise: false)
            context.stroke(bounceArc, with: .color(style.jadeCaustic.opacity(style.isDark ? 0.25 : 0.55)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}
