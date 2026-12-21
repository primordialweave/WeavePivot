import AppKit
import CoreGraphics
import Observation
import SwiftUI
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

/// Pure screen-aware placement geometry for the docked in-place annotation toolbar (`CAP-P1-03`).
/// Ensures the panel never clips expanding contextual style rows and keeps the main toolbar row stationary under the pointer.
public enum CaptureInlineToolbarGeometry {
    public struct Placement: Equatable, Sendable {
        public let frame: CGRect
        public let dockedAbove: Bool
    }

    public static func resolvePlacement(
        selectionRect: CGRect,
        contentSize: CGSize,
        visibleBounds: CGRect,
        margin: CGFloat = 10
    ) -> Placement {
        let maxW = max(240, visibleBounds.width - margin * 2)
        let maxH = max(48, visibleBounds.height - margin * 2)
        let width = min(maxW, max(240, ceil(contentSize.width)))
        let height = min(maxH, max(48, ceil(contentSize.height)))

        var x = selectionRect.midX - width * 0.5
        x = min(
            max(visibleBounds.minX + margin, x),
            max(visibleBounds.minX + margin, visibleBounds.maxX - width - margin)
        )

        // Prefer 10pt below the selection (main toolbar locked to top of panel, style strip expands downward),
        // else 10pt above (main toolbar locked to bottom of panel, style strip expands upward),
        // else inset cleanly inside the lower edge of the visible screen.
        let belowY = selectionRect.minY - height - margin
        let aboveY = selectionRect.maxY + margin
        let y: CGFloat
        let dockedAbove: Bool
        if belowY >= visibleBounds.minY + margin {
            y = belowY
            dockedAbove = false
        } else if aboveY + height <= visibleBounds.maxY - margin {
            y = aboveY
            dockedAbove = true
        } else {
            y = min(
                max(visibleBounds.minY + margin, selectionRect.minY + margin),
                max(visibleBounds.minY + margin, visibleBounds.maxY - height - margin)
            )
            dockedAbove = false
        }

        return Placement(
            frame: CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded()),
            dockedAbove: dockedAbove
        )
    }
}

/// Hosting view subclass that delivers the very first mouseDown/drag directly into SwiftUI controls & canvas
/// without requiring an extra activation click when moving between floating capture panels (`CAP-P1-03`).
@MainActor
private final class CaptureInlineFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Live observable state shared between the frozen-screen in-place annotation overlay and its docked Liquid Celadon toolbar (`CAP-P1-03`).
@MainActor
@Observable
final class CaptureInlineAnnotationState {
    var baseImage: CGImage?
    var document = CaptureAnnotationDocument()
    var activeTool: CaptureAnnotationTool? = nil
    var selectedItemID: UUID? = nil
    var activeColorHex: UInt32 = 0xD94F3D
    var activeLineWidthScale: CGFloat = 1.0
    var activeArrowStyle: CaptureArrowStyle = .classic
    var activeFillStyle: CaptureShapeFillStyle = .stroke
    var activeHandDrawn: Bool = false
    var redactBrushShape: CaptureRedactBrushShape = .brush
    var foldCutAxis: CaptureFoldAxis? = nil
    var foldCutSeamStyle: CaptureFoldSeamStyle = .jadeWave
    var cropSession = CaptureCropSessionState()
    var textInput: String = ""
    var selectionSizeLabel: String = ""
    var isWindowCaptureEligible: Bool = false
    /// Tracks whether the toolbar panel is docked above the selection so the main tool row stays closest to the selection and never shifts under the cursor.
    var toolbarDockedAbove: Bool = false

    var isCropping: Bool {
        cropSession.isActive
    }

    var hasInteractiveToolOrEdits: Bool {
        activeTool != nil || foldCutAxis != nil || cropSession.isActive || !document.isEmpty
    }

    func beginCropping() {
        activeTool = nil
        selectedItemID = nil
        foldCutAxis = nil
        cropSession.begin()
    }

    func cancelCrop() {
        cropSession.cancel()
    }

    func resetCropDraft() {
        cropSession.resetDraft()
    }

