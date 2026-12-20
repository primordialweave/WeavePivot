import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers
import WeaveKernelCore
import WeavePluginKit
import WeaveServices
import WeaveDesignSystem

/// General preferences, launch-at-login, storage maintenance, shortcuts, and portable backup.
@MainActor
extension ApplicationController {
    // MARK: - General Application Preferences, Launch-at-Login, Storage & Portable Backup (`ADR-027`)

    func updateGeneralPreferences(_ transform: (inout GeneralPreferences) -> Void) {
        var next = currentUserSettings
        transform(&next.general)
        updateClipboardSettings(next)
    }

    func availableDefaultHubTabs() -> [GeneralDefaultHubTab] {
        var tabs: [GeneralDefaultHubTab] = [.rememberLast, .desk]
        if isClipboardPluginEnabled { tabs.append(.clipboard) }
        if isFlowPluginEnabled { tabs.append(.flow) }
        if isCapturePluginEnabled { tabs.append(.captures) }
        if isArchiveConvertPluginEnabled { tabs.append(.toolbox) }
        return tabs
    }

    func resolvedPreferredHubTab() -> ShellHubSidebarTab {
        let candidate: ShellHubSidebarTab = switch currentUserSettings.general.defaultHubTab {
        case .desk:
            .desk
        case .clipboard:
            .clipboard
        case .flow:
            .flow
        case .captures:
            .captures
        case .toolbox:
            .toolbox
        case .rememberLast:
            ShellHubSidebarTab(rawValue: settingsStore.current.lastActiveHubTabRawValue) ?? .desk
        }
        switch candidate {
        case .desk:
            return .desk
        case .clipboard:
            return isClipboardPluginEnabled ? .clipboard : .desk
        case .flow:
            return isFlowPluginEnabled ? .flow : .desk
        case .captures:
            return isCapturePluginEnabled ? .captures : .desk
        case .toolbox:
            return isArchiveConvertPluginEnabled ? .toolbox : .desk
        case .settings:
            return .desk
        }
    }

    static func isSystemShutdownQuitEvent(_ appleEvent: NSAppleEventDescriptor?) -> Bool {
        guard let reason = appleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.typeCodeValue else {
            return false
        }
        let systemReasons: Set<OSType> = [
            OSType(kAELogOut),
            OSType(kAEReallyLogOut),
            OSType(kAEShowRestartDialog),
            OSType(kAERestart),
            OSType(kAEShowShutdownDialog),
            OSType(kAEShutDown),
        ]
        return systemReasons.contains(reason)
    }

    func shouldConfirmBeforeQuit(
        appleEvent: NSAppleEventDescriptor?,
        allowWhenAutomated: Bool = false
    ) -> Bool {
        guard (!automated || allowWhenAutomated), currentUserSettings.general.confirmBeforeQuit else {
            return false
        }
        if consumeBypassQuitConfirmation() { return false }
        return !Self.isSystemShutdownQuitEvent(appleEvent)
    }

    func openHubAtPreferredTab() {
        if !state.hubOpen {
            selectedDynamicPluginTabID = nil
            selectedHubTab = resolvedPreferredHubTab()
        }
        apply(.openHub)
    }

    func syncGeneralRuntime() {
        let general = currentUserSettings.general
        captureCoordinator.globalSoundEffectsEnabled = general.soundEffectsEnabled
        islandHost.globalSoundEffectsEnabled = general.soundEffectsEnabled
        windows.applyGeneralWindowPreferences(general)
        appUpdater.setAutomaticChecksEnabled(general.automaticallyChecksForUpdates)
        guard !automated else { return }
        let desiredPolicy: NSApplication.ActivationPolicy =
            general.appPresenceMode == .dockAndMenuBar ? .regular : .accessory
        if NSApp?.activationPolicy() != desiredPolicy {
            let hubWasVisible = windows.hub?.isVisible == true
            let settingsWasVisible = windows.settings?.isVisible == true
            _ = NSApp?.setActivationPolicy(desiredPolicy)
            if settingsWasVisible {
                windows.settings?.orderFrontRegardless()
            }
            if hubWasVisible {
                windows.hub?.orderFrontRegardless()
            }
        }
    }

