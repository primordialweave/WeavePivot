import AppKit
import Foundation
import ImageIO
import Observation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveMediaUI

/// Unified state store coordinating local SQLite FTS5 persistence, memory-only mode switching,

@MainActor
extension ClipboardStore {
    // MARK: - Multi-Select Batch Merge & Bulk Operations (`CLP-19`)

    @discardableResult
    public func mergeAndCopy(
        _ assets: [WeaveAsset],
        separator: String,
        yieldFocus: Bool = false,
        allowDirectPaste: Bool = true
    ) async -> DirectPasteOutcome? {
        guard let merged = ClipboardBatchMerger.mergeText(from: assets, separator: separator) else {
            return nil
        }
        let request = preparePasteRequest(yieldFocus: yieldFocus, allowDirectPaste: allowDirectPaste)
        guard copyText(merged) else { return .copyFailed }
        let outcome = await performDirectPaste(request.direct, writtenChangeCount: broker.board.changeCount)
        lastDirectPasteOutcome = outcome
        return outcome
    }

    public func promoteBatchToDesk(_ ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        let source = repository
        let writeToken = beginRepositoryWrite(on: source)
        defer { endRepositoryWrite(writeToken) }
        let deskWriteToken = beginRepositoryWrite(on: deskRepository)
        defer { endRepositoryWrite(deskWriteToken) }
        var savedCount = 0
        for id in ids {
            do {
                if try await saveToDesk(id: id, source: source) != nil { savedCount += 1 }
            } catch {
                lastErrorSummary = LogRedactor.redact(error.localizedDescription)
            }
        }
        await reload()
        if savedCount > 0 { onDeliberateCollect?("\(savedCount)") }
    }

    public func removeBatch(_ ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        let sourceRepo = repository
        let writeToken = beginRepositoryWrite(on: sourceRepo)
        defer { endRepositoryWrite(writeToken) }
        let removalGeneration = clipboardClearGeneration
        var snapshots: [DeletedAssetSnapshot] = []
        var snapshotBlobBytes: Int64 = 0
        if !mistEnabled {
            for id in ids {
                guard let existing = try? await sourceRepo.asset(id: id, in: .clipboardHistory) else { continue }
                var blobBytes: Data? = nil
                if case .managedBlob(let blobID, let ext) = existing.payloadLocation {
                    if snapshotBlobBytes + existing.byteCount <= Self.maxDeleteUndoSnapshotBytes,
                       let data = try? await sourceRepo.readManagedBlob(id: blobID, fileExtension: ext) {
                        blobBytes = data
                        snapshotBlobBytes += Int64(data.count)
                    }
                }
                if existing.payloadLocation.ownedBlobID == nil || blobBytes != nil {
                    snapshots.append(DeletedAssetSnapshot(asset: existing, blobData: blobBytes))
                }
            }
        }
        var knownRemovedBlobIDs: Set<UUID> = []
        for item in (items + recentClipboard + deskItems) where ids.contains(item.id) {
            if let blobID = item.payloadLocation.ownedBlobID {
                knownRemovedBlobIDs.insert(blobID)
            }
        }
        var deletedAssets: [WeaveAsset] = []
        do {
            guard removalGeneration == clipboardClearGeneration, sourceRepo === repository else { return }
            deletedAssets = try await sourceRepo.remove(ids: ids, from: .clipboardHistory)
        } catch {
            lastErrorSummary = LogRedactor.redact(error.localizedDescription)
            snapshots.removeAll()
        }
        if !snapshots.isEmpty && sourceRepo === repository && removalGeneration == clipboardClearGeneration && !mistEnabled {
            deletedAssetUndoStack.append(DeletedClipboardBatch(entries: snapshots, repository: sourceRepo))
            if deletedAssetUndoStack.count > 5 {
                deletedAssetUndoStack.removeFirst(deletedAssetUndoStack.count - 5)
            }
        }
        for id in ids {
            thumbnails.removeValue(forKey: id)
            imageMetadata.removeValue(forKey: id)
            pasteQueue.remove(id)
        }
        missingExternalAssetIDs.subtract(ids)
        textEditUndoStack.removeAll { $0.repository === sourceRepo && ids.contains($0.assetID) }
        syncUndoFlags()
        var stagedIDsToPurge = ids
        let removedBlobIDs = knownRemovedBlobIDs.union(deletedAssets.compactMap { $0.payloadLocation.ownedBlobID })
        stagedIDsToPurge.formUnion(removedBlobIDs)
        quickLookController.purgeStagedFiles(matchingIDs: stagedIDsToPurge)
        if !removedBlobIDs.isEmpty {
            try? await ClipboardDragProviderFactory.clearStagedFiles(
                removingBlobIDs: removedBlobIDs,
                stagingDirectory: dragStagingDirectory
            )
        }
        if !deletedAssets.isEmpty {
            await thumbnailService?.removeThumbnails(for: deletedAssets)
        }
        publishQueueState()
        await reload()
    }

