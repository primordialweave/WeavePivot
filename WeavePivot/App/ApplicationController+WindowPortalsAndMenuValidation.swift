import AppKit
import SwiftUI
import WeaveFlowEngine
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem

/// Cross-window portal launch anchors, foreground focus yield, and menu validation.
@MainActor
extension ApplicationController {
    // MARK: - Cross-Window Portal Launch Sources (Spatial Consistency & Dynamic Re-Query)

    func makeIslandLaunchSource() -> WindowLaunchSource {
        WindowLaunchSource(
            id: "island",
            cornerRadius: 16,
            thumbnail: nil,
            prefersObsidianCapsule: true,
            onWillReturn: { [weak self] in
                guard let self, !self.automated, self.islandHost.context.state == .dormant else { return }
                self.islandHost.triggerSwallowReceptiveDip()
            },
            onDidReturn: { [weak self] in
                guard let self, !self.automated, self.islandHost.context.state == .dormant else { return }
                self.islandHost.triggerSwallowSettle()
            }
        ) { [weak self] in
            self?.islandHost.portalAnchorScreenRect
        }
    }

    func makeMenuBarLaunchSource() -> WindowLaunchSource {
        WindowLaunchSource(id: "menubar", cornerRadius: 6, thumbnail: nil) { [weak self] in
            self?.menus.statusItemButtonScreenRect()
        }
    }

    func makeHubSettingsLaunchSource() -> WindowLaunchSource {
        WindowLaunchSource(id: "hub.sidebar.settings", cornerRadius: 12, thumbnail: nil) { [weak self] in
            guard let self, self.windows.hub?.isVisible == true else { return nil }
            return JadeWindowPortalAnchorRegistry.shared.resolveAnchor(id: "hub.sidebar.settings")?.rect
        }
    }

    func makeAssetLaunchSource(
        assetID: UUID,
        scope: RetentionScope,
        thumbnail: NSImage?
    ) -> WindowLaunchSource {
        let prefix = scope == .clipboardHistory ? "clipboard" : "desk"
        let expectedTab: ShellHubSidebarTab = scope == .clipboardHistory ? .clipboard : .desk
        let inspectorID = "\(prefix).inspector.\(assetID.uuidString)"
        let cardID = "\(prefix).asset.\(assetID.uuidString)"
        return WindowLaunchSource(id: cardID, cornerRadius: 15, thumbnail: thumbnail) { [weak self] in
            guard let self,
                  self.windows.hub?.isVisible == true,
                  self.selectedHubTab == expectedTab,
                  self.selectedDynamicPluginTabID == nil else {
                return nil
            }
            if let inspectorAnchor = JadeWindowPortalAnchorRegistry.shared.resolveAnchor(id: inspectorID) {
                return inspectorAnchor.rect
            }
            return JadeWindowPortalAnchorRegistry.shared.resolveAnchor(id: cardID)?.rect
        }
    }

    func makeWeftCardLaunchSource(assetID: UUID) -> WindowLaunchSource {
        let thumb = deskStore.thumbnails[assetID] ?? clipboardStore.thumbnails[assetID]
        return WindowLaunchSource(
            id: "weft.card.\(assetID.uuidString)",
            cornerRadius: 14,
            thumbnail: thumb
        ) { [weak self] in
            guard let self else { return nil }
            if let weftRect = self.weftHost.cardScreenRect(for: assetID) {
                return weftRect
            }
            return self.islandHost.portalAnchorScreenRect
        }
    }

    func resolveQuickLookPreviewAnchor(
        assetID: UUID,
        origin: ClipboardPreviewOrigin
    ) -> ClipboardQuickLookController.SourcePreviewAnchor {
        let thumb = deskStore.thumbnails[assetID] ?? clipboardStore.thumbnails[assetID]
        if origin == .floatingStage {
            if let weftRect = weftHost.cardScreenRect(for: assetID) {
                return .init(screenRect: weftRect, transitionImage: thumb)
            }
            return .init(screenRect: islandHost.portalAnchorScreenRect, transitionImage: thumb)
        }
        guard windows.hub?.isVisible == true, selectedDynamicPluginTabID == nil else {
            return .init(screenRect: nil, transitionImage: thumb)
        }
        let idStr = assetID.uuidString
        let candidateIDs: [String] = switch selectedHubTab {
        case .clipboard:
            ["clipboard.inspector.\(idStr)", "clipboard.asset.\(idStr)"]
        case .captures:
            ["captures.stage.\(idStr)", "desk.inspector.\(idStr)", "desk.asset.\(idStr)"]
        default:
            ["desk.inspector.\(idStr)", "desk.asset.\(idStr)", "clipboard.inspector.\(idStr)", "clipboard.asset.\(idStr)"]
        }
        for anchorID in candidateIDs {
            if let resolved = JadeWindowPortalAnchorRegistry.shared.resolveAnchor(id: anchorID) {
                return .init(screenRect: resolved.rect, transitionImage: thumb)
            }
        }
        return .init(screenRect: nil, transitionImage: thumb)
    }

