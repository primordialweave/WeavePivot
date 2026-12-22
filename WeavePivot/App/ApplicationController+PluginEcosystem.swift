import AppKit
import Foundation
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI
import WeaveArchiveConvertPlugin
import WeaveCalendarPlugin
import WeaveCapturePlugin
import WeaveClipboardPlugin
import WeaveDeskPlugin
import WeaveFlowPlugin
import WeaveMediaControlPlugin
import WeaveMenuBarPlugin
import WeaveQuickNotePlugin
import WeaveTranslatePlugin
import WeaveZhiweiPlugin

// MARK: - Unified Plugin Ecosystem Coordination (`ADR-016`, `ADR-022`, `ADR-033`)

extension ApplicationController {
    /// Canonical single source of truth for all 11 built-in WeavePivot plugins.
    static let builtInPluginIDs: [String] = [
        DeskPlugin.pluginID,
        ClipboardPlugin.pluginID,
        CapturePlugin.pluginID,
        FlowPlugin.pluginID,
        ArchiveConvertPlugin.pluginID,
        QuickNotePlugin.pluginID,
        CalendarPlugin.pluginID,
        MediaControlPlugin.pluginID,
        WeaveMenuBarPlugin.pluginID,
        WeaveZhiweiPlugin.pluginID,
        WeaveTranslatePlugin.pluginID
    ]

    static let builtInOptionalPluginIDs: [String] = builtInPluginIDs.filter { $0 != DeskPlugin.pluginID }

