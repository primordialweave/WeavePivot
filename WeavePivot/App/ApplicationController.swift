import AppKit
import Observation

/// Composition/lifecycle root connecting Shell, `PluginRegistry`, `WeaveKernel/StageHosts`, and V0.1 plugins.
@MainActor
@Observable
final class ApplicationController: NSObject {
    /// The only property the SwiftUI shell views observe for shell lifecycle & language.
    private(set) var state = ShellState()
    private(set) var disabledPluginIDs: Set<String> = []
    private(set) var activeWorkspaceProfile: WorkspaceProfile?
    private(set) var accentMaterial: JadeMaterial = .imperialEmerald
    var selectedHubTab: ShellHubSidebarTab = .desk
    let automated: Bool
    @ObservationIgnored var exitCode: Int32 = 0
    @ObservationIgnored lazy var pluginRegistry = PluginRegistry()
    @ObservationIgnored let taskEngine = TaskEngine()
    @ObservationIgnored lazy var thumbnailService = ThumbnailService(
        mode: automated ? .memoryOnly : .persistent(cacheDirectory: ThumbnailService.defaultCacheDirectory())
    )
    @ObservationIgnored lazy var settingsStore = SettingsStore(
        mode: automated ? .ephemeral : .persistent(fileURL: SettingsStore.defaultFileURL())
    )
    @ObservationIgnored lazy var windows = ShellWindowController(controller: self)
    @ObservationIgnored lazy var menus = ShellMenuController(controller: self)

    @ObservationIgnored lazy var clipboardStore: ClipboardStore = {
        do {
            let savedSettings = settingsStore.current.userSettings
            let localizer: @MainActor (String) -> String = { [weak self] key in self?.text(key) ?? key }
            if automated {
                let isolatedBoard = NSPasteboard(
                    name: NSPasteboard.Name("com.willxue.pw.weavepivot.smoke.\(ProcessInfo.processInfo.processIdentifier)")
                )
                return try ClipboardStore.makeDefault(
                    memoryOnly: true,
                    board: isolatedBoard,
                    settings: savedSettings,
                    thumbnailService: thumbnailService,
                    autoOCRImages: false,
                    localize: localizer
                )
            }
            return try ClipboardStore.makeDefault(
                memoryOnly: !savedSettings.clipboardPersistenceEnabled,
                board: .general,
                settings: savedSettings,
                thumbnailService: thumbnailService,
                autoOCRImages: true,
                localize: localizer
            )
        } catch {
            let blobStore = try! ManagedBlobStore(mode: .memoryOnly)
            let repo = try! SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
            let isolated = NSPasteboard(
                name: NSPasteboard.Name("com.willxue.pw.weavepivot.fallback.\(ProcessInfo.processInfo.processIdentifier)")
            )
            return ClipboardStore(
                repository: repo,
                broker: PasteboardBroker(board: isolated),
                thumbnailService: thumbnailService,
                localize: { [weak self] key in self?.text(key) ?? key }
            )
        }
    }()

    @ObservationIgnored lazy var deskStore = DeskStore(
        repository: clipboardStore.repository,
        taskEngine: taskEngine,
        thumbnailService: thumbnailService,
        localize: { [weak self] key in self?.text(key) ?? key }
    )

    @ObservationIgnored lazy var captureCoordinator: CaptureCoordinator = {
        if automated {
            let noOp = NoOpAutomatedCaptureBroker()
            return CaptureCoordinator(
                repository: clipboardStore.repository,
                taskEngine: taskEngine,
                permissionProvider: noOp,
                capturer: noOp,
                localize: { [weak self] key in self?.text(key) ?? key }
            )
        }
        return CaptureCoordinator(
            repository: clipboardStore.repository,
            taskEngine: taskEngine,
            permissionProvider: SystemScreenCapturePermissionProvider(),
            capturer: SystemScreenCaptureBroker(),
            localize: { [weak self] key in self?.text(key) ?? key }
        )
    }()

