import Foundation
import WeavePluginKit

// MARK: - Menu Bar Control Center Contribution (`ADR-039`)

extension ClipboardPlugin: ControlCenterContributing {
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.clipboardModule,
                pluginID: Self.pluginID,
                titleKey: "island.action.clipboard",
                iconName: "clipboard",
                kind: .menuModule,
                supportedSizes: [.pill2x1, .small1x1],
                defaultSize: .pill2x1,
                defaultPinned: true,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .emerald,
                order: 20
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.mistShield,
                pluginID: Self.pluginID,
                titleKey: "island.action.mist",
                iconName: "mistVeil",
                kind: .toggle,
                supportedSizes: [.pill2x1, .small1x1],
                defaultSize: .pill2x1,
                defaultPinned: true,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .blue,
                order: 21
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.clipboardSkipNext,
                pluginID: Self.pluginID,
                titleKey: "clipboard.action.skipNextCopy",
                iconName: "eyeSlash",
                kind: .toggle,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .amber,
                order: 22
            ),
        ]
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        await MainActor.run {
            store.refreshCaptureState()
            switch controlID {
            case ControlCenterBuiltInID.clipboardModule:
                let state = store.captureState
                let isRecording: Bool = switch state {
                case .recording, .skippingNextCopy: true
                default: false
                }
                let isPaused: Bool = {
                    if case .paused = state { return true }
                    return false
                }()
                let statusText = state.localizedTitle(using: hostActions.localize)
                var options: [ControlCenterDetailOption] = [
                    ControlCenterDetailOption(
                        id: "openHistory",
                        title: hostActions.localize("clipboard.menu.openHistory"),
                        iconName: "clipboard",
                        dismissesOnSelect: true
                    ),
                    .divider(id: "clipboard-actions"),
                ]
                switch state {
                case .recording:
                    options.append(contentsOf: [
                        ControlCenterDetailOption(
                            id: "pause.15m",
                            title: hostActions.localize("clipboard.pause.15m"),
                            iconName: "pause"
                        ),
                        ControlCenterDetailOption(
                            id: "pause.1h",
                            title: hostActions.localize("clipboard.pause.1h"),
                            iconName: "pause"
                        ),
                        ControlCenterDetailOption(
                            id: "pause.forever",
                            title: hostActions.localize("clipboard.pause.untilResume"),
                            iconName: "pause"
                        ),
                        ControlCenterDetailOption(
                            id: "skipNext",
                            title: hostActions.localize("clipboard.action.skipNextCopy"),
                            iconName: "eyeSlash"
                        ),
                    ])
                case .skippingNextCopy:
                    options.append(contentsOf: [
                        ControlCenterDetailOption(
                            id: "cancelSkipNext",
                            title: hostActions.localize("clipboard.action.cancelSkipNextCopy"),
                            iconName: "eye",
                            isSelected: true
                        ),
                        ControlCenterDetailOption(
                            id: "pause.15m",
                            title: hostActions.localize("clipboard.pause.15m"),
                            iconName: "pause"
                        ),
                        ControlCenterDetailOption(
                            id: "pause.forever",
                            title: hostActions.localize("clipboard.pause.untilResume"),
                            iconName: "pause"
                        ),
                    ])
                case .paused:
                    options.append(
                        ControlCenterDetailOption(
                            id: "resume",
                            title: hostActions.localize("clipboard.resume"),
                            iconName: "play"
                        )
                    )
                case .systemAccessRestricted(.notDetermined):
                    options.append(
                        ControlCenterDetailOption(
                            id: "startAccess",
                            title: hostActions.localize("clipboard.access.start"),
                            iconName: "permissionKey",
                            dismissesOnSelect: true
                        )
                    )
                case .systemAccessRestricted:
                    options.append(
                        ControlCenterDetailOption(
                            id: "openAccessSettings",
                            title: hostActions.localize("clipboard.access.openSettings"),
                            iconName: "settings",
                            dismissesOnSelect: true
                        )
                    )
                case .inactive:
                    break
                }
                return ControlCenterControlState(
                    controlID: controlID,
                    subtitle: statusText,
                    isActive: isRecording,
                    isEnabled: true,
                    accentToneOverride: isPaused ? .amber : (isRecording ? .emerald : .muted),
                    detailOptions: options
                )

            case ControlCenterBuiltInID.mistShield:
                let on = store.mistEnabled
                return ControlCenterControlState(
                    controlID: controlID,
                    subtitle: hostActions.localize(on ? "controlCenter.state.on" : "controlCenter.state.off"),
                    isActive: on,
                    isEnabled: true,
                    accentToneOverride: .blue
                )

            case ControlCenterBuiltInID.clipboardSkipNext:
                let armed = store.isSkipNextCopyArmed
                return ControlCenterControlState(
                    controlID: controlID,
                    subtitle: hostActions.localize(armed ? "controlCenter.state.armed" : "controlCenter.state.off"),
                    isActive: armed,
                    isEnabled: store.captureState == .recording || armed,
                    accentToneOverride: .amber
                )

            default:
                return ControlCenterControlState(controlID: controlID, isEnabled: false)
            }
        }
    }

    public func performControlCenterAction(
        _ action: ControlCenterControlAction,
        controlID: String,
        size: ControlCenterTileSize
    ) async throws -> ControlCenterControlState? {
        switch controlID {
        case ControlCenterBuiltInID.clipboardModule:
            switch action {
            case .trigger:
                await MainActor.run {
                    store.refreshCaptureState()
                    switch store.captureState {
                    case .paused:
                        store.resume()
                    case .recording, .skippingNextCopy:
                        store.pause(duration: nil)
                    case .systemAccessRestricted(.notDetermined):
                        hostActions.openClipboardHub(nil)
                        _ = store.requestInitialSystemAccess()
                    case .systemAccessRestricted:
                        hostActions.openClipboardHub(nil)
                        store.openSystemSettingsForClipboardAccess()
                    case .inactive:
                        hostActions.openClipboardHub(nil)
                    }
                }
            case .selectDetailOption(let optionID):
                await MainActor.run {
                    switch optionID {
                    case "openHistory":
                        hostActions.openClipboardHub(nil)
                    case "pause.15m":
                        store.pause(duration: 15 * 60)
                    case "pause.1h":
                        store.pause(duration: 60 * 60)
                    case "pause.forever":
                        store.pause(duration: nil)
                    case "resume":
                        store.resume()
                    case "skipNext":
                        store.skipNextCopy()
                    case "cancelSkipNext":
                        store.cancelSkippingNextCopy()
                    case "startAccess":
                        hostActions.openClipboardHub(nil)
                        _ = store.requestInitialSystemAccess()
                    case "openAccessSettings":
                        hostActions.openClipboardHub(nil)
                        store.openSystemSettingsForClipboardAccess()
                    default:
                        break
                    }
                }
            default:
                break
            }

        case ControlCenterBuiltInID.mistShield:
            switch action {
            case .trigger:
                let next = await MainActor.run { !store.mistEnabled }
                await hostActions.setMistEnabled(next)
            case .setBool(let enabled):
                await hostActions.setMistEnabled(enabled)
            default:
                break
            }

        case ControlCenterBuiltInID.clipboardSkipNext:
            await MainActor.run {
                if store.isSkipNextCopyArmed {
                    store.cancelSkippingNextCopy()
                } else {
                    store.skipNextCopy()
                }
            }

        default:
            break
        }
        let mist = await MainActor.run { store.mistEnabled }
        return await controlCenterState(for: controlID, size: size, mistEnabled: mist)
    }
}
