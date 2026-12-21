import Foundation
import WeavePluginKit

// MARK: - Menu Bar Control Center Contribution (`ADR-039`)

extension MediaControlPlugin: ControlCenterContributing {
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.mediaNowPlaying,
                pluginID: Self.pluginID,
                titleKey: "media.widget.title",
                iconName: "music",
                kind: .widgetCard,
                supportedSizes: [.card2x2, .bar4x1, .wide4x2, .pill2x1],
                defaultSize: .card2x2,
                defaultPinned: true,
                dismissesOnTrigger: false,
                isSensitive: true,
                accentTone: .jade,
                linkedIslandWidgetID: Self.widgetID,
                order: 25
            )
        ]
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        guard controlID == ControlCenterBuiltInID.mediaNowPlaying else {
            return ControlCenterControlState(controlID: controlID, isEnabled: false)
        }
        if mistEnabled {
            return .mistRedacted(controlID: controlID)
        }
        let snapshot = await renderControlCenterDeckSnapshot(
            size: size,
            mistEnabled: mistEnabled
        )
        return ControlCenterControlState(
            controlID: controlID,
            isActive: true,
            isEnabled: true,
            cardSnapshot: snapshot
        )
    }

    public func performControlCenterAction(
        _ action: ControlCenterControlAction,
        controlID: String,
        size: ControlCenterTileSize
    ) async throws -> ControlCenterControlState? {
        guard controlID == ControlCenterBuiltInID.mediaNowPlaying else { return nil }
        if case .declarativeEvent(let event) = action {
            let widgetSize: IslandWidgetSize = switch size {
            case .card2x2: .small1x1
            case .pill2x1, .bar4x1: .wide2x1
            case .wide4x2: .canvas2x2
            default: .small1x1
            }
            _ = await handleIslandWidgetAction(
                event,
                widgetID: Self.widgetID,
                size: widgetSize,
                isCompartment: false
            )
            let refreshed = await renderControlCenterDeckSnapshot(size: size, mistEnabled: false)
            return ControlCenterControlState(
                controlID: controlID,
                isActive: true,
                isEnabled: true,
                cardSnapshot: refreshed
            )
        }
        return await controlCenterState(for: controlID, size: size, mistEnabled: false)
    }
}
