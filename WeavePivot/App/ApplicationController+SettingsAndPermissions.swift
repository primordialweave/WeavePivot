import AppKit
import EventKit
import Observation
import os
import SwiftUI
import UniformTypeIdentifiers

/// Composition/lifecycle root connecting Shell, `PluginRegistry`, `WeaveKernel/StageHosts`, and V0.1 plugins.
@MainActor
extension ApplicationController {
    func isPluginEnabled(_ pluginID: String) -> Bool {
        if pluginID == DeskPlugin.pluginID { return true }
        return !disabledPluginIDs.contains(pluginID)
    }

    func setPluginEnabled(_ enabled: Bool, pluginID: String) async {
        guard pluginID != DeskPlugin.pluginID else { return }
        if enabled {
            disabledPluginIDs.remove(pluginID)
        } else {
            disabledPluginIDs.insert(pluginID)
            await pluginNetworkGateway.cancelAllRequests(for: pluginID)
        }
        activeWorkspaceProfile = nil
        activeCustomProfileID = nil
        let updatedDisabled = disabledPluginIDs
        _ = try? settingsStore.update { prefs in
            prefs.disabledPluginIDs = updatedDisabled
            prefs.activeProfile = nil
            prefs.activeCustomProfileID = nil
        }
        await reconcilePluginIntent(additionalID: pluginID)
    }

    func applyWorkspaceProfile(_ profile: WorkspaceProfile) async {
        activeWorkspaceProfile = profile
        activeCustomProfileID = nil
        disabledPluginIDs = profile.disabledPluginIDs
        _ = try? settingsStore.update { prefs in
            prefs.activeProfile = profile
            prefs.activeCustomProfileID = nil
            prefs.disabledPluginIDs = profile.disabledPluginIDs
        }
        applyIslandLinkageForProfile(
            scenario: profile.linkedIslandScenario,
            hidesInCapture: profile.hidesIslandInScreenCapture
        )
        setMistEnabled(profile.enablesMistShield)
        await reconcilePluginIntent()
        await kernelEventBus.publish(.workspaceProfileChanged(profileID: profile.rawValue))
    }

    /// Synchronizes Weave Island 2.0 persona & capture-stealth with the active Workspace Profile (`ADR-024` Phase 3).
    /// Snapshots the user's customized `IslandPreferences` before the first profile override and restores them
    /// losslessly when returning to `.allRound` or a custom profile without Island linkage.
    func applyIslandLinkageForProfile(
        scenario: IslandScenarioPreset?,
        hidesInCapture: Bool?
    ) {
        if scenario == nil && hidesInCapture == nil {
            guard let saved = settingsStore.current.islandPreferencesBeforeProfileOverride else { return }
            var next = currentUserSettings
            next.applyIslandPreferences(saved)
            _ = try? settingsStore.update { prefs in
                prefs.islandPreferencesBeforeProfileOverride = nil
            }
            updateClipboardSettings(next)
            return
        }

        let baseline = settingsStore.current.islandPreferencesBeforeProfileOverride ?? currentUserSettings.island
        if settingsStore.current.islandPreferencesBeforeProfileOverride == nil {
            _ = try? settingsStore.update { prefs in
                prefs.islandPreferencesBeforeProfileOverride = baseline
            }
        }
        var targetIsland = baseline
        if let scenario {
            scenario.apply(to: &targetIsland)
        }
        if let hidesInCapture {
            targetIsland.hideInScreenCaptureAndSharing = hidesInCapture
        }
        var next = currentUserSettings
        next.applyIslandPreferences(targetIsland)
        updateClipboardSettings(next)
    }

