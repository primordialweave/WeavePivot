import AppKit
import Foundation
import os
import WeaveKernelCore
import WeavePluginKit

extension WeaveMenuBarPlugin {
    // MARK: - Island Bento & Compartment Widget (`IslandWidgetContributing`)

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: .live,
            isCompartment: isCompartment,
            fieldValues: fieldValues
        )
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        await renderMenuBarDeckSnapshot(
            widgetID: widgetID,
            size: size,
            mode: mode,
            isCompartment: isCompartment,
            controlCenterTileSize: nil,
            fieldValues: fieldValues
        )
    }

    func renderMenuBarDeckSnapshot(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        controlCenterTileSize: ControlCenterTileSize?,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let trusted = mode == .preview ? true : scanner.isAccessibilityTrusted()
        if mode == .live && trusted {
            let needsInitialScan = await MainActor.run { !self.hasCompletedTrustedScan }
            if needsInitialScan {
                await performScan(refreshHost: false)
            }
        }
        let mistOn = await MainActor.run { mode == .live && self.hostActions.isMistEnabled() }
        let (state, snapshot, rev, focusToken, liveApps, uninstalledCount) = await MainActor.run {
            let query = fieldValues["search"]?.stringValue ?? ""
            return (
                self.persistedState,
                self.engineSnapshot,
                self.revision,
                self.autoFocusSearchToken,
                self.managedApps(filterQuery: query),
                mode == .live ? self.uninstalledPersistedBundleIDs().count : 0
            )
        }

        let effectiveApps: [MenuBarManagedApp] = {
            if mode == .preview && liveApps.isEmpty {
                let raw = MockMenuBarScanner.sampleItems().filter { isManageableBundleID($0.bundleID) }
                return raw.enumerated().map { idx, item in
                    let isVeiled = idx >= max(1, raw.count / 2)
                    return MenuBarManagedApp(
                        bundleID: item.bundleID,
                        appName: item.appName,
                        appBundlePath: item.appBundlePath,
                        isSystemApp: false,
                        isRunning: true,
                        isOverflowed: item.isOverflowed,
                        itemCount: 1,
                        primaryItemID: item.id,
                        tier: isVeiled ? .collected : .pinnedVisible,
                        isFavoritePinned: idx == 0,
                        subItems: [item]
                    )
                }
            }
            return liveApps
        }()

        let hiddenCount: Int = mode == .preview && liveApps.isEmpty
            ? effectiveApps.filter { $0.tier != .pinnedVisible }.count
            : state.allHiddenBundleIDs.filter { isManageableBundleID($0) }.count
        let subtitle: String? = hiddenCount > 0 ? "\(hiddenCount)" : nil
        let searchQuery = fieldValues["search"]?.stringValue ?? ""

        let engineStatusKey: String = switch snapshot.activeEngine {
        case .nativeSwitches: "plugin.menubar.status.nativeSwitchesActive"
        case .assessmentMode: "plugin.menubar.status.assessmentActive"
        case .assessmentSuspended: "plugin.menubar.status.assessmentSuspended"
        case .publicSpacer: "plugin.menubar.status.spacerActive"
        case .publicDrawerOnly: "plugin.menubar.status.drawerOnly"
        }
        let engineTone: JadeMenuBarDeckEngineTone = switch snapshot.activeEngine {
        case .nativeSwitches, .assessmentMode, .publicSpacer: .jade
        case .assessmentSuspended: .amber
        case .publicDrawerOnly: .muted
        }
        let installWarningKey: String? = (state.systemBarHidingEnabled
            && !snapshot.installEligibility.isEligible
            && !snapshot.nativeSwitchesAuthorized
            && state.enginePreference != .nativeSwitchesPreferred
            && state.enginePreference != .publicSpacerOnly
            && macOSMajorVersionProvider() >= 27)
            ? snapshot.installEligibility.localizationKey
            : nil

        let deckStatus: JadeMenuBarDeckStatus = if mistOn {
            .mistRedacted
        } else if !trusted {
            .needsAccessibility
        } else {
            .active
        }

        let deckItems: [JadeMenuBarDeckAppItem] = if deckStatus == .active {
            effectiveApps.map { app in
                let subItems = app.subItems.map { entry in
                    JadeMenuBarDeckSubItem(
                        id: entry.id,
                        title: entry.itemTitle,
                        itemIndex: entry.itemIndex,
                        isOverflowed: entry.isOverflowed
                    )
                }
                return JadeMenuBarDeckAppItem(
                    bundleID: app.bundleID,
                    appName: app.appName,
                    appBundlePath: app.appBundlePath,
                    isHidden: app.tier != .pinnedVisible,
                    tier: app.tier.declarativeTier,
                    isFavoritePinned: app.isFavoritePinned,
                    isRunning: app.isRunning,
                    isOverflowed: app.isOverflowed,
                    itemCount: app.itemCount,
                    primaryItemID: app.primaryItemID,
                    subItems: subItems,
                    searchTokens: MenuBarSearchMatcher.searchTokens(for: app.appName)
                )
            }
        } else {
            []
        }

        let resolvedLayout: JadeMenuBarDeckLayout = if isCompartment {
            .compartment
        } else {
            switch size {
            case .small1x1: .compact1x1
            case .wide2x1: .wide2x1
            case .tall1x2: .tall1x2
            case .canvas2x2: .canvas2x2
            }
        }

        let deckModel = JadeMenuBarDeckModel(
            status: deckStatus,
            titleKey: "plugin.menubar.widget.title",
            engineStatusKey: engineStatusKey,
            engineTone: engineTone,
            installWarningKey: installWarningKey,
            searchQuery: searchQuery,
            isTemporarilyRevealed: snapshot.isTemporarilyRevealed,
            hiddenCount: hiddenCount,
            totalCount: effectiveApps.count,
            items: deckItems,
            scanActionID: ActionID.scan,
            toggleRevealActionID: ActionID.toggleReveal,
            requestAccessibilityActionID: ActionID.requestAccessibility,
            pressActionPrefix: ActionID.pressPrefix,
            toggleHideActionPrefix: ActionID.toggleHideAppPrefix,
            setTierActionPrefix: ActionID.setTierPrefix,
            togglePinFavoriteActionPrefix: ActionID.togglePinPrefix,
            moveFavoriteUpActionPrefix: ActionID.movePinUpPrefix,
            moveFavoriteDownActionPrefix: ActionID.movePinDownPrefix,
            autoFocusSearchToken: focusToken,
            displayMode: state.deckDisplayMode.declarativeMode,
            uninstalledCount: uninstalledCount,
            setDisplayModeActionPrefix: ActionID.setDisplayModePrefix,
            cleanupUninstalledActionID: ActionID.cleanupUninstalled,
            layout: resolvedLayout,
            controlCenterTileSize: controlCenterTileSize,
            openDropdownActionID: ActionID.openDropdown
        )

        return JadeDeclarativeViewSnapshot(
            title: "plugin.menubar.widget.title",
            subtitle: subtitle,
            iconName: "menuBarStars",
            nodes: [.menuBarDeck(id: "menubar.deck", model: deckModel)],
            revision: rev
        )
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        let actionID = event.actionID
        let feedback = await MainActor.run { self.activeContext?.services?.feedback }
        if actionID == ActionID.openDropdown {
            await MainActor.run {
                self.hostActions.openDropdown()
            }
            await feedback?.performHaptic(.alignment)
        } else if actionID == ActionID.scan {
            await performScan(refreshHost: false)
            await feedback?.performHaptic(.alignment)
        } else if actionID == ActionID.requestAccessibility {
            let trusted = scanner.isAccessibilityTrusted()
            if !trusted {
                await MainActor.run {
                    self.hostActions.openAccessibilitySettings()
                }
            } else {
                await performScan(refreshHost: false)
            }
        } else if actionID == ActionID.toggleReveal {
            await toggleTemporaryReveal(refreshHost: false)
            await feedback?.performHaptic(.confirmation)
        } else if actionID == ActionID.toggleHiding {
            let next = await MainActor.run { !self.persistedState.systemBarHidingEnabled }
            await setSystemBarHidingEnabled(next, refreshHost: false)
            await feedback?.performHaptic(.confirmation)
        } else if actionID == ActionID.clearHidden {
            await MainActor.run {
                self.cancelAllTemporaryAllows()
                self.persistedState.hiddenBundleIDs.removeAll()
                self.persistedState.alwaysHiddenBundleIDs.removeAll()
                self.revision += 1
            }
            await savePersistedState()
            await reconcileHidingEngine()
            await feedback?.performHaptic(.confirmation)
        } else if actionID.hasPrefix(ActionID.pressPrefix) {
            let itemID = String(actionID.dropFirst(ActionID.pressPrefix.count))
            _ = await triggerItem(id: itemID)
        } else if actionID.hasPrefix(ActionID.toggleHideAppPrefix) {
            let bundleID = String(actionID.dropFirst(ActionID.toggleHideAppPrefix.count))
            await toggleHideApp(bundleID: bundleID, refreshHost: false)
            await feedback?.performHaptic(.confirmation)
        } else if actionID.hasPrefix(ActionID.setTierPrefix) {
            let payload = String(actionID.dropFirst(ActionID.setTierPrefix.count))
            if let colon = payload.firstIndex(of: ":") {
                let tierRaw = String(payload[..<colon])
                let bundleID = String(payload[payload.index(after: colon)...])
                if let tier = MenuBarAppTier(rawValue: tierRaw) {
                    await setAppTier(tier, for: bundleID, refreshHost: false)
                    await feedback?.performHaptic(.confirmation)
                }
            }
        } else if actionID.hasPrefix(ActionID.togglePinPrefix) {
            let bundleID = String(actionID.dropFirst(ActionID.togglePinPrefix.count))
            await toggleFavoritePin(bundleID: bundleID, refreshHost: false)
            await feedback?.performHaptic(.alignment)
        } else if actionID.hasPrefix(ActionID.movePinUpPrefix) {
            let bundleID = String(actionID.dropFirst(ActionID.movePinUpPrefix.count))
            _ = await moveFavoritePin(bundleID: bundleID, delta: -1, refreshHost: false)
            await feedback?.performHaptic(.alignment)
        } else if actionID == ActionID.cleanupUninstalled {
            _ = await cleanupUninstalledApps(refreshHost: false)
            await feedback?.performHaptic(.confirmation)
        } else if actionID.hasPrefix(ActionID.setDisplayModePrefix) {
            let modeRaw = String(actionID.dropFirst(ActionID.setDisplayModePrefix.count))
            if let mode = MenuBarDeckDisplayMode(rawValue: modeRaw) {
                await setDeckDisplayMode(mode, refreshHost: false)
                await feedback?.performHaptic(.alignment)
            }
        } else if actionID.hasPrefix(ActionID.movePinDownPrefix) {
            let bundleID = String(actionID.dropFirst(ActionID.movePinDownPrefix.count))
            _ = await moveFavoritePin(bundleID: bundleID, delta: 1, refreshHost: false)
            await feedback?.performHaptic(.alignment)
        }

        return await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: .live,
            isCompartment: isCompartment,
            fieldValues: event.fieldValues
        )
    }

    // MARK: - Diagnostics (`DiagnosticContributing`)

    public func diagnosticMetrics() async -> [String: String] {
        let trusted = scanner.isAccessibilityTrusted()
        let majorVersion = macOSMajorVersionProvider()
        return await MainActor.run {
            [
                "macOSMajor": "\(majorVersion)",
                "accessibilityTrusted": trusted ? "true" : "false",
                "activeEngine": self.engineSnapshot.activeEngine.rawValue,
                "installEligibility": self.engineSnapshot.installEligibility.localizationKey,
                "assessmentAvailable": self.engineSnapshot.assessmentFrameworkAvailable ? "true" : "false",
                "nativeSwitchesAuthorized": self.nativeSwitchController.isAuthorized ? "true" : "false",
                "nativeSwitchManagedCount": "\(self.nativeSwitchController.managedBaseline.count)",
                "systemBarHidingEnabled": self.persistedState.systemBarHidingEnabled ? "true" : "false",
                "autoHideNewApps": self.persistedState.autoHideNewApps ? "true" : "false",
                "autoHidePolicy": self.persistedState.autoHidePolicy.rawValue,
                "discoveredCount": "\(self.discoveredItems.count)",
                "hiddenCount": "\(self.persistedState.hiddenBundleIDs.count)",
                "alwaysHiddenCount": "\(self.persistedState.alwaysHiddenBundleIDs.count)",
                "pinnedFavoritesCount": "\(self.persistedState.pinnedBundleIDs.count)",
                "autoRehidePolicy": self.persistedState.autoRehidePolicy.rawValue,
                "temporarilyRevealed": self.isTemporarilyRevealed ? "true" : "false",
                "displayEnvironment": self.displayEnvironment.rawValue,
                "wideDisplayPolicy": self.persistedState.wideDisplayPolicy.rawValue,
                "powerState": self.powerState.rawValue,
                "batteryRevealEnabled": self.persistedState.batteryRevealEnabled ? "true" : "false",
                "scenarioLinkageEnabled": self.persistedState.scenarioLinkageEnabled ? "true" : "false",
                "activeWorkspaceProfileID": self.activeWorkspaceProfileID ?? "none",
                "mistShieldPolicy": self.persistedState.mistShieldPolicy.rawValue,
                "mistShieldActive": self.isMistShieldEnabled ? "true" : "false",
                "deckDisplayMode": self.persistedState.deckDisplayMode.rawValue,
                "hoverRevealPopoverEnabled": self.persistedState.hoverRevealPopoverEnabled ? "true" : "false",
                "menuBarScrollRevealEnabled": self.persistedState.menuBarScrollRevealEnabled ? "true" : "false",
                "showSystemIndicatorsGuide": self.persistedState.showSystemIndicatorsGuide ? "true" : "false",
                "readOnlySystemIndicatorCount": "\(self.readOnlySystemIndicators.count)",
                "uninstalledPersistedCount": "\(self.uninstalledPersistedBundleIDs().count)",
            ]
        }
    }

    // MARK: - On-Demand App-Switch Auto-Rehide (`MB-P1-05`)

    /// Invoked by the on-demand `NSWorkspace.didActivateApplicationNotification` observer (or unit tests)
    /// when the user switches to another frontmost application while `autoRehidePolicy == .onAppSwitch`.
    public func handleFrontmostApplicationActivated(bundleID: String) async {
        guard !bundleID.isEmpty, bundleID != ownBundleID else { return }
        let shouldRehide = await MainActor.run { () -> Bool in
            guard self.persistedState.autoRehidePolicy == .onAppSwitch,
                  !self.temporarilyAllowedBundleIDs.isEmpty else {
                return false
            }
            // Do not re-hide immediately if the activated app is the one we just allowed.
            guard !self.temporarilyAllowedBundleIDs.contains(bundleID) else {
                return false
            }
            self.cancelAllTemporaryAllows()
            return true
        }
        guard shouldRehide else { return }
        await reconcileHidingEngine()
        await MainActor.run {
            self.hostActions.refreshIslandWidgets()
        }
    }

    // MARK: - Private Helpers

    @MainActor
    func cancelAllTemporaryAllows() {
        for task in temporaryAllowRehideTasks.values {
            task.cancel()
        }
        temporaryAllowRehideTasks.removeAll()
        temporarilyAllowedBundleIDs.removeAll()
        removeAppSwitchRehideObserver()
    }

    @MainActor
    func localizedAssessmentFailureMessage(for error: Error) -> String {
        if let assessmentError = error as? MenuBarAssessmentError {
            switch assessmentError {
            case .activationTimedOut:
                return hostActions.localize(
                    "plugin.menubar.error.activationTimedOut",
                    "Menu bar hiding timed out; switched to Drawer mode"
                )
            case .bridgeUnavailable:
                return hostActions.localize(
                    "plugin.menubar.error.bridgeUnavailable",
                    "Direct top-bar hiding is unavailable on this macOS build; switched to Drawer mode"
                )
            case .rejected:
                return hostActions.localize(
                    "plugin.menubar.error.rejected",
                    "macOS declined the menu bar hiding request; switched to Drawer mode"
                )
            }
        }
        return hostActions.localize(
            "plugin.menubar.error.generic",
            "Couldn't enable menu bar hiding; switched to Drawer mode"
        )
    }

    @MainActor
    func localizedNativeSwitchFailureMessage(for error: Error) -> String {
        if let nativeError = error as? MenuBarNativeSwitchError {
            switch nativeError {
            case .authorizationRequired, .invalidBookmark:
                return hostActions.localize(
                    "plugin.menubar.error.nativeSwitchAuthRequired",
                    "Control Center folder access needs re-authorization; switched to Drawer mode"
                )
            case .commandTimedOut:
                return hostActions.localize(
                    "plugin.menubar.error.nativeSwitchTimedOut",
                    "Native menu bar switch update timed out; switched to Drawer mode"
                )
            case .preferencesUnreadable, .trackedApplicationsMissing, .malformedTrackedApplicationsPayload, .commandFailed:
                return hostActions.localize(
                    "plugin.menubar.error.nativeSwitchFailed",
                    "Couldn't update native menu bar switches; switched to Drawer mode"
                )
            }
        }
        return hostActions.localize(
            "plugin.menubar.error.nativeSwitchFailed",
            "Couldn't update native menu bar switches; switched to Drawer mode"
        )
    }

    @MainActor
    func ensureAppSwitchRehideObserver() {
        guard observeWorkspaceNotifications, !observerTokens.hasAppSwitchRehideObserver else { return }
        let token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleID = app.bundleIdentifier,
                  !bundleID.isEmpty else {
                return
            }
            Task { [weak self] in
                await self?.handleFrontmostApplicationActivated(bundleID: bundleID)
            }
        }
        observerTokens.setAppSwitchRehideObserver(token)
    }

    @MainActor
    func removeAppSwitchRehideObserver() {
        observerTokens.removeAppSwitchRehideObserver()
    }

    @MainActor
    func scheduleTemporaryAllowRehide(for bundleID: String) {
        temporaryAllowRehideTasks.removeValue(forKey: bundleID)?.cancel()
        let policy = persistedState.autoRehidePolicy
        switch policy {
        case .manual:
            removeAppSwitchRehideObserver()
            return
        case .onAppSwitch:
            ensureAppSwitchRehideObserver()
        case .immediate, .after3Seconds, .after5Seconds, .after10Seconds:
            removeAppSwitchRehideObserver()
        }

        let effectiveDelay = triggerRehideDelayNanoseconds ?? policy.delayNanoseconds
        guard let delay = effectiveDelay else { return }
        temporaryAllowRehideTasks[bundleID] = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            guard !Task.isCancelled, let self else { return }
            let removed = await MainActor.run { () -> Bool in
                self.temporaryAllowRehideTasks[bundleID] = nil
                let wasRemoved = self.temporarilyAllowedBundleIDs.remove(bundleID) != nil
                if self.temporarilyAllowedBundleIDs.isEmpty {
                    self.removeAppSwitchRehideObserver()
                }
                return wasRemoved
            }
            guard removed else { return }
            await self.reconcileHidingEngine()
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    @MainActor
    func installClockBridgeIfNeeded() {
        guard clockBridge == nil else { return }
        clockBridge = MenuBarClockClickBridge(
            onSuspendRequested: { [weak self] in
                guard let self else { return }
                self.assessmentController.suspendForSystemControl()
                self.engineSnapshot = MenuBarEngineSnapshot(
                    activeEngine: .assessmentSuspended,
                    installEligibility: self.engineSnapshot.installEligibility,
                    assessmentFrameworkAvailable: self.engineSnapshot.assessmentFrameworkAvailable,
                    assessmentDetail: self.engineSnapshot.assessmentDetail,
                    isTemporarilyRevealed: self.isTemporarilyRevealed,
                    activeHiddenCount: self.engineSnapshot.activeHiddenCount,
                    lastFailureReason: self.lastFailureReason,
                    displayEnvironment: self.displayEnvironment,
                    powerState: self.powerState
                )
            },
            onResumeRequested: { [weak self] in
                guard let self else { return }
                let resumeResult = await self.assessmentController.resumeAfterSystemControl()
                if case .success = resumeResult {
                    self.engineSnapshot = MenuBarEngineSnapshot(
                        activeEngine: .assessmentMode,
                        installEligibility: self.engineSnapshot.installEligibility,
                        assessmentFrameworkAvailable: self.engineSnapshot.assessmentFrameworkAvailable,
                        assessmentDetail: self.engineSnapshot.assessmentDetail,
                        isTemporarilyRevealed: self.isTemporarilyRevealed,
                        activeHiddenCount: self.engineSnapshot.activeHiddenCount,
                        lastFailureReason: nil,
                        displayEnvironment: self.displayEnvironment,
                        powerState: self.powerState
                    )
                } else {
                    await self.reconcileHidingEngine()
                }
            }
        )
    }

    @MainActor
    func startTriggerMonitorIfNeeded() {
        guard triggerMonitor == nil else { return }
        let displayReader: @MainActor () -> MenuBarDisplayEnvironment = displayEnvironmentProvider
            ?? { MenuBarTriggerMonitor.readLiveDisplayEnvironment() }
        let powerReader: @MainActor () -> MenuBarPowerSourceState = powerStateProvider
            ?? { MenuBarTriggerMonitor.readLivePowerState() }
        let monitor = MenuBarTriggerMonitor(
            displayReader: displayReader,
            powerReader: powerReader,
            onDisplayEnvironmentChanged: { [weak self] environment in
                Task { [weak self] in
                    await self?.handleDisplayEnvironmentChanged(environment)
                }
            },
            onPowerStateChanged: { [weak self] nextPower in
                Task { [weak self] in
                    await self?.handlePowerStateChanged(nextPower)
                }
            }
        )
        monitor.start()
        displayEnvironment = monitor.currentDisplayEnvironment
        powerState = monitor.currentPowerState
        triggerMonitor = monitor
    }

    @MainActor
    func startKernelEventBusListener(context: PluginContext) {
        eventBusTask?.cancel()
        eventBusTask = nil
        guard let bus = context.services?.eventBus else { return }
        eventBusTask = Task { [weak self] in
            for await event in bus.events() {
                guard !Task.isCancelled, let self else { break }
                switch event {
                case .mistShieldChanged(let enabled):
                    await self.handleMistShieldChanged(enabled)
                case .workspaceProfileChanged(let profileID):
                    await self.handleWorkspaceProfileChanged(profileID)
                default:
                    break
                }
            }
        }
    }

    @MainActor
    func registerWorkspaceObservers() {
        guard !observerTokens.hasWorkspaceObservers else { return }
        let center = NSWorkspace.shared.notificationCenter
        let launchObserver = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleID = app.bundleIdentifier,
                  !bundleID.isEmpty else {
                return
            }
            let appName = app.localizedName ?? bundleID
            Task { [weak self] in
                await self?.handleApplicationLaunched(bundleID: bundleID, appName: appName)
            }
        }
        let terminateObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { [weak self] in
                await self?.reconcileHidingEngine()
            }
        }
        observerTokens.setWorkspaceObservers([launchObserver, terminateObserver])

        if !observerTokens.hasAccessibilityObserver {
            let token = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.accessibility.api"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.accessibilityRefreshTask?.cancel()
                    self.accessibilityRefreshTask = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled else { return }
                        await self?.refreshAfterPermissionChange()
                    }
                }
            }
            observerTokens.setAccessibilityObserver(token)
        }
    }

    @MainActor
    func removeWorkspaceObservers() {
        observerTokens.removeWorkspaceAndAccessibilityObservers()
    }

    @MainActor
    @discardableResult
    func pruneNonManageablePersistedEntries() -> Bool {
        let beforeHidden = persistedState.hiddenBundleIDs.count
        let beforeAlwaysHidden = persistedState.alwaysHiddenBundleIDs.count
        let beforePinnedVisible = persistedState.pinnedVisibleBundleIDs.count
        let beforeKnown = persistedState.knownBundleIDs.count
        let beforeNames = persistedState.knownAppNames.count
        let beforePinned = persistedState.pinnedBundleIDs.count
        let beforeOrder = persistedState.pinnedOrder
        let beforeWideHidden = persistedState.wideDisplayHiddenBundleIDs.count
        let beforeMistHidden = persistedState.mistShieldHiddenBundleIDs.count
        let beforeBatteryVisible = persistedState.batteryVisibleBundleIDs.count
        let beforeScenarioBindings = persistedState.scenarioBindings

        persistedState.hiddenBundleIDs = persistedState.hiddenBundleIDs.filter { isManageableBundleID($0) }
        persistedState.alwaysHiddenBundleIDs = persistedState.alwaysHiddenBundleIDs.filter { isManageableBundleID($0) }
        persistedState.pinnedVisibleBundleIDs = persistedState.pinnedVisibleBundleIDs.filter { isManageableBundleID($0) }
        persistedState.knownBundleIDs = persistedState.knownBundleIDs.filter { isManageableBundleID($0) }
        persistedState.knownAppNames = persistedState.knownAppNames.filter { isManageableBundleID($0.key) }
        persistedState.pinnedBundleIDs = persistedState.pinnedBundleIDs.filter { isManageableBundleID($0) }
        persistedState.pinnedOrder = MenuBarPersistedState.normalizedPinnedOrder(
            persistedState.pinnedOrder,
            pinnedSet: persistedState.pinnedBundleIDs
        )
        persistedState.wideDisplayHiddenBundleIDs = persistedState.wideDisplayHiddenBundleIDs.filter {
            isManageableBundleID($0)
        }
        persistedState.mistShieldHiddenBundleIDs = persistedState.mistShieldHiddenBundleIDs.filter {
            isManageableBundleID($0)
        }
        persistedState.batteryVisibleBundleIDs = persistedState.batteryVisibleBundleIDs.filter {
            isManageableBundleID($0)
        }
        persistedState.scenarioBindings = persistedState.scenarioBindings.mapValues { binding in
            MenuBarScenarioProfileBinding(
                mode: binding.mode,
                customHiddenBundleIDs: binding.customHiddenBundleIDs.filter { isManageableBundleID($0) }
            )
        }

        return persistedState.hiddenBundleIDs.count != beforeHidden
            || persistedState.alwaysHiddenBundleIDs.count != beforeAlwaysHidden
            || persistedState.pinnedVisibleBundleIDs.count != beforePinnedVisible
            || persistedState.knownBundleIDs.count != beforeKnown
            || persistedState.knownAppNames.count != beforeNames
            || persistedState.pinnedBundleIDs.count != beforePinned
            || persistedState.pinnedOrder != beforeOrder
            || persistedState.wideDisplayHiddenBundleIDs.count != beforeWideHidden
            || persistedState.mistShieldHiddenBundleIDs.count != beforeMistHidden
            || persistedState.batteryVisibleBundleIDs.count != beforeBatteryVisible
            || persistedState.scenarioBindings != beforeScenarioBindings
    }

    func loadPersistedState() async {
        guard let dir = await MainActor.run(body: { self.dataDirectory }),
              let raw = try? await dir.readFile(relativePath: Self.storageFilename),
              let decoded = try? JSONDecoder().decode(MenuBarPersistedState.self, from: raw) else {
            return
        }
        let pruned = await MainActor.run { () -> Bool in
            self.persistedState = decoded
            self.persistedState.nativeSwitchOriginalAllowedByBundleID = self.persistedState.nativeSwitchOriginalAllowedByBundleID.filter {
                self.isManageableBundleID($0.key)
            }
            self.nativeSwitchController.seedBaseline(self.persistedState.nativeSwitchOriginalAllowedByBundleID)
            return self.pruneNonManageablePersistedEntries()
        }
        if pruned {
            await savePersistedState()
        }
    }

    func loadNativeSwitchBookmark() async {
        guard let dir = await MainActor.run(body: { self.dataDirectory }),
              let bookmarkData = try? await dir.readFile(relativePath: Self.nativeSwitchBookmarkFilename),
              !bookmarkData.isEmpty else {
            return
        }
        let result = await MainActor.run {
            self.nativeSwitchController.installBookmark(bookmarkData)
        }
        switch result {
        case .success(let refreshedBookmark):
            if let refreshedBookmark {
                try? await dir.writeFile(refreshedBookmark, relativePath: Self.nativeSwitchBookmarkFilename)
            }
        case .failure(let error):
            Self.logger.warning("Stored Control Center bookmark could not be restored: \(LogRedactor.redact(error.localizedDescription), privacy: .public)")
        }
    }

    func savePersistedState() async {
        let (dir, snapshot) = await MainActor.run { (self.dataDirectory, self.persistedState) }
        guard let dir, let data = try? JSONEncoder().encode(snapshot) else { return }
        do {
            try await dir.writeFile(data, relativePath: Self.storageFilename)
        } catch {
            Self.logger.error("Failed to persist menu bar state: \(LogRedactor.redact(error.localizedDescription), privacy: .public)")
        }
    }

    func syncSettingsFromStore(context: PluginContext) async {
        guard let settings = context.services?.settings else { return }
        let hideEnabled = await settings.value(forKey: SettingKey.systemBarHidingEnabled)?.boolValue
        let autoHide = await settings.value(forKey: SettingKey.autoHideNewApps)?.boolValue
        let autoHidePolicyRaw = await settings.value(forKey: SettingKey.autoHidePolicy)?.stringValue
        let prefRaw = await settings.value(forKey: SettingKey.enginePreference)?.stringValue
        let rehideRaw = await settings.value(forKey: SettingKey.autoRehidePolicy)?.stringValue
        let wideRaw = await settings.value(forKey: SettingKey.wideDisplayPolicy)?.stringValue
        let scenarioLinkage = await settings.value(forKey: SettingKey.scenarioLinkageEnabled)?.boolValue
        let mistRaw = await settings.value(forKey: SettingKey.mistShieldPolicy)?.stringValue
        let batteryReveal = await settings.value(forKey: SettingKey.batteryRevealEnabled)?.boolValue
        let hoverReveal = await settings.value(forKey: SettingKey.hoverRevealPopoverEnabled)?.boolValue
        let scrollReveal = await settings.value(forKey: SettingKey.menuBarScrollRevealEnabled)?.boolValue
        let showSystemGuide = await settings.value(forKey: SettingKey.showSystemIndicatorsGuide)?.boolValue
        await MainActor.run {
            if let hideEnabled { self.persistedState.systemBarHidingEnabled = hideEnabled }
            if let autoHidePolicyRaw, let policy = MenuBarAutoHidePolicy(rawValue: autoHidePolicyRaw) {
                self.persistedState.autoHidePolicy = policy
                self.persistedState.autoHideNewApps = (policy != .off)
            } else if let autoHide {
                self.persistedState.autoHideNewApps = autoHide
                self.persistedState.autoHidePolicy = autoHide ? .always : .off
            }
            if let prefRaw, let pref = MenuBarEnginePreference(rawValue: prefRaw) {
                self.persistedState.enginePreference = pref
            }
            if let rehideRaw, let policy = MenuBarAutoRehidePolicy(rawValue: rehideRaw) {
                self.persistedState.autoRehidePolicy = policy
            }
            if let wideRaw, let policy = MenuBarWideDisplayPolicy(rawValue: wideRaw) {
                self.persistedState.wideDisplayPolicy = policy
            }
            if let scenarioLinkage {
                self.persistedState.scenarioLinkageEnabled = scenarioLinkage
            }
            if let mistRaw, let policy = MenuBarMistShieldPolicy(rawValue: mistRaw) {
                self.persistedState.mistShieldPolicy = policy
            }
            if let batteryReveal {
                self.persistedState.batteryRevealEnabled = batteryReveal
            }
            if let hoverReveal {
                self.persistedState.hoverRevealPopoverEnabled = hoverReveal
            }
            if let scrollReveal {
                self.persistedState.menuBarScrollRevealEnabled = scrollReveal
            }
            if let showSystemGuide {
                self.persistedState.showSystemIndicatorsGuide = showSystemGuide
            }
        }
    }
}
