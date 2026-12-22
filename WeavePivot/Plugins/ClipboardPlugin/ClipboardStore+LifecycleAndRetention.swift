import AppKit
import Foundation
import ImageIO
import Observation
import os
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Unified state store coordinating local SQLite FTS5 persistence, memory-only mode switching,

@MainActor
extension ClipboardStore {
    // MARK: - Drag-Out & Native QuickLook (`CLP-10`)

    public func makeDragItemProvider(for asset: WeaveAsset) -> NSItemProvider {
        guard !mistEnabled, !isClearingHistory else { return NSItemProvider() }
        return ClipboardDragProviderFactory.makeItemProvider(
            for: asset, repository: repository(for: asset), stagingDirectory: dragStagingDirectory
        )
    }

    public func makeNativeDragItems(
        for asset: WeaveAsset,
        afterStage: (@MainActor () async -> Void)? = nil
    ) async -> [NSPasteboardItem] {
        guard !mistEnabled, !isClearingHistory, !Task.isCancelled else { return [] }
        let source = repository(for: asset)
        let scope: RetentionScope = if asset.scopes.contains(.deskResident) {
            .deskResident
        } else if asset.scopes.contains(.captureHistory) {
            .captureHistory
        } else {
            .clipboardHistory
        }
        let stageInDesk = scope != .clipboardHistory
            && dragStagingDirectory == ClipboardDragProviderFactory.clipboardStagingDirectory
        let directory = stageInDesk ? ClipboardDragProviderFactory.deskStagingDirectory : dragStagingDirectory
        let generation = ClipboardDragProviderFactory.stagingGeneration(for: directory)

        func canDrag() -> Bool {
            !mistEnabled && !isClearingHistory && !Task.isCancelled && repository(for: asset) === source
                && ClipboardDragProviderFactory.stagingGeneration(for: directory) == generation
        }

        guard let current = try? await source.asset(id: asset.id, in: scope), canDrag() else { return [] }
        guard case .managedBlob(let blobID, let fileExtension) = current.payloadLocation else {
            return (try? broker.prepareWriteItems(for: current, blobData: nil, plainTextOnly: false)) ?? []
        }

        let ext = ManagedBlobStore.sanitizeExtension(fileExtension)
        guard let data = try? await source.readManagedBlob(id: blobID, fileExtension: ext),
              !data.isEmpty, canDrag() else { return [] }
        let items: [NSPasteboardItem]
        var stagedDirectory: URL?
        if current.kind == .text || current.kind == .link {
            // Keep rich-text (`.rtf`/`.html`) managed blobs strictly as text pasteboard items;
            // adding a staged `.fileURL` causes Electron/Chromium apps (e.g. Claude) to intercept
            // the drag as a file attachment instead of inserting text.
            guard let prepared = try? broker.prepareWriteItems(
                for: current,
                blobData: data,
                plainTextOnly: false
            ), !prepared.isEmpty else { return [] }
            items = prepared
        } else {
            let item = NSPasteboardItem()
            let type = UTType(filenameExtension: ext) ?? (current.kind == .image ? .png : .data)
            guard item.setData(data, forType: NSPasteboard.PasteboardType(type.identifier)) else { return [] }
            if let text = current.readableText {
                guard item.setString(text, forType: .string) else { return [] }
            }

            if source.mode != .memoryOnly {
                guard let url = try? await ClipboardDragProviderFactory.stageManagedFile(
                    data, id: blobID, fileExtension: ext, directory: directory, generation: generation
                ) else { return [] }
                stagedDirectory = directory
                guard item.setString(url.absoluteString, forType: .fileURL) else {
                    try? await ClipboardDragProviderFactory.clearStagedFiles(
                        removingBlobIDs: [blobID], stagingDirectory: directory
                    )
                    return []
                }
            }
            items = [item]
        }
        if let afterStage {
            await afterStage()
        }
        let latest = try? await source.asset(id: asset.id, in: scope)
        guard latest?.payloadLocation == current.payloadLocation, canDrag() else {
            if let stagedDirectory {
                try? await ClipboardDragProviderFactory.clearStagedFiles(
                    removingBlobIDs: [blobID], stagingDirectory: stagedDirectory
                )
            }
            return []
        }
        return items
    }