    @discardableResult
    func confirmCrop() -> Bool {
        let applied = cropSession.confirm(applyingTo: &document)
        if applied, let id = selectedItemID, document.item(for: id) == nil {
            selectedItemID = nil
        }
        if applied, let baseImage {
            let size = document.transform.transformedPixelSize(width: baseImage.width, height: baseImage.height)
            selectionSizeLabel = "\(size.width) × \(size.height) px"
        }
        return applied
    }

    func reset() {
        baseImage = nil
        document = CaptureAnnotationDocument()
        activeTool = nil
        selectedItemID = nil
        foldCutAxis = nil
        cropSession.cancel()
        textInput = ""
        selectionSizeLabel = ""
        isWindowCaptureEligible = false
        toolbarDockedAbove = false
    }
}

/// Transparent floating overlay pinned pixel-for-pixel over the live selection rectangle on the frozen screen (`CAP-P1-03`).
final class CaptureInlineCanvasOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    private let state: CaptureInlineAnnotationState

    init(
        state: CaptureInlineAnnotationState,
        localize: @escaping (String) -> String
    ) {
        self.state = state
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        contentView = CaptureInlineFirstMouseHostingView(
            rootView: CaptureInlineCanvasHostView(
                state: state,
                localize: localize,
                onBeginInlineTextEditing: { [weak self] in
                    self?.makeKey()
                }
            )
        )
        syncMousePassThrough()
    }

    func syncMousePassThrough() {
        // When no drawing/fold tool is selected and no annotations exist, pass clicks through so dragging pans/resizes the selection.
        ignoresMouseEvents = !state.hasInteractiveToolOrEdits
    }

    func updateSelectionFrame(_ globalRect: CGRect) {
        // Inset by 6pt when no tool/crop is active so all 8 selection perimeter handles stay easily grabbable.
        let inset: CGFloat = (state.activeTool == nil && state.foldCutAxis == nil && !state.isCropping && globalRect.width > 40 && globalRect.height > 40) ? 6 : 0
        let target = globalRect.insetBy(dx: inset, dy: inset)
        setFrame(target, display: true)
        syncMousePassThrough()
    }

    override func scrollWheel(with event: NSEvent) {
        guard let tool = state.activeTool,
              tool.isFreehandPath || tool.supportsBrushSmear || tool == .seamlessErase || tool == .magnifier || tool == .spotlight else {
            super.scrollWheel(with: event)
            return
        }
        let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.006 : 0.06)
        guard abs(delta) > 0.0001 else { return }
        state.activeLineWidthScale = min(3.0, max(0.5, state.activeLineWidthScale + delta))
    }
}

private struct CaptureInlineCanvasHostView: View {
    @Bindable var state: CaptureInlineAnnotationState
    let localize: (String) -> String
    let onBeginInlineTextEditing: @MainActor () -> Void

    var body: some View {
        ZStack {
            // Non-zero 1/255 alpha fill ensures macOS WindowServer always delivers hit-tests to this
            // borderless transparent overlay whenever `ignoresMouseEvents == false` (never passing through to the selection window).
            if state.hasInteractiveToolOrEdits {
                Color.black.opacity(0.004)
            }

            if let img = state.baseImage {
                CaptureVectorAnnotationCanvas(
                    baseImage: img,
                    document: $state.document,
                    activeTool: $state.activeTool,
                    selectedItemID: $state.selectedItemID,
                    activeColorHex: state.activeColorHex,
                    activeLineWidthScale: state.activeLineWidthScale,
                    activeArrowStyle: state.activeArrowStyle,
                    activeFillStyle: state.activeFillStyle,
                    activeHandDrawn: state.activeHandDrawn,
                    redactBrushShape: state.redactBrushShape,
                    defaultText: state.textInput,
                    zoomScale: 1.0,
                    fitsDirectlyToBounds: true,
                    foldCutAxis: state.foldCutAxis,
                    foldCutSeamStyle: state.foldCutSeamStyle,
                    isCropping: state.cropSession.isActive,
                    cropDraftRect: $state.cropSession.draftRect,
                    onBeginInlineTextEditing: onBeginInlineTextEditing,
                    localize: localize
                )
            } else {
                Color.clear
            }
        }
        .onChange(of: state.selectedItemID) { _, newID in
            guard let id = newID, let item = state.document.item(for: id) else { return }
            state.activeColorHex = item.strokeHex
            state.activeLineWidthScale = item.lineWidthScale
            state.activeArrowStyle = item.arrowStyle
            state.activeFillStyle = item.fillStyle
            if item.tool == .text {
                state.textInput = item.text
            }
        }
        .onChange(of: state.textInput) { _, newText in
            guard let id = state.selectedItemID,
                  let item = state.document.item(for: id),
                  item.tool == .text,
                  item.text != newText else { return }
            _ = state.document.updateItem(id: id) { $0.text = newText }
        }
    }
}