    func makePreviewLaunchSource(
        assetID: UUID,
        origin: ClipboardPreviewOrigin
    ) -> WindowLaunchSource {
        let thumb = deskStore.thumbnails[assetID] ?? clipboardStore.thumbnails[assetID]
        return WindowLaunchSource(
            id: "preview.\(assetID.uuidString)",
            cornerRadius: 15,
            thumbnail: thumb,
            prefersObsidianCapsule: origin == .floatingStage && !weftHost.isRevealed
        ) { [weak self] in
            self?.resolveQuickLookPreviewAnchor(assetID: assetID, origin: origin).screenRect
        }
    }

    func makePermissionCenterLaunchSource(fromMenu: Bool = false) -> WindowLaunchSource {
        if fromMenu {
            return makeMenuBarLaunchSource()
        }
        if JadeWindowPortalAnchorRegistry.shared.resolveAnchor(id: "settings.privacy.permissionCenter") != nil {
            return WindowLaunchSource(id: "settings.privacy.permissionCenter", cornerRadius: 14, thumbnail: nil) {
                JadeWindowPortalAnchorRegistry.shared.resolveAnchor(id: "settings.privacy.permissionCenter")?.rect
            }
        }
        return makeIslandLaunchSource()
    }

    func consumeHubLaunchSource() -> WindowLaunchSource {
        if let pending = pendingHubLaunchSource {
            pendingHubLaunchSource = nil
            return pending
        }
        return makeIslandLaunchSource()
    }

    func consumeSettingsLaunchSource() -> WindowLaunchSource {
        if let pending = pendingSettingsLaunchSource {
            pendingSettingsLaunchSource = nil
            return pending
        }
        if windows.hub?.isVisible == true {
            return makeHubSettingsLaunchSource()
        }
        return makeIslandLaunchSource()
    }

    @objc func toggleIsland(_ sender: Any?) { islandHost.toggleFromUserAction() }
    @objc func captureRegion(_ sender: Any?) {
        guard !automated, isCapturePluginEnabled else { return }
        onboardingControllerStorage?.noteCaptureShortcutTriggered()
        _ = captureCoordinator.beginInteractiveCapture()
    }
    @objc func captureRepeatLast(_ sender: Any?) {
        guard !automated, isCapturePluginEnabled else { return }
        _ = captureCoordinator.repeatLastRegionCapture()
    }
    @objc func captureFullscreen(_ sender: Any?) {
        guard !automated, isCapturePluginEnabled else { return }
        _ = captureCoordinator.beginFullscreenCapture()
    }
    @objc func captureDelayed(_ sender: Any?) {
        guard !automated, isCapturePluginEnabled else { return }
        captureCoordinator.beginDelayedCapture()
    }
    @objc func captureScrolling(_ sender: Any?) {
        guard !automated, isCapturePluginEnabled else { return }
        _ = captureCoordinator.beginScrollingCapture(direction: .vertical)
    }
    @objc func captureQuickRecord(_ sender: Any?) {
        guard !automated, isCapturePluginEnabled else { return }
        _ = captureCoordinator.beginQuickRecording()
    }
    /// Deep-links any historical capture from WeaveWeft, Island, or Desk directly into Capture Studio with live non-destructive layers (`CAP-P3-02`).
    func openCaptureForLiveEditing(_ assetID: UUID) {
        selectedDynamicPluginTabID = nil
        guard isCapturePluginEnabled else {
            selectedHubTab = .desk
            apply(.openHub)
            return
        }
        requestedCaptureSelectionID = assetID
        selectedHubTab = .captures
        apply(.openHub)
    }

