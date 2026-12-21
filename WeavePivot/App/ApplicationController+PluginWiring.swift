import AppKit
import EventKit
import Observation
import os
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI
import WeaveArchiveConvertPlugin
import WeaveCapturePlugin
import WeaveClipboardPlugin
import WeaveDeskPlugin
import WeaveFlowPlugin

@MainActor
private struct WeakWindowRef {
    weak var window: NSWindow?
}

/// Composition/lifecycle root connecting Shell, `PluginRegistry`, `WeaveKernel/StageHosts`, and V0.1 plugins.
@MainActor
extension ApplicationController {
    private static var visibleCaptureContentWindows: [NSWindow] {
        (NSApp?.orderedWindows ?? []).filter { window in
            window.isVisible && !window.isMiniaturized && window.windowNumber > 0
                && (window is ShellWindow || window is AssetImageWindow)
        }
    }

    func canRestoreSuspendedCaptureWindow(_ window: NSWindow) -> Bool {
        guard state.isRunning, !window.isVisible, !window.isMiniaturized else { return false }
        if let shellWindow = window as? ShellWindow {
            switch shellWindow.kind {
            case .hub:
                return windows.hub === shellWindow && state.hubOpen && shellWindow.contentViewController != nil
            case .settings:
                return windows.settings === shellWindow && state.settingsOpen && shellWindow.contentViewController != nil
            }
        }
        if window is AssetImageWindow {
            return !clipboardStore.mistEnabled && assetWindows.isActiveWindow(window)
        }
        return false
    }

