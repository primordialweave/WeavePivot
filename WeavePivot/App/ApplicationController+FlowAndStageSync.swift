import AppKit
import EventKit
import Observation
import os
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveCapturePlugin
import WeaveClipboardPlugin
import WeaveDeskPlugin
import WeaveFlowPlugin

/// Composition/lifecycle root connecting Shell, `PluginRegistry`, `WeaveKernel/StageHosts`, and V0.1 plugins.
@MainActor
extension ApplicationController {
    func sendSelectionToFlow(_ assetIDs: Set<UUID>, from scope: RetentionScope) {
        guard !assetIDs.isEmpty, isPluginEnabled(FlowPlugin.pluginID), !clipboardStore.mistEnabled else { return }
        flowRunner.stageAssets(assetIDs, from: scope)
        workflowOrchestrator.stageAssets(assetIDs, from: scope)
        openStagedFlow()
    }

    func sendOrderedSelectionToFlow(_ ids: [UUID], from scope: RetentionScope) {
        guard !ids.isEmpty, isPluginEnabled(FlowPlugin.pluginID), !clipboardStore.mistEnabled else { return }
        flowRunner.stageAssets(Set(ids), from: scope)
        workflowOrchestrator.stageOrderedAssets(ids, from: scope)
        openStagedFlow()
    }

    private func openStagedFlow() {
        selectedDynamicPluginTabID = nil
        selectedHubTab = .flow
        apply(.openHub)
    }

    func selectOrCloneFlowRecipe(_ recipe: FlowRecipeID) {
        if let existing = workflowOrchestrator.workflows.first(where: { $0.recipeID == recipe.rawValue }) {
            workflowOrchestrator.selectedWorkflowID = existing.id
        } else {
            let cloned = workflowOrchestrator.cloneRecipe(recipe, localizedTitle: text(recipe.titleKey))
            workflowOrchestrator.selectedWorkflowID = cloned.id
        }
    }

    func matchingFlows(for assets: [WeaveAsset]) -> [FlowQuickRunDescriptor] {
        guard isPluginEnabled(FlowPlugin.pluginID), !clipboardStore.mistEnabled else { return [] }
        let kinds = Set(assets.map(\.kind))
        return workflowOrchestrator.matchingWorkflows(for: kinds).map {
            FlowQuickRunDescriptor(id: $0.id, name: $0.name, iconName: $0.iconName, isPinned: $0.isPinned)
        }
    }

    func runFlowDirectly(workflowID: UUID, assetIDs: Set<UUID>, scope: RetentionScope) {
        runDirectFlowRequest(workflowID, assetScopes: Dictionary(uniqueKeysWithValues: assetIDs.map { ($0, scope) }))
    }

    func runFlowDirectly(workflowID: UUID, orderedAssetIDs: [UUID], scope: RetentionScope) {
        let scopes = Dictionary(orderedAssetIDs.map { ($0, scope) }, uniquingKeysWith: { first, _ in first })
        runDirectFlowRequest(workflowID, assetScopes: scopes, orderedIDs: orderedAssetIDs)
    }

    func runFlowDirectly(workflowID: UUID, assets: [WeaveAsset]) {
        var scopes: [UUID: RetentionScope] = [:]
        for asset in assets {
            guard let scope = [RetentionScope.deskResident, .captureHistory, .clipboardHistory]
                .first(where: asset.scopes.contains) else { continue }
            if let existing = scopes[asset.id], existing != scope { return }
            scopes[asset.id] = scope
        }
        runDirectFlowRequest(workflowID, assetScopes: scopes, orderedIDs: assets.map(\.id))
    }

    /// Promotes a screenshot from Recent Captures (`.captureHistory`) into Weave Desk (`.deskResident`)
    /// and updates the Island shelf & Weft ribbon (`CAP-P1-03`).
    @discardableResult
    func collectCaptureAssetToDesk(_ asset: WeaveAsset) async -> WeaveAsset? {
        guard let promoted = await deskStore.promoteCaptureToDesk(asset) else { return nil }
        islandHost.triggerGoldRimPulse()
        weftHost.triggerBreeze()
        syncIslandShelf()
        syncWeftAssets()
        return promoted
    }

    func runFlowForDroppedFiles(workflowID: UUID, urls: [URL]) {
        runDirectFlowRequest(workflowID, fileURLs: urls)
    }

    private func runDirectFlowRequest(
        _ workflowID: UUID, assetScopes: [UUID: RetentionScope] = [:], orderedIDs: [UUID]? = nil, fileURLs: [URL] = []
    ) {
        guard !assetScopes.isEmpty || !fileURLs.isEmpty, isPluginEnabled(FlowPlugin.pluginID),
              !clipboardStore.mistEnabled else { return }
        Task { @MainActor [weak self] in
            guard let self, !clipboardStore.mistEnabled else { return }
            let result = await workflowOrchestrator.runWorkflowRequest(
                id: workflowID, assetScopes: assetScopes, orderedAssetIDs: orderedIDs, fileURLs: fileURLs
            )
            showDirectFlowCompletion(result)
        }
    }