    @objc func openHub(_ sender: Any?) {
        if sender is NSMenuItem {
            pendingHubLaunchSource = makeMenuBarLaunchSource()
        }
        openHubAtPreferredTab()
    }
    @objc func openClipboardHistory(_ sender: Any?) {
        guard isClipboardPluginEnabled else { return }
        if sender is NSMenuItem {
            pendingHubLaunchSource = makeMenuBarLaunchSource()
        }
        clipboardStore.refreshCaptureState()
        selectedDynamicPluginTabID = nil
        selectedHubTab = .clipboard
        apply(.openHub)
    }

    func toggleClipboardQuickMenu() {
        guard isClipboardPluginEnabled else {
            quickMenuHost.dismiss()
            return
        }
        clipboardStore.refreshCaptureState()
        if let app = lastExternalApplication, !app.isTerminated {
            clipboardStore.updateActiveExternalApp(bundleID: app.bundleIdentifier)
            quickMenuHost.updateActiveExternalApp(bundleID: app.bundleIdentifier, displayName: app.localizedName)
        }
        quickMenuHost.setFollowFrontmostApp(clipboardStore.followFrontmostApp)
        quickMenuHost.setPinboards(clipboardStore.pinboards)
        quickMenuHost.updateAssets(clipboardStore.recentClipboard)
        quickMenuHost.toggle()
    }

    func excludeClipboardSource(_ bundleID: String) -> Bool {
        guard isClipboardPluginEnabled, !bundleID.isEmpty,
              bundleID != Bundle.main.bundleIdentifier else { return false }
        do {
            let updated = try settingsStore.update { preferences in
                preferences.userSettings.excludedClipboardBundleIDs.insert(bundleID)
            }
            clipboardStore.applyExcludedClipboardApplications(updated.userSettings.excludedClipboardBundleIDs)
            return true
        } catch {
            return false
        }
    }

    @objc func pauseClipboardFromMenu(_ sender: NSMenuItem) {
        guard !automated, isClipboardPluginEnabled else { return }
        clipboardStore.pause(duration: sender.representedObject as? TimeInterval)
        menus.updateStatusIcon()
    }

    @objc func resumeClipboardFromMenu(_ sender: Any?) {
        guard !automated, isClipboardPluginEnabled else { return }
        clipboardStore.resume()
        menus.updateStatusIcon()
    }

    @objc func skipNextClipboardCopy(_ sender: Any?) {
        guard !automated, isClipboardPluginEnabled else { return }
        clipboardStore.skipNextCopy()
    }

    @objc func cancelSkippingClipboardCopy(_ sender: Any?) {
        guard !automated, isClipboardPluginEnabled else { return }
        clipboardStore.cancelSkippingNextCopy()
    }

    @objc func startClipboardFromMenu(_ sender: Any?) {
        guard !automated, isClipboardPluginEnabled else { return }
        openClipboardHistory(sender)
        let state = clipboardStore.requestInitialSystemAccess()
        if state == .systemAccessRestricted(.notDetermined) {
            JadeToastPresenter.shared.show(text("clipboard.access.copyFirstHint"), tone: .info, duration: 3.2)
        }
    }

    @objc func openClipboardAccessSettings(_ sender: Any?) {
        guard !automated, isClipboardPluginEnabled else { return }
        openClipboardHistory(sender)
        clipboardStore.openSystemSettingsForClipboardAccess()
    }

