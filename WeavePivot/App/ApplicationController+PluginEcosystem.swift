import AppKit
import Foundation
import UniformTypeIdentifiers

// MARK: - Unified Plugin Ecosystem Coordination (`ADR-016`, `ADR-022`)

extension ApplicationController {
    /// Canonical single source of truth for all 8 built-in WeavePivot plugins.
    static let builtInPluginIDs: [String] = [
        DeskPlugin.pluginID,
        ClipboardPlugin.pluginID,
        CapturePlugin.pluginID,
        FlowPlugin.pluginID,
        ArchiveConvertPlugin.pluginID,
        QuickNotePlugin.pluginID,
        CalendarPlugin.pluginID,
        MediaControlPlugin.pluginID
    ]

    static let builtInOptionalPluginIDs: [String] = builtInPluginIDs.filter { $0 != DeskPlugin.pluginID }

    /// Resolves a localization key using the plugin's isolated `PluginLocalizer` table first, falling back to host strings.
    func localizedPluginText(_ key: String, pluginID: String? = nil) -> String {
        let langCode: String = switch state.language {
        case .zhHans: "zh-Hans"
        case .en: "en"
        case .system:
            Locale.preferredLanguages.first?.hasPrefix("zh") == true ? "zh-Hans" : "en"
        }
        return pluginLocalizer.resolve(
            key: key,
            pluginID: pluginID,
            languageCode: langCode,
            hostFallback: { self.text($0) }
        )
    }

    /// Configures `PluginRegistry` governance, `PluginContextServices` broker factory, `PluginSettingsStore`
    /// change notifications, `PluginDeepLinkRouter`, and `WorkflowOrchestrator` dynamic step executor.
    func configurePluginEcosystem(safeMode: Bool) {
        isSafeModeActive = safeMode
        customWorkspaceProfiles = settingsStore.current.customWorkspaceProfiles
        activeCustomProfileID = settingsStore.current.activeCustomProfileID
        WeaveAppIntentsBridge.controller = self

        pluginSettingsStore.setExternalChangeHandler { [weak self] change in
            guard let self else { return }
            Task {
                await self.pluginRegistry.notifySettingChanged(
                    pluginID: change.pluginID,
                    key: change.key,
                    value: change.value
                )
            }
        }

        workflowOrchestrator.pluginStepExecutor = { [weak self] pluginID, stepID, inputs, params in
            guard let self else {
                throw WorkflowExecutionError.pluginStepUnavailable(pluginID: pluginID, stepID: stepID)
            }
            return try await self.pluginRegistry.executeFlowStep(
                pluginID: pluginID,
                stepID: stepID,
                inputs: inputs,
                parameters: params
            )
        }

        let persistedFailures = settingsStore.current.pluginFailureRecords
        let persistedNetworkAuths = settingsStore.current.pluginNetworkAuthorizations
        let settingsStoreRef = pluginSettingsStore
        let dataStoreRef = pluginDataStore
        let secretStoreRef = pluginSecretStore
        let networkGatewayRef = pluginNetworkGateway
        let catalogStoreRef = pluginCatalogStore
        let taskEngineRef = taskEngine
        let eventBusRef = kernelEventBus
        let initialMistEnabled = clipboardStore.mistEnabled
        pluginEcosystemConfiguration = Task { @MainActor [weak self] in
            guard let self else { return }
            await networkGatewayRef.configure(authorizations: persistedNetworkAuths)
            await networkGatewayRef.setSafeModeActive(safeMode)
            await networkGatewayRef.setMistShieldActive(initialMistEnabled)
            await catalogStoreRef.loadPersisted()
            await self.refreshVerifiedPluginCatalogs()
            await self.pluginRegistry.setSafeMode(safeMode)
            await self.pluginRegistry.setEventBus(eventBusRef)
            await self.pluginRegistry.setLocalizer(self.pluginLocalizer)
            await self.pluginRegistry.loadFailureRecords(persistedFailures)
            await self.pluginRegistry.setServicesFactory { [weak self] manifest, granted, optional in
                guard let self else { return PluginContextServices() }
                return self.makePluginServices(
                    manifest: manifest,
                    granted: granted,
                    optional: optional,
                    settingsStore: settingsStoreRef,
                    dataStore: dataStoreRef,
                    secretStore: secretStoreRef,
                    networkGateway: networkGatewayRef,
                    taskEngine: taskEngineRef,
                    eventBus: eventBusRef
                )
            }
            await self.pluginRegistry.setFailureRecordsObserver { [weak self] updated in
                Task { @MainActor [weak self] in
                    guard let self, !self.automated else { return }
                    let needsMenuRefresh = self.pinnedMenuBarPluginIDs.contains { id in
                        updated[id]?.isQuarantined == true
                    }
                    _ = try? self.settingsStore.update { prefs in
                        prefs.pluginFailureRecords = updated
                    }
                    if needsMenuRefresh {
                        await self.refreshPluginRegistryState()
                    }
                }
            }
            await self.deepLinkRouter.setMistShieldProvider { [weak self] in
                await MainActor.run { self?.clipboardStore.mistEnabled ?? false }
            }
            await self.deepLinkRouter.setKernelRouteHandler { [weak self] route in
                await self?.handleKernelDeepLinkRoute(route) ?? PluginDeepLinkResponse(succeeded: false)
            }
        }
    }