    func showDirectFlowCompletion(_ result: WorkflowRunRequestResult) {
        guard !automated, !clipboardStore.mistEnabled else { return }
        guard let record = result.record else {
            let key: String = switch result.status {
            case .alreadyRunning: "desk.run.busy"
            case .cancelled: "desk.task.status.cancelled"
            case .finished, .workflowUnavailable: "desk.run.unavailable"
            }
            showFlowToast(text(key), isError: true)
            return
        }
        let statusKey: String = switch record.state {
        case .queued, .running: "desk.task.status.running"
        case .succeeded: "desk.task.status.succeeded"
        case .failed: "desk.task.status.failed"
        case .cancelled: "desk.task.status.cancelled"
        }
        let title = "\(record.workflowName) · \(text(statusKey))"
        playFeedbackSoundIfEnabled(record.state == .succeeded ? "Glass" : "Basso")
        if isPluginEnabled(DeskPlugin.pluginID) {
            JadeToastPresenter.shared.show(
                title, tone: record.state == .succeeded ? .success : .warning, duration: 6,
                actionTitle: text("desk.run.open")
            ) { [weak self] in self?.openDeskRunResult(record.id) }
        } else {
            JadeToastPresenter.shared.show(title, tone: record.state == .succeeded ? .success : .warning)
        }
    }

    func openDeskRunResult(_ runID: UUID) {
        guard isPluginEnabled(DeskPlugin.pluginID),
              deskRunResults.open(runID, history: workflowOrchestrator.runHistory, mistEnabled: clipboardStore.mistEnabled) else { return }
        selectedDynamicPluginTabID = nil
        selectedHubTab = .desk
        apply(.openHub)
    }

    func syncIslandDropFlows() {
        guard isPluginEnabled(FlowPlugin.pluginID), !clipboardStore.mistEnabled else {
            islandHost.updatePinnedDropFlows([])
            return
        }
        let slots = workflowOrchestrator.pinnedIslandDropWorkflows.map {
            IslandDropFlowSlot(id: $0.id, name: $0.name, iconName: $0.iconName)
        }
        islandHost.updatePinnedDropFlows(slots)
    }

    func syncFlowFolderWatch() {
        guard !automated, !isSafeModeActive, isPluginEnabled(FlowPlugin.pluginID), !clipboardStore.mistEnabled else {
            flowFolderWatchService.setPaused(true)
            return
        }
        flowFolderWatchService.setPaused(false)
        flowFolderWatchService.updateRules(workflowOrchestrator.folderWatchRules)
    }

