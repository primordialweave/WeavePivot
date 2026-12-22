import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Horology-Native Celestial Condition Chroma (`Horology/` SSOT · Strict 0 fps / Zero `.clear`)

struct WeatherConditionChroma {
    let accent: Color
    let secondaryAccent: Color
    let zenithTop: Color
    let zenithMid: Color
    let track: Color
    let cloudStroke: Color
    let cloudFill: Color
    let rainWater: Color

    static func resolve(
        condition: JadeWeatherCondition,
        palette: JadeInstrumentPalette
    ) -> WeatherConditionChroma {
        let isDark = palette.isDark
        let isLightCeladon = palette.isCeladon && !isDark
        let track = isLightCeladon ? palette.silkRule : palette.goldMid.opacity(0.24)
        let cloudStroke = isDark
            ? Color(red: 0.875, green: 0.915, blue: 0.918).opacity(0.88)
            : Color(red: 0.210, green: 0.300, blue: 0.320).opacity(0.86)
        let cloudFill = isDark
            ? Color(red: 0.845, green: 0.905, blue: 0.910).opacity(0.14)
            : Color(red: 0.240, green: 0.355, blue: 0.380).opacity(0.12)
        let rainWater = isDark
            ? Color(red: 0.430, green: 0.785, blue: 0.940)
            : Color(red: 0.145, green: 0.455, blue: 0.640)

        switch condition {
        case .clearDay:
            let gold = isLightCeladon ? palette.warmGoldInk : palette.goldCream
            return WeatherConditionChroma(
                accent: gold,
                secondaryAccent: palette.amberMid,
                zenithTop: palette.goldLight.opacity(isDark ? 0.12 : 0.10),
                zenithMid: palette.amberMid.opacity(isDark ? 0.04 : 0.03),
                track: track,
                cloudStroke: cloudStroke,
                cloudFill: cloudFill,
                rainWater: rainWater
            )
        case .clearNight:
            let indigoSilver = isDark
                ? Color(red: 0.665, green: 0.775, blue: 0.960)
                : Color(red: 0.235, green: 0.345, blue: 0.560)
            return WeatherConditionChroma(
                accent: indigoSilver,
                secondaryAccent: palette.goldLight,
                zenithTop: indigoSilver.opacity(isDark ? 0.13 : 0.09),
                zenithMid: Color(red: 0.32, green: 0.44, blue: 0.72).opacity(isDark ? 0.04 : 0.025),
                track: track,
                cloudStroke: cloudStroke,
                cloudFill: cloudFill,
                rainWater: rainWater
            )
        case .partlyCloudy:
            let celadonGold = isLightCeladon ? palette.emeraldDeep : palette.goldLight
            return WeatherConditionChroma(
                accent: celadonGold,
                secondaryAccent: palette.emeraldMid,
                zenithTop: celadonGold.opacity(isDark ? 0.10 : 0.08),
                zenithMid: palette.emeraldMid.opacity(isDark ? 0.04 : 0.025),
                track: track,
                cloudStroke: cloudStroke,
                cloudFill: cloudFill,
                rainWater: rainWater
            )
        case .cloudy, .fog:
            let mistJade = isDark
                ? Color(red: 0.700, green: 0.820, blue: 0.800)
                : Color(red: 0.235, green: 0.400, blue: 0.390)
            return WeatherConditionChroma(
                accent: mistJade,
                secondaryAccent: palette.goldMid,
                zenithTop: mistJade.opacity(isDark ? 0.10 : 0.075),
                zenithMid: palette.emeraldMid.opacity(isDark ? 0.035 : 0.02),
                track: track,
                cloudStroke: cloudStroke,
                cloudFill: cloudFill,
                rainWater: rainWater
            )
        case .rain:
            return WeatherConditionChroma(
                accent: rainWater,
                secondaryAccent: palette.emeraldMid,
                zenithTop: rainWater.opacity(isDark ? 0.13 : 0.09),
                zenithMid: palette.emeraldMid.opacity(isDark ? 0.04 : 0.025),
                track: track,
                cloudStroke: cloudStroke,
                cloudFill: cloudFill,
                rainWater: rainWater
            )
        case .snow:
            let frost = isDark
                ? Color(red: 0.840, green: 0.918, blue: 0.980)
                : Color(red: 0.255, green: 0.425, blue: 0.560)
            return WeatherConditionChroma(
                accent: frost,
                secondaryAccent: rainWater,
                zenithTop: frost.opacity(isDark ? 0.12 : 0.09),
                zenithMid: rainWater.opacity(isDark ? 0.035 : 0.025),
                track: track,
                cloudStroke: cloudStroke,
                cloudFill: cloudFill,
                rainWater: rainWater
            )
        case .thunderstorm:
            let stormGold = isLightCeladon ? palette.amberDeep : palette.amberHighlight
            let stormViolet = Color(red: 0.560, green: 0.500, blue: 0.865)
            return WeatherConditionChroma(
                accent: stormGold,
                secondaryAccent: stormViolet,
                zenithTop: stormViolet.opacity(isDark ? 0.14 : 0.09),
                zenithMid: stormGold.opacity(isDark ? 0.045 : 0.03),
                track: track,
                cloudStroke: cloudStroke,
                cloudFill: cloudFill,
                rainWater: rainWater
            )
        }
    }
}

