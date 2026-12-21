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
    /// Emits a zero-I/O Frame-0 flight request toward Weave Island (`MOTION_STANDARD.md §8.2`).
    func emitCaptureFlight(
        intent: CaptureFlightIntent,
        sourceRect: CGRect,
        displayID: UInt32,
        pixelWidth: Int,
        pixelHeight: Int,
        kind: AssetKind = .image,
        summary: String,
        cgImage: CGImage? = nil,
        thumbnailImage: NSImage? = nil
    ) {
        guard let handler = onCaptureFlightRequested else { return }
        let aspect: CGFloat? = (pixelWidth > 0 && pixelHeight > 0)
            ? CGFloat(pixelWidth) / CGFloat(pixelHeight)
            : nil
        let resolvedThumb: NSImage? = if isMistActive {
            nil
        } else if let thumbnailImage {
            thumbnailImage
        } else if let cg = cgImage {
            {
                let maxSide = max(cg.width, cg.height)
                let scale = maxSide > 160 ? 160.0 / CGFloat(maxSide) : 1.0
                let size = NSSize(
                    width: max(1, CGFloat(cg.width) * scale),
                    height: max(1, CGFloat(cg.height) * scale)
                )
                return NSImage(cgImage: cg, size: size)
            }()
        } else {
            nil
        }
        handler(CaptureFlightPayload(
            intent: intent,
            sourcePoint: CGPoint(x: sourceRect.midX, y: sourceRect.midY),
            sourceScreenID: displayID,
            aspectRatio: aspect,
            kind: kind,
            summary: summary,
            thumbnail: resolvedThumb
        ))
    }

    // MARK: - Window Helpers

    func currentScreenGeometries() -> [CaptureDisplayGeometry] {
        NSScreen.screens.compactMap { screen in
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else {
                return nil
            }
            return CaptureDisplayGeometry(
                displayID: id,
                framePoints: screen.frame,
                backingScaleFactor: max(1, screen.backingScaleFactor)
            )
        }
    }

    /// True strictly while the inline capture canvas's own borderless `NSTextView` editor is actively typing.
    /// Prevents unrelated app windows (such as the Hub search field) from hijacking Return/Escape/⌘C during live capture.
    var isEditingInlineCanvasText: Bool {
        guard let canvasPanel = inlineCanvasPanel,
              NSApp?.keyWindow === canvasPanel else {
            return false
        }
        return canvasPanel.firstResponder is NSTextView
    }

    func installEscapeMonitor() {
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
        }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            if keyCode == 53 {
                // If an inline canvas NSTextView is actively editing, let Escape commit/exit text editing first.
                let isEditingText = MainActor.assumeIsolated {
                    self?.isEditingInlineCanvasText ?? false
                }
                if isEditingText {
                    return event
                }
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if self.inlineAnnotationState.isCropping {
                        self.inlineAnnotationState.cancelCrop()
                        if let rect = self.activeInlineSelectionRect {
                            self.inlineCanvasPanel?.updateSelectionFrame(rect)
                        }
                        self.inlineToolbarPanel?.refreshSize()
                    } else {
                        self.cancelOrDismiss()
                    }
                }
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let chars = event.charactersIgnoringModifiers?.lowercased()
            let consumed: Bool = MainActor.assumeIsolated {
                guard let self, let rect = self.activeInlineSelectionRect else { return false }
                // Let active inline text annotation handle its own typing, backspace, undo, and copy.
                if self.isEditingInlineCanvasText {
                    return false
                }
                if flags == .command, chars == "z" {
                    if self.inlineAnnotationState.document.undo() {
                        if let id = self.inlineAnnotationState.selectedItemID,
                           self.inlineAnnotationState.document.item(for: id) == nil {
                            self.inlineAnnotationState.selectedItemID = nil
                        }
                        self.inlineCanvasPanel?.updateSelectionFrame(rect)
                        self.inlineToolbarPanel?.refreshSize()
                    }
                    return true
                }
                if flags == [.command, .shift], chars == "z" {
                    if self.inlineAnnotationState.document.redo() {
                        self.inlineCanvasPanel?.updateSelectionFrame(rect)
                        self.inlineToolbarPanel?.refreshSize()
                    }
                    return true
                }
                if flags == .command, chars == "c" {
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .copy) }
                    return true
                }
                if flags == .command, chars == "s" {
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .save) }
                    return true
                }
                if (keyCode == 51 || keyCode == 117),
                   flags.isEmpty,
                   let selectedID = self.inlineAnnotationState.selectedItemID,
                   self.inlineAnnotationState.document.removeItem(id: selectedID) {
                    self.inlineAnnotationState.selectedItemID = nil
                    self.inlineCanvasPanel?.updateSelectionFrame(rect)
                    self.inlineToolbarPanel?.refreshSize()
                    return true
                }
                if (keyCode == 36 || keyCode == 76), flags.isEmpty {
                    if self.inlineAnnotationState.isCropping {
                        _ = self.inlineAnnotationState.confirmCrop()
                        self.inlineCanvasPanel?.updateSelectionFrame(rect)
                        self.inlineToolbarPanel?.refreshSize()
                        return true
                    }
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .copy) }
                    return true
                }
                return false
            }
            return consumed ? nil : event
        }
    }

    func presentSelectionOverlays() {
        isSelectionOverlayActive = true
        guard presentsOverlays, NSApp != nil else { return }

        // Resign any active text/search first responder in main shell windows before entering capture mode.
        let isLiveCapture = isScrollingCapturePendingSelection || isQuickRecordingPendingSelection
        if !isLiveCapture { NSApp?.keyWindow?.makeFirstResponder(nil) }
        let screens = NSScreen.screens
        let generation = captureGeneration
        let geometries = currentScreenGeometries()
        activeSelectionGeometries = geometries
        installEscapeMonitor()

        let showsCursor = outputOptions.showsCursor
        let hideDesktopIcons = outputOptions.hideDesktopIcons
        let ownWindowIDs = includesOwnWindowsInScreenshots ? ownScreenshotWindowIDs() : []
        freezeTask = Task { [weak self] in
            guard let self else { return }
            let snapshot = try? await self.capturer.captureFrozenDisplays(
                displays: geometries,
                showsCursor: showsCursor,
                hideDesktopIcons: hideDesktopIcons,
                includingOwnWindowIDs: ownWindowIDs
            )
            guard !Task.isCancelled,
                  self.captureGeneration == generation,
                  self.isSelectionOverlayActive else {
                return
            }
            self.frozenSnapshot = snapshot
            let snapEngine = snapshot.map { CaptureVisualSnapEngine.build(from: $0) }
            self.mountSelectionWindows(
                screens: screens,
                geometries: geometries,
                snapshot: snapshot,
                snapEngine: snapEngine,
                generation: generation
            )
        }
    }

    func mountSelectionWindows(
        screens: [NSScreen],
        geometries: [CaptureDisplayGeometry],
        snapshot: CaptureFrozenSnapshot?,
        snapEngine: CaptureVisualSnapEngine?,
        generation: UInt64
    ) {
        let sharedState = CaptureSelectionSharedState()
        selectionSharedState = sharedState
        let primaryHeight = screens.first(where: { abs($0.frame.origin.x) < 0.5 && abs($0.frame.origin.y) < 0.5 })?.frame.height
            ?? screens.first?.frame.height ?? 900
        let inlineMode = !isScrollingCapturePendingSelection && !isQuickRecordingPendingSelection && (effectivePostSelectionMode == .inlineAnnotate)

        for screen in screens {
            let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            let frozenFrame = displayID.flatMap { snapshot?.framesByDisplayID[$0] }
            let window = CaptureSelectionWindow(
                screen: screen,
                frozenFrame: frozenFrame,
                sharedState: sharedState,
                snapEngine: snapEngine,
                primaryDisplayHeight: primaryHeight,
                visualSnapEnabled: visualSnapEnabled,
                magnifierEnabled: magnifierEnabled,
                staysInPlaceForInlineAnnotation: inlineMode,
                badgeFormatter: { ptW, ptH, pxW, pxH in "\(ptW) × \(ptH) pt · \(pxW) × \(pxH) px" },
                onComplete: { [weak self] globalRect, windowID in
                    guard let self, self.captureGeneration == generation, self.isSelectionOverlayActive else { return }
                    if self.isScrollingCapturePendingSelection {
                        self.startScrollingSession(globalRect: globalRect, displays: geometries)
                    } else if self.isQuickRecordingPendingSelection {
                        self.startQuickRecordingSession(globalRect: globalRect, windowID: windowID, displays: geometries)
                    } else if self.activeInlineSelectionRect != nil {
                        Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .copy) }
                    } else {
                        self.startCapture(globalRect: globalRect, windowID: windowID, displays: geometries)
                    }
                },
                onSelectionSettled: { [weak self] globalRect, windowID in
                    guard let self, self.captureGeneration == generation, self.isSelectionOverlayActive else { return }
                    self.presentInlineAnnotationStage(globalRect: globalRect, windowID: windowID, displays: geometries)
                },
                onSelectionAdjusted: { [weak self] globalRect in
                    guard let self, self.captureGeneration == generation, self.isSelectionOverlayActive else { return }
                    self.handleInlineSelectionAdjusted(globalRect, displays: geometries)
                },
                onResetToSelecting: { [weak self] in
                    guard let self, self.captureGeneration == generation, self.isSelectionOverlayActive else { return }
                    self.dismissInlineAnnotationStage()
                },
                onCopyColorHex: { [weak self] hex in
                    guard let self else { return }
                    self.textPasteboardWriter(hex)
                    self.onColorPicked?(hex)
                },
                onCancel: { [weak self] in
                    self?.cancelOrDismiss()
                }
            )
            selectionWindows.append(window)
            window.orderFrontRegardless()
        }
        if !isScrollingCapturePendingSelection && !isQuickRecordingPendingSelection {
            NSApp?.activate()
        }
        let pointer = NSEvent.mouseLocation
        let keyTarget = selectionWindows.first(where: { $0.frame.contains(pointer) }) ?? selectionWindows.first
        keyTarget?.makeKeyAndOrderFront(nil)
    }

    func makeQuickAccessCallbacks() -> CaptureQuickAccessCallbacks {
        let sendToFlowHandler: (@MainActor (UUID) -> Void)?
        if onSendCapturedAssetToFlow != nil {
            sendToFlowHandler = { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
                self.copyCompletedCapture(entry.output)
                let generation = self.lifecycleGeneration
                let completed = self.queueCompletedCapture(
                    entry.output, originalOutput: entry.originalOutput, document: entry.document,
                    scopes: self.copyCaptureScopes().union([.deskResident])
                )
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let asset = await completed.value,
                       self.isAvailable, self.lifecycleGeneration == generation {
                        self.quickAccessStack.dismiss(id: cardID, callbacks: self.makeQuickAccessCallbacks())
                        self.isPreviewOverlayActive = !self.quickAccessStack.isEmpty
                        self.onSendCapturedAssetToFlow?(asset)
                    }
                }
            }
        } else {
            sendToFlowHandler = nil
        }

        return CaptureQuickAccessCallbacks(
            onCopy: { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
                guard self.copyCompletedCapture(entry.output) else { return }
                let cardOrigin = self.quickAccessStack.cardScreenOrigin(for: cardID)
                self.emitCaptureFlight(
                    intent: .quickArc,
                    sourceRect: cardOrigin?.rect ?? entry.output.region.globalPointsRect,
                    displayID: cardOrigin?.displayID ?? entry.output.region.displayID,
                    pixelWidth: entry.output.region.pixelWidth,
                    pixelHeight: entry.output.region.pixelHeight,
                    summary: entry.filename,
                    cgImage: entry.output.cgImage
                )
                self.queueCompletedCapture(
                    entry.output, originalOutput: entry.originalOutput, document: entry.document
                )
                self.quickAccessStack.dismiss(id: cardID, callbacks: self.makeQuickAccessCallbacks())
                self.isPreviewOverlayActive = !self.quickAccessStack.isEmpty
            },
            onSave: { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
                self.copyCompletedCapture(entry.output)
                self.queueCompletedCapture(entry.output, originalOutput: entry.originalOutput, document: entry.document)
                self.presentSavePanelForOutput(entry.output, dismissingCardID: cardID)
            },
            onAnnotate: { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
                self.editingQuickAccessCardID = cardID
                self.lastOriginalOutput = entry.originalOutput
                self.lastOutput = entry.output
                self.lastAnnotationDocument = entry.document
                self.presentAnnotationEditorForLastCapture()
            },
            onExtractText: { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
                self.queueCompletedCapture(entry.output, originalOutput: entry.originalOutput, document: entry.document)
                self.quickAccessStack.dismiss(id: cardID, callbacks: self.makeQuickAccessCallbacks())
                self.isPreviewOverlayActive = !self.quickAccessStack.isEmpty
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    _ = await self.runOCRTask(cgImage: entry.output.cgImage, inputAssetIDs: [], generation: self.lifecycleGeneration)
                }
            },
            onTranslateText: { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
                self.queueCompletedCapture(entry.output, originalOutput: entry.originalOutput, document: entry.document)
                self.quickAccessStack.dismiss(id: cardID, callbacks: self.makeQuickAccessCallbacks())
                self.isPreviewOverlayActive = !self.quickAccessStack.isEmpty
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    _ = await self.runOCRAndTranslateTask(cgImage: entry.output.cgImage, inputAssetIDs: [], generation: self.lifecycleGeneration)
                }
            },
            onPin: { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
                self.copyCompletedCapture(entry.output)
                self.queueCompletedCapture(entry.output, originalOutput: entry.originalOutput, document: entry.document)
                let img = NSImage(
                    cgImage: entry.output.cgImage,
                    size: NSSize(width: entry.output.region.pixelWidth, height: entry.output.region.pixelHeight)
                )
                self.quickAccessStack.dismiss(id: cardID, callbacks: self.makeQuickAccessCallbacks())
                self.isPreviewOverlayActive = !self.quickAccessStack.isEmpty
                self.presentPinnedWindow(image: img)
            },
            onCollectToDesk: { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
                self.copyCompletedCapture(entry.output)
                let cardOrigin = self.quickAccessStack.cardScreenOrigin(for: cardID)
                self.emitCaptureFlight(
                    intent: .deliberateCollect,
                    sourceRect: cardOrigin?.rect ?? entry.output.region.globalPointsRect,
                    displayID: cardOrigin?.displayID ?? entry.output.region.displayID,
                    pixelWidth: entry.output.region.pixelWidth,
                    pixelHeight: entry.output.region.pixelHeight,
                    summary: entry.filename,
                    cgImage: entry.output.cgImage
                )
                let generation = self.lifecycleGeneration
                let completed = self.queueCompletedCapture(
                    entry.output, originalOutput: entry.originalOutput, document: entry.document,
                    scopes: self.copyCaptureScopes().union([.deskResident])
                )
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if await completed.value != nil,
                       self.isAvailable, self.lifecycleGeneration == generation {
                        self.quickAccessStack.dismiss(id: cardID, callbacks: self.makeQuickAccessCallbacks())
                        self.isPreviewOverlayActive = !self.quickAccessStack.isEmpty
                    }
                }
            },
            onSendToFlow: sendToFlowHandler,
            onDismiss: { [weak self] cardID in
                guard let self else { return }
                self.quickAccessStack.dismiss(id: cardID, callbacks: self.makeQuickAccessCallbacks())
                self.isPreviewOverlayActive = !self.quickAccessStack.isEmpty
            },
            onDismissAll: { [weak self] in
                self?.dismissPreviewPanel()
            }
        )
    }

    func presentQuickAccessCard(
        output: CaptureOutput,
        originalOutput: CaptureOutput,
        document: CaptureAnnotationDocument
    ) {
        guard isAvailable, !isMistActive else { return }
        let appName = output.sourceBundleID.flatMap { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName
                ?? id.split(separator: ".").last.map(String.init)
        }
        let filename = CaptureFilenameFormatter.format(
            template: filenameTemplate,
            appName: appName,
            pixelWidth: output.region.pixelWidth,
            pixelHeight: output.region.pixelHeight,
            extension: output.format.fileExtension
        )
        let entry = CaptureQuickAccessEntry(
            output: output,
            originalOutput: originalOutput,
            document: document,
            filename: filename
        )
        quickAccessStack.push(entry: entry, callbacks: makeQuickAccessCallbacks())
        isPreviewOverlayActive = !quickAccessStack.isEmpty
    }

    public func presentAnnotationEditorForLastCapture() {
        guard isAvailable, !isMistActive, let currentOutput = lastOutput else { return }
        let baseOutput = lastOriginalOutput ?? currentOutput
        let cardID = editingQuickAccessCardID
        dismissAnnotationWindow()
        isAnnotationOverlayActive = true
        guard presentsOverlays, NSApp != nil else { return }

        let editor = CaptureAnnotationWindow(
            baseOutput: baseOutput,
            initialDocument: lastAnnotationDocument,
            localize: localize,
            onCommitProject: { [weak self] updated, updatedDoc in
                guard let self else { return }
                self.lastAnnotationDocument = updatedDoc
                self.lastOutput = updated
                self.copyCompletedCapture(updated)
                self.queueCompletedCapture(updated, originalOutput: baseOutput, document: updatedDoc)
                self.editingQuickAccessCardID = nil
                self.dismissAnnotationWindow()
                if let cardID, self.quickAccessStack.entry(for: cardID) != nil {
                    self.quickAccessStack.update(
                        id: cardID,
                        output: updated,
                        document: updatedDoc,
                        callbacks: self.makeQuickAccessCallbacks()
                    )
                } else {
                    self.presentQuickAccessCard(output: updated, originalOutput: baseOutput, document: updatedDoc)
                }
            },
            onCancel: { [weak self] in
                guard let self else { return }
                self.editingQuickAccessCardID = nil
                self.dismissAnnotationWindow()
            }
        )
        annotationWindow = editor
        let previewThumb = NSImage(
            cgImage: baseOutput.cgImage,
            size: NSSize(width: baseOutput.region.globalPointsRect.width, height: baseOutput.region.globalPointsRect.height)
        )
        let launchSource = WindowLaunchSource(
            id: "capture.quickAccess.\(cardID?.uuidString ?? "latest")",
            cornerRadius: 14,
            thumbnail: previewThumb
        ) { [weak self] in
            guard let self else { return nil }
            if let cardID, let cardOrigin = self.quickAccessStack.cardScreenOrigin(for: cardID) {
                return cardOrigin.rect
            }
            return nil
        }
        editor.presentWithPortal(source: launchSource)
    }

    func presentPermissionExplainer(for state: PermissionState) {
        dismissPermissionWindow()
        isPermissionOverlayActive = true
        guard presentsOverlays, NSApp != nil else { return }

        let window = CapturePermissionWindow(
            permissionState: state,
            localize: localize,
            onRequestPermission: { [weak self] in
                self?.requestPermissionPrompt()
            },
            onOpenSystemSettings: { [weak self] in
                self?.openPermissionSettings()
            },
            onRecheck: { [weak self] in
                self?.recheckPermissionAndStartIfGranted()
            },
            onDismiss: { [weak self] in
                self?.cancelOrDismiss()
            }
        )
        permissionWindow = window
        window.presentWithPortal()
    }

    func dismissCountdownPanel() {
        countdownTask?.cancel()
        countdownTask = nil
        countdownPanel?.orderOut(nil)
        countdownPanel = nil
    }

    func presentLiveCaptureBorder(region: CaptureRegion, displays: [CaptureDisplayGeometry], isRecording: Bool = false) {
        guard let display = displays.first(where: { $0.displayID == region.displayID }) else { return }
        let panel = CaptureActiveRegionBorderPanel(region: region, displayFrame: display.framePoints, isRecording: isRecording)
        activeCaptureBorderPanel = panel
        panel.orderFrontRegardless()
    }

    func endLiveCapturePresentation() {
        activeCaptureBorderPanel?.orderOut(nil)
        activeCaptureBorderPanel = nil
        // During a live session this monitor belongs to the HUD and must not leak to the next capture.
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
        let restore = restoreWindowsAfterLiveCapture
        restoreWindowsAfterLiveCapture = nil
        restore?()
    }

    /// Tears down only the inline annotation canvas and floating toolbar while keeping the frozen selection overlay active.
    func dismissInlineAnnotationStage() {
        activeInlineSelectionRect = nil
        activeInlineWindowID = nil
        inlineAnnotationState.reset()
        inlineToolbarPanel?.orderOut(nil)
        inlineToolbarPanel?.close()
        inlineToolbarPanel = nil
        inlineCanvasPanel?.orderOut(nil)
        inlineCanvasPanel?.close()
        inlineCanvasPanel = nil
    }

    func dismissSelectionOverlays() {
        isSelectionOverlayActive = false
        freezeTask?.cancel()
        freezeTask = nil
        frozenSnapshot = nil
        activeSelectionGeometries = []
        dismissInlineAnnotationStage()
        selectionSharedState?.reset()
        selectionSharedState = nil
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
        for window in selectionWindows {
            window.releaseFrozenFrame()
            window.orderOut(nil)
            window.close()
        }
        selectionWindows.removeAll()
    }

    func dismissPreviewPanel() {
        isPreviewOverlayActive = false
        editingQuickAccessCardID = nil
        quickAccessStack.dismissAll()
    }

    func dismissAnnotationWindow() {
        isAnnotationOverlayActive = false
        annotationWindow?.suppressCancelOnClose()
        annotationWindow?.orderOut(nil)
        annotationWindow?.close()
        annotationWindow = nil
    }

    func dismissPermissionWindow() {
        isPermissionOverlayActive = false
        permissionWindow?.suppressDismissOnClose()
        permissionWindow?.orderOut(nil)
        permissionWindow?.close()
        permissionWindow = nil
    }

    public static func defaultPasteboardWrite(pngData: Data, cgImage: CGImage) {
        _ = defaultPasteboardWriteResult(pngData: pngData, cgImage: cgImage)
    }

    static func defaultPasteboardWriteResult(pngData: Data, cgImage: CGImage) -> Bool {
        guard let png = try? SystemScreenCaptureBroker.encodePNG(from: cgImage) else { return false }
        let item = NSPasteboardItem()
        guard item.setData(png, forType: .png) else { return false }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        if let tiff = rep.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        let pasteboard = NSPasteboard.general
        pasteboard.prepareForNewContents(with: [.currentHostOnly])
        return pasteboard.writeObjects([item])
    }

    public static func defaultTextPasteboardWrite(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.prepareForNewContents(with: [.currentHostOnly])
        pasteboard.setString(text, forType: .string)
    }
}