    @objc func openSettings(_ sender: Any?) {
        if sender is NSMenuItem {
            pendingSettingsLaunchSource = makeMenuBarLaunchSource()
        }
        apply(.openSettings)
    }
    @objc func openAbout(_ sender: Any?) {
        openSettingsDestination(.about, fromMenu: sender is NSMenuItem)
    }
    @objc func openShortcutsSettings(_ sender: Any?) {
        openSettingsDestination(.shortcuts, fromMenu: sender is NSMenuItem)
    }
    @objc func openPrivacySettings(_ sender: Any?) {
        openSettingsDestination(.privacy, fromMenu: sender is NSMenuItem)
    }
    @objc func openPluginsSettings(_ sender: Any?) {
        openSettingsDestination(.plugins, fromMenu: sender is NSMenuItem)
    }
    private func openSettingsDestination(_ destination: SettingsDestination, fromMenu: Bool) {
        if fromMenu {
            pendingSettingsLaunchSource = makeMenuBarLaunchSource()
        }
        appearanceState.requestedSettingsTarget = .standalone
        requestedSettingsDestination = destination
        apply(.openSettings)
    }
    @objc func checkForUpdatesFromMenu(_ sender: Any?) {
        guard !automated else { return }
        appUpdater.openDialog()
    }
    @objc func toggleMistFromMenu(_ sender: Any?) {
        guard !automated else { return }
        setMistEnabled(!clipboardStore.mistEnabled)
    }
    @objc func pasteToDeskFromMenu(_ sender: Any?) {
        guard !automated else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let added = await self.deskStore.pasteFromSystemPasteboard()
            if let first = added.first {
                self.islandHost.triggerDeliberateCollect(
                    summary: first.defaultDisplayTitle,
                    sourcePoint: nil,
                    sourceScreenID: nil
                )
            }
        }
    }
    @objc func openDeskTab(_ sender: Any?) {
        openHubTab(.desk, fromMenu: sender is NSMenuItem)
    }
    @objc func openFlowTab(_ sender: Any?) {
        guard isPluginEnabled(BuiltInPluginID.flow) else { return }
        openHubTab(.flow, fromMenu: sender is NSMenuItem)
    }
    @objc func openCapturesTab(_ sender: Any?) {
        guard isPluginEnabled(BuiltInPluginID.capture) else { return }
        openHubTab(.captures, fromMenu: sender is NSMenuItem)
    }
    @objc func openToolboxTab(_ sender: Any?) {
        guard isPluginEnabled(BuiltInPluginID.archiveConvert) else { return }
        openHubTab(.toolbox, fromMenu: sender is NSMenuItem)
    }
    private func openHubTab(_ tab: ShellHubSidebarTab, fromMenu: Bool) {
        if fromMenu {
            pendingHubLaunchSource = makeMenuBarLaunchSource()
        }
        selectedDynamicPluginTabID = nil
        selectedHubTab = tab
        apply(.openHub)
    }
    @objc func openWeftFromMenu(_ sender: Any?) {
        guard !automated else { return }
        if weftHost.isRevealed {
            weftHost.dismiss()
        } else {
            syncWeftAssets()
            weftHost.reveal(on: NSScreen.main, openSearch: true, ignoreFullScreenCheck: true)
        }
    }
    @objc func toggleClipboardQuickMenuFromMenu(_ sender: Any?) {
        guard !automated, isPluginEnabled(BuiltInPluginID.clipboard) else { return }
        toggleClipboardQuickMenu()
    }
    @objc func copyRedactedDiagnosticsFromMenu(_ sender: Any?) {
        guard !automated else { return }
        Task { @MainActor [weak self] in
            await self?.copyRedactedDiagnostics()
        }
    }
    @objc func revealDataDirectoryFromMenu(_ sender: Any?) {
        guard !automated else { return }
        revealApplicationDataDirectoryInFinder()
    }
    @objc func openPermissionCenter(_ sender: Any?) {
        let source = makePermissionCenterLaunchSource(fromMenu: sender is NSMenuItem)
        presentPermissionCenter(focusing: nil, openSystemSettings: false, source: source)
    }
    @objc func quit(_ sender: Any?) {
        if automated {
            apply(.quit)
        } else {
            scheduleApplicationTermination()
        }
    }

    /// Defers `NSApp?.terminate(nil)` onto a clean main-RunLoop turn outside both SwiftUI `mouseUp`
    /// frames (which block re-entrant clicks if `terminate` spins a modal loop) and `DispatchQueue.main`
    /// (which would starve `@MainActor` async cleanup tasks during `.terminateLater`).
    func scheduleApplicationTermination() {
        guard !terminationRequestPending else { return }
        terminationRequestPending = true
        let mainRunLoop = CFRunLoopGetMain()
        CFRunLoopPerformBlock(mainRunLoop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            MainActor.assumeIsolated {
                self?.terminationRequestPending = false
                NSApp?.terminate(nil)
            }
        }
        CFRunLoopWakeUp(mainRunLoop)
    }

    func cleanUp() {
        performSynchronousCleanup()
        if asyncCleanupTask == nil {
            asyncCleanupTask = makeAsyncCleanupTask()
        }
    }

    /// Awaits asynchronous teardown (temp staging cleanup, plugin deactivation, and SQLite repository drain/close)
    /// before terminating the process.
    func cleanUpAsync() async {
        performSynchronousCleanup()
        if let existing = asyncCleanupTask {
            await existing.value
            return
        }
        let task = makeAsyncCleanupTask()
        asyncCleanupTask = task
        await task.value
    }

    func performSynchronousCleanup() {
        guard !hasCleanedUpSync else { return }
        hasCleanedUpSync = true
        _ = state.apply(.quit)
        appUpdater.stop()
        if TranslationServiceRegistry.shared.current as AnyObject === translationRouter {
            TranslationServiceRegistry.shared.resetToDefault()
        }
        storageBootstrapGeneration &+= 1
        storageBootstrapTask?.cancel()
        storageBootstrapTask = nil
        settingsApplyGeneration &+= 1
        settingsApplyTask?.cancel()
        settingsApplyTask = nil
        deferredAppearanceRuntimeGeneration &+= 1
        deferredAppearanceRuntimeTask?.cancel()
        deferredAppearanceRuntimeTask = nil
        startupTask?.cancel()
        startupTask = nil
        taskStreamObserver?.cancel()
        taskStreamObserver = nil
        mistDragCleanupTask?.cancel()
        mistDragCleanupTask = nil
        mistSideEffectsTask?.cancel()
        mistSideEffectsTask = nil
        cancelPendingForegroundYield()
        if let activeAppObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activeAppObserver)
            self.activeAppObserver = nil
        }
        if let systemThemeObserver {
            DistributedNotificationCenter.default().removeObserver(systemThemeObserver)
            self.systemThemeObserver = nil
        }
        captureCoordinator.shutDown()
        clipboardStore.cancelPendingStorageSwitches()
        clipboardStore.stopMonitoring()
        clipboardStore.quickLookController.cleanUpStagedFiles()
        deskStore.stopObservingTasks()
        flowRunner.stopObservingTasks()
        archiveConvertStore.stopObservingTasks()
        screenshotWatcher.stop()
        flowFolderWatchService.stopAll()
        weftHost.shutDown()
        quickMenuHost.shutDown()
        jadePinManager.dismissAll()
        windowPortalCoordinator.cancelAllImmediately()
        assetWindows.closeAll()
        islandHost.shutDown()
        onboardingControllerStorage?.tearDownForTermination()
        permissionCenter.shutDown()
        windows.shutDown()
        menus.uninstall()
        settingsStore.flushPendingPersistence()
    }

    func makeAsyncCleanupTask() -> Task<Void, Never> {
        let isAutomated = automated
        let registry = pluginRegistry
        let clipboardStore = self.clipboardStore
        let deskStore = self.deskStore
        let strayRepos = unmergedBootstrapRepositories
        unmergedBootstrapRepositories.removeAll()

        var seenRepoIDs = Set<ObjectIdentifier>()
        var repositoriesToClose: [SQLiteAssetRepository] = []
        let candidates: [SQLiteAssetRepository] = strayRepos + [
            clipboardStore.repository,
            clipboardStore.deskRepository,
            deskStore.repository
        ]
        for repo in candidates {
            if seenRepoIDs.insert(ObjectIdentifier(repo)).inserted {
                repositoriesToClose.append(repo)
            }
        }

        return Task {
            await withTaskGroup(of: Void.self) { group in
                if !isAutomated {
                    group.addTask {
                        try? await self.clearAllDeskDragStagingFiles()
                        try? await self.clearAllClipboardDragStagingFiles()
                    }
                }
                group.addTask {
                    await registry.deactivateAll()
                }
            }
            for repo in repositoriesToClose {
                await clipboardStore.awaitInFlightWrites(on: repo)
                await deskStore.awaitInFlightWrites(on: repo)
                await repo.close()
            }
        }
    }

    func finishAutomation() { if automated { stopRunLoop() } }

    func startObservingExternalFrontmostApp() {
        guard !automated, activeAppObserver == nil else { return }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        if let current = NSWorkspace.shared.frontmostApplication, current.processIdentifier != selfPID {
            lastExternalApplication = current
            clipboardStore.updateActiveExternalApp(bundleID: current.bundleIdentifier)
            quickMenuHost.updateActiveExternalApp(bundleID: current.bundleIdentifier, displayName: current.localizedName)
        }
        activeAppObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self,
                      let app = NSWorkspace.shared.frontmostApplication else {
                    return
                }
                if self.clipboardStore.captureState.isAccessRestricted {
                    self.clipboardStore.refreshCaptureState()
                }
                if app.processIdentifier != selfPID {
                    self.lastExternalApplication = app
                    let bundleID = app.bundleIdentifier
                    self.clipboardStore.updateActiveExternalApp(bundleID: bundleID)
                    self.quickMenuHost.updateActiveExternalApp(bundleID: bundleID, displayName: app.localizedName)
                    Task { [weak self] in
                        await self?.kernelEventBus.publish(.frontmostAppChanged(bundleID: bundleID))
                    }
                    if self.weftHost.isRevealed, !self.weftHost.isSearchActive,
                       WeaveWeftFullScreenDetector.isFrontmostAppFullScreen() {
                        self.weftHost.dismiss()
                    }
                }
            }
        }
    }

    func cancelPendingForegroundYield() {
        foregroundYieldGeneration &+= 1
        foregroundYieldConfirmTask?.cancel()
        foregroundYieldConfirmTask = nil
    }

    func hasVisibleForegroundInteractiveWindow(excluding excluded: NSWindow? = nil) -> Bool {
        guard let app = NSApp else { return false }
        let modalWindow = app.modalWindow
        for window in app.windows {
            if let excluded, window === excluded { continue }
            let isOwnedInteractive = (window === windows.hub)
                || (window === windows.settings)
                || (window === windows.activeQuitConfirmationPanel)
                || assetWindows.isActiveWindow(window)
            let className = NSStringFromClass(type(of: window))
            let snapshot = ForegroundWindowSnapshot(
                isVisible: window.isVisible,
                isMiniaturized: window.isMiniaturized,
                isNonActivatingPanel: window.styleMask.contains(.nonactivatingPanel),
                canBecomeKey: window.canBecomeKey,
                isExcludedFromWindowsMenu: window.isExcludedFromWindowsMenu,
                isStatusBarWindow: className.contains("StatusBar"),
                isInteractiveOwnedWindow: isOwnedInteractive,
                isModalOrSheet: window.isSheet || (modalWindow != nil && window === modalWindow)
            )
            if ForegroundActivationYieldPolicy.isForegroundInteractiveWindow(snapshot) {
                return true
            }
        }
        return false
    }

    func scheduleForegroundYieldIfNoInteractiveWindowsRemain(excluding closingWindow: NSWindow? = nil) {
        guard !automated, !hasCleanedUpSync else { return }
        guard NSApp?.isActive == true else { return }
        guard !hasVisibleForegroundInteractiveWindow(excluding: closingWindow) else { return }

        foregroundYieldGeneration &+= 1
        let generation = foregroundYieldGeneration
        foregroundYieldConfirmTask?.cancel()
        foregroundYieldConfirmTask = nil

        DispatchQueue.main.async { [weak self, weak closingWindow] in
            self?.performForegroundYieldIfStillNeeded(generation: generation, excluding: closingWindow)
        }
    }

    private func performForegroundYieldIfStillNeeded(generation: UInt64, excluding closingWindow: NSWindow?) {
        guard generation == foregroundYieldGeneration,
              !automated,
              !hasCleanedUpSync,
              NSApp?.isActive == true,
              !hasVisibleForegroundInteractiveWindow(excluding: closingWindow),
              let target = resolveYieldTargetApplication() else {
            return
        }

        NSApp?.yieldActivation(to: target)
        _ = target.activate(from: NSRunningApplication.current, options: [])

        foregroundYieldConfirmTask?.cancel()
        foregroundYieldConfirmTask = Task { @MainActor [weak self, weak closingWindow] in
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled,
                  let self,
                  generation == self.foregroundYieldGeneration,
                  !self.hasCleanedUpSync,
                  NSApp?.isActive == true,
                  !self.hasVisibleForegroundInteractiveWindow(excluding: closingWindow),
                  !target.isTerminated else {
                return
            }
            NSApp?.yieldActivation(to: target)
            _ = target.activate(from: NSRunningApplication.current, options: [])
        }
    }

    private func resolveYieldTargetApplication() -> NSRunningApplication? {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let runningApps = NSWorkspace.shared.runningApplications
        var appsByPID: [pid_t: NSRunningApplication] = [:]
        var candidatesByPID: [pid_t: ExternalAppCandidate] = [:]
        var finderPID: pid_t?

        for app in runningApps {
            let pid = app.processIdentifier
            appsByPID[pid] = app
            candidatesByPID[pid] = ExternalAppCandidate(
                pid: pid,
                isRegularActivationPolicy: app.activationPolicy == .regular,
                isTerminated: app.isTerminated,
                isHidden: app.isHidden
            )
            if app.bundleIdentifier == "com.apple.finder" {
                finderPID = pid
            }
        }

        let lastCandidate = lastExternalApplication.map { app in
            ExternalAppCandidate(
                pid: app.processIdentifier,
                isRegularActivationPolicy: app.activationPolicy == .regular,
                isTerminated: app.isTerminated,
                isHidden: app.isHidden
            )
        }

        let windowInfoList = (CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]]) ?? []
        let onScreenPIDs: [pid_t] = windowInfoList.compactMap { info in
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t else {
                return nil
            }
            return pid
        }

        guard let targetPID = ForegroundActivationYieldPolicy.resolveYieldTargetPID(
            selfPID: selfPID,
            lastExternal: lastCandidate,
            frontmostOnScreenWindowPIDs: onScreenPIDs,
            runningAppsByPID: candidatesByPID,
            finderPID: finderPID
        ) else {
            return nil
        }
        return appsByPID[targetPID]
    }

    func startObservingTaskEngine() {
        guard taskStreamObserver == nil else { return }
        let stream = taskEngine.snapshots()
        taskStreamObserver = Task { @MainActor [weak self] in
            for await records in stream {
                guard !Task.isCancelled, let self else { break }
                self.syncIslandTasks(records)
            }
        }
    }

    func syncIslandTasks(_ records: [TaskRecord]) {
        deliverPluginTaskFeedbackIfNeeded(for: records)
        let visibleRecords = records.filter { !$0.state.isTerminal || $0.state == .failed }
        let models = visibleRecords.prefix(5).map { record in
            TaskProgressDisplayModel(record: record, title: resolveTaskDisplayTitle(for: record))
        }
        islandHost.updateTasks(models)
    }

    func taskDisplayTitleFallback(for kind: String) -> String {
        switch kind {
        case "desk.export":
            return text("desk.task.export")
        case "capture.ocr":
            return text("island.task.ocr")
        case "archive.extractToDesk", "archive.extractToFolder":
            return text("island.task.extractArchive")
        case "archive.convertImages":
            return text("island.task.convertImages")
        default:
            if let preset = FlowPresetID(rawValue: kind) {
                switch preset {
                case .captureExtractClean:
                    return text("flow.preset.captureOCR.title")
                case .batchConvertImages:
                    return text("flow.preset.batchConvert.title")
                case .bundleArchiveZip:
                    return text("flow.preset.bundleZip.title")
                }
            }
            if kind.hasPrefix("flow.studio."),
               let uuid = UUID(uuidString: String(kind.dropFirst("flow.studio.".count))),
               let workflow = workflowOrchestrator.workflows.first(where: { $0.id == uuid }) {
                return workflow.name
            }
            return text("island.task.workflow")
        }
    }

    func lookupAsset(id: UUID) -> WeaveAsset? {
        overlayAssets.first { $0.id == id }
    }

}

extension ApplicationController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard !automated else { return false }
        switch menuItem.action {
        case #selector(captureRegion(_:)),
             #selector(captureRepeatLast(_:)),
             #selector(captureFullscreen(_:)),
             #selector(captureDelayed(_:)),
             #selector(captureScrolling(_:)),
             #selector(captureQuickRecord(_:)),
             #selector(openCapturesTab(_:)):
            return isPluginEnabled(BuiltInPluginID.capture)
        case #selector(openClipboardHistory(_:)),
             #selector(pauseClipboardFromMenu(_:)),
             #selector(resumeClipboardFromMenu(_:)),
             #selector(skipNextClipboardCopy(_:)),
             #selector(cancelSkippingClipboardCopy(_:)),
             #selector(startClipboardFromMenu(_:)),
             #selector(openClipboardAccessSettings(_:)),
             #selector(toggleClipboardQuickMenuFromMenu(_:)):
            return isPluginEnabled(BuiltInPluginID.clipboard)
        case #selector(openFlowTab(_:)):
            return isPluginEnabled(BuiltInPluginID.flow)
        case #selector(openToolboxTab(_:)):
            return isPluginEnabled(BuiltInPluginID.archiveConvert)
        default:
            return true
        }
    }
}
