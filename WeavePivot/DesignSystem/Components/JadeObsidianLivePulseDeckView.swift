import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Obsidian Gold (`鎏金墨玉`) & Liquid Celadon Jade renderer for `JadeDeclarativeNode.livePulseDeck` (`知微`, ADR-034).
/// Tailored across all five Island footprints (`1×1`, `2×1`, `1×2`, `2×2`, and dedicated compartment)
/// with strict zero-overflow Bento budgets, interactive Timer/Pomodoro/Stopwatch, Power/Charging,
/// Camera/Mic status & one-click mute, Volume observation & output routing, and live Browser Downloads.
public struct JadeObsidianLivePulseDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeLivePulseDeckModel
    public let crownColor: Color
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeLivePulseDeckModel,
        crownColor: Color = Color(red: 0.902, green: 0.812, blue: 0.627),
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

    // MARK: - Obsidian Gold Palette

    private var champagne: Color { Color(red: 0.902, green: 0.812, blue: 0.627) }
    private var primaryInk: Color { Color(red: 0.968, green: 0.953, blue: 0.918) }
    private var secondaryInk: Color { Color(red: 0.720, green: 0.694, blue: 0.646) }
    private var tertiaryInk: Color { Color(red: 0.545, green: 0.518, blue: 0.470) }
    private var emeraldGlow: Color { Color(red: 0.34, green: 0.78, blue: 0.60) }
    private var cinnabarGlow: Color { Color(red: 0.89, green: 0.38, blue: 0.34) }
    private var blueGlow: Color { Color(red: 0.42, green: 0.74, blue: 0.92) }
    private var surfaceFill: Color { Color.white.opacity(0.06) }
    private var surfaceBorder: Color { Color.white.opacity(0.09) }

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
    }

    // MARK: - 1×1 Compact Tile (Budget ≤ 124 × 80 pt)

    private var compact1x1Layout: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                if model.audio.isCameraInUse {
                    statusDot(color: emeraldGlow)
                }
                if model.audio.isMicrophoneInUse || model.audio.isMicrophoneMuted {
                    iconButton(
                        icon: model.audio.isMicrophoneMuted ? .microphoneMuted : .microphone,
                        tooltip: resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                        actionID: model.micToggleMuteActionID,
                        size: 14,
                        material: model.audio.isMicrophoneMuted ? .cinnabarRed : .obsidianGold,
                        active: model.audio.isMicrophoneInUse || model.audio.isMicrophoneMuted
                    )
                } else {
                    JadeIcon(name: .zhiweiPulse, size: 14, style: .duoJade, material: .obsidianGold)
                        .frame(width: 18, height: 18)
                }
                Spacer(minLength: 2)
                if model.powerEnabled, let pct = model.power.percentage {
                    HStack(spacing: 2) {
                        JadeIcon(
                            name: .batteryCharge,
                            size: 12.5,
                            style: .duoJade,
                            material: batteryMaterial,
                            active: model.power.isCharging || model.power.isLowBattery
                        )
                        Text("\(pct)%")
                            .font(.system(size: 10.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(batteryTextColor)
                            .contentTransition(.numericText())
                    }
                }
            }

            Spacer(minLength: 0)

            if let activeDownload = model.downloads.first(where: { !$0.isCompleted }), model.downloadsEnabled {
                VStack(alignment: .leading, spacing: 4) {
                    Text(activeDownload.fileName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                    progressTrack(fraction: activeDownload.progress ?? 0.45, color: blueGlow, height: 3.5)
                }
            } else {
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(model.timer.displayText)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(model.timer.isRunning ? crownColor : primaryInk)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 2)
                    iconButton(
                        icon: model.timer.isRunning ? .pause : .play,
                        tooltip: resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"),
                        actionID: model.timerToggleActionID,
                        size: 14,
                        material: .obsidianGold,
                        active: model.timer.isRunning
                    )
                }
            }
        }
    }

    // MARK: - 2×1 Wide Tile (Budget ≤ 282 × 80 pt)

    private var wide2x1Layout: some View {
        HStack(spacing: 10) {
            // Left: Focus Timer / Stopwatch / Pomodoro focal control
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    JadeIcon(
                        name: .stopwatch,
                        size: 13.5,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: model.timer.isRunning
                    )
                    Text(timerModeLabel(model.timer.mode))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    iconButton(
                        icon: model.timer.isRunning ? .pause : .play,
                        tooltip: resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"),
                        actionID: model.timerToggleActionID,
                        size: 14,
                        material: .obsidianGold,
                        active: model.timer.isRunning
                    )
                    iconButton(
                        icon: .resetTransform,
                        tooltip: resolveText("zhiwei.timer.reset"),
                        actionID: model.timerResetActionID,
                        size: 13,
                        material: .obsidianGold
                    )
                }

                Text(model.timer.displayText)
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(model.timer.isRunning ? crownColor : primaryInk)
                    .contentTransition(.numericText())
                    .lineLimit(1)

                progressTrack(fraction: model.timer.progress, color: crownColor, height: 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right: Live Power + Mic/Cam + Active/Recent Download OR Volume capsule stack
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    if model.powerEnabled {
                        powerBadgeCompact
                    }
                    if model.downloadsEnabled, model.downloads.first != nil, model.volumeEnabled {
                        compactVolumeBadge
                    }
                    Spacer(minLength: 2)
                    if model.mediaHardwareEnabled {
                        if model.audio.isCameraInUse {
                            JadeIcon(name: .cameraLens, size: 14, style: .duoJade, material: .imperialEmerald, active: true)
                                .jadeTooltip(resolveText("zhiwei.status.cameraInUse"), icon: .cameraLens)
                        }
                        iconButton(
                            icon: model.audio.isMicrophoneMuted ? .microphoneMuted : .microphone,
                            tooltip: resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                            actionID: model.micToggleMuteActionID,
                            size: 14.5,
                            material: model.audio.isMicrophoneMuted ? .cinnabarRed : (model.audio.isMicrophoneInUse ? .amberHoney : .obsidianGold),
                            active: model.audio.isMicrophoneInUse || model.audio.isMicrophoneMuted
                        )
                    }
                }

                if model.downloadsEnabled, let dl = model.downloads.first {
                    compactDownloadLine(dl)
                } else if model.volumeEnabled {
                    compactVolumeStrip
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 1×2 Tall Tile (Budget ≤ 124 × 190 pt)

    private var tall1x2Layout: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top: Timer block
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    JadeIcon(name: .stopwatch, size: 13.5, style: .duoJade, material: .obsidianGold, active: model.timer.isRunning)
                    Text(timerModeLabel(model.timer.mode))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    iconButton(
                        icon: model.timer.isRunning ? .pause : .play,
                        tooltip: resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"),
                        actionID: model.timerToggleActionID,
                        size: 14,
                        material: .obsidianGold,
                        active: model.timer.isRunning
                    )
                }
                Text(model.timer.displayText)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(model.timer.isRunning ? crownColor : primaryInk)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                progressTrack(fraction: model.timer.progress, color: crownColor, height: 3)
            }

            // Middle: Power + Mic/Cam + Volume
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    if model.powerEnabled {
                        powerBadgeCompact
                    }
                    Spacer(minLength: 2)
                    if model.mediaHardwareEnabled {
                        if model.audio.isCameraInUse {
                            JadeIcon(name: .cameraLens, size: 13.5, style: .duoJade, material: .imperialEmerald, active: true)
                        }
                        iconButton(
                            icon: model.audio.isMicrophoneMuted ? .microphoneMuted : .microphone,
                            tooltip: resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                            actionID: model.micToggleMuteActionID,
                            size: 14,
                            material: model.audio.isMicrophoneMuted ? .cinnabarRed : .obsidianGold,
                            active: model.audio.isMicrophoneInUse || model.audio.isMicrophoneMuted
                        )
                    }
                }
                if model.volumeEnabled {
                    compactVolumeStrip
                }
            }

            Spacer(minLength: 0)

            // Bottom: Active/recent download
            if model.downloadsEnabled, let dl = model.downloads.first {
                compactDownloadLine(dl)
            } else {
                HStack(spacing: 4) {
                    JadeIcon(name: .download, size: 12.5, style: .duoJade, material: .obsidianGold)
                    Text(resolveText("zhiwei.downloads.idleShort"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(tertiaryInk)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - 2×2 Canvas Tile (Budget ≤ 282 × 190 pt)

    private var canvas2x2Layout: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Row 1: Timer + Mode Switcher + Controls
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        ForEach(JadeLivePulseTimerMode.allCases, id: \.self) { mode in
                            pillChip(
                                title: timerModeLabel(mode),
                                selected: model.timer.mode == mode,
                                actionID: model.timerModeActionPrefix + mode.rawValue
                            )
                        }
                    }
                    Text(model.timer.displayText)
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(model.timer.isRunning ? crownColor : primaryInk)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    iconButton(
                        icon: model.timer.isRunning ? .pause : .play,
                        tooltip: resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"),
                        actionID: model.timerToggleActionID,
                        size: 17,
                        material: .obsidianGold,
                        active: model.timer.isRunning
                    )
                    iconButton(
                        icon: .resetTransform,
                        tooltip: resolveText("zhiwei.timer.reset"),
                        actionID: model.timerResetActionID,
                        size: 15,
                        material: .obsidianGold
                    )
                    iconButton(
                        icon: .focusQuiet,
                        tooltip: resolveText(model.focusQuietEnabled ? "zhiwei.action.focusQuietOff" : "zhiwei.action.focusQuietOn"),
                        actionID: model.focusQuietToggleActionID,
                        size: 14.5,
                        material: model.isFocusQuietActive ? .lavenderViolet : .obsidianGold,
                        active: model.focusQuietEnabled
                    )
                }
            }

            // Row 2: Power + Mic/Cam + Volume
            HStack(spacing: 8) {
                if model.powerEnabled {
                    powerBadgeCompact
                }
                if model.mediaHardwareEnabled {
                    hardwareGuardBadges
                }
                Spacer(minLength: 4)
                if model.volumeEnabled {
                    compactVolumeStrip
                        .frame(maxWidth: 124)
                }
            }

            Spacer(minLength: 0)

            // Row 3: Live / Recent Browser Download or Phase 2 Environment Strip
            if model.downloadsEnabled, let dl = model.downloads.first {
                downloadRow(dl, compact: true)
            } else if hasPhase2SummaryContent {
                phase2StatusStrip(compact: true)
            } else if model.downloadsEnabled {
                HStack(spacing: 6) {
                    JadeIcon(name: .download, size: 13.5, style: .duoJade, material: .obsidianGold)
                    Text(resolveText("zhiwei.downloads.idle"))
                        .font(.system(size: 11))
                        .foregroundStyle(tertiaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(surfaceFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
    }

    // MARK: - Dedicated Compartment Cockpit (~492 × 236 pt)

    private var compartmentLayout: some View {
        HStack(alignment: .top, spacing: 14) {
            // Left column: Focus Timer / Stopwatch / Pomodoro
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(JadeLivePulseTimerMode.allCases, id: \.self) { mode in
                        pillChip(
                            title: timerModeLabel(mode),
                            selected: model.timer.mode == mode,
                            actionID: model.timerModeActionPrefix + mode.rawValue
                        )
                    }
                    Spacer(minLength: 0)
                    if model.agentHooksEnabled {
                        iconButton(
                            icon: .agentBot,
                            tooltip: resolveText("zhiwei.agent.copyHookTooltip"),
                            actionID: model.copyAgentHookActionID,
                            size: 15,
                            material: model.agentSessions.contains(where: \.phase.isActiveWork) ? .lavenderViolet : .obsidianGold,
                            active: model.agentSessions.contains(where: \.phase.isActiveWork)
                        )
                    }
                    iconButton(
                        icon: .focusQuiet,
                        tooltip: resolveText(model.focusQuietEnabled ? "zhiwei.action.focusQuietOff" : "zhiwei.action.focusQuietOn"),
                        actionID: model.focusQuietToggleActionID,
                        size: 15,
                        material: model.isFocusQuietActive ? .lavenderViolet : .obsidianGold,
                        active: model.focusQuietEnabled
                    )
                }

                HStack(alignment: .center, spacing: 8) {
                    Text(model.timer.displayText)
                        .font(.system(size: 32, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(model.timer.isRunning ? crownColor : primaryInk)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Spacer(minLength: 4)

                    iconButton(
                        icon: model.timer.isRunning ? .pause : .play,
                        tooltip: resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start"),
                        actionID: model.timerToggleActionID,
                        size: 20,
                        material: .obsidianGold,
                        active: model.timer.isRunning
                    )
                    iconButton(
                        icon: .resetTransform,
                        tooltip: resolveText("zhiwei.timer.reset"),
                        actionID: model.timerResetActionID,
                        size: 17,
                        material: .obsidianGold
                    )
                }

                progressTrack(fraction: model.timer.progress, color: crownColor, height: 4)

                if model.timer.mode != .stopwatch {
                    HStack(spacing: 5) {
                        ForEach([5, 15, 25], id: \.self) { mins in
                            pillChip(
                                title: "\(mins)m",
                                selected: model.timer.presetMinutes == mins,
                                actionID: "\(model.timerPresetActionPrefix)\(mins)"
                            )
                        }
                        Spacer(minLength: 0)
                        if model.timer.mode == .pomodoro && model.timer.completedCycles > 0 {
                            Text("×\(model.timer.completedCycles)")
                                .font(.system(size: 10.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(crownColor)
                        }
                    }
                }

                JadeDivider()
                    .opacity(0.55)

                // Power + Mic / Cam row
                HStack(spacing: 8) {
                    if model.powerEnabled {
                        powerBadgeFull
                    }
                    Spacer(minLength: 4)
                    if model.mediaHardwareEnabled {
                        hardwareGuardBadges
                    }
                }

                if hasPhase2SummaryContent {
                    phase2StatusStrip(compact: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right column: Volume & Output Devices + Live Browser Downloads
            VStack(alignment: .leading, spacing: 8) {
                if model.volumeEnabled {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            compactVolumeStrip
                        }
                        if !model.audio.outputDevices.isEmpty {
                            HStack(spacing: 4) {
                                ForEach(model.audio.outputDevices.prefix(3)) { dev in
                                    pillChip(
                                        title: dev.name,
                                        selected: dev.isDefault,
                                        actionID: model.selectAudioOutputActionPrefix + dev.id
                                    )
                                }
                            }
                        } else if !model.audio.outputDeviceName.isEmpty {
                            Text(model.audio.outputDeviceName)
                                .font(.system(size: 10.5))
                                .foregroundStyle(secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    .padding(8)
                    .background(surfaceFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if model.downloadsEnabled {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            JadeIcon(name: .download, size: 13.5, style: .duoJade, material: .obsidianGold)
                            Text(resolveText("zhiwei.downloads.title"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(secondaryInk)
                            Spacer(minLength: 0)
                            if model.downloads.contains(where: \.isCompleted) {
                                iconButton(
                                    icon: .clearRecent,
                                    tooltip: resolveText("zhiwei.downloads.clear"),
                                    actionID: model.downloadClearActionID,
                                    size: 13.5,
                                    material: .obsidianGold
                                )
                            }
                        }
                        if model.downloads.isEmpty {
                            Text(resolveText("zhiwei.downloads.idle"))
                                .font(.system(size: 11))
                                .foregroundStyle(tertiaryInk)
                                .lineLimit(1)
                                .padding(.vertical, 6)
                        } else {
                            ForEach(model.downloads.prefix(2)) { item in
                                downloadRow(item, compact: false)
                            }
                        }
                    }
                    .padding(8)
                    .background(surfaceFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Reusable Obsidian Gold Atoms

    private var batteryMaterial: JadeMaterial {
        if model.power.isLowBattery { return .cinnabarRed }
        if model.power.isCharging { return .imperialEmerald }
        return .obsidianGold
    }

    private var batteryTextColor: Color {
        if model.power.isLowBattery { return cinnabarGlow }
        if model.power.isCharging { return emeraldGlow }
        return primaryInk
    }

    private var hasPhase2SummaryContent: Bool {
        (model.agentHooksEnabled && !model.agentSessions.isEmpty)
            || (model.externalVolumesEnabled && !model.externalVolumes.isEmpty)
            || (model.bluetoothEnabled && !model.bluetoothDevices.isEmpty)
            || model.networkEnabled
            || (model.displayEnabled && model.display.externalCount > 0)
            || (model.inputSourceEnabled && model.isCapsLockOn)
    }

    @ViewBuilder
    private func phase2StatusStrip(compact: Bool) -> some View {
        HStack(spacing: 6) {
            if model.agentHooksEnabled, let agent = model.agentSessions.first {
                let isWaiting = agent.phase == .waitingApproval
                let isDone = agent.phase == .done
                let isErr = agent.phase == .error
                let agentMat: JadeMaterial = isWaiting ? .amberHoney : (isErr ? .cinnabarRed : (isDone ? .imperialEmerald : .lavenderViolet))
                let badgeText = agent.toolName ?? (isWaiting ? resolveText("zhiwei.agent.waitingShort") : agent.agentName)
                HStack(spacing: 4) {
                    JadeIcon(name: .agentBot, size: 12.5, style: .duoJade, material: agentMat, active: agent.phase.isActiveWork)
                    Text(badgeText)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isWaiting ? crownColor : (isErr ? cinnabarGlow : primaryInk))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(surfaceFill, in: Capsule())
            } else if model.externalVolumesEnabled, let vol = model.externalVolumes.first {
                HStack(spacing: 4) {
                    JadeIcon(name: .externalDrive, size: 12.5, style: .duoJade, material: .blueWater)
                    Text(vol.name)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if vol.canEject && !compact {
                        iconButton(
                            icon: .xmark,
                            tooltip: resolveText("zhiwei.disk.ejectShort"),
                            actionID: model.volumeEjectActionPrefix + vol.id,
                            size: 10,
                            material: .obsidianGold
                        )
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(surfaceFill, in: Capsule())
            } else if model.bluetoothEnabled, let bt = model.bluetoothDevices.first {
                HStack(spacing: 4) {
                    JadeIcon(
                        name: .headphones,
                        size: 12.5,
                        style: .duoJade,
                        material: bt.isActiveOutput ? .blueWater : .obsidianGold,
                        active: bt.isActiveOutput
                    )
                    Text(bt.name)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let pctLabel = bt.batterySummaryLabel {
                        Text(pctLabel)
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(crownColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(surfaceFill, in: Capsule())
            }

            if model.networkEnabled {
                let isOffline = !model.network.isOnline
                let netIcon: JadeIconName = isOffline
                    ? .wifiOffline
                    : (model.network.isVPNActive ? .shield : .wifi)
                let netMaterial: JadeMaterial = isOffline
                    ? .cinnabarRed
                    : (model.network.isVPNActive ? .imperialEmerald : .blueWater)
                let netLabel: String = if isOffline {
                    resolveText("zhiwei.wing.offlineShort")
                } else if model.network.isVPNActive {
                    "VPN"
                } else {
                    networkKindShortLabel(model.network.kind)
                }
                HStack(spacing: 3.5) {
                    JadeIcon(
                        name: netIcon,
                        size: 12,
                        style: .duoJade,
                        material: netMaterial,
                        active: isOffline || model.network.isVPNActive
                    )
                    Text(netLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isOffline ? cinnabarGlow : (model.network.isVPNActive ? emeraldGlow : secondaryInk))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(surfaceFill, in: Capsule())
            }

            if model.displayEnabled && model.display.externalCount > 0 {
                HStack(spacing: 3.5) {
                    JadeIcon(name: .desktop, size: 12, style: .duoJade, material: .blueWater)
                    Text(compact ? "×\(model.display.externalCount)" : (model.display.primaryExternalSummary ?? "×\(model.display.externalCount)"))
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(surfaceFill, in: Capsule())
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, compact ? 2 : 0)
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

    private var powerBadgeCompact: some View {
        HStack(spacing: 4) {
            JadeIcon(
                name: .batteryCharge,
                size: 14,
                style: .duoJade,
                material: batteryMaterial,
                active: model.power.isCharging || model.power.isLowBattery
            )
            Text(model.power.percentage.map { "\($0)%" } ?? resolveText("zhiwei.power.ac"))
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(batteryTextColor)
                .contentTransition(.numericText())
        }
    }

    private var powerBadgeFull: some View {
        HStack(spacing: 5) {
            JadeIcon(
                name: .batteryCharge,
                size: 15,
                style: .duoJade,
                material: batteryMaterial,
                active: model.power.isCharging || model.power.isLowBattery
            )
            Text(model.power.percentage.map { "\($0)%" } ?? resolveText("zhiwei.power.ac"))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(batteryTextColor)
                .contentTransition(.numericText())
            if let rem = model.power.timeRemainingLabel {
                Text(rem)
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .foregroundStyle(tertiaryInk)
            }
        }
    }

    private var hardwareGuardBadges: some View {
        HStack(spacing: 5) {
            if model.audio.isCameraInUse {
                HStack(spacing: 3) {
                    statusDot(color: emeraldGlow)
                    JadeIcon(name: .cameraLens, size: 14, style: .duoJade, material: .imperialEmerald, active: true)
                }
                .jadeTooltip(resolveText("zhiwei.status.cameraInUse"), icon: .cameraLens)
            }
            Button {
                fire(model.micToggleMuteActionID)
            } label: {
                HStack(spacing: 4) {
                    if model.audio.isMicrophoneInUse && !model.audio.isMicrophoneMuted {
                        statusDot(color: crownColor)
                    }
                    JadeIcon(
                        name: model.audio.isMicrophoneMuted ? .microphoneMuted : .microphone,
                        size: 14.5,
                        style: .duoJade,
                        material: model.audio.isMicrophoneMuted ? .cinnabarRed : (model.audio.isMicrophoneInUse ? .amberHoney : .obsidianGold),
                        active: model.audio.isMicrophoneInUse || model.audio.isMicrophoneMuted
                    )
                    Text(resolveText(model.audio.isMicrophoneMuted ? "zhiwei.wing.mutedShort" : "zhiwei.wing.mic"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(model.audio.isMicrophoneMuted ? cinnabarGlow : primaryInk)
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(
                    (model.audio.isMicrophoneMuted ? cinnabarGlow.opacity(0.18) : surfaceFill),
                    in: Capsule(style: .continuous)
                )
            }
            .buttonStyle(JadePressableStyle(scale: 0.94))
            .focusEffectDisabled()
            .jadeCursor(.pointer)
            .jadeTooltip(
                resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                icon: model.audio.isMicrophoneMuted ? .microphoneMuted : .microphone
            )
        }
    }

    private var compactVolumeStrip: some View {
        let pct = Int((model.audio.outputVolume * 100).rounded())
        let muted = model.audio.isOutputMuted || pct == 0
        return HStack(spacing: 5) {
            iconButton(
                icon: muted ? .volumeMuted : .volume,
                tooltip: resolveText(muted ? "zhiwei.action.unmuteVolume" : "zhiwei.action.muteVolume"),
                actionID: model.volumeToggleMuteActionID,
                size: 14,
                material: muted ? .lavenderViolet : .blueWater,
                active: !muted
            )
            iconButton(
                icon: .minus,
                tooltip: resolveText("zhiwei.action.volumeDown"),
                actionID: model.volumeStepDownActionID,
                size: 11.5,
                material: .obsidianGold
            )
            progressTrack(fraction: muted ? 0 : model.audio.outputVolume, color: muted ? tertiaryInk : crownColor, height: 4)
            iconButton(
                icon: .plus,
                tooltip: resolveText("zhiwei.action.volumeUp"),
                actionID: model.volumeStepUpActionID,
                size: 11.5,
                material: .obsidianGold
            )
            Text("\(pct)%")
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(muted ? tertiaryInk : secondaryInk)
                .contentTransition(.numericText())
                .frame(minWidth: 28, alignment: .trailing)
        }
    }

    private var compactVolumeBadge: some View {
        let pct = Int((model.audio.outputVolume * 100).rounded())
        let muted = model.audio.isOutputMuted || pct == 0
        return Button {
            fire(model.volumeToggleMuteActionID)
        } label: {
            HStack(spacing: 2.5) {
                JadeIcon(
                    name: muted ? .volumeMuted : .volume,
                    size: 12.5,
                    style: .duoJade,
                    material: muted ? .lavenderViolet : .blueWater,
                    active: !muted
                )
                Text("\(pct)%")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(muted ? tertiaryInk : secondaryInk)
                    .contentTransition(.numericText())
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeCursor(.pointer)
        .jadeTooltip(resolveText(muted ? "zhiwei.action.unmuteVolume" : "zhiwei.action.muteVolume"), icon: muted ? .volumeMuted : .volume)
    }

    private func compactDownloadLine(_ item: JadeLivePulseDownloadItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                JadeIcon(name: .download, size: 12.5, style: .duoJade, material: item.isCompleted ? .imperialEmerald : .blueWater, active: !item.isCompleted)
                Text(item.fileName)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 0, alignment: .leading)
                Spacer(minLength: 2)
                if !item.isCompleted {
                    Text(item.progress.map { "\(Int(($0 * 100).rounded()))%" } ?? item.bytesLabel)
                        .font(.system(size: 9.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            if item.isCompleted {
                HStack(spacing: 4) {
                    if item.canOpen {
                        iconButton(
                            icon: .openExternal,
                            tooltip: resolveText("zhiwei.downloads.open"),
                            actionID: model.downloadOpenActionPrefix + item.id,
                            size: 12.5,
                            material: .obsidianGold,
                            active: true
                        )
                        iconButton(
                            icon: .folderOpen,
                            tooltip: resolveText("zhiwei.downloads.reveal"),
                            actionID: model.downloadRevealActionPrefix + item.id,
                            size: 12.5,
                            material: .obsidianGold
                        )
                    }
                    if item.canCollectToDesk {
                        iconButton(
                            icon: .saveToDesk,
                            tooltip: resolveText("zhiwei.downloads.collect"),
                            actionID: model.downloadCollectActionPrefix + item.id,
                            size: 12.5,
                            material: .obsidianGold
                        )
                    }
                    Spacer(minLength: 0)
                    if model.agentHooksEnabled {
                        iconButton(
                            icon: .agentBot,
                            tooltip: resolveText("zhiwei.agent.copyHookTooltip"),
                            actionID: model.copyAgentHookActionID,
                            size: 15,
                            material: model.agentSessions.contains(where: \.phase.isActiveWork) ? .lavenderViolet : .obsidianGold,
                            active: model.agentSessions.contains(where: \.phase.isActiveWork)
                        )
                    }
                    iconButton(
                        icon: .focusQuiet,
                        tooltip: resolveText(model.focusQuietEnabled ? "zhiwei.action.focusQuietOff" : "zhiwei.action.focusQuietOn"),
                        actionID: model.focusQuietToggleActionID,
                        size: 15,
                        material: model.isFocusQuietActive ? .lavenderViolet : .obsidianGold,
                        active: model.focusQuietEnabled
                    )
                }
            } else {
                progressTrack(fraction: item.progress ?? 0.45, color: blueGlow, height: 3)
            }
        }
    }

    private func downloadRow(_ item: JadeLivePulseDownloadItem, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                JadeIcon(
                    name: .download,
                    size: 13.5,
                    style: .duoJade,
                    material: item.isCompleted ? .imperialEmerald : .blueWater,
                    active: !item.isCompleted
                )
                Text(item.fileName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                    .frame(minWidth: 0, alignment: .leading)
                Spacer(minLength: 4)
                if item.isCompleted {
                    HStack(spacing: 3) {
                        if item.canOpen {
                            iconButton(
                                icon: .openExternal,
                                tooltip: resolveText("zhiwei.downloads.open"),
                                actionID: model.downloadOpenActionPrefix + item.id,
                                size: 13,
                                material: .obsidianGold
                            )
                        }
                        if item.canOpen {
                            iconButton(
                                icon: .folderOpen,
                                tooltip: resolveText("zhiwei.downloads.reveal"),
                                actionID: model.downloadRevealActionPrefix + item.id,
                                size: 13,
                                material: .obsidianGold
                            )
                        }
                        if item.canCollectToDesk {
                            iconButton(
                                icon: .saveToDesk,
                                tooltip: resolveText("zhiwei.downloads.collect"),
                                actionID: model.downloadCollectActionPrefix + item.id,
                                size: 13,
                                material: .obsidianGold
                            )
                        }
                    }
                    .layoutPriority(1)
                } else {
                    Text(item.speedLabel ?? item.bytesLabel)
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            if !item.isCompleted {
                progressTrack(fraction: item.progress ?? 0.45, color: blueGlow, height: 3.5)
            }
        }
        .padding(.horizontal, compact ? 7 : 4)
        .padding(.vertical, compact ? 5 : 3)
        .background(compact ? surfaceFill : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func progressTrack(fraction: Double, color: Color, height: CGFloat) -> some View {
        let clamped = min(1.0, max(0.0, fraction))
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.11))
                Capsule(style: .continuous)
                    .fill(color)
                    .frame(width: max(clamped > 0 ? height : 0, proxy.size.width * CGFloat(clamped)))
            }
        }
        .frame(height: height)
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: clamped)
    }

    private func pillChip(title: String, selected: Bool, actionID: String) -> some View {
        Button {
            fire(actionID)
        } label: {
            Text(title)
                .font(.system(size: 10, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? champagne : secondaryInk)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    selected ? champagne.opacity(0.18) : surfaceFill,
                    in: Capsule(style: .continuous)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(selected ? champagne.opacity(0.45) : surfaceBorder, lineWidth: 0.75)
                )
        }
        .buttonStyle(JadePressableStyle(scale: 0.95))
        .focusEffectDisabled()
        .jadeCursor(.pointer)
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
                .frame(width: max(18, size + 4), height: max(18, size + 4))
                .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeHoverTrigger()
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip, icon: icon)
    }

    private func statusDot(color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 5.5, height: 5.5)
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