    func reconcilePluginIntent(additionalID: String? = nil) async {
        menus.syncPinnedPluginStatusItems()
        pluginIntentGeneration &+= 1
        let generation = pluginIntentGeneration
        syncScreenshotWatcher(enabled: settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
        var optionalIDs = [
            ClipboardPlugin.pluginID,
            CapturePlugin.pluginID,
            FlowPlugin.pluginID,
            ArchiveConvertPlugin.pluginID,
            QuickNotePlugin.pluginID,
            CalendarPlugin.pluginID
        ]
        let registeredSnapshots = await pluginRegistry.snapshots()
        for snap in registeredSnapshots where snap.manifest.canDisable && !optionalIDs.contains(snap.id) {
            optionalIDs.append(snap.id)
        }
        if let additionalID {
            optionalIDs.removeAll { $0 == additionalID }
            optionalIDs.insert(additionalID, at: 0)
        }
        for id in optionalIDs {
            // Any newer intent reconciles the full desired set, including unapplied changes from this run.
            guard pluginIntentGeneration == generation else { return }
            let shouldEnable = !disabledPluginIDs.contains(id)
            try? await pluginRegistry.setEnabled(shouldEnable, id: id)
        }
        guard pluginIntentGeneration == generation else { return }
        await refreshPluginRegistryState()
        syncScreenshotWatcher(enabled: settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
        syncIslandWorkflowCommands()
        menus.relabel()
    }

    func refreshPluginRegistryState() async {
        let snapshots = await pluginRegistry.snapshots()
        let activeSettings = await pluginRegistry.activeSettingsDescriptors()
        let activeShortcuts = await pluginRegistry.activeShortcutDescriptors()
        let activeIslandWidgets = await pluginRegistry.activeIslandWidgetDescriptors()
        let auditEntries = await pluginRegistry.permissionAuditEntries()
        pluginSnapshots = snapshots
        activePluginSettingsDescriptors = activeSettings
        islandHost.updateRegisteredIslandWidgets(activeIslandWidgets)
        await islandHost.refreshIslandLiveWingsNow()
        permissionAuditEntries = auditEntries
        islandHost.syncPluginShortcuts(
            activeDescriptors: activeShortcuts,
            disabledOwnerIDs: disabledPluginIDs,
            persistedBindings: settingsStore.current.shortcutBindings
        )
        await syncDynamicPluginContributions()
    }

    func validateLocalPluginBundle(at url: URL) async -> PluginPackageValidationReport {
        let kernelVersion = pluginRegistry.kernelVersion
        let allowed = await pluginRegistry.allowedCapabilitiesByTier
        return await Task.detached(priority: .userInitiated) {
            PluginPackageValidator.validate(
                bundleURL: url,
                currentKernelVersion: kernelVersion,
                allowedCapabilitiesByTier: allowed
            )
        }.value
    }

    func declarativeSettingValue(for field: PluginSettingField, pluginID: String) -> PluginSettingValue {
        _ = pluginSettingsRevision
        let userSettings = currentUserSettings
        switch (pluginID, field.id) {
        case (CapturePlugin.pluginID, "captureAutoHangToWeft"):
            return .bool(userSettings.captureAutoHangToWeft)
        case (CapturePlugin.pluginID, "capturePostSelectionMode"):
            if let persisted = pluginSettingsStore.value(forKey: field.id, pluginID: pluginID) {
                return persisted
            }
            return .string(userSettings.captureAutoHangToWeft ? "autoHangWeft" : "inlineAnnotate")
        case (CapturePlugin.pluginID, "watchSystemScreenshotsEnabled"):
            return .bool(userSettings.watchSystemScreenshotsEnabled)
        case (FlowPlugin.pluginID, "deskAutoRuleSuggestionsEnabled"):
            return .bool(userSettings.deskAutoRuleSuggestionsEnabled)
        default:
            if let persisted = pluginSettingsStore.value(forKey: field.id, pluginID: pluginID) {
                return persisted
            }
            switch field.control {
            case .toggle(let defaultValue):
                return .bool(defaultValue)
            case .segmented(_, let defaultID), .dropdown(_, let defaultID):
                return .string(defaultID)
            case .text(_, let defaultValue, _):
                return .string(defaultValue)
            case .slider(_, _, _, _, let defaultValue):
                return .double(defaultValue)
            case .multiSelect(_, let defaultOptionIDs):
                return .stringList(defaultOptionIDs)
            case .folderPicker:
                return .string("")
            case .templateText(_, let defaultValue, _):
                return .string(defaultValue)
            case .permissionLink, .secret:
                return .bool(false)
            }
        }
    }

    func setDeclarativeSettingValue(_ value: PluginSettingValue, for field: PluginSettingField, pluginID: String) {
        if case .secret = field.control {
            // Secrets live strictly in Keychain (`PluginSecretStore`), never in JSON `PluginSettingsStore` (`ADR-026`).
            return
        }
        switch (pluginID, field.id) {
        case (CapturePlugin.pluginID, "captureAutoHangToWeft"):
            if let flag = value.boolValue {
                var updated = settingsStore.current.userSettings
                updated.captureAutoHangToWeft = flag
                updateClipboardSettings(updated)
            }
        case (CapturePlugin.pluginID, "capturePostSelectionMode"):
            try? pluginSettingsStore.setValue(value, forKey: field.id, pluginID: pluginID)
            pluginSettingsRevision &+= 1
            if let mode = value.stringValue {
                var updated = settingsStore.current.userSettings
                updated.captureAutoHangToWeft = (mode == "autoHangWeft")
                updateClipboardSettings(updated)
            }
            syncCaptureOutputOptions()
        case (CapturePlugin.pluginID, "watchSystemScreenshotsEnabled"):
            if let flag = value.boolValue {
                var updated = settingsStore.current.userSettings
                updated.watchSystemScreenshotsEnabled = flag
                updateClipboardSettings(updated)
            }
        case (FlowPlugin.pluginID, "deskAutoRuleSuggestionsEnabled"):
            if let flag = value.boolValue {
                var updated = settingsStore.current.userSettings
                updated.deskAutoRuleSuggestionsEnabled = flag
                updateClipboardSettings(updated)
                Task { [weak self] in
                    await self?.pluginRegistry.notifySettingChanged(
                        pluginID: FlowPlugin.pluginID,
                        key: field.id,
                        value: value
                    )
                }
            }
        default:
            try? pluginSettingsStore.setValue(value, forKey: field.id, pluginID: pluginID)
            pluginSettingsRevision &+= 1
            if pluginID == CapturePlugin.pluginID {
                syncCaptureOutputOptions()
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.pluginRegistry.notifySettingChanged(
                    pluginID: pluginID,
                    key: field.id,
                    value: value
                )
                self.islandHost.refreshActiveIslandWidgetSnapshots()
            }
        }
    }

    /// Applies persisted declarative capture workflow & output preferences to `captureCoordinator` (`CAP-P0-05`, `CAP-P1-07`).
    func syncCaptureOutputOptions() {
        let pid = CapturePlugin.pluginID
        let formatRaw = pluginSettingsStore.value(forKey: "captureOutputFormat", pluginID: pid)?.stringValue ?? "png"
        let qualityRaw = pluginSettingsStore.value(forKey: "captureCompressionQuality", pluginID: pid)?.stringValue ?? "0.88"
        let downscale1x = pluginSettingsStore.value(forKey: "captureDownscale1x", pluginID: pid)?.boolValue ?? false
        let convertSRGB = pluginSettingsStore.value(forKey: "captureConvertToSRGB", pluginID: pid)?.boolValue ?? false
        let showsCursor = pluginSettingsStore.value(forKey: "captureShowsCursor", pluginID: pid)?.boolValue ?? false
        let hideDesktopIcons = pluginSettingsStore.value(forKey: "captureHideDesktopIcons", pluginID: pid)?.boolValue ?? false

        let modeRaw = pluginSettingsStore.value(forKey: "capturePostSelectionMode", pluginID: pid)?.stringValue
            ?? (currentUserSettings.captureAutoHangToWeft ? "autoHangWeft" : "inlineAnnotate")
        captureCoordinator.postSelectionMode = CapturePostSelectionMode(rawValue: modeRaw) ?? .inlineAnnotate
        captureCoordinator.visualSnapEnabled = pluginSettingsStore.value(forKey: "captureVisualSnapEnabled", pluginID: pid)?.boolValue ?? true
        captureCoordinator.magnifierEnabled = pluginSettingsStore.value(forKey: "captureMagnifierEnabled", pluginID: pid)?.boolValue ?? true
        captureCoordinator.delaySeconds = Int(pluginSettingsStore.value(forKey: "captureDelaySeconds", pluginID: pid)?.stringValue ?? "3") ?? 3
        captureCoordinator.quickAccessAutoDismissSeconds = Int(pluginSettingsStore.value(forKey: "captureQuickAccessAutoDismiss", pluginID: pid)?.stringValue ?? "0") ?? 0
        captureCoordinator.shutterSoundEnabled = pluginSettingsStore.value(forKey: "captureShutterSoundEnabled", pluginID: pid)?.boolValue ?? true
        captureCoordinator.filenameTemplate = pluginSettingsStore.value(forKey: "captureFilenameTemplate", pluginID: pid)?.stringValue
            ?? CaptureFilenameFormatter.defaultTemplate

        captureCoordinator.outputOptions = CaptureOutputOptions(
            format: ImageOutputFormat(rawValue: formatRaw) ?? .png,
            compressionQuality: Double(qualityRaw) ?? 0.88,
            downscaleRetinaTo1x: downscale1x,
            stripMetadata: false,
            convertToSRGB: convertSRGB,
            showsCursor: showsCursor,
            hideDesktopIcons: hideDesktopIcons
        )
        captureCoordinator.sensitiveRegexPatterns = currentUserSettings.customSensitiveRegexPatterns
    }

    /// Passive macOS screen recording status check (zero prompts).
    func isScreenRecordingGranted() -> Bool {
        guard !automated else { return false }
        return CGPreflightScreenCaptureAccess()
    }

    /// Passively refreshes live permission states when the app returns to the foreground.
    func refreshLivePermissionStates() {
        guard !automated else { return }
        captureCoordinator.refreshPermissionState()
    }

    /// Explicit user-triggered screen recording authorization request.
    @discardableResult
    func requestScreenRecordingPermission() -> Bool {
        guard !automated else { return false }
        return CGRequestScreenCaptureAccess()
    }

    /// Strictly passive Calendar TCC status check (`ADR-006`, `ADR-022`, `ADR-025`) — never triggers an OS prompt.
    func calendarPermissionState() -> PermissionState {
        guard !automated else { return .notDetermined }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            return .granted
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted, .writeOnly:
            return .denied
        @unknown default:
            return .notDetermined
        }
    }

    /// Strictly passive Automation TCC status check across local music players (zero OS prompt).
    func automationPermissionState() -> PermissionState {
        guard !automated else { return .notDetermined }
        return LiveAppleEventsMediaProvider.passiveOverallPermissionState()
    }

    /// Explicit user-triggered local Calendar authorization request (zero unsolicited prompts).
    func requestCalendarPermission() async -> Bool {
        guard !automated else { return false }
        let store = EKEventStore()
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        await islandHost.refreshActiveIslandWidgetSnapshotsNow()
        await islandHost.refreshIslandLiveWingsNow()
        return granted
    }

    func openSystemPrivacySettings(for permission: OSPermissionKind) {
        guard !automated else { return }
        switch permission {
        case .pasteboardRead:
            clipboardStore.openSystemSettingsForClipboardAccess()
        case .accessibility:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        case .screenRecording:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        case .folderBookmark:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                NSWorkspace.shared.open(url)
            }
        case .calendars:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                NSWorkspace.shared.open(url)
            }
        case .automation:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        }
    }


    func updateClipboardSettings(_ next: UserSettings) {
        let updated = try? settingsStore.update { prefs in
            prefs.userSettings = next
        }
        let effective = updated?.userSettings ?? next
        currentUserSettings = effective
        deskStore.copyExternalFilesOnImport = effective.deskCopyExternalFilesOnImport
        deskStore.setAutoRuleSuggestionsEnabled(effective.deskAutoRuleSuggestionsEnabled)
        captureCoordinator.autoHangToWeft = effective.captureAutoHangToWeft
        captureCoordinator.sensitiveRegexPatterns = effective.customSensitiveRegexPatterns
        islandHost.applyGoldRimSettings(effective)
        weftHost.applySettings(effective)
        quickMenuHost.setPinboards(effective.clipboardPinboards)
        syncAppearanceRuntime()
        syncScreenshotWatcher(enabled: effective.watchSystemScreenshotsEnabled)
        var clipboardEffective = effective
        if automated {
            clipboardEffective.clipboardPersistenceEnabled = false
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.clipboardStore.applySettings(clipboardEffective)
            self.syncClipboardPluginPolicies()
        }
    }

    func updateAppearance(_ transform: (inout AppearancePreferences) -> Void) {
        var next = currentUserSettings
        let previousDetached = next.appearance.detachedCapsulePosition
        transform(&next.appearance)
        if next.appearance.detachedCapsulePosition != previousDetached {
            next.island.detachedPosition = next.appearance.detachedCapsulePosition
        }
        updateClipboardSettings(next)
    }

    func updateIslandPreferences(_ transform: (inout IslandPreferences) -> Void) {
        if settingsStore.current.islandPreferencesBeforeProfileOverride != nil {
            _ = try? settingsStore.update { prefs in
                prefs.islandPreferencesBeforeProfileOverride = nil
            }
        }
        var next = currentUserSettings
        var updatedIsland = next.island
        transform(&updatedIsland)
        next.applyIslandPreferences(updatedIsland)
        updateClipboardSettings(next)
    }

    func applyIslandScenarioPreset(_ preset: IslandScenarioPreset) {
        updateIslandPreferences { prefs in
            preset.apply(to: &prefs)
        }
    }

    func resetIslandPreferencesToDefaults() {
        if settingsStore.current.islandPreferencesBeforeProfileOverride != nil {
            _ = try? settingsStore.update { prefs in
                prefs.islandPreferencesBeforeProfileOverride = nil
            }
        }
        var next = currentUserSettings
        next.applyIslandPreferences(.defaults)
        updateClipboardSettings(next)
    }

    func resetAppearanceToDefaults() {
        setAccentMaterial(.imperialEmerald)
        var next = currentUserSettings
        next.appearance = .defaults
        next.applyIslandPreferences(.defaults)
        next.weftHoverZoomEnabled = UserSettings.defaults.weftHoverZoomEnabled
        next.weftSize = UserSettings.defaults.weftSize
        updateClipboardSettings(next)
    }

    func syncAppearanceRuntime() {
        let prefs = currentUserSettings.appearance
        let scheme = prefs.themeMode.resolvedColorScheme(systemScheme: systemIsDark ? .dark : .light)
        JadeAppearanceRuntime.shared.sync(preferences: prefs, systemIsDark: systemIsDark)
        if !automated {
            NSApp?.appearance = prefs.themeMode.nsAppearance
            if let icon = JadeAppIconRenderer.image(for: prefs.appIconStyle, isDark: scheme == .dark) {
                NSApp?.applicationIconImage = icon
            }
        }
        islandHost.applyAppearanceSettings(prefs)
        weftHost.setAppearance(prefs, colorScheme: scheme)
        quickMenuHost.setAppearance(prefs, colorScheme: scheme)
        menus.updateStatusIcon()
    }

    static func detectSystemDarkMode() -> Bool {
        if let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") {
            return style.caseInsensitiveCompare("dark") == .orderedSame
        }
        if NSApp?.appearance == nil,
           let match = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) {
            return match == .darkAqua
        }
        return false
    }

    func startObservingSystemTheme() {
        guard !automated, systemThemeObserver == nil else { return }
        systemThemeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let nextDark = Self.detectSystemDarkMode()
                if self.systemIsDark != nextDark {
                    self.systemIsDark = nextDark
                    self.syncAppearanceRuntime()
                }
            }
        }
    }

    func syncScreenshotWatcher(enabled: Bool) {
        guard !automated, enabled, isPluginEnabled(CapturePlugin.pluginID),
              isPluginEnabled(ClipboardPlugin.pluginID),
              clipboardStore.broker.isRunning, clipboardStore.broker.allowsPassiveCapture else {
            clipboardStore.invalidateScreenshotCapture()
            screenshotWatcher.stop()
            return
        }
        guard !screenshotWatcher.isWatching else { return }
        _ = screenshotWatcher.start { [weak self] fileURL in
            guard let self, let ticket = self.clipboardStore.screenshotCaptureTicket() else { return }
            Task { @MainActor in
                if await self.clipboardStore.ingestScreenshotFile(fileURL, ticket: ticket) != nil {
                    await self.deskStore.reload()
                    self.syncWeftAssets()
                    self.islandHost.triggerGoldRimPulse()
                    self.weftHost.triggerBreeze()
                }
            }
        }
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, for action: GlobalShortcutAction) -> ShortcutBindingStatus {
        rebindShortcut(combination, forActionID: action.namespacedID)
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, forActionID actionID: String) -> ShortcutBindingStatus {
        let status = islandHost.rebindShortcut(combination, forActionID: actionID)
        if case .registered(let registeredCombo) = status {
            _ = try? settingsStore.update { prefs in
                prefs.setShortcutBinding(registeredCombo, forActionID: actionID)
            }
        } else if status == .unassigned {
            _ = try? settingsStore.update { prefs in
                prefs.setShortcutBinding(nil, forActionID: actionID)
            }
        }
        return status
    }

    func resetShortcuts() {
        islandHost.resetShortcutsToDefaults()
        _ = try? settingsStore.update { prefs in
            prefs.clearAllShortcutBindings()
        }
    }

    var overlayAssets: [WeaveAsset] {
        // An asset may have separate clipboard and Desk records in memory-only mode.
        // Keep the complete Desk record so its metadata and payload resolve in the same repository.
        var seen: Set<UUID> = []
        return (clipboardStore.deskItems + clipboardStore.recentClipboard).filter { asset in
            seen.insert(asset.id).inserted
        }
    }

}
