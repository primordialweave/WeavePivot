import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - GPU-Composited Atmospheric Sky Backdrop (Zero TimelineView / Zero Timer)

struct WeatherAtmosphericSkyView: View {
    let condition: JadeWeatherCondition
    let ambientRunning: Bool
    let reduceMotion: Bool
    let reduceTransparency: Bool
    let compact: Bool

    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.colorScheme) private var colorScheme
    @State private var driftPhase = false
    @State private var swayPhase = false
    @State private var fallPhase = false
    @State private var farFallPhase = false
    @State private var spinPhase = false
    @State private var shimmerPhase = false

    private var skyGradientColors: [Color] {
        if surfacePalette != .obsidianGold && colorScheme == .light {
            switch condition {
            case .clearDay:
                return [
                    Color(red: 0.825, green: 0.935, blue: 0.948),
                    Color(red: 0.885, green: 0.958, blue: 0.935),
                    Color(red: 0.938, green: 0.976, blue: 0.952)
                ]
            case .clearNight:
                return [
                    Color(red: 0.810, green: 0.875, blue: 0.938),
                    Color(red: 0.862, green: 0.916, blue: 0.942),
                    Color(red: 0.910, green: 0.952, blue: 0.948)
                ]
            case .partlyCloudy:
                return [
                    Color(red: 0.848, green: 0.928, blue: 0.934),
                    Color(red: 0.902, green: 0.955, blue: 0.942),
                    Color(red: 0.935, green: 0.968, blue: 0.956)
                ]
            case .cloudy, .fog:
                return [
                    Color(red: 0.862, green: 0.916, blue: 0.914),
                    Color(red: 0.905, green: 0.948, blue: 0.938),
                    Color(red: 0.936, green: 0.964, blue: 0.954)
                ]
            case .rain:
                return [
                    Color(red: 0.818, green: 0.896, blue: 0.928),
                    Color(red: 0.874, green: 0.934, blue: 0.944),
                    Color(red: 0.918, green: 0.956, blue: 0.952)
                ]
            case .snow:
                return [
                    Color(red: 0.865, green: 0.928, blue: 0.956),
                    Color(red: 0.918, green: 0.960, blue: 0.972),
                    Color(red: 0.950, green: 0.978, blue: 0.978)
                ]
            case .thunderstorm:
                return [
                    Color(red: 0.822, green: 0.868, blue: 0.920),
                    Color(red: 0.876, green: 0.912, blue: 0.936),
                    Color(red: 0.915, green: 0.946, blue: 0.946)
                ]
            }
        }
        switch condition {
        case .clearDay:
            return [
                Color(red: 0.068, green: 0.168, blue: 0.255),
                Color(red: 0.118, green: 0.258, blue: 0.322),
                Color(red: 0.152, green: 0.242, blue: 0.228)
            ]
        case .clearNight:
            return [
                Color(red: 0.028, green: 0.044, blue: 0.102),
                Color(red: 0.056, green: 0.092, blue: 0.178),
                Color(red: 0.068, green: 0.126, blue: 0.175)
            ]
        case .partlyCloudy:
            return [
                Color(red: 0.084, green: 0.168, blue: 0.226),
                Color(red: 0.126, green: 0.224, blue: 0.268),
                Color(red: 0.102, green: 0.158, blue: 0.180)
            ]
        case .cloudy:
            return [
                Color(red: 0.085, green: 0.122, blue: 0.152),
                Color(red: 0.128, green: 0.176, blue: 0.205),
                Color(red: 0.094, green: 0.132, blue: 0.152)
            ]
        case .fog:
            return [
                Color(red: 0.076, green: 0.138, blue: 0.150),
                Color(red: 0.128, green: 0.214, blue: 0.218),
                Color(red: 0.095, green: 0.156, blue: 0.164)
            ]
        case .rain:
            return [
                Color(red: 0.048, green: 0.098, blue: 0.155),
                Color(red: 0.082, green: 0.152, blue: 0.212),
                Color(red: 0.062, green: 0.118, blue: 0.158)
            ]
        case .snow:
            return [
                Color(red: 0.078, green: 0.145, blue: 0.205),
                Color(red: 0.132, green: 0.212, blue: 0.278),
                Color(red: 0.108, green: 0.172, blue: 0.222)
            ]
        case .thunderstorm:
            return [
                Color(red: 0.046, green: 0.056, blue: 0.126),
                Color(red: 0.092, green: 0.098, blue: 0.198),
                Color(red: 0.064, green: 0.078, blue: 0.132)
            ]
        }
    }

    private struct SkyAnimationKey: Equatable {
        let condition: JadeWeatherCondition
        let active: Bool
    }

    private var shouldAnimateEffects: Bool {
        ambientRunning && !reduceMotion && !reduceTransparency
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: skyGradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if !reduceTransparency {
                atmosphericEffectsLayer
                    .allowsHitTesting(false)
            }

            // Subtle lower vignette to guarantee crisp WCAG ink contrast on telemetry rows.
            LinearGradient(
                colors: surfacePalette != .obsidianGold && colorScheme == .light
                    ? [Color.clear, JadePalette.celadonMist.opacity(0.32)]
                    : [Color.clear, Color.black.opacity(0.28)],
                startPoint: .center,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .clipped()
        .task(id: SkyAnimationKey(condition: condition, active: shouldAnimateEffects)) {
            resetAnimationPhases()
            guard shouldAnimateEffects else { return }
            await Task.yield()
            guard !Task.isCancelled, shouldAnimateEffects else { return }
            startConditionAnimationLoops()
        }
    }

    private func resetAnimationPhases() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            driftPhase = false
            swayPhase = false
            fallPhase = false
            farFallPhase = false
            spinPhase = false
            shimmerPhase = false
        }
    }

    private func startConditionAnimationLoops() {
        guard shouldAnimateEffects else { return }

        withAnimation(.easeInOut(duration: 7.2).repeatForever(autoreverses: true)) {
            driftPhase = true
        }
        withAnimation(.easeInOut(duration: 4.4).repeatForever(autoreverses: true)) {
            swayPhase = true
        }

        switch condition {
        case .clearDay, .partlyCloudy:
            withAnimation(.linear(duration: 28.0).repeatForever(autoreverses: false)) {
                spinPhase = true
            }
            withAnimation(.easeInOut(duration: 3.1).repeatForever(autoreverses: true)) {
                shimmerPhase = true
            }

        case .clearNight:
            withAnimation(.linear(duration: 4.8).repeatForever(autoreverses: false)) {
                fallPhase = true
            }
            withAnimation(.easeInOut(duration: 3.1).repeatForever(autoreverses: true)) {
                shimmerPhase = true
            }

        case .cloudy, .fog:
            withAnimation(.easeInOut(duration: 3.1).repeatForever(autoreverses: true)) {
                shimmerPhase = true
            }

        case .rain:
            withAnimation(.linear(duration: 0.96).repeatForever(autoreverses: false)) {
                fallPhase = true
            }
            withAnimation(.linear(duration: 1.55).repeatForever(autoreverses: false)) {
                farFallPhase = true
            }
            withAnimation(.easeInOut(duration: 3.1).repeatForever(autoreverses: true)) {
                shimmerPhase = true
            }

        case .snow:
            withAnimation(.linear(duration: 5.2).repeatForever(autoreverses: false)) {
                fallPhase = true
            }
            withAnimation(.linear(duration: 8.2).repeatForever(autoreverses: false)) {
                farFallPhase = true
            }

        case .thunderstorm:
            withAnimation(.linear(duration: 0.72).repeatForever(autoreverses: false)) {
                fallPhase = true
            }
            withAnimation(.linear(duration: 1.15).repeatForever(autoreverses: false)) {
                farFallPhase = true
            }
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                shimmerPhase = true
            }
        }
    }

    @ViewBuilder
    private var atmosphericEffectsLayer: some View {
        switch condition {
        case .clearDay:
            clearDayAura
        case .clearNight:
            clearNightStarfield
        case .partlyCloudy:
            ZStack {
                clearDayAura.opacity(0.68)
                driftingClouds(opacity: 0.26, tint: Color(red: 0.88, green: 0.95, blue: 0.94))
            }
        case .cloudy:
            ZStack {
                driftingClouds(opacity: 0.32, tint: Color(red: 0.78, green: 0.87, blue: 0.90))
                mistRibbonsLayer(count: 2, maxOpacity: 0.14)
            }
        case .fog:
            mistRibbonsLayer(count: 4, maxOpacity: 0.28)
        case .rain:
            ZStack {
                driftingClouds(opacity: 0.20, tint: Color(red: 0.62, green: 0.80, blue: 0.90))
                parallaxRainCurtains(nearCount: compact ? 10 : 18, farCount: compact ? 7 : 13, storm: false)
                rainHorizonMist
            }
        case .snow:
            ZStack {
                driftingClouds(opacity: 0.16, tint: Color(red: 0.88, green: 0.94, blue: 0.99))
                parallaxSnowCurtains(nearCount: compact ? 9 : 16, farCount: compact ? 8 : 14)
            }
        case .thunderstorm:
            ZStack {
                driftingClouds(opacity: 0.28, tint: Color(red: 0.56, green: 0.60, blue: 0.84))
                parallaxRainCurtains(nearCount: compact ? 12 : 20, farCount: compact ? 8 : 14, storm: true)
                thunderstormLightningLayer
                rainHorizonMist
            }
        }
    }

    // MARK: - Clear Day (Rotating Volumetric Sunbeams + Solar Corona + Jade Bokeh)

    private var clearDayAura: some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            let sunCenter = CGPoint(x: w * 0.84, y: h * 0.16)
            let raySpan = max(w, h) * (compact ? 0.85 : 0.95)

            ZStack {
                // Rotating volumetric champagne-gold sunbeams
                ZStack {
                    ForEach(0..<8, id: \.self) { idx in
                        Capsule(style: .circular)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.99, green: 0.89, blue: 0.60).opacity(shimmerPhase ? 0.20 : 0.11),
                                        Color.clear
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: compact ? 10 : 18, height: raySpan * 0.65)
                            .blur(radius: compact ? 5 : 9)
                            .offset(y: raySpan * 0.34)
                            .rotationEffect(.degrees(Double(idx) * 45))
                    }
                }
                .rotationEffect(.degrees(spinPhase ? 360 : 0))
                .position(sunCenter)

                // Breathing solar corona halo
                RadialGradient(
                    colors: [
                        Color(red: 1.00, green: 0.91, blue: 0.66).opacity(shimmerPhase ? 0.54 : 0.34),
                        Color(red: 0.94, green: 0.76, blue: 0.44).opacity(shimmerPhase ? 0.22 : 0.13),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.84, y: 0.16),
                    startRadius: 3,
                    endRadius: compact ? 96 : 190
                )
                .scaleEffect(shimmerPhase ? 1.08 : 0.96, anchor: .topTrailing)

                // Floating celadon-jade atmospheric bokeh motes
                Circle()
                    .fill(Color(red: 0.39, green: 0.78, blue: 0.68).opacity(0.16))
                    .frame(width: compact ? 92 : 175, height: compact ? 92 : 175)
                    .blur(radius: compact ? 18 : 32)
                    .position(
                        x: w * 0.22 + (driftPhase ? 26 : -18),
                        y: h * 0.74 + (swayPhase ? -12 : 10)
                    )

                Circle()
                    .fill(Color(red: 0.96, green: 0.84, blue: 0.55).opacity(0.12))
                    .frame(width: compact ? 54 : 110, height: compact ? 54 : 110)
                    .blur(radius: compact ? 12 : 22)
                    .position(
                        x: w * 0.56 + (swayPhase ? -18 : 22),
                        y: h * 0.34 + (driftPhase ? 12 : -10)
                    )
            }
        }
    }

    // MARK: - Clear Night (Multi-Tier Twinkling Starfield + Moonlight Halo + Shooting Star)

    private var clearNightStarfield: some View {
        GeometryReader { proxy in
            let w = max(60, proxy.size.width)
            let h = max(60, proxy.size.height)
            let stars: [(CGFloat, CGFloat, CGFloat, Int)] = [
                (0.10, 0.16, 2.3, 0), (0.20, 0.36, 1.5, 1),
                (0.31, 0.14, 2.5, 2), (0.42, 0.28, 1.6, 0),
                (0.53, 0.12, 2.1, 1), (0.64, 0.25, 1.8, 2),
                (0.75, 0.15, 2.4, 0), (0.88, 0.32, 1.7, 1),
                (0.16, 0.56, 1.5, 2), (0.37, 0.48, 1.9, 1),
                (0.58, 0.44, 1.6, 0), (0.79, 0.50, 2.0, 2),
                (0.26, 0.22, 1.4, 0), (0.69, 0.38, 1.5, 1)
            ]
            ZStack {
                // Soft silver-jade lunar aura
                RadialGradient(
                    colors: [
                        Color(red: 0.74, green: 0.86, blue: 0.98).opacity(shimmerPhase ? 0.30 : 0.17),
                        Color(red: 0.40, green: 0.65, blue: 0.78).opacity(0.08),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.86, y: 0.16),
                    startRadius: 3,
                    endRadius: compact ? 82 : 165
                )

                // Deep indigo-celadon aurora ribbon
                Capsule(style: .circular)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.clear,
                                Color(red: 0.36, green: 0.76, blue: 0.68).opacity(swayPhase ? 0.16 : 0.08),
                                Color(red: 0.52, green: 0.64, blue: 0.92).opacity(0.12),
                                Color.clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: w * 0.96, height: max(18, h * 0.22))
                    .blur(radius: compact ? 14 : 24)
                    .rotationEffect(.degrees(-8))
                    .position(
                        x: w * 0.48 + (driftPhase ? 24 : -24),
                        y: h * 0.26 + (swayPhase ? -6 : 6)
                    )

                // Three-group staggered twinkling stars
                ForEach(Array(stars.enumerated()), id: \.offset) { _, star in
                    let isBright: Bool = switch star.3 {
                    case 0: shimmerPhase
                    case 1: swayPhase
                    default: !shimmerPhase
                    }
                    Circle()
                        .fill(Color(red: 0.96, green: 0.94, blue: 0.86))
                        .frame(width: star.2, height: star.2)
                        .opacity(isBright ? 0.95 : 0.22)
                        .scaleEffect(isBright ? 1.24 : 0.74)
                        .position(x: w * star.0, y: h * star.1)
                }

                // Periodic diagonal meteor gliding across upper sky
                if !reduceMotion {
                    Capsule(style: .circular)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.clear,
                                    Color(red: 0.96, green: 0.94, blue: 0.82).opacity(0.75),
                                    Color.white.opacity(0.95)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: compact ? 28 : 48, height: 1.5)
                        .rotationEffect(.degrees(24))
                        .opacity(fallPhase ? 0.0 : 0.85)
                        .position(
                            x: fallPhase ? w * 1.15 : -w * 0.15,
                            y: fallPhase ? h * 0.52 : h * 0.08
                        )
                }
            }
        }
    }

    // MARK: - Parallax Multi-Strata Drifting Clouds

    private func driftingClouds(opacity: Double, tint: Color) -> some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            ZStack {
                // Upper bright ridge cloud
                Capsule(style: .circular)
                    .fill(tint.opacity(opacity))
                    .frame(width: w * 0.62, height: max(22, h * 0.25))
                    .blur(radius: compact ? 10 : 18)
                    .position(
                        x: w * 0.52 + (driftPhase ? w * 0.20 : -w * 0.14),
                        y: h * 0.16 + (swayPhase ? -4 : 4)
                    )

                // Mid celadon-slate canopy moving in counter-phase
                Capsule(style: .circular)
                    .fill(tint.opacity(opacity * 0.82))
                    .frame(width: w * 0.52, height: max(18, h * 0.21))
                    .blur(radius: compact ? 9 : 15)
                    .position(
                        x: w * 0.36 + (driftPhase ? -w * 0.18 : w * 0.16),
                        y: h * 0.34 + (swayPhase ? 5 : -5)
                    )

                // Soft lower silver-lining cloud veil
                Capsule(style: .circular)
                    .fill(tint.opacity(opacity * 0.55))
                    .frame(width: w * 0.72, height: max(16, h * 0.17))
                    .blur(radius: compact ? 12 : 20)
                    .position(
                        x: w * 0.64 + (swayPhase ? -w * 0.12 : w * 0.12),
                        y: h * 0.52
                    )
            }
        }
    }

    // MARK: - Layered Celadon Mist Ribbons (Fog / Cloudy)

    private func mistRibbonsLayer(count: Int, maxOpacity: Double) -> some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            ZStack {
                ForEach(0..<count, id: \.self) { idx in
                    let frac = CGFloat(idx + 1) / CGFloat(count + 1)
                    let dir: CGFloat = idx.isMultiple(of: 2) ? 1 : -1
                    let useDrift = idx.isMultiple(of: 2)
                    let active = useDrift ? driftPhase : swayPhase
                    let travel = compact ? 16.0 : 30.0
                    Capsule(style: .circular)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.clear,
                                    Color(red: 0.74, green: 0.92, blue: 0.89).opacity(maxOpacity - Double(idx) * 0.03),
                                    Color(red: 0.86, green: 0.96, blue: 0.94).opacity((maxOpacity - Double(idx) * 0.03) * 0.85),
                                    Color.clear
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: w * 1.05, height: max(14, h * 0.18))
                        .blur(radius: compact ? 8 : 13)
                        .opacity(shimmerPhase == idx.isMultiple(of: 2) ? 1.0 : 0.72)
                        .position(
                            x: w * 0.5 + (active ? dir * travel : -dir * travel),
                            y: h * frac
                        )
                }
            }
        }
    }

    // MARK: - Seamless Dual-Band Parallax Slanted Rain Curtains

    private func parallaxRainCurtains(nearCount: Int, farCount: Int, storm: Bool) -> some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            let bandW = w * 1.42
            let bandH = h * 1.42
            let slant: Double = storm ? 18 : 13

            ZStack {
                // Far depth rain curtain (slower, finer)
                dualBandScrollingCurtain(bandW: bandW, bandH: bandH, phase: farFallPhase, swayOffset: 0) {
                    rainBand(count: farCount, width: bandW, height: bandH, streakHeight: compact ? 11 : 15, streakWidth: 0.95, maxOpacity: storm ? 0.34 : 0.28, seedShift: 19)
                }
                .rotationEffect(.degrees(slant))

                // Near crisp rain curtain (faster, brighter)
                dualBandScrollingCurtain(bandW: bandW, bandH: bandH, phase: fallPhase, swayOffset: 0) {
                    rainBand(count: nearCount, width: bandW, height: bandH, streakHeight: compact ? 16 : 24, streakWidth: 1.4, maxOpacity: storm ? 0.68 : 0.56, seedShift: 53)
                }
                .rotationEffect(.degrees(slant))
            }
            .frame(width: w, height: h)
        }
    }

    private func rainBand(
        count: Int,
        width: CGFloat,
        height: CGFloat,
        streakHeight: CGFloat,
        streakWidth: CGFloat,
        maxOpacity: Double,
        seedShift: Int
    ) -> some View {
        ZStack {
            ForEach(0..<count, id: \.self) { idx in
                let xFrac = (CGFloat(idx) + 0.5) / CGFloat(count)
                let jitter = CGFloat(((idx * 29 + seedShift) % 17) - 8) / 140.0
                let yFrac = CGFloat((idx * 41 + seedShift * 7) % 100) / 100.0
                Capsule(style: .circular)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.clear,
                                Color(red: 0.64, green: 0.87, blue: 0.98).opacity(idx.isMultiple(of: 2) ? maxOpacity : maxOpacity * 0.62)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: streakWidth, height: streakHeight)
                    .position(
                        x: width * min(0.98, max(0.02, xFrac + jitter)),
                        y: height * yFrac
                    )
            }
        }
        .frame(width: width, height: height)
    }

    private var rainHorizonMist: some View {
        VStack {
            Spacer(minLength: 0)
            LinearGradient(
                colors: [
                    Color.clear,
                    Color(red: 0.52, green: 0.80, blue: 0.92).opacity(shimmerPhase ? 0.16 : 0.08)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: compact ? 22 : 38)
        }
    }

    // MARK: - Seamless Dual-Band Parallax Drifting Snow Curtains

    private func parallaxSnowCurtains(nearCount: Int, farCount: Int) -> some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            let bandW = w + 36
            let bandH = max(72, h)

            ZStack {
                // Far soft snow dust
                dualBandScrollingCurtain(
                    bandW: bandW,
                    bandH: bandH,
                    phase: farFallPhase,
                    swayOffset: reduceMotion ? 0 : (swayPhase ? -9 : 9)
                ) {
                    snowBand(count: farCount, width: bandW, height: bandH, minSize: 1.8, maxSize: 2.8, maxOpacity: 0.52, seedShift: 13)
                }

                // Near luminous snowflakes
                dualBandScrollingCurtain(
                    bandW: bandW,
                    bandH: bandH,
                    phase: fallPhase,
                    swayOffset: reduceMotion ? 0 : (swayPhase ? 12 : -12)
                ) {
                    snowBand(count: nearCount, width: bandW, height: bandH, minSize: 2.8, maxSize: 4.8, maxOpacity: 0.88, seedShift: 47)
                }
            }
            .frame(width: w, height: h)
        }
    }

    private func snowBand(
        count: Int,
        width: CGFloat,
        height: CGFloat,
        minSize: CGFloat,
        maxSize: CGFloat,
        maxOpacity: Double,
        seedShift: Int
    ) -> some View {
        ZStack {
            ForEach(0..<count, id: \.self) { idx in
                let xFrac = (CGFloat(idx) + 0.5) / CGFloat(count)
                let yFrac = CGFloat((idx * 37 + seedShift * 5) % 100) / 100.0
                let sizeRatio = CGFloat((idx * 19 + seedShift) % 10) / 9.0
                let flakeSize = minSize + (maxSize - minSize) * sizeRatio
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white.opacity(maxOpacity),
                                Color(red: 0.82, green: 0.93, blue: 1.0).opacity(maxOpacity * 0.25)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: flakeSize * 0.65
                        )
                    )
                    .frame(width: flakeSize, height: flakeSize)
                    .position(x: width * xFrac, y: height * yFrac)
            }
        }
        .frame(width: width, height: height)
    }

    /// Seamless infinite vertical scroll: stacks two identical particle bands at `-bandH` and `0`
    /// and translates both downward by `+bandH` so loop-wrap positions are pixel-identical (zero pop).
    private func dualBandScrollingCurtain<Content: View>(
        bandW: CGFloat,
        bandH: CGFloat,
        phase: Bool,
        swayOffset: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let travelY: CGFloat = reduceMotion ? 0 : (phase ? bandH : 0)
        return ZStack {
            content()
                .offset(y: -bandH)
            content()
        }
        .frame(width: bandW, height: bandH)
        .offset(x: swayOffset, y: travelY)
    }

    // MARK: - Thunderstorm Forked Lightning + Cloud Illumination

    private var thunderstormLightningLayer: some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            ZStack {
                // Atmospheric cloud flash illumination
                RadialGradient(
                    colors: [
                        Color(red: 0.99, green: 0.90, blue: 0.64).opacity(shimmerPhase ? 0.34 : 0.02),
                        Color(red: 0.68, green: 0.74, blue: 0.98).opacity(shimmerPhase ? 0.16 : 0.0),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.74, y: 0.18),
                    startRadius: 4,
                    endRadius: compact ? 86 : 175
                )

                // Forked atmospheric sky bolt
                ForkedSkyLightningShape()
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.95),
                                Color(red: 0.99, green: 0.88, blue: 0.56).opacity(0.85),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        style: StrokeStyle(lineWidth: compact ? 1.4 : 1.9, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: compact ? 28 : 54, height: compact ? 52 : 108)
                    .blur(radius: 0.4)
                    .opacity(shimmerPhase ? 0.88 : 0.0)
                    .position(x: w * 0.74, y: h * 0.30)
            }
        }
    }
}