    public func purgeStagedAndThumbnails(for removedAssets: [WeaveAsset]) async {
        guard !removedAssets.isEmpty else { return }
        let removedIDs = Set(removedAssets.map(\.id))
        let removedBlobIDs = Set(removedAssets.compactMap { $0.payloadLocation.ownedBlobID })
        for id in removedIDs {
            thumbnails.removeValue(forKey: id)
            imageMetadata.removeValue(forKey: id)
            pasteQueue.remove(id)
        }
        quickLookController.purgeStagedFiles(matchingIDs: removedIDs.union(removedBlobIDs))
        if !removedBlobIDs.isEmpty {
            try? await ClipboardDragProviderFactory.clearStagedFiles(
                removingBlobIDs: removedBlobIDs,
                stagingDirectory: dragStagingDirectory
            )
        }
        await thumbnailService?.removeThumbnails(for: removedAssets.filter { $0.scopes.count == 1 })
        publishQueueState()
    }

    // MARK: - Custom Alias & Tags (`CLP-20`)

    @discardableResult
    public func updateAssetMetadata(
        _ asset: WeaveAsset,
        customAlias: String?,
        tags: [String]
    ) async -> WeaveAsset? {
        let updated = try? await repository(for: asset).updateMetadata(
            id: asset.id,
            customAlias: customAlias,
            tags: tags
        )
        await reload()
        return updated
    }

    public func addTag(_ tag: String, to asset: WeaveAsset) async {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var next = asset.tags
        next.append(trimmed)
        _ = await updateAssetMetadata(asset, customAlias: asset.customAlias, tags: next)
    }

    public func removeTag(_ tag: String, from asset: WeaveAsset) async {
        let next = asset.tags.filter { $0.caseInsensitiveCompare(tag) != .orderedSame }
        _ = await updateAssetMetadata(asset, customAlias: asset.customAlias, tags: next)
    }

    // MARK: - Custom Pinboards (`CLP-P1-01`)

