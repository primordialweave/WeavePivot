import AppKit
import Foundation
import ImageIO
import Observation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveMediaUI

/// Unified state store coordinating local SQLite FTS5 persistence, memory-only mode switching,

enum ImageTextCopyOutcome: Equatable {
    case copiedText
    case copiedBarcode
    case noText
    case recognitionFailed
    case copyFailed
    case unavailable
}

enum ClipboardImageAnalysisError: Error {
    case unavailable
    case recognitionFailed
}

@MainActor
extension ClipboardStore {
    // MARK: - Local Offline Image OCR & QR/Barcode Intelligence (`CLP-06`, `CLP-P0-04`)

    /// Copies an explicit OCR selection and records the resulting text through normal history intake.
    @discardableResult
    public func copyRecognizedText(
        _ text: String,
        sourceBundleID: String? = Bundle.main.bundleIdentifier,
        forceCurrentHostOnly: Bool = false
    ) -> Bool {
        guard !mistEnabled, !text.isEmpty, copyText(text, forceCurrentHostOnly: forceCurrentHostOnly) else { return false }
        if !isClearingHistory,
           let payload = broker.payloadForWrittenText(
               text, sourceBundleID: sourceBundleID, byteLimit: settings.clipboardMaxSinglePayloadBytes
           ) {
            enqueueHistoryCapture([payload], sourceBundleID: sourceBundleID, isRecognizedText: true)
        }
        return true
    }

    func copyImageText(_ asset: WeaveAsset) async -> ImageTextCopyOutcome {
        switch await imageAnalysis(for: asset, automatic: false) {
        case .success(let analysis):
            guard let content = analysis.ocrText ?? analysis.barcodes.first else { return .noText }
            guard copyRecognizedText(content) else { return .copyFailed }
            return analysis.ocrText == nil ? .copiedBarcode : .copiedText
        case .failure(.recognitionFailed):
            return .recognitionFailed
        case .failure(.unavailable):
            return .unavailable
        }
    }

    /// Runs local OCR and barcode recognition, indexes the results and optionally copies the text.
    @discardableResult
    public func extractTextFromImage(_ asset: WeaveAsset, copyToPasteboard: Bool = true) async -> String? {
        let analysis = await analyzeImageVision(asset, copyToPasteboard: copyToPasteboard)
        return analysis?.ocrText ?? analysis?.barcodes.first
    }

    @discardableResult
    public func analyzeImageVision(
        _ asset: WeaveAsset,
        copyToPasteboard: Bool = false
    ) async -> ImageVisionAnalysis? {
        guard case .success(let analysis) = await imageAnalysis(for: asset, automatic: false),
              !analysis.isEmpty else { return nil }
        if copyToPasteboard, let content = analysis.ocrText ?? analysis.barcodes.first, !copyRecognizedText(content) {
            return nil
        }
        return analysis
    }