// MARK: - Bespoke Pure-SwiftUI Animated Weather Emblem (`JUI-07` / Zero SF Symbols)

struct WeatherGlyphView: View {
    let condition: JadeWeatherCondition
    let size: CGFloat
    let ambientRunning: Bool
    let reduceMotion: Bool

    @State private var spinning = false
    @State private var pulse = false
    @State private var dropCycle = false

    private var sunGold: Color { Color(red: 0.972, green: 0.816, blue: 0.455) }
    private var sunCore: Color { Color(red: 0.996, green: 0.918, blue: 0.690) }
    private var cloudTop: Color { Color(red: 0.925, green: 0.955, blue: 0.950) }
    private var cloudBase: Color { Color(red: 0.675, green: 0.785, blue: 0.805) }
    private var rainCyan: Color { Color(red: 0.485, green: 0.825, blue: 0.960) }
    private var moonSilver: Color { Color(red: 0.935, green: 0.915, blue: 0.815) }

    private var animated: Bool { ambientRunning && !reduceMotion }

    var body: some View {
        ZStack {
            switch condition {
            case .clearDay:
                sunEmblem(scale: 1.0)
            case .clearNight:
                crescentMoonEmblem
            case .partlyCloudy:
                ZStack {
                    sunEmblem(scale: 0.66)
                        .offset(x: size * 0.16, y: -size * 0.14)
                    cloudSilhouette(scale: 0.84)
                        .offset(x: -size * 0.06 + (pulse ? size * 0.04 : -size * 0.03), y: size * 0.12)
                }
            case .cloudy:
                ZStack {
                    cloudSilhouette(scale: 0.72)
                        .opacity(0.68)
                        .offset(x: size * 0.14 + (pulse ? -size * 0.05 : size * 0.04), y: -size * 0.10)
                    cloudSilhouette(scale: 0.88)
                        .offset(x: -size * 0.06 + (pulse ? size * 0.04 : -size * 0.04), y: size * 0.08)
                }
            case .fog:
                VStack(spacing: size * 0.08) {
                    cloudSilhouette(scale: 0.76)
                        .offset(x: pulse ? size * 0.03 : -size * 0.03)
                    VStack(spacing: size * 0.07) {
                        Capsule()
                            .fill(cloudTop.opacity(0.78))
                            .frame(width: size * 0.76, height: max(1.4, size * 0.075))
                            .offset(x: pulse ? -size * 0.06 : size * 0.06)
                        Capsule()
                            .fill(cloudBase.opacity(0.64))
                            .frame(width: size * 0.56, height: max(1.4, size * 0.075))
                            .offset(x: pulse ? size * 0.07 : -size * 0.07)
                    }
                }
            case .rain:
                VStack(spacing: size * 0.04) {
                    cloudSilhouette(scale: 0.84)
                        .offset(y: pulse ? -size * 0.025 : size * 0.015)
                    HStack(spacing: size * 0.13) {
                        ForEach(0..<3, id: \.self) { idx in
                            let travel = size * 0.20
                            let phaseY: CGFloat = animated
                                ? (dropCycle ? travel : -travel * 0.45)
                                : (idx == 1 ? size * 0.05 : 0)
                            Capsule()
                                .fill(rainCyan)
                                .frame(width: max(1.5, size * 0.08), height: max(3.5, size * 0.21))
                                .rotationEffect(.degrees(15))
                                .offset(y: phaseY + (idx == 1 ? size * 0.04 : 0))
                                .opacity(animated ? (dropCycle ? 0.25 : 0.96) : 0.92)
                        }
                    }
                    .frame(height: size * 0.30)
                    .clipped()
                }
            case .snow:
                VStack(spacing: size * 0.05) {
                    cloudSilhouette(scale: 0.82)
                        .offset(y: pulse ? -size * 0.02 : size * 0.02)
                    HStack(spacing: size * 0.14) {
                        ForEach(0..<3, id: \.self) { idx in
                            let dir: CGFloat = idx.isMultiple(of: 2) ? 1 : -1
                            Circle()
                                .fill(Color.white.opacity(0.94))
                                .frame(width: max(2.2, size * 0.13), height: max(2.2, size * 0.13))
                                .offset(
                                    x: animated ? (pulse ? dir * size * 0.04 : -dir * size * 0.04) : 0,
                                    y: animated ? (dropCycle ? size * 0.14 : -size * 0.08) : (idx == 1 ? size * 0.06 : 0)
                                )
                                .opacity(animated ? (dropCycle ? 0.35 : 0.98) : 0.92)
                        }
                    }
                    .frame(height: size * 0.30)
                    .clipped()
                }
            case .thunderstorm:
                VStack(spacing: size * 0.02) {
                    cloudSilhouette(scale: 0.84)
                        .offset(y: pulse ? -size * 0.02 : size * 0.02)
                    ZStack {
                        LightningBoltShape()
                            .fill(sunCore.opacity(pulse ? 0.55 : 0.08))
                            .frame(width: size * 0.34, height: size * 0.38)
                            .blur(radius: 2.5)
                        LightningBoltShape()
                            .fill(pulse ? sunCore : sunGold)
                            .frame(width: size * 0.30, height: size * 0.34)
                            .scaleEffect(pulse ? 1.09 : 0.94)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .task(id: GlyphAnimationKey(condition: condition, animated: animated)) {
            resetAnimations()
            guard animated else { return }
            await Task.yield()
            guard !Task.isCancelled, animated else { return }
            syncAnimations()
        }
    }

    private struct GlyphAnimationKey: Equatable {
        let condition: JadeWeatherCondition
        let animated: Bool
    }

    private func resetAnimations() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            spinning = false
            pulse = false
            dropCycle = false
        }
    }

    private func syncAnimations() {
        guard animated else { return }
        if condition == .clearDay || condition == .partlyCloudy {
            withAnimation(.linear(duration: 22).repeatForever(autoreverses: false)) {
                spinning = true
            }
        }
        withAnimation(.easeInOut(duration: condition == .thunderstorm ? 1.35 : 2.6).repeatForever(autoreverses: true)) {
            pulse = true
        }
        if condition == .rain || condition == .snow {
            withAnimation(.linear(duration: condition == .rain ? 0.82 : 1.75).repeatForever(autoreverses: false)) {
                dropCycle = true
            }
        }
    }

    private func sunEmblem(scale: CGFloat) -> some View {
        let s = size * scale
        return ZStack {
            Circle()
                .fill(sunGold.opacity(pulse ? 0.30 : 0.14))
                .frame(width: s * 0.86, height: s * 0.86)
                .blur(radius: max(2, s * 0.10))
                .scaleEffect(pulse ? 1.08 : 0.94)

            ZStack {
                ForEach(0..<8, id: \.self) { idx in
                    Capsule()
                        .fill(sunGold.opacity(0.86))
                        .frame(width: max(1.2, s * 0.075), height: max(2.4, s * 0.17))
                        .offset(y: -s * 0.39)
                        .rotationEffect(.degrees(Double(idx) * 45))
                }
            }
            .rotationEffect(.degrees(spinning ? 360 : 0))

            Circle()
                .fill(
                    RadialGradient(
                        colors: [sunCore, sunGold],
                        center: .topLeading,
                        startRadius: 1,
                        endRadius: s * 0.34
                    )
                )
                .frame(width: s * 0.48, height: s * 0.48)
                .scaleEffect(pulse ? 1.04 : 0.97)
        }
        .frame(width: s, height: s)
    }

    private var crescentMoonEmblem: some View {
        ZStack {
            CrescentMoonShape()
                .fill(
                    LinearGradient(
                        colors: [moonSilver, Color(red: 0.78, green: 0.82, blue: 0.90)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size * 0.68, height: size * 0.68)
                .rotationEffect(.degrees(pulse ? 5 : -4))

            Circle()
                .fill(sunCore.opacity(pulse ? 0.98 : 0.35))
                .frame(width: max(2, size * 0.12), height: max(2, size * 0.12))
                .scaleEffect(pulse ? 1.25 : 0.78)
                .offset(x: size * 0.28, y: -size * 0.24)
        }
    }

    private func cloudSilhouette(scale: CGFloat) -> some View {
        let w = size * scale
        let h = w * 0.62
        return ZStack(alignment: .bottom) {
            Circle()
                .fill(cloudTop)
                .frame(width: w * 0.44, height: w * 0.44)
                .offset(x: -w * 0.12, y: -h * 0.16)
            Circle()
                .fill(cloudTop.opacity(0.94))
                .frame(width: w * 0.34, height: w * 0.34)
                .offset(x: w * 0.16, y: -h * 0.10)
            Capsule(style: .circular)
                .fill(
                    LinearGradient(
                        colors: [cloudTop, cloudBase],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: w * 0.86, height: h * 0.56)
        }
        .frame(width: w, height: h)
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

struct ForkedSkyLightningShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        // Main jagged sky bolt
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.56, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.minY + rect.height * 0.28))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.54, y: rect.minY + rect.height * 0.46))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.28, y: rect.minY + rect.height * 0.78))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.40, y: rect.maxY))
        // Secondary side fork
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.54, y: rect.minY + rect.height * 0.46))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.76, y: rect.minY + rect.height * 0.68))
        return p
    }
}

