import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Unified Yujian Material & Optical Tokens (`CNC 缎面玄曜黑金 × 宋瓷青玉液态玻璃` · SSOT Adapter)

/// Horological lacquerware & Song Dynasty celadon Liquid Glass facade for **玉笺 (Yujian)**,
/// backed directly by `JadeInstrumentPalette` (`HOROLOGY_INSTRUMENT_STANDARD` SSOT) while retaining
/// slip-specific raised bamboo/slate relief, celadon pearl, and privacy louver tokens.
struct YujianInstrumentStyle: Equatable, Sendable {
    typealias SurfaceMode = JadeInstrumentSurfaceMode

    let palette: JadeInstrumentPalette
    let slipTop: Color
    let slipBottom: Color
    let goldAmberGlow: Color
    let jadePearlCaustic: Color
    let jadePearlHighlight: Color
    let jadePearlMid: Color
    let jadePearlDeep: Color
    let louverTop: Color
    let louverMid: Color
    let louverShadow: Color

    var mode: SurfaceMode { palette.mode }
    var shellTop: Color { palette.shellTop }
    var shellMid: Color { palette.shellMid }
    var shellBottom: Color { palette.shellBottom }
    var wellTop: Color { palette.wellTop }
    var wellBottom: Color { palette.wellBottom }
    var bezelOuter: Color { palette.bezelOuter }
    var bezelInner: Color { palette.bezelInner }
    var goldCream: Color { palette.goldCream }
    var goldLight: Color { palette.goldLight }
    var goldMid: Color { palette.goldMid }
    var goldDeep: Color { palette.goldDeep }
    var goldBronzeShadow: Color { palette.goldBronzeShadow }
    var primaryInk: Color { palette.primaryInk }
    var warmGoldInk: Color { palette.warmGoldInk }
    var secondaryInk: Color { palette.secondaryInk }
    var tertiaryInk: Color { palette.tertiaryInk }
    var silkRule: Color { palette.silkRule }
    var dropShadow: Color { palette.dropShadow }
    var reduceTransparency: Bool { palette.reduceTransparency }

    var isCeladon: Bool { palette.isCeladon }
    var isDark: Bool { palette.isDark }

    static func resolve(
        deckPalette: JadeDeckPalette,
        islandSurfaceStyle: IslandSurfaceStyle,
        forceCeladon: Bool,
        reduceTransparency: Bool
    ) -> YujianInstrumentStyle {
        if !forceCeladon && deckPalette.isObsidianGold {
            return YujianInstrumentStyle(
                palette: .obsidianGold(
                    islandSurfaceStyle: islandSurfaceStyle,
                    reduceTransparency: reduceTransparency
                ),
                slipTop: Color(red: 0.168, green: 0.178, blue: 0.196),
                slipBottom: Color(red: 0.112, green: 0.119, blue: 0.134),
                goldAmberGlow: Color(red: 0.985, green: 0.835, blue: 0.485),
                jadePearlCaustic: Color(red: 0.770, green: 0.945, blue: 0.865),
                jadePearlHighlight: Color(red: 0.825, green: 0.955, blue: 0.895),
                jadePearlMid: Color(red: 0.475, green: 0.745, blue: 0.620),
                jadePearlDeep: Color(red: 0.220, green: 0.445, blue: 0.355),
                louverTop: Color(red: 0.165, green: 0.174, blue: 0.190),
                louverMid: Color(red: 0.104, green: 0.110, blue: 0.124),
                louverShadow: Color.black.opacity(0.84)
            )
        }

        if deckPalette.isDark {
            return YujianInstrumentStyle(
                palette: .celadon(colorScheme: .dark, reduceTransparency: reduceTransparency),
                slipTop: Color(red: 0.182, green: 0.258, blue: 0.240),
                slipBottom: Color(red: 0.122, green: 0.184, blue: 0.170),
                goldAmberGlow: Color(red: 0.980, green: 0.842, blue: 0.502),
                jadePearlCaustic: Color(red: 0.740, green: 0.940, blue: 0.855),
                jadePearlHighlight: Color(red: 0.820, green: 0.955, blue: 0.895),
                jadePearlMid: Color(red: 0.425, green: 0.735, blue: 0.610),
                jadePearlDeep: Color(red: 0.175, green: 0.410, blue: 0.325),
                louverTop: Color(red: 0.215, green: 0.305, blue: 0.285),
                louverMid: Color(red: 0.145, green: 0.215, blue: 0.200),
                louverShadow: Color(red: 0.045, green: 0.080, blue: 0.072).opacity(0.75)
            )
        }

        return YujianInstrumentStyle(
            palette: .celadon(colorScheme: .light, reduceTransparency: reduceTransparency),
            slipTop: Color(red: 0.948, green: 0.978, blue: 0.966),
            slipBottom: Color(red: 0.865, green: 0.926, blue: 0.906),
            goldAmberGlow: Color(red: 0.965, green: 0.828, blue: 0.468),
            jadePearlCaustic: Color(red: 0.745, green: 0.940, blue: 0.855),
            jadePearlHighlight: Color(red: 0.820, green: 0.955, blue: 0.895),
            jadePearlMid: Color(red: 0.365, green: 0.675, blue: 0.555),
            jadePearlDeep: Color(red: 0.155, green: 0.405, blue: 0.315),
            louverTop: Color(red: 0.952, green: 0.980, blue: 0.970),
            louverMid: Color(red: 0.880, green: 0.935, blue: 0.916),
            louverShadow: Color(red: 0.465, green: 0.625, blue: 0.578).opacity(0.45)
        )
    }
}

