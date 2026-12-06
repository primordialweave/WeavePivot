import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

@MainActor
private final class WeakWindowBox {
    weak var window: NSWindow?
}

@MainActor
private final class HostWindowProbeView: NSView {
    weak var box: WeakWindowBox?

    init(box: WeakWindowBox) {
        self.box = box
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        box?.window = window
    }
}

private struct HostWindowAccessor: NSViewRepresentable {
    let box: WeakWindowBox

    func makeNSView(context: Context) -> HostWindowProbeView {
        HostWindowProbeView(box: box)
    }

    func updateNSView(_ nsView: HostWindowProbeView, context: Context) {
        nsView.box = box
        box.window = nsView.window
    }

    static func dismantleNSView(_ nsView: HostWindowProbeView, coordinator: ()) {
        nsView.box?.window = nil
    }
}

/// Shared, in-memory editor for images opened from Desk and Clipboard.
struct AssetImageEditorView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum PrecisionMode: Equatable, Sendable {
        case eyedropper
        case pixelRuler
    }

    private struct TransformTaskKey: Equatable, Sendable {
        let baseImageID: ObjectIdentifier
        let transform: CaptureCanvasTransform
    }

    private struct CanvasContentState: Equatable, Sendable {
        let baseImageID: ObjectIdentifier
        let transformedImageID: ObjectIdentifier?
        let document: CaptureAnnotationDocument
        let activeTool: CaptureAnnotationTool?
        let selectedItemID: UUID?
        let activeColorHex: UInt32
        let activeLineWidthScale: CGFloat
        let activeArrowStyle: CaptureArrowStyle
        let activeFillStyle: CaptureShapeFillStyle
        let activeHandDrawn: Bool
        let activeRedactBrushShape: CaptureRedactBrushShape
        let foldCutAxis: CaptureFoldAxis?
        let cropSession: CaptureCropSessionState
        let precisionMode: PrecisionMode?
        let rulerMeasurement: CapturePixelRulerMeasurement?
        let selectsText: Bool
    }

    let image: CGImage
    let suggestedName: String
    var sourceURL: URL? = nil
    let localize: (String) -> String
    let onCopyText: (String) -> Void
    var onCopyColor: ((String) -> Void)? = nil
    var isMistEnabled: @MainActor () -> Bool = { false }

    @Binding var document: CaptureAnnotationDocument
    @State private var hostWindowBox = WeakWindowBox()
    @State private var activeTool: CaptureAnnotationTool?
    @State private var selectedItemID: UUID?
    @State private var activeColorHex: UInt32 = 0xD94F3D
    @State private var activeLineWidthScale: CGFloat = 1
    @State private var activeArrowStyle: CaptureArrowStyle = .classic
    @State private var activeFillStyle: CaptureShapeFillStyle = .stroke
    @State private var activeHandDrawn = false
    @State private var activeRedactBrushShape: CaptureRedactBrushShape = .brush
    @State private var foldCutAxis: CaptureFoldAxis?
    @State private var precisionMode: PrecisionMode?
    @State private var rulerMeasurement: CapturePixelRulerMeasurement?
    @State private var cropSession = CaptureCropSessionState()
    @State private var transformedBase: CapturePretransformedBaseImage?
    @State private var textImage: CGImage?
    @State private var selectsText = false
    @State private var fitRequest = 0
    @State private var isSaving = false
    @State private var saveTask: Task<Void, Never>?
    @State private var activeSavePanel: NSSavePanel?

    @State private var zoomRequest: AssetImageZoomRequest?
    @State private var zoomModel = AssetViewportZoomModel()

    var body: some View {
        VStack(spacing: JadeSpacing.sm) {
            viewportToolbar
            viewport
            annotationDock
        }
        .padding(JadeSpacing.md)
        .background(JadePalette.pearl)
        .background(
            HostWindowAccessor(box: hostWindowBox)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
        .onDisappear {
            saveTask?.cancel()
            saveTask = nil
            activeSavePanel = nil
            isSaving = false
        }
        .task(id: TransformTaskKey(baseImageID: ObjectIdentifier(image), transform: document.transform)) {
            if document.transform.isIdentity {
                transformedBase = nil
                fitRequest += 1
                return
            }
            let snapshot = document
            let source = image
            let baseID = ObjectIdentifier(source)
            let targetTransform = snapshot.transform
            let worker = Task.detached(priority: .userInitiated) {
                snapshot.transformedBaseImage(from: source)
            }
            let rendered = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else { return }
            transformedBase = CapturePretransformedBaseImage(
                baseImageID: baseID,
                transform: targetTransform,
                image: rendered
            )
            fitRequest += 1
        }
        .onChange(of: selectedItemID) { _, id in
            if let id, let item = document.item(for: id) {
                activeColorHex = item.strokeHex
                activeLineWidthScale = item.lineWidthScale
                activeArrowStyle = item.arrowStyle
                activeFillStyle = item.fillStyle
                activeHandDrawn = item.isHandDrawn
            }
        }
        .task(id: selectsText) {
            guard selectsText else { return }
            let snapshot = document
            if snapshot.isEmpty {
                textImage = image
                return
            }
            let rendered = await Task.detached(priority: .userInitiated) {
                snapshot.renderEditedImage(onto: image)
            }.value
            guard !Task.isCancelled else { return }
            if let rendered {
                textImage = rendered
            } else {
                selectsText = false
                JadeToastPresenter.shared.show(localize("clipboard.ocr.failed"), tone: .error)
            }
        }
    }

    private var matchingTransformedImage: CGImage? {
        guard let transformedBase,
              transformedBase.baseImageID == ObjectIdentifier(image),
              transformedBase.transform == document.transform else {
            return nil
        }
        return transformedBase.image
    }

    private var canvasContentToken: AssetViewportContentToken {
        AssetViewportContentToken(CanvasContentState(
            baseImageID: ObjectIdentifier(image),
            transformedImageID: matchingTransformedImage.map(ObjectIdentifier.init),
            document: document,
            activeTool: activeTool,
            selectedItemID: selectedItemID,
            activeColorHex: activeColorHex,
            activeLineWidthScale: activeLineWidthScale,
            activeArrowStyle: activeArrowStyle,
            activeFillStyle: activeFillStyle,
            activeHandDrawn: activeHandDrawn,
            activeRedactBrushShape: activeRedactBrushShape,
            foldCutAxis: foldCutAxis,
            cropSession: cropSession,
            precisionMode: precisionMode,
            rulerMeasurement: rulerMeasurement,
            selectsText: selectsText
        ))
    }

    private var viewport: some View {
        AssetImageViewport(
            image: (selectsText ? textImage : nil) ?? matchingTransformedImage ?? image,
            textSelectionEnabled: selectsText && textImage != nil,
            fitRequest: fitRequest,
            zoomRequest: zoomRequest,
            contentToken: canvasContentToken,
            onMagnificationChanged: { scale in
                zoomModel.percent = Int((scale * 100).rounded())
            },
            onCopyText: onCopyText
        ) {
            editingCanvas
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(.rect(cornerRadius: 14))
        .jadeSurface(.inset, radius: 14)
    }

    private var editingCanvas: some View {
        let inspect: ((CGPoint) -> Void)? = precisionMode == nil ? nil : { point in
            inspectPixel(at: point)
        }
        return CaptureVectorAnnotationCanvas(
            baseImage: image,
            pretransformedBaseImage: transformedBase,
            awaitsExternalPretransformedBase: true,
            document: $document,
            activeTool: $activeTool,
            selectedItemID: $selectedItemID,
            activeColorHex: activeColorHex,
            activeLineWidthScale: activeLineWidthScale,
            activeArrowStyle: activeArrowStyle,
            activeFillStyle: activeFillStyle,
            activeHandDrawn: activeHandDrawn,
            redactBrushShape: activeRedactBrushShape,
            defaultText: "",
            zoomScale: 1,
            usesImageSizedViewport: true,
            foldCutAxis: foldCutAxis,
            isCropping: cropSession.isActive,
            cropDraftRect: $cropSession.draftRect,
            onInspectNormalizedPoint: inspect,
            isEyedropperActive: precisionMode == .eyedropper,
            activeRulerMeasurement: rulerMeasurement,
            localize: localize
        )
        .allowsHitTesting(!selectsText)
    }

    private var viewportToolbar: some View {
        CaptureStudioTopBar(
            zoom: { zoomControls },
            transforms: { transformControls },
            export: { exportControls }
        )
    }

    private var zoomControls: some View {
        HStack(spacing: 6) {
            JadeIconGroup {
                JadeIconButton(icon: .undo, title: localize("gallery.asset.annotation.undo"), size: 30,
                               standAlone: false, shortcut: "⌘Z") {
                    activateTool(nil)
                    _ = document.undo()
                }
                .disabled(!document.canUndo)
                .keyboardShortcut("z", modifiers: .command)

                JadeIconButton(icon: .redo, title: localize("gallery.asset.annotation.redo"), size: 30,
                               standAlone: false, shortcut: "⇧⌘Z") {
                    activateTool(nil)
                    _ = document.redo()
                }
                .disabled(!document.canRedo)
                .keyboardShortcut("z", modifiers: [.shift, .command])
            }

            AssetZoomPercentDropdown(
                label: localize("capture.sidebar.title"),
                zoomModel: zoomModel
            ) { percent in
                zoom(to: percent)
            }

            JadeIconButton(icon: .actualSize, title: "100%", size: 32) { zoom(to: 100) }

            JadeIconButton(icon: .expand, title: localize("asset.image.fit"), size: 32) {
                fitRequest += 1
            }
            .keyboardShortcut("0", modifiers: .command)

            if AssetImageViewport<EmptyView>.canSelectText {
                JadeIconButton(
                    icon: .ocr, title: localize("capture.pin.a11y.liveText"),
                    selected: selectsText, size: 32
                ) {
                    let enable = !selectsText
                    activateTool(nil)
                    selectsText = enable
                }
            }
        }
    }

    private var transformControls: some View {
        HStack(spacing: 2) {
            JadeIconButton(icon: .crop, title: localize("capture.transform.crop"), selected: cropSession.isActive,
                           size: 28, standAlone: false) {
                let enable = !cropSession.isActive
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    activateTool(nil)
                    if enable { cropSession.begin() }
                }
            }
            .jadeHoverTrigger()

            JadeIconButton(icon: .rotateClockwise, title: localize("capture.transform.rotate90"),
                           size: 28, standAlone: false) {
                activateTool(nil)
                document.rotateClockwise90()
            }

            JadeIconButton(icon: .flipHorizontal, title: localize("capture.transform.flipH"),
                           selected: document.transform.flipHorizontal, size: 28, standAlone: false) {
                activateTool(nil)
                document.toggleFlipHorizontal()
            }

            JadeIconButton(icon: .flipVertical, title: localize("capture.transform.flipV"),
                           selected: document.transform.flipVertical, size: 28, standAlone: false) {
                activateTool(nil)
                document.toggleFlipVertical()
            }

            JadeIconButton(icon: .foldCutHorizontal, title: localize("capture.transform.foldHorizontal"),
                           selected: foldCutAxis == .horizontal, size: 28, standAlone: false) {
                toggleFoldCut(.horizontal)
            }

            JadeIconButton(icon: .foldCutVertical, title: localize("capture.transform.foldVertical"),
                           selected: foldCutAxis == .vertical, size: 28, standAlone: false) {
                toggleFoldCut(.vertical)
            }

            JadeIconButton(icon: .eyedropper, title: localize("capture.instrument.eyedropper"),
                           selected: precisionMode == .eyedropper, size: 28, standAlone: false) {
                togglePrecisionMode(.eyedropper)
            }

            JadeIconButton(icon: .pixelRuler, title: localize("capture.instrument.pixelRuler"),
                           selected: precisionMode == .pixelRuler, size: 28, standAlone: false) {
                togglePrecisionMode(.pixelRuler)
            }

            if !document.transform.isIdentity {
                JadeIconButton(icon: .resetTransform, title: localize("capture.transform.reset"),
                               size: 28, standAlone: false) {
                    activateTool(nil)
                    document.resetTransforms()
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .jadeSurface(.inset, radius: 13)
    }

    private var exportControls: some View {
        JadeIconButton(icon: .export, title: localize("asset.image.saveCopy"), size: 32, shortcut: "⌘S") {
            saveCopy()
        }
        .disabled(isSaving || cropSession.isActive)
        .keyboardShortcut("s", modifiers: .command)
    }

    private var annotationDock: some View {
        CaptureStudioAnnotationDock(
            activeTool: activeTool,
            selectsTool: !cropSession.isActive && !selectsText && precisionMode == nil && foldCutAxis == nil,
            localize: localize,
            onSelectTool: activateTool
        ) {
            if cropSession.isActive || activeTool != nil || selectedItemID != nil {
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
                    baseImage: image,
                    localize: localize,
                    deleteSelectedAnnotation: {
                        if let id = selectedItemID, document.removeItem(id: id) {
                            selectedItemID = nil
                        }
                    }
                )
            }
        }
    }

    private func zoom(to percent: Int) {
        zoomRequest = AssetImageZoomRequest(scale: CGFloat(percent) / 100, revision: (zoomRequest?.revision ?? 0) + 1)
    }

    private func activateTool(_ tool: CaptureAnnotationTool?) {
        cropSession.cancel()
        foldCutAxis = nil
        precisionMode = nil
        rulerMeasurement = nil
        selectsText = false
        textImage = nil
        activeTool = tool
        selectedItemID = nil
    }

    private func toggleFoldCut(_ axis: CaptureFoldAxis) {
        let enable = foldCutAxis != axis
        activateTool(nil)
        if enable { foldCutAxis = axis }
    }

    private func togglePrecisionMode(_ mode: PrecisionMode) {
        let enable = precisionMode != mode
        activateTool(nil)
        if enable { precisionMode = mode }
    }

    private func inspectPixel(at point: CGPoint) {
        let currentImage = matchingTransformedImage ?? document.transformedBaseImage(from: image)
        switch precisionMode {
        case .eyedropper:
            guard let color = CapturePrecisionInstrumentEngine.sampleRGBA(
                in: currentImage,
                normalizedPoint: point,
                preferDarkestTextPixel: NSEvent.modifierFlags.contains(.shift)
            ) else { return }
            activeColorHex = color.hex
            let hex = AssetContextDetector.hexColorString(for: color)
            onCopyColor?(hex)
            JadeToastPresenter.shared.show(hex, tone: .info)
        case .pixelRuler:
            rulerMeasurement = CapturePrecisionInstrumentEngine.measureFourWayRuler(
                in: currentImage, normalizedSeed: point
            )
        case nil:
            break
        }
    }

    private func saveCopy() {
        guard !isMistEnabled(), !isSaving else { return }
        let targetWindow = hostWindowBox.window ?? NSApp?.keyWindow
        targetWindow?.makeFirstResponder(nil)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        let originalName = sourceURL?.lastPathComponent ?? suggestedName
        let stem = (originalName as NSString).deletingPathExtension
        panel.nameFieldStringValue = "\(stem) \(localize("asset.image.copySuffix")).png"
        isSaving = true
        activeSavePanel = panel

        let handleResponse: @MainActor (NSApplication.ModalResponse) -> Void = { response in
            if activeSavePanel === panel { activeSavePanel = nil }
            guard response == .OK, let url = panel.url, !isMistEnabled() else {
                isSaving = false
                return
            }
            let snapshot = document
            let sourceImage = image
            let checkMist = isMistEnabled
            saveTask?.cancel()
            saveTask = Task { @MainActor in
                defer {
                    saveTask = nil
                    isSaving = false
                }
                do {
                    let worker = Task.detached(priority: .userInitiated) {
                        try Task.checkCancellation()
                        guard let output = snapshot.renderEditedImage(onto: sourceImage) else {
                            throw CocoaError(.fileWriteUnknown)
                        }
                        try Task.checkCancellation()
                        let data = try SystemScreenCaptureBroker.encodeImage(from: output)
                        try Task.checkCancellation()
                        _ = try NonOverwritingExport.publish(
                            in: url.deletingLastPathComponent(),
                            stem: url.deletingPathExtension().lastPathComponent,
                            fileExtension: "png",
                            suffixSeparator: " "
                        ) { staged in
                            try Task.checkCancellation()
                            try data.write(to: staged)
                        }
                    }
                    try await withTaskCancellationHandler {
                        try await worker.value
                    } onCancel: {
                        worker.cancel()
                    }
                    guard !Task.isCancelled, !checkMist() else { return }
                    let toastWindow = (targetWindow?.isVisible == true) ? targetWindow : (hostWindowBox.window ?? NSApp?.keyWindow)
                    JadeToastPresenter.shared.show(localize("asset.image.savedCopy"), in: toastWindow)
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled, !checkMist() else { return }
                    let toastWindow = (targetWindow?.isVisible == true) ? targetWindow : (hostWindowBox.window ?? NSApp?.keyWindow)
                    JadeToastPresenter.shared.show(localize("asset.image.saveFailed"), tone: .error, in: toastWindow)
                }
            }
        }

        if let targetWindow {
            panel.beginSheetModal(for: targetWindow) { response in
                MainActor.assumeIsolated { handleResponse(response) }
            }
        } else {
            panel.begin { response in
                MainActor.assumeIsolated { handleResponse(response) }
            }
        }
    }
}
