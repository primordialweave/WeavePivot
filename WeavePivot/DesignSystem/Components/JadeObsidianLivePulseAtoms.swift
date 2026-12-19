import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Shared Obsidian Gold (`鎏金墨玉`) palette aliases for 知微 (`JadeObsidianLivePulseDeckView`),
/// backed directly by the unified DesignSystem `JadeObsidianPalette` single source of truth.
enum ZhiweiObsidianPalette {
    static var champagneBright: Color { JadeObsidianPalette.champagneBright }
    static var champagne: Color { JadeObsidianPalette.champagne }
    static var burnishedGold: Color { JadeObsidianPalette.burnishedGold }
    static var primaryInk: Color { JadeObsidianPalette.primaryInk }
    static var secondaryInk: Color { JadeObsidianPalette.secondaryInk }
    static var tertiaryInk: Color { JadeObsidianPalette.tertiaryInk }
    static var emeraldGlow: Color { JadeObsidianPalette.emeraldGlow }
    static var amberGlow: Color { JadeObsidianPalette.amberGlow }
    static var cinnabarGlow: Color { JadeObsidianPalette.cinnabar }
    static var skyGlow: Color { JadeObsidianPalette.blueWater }
    static var lavenderGlow: Color { JadeObsidianPalette.lavenderGlow }
    static var obsidianGlyph: Color { JadeObsidianPalette.obsidianGlyph }
}

private struct ZhiweiAdaptiveWellModifier: ViewModifier {
    let cornerRadius: CGFloat
    let accentGlow: Color?

    @Environment(\.jadeSurfacePalette) private var surfacePalette

    func body(content: Content) -> some View {
        if surfacePalette == .obsidianGold {
            content.jadeObsidianWell(radius: cornerRadius, tint: accentGlow, highlighted: accentGlow != nil)
        } else {
            content.jadeSurface(.inset, radius: cornerRadius, selected: accentGlow != nil)
        }
    }
}

extension View {
    func zhiweiWell(
        cornerRadius: CGFloat = 12,
        accentGlow: Color? = nil,
        reduceTransparency: Bool = false
    ) -> some View {
        modifier(ZhiweiAdaptiveWellModifier(cornerRadius: cornerRadius, accentGlow: accentGlow))
    }
}

/// Precision dual-palette horology chronometer ring (`Canvas(rendersAsynchronously: false)` per `MOT-01`).
/// Scales cleanly from `36 pt` Bento complication rings up to the `114 pt` dedicated compartment centerpiece.
struct ZhiweiChronometerDialView: View {
    let progress: Double
    let isRunning: Bool
    let isBreakPhase: Bool
    let isFocusQuietActive: Bool
    let diameter: CGFloat
    let tickCount: Int
    let reduceMotion: Bool

    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    private var deckPalette: JadeDeckPalette {
        JadeDeckPalette.resolve(surfacePalette: surfacePalette, colorScheme: colorScheme, accentMaterial: accentMaterial)
    }

    private var activeTint: Color {
        if isBreakPhase { return deckPalette.emeraldGlow }
        if isFocusQuietActive { return deckPalette.lavenderGlow }
        return deckPalette.accentBright
    }

    private var secondaryTint: Color {
        if isBreakPhase { return deckPalette.emeraldGlow.opacity(0.65) }
        if isFocusQuietActive { return deckPalette.lavenderGlow.opacity(0.68) }
        return deckPalette.burnishedAccent
    }

