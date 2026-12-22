import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Island 4-Size Horological Bento Matrix (`1×1 · 2×1 · 1×2 · 2×2` · 玄曜黑金)

extension JadeObsidianLivePulseDeckView {
    @ViewBuilder
    var bentoBody: some View {
        switch model.layout {
        case .compact1x1:
            compact1x1PocketChronographCard
        case .wide2x1:
            wide2x1DualGaugeTelemetryCard
        case .tall1x2:
            tall1x2VerticalBrassConsoleCard
        case .canvas2x2:
            canvas2x2MasterTelemetryConsoleCard
        case .compartment:
            EmptyView()
        }
    }

    // MARK: - 1×1 Pocket Chronograph (`掌中司辰`)

    private var compact1x1PocketChronographCard: some View {
        let style = instrumentStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    ZhiweiMistShutterView(
                        style: style,
                        cornerRadius: 20,
                        mistLabel: resolveText("zhiwei.wing.mistOnShort")
                    )
                } else {
                    GeometryReader { proxy in
                        let w = max(64, proxy.size.width)
                        let h = max(64, proxy.size.height)

                        ZStack(alignment: .bottomLeading) {
                            ZhiweiObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                            ZhiweiPocketChronograph1x1(
                                displayText: model.timer.displayText,
                                progress: model.timer.progress,
                                isRunning: model.timer.isRunning,
                                isAlert: pendingApprovalSession != nil,
                                style: style,
                                reduceMotion: reduceMotion,
                                tooltip: resolveText(model.timer.isRunning ? "zhiwei.timer.pause" : "zhiwei.timer.start")
                            ) {
                                fire(model.timerToggleActionID)
                            }
                            .padding(.top, 3)
                            .padding(.bottom, 7)
                            .padding(.horizontal, 7)
                            .frame(width: w, height: h)

                            // Bottom-left luminous translucent jewel bearing (`翡翠 / 琥珀 / 朱砂`)
                            ZhiweiJewelBearing(
                                tone: primaryJewelTone,
                                diameter: max(7.0, min(9.5, min(w, h) * 0.074)),
                                style: style,
                                lit: true,
                                colletRing: true
                            )
                            .padding(.leading, 10)
                            .padding(.bottom, 10)
                        }
                        .frame(width: w, height: h)
                    }
                }
            }
    }

    // MARK: - 2×1 Dual-Gauge Telemetry Bar (`双仪横卷`)

    private var wide2x1DualGaugeTelemetryCard: some View {
        let style = instrumentStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    ZhiweiMistShutterView(
                        style: style,
                        cornerRadius: 20,
                        mistLabel: resolveText("zhiwei.wing.mistOnShort")
                    )
                } else {
                    GeometryReader { proxy in
                        let w = max(140, proxy.size.width)
                        let h = max(72, proxy.size.height)
                        let dialD = max(56, min(h - 22, w * 0.34))
                        let toggleW: CGFloat = min(26, max(21, w * 0.088))
                        let toggleH: CGFloat = max(56, min(88, h - 30))

                        ZStack {
                            ZhiweiObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                            HStack(alignment: .center, spacing: 10) {
                                // Left miniature Swiss Tri-Compax chronograph dial (crisp brushed champagne bezel per Prototype Image 3)
                                ZhiweiTriCompaxChronograph(
                                    displayText: nil,
                                    dateWindowText: cycleWindowBadgeText,
                                    progress: model.timer.progress,
                                    isRunning: model.timer.isRunning,
                                    isApprovalAlert: false,
                                    showsTachymeter: false,
                                    crownPlacement: .none,
                                    style: style,
                                    reduceMotion: reduceMotion,
                                    onCrownTap: { fire(model.timerToggleActionID) }
                                )
                                .frame(width: dialD, height: dialD)

                                // Center stacked dual diamond-knurled brass counterweight sliders (`VOL` / `BRT`)
                                VStack(alignment: .leading, spacing: max(5, h * 0.06)) {
                                    VStack(alignment: .leading, spacing: 1.5) {
                                        ZhiweiKnurledCounterweightSlider(
                                            value: effectiveVolume,
                                            isEnabled: model.volumeEnabled,
                                            style: style,
                                            knobStyle: .knurledBlock,
                                            showsTopScale: true,
                                            showsBottomScale: false,
                                            trackHeight: 7.5,
                                            knobWidth: 19,
                                            knobHeight: 13.5,
                                            accessibilityLabel: resolveText("zhiwei.label.volume")
                                        ) { setVolume($0) }

                                        HStack {
                                            Text(resolveText("zhiwei.label.volumeShort"))
                                                .font(.system(size: 7.6, weight: .semibold, design: .rounded))
                                                .tracking(0.55)
                                                .foregroundStyle(style.warmGoldInk.opacity(0.84))
                                            Spacer(minLength: 0)
                                            Text("\(Int((effectiveVolume * 100).rounded()))%")
                                                .font(.system(size: 7.2, weight: .regular))
                                                .monospacedDigit()
                                                .foregroundStyle(style.tertiaryInk)
                                        }
                                    }

                                    VStack(alignment: .leading, spacing: 1.5) {
                                        ZhiweiKnurledCounterweightSlider(
                                            value: canControlBrightness ? effectiveBrightness : 0.5,
                                            isEnabled: canControlBrightness,
                                            style: style,
                                            knobStyle: .knurledBlock,
                                            showsTopScale: true,
                                            showsBottomScale: false,
                                            trackHeight: 7.5,
                                            knobWidth: 19,
                                            knobHeight: 13.5,
                                            accessibilityLabel: resolveText("zhiwei.label.display")
                                        ) { setBrightness($0) }

                                        HStack {
                                            Text(resolveText("zhiwei.label.brightnessShort"))
                                                .font(.system(size: 7.6, weight: .semibold, design: .rounded))
                                                .tracking(0.55)
                                                .foregroundStyle(style.warmGoldInk.opacity(canControlBrightness ? 0.84 : 0.45))
                                            Spacer(minLength: 0)
                                            Text(canControlBrightness ? "\(Int((effectiveBrightness * 100).rounded()))%" : "—")
                                                .font(.system(size: 7.2, weight: .regular))
                                                .monospacedDigit()
                                                .foregroundStyle(style.tertiaryInk)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity)

                                // Right vertical machined brass mic mute toggle switch (lit cinnabar jewel when muted)
                                ZhiweiBrassToggleSwitch(
                                    label: nil,
                                    isEngaged: model.audio.isMicrophoneMuted,
                                    engagedTone: .cinnabar,
                                    style: style,
                                    width: toggleW,
                                    height: toggleH,
                                    showsTopBottomJewels: true,
                                    showsMicSlashIcon: true,
                                    tooltip: resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                                    reduceMotion: reduceMotion
                                ) {
                                    fire(model.micToggleMuteActionID)
                                }
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 10)
                            .frame(width: w, height: h)
                        }
                    }
                }
            }
    }

    // MARK: - 1×2 Vertical Brass Console (`立轴玉仪` · `136 × 284 pt`)

    private var tall1x2VerticalBrassConsoleCard: some View {
        let style = instrumentStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    ZhiweiMistShutterView(
                        style: style,
                        cornerRadius: 20,
                        mistLabel: resolveText("zhiwei.wing.mistOnShort")
                    )
                } else {
                    GeometryReader { proxy in
                        let w = max(110, proxy.size.width)
                        let h = max(180, proxy.size.height)
                        let dialD = min(w - 28, h * 0.37)
                        let switchW = max(28, min(36, (w - 50) * 0.42))
                        let switchH = max(84, min(116, h * 0.42))
                        let tubeW: CGFloat = max(16, min(22, w * 0.145))

                        ZStack {
                            ZhiweiObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                            VStack(spacing: 12) {
                                // Top Swiss Tri-Compax Chronograph dial (crisp brushed champagne bezel per Prototype Image 3)
                                ZhiweiTriCompaxChronograph(
                                    displayText: nil,
                                    dateWindowText: cycleWindowBadgeText,
                                    progress: model.timer.progress,
                                    isRunning: model.timer.isRunning,
                                    isApprovalAlert: false,
                                    showsTachymeter: false,
                                    crownPlacement: .none,
                                    style: style,
                                    reduceMotion: reduceMotion,
                                    onCrownTap: { fire(model.timerToggleActionID) }
                                )
                                .frame(width: dialD, height: dialD)
                                .padding(.top, 6)

                                // Bottom twin machined brass toggles (`MIC` / `QUIET`) + vertical molten-gold battery capillary tube
                                HStack(alignment: .center, spacing: 6) {
                                    ZhiweiBrassToggleSwitch(
                                        label: resolveText("zhiwei.label.micShort"),
                                        isEngaged: model.audio.isMicrophoneMuted,
                                        engagedTone: .cinnabar,
                                        style: style,
                                        width: switchW,
                                        height: switchH,
                                        showsTopBottomJewels: true,
                                        tooltip: resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                                        reduceMotion: reduceMotion
                                    ) {
                                        fire(model.micToggleMuteActionID)
                                    }

                                    ZhiweiBrassToggleSwitch(
                                        label: resolveText("zhiwei.label.quietShort"),
                                        isEngaged: model.focusQuietEnabled,
                                        engagedTone: .emerald,
                                        style: style,
                                        width: switchW,
                                        height: switchH,
                                        showsTopBottomJewels: true,
                                        tooltip: resolveText(model.focusQuietEnabled ? "zhiwei.action.focusQuietOff" : "zhiwei.action.focusQuietOn"),
                                        reduceMotion: reduceMotion
                                    ) {
                                        fire(model.focusQuietToggleActionID)
                                    }

                                    ZhiweiMoltenGoldBatteryTube(
                                        percentage: model.power.percentage,
                                        isCharging: model.power.isCharging,
                                        isLowBattery: model.power.isLowBattery,
                                        isVertical: true,
                                        style: style
                                    )
                                    .frame(width: tubeW + 8, height: switchH - 4)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 12)
                            .frame(width: w, height: h)
                        }
                    }
                }
            }
    }

    // MARK: - 2×2 Master Telemetry Console (`方寸中枢`)

    private var canvas2x2MasterTelemetryConsoleCard: some View {
        let style = instrumentStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    ZhiweiMistShutterView(
                        style: style,
                        cornerRadius: 20,
                        mistLabel: resolveText("zhiwei.wing.mistOnShort")
                    )
                } else {
                    GeometryReader { proxy in
                        let w = max(210, proxy.size.width)
                        let h = max(180, proxy.size.height)
                        let dialD = min(124, max(82, min(w * 0.48, h * 0.46)))
                        let switchW = max(32, min(40, w * 0.135))
                        let switchH = min(98, max(72, dialD * 0.84))
                        let waiting = pendingApprovalSession
                        let isAlert = waiting != nil

                        ZStack {
                            ZhiweiObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                            VStack(spacing: 8) {
                                // UPPER ROW: Master Tachymeter Chronograph + Dual Brass Toggles (`MIC` / `QUIET`)
                                HStack(alignment: .center, spacing: 10) {
                                    ZhiweiTriCompaxChronograph(
                                        displayText: model.timer.displayText,
                                        dateWindowText: cycleWindowBadgeText,
                                        progress: model.timer.progress,
                                        isRunning: model.timer.isRunning,
                                        isApprovalAlert: false,
                                        showsTachymeter: true,
                                        crownPlacement: .rightWithPushers,
                                        style: style,
                                        reduceMotion: reduceMotion,
                                        onCrownTap: { fire(model.timerToggleActionID) }
                                    )
                                    .frame(width: dialD, height: dialD)

                                    Spacer(minLength: 0)

                                    HStack(spacing: 8) {
                                        ZhiweiBrassToggleSwitch(
                                            label: resolveText("zhiwei.label.micShort"),
                                            isEngaged: model.audio.isMicrophoneMuted,
                                            engagedTone: .cinnabar,
                                            style: style,
                                            width: switchW,
                                            height: switchH,
                                            showsTopBottomJewels: true,
                                            tooltip: resolveText(model.audio.isMicrophoneMuted ? "zhiwei.action.unmuteMic" : "zhiwei.action.muteMic"),
                                            reduceMotion: reduceMotion
                                        ) {
                                            fire(model.micToggleMuteActionID)
                                        }

                                        ZhiweiBrassToggleSwitch(
                                            label: resolveText("zhiwei.label.quietShort"),
                                            isEngaged: model.focusQuietEnabled,
                                            engagedTone: .emerald,
                                            style: style,
                                            width: switchW,
                                            height: switchH,
                                            showsTopBottomJewels: true,
                                            tooltip: resolveText(model.focusQuietEnabled ? "zhiwei.action.focusQuietOff" : "zhiwei.action.focusQuietOn"),
                                            reduceMotion: reduceMotion
                                        ) {
                                            fire(model.focusQuietToggleActionID)
                                        }
                                    }
                                }

                                // MIDDLE: Full-width `0 — 50 — 100` Machined Diamond-Knurled Brass Counterweight Slider
                                ZhiweiKnurledCounterweightSlider(
                                    value: effectiveVolume,
                                    isEnabled: model.volumeEnabled,
                                    style: style,
                                    knobStyle: .knurledBlock,
                                    showsTopScale: true,
                                    showsBottomScale: false,
                                    showsNumericEndpoints: true,
                                    trackHeight: 11,
                                    knobWidth: 28,
                                    knobHeight: 19,
                                    accessibilityLabel: resolveText("zhiwei.label.volume")
                                ) { setVolume($0) }

                                // BOTTOM: Recessed AI Agent Real-Time Pulse Trough (`AGENT · APPROVAL` + Micro Confirm Flip Lever + Static Gold Waveform)
                                HStack(spacing: 9) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(
                                            isAlert
                                                ? resolveText("zhiwei.agent.approvalShort")
                                                : (model.agentSessions.first?.agentName.uppercased() ?? resolveText("zhiwei.agent.liveState"))
                                        )
                                        .font(.system(size: 7.8, weight: .semibold, design: .rounded))
                                        .tracking(0.65)
                                        .foregroundStyle(isAlert ? style.amberHighlight : style.warmGoldInk.opacity(0.84))
                                        .lineLimit(1)

                                        // Recessed amber/emerald optical pulse slot
                                        GeometryReader { slotProxy in
                                            let sw = max(44, slotProxy.size.width)
                                            let beadX = sw * (isAlert ? 0.72 : 0.36)
                                            ZStack(alignment: .leading) {
                                                Capsule(style: .continuous)
                                                    .fill(Color(red: 0.024, green: 0.026, blue: 0.032))
                                                    .frame(height: 8.5)
                                                    .overlay(
                                                        Capsule(style: .continuous)
                                                            .strokeBorder(style.goldMid.opacity(0.32), lineWidth: 0.7)
                                                    )

                                                Capsule(style: .continuous)
                                                    .fill(
                                                        LinearGradient(
                                                            colors: [style.goldMid.opacity(0.25), isAlert ? style.amberHighlight : style.emeraldHighlight],
                                                            startPoint: .leading,
                                                            endPoint: .trailing
                                                        )
                                                    )
                                                    .frame(width: beadX, height: 2.0)
                                                    .padding(.leading, 3)

                                                ZhiweiJewelBearing(
                                                    tone: isAlert ? .amber : primaryJewelTone,
                                                    diameter: 7.2,
                                                    style: style,
                                                    lit: true,
                                                    colletRing: false
                                                )
                                                .position(x: beadX, y: slotProxy.size.height * 0.5)
                                            }
                                        }
                                        .frame(height: 12)
                                    }
                                    .frame(maxWidth: .infinity)

                                    ZhiweiMiniConfirmPaddle(
                                        isAlert: isAlert,
                                        style: style,
                                        tooltip: isAlert ? resolveText("zhiwei.agent.approve") : resolveText("zhiwei.cmd.openCompartment")
                                    ) {
                                        if let reqID = waiting?.pendingApprovalRequestID {
                                            fire("\(model.agentApproveActionPrefix)\(reqID)")
                                        } else {
                                            fire(model.refreshActionID)
                                        }
                                    }

                                    ZhiweiAgentPulseWaveform(isAlert: isAlert, style: style)
                                        .frame(width: max(46, w * 0.21), height: 24)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [style.wellTop, style.wellBottom],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(isAlert ? style.amberMid.opacity(0.45) : style.goldMid.opacity(0.22), lineWidth: 0.8)
                                        )
                                )
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 12)
                            .frame(width: w, height: h)
                        }
                    }
                }
            }
    }
}