    /// Synchronizes all dynamic plugin contribution caches onto Host UI, Flow, Desk, Toolbox, Weft, Island, and Menus.
    func syncDynamicPluginContributions() async {
        if isPluginEnabled(FlowPlugin.pluginID) {
            await flowPlugin.refreshMenuBarSnapshot()
        }
        let hubTabs = await pluginRegistry.activeDeclarativeHubTabs()
        let tools = await pluginRegistry.activeToolboxTools()
        let menuItems = await pluginRegistry.activeMenuBarItems()
        let policies = await pluginRegistry.activeClipboardPolicyContributions()
        let flowSteps = await pluginRegistry.activeExecutableFlowSteps()
        let externalInstalled = await externalPluginManager.installedPlugins()

        var allDeskActions: [(pluginID: String, descriptor: DeskContextActionDescriptor)] = []
        for kind in AssetKind.allCases {
            let matching = await pluginRegistry.activeDeskContextActionsWithOwner(for: kind.primaryUTType)
            for item in matching where !allDeskActions.contains(where: { $0.pluginID == item.pluginID && $0.descriptor.id == item.descriptor.id }) {
                allDeskActions.append(item)
            }
        }

        var allTransforms: [PluginAssetTransformDescriptor] = []
        for kind in AssetKind.allCases {
            let matching = await pluginRegistry.activeAssetTransforms(for: kind)
            for item in matching where !allTransforms.contains(where: { $0.pluginID == item.pluginID && $0.id == item.id }) {
                allTransforms.append(item)
            }
        }

        activeDeclarativeHubTabs = hubTabs
        activeToolboxTools = tools
        activeMenuBarItems = menuItems
        activeClipboardPolicies = policies
        activeDeskContextCache = allDeskActions
        activeAssetTransformCache = allTransforms
        installedExternalPlugins = externalInstalled
        // CapturePlugin's 4 steps, FlowPlugin's 3 presets, and `archive.imageConvert` already have dedicated
        // native editors in `WorkflowStepTemplate.builtInTemplates`; expose genuinely new composable plugin steps
        // (such as Toolbox's 6 pipeline steps and all external plugins) in Flow Studio's `+ Add Step` picker.
        let nativeCoveredStepIDs: Set<String> = ["archive.imageConvert"]
        let nativeCoveredPluginIDs: Set<String> = [CapturePlugin.pluginID, FlowPlugin.pluginID]
        workflowOrchestrator.availablePluginSteps = flowSteps.compactMap { entry in
            if nativeCoveredPluginIDs.contains(entry.pluginID) || nativeCoveredStepIDs.contains(entry.descriptor.id) {
                return nil
            }
            return RegisteredPluginFlowStep(pluginID: entry.pluginID, descriptor: entry.descriptor)
        }

        if let currentDynamic = selectedDynamicPluginTabID,
           !hubTabs.contains(where: { $0.pluginID == currentDynamic }) {
            selectedDynamicPluginTabID = nil
        }

        syncClipboardPluginPolicies()
        syncIslandDropFlows()
        await refreshContextSuggestions()
        await syncIslandWorkflowAndPluginCommands()
        await refreshPinnedPluginMenus()
        menus.relabel()
    }

    func syncClipboardPluginPolicies() {
        var mergedExcluded = currentUserSettings.excludedClipboardBundleIDs
        var mergedPatterns = currentUserSettings.customSensitiveRegexPatterns
        for policy in activeClipboardPolicies {
            mergedExcluded.formUnion(policy.excludedBundleIDs)
            for pattern in policy.sensitiveRegexPatterns where !mergedPatterns.contains(pattern) {
                mergedPatterns.append(pattern)
            }
        }
        clipboardStore.broker.excludedBundleIDs = mergedExcluded
        clipboardStore.broker.sensitiveFilter = SensitiveContentFilter(
            isEnabled: currentUserSettings.sensitiveRegexFilterEnabled,
            customPatterns: mergedPatterns
        )
    }

    func refreshContextSuggestions() async {
        let mist = clipboardStore.mistEnabled
        let latestText = mist ? nil : clipboardStore.items.first?.readableText
        let deskCtx = PluginSuggestionContext(
            surface: .desk,
            assets: Array(deskStore.items.prefix(12)),
            latestClipboardText: latestText,
            mistEnabled: mist
        )
        let toolboxCtx = PluginSuggestionContext(
            surface: .toolbox,
            assets: Array(deskStore.items.prefix(12)),
            latestClipboardText: latestText,
            mistEnabled: mist
        )
        deskPluginSuggestions = await pluginRegistry.evaluateContextSuggestions(for: deskCtx)
        toolboxPluginSuggestions = await pluginRegistry.evaluateContextSuggestions(for: toolboxCtx)
    }

