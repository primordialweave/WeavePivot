import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Independent Zhiwei Compartment (`独立知微舱` · State 01 司辰驾驶舱 ↔ State 02 灵枢审批闸门)

/// Self-framed double-gold CNC satin obsidian telemetry cockpit matching Prototype Image 2:
/// - **State 01 (`Quiet Telemetry Cockpit`, `~172 pt`)**:
///   - Left bay: Crowned Tri-Compax chronograph (`24:18`, top-left knurled crown starts/pauses timer; tapping dial toggles mode/preset drawer).
///   - Center bolted bay: `ZHIWEI COMPARTMENT`, `VOLUME 72%` & `DISPLAY 85%` (`—` locked if non-controllable) turned-brass disc sliders with watchmaker graduations.
///   - Right bolted bay: `MIC` & `QUIET` 3D brass toggle switches flanked by miniature red/green jewels + bottom molten-gold battery trough.
/// - **State 02 (`Live Pulse Alert — Deployed Approval Gate`, equal `~172 pt` height)**:
///   - Left chronograph ignites a blazing static warm-amber Approval Halo (`0 fps` idle).
///   - Center telemetry sliders are mechanically half-occluded by a sculpted matte-obsidian ribbed shutter door sliding in from the right.
///   - Right bay morphs into `AGENT ACTION · CONFIRM` hosting twin guarded CNC aviation toggle gates: Cinnabar Red `DENY` & Imperial Emerald `ALLOW`.
/// - **On-Demand Drawers (Decision A1)**:
///   - Optional Chronometer Mode & Preset Drawer (tapped via left dial face).
///   - Automatic Peripherals & Downloads Silk Tray when live downloads / disks / Bluetooth headsets exist (zero vertical footprint when idle!).
struct ZhiweiCompartmentDeckView: View {
    let model: JadeLivePulseDeckModel
    let style: ZhiweiInstrumentStyle
    let effectiveVolume: Double
    let effectiveBrightness: Double
    let canControlBrightness: Bool
    let pendingApproval: JadeLivePulseAgentSession?
    let isApprovalGateActive: Bool
    @Binding var isChronoDrawerOpen: Bool
    @Binding var isPeripheralsExpanded: Bool
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onActionID: (String) -> Void
    let onSetVolume: (Double) -> Void
    let onSetBrightness: (Double) -> Void

    private var hasLiveAuxiliaryItems: Bool {
        guard !model.isPreviewMode else { return false }
        return (model.downloadsEnabled && !model.downloads.isEmpty)
            || (model.externalVolumesEnabled && !model.externalVolumes.isEmpty)
            || (model.bluetoothEnabled && !model.bluetoothDevices.isEmpty)
    }

    var body: some View {
        let anim = JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)

