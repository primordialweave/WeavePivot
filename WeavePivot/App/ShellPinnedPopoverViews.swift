import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

/// Live Liquid Celadon Jade popover content anchored directly to 敛星's pinned standalone menu-bar icon (`ADR-039`).
struct PinnedMenuBarDeckPopoverView: View {
    let controller: ApplicationController
    let autoFocusSearch: Bool
    let onDismiss: @MainActor () -> Void

    private let widgetID: String
    @State private var snapshot: JadeDeclarativeViewSnapshot?

    init(
        controller: ApplicationController,
        autoFocusSearch: Bool,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.controller = controller
        self.autoFocusSearch = autoFocusSearch
        self.onDismiss = onDismiss
        let resolvedWidgetID = controller.islandHost.registeredIslandWidgets
            .first(where: { $0.pluginID == BuiltInPluginID.menuBar })?.id
            ?? "builtin.menubar.drawer"
        self.widgetID = resolvedWidgetID
        self._snapshot = State(
            initialValue: controller.islandHost.widgetSnapshot(
                widgetID: resolvedWidgetID,
                isCompartment: true
            )
        )
    }

    var body: some View {
        Group {
            if let snapshot, let first = snapshot.nodes.first, case .menuBarDeck(_, let model) = first {
                JadeObsidianMenuBarDeckView(
                    pluginID: BuiltInPluginID.menuBar,
                    surfaceID: widgetID,
                    model: model,
                    viewportHeight: JadeObsidianMenuBarDeckView.standalonePopoverViewportHeight,
                    showsBackdrop: false,
                    autoFocusOnAppear: autoFocusSearch,
                    standaloneMenuBarDropdown: true,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: BuiltInPluginID.menuBar)
                    },
                    onAction: { event in
                        handleDeckAction(event, model: model)
                    },
                    onDismiss: onDismiss
                )
            } else {
                Color.clear
                    .frame(height: JadeObsidianMenuBarDeckView.standalonePopoverPlaceholderHeight)
            }
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .task {
            await loadSnapshot(scanIfEmpty: true)
        }
    }

    private func loadSnapshot(scanIfEmpty: Bool) async {
        let initial = await controller.pluginRegistry.renderIslandWidget(
            pluginID: BuiltInPluginID.menuBar,
            widgetID: widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true
        )
        snapshot = initial
        guard scanIfEmpty,
              let initial,
              let first = initial.nodes.first,
              case .menuBarDeck(_, let model) = first,
              model.status == .active,
              model.items.isEmpty else {
            return
        }
        let refreshed = await controller.pluginRegistry.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: BuiltInPluginID.menuBar,
                surfaceID: widgetID,
                actionID: model.scanActionID
            ),
            widgetID: widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        if let refreshed {
            snapshot = refreshed
        }
    }

    private func handleDeckAction(_ event: JadeDeclarativeActionEvent, model: JadeMenuBarDeckModel) {
        let isTriggerPress = event.actionID.hasPrefix(model.pressActionPrefix)
        if isTriggerPress {
            onDismiss()
        }
        Task { @MainActor in
            let updated = await controller.pluginRegistry.handleIslandWidgetAction(
                event,
                widgetID: widgetID,
                size: .canvas2x2,
                isCompartment: true
            )
            if !isTriggerPress, let updated {
                snapshot = updated
            }
            controller.islandHost.refreshActiveIslandWidgetSnapshots()
        }
    }
}

/// Live Liquid Celadon Jade popover anchored to any pinned plugin's standalone menu-bar status icon
/// when that plugin declares an Island widget (e.g. 万象 Wanxiang & third-party plugins, `ADR-039`).
struct PinnedPluginWidgetPopoverView: View {
    let controller: ApplicationController
    let pluginID: String
    let widgetID: String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var snapshot: JadeDeclarativeViewSnapshot?
    @State private var deferredActionTask: Task<Void, Never>?

    init(
        controller: ApplicationController,
        pluginID: String,
        widgetID: String
    ) {
        self.controller = controller
        self.pluginID = pluginID
        self.widgetID = widgetID
        self._snapshot = State(
            initialValue: controller.islandHost.widgetSnapshot(
                widgetID: widgetID,
                isCompartment: true
            )
        )
    }

