import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Unified Yueling Optical System (`错金浑天黑金 × 宋瓷青玉液态玻璃` · SSOT Adapter)

/// Horological CNC obsidian & Song Celadon Liquid Glass facade for **月令 (Yueling)**,
/// backed directly by `JadeInstrumentPalette` (`HOROLOGY_INSTRUMENT_STANDARD` SSOT) while retaining
/// astrolabe-specific eclipse amber, celadon jade bead, and multi-blade iris tokens.
struct YuelingInstrumentStyle: Equatable, Sendable {
    typealias SurfaceMode = JadeInstrumentSurfaceMode

    let palette: JadeInstrumentPalette
    let eclipseAmber: Color
    let jadeCaustic: Color
    let jadeHighlight: Color
    let jadeMid: Color
    let jadeDeep: Color
    let irisLight: Color
    let irisMid: Color
    let irisDeep: Color
    let irisEdgeShadow: Color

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
    var conicGoldGradient: AngularGradient { palette.conicGoldGradient }

    static func resolve(
        deckPalette: JadeDeckPalette,
        islandSurfaceStyle: IslandSurfaceStyle,
        forceCeladon: Bool,
        reduceTransparency: Bool
    ) -> YuelingInstrumentStyle {
        if !forceCeladon && deckPalette.isObsidianGold {
            return YuelingInstrumentStyle(
                palette: .obsidianGold(
                    islandSurfaceStyle: islandSurfaceStyle,
                    reduceTransparency: reduceTransparency
                ),
                eclipseAmber: Color(red: 1.000, green: 0.715, blue: 0.310),
                jadeCaustic: Color(red: 0.735, green: 0.960, blue: 0.865),
                jadeHighlight: Color(red: 0.860, green: 0.978, blue: 0.928),
                jadeMid: Color(red: 0.415, green: 0.775, blue: 0.640),
                jadeDeep: Color(red: 0.165, green: 0.415, blue: 0.330),
                irisLight: Color(red: 0.195, green: 0.205, blue: 0.224),
                irisMid: Color(red: 0.125, green: 0.132, blue: 0.148),
                irisDeep: Color(red: 0.068, green: 0.074, blue: 0.086),
                irisEdgeShadow: Color.black.opacity(0.88)
            )
        }

        if deckPalette.isDark {
            return YuelingInstrumentStyle(
                palette: .celadon(colorScheme: .dark, reduceTransparency: reduceTransparency),
                eclipseAmber: Color(red: 0.990, green: 0.785, blue: 0.420),
                jadeCaustic: Color(red: 0.725, green: 0.950, blue: 0.855),
                jadeHighlight: Color(red: 0.840, green: 0.970, blue: 0.915),
                jadeMid: Color(red: 0.405, green: 0.750, blue: 0.618),
                jadeDeep: Color(red: 0.155, green: 0.395, blue: 0.308),
                irisLight: Color(red: 0.250, green: 0.358, blue: 0.332),
                irisMid: Color(red: 0.165, green: 0.250, blue: 0.232),
                irisDeep: Color(red: 0.092, green: 0.154, blue: 0.142),
                irisEdgeShadow: Color(red: 0.032, green: 0.068, blue: 0.062).opacity(0.86)
            )
        }

        return YuelingInstrumentStyle(
            palette: .celadon(colorScheme: .light, reduceTransparency: reduceTransparency),
            eclipseAmber: Color(red: 0.965, green: 0.775, blue: 0.390),
            jadeCaustic: Color(red: 0.680, green: 0.930, blue: 0.835),
            jadeHighlight: Color(red: 0.845, green: 0.972, blue: 0.918),
            jadeMid: Color(red: 0.340, green: 0.688, blue: 0.562),
            jadeDeep: Color(red: 0.135, green: 0.390, blue: 0.300),
            irisLight: Color(red: 0.968, green: 0.990, blue: 0.982),
            irisMid: Color(red: 0.865, green: 0.932, blue: 0.910),
            irisDeep: Color(red: 0.745, green: 0.850, blue: 0.818),
            irisEdgeShadow: Color(red: 0.365, green: 0.545, blue: 0.502).opacity(0.48)
        )
    }
}

// MARK: - Machined Bead-Blasted CNC Satin Obsidian Chassis (`错金玄曜仪盘底壳`)

struct YuelingObsidianChassis: View {
    let style: YuelingInstrumentStyle
    let cornerRadius: CGFloat
    var showsCornerScrews: Bool = false
    var doubleGoldRim: Bool = false

    var body: some View {
        JadeInstrumentObsidianShell(
            palette: style.palette,
            cornerRadius: cornerRadius,
            showsCornerScrews: showsCornerScrews,
            doubleGoldRim: doubleGoldRim,
            grainSeed: 0x5EED_CAFE_1220
        )
    }
}

