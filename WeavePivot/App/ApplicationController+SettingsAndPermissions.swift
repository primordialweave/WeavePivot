import AppKit
import ApplicationServices
import EventKit
import Observation
import os
import SwiftUI
import UniformTypeIdentifiers
import WeaveKernelCore
import WeavePluginKit
import WeaveServices
import WeaveDesignSystem
import WeaveArchiveConvertPlugin
import WeaveCapturePlugin
import WeaveClipboardPlugin
import WeaveDeskPlugin
import WeaveFlowPlugin
import WeaveMediaControlPlugin
import WeaveTranslatePlugin

/// Composition/lifecycle root connecting Shell, `PluginRegistry`, `WeaveKernel/StageHosts`, and V0.1 plugins.
@MainActor
extension ApplicationController {
    func isPluginEnabled(_ pluginID: String) -> Bool {
        pluginState.isPluginEnabled(pluginID)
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
        workflowOrchestrator.setActiveWorkspaceProfile(nil)
        let updatedDisabled = disabledPluginIDs
        WeaveBoundaryDiagnostics.run(domain: .settings, operation: "plugin.persistDisabledState") {
            try settingsStore.update { prefs in
                prefs.disabledPluginIDs = updatedDisabled
                prefs.activeProfile = nil
                prefs.activeCustomProfileID = nil
            }
        }
        await reconcilePluginIntent(additionalID: pluginID)
        syncFlowFolderWatch()
    }