    private func imageAnalysis(
        for asset: WeaveAsset,
        automatic: Bool
    ) async -> Result<ImageVisionAnalysis, ClipboardImageAnalysisError> {
        guard asset.kind == .image, !Task.isCancelled, !isClearingHistory,
              automatic || !mistEnabled else { return .failure(.unavailable) }
        let repo = repository(for: asset)
        let scope: RetentionScope = if asset.scopes.contains(.deskResident) {
            .deskResident
        } else if asset.scopes.contains(.captureHistory) {
            .captureHistory
        } else {
            .clipboardHistory
        }
        guard let current = try? await repo.asset(id: asset.id, in: scope),
              canUseOCRResult(for: asset, repository: repo, automatic: automatic) else {
            return .failure(.unavailable)
        }
        if current.ocrText != nil || (automatic && !current.detectedQRPayloads.isEmpty) {
            return .success(ImageVisionAnalysis(ocrText: current.ocrText, barcodes: current.detectedQRPayloads))
        }
        guard let ocrService, case .managedBlob(let blobID, let ext) = current.payloadLocation else {
            return .failure(.recognitionFailed)
        }

        let key = StoredAssetKey(repository: repo, assetID: asset.id)
        var flight = inFlightOCRTasks[key]
        if let existing = flight, !automatic, existing.task.isCancelled {
            _ = await existing.task.value
            return await imageAnalysis(for: asset, automatic: false)
        }

        if flight == nil {
            let token = UUID()
            let task = Task<Result<ImageVisionAnalysis, ClipboardImageAnalysisError>, Never> { @MainActor [weak self] in
                defer {
                    if let self, self.inFlightOCRTasks[key]?.token == token {
                        self.inFlightOCRTasks.removeValue(forKey: key)
                        self.automaticOCRKeys.remove(key)
                        self.ocrInFlightIDs = Set(self.inFlightOCRTasks.keys.map(\.assetID))
                    }
                }
                do {
                    let blobData = try await repo.readManagedBlob(id: blobID, fileExtension: ext)
                    try Task.checkCancellation()
                    let decodeWorker = Task.detached(priority: .userInitiated) {
                        Self.decodeImageForOCR(blobData)
                    }
                    guard let cgImage = await withTaskCancellationHandler(
                        operation: { await decodeWorker.value },
                        onCancel: { decodeWorker.cancel() }
                    ) else {
                        try Task.checkCancellation()
                        return .failure(.recognitionFailed)
                    }
                    try Task.checkCancellation()
                    let analysis = try await ocrService.analyzeImage(
                        cgImage,
                        languages: ["zh-Hans", "zh-Hant", "en-US"]
                    )
                    try Task.checkCancellation()
                    guard let self,
                          self.canUseOCRResult(for: asset, repository: repo, automatic: self.automaticOCRKeys.contains(key)) else {
                        return .failure(.unavailable)
                    }
                    if !analysis.isEmpty {
                        guard try await repo.updateImageVisionIntelligence(
                            id: asset.id, ocrText: analysis.ocrText, qrPayloads: analysis.barcodes
                        ) != nil else { return .failure(.unavailable) }
                        guard self.canUseOCRResult(for: asset, repository: repo, automatic: self.automaticOCRKeys.contains(key)) else {
                            return .failure(.unavailable)
                        }
                        await self.reload()
                    }
                    return .success(analysis)
                } catch is CancellationError {
                    return .failure(.unavailable)
                } catch {
                    return .failure(.recognitionFailed)
                }
            }
            flight = (token, current.scopes, task)
            inFlightOCRTasks[key] = flight
            ocrInFlightIDs.insert(asset.id)
            if automatic { automaticOCRKeys.insert(key) }
        }

        if !automatic { automaticOCRKeys.remove(key) }
        guard let flight else { return .failure(.unavailable) }
        let result = await flight.task.value
        guard (try? await repo.asset(id: asset.id, in: scope))?.payloadLocation == current.payloadLocation,
              canUseOCRResult(for: asset, repository: repo, automatic: automatic) else {
            return .failure(.unavailable)
        }
        return result
    }

    private func canUseOCRResult(
        for asset: WeaveAsset, repository: SQLiteAssetRepository, automatic: Bool
    ) -> Bool {
        !Task.isCancelled && !isClearingHistory && (automatic || !mistEnabled)
            && self.repository(for: asset) === repository
    }

    func enqueueBackgroundOCR(for asset: WeaveAsset) {
        let key = StoredAssetKey(repository: repository(for: asset), assetID: asset.id)
        guard autoOCRImages, settings.clipboardAutoOCRImagesEnabled, ocrService != nil,
              !pendingOCRQueue.contains(where: { $0.id == asset.id }),
              inFlightOCRTasks[key] == nil else {
            return
        }
        pendingOCRQueue.append(asset)
        guard ocrWorkerTask == nil else { return }
        ocrWorkerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, !self.isClearingHistory, !self.pendingOCRQueue.isEmpty {
                let next = self.pendingOCRQueue.removeFirst()
                _ = await self.imageAnalysis(for: next, automatic: true)
                // Gentle throttle to avoid hogging CPU during bursts of copied images.
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
            if !Task.isCancelled { self?.ocrWorkerTask = nil }
        }
    }