    var body: some View {
        let clamped = min(1.0, max(0.0, progress))
        Canvas(rendersAsynchronously: false) { ctx, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let radius = min(size.width, size.height) * 0.5
            let ringWidth: CGFloat = max(2.6, min(5.0, diameter * 0.048))
            let ringRadius = radius - ringWidth * 0.5 - (tickCount > 0 ? max(3.5, diameter * 0.06) : 1.0)

            // 1. Subtle studio ambient radial glow behind the dial when active
            if isRunning {
                let glowRect = CGRect(x: 0, y: 0, width: size.width, height: size.height)
                ctx.fill(
                    Path(ellipseIn: glowRect),
                    with: .radialGradient(
                        Gradient(colors: [activeTint.opacity(0.16), activeTint.opacity(0.04), .clear]),
                        center: center,
                        startRadius: ringRadius * 0.25,
                        endRadius: radius
                    )
                )
            }

            // 2. Subtle inner obsidian face disc
            let innerRadius = max(4, ringRadius - ringWidth * 0.85)
            let faceRect = CGRect(
                x: center.x - innerRadius,
                y: center.y - innerRadius,
                width: innerRadius * 2,
                height: innerRadius * 2
            )
            ctx.fill(
                Path(ellipseIn: faceRect),
                with: .linearGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.045),
                        Color.black.opacity(0.28),
                    ]),
                    startPoint: CGPoint(x: center.x, y: faceRect.minY),
                    endPoint: CGPoint(x: center.x, y: faceRect.maxY)
                )
            )

            // 3. Outer horology etched ticks
            if tickCount > 0 {
                let outerR = radius - 0.8
                for idx in 0..<tickCount {
                    let isCardinal = (tickCount >= 12) && (idx % max(1, tickCount / 4) == 0)
                    let isMajor = (tickCount >= 24) && (idx % max(1, tickCount / 12) == 0)
                    let tickLen: CGFloat = isCardinal ? max(3.2, diameter * 0.042) : (isMajor ? max(2.4, diameter * 0.030) : max(1.5, diameter * 0.019))
                    let angle = -CGFloat.pi * 0.5 + (CGFloat(idx) / CGFloat(tickCount)) * (.pi * 2.0)
                    let innerTickR = outerR - tickLen
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + cos(angle) * innerTickR, y: center.y + sin(angle) * innerTickR))
                    tick.addLine(to: CGPoint(x: center.x + cos(angle) * outerR, y: center.y + sin(angle) * outerR))
                    let tickColor = isCardinal
                        ? ZhiweiObsidianPalette.champagne.opacity(isRunning ? 0.62 : 0.36)
                        : (isMajor ? Color.white.opacity(0.22) : Color.white.opacity(0.11))
                    ctx.stroke(
                        tick,
                        with: .color(tickColor),
                        style: StrokeStyle(lineWidth: isCardinal ? 1.15 : 0.75, lineCap: .round)
                    )
                }
            }

            // 4. Recessed track groove
            var track = Path()
            track.addArc(center: center, radius: ringRadius, startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false)
            ctx.stroke(
                track,
                with: .color(Color.white.opacity(0.10)),
                style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
            )

            // 5. Luminous sweeping gold/emerald progress arc
            if clamped > 0.002 {
                let endDegrees = -90.0 + 360.0 * clamped
                var arc = Path()
                arc.addArc(
                    center: center,
                    radius: ringRadius,
                    startAngle: .degrees(-90),
                    endAngle: .degrees(endDegrees),
                    clockwise: false
                )
                ctx.stroke(
                    arc,
                    with: .linearGradient(
                        Gradient(colors: [secondaryTint, activeTint]),
                        startPoint: CGPoint(x: center.x - ringRadius, y: center.y + ringRadius),
                        endPoint: CGPoint(x: center.x + ringRadius, y: center.y - ringRadius)
                    ),
                    style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                )

                // Leading luminous jewel tip spark
                if clamped < 0.995 && diameter >= 44 {
                    let tipAngle = CGFloat(endDegrees) * .pi / 180.0
                    let tipPoint = CGPoint(
                        x: center.x + cos(tipAngle) * ringRadius,
                        y: center.y + sin(tipAngle) * ringRadius
                    )
                    let haloR = ringWidth * 1.35
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: tipPoint.x - haloR, y: tipPoint.y - haloR, width: haloR * 2, height: haloR * 2)),
                        with: .radialGradient(
                            Gradient(colors: [activeTint.opacity(0.55), .clear]),
                            center: tipPoint,
                            startRadius: 0.4,
                            endRadius: haloR
                        )
                    )
                    let beadR = ringWidth * 0.46
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: tipPoint.x - beadR, y: tipPoint.y - beadR, width: beadR * 2, height: beadR * 2)),
                        with: .color(Color.white.opacity(0.95))
                    )
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: clamped)
        .accessibilityHidden(true)
    }
}