    func syncIslandWorkflowAndPluginCommands() async {
        var items: [IslandSearchItem] = []
        if isPluginEnabled(FlowPlugin.pluginID) {
            items.append(contentsOf: workflowOrchestrator.workflows.map { wf in
                IslandSearchItem(
                    id: "flow.workflow.\(wf.id.uuidString)",
                    group: .command,
                    title: wf.name,
                    body: "weave flow studio workflow",
                    kindLabel: "Flow"
                )
            })
        }
        let pluginCmds = await pluginRegistry.activeQuickCommandsWithOwner()
        let builtInIDs = Set(Self.builtInPluginIDs)
        for (pid, cmd) in pluginCmds where !builtInIDs.contains(pid) {
            items.append(
                IslandSearchItem(
                    id: "plugin.cmd.\(pid)::\(cmd.id)",
                    group: .command,
                    title: localizedPluginText(cmd.titleKey, pluginID: pid),
                    body: "\(pid) \(cmd.id)",
                    kindLabel: "Plugin"
                )
            )
        }
        islandHost.registerPluginCommands(items)
    }

    // MARK: - Desk, Toolbox, Weft, Search, MenuBar & Declarative Hub Dispatch

    func deskContextActions(for asset: WeaveAsset) -> [(pluginID: String, descriptor: DeskContextActionDescriptor)] {
        let type = asset.kind.primaryUTType
        return activeDeskContextCache.filter { $0.descriptor.supports(type) }
    }