    func cancelOCR(in targetRepo: SQLiteAssetRepository, matchingIDs affectedIDs: Set<UUID>?) {
        let targetRepoID = ObjectIdentifier(targetRepo)
        if let affectedIDs {
            guard !affectedIDs.isEmpty else { return }
            pendingOCRQueue.removeAll { asset in
                repository(for: asset) === targetRepo && affectedIDs.contains(asset.id)
            }
            for (key, flight) in inFlightOCRTasks
                where key.repositoryID == targetRepoID && affectedIDs.contains(key.assetID) {
                flight.task.cancel()
                automaticOCRKeys.remove(key)
            }
        } else {
            pendingOCRQueue.removeAll { asset in
                repository(for: asset) === targetRepo
                    && !asset.scopes.contains(.deskResident)
                    && !asset.scopes.contains(.captureHistory)
            }
            for (key, flight) in inFlightOCRTasks
                where key.repositoryID == targetRepoID
                    && !flight.scopes.contains(.deskResident)
                    && !flight.scopes.contains(.captureHistory) {
                flight.task.cancel()
                automaticOCRKeys.remove(key)
            }
        }
        if pendingOCRQueue.isEmpty {
            ocrWorkerTask?.cancel()
            ocrWorkerTask = nil
        }
    }

    private nonisolated static func decodeImageForOCR(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        var maxPixelSize = 2_400
        if let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = info[kCGImagePropertyPixelWidth] as? Int,
           let height = info[kCGImagePropertyPixelHeight] as? Int,
           width > 0, height > 0 {
            maxPixelSize = min(2_400, max(width, height))
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    func cancelAutomaticOCR() {
        pendingOCRQueue.removeAll()
        ocrWorkerTask?.cancel()
        ocrWorkerTask = nil
        for key in automaticOCRKeys { inFlightOCRTasks[key]?.task.cancel() }
        automaticOCRKeys.removeAll()
    }

    // MARK: - Inline Text Editing, Snippets & Transformations (`CLP-08`, `CLP-09`)

    /// Manually creates a reusable text snippet (pinned by default so rolling retention keeps it).
    @discardableResult
    public func createSnippet(text: String, pinned: Bool = true) async -> WeaveAsset? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let data = Data(text.utf8)
        let fingerprint = ParsedPasteboardPayload.computeFingerprint(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: data
        )
        let now = Date()
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText(text),
            plainText: text,
            contentFingerprint: fingerprint,
            sourceBundleID: Bundle.main.bundleIdentifier,
            isPinned: pinned,
            sourceAvailability: .available,
            byteCount: Int64(data.count),
            createdAt: now,
            updatedAt: now
        )
        do {
            let targetRepo = repository
            let saved: WeaveAsset
            do {
                let writeToken = beginRepositoryWrite(on: targetRepo)
                defer { endRepositoryWrite(writeToken) }
                let upserted = try await targetRepo.upsert(
                    asset,
                    title: asset.defaultDisplayTitle,
                    searchText: asset.defaultSearchableText
                )
                if pinned && !upserted.isPinnedInClipboard {
                    saved = (try? await targetRepo.setPinned(
                        id: upserted.id,
                        pinned: true,
                        in: .clipboardHistory
                    )) ?? upserted
                } else {
                    saved = upserted
                }
            }
            await reload()
            return items.first { $0.id == saved.id } ?? saved
        } catch {
            lastErrorSummary = LogRedactor.redact(String(describing: error))
            return nil
        }
    }