// MARK: - Machined CNC Satin Obsidian Chassis with Sculpted Brass Bevel Frame (`玄曜错金底匣`)

struct YujianObsidianChassis: View {
    let style: YujianInstrumentStyle
    let cornerRadius: CGFloat
    var showsCornerScrews: Bool = true
    var doubleGoldRim: Bool = false

    var body: some View {
        JadeInstrumentObsidianShell(
            palette: style.palette,
            cornerRadius: cornerRadius,
            showsCornerScrews: showsCornerScrews,
            doubleGoldRim: doubleGoldRim,
            grainSeed: 0x7975_6A69_616E
        )
    }
}

struct YujianCornerScrew: View {
    let style: YujianInstrumentStyle
    let diameter: CGFloat
    let slotAngle: Double

    var body: some View {
        JadeInstrumentScrew(
            palette: style.palette,
            diameter: diameter,
            slotAngle: slotAngle
        )
    }
}

// MARK: - Deeply Milled CNC Recessed Well (`沉槽凹膛`, Zero `.shadow(.inner)` — `MOT-08` Compliant)

struct YujianRecessedWell: View {
    let style: YujianInstrumentStyle
    let cornerRadius: CGFloat
    var warmGlow: Bool = false
    var fingerScoop: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            // Concave milled chamber floor
            shape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: style.wellTop, location: 0.00),
                            .init(color: style.wellBottom.opacity(0.86), location: 0.56),
                            .init(color: style.wellBottom, location: 1.00)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            // Sculpted central concave finger-scoop lighting (for empty Compartment pen trough in State 02)
            if fingerScoop {
                shape
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.085), location: 0.00),
                                .init(color: Color.white.opacity(0.028), location: 0.46),
                                .init(color: Color.white.opacity(0.0), location: 0.85)
                            ],
                            center: UnitPoint(x: 0.50, y: 0.74),
                            startRadius: 4,
                            endRadius: 88
                        )
                    )
            }

            // Deep directional interior wall shadows (clipped gradients replacing forbidden `.shadow(.inner)`)
            let celadonShadow = Color(red: 0.28, green: 0.44, blue: 0.40)
            let topWallBase: Color = warmGlow
                ? style.goldAmberGlow
                : (style.isCeladon ? celadonShadow : Color.black)
            let sideWallBase: Color = style.isCeladon
                ? Color(red: 0.26, green: 0.42, blue: 0.38)
                : Color.black
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [
                        warmGlow
                            ? topWallBase.opacity(0.28)
                            : (style.isCeladon
                                ? topWallBase.opacity(style.isDark ? 0.52 : 0.34)
                                : topWallBase.opacity(0.86)),
                        topWallBase.opacity(0.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: warmGlow ? 7.5 : (fingerScoop ? 10.0 : 6.5))

                Spacer(minLength: 0)

                if warmGlow {
                    LinearGradient(
                        colors: [style.goldAmberGlow.opacity(0.0), style.goldAmberGlow.opacity(0.32)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 8.0)
                } else if style.isCeladon && !style.isDark {
                    LinearGradient(
                        colors: [Color.white.opacity(0.0), Color.white.opacity(0.58)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 5.5)
                }
            }
            .clipShape(shape)

            HStack(spacing: 0) {
                LinearGradient(
                    colors: [
                        style.isCeladon
                            ? sideWallBase.opacity(style.isDark ? 0.42 : 0.24)
                            : sideWallBase.opacity(0.68),
                        sideWallBase.opacity(0.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 6.0)
                Spacer(minLength: 0)
                LinearGradient(
                    colors: [
                        sideWallBase.opacity(0.0),
                        style.isCeladon
                            ? sideWallBase.opacity(style.isDark ? 0.32 : 0.16)
                            : sideWallBase.opacity(0.44)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 4.0)
            }
            .clipShape(shape)

            // Upper dark cut edge + luminous lower milled bevel rim
            shape
                .strokeBorder(
                    LinearGradient(
                        stops: warmGlow
                            ? [
                                .init(color: style.goldLight.opacity(0.88), location: 0.00),
                                .init(color: style.goldMid.opacity(0.74), location: 0.45),
                                .init(color: style.goldCream.opacity(0.96), location: 1.00)
                            ]
                            : (style.isCeladon
                                ? [
                                    .init(color: style.bezelInner.opacity(0.95), location: 0.00),
                                    .init(color: style.bezelInner.opacity(0.35), location: 0.42),
                                    .init(color: Color.white.opacity(style.isDark ? 0.22 : 0.92), location: 1.00)
                                ]
                                : [
                                    .init(color: Color.black.opacity(0.90), location: 0.00),
                                    .init(color: Color.black.opacity(0.45), location: 0.48),
                                    .init(color: Color.white.opacity(0.16), location: 1.00)
                                ]),
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: warmGlow ? 1.35 : 0.95
                )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Machined Brushed Champagne-Gold Stylus Paperweight (`鎏金镇纸刻笔`)

struct YujianGoldStylusPen: View {
    let style: YujianInstrumentStyle
    var knurledGrip: Bool = false
    var showsTopClip: Bool = false
    var highlighted: Bool = false

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            guard w > 24, h > 4 else { return }

            let midY = h * 0.52
            let barrelH = min(h * 0.72, 9.8)
            let halfB = barrelH * 0.5
            let tipX: CGFloat = 1.5
            let coneEndX = min(w * 0.165, barrelH * 2.15)
            let tailCapX = w - min(w * 0.105, barrelH * 1.15)
            let endX = w - 1.5

            // Grounded soft directional cast shadow resting on trough floor
            var shadowPath = Path()
            shadowPath.move(to: CGPoint(x: tipX + 3, y: midY + halfB + 1.8))
            shadowPath.addLine(to: CGPoint(x: endX - 1, y: midY + halfB + 1.8))
            context.stroke(
                shadowPath,
                with: .color(style.dropShadow.opacity(style.isCeladon ? 0.58 : 0.88)),
                style: StrokeStyle(lineWidth: max(2.6, barrelH * 0.46), lineCap: .round)
            )

            // Realistic cylindrical brushed-gold specular roll (bronze top edge -> cream specular -> warm brass -> dark belly -> bounce rim)
            let barrelGrad = Gradient(stops: [
                .init(color: style.goldDeep.opacity(0.96), location: 0.00),
                .init(color: style.goldLight, location: 0.17),
                .init(color: highlighted ? Color.white.opacity(0.95) : style.goldCream, location: 0.30),
                .init(color: style.goldMid, location: 0.56),
                .init(color: style.goldBronzeShadow, location: 0.86),
                .init(color: style.goldMid.opacity(0.82), location: 1.00)
            ])
            let gradStart = CGPoint(x: w * 0.5, y: midY - halfB)
            let gradEnd = CGPoint(x: w * 0.5, y: midY + halfB)

            // Tapered precision nib cone
            var conePath = Path()
            conePath.move(to: CGPoint(x: tipX, y: midY))
            conePath.addLine(to: CGPoint(x: coneEndX, y: midY - halfB * 0.94))
            conePath.addLine(to: CGPoint(x: coneEndX, y: midY + halfB * 0.94))
            conePath.closeSubpath()
            context.fill(conePath, with: .linearGradient(barrelGrad, startPoint: gradStart, endPoint: gradEnd))

            // Darkened hardened graphite/bronze micro-nib point
            let tipEnd = tipX + (coneEndX - tipX) * 0.25
            var nibTip = Path()
            nibTip.move(to: CGPoint(x: tipX, y: midY))
            nibTip.addLine(to: CGPoint(x: tipEnd, y: midY - halfB * 0.24))
            nibTip.addLine(to: CGPoint(x: tipEnd, y: midY + halfB * 0.24))
            nibTip.closeSubpath()
            context.fill(nibTip, with: .color(style.goldBronzeShadow))

            // Main cylindrical shaft
            let bodyRect = CGRect(x: coneEndX - 0.4, y: midY - halfB, width: max(4, endX - coneEndX + 0.4), height: barrelH)
            let bodyPath = Path(roundedRect: bodyRect, cornerRadius: barrelH * 0.28)
            context.fill(bodyPath, with: .linearGradient(barrelGrad, startPoint: gradStart, endPoint: gradEnd))

            // Razor specular metallic highlight filament along upper cylinder curve
            var specLine = Path()
            specLine.move(to: CGPoint(x: coneEndX + 1.2, y: midY - halfB * 0.44))
            specLine.addLine(to: CGPoint(x: endX - 2.0, y: midY - halfB * 0.44))
            context.stroke(specLine, with: .color(Color.white.opacity(highlighted ? 0.68 : 0.48)), lineWidth: 0.72)

            // Machined stepped collar grooves separating cone, barrel, and finial cap
            for ringX in [coneEndX, tailCapX] {
                var groove = Path()
                groove.move(to: CGPoint(x: ringX, y: midY - halfB))
                groove.addLine(to: CGPoint(x: ringX, y: midY + halfB))
                context.stroke(groove, with: .color(style.goldBronzeShadow.opacity(0.92)), lineWidth: 1.0)

                var rim = Path()
                rim.move(to: CGPoint(x: ringX + 1.0, y: midY - halfB))
                rim.addLine(to: CGPoint(x: ringX + 1.0, y: midY + halfB))
                context.stroke(rim, with: .color(style.goldCream.opacity(0.75)), lineWidth: 0.65)
            }

            // Sculpted diamond-knurled grip barrel (1×2 miniature stylus)
            if knurledGrip {
                let gripStart = coneEndX + 1.8
                let gripEnd = min(tailCapX - 4, coneEndX + (tailCapX - coneEndX) * 0.42)
                let gripRect = CGRect(x: gripStart, y: midY - halfB, width: max(2, gripEnd - gripStart), height: barrelH)
                context.drawLayer { layer in
                    layer.clip(to: Path(gripRect))
                    let step: CGFloat = 2.4
                    var darkHatch = Path()
                    var litHatch = Path()
                    var x = gripStart - barrelH
                    while x < gripEnd + barrelH {
                        darkHatch.move(to: CGPoint(x: x, y: midY - halfB))
                        darkHatch.addLine(to: CGPoint(x: x + barrelH, y: midY + halfB))
                        darkHatch.move(to: CGPoint(x: x + barrelH, y: midY - halfB))
                        darkHatch.addLine(to: CGPoint(x: x, y: midY + halfB))
                        litHatch.move(to: CGPoint(x: x + 0.75, y: midY - halfB))
                        litHatch.addLine(to: CGPoint(x: x + barrelH + 0.75, y: midY + halfB))
                        x += step
                    }
                    layer.stroke(darkHatch, with: .color(style.goldBronzeShadow.opacity(0.62)), lineWidth: 0.52)
                    layer.stroke(litHatch, with: .color(style.goldCream.opacity(0.32)), lineWidth: 0.42)
                }
                // Collar closing knurled section
                var gripClose = Path()
                gripClose.move(to: CGPoint(x: gripEnd, y: midY - halfB))
                gripClose.addLine(to: CGPoint(x: gripEnd, y: midY + halfB))
                context.stroke(gripClose, with: .color(style.goldBronzeShadow.opacity(0.82)), lineWidth: 0.8)
            }

            // Sculpted elevated brass pocket clip (1×2 top rail & Control Center 4×2 clip)
            if showsTopClip {
                let clipW = max(16, (tailCapX - coneEndX) * 0.44)
                let clipX = tailCapX - clipW - 1.2
                let clipH = max(1.8, barrelH * 0.26)
                let clipY = midY - halfB - clipH * 0.68
                let clipRect = CGRect(x: clipX, y: clipY, width: clipW, height: clipH)
                context.fill(
                    Path(roundedRect: clipRect, cornerRadius: clipH * 0.45),
                    with: .linearGradient(
                        Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep]),
                        startPoint: CGPoint(x: clipX, y: clipY),
                        endPoint: CGPoint(x: clipX, y: clipY + clipH)
                    )
                )
            } else if !knurledGrip {
                // Sleek recessed pocket-clip bar integrated onto the right barrel (matching Control Center Image 1)
                let clipW = max(16, (tailCapX - coneEndX) * 0.40)
                let clipRect = CGRect(
                    x: tailCapX - clipW - 2.0,
                    y: midY - halfB * 0.28,
                    width: clipW,
                    height: barrelH * 0.54
                )
                context.fill(
                    Path(roundedRect: clipRect.offsetBy(dx: 0, dy: 0.9), cornerRadius: barrelH * 0.24),
                    with: .color(style.goldBronzeShadow.opacity(0.55))
                )
                context.fill(
                    Path(roundedRect: clipRect, cornerRadius: barrelH * 0.24),
                    with: .linearGradient(
                        Gradient(colors: [style.goldCream, style.goldMid, style.goldDeep]),
                        startPoint: CGPoint(x: clipRect.midX, y: clipRect.minY),
                        endPoint: CGPoint(x: clipRect.midX, y: clipRect.maxY)
                    )
                )
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Physical Radial-Brushed Brass Stud Pin (`黄铜止动销`) & 3D Isometric Hexagonal Locking Pin (`六角金销`)

struct YujianBrassStudPin: View {
    let style: YujianInstrumentStyle
    let diameter: CGFloat
    var isActive: Bool = true

    var body: some View {
        ZStack {
            // Soft directional shadow cast down-right onto obsidian slip or Song celadon glass
            Circle()
                .fill(style.dropShadow.opacity(style.isCeladon ? 0.56 : 0.84))
                .frame(width: diameter + 1.8, height: diameter + 1.8)
                .offset(x: 1.0, y: 1.8)
                .blur(radius: 1.4)

            // Conical radial-brushed champagne-gold thumbtack surface
            Circle()
                .fill(
                    AngularGradient(
                        stops: [
                            .init(color: isActive ? style.goldLight : style.goldMid.opacity(0.75), location: 0.00),
                            .init(color: isActive ? style.goldCream : style.goldLight.opacity(0.75), location: 0.14),
                            .init(color: isActive ? style.goldMid : style.goldDeep, location: 0.34),
                            .init(color: isActive ? style.goldDeep : style.goldBronzeShadow, location: 0.54),
                            .init(color: isActive ? style.goldLight : style.goldMid.opacity(0.72), location: 0.78),
                            .init(color: isActive ? style.goldLight : style.goldMid.opacity(0.75), location: 1.00)
                        ],
                        center: UnitPoint(x: 0.44, y: 0.42)
                    )
                )
                .overlay(
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color.white.opacity(0.32), style.goldBronzeShadow.opacity(0.0), style.goldBronzeShadow.opacity(0.32)],
                                center: UnitPoint(x: 0.34, y: 0.28),
                                startRadius: 0.2,
                                endRadius: diameter * 0.65
                            )
                        )
                )
                .frame(width: diameter, height: diameter)
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [style.goldCream.opacity(0.78), style.goldDeep.opacity(0.86)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.72
                        )
                )
        }
    }
}

struct YujianHexGoldPin: View {
    let style: YujianInstrumentStyle
    let size: CGFloat

    var body: some View {
        Canvas { context, canvasSize in
            let c = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
            let r = min(canvasSize.width, canvasSize.height) * 0.45

            func hexPoint(_ index: Int, radius: CGFloat, center: CGPoint = c) -> CGPoint {
                let angle = (Double(index) * 60.0 - 90.0) * .pi / 180.0
                return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            }

            // Grounded cast shadow onto top obsidian slip
            var shadowHex = Path()
            for i in 0..<6 {
                let p = hexPoint(i, radius: r * 1.08, center: CGPoint(x: c.x + 0.8, y: c.y + 1.8))
                if i == 0 { shadowHex.move(to: p) } else { shadowHex.addLine(to: p) }
            }
            shadowHex.closeSubpath()
            context.fill(shadowHex, with: .color(Color.black.opacity(0.76)))

            // 3D isometric faceted hexagonal prism (bright upper facets, warm bronze lower facets)
            let facetColors: [Color] = [
                style.goldCream,
                style.goldMid,
                style.goldDeep,
                style.goldBronzeShadow,
                style.goldMid.opacity(0.92),
                style.goldLight
            ]
            for i in 0..<6 {
                var tri = Path()
                tri.move(to: c)
                tri.addLine(to: hexPoint(i, radius: r))
                tri.addLine(to: hexPoint((i + 1) % 6, radius: r))
                tri.closeSubpath()
                context.fill(tri, with: .color(facetColors[i]))
            }

            var outline = Path()
            for i in 0..<6 {
                let p = hexPoint(i, radius: r)
                if i == 0 { outline.move(to: p) } else { outline.addLine(to: p) }
            }
            outline.closeSubpath()
            context.stroke(outline, with: .color(style.goldCream.opacity(0.72)), lineWidth: 0.55)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Organic Rolled Brushed-Gold Page Corner (`折起金角` — `1×1` Top-Right & Control Center `2×2` Bottom-Right)

enum YujianFoldCornerPosition {
    case topRight
    case bottomRight
}

struct YujianFoldedGoldCorner: View {
    let style: YujianInstrumentStyle
    let corner: YujianFoldCornerPosition
    let foldSize: CGFloat
    var isHovered: Bool = false

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            guard w > 6, h > 6 else { return }

            let lift: CGFloat = isHovered ? 1.06 : 1.0
            let s = min(w, h) * lift

            switch corner {
            case .topRight:
                // Deep dark void behind curled top-right corner
                var cavity = Path()
                cavity.move(to: CGPoint(x: w - s * 1.02, y: 0))
                cavity.addLine(to: CGPoint(x: w, y: 0))
                cavity.addLine(to: CGPoint(x: w, y: s * 1.02))
                cavity.closeSubpath()
                context.fill(
                    cavity,
                    with: .linearGradient(
                        Gradient(colors: [Color(red: 0.024, green: 0.026, blue: 0.032), Color(red: 0.065, green: 0.068, blue: 0.076)]),
                        startPoint: CGPoint(x: w, y: 0),
                        endPoint: CGPoint(x: w - s, y: s)
                    )
                )

                // Soft feathered wide cast shadow falling down-left across the obsidian slip
                for pass in 0..<3 {
                    let spread = CGFloat(pass + 1) * 1.8
                    var sh = Path()
                    sh.move(to: CGPoint(x: w - s, y: 0))
                    sh.addCurve(
                        to: CGPoint(x: w - s * 0.90 - spread, y: s * 0.84 + spread),
                        control1: CGPoint(x: w - s * 0.98 - spread * 0.5, y: s * 0.35),
                        control2: CGPoint(x: w - s * 0.95 - spread, y: s * 0.65)
                    )
                    sh.addCurve(
                        to: CGPoint(x: w, y: s + spread * 0.8),
                        control1: CGPoint(x: w - s * 0.58, y: s * 0.90 + spread),
                        control2: CGPoint(x: w - s * 0.25, y: s * 0.98 + spread * 0.6)
                    )
                    sh.closeSubpath()
                    context.fill(sh, with: .color(Color.black.opacity(0.24 - Double(pass) * 0.06)))
                }

                // Softly rolled convex brushed-gold leaf (no harsh wireframe outline, pure cylindrical specular roll)
                var curl = Path()
                curl.move(to: CGPoint(x: w - s, y: 0))
                curl.addCurve(
                    to: CGPoint(x: w - s * 0.86, y: s * 0.78),
                    control1: CGPoint(x: w - s * 0.96, y: s * 0.28),
                    control2: CGPoint(x: w - s * 0.92, y: s * 0.58)
                )
                curl.addCurve(
                    to: CGPoint(x: w, y: s),
                    control1: CGPoint(x: w - s * 0.54, y: s * 0.82),
                    control2: CGPoint(x: w - s * 0.22, y: s * 0.94)
                )
                curl.closeSubpath()

                context.fill(
                    curl,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: style.goldBronzeShadow, location: 0.00),
                            .init(color: style.goldDeep, location: 0.16),
                            .init(color: style.goldMid, location: 0.38),
                            .init(color: style.goldCream, location: 0.66),
                            .init(color: style.goldLight, location: 0.82),
                            .init(color: style.goldMid, location: 1.00)
                        ]),
                        startPoint: CGPoint(x: w - s * 0.12, y: s * 0.88),
                        endPoint: CGPoint(x: w - s * 0.92, y: s * 0.10)
                    )
                )
                // Delicate warm lip highlight along bottom-left curled crease
                var edgeHi = Path()
                edgeHi.move(to: CGPoint(x: w - s, y: 0))
                edgeHi.addCurve(
                    to: CGPoint(x: w - s * 0.86, y: s * 0.78),
                    control1: CGPoint(x: w - s * 0.96, y: s * 0.28),
                    control2: CGPoint(x: w - s * 0.92, y: s * 0.58)
                )
                context.stroke(edgeHi, with: .color(style.goldCream.opacity(0.60)), lineWidth: 0.65)

            case .bottomRight:
                // Exposed warm brushed-gold metallic baseplate underneath the upturned celadon glass corner
                var backing = Path()
                backing.move(to: CGPoint(x: w - s * 1.04, y: h))
                backing.addLine(to: CGPoint(x: w, y: h))
                backing.addLine(to: CGPoint(x: w, y: h - s * 1.04))
                backing.closeSubpath()
                context.fill(
                    backing,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: style.goldDeep, location: 0.00),
                            .init(color: style.goldMid, location: 0.44),
                            .init(color: style.goldLight, location: 0.84),
                            .init(color: style.goldMid, location: 1.00)
                        ]),
                        startPoint: CGPoint(x: w - s * 0.58, y: h - s * 0.58),
                        endPoint: CGPoint(x: w, y: h)
                    )
                )

                // Feathered aqua-slate soft shadow cast up-left onto the Song celadon card
                for pass in 0..<3 {
                    let spread = CGFloat(pass + 1) * 1.8
                    var cast = Path()
                    cast.move(to: CGPoint(x: w - s - spread * 0.8, y: h))
                    cast.addCurve(
                        to: CGPoint(x: w - s * 0.80 - spread, y: h - s * 0.76 - spread),
                        control1: CGPoint(x: w - s * 0.88 - spread * 0.6, y: h - s * 0.26),
                        control2: CGPoint(x: w - s * 0.85 - spread, y: h - s * 0.56)
                    )
                    cast.addCurve(
                        to: CGPoint(x: w, y: h - s - spread * 0.8),
                        control1: CGPoint(x: w - s * 0.52, y: h - s * 0.85 - spread),
                        control2: CGPoint(x: w - s * 0.24, y: h - s * 0.92 - spread * 0.6)
                    )
                    cast.addLine(to: CGPoint(x: w, y: h - s * 0.75))
                    cast.addLine(to: CGPoint(x: w - s * 0.75, y: h))
                    cast.closeSubpath()
                    context.fill(
                        cast,
                        with: .color(style.dropShadow.opacity((style.isDark ? 0.30 : 0.20) - Double(pass) * 0.05))
                    )
                }

                // Smoothly curled cylindrical brushed-gold turned-up corner (exact Image 1 soft roll)
                var curl = Path()
                curl.move(to: CGPoint(x: w - s, y: h))
                curl.addCurve(
                    to: CGPoint(x: w - s * 0.76, y: h - s * 0.76),
                    control1: CGPoint(x: w - s * 0.80, y: h - s * 0.22),
                    control2: CGPoint(x: w - s * 0.80, y: h - s * 0.54)
                )
                curl.addCurve(
                    to: CGPoint(x: w, y: h - s),
                    control1: CGPoint(x: w - s * 0.52, y: h - s * 0.84),
                    control2: CGPoint(x: w - s * 0.20, y: h - s * 0.86)
                )
                curl.addQuadCurve(
                    to: CGPoint(x: w - s, y: h),
                    control: CGPoint(x: w - s * 0.44, y: h - s * 0.44)
                )
                curl.closeSubpath()

                context.fill(
                    curl,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: style.goldBronzeShadow.opacity(0.92), location: 0.00),
                            .init(color: style.goldDeep, location: 0.18),
                            .init(color: style.goldMid, location: 0.40),
                            .init(color: style.goldCream, location: 0.68),
                            .init(color: style.goldLight, location: 0.86),
                            .init(color: style.goldMid, location: 1.00)
                        ]),
                        startPoint: CGPoint(x: w - s * 0.40, y: h - s * 0.40),
                        endPoint: CGPoint(x: w - s * 0.90, y: h - s * 0.88)
                    )
                )

                // Soft luminous rim tracing the upturned celadon-to-gold fold crest
                var lip = Path()
                lip.move(to: CGPoint(x: w - s, y: h))
                lip.addCurve(
                    to: CGPoint(x: w - s * 0.76, y: h - s * 0.76),
                    control1: CGPoint(x: w - s * 0.80, y: h - s * 0.22),
                    control2: CGPoint(x: w - s * 0.80, y: h - s * 0.54)
                )
                lip.addCurve(
                    to: CGPoint(x: w, y: h - s),
                    control1: CGPoint(x: w - s * 0.52, y: h - s * 0.84),
                    control2: CGPoint(x: w - s * 0.20, y: h - s * 0.86)
                )
                context.stroke(
                    lip,
                    with: .color(Color.white.opacity(style.isDark ? 0.26 : 0.78)),
                    lineWidth: 0.75
                )
            }
        }
        .frame(width: foldSize, height: foldSize)
        .accessibilityHidden(true)
    }
}

