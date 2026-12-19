import AppKit
import SwiftUI
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Lightweight floating non-destructive annotation studio window (`CAP-02`, `CAP-P0-03`, `CAP-P1-04`, `CAP-P1-05`).
final class CaptureAnnotationWindow: JadeUtilityPanel, NSWindowDelegate {
    private var onCancelHandler: (@MainActor () -> Void)?
    private var completedExplicitly = false
    private let portalCoordinator = JadeWindowPortalCoordinator()
    private var usesPortalTransition = false

    convenience init(
        output: CaptureOutput,
        localize: @escaping (String) -> String,
        onCommit: @escaping @MainActor (CaptureOutput) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.init(
            baseOutput: output,
            initialDocument: CaptureAnnotationDocument(),
            localize: localize,
            onCommitProject: { updated, _ in onCommit(updated) },
            onCancel: onCancel
        )
    }

    init(
        baseOutput: CaptureOutput,
        initialDocument: CaptureAnnotationDocument,
        localize: @escaping (String) -> String,
        onCommitProject: @escaping @MainActor (CaptureOutput, CaptureAnnotationDocument) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        onCancelHandler = onCancel
        let title = localize("capture.annotate.title")
        super.init(
            title: title,
            size: CGSize(width: 880, height: 600),
            minimumSize: CGSize(width: 680, height: 460)
        )
        animationBehavior = .none
        delegate = self

        let studio = CaptureAnnotationStudioView(
            baseOutput: baseOutput,
            initialDocument: initialDocument,
            localize: localize,
            onCommitProject: { [weak self] updated, document in
                self?.completedExplicitly = true
                onCommitProject(updated, document)
            }
        )
        let targetSize = frame.size
        contentViewController = JadePortalHostingContainerController(
            rootView: JadeUtilityWindowContent(
                title: title,
                closeTitle: localize("component.action.cancel"),
                onClose: { [weak self] in self?.performClose(nil) }
            ) {
                studio
            }
        )
        setContentSize(targetSize)
    }

    func presentWithPortal(source: WindowLaunchSource) {
        usesPortalTransition = true
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        portalCoordinator.present(
            window: self,
            source: source,
            activate: true,
            rhythm: JadeMotion.currentRhythm,
            reduceMotion: reduceMotion
        )
    }

    func suppressCancelOnClose() {
        completedExplicitly = true
        usesPortalTransition = false
        portalCoordinator.cancelImmediate(for: self, approveFinalClose: true)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard usesPortalTransition, isVisible else { return true }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        return portalCoordinator.interceptClose(
            window: sender,
            rhythm: JadeMotion.currentRhythm,
            reduceMotion: reduceMotion
        ) { [weak sender] in
            sender?.close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        portalCoordinator.forget(window: self)
        guard !completedExplicitly, let onCancelHandler else { return }
        completedExplicitly = true
        self.onCancelHandler = nil
        onCancelHandler()
    }
}

private struct CaptureAnnotationStudioView: View {
    let baseOutput: CaptureOutput
    let localize: (String) -> String
    let onCommitProject: @MainActor (CaptureOutput, CaptureAnnotationDocument) -> Void

    @State private var document: CaptureAnnotationDocument
    @State private var activeTool: CaptureAnnotationTool? = .arrow
    @State private var selectedItemID: UUID?
    @State private var activeColorHex: UInt32 = 0xD94F3D
    @State private var activeLineWidthScale: CGFloat = 1.0
    @State private var activeArrowStyle: CaptureArrowStyle = .classic
    @State private var activeFillStyle: CaptureShapeFillStyle = .stroke
    @State private var activeHandDrawn = false
    @State private var activeRedactBrushShape: CaptureRedactBrushShape = .brush
    @State private var foldCutAxis: CaptureFoldAxis?
    @State private var cropSession = CaptureCropSessionState()
    @State private var textAnnotationInput = ""
    @State private var isCommitting = false
    @FocusState private var isTextFieldFocused: Bool

    init(
        baseOutput: CaptureOutput,
        initialDocument: CaptureAnnotationDocument,
        localize: @escaping (String) -> String,
        onCommitProject: @escaping @MainActor (CaptureOutput, CaptureAnnotationDocument) -> Void
    ) {
        self.baseOutput = baseOutput
        self.localize = localize
        self.onCommitProject = onCommitProject
        _document = State(initialValue: initialDocument)
    }

    private var selectedItem: CaptureAnnotationItem? {
        selectedItemID.flatMap { document.item(for: $0) }
    }

    var body: some View {
        VStack(spacing: JadeSpacing.sm) {
            topBar
            canvas
            annotationDock
        }
        .padding(9)
        .onChange(of: selectedItemID) { _, _ in
            guard let item = selectedItem else { return }
            activeColorHex = item.strokeHex
            activeLineWidthScale = item.lineWidthScale
            activeArrowStyle = item.arrowStyle
            activeFillStyle = item.fillStyle
            activeHandDrawn = item.isHandDrawn
            if item.tool == .text { textAnnotationInput = item.text }
        }
        .onChange(of: textAnnotationInput) { _, newText in
            guard let item = selectedItem, item.tool == .text, item.text != newText else { return }
            _ = document.updateItem(id: item.id) { $0.text = newText }
        }
    }