struct YuelingCornerScrew: View {
    let style: YuelingInstrumentStyle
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

// MARK: - Translucent Emerald-Celadon Current-Time Bead (`当前时刻青玉珠`) & Riveted Gold Meeting Pin (`会议金钉`)

struct YuelingEmeraldTimeBead: View {
    let diameter: CGFloat
    let style: YuelingInstrumentStyle
    var haloGlow: Bool = true

    var body: some View {
        ZStack {
            if haloGlow {
                // Soft emerald-jade ambient optical bloom
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [style.jadeCaustic.opacity(style.isDark ? 0.52 : 0.34), style.jadeCaustic.opacity(0.0)],
                            center: .center,
                            startRadius: 0.5,
                            endRadius: diameter * 1.45
                        )
                    )
                    .frame(width: diameter * 2.7, height: diameter * 2.7)
            }

            // Grounded directional drop shadow + translucent jade caustic light pool transmitted through the bead!
            Circle()
                .fill(style.dropShadow.opacity(style.isCeladon ? 0.48 : 0.86))
                .frame(width: diameter + 1.2, height: diameter + 1.2)
                .offset(x: 0.6, y: 1.5)
                .blur(radius: 1.2)

            if style.isCeladon {
                Ellipse()
                    .fill(style.jadeCaustic.opacity(style.isDark ? 0.42 : 0.58))
                    .frame(width: diameter * 0.95, height: diameter * 0.65)
                    .offset(x: diameter * 0.24, y: diameter * 0.38)
                    .blur(radius: 1.6)
            }

            // Milky translucent emerald-celadon cabochon sphere with inner subsurface caustic glow
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: style.jadeHighlight, location: 0.00),
                            .init(color: style.jadeMid, location: 0.50),
                            .init(color: style.jadeDeep, location: 0.88),
                            .init(color: Color(red: 0.08, green: 0.24, blue: 0.19), location: 1.00)
                        ],
                        center: UnitPoint(x: 0.36, y: 0.30),
                        startRadius: 0.2,
                        endRadius: diameter * 0.62
                    )
                )
                .frame(width: diameter, height: diameter)
                .overlay {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [style.jadeCaustic.opacity(0.76), style.jadeCaustic.opacity(0.0)],
                                center: UnitPoint(x: 0.72, y: 0.74),
                                startRadius: 0.2,
                                endRadius: diameter * 0.46
                            )
                        )
                }
                .overlay {
                    Ellipse()
                        .fill(Color.white.opacity(0.78))
                        .frame(width: diameter * 0.32, height: diameter * 0.16)
                        .rotationEffect(.degrees(-32))
                        .offset(x: -diameter * 0.16, y: -diameter * 0.21)
                        .blur(radius: 0.28)
                }
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.55), style.goldLight.opacity(style.isCeladon ? 0.28 : 0.48)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.6
                        )
                )
        }
        .accessibilityHidden(true)
    }
}

struct YuelingGoldMeetingPin: View {
    let diameter: CGFloat
    let style: YuelingInstrumentStyle
    var highlighted: Bool = false

    var body: some View {
        ZStack {
            Circle()
                .fill(style.dropShadow.opacity(style.isCeladon ? 0.52 : 0.88))
                .frame(width: diameter + 1.2, height: diameter + 1.2)
                .offset(x: 0.5, y: 1.3)
                .blur(radius: 1.0)

            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: highlighted ? Color.white.opacity(0.98) : style.goldCream, location: 0.00),
                            .init(color: style.goldLight, location: 0.34),
                            .init(color: style.goldMid, location: 0.70),
                            .init(color: style.goldDeep, location: 0.94),
                            .init(color: style.goldLight.opacity(0.85), location: 1.00)
                        ],
                        center: UnitPoint(x: 0.30, y: 0.26),
                        startRadius: 0.15,
                        endRadius: diameter * 0.68
                    )
                )
                .frame(width: diameter, height: diameter)
                .overlay(
                    Circle()
                        .strokeBorder(style.goldBronzeShadow.opacity(0.72), lineWidth: 0.5)
                )
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Silk-Ruled Divider (`错金乌丝分隔线`, Immune to Sub-1pt CALayer Collapse)

struct YuelingSilkRule: View {
    let style: YuelingInstrumentStyle
    var horizontalInset: CGFloat = 0

    var body: some View {
        Canvas { context, size in
            let y = size.height * 0.5
            let x0 = horizontalInset
            let x1 = max(x0, size.width - horizontalInset)
            var rule = Path()
            rule.move(to: CGPoint(x: x0, y: y))
            rule.addLine(to: CGPoint(x: x1, y: y))
            context.stroke(rule, with: .color(style.silkRule), lineWidth: 0.78)
        }
        .frame(height: 2)
        .allowsHitTesting(false)
    }
}

// MARK: - Sculpted Brass Join Latches (`2×1` 竖式推闩 · `2×2` 横式带锚座推闩)

enum YuelingCompactLatchOrientation {
    case vertical
    case horizontal
}