// MARK: - Sculpted Hollow Gold Ring ↔ Translucent Song Celadon Jade Cabochon (`空心金环 ↔ 沉玉销字珠`)

struct YujianJadeCompletionControl: View {
    let isDone: Bool
    let diameter: CGFloat
    let style: YujianInstrumentStyle
    let reduceMotion: Bool
    var insetCollet: Bool = true
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isDone {
                    if insetCollet {
                        // Sculpted 3D stepped brushed-gold bezel collet cup (`包金镶托`)
                        Circle()
                            .fill(style.dropShadow.opacity(style.isCeladon ? 0.58 : 0.86))
                            .frame(width: diameter + 2.6, height: diameter + 2.6)
                            .offset(x: 0.4, y: 1.4)
                            .blur(radius: 1.2)

                        Circle()
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: style.goldCream, location: 0.00),
                                        .init(color: style.goldLight, location: 0.30),
                                        .init(color: style.goldMid, location: 0.65),
                                        .init(color: style.goldDeep, location: 1.00)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: diameter + 2.6, height: diameter + 2.6)
                            .overlay(
                                Circle()
                                    .strokeBorder(style.goldBronzeShadow.opacity(0.65), lineWidth: 0.55)
                            )
                    }

                    // Natural milky translucent Song celadon jade cabochon (diffused interior + subsurface lower-right caustic glow)
                    let gemSize = insetCollet ? (diameter - 0.8) : diameter
                    Circle()
                        .fill(
                            RadialGradient(
                                stops: [
                                    .init(color: style.jadePearlHighlight, location: 0.00),
                                    .init(color: style.jadePearlMid, location: 0.56),
                                    .init(color: style.jadePearlDeep, location: 0.90),
                                    .init(color: Color(red: 0.11, green: 0.27, blue: 0.21), location: 1.00)
                                ],
                                center: UnitPoint(x: 0.40, y: 0.34),
                                startRadius: 0.3,
                                endRadius: gemSize * 0.62
                            )
                        )
                        .frame(width: gemSize, height: gemSize)
                        .overlay {
                            // Subsurface transmitted celadon caustic glow opposite the light source (lower-right inner crescent)
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [style.jadePearlCaustic.opacity(0.62), style.jadePearlCaustic.opacity(0.0)],
                                        center: UnitPoint(x: 0.68, y: 0.72),
                                        startRadius: 0.2,
                                        endRadius: gemSize * 0.44
                                    )
                                )
                                .frame(width: gemSize, height: gemSize)
                        }
                        .overlay {
                            // Restrained soft glazed wet specular crescent (never a harsh white plastic ball)
                            Ellipse()
                                .fill(Color.white.opacity(0.56))
                                .frame(width: gemSize * 0.30, height: gemSize * 0.15)
                                .rotationEffect(.degrees(-34))
                                .offset(x: -gemSize * 0.16, y: -gemSize * 0.21)
                                .blur(radius: 0.45)
                        }
                } else {
                    // Sculpted hollow 3D chamfered brushed-gold ring seated in a recessed dark ring socket
                    Circle()
                        .fill(Color.black.opacity(style.isCeladon ? 0.06 : 0.54))
                        .frame(width: diameter + 1.2, height: diameter + 1.2)
                        .offset(y: 0.7)

                    Circle()
                        .fill(isHovered ? style.goldMid.opacity(0.16) : Color.black.opacity(style.isCeladon ? 0.04 : 0.42))
                        .frame(width: diameter, height: diameter)

                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: isHovered ? style.goldCream : style.goldLight, location: 0.00),
                                    .init(color: style.goldMid, location: 0.48),
                                    .init(color: style.goldDeep, location: 0.85),
                                    .init(color: style.goldLight.opacity(0.75), location: 1.00)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: max(1.55, diameter * 0.125)
                        )
                        .frame(width: diameter, height: diameter)
                }
            }
            .frame(width: diameter + 3, height: diameter + 3)
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isDone)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }
}

