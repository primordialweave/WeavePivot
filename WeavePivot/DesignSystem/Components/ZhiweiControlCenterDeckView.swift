import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Song Celadon Liquid Glass Control Center Cards (`2×2` 青玉司辰脉动卡 · `4×2` 宽幅青玉遥测条, ADR-039)

/// Translates **知微 (Zhiwei)** `.livePulseDeck` cards into thick-rimmed Song Dynasty Celadon Liquid Glass
/// matching Prototype Image 1 (`01 | CELADON CHRONOGRAPH & PULSE CARD` & `02 | WIDE CELADON TELEMETRY BAR`).
struct ZhiweiControlCenterDeckView: View {
    let model: JadeLivePulseDeckModel
    let tileSize: ControlCenterTileSize
    let style: ZhiweiInstrumentStyle
    let effectiveVolume: Double
    let hasPendingApproval: Bool
    let primaryTone: ZhiweiJewelTone
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onToggleTimer: () -> Void
    let onToggleMic: () -> Void
    let onToggleQuiet: () -> Void
    let onSetVolume: (Double) -> Void

    var body: some View {
        ZStack {
            if model.status == .mistRedacted {
                ZhiweiMistShutterView(
                    style: style,
                    cornerRadius: 20,
                    mistLabel: resolveText("zhiwei.wing.mistOnShort")
                )
            } else {
                switch tileSize {
                case .wide4x2:
                    wideCeladonTelemetryBar4x2
                default:
                    celadonChronographPulseCard2x2
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 2×2 Celadon Chronograph & Pulse Card (`01 | 青玉司辰脉动卡`)

    private var celadonChronographPulseCard2x2: some View {
        Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(120, proxy.size.width)
                    let h = max(100, proxy.size.height)
                    let dialD = max(56, min(88, min(w * 0.48, h * 0.72)))

                    ZStack {
                        ZhiweiCeladonGlassSurface(style: style, cornerRadius: 20, brushedGoldOutline: false)

                        HStack(alignment: .center, spacing: 10) {
                            // Left concave Song celadon porcelain chronograph dial (tap toggles Pomodoro/Timer!)
                            Button(action: onToggleTimer) {
                                ZhiweiCeladonChronographDial(
                                    progress: model.timer.progress,
                                    diameter: dialD,
                                    style: style
                                )
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)
                            .jadeTooltip("\(model.timer.displayText) · \(resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"))")

                            // Right sculpted brass quick-toggle latch + glowing emerald/amber Live Agent State jewels
                            VStack(alignment: .center, spacing: 8) {
                                // Carved concave horizontal brushed-gold toggle switch (toggles Focus Quiet)
                                celadonHorizontalBrassToggle(
                                    isOn: model.focusQuietEnabled,
                                    width: min(44, max(32, w * 0.24)),
                                    height: 18,
                                    tooltip: resolveText(model.focusQuietEnabled ? "zhiwei.action.focusQuietOff" : "zhiwei.action.focusQuietOn"),
                                    action: onToggleQuiet
                                )

                                ZhiweiSilkRule(style: style, horizontalInset: 4)

                                VStack(spacing: 4) {
                                    HStack(spacing: 10) {
                                        ZhiweiJewelBearing(
                                            tone: .emerald,
                                            diameter: 14,
                                            style: style,
                                            lit: model.timer.isRunning || model.isFocusQuietActive || !hasPendingApproval,
                                            colletRing: true
                                        )
                                        ZhiweiJewelBearing(
                                            tone: hasPendingApproval ? .amber : (model.audio.isMicrophoneMuted ? .cinnabar : .amber),
                                            diameter: 14,
                                            style: style,
                                            lit: hasPendingApproval || model.audio.isMicrophoneMuted,
                                            colletRing: true
                                        )
                                    }

                                    Text(resolveText("zhiwei.agent.liveState"))
                                        .font(.system(size: 6.4, weight: .semibold, design: .rounded))
                                        .tracking(0.20)
                                        .foregroundStyle(style.secondaryInk)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.62)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                    }
                    .frame(width: w, height: h)
                }
            }
    }

    // MARK: - 4×2 Wide Celadon Telemetry Bar (`02 | 宽幅青玉遥测条`)

    private var wideCeladonTelemetryBar4x2: some View {
        Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(240, proxy.size.width)
                    let h = max(84, proxy.size.height)
                    let dialD = max(46, min(62, h * 0.56))

                    ZStack {
                        ZhiweiCeladonGlassSurface(style: style, cornerRadius: 20, brushedGoldOutline: false)

                        HStack(alignment: .center, spacing: 12) {
                            // Left sculpted turned celadon rotary medallion
                            Button(action: onToggleTimer) {
                                ZhiweiCeladonRotaryMedallion(
                                    progress: model.timer.progress,
                                    diameter: dialD,
                                    style: style
                                )
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)
                            .jadeTooltip(model.timer.displayText)

                            // Center graduated diamond-knurled champagne-gold counterweight volume rail
                            ZhiweiKnurledCounterweightSlider(
                                value: effectiveVolume,
                                isEnabled: model.volumeEnabled,
                                style: style,
                                knobStyle: .knurledBlock,
                                showsTopScale: true,
                                showsBottomScale: true,
                                trackHeight: 8.5,
                                knobWidth: 28,
                                knobHeight: 15,
                                accessibilityLabel: resolveText("zhiwei.label.volume")
                            ) { onSetVolume($0) }
                            .frame(maxWidth: .infinity)

                            // Subtle vertical celadon silk hairline divider
                            Rectangle()
                                .fill(style.silkRule)
                                .frame(width: 0.85, height: min(52, h * 0.56))

                            // Right translucent 3-Jewel Telemetry & Status Strip (Emerald · Amber · Cinnabar)
                            VStack(spacing: 5) {
                                HStack(spacing: 8) {
                                    ZhiweiJewelBearing(
                                        tone: .emerald,
                                        diameter: 14.5,
                                        style: style,
                                        lit: model.timer.isRunning || model.isFocusQuietActive || !model.audio.isMicrophoneMuted,
                                        colletRing: true
                                    )
                                    ZhiweiJewelBearing(
                                        tone: .amber,
                                        diameter: 14.5,
                                        style: style,
                                        lit: hasPendingApproval || !model.downloads.isEmpty,
                                        colletRing: true
                                    )
                                    ZhiweiJewelBearing(
                                        tone: .cinnabar,
                                        diameter: 14.5,
                                        style: style,
                                        lit: model.audio.isMicrophoneMuted || model.power.isLowBattery,
                                        colletRing: true
                                    )
                                }

                                Text(resolveText("zhiwei.telemetry.strip"))
                                    .font(.system(size: 6.8, weight: .semibold, design: .rounded))
                                    .tracking(0.35)
                                    .foregroundStyle(style.secondaryInk)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    }
                    .frame(width: w, height: h)
                }
            }
    }

    private func celadonHorizontalBrassToggle(
        isOn: Bool,
        width: CGFloat,
        height: CGFloat,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        let knobD = height - 4.0
        return Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: style.goldDeep.opacity(0.62), location: 0.00),
                                .init(color: style.goldMid.opacity(0.68), location: 0.48),
                                .init(color: style.goldCream.opacity(0.92), location: 1.00)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: width, height: height)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [style.goldBronzeShadow.opacity(0.70), Color.white.opacity(style.isDark ? 0.25 : 0.85)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.85
                            )
                    )

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [style.goldCream, style.goldLight, style.goldMid, style.goldDeep],
                            center: UnitPoint(x: 0.32, y: 0.28),
                            startRadius: 0.2,
                            endRadius: knobD * 0.65
                        )
                    )
                    .frame(width: knobD, height: knobD)
                    .overlay(Circle().strokeBorder(style.goldCream.opacity(0.70), lineWidth: 0.55))
                    .shadow(color: style.dropShadow.opacity(0.65), radius: 2.0, x: 0, y: 1.2)
                    .padding(.horizontal, 2.2)
            }
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isOn)
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
    }
}