    private var topBar: some View {
        CaptureStudioTopBar {
            CaptureStudioHistoryControls(
                document: $document,
                selectedItemID: $selectedItemID,
                localize: localize,
                shortcutsEnabled: !isTextFieldFocused
            )
        } transforms: {
            CaptureStudioTransformControls(
                document: $document,
                cropSession: $cropSession,
                activeTool: $activeTool,
                selectedItemID: $selectedItemID,
                foldCutAxis: $foldCutAxis,
                localize: localize
            ) {
                EmptyView()
            }
        } export: {
            JadeButton(localize("component.action.confirm"), jadeIcon: .checkCircle, variant: .primary, action: commit)
                .disabled(isCommitting)
                .keyboardShortcut("s", modifiers: .command)
        }
    }

    private var canvas: some View {
        CaptureVectorAnnotationCanvas(
            baseImage: baseOutput.cgImage,
            document: $document,
            activeTool: $activeTool,
            selectedItemID: $selectedItemID,
            activeColorHex: activeColorHex,
            activeLineWidthScale: activeLineWidthScale,
            activeArrowStyle: activeArrowStyle,
            activeFillStyle: activeFillStyle,
            activeHandDrawn: activeHandDrawn,
            redactBrushShape: activeRedactBrushShape,
            defaultText: textAnnotationInput,
            zoomScale: 1,
            foldCutAxis: foldCutAxis,
            isCropping: cropSession.isActive,
            cropDraftRect: $cropSession.draftRect,
            onAdjustBrushScale: { delta in
                activeLineWidthScale = min(3.0, max(0.5, activeLineWidthScale + delta))
            },
            localize: localize
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(.rect(cornerRadius: 18))
        .jadeSurface(.inset, radius: 18)
    }

    private var annotationDock: some View {
        CaptureStudioAnnotationDock(
            activeTool: activeTool,
            selectsTool: !cropSession.isActive && foldCutAxis == nil,
            localize: localize,
            onSelectTool: { tool in
                cropSession.cancel()
                foldCutAxis = nil
                if tool != nil { selectedItemID = nil }
                activeTool = tool
            }
        ) {
            if cropSession.isActive || activeTool != nil || selectedItem != nil {
                HStack(spacing: JadeSpacing.xs) {
                    if activeTool == .text || selectedItem?.tool == .text {
                        JadeTextField(
                            placeholder: localize("capture.annotate.textPlaceholder"),
                            text: $textAnnotationInput,
                            height: 30,
                            radius: 10,
                            focus: $isTextFieldFocused
                        )
                        .frame(width: 132)
                    }

                    CaptureStudioStyleStrip(
                        workingDocument: $document,
                        cropSession: $cropSession,
                        selectedAnnotationID: selectedItemID,
                        activeTool: activeTool,
                        activeColorHex: $activeColorHex,
                        activeLineWidthScale: $activeLineWidthScale,
                        activeArrowStyle: $activeArrowStyle,
                        activeFillStyle: $activeFillStyle,
                        activeHandDrawn: $activeHandDrawn,
                        activeRedactBrushShape: $activeRedactBrushShape,
                        baseImage: baseOutput.cgImage,
                        localize: localize,
                        deleteSelectedAnnotation: deleteSelectedItem
                    )
                }
            }
        }
    }

    private func deleteSelectedItem() {
        guard let selectedItemID, document.removeItem(id: selectedItemID) else { return }
        self.selectedItemID = nil
    }

    private func commit() {
        guard !isCommitting else { return }
        if cropSession.canApply {
            _ = cropSession.confirm(applyingTo: &document)
        } else {
            cropSession.cancel()
        }
        isCommitting = true
        let docSnapshot = document
        let baseSnapshot = baseOutput
        let failedMessage = localize("desk.task.status.failed")
        let commitHandler = onCommitProject
        Task { @MainActor in
            let rendered: (CGImage, Data)? = await Task.detached(priority: .userInitiated) {
                let finalImage = docSnapshot.render(onto: baseSnapshot.cgImage) ?? baseSnapshot.cgImage
                guard let encoded = try? SystemScreenCaptureBroker.encodeImage(
                    from: finalImage,
                    format: baseSnapshot.format
                ) else {
                    return nil
                }
                return (finalImage, encoded)
            }.value
            isCommitting = false
            guard let (finalImage, encoded) = rendered else {
                JadeToastPresenter.shared.show(failedMessage, tone: .error)
                return
            }
            let updatedRegion = CaptureRegion(
                displayID: baseSnapshot.region.displayID,
                globalPointsRect: baseSnapshot.region.globalPointsRect,
                displayLocalSourceRect: baseSnapshot.region.displayLocalSourceRect,
                pixelWidth: finalImage.width,
                pixelHeight: finalImage.height,
                backingScaleFactor: baseSnapshot.region.backingScaleFactor
            )
            commitHandler(
                CaptureOutput(
                    region: updatedRegion,
                    pngData: encoded,
                    cgImage: finalImage,
                    format: baseSnapshot.format,
                    sourceBundleID: baseSnapshot.sourceBundleID
                ),
                docSnapshot
            )
        }
    }
}
