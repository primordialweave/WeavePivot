import Foundation
import WeavePluginKit

// MARK: - Menu Bar Control Center Contribution (`ADR-039`)

extension CalendarPlugin: ControlCenterContributing {
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.calendarAgenda,
                pluginID: Self.pluginID,
                titleKey: "calendar.widget.title",
                iconName: "calendar",
                kind: .widgetCard,
                supportedSizes: [.card2x2, .wide4x2],
                defaultSize: .card2x2,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: true,
                accentTone: .jade,
                linkedIslandWidgetID: Self.widgetID,
                order: 50
            )
        ]
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        guard controlID == ControlCenterBuiltInID.calendarAgenda else {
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
        guard controlID == ControlCenterBuiltInID.calendarAgenda else { return nil }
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
            guard case .calendarDeck(let id, let model) = node else { return node }
            let taggedModel = JadeCalendarDeckModel(
                layout: model.layout,
                status: model.status,
                title: model.title,
                monthTitle: model.monthTitle,
                lunarSubtitle: model.lunarSubtitle,
                todayWeekday: model.todayWeekday,
                todayDayNumber: model.todayDayNumber,
                todayMonthShort: model.todayMonthShort,
                todayLunarShort: model.todayLunarShort,
                selectedDayTitle: model.selectedDayTitle,
                selectedDayLunar: model.selectedDayLunar,
                weekOfYearLabel: model.weekOfYearLabel,
                weekdaySymbols: model.weekdaySymbols,
                dayCells: model.dayCells,
                events: model.events,
                spotlightEvent: model.spotlightEvent,
                mistCountdownLabel: model.mistCountdownLabel,
                todayDotHexes: model.todayDotHexes,
                todayTotalCount: model.todayTotalCount,
                todayRemainingCount: model.todayRemainingCount,
                isViewingToday: model.isViewingToday,
                isPreviewMode: model.isPreviewMode,
                authorizeActionID: model.authorizeActionID,
                openSettingsActionID: model.openSettingsActionID,
                refreshActionID: model.refreshActionID,
                prevMonthActionID: model.prevMonthActionID,
                nextMonthActionID: model.nextMonthActionID,
                goTodayActionID: model.goTodayActionID,
                selectDayActionPrefix: model.selectDayActionPrefix,
                joinMeetingActionPrefix: model.joinMeetingActionPrefix,
                copyMeetingLinkActionID: model.copyMeetingLinkActionID,
                copyMeetingLinkPrefix: model.copyMeetingLinkPrefix,
                openCalendarAppActionID: model.openCalendarAppActionID,
                controlCenterTileSize: size,
                snapshotEpoch: model.snapshotEpoch
            )
            return .calendarDeck(id: id, model: taggedModel)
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