/// Interactive CNC brushed-brass sliding join latch for `2×1` (vertical right rail) and `2×2` (imminent row edge).
struct YuelingCompactBrassLatch: View {
    let orientation: YuelingCompactLatchOrientation
    let style: YuelingInstrumentStyle
    let tooltip: String
    let reduceMotion: Bool
    let onTrigger: () -> Void

    @State private var dragFraction: CGFloat = 0
    @State private var isHovered = false

    var body: some View {
        let isVertical = orientation == .vertical
        let plateW: CGFloat = isVertical ? 15.0 : 38
        let plateH: CGFloat = isVertical ? 44 : 15.5
        let knobD: CGFloat = 11.2
        let travel: CGFloat = isVertical ? 10.0 : 11.0

        ZStack {
            // Machined beveled brass oval latch housing plate with directional metallic contour
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldLight, location: 0.24),
                            .init(color: style.goldMid, location: 0.60),
                            .init(color: style.goldDeep, location: 0.90),
                            .init(color: style.goldLight.opacity(0.85), location: 1.00)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: plateW, height: plateH)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [style.goldCream.opacity(isHovered ? 0.95 : 0.72), style.goldBronzeShadow],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.85
                        )
                )
                .shadow(color: Color.black.opacity(0.86), radius: 3.0, x: 0, y: 2.0)

            // Deeply milled dark sliding channel inside the brass housing with beveled lower lip catchlight
            Capsule(style: .continuous)
                .fill(Color(red: 0.025, green: 0.028, blue: 0.035))
                .frame(width: isVertical ? 4.6 : plateW - 13, height: isVertical ? plateH - 13 : 4.6)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.black, style.goldLight.opacity(0.32)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.7
                        )
                )

            // Retaining pins (vertical) OR thick milled brass saddle clamp tab (horizontal 2×2 Image 3 detail!)
            if isVertical {
                VStack {
                    YuelingCornerScrew(style: style, diameter: 2.8, slotAngle: 30)
                    Spacer(minLength: 0)
                    YuelingCornerScrew(style: style, diameter: 2.8, slotAngle: -25)
                }
                .frame(height: plateH - 6.0)
            } else {
                HStack {
                    Circle().fill(style.goldBronzeShadow).frame(width: 2.6, height: 2.6)
                        .overlay(Circle().strokeBorder(style.goldCream.opacity(0.45), lineWidth: 0.4))
                    Spacer(minLength: 0)
                    // Heavy machined C-bracket anchor flange gripping the right rim
                    RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: style.goldCream, location: 0.00),
                                    .init(color: style.goldLight, location: 0.25),
                                    .init(color: style.goldMid, location: 0.65),
                                    .init(color: style.goldDeep, location: 1.00)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 6.2, height: plateH + 3.2)
                        .overlay(
                            RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                                .strokeBorder(style.goldBronzeShadow.opacity(0.75), lineWidth: 0.6)
                        )
                        .shadow(color: Color.black.opacity(0.75), radius: 2.0, x: -1, y: 1)
                        .offset(x: 4.5)
                }
                .frame(width: plateW - 5.0)
            }

            // Sculpted 3D concentric dome brushed-brass thumb knob
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: style.goldCream, location: 0.00),
                                .init(color: style.goldLight, location: 0.34),
                                .init(color: style.goldMid, location: 0.68),
                                .init(color: style.goldDeep, location: 1.00)
                            ],
                            center: UnitPoint(x: 0.32, y: 0.26),
                            startRadius: 0.2,
                            endRadius: knobD * 0.68
                        )
                    )
                    .frame(width: knobD, height: knobD)
                    .overlay(
                        Circle()
                            .strokeBorder(style.goldCream.opacity(0.72), lineWidth: 0.65)
                    )
                // Turned concentric center cap detail
                Circle()
                    .strokeBorder(style.goldBronzeShadow.opacity(0.42), lineWidth: 0.5)
                    .frame(width: knobD * 0.56, height: knobD * 0.56)
            }
            .shadow(color: Color.black.opacity(0.82), radius: 2.2, x: 0, y: 1.5)
            .offset(
                x: isVertical ? 0 : (dragFraction * travel),
                y: isVertical ? (dragFraction * travel) : 0
            )
        }
        .frame(width: plateW + (isVertical ? 4 : 7), height: plateH + 4)
        .contentShape(Rectangle().inset(by: -4))
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let delta = isVertical ? value.translation.height : value.translation.width
                    dragFraction = max(-0.8, min(1.0, delta / max(1, travel * 1.4)))
                }
                .onEnded { value in
                    let delta = isVertical ? abs(value.translation.height) : abs(value.translation.width)
                    let shouldFire = delta < 5 || dragFraction >= 0.45 || dragFraction <= -0.45
                    withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                        dragFraction = 0
                    }
                    if shouldFire {
                        onTrigger()
                    }
                }
        )
    }
}