    /// Resolves a localization key using the plugin's isolated `PluginLocalizer` table first, falling back to host strings.
    func localizedPluginText(_ key: String, pluginID: String? = nil) -> String {
        let langCode: String = switch appearanceState.language {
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
        TranslationServiceRegistry.shared.install(translationRouter)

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
        let ccControls = await pluginRegistry.availableControlCenterControls()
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
        pluginState.activeControlCenterControls = ccControls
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
        pluginSensitiveFilterBox.set(customPatterns: mergedPatterns)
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
        for (pid, cmd) in pluginCmds where !builtInIDs.contains(pid) || pid == WeaveTranslatePlugin.pluginID {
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
        guard !clipboardStore.mistEnabled else { return [] }
        return pluginState.deskContextActions(for: asset)
    }

    func executeDeskPluginContextAction(pluginID: String, actionID: String, assets: [WeaveAsset]) {
        guard !clipboardStore.mistEnabled else { return }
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
        pluginState.pluginTransforms(for: asset)
    }

    func applyPluginTransform(pluginID: String, transformID: String, asset: WeaveAsset) async -> String? {
        let output: PluginAssetTransformOutput
        do {
            output = try await pluginRegistry.applyAssetTransform(
                pluginID: pluginID,
                transformID: transformID,
                asset: asset
            )
        } catch let err as OfflineTranslationTransformError {
            JadeToastPresenter.shared.show(text(err.localizationKey), tone: .warning)
            return nil
        } catch {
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
        let excludedSelfPluginID: String? = if let dynamicID = selectedDynamicPluginTabID {
            dynamicID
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
            guard let self else { return }
            await self.pluginRegistry.openSearchResult(result)
            await self.islandHost.invalidateAndRefreshWidgetSnapshots(forPluginID: result.pluginID)
            await self.islandHost.refreshIslandLiveWingsNow()
        }
    }

    func renderDeclarativeHubView(pluginID: String, searchQuery: String) async -> JadeDeclarativeViewSnapshot? {
        await pluginRegistry.renderDeclarativeHubView(pluginID: pluginID, searchQuery: searchQuery, fieldValues: [:])
    }

    func handleDeclarativeHubAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        let snapshot = await pluginRegistry.handleDeclarativeHubAction(event)
        // Sync Island widgets & live wings asynchronously so Hub responds immediately
        // without blocking on off-surface widget re-rendering.
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.islandHost.invalidateAndRefreshWidgetSnapshots(forPluginID: event.pluginID)
            await self.islandHost.refreshIslandLiveWingsNow()
        }
        return snapshot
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
        pluginState.canPinPluginToMenuBar(pluginID)
    }

    func isPluginPinnedToMenuBar(_ pluginID: String) -> Bool {
        pluginState.isPluginPinnedToMenuBar(pluginID)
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

    func triggerPinnedPluginMenuBarItem(_ selection: PinnedPluginMenuSelection) {
        guard !automated else { return }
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

    func openPinnedPluginSettings(_ selection: PinnedPluginMenuSelection) {
        guard !automated, isCurrentPinnedMenuSelection(selection),
              pluginSettingsDescriptor(for: selection.pluginID) != nil else { return }
        openPluginSettings(pluginID: selection.pluginID)
    }

    func openPluginSettings(pluginID: String) {
        guard !automated, pluginSettingsDescriptor(for: pluginID) != nil else { return }
        selectedDynamicPluginTabID = nil
        appearanceState.requestedSettingsTarget = .hub
        requestedSettingsDestination = .plugin(id: pluginID)
        selectedHubTab = .settings
        apply(.openHub)
    }

    // MARK: - Host-Managed Periodic Auto-Refresh (`ADR-026`, `MOT-03`)

    /// Inspects a plugin's declarative settings descriptor for the standard `autoRefreshEnabled` /
    /// `refreshIntervalMinutes` pair so Host UI can render an inline trusted auto-fetch control.
    func pluginAutoRefreshSettingFields(
        for pluginID: String
    ) -> (toggle: PluginSettingField, interval: PluginSettingField?)? {
        guard let descriptor = pluginSettingsDescriptor(for: pluginID),
              case .declarative(let schema) = descriptor.presentation else {
            return nil
        }
        let fields = schema.sections.flatMap(\.fields)
        guard let toggle = fields.first(where: {
            if $0.id == "autoRefreshEnabled", case .toggle = $0.control { return true }
            return false
        }) else {
            return nil
        }
        let interval = fields.first(where: {
            if $0.id == "refreshIntervalMinutes" {
                switch $0.control {
                case .dropdown, .segmented:
                    return true
                default:
                    return false
                }
            }
            return false
        })
        return (toggle, interval)
    }

    func isPluginAutoRefreshEnabled(for pluginID: String) -> Bool {
        _ = pluginSettingsRevision
        _ = pluginAutoRefreshRevision
        let flag = pluginSettingsStore.value(forKey: "autoRefreshEnabled", pluginID: pluginID)?.boolValue ?? false
        guard flag else { return false }
        if let snap = pluginSnapshots.first(where: { $0.id == pluginID }), snap.manifest.declaresNetworkCapability {
            let auth = pluginNetworkAuthorization(for: pluginID)
            return auth.isEnabled && !auth.foregroundOnly
        }
        return true
    }

    func pluginAutoRefreshIntervalMinutes(for pluginID: String) -> Int {
        _ = pluginSettingsRevision
        _ = pluginAutoRefreshRevision
        if let raw = pluginSettingsStore.value(forKey: "refreshIntervalMinutes", pluginID: pluginID)?.stringValue,
           let minutes = Int(raw) {
            return max(5, min(1440, minutes))
        }
        return 30
    }

    /// Trusted Host UI mutation for enabling/disabling periodic auto-refresh (`ADR-026`).
    /// Never callable from plugin JS: only explicit user interaction in Host Hub or Settings
    /// can authorize declared plugin domains and lift `foregroundOnly`.
    func setPluginAutoRefresh(enabled: Bool, intervalMinutes: Int? = nil, pluginID: String) {
        WeaveBoundaryDiagnostics.run(domain: .settings, operation: "pluginAutoRefresh.persist") {
            try pluginSettingsStore.setValue(.bool(enabled), forKey: "autoRefreshEnabled", pluginID: pluginID)
            if let intervalMinutes {
                let clamped = max(5, min(1440, intervalMinutes))
                try pluginSettingsStore.setValue(.string("\(clamped)"), forKey: "refreshIntervalMinutes", pluginID: pluginID)
            }
        }
        if enabled {
            authorizeDeclaredNetworkForAutoRefreshIfNeeded(pluginID: pluginID)
        }
        pluginSettingsRevision &+= 1
        pluginAutoRefreshRevision &+= 1
        reconcilePluginAutoRefreshSchedules()

        let clampedInterval = intervalMinutes.map { max(5, min(1440, $0)) }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.pluginRegistry.notifySettingChanged(
                pluginID: pluginID,
                key: "autoRefreshEnabled",
                value: .bool(enabled)
            )
            if let clampedInterval {
                await self.pluginRegistry.notifySettingChanged(
                    pluginID: pluginID,
                    key: "refreshIntervalMinutes",
                    value: .string("\(clampedInterval)")
                )
            }
            if enabled {
                await self.awaitPendingPluginNetworkAuthSync()
                _ = await self.runScheduledPluginRefresh(pluginID: pluginID)
            }
            await self.islandHost.invalidateAndRefreshWidgetSnapshots(forPluginID: pluginID)
            await self.islandHost.refreshIslandLiveWingsNow()
        }
    }

    func authorizeDeclaredNetworkForAutoRefreshIfNeeded(pluginID: String) {
        guard let snap = pluginSnapshots.first(where: { $0.id == pluginID }),
              snap.manifest.declaresNetworkCapability else {
            return
        }
        var auth = pluginNetworkAuthorization(for: pluginID)
        let declared = snap.manifest.networkPolicy?.normalizedDeclaredHosts ?? []
        auth.isEnabled = true
        auth.approvedDomains.formUnion(declared)
        auth.foregroundOnly = false
        auth.blockUnderMistShield = true
        updatePluginNetworkAuthorization(auth, for: pluginID)
    }

    /// Reconciles cancellable `Task.sleep` loops (`MOT-03` zero-`Timer`) for every active plugin
    /// that opted into Host-managed periodic auto-refresh.
    func reconcilePluginAutoRefreshSchedules() {
        var desiredIntervals: [String: Int] = [:]
        if !automated && !isSafeModeActive {
            for snap in pluginSnapshots where snap.state.isActive && isPluginEnabled(snap.id) {
                guard pluginAutoRefreshSettingFields(for: snap.id) != nil else { continue }
                let enabled = pluginSettingsStore.value(forKey: "autoRefreshEnabled", pluginID: snap.id)?.boolValue ?? false
                guard enabled else { continue }
                if snap.manifest.declaresNetworkCapability {
                    let auth = pluginNetworkAuthorization(for: snap.id)
                    guard auth.isEnabled && !auth.foregroundOnly else { continue }
                }
                desiredIntervals[snap.id] = pluginAutoRefreshIntervalMinutes(for: snap.id)
            }
        }

        for (pluginID, entry) in pluginAutoRefreshTasks {
            if desiredIntervals[pluginID] != entry.intervalMinutes {
                entry.task.cancel()
                pluginAutoRefreshTasks.removeValue(forKey: pluginID)
            }
        }

        for (pluginID, minutes) in desiredIntervals where pluginAutoRefreshTasks[pluginID] == nil {
            let intervalSeconds = max(300, minutes * 60)
            let task = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .seconds(intervalSeconds))
                    } catch {
                        break
                    }
                    guard !Task.isCancelled, let self else { break }
                    _ = await self.runScheduledPluginRefresh(pluginID: pluginID)
                }
            }
            pluginAutoRefreshTasks[pluginID] = (intervalMinutes: minutes, task: task)
        }
    }

    @discardableResult
    func runScheduledPluginRefresh(pluginID: String) async -> Bool {
        guard !clipboardStore.mistEnabled, isPluginEnabled(pluginID) else { return false }
        let updated = await pluginRegistry.performScheduledRefresh(pluginID: pluginID)
        if updated {
            pluginAutoRefreshRevision &+= 1
            await islandHost.refreshIslandLiveWingsNow()
            await refreshPinnedPluginMenus()
        }
        return updated
    }

    func unpinPluginFromMenuBar(_ selection: PinnedPluginMenuSelection) {
        guard !automated else { return }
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
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !trimmed.isEmpty else { return nil }
        let collidesWithBuiltIn = WorkspaceProfile.allCases.contains {
            text($0.localizationKey).caseInsensitiveCompare(trimmed) == .orderedSame
        }
        guard !collidesWithBuiltIn else { return nil }

        let saved: CustomWorkspaceProfile
        if let existingIndex = customWorkspaceProfiles.firstIndex(where: {
            $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            var updated = customWorkspaceProfiles[existingIndex]
            updated.name = trimmed
            updated.disabledPluginIDs = disabledPluginIDs
            updated.enablesMistShield = clipboardStore.mistEnabled
            updated.islandScenario = islandScenario
            updated.hidesIslandInScreenCapture = hidesIslandInScreenCapture
            customWorkspaceProfiles[existingIndex] = updated
            saved = updated
        } else {
            let created = CustomWorkspaceProfile(
                name: trimmed,
                disabledPluginIDs: disabledPluginIDs,
                enablesMistShield: clipboardStore.mistEnabled,
                islandScenario: islandScenario,
                hidesIslandInScreenCapture: hidesIslandInScreenCapture
            )
            customWorkspaceProfiles.append(created)
            saved = created
        }

        activeCustomProfileID = saved.id
        activeWorkspaceProfile = nil
        let profilesCopy = customWorkspaceProfiles
        let activeID = saved.id
        _ = try? settingsStore.update { prefs in
            prefs.customWorkspaceProfiles = profilesCopy
            prefs.activeCustomProfileID = activeID
            prefs.activeProfile = nil
        }
        return saved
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
        workflowOrchestrator.setActiveWorkspaceProfile(profile.id.uuidString)
        await reconcileAllOptionalPlugins()
        syncFlowFolderWatch()
        await kernelEventBus.publish(.workspaceProfileChanged(profileID: profile.id.uuidString))
    }

    func deleteCustomWorkspaceProfile(id: UUID) {
        let wasActive = activeCustomProfileID == id
        customWorkspaceProfiles.removeAll { $0.id == id }
        if wasActive {
            activeCustomProfileID = nil
        }
        let copy = customWorkspaceProfiles
        let activeID = activeCustomProfileID
        _ = try? settingsStore.update { prefs in
            prefs.customWorkspaceProfiles = copy
            prefs.activeCustomProfileID = activeID
        }
        if wasActive {
            applyIslandLinkageForProfile(scenario: nil, hidesInCapture: nil)
            workflowOrchestrator.setActiveWorkspaceProfile(nil)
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

    // MARK: - Deep Link & Finder Document Association Helpers

    @discardableResult
    func handleIncomingOpenURL(_ url: URL) async -> Bool {
        if url.isFileURL, url.pathExtension.lowercased() == "weaveflow" {
            return await handleIncomingWeaveFlowFileURL(url)
        }
        return (await handleDeepLinkURL(url)).succeeded
    }

    @discardableResult
    func handleIncomingWeaveFlowFileURL(_ url: URL) async -> Bool {
        guard url.isFileURL, url.pathExtension.lowercased() == "weaveflow" else {
            return false
        }
        if pluginState.pluginSnapshots.isEmpty {
            await refreshPluginRegistryState()
        }
        guard isPluginEnabled(BuiltInPluginID.flow) else {
            openPluginsSettings(nil)
            return false
        }
        let activeIDs = Set(pluginState.pluginSnapshots.filter(\.state.isActive).map(\.id))
        let disabledIDs = Set(pluginState.pluginSnapshots.filter { !$0.state.isActive }.map(\.id))
        let capabilities = Dictionary(
            uniqueKeysWithValues: pluginState.pluginSnapshots.map { ($0.id, Array($0.manifest.allDeclaredCapabilities)) }
        )

        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try WorkflowOrchestrator.loadWeaveFlowFileData(at: url)
            }.value
            let review = try workflowOrchestrator.reviewImportWorkflow(
                from: data,
                activePluginIDs: activeIDs,
                disabledPluginIDs: disabledIDs,
                pluginCapabilitiesByID: capabilities
            )
            workflowOrchestrator.presentImportReview(review)
            selectedDynamicPluginTabID = nil
            selectedHubTab = .flow
            apply(.openHub)
            return true
        } catch {
            showFlowToast(localizedPluginText("flow.import.failed"), isError: true)
            return false
        }
    }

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
            // Route to TranslatePlugin only when the user explicitly has the Translate compartment open;
            // otherwise prefer specialized external drop handlers over built-in Desk fallback.
            let isTranslateCompartmentOpen = self.islandHost.context.activePluginCompartmentID == WeaveTranslatePlugin.widgetID
            let chosenHandlerID: String?
            if isTranslateCompartmentOpen, handlers.contains(WeaveTranslatePlugin.pluginID) {
                chosenHandlerID = WeaveTranslatePlugin.pluginID
            } else {
                let generalHandlers = handlers.filter { $0 != WeaveTranslatePlugin.pluginID }
                chosenHandlerID = generalHandlers.first(where: { $0 != DeskPlugin.pluginID }) ?? generalHandlers.first
            }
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
        completedFeedbackTaskIDs.formIntersection(records.map(\.id))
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
        reconcilePluginAutoRefreshSchedules()
        let gateway = pluginNetworkGateway
        let mediaPlugin = pluginID == MediaControlPlugin.pluginID ? mediaControlPlugin : nil
        enqueuePluginNetworkAuthSync {
            await gateway.setAuthorization(authorization, for: pluginID)
            if let mediaPlugin {
                await mediaPlugin.handleNetworkAuthorizationChanged()
            }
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
        reconcilePluginAutoRefreshSchedules()
        let gateway = pluginNetworkGateway
        let mediaPlugin = mediaControlPlugin
        enqueuePluginNetworkAuthSync {
            await gateway.cancelAllRequests()
            await gateway.configure(authorizations: [:])
            await mediaPlugin.handleNetworkAuthorizationChanged()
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
        case WeaveMenuBarPlugin.pluginID: return menuBarPlugin
        case WeaveZhiweiPlugin.pluginID: return zhiweiPlugin
        case WeaveTranslatePlugin.pluginID: return translatePlugin
        default: return nil
        }
    }

    /// Single source of truth for all 11 built-in plugin snapshots, falling back before `activateCorePlugins()` runs.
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
            mediaControlPlugin,
            menuBarPlugin,
            zhiweiPlugin,
            translatePlugin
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
        pluginState.pluginSettingsDescriptor(for: snapshot)
    }

    // MARK: - 敛星 Settings Bridge (`MB-P4-01` / `MB-P4-02`, preserves `BKD-08`)

    var menuBarShowSystemIndicatorsGuideEnabled: Bool {
        _ = pluginSettingsRevision
        if let persisted = pluginSettingsStore.value(
            forKey: WeaveMenuBarPlugin.SettingKey.showSystemIndicatorsGuide,
            pluginID: WeaveMenuBarPlugin.pluginID
        )?.boolValue {
            return persisted
        }
        return menuBarPlugin.currentPersistedState().showSystemIndicatorsGuide
    }

    func exportMenuBarConfigurationJSONData() async throws -> Data {
        try await menuBarPlugin.exportConfigurationJSONData()
    }

    func importMenuBarConfigurationJSONData(_ data: Data) async throws -> MenuBarConfigImportSummary {
        let report = try await menuBarPlugin.importConfigurationJSONData(data, refreshHost: true)
        pluginSettingsRevision &+= 1
        return MenuBarConfigImportSummary(
            importedManagedAppCount: report.restoredTieredAppCount,
            importedFavoriteCount: report.restoredPinnedCount,
            strippedProtectedBundleCount: report.filteredProtectedBundleCount
        )
    }

    func refreshMenuBarReadOnlySystemIndicators() async -> [MenuBarSystemIndicatorViewItem] {
        let entries = await menuBarPlugin.scanReadOnlySystemIndicators()
        return entries.map {
            MenuBarSystemIndicatorViewItem(
                id: $0.id,
                bundleID: $0.bundleID,
                displayName: $0.displayName,
                widthPoints: $0.widthPoints,
                isControlCenterManaged: $0.isControlCenterManaged
            )
        }
    }

    func openControlCenterSystemSettings() {
        NSWorkspace.shared.open(WeaveMenuBarPlugin.controlCenterSettingsURL)
    }

    // MARK: - 敛星 Native Switches Single-Folder Authorization (`ADR-037`, preserves `BKD-08`)

    var menuBarNativeSwitchStatus: MenuBarNativeSwitchStatusViewItem {
        _ = pluginSettingsRevision
        let status = menuBarPlugin.nativeSwitchesStatus()
        return MenuBarNativeSwitchStatusViewItem(
            isSupportedMacOS: status.isSupportedMacOS,
            isAuthorized: status.isAuthorized,
            isActiveEngine: status.isActiveEngine,
            managedCount: status.managedCount
        )
    }

    /// Presents a strict single-folder `NSOpenPanel` pre-pointed at
    /// `~/Library/Group Containers/group.com.apple.controlcenter` and persists its security-scoped bookmark (`ADR-037`).
    @discardableResult
    func authorizeMenuBarNativeSwitches() async -> Bool {
        guard !automated else { return false }

        let targetURL = MenuBarTrackedApplicationsCodec.defaultContainerURL()
        let delegate = MenuBarControlCenterPanelDelegate(expectedURL: targetURL)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.canCreateDirectories = false
        panel.directoryURL = targetURL
        panel.delegate = delegate
        panel.prompt = localizedPluginText("plugin.menubar.nativeSwitch.panelPrompt", pluginID: BuiltInPluginID.menuBar)
        panel.message = localizedPluginText("plugin.menubar.nativeSwitch.panelMessage", pluginID: BuiltInPluginID.menuBar)

        NSApplication.shared.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        guard response == .OK,
              let chosenURL = panel.url?.standardizedFileURL,
              chosenURL == targetURL else {
            return false
        }

        do {
            let bookmarkData = try chosenURL.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            let installResult = await menuBarPlugin.installNativeSwitchBookmark(bookmarkData)
            pluginSettingsRevision &+= 1
            switch installResult {
            case .success:
                JadeToastPresenter.shared.show(
                    localizedPluginText("plugin.menubar.toast.nativeSwitchAuthorized", pluginID: BuiltInPluginID.menuBar),
                    tone: .success
                )
                return true
            case .failure:
                JadeToastPresenter.shared.show(
                    localizedPluginText("plugin.menubar.error.nativeSwitchAuthRequired", pluginID: BuiltInPluginID.menuBar),
                    tone: .warning
                )
                return false
            }
        } catch {
            JadeToastPresenter.shared.show(
                localizedPluginText("plugin.menubar.error.nativeSwitchAuthRequired", pluginID: BuiltInPluginID.menuBar),
                tone: .warning
            )
            return false
        }
    }

    func restoreMenuBarNativeSwitches() async {
        let result = await menuBarPlugin.restoreNativeSwitchesToBaseline()
        pluginSettingsRevision &+= 1
        switch result {
        case .success:
            JadeToastPresenter.shared.show(
                localizedPluginText("plugin.menubar.toast.nativeSwitchRestored", pluginID: BuiltInPluginID.menuBar),
                tone: .success
            )
        case .failure:
            JadeToastPresenter.shared.show(
                localizedPluginText("plugin.menubar.error.nativeSwitchFailed", pluginID: BuiltInPluginID.menuBar),
                tone: .warning
            )
        }
    }

    func revokeMenuBarNativeSwitchAuthorization() async {
        let result = await menuBarPlugin.revokeNativeSwitchAuthorization()
        pluginSettingsRevision &+= 1
        switch result {
        case .success:
            JadeToastPresenter.shared.show(
                localizedPluginText("plugin.menubar.toast.nativeSwitchRevoked", pluginID: BuiltInPluginID.menuBar),
                tone: .success
            )
        case .failure:
            JadeToastPresenter.shared.show(
                localizedPluginText("plugin.menubar.error.nativeSwitchFailed", pluginID: BuiltInPluginID.menuBar),
                tone: .warning
            )
        }
    }

    // MARK: - 知微 AI Coding Agent Managed Hook Bridge (`ADR-038`, `BKD-08`)

    var zhiweiAgentHookStatus: ZhiweiAgentHookStatusViewItem {
        _ = pluginSettingsRevision
        let snap = zhiweiPlugin.agentHookIntegrationSnapshot()
        return ZhiweiAgentHookStatusViewItem(
            hooksEnabled: snap.hooksEnabled,
            isSocketListening: snap.isSocketListening,
            inlineApprovalEnabled: snap.inlineApprovalEnabled,
            claudeCodeInstalled: snap.installStatus.claudeCodeInstalled,
            codexCLIInstalled: snap.installStatus.codexCLIInstalled
        )
    }

    func installZhiweiAgentHook(targetID: String) async {
        guard let target = ZhiweiAgentHookTarget(rawValue: targetID) else { return }
        do {
            _ = try zhiweiPlugin.installManagedAgentHook(target: target)
            if !zhiweiPlugin.agentHookIntegrationSnapshot().hooksEnabled {
                setDeclarativeSettingValue(
                    .bool(true),
                    for: PluginSettingField(
                        id: WeaveZhiweiPlugin.SettingKey.agentHooksEnabled,
                        titleKey: "zhiwei.settings.agentHooks",
                        control: .toggle(defaultValue: true)
                    ),
                    pluginID: WeaveZhiweiPlugin.pluginID
                )
            }
            pluginSettingsRevision &+= 1
            let key = target == .claudeCode ? "zhiwei.agent.toast.claudeInstalled" : "zhiwei.agent.toast.codexInstalled"
            JadeToastPresenter.shared.show(
                localizedPluginText(key, pluginID: WeaveZhiweiPlugin.pluginID),
                tone: .success
            )
        } catch {
            JadeToastPresenter.shared.show(
                localizedPluginText("zhiwei.agent.toast.installFailed", pluginID: WeaveZhiweiPlugin.pluginID),
                tone: .warning
            )
        }
    }

    func uninstallZhiweiAgentHook(targetID: String) async {
        guard let target = ZhiweiAgentHookTarget(rawValue: targetID) else { return }
        do {
            _ = try zhiweiPlugin.uninstallManagedAgentHook(target: target)
            pluginSettingsRevision &+= 1
            let key = target == .claudeCode ? "zhiwei.agent.toast.claudeUninstalled" : "zhiwei.agent.toast.codexUninstalled"
            JadeToastPresenter.shared.show(
                localizedPluginText(key, pluginID: WeaveZhiweiPlugin.pluginID),
                tone: .success
            )
        } catch {
            JadeToastPresenter.shared.show(
                localizedPluginText("zhiwei.agent.toast.uninstallFailed", pluginID: WeaveZhiweiPlugin.pluginID),
                tone: .warning
            )
        }
    }
}