/// Interactive Control-Center-style sculpted Obsidian Gold volume fader with click & drag scrubbing (`ADR-038`).
struct ZhiweiTactileVolumeFader: View {
    let volume: Double
    let isMuted: Bool
    let height: CGFloat
    let compact: Bool
    let muteTooltip: String
    let isPreviewMode: Bool
    let reduceMotion: Bool
    let reduceTransparency: Bool
    let onToggleMute: () -> Void
    let onSetVolume: (Double) -> Void

    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    @State private var dragFraction: Double?
    @State private var isHovering = false
    @State private var lastSentStep: Int = -1

    private var deckPalette: JadeDeckPalette {
        JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency
        )
    }

    private var effectiveFraction: Double {
        if let dragFraction { return dragFraction }
        return isMuted ? 0 : min(1.0, max(0.0, volume))
    }

    private var displayPercent: Int {
        Int((effectiveFraction * 100).rounded())
    }

    var body: some View {
        let mutedVisual = (dragFraction == nil) && (isMuted || displayPercent == 0)
        let shape = Capsule(style: .continuous)

        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let fillWidth = mutedVisual
                ? 0
                : max(height * 0.9, width * CGFloat(effectiveFraction))

            ZStack(alignment: .leading) {
                // Carved track adapting to Obsidian Gold (Island) or Liquid Celadon (Menu Bar / Hub)
                shape
                    .fill(
                        deckPalette.isObsidianGold
                            ? (reduceTransparency
                                ? AnyShapeStyle(JadeObsidianPalette.wellBottom)
                                : AnyShapeStyle(
                                    LinearGradient(
                                        stops: [
                                            .init(color: Color.black.opacity(0.68), location: 0.0),
                                            .init(color: JadeObsidianPalette.wellBottom, location: 0.36),
                                            .init(color: JadeObsidianPalette.wellTop, location: 1.0)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                ))
                            : AnyShapeStyle(deckPalette.wellBottom)
                    )

                // Delicate etched quarter-step guide ticks
                if !compact && width >= 110 {
                    HStack(spacing: 0) {
                        ForEach(1..<4, id: \.self) { _ in
                            Spacer(minLength: 0)
                            Rectangle()
                                .fill(deckPalette.accent.opacity(0.18))
                                .frame(width: 0.75, height: height * 0.34)
                        }
                        Spacer(minLength: 0)
                    }
                    .allowsHitTesting(false)
                }

                // Plump 3D cabochon fill bar (`JadeStoneSurface` 5-layer optics)
                if fillWidth > 0 {
                    if deckPalette.isObsidianGold {
                        JadeStoneSurface(
                            shape: shape,
                            spec: JadeObsidianPalette.prominentGoldSpec,
                            hovered: isHovering || dragFraction != nil,
                            pressed: dragFraction != nil,
                            elevation: 0.72
                        )
                        .frame(width: min(width, fillWidth))
                    } else {
                        JadeGemSurface(
                            shape: shape,
                            material: deckPalette.iconAccentMaterial,
                            hovered: isHovering || dragFraction != nil,
                            pressed: dragFraction != nil
                        )
                        .frame(width: min(width, fillWidth))
                    }
                }

                // Embedded leading mute toggle + trailing tabular percentage
                HStack(spacing: 4) {
                    let iconOnFill = !mutedVisual && fillWidth > 0
                    Button {
                        onToggleMute()
                    } label: {
                        JadeIcon(
                            name: mutedVisual ? .volumeMuted : .volume,
                            size: compact ? 11.5 : 13,
                            style: iconOnFill ? .engraved : .duoJade,
                            material: mutedVisual ? .lavenderViolet : deckPalette.iconAccentMaterial,
                            monochromeColor: iconOnFill ? deckPalette.onAccentGlyph : nil,
                            active: !mutedVisual
                        )
                        .frame(width: height - 2, height: height - 2)
                        .contentShape(Circle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.9))
                    .focusEffectDisabled()
                    .jadeTooltip(muteTooltip, icon: mutedVisual ? .volumeMuted : .volume)

                    Spacer(minLength: 2)

                    Text("\(displayPercent)%")
                        .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(
                            effectiveFraction >= 0.80 && !mutedVisual
                                ? deckPalette.onAccentGlyph
                                : (mutedVisual ? deckPalette.tertiaryInk : deckPalette.primaryInk)
                        )
                        .contentTransition(.numericText())
                        .padding(.trailing, compact ? 7 : 9)
                        .allowsHitTesting(false)
                }
                .padding(.leading, 2)
            }
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: (isHovering || dragFraction != nil)
                            ? [deckPalette.accentBright.opacity(0.55), deckPalette.burnishedAccent.opacity(0.32)]
                            : (deckPalette.isObsidianGold
                                ? [Color.black.opacity(0.55), JadeObsidianPalette.champagne.opacity(0.22)]
                                : [deckPalette.hairline, deckPalette.accent.opacity(0.22)]),
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.85
                )
            )
            .contentShape(shape)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard !isPreviewMode else { return }
                        // Reserve leading icon zone for click-to-mute unless dragged
                        if value.translation == .zero && value.startLocation.x <= height {
                            return
                        }
                        let raw = Double(value.location.x / width)
                        let clamped = min(1.0, max(0.0, raw))
                        dragFraction = clamped
                        let step = Int((clamped * 50).rounded())
                        if step != lastSentStep {
                            lastSentStep = step
                            onSetVolume(clamped)
                        }
                    }
                    .onEnded { value in
                        guard !isPreviewMode else { return }
                        defer {
                            dragFraction = nil
                            lastSentStep = -1
                        }
                        if value.translation == .zero && value.startLocation.x <= height {
                            return
                        }
                        let clamped = min(1.0, max(0.0, Double(value.location.x / width)))
                        onSetVolume(clamped)
                    }
            )
            .onHover { hovering in
                isHovering = hovering
            }
            .jadeCursor(.grabbing, isActive: dragFraction != nil)
            .animation(
                dragFraction == nil ? JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion) : nil,
                value: effectiveFraction
            )
        }
        .frame(height: height)
    }
}