// MARK: - Independent Compartment State 02 Hinged Knurled `SLIDE TO JOIN` Brass Lock (`临会黄铜滑动推闩`)

/// Museum-grade horological hinged brass slide-to-join bolt matching Compartment Prototype State 02 (`Image 2`):
/// - Left interlocking 3-knuckle machined brass mechanical hinge welded flush to the Eclipse Bezel
/// - Double-beveled octagonal chamfered obsidian & brushed-gold plaque (`Design Critique · 04:12`)
/// - Integrated stepped pyramid-knurled brass bolt housing with milled vertical track flutes (`|||||`),
///   pillowed `SLIDE TO JOIN` bar, and deeply sculpted circular brass keyhole finial (`≥ 72%` drag to join).
struct YuelingHingedSlideToJoinLatch: View {
    let title: String
    let countdownText: String
    let slideLabel: String
    let style: YuelingInstrumentStyle
    let reduceMotion: Bool
    let isInteractive: Bool
    let onJoin: () -> Void
    let onDismiss: () -> Void

    @State private var dragOffset: CGFloat = 0
    @State private var nudgeOffset: CGFloat = 0
    @State private var didCrossThreshold = false

    var body: some View {
        GeometryReader { proxy in
            let totalW = max(250, proxy.size.width)
            let totalH = max(50, proxy.size.height)
            let hingeW: CGFloat = 34
            let trackW = min(152, max(116, totalW * 0.39))
            let keyholeD: CGFloat = 28
            let maxSlide = max(18, trackW - keyholeD - 18)

            HStack(spacing: -4) {
                // 1. Interlocking 3-knuckle machined brass hinge emerging flush from the Eclipse Bezel
                YuelingBrassHingeKnuckle(style: style)
                    .frame(width: hingeW, height: 28)
                    .onTapGesture { onDismiss() }

                // 2. Sculpted double-bevel obsidian nameplate transitioning seamlessly into knurled bolt lock
                ZStack(alignment: .leading) {
                    // Outer heavy brushed-brass chamfered chassis plate (forms thick architectural rim!)
                    ZStack {
                        YuelingChamferedPlaqueShape(chamfer: 9)
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: style.goldCream, location: 0.00),
                                        .init(color: style.goldLight, location: 0.18),
                                        .init(color: style.goldMid, location: 0.54),
                                        .init(color: style.goldDeep, location: 0.88),
                                        .init(color: style.goldLight, location: 1.00)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .shadow(color: Color.black.opacity(0.88), radius: 6, x: 0, y: 3.5)

                        // Deep recessed satin obsidian inscription tablet set inside the machined brass frame
                        YuelingChamferedPlaqueShape(chamfer: 7.2)
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.125, green: 0.130, blue: 0.144), Color(red: 0.062, green: 0.066, blue: 0.078)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .overlay(
                                YuelingChamferedPlaqueShape(chamfer: 7.2)
                                    .strokeBorder(Color.black.opacity(0.92), lineWidth: 1.1)
                            )
                            .padding(2.6)

                        HStack(spacing: 5) {
                            Text(title)
                                .font(.system(size: 12.4, weight: .regular))
                                .foregroundStyle(style.warmGoldInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Text("·")
                                .font(.system(size: 12.4, weight: .medium))
                                .foregroundStyle(style.goldMid)
                            Text(countdownText)
                                .font(.system(size: 12.4, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(style.goldCream)
                                .fixedSize()
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, trackW - 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 38)
                    .padding(.trailing, keyholeD * 0.44)

                    // 3. Integrated heavy diamond-knurled brushed-brass slide bolt track + milled flutes + keyhole finial
                    HStack {
                        Spacer(minLength: 0)
                        ZStack(alignment: .leading) {
                            // Top & bottom pyramid-knurled machined brass grip flanks (exact Image 2 detail!)
                            VStack(spacing: 0) {
                                knurledGuardFlank(width: trackW * 0.56, height: 8.2)
                                Spacer(minLength: 0)
                                knurledGuardFlank(width: trackW * 0.56, height: 8.2)
                            }
                            .frame(width: trackW, height: totalH)
                            .padding(.trailing, keyholeD * 0.68)

                            // Heavy multi-beveled brass slider bed housing
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        stops: [
                                            .init(color: style.goldCream, location: 0.00),
                                            .init(color: style.goldLight, location: 0.25),
                                            .init(color: style.goldMid, location: 0.62),
                                            .init(color: style.goldDeep, location: 1.00)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: trackW, height: 37)
                                .overlay(
                                    // Recessed dark milled channel with machined vertical gear flutes (`|||||`)
                                    Capsule(style: .continuous)
                                        .fill(Color(red: 0.040, green: 0.044, blue: 0.052))
                                        .overlay {
                                            Canvas { ctx, sz in
                                                var flutes = Path()
                                                var x: CGFloat = 14
                                                while x < sz.width - 28 {
                                                    flutes.move(to: CGPoint(x: x, y: 1))
                                                    flutes.addLine(to: CGPoint(x: x, y: sz.height - 1))
                                                    x += 3.6
                                                }
                                                ctx.stroke(flutes, with: .color(style.goldMid.opacity(0.32)), lineWidth: 1.2)
                                            }
                                            .clipShape(Capsule(style: .continuous))
                                        }
                                        .padding(2.8)
                                )
                                .shadow(color: Color.black.opacity(0.88), radius: 5.0, x: 0, y: 2.8)

                            // Interactive sliding brushed-gold `SLIDE TO JOIN` bar + sculpted circular brass keyhole finial
                            let effectiveOffset = max(0, min(maxSlide, dragOffset + nudgeOffset))
                            HStack(spacing: -9) {
                                // Pillowed brushed champagne-gold engraved slide bar
                                Capsule(style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            stops: [
                                                .init(color: style.goldCream, location: 0.00),
                                                .init(color: style.goldLight, location: 0.28),
                                                .init(color: style.goldMid, location: 0.70),
                                                .init(color: style.goldDeep, location: 1.00)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: trackW - keyholeD + 5, height: 22.5)
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(0.55), style.goldBronzeShadow.opacity(0.80)],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                ),
                                                lineWidth: 0.75
                                            )
                                    )
                                    .overlay {
                                        Text(slideLabel)
                                            .font(.system(size: 8.6, weight: .semibold, design: .rounded))
                                            .tracking(0.50)
                                            .foregroundStyle(Color(red: 0.13, green: 0.10, blue: 0.04))
                                            .lineLimit(1)
                                            .padding(.trailing, 8)
                                    }

                                YuelingBrassKeyholeRoundel(style: style, diameter: keyholeD)
                            }
                            .padding(.leading, 4.5)
                            .offset(x: effectiveOffset * 0.45)
                            .contentShape(Rectangle().inset(by: -4))
                            .jadeCursor(isInteractive ? .grab : .pointer)
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard isInteractive else { return }
                                        let clamped = max(0, min(maxSlide, value.translation.width))
                                        dragOffset = clamped
                                        let ratio = clamped / maxSlide
                                        if ratio >= 0.72 && !didCrossThreshold {
                                            didCrossThreshold = true
                                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                        } else if ratio < 0.60 {
                                            didCrossThreshold = false
                                        }
                                    }
                                    .onEnded { value in
                                        guard isInteractive else { return }
                                        let moved = value.translation.width
                                        let ratio = max(0, moved) / maxSlide
                                        if ratio >= 0.72 {
                                            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                                            onJoin()
                                            withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                                                dragOffset = 0
                                            }
                                            didCrossThreshold = false
                                        } else if abs(moved) < 6 {
                                            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                                                nudgeOffset = 10
                                            }
                                            Task { @MainActor in
                                                try? await Task.sleep(for: .milliseconds(150))
                                                withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                                                    nudgeOffset = 0
                                                }
                                            }
                                            dragOffset = 0
                                            didCrossThreshold = false
                                        } else {
                                            withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                                                dragOffset = 0
                                            }
                                            didCrossThreshold = false
                                        }
                                    }
                            )
                        }
                        .frame(width: trackW, height: totalH)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: totalH)
            }
            .frame(width: totalW, height: totalH)
        }
    }

    private func knurledGuardFlank(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 2.2, style: .continuous)
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: style.goldCream, location: 0.00),
                        .init(color: style.goldLight, location: 0.30),
                        .init(color: style.goldMid, location: 0.68),
                        .init(color: style.goldBronzeShadow, location: 1.00)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: width, height: height)
            .overlay {
                Canvas { ctx, sz in
                    // Diamond pyramid cross-knurling with specular pyramid highlights
                    var darkHatch = Path()
                    var lightHatch = Path()
                    var x: CGFloat = -sz.height
                    while x < sz.width + sz.height {
                        darkHatch.move(to: CGPoint(x: x, y: 0))
                        darkHatch.addLine(to: CGPoint(x: x + sz.height, y: sz.height))
                        darkHatch.move(to: CGPoint(x: x + sz.height, y: 0))
                        darkHatch.addLine(to: CGPoint(x: x, y: sz.height))

                        lightHatch.move(to: CGPoint(x: x + 0.9, y: 0))
                        lightHatch.addLine(to: CGPoint(x: x + sz.height + 0.9, y: sz.height))
                        x += 2.5
                    }
                    ctx.stroke(darkHatch, with: .color(style.goldBronzeShadow.opacity(0.75)), lineWidth: 0.65)
                    ctx.stroke(lightHatch, with: .color(style.goldCream.opacity(0.38)), lineWidth: 0.4)
                }
                .clipShape(RoundedRectangle(cornerRadius: 2.2, style: .continuous))
            }
            .overlay(
                RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                    .strokeBorder(style.goldCream.opacity(0.48), lineWidth: 0.55)
            )
    }
}

