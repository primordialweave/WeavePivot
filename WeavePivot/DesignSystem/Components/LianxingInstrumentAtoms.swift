import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Dual Horological Instrument Style (Backed by `JadeInstrumentPalette` SSOT)

/// Thin plugin-scoped bridge over `JadeInstrumentPalette` for **敛星 (Lianxing · Menu Bar Star-Vault)**,
/// guaranteeing 100% identical Obsidian Gold (all 3 `IslandSurfaceStyle` modes) & Song Celadon Light/Dark
/// color temperature, 5-stop champagne gold, and gemstone bearings across the entire product.
struct LianxingInstrumentStyle: Equatable, Sendable {
    let palette: JadeInstrumentPalette

    var isCeladon: Bool { palette.isCeladon }
    var isDark: Bool { palette.isDark }
    var reduceTransparency: Bool { palette.reduceTransparency }

    var shellTop: Color { palette.shellTop }
    var shellMid: Color { palette.shellMid }
    var shellBottom: Color { palette.shellBottom }
    var bezelOuter: Color { palette.bezelOuter }
    var bezelInner: Color { palette.bezelInner }
    var wellTop: Color { palette.wellTop }
    var wellBottom: Color { palette.wellBottom }
    var raisedCardTop: Color { palette.raisedCardTop }
    var raisedCardBottom: Color { palette.raisedCardBottom }

    var goldCream: Color { palette.goldCream }
    var goldLight: Color { palette.goldLight }
    var goldMid: Color { palette.goldMid }
    var goldDeep: Color { palette.goldDeep }
    var goldBronzeShadow: Color { palette.goldBronzeShadow }

    var emeraldHighlight: Color { palette.emeraldHighlight }
    var emeraldMid: Color { palette.emeraldMid }
    var emeraldDeep: Color { palette.emeraldDeep }
    var amberHighlight: Color { palette.amberHighlight }
    var amberMid: Color { palette.amberMid }
    var amberDeep: Color { palette.amberDeep }

    var primaryInk: Color { palette.primaryInk }
    var secondaryInk: Color { palette.secondaryInk }
    var tertiaryInk: Color { palette.tertiaryInk }
    var warmGoldInk: Color { palette.warmGoldInk }
    var silkRule: Color { palette.silkRule }
    var dropShadow: Color { palette.dropShadow }

    var conicGoldGradient: AngularGradient { palette.conicGoldGradient }

    static func obsidianGold(
        islandSurfaceStyle: IslandSurfaceStyle = .obsidianGlass,
        reduceTransparency: Bool = false
    ) -> LianxingInstrumentStyle {
        LianxingInstrumentStyle(
            palette: .obsidianGold(islandSurfaceStyle: islandSurfaceStyle, reduceTransparency: reduceTransparency)
        )
    }

    static func celadon(colorScheme: ColorScheme, reduceTransparency: Bool = false) -> LianxingInstrumentStyle {
        LianxingInstrumentStyle(
            palette: .celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        )
    }
}

// MARK: - Unified Chassis, Screws & Song Celadon Surface (Delegated to `Horology/` SSOT)

struct LianxingObsidianChassis: View {
    let style: LianxingInstrumentStyle
    let cornerRadius: CGFloat
    var chamferTopRight: CGFloat = 0
    var showsCornerScrews: Bool = true
    var doubleGoldRim: Bool = false

    var body: some View {
        JadeInstrumentObsidianShell(
            palette: style.palette,
            cornerRadius: cornerRadius,
            chamferTopRight: chamferTopRight,
            showsCornerScrews: showsCornerScrews,
            doubleGoldRim: doubleGoldRim,
            grainSeed: 0x6C69_616E_7869
        )
    }
}

struct LianxingCornerScrew: View {
    let style: LianxingInstrumentStyle
    let diameter: CGFloat
    let slotAngle: Double

    var body: some View {
        JadeInstrumentScrew(palette: style.palette, diameter: diameter, slotAngle: slotAngle)
    }
}

struct LianxingCeladonSurface: View {
    let style: LianxingInstrumentStyle
    let cornerRadius: CGFloat
    var brushedGoldOutline: Bool = false
    var showsCornerBolts: Bool = false

