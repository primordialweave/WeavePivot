import AppKit
import Foundation
import os
import WeaveKernelCore
import WeavePluginKit

extension WeaveMenuBarPlugin {
    // MARK: - Phase 4 Local JSON Transfer & Read-Only System Indicator Guide

    /// Exports 敛星's portable configuration as versioned JSON (`MB-P4-01`).
    /// Never exports `com.apple.*`, own bundle ID, or sensitive engine / permission escalation flags.
    public func exportConfigurationJSONData() async throws -> Data {
        let state = await MainActor.run { self.persistedState }
        return try MenuBarConfigTransfer.exportJSONData(from: state, ownBundleID: ownBundleID)
    }

    /// Atomically validates and imports a versioned JSON snapshot (`MB-P4-01`).
    /// Strips `com.apple.*` & own bundle ID, preserves local sensitive switches without escalation,
    /// and leaves existing state completely untouched if validation fails.
    @discardableResult
    public func importConfigurationJSONData(
        _ data: Data,
        refreshHost: Bool = true
    ) async throws -> MenuBarConfigImportReport {
        let currentState = await MainActor.run { self.persistedState }
        let (mergedState, report) = try MenuBarConfigTransfer.importJSONData(
            data,
            into: currentState,
            ownBundleID: ownBundleID
        )

        let settings = await MainActor.run { () -> (any PluginSettingsBroker)? in
            self.cancelAllTemporaryAllows()
            self.persistedState = mergedState
            _ = self.pruneNonManageablePersistedEntries()
            self.revision += 1
            return self.activeContext?.services?.settings
        }

        // Sync non-sensitive policy fields back to PluginSettingsStore so Settings controls stay aligned.
        if let settings {
            try? await settings.setValue(.string(mergedState.autoHidePolicy.rawValue), forKey: SettingKey.autoHidePolicy)
            try? await settings.setValue(.bool(mergedState.autoHideNewApps), forKey: SettingKey.autoHideNewApps)
            try? await settings.setValue(.string(mergedState.autoRehidePolicy.rawValue), forKey: SettingKey.autoRehidePolicy)
            try? await settings.setValue(.string(mergedState.wideDisplayPolicy.rawValue), forKey: SettingKey.wideDisplayPolicy)
            try? await settings.setValue(.bool(mergedState.scenarioLinkageEnabled), forKey: SettingKey.scenarioLinkageEnabled)
            try? await settings.setValue(.string(mergedState.mistShieldPolicy.rawValue), forKey: SettingKey.mistShieldPolicy)
            try? await settings.setValue(.bool(mergedState.batteryRevealEnabled), forKey: SettingKey.batteryRevealEnabled)
        }

        await savePersistedState()
        await reconcileHidingEngine()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
        return report
    }