private struct YuelingBrassHingeKnuckle: View {
    let style: YuelingInstrumentStyle

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let barH = h * 0.29
            let gap = h * 0.14
            let ys: [CGFloat] = [h * 0.5 - barH - gap * 0.5, h * 0.5 + gap * 0.5]

            // Deep dark hinge cavity backdrop connecting bezel -> plaque
            context.fill(
                Path(CGRect(x: 2, y: 2, width: w - 4, height: h - 4)),
                with: .color(Color(red: 0.045, green: 0.042, blue: 0.038))
            )

            // Twin sculpted horizontal brass hinge straps
            for y in ys {
                let rect = CGRect(x: 0, y: y, width: w, height: barH)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 1.5),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldLight, location: 0.25),
                            .init(color: style.goldMid, location: 0.65),
                            .init(color: style.goldBronzeShadow, location: 1.00)
                        ]),
                        startPoint: CGPoint(x: w * 0.5, y: y),
                        endPoint: CGPoint(x: w * 0.5, y: y + barH)
                    )
                )
                context.stroke(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(Color.black.opacity(0.55)), lineWidth: 0.5)
            }

            // Center interlocking cylindrical hinge knuckle barrel + vertical split groove
            let pinRect = CGRect(x: w * 0.44, y: 1.0, width: 7.0, height: h - 2.0)
            context.fill(
                Path(roundedRect: pinRect, cornerRadius: 2.2),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: style.goldDeep, location: 0.00),
                        .init(color: style.goldCream, location: 0.34),
                        .init(color: style.goldLight, location: 0.58),
                        .init(color: style.goldBronzeShadow, location: 1.00)
                    ]),
                    startPoint: CGPoint(x: pinRect.minX, y: pinRect.midY),
                    endPoint: CGPoint(x: pinRect.maxX, y: pinRect.midY)
                )
            )
            // Twin horizontal knuckle seam grooves across the barrel
            for sy in [h * 0.34, h * 0.66] {
                var seam = Path()
                seam.move(to: CGPoint(x: pinRect.minX, y: sy))
                seam.addLine(to: CGPoint(x: pinRect.maxX, y: sy))
                context.stroke(seam, with: .color(Color.black.opacity(0.68)), lineWidth: 0.8)
            }
            context.stroke(Path(roundedRect: pinRect, cornerRadius: 2.2), with: .color(Color.black.opacity(0.62)), lineWidth: 0.65)
        }
        .accessibilityHidden(true)
    }
}

