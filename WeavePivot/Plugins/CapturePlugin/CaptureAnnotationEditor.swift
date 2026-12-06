import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI


/// Lightweight floating non-destructive annotation studio window (`CAP-02`, `CAP-P0-03`, `CAP-P1-04`, `CAP-P1-05`).
final class CaptureAnnotationWindow: NSPanel, NSWindowDelegate {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    private var onCancelHandler: (@MainActor () -> Void)?
    private var completedExplicitly = false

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
        let size = CGSize(width: 880, height: 600)
        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        self.onCancelHandler = onCancel
        title = localize("capture.annotate.title")
        isFloatingPanel = true
        level = .floating
        isReleasedWhenClosed = false
        minSize = NSSize(width: 680, height: 460)
        delegate = self
        center()

        contentView = NSHostingView(
            rootView: CaptureAnnotationStudioView(
                baseOutput: baseOutput,
                initialDocument: initialDocument,
                localize: localize,
                onCommitProject: { [weak self] updated, doc in
                    self?.completedExplicitly = true
                    onCommitProject(updated, doc)
                },
                onCancel: { [weak self] in
                    self?.completedExplicitly = true
                    onCancel()
                }
            )
        )
    }

    func suppressCancelOnClose() {
        completedExplicitly = true
    }

    func windowWillClose(_ notification: Notification) {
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
    let onCancel: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var document: CaptureAnnotationDocument
    @State private var activeTool: CaptureAnnotationTool? = .arrow
    @State private var selectedItemID: UUID?
    @State private var activeColorHex: UInt32 = 0xD94F3D
    @State private var activeLineWidthScale: CGFloat = 1.0
    @State private var activeArrowStyle: CaptureArrowStyle = .classic
    @State private var activeFillStyle: CaptureShapeFillStyle = .stroke
    @State private var activeHandDrawn = false
    @State private var foldCutAxis: CaptureFoldAxis? = nil
    @State private var cropSession = CaptureCropSessionState()
    @State private var textAnnotationInput: String = ""

    private let palette: [UInt32] = [0x67D0B1, 0xD94F3D, 0xE6A23C, 0xFFFFFF]

    init(
        baseOutput: CaptureOutput,
        initialDocument: CaptureAnnotationDocument,
        localize: @escaping (String) -> String,
        onCommitProject: @escaping @MainActor (CaptureOutput, CaptureAnnotationDocument) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.baseOutput = baseOutput
        self.localize = localize
        self.onCommitProject = onCommitProject
        self.onCancel = onCancel
        _document = State(initialValue: initialDocument)
    }

    private var selectedItem: CaptureAnnotationItem? {
        selectedItemID.flatMap { document.item(for: $0) }
    }

    private var activeCropPixelSummary: String {
        let size = document.transform.transformedPixelSize(
            width: baseOutput.cgImage.width,
            height: baseOutput.cgImage.height
        )
        let pxRect = CaptureCropGeometry.pixelRect(
            for: cropSession.draftRect,
            inImageWidth: size.width,
            height: size.height
        )
        return "\(Int(pxRect.width.rounded())) × \(Int(pxRect.height.rounded())) px"
    }

    var body: some View {
        VStack(spacing: JadeSpacing.sm) {
            toolbar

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
                defaultText: textAnnotationInput,
                zoomScale: 1.0,
                foldCutAxis: foldCutAxis,
                isCropping: cropSession.isActive,
                cropDraftRect: $cropSession.draftRect,
                localize: localize
            )
            .jadeSurface(.inset, radius: 14)

            if cropSession.isActive {
                HStack(spacing: 8) {
                    Text(activeCropPixelSummary)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(JadePalette.ink)

                    JadeDivider(orientation: .vertical)
                        .frame(width: 1, height: 16)

                    JadeIconButton(
                        icon: .resetTransform,
                        title: localize("capture.crop.reset"),
                        size: 26,
                        standAlone: false
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                            cropSession.resetDraft()
                        }
                    }
                    .jadeHoverTrigger()
                    .disabled(!cropSession.canApply)

                    Spacer()

                    JadePill(
                        localize("component.action.cancel"),
                        height: 26,
                        horizontalPadding: 10
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                            cropSession.cancel()
                        }
                    }
                    .jadeTooltip(localize("capture.crop.cancel"), shortcut: "Esc")
                    .keyboardShortcut(.cancelAction)

                    JadePill(
                        localize("capture.crop.apply"),
                        icon: .check,
                        emphasis: .prominent,
                        height: 26,
                        horizontalPadding: 11
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                            if cropSession.confirm(applyingTo: &document) {
                                if let id = selectedItemID, document.item(for: id) == nil {
                                    selectedItemID = nil
                                }
                            }
                        }
                    }
                    .jadeHoverTrigger()
                    .jadeTooltip(localize("capture.crop.apply"), icon: .check, shortcut: "↩")
                    .disabled(!cropSession.canApply)
                    .keyboardShortcut(.return, modifiers: [])
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .jadeSurface(.inset, radius: 13)
            }

            HStack(spacing: 8) {
                JadeButton(localize("component.action.cancel"), variant: .secondary, action: onCancel)
                if let selectedID = selectedItemID, !cropSession.isActive {
                    JadeButton(localize("capture.annotate.deleteSelected"), variant: .quiet) {
                        if document.removeItem(id: selectedID) { selectedItemID = nil }
                    }
                    .keyboardShortcut(.delete, modifiers: [])
                }

                Spacer()

                JadeIconGroup {
                    JadeIconButton(
                        icon: .crop,
                        title: localize("capture.transform.crop"),
                        selected: cropSession.isActive,
                        size: 29,
                        standAlone: false
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                            if cropSession.isActive {
                                cropSession.cancel()
                            } else {
                                foldCutAxis = nil
                                activeTool = nil
                                selectedItemID = nil
                                cropSession.begin()
                            }
                        }
                    }
                    .jadeHoverTrigger()
                    JadeIconButton(icon: .rotateClockwise, title: localize("capture.transform.rotate90"), size: 29, standAlone: false) {
                        cropSession.cancel()
                        document.rotateClockwise90()
                    }
                    JadeIconButton(icon: .foldCutHorizontal, title: localize("capture.transform.foldHorizontal"), selected: foldCutAxis == .horizontal, size: 29, standAlone: false) {
                        cropSession.cancel()
                        foldCutAxis = (foldCutAxis == .horizontal) ? nil : .horizontal
                        if foldCutAxis != nil { activeTool = nil }
                    }
                    JadeIconButton(icon: .foldCutVertical, title: localize("capture.transform.foldVertical"), selected: foldCutAxis == .vertical, size: 29, standAlone: false) {
                        cropSession.cancel()
                        foldCutAxis = (foldCutAxis == .vertical) ? nil : .vertical
                        if foldCutAxis != nil { activeTool = nil }
                    }
                }

                JadeButton(localize("component.action.confirm"), jadeIcon: .checkCircle, variant: .primary) {
                    if cropSession.canApply {
                        _ = cropSession.confirm(applyingTo: &document)
                    } else {
                        cropSession.cancel()
                    }
                    let finalCG = document.render(onto: baseOutput.cgImage) ?? baseOutput.cgImage
                    let updatedRegion = CaptureRegion(
                        displayID: baseOutput.region.displayID,
                        globalPointsRect: baseOutput.region.globalPointsRect,
                        displayLocalSourceRect: baseOutput.region.displayLocalSourceRect,
                        pixelWidth: finalCG.width,
                        pixelHeight: finalCG.height,
                        backingScaleFactor: baseOutput.region.backingScaleFactor
                    )
                    if let encoded = try? SystemScreenCaptureBroker.encodeImage(from: finalCG, format: baseOutput.format) {
                        let updated = CaptureOutput(
                            region: updatedRegion,
                            pngData: encoded,
                            cgImage: finalCG,
                            format: baseOutput.format,
                            sourceBundleID: baseOutput.sourceBundleID
                        )
                        onCommitProject(updated, document)
                    } else {
                        onCommitProject(baseOutput, document)
                    }
                }
            }
        }
        .padding(JadeSpacing.md)
        .background(JadePalette.pearl)
        .onChange(of: selectedItemID) { _, newID in
            guard let id = newID, let item = document.item(for: id) else { return }
            activeColorHex = item.strokeHex
            activeLineWidthScale = item.lineWidthScale
            activeArrowStyle = item.arrowStyle
            activeFillStyle = item.fillStyle
            if item.tool == .text { textAnnotationInput = item.text }
        }
        .onChange(of: textAnnotationInput) { _, newText in
            guard let id = selectedItemID,
                  let item = document.item(for: id),
                  item.tool == .text,
                  item.text != newText else { return }
            _ = document.updateItem(id: id) { $0.text = newText }
        }
    }

    private var toolbar: some View {
        let toolItems: [(CaptureAnnotationTool?, JadeIconName, String)] = [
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

        return HStack(spacing: 8) {
            JadeIconGroup {
                ForEach(toolItems.indices, id: \.self) { idx in
                    let entry = toolItems[idx]
                    JadeIconButton(
                        icon: entry.1,
                        title: entry.2,
                        selected: !cropSession.isActive && foldCutAxis == nil && activeTool == entry.0,
                        size: 30,
                        standAlone: false
                    ) {
                        cropSession.cancel()
                        foldCutAxis = nil
                        activeTool = entry.0
                    }
                }
            }

            if activeTool == .text || selectedItem?.tool == .text {
                JadeTextField(
                    placeholder: localize("capture.annotate.textPlaceholder"),
                    text: $textAnnotationInput,
                    height: 30,
                    radius: 10
                )
                .frame(width: 132)
            }

            HStack(spacing: 4) {
                ForEach(palette, id: \.self) { hex in
                    let isSelected = activeColorHex == hex
                    Button {
                        activeColorHex = hex
                        if let id = selectedItemID {
                            _ = document.updateItem(id: id) { $0.strokeHex = hex }
                        }
                    } label: {
                        ZStack {
                            JadeStoneSurface(
                                shape: Circle(),
                                material: annotationSwatchMaterial(for: hex),
                                elevation: isSelected ? 1.05 : 0.72
                            )
                            .frame(width: 20, height: 20)
                            if isSelected {
                                Circle().strokeBorder(JadePalette.deep, lineWidth: 1.8).frame(width: 26, height: 26)
                            }
                        }
                        .frame(width: 28, height: 28)
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.94))
                    .jadeTooltip(annotationColorLabel(for: hex))
                    .accessibilityLabel(annotationColorLabel(for: hex))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            Spacer(minLength: 4)

            JadeIconGroup {
                JadeIconButton(icon: .undo, title: localize("gallery.asset.annotation.undo"), size: 29, standAlone: false, shortcut: "⌘Z") {
                    _ = document.undo()
                    if let selectedID = selectedItemID, document.item(for: selectedID) == nil { selectedItemID = nil }
                }
                .disabled(!document.canUndo)
                .keyboardShortcut("z", modifiers: .command)

                JadeIconButton(icon: .redo, title: localize("gallery.asset.annotation.redo"), size: 29, standAlone: false, shortcut: "⇧⌘Z") {
                    _ = document.redo()
                }
                .disabled(!document.canRedo)
                .keyboardShortcut("z", modifiers: [.shift, .command])
            }
        }
    }

    private func annotationSwatchMaterial(for hex: UInt32) -> JadeMaterial {
        switch hex {
        case 0x67D0B1: .imperialEmerald
        case 0xD94F3D: .cinnabarRed
        case 0xE6A23C: .amberHoney
        default: .muttonFatWhite
        }
    }

    private func annotationColorLabel(for hex: UInt32) -> String {
        switch hex {
        case 0x67D0B1: localize("gallery.asset.color.jade")
        case 0xD94F3D: localize("gallery.asset.color.red")
        case 0xE6A23C: localize("gallery.asset.color.amber")
        default: localize("gallery.asset.color.white")
        }
    }
}