    /// Updates a text item in place (with 1-step undo backup) or saves edited text as a new clipboard item.
    @discardableResult
    public func updateTextAsset(
        _ asset: WeaveAsset,
        newText: String,
        saveAsNew: Bool = false
    ) async -> WeaveAsset? {
        guard !newText.isEmpty else { return nil }
        if saveAsNew {
            return await createSnippet(text: newText, pinned: asset.isPinnedInClipboard)
        }
        let previousText = asset.readableText
        let data = Data(newText.utf8)
        let fingerprint = ParsedPasteboardPayload.computeFingerprint(
            kind: asset.kind == .link ? .link : .text,
            contentType: asset.kind == .link ? "public.url" : "public.utf8-plain-text",
            data: data
        )
        do {
            let repo = repository(for: asset)
            let updated = try await repo.updateTextContent(
                id: asset.id,
                newText: newText,
                newFingerprint: fingerprint
            )
            if let previousText, let updated {
                if updated.id == asset.id {
                    textEditUndoStack.append(TextEditUndoEntry(
                        assetID: updated.id,
                        kind: asset.kind,
                        previousText: previousText,
                        repository: repo
                    ))
                    if textEditUndoStack.count > Self.maxTextEditUndoDepth {
                        textEditUndoStack.removeFirst(textEditUndoStack.count - Self.maxTextEditUndoDepth)
                    }
                    syncUndoFlags()
                } else {
                    textEditUndoStack.removeAll { $0.repository === repo && $0.assetID == asset.id }
                    syncUndoFlags()
                }
            }
            await reload()
            return updated
        } catch {
            lastErrorSummary = LogRedactor.redact(String(describing: error))
            return nil
        }
    }

    @discardableResult
    public func undoLastTextEdit() async -> Bool {
        guard !mistEnabled else { return false }
        guard let backup = textEditUndoStack.popLast() else { return false }
        syncUndoFlags()
        guard backup.repository === repository else { return false }
        let data = Data(backup.previousText.utf8)
        let isLink = backup.kind == .link
        let fingerprint = ParsedPasteboardPayload.computeFingerprint(
            kind: isLink ? .link : .text,
            contentType: isLink ? "public.url" : "public.utf8-plain-text",
            data: data
        )
        let restored = try? await backup.repository.updateTextContent(
            id: backup.assetID,
            newText: backup.previousText,
            newFingerprint: fingerprint
        )
        await reload()
        return restored != nil
    }

    /// Restores the most recently removed clipboard history item(s) (`⌘Z`, `CLP-P0-04`).
    /// Never modifies external user files; only re-publishes metadata and owned managed blobs.
    @discardableResult
    public func undoLastDelete() async -> Int {
        guard let batch = deletedAssetUndoStack.popLast() else { return 0 }
        syncUndoFlags()
        guard batch.repository === repository else { return 0 }

        var drafts: [SQLiteAssetRepository.ManagedAssetDraft] = []
        drafts.reserveCapacity(batch.entries.count)
        for entry in batch.entries {
            var asset = entry.asset
            asset.scopes = [.clipboardHistory]
            if case .managedBlob(_, let ext) = asset.payloadLocation {
                guard let blobData = entry.blobData else { continue }
                asset.payloadLocation = .managedBlob(blobID: UUID(), fileExtension: ext)
                drafts.append(SQLiteAssetRepository.ManagedAssetDraft(
                    asset: asset,
                    title: asset.preferredDisplayTitle,
                    searchText: asset.defaultSearchableText,
                    blobData: blobData
                ))
            } else {
                drafts.append(SQLiteAssetRepository.ManagedAssetDraft(
                    asset: asset,
                    title: asset.preferredDisplayTitle,
                    searchText: asset.defaultSearchableText,
                    blobData: nil
                ))
            }
        }
        guard !drafts.isEmpty else { return 0 }
        do {
            let restored = try await batch.repository.publishManagedAssets(drafts)
            await reload()
            return restored.count
        } catch {
            lastErrorSummary = LogRedactor.redact(error.localizedDescription)
            return 0
        }
    }

    func syncUndoFlags() {
        canUndoLastTextEdit = !textEditUndoStack.isEmpty
        canUndoLastDelete = !deletedAssetUndoStack.isEmpty
        lastDeletedCount = deletedAssetUndoStack.last?.entries.count ?? 0
    }

    func clearUndoStacks() {
        textEditUndoStack.removeAll()
        deletedAssetUndoStack.removeAll()
        syncUndoFlags()
    }

