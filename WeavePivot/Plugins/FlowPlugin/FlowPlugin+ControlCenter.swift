import Foundation
import WeavePluginKit

// MARK: - Menu Bar Control Center Contribution (`ADR-039`)

extension FlowPlugin: ControlCenterContributing {
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.flowQuickRun,
                pluginID: Self.pluginID,
                titleKey: "flow.sidebar.title",
                iconName: "flow",
                kind: .menuModule,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: true,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .emerald,
                order: 35
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.flowCard,
                pluginID: Self.pluginID,
                titleKey: "island.widget.flowQuickRuns.title",
                iconName: "flow",
                kind: .widgetCard,
                supportedSizes: [.card2x2, .wide4x2],
                defaultSize: .card2x2,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: true,
                accentTone: .jade,
                linkedIslandWidgetID: "builtin.flow.quickRuns",
                order: 36
            ),
        ]
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        switch controlID {
        case ControlCenterBuiltInID.flowQuickRun:
            var options: [ControlCenterDetailOption] = [
                ControlCenterDetailOption(
                    id: "flow.openStudio",
                    title: hostActions.localize("plugin.flow.cmd.openStudio"),
                    iconName: "flow",
                    dismissesOnSelect: true
                )
            ]
            if !mistEnabled {
                let items = menuBarItems
                if !items.isEmpty {
                    options.append(.divider(id: "flow-runs"))
                    for item in items {
                        options.append(
                            ControlCenterDetailOption(
                                id: item.id,
                                title: hostActions.localize(item.titleKey),
                                iconName: "bolt",
                                isSelected: item.isChecked,
                                isEnabled: item.isEnabled,
                                dismissesOnSelect: true
                            )
                        )
                    }
                }
            }
            return ControlCenterControlState(
                controlID: controlID,
                subtitle: mistEnabled ? nil : "\(menuBarItems.count)",
                isActive: false,
                isEnabled: true,
                detailOptions: options
            )

        case ControlCenterBuiltInID.flowCard:
            if mistEnabled {
                return .mistRedacted(controlID: controlID)
            }
            let widgetSize: IslandWidgetSize = size == .card2x2 ? .small1x1 : .wide2x1
            let snapshot = await renderIslandWidget(
                widgetID: "builtin.flow.quickRuns",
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
        case (ControlCenterBuiltInID.flowQuickRun, .trigger):
            try await executeMenuBarItem(itemID: "flow.openStudio")
        case (ControlCenterBuiltInID.flowQuickRun, .selectDetailOption(let optionID)):
            try await executeMenuBarItem(itemID: optionID)
        case (ControlCenterBuiltInID.flowCard, .declarativeEvent(let event)):
            let widgetSize: IslandWidgetSize = size == .card2x2 ? .small1x1 : .wide2x1
            if let updated = await handleIslandWidgetAction(
                event,
                widgetID: "builtin.flow.quickRuns",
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
        default:
            break
        }
        return nil
    }
}