// MARK: - Hairline Brushed-Gold Strikethrough Text (`细金销线`)

struct YujianGoldStrikethroughText: View {
    let text: String
    let isDone: Bool
    let font: Font
    let style: YujianInstrumentStyle
    var lineLimit: Int = 1
    var customInk: Color? = nil

    var body: some View {
        let usesMultiLineNativeStrike = isDone && lineLimit != 1
        let resolvedInk: Color = isDone
            ? style.tertiaryInk.opacity(style.isCeladon ? 0.90 : 0.82)
            : (customInk ?? style.primaryInk)

        Text(text)
            .font(font)
            .foregroundStyle(resolvedInk)
            .strikethrough(usesMultiLineNativeStrike, color: style.goldMid.opacity(0.52))
            .lineLimit(lineLimit)
            .truncationMode(.tail)
            .overlay(alignment: .leading) {
                if isDone && !usesMultiLineNativeStrike {
                    Canvas { context, size in
                        let midY = size.height * 0.5
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: midY))
                        line.addLine(to: CGPoint(x: size.width, y: midY))
                        context.stroke(
                            line,
                            with: .linearGradient(
                                Gradient(colors: [
                                    style.goldLight.opacity(0.92),
                                    style.goldCream.opacity(0.95),
                                    style.goldMid.opacity(0.92),
                                    style.goldDeep.opacity(0.80)
                                ]),
                                startPoint: CGPoint(x: 0, y: midY),
                                endPoint: CGPoint(x: size.width, y: midY)
                            ),
                            lineWidth: 0.95
                        )
                    }
                    .frame(height: 2)
                    .offset(y: 0.5)
                    .allowsHitTesting(false)
                }
            }
    }
}

