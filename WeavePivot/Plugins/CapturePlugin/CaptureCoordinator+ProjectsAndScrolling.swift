import AppKit
import ApplicationServices
import CryptoKit
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

/// Loaded non-destructive capture studio state for editing an existing historical capture (`CAP-P0-03`, `CAP-P0-04`).

@MainActor
extension CaptureCoordinator {
    // MARK: - Quick Access & Legacy Preview Actions (`CAP-P1-06`)

    public func copyLastCapture() {
        guard isAvailable, let output = lastOutput, copyCompletedCapture(output) else { return }
        queueCompletedCapture(output)
        dismissPreviewPanel()
        session.cancelOrDismiss()
    }

    public func saveLastCapture(to url: URL) throws {
        guard let output = lastOutput else { return }
        try output.pngData.write(to: url, options: .atomic)
        copyCompletedCapture(output)
        queueCompletedCapture(output)
        dismissPreviewPanel()
        session.cancelOrDismiss()
    }

    public func presentSavePanelForLastCapture() {
        guard let output = lastOutput else { return }
        presentSavePanelForOutput(output, dismissingCardID: nil)
    }

    func presentSavePanelForOutput(_ output: CaptureOutput, dismissingCardID: UUID?) {
        let generation = lifecycleGeneration
        let name = captureFilename(
            sourceBundleID: output.sourceBundleID,
            pixelWidth: output.region.pixelWidth,
            pixelHeight: output.region.pixelHeight,
            fileExtension: output.format.fileExtension
        )
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard let url = await JadeFileDialog.save(suggestedName: name, types: [output.format.utType]),
                  self.isAvailable, self.lifecycleGeneration == generation else { return }
            let pngData = output.pngData
            do {
                try await Task.detached(priority: .userInitiated) {
                    try pngData.write(to: url, options: .atomic)
                }.value
                guard self.isAvailable, self.lifecycleGeneration == generation else { return }
                if let cardID = dismissingCardID {
                    self.quickAccessStack.dismiss(id: cardID, callbacks: self.makeQuickAccessCallbacks())
                    self.isPreviewOverlayActive = !self.quickAccessStack.isEmpty
                } else {
                    self.dismissPreviewPanel()
                }
                self.session.cancelOrDismiss()
            } catch {
                guard self.isAvailable, self.lifecycleGeneration == generation else { return }
                let redacted = LogRedactor.redact(error.localizedDescription)
                self.lastErrorMessage = redacted
                if self.presentsOverlays, NSApp != nil {
                    JadeToastPresenter.shared.show(redacted, tone: .error)
                }
            }
        }
    }

    @discardableResult
    public func collectLastCaptureToDesk() async -> WeaveAsset? {
        guard !Task.isCancelled, captureTask == nil, collectionTask == nil, let output = lastOutput else { return nil }
        lastErrorMessage = nil
        let generation = captureGeneration
        let task = Task { [weak self] in
            await self?.collectCaptureToDesk(output, generation: generation)
        }
        collectionTask = task
        let asset = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard captureGeneration == generation else { return asset }
        collectionTask = nil
        if asset != nil {
            dismissPreviewPanel()
            session.cancelOrDismiss()
        }
        return asset
    }

    @discardableResult
    public func collectCaptureToDesk(_ output: CaptureOutput) async -> WeaveAsset? {
        await collectCaptureToDesk(output, generation: captureGeneration)
    }

    func captureFilename(
        sourceBundleID: String?,
        pixelWidth: Int,
        pixelHeight: Int,
        fileExtension: String,
        date: Date = Date()
    ) -> String {
        let appName = sourceBundleID.flatMap { bundleID in
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName
                ?? bundleID.split(separator: ".").last.map(String.init)
        }
        return CaptureFilenameFormatter.format(
            template: filenameTemplate, date: date, appName: appName,
            pixelWidth: pixelWidth, pixelHeight: pixelHeight, extension: fileExtension
        )
    }

    func copyCaptureScopes() -> Set<RetentionScope> {
        let includeClipboard = shouldIncludeClipboardScopeOnCopy?() ?? true
        return includeClipboard ? [.captureHistory, .clipboardHistory] : [.captureHistory]
    }

    func collectCaptureToDesk(_ output: CaptureOutput, generation: UInt64) async -> WeaveAsset? {
        await persistCaptureAsset(output, scopes: copyCaptureScopes().union([.deskResident]), generation: generation)
    }

    func persistCaptureAsset(
        _ output: CaptureOutput,
        scopes: Set<RetentionScope>,
        generation: UInt64
    ) async -> WeaveAsset? {
        guard isAvailable, captureGeneration == generation, !Task.isCancelled else { return nil }
        return await queueCompletedCapture(output, scopes: scopes).value
    }

    @discardableResult
    func copyCompletedCapture(_ output: CaptureOutput) -> Bool {
        guard isAvailable else { return false }
        guard pasteboardWriter(output.pngData, output.cgImage) else {
            lastErrorMessage = localize("capture.copy.failed")
            if presentsOverlays, NSApp != nil {
                JadeToastPresenter.shared.show(localize("capture.copy.failed"), tone: .warning)
            }
            return false
        }
        lastErrorMessage = nil
        return true
    }

    /// A completed result belongs to the plugin lifetime, not to the next interactive selection.
    @discardableResult
    func queueCompletedCapture(
        _ output: CaptureOutput,
        originalOutput: CaptureOutput? = nil,
        document: CaptureAnnotationDocument? = nil,
        scopes: Set<RetentionScope>? = nil,
        tracksCollection: Bool = false
    ) -> Task<WeaveAsset?, Never> {
        let original = originalOutput ?? lastOriginalOutput ?? output
        let annotation = document ?? lastAnnotationDocument
        let scopes = scopes ?? copyCaptureScopes()
        let generation = lifecycleGeneration
        let repository = repository
        let id = UUID()
        if tracksCollection { completedCollectionID = id }
        let task = Task { @MainActor [weak self] in
            guard let self else { return nil as WeaveAsset? }
            defer {
                self.completedCaptureTasks.removeValue(forKey: id)
                if self.completedCollectionID == id {
                    self.completedCollectionID = nil
                    self.collectionTask = nil
                }
            }
            return await self.persistCompletedCapture(
                output, originalOutput: original, document: annotation, scopes: scopes,
                repository: repository, generation: generation
            )
        }
        completedCaptureTasks[id] = task
        return task
    }

    private func persistCompletedCapture(
        _ output: CaptureOutput,
        originalOutput: CaptureOutput,
        document: CaptureAnnotationDocument,
        scopes: Set<RetentionScope>,
        repository: SQLiteAssetRepository,
        generation: UInt64
    ) async -> WeaveAsset? {
        guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
        let hasProjectEdits = !document.isEmpty
        let originalBase = hasProjectEdits ? originalOutput : output
        let blobID = UUID()
        do {
            let rawData = originalBase.pngData
            let fingerprint = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    let hash = SHA256.hash(data: rawData).map { String(format: "%02x", $0) }.joined()
                    continuation.resume(returning: hash)
                }
            }
            guard lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            let now = Date()
            let title = captureFilename(
                sourceBundleID: output.sourceBundleID,
                pixelWidth: output.region.pixelWidth,
                pixelHeight: output.region.pixelHeight,
                fileExtension: output.format.fileExtension,
                date: now
            )
            let ext = originalBase.format.fileExtension
            let resolvedSource = output.sourceBundleID ?? Bundle.main.bundleIdentifier
            let asset = WeaveAsset(
                id: UUID(),
                kind: .image,
                scopes: scopes,
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: ext),
                contentFingerprint: "capture-png:\(fingerprint)",
                sourceBundleID: resolvedSource,
                isPinned: false,
                sourceAvailability: .available,
                byteCount: Int64(originalBase.pngData.count),
                createdAt: now,
                updatedAt: now,
                customAlias: title
            )
            var stored = try await repository.publishManagedAssets([
                .init(
                    asset: asset,
                    title: title,
                    searchText: "\(title) screenshot capture \(ext)",
                    blobData: originalBase.pngData
                )
            ]).first
            guard lifecycleGeneration == generation, !Task.isCancelled, let initialStored = stored else { return stored }

            if hasProjectEdits, let projectJSON = document.encodedJSON() {
                stored = try await repository.saveCaptureProjectEdit(
                    id: initialStored.id,
                    renderedBlobData: output.pngData,
                    renderedExtension: output.format.fileExtension,
                    projectJSON: projectJSON,
                    now: now
                ) ?? initialStored
            }

            guard lifecycleGeneration == generation, !Task.isCancelled, let finalAsset = stored else { return stored }
            lastRecordedCaptureAssetID = finalAsset.id
            if scopes.contains(.deskResident) {
                lastCollectedAssetID = finalAsset.id
                onAssetCollected?(finalAsset, output.region)
            }
            onCaptureHistoryRecorded?(finalAsset, output)
            indexCaptureAssetInBackground(asset: finalAsset, renderedImage: output.cgImage)
            return finalAsset
        } catch {
            guard lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            let message = LogRedactor.redact(error.localizedDescription)
            lastErrorMessage = message
            if !isPreviewOverlayActive {
                session.failCapture(message)
            }
            return nil
        }
    }

    // MARK: - Historical Capture Non-Destructive Project Studio (`CAP-P0-03`, `CAP-P0-04`)

    public func loadEditableProject(for asset: WeaveAsset) async -> CaptureLoadedProject? {
        guard isAvailable, asset.kind == .image else { return nil }
        let generation = lifecycleGeneration
        do {
            guard let record = try await repository.fetchCaptureProject(id: asset.id),
                  isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            let originalData = try await repository.readManagedBlob(
                id: record.originalBlobID,
                fileExtension: record.originalBlobExtension
            )
            guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            let rawJSON = record.projectJSON
            // ImageIO decodes synchronously; keep full pixel decompression off Swift's cooperative pool
            // and off the main thread (`kCGImageSourceShouldCacheImmediately: true`) so first draw never stalls.
            let decodedPair: (CGImage, CaptureAnnotationDocument)? = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let decodeOptions: [CFString: Any] = [
                        kCGImageSourceShouldCache: true,
                        kCGImageSourceShouldCacheImmediately: true
                    ]
                    guard let source = CGImageSourceCreateWithData(originalData as CFData, nil),
                          let cgImage = CGImageSourceCreateImageAtIndex(source, 0, decodeOptions as CFDictionary) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let doc: CaptureAnnotationDocument
                    if let rawJSON, let decoded = CaptureAnnotationDocument.decodeJSON(rawJSON) {
                        doc = decoded
                    } else {
                        doc = CaptureAnnotationDocument()
                    }
                    continuation.resume(returning: (cgImage, doc))
                }
            }
            guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled,
                  let (cgImage, doc) = decodedPair else {
                return nil
            }
            let format = ImageOutputFormat(rawValue: record.currentBlobExtension.lowercased()) ?? .png
            return CaptureLoadedProject(
                assetID: asset.id,
                originalImage: cgImage,
                document: doc,
                hasSavedEdits: record.hasNonDestructiveEdits,
                currentFormat: format
            )
        } catch is CancellationError {
            return nil
        } catch {
            guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func saveEditableProject(
        for asset: WeaveAsset,
        originalImage: CGImage,
        document: CaptureAnnotationDocument,
        options: CaptureOutputOptions? = nil
    ) async -> WeaveAsset? {
        guard isAvailable else { return nil }
        let generation = lifecycleGeneration
        let effectiveOptions = options ?? outputOptions
        do {
            if document.isEmpty {
                return await revertAssetToOriginal(asset)
            }
            // CoreGraphics render + ImageIO encode are synchronous; keep them off Swift's cooperative pool.
            let renderOutput: (CGImage, Data, String?) = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let renderedCG = document.render(onto: originalImage) ?? originalImage
                        let encoded = try SystemScreenCaptureBroker.encodeImage(
                            from: renderedCG,
                            format: effectiveOptions.format,
                            compressionQuality: effectiveOptions.compressionQuality,
                            stripMetadata: effectiveOptions.stripMetadata
                        )
                        continuation.resume(returning: (renderedCG, encoded, document.encodedJSON()))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
            guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            let (renderedCG, encoded, projectJSON) = renderOutput
            let updated = try await repository.saveCaptureProjectEdit(
                id: asset.id,
                renderedBlobData: encoded,
                renderedExtension: effectiveOptions.format.fileExtension,
                projectJSON: projectJSON
            )
            guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            if let updated {
                onAssetUpdated?(updated)
                indexCaptureAssetInBackground(asset: updated, renderedImage: renderedCG)
            }
            return updated
        } catch is CancellationError {
            return nil
        } catch {
            guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func revertAssetToOriginal(_ asset: WeaveAsset) async -> WeaveAsset? {
        guard isAvailable else { return nil }
        let generation = lifecycleGeneration
        do {
            let updated = try await repository.revertCaptureProjectToOriginal(id: asset.id)
            guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            if let updated {
                onAssetUpdated?(updated)
            }
            return updated
        } catch is CancellationError {
            return nil
        } catch {
            guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func exportRenderedCapture(
        originalImage: CGImage,
        document: CaptureAnnotationDocument,
        backingScaleFactor: CGFloat = 2.0,
        options: CaptureOutputOptions,
        suggestedBaseName: String? = nil
    ) async -> Bool {
        let output: CaptureOutput? = await Task.detached(priority: .userInitiated) {
            let renderedCG = document.render(onto: originalImage) ?? originalImage
            let region = CaptureRegion(
                displayID: 0,
                globalPointsRect: CGRect(x: 0, y: 0, width: CGFloat(renderedCG.width), height: CGFloat(renderedCG.height)),
                displayLocalSourceRect: CGRect(x: 0, y: 0, width: CGFloat(renderedCG.width), height: CGFloat(renderedCG.height)),
                pixelWidth: renderedCG.width,
                pixelHeight: renderedCG.height,
                backingScaleFactor: backingScaleFactor
            )
            return try? SystemScreenCaptureBroker.finalizeOutput(
                cgImage: renderedCG,
                region: region,
                options: options
            )
        }.value
        guard let output else {
            return false
        }
        let name = CaptureFilenameFormatter.format(
            template: filenameTemplate,
            appName: suggestedBaseName,
            pixelWidth: output.region.pixelWidth,
            pixelHeight: output.region.pixelHeight,
            extension: output.format.fileExtension
        )
        guard let url = await JadeFileDialog.save(suggestedName: name, types: [output.format.utType]) else { return false }
        let pngData = output.pngData
        do {
            try await Task.detached(priority: .userInitiated) {
                try pngData.write(to: url, options: .atomic)
            }.value
            return true
        } catch {
            let redacted = LogRedactor.redact(error.localizedDescription)
            lastErrorMessage = redacted
            if presentsOverlays, NSApp != nil {
                JadeToastPresenter.shared.show(redacted, tone: .error)
            }
            return false
        }
    }

    // MARK: - OCR & Pinning

    @discardableResult
    public func extractTextFromLastCapture() async -> UUID? {
        guard isAvailable, !isMistActive, let output = lastOutput else { return nil }
        dismissPreviewPanel()
        session.cancelOrDismiss()
        return await runOCRTask(cgImage: output.cgImage, inputAssetIDs: [], generation: lifecycleGeneration)
    }

    @discardableResult
    public func extractText(from asset: WeaveAsset) async -> UUID? {
        let generation = lifecycleGeneration
        guard isAvailable, !isMistActive, asset.kind == .image,
              case .managedBlob(let blobID, let ext) = asset.payloadLocation,
              let data = try? await repository.readManagedBlob(id: blobID, fileExtension: ext),
              isAvailable, !isMistActive,
              lifecycleGeneration == generation, !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return await runOCRTask(cgImage: cgImage, inputAssetIDs: [asset.id], generation: generation)
    }

    @discardableResult
    public func extractAndTranslateText(from asset: WeaveAsset) async -> UUID? {
        let generation = lifecycleGeneration
        guard isAvailable, !isMistActive, asset.kind == .image,
              case .managedBlob(let blobID, let ext) = asset.payloadLocation,
              let data = try? await repository.readManagedBlob(id: blobID, fileExtension: ext),
              isAvailable, !isMistActive,
              lifecycleGeneration == generation, !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return await runOCRAndTranslateTask(cgImage: cgImage, inputAssetIDs: [asset.id], generation: generation)
    }

    public func pinLastCaptureToScreen() {
        guard isAvailable, !isMistActive, let output = lastOutput else { return }
        let image = NSImage(
            cgImage: output.cgImage,
            size: NSSize(width: output.region.pixelWidth, height: output.region.pixelHeight)
        )
        dismissPreviewPanel()
        session.cancelOrDismiss()
        presentPinnedWindow(image: image)
    }

    public func pinAssetToScreen(_ asset: WeaveAsset) async {
        guard isAvailable, !isMistActive else { return }
        let repository = self.repository
        await pinAssetToScreen(asset) { id, ext in
            try await repository.readManagedBlob(id: id, fileExtension: ext)
        }
    }

    func pinAssetToScreen(_ asset: WeaveAsset, readBlob: (UUID, String) async throws -> Data) async {
        let generation = pinGeneration
        guard isAvailable, !isMistActive, asset.kind == .image,
              case .managedBlob(let blobID, let ext) = asset.payloadLocation,
              let data = try? await readBlob(blobID, ext),
              isAvailable, !isMistActive,
              pinGeneration == generation, !Task.isCancelled,
              let image = NSImage(data: data) else {
            return
        }
        presentPinnedWindow(image: image)
    }

    public func closeAllPinnedWindows() {
        pinGeneration &+= 1
        headlessPinCount = 0
        for window in pinnedWindows.values {
            window.orderOut(nil)
            window.close()
        }
        pinnedWindows.removeAll()
    }

    /// Cancels active capture overlays while preserving stacked Quick Access cards when starting a new capture.
    func cancelTransientCaptureSession() {
        captureGeneration &+= 1
        isScrollingCapturePendingSelection = false
        isQuickRecordingPendingSelection = false
        dismissRecordingHUD()
        activeRecordingRegion = nil
        activeRecordingSourceBundleID = nil
        if let recorder = activeRecorderSession {
            activeRecorderSession = nil
            Task { @MainActor in await recorder.cancel() }
        }
        freezeTask?.cancel()
        freezeTask = nil
        countdownTask?.cancel()
        countdownTask = nil
        scrollingTask?.cancel()
        scrollingTask = nil
        captureTask?.cancel()
        captureTask = nil
        completedCollectionID = nil
        collectionTask = nil
        frozenSnapshot = nil
        dismissCountdownPanel()
        dismissScrollingHUD()
        dismissSelectionOverlays()
        endLiveCapturePresentation()
        dismissAnnotationWindow()
        dismissPermissionWindow()
        session.cancelOrDismiss()
    }

    public func cancelOrDismiss() {
        cancelTransientCaptureSession()
        lastOutput = nil
        lastOriginalOutput = nil
        clearLastRecordingResult()
        lastAnnotationDocument = CaptureAnnotationDocument()
        lastErrorMessage = nil
        dismissPreviewPanel()
    }

    public func replaceRepository(_ repository: SQLiteAssetRepository) {
        self.repository = repository
    }

    public func awaitInFlightCompletedCaptures() async {
        let pending = Array(completedCaptureTasks.values)
        for task in pending {
            _ = await task.value
        }
    }

    public func shutDown() {
        isAvailable = false
        for entry in backgroundIndexTasks.values {
            entry.task.cancel()
        }
        backgroundIndexTasks.removeAll()
        lifecycleGeneration &+= 1
        for task in completedCaptureTasks.values { task.cancel() }
        completedCaptureTasks.removeAll()
        collectionTask?.cancel()
        cancelOrDismiss()
        clearLastRecordingResult()
        closeAllPinnedWindows()
        let tasks = ocrTaskIDs
        ocrTaskIDs.removeAll()
        if !tasks.isEmpty {
            Task { [taskEngine] in
                for id in tasks {
                    await taskEngine.cancel(id: id)
                }
            }
        }
    }

    func resumeCaptureActions() {
        isAvailable = true
    }

    func runOCRTask(cgImage: CGImage, inputAssetIDs: [UUID], generation: UInt64) async -> UUID {
        let recognizer = textRecognizer
        return await taskEngine.run(TaskSubmission(kind: "capture.ocr", inputAssetIDs: inputAssetIDs, isCancellable: true)) { [weak self] id, report in
            try await MainActor.run { [weak self] in
                try Task.checkCancellation()
                guard let self, self.lifecycleGeneration == generation, !self.isMistActive else { throw CancellationError() }
                self.ocrTaskIDs.insert(id)
            }
            defer {
                Task { @MainActor [weak self] in
                    self?.ocrTaskIDs.remove(id)
                }
            }
            await report(0.2)
            let rawText = try await recognizer.recognizeText(in: cgImage, languages: ["zh-Hans", "zh-Hant", "en-US"])
            let text = OCRTextCleaner.clean(rawText)
            try await MainActor.run { [weak self] in
                try Task.checkCancellation()
                guard let self, self.lifecycleGeneration == generation, !self.isMistActive else { throw CancellationError() }
                self.textPasteboardWriter(text)
                self.onTextExtracted?(text)
            }
            await report(1.0)
            return []
        }
    }

    func runOCRAndTranslateTask(cgImage: CGImage, inputAssetIDs: [UUID], generation: UInt64) async -> UUID {
        let recognizer = textRecognizer
        let translator = translationService
        let preferredTarget = OfflineTranslationPreferences.preferredTargetCode
        return await taskEngine.run(TaskSubmission(kind: "capture.ocrTranslate", inputAssetIDs: inputAssetIDs, isCancellable: true)) { [weak self] id, report in
            try await MainActor.run { [weak self] in
                try Task.checkCancellation()
                guard let self, self.lifecycleGeneration == generation, !self.isMistActive else { throw CancellationError() }
                self.ocrTaskIDs.insert(id)
            }
            defer {
                Task { @MainActor [weak self] in
                    self?.ocrTaskIDs.remove(id)
                }
            }
            await report(0.15)
            let rawText = try await recognizer.recognizeText(in: cgImage, languages: ["zh-Hans", "zh-Hant", "en-US", "ja-JP"])
            let cleaned = OCRTextCleaner.clean(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else {
                await MainActor.run { [weak self] in
                    guard let self, self.lifecycleGeneration == generation, !self.isMistActive else { return }
                    if self.presentsOverlays, NSApp != nil {
                        JadeToastPresenter.shared.show(self.localize("capture.vision.empty"), tone: .info)
                    }
                }
                await report(1.0)
                return []
            }
            await report(0.55)
            let outcome = await translator.translateStrictlyOffline(
                cleaned,
                sourceCode: nil,
                targetCode: preferredTarget,
                outputMode: .translatedOnly
            )
            try await MainActor.run { [weak self] in
                try Task.checkCancellation()
                guard let self, self.lifecycleGeneration == generation, !self.isMistActive else { throw CancellationError() }
                switch outcome {
                case .translated(let translated, _, _):
                    self.textPasteboardWriter(translated)
                    self.onTextExtracted?(translated)
                    if self.presentsOverlays, NSApp != nil {
                        JadeToastPresenter.shared.show(self.localize("plugin.translation.copied"), tone: .success)
                    }
                case .languagePackNotInstalled:
                    if self.presentsOverlays, NSApp != nil {
                        JadeToastPresenter.shared.show(self.localize("capture.vision.translation.packMissing"), tone: .warning)
                    }
                case .unsupportedLanguagePair:
                    if self.presentsOverlays, NSApp != nil {
                        JadeToastPresenter.shared.show(self.localize("capture.vision.translation.unsupported"), tone: .warning)
                    }
                case .failed:
                    if self.presentsOverlays, NSApp != nil {
                        JadeToastPresenter.shared.show(self.localize("capture.vision.translation.failed"), tone: .warning)
                    }
                }
            }
            await report(1.0)
            return []
        }
    }

    func presentPinnedWindow(image: NSImage, restoreState: JadePinnedWindowRestoreState? = nil) {
        guard isAvailable, !isMistActive else { return }
        let pinID = UUID()
        headlessPinCount += 1
        guard presentsOverlays, NSApp != nil else { return }
        let window = JadePinnedWindow(
            image: image,
            localize: localize,
            filenameTemplateProvider: { [weak self] in
                self?.filenameTemplate ?? CaptureFilenameFormatter.defaultTemplate
            },
            onRequestAnnotate: { [weak self] currentImg in
                self?.openAnnotationForPinnedWindow(pinID: pinID, image: currentImg)
            },
            onColorPicked: { [weak self] hex in
                guard let self else { return }
                self.textPasteboardWriter(hex)
                self.onColorPicked?(hex)
            },
            onClose: { [weak self] in
                guard let self else { return }
                let latestWindow = self.pinnedWindows[pinID]
                let latestImage = latestWindow?.currentImage ?? image
                let savedState = latestWindow?.captureRestoreState()
                self.closedPinnedSnapshots.append((image: latestImage, restoreState: savedState))
                if self.closedPinnedSnapshots.count > 5 {
                    self.closedPinnedSnapshots.removeFirst(self.closedPinnedSnapshots.count - 5)
                }
                latestWindow?.orderOut(nil)
                latestWindow?.close()
                self.pinnedWindows.removeValue(forKey: pinID)
                self.headlessPinCount = max(0, self.headlessPinCount - 1)
            }
        )
        if let restoreState {
            window.applyRestoreState(restoreState)
        }
        pinnedWindows[pinID] = window
        window.orderFrontRegardless()
    }

    func openAnnotationForPinnedWindow(pinID: UUID, image: NSImage) {
        guard isAvailable, !isMistActive else { return }
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let pngData = try? SystemScreenCaptureBroker.encodePNG(from: cgImage) else {
            return
        }
        let region = CaptureRegion(
            displayID: 0,
            globalPointsRect: CGRect(origin: .zero, size: image.size),
            displayLocalSourceRect: CGRect(origin: .zero, size: image.size),
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            backingScaleFactor: 2.0
        )
        let baseOutput = CaptureOutput(region: region, pngData: pngData, cgImage: cgImage, format: .png)
        dismissAnnotationWindow()
        isAnnotationOverlayActive = true
        let editor = CaptureAnnotationWindow(
            baseOutput: baseOutput,
            initialDocument: CaptureAnnotationDocument(),
            localize: localize,
            onCommitProject: { [weak self] updated, _ in
                guard let self else { return }
                self.dismissAnnotationWindow()
                let updatedImg = NSImage(
                    cgImage: updated.cgImage,
                    size: NSSize(width: updated.region.pixelWidth, height: updated.region.pixelHeight)
                )
                self.pinnedWindows[pinID]?.updatePinnedImage(updatedImg)
            },
            onCancel: { [weak self] in
                self?.dismissAnnotationWindow()
            }
        )
        annotationWindow = editor
        let launchSource = WindowLaunchSource(
            id: "capture.pin.\(pinID.uuidString)",
            cornerRadius: 12,
            thumbnail: image
        ) { [weak self] in
            guard let self, let pin = self.pinnedWindows[pinID], pin.isVisible else { return nil }
            return pin.frame
        }
        editor.presentWithPortal(source: launchSource)
    }

    // MARK: - Scrolling Capture Session (`CAP-P2-03`)

    func startScrollingSession(globalRect: CGRect, displays: [CaptureDisplayGeometry]) {
        let direction = pendingScrollingDirection
        let ownWindowIDs = includesOwnWindowsInScreenshots ? ownScreenshotWindowIDs() : []
        isScrollingCapturePendingSelection = false
        dismissSelectionOverlays()

        guard case .success(let region) = CaptureSelectionGeometry.resolveRegion(globalRect: globalRect, displays: displays) else {
            endLiveCapturePresentation()
            session.cancelOrDismiss()
            return
        }

        let generation = captureGeneration
        scrollingStitchGeneration &+= 1
        activeScrollingRegion = region
        activeScrollingStitcher = CaptureScrollStitcher(direction: direction)
        scrollingHUDState.direction = direction
        scrollingHUDState.previewImage = nil
        scrollingHUDState.pixelWidth = region.pixelWidth
        scrollingHUDState.pixelHeight = region.pixelHeight
        scrollingHUDState.isScrollingTooFast = false
        scrollingHUDState.reachedMemoryCap = false
        scrollingHUDState.autoScrollEnabled = false
        scrollingHUDState.isAccessibilityAvailable = AXIsProcessTrusted()

        if presentsOverlays, NSApp != nil {
            presentLiveCaptureBorder(region: region, displays: displays)
            installEscapeMonitor()
            let panel = CaptureScrollingHUDPanel(
                state: scrollingHUDState,
                anchorRegion: region,
                localize: localize,
                onToggleDirection: { [weak self] nextDir in
                    guard let self else { return }
                    self.scrollingStitchGeneration &+= 1
                    self.scrollingHUDState.direction = nextDir
                    self.activeScrollingStitcher = CaptureScrollStitcher(direction: nextDir)
                    self.scrollingHUDState.previewImage = nil
                    self.scrollingHUDState.isScrollingTooFast = false
                    self.scrollingHUDState.reachedMemoryCap = false
                },
                onToggleAutoScroll: { [weak self] in
                    guard let self, self.scrollingHUDState.isAccessibilityAvailable else { return }
                    self.scrollingHUDState.autoScrollEnabled.toggle()
                },
                onFinish: { [weak self] in
                    self?.finishScrollingSession()
                },
                onCancel: { [weak self] in
                    self?.cancelOrDismiss()
                }
            )
            scrollingHUDPanel = panel
            panel.orderFrontRegardless()
        }

        let capturer = self.capturer
        scrollingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled, self.captureGeneration == generation {
                if let frameOutput = try? await capturer.capture(region: region, includingOwnWindowIDs: ownWindowIDs),
                   !Task.isCancelled,
                   self.captureGeneration == generation,
                   let currentStitcher = self.activeScrollingStitcher {
                    let stitchGen = self.scrollingStitchGeneration
                    let frameCG = frameOutput.cgImage
                    let outcome = await Task.detached(priority: .userInitiated) { () -> (CaptureScrollStitcher, CaptureScrollStitchStatus, CGImage?) in
                        var worker = currentStitcher
                        let status = worker.appendFrame(frameCG)
                        let preview: CGImage?
                        if case .stitched = status {
                            preview = worker.makePreviewThumbnail(maxDimension: 360)
                        } else if status == .seeded {
                            preview = worker.makePreviewThumbnail(maxDimension: 360)
                        } else {
                            preview = nil
                        }
                        return (worker, status, preview)
                    }.value
                    guard !Task.isCancelled,
                          self.captureGeneration == generation,
                          self.scrollingStitchGeneration == stitchGen else {
                        continue
                    }
                    let (updatedStitcher, status, preview) = outcome
                    if status == .seeded {
                        self.activeScrollingSourceBundleID = frameOutput.sourceBundleID
                    }
                    self.activeScrollingStitcher = updatedStitcher
                    if let preview {
                        self.scrollingHUDState.previewImage = preview
                    }
                    self.scrollingHUDState.pixelWidth = Int(updatedStitcher.currentPixelSize.width)
                    self.scrollingHUDState.pixelHeight = Int(updatedStitcher.currentPixelSize.height)
                    switch status {
                    case .scrollingTooFast:
                        self.scrollingHUDState.isScrollingTooFast = true
                    case .memoryCapReached:
                        self.scrollingHUDState.reachedMemoryCap = true
                        self.scrollingHUDState.autoScrollEnabled = false
                        return
                    case .stitched, .seeded:
                        self.scrollingHUDState.isScrollingTooFast = false
                    case .unchanged:
                        break
                    }
                }
                if self.scrollingHUDState.autoScrollEnabled, self.scrollingHUDState.isAccessibilityAvailable {
                    Self.emitOptionalAutoScrollTick(direction: self.scrollingHUDState.direction)
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    func finishScrollingSession() {
        scrollingTask?.cancel()
        scrollingTask = nil
        defer { endLiveCapturePresentation() }
        guard let stitcher = activeScrollingStitcher,
              let baseRegion = activeScrollingRegion else {
            dismissScrollingHUD()
            session.cancelOrDismiss()
            return
        }
        let sourceBundleID = activeScrollingSourceBundleID
        let options = outputOptions
        let generation = lifecycleGeneration
        let repository = repository
        let scopes = copyCaptureScopes()
        dismissScrollingHUD()

        let id = UUID()
        completedCollectionID = id
        let task = Task { @MainActor [weak self] () -> WeaveAsset? in
            guard let self else { return nil }
            defer {
                self.completedCaptureTasks.removeValue(forKey: id)
                if self.completedCollectionID == id {
                    self.completedCollectionID = nil
                    self.collectionTask = nil
                }
            }
            let output: CaptureOutput? = await Task.detached(priority: .userInitiated) {
                guard let finalImage = stitcher.finalTrimmedImage() else { return nil }
                let region = CaptureRegion(
                    displayID: baseRegion.displayID,
                    globalPointsRect: baseRegion.globalPointsRect,
                    displayLocalSourceRect: baseRegion.displayLocalSourceRect,
                    pixelWidth: finalImage.width,
                    pixelHeight: finalImage.height,
                    backingScaleFactor: baseRegion.backingScaleFactor
                )
                return try? SystemScreenCaptureBroker.finalizeOutput(
                    cgImage: finalImage,
                    region: region,
                    options: options,
                    sourceBundleID: sourceBundleID
                )
            }.value
            guard self.isAvailable, self.lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            guard let output else {
                self.session.cancelOrDismiss()
                return nil
            }
            self.playShutterFeedbackIfEnabled()
            self.lastOutput = output
            self.lastOriginalOutput = output
            self.lastAnnotationDocument = CaptureAnnotationDocument()
            self.session.finishCapture(output.region)
            self.copyCompletedCapture(output)
            self.presentQuickAccessCard(output: output, originalOutput: output, document: CaptureAnnotationDocument())
            return await self.persistCompletedCapture(
                output,
                originalOutput: output,
                document: CaptureAnnotationDocument(),
                scopes: scopes,
                repository: repository,
                generation: generation
            )
        }
        completedCaptureTasks[id] = task
        collectionTask = task
    }

    func dismissScrollingHUD() {
        scrollingTask?.cancel()
        scrollingTask = nil
        activeScrollingStitcher = nil
        activeScrollingRegion = nil
        activeScrollingSourceBundleID = nil
        scrollingHUDState.autoScrollEnabled = false
        scrollingHUDPanel?.orderOut(nil)
        scrollingHUDPanel?.close()
        scrollingHUDPanel = nil
    }

    static func emitOptionalAutoScrollTick(direction: CaptureScrollDirection) {
        guard AXIsProcessTrusted() else { return }
        let event: CGEvent?
        switch direction {
        case .vertical:
            event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -140, wheel2: 0, wheel3: 0)
        case .horizontal:
            event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -140, wheel3: 0)
        }
        event?.post(tap: .cghidEventTap)
    }

    func playShutterFeedbackIfEnabled() {
        guard isShutterFeedbackEffective, presentsOverlays, NSApp != nil else { return }
        JadeAcousticService.shared.play(
            .jadeSettle,
            enabled: true,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            automated: false
        )
    }

}
