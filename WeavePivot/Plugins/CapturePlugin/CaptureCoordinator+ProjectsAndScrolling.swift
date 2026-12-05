import AppKit
import ApplicationServices
import CryptoKit
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

/// Loaded non-destructive capture studio state for editing an existing historical capture (`CAP-P0-03`, `CAP-P0-04`).

@MainActor
extension CaptureCoordinator {
    // MARK: - Quick Access & Legacy Preview Actions (`CAP-P1-06`)

    public func copyLastCapture() {
        guard let output = lastOutput else { return }
        pasteboardWriter(output.pngData, output.cgImage)
        dismissPreviewPanel()
        session.cancelOrDismiss()
    }

    public func saveLastCapture(to url: URL) throws {
        guard let output = lastOutput else { return }
        try output.pngData.write(to: url, options: .atomic)
        dismissPreviewPanel()
        session.cancelOrDismiss()
    }

    public func presentSavePanelForLastCapture() {
        guard let output = lastOutput else { return }
        presentSavePanelForOutput(output, dismissingCardID: nil)
    }

    func presentSavePanelForOutput(_ output: CaptureOutput, dismissingCardID: UUID?) {
        let generation = captureGeneration
        let panel = NSSavePanel()
        panel.allowedContentTypes = [output.format.utType]
        panel.canCreateDirectories = true
        let appName = output.sourceBundleID.flatMap { bundleID in
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName
                ?? bundleID.split(separator: ".").last.map(String.init)
        }
        panel.nameFieldStringValue = CaptureFilenameFormatter.format(
            template: filenameTemplate,
            appName: appName,
            pixelWidth: output.region.pixelWidth,
            pixelHeight: output.region.pixelHeight,
            extension: output.format.fileExtension
        )
        if panel.runModal() == .OK, captureGeneration == generation, let url = panel.url {
            do {
                try output.pngData.write(to: url, options: .atomic)
                if let cardID = dismissingCardID {
                    quickAccessStack.dismiss(id: cardID, callbacks: makeQuickAccessCallbacks())
                    isPreviewOverlayActive = !quickAccessStack.isEmpty
                } else {
                    dismissPreviewPanel()
                }
                session.cancelOrDismiss()
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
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

    func copyCaptureScopes() -> Set<RetentionScope> {
        let includeClipboard = shouldIncludeClipboardScopeOnCopy?() ?? true
        return includeClipboard ? [.captureHistory, .clipboardHistory] : [.captureHistory]
    }

    func collectCaptureToDesk(_ output: CaptureOutput, generation: UInt64) async -> WeaveAsset? {
        await persistCaptureAsset(output, scopes: [.captureHistory, .deskResident], generation: generation)
    }

    func persistCaptureAsset(
        _ output: CaptureOutput,
        scopes: Set<RetentionScope>,
        generation: UInt64
    ) async -> WeaveAsset? {
        guard isAvailable, captureGeneration == generation, !Task.isCancelled else { return nil }
        let hasProjectEdits = !lastAnnotationDocument.isEmpty
        let originalBase = hasProjectEdits ? (lastOriginalOutput ?? output) : output
        let blobID = UUID()
        do {
            let digest = SHA256.hash(data: originalBase.pngData)
            let fingerprint = digest.map { String(format: "%02x", $0) }.joined()
            let now = Date()
            let formatLabel = output.format.displayName
            let title = "\(output.region.pixelWidth) × \(output.region.pixelHeight) \(formatLabel)"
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
                updatedAt: now
            )
            var stored = try await repository.publishManagedAssets([
                .init(
                    asset: asset,
                    title: title,
                    searchText: "\(title) screenshot capture \(ext)",
                    blobData: originalBase.pngData
                )
            ]).first
            guard captureGeneration == generation, !Task.isCancelled, let initialStored = stored else { return stored }

            if hasProjectEdits, let projectJSON = lastAnnotationDocument.encodedJSON() {
                stored = try await repository.saveCaptureProjectEdit(
                    id: initialStored.id,
                    renderedBlobData: output.pngData,
                    renderedExtension: output.format.fileExtension,
                    projectJSON: projectJSON,
                    now: now
                ) ?? initialStored
            }

            guard captureGeneration == generation, !Task.isCancelled, let finalAsset = stored else { return stored }
            lastRecordedCaptureAssetID = finalAsset.id
            if scopes.contains(.deskResident) {
                lastCollectedAssetID = finalAsset.id
                onAssetCollected?(finalAsset, output.region)
            } else {
                onCaptureHistoryRecorded?(finalAsset, output)
            }
            indexCaptureAssetInBackground(asset: finalAsset, renderedImage: output.cgImage)
            return finalAsset
        } catch {
            guard captureGeneration == generation, !Task.isCancelled else { return nil }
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
        do {
            guard let record = try await repository.fetchCaptureProject(id: asset.id) else { return nil }
            let originalData = try await repository.readManagedBlob(
                id: record.originalBlobID,
                fileExtension: record.originalBlobExtension
            )
            guard let source = CGImageSourceCreateWithData(originalData as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                return nil
            }
            let doc: CaptureAnnotationDocument
            if let rawJSON = record.projectJSON, let decoded = CaptureAnnotationDocument.decodeJSON(rawJSON) {
                doc = decoded
            } else {
                doc = CaptureAnnotationDocument()
            }
            let format = ImageOutputFormat(rawValue: record.currentBlobExtension.lowercased()) ?? .png
            return CaptureLoadedProject(
                assetID: asset.id,
                originalImage: cgImage,
                document: doc,
                hasSavedEdits: record.hasNonDestructiveEdits,
                currentFormat: format
            )
        } catch {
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
        let effectiveOptions = options ?? outputOptions
        do {
            if document.isEmpty {
                return await revertAssetToOriginal(asset)
            }
            let renderedCG = document.render(onto: originalImage) ?? originalImage
            let encoded = try SystemScreenCaptureBroker.encodeImage(
                from: renderedCG,
                format: effectiveOptions.format,
                compressionQuality: effectiveOptions.compressionQuality,
                stripMetadata: effectiveOptions.stripMetadata
            )
            let updated = try await repository.saveCaptureProjectEdit(
                id: asset.id,
                renderedBlobData: encoded,
                renderedExtension: effectiveOptions.format.fileExtension,
                projectJSON: document.encodedJSON()
            )
            if let updated {
                onAssetUpdated?(updated)
                indexCaptureAssetInBackground(asset: updated, renderedImage: renderedCG)
            }
            return updated
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func revertAssetToOriginal(_ asset: WeaveAsset) async -> WeaveAsset? {
        guard isAvailable else { return nil }
        do {
            let updated = try await repository.revertCaptureProjectToOriginal(id: asset.id)
            if let updated {
                onAssetUpdated?(updated)
            }
            return updated
        } catch {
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
    ) -> Bool {
        let renderedCG = document.render(onto: originalImage) ?? originalImage
        let region = CaptureRegion(
            displayID: 0,
            globalPointsRect: CGRect(x: 0, y: 0, width: CGFloat(renderedCG.width), height: CGFloat(renderedCG.height)),
            displayLocalSourceRect: CGRect(x: 0, y: 0, width: CGFloat(renderedCG.width), height: CGFloat(renderedCG.height)),
            pixelWidth: renderedCG.width,
            pixelHeight: renderedCG.height,
            backingScaleFactor: backingScaleFactor
        )
        guard let output = try? SystemScreenCaptureBroker.finalizeOutput(
            cgImage: renderedCG,
            region: region,
            options: options
        ) else {
            return false
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [output.format.utType]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = CaptureFilenameFormatter.format(
            template: filenameTemplate,
            appName: suggestedBaseName,
            pixelWidth: output.region.pixelWidth,
            pixelHeight: output.region.pixelHeight,
            extension: output.format.fileExtension
        )
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try output.pngData.write(to: url, options: .atomic)
            return true
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return false
        }
    }

    // MARK: - OCR & Pinning

    @discardableResult
    public func extractTextFromLastCapture() async -> UUID? {
        guard isAvailable, let output = lastOutput else { return nil }
        dismissPreviewPanel()
        session.cancelOrDismiss()
        return await runOCRTask(cgImage: output.cgImage, inputAssetIDs: [], generation: lifecycleGeneration)
    }

    @discardableResult
    public func extractText(from asset: WeaveAsset) async -> UUID? {
        let generation = lifecycleGeneration
        guard isAvailable, asset.kind == .image,
              case .managedBlob(let blobID, let ext) = asset.payloadLocation,
              let data = try? await repository.readManagedBlob(id: blobID, fileExtension: ext),
              lifecycleGeneration == generation, !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return await runOCRTask(cgImage: cgImage, inputAssetIDs: [asset.id], generation: generation)
    }

    public func pinLastCaptureToScreen() {
        guard let output = lastOutput else { return }
        let image = NSImage(
            cgImage: output.cgImage,
            size: NSSize(width: output.region.pixelWidth, height: output.region.pixelHeight)
        )
        dismissPreviewPanel()
        session.cancelOrDismiss()
        presentPinnedWindow(image: image)
    }

    public func pinAssetToScreen(_ asset: WeaveAsset) async {
        let repository = self.repository
        await pinAssetToScreen(asset) { id, ext in
            try await repository.readManagedBlob(id: id, fileExtension: ext)
        }
    }

    func pinAssetToScreen(_ asset: WeaveAsset, readBlob: (UUID, String) async throws -> Data) async {
        let generation = pinGeneration
        guard isAvailable, asset.kind == .image,
              case .managedBlob(let blobID, let ext) = asset.payloadLocation,
              let data = try? await readBlob(blobID, ext),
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
        collectionTask?.cancel()
        captureTask = nil
        collectionTask = nil
        frozenSnapshot = nil
        dismissCountdownPanel()
        dismissScrollingHUD()
        dismissSelectionOverlays()
        dismissAnnotationWindow()
        dismissPermissionWindow()
        session.cancelOrDismiss()
    }

    public func cancelOrDismiss() {
        cancelTransientCaptureSession()
        lastOutput = nil
        lastOriginalOutput = nil
        lastAnnotationDocument = CaptureAnnotationDocument()
        lastErrorMessage = nil
        dismissPreviewPanel()
    }

    public func replaceRepository(_ repository: SQLiteAssetRepository) {
        self.repository = repository
    }

    public func shutDown() {
        isAvailable = false
        for task in backgroundIndexTasks.values {
            task.cancel()
        }
        backgroundIndexTasks.removeAll()
        lifecycleGeneration &+= 1
        cancelOrDismiss()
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
                guard let self, self.lifecycleGeneration == generation else { throw CancellationError() }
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
                guard let self, self.lifecycleGeneration == generation else { throw CancellationError() }
                self.textPasteboardWriter(text)
                self.onTextExtracted?(text)
            }
            await report(1.0)
            return []
        }
    }

    func presentPinnedWindow(image: NSImage, restoreState: JadePinnedWindowRestoreState? = nil) {
        let pinID = UUID()
        headlessPinCount += 1
        guard presentsOverlays, NSApp != nil else { return }
        let window = JadePinnedWindow(
            image: image,
            localize: localize,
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
        editor.makeKeyAndOrderFront(nil)
        NSApp?.activate()
    }

    // MARK: - Scrolling Capture Session (`CAP-P2-03`)

    func startScrollingSession(globalRect: CGRect, displays: [CaptureDisplayGeometry]) {
        let direction = pendingScrollingDirection
        isScrollingCapturePendingSelection = false
        dismissSelectionOverlays()

        guard case .success(let region) = CaptureSelectionGeometry.resolveRegion(globalRect: globalRect, displays: displays) else {
            session.cancelOrDismiss()
            return
        }

        let generation = captureGeneration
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
            installEscapeMonitor()
            let panel = CaptureScrollingHUDPanel(
                state: scrollingHUDState,
                anchorRegion: region,
                localize: localize,
                onToggleDirection: { [weak self] nextDir in
                    guard let self else { return }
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
                if let frameOutput = try? await capturer.capture(region: region),
                   !Task.isCancelled,
                   self.captureGeneration == generation,
                   var stitcher = self.activeScrollingStitcher {
                    let status = stitcher.appendFrame(frameOutput.cgImage)
                    self.activeScrollingStitcher = stitcher
                    if case .stitched = status {
                        self.scrollingHUDState.previewImage = stitcher.makePreviewThumbnail(maxDimension: 360)
                    } else if status == .seeded {
                        self.scrollingHUDState.previewImage = stitcher.makePreviewThumbnail(maxDimension: 360)
                    }
                    self.scrollingHUDState.pixelWidth = Int(stitcher.currentPixelSize.width)
                    self.scrollingHUDState.pixelHeight = Int(stitcher.currentPixelSize.height)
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
        guard let stitcher = activeScrollingStitcher,
              let finalImage = stitcher.finalTrimmedImage(),
              let baseRegion = activeScrollingRegion else {
            dismissScrollingHUD()
            session.cancelOrDismiss()
            return
        }
        dismissScrollingHUD()
        let region = CaptureRegion(
            displayID: baseRegion.displayID,
            globalPointsRect: baseRegion.globalPointsRect,
            displayLocalSourceRect: baseRegion.displayLocalSourceRect,
            pixelWidth: finalImage.width,
            pixelHeight: finalImage.height,
            backingScaleFactor: baseRegion.backingScaleFactor
        )
        guard let output = try? SystemScreenCaptureBroker.finalizeOutput(
            cgImage: finalImage,
            region: region,
            options: outputOptions
        ) else {
            session.cancelOrDismiss()
            return
        }
        playShutterFeedbackIfEnabled()
        lastOutput = output
        lastOriginalOutput = output
        lastAnnotationDocument = CaptureAnnotationDocument()
        session.finishCapture(region)
        presentQuickAccessCard(output: output, originalOutput: output, document: CaptureAnnotationDocument())
    }

    func dismissScrollingHUD() {
        scrollingTask?.cancel()
        scrollingTask = nil
        activeScrollingStitcher = nil
        activeScrollingRegion = nil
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
        guard shutterSoundEnabled, presentsOverlays, NSApp != nil else { return }
        NSSound(named: NSSound.Name("Pop"))?.play()
    }

}