/// Floating Liquid Celadon Glass micro-toolbar docked immediately beneath the live selection rect (`CAP-P1-03`).
final class CaptureInlineToolbarPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    private let state: CaptureInlineAnnotationState
    private let hostingView: CaptureInlineFirstMouseHostingView<CaptureInlineToolbarView>
    private var lastAnchorRect: CGRect = .zero
    private var lastMeasuredContentSize: CGSize = .zero

    init(
        state: CaptureInlineAnnotationState,
        localize: @escaping (String) -> String,
        onToolChanged: @escaping @MainActor () -> Void,
        onCopyAndDone: @escaping @MainActor () -> Void,
        onCollectToDesk: @escaping @MainActor () -> Void,
        onSave: @escaping @MainActor () -> Void,
        onPin: @escaping @MainActor () -> Void,
        onOCR: @escaping @MainActor () -> Void,
        onTranslate: @escaping @MainActor () -> Void = {},
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.state = state
        let sizeBox = CaptureInlineSizeCallbackBox()
        let rootView = CaptureInlineToolbarView(
            state: state,
            localize: localize,
            onToolChanged: onToolChanged,
            onContentSizeChanged: { newSize in
                sizeBox.onSizeChanged?(newSize)
            },
            onCopyAndDone: onCopyAndDone,
            onCollectToDesk: onCollectToDesk,
            onSave: onSave,
            onPin: onPin,
            onOCR: onOCR,
            onTranslate: onTranslate,
            onCancel: onCancel
        )
        let host = CaptureInlineFirstMouseHostingView(rootView: rootView)
        host.sizingOptions = [.intrinsicContentSize]
        self.hostingView = host
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 780, height: 60),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        contentView = hostingView

        sizeBox.onSizeChanged = { [weak self] measured in
            self?.handleMeasuredContentSize(measured)
        }
    }

    func handleMeasuredContentSize(_ measured: CGSize) {
        guard measured.width > 10, measured.height > 10 else { return }
        let changed = abs(measured.width - lastMeasuredContentSize.width) > 0.5
            || abs(measured.height - lastMeasuredContentSize.height) > 0.5
        lastMeasuredContentSize = measured
        if changed, lastAnchorRect != .zero {
            Task { @MainActor [weak self] in
                guard let self, self.lastAnchorRect != .zero else { return }
                self.reposition(around: self.lastAnchorRect, explicitContentSize: self.lastMeasuredContentSize)
            }
        }
    }

    func reposition(around globalSelectionRect: CGRect, explicitContentSize: CGSize? = nil) {
        lastAnchorRect = globalSelectionRect
        let resolvedSize: CGSize
        if let explicitContentSize, explicitContentSize.width > 10, explicitContentSize.height > 10 {
            resolvedSize = explicitContentSize
        } else if lastMeasuredContentSize.width > 10, lastMeasuredContentSize.height > 10 {
            resolvedSize = lastMeasuredContentSize
        } else {
            hostingView.layoutSubtreeIfNeeded()
            resolvedSize = hostingView.fittingSize
        }

        let screen = NSScreen.screens.first(where: { $0.frame.intersects(globalSelectionRect) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let bounds = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let placement = CaptureInlineToolbarGeometry.resolvePlacement(
            selectionRect: globalSelectionRect,
            contentSize: resolvedSize,
            visibleBounds: bounds
        )
        if state.toolbarDockedAbove != placement.dockedAbove {
            state.toolbarDockedAbove = placement.dockedAbove
        }
        setFrame(placement.frame, display: true)
    }

    func refreshSize() {
        guard lastAnchorRect != .zero else { return }
        reposition(around: lastAnchorRect)
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, self.lastAnchorRect != .zero else { return }
            self.hostingView.invalidateIntrinsicContentSize()
            self.hostingView.layoutSubtreeIfNeeded()
            let fit = self.hostingView.fittingSize
            let target = (self.lastMeasuredContentSize.width > 10 && self.lastMeasuredContentSize.height > 10)
                ? self.lastMeasuredContentSize
                : fit
            self.reposition(around: self.lastAnchorRect, explicitContentSize: target)
        }
    }
}