    public func makeSharingItems(for asset: WeaveAsset) async -> [Any] {
        guard !mistEnabled, !isClearingHistory, !Task.isCancelled else { return [] }
        let source = repository(for: asset)
        let scope: RetentionScope = if asset.scopes.contains(.deskResident) {
            .deskResident
        } else if asset.scopes.contains(.captureHistory) {
            .captureHistory
        } else {
            .clipboardHistory
        }
        guard let current = try? await source.asset(id: asset.id, in: scope),
              !mistEnabled, !isClearingHistory, !Task.isCancelled,
              repository(for: asset) === source else {
            return []
        }
        guard case .managedBlob(let blobID, let fileExtension) = current.payloadLocation else {
            return []
        }
        let ext = ManagedBlobStore.sanitizeExtension(fileExtension)
        guard let data = try? await source.readManagedBlob(id: blobID, fileExtension: ext),
              !data.isEmpty,
              !mistEnabled, !isClearingHistory, !Task.isCancelled,
              repository(for: asset) === source else {
            return []
        }
        if source.mode != .memoryOnly {
            let stageInDesk = scope != .clipboardHistory
                && dragStagingDirectory == ClipboardDragProviderFactory.clipboardStagingDirectory
            let directory = stageInDesk ? ClipboardDragProviderFactory.deskStagingDirectory : dragStagingDirectory
            let generation = ClipboardDragProviderFactory.stagingGeneration(for: directory)
            if let url = try? await ClipboardDragProviderFactory.stageManagedFile(
                data, id: blobID, fileExtension: ext, directory: directory, generation: generation
            ) {
                guard !mistEnabled, !isClearingHistory, !Task.isCancelled,
                      repository(for: asset) === source,
                      ClipboardDragProviderFactory.stagingGeneration(for: directory) == generation else {
                    try? await ClipboardDragProviderFactory.clearStagedFiles(
                        removingBlobIDs: [blobID], stagingDirectory: directory
                    )
                    return []
                }
                return [url]
            }
        }
        if current.kind == .image, let image = NSImage(data: data) {
            return [image]
        }
        return []
    }

    @discardableResult
    public func previewWithQuickLook(_ asset: WeaveAsset, origin: ClipboardPreviewOrigin = .workspace) async -> Bool {
        guard !isClearingHistory else { return false }
        return await quickLookController.toggle(asset: asset, repository: repository(for: asset), origin: origin)
    }

