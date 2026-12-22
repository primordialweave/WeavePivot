import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

// MARK: - Menu Bar Control Center Contribution (`ADR-039`, `ADR-040`)

extension WeaveTranslatePlugin: ControlCenterContributing {
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.translateQuick,
                pluginID: Self.pluginID,
                titleKey: "plugin.translate.title",
                iconName: "translateText",
                kind: .menuModule,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .jade,
                order: 37
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.translateCard,
                pluginID: Self.pluginID,
                titleKey: "plugin.translate.widget.title",
                iconName: "translateText",
                kind: .widgetCard,
                supportedSizes: [.card2x2, .wide4x2],
                defaultSize: .card2x2,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: true,
                accentTone: .jade,
                linkedIslandWidgetID: Self.widgetID,
                order: 38
            ),
        ]
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        let state = await currentStateSnapshot()

        switch controlID {
        case ControlCenterBuiltInID.translateQuick:
            var options: [ControlCenterDetailOption] = [
                ControlCenterDetailOption(
                    id: ActionID.openCompartment,
                    title: localizeText("plugin.translate.cmd.openCompartment"),
                    iconName: "translateText",
                    dismissesOnSelect: true
                ),
                ControlCenterDetailOption(
                    id: ActionID.translateClipboard,
                    title: localizeText("plugin.translate.cmd.clipboard"),
                    iconName: "clipboard",
                    isEnabled: !mistEnabled,
                    dismissesOnSelect: true
                ),
                ControlCenterDetailOption(
                    id: ActionID.cycleTarget,
                    title: "\(localizeText("plugin.translate.cmd.cycleTarget")) · \(TranslatePluginFormatting.shortCode(state.targetLanguageCode))",
                    iconName: "swapHorizontal",
                    dismissesOnSelect: false
                ),
                .divider(id: "translate-engines-divider")
            ]

            for engine in TranslationEngineID.allCases {
                options.append(
                    ControlCenterDetailOption(
                        id: ActionID.selectEngine(engine),
                        title: localizeText(engine.displayNameKey),
                        iconName: engine.iconName,
                        isSelected: state.activeEngineID == engine,
                        isEnabled: true,
                        dismissesOnSelect: false
                    )
                )
            }

            let targetCode = TranslatePluginFormatting.shortCode(state.resolvedTargetCode ?? state.targetLanguageCode)
            let subtitle = mistEnabled ? nil : targetCode
            return ControlCenterControlState(
                controlID: controlID,
                subtitle: subtitle,
                iconOverride: state.activeEngineID.iconName,
                isActive: state.hasTranslation && !mistEnabled,
                isEnabled: true,
                detailOptions: options
            )

        case ControlCenterBuiltInID.translateCard:
            if mistEnabled {
                return .mistRedacted(controlID: controlID)
            }
            let widgetSize: IslandWidgetSize = size == .card2x2 ? .small1x1 : .wide2x1
            let rawSnapshot = await renderIslandWidget(
                widgetID: Self.widgetID,
                size: widgetSize,
                mode: .live,
                isCompartment: false,
                fieldValues: [:]
            )
            let snapshot = Self.attachingControlCenterTileSize(size, to: rawSnapshot)
            return ControlCenterControlState(
                controlID: controlID,
                isActive: state.hasTranslation,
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
        case (ControlCenterBuiltInID.translateQuick, .trigger):
            try await executeQuickCommand(commandID: ActionID.openCompartment)
            return nil

        case (ControlCenterBuiltInID.translateQuick, .selectDetailOption(let optionID)):
            if optionID == ActionID.openCompartment || optionID == ActionID.translateClipboard || optionID == ActionID.cycleTarget {
                try await executeQuickCommand(commandID: optionID)
            } else if optionID.hasPrefix(ActionID.selectEnginePrefix) {
                _ = await handleIslandWidgetAction(
                    JadeDeclarativeActionEvent(
                        pluginID: Self.pluginID,
                        surfaceID: Self.widgetID,
                        actionID: optionID
                    ),
                    widgetID: Self.widgetID,
                    size: .canvas2x2,
                    isCompartment: true
                )
            }
            return await controlCenterState(for: controlID, size: size, mistEnabled: false)

        case (ControlCenterBuiltInID.translateCard, .declarativeEvent(let event)):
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
                    cardSnapshot: Self.attachingControlCenterTileSize(size, to: updated)
                )
            }
            return nil

        default:
            return nil
        }
    }

    private func localizeText(_ key: String) -> String {
        hostActionsLocalize(key)
    }

    private static func attachingControlCenterTileSize(
        _ size: ControlCenterTileSize,
        to snapshot: JadeDeclarativeViewSnapshot
    ) -> JadeDeclarativeViewSnapshot {
        let updatedNodes: [JadeDeclarativeNode] = snapshot.nodes.map { node in
            guard case .translateDeck(let id, let model) = node else { return node }
            return .translateDeck(
                id: id,
                model: JadeTranslateDeckModel(
                    layout: model.layout,
                    status: model.status,
                    title: model.title,
                    draftText: model.draftText,
                    sourceText: model.sourceText,
                    translatedText: model.translatedText,
                    formattedOutput: model.formattedOutput,
                    sourceShortCode: model.sourceShortCode,
                    targetShortCode: model.targetShortCode,
                    pairDisplayLabel: model.pairDisplayLabel,
                    isBilingual: model.isBilingual,
                    activeEngineID: model.activeEngineID,
                    activeEngineTitleKey: model.activeEngineTitleKey,
                    activeEngineIconName: model.activeEngineIconName,
                    engineOptions: model.engineOptions,
                    statusMessageKey: model.statusMessageKey,
                    translatedCount: model.translatedCount,
                    isPreviewMode: model.isPreviewMode,
                    submitDraftActionID: model.submitDraftActionID,
                    translateInputActionID: model.translateInputActionID,
                    translateClipboardActionID: model.translateClipboardActionID,
                    cycleTargetActionID: model.cycleTargetActionID,
                    swapLanguagesActionID: model.swapLanguagesActionID,
                    cycleEngineActionID: model.cycleEngineActionID,
                    toggleBilingualActionID: model.toggleBilingualActionID,
                    copyResultActionID: model.copyResultActionID,
                    saveToDeskActionID: model.saveToDeskActionID,
                    pinToScreenActionID: model.pinToScreenActionID,
                    clearActionID: model.clearActionID,
                    openLanguageSettingsActionID: model.openLanguageSettingsActionID,
                    controlCenterTileSize: size
                )
            )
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