// MARK: - Dedicated Control Center 2×1 / 1×1 Horological Toggle Instruments (`MIC MUTE · FOCUS QUIET · POMODORO`)

public enum ZhiweiControlCenterToggleKind: Equatable, Sendable {
    case micMute
    case focusQuiet
    case pomodoro
}

/// Bespoke Song Celadon + Brushed Brass Control Center toggle tile matching Prototype Image 1 right-hand top row:
/// - **MIC MUTE**: Carved celadon slot housing cinnabar lock/mic crest + physical 3D brushed-brass toggle lever
/// - **FOCUS QUIET**: Carved celadon slot housing glowing emerald cabochon jewel + physical 3D brushed-brass toggle lever
/// - **POMODORO**: Miniature fluted brushed-gold chronograph medallion (`24:18`) + miniature horizontal brass toggle switch
public struct ZhiweiControlCenterToggleTile: View {
    public let kind: ZhiweiControlCenterToggleKind
    public let title: String
    public let subtitle: String?
    public let size: ControlCenterTileSize
    public let isActive: Bool
    public let isEnabled: Bool
    public let action: @MainActor () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    public init(
        kind: ZhiweiControlCenterToggleKind,
        title: String,
        subtitle: String? = nil,
        size: ControlCenterTileSize,
        isActive: Bool,
        isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.size = size
        self.isActive = isActive
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        let style = ZhiweiInstrumentStyle.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)

