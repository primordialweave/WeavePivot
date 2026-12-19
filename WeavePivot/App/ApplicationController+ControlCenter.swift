import AppKit
import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

// MARK: - Liquid Celadon Menu Bar Control Center Coordination (`ADR-039`, `BKD-08` Plugin-Free)

extension ApplicationController {
    var controlCenterPreferences: ControlCenterPreferences {
        pluginState.controlCenterPreferences
    }

    /// Unified catalog of all available Control Center descriptors (system controls + enabled plugins).
    var availableControlCenterDescriptors: [ControlCenterControlDescriptor] {
        var combined: [ControlCenterControlDescriptor] = ControlCenterBuiltInID.systemDescriptors.filter { desc in
            if desc.id == ControlCenterBuiltInID.weft {
                return isPluginEnabled(BuiltInPluginID.clipboard)
            }
            return true
        }
        for desc in pluginState.activeControlCenterControls {
            guard isPluginEnabled(desc.pluginID) else { continue }
            if !combined.contains(where: { $0.id == desc.id }) {
                combined.append(desc)
            }
        }
        return combined.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            if lhs.pluginID != rhs.pluginID { return lhs.pluginID < rhs.pluginID }
            return lhs.id < rhs.id
        }
    }

    /// Active placements filtered against currently available controls and clamped to supported sizes.
    var resolvedControlCenterPlacements: [ControlCenterPlacementConfig] {
        let catalog = Dictionary(uniqueKeysWithValues: availableControlCenterDescriptors.map { ($0.id, $0) })
        return controlCenterPreferences.placements.compactMap { placement in
            guard let descriptor = catalog[placement.controlID] else { return nil }
            let validSize = descriptor.supportedSizes.contains(placement.size)
                ? placement.size
                : descriptor.defaultSize
            return ControlCenterPlacementConfig(
                controlID: descriptor.id,
                pluginID: descriptor.pluginID,
                size: validSize
            )
        }
    }

    func updateControlCenterPreferences(_ mutate: (inout ControlCenterPreferences) -> Void) {
        var next = pluginState.controlCenterPreferences
        mutate(&next)
        next.hasUserCustomized = true
        let sanitized = next.sanitized()
        pluginState.controlCenterPreferences = sanitized
        _ = settingsStore.updateAsyncPersist { prefs in
            prefs.controlCenter = sanitized
        }
    }

    func resetControlCenterPreferences() {
        let reset = ControlCenterPreferences.defaults
        pluginState.controlCenterPreferences = reset
        _ = settingsStore.updateAsyncPersist { prefs in
            prefs.controlCenter = reset
        }
    }

    func addControlCenterControl(_ descriptor: ControlCenterControlDescriptor) {
        updateControlCenterPreferences { prefs in
            guard !prefs.placements.contains(where: { $0.controlID == descriptor.id }) else { return }
            prefs.placements.append(
                ControlCenterPlacementConfig(
                    controlID: descriptor.id,
                    pluginID: descriptor.pluginID,
                    size: descriptor.defaultSize
                )
            )
        }
    }

    func removeControlCenterControl(controlID: String) {
        updateControlCenterPreferences { prefs in
            prefs.placements.removeAll { $0.controlID == controlID }
        }
    }

    func cycleControlCenterControlSize(controlID: String) {
        guard let descriptor = availableControlCenterDescriptors.first(where: { $0.id == controlID }),
              descriptor.supportedSizes.count > 1 else {
            return
        }
        updateControlCenterPreferences { prefs in
            guard let index = prefs.placements.firstIndex(where: { $0.controlID == controlID }) else { return }
            let current = prefs.placements[index].size
            let sizes = descriptor.supportedSizes
            let nextIndex = ((sizes.firstIndex(of: current) ?? 0) + 1) % sizes.count
            prefs.placements[index].size = sizes[nextIndex]
        }
    }

    func setControlCenterControlSize(
        controlID: String,
        size: ControlCenterTileSize,
        persist: Bool = true
    ) {
        guard let descriptor = availableControlCenterDescriptors.first(where: { $0.id == controlID }),
              descriptor.supportedSizes.contains(size) else {
            return
        }
        var next = pluginState.controlCenterPreferences
        guard let index = next.placements.firstIndex(where: { $0.controlID == controlID }),
              next.placements[index].size != size else {
            if persist {
                persistControlCenterPreferences()
            }
            return
        }
        next.placements[index].size = size
        next.hasUserCustomized = true
        let sanitized = next.sanitized()
        pluginState.controlCenterPreferences = sanitized
        if persist {
            _ = settingsStore.updateAsyncPersist { prefs in
                prefs.controlCenter = sanitized
            }
        }
    }

    func moveControlCenterControl(controlID: String, delta: Int) {
        guard let index = pluginState.controlCenterPreferences.placements.firstIndex(where: { $0.controlID == controlID }) else {
            return
        }
        reorderControlCenterControl(controlID: controlID, toIndex: index + delta, persist: true)
    }

    func applyControlCenterReorderAction(
        _ action: ControlCenterGridSolver.ReorderAction,
        for controlID: String,
        persist: Bool = true
    ) {
        var next = pluginState.controlCenterPreferences
        let updated = ControlCenterGridSolver.applying(action, for: controlID, to: next.placements)
        guard updated != next.placements else {
            if persist {
                persistControlCenterPreferences()
            }
            return
        }
        next.placements = updated
        next.hasUserCustomized = true
        let sanitized = next.sanitized()
        pluginState.controlCenterPreferences = sanitized
        if persist {
            _ = settingsStore.updateAsyncPersist { prefs in
                prefs.controlCenter = sanitized
            }
        }
    }

    func reorderControlCenterControl(
        controlID: String,
        toIndex targetIndex: Int,
        persist: Bool = true
    ) {
        applyControlCenterReorderAction(.move(toIndex: targetIndex), for: controlID, persist: persist)
    }

    func persistControlCenterPreferences() {
        let sanitized = pluginState.controlCenterPreferences.sanitized()
        pluginState.controlCenterPreferences = sanitized
        _ = settingsStore.updateAsyncPersist { prefs in
            prefs.controlCenter = sanitized
        }
    }

    func controlCenterTitle(for descriptor: ControlCenterControlDescriptor) -> String {
        if descriptor.pluginID == ControlCenterBuiltInID.systemPluginID {
            return text(descriptor.titleKey)
        }
        return localizedPluginText(descriptor.titleKey, pluginID: descriptor.pluginID)
    }

    func controlCenterOwnerTitle(for pluginID: String) -> String {
        if pluginID == ControlCenterBuiltInID.systemPluginID {
            return text("controlCenter.category.system")
        }
        if let snapshot = pluginState.pluginSnapshots.first(where: { $0.id == pluginID }) {
            return localizedPluginText(snapshot.manifest.displayNameKey, pluginID: pluginID)
        }
        return pluginID
    }

    func controlCenterIsExternalPlugin(_ pluginID: String) -> Bool {
        guard pluginID != ControlCenterBuiltInID.systemPluginID else { return false }
        return pluginState.pluginSnapshots.first(where: { $0.id == pluginID })?.manifest.tier != .builtInCore
    }

    /// Synchronously seeds Frame-0 Control Center states from already-resident host/store caches
    /// so opening the popover renders immediately without a blank placeholder flash before async refresh completes.
    func initialControlCenterStates(
        for placements: [ControlCenterPlacementConfig]
    ) -> [String: ControlCenterControlState] {
        let catalog = Dictionary(uniqueKeysWithValues: availableControlCenterDescriptors.map { ($0.id, $0) })
        let mist = clipboardStore.mistEnabled
        var seeded: [String: ControlCenterControlState] = [:]
        for placement in placements {
            guard let descriptor = catalog[placement.controlID] else { continue }
            if descriptor.pluginID == ControlCenterBuiltInID.systemPluginID {
                seeded[descriptor.id] = resolveSystemControlCenterState(for: descriptor, mistEnabled: mist)
                continue
            }
            if mist && descriptor.isSensitive {
                seeded[descriptor.id] = .mistRedacted(controlID: descriptor.id)
                continue
            }
            switch descriptor.id {
            case ControlCenterBuiltInID.mistShield:
                seeded[descriptor.id] = ControlCenterControlState(
                    controlID: descriptor.id,
                    subtitle: text(mist ? "controlCenter.state.on" : "controlCenter.state.off"),
                    isActive: mist,
                    isEnabled: true,
                    accentToneOverride: .blue
                )
            case ControlCenterBuiltInID.clipboardModule:
                let state = clipboardStore.captureState
                let isRecording: Bool = switch state {
                case .recording, .skippingNextCopy: true
                default: false
                }
                seeded[descriptor.id] = ControlCenterControlState(
                    controlID: descriptor.id,
                    subtitle: state.localizedTitle(using: { [weak self] key in self?.text(key) ?? key }),
                    isActive: isRecording,
                    isEnabled: true,
                    accentToneOverride: isRecording ? .emerald : .amber
                )
            case ControlCenterBuiltInID.captureModule:
                let captureCombo = islandHost.shortcutStatusesByActionID[GlobalShortcutAction.captureRegion.namespacedID]?.registeredCombination
                    ?? GlobalShortcutAction.captureRegion.defaultCombination
                seeded[descriptor.id] = ControlCenterControlState(
                    controlID: descriptor.id,
                    subtitle: captureCombo.displayString,
                    isActive: false,
                    isEnabled: true,
                    accentToneOverride: .emerald
                )
            default:
                if descriptor.kind == .widgetCard,
                   let linkedWidgetID = descriptor.linkedIslandWidgetID,
                   let cachedSnapshot = islandHost.widgetSnapshot(widgetID: linkedWidgetID, isCompartment: false) {
                    seeded[descriptor.id] = ControlCenterControlState(
                        controlID: descriptor.id,
                        isActive: true,
                        isEnabled: true,
                        cardSnapshot: cachedSnapshot
                    )
                }
            }
        }
        return seeded
    }

    /// Queries live state for any Control Center tile (system host control or plugin control).
    func resolveControlCenterState(
        for descriptor: ControlCenterControlDescriptor,
        size: ControlCenterTileSize
    ) async -> ControlCenterControlState {
        let mist = clipboardStore.mistEnabled
        if descriptor.pluginID == ControlCenterBuiltInID.systemPluginID {
            return resolveSystemControlCenterState(for: descriptor, mistEnabled: mist)
        }
        return await pluginRegistry.controlCenterState(
            pluginID: descriptor.pluginID,
            controlID: descriptor.id,
            size: size,
            mistEnabled: mist
        )
    }

    /// Dispatches a Control Center interaction and returns an updated live tile state when available.
    func performControlCenterAction(
        _ action: ControlCenterControlAction,
        descriptor: ControlCenterControlDescriptor,
        size: ControlCenterTileSize
    ) async -> ControlCenterControlState? {
        guard !automated else { return nil }
        let mist = clipboardStore.mistEnabled
        if descriptor.pluginID == ControlCenterBuiltInID.systemPluginID {
            return await performSystemControlCenterAction(action, descriptor: descriptor, mistEnabled: mist)
        }
        do {
            let updated = try await pluginRegistry.performControlCenterAction(
                pluginID: descriptor.pluginID,
                controlID: descriptor.id,
                action: action,
                size: size,
                mistEnabled: mist
            )
            menus.updateStatusIcon()
            islandHost.refreshActiveIslandWidgetSnapshots()
            return updated
        } catch {
            WeaveBoundaryDiagnostics.record(error, domain: .plugin, operation: "controlCenter.performAction")
            return nil
        }
    }

    // MARK: - Built-In System Controls

    private func resolveSystemControlCenterState(
        for descriptor: ControlCenterControlDescriptor,
        mistEnabled: Bool
    ) -> ControlCenterControlState {
        switch descriptor.id {
        case ControlCenterBuiltInID.island:
            let expanded = islandHost.context.state != .dormant
            var compartmentOptions: [ControlCenterDetailOption] = [
                ControlCenterDetailOption(
                    id: "toggle",
                    title: text("shortcut.action.toggleIsland"),
                    iconName: "weaveIsland",
                    dismissesOnSelect: true
                ),
                .divider(id: "island-compartments"),
            ]
            for compartment in islandHost.availableCompartments {
                compartmentOptions.append(
                    ControlCenterDetailOption(
                        id: "compartment.\(compartment.rawValue)",
                        title: text(compartment.menuTitleKey),
                        iconName: compartment.menuIcon.rawValue,
                        isSelected: islandHost.context.state == .expanded
                            && islandHost.context.activePluginCompartmentID == nil
                            && islandHost.context.activeCompartment == compartment,
                        dismissesOnSelect: true
                    )
                )
            }
            return ControlCenterControlState(
                controlID: descriptor.id,
                subtitle: text(expanded ? "controlCenter.state.expanded" : "controlCenter.state.dormant"),
                isActive: expanded,
                isEnabled: !automated,
                detailOptions: compartmentOptions
            )

        case ControlCenterBuiltInID.themeToggle:
            let isDark = resolvedColorScheme == .dark
            return ControlCenterControlState(
                controlID: descriptor.id,
                subtitle: text(isDark ? "settings.appearance.theme.obsidian" : "settings.appearance.theme.celadon"),
                iconOverride: isDark ? "focusQuiet" : "sunHorizon",
                isActive: isDark,
                isEnabled: true,
                accentToneOverride: isDark ? .blue : .amber
            )

        case ControlCenterBuiltInID.weft:
            if mistEnabled {
                return .mistRedacted(controlID: descriptor.id)
            }
            return ControlCenterControlState(
                controlID: descriptor.id,
                subtitle: weftHost.isRevealed ? text("controlCenter.state.expanded") : nil,
                isActive: weftHost.isRevealed,
                isEnabled: !automated
            )

        case ControlCenterBuiltInID.openDesk:
            let open = windows.hub?.isVisible == true
            return ControlCenterControlState(
                controlID: descriptor.id,
                subtitle: "⌘O",
                isActive: open,
                isEnabled: !automated
            )

        case ControlCenterBuiltInID.workspaceProfile:
            let activeBuiltIn = activeWorkspaceProfile
            let activeLabel: String = if let customID = activeCustomProfileID,
                                         let custom = customWorkspaceProfiles.first(where: { $0.id == customID }) {
                custom.name
            } else if let activeBuiltIn {
                text(activeBuiltIn.localizationKey)
            } else {
                text(WorkspaceProfile.allRound.localizationKey)
            }
            var options: [ControlCenterDetailOption] = WorkspaceProfile.allCases.map { profile in
                ControlCenterDetailOption(
                    id: "profile.\(profile.rawValue)",
                    title: text(profile.localizationKey),
                    iconName: "workspaceProfiles",
                    isSelected: activeCustomProfileID == nil && (activeBuiltIn ?? .allRound) == profile
                )
            }
            if !customWorkspaceProfiles.isEmpty {
                options.append(.divider(id: "custom-profiles"))
                for custom in customWorkspaceProfiles {
                    options.append(
                        ControlCenterDetailOption(
                            id: "custom.\(custom.id.uuidString)",
                            title: custom.name,
                            iconName: "star",
                            isSelected: activeCustomProfileID == custom.id
                        )
                    )
                }
            }
            return ControlCenterControlState(
                controlID: descriptor.id,
                subtitle: activeLabel,
                isActive: activeCustomProfileID != nil || (activeBuiltIn != nil && activeBuiltIn != .allRound),
                isEnabled: !automated,
                detailOptions: options
            )

        default:
            return ControlCenterControlState(controlID: descriptor.id, isEnabled: false)
        }
    }

    private func performSystemControlCenterAction(
        _ action: ControlCenterControlAction,
        descriptor: ControlCenterControlDescriptor,
        mistEnabled: Bool
    ) async -> ControlCenterControlState? {
        switch descriptor.id {
        case ControlCenterBuiltInID.island:
            switch action {
            case .trigger:
                toggleIsland(nil)
            case .selectDetailOption(let optionID):
                switch optionID {
                case "toggle":
                    toggleIsland(nil)
                case "compartment.hub":
                    islandHost.selectCompartment(.hub)
                case "compartment.shelf":
                    islandHost.selectCompartment(.shelf)
                case "compartment.activity":
                    islandHost.selectCompartment(.activity)
                default:
                    break
                }
            default:
                break
            }

        case ControlCenterBuiltInID.themeToggle:
            let nextDark: Bool = switch action {
            case .setBool(let dark): dark
            default: resolvedColorScheme != .dark
            }
            updateAppearance { prefs in
                prefs.themeMode = nextDark ? .obsidianDark : .celadonLight
            }

        case ControlCenterBuiltInID.weft:
            guard !mistEnabled else { return .mistRedacted(controlID: descriptor.id) }
            islandHost.triggerShortcut(.showClipboard)

        case ControlCenterBuiltInID.openDesk:
            openHubAtPreferredTab()

        case ControlCenterBuiltInID.workspaceProfile:
            if case .selectDetailOption(let optionID) = action {
                if optionID.hasPrefix("profile."),
                   let profile = WorkspaceProfile(rawValue: String(optionID.dropFirst("profile.".count))) {
                    await applyWorkspaceProfile(profile)
                } else if optionID.hasPrefix("custom."),
                          let uuid = UUID(uuidString: String(optionID.dropFirst("custom.".count))),
                          let custom = customWorkspaceProfiles.first(where: { $0.id == uuid }) {
                    await applyCustomWorkspaceProfile(custom)
                }
            }

        default:
            break
        }
        return resolveSystemControlCenterState(for: descriptor, mistEnabled: clipboardStore.mistEnabled)
    }
}