@MainActor
private final class CaptureInlineSizeCallbackBox {
    var onSizeChanged: (@MainActor (CGSize) -> Void)?
}

private struct CaptureInlineToolbarView: View {
    @Bindable var state: CaptureInlineAnnotationState
    let localize: (String) -> String
    let onToolChanged: @MainActor () -> Void
    let onContentSizeChanged: @MainActor (CGSize) -> Void
    let onCopyAndDone: @MainActor () -> Void
    let onCollectToDesk: @MainActor () -> Void
    let onSave: @MainActor () -> Void
    let onPin: @MainActor () -> Void
    let onOCR: @MainActor () -> Void
    let onTranslate: @MainActor () -> Void
    let onCancel: @MainActor () -> Void

    private let palette: [UInt32] = [0xD94F3D, 0x67D0B1, 0xE6A23C, 0xFFFFFF]
    private let strokeWeights: [CGFloat] = [0.65, 1.0, 1.55, 2.25]

    private var showsStyleStrip: Bool {
        state.activeTool != nil || state.selectedItemID != nil || state.foldCutAxis != nil || state.isCropping
    }

    private var activeCropPixelSummary: String {
        guard let base = state.baseImage else { return state.selectionSizeLabel }
        let size = state.document.transform.transformedPixelSize(width: base.width, height: base.height)
        let pxRect = CaptureCropGeometry.pixelRect(
            for: state.cropSession.draftRect,
            inImageWidth: size.width,
            height: size.height
        )
        return "\(Int(pxRect.width.rounded())) × \(Int(pxRect.height.rounded())) px"
    }

    private var activeOrSelectedTool: CaptureAnnotationTool? {
        if let active = state.activeTool { return active }
        if let id = state.selectedItemID { return state.document.item(for: id)?.tool }
        return nil
    }

    private var mainToolbarBar: some View {
        HStack(spacing: 6) {
            toolButtonsRow

            JadeDivider(orientation: .vertical)
                .frame(width: 1, height: 22)

            historyButtons

            JadeDivider(orientation: .vertical)
                .frame(width: 1, height: 22)

            actionButtons
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .nativeJadeGlass(
            in: RoundedRectangle(cornerRadius: 15, style: .continuous),
            tint: nil,
            interactive: true
        )
        .shadow(color: JadePalette.deep.opacity(0.18), radius: 8, y: 3)
    }

    var body: some View {
        VStack(spacing: 6) {
            if state.toolbarDockedAbove {
                if showsStyleStrip {
                    contextualStyleStrip
                }
                mainToolbarBar
            } else {
                mainToolbarBar
                if showsStyleStrip {
                    contextualStyleStrip
                }
            }
        }
        .padding(12)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            onContentSizeChanged(newSize)
        }
        .onChange(of: state.activeTool) { _, _ in onToolChanged() }
        .onChange(of: state.foldCutAxis) { _, _ in onToolChanged() }
        .onChange(of: state.cropSession.isActive) { _, _ in onToolChanged() }
        .onChange(of: state.selectedItemID) { _, _ in onToolChanged() }
    }