    func makeAppUpdater() -> AppUpdateCoordinator {
        let service = AppUpdateService()
        return AppUpdateCoordinator(
            currentVersion: appBuildInfo.version ?? "",
            check: { [automated] version in
                guard !automated else { return nil }
                return try await service.checkForUpdate(currentVersion: version)
            },
            transfer: { release, progress in
                try await service.downloadAndInstall(release, progress: progress)
            },
            notify: { [weak self] notice in self?.showAppUpdateNotice(notice) },
            restart: { [weak self] in self?.quitSkippingConfirmation() }
        )
    }

    func showAppUpdateNotice(_ notice: AppUpdateCoordinator.Notice) {
        let title: String
        let detail: String
        let tone: JadeNoticeTone
        switch notice {
        case .available(let version):
            title = String(format: text("settings.update.notice.available"), version)
            detail = text("settings.update.notice.openAbout")
            tone = .info
        case .installerReady:
            title = text("settings.update.installerReady")
            detail = text("settings.update.notice.openAbout")
            tone = .success
        case .transferFailed:
            title = text("settings.update.transferFailed")
            detail = text("settings.update.notice.openAbout")
            tone = .warning
        }
        JadeToastPresenter.shared.show(title, detail: detail, tone: tone, duration: 6, position: .screenBottomTrailing)
        _ = voiceOverAnnouncer.announce(title)
    }