private struct YuelingBrassKeyholeRoundel: View {
    let style: YuelingInstrumentStyle
    let diameter: CGFloat

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let r = min(size.width, size.height) * 0.48
            let outerRect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)

            // Raised beveled brushed-gold lock turret ring
            context.fill(
                Path(ellipseIn: outerRect),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: style.goldCream, location: 0.00),
                        .init(color: style.goldLight, location: 0.28),
                        .init(color: style.goldMid, location: 0.66),
                        .init(color: style.goldDeep, location: 1.00)
                    ]),
                    startPoint: CGPoint(x: c.x - r, y: c.y - r),
                    endPoint: CGPoint(x: c.x + r, y: c.y + r)
                )
            )
            context.stroke(Path(ellipseIn: outerRect), with: .color(style.goldBronzeShadow.opacity(0.88)), lineWidth: 0.85)

            // Recessed stepped inner lock face
            let innerR = r * 0.74
            let innerRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
            context.fill(
                Path(ellipseIn: innerRect),
                with: .radialGradient(
                    Gradient(colors: [style.goldLight, style.goldMid, style.goldDeep]),
                    center: CGPoint(x: c.x - innerR * 0.22, y: c.y - innerR * 0.22),
                    startRadius: 0.5,
                    endRadius: innerR * 1.15
                )
            )
            context.stroke(Path(ellipseIn: innerRect), with: .color(style.goldBronzeShadow.opacity(0.60)), lineWidth: 0.75)

            // Classic sculpted brass keyhole slot with lower-right beveled rim highlight
            let topR = r * 0.22
            var keyhole = Path()
            keyhole.addEllipse(in: CGRect(x: c.x - topR, y: c.y - r * 0.26 - topR, width: topR * 2, height: topR * 2))
            keyhole.move(to: CGPoint(x: c.x - topR * 0.58, y: c.y - r * 0.12))
            keyhole.addLine(to: CGPoint(x: c.x + topR * 0.58, y: c.y - r * 0.12))
            keyhole.addLine(to: CGPoint(x: c.x + topR * 0.88, y: c.y + r * 0.40))
            keyhole.addLine(to: CGPoint(x: c.x - topR * 0.88, y: c.y + r * 0.40))
            keyhole.closeSubpath()

            context.stroke(
                keyhole.applying(CGAffineTransform(translationX: 0.5, y: 0.6)),
                with: .color(style.goldCream.opacity(0.65)),
                lineWidth: 0.65
            )
            context.fill(keyhole, with: .color(Color(red: 0.14, green: 0.10, blue: 0.03)))
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: Color.black.opacity(0.78), radius: 3.0, x: 0, y: 1.8)
        .accessibilityHidden(true)
    }
}

