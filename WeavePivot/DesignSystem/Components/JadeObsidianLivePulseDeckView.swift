import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Obsidian Gold (`鎏金墨玉司辰仪`) & Liquid Celadon Jade renderer for `JadeDeclarativeNode.livePulseDeck` (`知微`, ADR-034 / ADR-038).
/// Tailored across all five Island footprints (`1×1`, `2×1`, `1×2`, `2×2`, and dedicated `564 × 248 pt` compartment)
/// with precision etched horology rings, interactive direct-scrub volume faders, sculpted battery & hardware guards,
/// multi-session AI Coding Agent inline approvals, and live browser download controls.
public struct JadeObsidianLivePulseDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeLivePulseDeckModel
    public let crownColor: Color
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeLivePulseDeckModel,
        crownColor: Color = JadeObsidianPalette.champagne,
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.resolveText = resolveText
        self.onAction = onAction
    }

    // MARK: - Dual Palette (`JadeDeckPalette`)

    private var deckPalette: JadeDeckPalette {
        JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency
        )
    }

    private var champagne: Color { deckPalette.accent }
    private var champagneBright: Color { deckPalette.accentBright }
    private var primaryInk: Color { deckPalette.primaryInk }
    private var secondaryInk: Color { deckPalette.secondaryInk }
    private var tertiaryInk: Color { deckPalette.tertiaryInk }
    private var emeraldGlow: Color { deckPalette.emeraldGlow }
    private var amberGlow: Color { deckPalette.amberGlow }
    private var cinnabarGlow: Color { deckPalette.cinnabar }
    private var skyGlow: Color { deckPalette.blueWater }
    private var lavenderGlow: Color { deckPalette.lavenderGlow }
    private var obsidianGlyph: Color { deckPalette.onAccentGlyph }
    private var surfaceFill: Color { deckPalette.isObsidianGold ? (reduceTransparency ? JadeObsidianPalette.wellTop : JadeObsidianPalette.warmWash) : deckPalette.subtleCellFill }
    private var surfaceBorder: Color { deckPalette.hairline }

    private var activeDialAccent: Color {
        if model.timer.isBreakPhase { return emeraldGlow }
        if model.isFocusQuietActive { return lavenderGlow }
        return model.timer.isRunning ? champagneBright : (deckPalette.isObsidianGold ? crownColor : champagne)
    }

    public var body: some View {
        Group {
            switch model.layout {
            case .compact1x1:
                compact1x1Layout
            case .wide2x1:
                wide2x1Layout
            case .tall1x2:
                tall1x2Layout
            case .canvas2x2:
                canvas2x2Layout
            case .compartment:
                compartmentLayout
            }
        }
        .frame(maxWidth: .infinity, maxHeight: model.layout == .compartment ? nil : .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
    }

    // MARK: - 1×1 Compact Tile (Budget ≤ 124 × 80 pt — 「掌中司辰」)

    private var compact1x1Layout: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Top telemetry strip: Privacy/Pulse glyph + Sculpted Battery
            HStack(spacing: 4) {
                if model.audio.isCameraInUse {
                    luminousDot(color: emeraldGlow, size: 5.5)
                }
                if model.audio.isMicrophoneInUse || model.audio.isMicrophoneMuted {
                    iconButton(
                        icon: model.audio.isMicrophoneMuted ? .microphoneMuted : .microphone,
                        tooltip: resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                        actionID: model.micToggleMuteActionID,
                        size: 13.5,
                        material: model.audio.isMicrophoneMuted ? .cinnabarRed : .amberHoney,
                        active: true
                    )
                } else {
                    JadeIcon(name: .zhiweiPulse, size: 13.5, style: .duoJade, material: .obsidianGold, active: model.timer.isRunning)
                        .frame(width: 17, height: 17)
                }
                Spacer(minLength: 2)
                if model.powerEnabled {
                    ZhiweiMicroBatteryCapsule(
                        percentage: model.power.percentage,
                        isCharging: model.power.isCharging,
                        isLowBattery: model.power.isLowBattery,
                        timeRemainingLabel: nil,
                        acFallbackLabel: resolveText("zhiwei.power.ac"),
                        compact: true
                    )
                }
            }

            Spacer(minLength: 0)

            // Bottom focal hero: Active Download -> Waiting AI Agent -> Radial Horology Complication
            if model.downloadsEnabled, let activeDownload = model.downloads.first(where: { !$0.isCompleted }) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        Text(activeDownload.fileName)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(primaryInk)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(minWidth: 0, alignment: .leading)
                        if let pct = activeDownload.progress {
                            Text("\(Int((pct * 100).rounded()))%")
                                .font(.system(size: 9.5, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(skyGlow)
                                .layoutPriority(1)
                        }
                    }
                    liquidProgressBar(fraction: activeDownload.progress ?? 0.45, color: skyGlow, height: 4)
                }
            } else if model.agentHooksEnabled, let waiting = model.agentSessions.first(where: { $0.phase == .waitingApproval }) {
                HStack(spacing: 5) {
                    luminousDot(color: amberGlow, size: 6)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(waiting.projectName ?? waiting.agentName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(primaryInk)
                            .lineLimit(1)
                        Text(resolveText("zhiwei.agent.waitingShort"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(amberGlow)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                HStack(alignment: .center, spacing: 4) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(timerModeLabel(model.timer.mode))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(model.timer.isRunning ? champagne : tertiaryInk)
                            .lineLimit(1)
                        Text(model.timer.displayText)
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(model.timer.isRunning ? activeDialAccent : primaryInk)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 2)
                    Button {
                        fire(model.timerToggleActionID)
                    } label: {
                        ZStack {
                            ZhiweiChronometerDialView(
                                progress: model.timer.progress,
                                isRunning: model.timer.isRunning,
                                isBreakPhase: model.timer.isBreakPhase,
                                isFocusQuietActive: model.isFocusQuietActive,
                                diameter: 34,
                                tickCount: 0,
                                reduceMotion: reduceMotion
                            )
                            JadeIcon(
                                name: model.timer.isRunning ? .pause : .play,
                                size: 12.5,
                                style: .duoJade,
                                material: .obsidianGold,
                                active: model.timer.isRunning
                            )
                        }
                        .frame(width: 34, height: 34)
                        .contentShape(Circle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.92))
                    .focusEffectDisabled()
                    .jadeTooltip(resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"), icon: model.timer.isRunning ? .pause : .play)
                }
            }
        }
    }

    // MARK: - 2×1 Wide Tile (Budget ≤ 282 × 80 pt — 「双仪横卷」)

    private var wide2x1Layout: some View {
        HStack(alignment: .center, spacing: 10) {
            // Left Stage: Sculpted Mini Chronometer Dial + Digits + Reset
            HStack(spacing: 8) {
                Button {
                    fire(model.timerToggleActionID)
                } label: {
                    ZStack {
                        ZhiweiChronometerDialView(
                            progress: model.timer.progress,
                            isRunning: model.timer.isRunning,
                            isBreakPhase: model.timer.isBreakPhase,
                            isFocusQuietActive: model.isFocusQuietActive,
                            diameter: 46,
                            tickCount: 16,
                            reduceMotion: reduceMotion
                        )
                        JadeIcon(
                            name: model.timer.isRunning ? .pause : .play,
                            size: 14,
                            style: .duoJade,
                            material: .obsidianGold,
                            active: model.timer.isRunning
                        )
                    }
                    .frame(width: 46, height: 46)
                    .contentShape(Circle())
                }
                .buttonStyle(JadePressableStyle(scale: 0.93))
                .focusEffectDisabled()
                .jadeTooltip(resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"), icon: model.timer.isRunning ? .pause : .play)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(timerModeLabel(model.timer.mode))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(model.timer.isRunning ? champagne : secondaryInk)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        iconButton(
                            icon: .resetTransform,
                            tooltip: resolveText("zhiwei.timer.reset"),
                            actionID: model.timerResetActionID,
                            size: 11.5,
                            material: .obsidianGold
                        )
                    }
                    Text(model.timer.displayText)
                        .font(.system(size: 19.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(model.timer.isRunning ? activeDialAccent : primaryInk)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Whisper-thin vertical obsidian gold hairline
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [.clear, champagne.opacity(0.22), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 0.75, height: 50)

            // Right Stage: Battery + Privacy Guards + Priority Live Slot (Download / Agent / Interactive Volume)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    if model.powerEnabled {
                        ZhiweiMicroBatteryCapsule(
                            percentage: model.power.percentage,
                            isCharging: model.power.isCharging,
                            isLowBattery: model.power.isLowBattery,
                            timeRemainingLabel: nil,
                            acFallbackLabel: resolveText("zhiwei.power.ac"),
                            compact: true
                        )
                    }
                    Spacer(minLength: 2)
                    if model.mediaHardwareEnabled {
                        if model.audio.isCameraInUse {
                            luminousDot(color: emeraldGlow, size: 5.5)
                                .jadeTooltip(resolveText("zhiwei.status.cameraInUse"), icon: .cameraLens)
                        }
                        iconButton(
                            icon: model.audio.isMicrophoneMuted ? .microphoneMuted : .microphone,
                            tooltip: resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                            actionID: model.micToggleMuteActionID,
                            size: 13.5,
                            material: model.audio.isMicrophoneMuted ? .cinnabarRed : (model.audio.isMicrophoneInUse ? .amberHoney : .obsidianGold),
                            active: model.audio.isMicrophoneInUse || model.audio.isMicrophoneMuted
                        )
                    }
                }

                if model.downloadsEnabled, let dl = model.downloads.first {
                    compactDownloadLine(dl)
                } else if model.agentHooksEnabled, let agent = model.agentSessions.first {
                    compactAgentPill(agent)
                } else if model.volumeEnabled {
                    tactileVolumeControl(height: 22, compact: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 1×2 Tall Tile (Budget ≤ 124 × 190 pt — 「立轴玉仪」)

    private var tall1x2Layout: some View {
        VStack(alignment: .center, spacing: 7) {
            // Top: Sculpted Centered Radial Chronometer Dial
            VStack(spacing: 5) {
                Button {
                    fire(model.timerToggleActionID)
                } label: {
                    ZStack {
                        ZhiweiChronometerDialView(
                            progress: model.timer.progress,
                            isRunning: model.timer.isRunning,
                            isBreakPhase: model.timer.isBreakPhase,
                            isFocusQuietActive: model.isFocusQuietActive,
                            diameter: 66,
                            tickCount: 24,
                            reduceMotion: reduceMotion
                        )
                        VStack(spacing: 1) {
                            Text(model.timer.displayText)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(model.timer.isRunning ? activeDialAccent : primaryInk)
                                .contentTransition(.numericText())
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Text(timerModeLabel(model.timer.mode))
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(tertiaryInk)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                    }
                    .frame(width: 66, height: 66)
                    .contentShape(Circle())
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .focusEffectDisabled()
                .jadeTooltip(resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"), icon: model.timer.isRunning ? .pause : .play)

                HStack(spacing: 8) {
                    iconButton(
                        icon: model.timer.isRunning ? .pause : .play,
                        tooltip: resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"),
                        actionID: model.timerToggleActionID,
                        size: 13,
                        material: .obsidianGold,
                        active: model.timer.isRunning
                    )
                    iconButton(
                        icon: .resetTransform,
                        tooltip: resolveText("zhiwei.timer.reset"),
                        actionID: model.timerResetActionID,
                        size: 12,
                        material: .obsidianGold
                    )
                }
            }

            // Middle: Sculpted Telemetry Well (Battery + Guards + Interactive Volume)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    if model.powerEnabled {
                        ZhiweiMicroBatteryCapsule(
                            percentage: model.power.percentage,
                            isCharging: model.power.isCharging,
                            isLowBattery: model.power.isLowBattery,
                            timeRemainingLabel: nil,
                            acFallbackLabel: resolveText("zhiwei.power.ac"),
                            compact: true
                        )
                    }
                    Spacer(minLength: 2)
                    if model.mediaHardwareEnabled {
                        if model.audio.isCameraInUse {
                            luminousDot(color: emeraldGlow, size: 5)
                        }
                        iconButton(
                            icon: model.audio.isMicrophoneMuted ? .microphoneMuted : .microphone,
                            tooltip: resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                            actionID: model.micToggleMuteActionID,
                            size: 12.5,
                            material: model.audio.isMicrophoneMuted ? .cinnabarRed : (model.audio.isMicrophoneInUse ? .amberHoney : .obsidianGold),
                            active: model.audio.isMicrophoneInUse || model.audio.isMicrophoneMuted
                        )
                    }
                }
                if model.volumeEnabled {
                    tactileVolumeControl(height: 20, compact: true)
                }
            }
            .padding(6)
            .zhiweiWell(cornerRadius: 10, reduceTransparency: reduceTransparency)

            Spacer(minLength: 0)

            // Bottom: Priority Live Footnote (Download -> Agent -> Network/BT compact badge)
            if model.downloadsEnabled, let dl = model.downloads.first {
                compactDownloadLine(dl)
            } else if model.agentHooksEnabled, let agent = model.agentSessions.first {
                compactAgentPill(agent)
            } else {
                compactEnvironmentFootprint
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 2×2 Canvas Tile (Budget ≤ 282 × 190 pt — 「方寸中枢」)

    private var canvas2x2Layout: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Stage 1: Radial Horology Dial + Mode Switcher + Controls
            HStack(alignment: .center, spacing: 10) {
                Button {
                    fire(model.timerToggleActionID)
                } label: {
                    ZStack {
                        ZhiweiChronometerDialView(
                            progress: model.timer.progress,
                            isRunning: model.timer.isRunning,
                            isBreakPhase: model.timer.isBreakPhase,
                            isFocusQuietActive: model.isFocusQuietActive,
                            diameter: 60,
                            tickCount: 24,
                            reduceMotion: reduceMotion
                        )
                        JadeIcon(
                            name: model.timer.isRunning ? .pause : .play,
                            size: 16,
                            style: .duoJade,
                            material: .obsidianGold,
                            active: model.timer.isRunning
                        )
                    }
                    .frame(width: 60, height: 60)
                    .contentShape(Circle())
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .focusEffectDisabled()
                .jadeTooltip(resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"), icon: model.timer.isRunning ? .pause : .play)

                VStack(alignment: .leading, spacing: 5) {
                    modeSegmentedTrack(compact: true)

                    HStack(alignment: .center, spacing: 6) {
                        Text(model.timer.displayText)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(model.timer.isRunning ? activeDialAccent : primaryInk)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        Spacer(minLength: 2)

                        iconButton(
                            icon: .resetTransform,
                            tooltip: resolveText("zhiwei.timer.reset"),
                            actionID: model.timerResetActionID,
                            size: 13.5,
                            material: .obsidianGold
                        )
                        iconButton(
                            icon: .focusQuiet,
                            tooltip: resolveText(model.focusQuietEnabled ? "zhiwei.action.focusQuietOff" : "zhiwei.action.focusQuietOn"),
                            actionID: model.focusQuietToggleActionID,
                            size: 13.5,
                            material: model.isFocusQuietActive ? .lavenderViolet : .obsidianGold,
                            active: model.focusQuietEnabled
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Stage 2: Hardware Telemetry Strip (Battery + Mic/Cam Guard + Interactive Volume Fader)
            HStack(spacing: 8) {
                if model.powerEnabled {
                    ZhiweiMicroBatteryCapsule(
                        percentage: model.power.percentage,
                        isCharging: model.power.isCharging,
                        isLowBattery: model.power.isLowBattery,
                        timeRemainingLabel: nil,
                        acFallbackLabel: resolveText("zhiwei.power.ac"),
                        compact: true
                    )
                }
                if model.mediaHardwareEnabled {
                    hardwareGuardBadges(compact: true)
                }
                Spacer(minLength: 2)
                if model.volumeEnabled {
                    tactileVolumeControl(height: 24, compact: true)
                        .frame(width: 112)
                }
            }

            Spacer(minLength: 0)

            // Stage 3: Adaptive Live Activity Dock (AI Agents -> Downloads -> Telemetry Strip)
            if model.agentHooksEnabled, let agent = model.agentSessions.first {
                agentSessionRow(agent, compact: true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .zhiweiWell(
                        cornerRadius: 10,
                        accentGlow: agent.phase == .waitingApproval ? amberGlow : (agent.phase == .error ? cinnabarGlow : nil),
                        reduceTransparency: reduceTransparency
                    )
            } else if model.downloadsEnabled, let dl = model.downloads.first {
                downloadRow(dl, compact: true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .zhiweiWell(cornerRadius: 10, reduceTransparency: reduceTransparency)
            } else {
                environmentTelemetryStrip(compact: true)
            }
        }
    }

    // MARK: - Dedicated Compartment Cockpit (`564 × 248 pt` — 「鎏金墨玉司辰仪」)

    private var compartmentLayout: some View {
        HStack(alignment: .top, spacing: 12) {
            // LEFT SANCTUARY: Precision Obsidian Gold Chronometer Stage (`214 pt`)
            compartmentChronometerStage
                .frame(width: 214)

            // RIGHT CONSOLE: Hardware Telemetry + Sculpted Audio + Live Activity Stage
            VStack(alignment: .leading, spacing: 9) {
                compartmentHardwareStatusRail
                if model.volumeEnabled || hasPeripheralChips {
                    compartmentAudioAndPeripheralsCard
                }
                compartmentLiveActivityCard
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var compartmentChronometerStage: some View {
        let stageGlow: Color? = if model.timer.isRunning {
            model.timer.isBreakPhase ? emeraldGlow : champagne
        } else if model.isFocusQuietActive {
            lavenderGlow
        } else {
            nil
        }

        return VStack(spacing: 10) {
            modeSegmentedTrack(compact: false)

            // Centerpiece Horology Ring
            ZStack {
                ZhiweiChronometerDialView(
                    progress: model.timer.progress,
                    isRunning: model.timer.isRunning,
                    isBreakPhase: model.timer.isBreakPhase,
                    isFocusQuietActive: model.isFocusQuietActive,
                    diameter: 112,
                    tickCount: 36,
                    reduceMotion: reduceMotion
                )

                VStack(spacing: 3) {
                    Text(model.timer.displayText)
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(model.timer.isRunning ? activeDialAccent : primaryInk)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if model.timer.mode == .pomodoro && model.timer.completedCycles > 0 {
                        HStack(spacing: 3) {
                            ForEach(0..<min(4, model.timer.completedCycles), id: \.self) { _ in
                                Circle()
                                    .fill(champagne)
                                    .frame(width: 4, height: 4)
                            }
                            if model.timer.completedCycles > 4 {
                                Text("+\(model.timer.completedCycles - 4)")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(champagne)
                            }
                        }
                    } else {
                        JadeIcon(
                            name: model.isFocusQuietActive ? .focusQuiet : .stopwatch,
                            size: 11,
                            style: .duoJade,
                            material: model.isFocusQuietActive ? .lavenderViolet : .obsidianGold,
                            active: model.timer.isRunning
                        )
                        .opacity(0.75)
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(width: 112, height: 112)

            // Primary Controls Row: Prominent Gold Play/Pause + Reset + Focus Quiet
            HStack(spacing: 7) {
                JadePill(
                    resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"),
                    icon: model.timer.isRunning ? .pause : .play,
                    emphasis: model.timer.isRunning ? .prominent : .soft,
                    material: .obsidianGold,
                    height: 27,
                    horizontalPadding: 10,
                    fullWidth: true,
                    fontSize: 11
                ) {
                    fire(model.timerToggleActionID)
                }

                circularJewelButton(
                    icon: .resetTransform,
                    tooltip: resolveText("zhiwei.timer.reset"),
                    actionID: model.timerResetActionID,
                    material: .obsidianGold,
                    isActive: false
                )

                circularJewelButton(
                    icon: .focusQuiet,
                    tooltip: resolveText(model.focusQuietEnabled ? "zhiwei.action.focusQuietOff" : "zhiwei.action.focusQuietOn"),
                    actionID: model.focusQuietToggleActionID,
                    material: model.isFocusQuietActive ? .lavenderViolet : .obsidianGold,
                    isActive: model.focusQuietEnabled
                )
            }

            // Preset chips (Pomodoro / Timer)
            if model.timer.mode != .stopwatch {
                HStack(spacing: 5) {
                    ForEach([5, 15, 25], id: \.self) { mins in
                        let selected = model.timer.presetMinutes == mins
                        JadePill(
                            String(format: resolveText("zhiwei.timer.presetMinutes"), Int64(mins)),
                            emphasis: selected ? .soft : .regular,
                            material: .obsidianGold,
                            height: 22,
                            horizontalPadding: 6,
                            fullWidth: true,
                            fontSize: 10
                        ) {
                            fire("\(model.timerPresetActionPrefix)\(mins)")
                        }
                    }
                }
            }
        }
        .padding(11)
        .zhiweiWell(cornerRadius: 14, accentGlow: stageGlow, reduceTransparency: reduceTransparency)
    }

    private var compartmentHardwareStatusRail: some View {
        HStack(spacing: 7) {
            if model.powerEnabled {
                ZhiweiMicroBatteryCapsule(
                    percentage: model.power.percentage,
                    isCharging: model.power.isCharging,
                    isLowBattery: model.power.isLowBattery,
                    timeRemainingLabel: model.power.timeRemainingLabel,
                    acFallbackLabel: resolveText("zhiwei.power.ac"),
                    compact: false
                )
            }

            Spacer(minLength: 4)

            if model.networkEnabled {
                networkCompactBadge
            }

            if model.displayEnabled && model.display.externalCount > 0 {
                telemetryMicroPill(
                    icon: .desktop,
                    material: .blueWater,
                    label: "×\(model.display.externalCount)",
                    tint: skyGlow
                )
            }

            if model.inputSourceEnabled && model.isCapsLockOn {
                telemetryMicroPill(
                    icon: .capsLock,
                    material: .amberHoney,
                    label: "CAPS",
                    tint: amberGlow,
                    active: true
                )
            }

            if model.mediaHardwareEnabled {
                hardwareGuardBadges(compact: false)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .zhiweiWell(cornerRadius: 12, reduceTransparency: reduceTransparency)
    }

    private var hasPeripheralChips: Bool {
        (model.bluetoothEnabled && !model.bluetoothDevices.isEmpty)
            || (model.externalVolumesEnabled && !model.externalVolumes.isEmpty)
    }

    private var compartmentAudioAndPeripheralsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.volumeEnabled {
                tactileVolumeControl(height: 28, compact: false)
            }

            // Output route chips + Bluetooth Headset Battery + External Drives
            if !model.audio.outputDevices.isEmpty || hasPeripheralChips {
                HStack(spacing: 5) {
                    if model.volumeEnabled {
                        ForEach(model.audio.outputDevices.prefix(3)) { dev in
                            outputDeviceChip(dev)
                        }
                    }

                    if model.bluetoothEnabled,
                       let bt = model.bluetoothDevices.first,
                       let pct = bt.batterySummaryLabel {
                        HStack(spacing: 4) {
                            JadeIcon(
                                name: .headphones,
                                size: 11.5,
                                style: .duoJade,
                                material: bt.isActiveOutput ? .blueWater : .obsidianGold,
                                active: bt.isActiveOutput
                            )
                            Text(pct)
                                .font(.system(size: 10, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(champagne)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, 7)
                        .frame(height: 23)
                        .background(surfaceFill, in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(surfaceBorder, lineWidth: 0.65))
                        .jadeTooltip(bt.name, icon: .headphones)
                    }

                    if model.externalVolumesEnabled, let vol = model.externalVolumes.first {
                        HStack(spacing: 4) {
                            JadeIcon(name: .externalDrive, size: 11.5, style: .duoJade, material: .blueWater)
                            Text(vol.name)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(primaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if vol.canEject {
                                iconButton(
                                    icon: .xmark,
                                    tooltip: resolveText("zhiwei.disk.ejectShort"),
                                    actionID: model.volumeEjectActionPrefix + vol.id,
                                    size: 9.5,
                                    material: .obsidianGold
                                )
                            }
                        }
                        .padding(.horizontal, 7)
                        .frame(height: 23)
                        .background(surfaceFill, in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(surfaceBorder, lineWidth: 0.65))
                    }

                    Spacer(minLength: 0)
                }
            }
        }
        .padding(10)
        .zhiweiWell(cornerRadius: 12, reduceTransparency: reduceTransparency)
    }

    private var compartmentLiveActivityCard: some View {
        let hasAgents = model.agentHooksEnabled && !model.agentSessions.isEmpty
        let hasDownloads = model.downloadsEnabled && !model.downloads.isEmpty
        let hasWaitingAgent = model.agentSessions.contains(where: { $0.phase == .waitingApproval })

        return VStack(alignment: .leading, spacing: 7) {
            if hasAgents {
                HStack(spacing: 6) {
                    luminousDot(color: hasWaitingAgent ? amberGlow : lavenderGlow, size: 6)
                    Text(resolveText("zhiwei.agent.sessionsTitle"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(secondaryInk)
                    Spacer(minLength: 0)
                    iconButton(
                        icon: .clearRecent,
                        tooltip: resolveText("zhiwei.agent.clearTooltip"),
                        actionID: model.agentClearActionID,
                        size: 12.5,
                        material: .obsidianGold
                    )
                }

                ForEach(model.agentSessions.prefix(hasDownloads ? 2 : 3)) { session in
                    agentSessionRow(session, compact: false)
                }
            }

            if hasDownloads {
                HStack(spacing: 6) {
                    JadeIcon(name: .download, size: 12.5, style: .duoJade, material: .blueWater, active: model.downloads.contains(where: { !$0.isCompleted }))
                    Text(resolveText("zhiwei.downloads.title"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(secondaryInk)
                    Spacer(minLength: 0)
                    if model.downloads.contains(where: \.isCompleted) {
                        iconButton(
                            icon: .clearRecent,
                            tooltip: resolveText("zhiwei.downloads.clear"),
                            actionID: model.downloadClearActionID,
                            size: 12.5,
                            material: .obsidianGold
                        )
                    }
                }
                .padding(.top, hasAgents ? 2 : 0)

                ForEach(model.downloads.prefix(hasAgents ? 1 : 2)) { item in
                    downloadRow(item, compact: false)
                }
            }

            if !hasAgents && !hasDownloads {
                // Calm minimalist standby footer bar (no cluttered empty descriptions)
                HStack(spacing: 8) {
                    if model.agentHooksEnabled {
                        HStack(spacing: 5) {
                            luminousDot(color: model.agentSocketActive ? emeraldGlow : tertiaryInk, size: 5.5)
                            Text(resolveText(model.agentSocketActive ? "zhiwei.agent.settings.socketReady" : "zhiwei.agent.settings.socketIdle"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(model.agentSocketActive ? secondaryInk : tertiaryInk)
                                .lineLimit(1)
                        }
                    } else if model.downloadsEnabled {
                        HStack(spacing: 5) {
                            JadeIcon(name: .download, size: 12.5, style: .duoJade, material: .obsidianGold)
                            Text(resolveText("zhiwei.downloads.idleShort"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(tertiaryInk)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    if model.agentHooksEnabled {
                        iconButton(
                            icon: .agentBot,
                            tooltip: resolveText("zhiwei.agent.copyHookTooltip"),
                            actionID: model.copyAgentHookActionID,
                            size: 13.5,
                            material: .obsidianGold
                        )
                    }
                    iconButton(
                        icon: .refresh,
                        tooltip: resolveText("zhiwei.widget.title"),
                        actionID: model.refreshActionID,
                        size: 13,
                        material: .obsidianGold
                    )
                }
                .padding(.vertical, 2)
            }
        }
        .padding(10)
        .zhiweiWell(
            cornerRadius: 12,
            accentGlow: hasWaitingAgent ? amberGlow : nil,
            reduceTransparency: reduceTransparency
        )
    }

    // MARK: - Reusable Sculpted Controls (Shared DesignSystem `Jade*` Primitives)

    private func modeSegmentedTrack(compact: Bool) -> some View {
        let modes = JadeLivePulseTimerMode.allCases
        let currentIndex = modes.firstIndex(of: model.timer.mode) ?? 0
        return JadeSegmentedControl(
            titles: modes.map { timerModeLabel($0) },
            selection: Binding(
                get: { currentIndex },
                set: { idx in
                    guard modes.indices.contains(idx) else { return }
                    fire(model.timerModeActionPrefix + modes[idx].rawValue)
                }
            ),
            style: .celadon,
            height: compact ? 20 : 22,
            fontSize: compact ? 9.5 : 10,
            maxWidth: compact ? 168 : 194
        )
    }

    private func tactileVolumeControl(height: CGFloat, compact: Bool) -> some View {
        let muted = model.audio.isOutputMuted || Int((model.audio.outputVolume * 100).rounded()) == 0
        return ZhiweiTactileVolumeFader(
            volume: model.audio.outputVolume,
            isMuted: model.audio.isOutputMuted,
            height: height,
            compact: compact,
            muteTooltip: resolveText(muted ? "zhiwei.action.unmuteVolume" : "zhiwei.action.muteVolume"),
            isPreviewMode: model.isPreviewMode,
            reduceMotion: reduceMotion,
            reduceTransparency: reduceTransparency,
            onToggleMute: { fire(model.volumeToggleMuteActionID) },
            onSetVolume: { next in
                fire(model.volumeSetActionPrefix + String(format: "%.3f", next))
            }
        )
    }

    private func outputDeviceChip(_ dev: JadeLivePulseAudioDevice) -> some View {
        JadePill(
            dev.name,
            emphasis: dev.isDefault ? .soft : .regular,
            material: .obsidianGold,
            height: 23,
            horizontalPadding: 8,
            fontSize: 10
        ) {
            fire(model.selectAudioOutputActionPrefix + dev.id)
        }
    }

    private func hardwareGuardBadges(compact: Bool) -> some View {
        HStack(spacing: 5) {
            if model.audio.isCameraInUse {
                HStack(spacing: 3) {
                    luminousDot(color: emeraldGlow, size: 5)
                    JadeIcon(name: .cameraLens, size: compact ? 12.5 : 13.5, style: .duoJade, material: .imperialEmerald, active: true)
                }
                .padding(.horizontal, 5)
                .frame(height: compact ? 20 : 22)
                .background(emeraldGlow.opacity(0.14), in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).strokeBorder(emeraldGlow.opacity(0.32), lineWidth: 0.65))
                .jadeTooltip(resolveText("zhiwei.status.cameraInUse"), icon: .cameraLens)
            }
            Button {
                fire(model.micToggleMuteActionID)
            } label: {
                HStack(spacing: 3.5) {
                    if model.audio.isMicrophoneInUse && !model.audio.isMicrophoneMuted {
                        luminousDot(color: amberGlow, size: 5)
                    }
                    JadeIcon(
                        name: model.audio.isMicrophoneMuted ? .microphoneMuted : .microphone,
                        size: compact ? 12.5 : 13.5,
                        style: .duoJade,
                        material: model.audio.isMicrophoneMuted ? .cinnabarRed : (model.audio.isMicrophoneInUse ? .amberHoney : .obsidianGold),
                        active: model.audio.isMicrophoneInUse || model.audio.isMicrophoneMuted
                    )
                    if !compact {
                        Text(resolveText(model.audio.isMicrophoneMuted ? "zhiwei.wing.mutedShort" : "zhiwei.wing.mic"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(model.audio.isMicrophoneMuted ? cinnabarGlow : primaryInk)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, compact ? 6 : 7.5)
                .frame(height: compact ? 20 : 22)
                .background(
                    model.audio.isMicrophoneMuted
                        ? cinnabarGlow.opacity(0.18)
                        : (model.audio.isMicrophoneInUse ? amberGlow.opacity(0.14) : surfaceFill),
                    in: Capsule(style: .continuous)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            model.audio.isMicrophoneMuted
                                ? cinnabarGlow.opacity(0.42)
                                : (model.audio.isMicrophoneInUse ? amberGlow.opacity(0.35) : surfaceBorder),
                            lineWidth: 0.65
                        )
                )
            }
            .buttonStyle(JadePressableStyle(scale: 0.94))
            .focusEffectDisabled()
            .jadeTooltip(
                resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                icon: model.audio.isMicrophoneMuted ? .microphoneMuted : .microphone
            )
        }
    }

    private var networkCompactBadge: some View {
        let isOffline = !model.network.isOnline
        let icon: JadeIconName = isOffline ? .wifiOffline : (model.network.isVPNActive ? .shield : .wifi)
        let mat: JadeMaterial = isOffline ? .cinnabarRed : (model.network.isVPNActive ? .imperialEmerald : .blueWater)
        let label: String = if isOffline {
            resolveText("zhiwei.wing.offlineShort")
        } else if model.network.isVPNActive {
            "VPN"
        } else {
            networkKindShortLabel(model.network.kind)
        }
        let tint: Color = isOffline ? cinnabarGlow : (model.network.isVPNActive ? emeraldGlow : secondaryInk)
        return telemetryMicroPill(icon: icon, material: mat, label: label, tint: tint, active: isOffline || model.network.isVPNActive)
    }

    private func telemetryMicroPill(
        icon: JadeIconName,
        material: JadeMaterial,
        label: String,
        tint: Color,
        active: Bool = false
    ) -> some View {
        HStack(spacing: 3.5) {
            JadeIcon(name: icon, size: 11.5, style: .duoJade, material: material, active: active)
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 6.5)
        .frame(height: 22)
        .background(surfaceFill, in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(surfaceBorder, lineWidth: 0.65))
    }

    private var compactEnvironmentFootprint: some View {
        HStack(spacing: 4) {
            if model.bluetoothEnabled, let bt = model.bluetoothDevices.first, let pct = bt.batterySummaryLabel {
                JadeIcon(name: .headphones, size: 11.5, style: .duoJade, material: .blueWater)
                Text(pct)
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(champagne)
                    .lineLimit(1)
            } else if model.networkEnabled {
                networkCompactBadge
            } else {
                JadeIcon(name: .zhiweiPulse, size: 11.5, style: .duoJade, material: .obsidianGold)
                Text(resolveText("zhiwei.downloads.idleShort"))
                    .font(.system(size: 10))
                    .foregroundStyle(tertiaryInk)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private func environmentTelemetryStrip(compact: Bool) -> some View {
        HStack(spacing: 5) {
            if model.bluetoothEnabled, let bt = model.bluetoothDevices.first {
                HStack(spacing: 4) {
                    JadeIcon(name: .headphones, size: 11.5, style: .duoJade, material: bt.isActiveOutput ? .blueWater : .obsidianGold, active: bt.isActiveOutput)
                    Text(bt.name)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let pct = bt.batterySummaryLabel {
                        Text(pct)
                            .font(.system(size: 9.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(champagne)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(surfaceFill, in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).strokeBorder(surfaceBorder, lineWidth: 0.65))
            } else if model.externalVolumesEnabled, let vol = model.externalVolumes.first {
                telemetryMicroPill(icon: .externalDrive, material: .blueWater, label: vol.name, tint: primaryInk)
            }

            if model.networkEnabled {
                networkCompactBadge
            }

            if model.displayEnabled && model.display.externalCount > 0 {
                telemetryMicroPill(icon: .desktop, material: .blueWater, label: "×\(model.display.externalCount)", tint: skyGlow)
            }

            if model.inputSourceEnabled && model.isCapsLockOn {
                telemetryMicroPill(icon: .capsLock, material: .amberHoney, label: "CAPS", tint: amberGlow, active: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, compact ? 1 : 0)
    }

    // MARK: - AI Agent & Download Rows

    private func compactAgentPill(_ agent: JadeLivePulseAgentSession) -> some View {
        let dotColor: Color = agentPhaseColor(agent.phase)
        return HStack(spacing: 5) {
            luminousDot(color: dotColor, size: 5.5)
            Text(agent.projectName ?? agent.agentName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(primaryInk)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(minWidth: 0, alignment: .leading)
            Spacer(minLength: 2)
            if let badge = agent.toolName ?? agent.durationLabel {
                Text(badge)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(dotColor)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background(dotColor.opacity(0.11), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(dotColor.opacity(0.28), lineWidth: 0.65))
    }

    private func agentSessionRow(_ session: JadeLivePulseAgentSession, compact: Bool) -> some View {
        let dotColor = agentPhaseColor(session.phase)
        let primaryLabel = session.projectName ?? session.agentName
        let detailLabel = session.toolName ?? session.durationLabel ?? session.summary

        return HStack(spacing: 6) {
            luminousDot(color: dotColor, size: 6)
            Text(primaryLabel)
                .font(.system(size: compact ? 10.5 : 11, weight: .semibold))
                .foregroundStyle(primaryInk)
                .lineLimit(1)
                .truncationMode(.tail)
            if let detail = detailLabel, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 0, alignment: .leading)
            }
            Spacer(minLength: 4)
            if let reqID = session.pendingApprovalRequestID {
                if model.status != .mistRedacted {
                    microActionPill(
                        icon: .check,
                        tint: emeraldGlow,
                        tooltip: resolveText("zhiwei.agent.approve"),
                        actionID: model.agentApproveActionPrefix + reqID
                    )
                }
                microActionPill(
                    icon: .xmark,
                    tint: cinnabarGlow,
                    tooltip: resolveText("zhiwei.agent.deny"),
                    actionID: model.agentDenyActionPrefix + reqID
                )
            }
            if session.canJumpToTerminal {
                iconButton(
                    icon: .terminalBridge,
                    tooltip: resolveText("zhiwei.agent.jumpTerminal"),
                    actionID: model.agentFocusActionPrefix + session.id,
                    size: 13,
                    material: .obsidianGold
                )
            }
        }
    }

    private func compactDownloadLine(_ item: JadeLivePulseDownloadItem) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 4) {
                JadeIcon(
                    name: .download,
                    size: 12,
                    style: .duoJade,
                    material: item.isCompleted ? .imperialEmerald : .blueWater,
                    active: !item.isCompleted
                )
                Text(item.fileName)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 0, alignment: .leading)
                Spacer(minLength: 2)
                if item.isCompleted {
                    HStack(spacing: 3) {
                        if item.canOpen {
                            iconButton(icon: .openExternal, tooltip: resolveText("zhiwei.downloads.open"), actionID: model.downloadOpenActionPrefix + item.id, size: 11.5, material: .obsidianGold, active: true)
                            iconButton(icon: .folderOpen, tooltip: resolveText("zhiwei.downloads.reveal"), actionID: model.downloadRevealActionPrefix + item.id, size: 11.5, material: .obsidianGold)
                        }
                        if item.canCollectToDesk {
                            iconButton(icon: .saveToDesk, tooltip: resolveText("zhiwei.downloads.collect"), actionID: model.downloadCollectActionPrefix + item.id, size: 11.5, material: .obsidianGold)
                        }
                    }
                    .layoutPriority(1)
                } else {
                    Text(item.progress.map { "\(Int(($0 * 100).rounded()))%" } ?? item.bytesLabel)
                        .font(.system(size: 9.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(skyGlow)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            if !item.isCompleted {
                liquidProgressBar(fraction: item.progress ?? 0.45, color: skyGlow, height: 3.5)
            }
        }
    }

    private func downloadRow(_ item: JadeLivePulseDownloadItem, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                JadeIcon(
                    name: .download,
                    size: 13,
                    style: .duoJade,
                    material: item.isCompleted ? .imperialEmerald : .blueWater,
                    active: !item.isCompleted
                )
                Text(item.fileName)
                    .font(.system(size: compact ? 10.5 : 11, weight: .medium))
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 0, alignment: .leading)
                Spacer(minLength: 4)
                if item.isCompleted {
                    HStack(spacing: 4) {
                        if item.canOpen {
                            iconButton(icon: .openExternal, tooltip: resolveText("zhiwei.downloads.open"), actionID: model.downloadOpenActionPrefix + item.id, size: 12.5, material: .obsidianGold, active: true)
                            iconButton(icon: .folderOpen, tooltip: resolveText("zhiwei.downloads.reveal"), actionID: model.downloadRevealActionPrefix + item.id, size: 12.5, material: .obsidianGold)
                        }
                        if item.canCollectToDesk {
                            iconButton(icon: .saveToDesk, tooltip: resolveText("zhiwei.downloads.collect"), actionID: model.downloadCollectActionPrefix + item.id, size: 12.5, material: .obsidianGold)
                        }
                    }
                    .layoutPriority(1)
                } else {
                    Text(item.speedLabel ?? item.bytesLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(skyGlow)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            if !item.isCompleted {
                liquidProgressBar(fraction: item.progress ?? 0.45, color: skyGlow, height: 4)
            }
        }
    }

    // MARK: - Micro Primitives

    private func liquidProgressBar(fraction: Double, color: Color, height: CGFloat) -> some View {
        let clamped = min(1.0, max(0.0, fraction))
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.10))
                if clamped > 0.001 {
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.75), color],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(height, proxy.size.width * CGFloat(clamped)))
                }
            }
        }
        .frame(height: height)
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: clamped)
    }

    private func circularJewelButton(
        icon: JadeIconName,
        tooltip: String,
        actionID: String,
        material: JadeMaterial,
        isActive: Bool
    ) -> some View {
        JadeCircleButton(
            icon: icon,
            label: tooltip,
            size: 27,
            selected: isActive,
            tint: material
        ) {
            fire(actionID)
        }
    }

    private func microActionPill(
        icon: JadeIconName,
        tint: Color,
        tooltip: String,
        actionID: String
    ) -> some View {
        JadeIconButton(
            icon: icon,
            title: tooltip,
            selected: false,
            size: 21,
            standAlone: true,
            tint: tint == emeraldGlow ? .imperialEmerald : .cinnabarRed
        ) {
            fire(actionID)
        }
    }

    private func iconButton(
        icon: JadeIconName,
        tooltip: String,
        actionID: String,
        size: CGFloat,
        material: JadeMaterial,
        active: Bool = false
    ) -> some View {
        Button {
            fire(actionID)
        } label: {
            JadeIcon(name: icon, size: size, style: .duoJade, material: material, active: active)
                .frame(width: max(17, size + 4), height: max(17, size + 4))
                .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeHoverTrigger()
        .jadeTooltip(tooltip, icon: icon)
    }

    private func luminousDot(color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: color.opacity(0.65), radius: 2.5)
    }

    private func agentPhaseColor(_ phase: JadeLivePulseAgentPhase) -> Color {
        switch phase {
        case .waitingApproval: amberGlow
        case .done: emeraldGlow
        case .error: cinnabarGlow
        case .thinking, .tool: lavenderGlow
        case .idle: tertiaryInk
        }
    }

    private func networkKindShortLabel(_ kind: JadeLivePulseNetworkKind) -> String {
        switch kind {
        case .wifi: resolveText("zhiwei.network.wifi")
        case .wired: resolveText("zhiwei.network.wired")
        case .hotspot: resolveText("zhiwei.network.hotspot")
        case .offline: resolveText("zhiwei.network.offline")
        case .other: resolveText("zhiwei.network.other")
        }
    }

    private func timerModeLabel(_ mode: JadeLivePulseTimerMode) -> String {
        switch mode {
        case .pomodoro: resolveText("zhiwei.timer.mode.pomodoro")
        case .timer: resolveText("zhiwei.timer.mode.timer")
        case .stopwatch: resolveText("zhiwei.timer.mode.stopwatch")
        }
    }

    private func fire(_ actionID: String) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }
}