    @discardableResult
    public func createPinboard(name: String, iconName: String = "bookmark", materialRaw: String = "celadonJade") -> ClipboardPinboard? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let nextOrder = (settings.clipboardPinboards.map(\.sortOrder).max() ?? -1) + 1
        let board = ClipboardPinboard(name: trimmed, iconName: iconName, materialRaw: materialRaw, sortOrder: nextOrder)
        settings.clipboardPinboards.append(board)
        onPinboardsChanged?(settings.clipboardPinboards)
        return board
    }

    public func updatePinboard(_ board: ClipboardPinboard) {
        let trimmed = board.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = settings.clipboardPinboards.firstIndex(where: { $0.id == board.id }) else { return }
        var normalized = board
        normalized.name = String(trimmed.prefix(32))
        settings.clipboardPinboards[idx] = normalized
        onPinboardsChanged?(settings.clipboardPinboards)
    }

    public func deletePinboard(id: UUID) async {
        settings.clipboardPinboards.removeAll { $0.id == id }
        if selectedBoardID == id { selectedBoardID = nil }
        onPinboardsChanged?(settings.clipboardPinboards)
        try? await repository.removeBoardReferences(boardID: id)
        if deskRepository !== repository {
            try? await deskRepository.removeBoardReferences(boardID: id)
        }
        await reload()
    }

    @discardableResult
    public func toggleBoardMembership(_ asset: WeaveAsset, boardID: UUID) async -> WeaveAsset? {
        guard settings.clipboardPinboards.contains(where: { $0.id == boardID }) else { return nil }
        var next = asset.boardIDs
        if let idx = next.firstIndex(of: boardID) {
            next.remove(at: idx)
        } else {
            next.append(boardID)
        }
        let updated = try? await repository(for: asset).updateBoardMembership(id: asset.id, boardIDs: next)
        await reload()
        return updated
    }

    @discardableResult
    public func assignToBoard(_ asset: WeaveAsset, boardID: UUID) async -> WeaveAsset? {
        guard settings.clipboardPinboards.contains(where: { $0.id == boardID }),
              !asset.boardIDs.contains(boardID) else { return asset }
        let updated = try? await repository(for: asset).updateBoardMembership(id: asset.id, boardIDs: asset.boardIDs + [boardID])
        await reload()
        return updated
    }

    // MARK: - Encrypted `.weaveclip` Backup Export & Import (`CLP-P1-06`)

    public func exportEncryptedBackup(
        to destinationURL: URL,
        password: String,
        scope: ClipboardBackupScope,
        iterations: UInt32 = ClipboardBackupService.defaultPBKDF2Iterations
    ) async throws -> ClipboardBackupExportReport {
        try await ClipboardBackupService.exportBackup(
            from: repository,
            pinboards: settings.clipboardPinboards,
            scope: scope,
            password: password,
            mistEnabled: mistEnabled,
            to: destinationURL,
            iterations: iterations
        )
    }

    public func importEncryptedBackup(
        from sourceURL: URL,
        password: String
    ) async throws -> ClipboardBackupImportReport {
        let targetRepo = repository
        let writeToken = beginRepositoryWrite(on: targetRepo)
        defer { endRepositoryWrite(writeToken) }
        let report = try await ClipboardBackupService.importBackup(
            from: sourceURL,
            password: password,
            into: targetRepo,
            existingPinboards: settings.clipboardPinboards,
            sensitiveFilter: broker.sensitiveFilter,
            mistEnabled: mistEnabled
        )
        if report.mergedPinboardCount > 0 {
            settings.clipboardPinboards = report.mergedPinboards
            onPinboardsChanged?(report.mergedPinboards)
        }
        await reload()
        return report
    }

    // MARK: - On-Device Intelligence & Safe Shortcuts Helpers (`CLP-P2-01`..`CLP-P2-03`)

    public var onDeviceIntelligenceAvailability: ClipboardIntelligenceAvailability {
        intelligenceService.currentAvailability(userEnabled: settings.clipboardOnDeviceIntelligenceEnabled)
    }

    public func clearSmartSuggestion() {
        activeSmartSuggestionAssetID = nil
        activeSmartSuggestion = nil
        isGeneratingSmartSuggestion = false
    }

    @discardableResult
    public func requestSmartSuggestion(for asset: WeaveAsset) async -> ClipboardSmartSuggestion? {
        guard !mistEnabled else {
            clearSmartSuggestion()
            return nil
        }
        activeSmartSuggestionAssetID = asset.id
        activeSmartSuggestion = nil
        isGeneratingSmartSuggestion = true
        let suggestion = await intelligenceService.suggestMetadata(
            for: asset,
            pinboards: settings.clipboardPinboards,
            sensitiveFilter: broker.sensitiveFilter,
            userEnabled: settings.clipboardOnDeviceIntelligenceEnabled,
            mistEnabled: mistEnabled
        )
        guard !mistEnabled, activeSmartSuggestionAssetID == asset.id else {
            clearSmartSuggestion()
            return nil
        }
        activeSmartSuggestion = suggestion
        isGeneratingSmartSuggestion = false
        return suggestion
    }

    /// Returns the most recent non-sensitive clipboard text/link/OCR item for macOS Shortcuts (`CLP-P2-01`).
    public func latestSafeClipboardTextForIntent(boardID: UUID? = nil) async -> String? {
        guard !mistEnabled else { return nil }
        guard let recent = try? await repository.query(
            AssetQuery(scope: .clipboardHistory, limit: 20, boardID: boardID)
        ) else {
            return nil
        }
        for asset in recent {
            guard let text = asset.readableText ?? asset.ocrText ?? asset.detectedQRPayloads.first else { continue }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if broker.sensitiveFilter.match(in: trimmed) != nil { continue }
            return trimmed
        }
        return nil
    }

    /// Searches clipboard history (including natural-language queries) and strips sensitive entries for Shortcuts (`CLP-P2-01`).
    public func searchSafeClipboardTextsForIntent(
        query: String,
        boardID: UUID? = nil,
        limit: Int = 5
    ) async -> [String] {
        guard !mistEnabled else { return [] }
        let clampedLimit = min(max(limit, 1), 10)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceCandidates = availableSourceApps.map { source in
            let info = SourceAppMetadataResolver.shared.resolve(
                bundleID: source.bundleID,
                fallbackName: source.bundleID
            )
            return ClipboardSourceAppCandidate(bundleID: source.bundleID, displayName: info.displayName)
        }
        let plan = trimmed.isEmpty
            ? ClipboardNLSearchPlan()
            : await intelligenceService.parseNaturalLanguageQuery(
                trimmed,
                availableSources: sourceCandidates,
                userEnabled: settings.clipboardOnDeviceIntelligenceEnabled,
                mistEnabled: false
            )
        let bounds = plan.timeWindow?.dateBounds(now: Date())
        let matches = (try? await repository.query(
            AssetQuery(
                scope: .clipboardHistory,
                kind: plan.kind,
                searchText: plan.keywords.first,
                sourceBundleID: plan.resolvedSourceBundleID,
                limit: 60,
                smartGroupBit: plan.smartGroup?.sqlBit,
                updatedSince: bounds?.since,
                boardID: boardID
            )
        )) ?? []

        var results: [String] = []
        results.reserveCapacity(clampedLimit)
        for asset in matches {
            if let before = bounds?.before, asset.updatedAt >= before { continue }
            if plan.keywords.count > 1 {
                let allHit = plan.keywords.allSatisfy { kw in
                    ClipboardAdvancedMatcher.matches(asset: asset, query: kw, mode: .standard, mistEnabled: false)
                }
                if !allHit { continue }
            }
            guard let text = asset.readableText ?? asset.ocrText ?? asset.detectedQRPayloads.first else { continue }
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, broker.sensitiveFilter.match(in: clean) == nil else { continue }
            results.append(clean)
            if results.count >= clampedLimit { break }
        }
        return results
    }

    // MARK: - Local Automation Rules Execution (`CLP-P1-03`)

    func applyAutomationRules(
        to initialAsset: WeaveAsset,
        in targetRepository: SQLiteAssetRepository
    ) async -> WeaveAsset {
        isApplyingAutomationRule = true
        defer { isApplyingAutomationRule = false }

        let matched = ClipboardAutomationRuleEngine.matchingRules(
            for: initialAsset,
            rules: settings.clipboardAutomationRules,
            mistEnabled: mistEnabled
        )
        guard !matched.isEmpty else { return initialAsset }

        var current = initialAsset
        var triggeredWorkflows = Set<UUID>()
        for rule in matched {
            guard !mistEnabled, self.repository === targetRepository else { break }
            switch rule.action {
            case .addTag(let rawTag):
                let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty,
                   !current.tags.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }),
                   let updated = try? await targetRepository.updateMetadata(
                       id: current.id,
                       customAlias: current.customAlias,
                       tags: current.tags + [trimmed]
                   ) {
                    current = updated
                }
            case .assignToPinboard(let boardID):
                if settings.clipboardPinboards.contains(where: { $0.id == boardID }),
                   !current.boardIDs.contains(boardID),
                   let updated = try? await targetRepository.updateBoardMembership(
                       id: current.id,
                       boardIDs: current.boardIDs + [boardID]
                   ) {
                    current = updated
                }
            case .pinItem:
                if !current.isPinnedInClipboard,
                   let updated = try? await targetRepository.setPinned(
                       id: current.id,
                       pinned: true,
                       in: .clipboardHistory
                   ) {
                    current = updated
                }
            case .applyTextTransform(let rawTransform):
                if let kind = TextTransformKind(rawValue: rawTransform),
                   let text = current.readableText,
                   let transformed = AssetContextDetector.transform(text, using: kind),
                   transformed != text {
                    let contentType = current.kind == .link ? "public.url" : "public.utf8-plain-text"
                    let newFP = ParsedPasteboardPayload.computeFingerprint(
                        kind: current.kind,
                        contentType: contentType,
                        data: Data(transformed.utf8)
                    )
                    if let updated = try? await targetRepository.updateTextContent(
                        id: current.id,
                        newText: transformed,
                        newFingerprint: newFP
                    ) {
                        current = updated
                    }
                }
            case .runWorkflow(let workflowID):
                if triggeredWorkflows.insert(workflowID).inserted {
                    onTriggerAutomationWorkflow?(workflowID, current.id)
                }
            }
        }
        return current
    }

    // MARK: - System Screenshot File Ingestion (`CLP-24`)

    static let systemScreenshotBundleID = "com.apple.screencaptureui"

    public func invalidateScreenshotCapture() {
        screenshotGeneration &+= 1
        for task in screenshotTasks.values { task.cancel() }
    }

    public func screenshotCaptureTicket() -> UInt64? {
        guard broker.allowsPassiveCapture,
              settings.watchSystemScreenshotsEnabled,
              settings.captureImagesEnabled,
              !broker.excludedBundleIDs.contains(Self.systemScreenshotBundleID) else { return nil }
        return screenshotGeneration
    }

    /// Non-destructively ingests a newly saved macOS screenshot file into managed storage (deduplicated via SHA-256).
    /// Never modifies or deletes the user's original screenshot file.
    @discardableResult
    public func ingestScreenshotFile(_ url: URL) async -> WeaveAsset? {
        guard let ticket = screenshotCaptureTicket() else { return nil }
        return await ingestScreenshotFile(url, ticket: ticket)
    }

    @discardableResult
    public func ingestScreenshotFile(_ url: URL, ticket: UInt64) async -> WeaveAsset? {
        guard !Task.isCancelled, screenshotCaptureTicket() == ticket,
              SystemScreenshotWatcher.isLikelyScreenshotFilename(url.lastPathComponent) else {
            return nil
        }

        let requestID = UUID()
        let initialMaximumBytes = min(settings.clipboardMaxSinglePayloadBytes, Int64(repository.blobStore.maxPayloadBytes))
        let task = Task { @MainActor [weak self] () -> WeaveAsset? in
            guard let data = await SystemScreenshotWatcher.readScreenshot(at: url, maximumBytes: initialMaximumBytes),
                  !Task.isCancelled,
                  let self,
                  self.screenshotCaptureTicket() == ticket else { return nil }

            let activeRepository = self.repository
            guard Int64(data.count) <= min(self.settings.clipboardMaxSinglePayloadBytes, Int64(activeRepository.blobStore.maxPayloadBytes)) else {
                return nil
            }
            let ext = url.pathExtension.lowercased()
            let digest = ManagedBlobStore.sha256Hex(of: data)
            let scopes: Set<RetentionScope> = self.isMemoryOnly ? [.clipboardHistory] : [.deskResident, .clipboardHistory]
            let draft = SQLiteAssetRepository.ManagedAssetDraft(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: scopes,
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: ext),
                    contentFingerprint: "capture-png:\(digest)",
                    sourceBundleID: Self.systemScreenshotBundleID,
                    byteCount: Int64(data.count)
                ),
                title: url.lastPathComponent,
                searchText: "\(url.lastPathComponent) screenshot capture \(ext)",
                blobData: data
            )
            do {
                let saved: WeaveAsset?
                do {
                    let writeToken = self.beginRepositoryWrite(on: activeRepository)
                    defer { self.endRepositoryWrite(writeToken) }
                    saved = try await activeRepository.publishManagedAssets([draft]).first
                }
                guard let saved, !Task.isCancelled, self.screenshotCaptureTicket() == ticket else { return nil }
                await self.reload()
                if self.autoOCRImages && saved.ocrText == nil && !Task.isCancelled {
                    self.enqueueBackgroundOCR(for: saved)
                }
                return saved
            } catch is CancellationError {
                return nil
            } catch {
                self.lastErrorSummary = LogRedactor.redact(error.localizedDescription)
                return nil
            }
        }
        screenshotTasks[requestID] = task
        defer { screenshotTasks.removeValue(forKey: requestID) }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

}