// MARK: - 1. Same-Hue Static Zenith Glow (Zero `.clear` Fade Banding · 0% CPU)

struct CelestialZenithAtmosphereView: View {
    let chroma: WeatherConditionChroma
    let reduceTransparency: Bool

    var body: some View {
        if reduceTransparency {
            EmptyView()
        } else {
            ZStack {
                RadialGradient(
                    colors: [
                        chroma.zenithTop,
                        chroma.zenithMid,
                        chroma.zenithMid.opacity(0.0)
                    ],
                    center: UnitPoint(x: 0.5, y: 0.0),
                    startRadius: 2,
                    endRadius: 124
                )

                LinearGradient(
                    colors: [
                        chroma.zenithTop.opacity(0.45),
                        chroma.zenithTop.opacity(0.0)
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.52)
                )
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 2. 1×1 Horological CNC Sundial Vault Ring (`浑天日晷 · 穹顶表圈`)

struct CelestialSundialVaultRing: View {
    let progress: Double
    let palette: JadeInstrumentPalette
    let arcStartColor: Color
    let arcEndColor: Color
    let dashedTrackOnly: Bool

    private static let startDegrees: Double = 150.0
    private static let sweepDegrees: Double = 240.0

    var body: some View {
        let clamped = max(0.06, min(0.94, progress))
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let outerR = max(18, side * 0.485)
            let trackR = max(14, outerR - 4.2)
            let center = CGPoint(x: proxy.size.width * 0.5, y: proxy.size.height * 0.5)
            let endDegrees = Self.startDegrees + Self.sweepDegrees * clamped
            let sunAngleRad = endDegrees * .pi / 180.0
            let sunPoint = CGPoint(
                x: center.x + CGFloat(cos(sunAngleRad)) * trackR,
                y: center.y + CGFloat(sin(sunAngleRad)) * trackR
            )

            ZStack {
                Canvas { ctx, _ in
                    // Delicate 360° machined brass chapter rim
                    let rimRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
                    ctx.stroke(
                        Path(ellipseIn: rimRect),
                        with: .conicGradient(
                            Gradient(colors: [
                                palette.goldCream.opacity(0.68),
                                palette.goldDeep.opacity(0.45),
                                palette.goldLight.opacity(0.62),
                                palette.goldBronzeShadow.opacity(0.45),
                                palette.goldCream.opacity(0.68)
                            ]),
                            center: center,
                            angle: .degrees(-42)
                        ),
                        lineWidth: 1.05
                    )

                    // 24 precision solar graduation ticks around the 240° vault
                    for idx in 0...24 {
                        let deg = Self.startDegrees + Self.sweepDegrees * (Double(idx) / 24.0)
                        let rad = deg * .pi / 180.0
                        let isMaj = idx % 6 == 0
                        let r0 = trackR - (isMaj ? 3.2 : 1.7)
                        let r1 = trackR + (isMaj ? 1.0 : 0.4)
                        var tk = Path()
                        tk.move(to: CGPoint(x: center.x + cos(rad) * r0, y: center.y + sin(rad) * r0))
                        tk.addLine(to: CGPoint(x: center.x + cos(rad) * r1, y: center.y + sin(rad) * r1))
                        ctx.stroke(
                            tk,
                            with: .color(isMaj ? palette.goldCream.opacity(0.84) : palette.goldMid.opacity(0.42)),
                            lineWidth: isMaj ? 0.80 : 0.42
                        )
                    }

                    // Dashed full 240° solar vault trajectory
                    var fullArc = Path()
                    fullArc.addArc(
                        center: center,
                        radius: trackR,
                        startAngle: .degrees(Self.startDegrees),
                        endAngle: .degrees(Self.startDegrees + Self.sweepDegrees),
                        clockwise: false
                    )
                    ctx.stroke(
                        fullArc,
                        with: .color(palette.goldMid.opacity(0.28)),
                        style: StrokeStyle(lineWidth: 1.0, lineCap: .round, dash: [2.0, 2.8])
                    )

                    // Elapsed gilded solar trajectory
                    var elapsedArc = Path()
                    elapsedArc.addArc(
                        center: center,
                        radius: trackR,
                        startAngle: .degrees(Self.startDegrees),
                        endAngle: .degrees(endDegrees),
                        clockwise: false
                    )
                    ctx.stroke(
                        elapsedArc,
                        with: .linearGradient(
                            Gradient(colors: [arcStartColor, arcEndColor]),
                            startPoint: CGPoint(x: center.x - trackR, y: center.y),
                            endPoint: CGPoint(x: center.x + trackR, y: center.y)
                        ),
                        style: StrokeStyle(
                            lineWidth: dashedTrackOnly ? 1.15 : 1.85,
                            lineCap: .round,
                            dash: dashedTrackOnly ? [2.2, 2.4] : []
                        )
                    )
                }

                // Luminous live solar jewel at zenith point (`0 fps` idle)
                JadeInstrumentJewel(
                    tone: .amber,
                    palette: palette,
                    diameter: 5.8,
                    lit: !dashedTrackOnly,
                    colletRing: true
                )
                .position(sunPoint)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 3. Wide Sunrise -> Sunset Solar Vault Arc (`2×2` & `Compartment` · 0 fps Static)

struct CelestialSolarVaultArc: View {
    let progress: Double
    let sunriseLabel: String
    let sunsetLabel: String
    let palette: JadeInstrumentPalette
    let accentStart: Color
    let accentEnd: Color

    var body: some View {
        let clamped = max(0.05, min(0.95, progress))
        VStack(spacing: 2.5) {
            GeometryReader { proxy in
                let w = max(44, proxy.size.width)
                let h = max(20, proxy.size.height)
                let radius = min(w * 0.43, h * 0.86)
                let center = CGPoint(x: w * 0.5, y: h - 3.5)
                let angle = Double.pi * (1.0 - clamped)
                let sunX = center.x + CGFloat(cos(angle)) * radius
                let sunY = center.y - CGFloat(sin(angle)) * radius

                ZStack {
                    // Horizon engraved hairline
                    Path { p in
                        p.move(to: CGPoint(x: center.x - radius - 4, y: center.y))
                        p.addLine(to: CGPoint(x: center.x + radius + 4, y: center.y))
                    }
                    .stroke(palette.goldMid.opacity(0.42), lineWidth: 0.65)

                    // Full dashed solar trajectory
                    Path { p in
                        p.addArc(
                            center: center,
                            radius: radius,
                            startAngle: .degrees(180),
                            endAngle: .degrees(0),
                            clockwise: false
                        )
                    }
                    .stroke(
                        palette.goldMid.opacity(0.30),
                        style: StrokeStyle(lineWidth: 1.0, lineCap: .round, dash: [2.2, 2.8])
                    )

                    // Elapsed champagne-amber vault arc
                    Path { p in
                        p.addArc(
                            center: center,
                            radius: radius,
                            startAngle: .degrees(180),
                            endAngle: .degrees(180 + 180 * clamped),
                            clockwise: false
                        )
                    }
                    .stroke(
                        LinearGradient(colors: [accentStart, accentEnd], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 1.85, lineCap: .round)
                    )

                    JadeInstrumentJewel(
                        tone: .amber,
                        palette: palette,
                        diameter: 5.8,
                        lit: true,
                        colletRing: true
                    )
                    .position(x: sunX, y: sunY)
                }
            }
            .frame(height: 32)

            HStack {
                Text(sunriseLabel)
                    .font(.system(size: 8.4, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.tertiaryInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(sunsetLabel)
                    .font(.system(size: 8.4, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.tertiaryInk)
                    .lineLimit(1)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 4. Machined Mercury Thermal Bar & Observatory Mist Shutter

struct WanxiangMercuryThermalBar: View {
    let low: Double
    let high: Double
    let height: CGFloat
    let palette: JadeInstrumentPalette

    var body: some View {
        let clampedLow = min(0.95, max(0.0, low))
        let clampedHigh = min(1.0, max(clampedLow + 0.08, high))
        GeometryReader { proxy in
            let totalWidth = max(12, proxy.size.width)
            let fillW = min(totalWidth, max(6, totalWidth * (clampedHigh - clampedLow)))
            let startX = min(clampedLow * totalWidth, max(0, totalWidth - fillW))
            ZStack(alignment: .leading) {
                Capsule(style: .circular)
                    .fill(palette.wellTop)
                    .overlay(Capsule(style: .circular).strokeBorder(palette.silkRule, lineWidth: 0.5))
                Capsule(style: .circular)
                    .fill(
                        LinearGradient(
                            colors: [palette.emeraldMid, palette.goldLight, palette.amberMid, palette.cinnabarMid],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: fillW)
                    .offset(x: startX)
            }
            .clipped()
        }
        .frame(height: height)
    }
}

/// Mechanical privacy deformation for Wanxiang Weather ("Deformation is State"): dual opposing observatory
/// dome plates etched with latitude/meridian celestial arcs lock behind a central brushed-gold mist seal.
struct WanxiangMistShutterView: View {
    let palette: JadeInstrumentPalette
    let cornerRadius: CGFloat
    let caption: String
    let showsOuterShell: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GeometryReader { proxy in
            let w = max(56, proxy.size.width)
            let h = max(56, proxy.size.height)
            let showCaption = h >= 92 && w >= 92
            let sealD = max(32, min(56, min(w, h) * 0.44))

            ZStack {
                if showsOuterShell {
                    if palette.isCeladon {
                        JadeInstrumentCeladonShell(shape: shape, palette: palette, brushedGoldOutline: true)
                    } else {
                        JadeInstrumentObsidianShell(palette: palette, cornerRadius: cornerRadius, showsCornerScrews: true)
                    }
                }

                // Engraved celestial meridian dome rings across the sealed shutter
                Canvas { ctx, sz in
                    let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                    let maxR = min(sz.width, sz.height) * 0.44
                    for factor in [0.62, 0.84, 1.0] {
                        let r = maxR * factor
                        ctx.stroke(
                            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                            with: .color(palette.goldMid.opacity(0.24)),
                            style: StrokeStyle(lineWidth: 0.65, dash: factor == 0.84 ? [2.4, 2.8] : [])
                        )
                    }
                    var eq = Path()
                    eq.move(to: CGPoint(x: 12, y: c.y))
                    eq.addLine(to: CGPoint(x: sz.width - 12, y: c.y))
                    ctx.stroke(
                        eq,
                        with: .linearGradient(
                            Gradient(colors: [palette.goldDeep.opacity(0.2), palette.goldCream.opacity(0.85), palette.goldDeep.opacity(0.2)]),
                            startPoint: CGPoint(x: 12, y: c.y),
                            endPoint: CGPoint(x: sz.width - 12, y: c.y)
                        ),
                        lineWidth: 1.25
                    )
                }
                .allowsHitTesting(false)

                VStack(spacing: showCaption ? 5 : 0) {
                    ZStack {
                        JadeInstrumentBezelRing(palette: palette, diameter: sealD, tickCount: 36)
                        JadeIcon(
                            name: .mistVeil,
                            size: max(12, sealD * 0.34),
                            style: .engraved,
                            monochromeColor: palette.isCeladon && !palette.isDark ? palette.warmGoldInk : palette.goldCream
                        )
                    }

                    if showCaption {
                        Text(caption)
                            .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                            .tracking(0.5)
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
}

// MARK: - 5. Engraved Geometric Weather Emblem (`JUI-07` / Zero SF Symbols / Strict 0 fps)

struct CelestialWeatherGlyphView: View {
    let condition: JadeWeatherCondition
    let size: CGFloat
    let accent: Color
    let cloudStroke: Color
    let cloudFill: Color

    var body: some View {
        ZStack {
            switch condition {
            case .clearDay:
                sunEmblem(scale: 1.0)
            case .clearNight:
                crescentMoonEmblem
            case .partlyCloudy:
                ZStack {
                    sunEmblem(scale: 0.62)
                        .offset(x: size * 0.18, y: -size * 0.14)
                    engravedCloud(scale: 0.82)
                        .offset(x: -size * 0.06, y: size * 0.12)
                }
            case .cloudy:
                ZStack {
                    engravedCloud(scale: 0.68)
                        .opacity(0.65)
                        .offset(x: size * 0.14, y: -size * 0.11)
                    engravedCloud(scale: 0.86)
                        .offset(x: -size * 0.06, y: size * 0.09)
                }
            case .fog:
                VStack(spacing: size * 0.08) {
                    engravedCloud(scale: 0.74)
                    VStack(spacing: size * 0.07) {
                        Capsule()
                            .fill(accent.opacity(0.84))
                            .frame(width: size * 0.72, height: max(1.2, size * 0.07))
                        Capsule()
                            .fill(cloudStroke.opacity(0.55))
                            .frame(width: size * 0.52, height: max(1.2, size * 0.07))
                    }
                }
            case .rain:
                VStack(spacing: size * 0.05) {
                    engravedCloud(scale: 0.82)
                    HStack(spacing: size * 0.14) {
                        ForEach(0..<3, id: \.self) { idx in
                            Capsule()
                                .fill(accent)
                                .frame(width: max(1.3, size * 0.075), height: max(3.2, size * 0.21))
                                .rotationEffect(.degrees(15))
                                .offset(y: idx == 1 ? size * 0.05 : 0)
                        }
                    }
                }
            case .snow:
                VStack(spacing: size * 0.06) {
                    engravedCloud(scale: 0.80)
                    HStack(spacing: size * 0.14) {
                        ForEach(0..<3, id: \.self) { idx in
                            Circle()
                                .fill(accent)
                                .frame(width: max(2.0, size * 0.12), height: max(2.0, size * 0.12))
                                .offset(y: idx == 1 ? size * 0.05 : 0)
                        }
                    }
                }
            case .thunderstorm:
                VStack(spacing: size * 0.02) {
                    engravedCloud(scale: 0.82)
                    LightningBoltShape()
                        .fill(accent)
                        .frame(width: size * 0.28, height: size * 0.34)
                }
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }

    private func sunEmblem(scale: CGFloat) -> some View {
        let s = size * scale
        return ZStack {
            ForEach(0..<8, id: \.self) { idx in
                Capsule()
                    .fill(accent.opacity(0.82))
                    .frame(width: max(1.1, s * 0.068), height: max(2.2, s * 0.155))
                    .offset(y: -s * 0.39)
                    .rotationEffect(.degrees(Double(idx) * 45))
            }
            Circle()
                .fill(accent)
                .frame(width: s * 0.44, height: s * 0.44)
        }
        .frame(width: s, height: s)
    }

    private var crescentMoonEmblem: some View {
        ZStack {
            CrescentMoonShape()
                .fill(accent.opacity(0.28))
                .overlay(
                    CrescentMoonShape()
                        .stroke(accent, lineWidth: max(1.1, size * 0.07))
                )
                .frame(width: size * 0.66, height: size * 0.66)

            Circle()
                .fill(accent)
                .frame(width: max(1.8, size * 0.11), height: max(1.8, size * 0.11))
                .offset(x: size * 0.27, y: -size * 0.24)
        }
    }

    private func engravedCloud(scale: CGFloat) -> some View {
        let w = size * scale
        let h = w * 0.60
        return CloudSilhouetteShape()
            .fill(cloudFill)
            .overlay(
                CloudSilhouetteShape()
                    .stroke(cloudStroke, style: StrokeStyle(lineWidth: max(1.0, size * 0.062), lineCap: .round, lineJoin: .round))
            )
            .frame(width: w, height: h)
    }
}

struct CloudSilhouetteShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        let baseY = rect.maxY - h * 0.08
        let leftX = rect.minX + w * 0.22
        let rightX = rect.maxX - w * 0.18
        p.move(to: CGPoint(x: leftX, y: baseY))
        p.addLine(to: CGPoint(x: rightX, y: baseY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - w * 0.15, y: rect.minY + h * 0.46),
            control: CGPoint(x: rect.maxX + w * 0.02, y: baseY - h * 0.02)
        )
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + w * 0.56, y: rect.minY + h * 0.24),
            control: CGPoint(x: rect.maxX - w * 0.20, y: rect.minY + h * 0.22)
        )
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + w * 0.22, y: rect.minY + h * 0.44),
            control: CGPoint(x: rect.minX + w * 0.34, y: rect.minY - h * 0.06)
        )
        p.addQuadCurve(
            to: CGPoint(x: leftX, y: baseY),
            control: CGPoint(x: rect.minX - w * 0.02, y: baseY - h * 0.02)
        )
        p.closeSubpath()
        return p
    }
}

struct CrescentMoonShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) * 0.48
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.addArc(
            center: center,
            radius: r,
            startAngle: .degrees(-52),
            endAngle: .degrees(142),
            clockwise: false
        )
        let innerCenter = CGPoint(x: center.x + r * 0.34, y: center.y - r * 0.22)
        path.addArc(
            center: innerCenter,
            radius: r * 0.82,
            startAngle: .degrees(126),
            endAngle: .degrees(-68),
            clockwise: true
        )
        path.closeSubpath()
        return path
    }
}

struct LightningBoltShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.58, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.minY + rect.height * 0.54))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.48, y: rect.minY + rect.height * 0.54))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.32, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.88, y: rect.minY + rect.height * 0.40))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.54, y: rect.minY + rect.height * 0.40))
        p.closeSubpath()
        return p
    }
}
