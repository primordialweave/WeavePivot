import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Menu Bar Control Center Dispatch (`ADR-039`)

extension PluginRegistry {
    /// Returns all Control Center controls contributed by enabled, non-quarantined plugins without waking dormant plugins.
    /// Plugins that have not yet adopted `ControlCenterContributing` automatically bridge their `MenuBarContributing` items
    /// so every existing plugin can participate in the Control Center library immediately.
    public func availableControlCenterControls() -> [ControlCenterControlDescriptor] {
        var result: [ControlCenterControlDescriptor] = []
        for id in order {
            guard let entry = entries[id], isEligibleForControlCenter(entry) else { continue }
            if let contributor = controlCenterContributor(for: entry) {
                let descriptors = contributor.controlCenterControls.filter { $0.pluginID == id }
                result.append(contentsOf: descriptors)
            } else if let legacy = menuBarContributor(for: entry) {
                let items = pinnedMenuBarItems(for: entry, contributor: legacy)
                let icon = entry.plugin.manifest.iconName
                for item in items where item.pluginID == id {
                    result.append(ControlCenterControlDescriptor.bridgedLegacyMenuBarItem(item, pluginIconName: icon))
                }
            }
        }
        return result.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            if lhs.pluginID != rhs.pluginID { return lhs.pluginID < rhs.pluginID }
            return lhs.id < rhs.id
        }
    }

    /// Queries on-demand live state for a plugin-contributed Control Center tile.
    /// Enforces Mist Shield redaction (`isSensitive`) and seamlessly hydrates `linkedIslandWidgetID` cards.
    public func controlCenterState(
        pluginID: String,
        controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        guard let entry = entries[pluginID], isEligibleForControlCenter(entry) else {
            return ControlCenterControlState(controlID: controlID, isEnabled: false)
        }

        if let contributor = controlCenterContributor(for: entry),
           let descriptor = contributor.controlCenterControls.first(where: { $0.pluginID == pluginID && $0.id == controlID }) {
            if mistEnabled && descriptor.isSensitive {
                return .mistRedacted(controlID: controlID)
            }
            if !entry.state.isActive {
                try? await activate(id: pluginID)
                guard let refreshed = entries[pluginID], refreshed.state.isActive else {
                    return ControlCenterControlState(controlID: controlID, isActive: false, isEnabled: true)
                }
            }
            recordUsage(pluginID: pluginID)
            let state = await contributor.controlCenterState(for: controlID, size: size, mistEnabled: mistEnabled)
            if descriptor.kind == .widgetCard,
               state.cardSnapshot == nil,
               !state.isMistRedacted,
               let linkedWidgetID = descriptor.linkedIslandWidgetID,
               let widgetProvider = entry.plugin as? any IslandWidgetContributing {
                let snapshot = await widgetProvider.renderIslandWidget(
                    widgetID: linkedWidgetID,
                    size: size.correspondingIslandWidgetSize,
                    mode: .live,
                    isCompartment: false,
                    fieldValues: [:]
                )
                return ControlCenterControlState(
                    controlID: state.controlID,
                    titleOverride: state.titleOverride,
                    subtitle: state.subtitle,
                    iconOverride: state.iconOverride,
                    isActive: state.isActive,
                    isEnabled: state.isEnabled,
                    accentToneOverride: state.accentToneOverride,
                    sliderValue: state.sliderValue,
                    sliderDisplayValue: state.sliderDisplayValue,
                    sliderMinIconName: state.sliderMinIconName,
                    sliderMaxIconName: state.sliderMaxIconName,
                    detailOptions: state.detailOptions,
                    cardSnapshot: snapshot,
                    isMistRedacted: state.isMistRedacted
                )
            }
            return state
        }

        // Backward-compatibility bridge for legacy `MenuBarContributing` items
        if let legacy = menuBarContributor(for: entry) {
            let items = pinnedMenuBarItems(for: entry, contributor: legacy)
            let prefix = "legacy.menubar.\(pluginID)."
            let rawItemID = controlID.hasPrefix(prefix) ? String(controlID.dropFirst(prefix.count)) : controlID
            if let item = items.first(where: { $0.id == rawItemID }) {
                if mistEnabled {
                    return .mistRedacted(controlID: controlID)
                }
                return ControlCenterControlState(
                    controlID: controlID,
                    isActive: item.isChecked,
                    isEnabled: item.isEnabled
                )
            }
        }

        return ControlCenterControlState(controlID: controlID, isEnabled: false)
    }

    /// Dispatches a user interaction from a Control Center tile to its owning plugin, activating dormant plugins on demand.
    public func performControlCenterAction(
        pluginID: String,
        controlID: String,
        action: ControlCenterControlAction,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async throws -> ControlCenterControlState? {
        guard let initialEntry = entries[pluginID], isEligibleForControlCenter(initialEntry) else {
            throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "controlCenter:\(controlID)")
        }

        if let initialContributor = controlCenterContributor(for: initialEntry),
           let descriptor = initialContributor.controlCenterControls.first(where: { $0.pluginID == pluginID && $0.id == controlID }) {
            if mistEnabled && descriptor.isSensitive {
                return .mistRedacted(controlID: controlID)
            }
            if !initialEntry.state.isActive {
                try await activate(id: pluginID)
            }
            guard let activeEntry = entries[pluginID],
                  activeEntry.state.isActive,
                  let contributor = controlCenterContributor(for: activeEntry) else {
                throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "controlCenter:\(controlID)")
            }
            recordUsage(pluginID: pluginID)

            // Give the Control Center contributor first refusal so built-in cards preserve
            // `controlCenterTileSize` and JSC plugins can run their own `performControlCenterAction`
            // hook before falling back to the linked Island widget handler.
            if let updated = try await contributor.performControlCenterAction(action, controlID: controlID, size: size) {
                return updated
            }

            if case .declarativeEvent(let event) = action,
               descriptor.kind == .widgetCard,
               let linkedWidgetID = descriptor.linkedIslandWidgetID,
               let widgetProvider = activeEntry.plugin as? any IslandWidgetContributing {
                if let updatedSnapshot = await widgetProvider.handleIslandWidgetAction(
                    event,
                    widgetID: linkedWidgetID,
                    size: size.correspondingIslandWidgetSize,
                    isCompartment: false
                ) {
                    return ControlCenterControlState(
                        controlID: controlID,
                        isActive: true,
                        isEnabled: true,
                        cardSnapshot: updatedSnapshot
                    )
                }
            }
            return await controlCenterState(pluginID: pluginID, controlID: controlID, size: size, mistEnabled: mistEnabled)
        }

        // Legacy `MenuBarContributing` item fallback
        let prefix = "legacy.menubar.\(pluginID)."
        let rawItemID = controlID.hasPrefix(prefix) ? String(controlID.dropFirst(prefix.count)) : controlID
        if let legacy = menuBarContributor(for: initialEntry),
           pinnedMenuBarItems(for: initialEntry, contributor: legacy).contains(where: { $0.id == rawItemID && $0.isEnabled }) {
            if mistEnabled {
                return .mistRedacted(controlID: controlID)
            }
            if !initialEntry.state.isActive {
                try await activate(id: pluginID)
            }
            guard let activeEntry = entries[pluginID],
                  activeEntry.state.isActive,
                  let activeLegacy = menuBarContributor(for: activeEntry) else {
                throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "controlCenter:\(controlID)")
            }
            recordUsage(pluginID: pluginID)
            try await activeLegacy.executeMenuBarItem(itemID: rawItemID)
            return await controlCenterState(pluginID: pluginID, controlID: controlID, size: size, mistEnabled: mistEnabled)
        }

        throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "controlCenter:\(controlID)")
    }

    private func isEligibleForControlCenter(_ entry: Entry) -> Bool {
        let manifest = entry.plugin.manifest
        return !entry.isRetiring
            && entry.state != .disabled
            && !entry.state.isQuarantined
            && failureRecords[manifest.id]?.isQuarantined != true
            && (!isSafeModeActive || !manifest.canDisable)
    }

    private func controlCenterContributor(for entry: Entry) -> (any ControlCenterContributing)? {
        if let dynamic = entry.plugin as? any DynamicContributionDeclaring,
           !dynamic.declaredContributionPoints.contains(.controlCenter) {
            return nil
        }
        return entry.plugin as? any ControlCenterContributing
    }
}
