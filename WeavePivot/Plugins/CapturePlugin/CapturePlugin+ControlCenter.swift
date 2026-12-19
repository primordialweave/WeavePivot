import Foundation
import WeavePluginKit

// MARK: - Menu Bar Control Center Contribution (`ADR-039`)

extension CapturePlugin: ControlCenterContributing {
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.captureModule,
                pluginID: Self.pluginID,
                titleKey: "shortcut.action.captureRegion",
                iconName: "capture",
                kind: .menuModule,
                supportedSizes: [.pill2x1, .small1x1],
                defaultSize: .pill2x1,
                defaultPinned: true,
                dismissesOnTrigger: true,
                isSensitive: false,
                accentTone: .emerald,
                order: 10
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.captureScroll,
                pluginID: Self.pluginID,
                titleKey: "shortcut.action.captureScrolling",
                iconName: "scrollCapture",
                kind: .action,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: false,
                dismissesOnTrigger: true,
                isSensitive: false,
                accentTone: .jade,
                order: 12
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.captureRecord,
                pluginID: Self.pluginID,
                titleKey: "shortcut.action.captureQuickRecord",
                iconName: "screenRecord",
                kind: .action,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: false,
                dismissesOnTrigger: true,
                isSensitive: false,
                accentTone: .destructive,
                order: 14
            ),
        ]
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        switch controlID {
        case ControlCenterBuiltInID.captureModule:
            let options: [ControlCenterDetailOption] = [
                ControlCenterDetailOption(
                    id: "capture.region",
                    title: hostActions.localize("shortcut.action.captureRegion"),
                    iconName: "capture",
                    shortcut: "⇧⌘6",
                    dismissesOnSelect: true
                ),
                ControlCenterDetailOption(
                    id: "capture.repeatLast",
                    title: hostActions.localize("shortcut.action.captureRepeatLast"),
                    iconName: "refresh",
                    shortcut: "⌥⇧⌘6",
                    dismissesOnSelect: true
                ),
                ControlCenterDetailOption(
                    id: "capture.fullscreen",
                    title: hostActions.localize("shortcut.action.captureFullscreen"),
                    iconName: "desktop",
                    shortcut: "⌃⇧⌘6",
                    dismissesOnSelect: true
                ),
                ControlCenterDetailOption(
                    id: "capture.delayed",
                    title: hostActions.localize("shortcut.action.captureDelayed"),
                    iconName: "clock",
                    shortcut: "⌥⇧⌘7",
                    dismissesOnSelect: true
                ),
                ControlCenterDetailOption(
                    id: "capture.scrolling",
                    title: hostActions.localize("shortcut.action.captureScrolling"),
                    iconName: "scrollCapture",
                    shortcut: "⌃⌥⌘6",
                    dismissesOnSelect: true
                ),
                ControlCenterDetailOption(
                    id: "capture.quickRecord",
                    title: hostActions.localize("shortcut.action.captureQuickRecord"),
                    iconName: "screenRecord",
                    shortcut: "⌃⇧⌘7",
                    dismissesOnSelect: true
                ),
            ]
            return ControlCenterControlState(
                controlID: controlID,
                subtitle: "⇧⌘6",
                isActive: false,
                isEnabled: true,
                detailOptions: options
            )

        case ControlCenterBuiltInID.captureScroll:
            return ControlCenterControlState(controlID: controlID, subtitle: "⌃⌥⌘6", isActive: false, isEnabled: true)

        case ControlCenterBuiltInID.captureRecord:
            return ControlCenterControlState(controlID: controlID, subtitle: "⌃⇧⌘7", isActive: false, isEnabled: true)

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
        case (ControlCenterBuiltInID.captureModule, .trigger):
            try await executeQuickCommand(commandID: "capture.region")
        case (ControlCenterBuiltInID.captureModule, .selectDetailOption(let optionID)):
            try await executeQuickCommand(commandID: optionID)
        case (ControlCenterBuiltInID.captureScroll, .trigger):
            try await executeQuickCommand(commandID: "capture.scrolling")
        case (ControlCenterBuiltInID.captureRecord, .trigger):
            try await executeQuickCommand(commandID: "capture.quickRecord")
        default:
            break
        }
        return nil
    }
}