        Group {
            if size == .small1x1 {
                compact1x1Instrument(style: style)
            } else {
                pill2x1Instrument(style: style)
            }
        }
        .opacity(isEnabled ? 1.0 : 0.54)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle ?? (isActive ? "On" : "Off"))
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func pill2x1Instrument(style: ZhiweiInstrumentStyle) -> some View {
        Button {
            guard isEnabled else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            ZStack {
                ZhiweiCeladonGlassSurface(style: style, cornerRadius: 18, brushedGoldOutline: false)

                VStack(spacing: 4) {
                    Text(title.uppercased())
                        .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                        .tracking(0.55)
                        .foregroundStyle(style.primaryInk.opacity(0.90))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    switch kind {
                    case .micMute:
                        // Recessed celadon pill holding luminous cinnabar mic-mute emblem + physical 3D brushed-brass toggle lever
                        HStack(spacing: 12) {
                            ZStack {
                                if isActive {
                                    Circle()
                                        .fill(
                                            RadialGradient(
                                                colors: [style.cinnabarMid.opacity(0.38), style.cinnabarMid.opacity(0.0)],
                                                center: .center,
                                                startRadius: 1,
                                                endRadius: 13
                                            )
                                        )
                                        .frame(width: 24, height: 24)
                                }
                                JadeIcon(
                                    name: isActive ? .microphoneMuted : .microphone,
                                    size: 15.5,
                                    style: .engraved,
                                    monochromeColor: isActive ? style.cinnabarMid : style.secondaryInk
                                )
                            }
                            .frame(width: 20, height: 20)
                            celadon3DBrassToggleLever(isUp: !isActive, style: style)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 3.0)
                        .background(celadonRecessedCapsule(style: style))

                    case .focusQuiet:
                        // Recessed celadon pill holding glowing emerald jade cabochon + physical 3D brushed-brass toggle lever
                        HStack(spacing: 12) {
                            ZhiweiJewelBearing(
                                tone: .emerald,
                                diameter: 14,
                                style: style,
                                lit: isActive,
                                colletRing: true
                            )
                            celadon3DBrassToggleLever(isUp: isActive, style: style)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 3.5)
                        .background(celadonRecessedCapsule(style: style))

                    case .pomodoro:
                        // Left miniature fluted gold chronograph medallion (`24:18`) + right miniature horizontal gold latch
                        HStack(spacing: 10) {
                            ZhiweiMiniGoldChronoBadge(
                                displayText: (subtitle?.isEmpty == false) ? (subtitle ?? "25:00") : "25:00",
                                isRunning: isActive,
                                diameter: 33,
                                style: style
                            )
                            celadonMiniGoldSwitch(isOn: isActive, style: style)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(subtitle.map { "\(title) · \($0)" } ?? title)
    }

    private func compact1x1Instrument(style: ZhiweiInstrumentStyle) -> some View {
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        return Button {
            guard isEnabled else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            ZStack {
                JadeInstrumentCeladonShell(
                    shape: Circle(),
                    palette: palette,
                    isHighlighted: isActive,
                    brushedGoldOutline: isActive,
                    rimThickness: 3.8
                )

                switch kind {
                case .pomodoro:
                    ZhiweiMiniGoldChronoBadge(
                        displayText: (subtitle?.isEmpty == false) ? (subtitle ?? "25:00") : "25:00",
                        isRunning: isActive,
                        diameter: 46,
                        style: style
                    )
                case .micMute:
                    VStack(spacing: 3) {
                        JadeIcon(
                            name: isActive ? .microphoneMuted : .microphone,
                            size: 19,
                            style: .engraved,
                            monochromeColor: isActive ? palette.cinnabarMid : palette.primaryInk
                        )
                        JadeInstrumentJewel(tone: .cinnabar, palette: palette, diameter: 6, lit: isActive, colletRing: false)
                    }
                case .focusQuiet:
                    JadeInstrumentJewel(tone: .emerald, palette: palette, diameter: 19, lit: isActive, colletRing: true)
                }
            }
            .frame(width: 64, height: 64)
            .contentShape(Circle())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(subtitle.map { "\(title) · \($0)" } ?? title)
    }

    private func celadonRecessedCapsule(style: ZhiweiInstrumentStyle) -> some View {
        let cap = Capsule(style: .continuous)
        return ZStack {
            cap
                .fill(
                    LinearGradient(
                        colors: [style.wellTop.opacity(0.88), style.wellBottom.opacity(0.94)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            // Concave glazed porcelain inner dish top-left shadow + bottom-right catchlight (zero .shadow(.inner)!)
            Canvas { ctx, sz in
                let rect = CGRect(origin: .zero, size: sz)
                let path = Path(roundedRect: rect, cornerRadius: sz.height * 0.5)
                ctx.clip(to: path)
                ctx.stroke(
                    Path(roundedRect: rect.offsetBy(dx: 1.0, dy: 1.4), cornerRadius: sz.height * 0.5),
                    with: .color(style.isDark ? Color.black.opacity(0.48) : Color(red: 0.42, green: 0.60, blue: 0.55).opacity(0.36)),
                    lineWidth: 2.2
                )
            }
            .allowsHitTesting(false)

            cap
                .strokeBorder(
                    LinearGradient(
                        colors: [style.wellTop, Color.white.opacity(style.isDark ? 0.20 : 0.94)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.95
                )
        }
    }

    /// Sculpted 3D brushed-brass conical aviation toggle baton mounted on a stepped machined hex collar (`proto-cc.png` top-right!).
    private func celadon3DBrassToggleLever(isUp: Bool, style: ZhiweiInstrumentStyle) -> some View {
        Canvas { ctx, sz in
            let cx = sz.width * 0.44
            let cy = sz.height * 0.56
            let baseR: CGFloat = 10.2
            let nutR: CGFloat = 7.4
            let boreR: CGFloat = 4.2

            // Grounded shadow beneath brass mounting flange
            ctx.fill(
                Path(ellipseIn: CGRect(x: cx - baseR + 0.8, y: cy - baseR + 1.8, width: baseR * 2, height: baseR * 2)),
                with: .color(style.dropShadow.opacity(0.55))
            )

            // Outer turned brass washer flange
            let baseRect = CGRect(x: cx - baseR, y: cy - baseR, width: baseR * 2, height: baseR * 2)
            ctx.fill(
                Path(ellipseIn: baseRect),
                with: .conicGradient(
                    Gradient(stops: [
                        .init(color: style.goldCream, location: 0.00),
                        .init(color: style.goldDeep, location: 0.22),
                        .init(color: style.goldLight, location: 0.48),
                        .init(color: style.goldBronzeShadow, location: 0.72),
                        .init(color: style.goldCream, location: 1.00)
                    ]),
                    center: CGPoint(x: cx, y: cy),
                    angle: .degrees(-40)
                )
            )
            ctx.stroke(Path(ellipseIn: baseRect), with: .color(style.goldBronzeShadow.opacity(0.65)), lineWidth: 0.65)

            // Raised stepped inner mounting nut + dark pivot socket bore
            let nutRect = CGRect(x: cx - nutR, y: cy - nutR, width: nutR * 2, height: nutR * 2)
            ctx.fill(
                Path(ellipseIn: nutRect),
                with: .radialGradient(
                    Gradient(colors: [style.goldCream, style.goldLight, style.goldMid, style.goldDeep]),
                    center: CGPoint(x: cx - 1.5, y: cy - 1.5),
                    startRadius: 0.4,
                    endRadius: nutR * 1.1
                )
            )
            ctx.stroke(Path(ellipseIn: nutRect), with: .color(style.goldBronzeShadow.opacity(0.55)), lineWidth: 0.55)
            ctx.fill(
                Path(ellipseIn: CGRect(x: cx - boreR, y: cy - boreR, width: boreR * 2, height: boreR * 2)),
                with: .color(Color(red: 0.09, green: 0.08, blue: 0.05))
            )

            // 3D angled conical brushed-brass bat-handle leaning to 1:30 (isUp) or 4:30 (!isUp)
            let dx: CGFloat = isUp ? 7.8 : 6.2
            let dy: CGFloat = isUp ? -8.2 : 6.4
            let tip = CGPoint(x: cx + dx, y: cy + dy)
            let len = max(1, hypot(dx, dy))
            let nx = -dy / len
            let ny = dx / len
            let stemBaseW: CGFloat = 2.1
            let stemTipW: CGFloat = 3.5

            // Angled drop shadow cast by lever shaft
            var sh = Path()
            sh.move(to: CGPoint(x: cx + nx * stemBaseW + 1.2, y: cy + ny * stemBaseW + 2.2))
            sh.addLine(to: CGPoint(x: tip.x + nx * stemTipW + 1.8, y: tip.y + ny * stemTipW + 2.8))
            sh.addLine(to: CGPoint(x: tip.x - nx * stemTipW + 1.8, y: tip.y - ny * stemTipW + 2.8))
            sh.addLine(to: CGPoint(x: cx - nx * stemBaseW + 1.2, y: cy - ny * stemBaseW + 2.2))
            sh.closeSubpath()
            ctx.fill(sh, with: .color(style.dropShadow.opacity(0.52)))

            // Tapered brushed-brass conical shaft
            var shaft = Path()
            shaft.move(to: CGPoint(x: cx + nx * stemBaseW, y: cy + ny * stemBaseW))
            shaft.addLine(to: CGPoint(x: tip.x + nx * stemTipW, y: tip.y + ny * stemTipW))
            shaft.addLine(to: CGPoint(x: tip.x - nx * stemTipW, y: tip.y - ny * stemTipW))
            shaft.addLine(to: CGPoint(x: cx - nx * stemBaseW, y: cy - ny * stemBaseW))
            shaft.closeSubpath()
            ctx.fill(
                shaft,
                with: .linearGradient(
                    Gradient(colors: [style.goldCream, style.goldLight, style.goldMid, style.goldDeep]),
                    startPoint: CGPoint(x: cx + nx * 4, y: cy + ny * 4),
                    endPoint: CGPoint(x: cx - nx * 4, y: cy - ny * 4)
                )
            )
            ctx.stroke(shaft, with: .color(style.goldBronzeShadow.opacity(0.60)), lineWidth: 0.45)

            // Gleaming spherical brass finial tip
            let tipR: CGFloat = 3.8
            let tipRect = CGRect(x: tip.x - tipR, y: tip.y - tipR, width: tipR * 2, height: tipR * 2)
            ctx.fill(
                Path(ellipseIn: tipRect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: Color.white.opacity(0.95), location: 0.00),
                        .init(color: style.goldCream, location: 0.30),
                        .init(color: style.goldMid, location: 0.72),
                        .init(color: style.goldDeep, location: 1.00)
                    ]),
                    center: CGPoint(x: tip.x - 1.2, y: tip.y - 1.2),
                    startRadius: 0.2,
                    endRadius: tipR * 1.15
                )
            )
            ctx.stroke(Path(ellipseIn: tipRect), with: .color(style.goldBronzeShadow.opacity(0.55)), lineWidth: 0.45)
        }
        .frame(width: 28, height: 26)
        .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isUp)
    }

    private func celadonMiniGoldSwitch(isOn: Bool, style: ZhiweiInstrumentStyle) -> some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [style.goldDeep.opacity(0.60), style.goldCream.opacity(0.92)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 34, height: 16.5)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(style.goldBronzeShadow.opacity(0.55), lineWidth: 0.75)
                )

            Circle()
                .fill(
                    RadialGradient(
                        colors: [style.goldCream, style.goldLight, style.goldMid, style.goldDeep],
                        center: UnitPoint(x: 0.30, y: 0.26),
                        startRadius: 0.2,
                        endRadius: 8.5
                    )
                )
                .frame(width: 13, height: 13)
                .shadow(color: style.dropShadow.opacity(0.65), radius: 1.6, y: 1.0)
                .padding(.horizontal, 1.8)
        }
        .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isOn)
    }
}
