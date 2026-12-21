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
import WeaveDesignSystem
import WeaveMediaUI

/// Loaded non-destructive capture studio state for editing an existing historical capture (`CAP-P0-03`, `CAP-P0-04`).

@MainActor
extension CaptureCoordinator {
    /// Silently indexes OCR text, QR payloads, and source App name into SQLite FTS5 (`CAP-P3-02`).
    /// Always runs on the rendered (post-redaction) image so redacted secrets never enter search history.
    public func indexCaptureAssetInBackground(asset: WeaveAsset, renderedImage: CGImage) {
        guard isAvailable, autoIndexCapturesInBackground, asset.kind == .image else { return }
        backgroundIndexTasks[asset.id]?.task.cancel()
        let repo = repository
        let bundleID = asset.sourceBundleID
        let assetID = asset.id
        let generation = lifecycleGeneration
        let taskID = UUID()
        let analyze = analyzeCaptureImage
        let appName = bundleID.flatMap { id -> String? in
            let info = SourceAppMetadataResolver.shared.resolve(bundleID: id, fallbackName: "")
            return info.displayName.isEmpty ? nil : info.displayName
        }
        let task = Task(priority: .utility) { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    if self?.backgroundIndexTasks[assetID]?.id == taskID {
                        self?.backgroundIndexTasks.removeValue(forKey: assetID)
                    }
                }
            }
            let analysis = await analyze(renderedImage)
            guard !Task.isCancelled else { return }
            let stillActive = await MainActor.run { [weak self] in
                guard let self else { return false }
                return self.isAvailable && self.lifecycleGeneration == generation
            }
            guard stillActive, !Task.isCancelled else { return }
            let payload = CaptureSearchIndexBuilder.buildPayload(
                from: analysis,
                sourceBundleID: bundleID,
                sourceAppName: appName
            )
            guard !payload.isEmpty else { return }
            let activeRepo = await MainActor.run { [weak self] in self?.repository ?? repo }
            var indexed = try? await activeRepo.updateImageOCRText(id: assetID, ocrText: payload)
            if indexed == nil && activeRepo !== repo {
                indexed = try? await repo.updateImageOCRText(id: assetID, ocrText: payload)
            }
            if let updated = indexed,
               !Task.isCancelled {
                await MainActor.run { [weak self] in
                    guard let self, self.isAvailable, self.lifecycleGeneration == generation else { return }
                    self.onAssetMetadataIndexed?(updated)
                }
            }
        }
        backgroundIndexTasks[assetID] = (id: taskID, task: task)
    }

    /// Scans a screenshot offline for secrets, PII, and faces using shared privacy rules (`CAP-P2-01`).
    public func smartRedactCandidates(for image: CGImage) async -> [CaptureRedactionCandidate] {
        await CaptureSmartRedactEngine.detectCandidates(in: image, customPatterns: sensitiveRegexPatterns)
    }

    /// Runs offline Vision block OCR (cleaned via `OCRTextCleaner`), TSV table detection & QR/barcode scan (`CAP-P2-05`).
    public func analyzeVisionIntelligence(for image: CGImage) async -> CaptureVisionAnalysisResult {
        await CaptureVisionIntelligenceEngine.analyze(image: image)
    }

    /// Lifts the salient foreground subject onto a transparent PNG and publishes it into Weave Desk + Pasteboard (`CAP-P2-05`).
    @discardableResult
    public func extractForegroundSubjectToDesk(from image: CGImage, sourceBundleID: String? = nil) async -> WeaveAsset? {
        guard isAvailable else { return nil }
        let generation = lifecycleGeneration
        do {
            let cutout = try await CaptureVisionIntelligenceEngine.extractForegroundSubject(from: image)
            guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            let pngData = try SystemScreenCaptureBroker.encodePNG(from: cutout)
            let region = CaptureRegion(
                displayID: 0,
                globalPointsRect: CGRect(x: 0, y: 0, width: CGFloat(cutout.width), height: CGFloat(cutout.height)),
                displayLocalSourceRect: CGRect(x: 0, y: 0, width: CGFloat(cutout.width), height: CGFloat(cutout.height)),
                pixelWidth: cutout.width,
                pixelHeight: cutout.height,
                backingScaleFactor: 2.0
            )
            let output = CaptureOutput(
                region: region,
                pngData: pngData,
                cgImage: cutout,
                format: .png,
                sourceBundleID: sourceBundleID
            )
            copyCompletedCapture(output)
            return await queueCompletedCapture(
                output, originalOutput: output, document: CaptureAnnotationDocument(),
                scopes: copyCaptureScopes().union([.deskResident])
            ).value
        } catch {
            guard isAvailable, lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    /// Starts a cancellable self-timer countdown (`3/5/10 s`) before freezing the screen (`CAP-P1-02`).
    public func beginDelayedCapture(seconds: Int? = nil) {
        guard isAvailable else { return }
        let duration = max(1, min(15, seconds ?? delaySeconds))
        cancelTransientCaptureSession()

        let state = permissionProvider.currentPermissionState()
        permissionState = state
        guard state == .granted else {
            session.beginSelection(hasPermission: false)
            presentPermissionExplainer(for: state)
            return
        }

        let generation = captureGeneration
        let model = CaptureCountdownModel(remainingSeconds: duration)
        if presentsOverlays, NSApp != nil {
            let panel = CaptureCountdownPanel(model: model, localize: localize) { [weak self] in
                self?.cancelOrDismiss()
            }
            countdownPanel = panel
            panel.orderFrontRegardless()
            installEscapeMonitor()
        }

        countdownTask = Task { @MainActor [weak self] in
            let clock = ContinuousClock()
            let started = clock.now
            for remaining in stride(from: duration, through: 1, by: -1) {
                guard !Task.isCancelled, self?.captureGeneration == generation else { return }
                model.remainingSeconds = remaining
                do {
                    try await clock.sleep(until: started.advanced(by: .seconds(duration - remaining + 1)))
                } catch {
                    return
                }
            }
            guard let self, !Task.isCancelled, self.captureGeneration == generation else { return }
            self.countdownTask = nil
            self.dismissCountdownPanel()
            _ = self.beginInteractiveCapture()
        }
    }

    public func recheckPermissionAndStartIfGranted() {
        guard isAvailable else { return }
        let state = permissionProvider.currentPermissionState()
        permissionState = state
        if state == .granted {
            dismissPermissionWindow()
            _ = beginInteractiveCapture()
        } else {
            presentPermissionExplainer(for: state)
        }
    }

    public func requestPermissionPrompt() {
        guard isAvailable else { return }
        if permissionProvider.currentPermissionState() == .granted {
            permissionState = .granted
            dismissPermissionWindow()
            _ = beginInteractiveCapture()
            return
        }
        if let onRequestScreenRecordingGuidance {
            permissionState = permissionProvider.currentPermissionState()
            dismissPermissionWindow()
            onRequestScreenRecordingGuidance(true)
            return
        }
        let granted = permissionProvider.requestPermission()
        permissionState = granted ? .granted : .denied
        if granted {
            dismissPermissionWindow()
            _ = beginInteractiveCapture()
        } else {
            presentPermissionExplainer(for: permissionState)
        }
    }

    public func openPermissionSettings() {
        guard isAvailable else { return }
        if let onRequestScreenRecordingGuidance {
            dismissPermissionWindow()
            onRequestScreenRecordingGuidance(true)
            return
        }
        permissionProvider.openScreenRecordingSettings()
    }

    /// Passively syncs Screen Recording permission state (e.g., when returning from System Settings)
    /// without downgrading an explicit `.denied` banner back to `.notDetermined`.
    public func refreshPermissionState() {
        guard isAvailable else { return }
        let state = permissionProvider.currentPermissionState()
        if state == .granted {
            permissionState = .granted
            if isPermissionOverlayActive {
                dismissPermissionWindow()
            }
            if case .permissionRequired = session.phase {
                session.cancelOrDismiss()
            }
        } else if permissionState == .granted {
            permissionState = state
        }
    }

    /// Installs a pre-captured frozen snapshot (used both after live freeze and by deterministic unit tests).
    public func installFrozenSnapshotForTesting(_ snapshot: CaptureFrozenSnapshot?) {
        frozenSnapshot = snapshot
    }

    /// Completes single- or cross-display region selection against explicit display geometries
    /// (also used by deterministic unit tests, `CAP-P0-01`, `CAP-P0-02`).
    public func completeSelection(
        globalRect: CGRect,
        displays: [CaptureDisplayGeometry],
        windowID: CGWindowID? = nil
    ) async {
        guard !Task.isCancelled, let task = startCapture(globalRect: globalRect, windowID: windowID, displays: displays) else { return }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    @discardableResult
    func startCapture(
        globalRect: CGRect,
        windowID: CGWindowID?,
        displays: [CaptureDisplayGeometry]
    ) -> Task<Void, Never>? {
        guard isAvailable, captureTask == nil, collectionTask == nil else { return nil }
        let activeFrozen = frozenSnapshot
        dismissSelectionOverlays()
        guard case .success(let plan) = CaptureSelectionGeometry.resolveCompositionPlan(
            globalRect: globalRect,
            displays: displays
        ) else {
            session.cancelOrDismiss()
            return nil
        }
        lastCapturedGlobalRect = globalRect
        session.commitSelection(plan.primaryRegion)
        let generation = captureGeneration
        let options = outputOptions
        let task = Task { [weak self] in
            guard let self else { return }
            await self.executeCapture(
                plan: plan,
                windowID: windowID,
                frozenSnapshot: activeFrozen,
                options: options,
                generation: generation
            )
        }
        captureTask = task
        return task
    }

    func executeCapture(
        plan: CaptureCompositionPlan,
        windowID: CGWindowID?,
        frozenSnapshot: CaptureFrozenSnapshot?,
        options: CaptureOutputOptions,
        generation: UInt64
    ) async {
        defer {
            if captureGeneration == generation {
                captureTask = nil
            }
        }
        do {
            let output: CaptureOutput
            if let windowID,
               let windowCapture = try? await capturer.captureWindow(
                   windowID: windowID,
                   backingScaleFactor: plan.targetScaleFactor,
                   options: options,
                   includingOwnWindowIDs: includesOwnWindowsInScreenshots ? ownScreenshotWindowIDs() : []
               ) {
                output = windowCapture
            } else if let frozenSnapshot,
                      frozenSnapshot.covers(plan: plan) {
                let ownBundleID = frozenSnapshot.includesOwnWindows ? nil : Bundle.main.bundleIdentifier
                let composedOutput: CaptureOutput? = try await Task.detached(priority: .userInitiated) {
                    guard let composed = CaptureImageCompositor.compose(
                        plan: plan,
                        frozenFramesByDisplayID: frozenSnapshot.framesByDisplayID
                    ) else {
                        return nil
                    }
                    try Task.checkCancellation()
                    let sourceBundleID = CaptureSelectionGeometry.resolveSourceBundleID(
                        for: plan.globalPointsRect,
                        windows: frozenSnapshot.windowHints,
                        excludingBundleID: ownBundleID
                    )
                    return try SystemScreenCaptureBroker.finalizeOutput(
                        cgImage: composed,
                        region: plan.primaryRegion,
                        options: options,
                        sourceBundleID: sourceBundleID
                    )
                }.value
                if let composedOutput {
                    output = composedOutput
                } else {
                    if presentsOverlays {
                        try await Task.sleep(for: .milliseconds(30))
                    }
                    output = try await capturer.captureComposition(
                        plan: plan, options: options,
                        includingOwnWindowIDs: includesOwnWindowsInScreenshots ? ownScreenshotWindowIDs() : []
                    )
                }
            } else {
                if presentsOverlays {
                    try await Task.sleep(for: .milliseconds(30))
                }
                output = try await capturer.captureComposition(
                    plan: plan, options: options,
                    includingOwnWindowIDs: includesOwnWindowsInScreenshots ? ownScreenshotWindowIDs() : []
                )
            }

            try Task.checkCancellation()
            guard captureGeneration == generation else { return }
            playShutterFeedbackIfEnabled()
            lastOutput = output
            lastOriginalOutput = output
            lastAnnotationDocument = CaptureAnnotationDocument()

            let copied = copyCompletedCapture(output)
            let isAutoCollect = effectivePostSelectionMode == .autoHangWeft
            let scopes = isAutoCollect
                ? copyCaptureScopes().union([.deskResident]) : copyCaptureScopes()
            if isAutoCollect {
                let summary = captureFilename(
                    sourceBundleID: output.sourceBundleID,
                    pixelWidth: output.region.pixelWidth,
                    pixelHeight: output.region.pixelHeight,
                    fileExtension: output.format.fileExtension
                )
                emitCaptureFlight(
                    intent: .deliberateCollect,
                    sourceRect: output.region.globalPointsRect,
                    displayID: output.region.displayID,
                    pixelWidth: output.region.pixelWidth,
                    pixelHeight: output.region.pixelHeight,
                    summary: summary,
                    cgImage: output.cgImage
                )
            }
            let completed = queueCompletedCapture(
                output, originalOutput: output, document: CaptureAnnotationDocument(), scopes: scopes
            )
            let stored = await completed.value
            guard captureGeneration == generation, isAvailable else { return }
            if isAutoCollect, stored != nil, copied {
                session.cancelOrDismiss()
                return
            }
            session.finishCapture(output.region)
            presentQuickAccessCard(output: output, originalOutput: output, document: CaptureAnnotationDocument())
        } catch {
            guard captureGeneration == generation else { return }
            if error is CancellationError || Task.isCancelled {
                cancelOrDismiss()
                return
            }
            let state = permissionProvider.currentPermissionState()
            permissionState = state
            if state != .granted {
                session.beginSelection(hasPermission: false)
                presentPermissionExplainer(for: state)
                return
            }
            let message = LogRedactor.redact(error.localizedDescription)
            lastErrorMessage = message
            session.failCapture(message)
        }
    }

    // MARK: - Default 1-Step In-Place Inline Annotation Stage (`CAP-P1-03`)

    internal func presentInlineAnnotationStage(
        globalRect: CGRect,
        windowID: CGWindowID?,
        displays: [CaptureDisplayGeometry]
    ) {
        activeSelectionGeometries = displays
        activeInlineSelectionRect = globalRect
        activeInlineWindowID = windowID
        lastCapturedGlobalRect = globalRect

        inlineAnnotationState.reset()
        inlineAnnotationState.isWindowCaptureEligible = (windowID != nil)
        refreshInlineBaseSlice(for: globalRect, displays: displays)

        guard presentsOverlays, NSApp != nil else { return }

        if inlineCanvasPanel == nil {
            inlineCanvasPanel = CaptureInlineCanvasOverlayPanel(state: inlineAnnotationState, localize: localize)
        }
        inlineCanvasPanel?.updateSelectionFrame(globalRect)
        inlineCanvasPanel?.orderFrontRegardless()

        if inlineToolbarPanel == nil {
            inlineToolbarPanel = CaptureInlineToolbarPanel(
                state: inlineAnnotationState,
                localize: localize,
                onToolChanged: { [weak self] in
                    guard let self, let rect = self.activeInlineSelectionRect else { return }
                    self.inlineCanvasPanel?.updateSelectionFrame(rect)
                    self.inlineToolbarPanel?.refreshSize()
                },
                onCopyAndDone: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .copy) }
                },
                onCollectToDesk: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .collectToDesk) }
                },
                onSave: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .save) }
                },
                onPin: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .pin) }
                },
                onOCR: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .ocr) }
                },
                onTranslate: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .ocrAndTranslate) }
                },
                onCancel: { [weak self] in
                    self?.cancelOrDismiss()
                }
            )
        }
        inlineToolbarPanel?.reposition(around: globalRect)
        inlineToolbarPanel?.orderFrontRegardless()
    }

    func handleInlineSelectionAdjusted(_ globalRect: CGRect, displays: [CaptureDisplayGeometry]) {
        activeInlineSelectionRect = globalRect
        activeInlineWindowID = nil
        lastCapturedGlobalRect = globalRect
        inlineAnnotationState.cancelCrop()
        inlineAnnotationState.isWindowCaptureEligible = false
        refreshInlineBaseSlice(for: globalRect, displays: displays)
        inlineCanvasPanel?.updateSelectionFrame(globalRect)
        inlineToolbarPanel?.reposition(around: globalRect)
    }

    func refreshInlineBaseSlice(for globalRect: CGRect, displays: [CaptureDisplayGeometry]) {
        guard let frozen = frozenSnapshot,
              case .success(let plan) = CaptureSelectionGeometry.resolveCompositionPlan(globalRect: globalRect, displays: displays),
              frozen.covers(plan: plan),
              let composed = CaptureImageCompositor.compose(
                  plan: plan,
                  frozenFramesByDisplayID: frozen.framesByDisplayID
              ) else {
            return
        }
        inlineAnnotationState.baseImage = composed
        inlineAnnotationState.selectionSizeLabel = "\(composed.width) × \(composed.height) px"
    }

    internal enum InlineCommitAction {
        case copy
        case collectToDesk
        case save
        case pin
        case ocr
        case ocrAndTranslate
    }

    internal func commitInlineCapture(action: InlineCommitAction) async {
        guard let globalRect = activeInlineSelectionRect else { return }
        if inlineAnnotationState.cropSession.canApply {
            _ = inlineAnnotationState.confirmCrop()
        } else {
            inlineAnnotationState.cancelCrop()
        }
        let displays = activeSelectionGeometries.isEmpty ? currentScreenGeometries() : activeSelectionGeometries
        let document = inlineAnnotationState.document
        let windowID = document.isEmpty ? activeInlineWindowID : nil
        let activeFrozen = frozenSnapshot
        let options = outputOptions
        let generation = captureGeneration

        dismissSelectionOverlays()
        guard case .success(let plan) = CaptureSelectionGeometry.resolveCompositionPlan(
            globalRect: globalRect,
            displays: displays
        ) else {
            session.cancelOrDismiss()
            return
        }
        lastCapturedGlobalRect = globalRect

        do {
            let baseOutput: CaptureOutput
            if let windowID,
               let windowCapture = try? await capturer.captureWindow(
                   windowID: windowID,
                   backingScaleFactor: plan.targetScaleFactor,
                   options: options,
                   includingOwnWindowIDs: includesOwnWindowsInScreenshots ? ownScreenshotWindowIDs() : []
               ) {
                baseOutput = windowCapture
            } else if let activeFrozen,
                      activeFrozen.covers(plan: plan) {
                let ownBundleID = activeFrozen.includesOwnWindows ? nil : Bundle.main.bundleIdentifier
                let composedOutput: CaptureOutput? = try await Task.detached(priority: .userInitiated) {
                    guard let composed = CaptureImageCompositor.compose(
                        plan: plan,
                        frozenFramesByDisplayID: activeFrozen.framesByDisplayID
                    ) else {
                        return nil
                    }
                    let sourceBundleID = CaptureSelectionGeometry.resolveSourceBundleID(
                        for: plan.globalPointsRect,
                        windows: activeFrozen.windowHints,
                        excludingBundleID: ownBundleID
                    )
                    return try SystemScreenCaptureBroker.finalizeOutput(
                        cgImage: composed,
                        region: plan.primaryRegion,
                        options: options,
                        sourceBundleID: sourceBundleID
                    )
                }.value
                if let composedOutput {
                    baseOutput = composedOutput
                } else {
                    baseOutput = try await capturer.captureComposition(
                        plan: plan, options: options,
                        includingOwnWindowIDs: includesOwnWindowsInScreenshots ? ownScreenshotWindowIDs() : []
                    )
                }
            } else {
                baseOutput = try await capturer.captureComposition(
                    plan: plan, options: options,
                    includingOwnWindowIDs: includesOwnWindowsInScreenshots ? ownScreenshotWindowIDs() : []
                )
            }

            let finalOutput: CaptureOutput
            if document.isEmpty {
                finalOutput = baseOutput
            } else {
                finalOutput = try await Task.detached(priority: .userInitiated) {
                    let renderedCG = document.render(onto: baseOutput.cgImage) ?? baseOutput.cgImage
                    let updatedRegion = CaptureRegion(
                        displayID: baseOutput.region.displayID,
                        globalPointsRect: baseOutput.region.globalPointsRect,
                        displayLocalSourceRect: baseOutput.region.displayLocalSourceRect,
                        pixelWidth: renderedCG.width,
                        pixelHeight: renderedCG.height,
                        backingScaleFactor: baseOutput.region.backingScaleFactor
                    )
                    let encoded = try SystemScreenCaptureBroker.encodeImage(
                        from: renderedCG,
                        format: options.format,
                        compressionQuality: options.compressionQuality,
                        stripMetadata: options.stripMetadata
                    )
                    return CaptureOutput(
                        region: updatedRegion,
                        pngData: encoded,
                        cgImage: renderedCG,
                        format: options.format,
                        sourceBundleID: baseOutput.sourceBundleID
                    )
                }.value
            }

            guard captureGeneration == generation else { return }
            playShutterFeedbackIfEnabled()
            lastOriginalOutput = baseOutput
            lastOutput = finalOutput
            lastAnnotationDocument = document

            let copied = copyCompletedCapture(finalOutput)
            let scopes = action == .collectToDesk
                ? copyCaptureScopes().union([.deskResident]) : copyCaptureScopes()
            if action == .copy && copied {
                let summary = captureFilename(
                    sourceBundleID: finalOutput.sourceBundleID,
                    pixelWidth: finalOutput.region.pixelWidth,
                    pixelHeight: finalOutput.region.pixelHeight,
                    fileExtension: finalOutput.format.fileExtension
                )
                emitCaptureFlight(
                    intent: .quickArc,
                    sourceRect: finalOutput.region.globalPointsRect,
                    displayID: finalOutput.region.displayID,
                    pixelWidth: finalOutput.region.pixelWidth,
                    pixelHeight: finalOutput.region.pixelHeight,
                    summary: summary,
                    cgImage: finalOutput.cgImage
                )
            } else if action == .collectToDesk {
                let summary = captureFilename(
                    sourceBundleID: finalOutput.sourceBundleID,
                    pixelWidth: finalOutput.region.pixelWidth,
                    pixelHeight: finalOutput.region.pixelHeight,
                    fileExtension: finalOutput.format.fileExtension
                )
                emitCaptureFlight(
                    intent: .deliberateCollect,
                    sourceRect: finalOutput.region.globalPointsRect,
                    displayID: finalOutput.region.displayID,
                    pixelWidth: finalOutput.region.pixelWidth,
                    pixelHeight: finalOutput.region.pixelHeight,
                    summary: summary,
                    cgImage: finalOutput.cgImage
                )
            }
            let completed = queueCompletedCapture(
                finalOutput, originalOutput: baseOutput, document: document, scopes: scopes
            )
            let stored = await completed.value
            guard isAvailable, captureGeneration == generation else { return }
            switch action {
            case .copy:
                guard copied, stored != nil else {
                    session.finishCapture(finalOutput.region)
                    presentQuickAccessCard(output: finalOutput, originalOutput: baseOutput, document: document)
                    return
                }
                if presentsOverlays, NSApp != nil, onCaptureFlightRequested == nil {
                    JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                }
                session.cancelOrDismiss()
            case .collectToDesk:
                if stored != nil, presentsOverlays, NSApp != nil {
                    JadeToastPresenter.shared.show(localize("island.result.collected"), tone: .success)
                }
                session.cancelOrDismiss()
            case .save:
                presentSavePanelForOutput(finalOutput, dismissingCardID: nil)
                session.cancelOrDismiss()
            case .pin:
                let image = NSImage(
                    cgImage: finalOutput.cgImage,
                    size: NSSize(width: finalOutput.region.pixelWidth, height: finalOutput.region.pixelHeight)
                )
                presentPinnedWindow(image: image)
                session.cancelOrDismiss()
            case .ocr:
                _ = await runOCRTask(cgImage: finalOutput.cgImage, inputAssetIDs: [], generation: lifecycleGeneration)
                session.cancelOrDismiss()
            case .ocrAndTranslate:
                _ = await runOCRAndTranslateTask(cgImage: finalOutput.cgImage, inputAssetIDs: [], generation: lifecycleGeneration)
                session.cancelOrDismiss()
            }
        } catch is CancellationError {
            return
        } catch {
            guard isAvailable, captureGeneration == generation, !Task.isCancelled else { return }
            let message = LogRedactor.redact(error.localizedDescription)
            lastErrorMessage = message
            session.failCapture(message)
            if presentsOverlays, NSApp != nil {
                JadeToastPresenter.shared.show(message, tone: .warning)
            }
        }
    }

}