    /// Runs an offline text transformation and either copies the result or replaces the item in place (`CLP-09`).
    @discardableResult
    public func applyTransform(
        _ kind: TextTransformKind,
        to asset: WeaveAsset,
        replaceInPlace: Bool = false
    ) async -> String? {
        guard let sourceText = asset.readableText,
              let transformed = AssetContextDetector.transform(sourceText, using: kind),
              !transformed.isEmpty else {
            return nil
        }
        if replaceInPlace {
            _ = await updateTextAsset(asset, newText: transformed, saveAsNew: false)
        }
        _ = copyText(transformed)
        return transformed
    }

    // MARK: - Sequential Paste Queue (`CLP-18`)

    public func togglePasteQueue() {
        pasteQueue.toggleActive()
        publishQueueState()
    }

    public func setPasteQueueActive(_ active: Bool) {
        pasteQueue.setActive(active)
        publishQueueState()
    }

    public func setPasteQueueMode(_ mode: PasteQueueMode) {
        pasteQueue.mode = mode
        publishQueueState()
    }

    public func enqueueToPasteQueue(_ assetIDs: [UUID]) {
        guard !assetIDs.isEmpty else { return }
        pasteQueue.setActive(true)
        pasteQueue.enqueueBatch(assetIDs)
        publishQueueState()
    }

    public func skipNextInPasteQueue() {
        _ = pasteQueue.skipNext()
        publishQueueState()
    }

    public func removeFromPasteQueue(_ assetID: UUID) {
        pasteQueue.remove(assetID)
        publishQueueState()
    }

    /// Reorders an item inside the sequential paste queue using display/paste order indices (`CLP-P0-04`).
    public func moveInPasteQueue(from sourceIndex: Int, to destinationIndex: Int) {
        let count = pasteQueue.count
        guard (0..<count).contains(sourceIndex),
              (0..<count).contains(destinationIndex),
              sourceIndex != destinationIndex else {
            return
        }
        if pasteQueue.mode == .fifo {
            pasteQueue.move(from: sourceIndex, to: destinationIndex)
        } else {
            // In LIFO mode, display order is reversed from `queuedAssetIDs`.
            let rawSource = (count - 1) - sourceIndex
            let rawDest = (count - 1) - destinationIndex
            pasteQueue.move(from: rawSource, to: rawDest)
        }
        publishQueueState()
    }

    /// Moves a queued item earlier (`offset < 0`) or later (`offset > 0`) in the active paste order (`CLP-P0-04`).
    public func moveInPasteQueue(assetID: UUID, offset: Int) {
        let orderedIDs = orderedPasteQueueIDs
        guard let idx = orderedIDs.firstIndex(of: assetID) else { return }
        let target = min(max(0, idx + offset), orderedIDs.count - 1)
        moveInPasteQueue(from: idx, to: target)
    }

    /// Queued asset IDs ordered from next-to-paste (`①`) to last (`CLP-P0-04`).
    public var orderedPasteQueueIDs: [UUID] {
        pasteQueue.mode == .fifo ? pasteQueue.queuedAssetIDs : Array(pasteQueue.queuedAssetIDs.reversed())
    }

    /// Resolves currently queued assets in exact paste order (`①`, `②`, ...).
    public var orderedQueuedAssets: [WeaveAsset] {
        var lookup: [UUID: WeaveAsset] = [:]
        for asset in recentClipboard { lookup[asset.id] = asset }
        for asset in items { lookup[asset.id] = asset }
        return orderedPasteQueueIDs.compactMap { lookup[$0] }
    }

    public func clearPasteQueue() {
        pasteQueue.clear()
        publishQueueState()
    }

    /// Sets the optional follow-up key (`None` / `Tab` / `Return`) sent after Paste Queue direct paste (`CLP-P1-05`).
    public func setPasteQueueAfterKey(_ key: PasteQueueAfterKey) {
        guard pasteQueue.afterPasteKey != key || settings.clipboardPasteQueueAfterKey != key else { return }
        pasteQueue.afterPasteKey = key
        settings.clipboardPasteQueueAfterKey = key
        publishQueueState()
        onPasteQueueAfterKeyChanged?(key)
    }

