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
        let widgetSize: IslandWidgetSize = size == .card2x2 ? .small1x1 : .wide2x1
        if mistEnabled {
            let mistSnapshot = await renderDeckSnapshot(
                size: widgetSize,
                mode: .live,
                isCompartment: false,
                controlCenterTileSize: size,
                forceMistRedacted: true,
                fieldValues: [:]
            )
            return ControlCenterControlState(
                controlID: controlID,
                isActive: false,
                isEnabled: false,
                cardSnapshot: mistSnapshot,
                isMistRedacted: true
            )
        }
        let snapshot = await renderDeckSnapshot(
            size: widgetSize,
            mode: .live,
            isCompartment: false,
            controlCenterTileSize: size,
            forceMistRedacted: false,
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
                let tagged = tagControlCenterSize(updated, size: size)
                return ControlCenterControlState(
                    controlID: controlID,
                    isActive: true,
                    isEnabled: true,
                    cardSnapshot: tagged
                )
            }
        }
        return await controlCenterState(for: controlID, size: size, mistEnabled: false)
    }

    private func tagControlCenterSize(
        _ snapshot: JadeDeclarativeViewSnapshot,
        size: ControlCenterTileSize
    ) -> JadeDeclarativeViewSnapshot {
        let updatedNodes: [JadeDeclarativeNode] = snapshot.nodes.map { node in
            guard case .noteDeck(let id, let model) = node else { return node }
            let taggedModel = JadeNoteDeckModel(
                layout: model.layout,
                status: model.status,
                title: model.title,
                draft: model.draft,
                placeholder: model.placeholder,
                items: model.items,
                totalCount: model.totalCount,
                activeCount: model.activeCount,
                doneCount: model.doneCount,
                pinnedCount: model.pinnedCount,
                showCompleted: model.showCompleted,
                isPreviewMode: model.isPreviewMode,
                acceptedDraftID: model.acceptedDraftID,
                addActionID: model.addActionID,
                toggleActionPrefix: model.toggleActionPrefix,
                pinActionPrefix: model.pinActionPrefix,
                deleteActionPrefix: model.deleteActionPrefix,
                copyActionID: model.copyActionID,
                saveToDeskActionID: model.saveToDeskActionID,
                clearDoneActionID: model.clearDoneActionID,
                toggleShowCompletedActionID: model.toggleShowCompletedActionID,
                controlCenterTileSize: size
            )
            return .noteDeck(id: id, model: taggedModel)
        }
        return JadeDeclarativeViewSnapshot(
            title: snapshot.title,
            subtitle: snapshot.subtitle,
            iconName: snapshot.iconName,
            nodes: updatedNodes,
            revision: snapshot.revision
        )
    }
}