    var body: some View {
        JadeInstrumentCeladonShell(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            palette: style.palette,
            isHighlighted: false,
            brushedGoldOutline: brushedGoldOutline,
            showsCornerBolts: showsCornerBolts,
            boltDiameter: 7.0,
            rimThickness: 5.0
        )
    }
}

// MARK: - Mechanical Star-Gate Iris (`多叶星门光圈` — Closed Blade Lock ↔ Open Armillary Star-Chart)

/// Signature horological object for **敛星 (Lianxing)**:
/// - **Closed (`isOpen == false`)**: 8 interlocking curved obsidian-gold (or Song Celadon porcelain) aperture blades
///   with fine champagne-gold inner chamfers spiraling around an optional engraved count (`12`).
/// - **Open (`isOpen == true`)**: blades smoothly retract outward along radial pivots to reveal a luminous
///   warm-gold **Armillary Star-Chart Constellation (`浑天星图`)** inside — 100% static geometry, `0%` idle CPU!
struct LianxingStarGateIris: View {
    let isOpen: Bool
    let centerCount: Int?
    let showsArmillaryChartWhenOpen: Bool
    let showsGraduatedBezel: Bool
    let style: LianxingInstrumentStyle
    let diameter: CGFloat

    var body: some View {
        ZStack {
            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let outerR = min(sz.width, sz.height) * 0.485
                let bezelW = max(3.4, outerR * (showsGraduatedBezel ? 0.215 : 0.125))
                let innerR = outerR - bezelW

                // Grounded cast shadow beneath bezel ring
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - outerR + 0.6, y: c.y - outerR + 2.0, width: outerR * 2, height: outerR * 2)),
                    with: .color(style.dropShadow.opacity(style.isCeladon ? 0.46 : 0.90))
                )

                // Outer stepped brushed champagne-gold bezel case
                let outerRect = CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)
                ctx.fill(
                    Path(ellipseIn: outerRect),
                    with: .conicGradient(
                        Gradient(stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldDeep, location: 0.16),
                            .init(color: style.goldLight, location: 0.34),
                            .init(color: style.goldBronzeShadow, location: 0.54),
                            .init(color: style.goldCream, location: 0.74),
                            .init(color: style.goldMid, location: 0.90),
                            .init(color: style.goldCream, location: 1.00)
                        ]),
                        center: c,
                        angle: .degrees(-44)
                    )
                )
                ctx.stroke(Path(ellipseIn: outerRect), with: .color(style.goldCream.opacity(0.72)), lineWidth: 0.72)

                // Optional double-stepped CNC graduated degree bezel track (`1×1 · 2×1 · 1×2 · 2×2` Bento irises!)
                if showsGraduatedBezel {
                    // Thin crisp outer gold lip -> deep recessed 60-tick black chapter ring -> substantial 3D domed inner brass collar!
                    let trackOuterR = outerR - max(1.5, outerR * 0.042)
                    let collarOuterR = innerR + max(3.2, outerR * 0.095)

                    ctx.fill(
                        Path(ellipseIn: CGRect(x: c.x - trackOuterR, y: c.y - trackOuterR, width: trackOuterR * 2, height: trackOuterR * 2)),
                        with: .color(style.isCeladon ? style.wellTop : Color(red: 0.032, green: 0.035, blue: 0.044))
                    )
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: c.x - trackOuterR, y: c.y - trackOuterR, width: trackOuterR * 2, height: trackOuterR * 2)),
                        with: .color(Color.black.opacity(0.92)),
                        lineWidth: 1.0
                    )

                    let tickCount = 60
                    for i in 0..<tickCount {
                        let a = (Double(i) / Double(tickCount)) * .pi * 2.0 - .pi / 2.0
                        let isCardinal = i % 15 == 0
                        let isMajor = i % 5 == 0
                        let r0 = collarOuterR + 0.7
                        let trackSpan = max(1.5, trackOuterR - collarOuterR - 1.2)
                        let r1 = r0 + trackSpan * (isCardinal ? 0.92 : (isMajor ? 0.74 : 0.44))
                        var tk = Path()
                        tk.move(to: CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0))
                        tk.addLine(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
                        ctx.stroke(
                            tk,
                            with: .color(isCardinal ? style.goldCream : (isMajor ? style.goldCream.opacity(0.84) : style.goldMid.opacity(0.46))),
                            lineWidth: isCardinal ? 0.95 : (isMajor ? 0.72 : 0.42)
                        )
                    }

                    // Substantial 3D domed brushed-gold inner bezel collar framing the recessed aperture blades
                    let collarRect = CGRect(x: c.x - collarOuterR, y: c.y - collarOuterR, width: collarOuterR * 2, height: collarOuterR * 2)
                    ctx.fill(
                        Path(ellipseIn: collarRect),
                        with: .conicGradient(
                            Gradient(stops: [
                                .init(color: style.goldCream, location: 0.00),
                                .init(color: style.goldLight, location: 0.14),
                                .init(color: style.goldDeep, location: 0.32),
                                .init(color: style.goldCream, location: 0.52),
                                .init(color: style.goldMid, location: 0.72),
                                .init(color: style.goldBronzeShadow, location: 0.88),
                                .init(color: style.goldCream, location: 1.00)
                            ]),
                            center: c,
                            angle: .degrees(-35)
                        )
                    )
                    ctx.stroke(Path(ellipseIn: collarRect), with: .color(style.goldCream.opacity(0.70)), lineWidth: 0.65)
                }

                // Deep recessed iris chamber well
                let innerRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
                ctx.drawLayer { layer in
                    layer.clip(to: Path(ellipseIn: innerRect))

                    // Chamber backdrop (velvet cosmic obsidian OR celadon porcelain floor)
                    layer.fill(
                        Path(ellipseIn: innerRect),
                        with: .radialGradient(
                            Gradient(stops: isOpen && showsArmillaryChartWhenOpen
                                ? [
                                    .init(color: Color(red: 0.11, green: 0.088, blue: 0.052), location: 0.00),
                                    .init(color: Color(red: 0.055, green: 0.046, blue: 0.036), location: 0.52),
                                    .init(color: Color(red: 0.16, green: 0.115, blue: 0.045), location: 0.82),
                                    .init(color: Color(red: 0.032, green: 0.028, blue: 0.024), location: 1.00)
                                ]
                                : (style.isCeladon
                                    ? (style.isDark
                                        ? [.init(color: Color(red: 0.14, green: 0.25, blue: 0.22), location: 0.0), .init(color: Color(red: 0.05, green: 0.10, blue: 0.09), location: 1.0)]
                                        : [.init(color: Color(red: 0.90, green: 0.97, blue: 0.95), location: 0.0), .init(color: Color(red: 0.62, green: 0.80, blue: 0.75), location: 1.0)])
                                    : (centerCount != nil
                                        ? [.init(color: Color(red: 0.15, green: 0.125, blue: 0.085), location: 0.0), .init(color: Color(red: 0.030, green: 0.032, blue: 0.040), location: 1.0)]
                                        : [.init(color: Color(red: 0.085, green: 0.090, blue: 0.102), location: 0.0), .init(color: Color(red: 0.020, green: 0.022, blue: 0.030), location: 1.0)]))),
                            center: c,
                            startRadius: 1,
                            endRadius: innerR * 1.02
                        )
                    )

                    // Open State Armillary Star-Chart Constellation (`浑天星图` — Prototype Image 2 State 02!)
                    if isOpen && showsArmillaryChartWhenOpen {
                        // Luminous incandescent golden-amber rim halo radiating inward from the retracted shutter collar
                        let rimGlowR = innerR * 0.94
                        layer.fill(
                            Path(ellipseIn: CGRect(x: c.x - rimGlowR, y: c.y - rimGlowR, width: rimGlowR * 2, height: rimGlowR * 2)),
                            with: .radialGradient(
                                Gradient(stops: [
                                    .init(color: style.amberHighlight.opacity(0.24), location: 0.00),
                                    .init(color: style.goldMid.opacity(0.10), location: 0.42),
                                    .init(color: style.amberMid.opacity(0.42), location: 0.78),
                                    .init(color: style.amberHighlight.opacity(0.62), location: 0.90),
                                    .init(color: style.goldMid.opacity(0.00), location: 1.00)
                                ]),
                                center: c,
                                startRadius: 1,
                                endRadius: rimGlowR
                            )
                        )
                        // Concentric celestial rings + fine 24-meridian degree ring
                        for frac in [0.20, 0.42, 0.62, 0.76] as [CGFloat] {
                            let rr = innerR * frac
                            layer.stroke(
                                Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                                with: .color(style.goldCream.opacity(frac == 0.62 ? 0.90 : 0.48)),
                                lineWidth: frac == 0.62 ? 1.0 : 0.50
                            )
                        }
                        // Twin crossed celestial ecliptic ellipses
                        for tilt in [-Double.pi / 7.0, Double.pi / 5.5] {
                            let eclRect = CGRect(x: c.x - innerR * 0.62, y: c.y - innerR * 0.27, width: innerR * 1.24, height: innerR * 0.54)
                            let eclTransform = CGAffineTransform(translationX: c.x, y: c.y)
                                .rotated(by: tilt)
                                .translatedBy(x: -c.x, y: -c.y)
                            layer.stroke(
                                Path(ellipseIn: eclRect).applying(eclTransform),
                                with: .color(style.goldLight.opacity(tilt < 0 ? 0.58 : 0.34)),
                                lineWidth: tilt < 0 ? 0.62 : 0.45
                            )
                        }
                        // 24 radial armillary meridians & outer perimeter degree graduations
                        for i in 0..<24 {
                            let a = (Double(i) / 24.0) * .pi * 2.0
                            let isMaj = i % 2 == 0
                            var ray = Path()
                            ray.move(to: CGPoint(x: c.x + cos(a) * (innerR * (isMaj ? 0.14 : 0.62)), y: c.y + sin(a) * (innerR * (isMaj ? 0.14 : 0.62))))
                            ray.addLine(to: CGPoint(x: c.x + cos(a) * (innerR * 0.76), y: c.y + sin(a) * (innerR * 0.76)))
                            layer.stroke(ray, with: .color(style.goldLight.opacity(isMaj ? 0.46 : 0.32)), lineWidth: isMaj ? 0.48 : 0.36)
                        }
                        // Delicate constellation lines + gleaming 4-point sparkle star nodes
                        let starCoords: [(CGFloat, CGFloat, CGFloat)] = [
                            (-0.34, -0.24, 1.8), (0.02, -0.01, 2.4), (0.28, -0.30, 1.5),
                            (0.42, 0.12, 1.8), (0.14, 0.36, 1.4), (-0.24, 0.32, 1.6), (-0.44, 0.06, 1.4)
                        ]
                        var constellation = Path()
                        for (idx, (sx, sy, _)) in starCoords.enumerated() {
                            let pt = CGPoint(x: c.x + innerR * sx, y: c.y + innerR * sy)
                            if idx == 0 { constellation.move(to: pt) } else { constellation.addLine(to: pt) }
                        }
                        layer.stroke(constellation, with: .color(style.goldCream.opacity(0.40)), lineWidth: 0.52)
                        for (sx, sy, sr) in starCoords {
                            let pt = CGPoint(x: c.x + innerR * sx, y: c.y + innerR * sy)
                            layer.fill(
                                Path(ellipseIn: CGRect(x: pt.x - sr * 2.1, y: pt.y - sr * 2.1, width: sr * 4.2, height: sr * 4.2)),
                                with: .color(style.amberHighlight.opacity(0.32))
                            )
                            // Crisp 4-point golden star sparkle cross on brightest celestial anchors
                            if sr >= 1.8 {
                                var cross = Path()
                                cross.move(to: CGPoint(x: pt.x - sr * 2.1, y: pt.y))
                                cross.addLine(to: CGPoint(x: pt.x + sr * 2.1, y: pt.y))
                                cross.move(to: CGPoint(x: pt.x, y: pt.y - sr * 2.1))
                                cross.addLine(to: CGPoint(x: pt.x, y: pt.y + sr * 2.1))
                                layer.stroke(cross, with: .color(style.goldCream.opacity(0.72)), lineWidth: 0.55)
                            }
                            layer.fill(
                                Path(ellipseIn: CGRect(x: pt.x - sr, y: pt.y - sr, width: sr * 2, height: sr * 2)),
                                with: .color(style.goldCream)
                            )
                        }
                    }

                    // 8 Mathematically Cyclic Interlocking Mechanical Diaphragm Blades
                    // Exact cyclic annulus partition `[apertureRadius, outerBladeR]` — razor-smooth circular hole, zero pinwheel spikes!
                    let bladeCount = 8
                    let step = (.pi * 2.0) / Double(bladeCount)
                    let outerBladeR = innerR * 1.05
                    let apertureRadius = isOpen
                        ? innerR * (showsArmillaryChartWhenOpen ? 0.80 : 0.66)
                        : innerR * (centerCount != nil ? 0.44 : 0.23)
                    let twistAngle: Double = isOpen ? 0.36 : 1.04

                    func leadControlPoint(for outerAngle: Double) -> CGPoint {
                        let tangentAngle = outerAngle + twistAngle
                        let midR = apertureRadius + (outerBladeR - apertureRadius) * 0.34
                        let ctrlAngle = outerAngle + twistAngle * 0.46
                        return CGPoint(
                            x: c.x + cos(ctrlAngle) * midR * 0.65 + cos(tangentAngle - .pi * 0.12) * apertureRadius * 0.38,
                            y: c.y + sin(ctrlAngle) * midR * 0.65 + sin(tangentAngle - .pi * 0.12) * apertureRadius * 0.38
                        )
                    }

                    // Pass 1: Fill each cyclic sickle-tile segment with rich Song Celadon porcelain glaze / satin obsidian sheen
                    for i in 0..<bladeCount {
                        let a0 = Double(i) * step - .pi / 2.0
                        let a1 = a0 + step
                        let t0 = a0 + twistAngle
                        let t1 = a1 + twistAngle

                        let out0 = CGPoint(x: c.x + cos(a0) * outerBladeR, y: c.y + sin(a0) * outerBladeR)
                        let out1 = CGPoint(x: c.x + cos(a1) * outerBladeR, y: c.y + sin(a1) * outerBladeR)
                        let in0 = CGPoint(x: c.x + cos(t0) * apertureRadius, y: c.y + sin(t0) * apertureRadius)
                        let ctrl0 = leadControlPoint(for: a0)
                        let ctrl1 = leadControlPoint(for: a1)

                        var tile = Path()
                        tile.move(to: in0)
                        tile.addQuadCurve(to: out0, control: ctrl0)
                        tile.addArc(center: c, radius: outerBladeR, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                        tile.addQuadCurve(to: CGPoint(x: c.x + cos(t1) * apertureRadius, y: c.y + sin(t1) * apertureRadius), control: ctrl1)
                        tile.addArc(center: c, radius: apertureRadius, startAngle: .radians(t1), endAngle: .radians(t0), clockwise: true)
                        tile.closeSubpath()

                        let lightingBias = (cos(a0 + .pi * 0.35) + 1.0) * 0.038
                        let bladeColors: [Color] = if style.isCeladon {
                            style.isDark
                                ? [
                                    Color(red: 0.27 + lightingBias, green: 0.46 + lightingBias, blue: 0.41 + lightingBias),
                                    Color(red: 0.15, green: 0.29, blue: 0.26),
                                    Color(red: 0.055, green: 0.135, blue: 0.125)
                                ]
                                : [
                                    Color(red: 0.94 + lightingBias * 0.3, green: 0.985, blue: 0.972),
                                    Color(red: 0.72, green: 0.865, blue: 0.822),
                                    Color(red: 0.46, green: 0.67, blue: 0.618)
                                ]
                        } else {
                            [
                                Color(red: 0.22 + lightingBias, green: 0.228 + lightingBias, blue: 0.248 + lightingBias),
                                Color(red: 0.105, green: 0.112, blue: 0.128),
                                Color(red: 0.026, green: 0.028, blue: 0.036)
                            ]
                        }

                        layer.fill(
                            tile,
                            with: .linearGradient(
                                Gradient(colors: bladeColors),
                                startPoint: ctrl0,
                                endPoint: out1
                            )
                        )
                    }

                    // Pass 2: Deep tucked-under shadow grooves + gleaming chamfered gold / glazed porcelain leading blade edges
                    for i in 0..<bladeCount {
                        let a0 = Double(i) * step - .pi / 2.0
                        let t0 = a0 + twistAngle
                        let out0 = CGPoint(x: c.x + cos(a0) * outerBladeR, y: c.y + sin(a0) * outerBladeR)
                        let in0 = CGPoint(x: c.x + cos(t0) * apertureRadius, y: c.y + sin(t0) * apertureRadius)
                        let ctrl0 = leadControlPoint(for: a0)

                        var lip = Path()
                        lip.move(to: in0)
                        lip.addQuadCurve(to: out0, control: ctrl0)

                        let nx = -sin(a0 + twistAngle * 0.5)
                        let ny = cos(a0 + twistAngle * 0.5)
                        layer.stroke(
                            lip.applying(CGAffineTransform(translationX: nx * 0.95, y: ny * 0.95)),
                            with: .color(Color.black.opacity(style.isCeladon ? (style.isDark ? 0.58 : 0.28) : 0.90)),
                            lineWidth: style.isCeladon ? 1.45 : 1.55
                        )
                        layer.stroke(
                            lip,
                            with: .color(style.isCeladon ? Color.white.opacity(style.isDark ? 0.38 : 0.96) : style.goldLight.opacity(0.76)),
                            lineWidth: style.isCeladon ? 0.98 : 0.84
                        )
                    }

                    // Deep recessed perimeter ambient occlusion ring hugging the inside of `innerR` (2mm machined chamber depth!)
                    layer.stroke(
                        Path(ellipseIn: innerRect.insetBy(dx: 0.6, dy: 0.6)),
                        with: .color(Color.black.opacity(style.isCeladon ? (style.isDark ? 0.52 : 0.24) : 0.78)),
                        lineWidth: max(2.2, innerR * 0.11)
                    )

                    // Clean circular inner aperture ring highlight (incandescent corona when Armillary Chart is open!)
                    let apertureRect = CGRect(x: c.x - apertureRadius, y: c.y - apertureRadius, width: apertureRadius * 2, height: apertureRadius * 2)
                    if isOpen && showsArmillaryChartWhenOpen {
                        layer.stroke(
                            Path(ellipseIn: apertureRect),
                            with: .color(style.amberMid.opacity(0.62)),
                            lineWidth: 3.4
                        )
                        layer.stroke(
                            Path(ellipseIn: apertureRect),
                            with: .color(style.goldCream.opacity(0.96)),
                            lineWidth: 1.15
                        )
                    } else if centerCount != nil, !isOpen {
                        // Sculpted stepped bronze-gold count collar (`1×1` `12`)
                        layer.stroke(
                            Path(ellipseIn: apertureRect.insetBy(dx: -0.9, dy: -0.9)),
                            with: .color(Color.black.opacity(0.86)),
                            lineWidth: 2.6
                        )
                        layer.stroke(
                            Path(ellipseIn: apertureRect),
                            with: .conicGradient(
                                Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep, style.goldLight, style.goldCream]),
                                center: c,
                                angle: .degrees(-42)
                            ),
                            lineWidth: 1.65
                        )
                    } else {
                        layer.stroke(
                            Path(ellipseIn: apertureRect),
                            with: .color(style.isCeladon ? Color.white.opacity(style.isDark ? 0.24 : 0.80) : style.goldLight.opacity(0.64)),
                            lineWidth: 0.80
                        )
                    }
                }

                // Crisp recessed inner bezel wall border
                ctx.stroke(
                    Path(ellipseIn: innerRect),
                    with: .color(isOpen && showsArmillaryChartWhenOpen ? style.goldCream.opacity(0.92) : Color.black.opacity(style.isCeladon ? 0.26 : 0.88)),
                    lineWidth: isOpen && showsArmillaryChartWhenOpen ? 1.30 : 1.05
                )
            }

            if let count = centerCount, !isOpen {
                Text("\(count)")
                    .font(.system(size: max(10, diameter * 0.205), weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(
                        LinearGradient(
                            colors: style.isCeladon ? [style.primaryInk, style.primaryInk] : [style.goldCream, style.goldLight],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: style.amberMid.opacity(style.isCeladon ? 0.0 : 0.35), radius: 2.2)
                    .contentTransition(.numericText())
            }
        }
        .frame(width: diameter, height: diameter)
    }
}
