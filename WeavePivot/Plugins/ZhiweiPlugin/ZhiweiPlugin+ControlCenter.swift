import Foundation
import WeavePluginKit

// MARK: - Menu Bar Control Center Contribution (`ADR-039`)

extension WeaveZhiweiPlugin: ControlCenterContributing {
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.zhiweiVolume,
                pluginID: Self.pluginID,
                titleKey: "controlCenter.zhiwei.volume",
                iconName: "volume",
                kind: .slider,
                supportedSizes: [.bar4x1],
                defaultSize: .bar4x1,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .emerald,
                order: 40
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.zhiweiBrightness,
                pluginID: Self.pluginID,
                titleKey: "controlCenter.zhiwei.brightness",
                iconName: "brightness",
                kind: .slider,
                supportedSizes: [.bar4x1],
                defaultSize: .bar4x1,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .amber,
                order: 41
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.zhiweiBacklight,
                pluginID: Self.pluginID,
                titleKey: "controlCenter.zhiwei.backlight",
                iconName: "keyboardBacklight",
                kind: .slider,
                supportedSizes: [.bar4x1],
                defaultSize: .bar4x1,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .jade,
                order: 42
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.zhiweiMicMute,
                pluginID: Self.pluginID,
                titleKey: "zhiwei.cmd.toggleMicMute",
                iconName: "microphone",
                kind: .toggle,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .pill2x1,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .destructive,
                order: 43
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.zhiweiFocusQuiet,
                pluginID: Self.pluginID,
                titleKey: "zhiwei.cmd.toggleFocusQuiet",
                iconName: "focusQuiet",
                kind: .toggle,
                supportedSizes: [.pill2x1, .small1x1],
                defaultSize: .pill2x1,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .blue,
                order: 44
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.zhiweiTimer,
                pluginID: Self.pluginID,
                titleKey: "zhiwei.cmd.toggleTimer",
                iconName: "stopwatch",
                kind: .toggle,
                supportedSizes: [.pill2x1, .small1x1],
                defaultSize: .pill2x1,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .emerald,
                order: 45
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.zhiweiLivePulse,
                pluginID: Self.pluginID,
                titleKey: "zhiwei.widget.title",
                iconName: "zhiweiPulse",
                kind: .widgetCard,
                supportedSizes: [.card2x2, .wide4x2],
                defaultSize: .card2x2,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: true,
                accentTone: .jade,
                linkedIslandWidgetID: Self.widgetID,
                order: 46
            ),
        ]
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        switch controlID {
        case ControlCenterBuiltInID.zhiweiVolume:
            let audio = audioProvider.currentSnapshot()
            let level = audio.isOutputMuted ? 0.0 : audio.outputVolume
            return ControlCenterControlState(
                controlID: controlID,
                isActive: !audio.isOutputMuted && level > 0.01,
                isEnabled: true,
                sliderValue: level,
                sliderDisplayValue: audio.isOutputMuted
                    ? hostActions.localize("zhiwei.wing.mutedShort")
                    : "\(Int((level * 100).rounded()))%",
                sliderMinIconName: "volumeMuted",
                sliderMaxIconName: "volume"
            )

        case ControlCenterBuiltInID.zhiweiBrightness:
            let canControl = brightnessProvider.canControlDisplay
            let level = brightnessProvider.currentSnapshot().displayBrightness
                ?? lock.withLock { brightnessState.displayBrightness }
                ?? 0.5
            return ControlCenterControlState(
                controlID: controlID,
                isActive: canControl,
                isEnabled: canControl,
                sliderValue: level,
                sliderDisplayValue: canControl ? "\(Int((level * 100).rounded()))%" : "—",
                sliderMinIconName: "brightness",
                sliderMaxIconName: "sunHorizon"
            )

        case ControlCenterBuiltInID.zhiweiBacklight:
            let canControl = brightnessProvider.canControlKeyboardBacklight
            let level = brightnessProvider.currentSnapshot().keyboardBacklight
                ?? lock.withLock { brightnessState.keyboardBacklight }
                ?? 0.0
            return ControlCenterControlState(
                controlID: controlID,
                isActive: canControl && level > 0.01,
                isEnabled: canControl,
                sliderValue: level,
                sliderDisplayValue: canControl ? "\(Int((level * 100).rounded()))%" : "—",
                sliderMinIconName: "keyboardBacklight",
                sliderMaxIconName: "keyboardBacklight"
            )

        case ControlCenterBuiltInID.zhiweiMicMute:
            let audio = audioProvider.currentSnapshot()
            let muted = audio.isMicrophoneMuted
            return ControlCenterControlState(
                controlID: controlID,
                subtitle: hostActions.localize(muted ? "zhiwei.wing.mutedShort" : "controlCenter.state.active"),
                iconOverride: muted ? "microphoneMuted" : "microphone",
                isActive: muted,
                isEnabled: true,
                accentToneOverride: muted ? .destructive : .emerald
            )

        case ControlCenterBuiltInID.zhiweiFocusQuiet:
            let enabled = lock.withLock { config.focusQuietEnabled }
            return ControlCenterControlState(
                controlID: controlID,
                subtitle: hostActions.localize(enabled ? "zhiwei.wing.quietOn" : "controlCenter.state.off"),
                isActive: enabled,
                isEnabled: true,
                accentToneOverride: .blue
            )

        case ControlCenterBuiltInID.zhiweiTimer:
            let snap = timerController.snapshot()
            return ControlCenterControlState(
                controlID: controlID,
                subtitle: snap.displayText,
                isActive: snap.isRunning,
                isEnabled: true,
                accentToneOverride: snap.isBreakPhase ? .emerald : .amber
            )

        case ControlCenterBuiltInID.zhiweiLivePulse:
            let layout: JadeLivePulseDeckLayout = size == .card2x2 ? .compact1x1 : .wide2x1
            if mistEnabled {
                let mistSnap = makeLiveSnapshot(layout: layout, isMist: true, controlCenterTileSize: size)
                return ControlCenterControlState(
                    controlID: controlID,
                    isActive: false,
                    isEnabled: true,
                    cardSnapshot: mistSnap,
                    isMistRedacted: true
                )
            }
            let snapshot = makeLiveSnapshot(layout: layout, isMist: false, controlCenterTileSize: size)
            return ControlCenterControlState(
                controlID: controlID,
                isActive: true,
                isEnabled: true,
                cardSnapshot: snapshot
            )

        default:
            return ControlCenterControlState(controlID: controlID, isEnabled: false)
        }
    }

    public func performControlCenterAction(
        _ action: ControlCenterControlAction,
        controlID: String,
        size: ControlCenterTileSize
    ) async throws -> ControlCenterControlState? {
        switch (controlID, action) {
        case (ControlCenterBuiltInID.zhiweiVolume, .setSlider(let level)):
            let clamped = min(1.0, max(0.0, level))
            if clamped > 0.01 && audioProvider.currentSnapshot().isOutputMuted {
                _ = audioProvider.toggleOutputMute()
            }
            let next = audioProvider.setOutputVolume(clamped)
            handleAudioChange(next, allowPulse: false)

        case (ControlCenterBuiltInID.zhiweiBrightness, .setSlider(let level)):
            if brightnessProvider.canControlDisplay {
                let updated = brightnessProvider.setDisplayBrightness(min(1.0, max(0.0, level)))
                handleBrightnessChange(updated, allowPulse: false)
            }

        case (ControlCenterBuiltInID.zhiweiBacklight, .setSlider(let level)):
            if brightnessProvider.canControlKeyboardBacklight {
                let updated = brightnessProvider.setKeyboardBacklight(min(1.0, max(0.0, level)))
                handleBrightnessChange(updated, allowPulse: false)
            }

        case (ControlCenterBuiltInID.zhiweiMicMute, .trigger):
            try await executeQuickCommand(commandID: ActionID.micToggleMute)

        case (ControlCenterBuiltInID.zhiweiMicMute, .setBool(let muted)):
            if audioProvider.currentSnapshot().isMicrophoneMuted != muted {
                try await executeQuickCommand(commandID: ActionID.micToggleMute)
            }

        case (ControlCenterBuiltInID.zhiweiFocusQuiet, .trigger):
            await toggleFocusQuiet()

        case (ControlCenterBuiltInID.zhiweiFocusQuiet, .setBool(let desired)):
            let current = lock.withLock { config.focusQuietEnabled }
            if current != desired {
                await toggleFocusQuiet()
            }

        case (ControlCenterBuiltInID.zhiweiTimer, .trigger):
            try await executeQuickCommand(commandID: ActionID.timerToggle)

        case (ControlCenterBuiltInID.zhiweiTimer, .setBool(let running)):
            if timerController.snapshot().isRunning != running {
                try await executeQuickCommand(commandID: ActionID.timerToggle)
            }

        case (ControlCenterBuiltInID.zhiweiLivePulse, .declarativeEvent(let event)):
            let widgetSize: IslandWidgetSize = size == .card2x2 ? .small1x1 : .wide2x1
            _ = await handleIslandWidgetAction(
                event,
                widgetID: Self.widgetID,
                size: widgetSize,
                isCompartment: false
            )
            return await controlCenterState(for: controlID, size: size, mistEnabled: hostActions.isMistEnabled())

        default:
            break
        }
        return await controlCenterState(for: controlID, size: size, mistEnabled: hostActions.isMistEnabled())
    }
}