/// Sculpted native-grade mini battery capsule with proportional charge fill and terminal nub.
struct ZhiweiMicroBatteryCapsule: View {
    let percentage: Int?
    let isCharging: Bool
    let isLowBattery: Bool
    let timeRemainingLabel: String?
    let acFallbackLabel: String
    let compact: Bool

    private var fillColor: Color {
        if isLowBattery { return ZhiweiObsidianPalette.cinnabarGlow }
        if isCharging { return ZhiweiObsidianPalette.emeraldGlow }
        return ZhiweiObsidianPalette.champagne
    }

    var body: some View {
        let frac = Double(min(100, max(0, percentage ?? 100))) / 100.0
        HStack(spacing: compact ? 4 : 5) {
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2.8, style: .continuous)
                        .strokeBorder(fillColor.opacity(0.65), lineWidth: 1.0)
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [fillColor.opacity(0.85), fillColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(2.5, (compact ? 14.0 : 17.0) * CGFloat(frac)))
                        .padding(1.8)
                }
                .frame(width: compact ? 17.5 : 20.5, height: compact ? 9.5 : 10.5)

                RoundedRectangle(cornerRadius: 0.9, style: .continuous)
                    .fill(fillColor.opacity(0.55))
                    .frame(width: 1.5, height: compact ? 4.0 : 4.5)
            }
            .shadow(color: (isCharging || isLowBattery) ? fillColor.opacity(0.45) : .clear, radius: 3)

            Text(percentage.map { "\($0)%" } ?? acFallbackLabel)
                .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle((isCharging || isLowBattery) ? fillColor : ZhiweiObsidianPalette.primaryInk)
                .contentTransition(.numericText())
                .lineLimit(1)

            if !compact, let rem = timeRemainingLabel, !rem.isEmpty {
                Text(rem)
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(ZhiweiObsidianPalette.tertiaryInk)
                    .lineLimit(1)
            }
        }
    }
}