    /// Toggles the opt-in read-only Control Center indicator guide (`MB-P4-02`, default OFF).
    public func setShowSystemIndicatorsGuide(_ enabled: Bool, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.showSystemIndicatorsGuide = enabled
            if !enabled {
                self.readOnlySystemIndicators = []
            }
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.showSystemIndicatorsGuide)
        }
        await savePersistedState()
        if enabled {
            _ = await scanReadOnlySystemIndicators()
        }
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Scans running `com.apple.*` menu-bar indicators strictly read-only for Settings guidance (`MB-P4-02`).
    /// Never writes any `com.apple.*` entry into `persistedState`, `discoveredItems`, or hiding allowlists.
    @discardableResult
    public func scanReadOnlySystemIndicators() async -> [MenuBarSystemIndicatorEntry] {
        let enabled = await MainActor.run { self.persistedState.showSystemIndicatorsGuide }
        guard enabled else {
            await MainActor.run {
                self.readOnlySystemIndicators = []
            }
            return []
        }
        let scanned = await scanner.scanSystemIndicatorsReadOnly()
        let filtered = scanned.filter { MenuBarAllowlist.isAppleProcess($0.bundleID) }
        await MainActor.run {
            self.readOnlySystemIndicators = filtered
        }
        return filtered
    }

    /// Computes the live effective hiding resolution from current runtime display, scenario, Mist Shield, and power states.
    @MainActor
    public func currentEffectiveResolution() -> MenuBarEffectiveResolution {
        MenuBarProfileEngine.resolveEffectiveSets(
            state: persistedState,
            runningBundleIDs: scanner.runningApplicationBundleIDs(),
            isTemporarilyRevealed: isTemporarilyRevealed,
            temporarilyAllowedBundleIDs: temporarilyAllowedBundleIDs,
            displayEnvironment: displayEnvironment,
            activeWorkspaceProfileID: activeWorkspaceProfileID,
            isMistShieldEnabled: isMistShieldEnabled,
            powerState: powerState,
            ownBundleID: ownBundleID
        )
    }

    // MARK: - Phase 2 Display, Scenario, Mist Shield & Smart Triggers

    /// Handles a deduplicated display topology flip (`MB-P2-01`).
    public func handleDisplayEnvironmentChanged(
        _ environment: MenuBarDisplayEnvironment,
        refreshHost: Bool = true
    ) async {
        let changed = await MainActor.run { () -> Bool in
            guard self.displayEnvironment != environment else { return false }
            self.displayEnvironment = environment
            self.revision += 1
            return true
        }
        guard changed else { return }
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Handles a deduplicated AC / Battery / Low-Power transition (`MB-P2-03`).
    public func handlePowerStateChanged(
        _ nextPowerState: MenuBarPowerSourceState,
        refreshHost: Bool = true
    ) async {
        let changed = await MainActor.run { () -> Bool in
            guard self.powerState != nextPowerState else { return false }
            self.powerState = nextPowerState
            self.revision += 1
            return true
        }
        guard changed else { return }
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Handles a WeavePivot `WorkspaceProfile` switch from the kernel event bus (`MB-P2-02`).
    public func handleWorkspaceProfileChanged(
        _ profileID: String?,
        refreshHost: Bool = true
    ) async {
        let changed = await MainActor.run { () -> Bool in
            guard self.activeWorkspaceProfileID != profileID else { return false }
            self.activeWorkspaceProfileID = profileID
            self.revision += 1
            return true
        }
        guard changed else { return }
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Handles a Mist Shield (`雾隐盾`) toggle from the kernel event bus (`MB-P2-02`).
    public func handleMistShieldChanged(
        _ enabled: Bool,
        refreshHost: Bool = true
    ) async {
        let changed = await MainActor.run { () -> Bool in
            guard self.isMistShieldEnabled != enabled else { return false }
            self.isMistShieldEnabled = enabled
            self.revision += 1
            return true
        }
        guard changed else { return }
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Configures the Display-Aware policy for wide external displays (`MB-P2-01`).
    public func setWideDisplayPolicy(
        _ policy: MenuBarWideDisplayPolicy,
        customHiddenBundleIDs: Set<String>? = nil,
        refreshHost: Bool = true
    ) async {
        await MainActor.run {
            self.persistedState.wideDisplayPolicy = policy
            if let customHiddenBundleIDs {
                self.persistedState.wideDisplayHiddenBundleIDs = customHiddenBundleIDs.filter {
                    self.isManageableBundleID($0)
                }
            }
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.string(policy.rawValue), forKey: SettingKey.wideDisplayPolicy)
        }
        await savePersistedState()
        await reconcileHidingEngine()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Configures the Mist Shield (`雾隐盾`) menu bar overlay policy (`MB-P2-02`).
    public func setMistShieldPolicy(
        _ policy: MenuBarMistShieldPolicy,
        additionalHiddenBundleIDs: Set<String>? = nil,
        refreshHost: Bool = true
    ) async {
        await MainActor.run {
            self.persistedState.mistShieldPolicy = policy
            if let additionalHiddenBundleIDs {
                self.persistedState.mistShieldHiddenBundleIDs = additionalHiddenBundleIDs.filter {
                    self.isManageableBundleID($0)
                }
            }
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.string(policy.rawValue), forKey: SettingKey.mistShieldPolicy)
        }
        await savePersistedState()
        await reconcileHidingEngine()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Toggles automatic linkage with WeavePivot's `WorkspaceProfile` switcher (`MB-P2-02`).
    public func setScenarioLinkageEnabled(_ enabled: Bool, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.scenarioLinkageEnabled = enabled
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.scenarioLinkageEnabled)
        }
        await savePersistedState()
        await reconcileHidingEngine()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Sets or removes an explicit menu bar rule binding for a specific `WorkspaceProfile` ID (`MB-P2-02`).
    public func setScenarioBinding(
        _ binding: MenuBarScenarioProfileBinding?,
        forProfileID profileID: String,
        refreshHost: Bool = true
    ) async {
        guard !profileID.isEmpty else { return }
        await MainActor.run {
            if let binding {
                let sanitized = MenuBarScenarioProfileBinding(
                    mode: binding.mode,
                    customHiddenBundleIDs: binding.customHiddenBundleIDs.filter { self.isManageableBundleID($0) }
                )
                self.persistedState.scenarioBindings[profileID] = sanitized
            } else {
                self.persistedState.scenarioBindings.removeValue(forKey: profileID)
            }
            self.revision += 1
        }
        await savePersistedState()
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Configures the smart auto-collection policy for newly launched apps (`MB-P2-03`).
    public func setAutoHidePolicy(_ policy: MenuBarAutoHidePolicy, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.autoHidePolicy = policy
            self.persistedState.autoHideNewApps = (policy != .off)
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.string(policy.rawValue), forKey: SettingKey.autoHidePolicy)
            try? await settings.setValue(.bool(policy != .off), forKey: SettingKey.autoHideNewApps)
        }
        await savePersistedState()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Configures automatic battery-mode release for power-monitoring apps (`MB-P2-03`).
    public func setBatteryRevealEnabled(
        _ enabled: Bool,
        visibleBundleIDs: Set<String>? = nil,
        refreshHost: Bool = true
    ) async {
        await MainActor.run {
            self.persistedState.batteryRevealEnabled = enabled
            if let visibleBundleIDs {
                self.persistedState.batteryVisibleBundleIDs = visibleBundleIDs.filter {
                    self.isManageableBundleID($0)
                }
            }
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.batteryRevealEnabled)
        }
        await savePersistedState()
        await reconcileHidingEngine()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    // MARK: - Phase 3 Dual View, Gesture Reveal & History Purification (`MB-P3-01` ～ `MB-P3-03`)

    /// Switches and persists 敛星's deck presentation mode (`.detailedList` ↔ `.compactStarGrid`, `MB-P3-01`).
    public func setDeckDisplayMode(_ mode: MenuBarDeckDisplayMode, refreshHost: Bool = true) async {
        let changed = await MainActor.run { () -> Bool in
            guard self.persistedState.deckDisplayMode != mode else { return false }
            self.persistedState.deckDisplayMode = mode
            self.revision += 1
            return true
        }
        guard changed else { return }
        await savePersistedState()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Toggles opt-in hover-to-open popover on 敛星's pinned standalone menu bar icon (`MB-P3-02`, default OFF).
    public func setHoverRevealPopoverEnabled(_ enabled: Bool, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.hoverRevealPopoverEnabled = enabled
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.hoverRevealPopoverEnabled)
        }
        await savePersistedState()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            self.hostActions.onGestureRevealConfigChanged(
                self.persistedState.hoverRevealPopoverEnabled,
                self.persistedState.menuBarScrollRevealEnabled
            )
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Toggles opt-in top menu bar blank-zone scroll wheel to toggle Temporary Reveal (`MB-P3-02`, default OFF).
    public func setMenuBarScrollRevealEnabled(_ enabled: Bool, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.menuBarScrollRevealEnabled = enabled
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.menuBarScrollRevealEnabled)
        }
        await savePersistedState()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            self.hostActions.onGestureRevealConfigChanged(
                self.persistedState.hoverRevealPopoverEnabled,
                self.persistedState.menuBarScrollRevealEnabled
            )
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Returns persisted third-party bundle IDs that are neither currently running nor installed on disk (`MB-P3-03`).
    @MainActor
    public func uninstalledPersistedBundleIDs() -> Set<String> {
        let running = scanner.runningApplicationBundleIDs()
        var candidates: Set<String> = persistedState.knownBundleIDs
        candidates.formUnion(persistedState.hiddenBundleIDs)
        candidates.formUnion(persistedState.alwaysHiddenBundleIDs)
        candidates.formUnion(persistedState.pinnedVisibleBundleIDs)
        candidates.formUnion(persistedState.pinnedBundleIDs)
        candidates.formUnion(persistedState.wideDisplayHiddenBundleIDs)
        candidates.formUnion(persistedState.mistShieldHiddenBundleIDs)
        candidates.formUnion(persistedState.batteryVisibleBundleIDs)
        candidates.formUnion(persistedState.knownAppNames.keys)
        for binding in persistedState.scenarioBindings.values {
            candidates.formUnion(binding.customHiddenBundleIDs)
        }
        let checkInstalled = isAppInstalledProvider
        return Set(candidates.filter { bundleID in
            isManageableBundleID(bundleID) && !running.contains(bundleID) && !checkInstalled(bundleID)
        })
    }

    /// Removes only uninstalled apps from persisted state while preserving installed-but-not-running items (`MB-P3-03`).
    @discardableResult
    public func cleanupUninstalledApps(refreshHost: Bool = true) async -> Set<String> {
        let removed: Set<String> = await MainActor.run {
            let uninstalled = self.uninstalledPersistedBundleIDs()
            guard !uninstalled.isEmpty else { return [] }
            self.persistedState.hiddenBundleIDs.subtract(uninstalled)
            self.persistedState.alwaysHiddenBundleIDs.subtract(uninstalled)
            self.persistedState.pinnedVisibleBundleIDs.subtract(uninstalled)
            self.persistedState.knownBundleIDs.subtract(uninstalled)
            self.persistedState.pinnedBundleIDs.subtract(uninstalled)
            self.persistedState.pinnedOrder = MenuBarPersistedState.normalizedPinnedOrder(
                self.persistedState.pinnedOrder,
                pinnedSet: self.persistedState.pinnedBundleIDs
            )
            self.persistedState.wideDisplayHiddenBundleIDs.subtract(uninstalled)
            self.persistedState.mistShieldHiddenBundleIDs.subtract(uninstalled)
            self.persistedState.batteryVisibleBundleIDs.subtract(uninstalled)
            for id in uninstalled {
                self.persistedState.knownAppNames.removeValue(forKey: id)
                self.cachedEntriesByBundleID.removeValue(forKey: id)
            }
            self.persistedState.scenarioBindings = self.persistedState.scenarioBindings.mapValues { binding in
                MenuBarScenarioProfileBinding(
                    mode: binding.mode,
                    customHiddenBundleIDs: binding.customHiddenBundleIDs.subtracting(uninstalled)
                )
            }
            self.revision += 1
            return uninstalled
        }
        guard !removed.isEmpty else { return [] }
        await savePersistedState()
        await reconcileHidingEngine()
        await MainActor.run {
            let template = self.hostActions.localize("plugin.menubar.toast.cleanedUninstalled", "Cleaned %lld uninstalled app(s)")
            let message = String(format: template, Int64(removed.count))
            self.hostActions.showToast(message, false)
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
        return removed
    }

    /// Aggregates discovered third-party items + remembered persisted apps into per-app rows for UI and tests.
    /// Apple system processes (`com.apple.*`) and WeavePivot itself are always excluded.
    /// `filterMode` changes view presentation only and never mutates hiding engine state (`MB-P3-03`).
    @MainActor
    public func managedApps(
        filterQuery: String = "",
        filterMode: MenuBarDeckFilterMode = .all
    ) -> [MenuBarManagedApp] {
        let running = scanner.runningApplicationBundleIDs()

        var grouped: [String: [MenuBarItemEntry]] = [:]
        for item in discoveredItems where isManageableBundleID(item.bundleID) {
            grouped[item.bundleID, default: []].append(item)
        }

        let rememberedIDs = persistedState.allHiddenBundleIDs.union(persistedState.knownBundleIDs)
        let favoriteOrderIndex: [String: Int] = Dictionary(
            uniqueKeysWithValues: MenuBarPersistedState
                .normalizedPinnedOrder(persistedState.pinnedOrder, pinnedSet: persistedState.pinnedBundleIDs)
                .enumerated()
                .map { ($0.element, $0.offset) }
        )

        var apps: [MenuBarManagedApp] = []
        apps.reserveCapacity(grouped.count + rememberedIDs.count)

        for (bundleID, rawEntries) in grouped {
            let entries = rawEntries.sorted { $0.itemIndex < $1.itemIndex }
            let first = entries[0]
            let overflowed = entries.contains(where: \.isOverflowed)
            apps.append(
                MenuBarManagedApp(
                    bundleID: bundleID,
                    appName: first.appName,
                    appBundlePath: first.appBundlePath,
                    isSystemApp: false,
                    isRunning: running.contains(bundleID),
                    isOverflowed: overflowed,
                    itemCount: entries.count,
                    primaryItemID: first.id,
                    tier: persistedState.tier(for: bundleID),
                    isFavoritePinned: persistedState.pinnedBundleIDs.contains(bundleID),
                    subItems: entries
                )
            )
        }

        for rememberedID in rememberedIDs where grouped[rememberedID] == nil && isManageableBundleID(rememberedID) {
            let isRunning = running.contains(rememberedID)
            let tier = persistedState.tier(for: rememberedID)
            // Running `.pinnedVisible` apps without a live status item are not menu-bar apps right now;
            // running hidden apps stay clickable, and non-running persisted apps fold into "Not Running (N)".
            if isRunning && tier == .pinnedVisible {
                continue
            }
            let cachedEntries = (cachedEntriesByBundleID[rememberedID] ?? []).sorted { $0.itemIndex < $1.itemIndex }
            let primaryCached = cachedEntries.first
            let name = persistedState.knownAppNames[rememberedID] ?? primaryCached?.appName ?? rememberedID
            let resolvedBundlePath = primaryCached?.appBundlePath ?? resolveAppBundlePath(for: rememberedID)
            let resolvedPrimaryItemID: String? = isRunning
                ? (primaryCached?.id ?? (Self.syntheticItemIDPrefix + rememberedID))
                : nil
            apps.append(
                MenuBarManagedApp(
                    bundleID: rememberedID,
                    appName: name,
                    appBundlePath: resolvedBundlePath,
                    isSystemApp: false,
                    isRunning: isRunning,
                    isOverflowed: false,
                    itemCount: isRunning ? cachedEntries.count : 0,
                    primaryItemID: resolvedPrimaryItemID,
                    tier: tier,
                    isFavoritePinned: persistedState.pinnedBundleIDs.contains(rememberedID),
                    subItems: isRunning ? cachedEntries : []
                )
            )
        }

        let filtered = apps.filter { app in
            switch filterMode {
            case .all:
                break
            case .running:
                guard app.isRunning else { return false }
            case .collected:
                guard app.tier != .pinnedVisible else { return false }
            }
            return MenuBarSearchMatcher.matches(
                query: filterQuery,
                appName: app.appName,
                bundleID: app.bundleID
            )
        }

        return filtered.sorted { lhs, rhs in
            if lhs.isFavoritePinned != rhs.isFavoritePinned {
                return lhs.isFavoritePinned && !rhs.isFavoritePinned
            }
            if lhs.isFavoritePinned && rhs.isFavoritePinned {
                let lhsRank = favoriteOrderIndex[lhs.bundleID] ?? Int.max
                let rhsRank = favoriteOrderIndex[rhs.bundleID] ?? Int.max
                if lhsRank != rhsRank { return lhsRank < rhsRank }
            }
            let lhsHidden = lhs.tier != .pinnedVisible
            let rhsHidden = rhs.tier != .pinnedVisible
            if lhsHidden != rhsHidden { return lhsHidden && !rhsHidden }
            if lhs.tier != rhs.tier {
                // Keep `.alwaysHidden` cleanly grouped after `.collected` or deterministically ordered.
                return lhs.tier == .alwaysHidden && rhs.tier == .collected
            }
            if lhs.isOverflowed != rhs.isOverflowed { return lhs.isOverflowed && !rhs.isOverflowed }
            return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
        }
    }

    func isManageableBundleID(_ bundleID: String) -> Bool {
        !bundleID.isEmpty && bundleID != ownBundleID && !MenuBarAllowlist.isAppleProcess(bundleID)
    }

    @MainActor
    func resolveAppBundlePath(for bundleID: String) -> String? {
        if let runningPath = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .first(where: { !$0.isTerminated })?
            .bundleURL?.path {
            return runningPath
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.path
    }
}