    func executeDeskPluginContextAction(pluginID: String, actionID: String, assets: [WeaveAsset]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            try? await self.pluginRegistry.executeDeskContextAction(pluginID: pluginID, actionID: actionID, assets: assets)
            await self.deskStore.reload()
            self.syncIslandShelf()
            self.syncWeftAssets()
        }
    }

    func executePluginContextSuggestion(_ suggestion: PluginContextSuggestion) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            try? await self.pluginRegistry.executeContextSuggestion(suggestion)
            await self.refreshContextSuggestions()
        }
    }

    func pluginTransforms(for asset: WeaveAsset) -> [PluginAssetTransformDescriptor] {
        activeAssetTransformCache.filter { $0.matches(kind: asset.kind) }
    }

    func applyPluginTransform(pluginID: String, transformID: String, asset: WeaveAsset) async -> String? {
        guard let output = try? await pluginRegistry.applyAssetTransform(
            pluginID: pluginID,
            transformID: transformID,
            asset: asset
        ) else {
            return nil
        }
        switch output {
        case .text(let transformed):
            writeSuppressedTextToPasteboard(transformed)
            return transformed
        case .asset(let created):
            _ = try? await clipboardStore.deskRepository.upsert(created)
            await deskStore.reload()
            syncIslandShelf()
            syncWeftAssets()
            return created.readableText ?? created.defaultDisplayTitle
        }
    }

    func updateWorkspacePluginSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        workspacePluginSearchQuery = trimmed
        workspacePluginSearchGeneration &+= 1
        let request = WorkspaceSearchRequest(
            generation: workspacePluginSearchGeneration,
            query: trimmed
        )
        guard !trimmed.isEmpty, !clipboardStore.mistEnabled else {
            workspacePluginSearchResults = []
            return
        }
        let excludedSelfPluginID: String? = if selectedDynamicPluginTabID != nil {
            nil
        } else {
            switch selectedHubTab {
            case .desk: DeskPlugin.pluginID
            case .flow: FlowPlugin.pluginID
            case .clipboard: ClipboardPlugin.pluginID
            case .captures: CapturePlugin.pluginID
            case .toolbox: ArchiveConvertPlugin.pluginID
            case .settings: nil
            }
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard request.canPublish(
                currentGeneration: self.workspacePluginSearchGeneration,
                currentQuery: self.workspacePluginSearchQuery,
                mistEnabled: self.clipboardStore.mistEnabled
            ) else { return }
            let hits = await self.pluginRegistry.searchWorkspace(query: request.query, mistEnabled: false)
            guard request.canPublish(
                currentGeneration: self.workspacePluginSearchGeneration,
                currentQuery: self.workspacePluginSearchQuery,
                mistEnabled: self.clipboardStore.mistEnabled
            ) else { return }
            if let excludedSelfPluginID {
                self.workspacePluginSearchResults = hits.filter { $0.pluginID != excludedSelfPluginID }
            } else {
                self.workspacePluginSearchResults = hits
            }
        }
    }

    func invalidateWorkspacePluginSearch() {
        workspacePluginSearchGeneration &+= 1
        workspacePluginSearchResults = []
    }

    func openPluginSearchResult(_ result: PluginSearchResult) {
        invalidateWorkspacePluginSearch()
        Task { @MainActor [weak self] in
            await self?.pluginRegistry.openSearchResult(result)
        }
    }

    func renderDeclarativeHubView(pluginID: String, searchQuery: String) async -> JadeDeclarativeViewSnapshot? {
        await pluginRegistry.renderDeclarativeHubView(pluginID: pluginID, searchQuery: searchQuery, fieldValues: [:])
    }

    func handleDeclarativeHubAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        await pluginRegistry.handleDeclarativeHubAction(event)
    }

    func renderToolboxPluginTool(
        pluginID: String,
        toolID: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot? {
        await pluginRegistry.renderToolboxTool(pluginID: pluginID, toolID: toolID, fieldValues: fieldValues)
    }

    func handleToolboxPluginAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        await pluginRegistry.handleToolboxAction(event)
    }

    // MARK: - Plugin menu bar pins

    func canPinPluginToMenuBar(_ pluginID: String) -> Bool {
        guard !isSafeModeActive, isPluginEnabled(pluginID), !uninstallingPluginIDs.contains(pluginID) else { return false }
        return pluginSnapshots.contains {
            $0.id == pluginID && $0.supportsMenuBarPin && !$0.state.isQuarantined
        }
    }

    func isPluginPinnedToMenuBar(_ pluginID: String) -> Bool {
        pinnedMenuBarPluginIDs.contains(pluginID)
    }

    @discardableResult
    func setPluginPinnedToMenuBar(_ pinned: Bool, pluginID: String) async -> Bool {
        guard !pinned || canPinPluginToMenuBar(pluginID) else { return false }
        do {
            let prefs = try settingsStore.setMenuBarPluginPinned(pinned, pluginID: pluginID)
            pinnedMenuBarPluginIDs = prefs.pinnedMenuBarPluginIDs
        } catch {
            if !automated {
                let message = text("settings.plugin.menuBarPin.saveFailed")
                JadeToastPresenter.shared.show(message, tone: .error)
                _ = voiceOverAnnouncer.announce(message)
            }
            return false
        }
        menus.syncPinnedPluginStatusItems()
        await refreshPinnedPluginMenus()
        return true
    }

    var visiblePinnedPluginMenus: [PinnedPluginMenu] {
        guard !isSafeModeActive, !clipboardStore.mistEnabled else { return [] }
        return pinnedPluginMenus.filter {
            let id = $0.manifest.id
            return pinnedMenuBarPluginIDs.contains(id) && isPluginEnabled(id)
        }
    }

    func refreshPinnedPluginMenus() async {
        pinnedMenuRefreshGeneration &+= 1
        let generation = pinnedMenuRefreshGeneration
        let ids = pinnedMenuBarPluginIDs
        let menusToShow = ids.isEmpty ? [] : await pluginRegistry.pinnedMenuBarMenus(pluginIDs: ids)
        guard generation == pinnedMenuRefreshGeneration else { return }
        pinnedPluginMenus = menusToShow
        menus.syncPinnedPluginStatusItems()
    }

    @objc func triggerPinnedPluginMenuBarItem(_ sender: NSMenuItem) {
        guard !automated, let selection = sender.representedObject as? PinnedPluginMenuSelection else { return }
        Task { @MainActor [weak self] in
            await self?.executePinnedPluginMenuBarItem(selection)
        }
    }

    func executePinnedPluginMenuBarItem(_ selection: PinnedPluginMenuSelection) async {
        guard isCurrentPinnedMenuSelection(selection), let itemID = selection.itemID else { return }
        let mistState = pluginMistStateBox
        do {
            try await pluginRegistry.executePinnedMenuBarItem(
                pluginID: selection.pluginID,
                itemID: itemID,
                registrationID: selection.registrationID,
                canExecute: { selection.access.isValid && !mistState.isEnabled }
            )
        } catch {
            if !automated, selection.access.isValid, !mistState.isEnabled {
                let message = text("menu.plugin.commandFailed")
                JadeToastPresenter.shared.show(message, tone: .error)
                _ = voiceOverAnnouncer.announce(message)
            }
        }
        await refreshPluginRegistryState()
    }

    @objc func openPinnedPluginSettings(_ sender: NSMenuItem) {
        guard !automated, let selection = sender.representedObject as? PinnedPluginMenuSelection,
              isCurrentPinnedMenuSelection(selection), pluginSettingsDescriptor(for: selection.pluginID) != nil else { return }
        selectedDynamicPluginTabID = nil
        requestedSettingsDestination = .plugin(id: selection.pluginID)
        selectedHubTab = .settings
        apply(.openHub)
    }

    @objc func unpinPluginFromMenuBar(_ sender: NSMenuItem) {
        guard !automated, let selection = sender.representedObject as? PinnedPluginMenuSelection else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isCurrentPinnedMenuSelection(selection) else { return }
            await self.setPluginPinnedToMenuBar(false, pluginID: selection.pluginID)
        }
    }

    private func isCurrentPinnedMenuSelection(_ selection: PinnedPluginMenuSelection) -> Bool {
        selection.access.isValid && visiblePinnedPluginMenus.contains {
            $0.manifest.id == selection.pluginID && $0.registrationID == selection.registrationID
        }
    }

    @objc func triggerPluginMenuBarItem(_ sender: NSMenuItem) {
        guard !automated,
              let pair = sender.representedObject as? [String],
              pair.count == 2 else { return }
        let pluginID = pair[0]
        let itemID = pair[1]
        Task { @MainActor [weak self] in
            guard let self, self.isPluginEnabled(pluginID) else { return }
            let mistState = self.pluginMistStateBox
            try? await self.pluginRegistry.executeMenuBarItem(
                pluginID: pluginID,
                itemID: itemID,
                canExecute: { !mistState.isEnabled }
            )
            await self.syncDynamicPluginContributions()
        }
    }

    // MARK: - Quarantine, External `.weaveplugin` Install/Uninstall & Custom Profiles

    func clearPluginQuarantineAndReenable(pluginID: String) async {
        disabledPluginIDs.remove(pluginID)
        _ = try? settingsStore.update { prefs in
            prefs.disabledPluginIDs = disabledPluginIDs
            prefs.pluginFailureRecords.removeValue(forKey: pluginID)
        }
        try? await pluginRegistry.clearQuarantineAndActivate(id: pluginID)
        await refreshPluginRegistryState()
    }

    func reviewExternalPluginBundle(at url: URL) async -> ExternalPluginInstallReview {
        await externalPluginManager.reviewBundle(at: url)
    }

    func installExternalPluginBundle(at url: URL, approvedCapabilities: Bool) async throws -> InstalledExternalPluginRecord {
        let record = try await externalPluginManager.installBundle(
            at: url,
            approvedCapabilities: approvedCapabilities,
            activateImmediately: !isSafeModeActive,
            disabledPluginIDs: disabledPluginIDs
        )
        await refreshPluginRegistryState()
        return record
    }

    func uninstallExternalPlugin(pluginID: String) async throws {
        guard uninstallingPluginIDs.insert(pluginID).inserted else { return }
        defer { uninstallingPluginIDs.remove(pluginID) }
        let wasPinned = isPluginPinnedToMenuBar(pluginID)
        if wasPinned {
            let prefs = try settingsStore.setMenuBarPluginPinned(false, pluginID: pluginID)
            pinnedMenuBarPluginIDs = prefs.pinnedMenuBarPluginIDs
            menus.syncPinnedPluginStatusItems()
        }
        do {
            try await externalPluginManager.uninstallPlugin(id: pluginID)
        } catch {
            if wasPinned {
                do {
                    let prefs = try settingsStore.setMenuBarPluginPinned(true, pluginID: pluginID)
                    pinnedMenuBarPluginIDs = prefs.pinnedMenuBarPluginIDs
                } catch let restoreError {
                    await refreshPluginRegistryState()
                    throw restoreError
                }
            }
            await refreshPluginRegistryState()
            throw error
        }
        disabledPluginIDs.remove(pluginID)
        _ = try? settingsStore.update { prefs in
            prefs.disabledPluginIDs = disabledPluginIDs
            prefs.pluginFailureRecords.removeValue(forKey: pluginID)
            prefs.pluginNetworkAuthorizations.removeValue(forKey: pluginID)
        }
        pluginNetworkRevision &+= 1
        pluginSecretRevision &+= 1
        await refreshPluginRegistryState()
    }

    @discardableResult
    func saveCurrentAsCustomWorkspaceProfile(
        name: String,
        islandScenario: IslandScenarioPreset? = nil,
        hidesIslandInScreenCapture: Bool? = nil
    ) -> CustomWorkspaceProfile? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let profile = CustomWorkspaceProfile(
            name: String(trimmed.prefix(40)),
            disabledPluginIDs: disabledPluginIDs,
            enablesMistShield: clipboardStore.mistEnabled,
            islandScenario: islandScenario,
            hidesIslandInScreenCapture: hidesIslandInScreenCapture
        )
        customWorkspaceProfiles.append(profile)
        activeCustomProfileID = profile.id
        activeWorkspaceProfile = nil
        let profilesCopy = customWorkspaceProfiles
        let activeID = profile.id
        _ = try? settingsStore.update { prefs in
            prefs.customWorkspaceProfiles = profilesCopy
            prefs.activeCustomProfileID = activeID
            prefs.activeProfile = nil
        }
        return profile
    }

    func applyCustomWorkspaceProfile(_ profile: CustomWorkspaceProfile) async {
        activeWorkspaceProfile = nil
        activeCustomProfileID = profile.id
        disabledPluginIDs = profile.disabledPluginIDs
        _ = try? settingsStore.update { prefs in
            prefs.activeProfile = nil
            prefs.activeCustomProfileID = profile.id
            prefs.disabledPluginIDs = profile.disabledPluginIDs
        }
        applyIslandLinkageForProfile(
            scenario: profile.islandScenario,
            hidesInCapture: profile.hidesIslandInScreenCapture
        )
        setMistEnabled(profile.enablesMistShield)
        await reconcileAllOptionalPlugins()
        await kernelEventBus.publish(.workspaceProfileChanged(profileID: profile.id.uuidString))
    }

    func deleteCustomWorkspaceProfile(id: UUID) {
        customWorkspaceProfiles.removeAll { $0.id == id }
        if activeCustomProfileID == id {
            activeCustomProfileID = nil
        }
        let copy = customWorkspaceProfiles
        let activeID = activeCustomProfileID
        _ = try? settingsStore.update { prefs in
            prefs.customWorkspaceProfiles = copy
            prefs.activeCustomProfileID = activeID
        }
    }

    func reconcileAllOptionalPlugins() async {
        menus.syncPinnedPluginStatusItems()
        let snapshots = await pluginRegistry.snapshots()
        for snap in snapshots where snap.manifest.canDisable {
            let shouldEnable = !disabledPluginIDs.contains(snap.id)
            if shouldEnable {
                if !snap.state.isActive && !snap.state.isQuarantined {
                    try? await pluginRegistry.activate(id: snap.id)
                }
            } else if snap.state.isActive || snap.state == .registered {
                try? await pluginRegistry.deactivate(id: snap.id, markDisabled: true)
            }
        }
        await refreshPluginRegistryState()
    }

    // MARK: - Deep Link & Task Feedback Helpers

    @discardableResult
    func handleDeepLinkURL(_ url: URL) async -> PluginDeepLinkResponse {
        do {
            return try await deepLinkRouter.route(url: url)
        } catch {
            return PluginDeepLinkResponse(succeeded: false, message: String(describing: error))
        }
    }

    private func handleKernelDeepLinkRoute(_ route: WeaveDeepLinkRoute) async -> PluginDeepLinkResponse {
        switch route {
        case .openHub(let tab):
            if let tab {
                if let builtIn = ShellHubSidebarTab(rawValue: tab) {
                    selectedDynamicPluginTabID = nil
                    selectedHubTab = builtIn
                } else if activeDeclarativeHubTabs.contains(where: { $0.pluginID == tab || $0.descriptor.id == tab }) {
                    let match = activeDeclarativeHubTabs.first { $0.pluginID == tab || $0.descriptor.id == tab }
                    selectedDynamicPluginTabID = match?.pluginID
                }
            }
            apply(.openHub)
            return PluginDeepLinkResponse(succeeded: true, message: "hub")
        case .openSettings:
            apply(.openSettings)
            return PluginDeepLinkResponse(succeeded: true, message: "settings")
        case .toggleIsland:
            islandHost.toggleFromUserAction()
            return PluginDeepLinkResponse(succeeded: true, message: "island")
        case .toggleMist(let explicit):
            if explicit == false || (explicit == nil && clipboardStore.mistEnabled) {
                return PluginDeepLinkResponse(succeeded: false, message: "mist_disable_blocked")
            }
            setMistEnabled(true)
            return PluginDeepLinkResponse(succeeded: true, message: "mist_on")
        case .pluginAction:
            return PluginDeepLinkResponse(succeeded: false)
        }
    }

    func resolveTaskDisplayTitle(for record: TaskRecord) -> String {
        if let key = record.titleKey, !key.isEmpty {
            let resolved = localizedPluginText(key, pluginID: record.pluginID)
            if resolved != key {
                return resolved
            }
        }
        if let fallback = record.titleFallback, !fallback.isEmpty {
            return fallback
        }
        return taskDisplayTitleFallback(for: record.kind)
    }

    func handleIslandCollectedFiles(_ urls: [URL]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let typeIDs = urls.compactMap { UTType(filenameExtension: $0.pathExtension)?.identifier }
            let handlers = await self.pluginRegistry.activeIslandDropHandlers(for: typeIDs)
            // Prefer specialized drop handlers (e.g. external plugins) over built-in Desk fallback.
            let chosenHandlerID = handlers.first(where: { $0 != DeskPlugin.pluginID }) ?? handlers.first
            if let handlerID = chosenHandlerID,
               let summary = try? await self.pluginRegistry.handleIslandDrop(
                   pluginID: handlerID,
                   urls: urls,
                   typeIdentifiers: typeIDs
               ) {
                self.islandHost.triggerDeliberateCollect(summary: summary, sourcePoint: nil, sourceScreenID: nil)
                return
            }
            // `deskStore.ingestDroppedURLs` triggers `deskStore.reload()` -> `onInventoryChanged`,
            // which already refreshes `clipboardStore` without duplicating reloads (`CR-13`).
            _ = await self.deskStore.ingestDroppedURLs(urls)
        }
    }

    func deliverPluginTaskFeedbackIfNeeded(for records: [TaskRecord]) {
        for record in records where record.state == .succeeded && record.feedbackPolicy != .none {
            guard completedFeedbackTaskIDs.insert(record.id).inserted else { continue }
            let title = resolveTaskDisplayTitle(for: record)
            let safeTitle = clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : title
            switch record.feedbackPolicy {
            case .none:
                break
            case .toast:
                if !automated {
                    JadeToastPresenter.shared.show(safeTitle, tone: .success)
                }
            case .islandCollect:
                islandHost.triggerDeliberateCollect(
                    summary: safeTitle,
                    sourcePoint: nil,
                    sourceScreenID: nil,
                    assetUUID: record.outputAssetIDs.first,
                    kind: .file,
                    thumbnail: nil,
                    isPinned: false
                )
            case .haptic:
                if !automated {
                    let style = currentUserSettings.general.hapticFeedbackStyle
                    if style != .off {
                        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                        SystemHapticsPerformer().perform(.confirmation, style: style, reduceMotion: reduceMotion)
                    }
                    playFeedbackSoundIfEnabled("Tink")
                }
            }
        }
    }

    // MARK: - Per-Plugin Opt-In Network & Keychain Secret Controls (`ADR-026`)

    func pluginNetworkAuthorization(for pluginID: String) -> PluginNetworkAuthorization {
        _ = pluginNetworkRevision
        return settingsStore.current.pluginNetworkAuthorizations[pluginID] ?? .defaultOffline
    }

    /// Enqueues gateway synchronization strictly in FIFO causal order so rapid sequences like
    /// `updatePluginNetworkAuthorization(allow)` → `revokeAllPluginNetworkAuthorizations()`
    /// never reorder across unstructured tasks (`P2-8`).
    private func enqueuePluginNetworkAuthSync(_ operation: @escaping @Sendable () async -> Void) {
        let previous = pendingPluginNetworkAuthSyncTask
        pendingPluginNetworkAuthSyncTask = Task {
            await previous?.value
            await operation()
        }
    }

    func awaitPendingPluginNetworkAuthSync() async {
        await pendingPluginNetworkAuthSyncTask?.value
    }

    func updatePluginNetworkAuthorization(_ authorization: PluginNetworkAuthorization, for pluginID: String) {
        _ = try? settingsStore.update { prefs in
            if authorization == .defaultOffline {
                prefs.pluginNetworkAuthorizations.removeValue(forKey: pluginID)
            } else {
                prefs.pluginNetworkAuthorizations[pluginID] = authorization
            }
        }
        pluginNetworkRevision &+= 1
        let gateway = pluginNetworkGateway
        enqueuePluginNetworkAuthSync {
            await gateway.setAuthorization(authorization, for: pluginID)
        }
    }

    func revokePluginNetworkAuthorization(for pluginID: String) {
        updatePluginNetworkAuthorization(.defaultOffline, for: pluginID)
    }

    func networkCapablePluginSnapshots() -> [PluginSnapshot] {
        _ = pluginNetworkRevision
        return pluginSnapshots.filter(\.manifest.declaresNetworkCapability)
    }

    func authorizedNetworkPluginSnapshots() -> [PluginSnapshot] {
        networkCapablePluginSnapshots().filter { snapshot in
            pluginNetworkAuthorization(for: snapshot.id).isEnabled
        }
    }

    func revokeAllPluginNetworkAuthorizations() {
        _ = try? settingsStore.update { prefs in
            prefs.pluginNetworkAuthorizations.removeAll()
        }
        pluginNetworkRevision &+= 1
        let gateway = pluginNetworkGateway
        enqueuePluginNetworkAuthSync {
            await gateway.cancelAllRequests()
            await gateway.configure(authorizations: [:])
        }
    }

    func pluginNetworkAuditEntries(for pluginID: String) async -> [PluginNetworkAuditEntry] {
        await pluginNetworkGateway.auditEntries(for: pluginID)
    }

    func clearPluginNetworkAuditEntries(for pluginID: String) async {
        await pluginNetworkGateway.clearAuditEntries(for: pluginID)
        pluginNetworkRevision &+= 1
    }

    func hasPluginSecret(forKey key: String, pluginID: String) async -> Bool {
        await pluginSecretStore.hasSecret(forKey: key, pluginID: pluginID)
    }

    func setPluginSecret(_ value: String, forKey key: String, pluginID: String) async throws {
        try await pluginSecretStore.setSecret(value, forKey: key, pluginID: pluginID)
        pluginSecretRevision &+= 1
    }

    func deletePluginSecret(forKey key: String, pluginID: String) async throws {
        try await pluginSecretStore.deleteSecret(forKey: key, pluginID: pluginID)
        pluginSecretRevision &+= 1
    }

    // MARK: - Signed Offline Plugin Catalog Management (`ADR-026` Phase 3)

    func refreshVerifiedPluginCatalogs() async {
        verifiedPluginCatalogs = await pluginCatalogStore.verifiedCatalogs()
        trustedCatalogKeys = await pluginCatalogStore.trustedKeys()
    }

    func addTrustedCatalogKey(_ key: PluginCatalogTrustedKey) async throws {
        try await pluginCatalogStore.addTrustedKey(key)
        await refreshVerifiedPluginCatalogs()
    }

    func removeTrustedCatalogKey(id: String) async throws {
        try await pluginCatalogStore.removeTrustedKey(id: id)
        await refreshVerifiedPluginCatalogs()
    }

    @discardableResult
    func importSignedPluginCatalog(from url: URL) async throws -> VerifiedPluginCatalog {
        let data = try Data(contentsOf: url)
        let verified = try await pluginCatalogStore.importSignedCatalog(data: data)
        await refreshVerifiedPluginCatalogs()
        return verified
    }

    func removeVerifiedPluginCatalog(id: String) async throws {
        try await pluginCatalogStore.removeCatalog(id: id)
        await refreshVerifiedPluginCatalogs()
    }

    // MARK: - Settings Host Lookups (`ADR-016`)

    private func builtInPluginForSettings(_ pluginID: String) -> (any SettingsContributing)? {
        switch pluginID {
        case DeskPlugin.pluginID: return deskPlugin
        case ClipboardPlugin.pluginID: return clipboardPlugin
        case CapturePlugin.pluginID: return capturePlugin
        case FlowPlugin.pluginID: return flowPlugin
        case ArchiveConvertPlugin.pluginID: return archiveConvertPlugin
        case QuickNotePlugin.pluginID: return quickNotePlugin
        case CalendarPlugin.pluginID: return calendarPlugin
        case MediaControlPlugin.pluginID: return mediaControlPlugin
        default: return nil
        }
    }

    /// Single source of truth for all 8 built-in plugin snapshots, falling back before `activateCorePlugins()` runs.
    var effectivePluginSnapshots: [PluginSnapshot] {
        if !pluginSnapshots.isEmpty {
            return pluginSnapshots
        }
        let plugins: [any WeavePlugin] = [
            deskPlugin,
            clipboardPlugin,
            capturePlugin,
            flowPlugin,
            archiveConvertPlugin,
            quickNotePlugin,
            calendarPlugin,
            mediaControlPlugin
        ]
        return plugins.map { plugin in
            let enabled = isPluginEnabled(plugin.manifest.id)
            return PluginSnapshot(
                manifest: plugin.manifest,
                state: enabled ? .active : .disabled,
                contributionPoints: [],
                grantedCapabilities: enabled ? plugin.manifest.requiredCapabilities : [],
                optionalGrantedCapabilities: enabled ? plugin.manifest.optionalCapabilities : [],
                shortcutDescriptors: (plugin as? any ShortcutContributing)?.shortcutDescriptors ?? [],
                settingsDescriptor: (plugin as? any SettingsContributing)?.settingsDescriptor
            )
        }
    }

    func pluginSettingsManifest(for pluginID: String) -> PluginManifest? {
        pluginSnapshots.first(where: { $0.id == pluginID })?.manifest
            ?? builtInPluginForSettings(pluginID)?.manifest
    }

    func pluginSettingsDescriptor(for pluginID: String) -> PluginSettingsDescriptor? {
        if let snapshot = pluginSnapshots.first(where: { $0.id == pluginID }) {
            return pluginSettingsDescriptor(for: snapshot)
        }
        guard isPluginEnabled(pluginID), let plugin = builtInPluginForSettings(pluginID),
              !isSafeModeActive || !plugin.manifest.canDisable else { return nil }
        return plugin.settingsDescriptor
    }

    func pluginSettingsDescriptor(for snapshot: PluginSnapshot) -> PluginSettingsDescriptor? {
        let pluginID = snapshot.id
        guard isPluginEnabled(pluginID) else { return nil }
        guard snapshot.state != .disabled, !snapshot.state.isQuarantined,
              !isSafeModeActive || !snapshot.manifest.canDisable else { return nil }
        if let descriptor = snapshot.settingsDescriptor, descriptor.pluginID == pluginID { return descriptor }
        guard snapshot.supportsMenuBarPin
                || isPluginPinnedToMenuBar(pluginID)
                || snapshot.manifest.declaresNetworkCapability else { return nil }
        return PluginSettingsDescriptor(
            pluginID: pluginID,
            titleKey: snapshot.manifest.displayNameKey,
            iconName: snapshot.manifest.iconName ?? "plugins",
            order: 90,
            presentation: .declarative(PluginSettingsSchema(sections: []))
        )
    }
}