    private var toolButtonsRow: some View {
        let tools: [(CaptureAnnotationTool?, JadeIconName, String)] = [
            (nil, .cursor, localize("capture.tool.select")),
            (.rectangle, CaptureAnnotationTool.rectangle.jadeIcon, localize("capture.tool.rectangle")),
            (.ellipse, CaptureAnnotationTool.ellipse.jadeIcon, localize("capture.tool.ellipse")),
            (.arrow, CaptureAnnotationTool.arrow.jadeIcon, localize("capture.tool.arrow")),
            (.brush, CaptureAnnotationTool.brush.jadeIcon, localize("capture.tool.brush")),
            (.highlighter, CaptureAnnotationTool.highlighter.jadeIcon, localize("capture.tool.highlighter")),
            (.stepCounter, CaptureAnnotationTool.stepCounter.jadeIcon, localize("capture.tool.stepCounter")),
            (.mosaic, CaptureAnnotationTool.mosaic.jadeIcon, localize("capture.tool.mosaic")),
            (.blur, CaptureAnnotationTool.blur.jadeIcon, localize("capture.tool.blur")),
            (.spotlight, CaptureAnnotationTool.spotlight.jadeIcon, localize("capture.tool.spotlight")),
            (.magnifier, CaptureAnnotationTool.magnifier.jadeIcon, localize("capture.tool.magnifier")),
            (.text, CaptureAnnotationTool.text.jadeIcon, localize("capture.tool.text"))
        ]
        return HStack(spacing: 2) {
            ForEach(tools.indices, id: \.self) { idx in
                let entry = tools[idx]
                JadeIconButton(
                    icon: entry.1,
                    title: entry.2,
                    selected: !state.isCropping && state.foldCutAxis == nil && state.activeTool == entry.0,
                    size: 28,
                    standAlone: false
                ) {
                    state.cancelCrop()
                    state.foldCutAxis = nil
                    if entry.0 != nil {
                        state.selectedItemID = nil
                    }
                    state.activeTool = entry.0
                    onToolChanged()
                }
            }
            JadeIconButton(
                icon: .crop,
                title: localize("capture.transform.crop"),
                selected: state.isCropping,
                size: 28,
                standAlone: false
            ) {
                if state.isCropping {
                    state.cancelCrop()
                } else {
                    state.beginCropping()
                }
                onToolChanged()
            }
            .jadeHoverTrigger()
            JadeIconButton(
                icon: .foldCutHorizontal,
                title: localize("capture.transform.foldHorizontal"),
                selected: !state.isCropping && state.foldCutAxis != nil,
                size: 28,
                standAlone: false
            ) {
                state.cancelCrop()
                if state.foldCutAxis == nil {
                    state.activeTool = nil
                    state.selectedItemID = nil
                    state.foldCutAxis = .horizontal
                } else {
                    state.foldCutAxis = nil
                }
                onToolChanged()
            }
        }
    }

    private var historyButtons: some View {
        HStack(spacing: 2) {
            JadeIconButton(icon: .undo, title: localize("gallery.asset.annotation.undo"), size: 28, standAlone: false, shortcut: "⌘Z") {
                _ = state.document.undo()
                if let id = state.selectedItemID, state.document.item(for: id) == nil { state.selectedItemID = nil }
                onToolChanged()
            }
            .disabled(!state.document.canUndo)
            .keyboardShortcut("z", modifiers: .command)

            JadeIconButton(icon: .redo, title: localize("gallery.asset.annotation.redo"), size: 28, standAlone: false, shortcut: "⇧⌘Z") {
                _ = state.document.redo()
                onToolChanged()
            }
            .disabled(!state.document.canRedo)
            .keyboardShortcut("z", modifiers: [.shift, .command])
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 4) {
            JadeIconButton(icon: .pinOnScreen, title: localize("capture.action.pin"), size: 28, standAlone: false, action: onPin)
            JadeIconButton(icon: .ocr, title: localize("capture.action.ocr"), size: 28, standAlone: false, action: onOCR)
            JadeIconButton(icon: .translateText, title: localize("capture.action.ocrTranslate"), size: 28, standAlone: false, action: onTranslate)
            JadeIconButton(icon: .save, title: localize("capture.action.save"), size: 28, standAlone: false, shortcut: "⌘S", action: onSave)
                .keyboardShortcut("s", modifiers: .command)
            JadeIconButton(icon: .saveToDesk, title: localize("capture.action.collect"), size: 28, standAlone: false, action: onCollectToDesk)

            JadePill(
                localize("capture.action.copy"),
                icon: .copy,
                emphasis: .prominent,
                height: 28,
                horizontalPadding: 11,
                action: onCopyAndDone
            )
            .keyboardShortcut("c", modifiers: .command)

            JadeIconButton(icon: .xmark, title: localize("component.action.cancel"), size: 26, standAlone: false, shortcut: "Esc", action: onCancel)
                .keyboardShortcut(.cancelAction)
        }
    }