    func handleFlowFolderWatchEvent(_ event: FlowFolderWatchEvent) {
        guard !clipboardStore.mistEnabled, isPluginEnabled(FlowPlugin.pluginID),
              let workflow = workflowOrchestrator.workflows.first(where: { $0.id == event.workflowID }) else {
            return
        }
        let fileURLs = event.fileURLs
        guard !fileURLs.isEmpty else { return }

        switch event.triggerMode {
        case .autoRun:
            Task { @MainActor [weak self] in
                guard let self else { return }
                let result = await self.workflowOrchestrator.runWorkflowRequest(
                    id: workflow.id,
                    fileURLs: fileURLs
                )
                self.showDirectFlowCompletion(result)
            }
        case .confirmToast:
            guard !automated else { return }
            let message = "\(event.folderName) · \(fileURLs.count) → \(workflow.name)"
            JadeToastPresenter.shared.show(
                message,
                tone: .info,
                duration: 8,
                actionTitle: text("flow.action.run")
            ) { [weak self] in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let result = await self.workflowOrchestrator.runWorkflowRequest(
                        id: workflow.id,
                        fileURLs: fileURLs
                    )
                    self.showDirectFlowCompletion(result)
                }
            }
        }
    }

    func openShortcutSettings() {
        selectedDynamicPluginTabID = nil
        appearanceState.requestedSettingsTarget = .hub
        requestedSettingsDestination = .shortcuts
        selectedHubTab = .settings
        apply(.openHub)
    }

    func openIslandSettings() {
        selectedDynamicPluginTabID = nil
        appearanceState.requestedSettingsTarget = .hub
        requestedSettingsDestination = .island
        selectedHubTab = .settings
        apply(.openHub)
    }

    func shortcutDisplayString(forWorkflowID id: UUID) -> String? {
        let actionID = "\(FlowPlugin.pluginID).run.\(id.uuidString)"
        return islandHost.shortcutStatusesByActionID[actionID]?.registeredCombination?.displayString
    }

    func copyFlowOutputImageData(_ data: Data) {
        guard let image = NSImage(data: data),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        writeSuppressedImageToPasteboard(pngData: data, cgImage: cgImage)
    }

    func pinFlowOutputImageData(_ data: Data) {
        guard let image = NSImage(data: data) else { return }
        jadePinManager.pin(assetID: UUID(), payload: .image(image), presentWindow: !automated)
    }

    func showFlowToast(_ message: String, isError: Bool) {
        guard !automated else { return }
        playFeedbackSoundIfEnabled(isError ? "Basso" : "Glass")
        let visible = clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : message
        JadeToastPresenter.shared.show(visible, tone: isError ? .error : .success)
    }

    func acceptFlowRuleSuggestion(_ suggestion: FlowRuleSuggestion) {
        deskStore.dismissRuleSuggestion()
        let ids = Set(suggestion.assetIDs)
        flowRunner.stageAssets(ids, from: .deskResident)
        workflowOrchestrator.stageAssets(ids, from: .deskResident)
        if let targetWorkflowID = suggestion.targetWorkflowID,
           workflowOrchestrator.workflows.contains(where: { $0.id == targetWorkflowID }) {
            workflowOrchestrator.selectedWorkflowID = targetWorkflowID
        } else {
            flowRunner.selectedPreset = suggestion.targetPreset
            selectOrCloneFlowRecipe(suggestion.targetRecipe)
        }
        guard isPluginEnabled(FlowPlugin.pluginID) else { return }
        selectedDynamicPluginTabID = nil
        selectedHubTab = .flow
        apply(.openHub)
    }

    func disableAutoRuleSuggestions() {
        var updated = settingsStore.current.userSettings
        updated.deskAutoRuleSuggestionsEnabled = false
        updateClipboardSettings(updated)
    }


    func requestThumbnailOnce(for asset: WeaveAsset) {
        guard ThumbnailService.supportsThumbnail(for: asset) else { return }
        if asset.isMultiFileBundle {
            if asset.scopes.contains(.deskResident) {
                deskStore.ensureBundleThumbnails(for: asset, limit: 3)
            } else {
                clipboardStore.ensureBundleThumbnails(for: asset, limit: 3)
            }
            return
        }
        guard deskStore.thumbnails[asset.id] == nil, clipboardStore.thumbnails[asset.id] == nil else { return }
        if asset.scopes.contains(.deskResident) {
            deskStore.ensureThumbnail(for: asset)
        } else {
            clipboardStore.ensureThumbnail(for: asset)
        }
    }

    /// Syncs Weave Island's Desk Shelf strictly with Weave Desk resident items (`.deskResident`, `ADR-025`).
    /// Transient clipboard history remains on Golden Weft (`金纬`) so Shelf and Weft stay strictly non-overlapping.
    func syncIslandShelf() {
        var seen: Set<UUID> = []
        let deskOnly = (deskStore.items + clipboardStore.deskItems).filter { asset in
            asset.scopes.contains(.deskResident) && seen.insert(asset.id).inserted
        }.sorted { lhs, rhs in
            if lhs.isPinnedInDesk != rhs.isPinnedInDesk { return lhs.isPinnedInDesk && !rhs.isPinnedInDesk }
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        var thumbs: [String: NSImage] = [:]
        var sourceIcons: [String: NSImage] = [:]
        let shelfItems = deskOnly.prefix(16).map { asset -> IslandShelfItem in
            let idString = asset.id.uuidString
            if let image = deskStore.thumbnails[asset.id] ?? clipboardStore.thumbnails[asset.id] {
                thumbs[idString] = image
            } else if ThumbnailService.supportsThumbnail(for: asset) {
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
                assetScope: .deskResident,
                previewText: asset.readableText ?? asset.ocrText,
                filePath: filePath,
                isPinned: asset.isPinnedInDesk,
                sourceBundleID: asset.sourceBundleID,
                sourceAppName: resolvedAppName
            )
        }
        let recentClipItems = clipboardStore.recentClipboard.prefix(6).map { asset -> IslandShelfItem in
            let idString = asset.id.uuidString
            if thumbs[idString] == nil {
                if let image = clipboardStore.thumbnails[asset.id] ?? deskStore.thumbnails[asset.id] {
                    thumbs[idString] = image
                } else if ThumbnailService.supportsThumbnail(for: asset) {
                    requestThumbnailOnce(for: asset)
                }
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
                if sourceIcons[idString] == nil, let icon = info.icon {
                    sourceIcons[idString] = icon
                }
            }
            return IslandShelfItem(
                id: idString,
                kind: asset.kind,
                title: asset.defaultDisplayTitle,
                subtitle: ClipboardStore.formattedByteCount(asset.byteCount),
                assetUUID: asset.id,
                assetScope: .clipboardHistory,
                previewText: asset.readableText ?? asset.ocrText,
                filePath: filePath,
                isPinned: asset.isPinnedInClipboard,
                sourceBundleID: asset.sourceBundleID,
                sourceAppName: resolvedAppName
            )
        }
        islandHost.updateShelf(
            items: shelfItems,
            clipboardItems: recentClipItems,
            thumbnails: thumbs,
            sourceIcons: sourceIcons,
            clipboardCount: clipboardStore.totalClipboardCount,
            deskCount: deskStore.totalDeskCount
        )
    }

    func syncIslandShelfThumbnail(for assetID: UUID) {
        let key = assetID.uuidString
        let isDeskItem = islandHost.recentShelfItems.contains { $0.id == key }
        guard isDeskItem || islandHost.recentClipboardItems.contains(where: { $0.id == key }) else { return }

        let thumbnail = if isDeskItem {
            deskStore.thumbnails[assetID] ?? clipboardStore.thumbnails[assetID]
        } else {
            clipboardStore.thumbnails[assetID] ?? deskStore.thumbnails[assetID]
        }
        guard islandHost.shelfThumbnails[key] !== thumbnail else { return }
        islandHost.shelfThumbnails[key] = thumbnail
        islandHost.shelfThumbnailRevision &+= 1
    }

    /// Merges deduplicated clipboard & desk assets (including screenshots) onto the top-edge Golden Weft (`金纬`, `CLP-14`).
    func syncWeftAssets() {
        let combinedList = overlayAssets
        weftHost.updateAssets(combinedList)
        quickMenuHost.updateAssets(clipboardStore.recentClipboard)
        quickMenuHost.setFollowFrontmostApp(clipboardStore.followFrontmostApp)

        if let newestDate = combinedList.map(\.updatedAt).max() {
            if let previous = lastWeftTopUpdatedAt, newestDate > previous {
                islandHost.triggerGoldRimPulse()
                weftHost.triggerBreeze()
                if !islandHost.mistEnabled && islandHost.context.state != .error {
                    islandHost.triggerTemporaryWukongTemperament(.savorSmile, duration: 1.6)
                }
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
        guard !clipboardStore.mistEnabled else { return }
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
                guard !clipboardStore.mistEnabled else { return }
                jadePinManager.pin(assetID: asset.id, payload: .image(resolvedImage), presentWindow: !automated)
                return
            }
        }
        guard !clipboardStore.mistEnabled else { return }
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
        await pluginEcosystemConfiguration?.value
        for plugin in [
            deskPlugin as any WeavePlugin,
            flowPlugin,
            clipboardPlugin,
            capturePlugin,
            archiveConvertPlugin,
            quickNotePlugin,
            calendarPlugin,
            mediaControlPlugin,
            menuBarPlugin,
            zhiweiPlugin,
            translatePlugin
        ] {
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
        if !automated && !isSafeModeActive {
            _ = await externalPluginManager.loadPersistedBundles(
                activateLaunchOnly: true,
                disabledPluginIDs: disabledPluginIDs
            )
        }
        await refreshPluginRegistryState()
        syncScreenshotWatcher(enabled: settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
        syncIslandWorkflowCommands()
        if !automated {
            Task { @MainActor [weak self] in
                await self?.performStartupSelfHeal()
            }
        }
    }

    func startAsyncStorageBootstrapIfNeeded() {
        guard allowsPersistentStorage else { return }
        storageBootstrapGeneration &+= 1
        let generation = storageBootstrapGeneration
        storageBootstrapTask?.cancel()

        let urls = resolvedPersistentStorageURLs
        let hooks = storageConfiguration?.openHooks
        let maxBlobBytes = max(1, Int(UserSettings.defaultManagedBlobSoftLimitBytes))

        storageBootstrapTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.storageBootstrapGeneration == generation {
                    self.storageBootstrapTask = nil
                }
            }
            do {
                let blobStore = try await ManagedBlobStore.openAsync(
                    mode: .persistent(rootURL: urls.blobs),
                    maxPayloadBytes: maxBlobBytes
                )
                try Task.checkCancellation()
                guard self.storageBootstrapGeneration == generation else { return }

                let persistentRepo = try await SQLiteAssetRepository.openAsync(
                    mode: .persistent(databaseURL: urls.database),
                    blobStore: blobStore,
                    hooks: hooks
                )
                guard !Task.isCancelled, self.storageBootstrapGeneration == generation else {
                    await persistentRepo.close()
                    return
                }
                await self.commitPersistentBootstrap(persistentRepo, generation: generation)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.storageBootstrapGeneration == generation else { return }
                await self.handleStorageBootstrapFailure(error)
            }
        }
    }

    private func commitPersistentBootstrap(_ persistentRepo: SQLiteAssetRepository, generation: UInt64) async {
        guard !Task.isCancelled, storageBootstrapGeneration == generation else {
            await persistentRepo.close()
            return
        }

        while let pendingClear = clipboardStore.popNextPendingBootstrapClear() {
            do {
                switch pendingClear {
                case .all:
                    try await persistentRepo.clearClipboardHistory()
                case .filtered(let filter, _):
                    _ = try await persistentRepo.removeClipboardHistory(matching: filter)
                }
            } catch {
                clipboardStore.recordHistoryClearError(error)
            }
        }
        guard !Task.isCancelled, storageBootstrapGeneration == generation else {
            await persistentRepo.close()
            return
        }

        let oldDeskRepo = clipboardStore.deskRepository
        let oldClipRepo = clipboardStore.repository
        clipboardStore.beginBootstrapClearTracking()
        defer { clipboardStore.endBootstrapClearTracking() }
        let clearGenAtAttach = clipboardStore.clipboardClearGeneration
        let wantsPersistentClipboard = !clipboardStore.targetMemoryOnly
            && currentUserSettings.clipboardPersistenceEnabled
            && allowsPersistentStorage

        let needsDetachedDragCleanup = clipboardStore.attachPersistentDeskRepository(
            persistentRepo,
            useForClipboard: wantsPersistentClipboard
        )
        deskStore.swapRepositoryWithoutReload(persistentRepo)
        captureCoordinator.replaceRepository(persistentRepo)
        flowRunner.replaceRepository(persistentRepo)
        workflowOrchestrator.replaceRepository(persistentRepo)
        archiveConvertStore.replaceRepository(persistentRepo)
        isStorageDegraded = false
        storageDegradedReason = nil

        if needsDetachedDragCleanup {
            try? await ClipboardDragProviderFactory.clearStagedFiles(
                stagingDirectory: clipboardStore.dragStagingDirectory
            )
        }

        await clipboardStore.awaitInFlightWrites(on: oldDeskRepo)
        await deskStore.awaitInFlightWrites(on: oldDeskRepo)
        if oldClipRepo !== oldDeskRepo {
            await clipboardStore.awaitInFlightWrites(on: oldClipRepo)
        }
        await captureCoordinator.awaitInFlightCompletedCaptures()
        await oldDeskRepo.drainInFlightWrites()
        if oldClipRepo !== oldDeskRepo && oldClipRepo !== persistentRepo {
            await oldClipRepo.drainInFlightWrites()
        }

        while let pendingClear = clipboardStore.popNextPendingBootstrapClear() {
            do {
                switch pendingClear {
                case .all:
                    try await persistentRepo.clearClipboardHistory()
                case .filtered(let filter, _):
                    _ = try await persistentRepo.removeClipboardHistory(matching: filter)
                }
            } catch {
                clipboardStore.recordHistoryClearError(error)
            }
        }

        struct MigrationRecordVersion: Equatable {
            let updatedAt: Date
            let scopes: Set<RetentionScope>
            let pinnedScopes: Set<RetentionScope>
            let payloadLocation: PayloadStorageLocation
            let plainText: String?
            let customAlias: String?
            let tags: [String]
            let detectedQRPayloads: [String]
            let boardIDs: [UUID]
            let captureProjectJSON: String?

            init(_ record: SQLiteAssetRepository.MigrationRecord) {
                self.updatedAt = record.asset.updatedAt
                self.scopes = record.asset.scopes
                self.pinnedScopes = record.asset.pinnedScopes
                self.payloadLocation = record.asset.payloadLocation
                self.plainText = record.asset.plainText
                self.customAlias = record.asset.customAlias
                self.tags = record.asset.tags
                self.detectedQRPayloads = record.asset.detectedQRPayloads
                self.boardIDs = record.asset.boardIDs
                self.captureProjectJSON = record.captureProjectJSON
            }
        }

        let baseExportScopes: Set<RetentionScope>? = wantsPersistentClipboard
            ? nil
            : [.deskResident, .captureHistory]

        func applyPostAttachClipboardClears(
            _ records: [SQLiteAssetRepository.MigrationRecord]
        ) -> [SQLiteAssetRepository.MigrationRecord] {
            let clears = clipboardStore.postAttachBootstrapClears(afterGeneration: clearGenAtAttach)
            guard wantsPersistentClipboard, !clears.isEmpty else { return records }
            return records.compactMap { record in
                var asset = record.asset
                if asset.scopes.contains(.clipboardHistory),
                   clears.contains(where: { $0.excludesClipboardAsset(asset) }) {
                    asset.scopes.remove(.clipboardHistory)
                }
                guard !asset.scopes.isEmpty else { return nil }
                if asset.scopes == record.asset.scopes {
                    return record
                }
                return SQLiteAssetRepository.MigrationRecord(
                    asset: asset,
                    title: record.title,
                    searchText: record.searchText,
                    blobData: record.blobData,
                    originalBlobData: record.originalBlobData,
                    originalBlobExtension: record.originalBlobExtension,
                    captureProjectJSON: record.captureProjectJSON
                )
            }
        }

        func reconcileConcurrentClipboardClears(
            for mergedBatch: [SQLiteAssetRepository.MigrationRecord],
            afterGeneration generationBeforeMerge: UInt64
        ) async {
            let concurrentClears = clipboardStore.postAttachBootstrapClears(afterGeneration: generationBeforeMerge)
            guard wantsPersistentClipboard, !concurrentClears.isEmpty else { return }
            let candidateRecords = mergedBatch.filter { record in
                record.asset.scopes.contains(.clipboardHistory)
                    && concurrentClears.contains(where: { $0.excludesClipboardAsset(record.asset) })
            }
            guard !candidateRecords.isEmpty else { return }
            await WeaveBoundaryDiagnostics.runAsync(
                domain: .sqlite,
                operation: "bootstrap.reconcileConcurrentClear"
            ) {
                var staleIDs: Set<UUID> = []
                for candidate in candidateRecords {
                    let liveByID = try await persistentRepo.asset(id: candidate.asset.id)
                    let live: WeaveAsset?
                    if let liveByID {
                        live = liveByID
                    } else {
                        live = try await persistentRepo.asset(contentFingerprint: candidate.asset.contentFingerprint)
                    }
                    if let live,
                       live.scopes.contains(.clipboardHistory),
                       concurrentClears.contains(where: { $0.excludesClipboardAsset(live) }) {
                        staleIDs.insert(live.id)
                    }
                }
                if !staleIDs.isEmpty {
                    _ = try await persistentRepo.remove(ids: staleIDs, from: .clipboardHistory)
                }
            }
        }

        if oldDeskRepo !== persistentRepo {
            var mergedVersions: [UUID: MigrationRecordVersion] = [:]
            var hasUnresolvedMigrationFailure = false

            do {
                let genBeforePass1 = clipboardStore.clipboardClearGeneration
                let rawFirstPass = try await oldDeskRepo.exportMigrationRecords(
                    matchingScopes: baseExportScopes
                )
                let firstPass = applyPostAttachClipboardClears(rawFirstPass)
                if !firstPass.isEmpty {
                    _ = try await persistentRepo.mergeMigrationRecords(firstPass)
                    for record in firstPass {
                        mergedVersions[record.asset.id] = MigrationRecordVersion(record)
                    }
                    await reconcileConcurrentClipboardClears(for: firstPass, afterGeneration: genBeforePass1)
                }
            } catch {
                hasUnresolvedMigrationFailure = true
                let redacted = LogRedactor.redact(String(describing: error))
                Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                    .error("Early startup event merge failed (first pass): \(redacted, privacy: .public)")
            }

            await clipboardStore.awaitInFlightWrites(on: oldDeskRepo)
            await deskStore.awaitInFlightWrites(on: oldDeskRepo)
            await captureCoordinator.awaitInFlightCompletedCaptures()
            await oldDeskRepo.drainInFlightWrites()

            do {
                let genBeforePass2 = clipboardStore.clipboardClearGeneration
                let rawLatestRecords = try await oldDeskRepo.exportMigrationRecords(
                    matchingScopes: baseExportScopes
                )
                let latestRecords = applyPostAttachClipboardClears(rawLatestRecords)
                let secondPass = latestRecords.filter { record in
                    mergedVersions[record.asset.id] != MigrationRecordVersion(record)
                }
                if !secondPass.isEmpty {
                    let previouslyMergedIDs = Set(mergedVersions.keys)
                    _ = try await persistentRepo.mergeMigrationRecords(
                        secondPass,
                        overrideMutableFieldsForIDs: previouslyMergedIDs
                    )
                    for record in secondPass {
                        mergedVersions[record.asset.id] = MigrationRecordVersion(record)
                    }
                    await reconcileConcurrentClipboardClears(for: secondPass, afterGeneration: genBeforePass2)
                }
                hasUnresolvedMigrationFailure = false
            } catch {
                hasUnresolvedMigrationFailure = true
                let redacted = LogRedactor.redact(String(describing: error))
                Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                    .error("Early startup event merge failed (second pass): \(redacted, privacy: .public)")
            }

            if oldDeskRepo !== clipboardStore.repository {
                if hasUnresolvedMigrationFailure {
                    unmergedBootstrapRepositories.append(oldDeskRepo)
                } else {
                    await oldDeskRepo.close()
                }
            }
        }

        if wantsPersistentClipboard && oldClipRepo !== oldDeskRepo && oldClipRepo !== persistentRepo {
            var clipFailed = false
            do {
                let genBeforeClipMerge = clipboardStore.clipboardClearGeneration
                let rawClipRecords = try await oldClipRepo.exportMigrationRecords(matchingScopes: nil)
                let clipRecords = applyPostAttachClipboardClears(rawClipRecords)
                if !clipRecords.isEmpty {
                    _ = try await persistentRepo.mergeMigrationRecords(clipRecords)
                    await reconcileConcurrentClipboardClears(for: clipRecords, afterGeneration: genBeforeClipMerge)
                }
            } catch {
                clipFailed = true
                let redacted = LogRedactor.redact(String(describing: error))
                Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                    .error("Early detached clipboard merge failed: \(redacted, privacy: .public)")
            }
            if oldClipRepo !== clipboardStore.repository {
                if clipFailed {
                    unmergedBootstrapRepositories.append(oldClipRepo)
                } else {
                    await oldClipRepo.close()
                }
            }
        }

        if !clipboardStore.isMemoryOnly && clipboardStore.repository === persistentRepo {
            let evicted = (try? await persistentRepo.enforceRetentionReturningRemoved(settings: currentUserSettings)) ?? []
            if !evicted.isEmpty && !clipboardStore.isMemoryOnly && clipboardStore.repository === persistentRepo {
                await clipboardStore.purgeStagedAndThumbnails(for: evicted)
            }
        }

        guard !Task.isCancelled, storageBootstrapGeneration == generation else { return }

        clipboardStore.onRepositoryChanged?(clipboardStore.repository)
        await deskStore.reload()
        guard !Task.isCancelled, storageBootstrapGeneration == generation else { return }
        await clipboardStore.reload()
        guard !Task.isCancelled, storageBootstrapGeneration == generation else { return }

        syncIslandShelf()
        syncWeftAssets()
        assetWindows.revalidate(scope: .clipboardHistory, repository: clipboardStore.repository)
        assetWindows.revalidate(scope: .deskResident, repository: deskStore.repository)
        assetWindows.revalidate(scope: .captureHistory, repository: deskStore.repository)
        await refreshManagedStorageUsageAsync()
    }

    private func handleStorageBootstrapFailure(_ error: any Error) async {
        let redacted = LogRedactor.redact(String(describing: error))
        Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
            .error("Persistent storage initialization failed; falling back to memory-only mode: \(redacted, privacy: .public)")
        isStorageDegraded = true
        storageDegradedReason = redacted
        currentUserSettings.clipboardPersistenceEnabled = false
        clipboardStore.degradeToMemoryOnly(reason: redacted)
        await deskStore.reload()
        await clipboardStore.reload()
        syncIslandShelf()
        syncWeftAssets()
        assetWindows.revalidate(scope: .clipboardHistory, repository: clipboardStore.repository)
        assetWindows.revalidate(scope: .deskResident, repository: deskStore.repository)
        assetWindows.revalidate(scope: .captureHistory, repository: deskStore.repository)
    }

    func performStartupSelfHeal() async {
        await waitUntilStorageReady()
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
        let schema = (try? await repo.schemaVersion()) ?? SQLiteAssetRepository.currentSchemaVersion
        let clipSummary = try? await repo.summaryCounts(scope: .clipboardHistory)
        let deskSummary = try? await clipboardStore.deskRepository.summaryCounts(scope: .deskResident)
        let activeIDs = await pluginRegistry.snapshots()
            .filter(\.state.isActive)
            .map(\.id)
        let quarantinedIDs = await pluginRegistry.quarantinedPluginIDs()
        let pluginMetrics = await pluginRegistry.collectDiagnosticMetrics()
        let snapshot = DiagnosticSnapshot(
            appVersion: appBuildInfo.version ?? "unknown",
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            storageMode: repo.mode == .memoryOnly ? "memoryOnly" : "persistent",
            isStorageDegraded: isStorageDegraded,
            storageDegradedReason: storageDegradedReason,
            schemaVersion: schema,
            activePluginIDs: activeIDs,
            quarantinedPluginIDs: quarantinedIDs,
            safeModeActive: isSafeModeActive,
            clipboardItemCount: clipSummary?.totalCount ?? 0,
            deskItemCount: deskSummary?.totalCount ?? 0,
            customWorkflowCount: workflowOrchestrator.workflows.count,
            mistShieldEnabled: clipboardStore.mistEnabled,
            pluginDiagnostics: pluginMetrics
        )
        return DiagnosticReportBuilder.buildJSON(snapshot)
    }

    func syncIslandWorkflowCommands() {
        Task { @MainActor [weak self] in
            await self?.syncIslandWorkflowAndPluginCommands()
        }
    }

    func deactivatePluginsForTeardown() async {
        await pluginRegistry.deactivateAll()
    }

    func setFlowWorkspaceMode(_ mode: FlowWorkspaceMode) {
        guard flowWorkspaceMode != mode else { return }
        flowWorkspaceMode = mode
        if !automated {
            _ = settingsStore.updateAsyncPersist { prefs in
                prefs.flowWorkspaceModeRawValue = mode.rawValue
            }
        }
    }

    func setAccentMaterial(_ material: JadeMaterial) {
        let reduceMotion = suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let anim = JadeMotion.resolve(
            JadeMotion.page,
            reduceMotion: reduceMotion,
            rhythm: currentUserSettings.appearance.motionRhythm
        ) {
            withAnimation(anim) {
                accentMaterial = material
            }
        } else {
            accentMaterial = material
        }
        islandHost.setAccentMaterial(material)
        weftHost.setAccentMaterial(material)
        quickMenuHost.setAccentMaterial(material)
        if !automated {
            _ = settingsStore.updateAsyncPersist { prefs in
                prefs.accentMaterialRawValue = material.rawValue
            }
        }
    }

    func setMistEnabled(_ enabled: Bool) {
        if enabled {
            themeTransitionCoordinator.cancelAllImmediately()
            windowPortalCoordinator.cancelAllImmediately()
        }
        JadeTransitionActivity.shared.markTransition(duration: 0.30)
        let changed = clipboardStore.mistEnabled != enabled
        pluginMistStateBox.set(enabled)
        clipboardStore.setMistEnabled(enabled)
        deskStore.setMistEnabled(enabled)
        workflowOrchestrator.setMistShieldEnabled(enabled)
        captureCoordinator.setMistEnabled(enabled)
        islandHost.setMistEnabled(enabled)
        weftHost.setMistEnabled(enabled)
        quickMenuHost.setMistEnabled(enabled)
        jadePinManager.setMistEnabled(enabled)
        syncFlowFolderWatch()
        if changed {
            if enabled {
                invalidateWorkspacePluginSearch()
            } else {
                updateWorkspacePluginSearch(query: workspacePluginSearchQuery)
            }
        }
        if enabled {
            assetWindows.closeAll()
            deskRunResults.record = nil
            if !automated { JadeToastPresenter.shared.dismiss(immediately: true) }
            workflowOrchestrator.clearSensitiveSessionPreviews()
            captureCoordinator.clearLastRecordingResult()
            let routerRef = translationRouter
            Task { await routerRef.clearCache() }

            var stagingDirs: [URL] = [clipboardStore.dragStagingDirectory, deskStore.dragStagingDirectory]
            if !automated {
                stagingDirs.append(contentsOf: [
                    ClipboardDragProviderFactory.clipboardStagingDirectory,
                    ClipboardDragProviderFactory.deskStagingDirectory
                ])
            }
            var seenPaths: Set<String> = []
            let uniqueDirs = stagingDirs.filter { seenPaths.insert($0.standardizedFileURL.path).inserted }
            for dir in uniqueDirs {
                ClipboardDragProviderFactory.invalidateStaging(for: dir)
            }
            mistDragCleanupTask?.cancel()
            mistDragCleanupTask = Task {
                for dir in uniqueDirs {
                    try? await ClipboardDragProviderFactory.clearStagedFiles(stagingDirectory: dir)
                }
            }
        }
        syncIslandDropFlows()
        menus.syncPinnedPluginStatusItems()
        if changed {
            _ = voiceOverAnnouncer.announce(text("island.action.mist"))
            mistSideEffectsTask?.cancel()
            mistSideEffectsTask = Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                // Coalesce main status-bar icon redraw off the synchronous click turn — mutating
                // NSStatusItem.button.image on macOS 26 synchronously acquires a BKSAnimationFenceHandle.
                self.menus.updateStatusIcon()
                if !self.activeMenuBarItems.isEmpty {
                    self.menus.relabel()
                }
                await self.pluginNetworkGateway.setMistShieldActive(enabled)
                guard !Task.isCancelled else { return }
                await self.kernelEventBus.publish(.mistShieldChanged(enabled: enabled))
                guard !Task.isCancelled else { return }
                await self.refreshPinnedPluginMenus()
                guard !Task.isCancelled else { return }
                await self.refreshContextSuggestions()
                guard !Task.isCancelled else { return }
                await self.islandHost.refreshActiveIslandWidgetSnapshotsNow()
            }
        } else {
            menus.updateStatusIcon()
        }
    }

    func apply(_ action: ShellAction) {
        for effect in state.apply(action) {
            switch effect {
            case .showHub:
                windows.showHub(activate: !automated, source: consumeHubLaunchSource())
            case .showSettings:
                windows.showSettings(activate: !automated, source: consumeSettingsLaunchSource())
            case .closeHub:
                windows.closeHub(immediate: automated)
            case .closeSettings:
                windows.closeSettings(immediate: automated)
            case .relabel:
                pluginLanguageBox.set(state.language)
                JadeAppearanceRuntime.shared.syncLanguage(state.language)
                islandHost.language = state.language
                let chosen = state.language
                if settingsStore.current.language != chosen {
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
                windowPortalCoordinator.cancelAllImmediately()
                if automated {
                    cleanUp()
                } else {
                    scheduleApplicationTermination()
                }
            }
        }
    }
}
