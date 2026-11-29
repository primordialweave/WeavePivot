import AppKit
import Observation
import os

/// Composition/lifecycle root connecting Shell, `PluginRegistry`, `WeaveKernel/StageHosts`, and V0.1 plugins.
@MainActor
@Observable
final class ApplicationController: NSObject {
    /// The only property the SwiftUI shell views observe for shell lifecycle & language.
    private(set) var state = ShellState()
    private(set) var disabledPluginIDs: Set<String> = []
    private(set) var activeWorkspaceProfile: WorkspaceProfile?
    private(set) var accentMaterial: JadeMaterial = .imperialEmerald
    private(set) var isStorageDegraded = false
    private(set) var storageDegradedReason: String?
    var selectedHubTab: ShellHubSidebarTab = .desk
    var flowWorkspaceMode: FlowWorkspaceMode = .studio
    let automated: Bool
    @ObservationIgnored var exitCode: Int32 = 0
    @ObservationIgnored lazy var pluginRegistry = PluginRegistry()
    @ObservationIgnored private var pluginIntentGeneration: UInt64 = 0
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
            let directPaste = DirectPasteService(lastExternalPIDProvider: { [weak self] in
                guard let target = self?.lastExternalApplication, !target.isTerminated else { return nil }
                return target.processIdentifier
            })
            return try ClipboardStore.makeDefault(
                memoryOnly: !savedSettings.clipboardPersistenceEnabled,
                board: .general,
                settings: savedSettings,
                deskRepository: try ClipboardStore.makePersistentDeskRepository(),
                thumbnailService: thumbnailService,
                autoOCRImages: true,
                directPasteService: directPaste,
                localize: localizer
            )
        } catch {
            let redacted = LogRedactor.redact(String(describing: error))
            Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                .error("Persistent storage initialization failed; falling back to memory-only mode: \(redacted, privacy: .public)")
            self.isStorageDegraded = true
            self.storageDegradedReason = redacted
            let fallbackBoard: NSPasteboard = automated
                ? NSPasteboard(
                    name: NSPasteboard.Name("com.willxue.pw.weavepivot.fallback.\(ProcessInfo.processInfo.processIdentifier)")
                )
                : .general
            let directPaste = DirectPasteService(lastExternalPIDProvider: { [weak self] in
                guard let target = self?.lastExternalApplication, !target.isTerminated else { return nil }
                return target.processIdentifier
            })
            return ClipboardStore.makeMemoryFallback(
                board: fallbackBoard,
                settings: settingsStore.current.userSettings,
                thumbnailService: thumbnailService,
                autoOCRImages: !automated,
                directPasteService: directPaste,
                degradedReason: redacted,
                localize: { [weak self] key in self?.text(key) ?? key }
            )
        }
    }()

    @ObservationIgnored lazy var deskStore = DeskStore(
        repository: clipboardStore.deskRepository,
        taskEngine: taskEngine,
        thumbnailService: thumbnailService,
        localize: { [weak self] key in self?.text(key) ?? key }
    )

    @ObservationIgnored lazy var captureCoordinator: CaptureCoordinator = {
        let imageWriter: @MainActor (Data, CGImage) -> Void = { [weak self] pngData, cgImage in
            guard let self else {
                CaptureCoordinator.defaultPasteboardWrite(pngData: pngData, cgImage: cgImage)
                return
            }
            self.writeSuppressedImageToPasteboard(pngData: pngData, cgImage: cgImage)
        }
        let textWriter: @MainActor (String) -> Void = { [weak self] text in
            guard let self else {
                CaptureCoordinator.defaultTextPasteboardWrite(text)
                return
            }
            self.writeSuppressedTextToPasteboard(text)
        }
        if automated {
            let noOp = NoOpAutomatedCaptureBroker()
            return CaptureCoordinator(
                repository: clipboardStore.deskRepository,
                taskEngine: taskEngine,
                permissionProvider: noOp,
                capturer: noOp,
                pasteboardWriter: imageWriter,
                textPasteboardWriter: textWriter,
                localize: { [weak self] key in self?.text(key) ?? key }
            )
        }
        return CaptureCoordinator(
            repository: clipboardStore.deskRepository,
            taskEngine: taskEngine,
            permissionProvider: SystemScreenCapturePermissionProvider(),
            capturer: SystemScreenCaptureBroker(),
            pasteboardWriter: imageWriter,
            textPasteboardWriter: textWriter,
            localize: { [weak self] key in self?.text(key) ?? key }
        )
    }()

    /// Writes plain text to the active pasteboard while suppressing immediate self-recollection (`CR-09`).
    func writeSuppressedTextToPasteboard(_ text: String, currentHostOnly: Bool = true) {
        let broker = clipboardStore.broker
        let options: NSPasteboard.ContentsOptions = currentHostOnly ? [.currentHostOnly] : []
        broker.board.prepareForNewContents(with: options)
        _ = broker.board.setString(text, forType: .string)
        broker.suppressCurrent()
    }

    /// Writes a PNG/TIFF image to the active pasteboard while suppressing immediate self-recollection (`CR-09`).
    func writeSuppressedImageToPasteboard(pngData: Data, cgImage: CGImage, currentHostOnly: Bool = true) {
        let broker = clipboardStore.broker
        let options: NSPasteboard.ContentsOptions = currentHostOnly ? [.currentHostOnly] : []
        broker.board.prepareForNewContents(with: options)
        let item = NSPasteboardItem()
        item.setData(pngData, forType: .png)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        if let tiff = rep.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        _ = broker.board.writeObjects([item])
        broker.suppressCurrent()
    }

    @ObservationIgnored lazy var clipboardPlugin = ClipboardPlugin(
        store: clipboardStore,
        liveMonitoring: !automated
    )
    @ObservationIgnored lazy var deskPlugin = DeskPlugin(store: deskStore)
    @ObservationIgnored lazy var capturePlugin = CapturePlugin(coordinator: captureCoordinator)
    @ObservationIgnored lazy var flowRunner = FlowPresetRunner(
        repository: clipboardStore.deskRepository,
        taskEngine: taskEngine
    )
    @ObservationIgnored lazy var workflowStore = WorkflowPersistenceStore(
        mode: automated ? .ephemeral : .persistent(fileURL: WorkflowPersistenceStore.defaultFileURL())
    )
    @ObservationIgnored lazy var workflowOrchestrator = WorkflowOrchestrator(
        repository: clipboardStore.deskRepository,
        store: workflowStore,
        taskEngine: taskEngine
    )
    @ObservationIgnored lazy var flowPlugin = FlowPlugin(runner: flowRunner, orchestrator: workflowOrchestrator)
    @ObservationIgnored lazy var archiveConvertStore = ArchiveConvertStore(
        repository: clipboardStore.deskRepository,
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
    @ObservationIgnored private var lastExternalApplication: NSRunningApplication?
    @ObservationIgnored private var activeAppObserver: NSObjectProtocol?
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
                // `deskStore.ingestDroppedURLs` triggers `deskStore.reload()` -> `onInventoryChanged`,
                // which already refreshes `clipboardStore` without duplicating reloads (`CR-13`).
                _ = await self.deskStore.ingestDroppedURLs(urls)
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
                let scope: RetentionScope = hit.group == .clipboard ? .clipboardHistory : .deskResident
                Task { @MainActor in
                    _ = await self.clipboardStore.pasteOrCopyByID(hit.id, preferredScope: scope, yieldFocus: true)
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
                _ = await self.clipboardStore.pasteOrCopyByID(item.id, preferredScope: item.assetScope, yieldFocus: true)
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
        if let backupURL = settingsStore.recoveredCorruptBackupURL {
            Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                .warning("Settings file was corrupt and preserved at \(LogRedactor.redact(backupURL.path), privacy: .public)")
        }
        let savedPrefs = settingsStore.current
        let savedSettings = savedPrefs.userSettings
        clipboardStore.applyPersistedViewPreferences(
            viewMode: DeskViewMode(rawValue: savedPrefs.clipboardViewModeRawValue) ?? .list,
            isSortReversed: savedPrefs.clipboardSortReversed
        )
        deskStore.applyPersistedViewPreferences(
            viewMode: DeskViewMode(rawValue: savedPrefs.deskViewModeRawValue) ?? .list,
            isSortReversed: savedPrefs.deskSortReversed
        )
        flowWorkspaceMode = FlowWorkspaceMode(rawValue: savedPrefs.flowWorkspaceModeRawValue) ?? .studio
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
        startObservingExternalFrontmostApp()
        startObservingTaskEngine()
        islandHost.install(liveMonitoring: !automated)
        weftHost.install(liveMonitoring: !automated)
        if !settingsStore.current.customShortcuts.isEmpty {
            islandHost.applyCustomShortcuts(settingsStore.current.customShortcuts)
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            if !self.automated {
                self.clipboardStore.quickLookController.cleanUpStagedFiles()
                try? await DeskDragProviderFactory.clearStagedFiles()
                try? await ClipboardDragProviderFactory.clearStagedFiles()
            }
            await self.activateCorePlugins()
            guard !self.automated else { return }
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            AppleVisionOCRService().warmUpIfNeeded()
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
        await reconcilePluginIntent(additionalID: pluginID)
    }

    func applyWorkspaceProfile(_ profile: WorkspaceProfile) async {
        activeWorkspaceProfile = profile
        disabledPluginIDs = profile.disabledPluginIDs
        _ = try? settingsStore.update { prefs in
            prefs.activeProfile = profile
            prefs.disabledPluginIDs = profile.disabledPluginIDs
        }
        setMistEnabled(profile.enablesMistShield)
        await reconcilePluginIntent()
    }

    private func reconcilePluginIntent(additionalID: String? = nil) async {
        pluginIntentGeneration &+= 1
        let generation = pluginIntentGeneration
        syncScreenshotWatcher(enabled: settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
        var optionalIDs = [
            ClipboardPlugin.pluginID,
            CapturePlugin.pluginID,
            FlowPlugin.pluginID,
            ArchiveConvertPlugin.pluginID
        ]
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
        syncScreenshotWatcher(enabled: settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
        syncIslandWorkflowCommands()
        menus.relabel()
    }

    func sendSelectionToFlow(_ assetIDs: Set<UUID>, from scope: RetentionScope) {
        guard !assetIDs.isEmpty, isPluginEnabled(FlowPlugin.pluginID) else { return }
        flowRunner.stageAssets(assetIDs, from: scope)
        workflowOrchestrator.stageAssets(assetIDs, from: scope)
        selectedHubTab = .flow
        apply(.openHub)
    }

    func acceptFlowRuleSuggestion(_ suggestion: FlowRuleSuggestion) {
        deskStore.dismissRuleSuggestion()
        let ids = Set(suggestion.assetIDs)
        flowRunner.stageAssets(ids, from: .deskResident)
        workflowOrchestrator.stageAssets(ids, from: .deskResident)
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
        guard !automated, enabled, isPluginEnabled(ClipboardPlugin.pluginID),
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

    private var overlayAssets: [WeaveAsset] {
        // An asset may have separate clipboard and Desk records in memory-only mode.
        // Keep the complete Desk record so its metadata and payload resolve in the same repository.
        var seen: Set<UUID> = []
        return (clipboardStore.deskItems + clipboardStore.recentClipboard).filter { asset in
            seen.insert(asset.id).inserted
        }
    }

    private func requestThumbnailOnce(for asset: WeaveAsset) {
        guard asset.kind == .image else { return }
        guard deskStore.thumbnails[asset.id] == nil, clipboardStore.thumbnails[asset.id] == nil else { return }
        if asset.scopes.contains(.deskResident) {
            deskStore.ensureThumbnail(for: asset)
        } else {
            clipboardStore.ensureThumbnail(for: asset)
        }
    }

    func syncIslandShelf() {
        let combined = overlayAssets.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        var thumbs: [String: NSImage] = [:]
        var sourceIcons: [String: NSImage] = [:]
        let shelfItems = combined.prefix(8).map { asset -> IslandShelfItem in
            let idString = asset.id.uuidString
            if let image = deskStore.thumbnails[asset.id] ?? clipboardStore.thumbnails[asset.id] {
                thumbs[idString] = image
            } else if asset.kind == .image {
                requestThumbnailOnce(for: asset)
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
                assetScope: asset.scopes.contains(.deskResident) ? .deskResident : .clipboardHistory,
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
        let combinedList = overlayAssets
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
               let data = try? await clipboardStore.repository(for: asset).readManagedBlob(id: blobID, fileExtension: ext) {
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
        syncScreenshotWatcher(enabled: settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
        syncIslandWorkflowCommands()
        if !automated {
            Task { @MainActor [weak self] in
                await self?.performStartupSelfHeal()
            }
        }
    }

    func performStartupSelfHeal() async {
        let clipRepo = clipboardStore.repository
        let deskRepo = clipboardStore.deskRepository
        _ = try? await deskRepo.verifyAndHealIndex()
        _ = try? await clipRepo.enforceRetention(settings: settingsStore.current.userSettings)
        _ = try? await deskRepo.reconcileOrphanedBlobs()
        if clipRepo !== deskRepo {
            _ = try? await clipRepo.reconcileOrphanedBlobs()
        }
        if let persistedAssets = try? await deskRepo.query(AssetQuery()) {
            _ = await thumbnailService.reconcileOrphanedThumbnails(keeping: persistedAssets)
        }
    }

    func buildDiagnosticJSON() async -> String {
        let repo = clipboardStore.repository
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let schema = (try? await repo.schemaVersion()) ?? SQLiteAssetRepository.currentSchemaVersion
        let clipSummary = try? await repo.summaryCounts(scope: .clipboardHistory)
        let deskSummary = try? await clipboardStore.deskRepository.summaryCounts(scope: .deskResident)
        let activeIDs = await pluginRegistry.snapshots()
            .filter(\.state.isActive)
            .map(\.id)
        let snapshot = DiagnosticSnapshot(
            appVersion: version,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            storageMode: repo.mode == .memoryOnly ? "memoryOnly" : "persistent",
            isStorageDegraded: isStorageDegraded,
            storageDegradedReason: storageDegradedReason,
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

    func setFlowWorkspaceMode(_ mode: FlowWorkspaceMode) {
        guard flowWorkspaceMode != mode else { return }
        flowWorkspaceMode = mode
        if !automated {
            _ = try? settingsStore.update { prefs in
                prefs.flowWorkspaceModeRawValue = mode.rawValue
            }
        }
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
                if automated {
                    cleanUp()
                } else {
                    NSApp.terminate(nil)
                }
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

    private var hasCleanedUpSync = false
    private var asyncCleanupTask: Task<Void, Never>?

    func cleanUp() {
        performSynchronousCleanup()
        if asyncCleanupTask == nil {
            asyncCleanupTask = makeAsyncCleanupTask()
        }
    }

    /// Awaits asynchronous teardown (temp staging cleanup + plugin deactivation) before terminating the process.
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

    private func performSynchronousCleanup() {
        guard !hasCleanedUpSync else { return }
        hasCleanedUpSync = true
        taskStreamObserver?.cancel()
        taskStreamObserver = nil
        if let activeAppObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activeAppObserver)
            self.activeAppObserver = nil
        }
        captureCoordinator.shutDown()
        clipboardStore.stopMonitoring()
        clipboardStore.quickLookController.cleanUpStagedFiles()
        deskStore.stopObservingTasks()
        flowRunner.stopObservingTasks()
        archiveConvertStore.stopObservingTasks()
        screenshotWatcher.stop()
        weftHost.shutDown()
        jadePinManager.dismissAll()
        islandHost.shutDown()
        windows.shutDown()
        menus.uninstall()
    }

    private func makeAsyncCleanupTask() -> Task<Void, Never> {
        let isAutomated = automated
        let registry = pluginRegistry
        return Task {
            if !isAutomated {
                try? await DeskDragProviderFactory.clearStagedFiles()
                try? await ClipboardDragProviderFactory.clearStagedFiles()
            }
            await registry.deactivateAll()
        }
    }

    func finishAutomation() { if automated { stopRunLoop() } }

    private func startObservingExternalFrontmostApp() {
        guard !automated, activeAppObserver == nil else { return }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        if let current = NSWorkspace.shared.frontmostApplication, current.processIdentifier != selfPID {
            lastExternalApplication = current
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
                if app.processIdentifier != selfPID {
                    self.lastExternalApplication = app
                    if self.weftHost.isRevealed, !self.weftHost.isSearchActive,
                       WeaveWeftFullScreenDetector.isFrontmostAppFullScreen() {
                        self.weftHost.dismiss()
                    }
                }
            }
        }
    }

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
        overlayAssets.first { $0.id == id }
    }

    private func wirePluginCallbacks() {
        clipboardStore.onViewPreferencesChanged = { [weak self] mode, reversed in
            guard let self, !self.automated else { return }
            _ = try? self.settingsStore.update { prefs in
                prefs.clipboardViewModeRawValue = mode.rawValue
                prefs.clipboardSortReversed = reversed
            }
        }
        deskStore.onViewPreferencesChanged = { [weak self] mode, reversed in
            guard let self, !self.automated else { return }
            _ = try? self.settingsStore.update { prefs in
                prefs.deskViewModeRawValue = mode.rawValue
                prefs.deskSortReversed = reversed
            }
        }
        clipboardStore.onPassiveCaptureChanged = { [weak self] in
            guard let self else { return }
            // Restarting snapshots existing files before accepting a new delivery.
            self.screenshotWatcher.stop()
            self.syncScreenshotWatcher(enabled: self.settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
        }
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
        islandHost.onShelfCopy = { [weak self] id, scope in
            guard let self, let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else { return }
            _ = await self.clipboardStore.pasteOrCopy(asset, plainTextOnly: false, yieldFocus: false)
        }
        islandHost.onShelfTogglePin = { [weak self] id, scope in
            guard let self, let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else { return }
            await self.clipboardStore.togglePin(asset)
            await self.deskStore.reload()
            self.syncIslandShelf()
            self.syncWeftAssets()
        }
        islandHost.onShelfRemove = { [weak self] id, scope in
            guard let self, let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else { return }
            if asset.scopes.contains(.deskResident) {
                // `deskStore.removeAssets` triggers `deskStore.reload()` -> `onInventoryChanged` -> `clipboardStore.reload()`.
                await self.deskStore.removeAssets(ids: [id])
            } else {
                await self.clipboardStore.remove(asset)
                await self.deskStore.reload()
            }
            self.syncIslandShelf()
            self.syncWeftAssets()
        }
        islandHost.onShelfPromoteToDesk = { [weak self] id, scope in
            guard let self, let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else { return }
            await self.clipboardStore.promoteToDesk(asset)
            await self.deskStore.reload()
            self.syncIslandShelf()
            self.syncWeftAssets()
        }
        islandHost.onShelfQuickLook = { [weak self] id, scope in
            guard let self, let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else { return }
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
        weftHost.isInlineEditSourceAvailable = { [weak self] asset in
            guard let self else { return false }
            let repository = self.clipboardStore.repository(for: asset)
            let scope: RetentionScope = asset.scopes.contains(.deskResident) ? .deskResident : .clipboardHistory
            return try await repository.asset(id: asset.id, in: scope) != nil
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
            self.requestThumbnailOnce(for: asset)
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
        deskStore.onInventoryChanged = { [weak self] in
            Task { @MainActor in
                await self?.clipboardStore.reload()
            }
        }
        deskStore.pasteboardWriter = { [weak self] asset, blobData in
            guard let self else { return false }
            return self.clipboardStore.broker.writeBack(asset: asset, blobData: blobData, currentHostOnly: true)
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
        flowRunner.clipboardInputRepository = { [weak self] in self?.clipboardStore.repository }
        workflowOrchestrator.clipboardInputRepository = { [weak self] in self?.clipboardStore.repository }
        flowRunner.onWritePasteboardText = { [weak self] text in
            if let self {
                self.writeSuppressedTextToPasteboard(text)
            } else {
                CaptureCoordinator.defaultTextPasteboardWrite(text)
            }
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
        workflowOrchestrator.onWritePasteboardText = { [weak self] text in
            if let self {
                self.writeSuppressedTextToPasteboard(text)
            } else {
                CaptureCoordinator.defaultTextPasteboardWrite(text)
            }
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
                   let data = try? await self.deskStore.repository.readManagedBlob(id: blobID, fileExtension: ext) {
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