    /// Writes transformed text (e.g. formatted JSON or SwiftUI color snippet) through the isolated pasteboard broker.
    @discardableResult
    public func copyText(_ text: String, forceCurrentHostOnly: Bool = false) -> Bool {
        let ephemeral = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText(text),
            contentFingerprint: "ephemeral-copy",
            byteCount: Int64(text.utf8.count)
        )
        let restrictLocal = forceCurrentHostOnly || shouldRestrictWriteToCurrentHost(for: ephemeral, plainTextOnly: true)
        return broker.writeBack(asset: ephemeral, blobData: nil, currentHostOnly: restrictLocal)
    }

    public func togglePin(_ asset: WeaveAsset) async {
        _ = try? await repository(for: asset).setPinned(
            id: asset.id,
            pinned: !asset.isPinnedInClipboard,
            in: .clipboardHistory
        )
        await reload()
    }

    public func promoteToDesk(_ asset: WeaveAsset, summaryTitle: String? = nil) async {
        do {
            guard let saved = try await saveToDesk(id: asset.id, source: repository(for: asset)) else { return }
            await reload()
            onDeliberateCollect?(summaryTitle ?? saved.defaultDisplayTitle)
        } catch {
            lastErrorSummary = LogRedactor.redact(error.localizedDescription)
        }
    }

    @discardableResult
    public func saveTextToDesk(_ text: String, title: String? = nil) async -> WeaveAsset? {
        guard !mistEnabled else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let data = Data(text.utf8)
        let fingerprint = ParsedPasteboardPayload.computeFingerprint(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: data
        )
        let now = Date()
        let cleanedAlias = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText(text),
            plainText: text,
            contentFingerprint: fingerprint,
            sourceBundleID: Bundle.main.bundleIdentifier,
            isPinned: false,
            sourceAvailability: .available,
            byteCount: Int64(data.count),
            createdAt: now,
            updatedAt: now,
            customAlias: (cleanedAlias?.isEmpty == false) ? cleanedAlias : nil
        )
        let draft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: asset,
            title: asset.preferredDisplayTitle,
            searchText: asset.defaultSearchableText,
            blobData: nil
        )
        do {
            let targetRepo = deskRepository
            let saved: WeaveAsset?
            do {
                let writeToken = beginRepositoryWrite(on: targetRepo)
                defer { endRepositoryWrite(writeToken) }
                saved = try await targetRepo.publishManagedAssets([draft]).first
            }
            if let saved {
                await reload()
                onDeliberateCollect?(saved.preferredDisplayTitle)
            }
            return saved
        } catch {
            lastErrorSummary = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    func saveToDesk(id: UUID, source: SQLiteAssetRepository) async throws -> WeaveAsset? {
        let desk = deskRepository
        if source === desk {
            return try await desk.promoteToDesk(id: id)
        }
        guard let asset = try await source.asset(id: id, in: .clipboardHistory) else { return nil }

        let payloadLocation: PayloadStorageLocation
        let blobData: Data?
        if case .managedBlob(let blobID, let ext) = asset.payloadLocation {
            blobData = try await source.readManagedBlob(id: blobID, fileExtension: ext)
            payloadLocation = .managedBlob(blobID: UUID(), fileExtension: ext)
        } else {
            blobData = nil
            payloadLocation = asset.payloadLocation
        }
        let occupied = try await desk.asset(id: id)
        let targetID = occupied.map { $0.contentFingerprint == asset.contentFingerprint ? id : UUID() } ?? id
        let promoted = WeaveAsset(
            id: targetID,
            kind: asset.kind,
            scopes: [.deskResident],
            payloadLocation: payloadLocation,
            plainText: asset.plainText,
            contentFingerprint: asset.contentFingerprint,
            sourceBundleID: asset.sourceBundleID,
            isPinned: false,
            sourceAvailability: asset.sourceAvailability,
            byteCount: asset.byteCount,
            createdAt: asset.createdAt,
            updatedAt: Date(),
            customAlias: asset.customAlias,
            tags: asset.tags,
            bundledFilePaths: asset.bundledFilePaths,
            detectedQRPayloads: asset.detectedQRPayloads,
            boardIDs: asset.boardIDs
        )
        let draft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: promoted,
            title: promoted.preferredDisplayTitle,
            searchText: promoted.defaultSearchableText,
            blobData: blobData
        )
        return try await desk.publishManagedAssets([draft]).first
    }

    public func remove(_ asset: WeaveAsset) async {
        await removeBatch([asset.id])
    }

    /// Probes external file references in clipboard history off the main thread without mounting
    /// unmounted volumes, recording availability changes in SQLite without altering sort order.
    @discardableResult
    public func scanMissingExternalReferences(force: Bool = false) async -> Set<UUID> {
        guard !mistEnabled else {
            missingExternalAssetIDs.removeAll()
            return []
        }
        if !force, Date().timeIntervalSince(lastMissingScanAt) < 2.0 {
            return missingExternalAssetIDs
        }
        missingScanGeneration &+= 1
        let scan = missingScanGeneration
        let activeRepo = repository
        isCheckingMissingReferences = true
        defer {
            if scan == missingScanGeneration {
                isCheckingMissingReferences = false
            }
        }
        let pageSize = 200
        var detectedMissing: Set<UUID> = []
        var updatedByID: [UUID: WeaveAsset] = [:]
        do {
            var cursor: WeaveAsset?
            repeat {
                let page = try await activeRepo.queryPage(
                    AssetQuery(scope: .clipboardHistory, limit: pageSize),
                    after: cursor,
                    externalReferencesOnly: true
                )
                guard !mistEnabled, scan == missingScanGeneration,
                      activeRepo === repository, !Task.isCancelled else {
                    return missingExternalAssetIDs
                }
                let external = page.filter { $0.payloadLocation.isExternalUserFile }
                let availabilityChecks = await Task.detached(priority: .utility) {
                    external.map { asset -> (WeaveAsset, SourceAvailability) in
                        let availability: SourceAvailability = ExternalAssetHelpers.isExternalSourceAvailable(for: asset)
                            ? .available
                            : .missingExternalFile
                        return (asset, availability)
                    }
                }.value
                guard !mistEnabled, scan == missingScanGeneration,
                      activeRepo === repository, !Task.isCancelled else {
                    return missingExternalAssetIDs
                }
                var changes: [(asset: WeaveAsset, availability: SourceAvailability)] = []
                for (asset, availability) in availabilityChecks {
                    if availability == .missingExternalFile {
                        detectedMissing.insert(asset.id)
                    }
                    if availability != asset.sourceAvailability {
                        changes.append((asset, availability))
                    }
                }
                if !changes.isEmpty {
                    let writeToken = beginRepositoryWrite(on: activeRepo)
                    defer { endRepositoryWrite(writeToken) }
                    try await activeRepo.recordSourceAvailability(changes, in: .clipboardHistory)
                    let refreshed = try await activeRepo.assets(
                        ids: changes.map { $0.asset.id },
                        in: .clipboardHistory
                    )
                    for asset in refreshed {
                        updatedByID[asset.id] = asset
                    }
                }
                cursor = page.count == pageSize ? page.last : nil
            } while cursor != nil

            guard !mistEnabled, scan == missingScanGeneration,
                  activeRepo === repository, !Task.isCancelled else {
                return missingExternalAssetIDs
            }
            missingExternalAssetIDs = detectedMissing
            lastMissingScanAt = Date()
            if !updatedByID.isEmpty {
                var didMutateVisible = false
                for index in items.indices {
                    if let updated = updatedByID[items[index].id] {
                        items[index] = updated
                        didMutateVisible = true
                    }
                }
                for index in recentClipboard.indices {
                    if let updated = updatedByID[recentClipboard[index].id] {
                        recentClipboard[index] = updated
                    }
                }
                if didMutateVisible {
                    itemsVersion &+= 1
                }
            }
            return detectedMissing
        } catch {
            return missingExternalAssetIDs
        }
    }

    /// Re-verifies clipboard external file references on disk and non-destructively removes only
    /// `.clipboardHistory` records whose source files no longer exist (preserving Desk ownership,
    /// external user files, and Undo Delete support).
    @discardableResult
    public func cleanMissingExternalReferences() async -> Int {
        guard !mistEnabled, !isCleaningMissingReferences, !isClearingHistory else { return 0 }
        isCleaningMissingReferences = true
        defer { isCleaningMissingReferences = false }
        let missingIDs = await scanMissingExternalReferences(force: true)
        guard !missingIDs.isEmpty, !mistEnabled else { return 0 }
        await removeBatch(missingIDs)
        missingExternalAssetIDs.subtract(missingIDs)
        lastMissingScanAt = Date()
        return missingIDs.count
    }

    public var hasSavedClipboardHistoryStore: Bool {
        guard isMemoryOnly, let stableDeskRepository else { return false }
        if case .persistent = stableDeskRepository.mode { return true }
        return false
    }

    public func clipboardHistoryCount(matching filter: ClipboardHistoryRemoval, savedHistory: Bool = false) async -> Int? {
        guard let source = clipboardHistoryRepository(savedHistory: savedHistory) else { return nil }
        return try? await source.clipboardHistoryCount(matching: filter)
    }

    public func retentionRemovalCount(for next: UserSettings, savedHistory: Bool = false) async -> Int? {
        guard let source = clipboardHistoryRepository(savedHistory: savedHistory) else { return nil }
        let count = try? await source.clipboardRetentionRemovalCount(settings: next)
        if !savedHistory, source !== repository { return nil }
        return count
    }

    func clipboardHistoryRepository(savedHistory: Bool) -> SQLiteAssetRepository? {
        if !savedHistory { return repository }
        return hasSavedClipboardHistoryStore ? stableDeskRepository : nil
    }

    public func clearClipboardHistory(matching filter: ClipboardHistoryRemoval, savedHistory: Bool = false) async {
        guard filter != .all || savedHistory else {
            await clearClipboardHistory()
            return
        }
        guard !isClearingHistory, let source = clipboardHistoryRepository(savedHistory: savedHistory) else { return }
        isClearingHistory = true
        historyClearFailed = false
        defer { isClearingHistory = false }
        let writeToken = beginRepositoryWrite(on: source)
        defer { endRepositoryWrite(writeToken) }

        if source === repository {
            let clearedAt = Date()
            clipboardClearGeneration &+= 1
            recordBootstrapClearEvent(
                filter == .all ? .all(clearedAt: clearedAt) : .filtered(filter, clearedAt: clearedAt)
            )
            for harvest in passiveHarvests.values { harvest.cancel() }
            invalidateScreenshotCapture()
            broker.suppressCurrent()
        }
        do {
            if filter == .all {
                cancelOCR(in: source, matchingIDs: nil)
                try await source.clearClipboardHistory()
                let survivors = try await source.query(AssetQuery())
                _ = await thumbnailService?.reconcileOrphanedThumbnails(keeping: survivors)
            } else {
                let removed = try await source.removeClipboardHistory(matching: filter)
                cancelOCR(in: source, matchingIDs: removed.affectedIDs)
                if source === repository {
                    for id in removed.affectedIDs { pasteQueue.remove(id) }
                    textEditUndoStack.removeAll { $0.repository === source && removed.affectedIDs.contains($0.assetID) }
                    deletedAssetUndoStack.removeAll()
                    syncUndoFlags()
                    publishQueueState()
                    await purgeStagedAndThumbnails(for: removed.deletedAssets)
                } else {
                    await thumbnailService?.removeThumbnails(for: removed.deletedAssets)
                }
                if !removed.affectedIDs.isEmpty {
                    try await source.compactClipboardHistoryAfterRemoval()
                }
            }
        } catch {
            recordHistoryClearError(error)
        }
        if source === repository { broker.suppressCurrent() }
        await reload()
    }

    public func clearClipboardHistory() async {
        guard !isClearingHistory else { return }
        isClearingHistory = true
        defer { isClearingHistory = false }
        let history = repository
        let desk = deskRepository
        let writeToken = beginRepositoryWrite(on: history)
        defer { endRepositoryWrite(writeToken) }
        let clearedAt = Date()
        clipboardClearGeneration &+= 1
        missingScanGeneration &+= 1
        lastMissingScanAt = .distantPast
        missingExternalAssetIDs.removeAll()
        recordBootstrapClearEvent(.all(clearedAt: clearedAt))
        historyClearFailed = false
        for harvest in passiveHarvests.values { harvest.cancel() }
        cancelOCR(in: history, matchingIDs: nil)
        invalidateScreenshotCapture()
        broker.suppressCurrent()
        thumbnails.removeAll()
        filePathThumbnails.removeAll()
        filePathThumbnailLoadsInFlight.removeAll()
        imageMetadata.removeAll()
        clearUndoStacks()
        clearSmartSuggestion()
        activeNLSearchPlan = nil
        clearPasteQueue()

        do {
            try quickLookController.purgeStagedFiles()
        } catch {
            recordHistoryClearError(error)
        }
        do {
            let deskAssets = try await desk.query(AssetQuery(scope: .deskResident))
            let deskBlobs = Set(deskAssets.compactMap { $0.payloadLocation.ownedBlobID })
            try await ClipboardDragProviderFactory.clearStagedFiles(
                preservingBlobIDs: deskBlobs, stagingDirectory: dragStagingDirectory
            )
        } catch {
            recordHistoryClearError(error)
        }
        do {
            try await history.clearClipboardHistory()
        } catch {
            recordHistoryClearError(error)
        }
        if let survivors = try? await desk.query(AssetQuery()) {
            _ = await thumbnailService?.reconcileOrphanedThumbnails(keeping: survivors)
        }
        broker.suppressCurrent()
        await reload()
    }

    public func popNextPendingBootstrapClear() -> PendingBootstrapClipboardClear? {
        guard !pendingBootstrapClipboardClears.isEmpty else { return nil }
        return pendingBootstrapClipboardClears.removeFirst()
    }

    public func beginBootstrapClearTracking() {
        bootstrapClearTrackingDepth += 1
    }

    public func endBootstrapClearTracking() {
        bootstrapClearTrackingDepth = max(0, bootstrapClearTrackingDepth - 1)
        if bootstrapClearTrackingDepth == 0 {
            trackedPostAttachBootstrapClears.removeAll()
        }
    }

    public func postAttachBootstrapClears(afterGeneration generation: UInt64) -> [PendingBootstrapClipboardClear] {
        trackedPostAttachBootstrapClears
            .filter { $0.generation > generation }
            .map(\.clear)
    }

    private func recordBootstrapClearEvent(_ event: PendingBootstrapClipboardClear) {
        if isAwaitingPersistentBootstrap && !isMemoryOnly {
            if case .all = event {
                pendingBootstrapClipboardClears = [event]
            } else {
                pendingBootstrapClipboardClears.append(event)
            }
        } else if bootstrapClearTrackingDepth > 0 && !isMemoryOnly {
            trackedPostAttachBootstrapClears.append(
                BootstrapClipboardClearEvent(generation: clipboardClearGeneration, clear: event)
            )
        }
    }

    public func recordHistoryClearError(_ error: any Error) {
        historyClearFailed = true
        lastErrorSummary = LogRedactor.redact(error.localizedDescription)
    }

    public func pause(duration: TimeInterval?) {
        broker.pause(duration: duration)
    }

    public func resume() {
        broker.resume()
    }

    public func refreshCaptureState() {
        broker.refreshCaptureState()
        if let countedDay = smartGroupCountsDay, !Calendar.current.isDateInToday(countedDay) {
            Task { [weak self] in
                await self?.reload()
            }
        }
    }

    @discardableResult
    public func requestInitialSystemAccess() -> ClipboardCaptureState {
        broker.requestInitialSystemAccess()
    }

    public func skipNextCopy() {
        broker.skipNextCopy()
    }

    public func cancelSkippingNextCopy() {
        broker.cancelSkippingNextCopy()
    }

    public func applyExcludedClipboardApplications(_ bundleIDs: Set<String>) {
        settings.excludedClipboardBundleIDs = bundleIDs
        broker.excludedBundleIDs = bundleIDs
    }

    public func openSystemSettingsForClipboardAccess() {
        if let paneURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard"),
           NSWorkspace.shared.open(paneURL) {
            return
        }
        guard let settingsURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "com.apple.systempreferences"
        ) else { return }
        NSWorkspace.shared.open(settingsURL)
    }

    func syncCaptureState(_ next: ClipboardCaptureState) {
        let wasPaused = isPaused
        captureState = next
        if isPaused && !wasPaused {
            publishPausedWingClaim()
        } else if wasPaused && !isPaused {
            onWingClaimChanged?(nil)
        }
    }

    /// Re-emits localized wing claims and Island search timestamps after an in-app language switch.
    public func refreshLocalizedOutputs() {
        if isPaused {
            publishPausedWingClaim()
        }
        if pasteQueue.isActive || !pasteQueue.isEmpty {
            publishQueueState()
        }
        publishSearchCatalog(clipboard: recentClipboard, desk: deskItems)
    }

    func publishPausedWingClaim() {
        let localizedPaused = localize("clipboard.wing.paused")
        let label = localizedPaused == "clipboard.wing.paused" ? "Paused" : localizedPaused
        onWingClaimChanged?(
            IslandWingClaim(
                id: "clipboard.paused",
                pluginID: ClipboardPlugin.pluginID,
                side: .left,
                priority: .ambient,
                label: label,
                symbolName: "pause",
                submittedAt: ProcessInfo.processInfo.systemUptime
            )
        )
    }

    public func setMistEnabled(_ enabled: Bool) {
        let changed = mistEnabled != enabled
        mistEnabled = enabled
        quickLookController.setMistEnabled(enabled)
        if !enabled {
            let needsFilterRefresh = !searchQuery.isEmpty
                || !selectedTags.isEmpty
                || selectedSourceBundleID != nil
                || followFrontmostApp
                || selectedSmartGroup != nil
                || selectedBoardID != nil
            if changed && needsFilterRefresh {
                scheduleHistoryReload()
            }
            return
        }
        missingScanGeneration &+= 1
        lastMissingScanAt = .distantPast
        missingExternalAssetIDs.removeAll()
        let stagingDir = dragStagingDirectory
        ClipboardDragProviderFactory.invalidateStaging(for: stagingDir)
        Task {
            try? await ClipboardDragProviderFactory.clearStagedFiles(stagingDirectory: stagingDir)
        }
        clearUndoStacks()
        clearSmartSuggestion()
        activeNLSearchPlan = nil
        let hadActiveFilter = !searchQuery.isEmpty
            || !selectedTags.isEmpty
            || selectedSourceBundleID != nil
            || followFrontmostApp
            || selectedSmartGroup != nil
            || selectedBoardID != nil
        if hadActiveFilter {
            suppressFilterReload = true
            searchQuery = ""
            selectedTags = []
            selectedSourceBundleID = nil
            followFrontmostApp = false
            selectedSmartGroup = nil
            selectedBoardID = nil
            suppressFilterReload = false
            // Drop any previously narrowed hit rows synchronously so no single-row existence
            // oracle persists even for a single frame while `reload()` restores the masked list.
            items = []
            hasMoreHistory = false
            scheduleHistoryReload()
        }
    }

    /// Applies updated persisted `UserSettings` (retention limits, excluded apps, persistence toggle,
    /// capture policy, sensitive regex rules, and ephemeral auto-burn).
    public func applySettings(_ next: UserSettings) async {
        if settings.clipboardAutoOCRImagesEnabled && !next.clipboardAutoOCRImagesEnabled {
            cancelAutomaticOCR()
        }
        if settings.watchSystemScreenshotsEnabled != next.watchSystemScreenshotsEnabled
            || settings.captureImagesEnabled != next.captureImagesEnabled
            || settings.clipboardMaxSinglePayloadBytes != next.clipboardMaxSinglePayloadBytes
            || settings.excludedClipboardBundleIDs != next.excludedClipboardBundleIDs
            || settings.clipboardPersistenceEnabled != next.clipboardPersistenceEnabled {
            invalidateScreenshotCapture()
        }
        settings = next
        publishPrefersPlainTextPreference()
        pasteQueue.afterPasteKey = next.clipboardPasteQueueAfterKey
        broker.maxPayloadBytes = max(1, Int(next.clipboardMaxSinglePayloadBytes))
        broker.excludedBundleIDs = next.excludedClipboardBundleIDs
        broker.capturePolicy = next.capturePolicy
        broker.preservesBrowserHTML = next.clipboardPreservesBrowserHTML
        broker.sensitiveFilter = SensitiveContentFilter(
            isEnabled: next.sensitiveRegexFilterEnabled,
            customPatterns: next.customSensitiveRegexPatterns
        )
        let desiredMemoryOnly = !next.clipboardPersistenceEnabled
        if desiredMemoryOnly != targetMemoryOnly || desiredMemoryOnly != isMemoryOnly || activeStorageSwitchTask != nil {
            await setMemoryOnly(desiredMemoryOnly)
        }
        guard targetMemoryOnly == desiredMemoryOnly else { return }
        if let evicted = try? await repository.enforceRetentionReturningRemoved(settings: next), !evicted.isEmpty {
            await purgeStagedAndThumbnails(for: evicted)
        }
        guard targetMemoryOnly == desiredMemoryOnly else { return }
        syncEphemeralBurnTimer()
        await reload()
    }

    func syncEphemeralBurnTimer() {
        ephemeralBurnGeneration &+= 1
        let generation = ephemeralBurnGeneration
        ephemeralBurnTask?.cancel()
        ephemeralBurnTask = nil
        guard broker.isRunning, let minutes = settings.ephemeralBurnMinutes, minutes > 0 else {
            return
        }
        let repo = self.repository
        ephemeralBurnTask = Task { @MainActor [weak self] in
            guard let self else { return }
            guard let earliest = try? await repo.earliestUnpinnedClipboardDate() else {
                // Zero unpinned ephemeral items -> stay completely idle until the next ingest/reload.
                if self.ephemeralBurnGeneration == generation {
                    self.ephemeralBurnTask = nil
                }
                return
            }
            guard !Task.isCancelled,
                  self.ephemeralBurnGeneration == generation,
                  self.broker.isRunning,
                  self.repository === repo,
                  let activeMinutes = self.settings.ephemeralBurnMinutes,
                  activeMinutes > 0 else {
                return
            }
            let expirationDate = earliest.addingTimeInterval(Double(activeMinutes) * 60.0)
            let waitSeconds = max(0.05, min(86_400.0, expirationDate.timeIntervalSinceNow + 0.1))
            if expirationDate.timeIntervalSinceNow > 0 {
                do {
                    try await Task.sleep(for: .seconds(waitSeconds))
                } catch {
                    return
                }
            }
            guard !Task.isCancelled,
                  self.ephemeralBurnGeneration == generation,
                  self.broker.isRunning,
                  self.repository === repo else {
                return
            }
            let evicted = (try? await repo.enforceRetentionReturningRemoved(settings: self.settings)) ?? []
            guard !Task.isCancelled,
                  self.ephemeralBurnGeneration == generation,
                  self.repository === repo else {
                return
            }
            if !evicted.isEmpty {
                await self.purgeStagedAndThumbnails(for: evicted)
                await self.reload()
            } else {
                // Clock skew or item was pinned/removed concurrently; clear handle and re-evaluate cleanly.
                self.ephemeralBurnTask = nil
                if let nextEarliest = try? await repo.earliestUnpinnedClipboardDate(),
                   nextEarliest > earliest {
                    self.syncEphemeralBurnTimer()
                }
            }
        }
    }

    /// Exposed for unit verification of zero-idle ephemeral burn scheduling.
    var hasScheduledEphemeralBurnTask: Bool {
        ephemeralBurnTask != nil
    }

    @discardableResult
    public func attachPersistentDeskRepository(_ persistentRepo: SQLiteAssetRepository, useForClipboard: Bool) -> Bool {
        let previousDeskRepo = stableDeskRepository
        let previousClipRepo = repository
        stableDeskRepository = persistentRepo
        isAwaitingPersistentBootstrap = false
        if useForClipboard {
            if previousClipRepo !== persistentRepo {
                clearUndoStacks()
                missingScanGeneration &+= 1
                lastMissingScanAt = .distantPast
                missingExternalAssetIDs.removeAll()
            }
            repository = persistentRepo
            isMemoryOnly = false
            targetMemoryOnly = false
            settings.clipboardPersistenceEnabled = true
            return false
        } else {
            let shouldDetach = previousClipRepo === persistentRepo || previousClipRepo === previousDeskRepo
            if shouldDetach {
                storageModeEpoch &+= 1
                for harvest in passiveHarvests.values { harvest.cancel() }
                invalidateScreenshotCapture()
                broker.suppressCurrent()
                pendingOCRQueue.removeAll { !$0.scopes.contains(.deskResident) && !$0.scopes.contains(.captureHistory) }
                let prevID = ObjectIdentifier(previousClipRepo)
                for (key, flight) in inFlightOCRTasks where key.repositoryID == prevID {
                    flight.task.cancel()
                }
                quickLookController.cleanUpStagedFiles()
                let maxBytes = max(1, Int(UserSettings.defaultManagedBlobSoftLimitBytes))
                repository = SQLiteAssetRepository.makeMemoryFallback(
                    blobStore: ManagedBlobStore(memoryOnlyWithMaxPayloadBytes: maxBytes)
                )
                clearVolatileClipboardState()
                missingScanGeneration &+= 1
                lastMissingScanAt = .distantPast
                missingExternalAssetIDs.removeAll()
                ClipboardDragProviderFactory.invalidateStaging(for: dragStagingDirectory)
            }
            isMemoryOnly = true
            targetMemoryOnly = true
            settings.clipboardPersistenceEnabled = false
            return shouldDetach
        }
    }

    public func prepareForPersistentBootstrapRecovery(wantsPersistentClipboard: Bool) {
        cancelPendingStorageSwitches()
        isAwaitingPersistentBootstrap = true
        targetMemoryOnly = !wantsPersistentClipboard
    }

    public func degradeToMemoryOnly(reason: String) {
        let redacted = LogRedactor.redact(reason)
        isAwaitingPersistentBootstrap = false
        pendingBootstrapClipboardClears.removeAll()
        trackedPostAttachBootstrapClears.removeAll()
        isMemoryOnly = true
        targetMemoryOnly = true
        settings.clipboardPersistenceEnabled = false
        lastErrorSummary = redacted
        if repository.mode != .memoryOnly {
            storageModeEpoch &+= 1
            for harvest in passiveHarvests.values { harvest.cancel() }
            let maxBytes = max(1, Int(UserSettings.defaultManagedBlobSoftLimitBytes))
            repository = SQLiteAssetRepository.makeMemoryFallback(
                blobStore: ManagedBlobStore(memoryOnlyWithMaxPayloadBytes: maxBytes)
            )
        }
    }

    public func setMemoryOnly(_ enabled: Bool) async {
        let task = scheduleStorageModeSwitch(memoryOnly: enabled)
        await task.value
    }

    @discardableResult
    func scheduleStorageModeSwitch(memoryOnly enabled: Bool) -> Task<Void, Never> {
        let currentlyMatchesMode = (enabled == isMemoryOnly)
            && (enabled ? repository.mode == .memoryOnly : repository.mode != .memoryOnly)
        let matchesBootstrapState = isAwaitingPersistentBootstrap
            && enabled == isMemoryOnly
            && (enabled || stableDeskRepository == nil || repository === stableDeskRepository)
        if activeStorageSwitchTask == nil && enabled == targetMemoryOnly && (currentlyMatchesMode || matchesBootstrapState) {
            return Task { @MainActor in }
        }
        if let existing = activeStorageSwitchTask, targetMemoryOnly == enabled {
            return existing
        }
        storageSwitchGeneration &+= 1
        let generation = storageSwitchGeneration
        targetMemoryOnly = enabled
        activeStorageSwitchTask?.cancel()

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.storageSwitchGeneration == generation {
                    self.activeStorageSwitchTask = nil
                }
            }
            await self.performStorageModeSwitch(memoryOnly: enabled, generation: generation)
        }
        activeStorageSwitchTask = task
        return task
    }

    private func performStorageModeSwitch(memoryOnly enabled: Bool, generation: UInt64) async {
        guard !Task.isCancelled, storageSwitchGeneration == generation else { return }
        if !enabled && isAwaitingPersistentBootstrap {
            isMemoryOnly = false
            settings.clipboardPersistenceEnabled = true
            if let stableDeskRepository, repository !== stableDeskRepository {
                let previous = repository
                storageModeEpoch &+= 1
                for harvest in passiveHarvests.values { harvest.cancel() }
                invalidateScreenshotCapture()
                broker.suppressCurrent()
                pendingOCRQueue.removeAll { !$0.scopes.contains(.deskResident) && !$0.scopes.contains(.captureHistory) }
                for (key, flight) in inFlightOCRTasks where key.repositoryID == ObjectIdentifier(previous) {
                    flight.task.cancel()
                }
                repository = stableDeskRepository
                clearVolatileClipboardState()
                onRepositoryChanged?(stableDeskRepository)
                await previous.close()
                if !Task.isCancelled, storageSwitchGeneration == generation {
                    await reload()
                }
            }
            return
        }
        if enabled == isMemoryOnly && (enabled ? repository.mode == .memoryOnly : repository.mode != .memoryOnly) {
            settings.clipboardPersistenceEnabled = !enabled
            return
        }

        do {
            let newRepo: SQLiteAssetRepository
            if enabled {
                newRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
            } else if let stableDeskRepository, case .persistent = stableDeskRepository.mode {
                newRepo = stableDeskRepository
            } else {
                guard let dbURL = persistentDatabaseURL, let blobsURL = persistentBlobsURL else { return }
                let newBlobStore = try await ManagedBlobStore.openAsync(mode: .persistent(rootURL: blobsURL))
                try Task.checkCancellation()
                newRepo = try await SQLiteAssetRepository.openAsync(
                    mode: .persistent(databaseURL: dbURL),
                    blobStore: newBlobStore,
                    hooks: storageOpenHooks
                )
            }

            guard !Task.isCancelled, storageSwitchGeneration == generation else {
                if newRepo !== stableDeskRepository {
                    await newRepo.close()
                }
                return
            }

            let oldRepo = repository
            // The bootstrap owns migration and closure of its shared Desk repository.
            let ownsOldRepository = oldRepo !== stableDeskRepository && oldRepo !== newRepo
            storageModeEpoch &+= 1
            for harvest in passiveHarvests.values { harvest.cancel() }
            invalidateScreenshotCapture()
            broker.suppressCurrent()
            pendingOCRQueue.removeAll { !$0.scopes.contains(.deskResident) && !$0.scopes.contains(.captureHistory) }
            for (key, flight) in inFlightOCRTasks where key.repositoryID == ObjectIdentifier(oldRepo) {
                flight.task.cancel()
            }
            if enabled {
                quickLookController.cleanUpStagedFiles()
            }
            repository = newRepo
            isMemoryOnly = enabled
            settings.clipboardPersistenceEnabled = !enabled
            clearVolatileClipboardState()
            onRepositoryChanged?(newRepo)

            if enabled {
                try? await ClipboardDragProviderFactory.clearStagedFiles(
                    stagingDirectory: dragStagingDirectory
                )
            }
            if ownsOldRepository {
                await oldRepo.close()
            }
            guard !Task.isCancelled, storageSwitchGeneration == generation else { return }
            await reload()
        } catch is CancellationError {
            return
        } catch {
            guard storageSwitchGeneration == generation else { return }
            let redacted = LogRedactor.redact(String(describing: error))
            Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                .error("Async storage mode switch failed; degrading to memory-only mode: \(redacted, privacy: .public)")
            degradeToMemoryOnly(reason: redacted)
            onStorageDegraded?(redacted)
            await reload()
        }
    }

    private func clearVolatileClipboardState() {
        items.removeAll()
        recentClipboard.removeAll()
        availableSourceApps.removeAll()
        availableTagCounts.removeAll()
        availableTags.removeAll()
        boardCounts.removeAll()
        allCountsByKind.removeAll()
        totalClipboardCount = 0
        pinnedClipboardCount = 0
        thumbnails.removeAll()
        filePathThumbnails.removeAll()
        filePathThumbnailLoadsInFlight.removeAll()
        imageMetadata.removeAll()
        clearUndoStacks()
        clearSmartSuggestion()
        activeNLSearchPlan = nil
        clearPasteQueue()
    }

    public static func formattedByteCount(_ byteCount: Int64) -> String {
        WeaveAssetFormatting.formattedByteCount(byteCount)
    }

    public static func relativeTimeLabel(
        for date: Date,
        now: Date = Date(),
        localize: ((String) -> String)? = nil
    ) -> String {
        WeaveAssetFormatting.relativeTimeLabel(for: date, now: now, localize: localize)
    }

    public static func sourceAppDisplayName(forBundleID bundleID: String?, fallback: String) -> String {
        SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: fallback).displayName
    }

    public static func sourceAppIcon(forBundleID bundleID: String?, fallbackName: String = "") -> NSImage? {
        SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: fallbackName).icon
    }

    func publishSearchCatalog(clipboard: [WeaveAsset], desk: [WeaveAsset]) {
        let now = Date()
        // Reserve capacity for both groups even when one outnumbers the search catalog.
        func searchCandidates(_ assets: [WeaveAsset], in scope: RetentionScope) -> [WeaveAsset] {
            let loose = assets.filter { !$0.isPinned(in: scope) }
            let pinned = assets.filter { $0.isPinned(in: scope) }
            let looseCount = min(loose.count, max(20, 40 - pinned.count))
            return Array(pinned.prefix(40 - looseCount)) + loose.prefix(looseCount)
        }
        let clipboardHits = searchCandidates(clipboard, in: .clipboardHistory).map { asset in
            IslandSearchItem(
                id: asset.id.uuidString,
                group: .clipboard,
                title: asset.defaultDisplayTitle,
                body: asset.defaultSearchableText,
                kindLabel: asset.kind.rawValue,
                timeLabel: Self.relativeTimeLabel(for: asset.updatedAt, now: now, localize: localize)
            )
        }
        let deskHits = searchCandidates(desk, in: .deskResident).map { asset in
            IslandSearchItem(
                id: asset.id.uuidString,
                group: .desk,
                title: asset.defaultDisplayTitle,
                body: asset.defaultSearchableText,
                kindLabel: asset.kind.rawValue,
                timeLabel: Self.relativeTimeLabel(for: asset.updatedAt, now: now, localize: localize)
            )
        }
        onSearchCatalogUpdated?(clipboardHits + deskHits)
    }
}