    func applyWorkspaceProfile(_ profile: WorkspaceProfile) async {
        activeWorkspaceProfile = profile
        activeCustomProfileID = nil
        disabledPluginIDs = profile.disabledPluginIDs
        WeaveBoundaryDiagnostics.run(domain: .settings, operation: "profile.persistWorkspaceProfile") {
            try settingsStore.update { prefs in
                prefs.activeProfile = profile
                prefs.activeCustomProfileID = nil
                prefs.disabledPluginIDs = profile.disabledPluginIDs
            }
        }
        applyIslandLinkageForProfile(
            scenario: profile.linkedIslandScenario,
            hidesInCapture: profile.hidesIslandInScreenCapture
        )
        setMistEnabled(profile.enablesMistShield)
        workflowOrchestrator.setActiveWorkspaceProfile(profile.rawValue)
        await reconcilePluginIntent()
        syncFlowFolderWatch()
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
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "profile.clearIslandLinkageSnapshot") {
                try settingsStore.update { prefs in
                    prefs.islandPreferencesBeforeProfileOverride = nil
                }
            }
            updateClipboardSettings(next)
            return
        }

        let baseline = settingsStore.current.islandPreferencesBeforeProfileOverride ?? currentUserSettings.island
        if settingsStore.current.islandPreferencesBeforeProfileOverride == nil {
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "profile.snapshotIslandLinkage") {
                try settingsStore.update { prefs in
                    prefs.islandPreferencesBeforeProfileOverride = baseline
                }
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
        var optionalIDs = Self.builtInOptionalPluginIDs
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
            await WeaveBoundaryDiagnostics.runAsync(domain: .settings, operation: "plugin.reconcileEnabledState") {
                try await pluginRegistry.setEnabled(shouldEnable, id: id)
            }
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
            persistedBindings: settingsStore.current.shortcutBindings,
            clearedActionIDs: settingsStore.current.clearedShortcutActionIDs
        )
        await syncDynamicPluginContributions()
        reconcilePluginAutoRefreshSchedules()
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
        case (DeskPlugin.pluginID, "deskDefaultViewMode"):
            return .string(deskStore.viewMode.rawValue)
        case (DeskPlugin.pluginID, "deskDoubleClickAction"):
            return .string(userSettings.deskDoubleClickAction.rawValue)
        case (DeskPlugin.pluginID, "deskCopyExternalFilesOnImport"):
            return .bool(userSettings.deskCopyExternalFilesOnImport)
        case (DeskPlugin.pluginID, "deskRemoveUnpinnedAfterDragOut"):
            return .bool(userSettings.deskRemoveUnpinnedAfterDragOut)
        case (DeskPlugin.pluginID, "deskUnpinnedCleanupReminderDays"):
            if let days = userSettings.deskUnpinnedCleanupReminderDays {
                return .string("\(days)")
            }
            return .string("off")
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
        case (DeskPlugin.pluginID, "deskDefaultViewMode"):
            if let raw = value.stringValue, let mode = DeskViewMode(rawValue: raw) {
                WeaveBoundaryDiagnostics.run(domain: .settings, operation: "pluginSetting.saveDeskDefaultViewMode") {
                    try settingsStore.update { prefs in
                        prefs.deskViewModeRawValue = mode.rawValue
                    }
                    try pluginSettingsStore.setValue(.string(mode.rawValue), forKey: field.id, pluginID: pluginID)
                }
                deskStore.applyPersistedViewPreferences(viewMode: mode, isSortReversed: deskStore.isSortReversed)
                pluginSettingsRevision &+= 1
                Task { [weak self] in
                    await self?.pluginRegistry.notifySettingChanged(
                        pluginID: DeskPlugin.pluginID,
                        key: field.id,
                        value: .string(mode.rawValue)
                    )
                }
            }
        case (DeskPlugin.pluginID, "deskDoubleClickAction"):
            if let raw = value.stringValue, let action = DeskDoubleClickAction(rawValue: raw) {
                WeaveBoundaryDiagnostics.run(domain: .settings, operation: "pluginSetting.saveDeskDoubleClickAction") {
                    try pluginSettingsStore.setValue(.string(action.rawValue), forKey: field.id, pluginID: pluginID)
                }
                pluginSettingsRevision &+= 1
                var updated = settingsStore.current.userSettings
                updated.deskDoubleClickAction = action
                updateClipboardSettings(updated)
                Task { [weak self] in
                    await self?.pluginRegistry.notifySettingChanged(
                        pluginID: DeskPlugin.pluginID,
                        key: field.id,
                        value: .string(action.rawValue)
                    )
                }
            }
        case (DeskPlugin.pluginID, "deskCopyExternalFilesOnImport"):
            if let flag = value.boolValue {
                WeaveBoundaryDiagnostics.run(domain: .settings, operation: "pluginSetting.saveDeskCopyExternalFiles") {
                    try pluginSettingsStore.setValue(value, forKey: field.id, pluginID: pluginID)
                }
                pluginSettingsRevision &+= 1
                var updated = settingsStore.current.userSettings
                updated.deskCopyExternalFilesOnImport = flag
                updateClipboardSettings(updated)
                Task { [weak self] in
                    await self?.pluginRegistry.notifySettingChanged(
                        pluginID: DeskPlugin.pluginID,
                        key: field.id,
                        value: value
                    )
                }
            }
        case (DeskPlugin.pluginID, "deskRemoveUnpinnedAfterDragOut"):
            if let flag = value.boolValue {
                WeaveBoundaryDiagnostics.run(domain: .settings, operation: "pluginSetting.saveDeskRemoveUnpinnedAfterDragOut") {
                    try pluginSettingsStore.setValue(value, forKey: field.id, pluginID: pluginID)
                }
                pluginSettingsRevision &+= 1
                var updated = settingsStore.current.userSettings
                updated.deskRemoveUnpinnedAfterDragOut = flag
                updateClipboardSettings(updated)
                Task { [weak self] in
                    await self?.pluginRegistry.notifySettingChanged(
                        pluginID: DeskPlugin.pluginID,
                        key: field.id,
                        value: value
                    )
                }
            }
        case (DeskPlugin.pluginID, "deskUnpinnedCleanupReminderDays"):
            if let raw = value.stringValue {
                WeaveBoundaryDiagnostics.run(domain: .settings, operation: "pluginSetting.saveDeskCleanupReminderDays") {
                    try pluginSettingsStore.setValue(value, forKey: field.id, pluginID: pluginID)
                }
                pluginSettingsRevision &+= 1
                var updated = settingsStore.current.userSettings
                updated.deskUnpinnedCleanupReminderDays = Int(raw)
                updateClipboardSettings(updated)
                Task { [weak self] in
                    await self?.pluginRegistry.notifySettingChanged(
                        pluginID: DeskPlugin.pluginID,
                        key: field.id,
                        value: value
                    )
                }
            }
        case (CapturePlugin.pluginID, "captureAutoHangToWeft"):
            if let flag = value.boolValue {
                var updated = settingsStore.current.userSettings
                updated.captureAutoHangToWeft = flag
                updateClipboardSettings(updated)
            }
        case (CapturePlugin.pluginID, "capturePostSelectionMode"):
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "pluginSetting.saveCapturePostSelectionMode") {
                try pluginSettingsStore.setValue(value, forKey: field.id, pluginID: pluginID)
            }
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
            }
        default:
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "pluginSetting.saveDeclarativeValue") {
                try pluginSettingsStore.setValue(value, forKey: field.id, pluginID: pluginID)
            }
            if field.id == "autoRefreshEnabled", value.boolValue == true {
                authorizeDeclaredNetworkForAutoRefreshIfNeeded(pluginID: pluginID)
            }
            pluginSettingsRevision &+= 1
            if field.id == "autoRefreshEnabled" || field.id == "refreshIntervalMinutes" {
                pluginAutoRefreshRevision &+= 1
                reconcilePluginAutoRefreshSchedules()
            }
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
                if field.id == "autoRefreshEnabled", value.boolValue == true {
                    await self.awaitPendingPluginNetworkAuthSync()
                    _ = await self.runScheduledPluginRefresh(pluginID: pluginID)
                }
                await self.islandHost.invalidateAndRefreshWidgetSnapshots(forPluginID: pluginID)
                await self.islandHost.refreshIslandLiveWingsNow()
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
        captureCoordinator.includesOwnWindowsInScreenshots =
            pluginSettingsStore.value(forKey: "captureIncludesOwnWindows", pluginID: pid)?.boolValue ?? false

        let modeRaw = pluginSettingsStore.value(forKey: "capturePostSelectionMode", pluginID: pid)?.stringValue
            ?? (currentUserSettings.captureAutoHangToWeft ? "autoHangWeft" : "inlineAnnotate")
        captureCoordinator.postSelectionMode = CapturePostSelectionMode(rawValue: modeRaw) ?? .inlineAnnotate
        captureCoordinator.visualSnapEnabled = pluginSettingsStore.value(forKey: "captureVisualSnapEnabled", pluginID: pid)?.boolValue ?? true
        captureCoordinator.magnifierEnabled = pluginSettingsStore.value(forKey: "captureMagnifierEnabled", pluginID: pid)?.boolValue ?? true
        captureCoordinator.delaySeconds = Int(pluginSettingsStore.value(forKey: "captureDelaySeconds", pluginID: pid)?.stringValue ?? "3") ?? 3
        captureCoordinator.quickAccessAutoDismissSeconds = Int(pluginSettingsStore.value(forKey: "captureQuickAccessAutoDismiss", pluginID: pid)?.stringValue ?? "0") ?? 0
        let pluginShutterSound = pluginSettingsStore.value(forKey: "captureShutterSoundEnabled", pluginID: pid)?.boolValue ?? true
        captureCoordinator.shutterSoundEnabled = pluginShutterSound
        captureCoordinator.globalSoundEffectsEnabled = currentUserSettings.general.soundEffectsEnabled
        captureCoordinator.filenameTemplate = CaptureFilenameFormatter.normalizedTemplate(
            pluginSettingsStore.value(forKey: "captureFilenameTemplate", pluginID: pid)?.stringValue
        )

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
        clipboardStore.refreshCaptureState()
        captureCoordinator.refreshPermissionState()
        if isPluginEnabled(BuiltInPluginID.menuBar) {
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.menuBarPlugin.refreshAfterPermissionChange()
            }
        }
        if isPluginEnabled(BuiltInPluginID.zhiwei) {
            zhiweiPlugin.refreshAfterPermissionChange()
        }
    }

    /// Unified list of system permissions declared by currently enabled plugins.
    func resolvedPermissionAuditEntries() -> [OSPermissionAuditEntry] {
        if !pluginState.permissionAuditEntries.isEmpty {
            return pluginState.permissionAuditEntries
        }
        var fallback: [OSPermissionAuditEntry] = []
        if pluginState.isPluginEnabled(BuiltInPluginID.menuBar) {
            fallback.append(OSPermissionAuditEntry(
                permission: .accessibility,
                requesters: [
                    PluginPermissionRequester(
                        pluginID: BuiltInPluginID.menuBar,
                        displayNameKey: "plugin.menubar.title",
                        capability: .accessibilityEventPost,
                        isOptional: false,
                        isPluginActive: true
                    )
                ]
            ))
        }
        if pluginState.isPluginEnabled(BuiltInPluginID.clipboard) {
            fallback.append(OSPermissionAuditEntry(
                permission: .pasteboardRead,
                requesters: [
                    PluginPermissionRequester(
                        pluginID: BuiltInPluginID.clipboard,
                        displayNameKey: "island.action.clipboard",
                        capability: .pasteboardObserve,
                        isOptional: false,
                        isPluginActive: true
                    )
                ]
            ))
            if let existingIndex = fallback.firstIndex(where: { $0.permission == .accessibility }) {
                let existing = fallback[existingIndex]
                fallback[existingIndex] = OSPermissionAuditEntry(
                    permission: .accessibility,
                    requesters: existing.requesters + [
                        PluginPermissionRequester(
                            pluginID: BuiltInPluginID.clipboard,
                            displayNameKey: "island.action.clipboard",
                            capability: .accessibilityEventPost,
                            isOptional: true,
                            isPluginActive: true
                        )
                    ]
                )
            } else {
                fallback.append(OSPermissionAuditEntry(
                    permission: .accessibility,
                    requesters: [
                        PluginPermissionRequester(
                            pluginID: BuiltInPluginID.clipboard,
                            displayNameKey: "island.action.clipboard",
                            capability: .accessibilityEventPost,
                            isOptional: true,
                            isPluginActive: true
                        )
                    ]
                ))
            }
        }
        if pluginState.isPluginEnabled(BuiltInPluginID.capture) {
            fallback.append(OSPermissionAuditEntry(
                permission: .screenRecording,
                requesters: [
                    PluginPermissionRequester(
                        pluginID: BuiltInPluginID.capture,
                        displayNameKey: "capture.sidebar.title",
                        capability: .screenCapture,
                        isOptional: false,
                        isPluginActive: true
                    )
                ]
            ))
        }
        return fallback
    }

    /// Presents the standalone floating Permission Center window (drag-to-grant + auto-detection).
    func presentPermissionCenter(
        focusing permission: OSPermissionKind? = nil,
        openSystemSettings: Bool = false,
        source: WindowLaunchSource? = nil
    ) {
        permissionCenter.present(
            focusing: permission,
            openSystemSettings: openSystemSettings,
            source: source ?? makePermissionCenterLaunchSource()
        )
    }

    /// Triggers the OS grant / System Settings deep-link flow for a permission.
    func triggerPermissionGrantFlow(
        for permission: OSPermissionKind,
        onCompleted: (@MainActor () -> Void)? = nil
    ) {
        guard !automated else { return }
        switch permission {
        case .pasteboardRead:
            if clipboardStore.captureState == .systemAccessRestricted(.notDetermined) {
                if clipboardStore.requestInitialSystemAccess() == .systemAccessRestricted(.notDetermined) {
                    JadeToastPresenter.shared.show(
                        text("clipboard.access.copyFirstHint"),
                        tone: .info,
                        duration: 3.2
                    )
                }
            } else {
                openSystemPrivacySettings(for: .pasteboardRead)
            }
            onCompleted?()
        case .accessibility:
            openSystemPrivacySettings(for: .accessibility)
            onCompleted?()
        case .screenRecording:
            if !requestScreenRecordingPermission() {
                openSystemPrivacySettings(for: .screenRecording)
            }
            onCompleted?()
        case .folderBookmark:
            openSystemPrivacySettings(for: .folderBookmark)
            onCompleted?()
        case .calendars:
            if calendarPermissionState() == .notDetermined {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let granted = await self.requestCalendarPermission()
                    if granted {
                        let alreadyObserved = self.permissionCenter.model.snapshot.calendars == .granted
                        self.permissionCenter.model.snapshot.calendars = .granted
                        if !alreadyObserved {
                            await self.handleLivePermissionsGranted([.calendars])
                        }
                    }
                    onCompleted?()
                }
            } else {
                openSystemPrivacySettings(for: .calendars)
                onCompleted?()
            }
        case .automation:
            Task { @MainActor [weak self] in
                guard let self else { return }
                let outcome = await self.requestAutomationPermission()
                switch outcome {
                case .granted:
                    let alreadyObserved = self.permissionCenter.model.snapshot.automation == .granted
                    self.permissionCenter.model.snapshot.automation = .granted
                    if !alreadyObserved {
                        await self.handleLivePermissionsGranted([.automation])
                    }
                case .denied:
                    self.openSystemPrivacySettings(for: .automation)
                case .noSupportedPlayerRunning:
                    JadeToastPresenter.shared.show(
                        self.text("settings.permissionCenter.automationStartPlayerHint"),
                        tone: .info,
                        duration: 3.4
                    )
                }
                onCompleted?()
            }
        }
    }

    /// Explicit user-triggered Automation permission request off the main thread so the blocking
    /// macOS consent dialog never stalls UI responsiveness.
    func requestAutomationPermission() async -> LiveAppleEventsMediaProvider.AutomationRequestOutcome {
        guard !automated else { return .noSupportedPlayerRunning }
        return await Task.detached(priority: .userInitiated) {
            LiveAppleEventsMediaProvider.requestAutomationPermissionForRunningPlayer()
        }.value
    }

    /// Off-MainActor full live permission probe used by the floating Permission Center while open.
    func probeAllLivePermissionsAsync() async -> LivePermissionSnapshot {
        clipboardStore.refreshCaptureState()
        let pasteboardState: PermissionState = switch clipboardStore.captureState {
        case .recording, .paused, .skippingNextCopy:
            .granted
        case .systemAccessRestricted(.notDetermined), .inactive:
            .notDetermined
        case .systemAccessRestricted:
            .denied
        }

        if automated {
            let axTrusted = smokeMockMenuBarScanner?.isAccessibilityTrusted() ?? false
            return LivePermissionSnapshot(
                accessibility: axTrusted,
                screenRecording: false,
                pasteboard: pasteboardState,
                calendars: .notDetermined,
                automation: .notDetermined
            )
        }

        let passive = await Task.detached(priority: .utility) {
            let ax = AXIsProcessTrusted()
            let screen = CGPreflightScreenCaptureAccess()
            let calendar: PermissionState = switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess: .granted
            case .notDetermined: .notDetermined
            case .denied, .restricted, .writeOnly: .denied
            @unknown default: .notDetermined
            }
            let automation = LiveAppleEventsMediaProvider.passiveOverallPermissionState()
            return (ax, screen, calendar, automation)
        }.value

        return LivePermissionSnapshot(
            accessibility: passive.0,
            screenRecording: passive.1,
            pasteboard: pasteboardState,
            calendars: passive.2,
            automation: passive.3
        )
    }

    /// Invoked immediately when live monitoring detects newly granted OS permissions.
    func handleLivePermissionsGranted(_ newlyGranted: Set<OSPermissionKind>) async {
        guard !newlyGranted.isEmpty else { return }

        if newlyGranted.contains(.accessibility) {
            if isPluginEnabled(BuiltInPluginID.menuBar) {
                await menuBarPlugin.refreshAfterPermissionChange(forceScan: true)
            }
            if isPluginEnabled(BuiltInPluginID.zhiwei) {
                zhiweiPlugin.refreshAfterPermissionChange()
            }
            await islandHost.refreshActiveIslandWidgetSnapshotsNow()
        }
        if newlyGranted.contains(.screenRecording) {
            captureCoordinator.refreshPermissionState()
        }
        if newlyGranted.contains(.pasteboardRead) {
            clipboardStore.refreshCaptureState()
        }
        if newlyGranted.contains(.calendars) {
            await islandHost.invalidateAndRefreshWidgetSnapshots(forPluginID: BuiltInPluginID.calendar)
        }
        if newlyGranted.contains(.automation) {
            await islandHost.invalidateAndRefreshWidgetSnapshots(forPluginID: BuiltInPluginID.mediaControl)
        }
        if newlyGranted.contains(.calendars) || newlyGranted.contains(.automation) {
            await islandHost.refreshIslandLiveWingsNow()
        }

        if !automated, let first = LivePermissionSnapshot.canonicalOrder(
            newlyGranted.map { OSPermissionAuditEntry(permission: $0, requesters: []) }
        ).first?.permission {
            let message = String(
                format: text("settings.permissionCenter.grantedToast"),
                text(first.titleKey)
            )
            JadeToastPresenter.shared.show(message, tone: .success)
        }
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

    /// Off-MainActor passive TCC permission snapshot for Settings UI so visiting or activating
    /// the Privacy tab never stalls the main thread on `tccd` / AppleEvents IPC.
    func probePassivePermissionsAsync() async -> (
        accessibility: Bool,
        screenRecording: Bool,
        calendar: PermissionState,
        automation: PermissionState
    ) {
        if automated {
            let axTrusted = smokeMockMenuBarScanner?.isAccessibilityTrusted() ?? false
            return (axTrusted, false, .notDetermined, .notDetermined)
        }
        return await Task.detached(priority: .utility) {
            let accessibility = AXIsProcessTrusted()
            let screenRecording = CGPreflightScreenCaptureAccess()
            let calendar: PermissionState = switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess: .granted
            case .notDetermined: .notDetermined
            case .denied, .restricted, .writeOnly: .denied
            @unknown default: .notDetermined
            }
            let automation = LiveAppleEventsMediaProvider.passiveOverallPermissionState()
            return (accessibility, screenRecording, calendar, automation)
        }.value
    }

    /// Explicit user-triggered local Calendar authorization request (zero unsolicited prompts).
    func requestCalendarPermission() async -> Bool {
        guard !automated else { return false }
        let store = EKEventStore()
        let granted = await WeaveBoundaryDiagnostics.runAsync(
            domain: .settings,
            operation: "permissions.requestCalendarAccess",
            { try await store.requestFullAccessToEvents() }
        ) ?? false
        await islandHost.invalidateAndRefreshWidgetSnapshots(forPluginID: BuiltInPluginID.calendar)
        await islandHost.refreshIslandLiveWingsNow()
        return granted
    }

    func openSystemPrivacySettings(for permission: OSPermissionKind) {
        guard !automated else { return }
        let paneURLString: String
        switch permission {
        case .pasteboardRead:
            paneURLString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard"
        case .accessibility:
            paneURLString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .screenRecording:
            paneURLString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        case .folderBookmark:
            paneURLString = "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"
        case .calendars:
            paneURLString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
        case .automation:
            paneURLString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
        }
        guard let url = URL(string: paneURLString) else { return }
        openSystemSettingsActivating(url)
    }

    private func openSystemSettingsActivating(_ url: URL) {
        let bundleID = "com.apple.systempreferences"
        if let existing = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .first(where: { !$0.isTerminated })
        {
            NSApp?.yieldActivation(to: existing)
            _ = existing.activate(from: NSRunningApplication.current, options: [])
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(url, configuration: config) { _, error in
            if error != nil,
               let fallback = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            {
                let fallbackConfig = NSWorkspace.OpenConfiguration()
                fallbackConfig.activates = true
                NSWorkspace.shared.open(fallback, configuration: fallbackConfig, completionHandler: nil)
                return
            }
            DispatchQueue.main.async {
                guard let target = NSRunningApplication
                    .runningApplications(withBundleIdentifier: bundleID)
                    .first(where: { !$0.isTerminated }) else { return }
                NSApp?.yieldActivation(to: target)
                _ = target.activate(from: NSRunningApplication.current, options: [])
            }
        }
    }


    func updateClipboardSettings(
        _ next: UserSettings,
        appearanceTransitionOriginInScreen: CGPoint? = nil
    ) {
        let old = currentUserSettings
        var oldShellNormalized = old
        oldShellNormalized.appearance = next.appearance
        oldShellNormalized.island = next.island
        oldShellNormalized.general = next.general
        let isShellOnlyChange = (oldShellNormalized == next)

        let effective: UserSettings
        if isShellOnlyChange {
            // Fast path: zero main-thread APFS `fsync` (~35 ms) on theme/backdrop/motion switches.
            // Durability is guaranteed via coalesced background serial queue + termination flush.
            let updated = settingsStore.updateAsyncPersist { prefs in
                prefs.userSettings = next
            }
            effective = updated.userSettings
        } else {
            let updated = WeaveBoundaryDiagnostics.run(domain: .settings, operation: "settings.updateClipboardSettings") {
                try settingsStore.update { prefs in
                    prefs.userSettings = next
                }
            }
            effective = updated?.userSettings ?? next
        }
        if old.clipboardPersistenceEnabled != effective.clipboardPersistenceEnabled {
            assetWindows.closeAll(scope: .clipboardHistory)
        }
        let oldAppearance = old.appearance
        let newAppearance = effective.appearance
        let systemScheme: ColorScheme = systemIsDark ? .dark : .light
        let oldScheme = oldAppearance.themeMode.resolvedColorScheme(systemScheme: systemScheme)
        let newScheme = newAppearance.themeMode.resolvedColorScheme(systemScheme: systemScheme)
        let themeTransitionToken: JadeWindowThemeTransitionCoordinator.TransitionToken? =
            (oldScheme != newScheme || oldAppearance.backdropStyle != newAppearance.backdropStyle)
                ? prepareAppearanceSnapshotTransition(
                    explicitScreenOrigin: appearanceTransitionOriginInScreen,
                    targetAppearance: newAppearance,
                    previousIsDark: oldScheme == .dark,
                    previousBackdrop: oldAppearance.backdropStyle
                )
                : nil

        currentUserSettings = effective

        var oldNormalized = old
        oldNormalized.appearance = effective.appearance
        oldNormalized.island = effective.island
        oldNormalized.general = effective.general
        let nonShellSettingsChanged = (oldNormalized != effective)
        let appearanceChanged = (oldAppearance != newAppearance)
        let islandChanged = (old.island != effective.island)
        let generalChanged = (old.general != effective.general)

        // Commit the WindowServer GPU corona wavefront immediately so Frame 0 expands the eclipse ring
        // at locked 120 Hz before any deferred non-foreground surface work runs.
        themeTransitionCoordinator.commitTransition(themeTransitionToken)
        if appearanceChanged {
            syncAppearanceRuntime(
                deferDockIcon: themeTransitionToken != nil,
                deferSecondarySurfaces: themeTransitionToken != nil
            )
        }

        if islandChanged || nonShellSettingsChanged {
            islandHost.applyGoldRimSettings(effective)
        }
        if generalChanged {
            syncGeneralRuntime()
        }
        guard nonShellSettingsChanged else {
            return
        }

        deskStore.copyExternalFilesOnImport = effective.deskCopyExternalFilesOnImport
        deskStore.doubleClickAction = effective.deskDoubleClickAction
        deskStore.removeUnpinnedAfterDragOut = effective.deskRemoveUnpinnedAfterDragOut
        if deskStore.unpinnedCleanupReminderDays != effective.deskUnpinnedCleanupReminderDays {
            deskStore.setUnpinnedCleanupReminderDays(effective.deskUnpinnedCleanupReminderDays)
            Task { [weak self] in
                await self?.deskStore.scanStaleUnpinnedAssets(force: true)
            }
        }
        deskStore.setAutoRuleSuggestionsEnabled(effective.deskAutoRuleSuggestionsEnabled)
        if old.deskAutoRuleSuggestionsEnabled != effective.deskAutoRuleSuggestionsEnabled {
            let autoRuleValue = PluginSettingValue.bool(effective.deskAutoRuleSuggestionsEnabled)
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "pluginSetting.syncFlowAutoRuleSuggestions") {
                try pluginSettingsStore.setValue(
                    autoRuleValue,
                    forKey: "deskAutoRuleSuggestionsEnabled",
                    pluginID: FlowPlugin.pluginID
                )
            }
            pluginSettingsRevision &+= 1
            Task { [weak self] in
                await self?.pluginRegistry.notifySettingChanged(
                    pluginID: FlowPlugin.pluginID,
                    key: "deskAutoRuleSuggestionsEnabled",
                    value: autoRuleValue
                )
            }
        }
        captureCoordinator.autoHangToWeft = effective.captureAutoHangToWeft
        captureCoordinator.sensitiveRegexPatterns = effective.customSensitiveRegexPatterns
        pluginSensitiveFilterBox.set(customPatterns: effective.customSensitiveRegexPatterns)
        weftHost.applySettings(effective)
        quickMenuHost.setPinboards(effective.clipboardPinboards)
        syncCaptureOutputOptions()
        syncScreenshotWatcher(enabled: effective.watchSystemScreenshotsEnabled)
        var clipboardEffective = effective
        if !allowsPersistentStorage {
            clipboardEffective.clipboardPersistenceEnabled = false
        }
        if clipboardEffective.clipboardPersistenceEnabled && isStorageDegraded && storageBootstrapTask == nil {
            clipboardStore.prepareForPersistentBootstrapRecovery(wantsPersistentClipboard: true)
            startAsyncStorageBootstrapIfNeeded()
        }
        settingsApplyGeneration &+= 1
        let generation = settingsApplyGeneration
        settingsApplyTask?.cancel()
        settingsApplyTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.settingsApplyGeneration == generation {
                    self.settingsApplyTask = nil
                }
            }
            if clipboardEffective.clipboardPersistenceEnabled, let bootstrap = self.storageBootstrapTask {
                await self.clipboardStore.applySettings(clipboardEffective)
                guard !Task.isCancelled, self.settingsApplyGeneration == generation else { return }
                await bootstrap.value
                guard !Task.isCancelled, self.settingsApplyGeneration == generation else { return }
                if !self.isStorageDegraded {
                    await self.clipboardStore.applySettings(clipboardEffective)
                }
            } else {
                await self.clipboardStore.applySettings(clipboardEffective)
            }
            guard !Task.isCancelled, self.settingsApplyGeneration == generation else { return }
            self.assetWindows.revalidate(scope: .clipboardHistory, repository: self.clipboardStore.repository)
            self.syncClipboardPluginPolicies()
            self.syncIslandShelf()
            self.syncWeftAssets()
            await self.refreshManagedStorageUsageAsync()
        }
    }

    func updateAppearance(
        transitionOriginInScreen: CGPoint? = nil,
        _ transform: (inout AppearancePreferences) -> Void
    ) {
        var next = currentUserSettings
        let previousDetached = next.appearance.detachedCapsulePosition
        transform(&next.appearance)
        if next.appearance.detachedCapsulePosition != previousDetached {
            next.island.detachedPosition = next.appearance.detachedCapsulePosition
        }
        updateClipboardSettings(next, appearanceTransitionOriginInScreen: transitionOriginInScreen)
    }

    func prepareAppearanceSnapshotTransition(
        explicitScreenOrigin: CGPoint?,
        targetAppearance: AppearancePreferences,
        previousIsDark: Bool,
        previousBackdrop: WindowBackdropStyle
    ) -> JadeWindowThemeTransitionCoordinator.TransitionToken? {
        guard !suppressesMotion, !clipboardStore.mistEnabled else { return nil }
        let visibleShellWindows: [NSWindow] = [windows.hub, windows.settings, visibleOnboardingWindow]
            .compactMap { $0 }
            .filter { $0.isVisible && !$0.isMiniaturized }
        guard !visibleShellWindows.isEmpty else { return nil }

        let screenOrigin = resolveInteractiveTransitionOrigin(explicit: explicitScreenOrigin)
        let primary = resolvePrimaryThemeTransitionWindow(
            among: visibleShellWindows,
            screenOrigin: screenOrigin
        )
        let reduceMotion = suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        return themeTransitionCoordinator.prepareTransition(
            windows: visibleShellWindows,
            primaryWindow: primary,
            screenOrigin: screenOrigin,
            accentMaterial: accentMaterial,
            rhythm: targetAppearance.motionRhythm,
            reduceMotion: reduceMotion,
            previousIsDark: previousIsDark,
            previousBackdrop: previousBackdrop
        )
    }

    private func resolveInteractiveTransitionOrigin(explicit: CGPoint?) -> CGPoint? {
        if let explicit { return explicit }
        if let event = NSApp?.currentEvent {
            switch event.type {
            case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp:
                return NSEvent.mouseLocation
            default:
                return nil
            }
        }
        return nil
    }

    private func resolvePrimaryThemeTransitionWindow(
        among candidates: [NSWindow],
        screenOrigin: CGPoint?
    ) -> NSWindow? {
        if let key = NSApp?.keyWindow, candidates.contains(where: { $0 === key }) {
            return key
        }
        let ordered = NSApp?.orderedWindows ?? []
        let sortedCandidates = candidates.sorted { lhs, rhs in
            let li = ordered.firstIndex(where: { $0 === lhs }) ?? Int.max
            let ri = ordered.firstIndex(where: { $0 === rhs }) ?? Int.max
            return li < ri
        }
        if let screenOrigin {
            let margin = JadeThemeTransitionGeometry.maxAnchoredMargin
            if let hit = sortedCandidates.first(where: { $0.frame.insetBy(dx: -margin, dy: -margin).contains(screenOrigin) }) {
                return hit
            }
        }
        return sortedCandidates.first
    }

    func updateIslandPreferences(_ transform: (inout IslandPreferences) -> Void) {
        if settingsStore.current.islandPreferencesBeforeProfileOverride != nil {
            _ = settingsStore.updateAsyncPersist { prefs in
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
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "settings.clearIslandProfileOverrideOnReset") {
                try settingsStore.update { prefs in
                    prefs.islandPreferencesBeforeProfileOverride = nil
                }
            }
        }
        var next = currentUserSettings
        next.applyIslandPreferences(.defaults)
        next.appearance.weftLayoutStyle = AppearancePreferences.defaults.weftLayoutStyle
        next.appearance.weftCardStyle = AppearancePreferences.defaults.weftCardStyle
        next.appearance.detachedCapsulePosition = AppearancePreferences.defaults.detachedCapsulePosition
        next.weftHoverZoomEnabled = UserSettings.defaults.weftHoverZoomEnabled
        next.weftSize = UserSettings.defaults.weftSize
        updateClipboardSettings(next)
    }

    func resetAppearanceToDefaults() {
        setAccentMaterial(.imperialEmerald)
        var next = currentUserSettings
        let preservedWeftLayout = next.appearance.weftLayoutStyle
        let preservedWeftCardStyle = next.appearance.weftCardStyle
        let preservedDetachedCapsule = next.appearance.detachedCapsulePosition
        next.appearance = .defaults
        next.appearance.weftLayoutStyle = preservedWeftLayout
        next.appearance.weftCardStyle = preservedWeftCardStyle
        next.appearance.detachedCapsulePosition = preservedDetachedCapsule
        updateClipboardSettings(next)
    }

    // MARK: - First-Launch Onboarding ("Celadon Unboxing")

    func presentOnboarding(isReplay: Bool = false) {
        onboardingController.present(isReplay: isReplay)
    }

    @objc func openOnboardingGuide(_ sender: Any?) {
        guard !automated else { return }
        presentOnboarding(isReplay: true)
    }

    func markOnboardingCompleted() {
        _ = settingsStore.markOnboardingCompleted()
    }

    func playOnboardingCue(_ cue: JadeAcousticCue) {
        guard !automated else { return }
        playJadeAcousticIfEnabled(cue)
    }

    func deliverOnboardingWelcomeCard(fromScreenPoint origin: CGPoint?) async {
        if let bootstrap = storageBootstrapTask {
            await bootstrap.value
        }

        let title = text("onboarding.welcomeCard.title")
        let body = text("onboarding.welcomeCard.body")
        let tag = text("onboarding.welcomeCard.badge")
        let fingerprint = "weavepivot.onboarding.welcome.v1"

        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText(body),
            plainText: body,
            contentFingerprint: fingerprint,
            sourceBundleID: Bundle.main.bundleIdentifier,
            byteCount: Int64(body.utf8.count),
            customAlias: title,
            tags: [tag]
        )

        var savedAsset = asset
        do {
            savedAsset = try await deskStore.repository.upsert(asset)
            await deskStore.reload()
        } catch {
            WeaveBoundaryDiagnostics.record(
                error,
                domain: .sqlite,
                operation: "onboarding.deliverWelcomeCard"
            )
        }

        if islandHost.livePreviewMode != .off {
            islandHost.setLivePreviewMode(.off)
        }

        if !automated {
            let screenID: UInt32? = (visibleOnboardingWindow?.screen ?? NSScreen.main).flatMap {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            }
            islandHost.triggerDeliberateCollect(
                summary: title,
                sourcePoint: origin,
                sourceScreenID: screenID,
                assetUUID: savedAsset.id,
                kind: .text,
                destination: .desk
            )
            if origin == nil || !currentUserSettings.island.returnFlightEnabled {
                playJadeAcousticIfEnabled(.liquidSwallow)
            }
        }
    }

    func openHubAfterOnboarding(source: WindowLaunchSource?) {
        pendingHubLaunchSource = source
        selectedDynamicPluginTabID = nil
        selectedHubTab = .desk
        apply(.openHub)
    }

    // MARK: - 译枢 Multi-Engine Settings Bridge (`ADR-040`, preserves `BKD-08`)

    var translateEngineConfiguration: TranslationEngineConfiguration {
        _ = pluginSettingsRevision
        return TranslationEngineConfiguration(
            pluginSettings: pluginSettingsStore.record(for: BuiltInPluginID.translate).values
        )
    }

    func updateTranslateEngineConfiguration(_ configuration: TranslationEngineConfiguration) {
        translationRouter.updateConfiguration(configuration)
        let values = configuration.toPluginSettingsDictionary()
        for (key, value) in values {
            _ = try? pluginSettingsStore.setValue(value, forKey: key, pluginID: BuiltInPluginID.translate)
        }
        pluginSettingsRevision &+= 1
        Task { [weak self] in
            guard let self else { return }
            await self.translatePlugin.syncEngineConfiguration(configuration)
        }
    }

    var translateDefaultTargetLanguage: String {
        _ = pluginSettingsRevision
        return pluginSettingsStore.value(
            forKey: "defaultTargetLanguage",
            pluginID: BuiltInPluginID.translate
        )?.stringValue ?? "auto"
    }

    func setTranslateDefaultTargetLanguage(_ code: String) {
        _ = try? pluginSettingsStore.setValue(.string(code), forKey: "defaultTargetLanguage", pluginID: BuiltInPluginID.translate)
        OfflineTranslationPreferences.preferredTargetCode = (code == "auto") ? nil : code
        pluginSettingsRevision &+= 1
    }

    var translateDefaultOutputMode: OfflineTranslationOutputMode {
        _ = pluginSettingsRevision
        let raw = pluginSettingsStore.value(
            forKey: "defaultOutputMode",
            pluginID: BuiltInPluginID.translate
        )?.stringValue
        return raw.flatMap(OfflineTranslationOutputMode.init(rawValue:)) ?? .translatedOnly
    }

    func setTranslateDefaultOutputMode(_ mode: OfflineTranslationOutputMode) {
        _ = try? pluginSettingsStore.setValue(.string(mode.rawValue), forKey: "defaultOutputMode", pluginID: BuiltInPluginID.translate)
        OfflineTranslationPreferences.preferredOutputMode = mode
        pluginSettingsRevision &+= 1
    }

    var translateAutoCopyEnabled: Bool {
        _ = pluginSettingsRevision
        return pluginSettingsStore.value(
            forKey: "autoCopyOnTranslate",
            pluginID: BuiltInPluginID.translate
        )?.boolValue ?? true
    }

    func setTranslateAutoCopyEnabled(_ enabled: Bool) {
        _ = try? pluginSettingsStore.setValue(.bool(enabled), forKey: "autoCopyOnTranslate", pluginID: BuiltInPluginID.translate)
        pluginSettingsRevision &+= 1
    }

    func testTranslateEngineConnection(
        for engineID: TranslationEngineID,
        configuration: TranslationEngineConfiguration
    ) async -> TranslationConnectivityCheckResult {
        await translationRouter.testConnection(for: engineID, configurationOverride: configuration)
    }
}