    @ObservationIgnored lazy var clipboardPlugin = ClipboardPlugin(
        store: clipboardStore,
        liveMonitoring: !automated
    )
    @ObservationIgnored lazy var deskPlugin = DeskPlugin(store: deskStore)
    @ObservationIgnored lazy var capturePlugin = CapturePlugin(coordinator: captureCoordinator)
    @ObservationIgnored lazy var flowRunner = FlowPresetRunner(
        repository: clipboardStore.repository,
        taskEngine: taskEngine
    )
    @ObservationIgnored lazy var workflowStore = WorkflowPersistenceStore(
        mode: automated ? .ephemeral : .persistent(fileURL: WorkflowPersistenceStore.defaultFileURL())
    )
    @ObservationIgnored lazy var workflowOrchestrator = WorkflowOrchestrator(
        repository: clipboardStore.repository,
        store: workflowStore,
        taskEngine: taskEngine
    )
    @ObservationIgnored lazy var flowPlugin = FlowPlugin(runner: flowRunner, orchestrator: workflowOrchestrator)
    @ObservationIgnored lazy var archiveConvertStore = ArchiveConvertStore(
        repository: clipboardStore.repository,
        taskEngine: taskEngine
    )
    @ObservationIgnored lazy var archiveConvertPlugin = ArchiveConvertPlugin(store: archiveConvertStore)
    @ObservationIgnored lazy var voiceOverAnnouncer = VoiceOverAnnouncer(
        isVoiceOverEnabled: { [weak self] in
            !(self?.automated ?? true) && NSWorkspace.shared.isVoiceOverEnabled
        }
    )
    @ObservationIgnored private var taskStreamObserver: Task<Void, Never>?
    @ObservationIgnored private var lastWeftTopUpdatedAt: Date?
    @ObservationIgnored lazy var weftHost = WeaveWeftHost(
        localize: { [weak self] key in self?.text(key) ?? key }
    )
    @ObservationIgnored lazy var jadePinManager = JadePinOverlayManager()
    @ObservationIgnored lazy var screenshotWatcher = SystemScreenshotWatcher()

    @ObservationIgnored lazy var islandHost: IslandStageHost = IslandStageHost(
        localize: { [weak self] key in self?.text(key) ?? key },
        onOpenHub: { [weak self] in self?.apply(.openHub) },
        onOpenSettings: { [weak self] in self?.apply(.openSettings) },
        onShortcutAction: { [weak self] action in
            guard let self else { return }
            switch action {
            case .openHub:
                self.apply(.openHub)
            case .captureRegion:
                self.captureRegion(nil)
            case .pasteQueueNext:
                Task { @MainActor in
                    _ = await self.clipboardStore.popAndPasteNextFromQueue(yieldFocus: true)
                }
            case .toggleIsland, .showClipboard, .toggleMist:
                break
            }
        },
        onFilesCollected: { [weak self] urls in
            guard let self else { return }
            Task { @MainActor in
                _ = await self.deskStore.ingestDroppedURLs(urls)
                await self.clipboardStore.reload()
            }
        },
        onSearchHitExecuted: { [weak self] hit in
            guard let self else { return }
            if hit.id.hasPrefix("flow.workflow.") {
                let rawID = String(hit.id.dropFirst("flow.workflow.".count))
                if let workflowID = UUID(uuidString: rawID), self.isPluginEnabled(FlowPlugin.pluginID) {
                    Task { @MainActor in
                        _ = await self.workflowOrchestrator.runWorkflow(id: workflowID)
                    }
                }
                return
            }
            if hit.group == .clipboard || hit.group == .desk {
                Task { @MainActor in
                    _ = await self.clipboardStore.pasteOrCopyByID(hit.id, yieldFocus: true)
                }
            }
        },
        onToggleMistRequested: { [weak self] enabled in
            self?.setMistEnabled(enabled)
        },
        onPasteToDeskRequested: { [weak self] in
            guard let self, !self.automated else { return }
            Task { @MainActor in
                let added = await self.deskStore.pasteFromSystemPasteboard()
                if let first = added.first {
                    self.islandHost.triggerDeliberateCollect(summary: first.defaultDisplayTitle, sourcePoint: nil, sourceScreenID: nil)
                }
            }
        },
        onShelfItemClicked: { [weak self] item in
            guard let self else { return }
            Task { @MainActor in
                _ = await self.clipboardStore.pasteOrCopyByID(item.id, yieldFocus: true)
            }
        }
    )

    init(automated: Bool) { self.automated = automated; super.init() }

    func text(_ key: String) -> String { ShellL10n.text(key, language: state.language) }