    func wirePluginCallbacks() {
        let memoryPreview: ClipboardQuickLookController.MemoryPreviewRenderer = { [weak self] request, close in
            guard let self else { return nil }
            let hosting = JadeFirstMouseHostingView(rootView: JadeMemoryPreviewView(
                request: request,
                closeTitle: self.text("component.window.close"),
                onClose: close
            ))
            hosting.sizingOptions = []
            return hosting
        }
        clipboardStore.quickLookController.memoryPreviewRenderer = memoryPreview
        deskStore.quickLookController.memoryPreviewRenderer = memoryPreview

        let quickLookAnchorProvider: @MainActor (UUID, ClipboardPreviewOrigin) -> ClipboardQuickLookController.SourcePreviewAnchor = { [weak self] assetID, origin in
            guard let self else { return .init(screenRect: nil, transitionImage: nil) }
            return self.resolveQuickLookPreviewAnchor(assetID: assetID, origin: origin)
        }
        let memoryPresenter: @MainActor (NSPanel, NSView, UUID, ClipboardPreviewOrigin) -> Void = { [weak self] panel, view, assetID, origin in
            guard let self else {
                panel.contentViewController = nil
                panel.contentView = view
                panel.makeKeyAndOrderFront(nil)
                return
            }
            let size = panel.frame.size
            panel.animationBehavior = .none
            panel.contentViewController = JadePortalViewStageController(hostedView: view)
            panel.setContentSize(size)
            let source = self.makePreviewLaunchSource(assetID: assetID, origin: origin)
            let reduceMotion = self.suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            self.windowPortalCoordinator.present(
                window: panel,
                source: source,
                activate: !self.automated,
                rhythm: self.currentUserSettings.appearance.motionRhythm,
                reduceMotion: reduceMotion
            )
        }
        let memoryCloser: @MainActor (NSPanel, @escaping @MainActor () -> Void) -> Bool = { [weak self] panel, finishClose in
            guard let self else { return true }
            let reduceMotion = self.suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            return self.windowPortalCoordinator.interceptClose(
                window: panel,
                rhythm: self.currentUserSettings.appearance.motionRhythm,
                reduceMotion: reduceMotion,
                onFinalClose: finishClose
            )
        }
        for ql in [clipboardStore.quickLookController, deskStore.quickLookController] {
            ql.sourceAnchorProvider = quickLookAnchorProvider
            ql.memoryPanelPresenter = memoryPresenter
            ql.memoryPanelCloser = memoryCloser
        }

        clipboardStore.onStorageDegraded = { [weak self] reason in
            guard let self else { return }
            self.isStorageDegraded = true
            self.storageDegradedReason = reason
            self.currentUserSettings.clipboardPersistenceEnabled = false
        }
        clipboardStore.onViewPreferencesChanged = { [weak self] mode, reversed in
            guard let self, !self.automated else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.automated else { return }
                _ = try? self.settingsStore.update { prefs in
                    prefs.clipboardViewModeRawValue = mode.rawValue
                    prefs.clipboardSortReversed = reversed
                }
            }
        }
        deskStore.onViewPreferencesChanged = { [weak self] mode, reversed in
            guard let self, !self.automated else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.automated else { return }
                self.pluginSettingsRevision &+= 1
                WeaveBoundaryDiagnostics.run(domain: .settings, operation: "desk.saveViewPreferences") {
                    try self.settingsStore.update { prefs in
                        prefs.deskViewModeRawValue = mode.rawValue
                        prefs.deskSortReversed = reversed
                    }
                    try self.pluginSettingsStore.setValue(
                        .string(mode.rawValue),
                        forKey: "deskDefaultViewMode",
                        pluginID: BuiltInPluginID.desk
                    )
                }
            }
        }
        clipboardStore.onPassiveCaptureChanged = { [weak self] in
            guard let self else { return }
            // Restarting snapshots existing files before accepting a new delivery.
            self.screenshotWatcher.stop()
            self.syncScreenshotWatcher(enabled: self.settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
            self.menus.updateStatusIcon()
        }
        islandHost.onWeftRevealRequested = { [weak self] screen, openSearch in
            guard let self else { return }
            self.syncWeftAssets()
            self.weftHost.reveal(on: screen, openSearch: openSearch, ignoreFullScreenCheck: openSearch)
        }
        islandHost.onWeftDismissRequested = { [weak self] in
            self?.weftHost.dismiss()
        }
        let handleExternalOverlayWillPresent: @MainActor (NSWindow?) -> Void = { [weak self] hostWindow in
            guard let self else { return }
            self.islandHost.cancelPendingHoverWake(forExternalOverlayHost: hostWindow)
            if self.weftHost.isRevealed && !self.weftHost.isHostingWindow(hostWindow) {
                self.weftHost.dismiss()
            }
        }
        JadePopoverPresenter.shared.onWillPresent = handleExternalOverlayWillPresent
        JadeMenuPresenter.shared.onWillPresent = handleExternalOverlayWillPresent
        islandHost.onPointerSampledForWeft = { [weak self] location, insideIsland in
            self?.weftHost.handlePointerSample(location: location, insideIslandZone: insideIsland)
        }
        islandHost.isWeftOutboundDragActive = { [weak self] in
            self?.weftHost.isDraggingCard == true || self?.permissionCenter.model.isDraggingAppIcon == true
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
        islandHost.onFilesDroppedToFlow = { [weak self] workflowID, urls in
            self?.runFlowForDroppedFiles(workflowID: workflowID, urls: urls)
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
        islandHost.onDynamicShortcutTriggered = { [weak self] actionID in
            Task { @MainActor [weak self] in
                _ = try? await self?.pluginRegistry.executeShortcut(actionID: actionID)
            }
        }
        islandHost.onShelfCopy = { [weak self] id, scope in
            guard let self else { return }
            guard let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else {
                self.presentClipboardOutcome(.copyFailed)
                return
            }
            let outcome = await self.clipboardStore.pasteOrCopy(asset, allowDirectPaste: false)
            self.presentClipboardOutcome(outcome)
        }
        islandHost.onShelfTogglePin = { [weak self] id, scope in
            guard let self, let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else { return }
            if scope == .deskResident {
                await self.deskStore.togglePin(asset)
                await self.clipboardStore.reload()
            } else {
                await self.clipboardStore.togglePin(asset)
                await self.deskStore.reload()
            }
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
            _ = await self.clipboardStore.previewWithQuickLook(asset, origin: .floatingStage)
        }
        islandHost.onOpenIslandSettings = { [weak self] in
            guard let self else { return }
            self.pendingSettingsLaunchSource = self.makeIslandLaunchSource()
            self.openIslandSettings()
        }
        islandHost.onOpenToolboxRequested = { [weak self] in
            guard let self else { return }
            self.pendingHubLaunchSource = self.makeIslandLaunchSource()
            self.selectedDynamicPluginTabID = nil
            if self.isPluginEnabled(ArchiveConvertPlugin.pluginID) {
                self.selectedHubTab = .toolbox
            }
            self.apply(.openHub)
        }
        islandHost.onRunPrimaryFlowRequested = { [weak self] in
            guard let self else { return }
            self.pendingHubLaunchSource = self.makeIslandLaunchSource()
            self.selectedDynamicPluginTabID = nil
            if self.isPluginEnabled(FlowPlugin.pluginID) {
                self.selectedHubTab = .flow
            }
            self.apply(.openHub)
        }
        islandHost.onQuickUpdateIslandPreferences = { [weak self] transform in
            self?.updateIslandPreferences(transform)
        }
        islandHost.onRenderIslandWidget = { [weak self] pluginID, widgetID, size, mode, isCompartment in
            guard let self else { return nil }
            return await self.pluginRegistry.renderIslandWidget(
                pluginID: pluginID,
                widgetID: widgetID,
                size: size,
                mode: mode,
                isCompartment: isCompartment
            )
        }
        islandHost.onHandleIslandWidgetAction = { [weak self] event, widgetID, size, isCompartment in
            guard let self else { return nil }
            return await self.pluginRegistry.handleIslandWidgetAction(
                event,
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment
            )
        }
        islandHost.onPluginWidgetMutated = { [weak self] _ in
            self?.pluginSettingsRevision &+= 1
        }
        islandHost.onHandleTransientPulseAction = { [weak self] pulse, action in
            guard let self else { return }
            let widgetID = pulse.widgetID ?? pulse.pluginID
            let event = JadeDeclarativeActionEvent(
                pluginID: pulse.pluginID,
                surfaceID: widgetID,
                actionID: action.actionID
            )
            _ = await self.pluginRegistry.handleIslandWidgetAction(
                event,
                widgetID: widgetID,
                size: .wide2x1,
                isCompartment: false
            )
            self.islandHost.refreshActiveIslandWidgetSnapshots()
            self.islandHost.refreshIslandLiveWings()
        }
        islandHost.onFetchIslandLiveWingSnapshots = { [weak self] in
            guard let self else { return [] }
            let entries = await self.pluginRegistry.activeIslandLiveWingSnapshots()
            return entries.map(\.snapshot)
        }
        islandHost.localizeForPlugin = { [weak self] key, pluginID in
            guard let self else { return key }
            return self.localizedPluginText(key, pluginID: pluginID)
        }
        islandHost.resolvePluginDisplayName = { [weak self] pluginID in
            guard let self else { return nil }
            if pluginID == "builtin.system" {
                return self.text("island.widget.plugin.system")
            }
            if let snapshot = self.pluginSnapshots.first(where: { $0.id == pluginID }) {
                return self.localizedPluginText(snapshot.manifest.displayNameKey, pluginID: pluginID)
            }
            return nil
        }
        jadePinManager.onHeldAssetIDsChanged = { [weak self] ids in
            self?.weftHost.setHeldAssetIDs(ids)
        }

        weftHost.onBeforeReveal = { [weak self] in
            self?.islandHost.collapseForExternalStage()
            self?.quickMenuHost.dismiss()
        }
        quickMenuHost.onBeforeReveal = { [weak self] in
            self?.weftHost.dismiss()
            self?.islandHost.collapseForExternalStage()
        }
        quickMenuHost.onSelectAsset = { [weak self] asset, plainTextOnly, yieldFocus in
            guard let self else { return .copyFailed }
            let outcome = await self.clipboardStore.pasteOrCopy(
                asset,
                plainTextOnly: plainTextOnly,
                yieldFocus: yieldFocus
            )
            self.presentClipboardOutcome(outcome)
            return outcome
        }
        quickMenuHost.onOpenClipboardHub = { [weak self] in
            self?.selectedDynamicPluginTabID = nil
            self?.openClipboardHistory(nil)
        }
        quickMenuHost.onFollowFrontmostChanged = { [weak self] follow in
            self?.clipboardStore.followFrontmostApp = follow
        }
        weftHost.onVisibilityChanged = { [weak self] visible in
            self?.islandHost.setWeftVisible(visible)
        }
        weftHost.onCopyAsset = { [weak self] asset, plainTextOnly, yieldFocus in
            guard let self else { return .copyFailed }
            return await self.clipboardStore.pasteOrCopy(asset, plainTextOnly: plainTextOnly, yieldFocus: yieldFocus)
        }
        weftHost.onCopyAssetWithoutPaste = { [weak self] asset, plainTextOnly in
            guard let self else { return .copyFailed }
            return await self.clipboardStore.pasteOrCopy(asset, plainTextOnly: plainTextOnly, allowDirectPaste: false)
        }
        weftHost.onCopyText = { [weak self] text in
            self?.clipboardStore.copyText(text) ?? false
        }
        weftHost.onCopyRawTemplate = { [weak self] asset in
            guard let self else { return .copyFailed }
            return await self.clipboardStore.pasteOrCopy(
                asset,
                plainTextOnly: true,
                yieldFocus: false,
                allowDirectPaste: false,
                expandTemplate: false
            )
        }
        weftHost.onToggleBoardMembership = { [weak self] asset, boardID in
            guard let self else { return }
            _ = await self.clipboardStore.toggleBoardMembership(asset, boardID: boardID)
            await self.deskStore.reload()
            self.syncWeftAssets()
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
        weftHost.pluginTransformsProvider = { [weak self] asset in
            self?.pluginTransforms(for: asset) ?? []
        }
        weftHost.onApplyPluginTransform = { [weak self] pluginID, transformID, asset in
            await self?.applyPluginTransform(pluginID: pluginID, transformID: transformID, asset: asset)
        }
        weftHost.matchingFlowsProvider = { [weak self] assets in
            self?.matchingFlows(for: assets) ?? []
        }
        weftHost.onRunFlowForAssets = { [weak self] workflowID, assets in
            self?.runFlowDirectly(workflowID: workflowID, assets: assets)
        }
        weftHost.onOpenAssetsInFlowStudio = { [weak self] assets in
            guard let self, !assets.isEmpty else { return }
            let scope: RetentionScope = assets.allSatisfy { $0.scopes.contains(.clipboardHistory) && !$0.scopes.contains(.deskResident) }
                ? .clipboardHistory
                : .deskResident
            self.sendSelectionToFlow(Set(assets.map(\.id)), from: scope)
        }
        weftHost.onQuickLook = { [weak self] asset in
            guard let self else { return }
            if asset.scopes.contains(.deskResident) {
                _ = await self.deskStore.previewWithQuickLook(asset, origin: .floatingStage)
            } else {
                _ = await self.clipboardStore.previewWithQuickLook(asset, origin: .floatingStage)
            }
        }
        weftHost.onOpenInHub = { [weak self] asset in
            guard let self else { return }
            self.pendingHubLaunchSource = self.makeWeftCardLaunchSource(assetID: asset.id)
            if asset.scopes.contains(.captureHistory),
               self.isPluginEnabled(CapturePlugin.pluginID) {
                self.openCaptureForLiveEditing(asset.id)
                return
            }
            self.selectedDynamicPluginTabID = nil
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
        weftHost.prepareDragItems = { [weak self] asset in
            guard let self else { return [] }
            return await self.clipboardStore.makeNativeDragItems(for: asset)
        }
        weftHost.resolveManagedShareItems = { [weak self] asset in
            guard let self else { return [] }
            return await self.clipboardStore.makeSharingItems(for: asset)
        }
        weftHost.externalFileDragProbe = { [weak self] in
            self?.islandHost.isActiveExternalFileDrag ?? false
        }
        weftHost.thumbnailProvider = { [weak self] id in
            guard let self else { return nil }
            return self.clipboardStore.thumbnails[id] ?? self.deskStore.thumbnails[id]
        }
        weftHost.filePathThumbnailProvider = { [weak self] path in
            guard let self else { return nil }
            return self.clipboardStore.filePathThumbnails[path] ?? self.deskStore.filePathThumbnails[path]
        }
        weftHost.requestThumbnail = { [weak self] asset in
            guard let self else { return }
            self.requestThumbnailOnce(for: asset)
        }
        islandHost.onSearchRetainedAssets = { [weak self] query, masked in
            guard let self else { return [] }
            return await self.clipboardStore.searchIslandAssets(
                query, masked: masked, includesClipboard: self.isPluginEnabled(ClipboardPlugin.pluginID)
            )
        }
        weftHost.onSearchRetainedAssets = { [weak self] query, masked in
            guard let self else { return [] }
            async let desk = self.clipboardStore.searchRetainedAssets(in: .deskResident, query: query, masked: masked)
            async let clipboard = self.isPluginEnabled(ClipboardPlugin.pluginID)
                ? self.clipboardStore.searchRetainedAssets(in: .clipboardHistory, query: query, masked: masked) : []
            let (deskMatches, clipboardMatches) = await (desk, clipboard)
            var seen: Set<UUID> = []
            return (deskMatches + clipboardMatches).filter { seen.insert($0.id).inserted }
        }

        clipboardStore.onPinboardsChanged = { [weak self] boards in
            guard let self else { return }
            var updated = self.settingsStore.current.userSettings
            updated.clipboardPinboards = boards
            self.updateClipboardSettings(updated)
        }
        clipboardStore.onPasteQueueAfterKeyChanged = { [weak self] key in
            guard let self else { return }
            var updated = self.settingsStore.current.userSettings
            updated.clipboardPasteQueueAfterKey = key
            self.updateClipboardSettings(updated)
        }
        clipboardStore.onTriggerAutomationWorkflow = { [weak self] workflowID, assetID in
            guard let self,
                  self.isPluginEnabled(FlowPlugin.pluginID),
                  !self.clipboardStore.mistEnabled else { return }
            self.runFlowDirectly(workflowID: workflowID, assetIDs: [assetID], scope: .clipboardHistory)
        }
        clipboardStore.onSearchCatalogUpdated = { [weak self] items in
            if let self {
                self.assetWindows.revalidate(scope: .clipboardHistory, repository: self.clipboardStore.repository)
            }
            self?.islandHost.registerSearchItems(items)
            self?.syncIslandShelf()
            self?.syncWeftAssets()
            self?.weftHost.refreshRetainedSearch()
        }
        deskStore.onItemsChanged = { [weak self] in
            if let self {
                self.assetWindows.revalidate(scope: .deskResident, repository: self.deskStore.repository)
            }
            self?.syncIslandShelf()
            self?.syncWeftAssets()
        }
        deskStore.onThumbnailLoaded = { [weak self] assetID in
            self?.weftHost.notifyThumbnailLoaded(assetID)
            self?.syncIslandShelfThumbnail(for: assetID)
        }
        clipboardStore.onThumbnailLoaded = { [weak self] assetID in
            self?.weftHost.notifyThumbnailLoaded(assetID)
            self?.syncIslandShelfThumbnail(for: assetID)
        }
        deskStore.onInventoryChanged = { [weak self] in
            Task { @MainActor in
                await self?.clipboardStore.reload()
            }
        }
        deskStore.transferBroker = clipboardStore.broker
        deskStore.pasteboardWriter = { [weak self] asset, blobData in
            guard let self else { return false }
            return (try? await self.clipboardStore.broker.writeValidatedAssetAsync(
                asset,
                blobData: blobData,
                plainTextOnly: false,
                currentHostOnly: true,
                canWrite: { [weak self] in self?.deskStore.mistEnabled == false && !Task.isCancelled }
            )) != nil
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
        workflowOrchestrator.isMistShieldActive = { [weak self] in self?.clipboardStore.mistEnabled ?? false }
        workflowOrchestrator.isSafeModeActive = { [weak self] in self?.pluginState.isSafeModeActive ?? false }
        workflowOrchestrator.captureOperatorProvider = capturePlugin.flowOperatorProvider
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
                    isPinned: first.isPinnedInDesk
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
                    isPinned: first.isPinnedInDesk
                )
                _ = self.voiceOverAnnouncer.announce(
                    self.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : first.defaultDisplayTitle
                )
            }
        }
        workflowOrchestrator.currentClipboardTextProvider = { [weak self] in
            guard let self, !self.clipboardStore.mistEnabled else { return nil }
            return self.clipboardStore.items.first(where: { $0.kind == .text })?.readableText
        }
        workflowOrchestrator.onFolderWatchRulesChanged = { [weak self] _ in
            self?.syncFlowFolderWatch()
        }
        workflowOrchestrator.onCustomAutoRulesChanged = { [weak self] _ in
            guard let self else { return }
            Task { @MainActor [weak self] in
                await self?.flowPlugin.refreshMenuBarSnapshot()
            }
        }
        workflowOrchestrator.onExportedFilesPublished = { [weak self] urls in
            self?.flowFolderWatchService.recordInternalExports(urls)
        }
        flowFolderWatchService.onTrigger = { [weak self] event in
            self?.handleFlowFolderWatchEvent(event)
        }
        deskStore.customFlowRulesProvider = { [weak self] in
            guard let self else { return ([], []) }
            return (self.workflowOrchestrator.customAutoRules, self.workflowOrchestrator.workflows)
        }
        workflowOrchestrator.onWorkflowsChanged = { [weak self] _ in
            guard let self else { return }
            self.syncIslandDropFlows()
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.flowPlugin.refreshMenuBarSnapshot()
                let activeShortcuts = await self.pluginRegistry.activeShortcutDescriptors()
                self.islandHost.syncPluginShortcuts(
                    activeDescriptors: activeShortcuts,
                    disabledOwnerIDs: self.disabledPluginIDs,
                    persistedBindings: self.settingsStore.current.shortcutBindings,
                    clearedActionIDs: self.settingsStore.current.clearedShortcutActionIDs
                )
                await self.syncDynamicPluginContributions()
            }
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
                    isPinned: first.isPinnedInDesk
                )
                _ = self.voiceOverAnnouncer.announce(
                    self.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : first.defaultDisplayTitle
                )
            }
        }
        captureCoordinator.ownScreenshotWindowIDs = {
            Set(Self.visibleCaptureContentWindows.map { CGWindowID($0.windowNumber) })
        }
        captureCoordinator.onRequestScreenRecordingGuidance = { [weak self] openSystemSettings in
            self?.presentPermissionCenter(focusing: .screenRecording, openSystemSettings: openSystemSettings)
        }
        captureCoordinator.quickRecordingShortcut = { [weak self] in
            self?.islandHost.shortcutHint(for: .captureQuickRecord)
        }
        captureCoordinator.isMistShieldActive = { [weak self] in
            self?.clipboardStore.mistEnabled ?? false
        }
        captureCoordinator.suspendWindowsForLiveCapture = { [weak self] in
            let visible = Self.visibleCaptureContentWindows
            let captured = visible.map { WeakWindowRef(window: $0) }
            let keyRef = WeakWindowRef(window: visible.first { $0.isKeyWindow })
            for window in visible { window.orderOut(nil) }
            return { [weak self] in
                guard let self else { return }
                let keyWindow = keyRef.window
                for ref in captured.reversed() {
                    guard let window = ref.window,
                          self.canRestoreSuspendedCaptureWindow(window) else { continue }
                    if NSApp?.isActive == true {
                        if window === keyWindow { window.makeKeyAndOrderFront(nil) }
                        else { window.orderFront(nil) }
                    } else {
                        window.orderBack(nil)
                    }
                }
            }
        }
        captureCoordinator.shouldIncludeClipboardScopeOnCopy = { [weak self] in
            guard let self else { return false }
            return self.isPluginEnabled(ClipboardPlugin.pluginID) && !self.clipboardStore.isMemoryOnly
        }
        captureCoordinator.onCaptureHistoryRecorded = { [weak self] asset, output in
            guard let self else { return }
            let encodedData = output.pngData
            let fallbackCG = output.cgImage
            Task { @MainActor in
                let downsampledCG: CGImage? = await Task.detached(priority: .userInitiated) {
                    ThumbnailService.downsample(data: encodedData, maxPixelSize: 320)
                }.value
                let resolvedCG = downsampledCG ?? fallbackCG
                let previewThumb = NSImage(
                    cgImage: resolvedCG,
                    size: NSSize(width: resolvedCG.width, height: resolvedCG.height)
                )

                var clipboardAssetID = asset.id
                if self.isPluginEnabled(ClipboardPlugin.pluginID),
                   self.clipboardStore.isMemoryOnly {
                    if let memAsset = await self.clipboardStore.recordCapturedImageInClipboardHistory(
                        imageData: output.pngData,
                        fileExtension: output.format.fileExtension,
                        pixelWidth: output.region.pixelWidth,
                        pixelHeight: output.region.pixelHeight,
                        sourceBundleID: output.sourceBundleID,
                        filename: asset.customAlias
                    ) {
                        clipboardAssetID = memAsset.id
                    }
                }
                self.deskStore.seedThumbnail(for: asset.id, image: previewThumb)
                if self.isPluginEnabled(ClipboardPlugin.pluginID) {
                    self.clipboardStore.seedThumbnail(for: clipboardAssetID, image: previewThumb)
                }
                await self.deskStore.reload()
                await self.clipboardStore.reload()
                if self.deskStore.thumbnails[asset.id] == nil {
                    self.deskStore.seedThumbnail(for: asset.id, image: previewThumb)
                }
                if self.isPluginEnabled(ClipboardPlugin.pluginID),
                   self.clipboardStore.thumbnails[clipboardAssetID] == nil {
                    self.clipboardStore.seedThumbnail(for: clipboardAssetID, image: previewThumb)
                }
                if self.selectedHubTab == .captures,
                   asset.contentFingerprint.hasPrefix("capture-png:") {
                    self.requestedCaptureSelectionID = asset.id
                }
            }
        }
        captureCoordinator.recordingPasteboardWriter = { [weak self] asset, data in
            guard let self else { return false }
            var managedFileURL: URL?
            if !self.clipboardStore.isMemoryOnly,
               !self.clipboardStore.mistEnabled,
               asset.kind == .file,
               case .managedBlob(let blobID, let ext) = asset.payloadLocation,
               case .persistent = self.deskStore.repository.mode {
                managedFileURL = ClipboardDragProviderFactory.stageReadOnlyManagedFileSync(
                    data,
                    id: blobID,
                    fileExtension: ext
                )
            }
            return self.clipboardStore.broker.writeBack(
                asset: asset,
                blobData: data,
                managedFileURL: managedFileURL
            )
        }
        captureCoordinator.onRecordingHistoryRecorded = { [weak self] asset, result in
            guard let self else { return }
            Task { @MainActor in
                var clipboardAssetID = asset.id
                if self.isPluginEnabled(ClipboardPlugin.pluginID), self.clipboardStore.isMemoryOnly,
                   let memAsset = await self.clipboardStore.recordCapturedRecordingInMemory(asset, data: result.data) {
                    clipboardAssetID = memAsset.id
                }
                if let data = result.previewImageData, let thumbnail = NSImage(data: data) {
                    self.deskStore.seedThumbnail(for: asset.id, image: thumbnail)
                    if self.isPluginEnabled(ClipboardPlugin.pluginID) {
                        self.clipboardStore.seedThumbnail(for: clipboardAssetID, image: thumbnail)
                    }
                }
                await self.deskStore.reload()
                if self.isPluginEnabled(ClipboardPlugin.pluginID) {
                    await self.clipboardStore.reload()
                }
                if let data = result.previewImageData, let thumbnail = NSImage(data: data) {
                    if self.deskStore.thumbnails[asset.id] == nil {
                        self.deskStore.seedThumbnail(for: asset.id, image: thumbnail)
                    }
                    if self.isPluginEnabled(ClipboardPlugin.pluginID),
                       self.clipboardStore.thumbnails[clipboardAssetID] == nil {
                        self.clipboardStore.seedThumbnail(for: clipboardAssetID, image: thumbnail)
                    }
                }
                if self.selectedHubTab == .captures {
                    self.requestedCaptureSelectionID = asset.id
                }
            }
        }
        captureCoordinator.onCaptureFlightRequested = { [weak self] payload in
            guard let self else { return }
            switch payload.intent {
            case .quickArc:
                self.islandHost.triggerQuickCaptureArrival(
                    sourcePoint: payload.sourcePoint,
                    sourceScreenID: payload.sourceScreenID,
                    thumbnail: payload.thumbnail,
                    aspectRatio: payload.aspectRatio,
                    kind: payload.kind
                )
            case .deliberateCollect:
                self.lastFrameZeroDeliberateCollectUptime = ProcessInfo.processInfo.systemUptime
                self.islandHost.triggerDeliberateCollect(
                    summary: payload.summary,
                    sourcePoint: payload.sourcePoint,
                    sourceScreenID: payload.sourceScreenID,
                    assetUUID: nil,
                    kind: payload.kind,
                    thumbnail: payload.thumbnail,
                    aspectRatio: payload.aspectRatio,
                    isPinned: false
                )
            }
        }
        captureCoordinator.onAssetCollected = { [weak self] asset, region in
            guard let self else { return }
            let nowUptime = ProcessInfo.processInfo.systemUptime
            let flightAlreadyDispatched = (nowUptime - self.lastFrameZeroDeliberateCollectUptime) < 2.5
            if flightAlreadyDispatched {
                self.lastFrameZeroDeliberateCollectUptime = 0
            }
            let centerPoint = CGPoint(x: region.globalPointsRect.midX, y: region.globalPointsRect.midY)
            Task { @MainActor in
                var activeRepo = self.deskStore.repository
                var lookupAsset = try? await activeRepo.asset(id: asset.id)
                if lookupAsset == nil {
                    lookupAsset = try? await activeRepo.asset(contentFingerprint: asset.contentFingerprint)
                }
                var resolvedAsset = lookupAsset ?? asset
                var previewThumb = self.deskStore.thumbnails[resolvedAsset.id]
                    ?? self.clipboardStore.thumbnails[resolvedAsset.id]
                    ?? self.deskStore.thumbnails[asset.id]
                    ?? self.clipboardStore.thumbnails[asset.id]
                var loadedData: Data? = nil
                if previewThumb == nil,
                   case .managedBlob(let blobID, let ext) = resolvedAsset.payloadLocation {
                    loadedData = try? await activeRepo.readManagedBlob(id: blobID, fileExtension: ext)
                }
                if previewThumb == nil && loadedData == nil && self.storageBootstrapTask != nil {
                    await self.waitUntilStorageReady()
                    activeRepo = self.deskStore.repository
                    var settledLookup = try? await activeRepo.asset(id: asset.id)
                    if settledLookup == nil {
                        settledLookup = try? await activeRepo.asset(contentFingerprint: asset.contentFingerprint)
                    }
                    resolvedAsset = settledLookup ?? asset
                    if case .managedBlob(let blobID, let ext) = resolvedAsset.payloadLocation {
                        loadedData = try? await activeRepo.readManagedBlob(id: blobID, fileExtension: ext)
                    }
                }
                if previewThumb == nil, let data = loadedData {
                    if let cg = await Task.detached(priority: .userInitiated, operation: {
                        ThumbnailService.downsample(data: data, maxPixelSize: 320)
                    }).value {
                        previewThumb = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                    } else {
                        previewThumb = NSImage(data: data)
                    }
                }
                if let previewThumb {
                    self.deskStore.seedThumbnail(for: resolvedAsset.id, image: previewThumb)
                    if resolvedAsset.scopes.contains(.clipboardHistory) {
                        self.clipboardStore.seedThumbnail(for: resolvedAsset.id, image: previewThumb)
                    }
                }
                if flightAlreadyDispatched {
                    self.islandHost.updateLatestCollectResultMetadata(
                        assetUUID: resolvedAsset.id,
                        summary: resolvedAsset.defaultDisplayTitle,
                        kind: resolvedAsset.kind,
                        thumbnail: previewThumb,
                        isPinned: resolvedAsset.isPinnedInDesk
                    )
                } else {
                    self.islandHost.triggerDeliberateCollect(
                        summary: resolvedAsset.defaultDisplayTitle,
                        sourcePoint: centerPoint,
                        sourceScreenID: region.displayID,
                        assetUUID: resolvedAsset.id,
                        kind: resolvedAsset.kind,
                        thumbnail: previewThumb,
                        isPinned: resolvedAsset.isPinnedInDesk
                    )
                    self.islandHost.triggerGoldRimPulse()
                }
                self.weftHost.triggerBreeze()
                await self.deskStore.reload()
                if let previewThumb, self.deskStore.thumbnails[resolvedAsset.id] == nil {
                    self.deskStore.seedThumbnail(for: resolvedAsset.id, image: previewThumb)
                }
                if self.selectedHubTab == .captures,
                   resolvedAsset.contentFingerprint.hasPrefix("capture-png:") {
                    self.requestedCaptureSelectionID = resolvedAsset.id
                }
                self.syncIslandShelf()
                self.syncWeftAssets()
            }
        }
        captureCoordinator.onAssetMetadataIndexed = { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
                await self.clipboardStore.reload()
            }
        }
        captureCoordinator.onAssetUpdated = { [weak self] updated in
            guard let self else { return }
            self.deskStore.invalidateThumbnail(for: updated.id)
            self.clipboardStore.invalidateThumbnail(for: updated.id)
            Task { @MainActor in
                await self.deskStore.reload()
                await self.clipboardStore.reload()
                self.deskStore.ensureThumbnail(for: updated)
                if updated.scopes.contains(.clipboardHistory) {
                    self.clipboardStore.ensureThumbnail(for: updated)
                }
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
        captureCoordinator.onSendCapturedAssetToFlow = { [weak self] asset in
            let scope: RetentionScope = asset.scopes.contains(.deskResident) ? .deskResident : .captureHistory
            self?.sendSelectionToFlow([asset.id], from: scope)
        }
    }

    var isClipboardPluginEnabled: Bool {
        isPluginEnabled(ClipboardPlugin.pluginID)
    }

    var isArchiveConvertPluginEnabled: Bool {
        isPluginEnabled(ArchiveConvertPlugin.pluginID)
    }

    var isFlowPluginEnabled: Bool {
        isPluginEnabled(FlowPlugin.pluginID)
    }

    var isCapturePluginEnabled: Bool {
        isPluginEnabled(CapturePlugin.pluginID)
    }

    var deskPluginID: String {
        DeskPlugin.pluginID
    }

    func applyFlowWorkspaceModeRawValue(_ rawValue: String) {
        flowWorkspaceMode = FlowWorkspaceMode(rawValue: rawValue) ?? .studio
    }

    func clearAllClipboardDragStagingFiles() async throws {
        try await ClipboardDragProviderFactory.clearStagedFiles()
    }

    func clearAllDeskDragStagingFiles() async throws {
        try await DeskDragProviderFactory.clearStagedFiles()
    }

    func stopRunLoop() {
        NSApp?.stop(nil)
        if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                         timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp?.postEvent(wake, atStart: false)
        }
    }
}