        VStack(spacing: 0) {
            if model.status == .mistRedacted {
                ZhiweiMistShutterView(
                    style: style,
                    cornerRadius: 24,
                    mistLabel: resolveText("zhiwei.wing.mistOnShort")
                )
                .frame(height: 168)
            } else {
                // PRIMARY 3-BAY AVIATION COCKPIT (`172 pt` equal height in State 01 & State 02 -> zero vertical jump!)
                cockpitPrimaryRow
                    .frame(height: 172)

                if isChronoDrawerOpen {
                    ZhiweiSilkRule(style: style, horizontalInset: 18)
                    chronometerPresetDrawer
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if hasLiveAuxiliaryItems || isPeripheralsExpanded {
                    ZhiweiSilkRule(style: style, horizontalInset: 18)
                    peripheralsAndDownloadsTray
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .background {
            if model.status != .mistRedacted {
                ZhiweiObsidianChassis(
                    style: style,
                    cornerRadius: 24,
                    showsCornerScrews: false,
                    doubleGoldRim: true
                )
            }
        }
        .animation(anim, value: isApprovalGateActive)
        .animation(anim, value: isChronoDrawerOpen)
        .animation(anim, value: isPeripheralsExpanded)
    }

    // MARK: - 3-Bay Bolted Horological Cockpit Row (`State 01 ↔ State 02`)

    private var cockpitPrimaryRow: some View {
        HStack(alignment: .center, spacing: 0) {
            // BAY 1 (LEFT): Crowned Tri-Compax Chronograph ↔ Blazing Warm-Amber Approval Halo
            ZhiweiTriCompaxChronograph(
                displayText: model.timer.displayText,
                dateWindowText: nil,
                progress: model.timer.progress,
                isRunning: model.timer.isRunning,
                isApprovalAlert: isApprovalGateActive,
                showsTachymeter: false,
                crownPlacement: .topLeftAngled,
                style: style,
                reduceMotion: reduceMotion,
                onCrownTap: { onActionID(model.timerToggleActionID) },
                onDialTap: {
                    withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                        isChronoDrawerOpen.toggle()
                    }
                }
            )
            .frame(width: 146, height: 146)
            .padding(.leading, 14)
            .padding(.trailing, 8)

            boltedVerticalDivider

            // BAY 2 (CENTER): `VOLUME` & `DISPLAY` Dual Turned-Brass Sliders + State 02 Mechanical Obsidian Shutter Door
            ZStack(alignment: .trailing) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(resolveText("zhiwei.label.compartmentTitle"))
                        .font(.system(size: 8.2, weight: .semibold, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(style.warmGoldInk.opacity(0.68))
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 2)

                    // VOLUME Track
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(resolveText("zhiwei.label.volume"))
                                .font(.system(size: 9.2, weight: .medium, design: .rounded))
                                .tracking(0.5)
                                .foregroundStyle(style.primaryInk.opacity(0.92))
                            Text("\(Int((effectiveVolume * 100).rounded()))%")
                                .font(.system(size: 9.2, weight: .regular))
                                .monospacedDigit()
                                .foregroundStyle(style.warmGoldInk)
                            Spacer(minLength: 0)
                        }
                        ZhiweiKnurledCounterweightSlider(
                            value: effectiveVolume,
                            isEnabled: model.volumeEnabled && !isApprovalGateActive,
                            style: style,
                            knobStyle: .turnedDisc,
                            showsTopScale: false,
                            showsBottomScale: true,
                            trackHeight: 7.5,
                            knobWidth: 16,
                            knobHeight: 16.5,
                            accessibilityLabel: resolveText("zhiwei.label.volume")
                        ) { onSetVolume($0) }
                    }

                    // DISPLAY Track (locks cleanly with `—` on external non-Apple monitors per Decision A3!)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(resolveText("zhiwei.label.display"))
                                .font(.system(size: 9.2, weight: .medium, design: .rounded))
                                .tracking(0.5)
                                .foregroundStyle(style.primaryInk.opacity(canControlBrightness ? 0.92 : 0.50))
                            Text(canControlBrightness ? "\(Int((effectiveBrightness * 100).rounded()))%" : "—")
                                .font(.system(size: 9.2, weight: .regular))
                                .monospacedDigit()
                                .foregroundStyle(style.warmGoldInk.opacity(canControlBrightness ? 1.0 : 0.50))
                            Spacer(minLength: 0)
                        }
                        ZhiweiKnurledCounterweightSlider(
                            value: canControlBrightness ? effectiveBrightness : 0.5,
                            isEnabled: canControlBrightness,
                            style: style,
                            knobStyle: .turnedDisc,
                            showsTopScale: false,
                            showsBottomScale: true,
                            trackHeight: 7.5,
                            knobWidth: 16,
                            knobHeight: 16.5,
                            accessibilityLabel: resolveText("zhiwei.label.display")
                        ) { onSetBrightness($0) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)

                // STATE 02 PHYSICAL DEFORMATION: Sculpted Matte-Obsidian Ribbed Security Shutter Door flush into right divider seam
                if isApprovalGateActive {
                    GeometryReader { shProxy in
                        let shutterW = shProxy.size.width * 0.56
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            mechanicalShutterDoor
                                .frame(width: shutterW + 5, height: 44)
                                .offset(x: 5, y: 49)
                        }
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .zIndex(1)

            boltedVerticalDivider

            // BAY 3 (RIGHT): `MIC` / `QUIET` Toggles + Gold Battery Tube (State 01) ↔ `DENY` / `ALLOW` Guarded Approval Gates (State 02)
            ZStack {
                if isApprovalGateActive {
                    VStack(spacing: 8) {
                        Text(resolveText("zhiwei.agent.approvalGateTitle"))
                            .font(.system(size: 8.2, weight: .semibold, design: .rounded))
                            .tracking(0.75)
                            .foregroundStyle(style.warmGoldInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        HStack(spacing: 12) {
                            ZhiweiGuardedApprovalGate(
                                label: resolveText("zhiwei.agent.deny").uppercased(),
                                tone: .cinnabar,
                                style: style,
                                reduceMotion: reduceMotion,
                                isInteractive: !model.isPreviewMode
                            ) {
                                if let reqID = pendingApproval?.pendingApprovalRequestID {
                                    onActionID("\(model.agentDenyActionPrefix)\(reqID)")
                                }
                            }

                            ZhiweiGuardedApprovalGate(
                                label: resolveText("zhiwei.agent.approve").uppercased(),
                                tone: .emerald,
                                style: style,
                                reduceMotion: reduceMotion,
                                isInteractive: !model.isPreviewMode
                            ) {
                                if let reqID = pendingApproval?.pendingApprovalRequestID {
                                    onActionID("\(model.agentApproveActionPrefix)\(reqID)")
                                }
                            }
                        }

                        if let detail = pendingApproval?.toolName ?? pendingApproval?.projectName, !detail.isEmpty {
                            Text(detail)
                                .font(.system(size: 8.4, weight: .regular))
                                .foregroundStyle(style.secondaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .padding(.horizontal, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            cockpitToggleColumn(
                                label: resolveText("zhiwei.label.micShort"),
                                isEngaged: model.audio.isMicrophoneMuted,
                                tone: .cinnabar,
                                tooltip: resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic")
                            ) {
                                onActionID(model.micToggleMuteActionID)
                            }

                            cockpitToggleColumn(
                                label: resolveText("zhiwei.label.quietShort"),
                                isEngaged: model.focusQuietEnabled,
                                tone: .emerald,
                                tooltip: resolveText(model.focusQuietEnabled ? "zhiwei.action.focusQuietOff" : "zhiwei.action.focusQuietOn")
                            ) {
                                onActionID(model.focusQuietToggleActionID)
                            }
                        }

                        // Bottom horizontal molten-gold battery capillary trough
                        ZhiweiMoltenGoldBatteryTube(
                            percentage: model.power.percentage,
                            isCharging: model.power.isCharging,
                            isLowBattery: model.power.isLowBattery,
                            isVertical: false,
                            style: style
                        )
                        .frame(width: 96, height: 8.5)
                        .jadeTooltip(model.power.percentage.map { "\($0)%" } ?? resolveText("zhiwei.power.ac"))
                    }
                    .padding(.horizontal, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .frame(width: 146)
            .padding(.trailing, 8)
        }
    }

    private func cockpitToggleColumn(
        label: String,
        isEngaged: Bool,
        tone: ZhiweiJewelTone,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 5) {
            Text(label)
                .font(.system(size: 8.2, weight: .semibold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(style.warmGoldInk)
                .lineLimit(1)

            HStack(spacing: 5) {
                ZhiweiBrassToggleSwitch(
                    label: nil,
                    isEngaged: isEngaged,
                    engagedTone: tone,
                    style: style,
                    width: 28,
                    height: 56,
                    showsTopBottomJewels: false,
                    tooltip: tooltip,
                    reduceMotion: reduceMotion,
                    onToggle: action
                )

                // Twin vertical stacked miniature status jewels flanking the brass switch (`proto-comp.png` State 01!)
                VStack(spacing: 14) {
                    ZhiweiJewelBearing(
                        tone: .cinnabar,
                        diameter: 5.5,
                        style: style,
                        lit: tone == .cinnabar ? isEngaged : !isEngaged,
                        colletRing: true
                    )
                    ZhiweiJewelBearing(
                        tone: .emerald,
                        diameter: 5.5,
                        style: style,
                        lit: tone == .emerald ? isEngaged : !isEngaged,
                        colletRing: true
                    )
                }
            }
        }
    }

    private var boltedVerticalDivider: some View {
        VStack(spacing: 0) {
            ZhiweiCornerScrew(style: style, diameter: 4.5, slotAngle: -28)
                .padding(.top, 12)
            Spacer(minLength: 4)
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [style.goldMid.opacity(0.08), style.goldMid.opacity(0.32), style.goldMid.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 0.8)
            Spacer(minLength: 4)
            ZhiweiCornerScrew(style: style, diameter: 4.5, slotAngle: 40)
                .padding(.bottom, 12)
        }
        .frame(width: 10)
    }

    /// Sculpted CNC matte-obsidian ribbed shutter door sliding flush out of the right bay divider in State 02 (`proto-comp.png`).
    private var mechanicalShutterDoor: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 5.5,
            bottomLeadingRadius: 5.5,
            bottomTrailingRadius: 1.0,
            topTrailingRadius: 1.0,
            style: .continuous
        )
        return ZStack(alignment: .leading) {
            shape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color(red: 0.165, green: 0.172, blue: 0.186), location: 0.00),
                            .init(color: Color(red: 0.110, green: 0.116, blue: 0.128), location: 0.45),
                            .init(color: Color(red: 0.058, green: 0.062, blue: 0.072), location: 1.00)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.24), style.goldMid.opacity(0.14), Color.black.opacity(0.95)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.95
                        )
                )
                .shadow(color: Color.black.opacity(0.90), radius: 7, x: -3.0, y: 4.0)

            // Raised machined left CNC grip block housing 3 deep traction grooves with specular bevel edges
            ZStack(alignment: .leading) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 4.5,
                    bottomLeadingRadius: 4.5,
                    bottomTrailingRadius: 1.5,
                    topTrailingRadius: 1.5,
                    style: .continuous
                )
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.195, green: 0.204, blue: 0.220), Color(red: 0.088, green: 0.094, blue: 0.106)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 28, height: 40)
                .overlay(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 4.5,
                        bottomLeadingRadius: 4.5,
                        bottomTrailingRadius: 1.5,
                        topTrailingRadius: 1.5,
                        style: .continuous
                    )
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.24), Color.black.opacity(0.85)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                )
                .shadow(color: Color.black.opacity(0.75), radius: 2.5, x: 2.0, y: 0.8)

                HStack(spacing: 3.8) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 0.9)
                            .fill(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.92), Color.white.opacity(0.18)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 2.4, height: 28)
                    }
                }
                .padding(.leading, 6.8)
            }
            .padding(.leading, 2.2)
        }
    }

    // MARK: - On-Demand Chronometer Mode & Preset Drawer (Decision A1)

    private var chronometerPresetDrawer: some View {
        HStack(spacing: 10) {
            // Mode pills: Pomodoro / Timer / Stopwatch
            HStack(spacing: 4) {
                ForEach([JadeLivePulseTimerMode.pomodoro, .timer, .stopwatch], id: \.rawValue) { mode in
                    let isSelected = model.timer.mode == mode
                    let titleKey: String = switch mode {
                    case .pomodoro: "zhiwei.timer.mode.pomodoro"
                    case .timer: "zhiwei.timer.mode.timer"
                    case .stopwatch: "zhiwei.timer.mode.stopwatch"
                    }
                    Button {
                        onActionID("\(model.timerModeActionPrefix)\(mode.rawValue)")
                    } label: {
                        Text(resolveText(titleKey))
                            .font(.system(size: 10.0, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? style.goldCream : style.secondaryInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isSelected ? style.goldMid.opacity(0.24) : Color.white.opacity(0.04))
                                    .overlay(Capsule(style: .continuous).strokeBorder(isSelected ? style.goldLight.opacity(0.55) : style.goldMid.opacity(0.18), lineWidth: 0.7))
                            )
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                }
            }

            Spacer(minLength: 4)

            // Duration presets (`5m / 15m / 25m`) when not in stopwatch mode
            if model.timer.mode != .stopwatch {
                HStack(spacing: 4) {
                    ForEach([5, 15, 25], id: \.self) { mins in
                        let selected = model.timer.presetMinutes == mins
                        Button {
                            onActionID("\(model.timerPresetActionPrefix)\(mins)")
                        } label: {
                            Text(String(format: resolveText("zhiwei.timer.presetMinutes"), Int64(mins)))
                                .font(.system(size: 9.8, weight: selected ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(selected ? style.goldCream : style.secondaryInk)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(selected ? style.goldMid.opacity(0.22) : Color.clear)
                                        .overlay(Capsule(style: .continuous).strokeBorder(style.goldMid.opacity(selected ? 0.55 : 0.22), lineWidth: 0.65))
                                )
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)
                    }
                }
            }

            // Reset button
            Button {
                onActionID(model.timerResetActionID)
            } label: {
                JadeIcon(name: .resetTransform, size: 12, style: .engraved, monochromeColor: style.warmGoldInk)
                    .padding(5)
                    .background(Circle().fill(Color.white.opacity(0.05)))
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
            .jadeTooltip(resolveText("zhiwei.timer.reset"))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    // MARK: - On-Demand Silk-Ruled Peripherals & Active Downloads Tray (Decision A1)

    private var peripheralsAndDownloadsTray: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(model.downloads.prefix(2)) { dl in
                HStack(spacing: 8) {
                    ZhiweiJewelBearing(tone: dl.isCompleted ? .emerald : .amber, diameter: 6, style: style, lit: true, colletRing: false)
                    Text(dl.fileName)
                        .font(.system(size: 10.6, weight: .medium))
                        .foregroundStyle(style.primaryInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if let pct = dl.progress, !dl.isCompleted {
                        Text("\(Int((pct * 100).rounded()))%")
                            .font(.system(size: 10.0, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(style.warmGoldInk)
                    } else if dl.canOpen {
                        Button { onActionID("\(model.downloadOpenActionPrefix)\(dl.id)") } label: {
                            Text(resolveText("zhiwei.downloads.openShort"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(style.goldCream)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().strokeBorder(style.goldLight.opacity(0.5), lineWidth: 0.65))
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)
                    }
                }
            }

            if !model.externalVolumes.isEmpty || !model.bluetoothDevices.isEmpty {
                HStack(spacing: 8) {
                    ForEach(model.bluetoothDevices.prefix(2)) { dev in
                        HStack(spacing: 4) {
                            JadeIcon(name: .headphones, size: 10.5, style: .engraved, monochromeColor: style.warmGoldInk)
                            Text(dev.name)
                                .font(.system(size: 10.0, weight: .regular))
                                .foregroundStyle(style.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    ForEach(model.externalVolumes.prefix(2)) { vol in
                        Button {
                            if vol.canEject { onActionID("\(model.volumeEjectActionPrefix)\(vol.id)") }
                        } label: {
                            HStack(spacing: 4) {
                                JadeIcon(name: .externalDrive, size: 10.5, style: .engraved, monochromeColor: style.warmGoldInk)
                                Text(vol.name)
                                    .font(.system(size: 10.0, weight: .regular))
                                    .foregroundStyle(style.primaryInk)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
    }
}