    /// Splits a multi-line / TSV / CSV / custom-delimited text entry into sequential Paste Queue items (`CLP-P1-05`).
    /// Blocked under Mist Shield; caps segments at `ClipboardTextSplitter.maxSplitSegments` (128).
    @discardableResult
    public func splitAndEnqueue(
        _ asset: WeaveAsset,
        delimiter: SplitCopyDelimiter,
        customDelimiter: String? = nil
    ) async -> Int {
        guard !mistEnabled, let sourceText = asset.readableText else { return 0 }
        let segments = ClipboardTextSplitter.split(
            sourceText,
            delimiter: delimiter,
            customDelimiter: customDelimiter
        )
        guard segments.count >= 2 else { return 0 }

        let targetRepo = repository
        let startModeEpoch = storageModeEpoch
        let writeToken = beginRepositoryWrite(on: targetRepo)
        defer { endRepositoryWrite(writeToken) }
        let baseDate = Date()
        var queuedIDs: [UUID] = []
        queuedIDs.reserveCapacity(segments.count)

        for (index, segment) in segments.enumerated() {
            guard self.storageModeEpoch == startModeEpoch, !mistEnabled else { break }
            let stamp = baseDate.addingTimeInterval(Double(index) * 0.001)
            let fingerprint = ParsedPasteboardPayload.computeFingerprint(
                kind: .text,
                contentType: "public.utf8-plain-text",
                data: Data(segment.utf8)
            )
            let child = WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText(segment),
                plainText: segment,
                contentFingerprint: fingerprint,
                sourceBundleID: asset.sourceBundleID,
                isPinned: false,
                sourceAvailability: .available,
                byteCount: Int64(segment.utf8.count),
                createdAt: stamp,
                updatedAt: stamp
            )
            if let saved = try? await self.repository.upsert(child) {
                queuedIDs.append(saved.id)
            }
        }

        guard !queuedIDs.isEmpty else { return 0 }
        pasteQueue.setActive(true)
        pasteQueue.enqueueBatch(queuedIDs)
        publishQueueState()
        await reload()
        return queuedIDs.count
    }

    /// Pops the next queued item (`FIFO`/`LIFO`) and writes or directly pastes it (`⌃⇧V`, `CLP-18`, `CLP-P1-05`).
    /// Works seamlessly even when Accessibility permission is absent (falls back to pasteboard copy without blocking).
    @discardableResult
    public func popAndPasteNextFromQueue(yieldFocus: Bool = true) async -> DirectPasteOutcome? {
        let request = preparePasteRequest(yieldFocus: yieldFocus, afterPasteKey: pasteQueue.afterPasteKey)
        while let nextID = pasteQueue.peekNext {
            let source = repository
            let item: WeaveAsset?
            do {
                item = try await source.asset(id: nextID, in: .clipboardHistory)
            } catch {
                return .copyFailed
            }
            guard source === repository, ownsUnchangedPasteboard(request), pasteQueue.peekNext == nextID else {
                return nil
            }
            if let item {
                return await pasteOrCopy(item, plainTextOnly: nil, request: request, queuedID: nextID)
            }
            // Remove only a known missing record. A busy or superseded request keeps the queue intact.
            pasteQueue.popNext()
            publishQueueState()
        }
        return nil
    }

    func publishQueueState() {
        onQueueChanged?(pasteQueue)
        if pasteQueue.isActive || !pasteQueue.isEmpty {
            let fmt = localize("clipboard.wing.queue")
            let label = fmt == "clipboard.wing.queue"
                ? "Queue \(pasteQueue.count)"
                : String(format: fmt, pasteQueue.count)
            onQueueWingClaimChanged?(
                IslandWingClaim(
                    id: "clipboard.queue",
                    pluginID: "builtin.clipboard.queue",
                    side: .right,
                    priority: .ambient,
                    label: label,
                    symbolName: "queue",
                    submittedAt: ProcessInfo.processInfo.systemUptime
                )
            )
        } else {
            onQueueWingClaimChanged?(nil)
        }
    }

}