    func launch() {
        disabledPluginIDs = settingsStore.current.disabledPluginIDs
        activeWorkspaceProfile = settingsStore.current.activeProfile
        accentMaterial = JadeMaterial(rawValue: settingsStore.current.accentMaterialRawValue) ?? .imperialEmerald
        islandHost.setAccentMaterial(accentMaterial)
        weftHost.setAccentMaterial(accentMaterial)
        let savedSettings = settingsStore.current.userSettings
        deskStore.copyExternalFilesOnImport = savedSettings.deskCopyExternalFilesOnImport
        deskStore.setAutoRuleSuggestionsEnabled(savedSettings.deskAutoRuleSuggestionsEnabled)
        captureCoordinator.autoHangToWeft = savedSettings.captureAutoHangToWeft
        islandHost.applyGoldRimSettings(savedSettings)
        weftHost.applySettings(savedSettings)
        syncScreenshotWatcher(enabled: savedSettings.watchSystemScreenshotsEnabled)
        let initialLanguage = settingsStore.current.language
        if initialLanguage != state.language {
            _ = state.apply(.chooseLanguage(initialLanguage))
        }
        menus.install()
        wirePluginCallbacks()
        startObservingTaskEngine()
        islandHost.install(liveMonitoring: !automated)
        weftHost.install(liveMonitoring: !automated)
        if !settingsStore.current.customShortcuts.isEmpty {
            islandHost.applyCustomShortcuts(settingsStore.current.customShortcuts)
        }
        Task { @MainActor [weak self] in
            await self?.activateCorePlugins()
        }
    }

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
        }
        activeWorkspaceProfile = nil
        let updatedDisabled = disabledPluginIDs
        _ = try? settingsStore.update { prefs in
            prefs.disabledPluginIDs = updatedDisabled
            prefs.activeProfile = nil
        }
        do {
            try await pluginRegistry.setEnabled(enabled, id: pluginID)
        } catch {
            // Plugin may not have been registered in an isolated unit harness.
        }
        syncIslandWorkflowCommands()
        menus.relabel()
    }

    func applyWorkspaceProfile(_ profile: WorkspaceProfile) async {
        activeWorkspaceProfile = profile
        disabledPluginIDs = profile.disabledPluginIDs
        _ = try? settingsStore.update { prefs in
            prefs.activeProfile = profile
            prefs.disabledPluginIDs = profile.disabledPluginIDs
        }
        let optionalIDs = [
            ClipboardPlugin.pluginID,
            CapturePlugin.pluginID,
            FlowPlugin.pluginID,
            ArchiveConvertPlugin.pluginID
        ]
        for id in optionalIDs {
            let shouldEnable = !profile.disabledPluginIDs.contains(id)
            try? await pluginRegistry.setEnabled(shouldEnable, id: id)
        }
        setMistEnabled(profile.enablesMistShield)
        syncIslandWorkflowCommands()
        menus.relabel()
    }

    func sendSelectionToFlow(_ assetIDs: Set<UUID>) {
        guard !assetIDs.isEmpty, isPluginEnabled(FlowPlugin.pluginID) else { return }
        flowRunner.stageAssets(assetIDs)
        workflowOrchestrator.stageAssets(assetIDs)
        selectedHubTab = .flow
        apply(.openHub)
    }

    func acceptFlowRuleSuggestion(_ suggestion: FlowRuleSuggestion) {
        deskStore.dismissRuleSuggestion()
        let ids = Set(suggestion.assetIDs)
        flowRunner.stageAssets(ids)
        workflowOrchestrator.stageAssets(ids)
        flowRunner.selectedPreset = suggestion.targetPreset
        guard isPluginEnabled(FlowPlugin.pluginID) else { return }
        selectedHubTab = .flow
        apply(.openHub)
    }

    func disableAutoRuleSuggestions() {
        var updated = settingsStore.current.userSettings
        updated.deskAutoRuleSuggestionsEnabled = false
        updateClipboardSettings(updated)
    }

    func updateClipboardSettings(_ next: UserSettings) {
        let updated = try? settingsStore.update { prefs in
            prefs.userSettings = next
        }
        let effective = updated?.userSettings ?? next
        deskStore.copyExternalFilesOnImport = effective.deskCopyExternalFilesOnImport
        deskStore.setAutoRuleSuggestionsEnabled(effective.deskAutoRuleSuggestionsEnabled)
        captureCoordinator.autoHangToWeft = effective.captureAutoHangToWeft
        islandHost.applyGoldRimSettings(effective)
        weftHost.applySettings(effective)
        syncScreenshotWatcher(enabled: effective.watchSystemScreenshotsEnabled)
        Task { @MainActor [weak self] in
            await self?.clipboardStore.applySettings(effective)
        }
    }

    private func syncScreenshotWatcher(enabled: Bool) {
        guard !automated, enabled else {
            screenshotWatcher.stop()
            return
        }
        guard !screenshotWatcher.isWatching else { return }
        _ = screenshotWatcher.start { [weak self] fileURL in
            guard let self else { return }
            Task { @MainActor in
                if await self.clipboardStore.ingestScreenshotFile(fileURL) != nil {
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
        let status = islandHost.rebindShortcut(combination, for: action)
        if case .registered(let registeredCombo) = status {
            _ = try? settingsStore.update { prefs in
                prefs.customShortcuts[action] = registeredCombo
            }
        } else if status == .unassigned {
            _ = try? settingsStore.update { prefs in
                prefs.customShortcuts.removeValue(forKey: action)
            }
        }
        return status
    }

    func resetShortcuts() {
        islandHost.resetShortcutsToDefaults()
        _ = try? settingsStore.update { prefs in
            prefs.customShortcuts.removeAll()
        }
    }

    func syncIslandShelf() {
        var seen: Set<UUID> = []
        var combined: [WeaveAsset] = []
        for asset in deskStore.items where seen.insert(asset.id).inserted {
            combined.append(asset)
        }
        for asset in clipboardStore.items where seen.insert(asset.id).inserted {
            combined.append(asset)
        }
        combined.sort { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }

        var thumbs: [String: NSImage] = [:]
        var sourceIcons: [String: NSImage] = [:]
        let shelfItems = combined.prefix(8).map { asset -> IslandShelfItem in
            let idString = asset.id.uuidString
            if let image = deskStore.thumbnails[asset.id] ?? clipboardStore.thumbnails[asset.id] {
                thumbs[idString] = image
            } else if asset.kind == .image {
                deskStore.ensureThumbnail(for: asset)
                clipboardStore.ensureThumbnail(for: asset)
            }
            let filePath: String? = {
                if case .externalReference(_, let lastKnownPath) = asset.payloadLocation {
                    return deskStore.resolveExternalFileURL(for: asset)?.path ?? lastKnownPath
                }
                return nil
            }()
            var resolvedAppName: String? = nil
            if let bundleID = asset.sourceBundleID, !bundleID.isEmpty {
                let info = SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: bundleID)
                resolvedAppName = info.displayName
                if let icon = info.icon {
                    sourceIcons[idString] = icon
                }
            }
            return IslandShelfItem(
                id: idString,
                kind: asset.kind,
                title: asset.defaultDisplayTitle,
                subtitle: ClipboardStore.formattedByteCount(asset.byteCount),
                assetUUID: asset.id,
                previewText: asset.readableText ?? asset.ocrText,
                filePath: filePath,
                isPinned: asset.isPinned,
                sourceBundleID: asset.sourceBundleID,
                sourceAppName: resolvedAppName
            )
        }
        islandHost.updateShelf(
            items: shelfItems,
            thumbnails: thumbs,
            sourceIcons: sourceIcons,
            clipboardCount: clipboardStore.totalClipboardCount,
            deskCount: deskStore.totalDeskCount
        )
    }

    /// Merges deduplicated clipboard & desk assets (including screenshots) onto the top-edge Golden Weft (`金纬`, `CLP-14`).
    func syncWeftAssets() {
        var mergedByID: [UUID: WeaveAsset] = [:]
        for asset in clipboardStore.items {
            mergedByID[asset.id] = asset
        }
        for asset in deskStore.items {
            if let existing = mergedByID[asset.id] {
                var combined = existing
                combined.scopes = existing.scopes.union(asset.scopes)
                combined.isPinned = existing.isPinned || asset.isPinned
                combined.updatedAt = max(existing.updatedAt, asset.updatedAt)
                mergedByID[asset.id] = combined
            } else {
                mergedByID[asset.id] = asset
            }
        }
        let combinedList = Array(mergedByID.values)
        weftHost.updateAssets(combinedList)

        if let newestDate = combinedList.map(\.updatedAt).max() {
            if let previous = lastWeftTopUpdatedAt, newestDate > previous {
                islandHost.triggerGoldRimPulse()
                weftHost.triggerBreeze()
            }
            lastWeftTopUpdatedAt = newestDate
        }
    }

    /// Pins any hanging image or text artifact as a floating `青玉贴屏` window linked to the Golden Weft (`CLP-17`, ADR-018 #4).
    func holdAssetOnScreen(_ asset: WeaveAsset) async {
        if jadePinManager.isHeld(asset.id) {
            jadePinManager.unpin(assetID: asset.id)
            return
        }
        if asset.kind == .image {
            var resolvedImage: NSImage?
            if case .managedBlob(let blobID, let ext) = asset.payloadLocation,
               let data = try? await clipboardStore.repository.readManagedBlob(id: blobID, fileExtension: ext) {
                resolvedImage = NSImage(data: data)
            }
            if resolvedImage == nil {
                resolvedImage = clipboardStore.thumbnails[asset.id] ?? deskStore.thumbnails[asset.id]
            }
            if let resolvedImage {
                jadePinManager.pin(assetID: asset.id, payload: .image(resolvedImage), presentWindow: !automated)
                return
            }
        }
        let body = asset.readableText ?? asset.defaultSearchableText
        jadePinManager.pin(
            assetID: asset.id,
            payload: .text(
                title: asset.defaultDisplayTitle,
                body: body.isEmpty ? asset.defaultDisplayTitle : body,
                onCopy: { [weak self] text in
                    _ = self?.clipboardStore.copyText(text)
                }
            ),
            presentWindow: !automated
        )
    }

    func activateCorePlugins() async {
        for plugin in [deskPlugin as any WeavePlugin, flowPlugin, clipboardPlugin, capturePlugin, archiveConvertPlugin] {
            do {
                try await pluginRegistry.register(plugin)
                if plugin.manifest.canDisable && disabledPluginIDs.contains(plugin.manifest.id) {
                    try? await pluginRegistry.deactivate(id: plugin.manifest.id, markDisabled: true)
                }
            } catch PluginRegistryError.duplicatePluginID {
                // Already registered.
            } catch {
                // Single plugin registration failure never breaks shell startup.
            }
        }
        _ = await pluginRegistry.activateAllEnabled()
        syncIslandWorkflowCommands()
        if !automated {
            Task { @MainActor [weak self] in
                await self?.performStartupSelfHeal()
            }
        }
    }

    func performStartupSelfHeal() async {
        let repo = clipboardStore.repository
        _ = try? await repo.verifyAndHealIndex()
        _ = try? await repo.enforceRetention(settings: settingsStore.current.userSettings)
        _ = try? await repo.reconcileOrphanedBlobs()
        let activeAssets = (try? await repo.query(AssetQuery())) ?? []
        _ = await thumbnailService.reconcileOrphanedThumbnails(keeping: activeAssets)
    }

    func buildDiagnosticJSON() async -> String {
        let repo = clipboardStore.repository
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let schema = (try? await repo.schemaVersion()) ?? SQLiteAssetRepository.currentSchemaVersion
        let clipSummary = try? await repo.summaryCounts(scope: .clipboardHistory)
        let deskSummary = try? await repo.summaryCounts(scope: .deskResident)
        let activeIDs = await pluginRegistry.snapshots()
            .filter(\.state.isActive)
            .map(\.id)
        let snapshot = DiagnosticSnapshot(
            appVersion: version,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            storageMode: repo.mode == .memoryOnly ? "memoryOnly" : "persistent",
            schemaVersion: schema,
            activePluginIDs: activeIDs,
            clipboardItemCount: clipSummary?.totalCount ?? 0,
            deskItemCount: deskSummary?.totalCount ?? 0,
            customWorkflowCount: workflowOrchestrator.workflows.count,
            mistShieldEnabled: clipboardStore.mistEnabled
        )
        return DiagnosticReportBuilder.buildJSON(snapshot)
    }

    func syncIslandWorkflowCommands() {
        guard isPluginEnabled(FlowPlugin.pluginID) else {
            islandHost.registerPluginCommands([])
            return
        }
        let items = workflowOrchestrator.workflows.map { wf in
            IslandSearchItem(
                id: "flow.workflow.\(wf.id.uuidString)",
                group: .command,
                title: wf.name,
                body: "weave flow studio workflow",
                kindLabel: "Flow"
            )
        }
        islandHost.registerPluginCommands(items)
    }

    func deactivatePluginsForTeardown() async {
        await pluginRegistry.deactivateAll()
    }

    func setAccentMaterial(_ material: JadeMaterial) {
        accentMaterial = material
        islandHost.setAccentMaterial(material)
        weftHost.setAccentMaterial(material)
        if !automated {
            _ = try? settingsStore.update { prefs in
                prefs.accentMaterialRawValue = material.rawValue
            }
        }
    }

    func setMistEnabled(_ enabled: Bool) {
        let changed = clipboardStore.mistEnabled != enabled
        clipboardStore.setMistEnabled(enabled)
        deskStore.setMistEnabled(enabled)
        islandHost.setMistEnabled(enabled)
        weftHost.setMistEnabled(enabled)
        if changed {
            _ = voiceOverAnnouncer.announce(text("island.action.mist"))
        }
    }

    func apply(_ action: ShellAction) {
        for effect in state.apply(action) {
            switch effect {
            case .showHub: windows.showHub(activate: !automated)
            case .showSettings: windows.showSettings(activate: !automated)
            case .closeHub: windows.closeHub()
            case .closeSettings: windows.closeSettings()
            case .relabel:
                if !automated {
                    let chosen = state.language
                    _ = try? settingsStore.update { prefs in
                        prefs.language = chosen
                    }
                }
                menus.relabel()
                windows.relabel()
                islandHost.relabel()
                weftHost.relabel()
                clipboardStore.refreshLocalizedOutputs()
                syncIslandShelf()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let records = await self.taskEngine.currentSnapshots()
                    self.syncIslandTasks(records)
                }
            case .terminate:
                cleanUp()
                // The smoke owner must record its result before stopping the run loop.
                if !automated { NSApp.terminate(nil) }
            }
        }
    }

    @objc func toggleIsland(_ sender: Any?) { islandHost.toggleFromUserAction() }
    @objc func captureRegion(_ sender: Any?) {
        guard !automated, isPluginEnabled(CapturePlugin.pluginID) else { return }
        _ = captureCoordinator.beginInteractiveCapture()
    }
    @objc func openHub(_ sender: Any?) { apply(.openHub) }
    @objc func openSettings(_ sender: Any?) { apply(.openSettings) }
    @objc func quit(_ sender: Any?) { apply(.quit) }

    func cleanUp() {
        taskStreamObserver?.cancel()
        taskStreamObserver = nil
        captureCoordinator.shutDown()
        clipboardStore.stopMonitoring()
        deskStore.stopObservingTasks()
        flowRunner.stopObservingTasks()
        archiveConvertStore.stopObservingTasks()
        screenshotWatcher.stop()
        weftHost.shutDown()
        jadePinManager.dismissAll()
        islandHost.shutDown()
        windows.shutDown()
        menus.uninstall()
        Task { [pluginRegistry] in
            await pluginRegistry.deactivateAll()
        }
    }

    func finishAutomation() { if automated { stopRunLoop() } }

    private func startObservingTaskEngine() {
        guard taskStreamObserver == nil else { return }
        let stream = taskEngine.snapshots()
        taskStreamObserver = Task { @MainActor [weak self] in
            for await records in stream {
                guard !Task.isCancelled, let self else { break }
                self.syncIslandTasks(records)
            }
        }
    }

    private func syncIslandTasks(_ records: [TaskRecord]) {
        let visibleRecords = records.filter { !$0.state.isTerminal || $0.state == .failed }
        let models = visibleRecords.prefix(5).map { record in
            TaskProgressDisplayModel(record: record, title: taskDisplayTitle(for: record.kind))
        }
        islandHost.updateTasks(models)
    }

    private func taskDisplayTitle(for kind: String) -> String {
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

    private func lookupAsset(id: UUID) -> WeaveAsset? {
        deskStore.items.first(where: { $0.id == id })
            ?? clipboardStore.items.first(where: { $0.id == id })
    }

    private func wirePluginCallbacks() {
        islandHost.onWeftRevealRequested = { [weak self] screen, openSearch in
            guard let self else { return }
            self.syncWeftAssets()
            self.weftHost.reveal(on: screen, openSearch: openSearch, ignoreFullScreenCheck: openSearch)
        }
        islandHost.onWeftDismissRequested = { [weak self] in
            self?.weftHost.dismiss()
        }
        islandHost.onPointerSampledForWeft = { [weak self] location, insideIsland in
            self?.weftHost.handlePointerSample(location: location, insideIslandZone: insideIsland)
        }
        islandHost.onFilesHungToWeft = { [weak self] urls in
            guard let self else { return }
            Task { @MainActor in
                _ = await self.deskStore.ingestDroppedURLs(urls)
                await self.clipboardStore.reload()
                self.syncIslandShelf()
                self.syncWeftAssets()
                self.weftHost.triggerBreeze()
                self.islandHost.triggerGoldRimPulse()
            }
        }
        islandHost.onCancelTask = { [weak self] id in
            await self?.taskEngine.cancel(id: id)
        }
        islandHost.onTogglePasteQueueRequested = { [weak self] in
            self?.clipboardStore.togglePasteQueue()
        }
        islandHost.onClearPasteQueueRequested = { [weak self] in
            self?.clipboardStore.clearPasteQueue()
        }
        islandHost.onShelfCopy = { [weak self] id in
            guard let self, let asset = self.lookupAsset(id: id) else { return }
            _ = await self.clipboardStore.pasteOrCopy(asset, plainTextOnly: false, yieldFocus: false)
        }
        islandHost.onShelfTogglePin = { [weak self] id in
            guard let self, let asset = self.lookupAsset(id: id) else { return }
            await self.clipboardStore.togglePin(asset)
            await self.deskStore.reload()
            self.syncIslandShelf()
            self.syncWeftAssets()
        }
        islandHost.onShelfRemove = { [weak self] id in
            guard let self, let asset = self.lookupAsset(id: id) else { return }
            await self.clipboardStore.remove(asset)
            await self.deskStore.reload()
            self.syncIslandShelf()
            self.syncWeftAssets()
        }
        islandHost.onShelfPromoteToDesk = { [weak self] id in
            guard let self, let asset = self.lookupAsset(id: id) else { return }
            await self.clipboardStore.promoteToDesk(asset)
            await self.deskStore.reload()
            self.syncIslandShelf()
            self.syncWeftAssets()
        }
        islandHost.onShelfQuickLook = { [weak self] id in
            guard let self, let asset = self.lookupAsset(id: id) else { return }
            _ = await self.clipboardStore.previewWithQuickLook(asset)
        }
        islandHost.makeShelfDragProvider = { [weak self] id in
            guard let self, let asset = self.lookupAsset(id: id) else {
                return NSItemProvider()
            }
            return self.clipboardStore.makeDragItemProvider(for: asset)
        }
        jadePinManager.onHeldAssetIDsChanged = { [weak self] ids in
            self?.weftHost.setHeldAssetIDs(ids)
        }

        weftHost.onBeforeReveal = { [weak self] in
            self?.islandHost.collapseForExternalStage()
        }
        weftHost.onVisibilityChanged = { [weak self] visible in
            self?.islandHost.setWeftVisible(visible)
        }
        weftHost.onCopyAsset = { [weak self] asset, plainTextOnly, yieldFocus in
            guard let self else { return .copiedOnly }
            return await self.clipboardStore.pasteOrCopy(asset, plainTextOnly: plainTextOnly, yieldFocus: yieldFocus)
        }
        weftHost.onCopyText = { [weak self] text in
            self?.clipboardStore.copyText(text) ?? false
        }
        weftHost.onTogglePin = { [weak self] asset in
            guard let self else { return }
            await self.clipboardStore.togglePin(asset)
            await self.deskStore.reload()
            self.syncWeftAssets()
        }
        weftHost.onRemoveAsset = { [weak self] asset in
            guard let self else { return }
            await self.clipboardStore.remove(asset)
            await self.deskStore.reload()
            self.syncWeftAssets()
        }
        weftHost.onRestoreAssets = { [weak self] assets in
            guard let self else { return }
            for asset in assets {
                _ = try? await self.clipboardStore.repository.upsert(
                    asset,
                    title: asset.defaultDisplayTitle,
                    searchText: asset.defaultSearchableText
                )
            }
            await self.clipboardStore.reload()
            await self.deskStore.reload()
            self.syncWeftAssets()
        }
        weftHost.onPromoteToDesk = { [weak self] asset in
            guard let self else { return }
            await self.clipboardStore.promoteToDesk(asset)
            await self.deskStore.reload()
            self.syncWeftAssets()
        }
        weftHost.onExtractOCR = { [weak self] asset in
            guard let self else { return nil }
            let result = await self.clipboardStore.extractTextFromImage(asset, copyToPasteboard: true)
            self.syncWeftAssets()
            return result
        }
        weftHost.onUpdateText = { [weak self] asset, nextText in
            guard let self else { return }
            _ = await self.clipboardStore.updateTextAsset(asset, newText: nextText, saveAsNew: false)
            self.syncWeftAssets()
        }
        weftHost.onApplyTransform = { [weak self] kind, asset in
            guard let self else { return nil }
            return await self.clipboardStore.applyTransform(kind, to: asset, replaceInPlace: false)
        }
        weftHost.onQuickLook = { [weak self] asset in
            guard let self else { return }
            _ = await self.clipboardStore.previewWithQuickLook(asset)
        }
        weftHost.onOpenInHub = { [weak self] asset in
            guard let self else { return }
            self.selectedHubTab = asset.scopes.contains(.clipboardHistory) ? .clipboard : .desk
            self.apply(.openHub)
        }
        weftHost.onDropExternalFiles = { [weak self] urls in
            guard let self else { return }
            _ = await self.deskStore.ingestDroppedURLs(urls)
            await self.clipboardStore.reload()
            self.syncWeftAssets()
            self.weftHost.triggerBreeze()
        }
        weftHost.onHoldOnScreen = { [weak self] asset in
            guard let self else { return }
            await self.holdAssetOnScreen(asset)
        }
        weftHost.makeDragProvider = { [weak self] asset in
            guard let self else { return NSItemProvider(object: asset.defaultDisplayTitle as NSString) }
            return self.clipboardStore.makeDragItemProvider(for: asset)
        }
        weftHost.thumbnailProvider = { [weak self] id in
            guard let self else { return nil }
            return self.clipboardStore.thumbnails[id] ?? self.deskStore.thumbnails[id]
        }
        weftHost.requestThumbnail = { [weak self] asset in
            guard let self else { return }
            self.clipboardStore.ensureThumbnail(for: asset)
            self.deskStore.ensureThumbnail(for: asset)
        }

        clipboardStore.onSearchCatalogUpdated = { [weak self] items in
            self?.islandHost.registerSearchItems(items)
            self?.syncIslandShelf()
            self?.syncWeftAssets()
        }
        deskStore.onItemsChanged = { [weak self] in
            self?.syncIslandShelf()
            self?.syncWeftAssets()
        }
        clipboardStore.onWingClaimChanged = { [weak self] claim in
            guard let self else { return }
            if let claim {
                self.islandHost.submitWingClaim(claim)
            } else {
                self.islandHost.withdrawWingClaims(forPluginID: ClipboardPlugin.pluginID)
            }
        }
        clipboardStore.onQueueChanged = { [weak self] queue in
            self?.weftHost.setQueueOrdinals(queue.ordinalByAssetID)
            self?.islandHost.updatePasteQueue(active: queue.isActive, count: queue.count, mode: queue.mode)
        }
        clipboardStore.onQueueWingClaimChanged = { [weak self] claim in
            guard let self else { return }
            if let claim {
                self.islandHost.submitWingClaim(claim)
            } else {
                self.islandHost.withdrawWingClaims(forPluginID: "builtin.clipboard.queue")
            }
        }
        clipboardStore.onDeliberateCollect = { [weak self] summary in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
            }
            self.islandHost.triggerDeliberateCollect(summary: summary, sourcePoint: nil, sourceScreenID: nil)
        }
        clipboardStore.onRepositoryChanged = { [weak self] repo in
            guard let self else { return }
            self.captureCoordinator.replaceRepository(repo)
            self.flowRunner.replaceRepository(repo)
            self.workflowOrchestrator.replaceRepository(repo)
            self.archiveConvertStore.replaceRepository(repo)
            Task { @MainActor in
                await self.deskStore.replaceRepository(repo)
            }
        }
        flowRunner.onWritePasteboardText = { text in
            CaptureCoordinator.defaultTextPasteboardWrite(text)
        }
        flowRunner.onAssetsProduced = { [weak self] produced in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
            }
            if let first = produced.first {
                self.islandHost.triggerDeliberateCollect(
                    summary: first.defaultDisplayTitle,
                    sourcePoint: nil,
                    sourceScreenID: nil,
                    assetUUID: first.id,
                    kind: first.kind,
                    thumbnail: self.deskStore.thumbnails[first.id] ?? self.clipboardStore.thumbnails[first.id],
                    isPinned: first.isPinned
                )
                _ = self.voiceOverAnnouncer.announce(
                    self.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : first.defaultDisplayTitle
                )
            }
        }
        workflowOrchestrator.onWritePasteboardText = { text in
            CaptureCoordinator.defaultTextPasteboardWrite(text)
        }
        workflowOrchestrator.onAssetsProduced = { [weak self] produced in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
            }
            if let first = produced.first {
                self.islandHost.triggerDeliberateCollect(
                    summary: first.defaultDisplayTitle,
                    sourcePoint: nil,
                    sourceScreenID: nil,
                    assetUUID: first.id,
                    kind: first.kind,
                    thumbnail: self.deskStore.thumbnails[first.id] ?? self.clipboardStore.thumbnails[first.id],
                    isPinned: first.isPinned
                )
                _ = self.voiceOverAnnouncer.announce(
                    self.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : first.defaultDisplayTitle
                )
            }
        }
        workflowOrchestrator.onWorkflowsChanged = { [weak self] _ in
            self?.syncIslandWorkflowCommands()
        }
        archiveConvertStore.onAssetsProduced = { [weak self] produced in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
            }
            if let first = produced.first {
                self.islandHost.triggerDeliberateCollect(
                    summary: first.defaultDisplayTitle,
                    sourcePoint: nil,
                    sourceScreenID: nil,
                    assetUUID: first.id,
                    kind: first.kind,
                    thumbnail: self.deskStore.thumbnails[first.id] ?? self.clipboardStore.thumbnails[first.id],
                    isPinned: first.isPinned
                )
                _ = self.voiceOverAnnouncer.announce(
                    self.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : first.defaultDisplayTitle
                )
            }
        }
        captureCoordinator.onAssetCollected = { [weak self] asset, region in
            guard let self else { return }
            let centerPoint = CGPoint(x: region.globalPointsRect.midX, y: region.globalPointsRect.midY)
            Task { @MainActor in
                var previewThumb = self.deskStore.thumbnails[asset.id] ?? self.clipboardStore.thumbnails[asset.id]
                if previewThumb == nil,
                   case .managedBlob(let blobID, let ext) = asset.payloadLocation,
                   let data = try? await self.clipboardStore.repository.blobStore.readBlob(id: blobID, fileExtension: ext) {
                    previewThumb = NSImage(data: data)
                }
                self.islandHost.triggerDeliberateCollect(
                    summary: asset.defaultDisplayTitle,
                    sourcePoint: centerPoint,
                    sourceScreenID: region.displayID,
                    assetUUID: asset.id,
                    kind: asset.kind,
                    thumbnail: previewThumb,
                    isPinned: asset.isPinned
                )
                self.islandHost.triggerGoldRimPulse()
                self.weftHost.triggerBreeze()
                await self.deskStore.reload()
                self.syncIslandShelf()
                self.syncWeftAssets()
            }
        }
        captureCoordinator.onTextExtracted = { [weak self] _ in
            guard let self else { return }
            self.islandHost.triggerDeliberateCollect(
                summary: self.text("capture.ocr.copied"),
                sourcePoint: nil,
                sourceScreenID: nil
            )
        }
    }

    private func stopRunLoop() {
        NSApp.stop(nil)
        if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                         timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(wake, atStart: false)
        }
    }
}