// MARK: - Sculptural Sunrise -> Sunset Solar Arc

struct SolarArcProgressView: View {
    let progress: Double
    let sunriseLabel: String
    let sunsetLabel: String
    let champagne: Color
    let amber: Color
    let ink: Color
    let ambientRunning: Bool
    let reduceMotion: Bool

    @State private var glowPulse = false

    var body: some View {
        let clamped = min(1.0, max(0.0, progress))
        VStack(spacing: 3) {
            GeometryReader { proxy in
                let w = max(40, proxy.size.width)
                let h = max(20, proxy.size.height)
                let radius = min(w * 0.44, h * 0.86)
                let center = CGPoint(x: w * 0.5, y: h - 3)
                let angle = Double.pi * (1.0 - clamped)
                let sunX = center.x + CGFloat(cos(angle)) * radius
                let sunY = center.y - CGFloat(sin(angle)) * radius

                ZStack {
                    // Horizon line
                    Path { p in
                        p.move(to: CGPoint(x: center.x - radius - 4, y: center.y))
                        p.addLine(to: CGPoint(x: center.x + radius + 4, y: center.y))
                    }
                    .stroke(Color.white.opacity(0.18), lineWidth: 0.7)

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
                        Color.white.opacity(0.22),
                        style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [2.5, 3])
                    )

                    // Elapsed champagne-amber arc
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
                        LinearGradient(colors: [champagne, amber], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                    )

                    // Breathing solar bead halo
                    Circle()
                        .fill(amber.opacity(glowPulse ? 0.44 : 0.22))
                        .frame(width: 12, height: 12)
                        .scaleEffect(glowPulse ? 1.22 : 0.90)
                        .position(x: sunX, y: sunY)
                    Circle()
                        .fill(champagne)
                        .frame(width: 5.5, height: 5.5)
                        .position(x: sunX, y: sunY)
                }
            }
            .frame(height: 34)

            HStack {
                Text(sunriseLabel)
                    .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(ink)
                Spacer(minLength: 4)
                Text(sunsetLabel)
                    .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(ink)
            }
        }
        .onAppear { syncGlow() }
        .onChange(of: ambientRunning) { _, _ in syncGlow() }
    }

    private func syncGlow() {
        guard ambientRunning && !reduceMotion else {
            glowPulse = false
            return
        }
        withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
            glowPulse = true
        }
    }
}