private struct YuelingChamferedPlaqueShape: InsettableShape {
    let chamfer: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> some InsettableShape {
        YuelingChamferedPlaqueShape(chamfer: chamfer, insetAmount: insetAmount + amount)
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let c = min(chamfer, min(r.width, r.height) * 0.35)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + c))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.closeSubpath()
        return p
    }
}

// MARK: - Mechanical Multi-Blade Mist Eclipse Iris Shutter (`迷雾日蚀光圈闭闸态`)

/// Precision 9-blade overlapping Song Celadon / Obsidian mechanical camera iris shutter framed by a
/// sculpted conic-brushed champagne-gold corona ring, displaying ONLY today's calendar day numeral (`20`).
struct YuelingMistEclipseIrisShutter: View {
    let dayNumberText: String
    let style: YuelingInstrumentStyle
    let cornerRadius: CGFloat
    var showsCornerScrews: Bool = false

    var body: some View {
        let outerShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            if style.isCeladon {
                outerShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: style.shellTop, location: 0.00),
                                .init(color: style.shellMid, location: 0.52),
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
                                    colors: [style.bezelOuter, style.bezelInner, Color.white.opacity(style.isDark ? 0.16 : 0.78)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.25
                            )
                    )
            } else {
                YuelingObsidianChassis(style: style, cornerRadius: cornerRadius, showsCornerScrews: showsCornerScrews)
            }

            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                let irisDiameter = side * (style.isCeladon ? 0.79 : 0.75)

                ZStack {
                    Canvas { context, size in
                        let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                        let outerR = irisDiameter * 0.5
                        let ringW = max(2.8, outerR * 0.085)
                        let bladeOuterR = outerR - ringW * 0.62
                        let apertureR = bladeOuterR * 0.42

                        // Soft multi-pass ambient shadow cast onto porcelain tile behind iris corona ring
                        context.fill(
                            Path(ellipseIn: CGRect(x: c.x - outerR + 0.6, y: c.y - outerR + 3.0, width: outerR * 2, height: outerR * 2)),
                            with: .color(style.dropShadow.opacity(style.isCeladon ? 0.44 : 0.84))
                        )

                        // Concave frosted lens aperture dish seated behind the overlapping leaves
                        let bayRect = CGRect(x: c.x - bladeOuterR, y: c.y - bladeOuterR, width: bladeOuterR * 2, height: bladeOuterR * 2)
                        context.fill(
                            Path(ellipseIn: bayRect),
                            with: .radialGradient(
                                Gradient(colors: [
                                    style.isCeladon
                                        ? (style.isDark ? Color(red: 0.18, green: 0.28, blue: 0.26) : Color(red: 0.90, green: 0.96, blue: 0.94))
                                        : Color(red: 0.08, green: 0.09, blue: 0.10),
                                    style.isCeladon
                                        ? (style.isDark ? Color(red: 0.08, green: 0.15, blue: 0.14) : Color(red: 0.72, green: 0.84, blue: 0.80))
                                        : Color(red: 0.028, green: 0.032, blue: 0.040)
                                ]),
                                center: CGPoint(x: c.x + apertureR * 0.22, y: c.y + apertureR * 0.22),
                                startRadius: 1,
                                endRadius: apertureR * 1.4
                            )
                        )

                        // 9 sculpted deeply shaded overlapping porcelain / obsidian curved iris blades
                        context.drawLayer { layer in
                            layer.clip(to: Path(ellipseIn: bayRect))
                            let bladeCount = 9
                            let step = (Double.pi * 2.0) / Double(bladeCount)
                            for idx in 0..<bladeCount {
                                let a0 = Double(idx) * step - .pi / 2.0
                                let a1 = a0 + step * 1.46
                                let pOuter0 = CGPoint(x: c.x + cos(a0) * (bladeOuterR * 1.07), y: c.y + sin(a0) * (bladeOuterR * 1.07))
                                let pOuter1 = CGPoint(x: c.x + cos(a1) * (bladeOuterR * 1.07), y: c.y + sin(a1) * (bladeOuterR * 1.07))
                                let innerAngle0 = a0 + 0.64
                                let innerAngle1 = innerAngle0 + step
                                let pInner0 = CGPoint(x: c.x + cos(innerAngle0) * apertureR, y: c.y + sin(innerAngle0) * apertureR)
                                let leadCtrl = CGPoint(
                                    x: c.x + cos(a0 + 0.36) * (apertureR + (bladeOuterR - apertureR) * 0.36),
                                    y: c.y + sin(a0 + 0.36) * (apertureR + (bladeOuterR - apertureR) * 0.36)
                                )

                                var blade = Path()
                                blade.move(to: pOuter0)
                                blade.addQuadCurve(to: pInner0, control: leadCtrl)
                                blade.addArc(
                                    center: c,
                                    radius: apertureR,
                                    startAngle: .radians(innerAngle0),
                                    endAngle: .radians(innerAngle1),
                                    clockwise: false
                                )
                                blade.addLine(to: pOuter1)
                                blade.closeSubpath()

                                var leadCurve = Path()
                                leadCurve.move(to: pOuter0)
                                leadCurve.addQuadCurve(to: pInner0, control: leadCtrl)

                                // Two-pass feathered occlusion shadow cast onto the tucked leaf underneath
                                layer.stroke(
                                    leadCurve.applying(CGAffineTransform(translationX: 1.0, y: 1.3)),
                                    with: .color(style.irisEdgeShadow.opacity(style.isCeladon ? 0.22 : 0.42)),
                                    lineWidth: 5.0
                                )
                                layer.stroke(
                                    leadCurve.applying(CGAffineTransform(translationX: 0.6, y: 0.8)),
                                    with: .color(style.irisEdgeShadow.opacity(style.isCeladon ? 0.46 : 0.78)),
                                    lineWidth: 2.0
                                )

                                // Velvety Song celadon / matte titanium curved leaf shading (bright lip -> cool jade recess)
                                layer.fill(
                                    blade,
                                    with: .linearGradient(
                                        Gradient(stops: [
                                            .init(color: style.irisLight, location: 0.00),
                                            .init(color: style.irisMid, location: 0.56),
                                            .init(color: style.irisDeep, location: 1.00)
                                        ]),
                                        startPoint: pOuter0,
                                        endPoint: pOuter1
                                    )
                                )

                                // Wet glazed specular catchlight along the sweeping curved edge
                                layer.stroke(
                                    leadCurve,
                                    with: .color(style.isCeladon ? Color.white.opacity(style.isDark ? 0.28 : 0.94) : style.goldLight.opacity(0.36)),
                                    lineWidth: 0.95
                                )
                            }

                            // Inner recessed shadow ring around the central circular aperture well
                            let apRect = CGRect(x: c.x - apertureR, y: c.y - apertureR, width: apertureR * 2, height: apertureR * 2)
                            layer.stroke(
                                Path(ellipseIn: apRect),
                                with: .color(style.irisEdgeShadow.opacity(style.isCeladon ? 0.36 : 0.70)),
                                lineWidth: 1.8
                            )
                            layer.stroke(
                                Path(ellipseIn: apRect.insetBy(dx: -0.6, dy: -0.6)),
                                with: .color(style.isCeladon ? Color.white.opacity(style.isDark ? 0.16 : 0.80) : style.goldMid.opacity(0.28)),
                                lineWidth: 0.65
                            )
                        }

                        // Sculpted two-tone conic-brushed champagne-gold corona ring (`细金日冕环`)
                        let coronaRect = CGRect(x: c.x - outerR + ringW * 0.5, y: c.y - outerR + ringW * 0.5, width: (outerR - ringW * 0.5) * 2, height: (outerR - ringW * 0.5) * 2)
                        context.stroke(
                            Path(ellipseIn: coronaRect),
                            with: .conicGradient(
                                Gradient(stops: [
                                    .init(color: style.goldLight, location: 0.00),
                                    .init(color: style.goldDeep, location: 0.18),
                                    .init(color: style.goldCream, location: 0.34),
                                    .init(color: style.goldMid, location: 0.52),
                                    .init(color: style.goldDeep, location: 0.70),
                                    .init(color: style.goldCream, location: 0.86),
                                    .init(color: style.goldLight, location: 1.00)
                                ]),
                                center: c,
                                angle: .degrees(-45)
                            ),
                            lineWidth: ringW
                        )
                        // Razor inner bronze chamfer groove + outer cream catchlight
                        context.stroke(
                            Path(ellipseIn: CGRect(x: c.x - bladeOuterR, y: c.y - bladeOuterR, width: bladeOuterR * 2, height: bladeOuterR * 2)),
                            with: .color(style.goldBronzeShadow.opacity(0.55)),
                            lineWidth: 0.75
                        )
                        context.stroke(
                            Path(ellipseIn: CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)),
                            with: .color(style.goldCream.opacity(0.75)),
                            lineWidth: 0.65
                        )
                    }

                    // Crisp calendar day numeral (`20`) recessed cleanly inside the optical iris aperture
                    Text(dayNumberText.isEmpty ? "20" : dayNumberText)
                        .font(.system(size: max(15, irisDiameter * 0.215), weight: .regular, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(style.isCeladon ? style.primaryInk : style.warmGoldInk)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .allowsHitTesting(false)
        }
        .clipShape(outerShape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mist Eclipse Shutter")
    }
}
