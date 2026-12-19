import Foundation
import WeavePluginKit

// MARK: - Menu Bar Control Center Contribution (`ADR-039`)

extension QuickNotePlugin: ControlCenterContributing {
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.quickNoteCard,
                pluginID: Self.pluginID,
                titleKey: "quicknote.widget.title",
                iconName: "quickNote",
                kind: .widgetCard,
                supportedSizes: [.card2x2, .wide4x2],
                defaultSize: .card2x2,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: true,
                accentTone: .amber,
                linkedIslandWidgetID: Self.widgetID,
                order: 55
            )
        ]
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        guard controlID == ControlCenterBuiltInID.quickNoteCard else {
            return ControlCenterControlState(controlID: controlID, isEnabled: false)
        }
        if mistEnabled {
            return .mistRedacted(controlID: controlID)
        }
        let widgetSize: IslandWidgetSize = size == .card2x2 ? .small1x1 : .wide2x1
        let snapshot = await renderIslandWidget(
            widgetID: Self.widgetID,
            size: widgetSize,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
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
        guard controlID == ControlCenterBuiltInID.quickNoteCard else { return nil }
        if case .declarativeEvent(let event) = action {
            let widgetSize: IslandWidgetSize = size == .card2x2 ? .small1x1 : .wide2x1
            if let updated = await handleIslandWidgetAction(
                event,
                widgetID: Self.widgetID,
                size: widgetSize,
                isCompartment: false
            ) {
                return ControlCenterControlState(
                    controlID: controlID,
                    isActive: true,
                    isEnabled: true,
                    cardSnapshot: updated
                )
            }
        }
        return await controlCenterState(for: controlID, size: size, mistEnabled: false)
    }
}
