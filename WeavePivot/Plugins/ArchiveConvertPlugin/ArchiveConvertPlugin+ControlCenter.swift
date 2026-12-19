import Foundation
import WeavePluginKit
import WeaveServices

// MARK: - Menu Bar Control Center Contribution (`ADR-039`)

extension ArchiveConvertPlugin: ControlCenterContributing {
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.toolboxOpen,
                pluginID: Self.pluginID,
                titleKey: "toolbox.sidebar.title",
                iconName: "toolbox",
                kind: .action,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: false,
                dismissesOnTrigger: true,
                isSensitive: false,
                accentTone: .jade,
                order: 60
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.toolboxOCR,
                pluginID: Self.pluginID,
                titleKey: ToolboxToolID.exifScrubber.titleKey,
                iconName: "exifScrub",
                kind: .action,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .pill2x1,
                defaultPinned: false,
                dismissesOnTrigger: true,
                isSensitive: false,
                accentTone: .blue,
                order: 62
            ),
        ]
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        ControlCenterControlState(controlID: controlID, isActive: false, isEnabled: true)
    }

    public func performControlCenterAction(
        _ action: ControlCenterControlAction,
        controlID: String,
        size: ControlCenterTileSize
    ) async throws -> ControlCenterControlState? {
        guard case .trigger = action else { return nil }
        switch controlID {
        case ControlCenterBuiltInID.toolboxOpen:
            try await executeQuickCommand(commandID: "toolbox.open")
        case ControlCenterBuiltInID.toolboxOCR:
            try await executeQuickCommand(commandID: "toolbox.open.exifScrubber")
        default:
            break
        }
        return nil
    }
}