// MARK: - Inlaid Gold Silk Double-Bevel Rail (`错金乌丝线`, Immune to Sub-1pt Layer Collapse)

struct YujianInlaidGoldSilkRule: View {
    let style: YujianInstrumentStyle
    var horizontalInset: CGFloat = 0
    var prominent: Bool = false

    var body: some View {
        Canvas { context, size in
            let x0 = horizontalInset
            let x1 = max(x0, size.width - horizontalInset)
            let y = size.height * 0.5

            if prominent && !style.isCeladon {
                // Dark carved groove directly above gleaming inlaid brushed-gold silk wire
                var groove = Path()
                groove.move(to: CGPoint(x: x0, y: y - 0.85))
                groove.addLine(to: CGPoint(x: x1, y: y - 0.85))
                context.stroke(groove, with: .color(Color.black.opacity(0.85)), lineWidth: 1.0)

                var goldWire = Path()
                goldWire.move(to: CGPoint(x: x0, y: y + 0.15))
                goldWire.addLine(to: CGPoint(x: x1, y: y + 0.15))
                context.stroke(
                    goldWire,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: style.goldDeep.opacity(0.65), location: 0.00),
                            .init(color: style.goldLight.opacity(0.88), location: 0.26),
                            .init(color: style.goldMid.opacity(0.82), location: 0.72),
                            .init(color: style.goldDeep.opacity(0.60), location: 1.00)
                        ]),
                        startPoint: CGPoint(x: x0, y: y),
                        endPoint: CGPoint(x: x1, y: y)
                    ),
                    lineWidth: 1.05
                )
            } else {
                var rule = Path()
                rule.move(to: CGPoint(x: x0, y: y))
                rule.addLine(to: CGPoint(x: x1, y: y))
                context.stroke(rule, with: .color(style.silkRule), lineWidth: 0.80)
            }
        }
        .frame(height: prominent ? 3 : 2)
        .allowsHitTesting(false)
    }
}

// MARK: - Hover Whisper Micro Action (`静息隐藏 · 悬停轻现微触发`)

struct YujianWhisperIconButton: View {
    let icon: JadeIconName
    let tooltip: String
    let tint: Color
    let hoverTint: Color
    var size: CGFloat = 9.5
    var hitSize: CGFloat = 18
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: size,
                style: .engraved,
                monochromeColor: isHovered ? hoverTint : tint
            )
            .frame(width: hitSize, height: hitSize)
            .background(
                Color.white.opacity(isHovered ? 0.08 : 0.0),
                in: Circle()
            )
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }
}