/// Pure view-model value bridging 知微's AI Coding Agent Hook & local `AF_UNIX` socket status into Settings UI (`ADR-038`, `BKD-08`).
struct ZhiweiAgentHookStatusViewItem: Equatable {
    let hooksEnabled: Bool
    let isSocketListening: Bool
    let inlineApprovalEnabled: Bool
    let claudeCodeInstalled: Bool
    let codexCLIInstalled: Bool
}

/// Pure view-model value bridging 敛星's macOS 27+ Native Switches status into Settings UI (`ADR-037`, `BKD-08`).
struct MenuBarNativeSwitchStatusViewItem: Equatable {
    let isSupportedMacOS: Bool
    let isAuthorized: Bool
    let isActiveEngine: Bool
    let managedCount: Int
}

/// Pure view-model value bridging 敛星's read-only Apple system indicators into Settings UI (`BKD-08`).
struct MenuBarSystemIndicatorViewItem: Identifiable, Equatable {
    let id: String
    let bundleID: String
    let displayName: String
    let widthPoints: Int?
    let isControlCenterManaged: Bool
}

/// Pure import result summary bridged to Settings UI (`MB-P4-01`, `BKD-08`).
struct MenuBarConfigImportSummary: Equatable {
    let importedManagedAppCount: Int
    let importedFavoriteCount: Int
    let strippedProtectedBundleCount: Int
}