    private var contextualStyleStrip: some View {
        HStack(spacing: 8) {
            if state.isCropping {
                Text(activeCropPixelSummary)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(JadePalette.ink)

                JadeDivider(orientation: .vertical).frame(width: 1, height: 16)

                JadeIconButton(
                    icon: .resetTransform,
                    title: localize("capture.crop.reset"),
                    size: 24,
                    standAlone: false
                ) {
                    state.resetCropDraft()
                }
                .jadeHoverTrigger()
                .disabled(!state.cropSession.canApply)

                JadePill(localize("component.action.cancel"), height: 24, horizontalPadding: 9) {
                    state.cancelCrop()
                    onToolChanged()
                }
                .jadeTooltip(localize("capture.crop.cancel"), shortcut: "Esc")

                JadePill(
                    localize("capture.crop.apply"),
                    icon: .check,
                    emphasis: .prominent,
                    height: 24,
                    horizontalPadding: 10
                ) {
                    _ = state.confirmCrop()
                    onToolChanged()
                }
                .jadeHoverTrigger()
                .jadeTooltip(localize("capture.crop.apply"), icon: .check, shortcut: "↩")
                .disabled(!state.cropSession.canApply)
            } else if let axis = state.foldCutAxis {
                JadePill(localize("capture.transform.foldHorizontal"), selected: axis == .horizontal, height: 24, horizontalPadding: 9) {
                    state.foldCutAxis = .horizontal
                }
                JadePill(localize("capture.transform.foldVertical"), selected: axis == .vertical, height: 24, horizontalPadding: 9) {
                    state.foldCutAxis = .vertical
                }
                JadeDivider(orientation: .vertical).frame(width: 1, height: 16)
                ForEach(CaptureFoldSeamStyle.allCases, id: \.self) { seam in
                    JadePill(seamLabel(seam), selected: state.foldCutSeamStyle == seam, height: 24, horizontalPadding: 8) {
                        state.foldCutSeamStyle = seam
                    }
                }
            } else if activeOrSelectedTool == .mosaic || activeOrSelectedTool == .blur {
                // Circular brush (default) vs rectangular marquee + adjustable circular brush size
                JadePill(
                    localize("capture.redact.shape.brush"),
                    selected: state.redactBrushShape == .brush,
                    height: 24,
                    horizontalPadding: 9
                ) {
                    state.redactBrushShape = .brush
                }
                JadePill(
                    localize("capture.redact.shape.rect"),
                    selected: state.redactBrushShape == .rectangle,
                    height: 24,
                    horizontalPadding: 9
                ) {
                    state.redactBrushShape = .rectangle
                }

                JadeDivider(orientation: .vertical).frame(width: 1, height: 16)

                HStack(spacing: 4) {
                    ForEach(strokeWeights, id: \.self) { w in
                        let selected = abs(state.activeLineWidthScale - w) < 0.2
                        let dotSize = min(19.0, 6.0 + w * 5.6)
                        Button {
                            state.activeLineWidthScale = w
                            if let id = state.selectedItemID {
                                _ = state.document.updateItem(id: id) { $0.lineWidthScale = w }
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(selected ? JadePalette.gemMid.opacity(0.26) : JadePalette.secondaryInk.opacity(0.08))
                                Circle()
                                    .strokeBorder(selected ? JadePalette.gemMid : JadePalette.secondaryInk.opacity(0.70), lineWidth: selected ? 2.0 : 1.4)
                            }
                            .frame(width: dotSize, height: dotSize)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.94))
                        .jadeTooltip("\(Int(w * 100))%")
                        .accessibilityLabel("\(Int(w * 100))%")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                if let selectedID = state.selectedItemID {
                    JadeIconButton(icon: .trash, title: localize("capture.annotate.deleteSelected"), size: 24, standAlone: false) {
                        if state.document.removeItem(id: selectedID) {
                            state.selectedItemID = nil
                            onToolChanged()
                        }
                    }
                }
            } else {
                // Color beads
                HStack(spacing: 4) {
                    ForEach(palette, id: \.self) { hex in
                        let selected = state.activeColorHex == hex
                        Button {
                            state.activeColorHex = hex
                            if let id = state.selectedItemID {
                                _ = state.document.updateItem(id: id) { $0.strokeHex = hex }
                            }
                        } label: {
                            ZStack {
                                JadeStoneSurface(shape: Circle(), material: swatchMaterial(for: hex), elevation: selected ? 1.0 : 0.7)
                                    .frame(width: 16, height: 16)
                                if selected {
                                    Circle().strokeBorder(JadePalette.deep, lineWidth: 1.6).frame(width: 21, height: 21)
                                }
                            }
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.94))
                        .accessibilityLabel(colorLabel(for: hex))
                    }
                }

                // Stroke / brush / font / loupe size dots
                HStack(spacing: 4) {
                    ForEach(strokeWeights, id: \.self) { w in
                        let selected = abs(state.activeLineWidthScale - w) < 0.2
                        let dotSize = min(15, 4 + w * 4.2)
                        Button {
                            state.activeLineWidthScale = w
                            if let id = state.selectedItemID {
                                _ = state.document.updateItem(id: id) { $0.lineWidthScale = w }
                            }
                        } label: {
                            Circle()
                                .fill(selected ? JadePalette.gemMid : JadePalette.secondaryInk.opacity(0.6))
                                .frame(width: dotSize, height: dotSize)
                                .frame(width: 22, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.94))
                        .accessibilityLabel("\(Int(w * 100))%")
                    }
                }

                if activeOrSelectedTool == .arrow {
                    JadeDivider(orientation: .vertical).frame(width: 1, height: 16)
                    ForEach(CaptureArrowStyle.allCases, id: \.self) { style in
                        JadePill(arrowStyleLabel(style), selected: state.activeArrowStyle == style, height: 24, horizontalPadding: 8) {
                            state.activeArrowStyle = style
                            if let id = state.selectedItemID {
                                _ = state.document.updateItem(id: id) { $0.arrowStyle = style }
                            }
                        }
                    }
                }

                if activeOrSelectedTool == .rectangle || activeOrSelectedTool == .ellipse {
                    JadeDivider(orientation: .vertical).frame(width: 1, height: 16)
                    JadePill(
                        localize(state.activeFillStyle == .filled ? "capture.style.filled" : "capture.style.stroke"),
                        selected: state.activeFillStyle == .filled,
                        height: 24,
                        horizontalPadding: 8
                    ) {
                        state.activeFillStyle = state.activeFillStyle == .filled ? .stroke : .filled
                        if let id = state.selectedItemID {
                            _ = state.document.updateItem(id: id) { $0.fillStyle = state.activeFillStyle }
                        }
                    }
                }

                if activeOrSelectedTool == .text {
                    JadeDivider(orientation: .vertical).frame(width: 1, height: 16)
                    JadePill(
                        localize("capture.text.backdrop"),
                        selected: state.activeFillStyle == .filled,
                        height: 24,
                        horizontalPadding: 8
                    ) {
                        state.activeFillStyle = state.activeFillStyle == .filled ? .stroke : .filled
                        if let id = state.selectedItemID {
                            _ = state.document.updateItem(id: id) { $0.fillStyle = state.activeFillStyle }
                        }
                    }
                }

                if let selectedID = state.selectedItemID {
                    JadeIconButton(icon: .trash, title: localize("capture.annotate.deleteSelected"), size: 24, standAlone: false) {
                        if state.document.removeItem(id: selectedID) {
                            state.selectedItemID = nil
                            onToolChanged()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .nativeJadeGlass(
            in: RoundedRectangle(cornerRadius: 12, style: .continuous),
            tint: nil,
            interactive: true
        )
        .shadow(color: JadePalette.deep.opacity(0.16), radius: 7, y: 2)
    }

    private func seamLabel(_ seam: CaptureFoldSeamStyle) -> String {
        switch seam {
        case .jadeWave: localize("capture.fold.seam.wave")
        case .tornPaper: localize("capture.fold.seam.torn")
        case .hairline: localize("capture.fold.seam.hairline")
        }
    }

    private func arrowStyleLabel(_ style: CaptureArrowStyle) -> String {
        switch style {
        case .classic: localize("capture.arrow.classic")
        case .filled: localize("capture.arrow.filled")
        case .curved: localize("capture.arrow.curved")
        case .doubleHeaded: localize("capture.arrow.double")
        }
    }

    private func swatchMaterial(for hex: UInt32) -> JadeMaterial {
        switch hex {
        case 0x67D0B1: .imperialEmerald
        case 0xD94F3D: .cinnabarRed
        case 0xE6A23C: .amberHoney
        default: .muttonFatWhite
        }
    }

    private func colorLabel(for hex: UInt32) -> String {
        switch hex {
        case 0x67D0B1: localize("gallery.asset.color.jade")
        case 0xD94F3D: localize("gallery.asset.color.red")
        case 0xE6A23C: localize("gallery.asset.color.amber")
        default: localize("gallery.asset.color.white")
        }
    }
}

/// Floating Liquid Celadon self-timer countdown HUD (`CAP-P1-02`), strictly driven by cancellable `Task.sleep`.
@MainActor
@Observable
final class CaptureCountdownModel {
    var remainingSeconds: Int
    init(remainingSeconds: Int) {
        self.remainingSeconds = remainingSeconds
    }
}

final class CaptureCountdownPanel: NSPanel {
    static let surfaceSize = CGSize(width: 164, height: 144)

    override var canBecomeKey: Bool { true }

    init(
        model: CaptureCountdownModel,
        localize: @escaping (String) -> String,
        onCancel: @escaping @MainActor () -> Void
    ) {
        let size = Self.surfaceSize
        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        title = localize("shortcut.action.captureDelayed")

        contentView = CaptureInlineFirstMouseHostingView(
            rootView: CaptureCountdownView(model: model, localize: localize, onCancel: onCancel)
        )
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let f = screen.visibleFrame
            setFrame(
                CGRect(x: f.midX - size.width * 0.5, y: f.midY - size.height * 0.5, width: size.width, height: size.height),
                display: true
            )
        }
    }
}

private struct CaptureCountdownView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    let model: CaptureCountdownModel
    let localize: (String) -> String
    let onCancel: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text("\(model.remainingSeconds)")
                .font(.system(size: 54, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(JadePalette.ink)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: model.remainingSeconds)
                .accessibilityLabel(localize("shortcut.action.captureDelayed"))
                .accessibilityValue("\(model.remainingSeconds)")
                .accessibilityIdentifier("capture.countdown.remaining")
            JadePill(
                localize("component.action.cancel"),
                icon: .xmark,
                emphasis: .soft,
                height: 28,
                horizontalPadding: 12,
                action: onCancel
            )
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("capture.countdown.cancel")
        }
        .frame(width: CaptureCountdownPanel.surfaceSize.width, height: CaptureCountdownPanel.surfaceSize.height)
        .nativeJadeGlass(
            in: RoundedRectangle(cornerRadius: 26, style: .continuous),
            tint: colorScheme == .dark ? .black.opacity(0.45) : JadePalette.milky.opacity(0.48),
            variant: .clear
        )
    }
}