    var body: some View {
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        let shellShape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        Group {
            if let snapshot, snapshot.nodes.count == 1, case .weatherDeck(_, let model) = snapshot.nodes[0] {
                let unframedModel = JadeWeatherDeckModel(
                    layout: .compartment,
                    status: model.status,
                    locationName: model.locationName,
                    regionSubtitle: model.regionSubtitle,
                    condition: model.condition,
                    conditionLabel: model.conditionLabel,
                    temperatureLabel: model.temperatureLabel,
                    feelsLikeLabel: model.feelsLikeLabel,
                    highLowLabel: model.highLowLabel,
                    statusBadge: model.statusBadge,
                    updatedLabel: model.updatedLabel,
                    solarProgress: model.solarProgress,
                    sunriseLabel: model.sunriseLabel,
                    sunsetLabel: model.sunsetLabel,
                    hourly: model.hourly,
                    daily: model.daily,
                    metrics: model.metrics,
                    cities: model.cities,
                    refreshActionID: model.refreshActionID,
                    nextCityActionID: model.nextCityActionID,
                    cycleSceneActionID: model.cycleSceneActionID,
                    toggleUnitActionID: model.toggleUnitActionID,
                    locateActionID: model.locateActionID,
                    addCityActionID: model.addCityActionID,
                    addCityFieldID: model.addCityFieldID,
                    addCityPlaceholder: model.addCityPlaceholder,
                    removeCityActionID: model.removeCityActionID,
                    citySuggestions: model.citySuggestions,
                    showsCardFrame: false
                )
                JadeObsidianWeatherDeckView(
                    pluginID: pluginID,
                    surfaceID: widgetID,
                    model: unframedModel,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: pluginID)
                    },
                    onAction: handleAction
                )
                .padding(14)
            } else if let snapshot {
                JadeDeclarativeViewRenderer(
                    pluginID: pluginID,
                    surfaceID: widgetID,
                    snapshot: snapshot,
                    embedDeckFrame: false,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: pluginID)
                    },
                    onAction: handleAction
                )
                .padding(16)
            } else {
                Color.clear
                    .frame(height: 220)
            }
        }
        .background {
            JadeInstrumentCeladonShell(
                shape: shellShape,
                palette: palette,
                isHighlighted: false,
                brushedGoldOutline: false,
                showsCornerBolts: true,
                boltDiameter: 6.4,
                rimThickness: 4.8
            )
        }
        .clipShape(shellShape)
        .frame(width: 448)
        .fixedSize(horizontal: false, vertical: true)
        .task {
            snapshot = await controller.pluginRegistry.renderIslandWidget(
                pluginID: pluginID,
                widgetID: widgetID,
                size: .canvas2x2,
                mode: .live,
                isCompartment: true
            )
        }
        .onDisappear {
            deferredActionTask?.cancel()
            deferredActionTask = nil
        }
    }

    private func handleAction(_ event: JadeDeclarativeActionEvent) {
        deferredActionTask?.cancel()
        deferredActionTask = nil
        Task { @MainActor in
            if let updated = await controller.pluginRegistry.handleIslandWidgetAction(
                event,
                widgetID: widgetID,
                size: .canvas2x2,
                isCompartment: true
            ) {
                snapshot = updated
                if let deferredID = updated.deferredActionID, !deferredID.isEmpty {
                    let deferredEvent = JadeDeclarativeActionEvent(
                        pluginID: event.pluginID,
                        surfaceID: event.surfaceID,
                        actionID: deferredID
                    )
                    deferredActionTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(160))
                        guard !Task.isCancelled else { return }
                        if let resolved = await controller.pluginRegistry.handleIslandWidgetAction(
                            deferredEvent,
                            widgetID: widgetID,
                            size: .canvas2x2,
                            isCompartment: true
                        ), !Task.isCancelled {
                            snapshot = resolved
                            controller.islandHost.refreshActiveIslandWidgetSnapshots()
                            controller.pluginSettingsRevision &+= 1
                        }
                    }
                }
            }
            controller.islandHost.refreshActiveIslandWidgetSnapshots()
            controller.pluginSettingsRevision &+= 1
        }
    }
}