    func refreshLaunchAtLoginState() {
        let liveState = launchAtLoginController.currentState()
        launchAtLoginState = liveState
        let effectiveEnabled = liveState.isEffectivelyEnabled
        if !automated && currentUserSettings.general.launchAtLoginEnabled != effectiveEnabled {
            var synced = currentUserSettings
            synced.general.launchAtLoginEnabled = effectiveEnabled
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "general.syncLaunchAtLoginState") {
                _ = settingsStore.updateAsyncPersist { prefs in
                    prefs.userSettings.general.launchAtLoginEnabled = effectiveEnabled
                }
            }
            currentUserSettings = synced
        }
    }

    @discardableResult
    func setLaunchAtLoginEnabled(_ enabled: Bool) -> Bool {
        do {
            let newState = try launchAtLoginController.setEnabled(enabled)
            launchAtLoginState = newState
            updateGeneralPreferences { general in
                general.launchAtLoginEnabled = newState.isEffectivelyEnabled
            }
            return true
        } catch {
            let redacted = LogRedactor.redact(String(describing: error))
            Logger(subsystem: "com.willxue.pw.weavepivot", category: "GeneralSettings")
                .error("Launch-at-login update failed: \(redacted, privacy: .public)")
            refreshLaunchAtLoginState()
            if !automated {
                JadeToastPresenter.shared.show(text("settings.general.launchAtLogin.failed"), tone: .error)
            }
            return false
        }
    }

    func openSystemLoginItemsSettings() {
        launchAtLoginController.openSystemLoginItemsSettings()
    }

    func revealApplicationDataDirectoryInFinder() {
        guard !automated else { return }
        let directoryURL = SettingsStore.defaultFileURL().deletingLastPathComponent()
        WeaveBoundaryDiagnostics.run(domain: .settings, operation: "general.createAppDataDirectory") {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        NSWorkspace.shared.activateFileViewerSelecting([directoryURL])
    }

    func playJadeAcousticIfEnabled(_ cue: JadeAcousticCue) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        JadeAcousticService.shared.play(
            cue,
            enabled: currentUserSettings.general.soundEffectsEnabled,
            reduceMotion: reduceMotion,
            automated: automated
        )
    }

    func playFeedbackSoundIfEnabled(_ soundName: String) {
        let mappedCue: JadeAcousticCue = switch soundName {
        case "Glass": .flowChime
        case "Basso": .softFault
        case "Pop": .liquidSwallow
        default: .jadeSettle
        }
        playJadeAcousticIfEnabled(mappedCue)
    }

    func refreshManagedStorageUsageAsync() async {
        let clipboardRepo = clipboardStore.repository
        let deskRepo = deskStore.repository
        let clipboardBytes = await WeaveBoundaryDiagnostics.runAsync(
            domain: .settings,
            operation: "storage.measureClipboardManagedBytes",
            suppressNotFound: true,
            { try await clipboardRepo.blobStore.totalManagedBytes() }
        ) ?? 0
        let deskBytes: Int64
        if ObjectIdentifier(clipboardRepo.blobStore) == ObjectIdentifier(deskRepo.blobStore) {
            deskBytes = 0
        } else {
            deskBytes = await WeaveBoundaryDiagnostics.runAsync(
                domain: .settings,
                operation: "storage.measureDeskManagedBytes",
                suppressNotFound: true,
                { try await deskRepo.blobStore.totalManagedBytes() }
            ) ?? 0
        }
        let totalManagedBytes = max(0, clipboardBytes + deskBytes)
        if managedStorageBytes != totalManagedBytes {
            managedStorageBytes = totalManagedBytes
        }
    }

    @discardableResult
    func reconcileAllManagedStorageOrphans() async -> Int {
        let clipboardRemoved = await WeaveBoundaryDiagnostics.runAsync(
            domain: .settings,
            operation: "storage.reconcileClipboardOrphans",
            { try await clipboardStore.repository.reconcileOrphanedBlobs() }
        ) ?? 0
        let deskRemoved: Int
        if ObjectIdentifier(clipboardStore.repository) == ObjectIdentifier(deskStore.repository) {
            deskRemoved = 0
        } else {
            deskRemoved = await WeaveBoundaryDiagnostics.runAsync(
                domain: .settings,
                operation: "storage.reconcileDeskOrphans",
                { try await deskStore.repository.reconcileOrphanedBlobs() }
            ) ?? 0
        }
        if !automated {
            clipboardStore.quickLookController.cleanUpStagedFiles()
            await WeaveBoundaryDiagnostics.runAsync(
                domain: .settings,
                operation: "storage.clearDeskDragStaging",
                suppressNotFound: true,
                { try await clearAllDeskDragStagingFiles() }
            )
            await WeaveBoundaryDiagnostics.runAsync(
                domain: .settings,
                operation: "storage.clearClipboardDragStaging",
                suppressNotFound: true,
                { try await clearAllClipboardDragStagingFiles() }
            )
        }
        await refreshManagedStorageUsageAsync()
        playFeedbackSoundIfEnabled("Tink")
        return clipboardRemoved + deskRemoved
    }

    func exportPortablePreferencesData() throws -> Data {
        let bundle = settingsStore.current.makePortableBundle()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(bundle)
    }

    func exportPortablePreferences(to url: URL) throws {
        let data = try exportPortablePreferencesData()
        try data.write(to: url, options: [.atomic])
    }

    func importPortablePreferencesData(_ data: Data) async throws {
        let decoder = JSONDecoder()
        let bundle = try decoder.decode(PortablePreferencesBundle.self, from: data)
        guard bundle.schemaVersion <= PortablePreferencesBundle.currentSchemaVersion else {
            throw CocoaError(.coderReadCorrupt)
        }
        let keepLaunchAtLogin = launchAtLoginController.currentState().isEffectivelyEnabled
        let updatedPrefs = try settingsStore.update { prefs in
            prefs.applyPortableBundle(bundle, preserveLaunchAtLogin: keepLaunchAtLogin)
        }
        disabledPluginIDs = updatedPrefs.disabledPluginIDs
        pinnedMenuBarPluginIDs = updatedPrefs.pinnedMenuBarPluginIDs
        pluginState.controlCenterPreferences = updatedPrefs.controlCenter.sanitized()
        activeWorkspaceProfile = updatedPrefs.activeProfile
        customWorkspaceProfiles = updatedPrefs.customWorkspaceProfiles
        activeCustomProfileID = updatedPrefs.activeCustomProfileID
        let importedMaterial = JadeMaterial(rawValue: updatedPrefs.accentMaterialRawValue) ?? .imperialEmerald
        setAccentMaterial(importedMaterial)
        clipboardStore.applyPersistedViewPreferences(
            viewMode: DeskViewMode(rawValue: updatedPrefs.clipboardViewModeRawValue) ?? .list,
            isSortReversed: updatedPrefs.clipboardSortReversed
        )
        deskStore.applyPersistedViewPreferences(
            viewMode: DeskViewMode(rawValue: updatedPrefs.deskViewModeRawValue) ?? .list,
            isSortReversed: updatedPrefs.deskSortReversed
        )
        WeaveBoundaryDiagnostics.run(domain: .settings, operation: "portableImport.syncDeskPluginSettings") {
            try pluginSettingsStore.setValue(
                .string(deskStore.viewMode.rawValue),
                forKey: "deskDefaultViewMode",
                pluginID: deskPluginID
            )
            try pluginSettingsStore.setValue(
                .string(updatedPrefs.userSettings.deskDoubleClickAction.rawValue),
                forKey: "deskDoubleClickAction",
                pluginID: deskPluginID
            )
            try pluginSettingsStore.setValue(
                .bool(updatedPrefs.userSettings.deskCopyExternalFilesOnImport),
                forKey: "deskCopyExternalFilesOnImport",
                pluginID: deskPluginID
            )
            try pluginSettingsStore.setValue(
                .bool(updatedPrefs.userSettings.deskRemoveUnpinnedAfterDragOut),
                forKey: "deskRemoveUnpinnedAfterDragOut",
                pluginID: deskPluginID
            )
            let reminderRaw = updatedPrefs.userSettings.deskUnpinnedCleanupReminderDays.map(String.init) ?? "off"
            try pluginSettingsStore.setValue(
                .string(reminderRaw),
                forKey: "deskUnpinnedCleanupReminderDays",
                pluginID: deskPluginID
            )
        }
        pluginSettingsRevision &+= 1
        applyFlowWorkspaceModeRawValue(updatedPrefs.flowWorkspaceModeRawValue)
        if updatedPrefs.language != state.language {
            apply(.chooseLanguage(updatedPrefs.language))
        }
        updateClipboardSettings(updatedPrefs.userSettings)
        islandHost.resetShortcutsToDefaults()
        if !updatedPrefs.shortcutBindings.isEmpty || !updatedPrefs.clearedShortcutActionIDs.isEmpty {
            islandHost.applyCustomShortcutBindings(
                updatedPrefs.shortcutBindings,
                clearedActionIDs: updatedPrefs.clearedShortcutActionIDs
            )
        }
        await reconcilePluginIntent()
    }

    func importPortablePreferences(from url: URL) async throws {
        let data = try Data(contentsOf: url)
        try await importPortablePreferencesData(data)
    }

    func resetGeneralAndWorkspacePreferencesToDefaults() async {
        if launchAtLoginState.isEffectivelyEnabled {
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "general.disableLaunchAtLoginOnReset") {
                try launchAtLoginController.setEnabled(false)
            }
        }
        launchAtLoginState = launchAtLoginController.currentState()
        let updatedPrefs = WeaveBoundaryDiagnostics.run(domain: .settings, operation: "general.resetAllPreferences") {
            try settingsStore.update { prefs in
                prefs.language = .system
                prefs.accentMaterialRawValue = JadeMaterial.imperialEmerald.rawValue
                prefs.userSettings.general = .defaults
                prefs.userSettings.appearance = .defaults
                prefs.userSettings.applyIslandPreferences(.defaults)
                prefs.userSettings.weftHoverZoomEnabled = UserSettings.defaults.weftHoverZoomEnabled
                prefs.userSettings.weftSize = UserSettings.defaults.weftSize
                prefs.userSettings.clipboardManagedBlobSoftLimitBytes = UserSettings.defaultManagedBlobSoftLimitBytes
                prefs.clearAllShortcutBindings()
                prefs.activeProfile = nil
                prefs.activeCustomProfileID = nil
                prefs.islandPreferencesBeforeProfileOverride = nil
                prefs.lastActiveHubTabRawValue = "desk"
            }
        }
        activeWorkspaceProfile = nil
        activeCustomProfileID = nil
        workflowOrchestrator.setActiveWorkspaceProfile(nil)
        setAccentMaterial(.imperialEmerald)
        islandHost.resetShortcutsToDefaults()
        if state.language != .system {
            apply(.chooseLanguage(.system))
        }
        if let settings = updatedPrefs?.userSettings {
            updateClipboardSettings(settings)
        } else {
            var fallback = currentUserSettings
            fallback.general = .defaults
            fallback.appearance = .defaults
            fallback.applyIslandPreferences(.defaults)
            fallback.clipboardManagedBlobSoftLimitBytes = UserSettings.defaultManagedBlobSoftLimitBytes
            updateClipboardSettings(fallback)
        }
        await reconcilePluginIntent()
        playFeedbackSoundIfEnabled("Tink")
    }

    func syncAppearanceRuntime(deferDockIcon: Bool = false, deferSecondarySurfaces: Bool = false) {
        let prefs = currentUserSettings.appearance
        let scheme = prefs.themeMode.resolvedColorScheme(systemScheme: systemIsDark ? .dark : .light)
        let isDark = (scheme == .dark)
        JadeAppearanceRuntime.shared.sync(preferences: prefs, systemIsDark: systemIsDark)
        if !automated || !suppressesMotion {
            JadeWallpaper.prewarmBackdrop(style: prefs.backdropStyle, isDark: isDark, priority: .userInitiated)
            JadeWallpaper.prewarmBackdrop(style: prefs.backdropStyle, isDark: !isDark, priority: .utility)
        }

        deferredAppearanceRuntimeGeneration &+= 1
        let expectedGen = deferredAppearanceRuntimeGeneration
        deferredAppearanceRuntimeTask?.cancel()
        deferredAppearanceRuntimeTask = nil

        if deferSecondarySurfaces {
            if !automated {
                JadeAppIconRenderer.scheduleApplicationIconUpdateIfChanged(
                    style: prefs.appIconStyle,
                    isDark: isDark
                )
            }
            // Defer global `NSApp?.appearance`, per-window `NSAppearance`, and hidden auxiliary hosts
            // (Island, Weft, QuickMenu, StatusBar) until after the 380 ms GPU eclipse corona wavefront
            // settles! Each `JadeWarmTabDeck` slot already stamps its own explicit `stageView.appearance`
            // (`.aqua` / `.darkAqua`) and `ShellViews` / `SettingsShellView` apply `resolvedScheme`
            // directly, so visible content renders 100% accurate Light/Dark tokens during the sweep
            // without triggering a 300-layer AppKit `effectiveAppearanceDidChange` pass mid-animation.
            deferredAppearanceRuntimeTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard let self, !Task.isCancelled, self.deferredAppearanceRuntimeGeneration == expectedGen else {
                    return
                }
                if self.weftHost.isRevealed {
                    let livePrefs = self.currentUserSettings.appearance
                    let liveScheme = livePrefs.themeMode.resolvedColorScheme(
                        systemScheme: self.systemIsDark ? .dark : .light
                    )
                    self.weftHost.setAppearance(livePrefs, colorScheme: liveScheme)
                }
                while !Task.isCancelled
                    && self.deferredAppearanceRuntimeGeneration == expectedGen
                    && (JadeTransitionActivity.shared.isTransitioning
                        || !JadeTransitionActivity.shared.hasBeenQuiet(for: 0.25)) {
                    try? await Task.sleep(for: .milliseconds(80), tolerance: .milliseconds(20))
                }
                guard !Task.isCancelled, self.deferredAppearanceRuntimeGeneration == expectedGen else {
                    return
                }
                let latestPrefs = self.currentUserSettings.appearance
                let latestScheme = latestPrefs.themeMode.resolvedColorScheme(
                    systemScheme: self.systemIsDark ? .dark : .light
                )
                let latestNSAppearance = latestPrefs.themeMode.nsAppearance
                if !self.automated {
                    if NSApp?.appearance?.name != latestNSAppearance?.name {
                        NSApp?.appearance = latestNSAppearance
                    }
                    for win in [self.windows.hub, self.windows.settings, self.visibleOnboardingWindow].compactMap({ $0 }) {
                        if win.appearance?.name != latestNSAppearance?.name {
                            win.appearance = latestNSAppearance
                        }
                    }
                }
                await Task.yield()
                await JadeTransitionActivity.shared.waitUntilTransitionsSettle()
                guard !Task.isCancelled, self.deferredAppearanceRuntimeGeneration == expectedGen else {
                    return
                }
                self.islandHost.applyAppearanceSettings(latestPrefs)
                if !self.weftHost.isRevealed {
                    self.weftHost.setAppearance(latestPrefs, colorScheme: latestScheme)
                }
                self.quickMenuHost.setAppearance(latestPrefs, colorScheme: latestScheme)
                self.menus.updateStatusIcon()
                await Task.yield()
                await JadeTransitionActivity.shared.waitUntilTransitionsSettle()
                guard !Task.isCancelled, self.deferredAppearanceRuntimeGeneration == expectedGen else {
                    return
                }
                self.windows.syncAllWindowThemes()
                self.deferredAppearanceRuntimeTask = nil
            }
            return
        }

        windows.syncAllWindowThemes()
        if !automated {
            let targetNSAppearance = prefs.themeMode.nsAppearance
            for win in [windows.hub, windows.settings, visibleOnboardingWindow].compactMap({ $0 }) {
                if win.appearance?.name != targetNSAppearance?.name {
                    win.appearance = targetNSAppearance
                }
            }
            if NSApp?.appearance?.name != targetNSAppearance?.name {
                NSApp?.appearance = targetNSAppearance
            }
            if deferDockIcon {
                JadeAppIconRenderer.scheduleApplicationIconUpdateIfChanged(
                    style: prefs.appIconStyle,
                    isDark: isDark
                )
            } else {
                JadeAppIconRenderer.applyApplicationIconIfChanged(style: prefs.appIconStyle, isDark: isDark)
            }
        }
        islandHost.applyAppearanceSettings(prefs)
        weftHost.setAppearance(prefs, colorScheme: scheme)
        quickMenuHost.setAppearance(prefs, colorScheme: scheme)
        menus.updateStatusIcon()
    }

    static func detectSystemDarkMode(defaults: UserDefaults? = nil) -> Bool {
        ShellAppearanceState.detectSystemDarkMode(defaults: defaults)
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
                    let prevDark = self.systemIsDark
                    let token: JadeWindowThemeTransitionCoordinator.TransitionToken? =
                        self.currentUserSettings.appearance.themeMode == .system
                            ? self.prepareAppearanceSnapshotTransition(
                                explicitScreenOrigin: nil,
                                targetAppearance: self.currentUserSettings.appearance,
                                previousIsDark: prevDark,
                                previousBackdrop: self.currentUserSettings.appearance.backdropStyle
                            )
                            : nil
                    self.systemIsDark = nextDark
                    self.themeTransitionCoordinator.commitTransition(token)
                    self.syncAppearanceRuntime(
                        deferDockIcon: token != nil,
                        deferSecondarySurfaces: token != nil
                    )
                }
            }
        }
    }

    var screenshotWatcherInactiveReasonKey: String? {
        guard isClipboardPluginEnabled else {
            return "settings.capture.watchRequiresClipboardEnabled"
        }
        // Touch observable `captureState` so Settings reacts live when Clipboard pauses or resumes.
        _ = clipboardStore.captureState
        guard clipboardStore.broker.isRunning,
              clipboardStore.broker.allowsPassiveCapture else {
            return "settings.capture.watchRequiresClipboardActive"
        }
        return nil
    }

    func syncScreenshotWatcher(enabled: Bool) {
        guard !automated, enabled, isCapturePluginEnabled,
              isClipboardPluginEnabled,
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

    var hasCustomizedShortcuts: Bool {
        let current = settingsStore.current
        return !current.shortcutBindings.isEmpty || !current.clearedShortcutActionIDs.isEmpty
    }

    func isShortcutCustomized(forActionID actionID: String) -> Bool {
        let canonicalID = GlobalShortcutAction(namespacedID: actionID)?.namespacedID ?? actionID
        let current = settingsStore.current
        return current.shortcutBindings[canonicalID] != nil || current.clearedShortcutActionIDs.contains(canonicalID)
    }

    func validateShortcut(_ combination: KeyCombination, forActionID actionID: String) -> ShortcutConflict? {
        islandHost.validateShortcut(combination, forActionID: actionID)
    }

    func setShortcutRecordingSuspended(_ suspended: Bool) {
        islandHost.setShortcutRecordingSuspended(suspended)
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, for action: GlobalShortcutAction) -> ShortcutBindingStatus {
        rebindShortcut(combination, forActionID: action.namespacedID)
    }

    private func defaultShortcutCombination(forActionID actionID: String) -> KeyCombination? {
        if let activeDefault = islandHost.activeShortcutDescriptors.first(where: { $0.id == actionID })?.defaultCombination {
            return activeDefault
        }
        return GlobalShortcutAction(namespacedID: actionID)?.defaultCombination
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, forActionID actionID: String) -> ShortcutBindingStatus {
        let status = islandHost.rebindShortcut(combination, forActionID: actionID)
        let defaultCombo = defaultShortcutCombination(forActionID: actionID)
        if case .registered(let registeredCombo) = status {
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "shortcuts.persistBinding") {
                try settingsStore.update { prefs in
                    if defaultCombo == registeredCombo {
                        prefs.restoreDefaultShortcutBinding(forActionID: actionID)
                    } else {
                        prefs.setShortcutBinding(registeredCombo, forActionID: actionID)
                    }
                }
            }
        } else if status == .unassigned {
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "shortcuts.clearBinding") {
                try settingsStore.update { prefs in
                    if defaultCombo == nil {
                        prefs.restoreDefaultShortcutBinding(forActionID: actionID)
                    } else {
                        prefs.setShortcutBinding(nil, forActionID: actionID)
                    }
                }
            }
        }
        return status
    }

    @discardableResult
    func restoreDefaultShortcut(for descriptor: PluginShortcutDescriptor) -> ShortcutBindingStatus {
        let status = islandHost.rebindShortcut(descriptor.defaultCombination, forActionID: descriptor.id)
        WeaveBoundaryDiagnostics.run(domain: .settings, operation: "shortcuts.restoreDefaultBinding") {
            try settingsStore.update { prefs in
                prefs.restoreDefaultShortcutBinding(forActionID: descriptor.id)
            }
        }
        return status
    }

    func resetShortcuts() {
        islandHost.resetShortcutsToDefaults()
        WeaveBoundaryDiagnostics.run(domain: .settings, operation: "shortcuts.resetAllBindings") {
            try settingsStore.update { prefs in
                prefs.clearAllShortcutBindings()
            }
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
