import CoreGraphics
import SwiftUI
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif

public struct CaptureStudioTopBar<Zoom: View, Transforms: View, Export: View>: View {
    public var showsTransforms = true
    @ViewBuilder public let zoom: () -> Zoom
    @ViewBuilder public let transforms: () -> Transforms
    @ViewBuilder public let export: () -> Export

    public init(
        showsTransforms: Bool = true,
        @ViewBuilder zoom: @escaping () -> Zoom,
        @ViewBuilder transforms: @escaping () -> Transforms,
        @ViewBuilder export: @escaping () -> Export
    ) {
        self.showsTransforms = showsTransforms
        self.zoom = zoom
        self.transforms = transforms
        self.export = export
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                zoom()
                Spacer(minLength: 6)
                if showsTransforms {
                    transforms()
                }
                Spacer(minLength: 6)
                export()
            }

            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    zoom()
                    Spacer(minLength: 4)
                    export()
                }
                if showsTransforms {
                    ScrollView(.horizontal, showsIndicators: false) {
                        transforms()
                    }
                }
            }
        }
    }
}

public struct CaptureStudioAnnotationDock<Style: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let activeTool: CaptureAnnotationTool?
    public let selectsTool: Bool
    public let localize: (String) -> String
    public let onSelectTool: (CaptureAnnotationTool?) -> Void
    @ViewBuilder public let style: () -> Style

    public init(
        activeTool: CaptureAnnotationTool?,
        selectsTool: Bool,
        localize: @escaping (String) -> String,
        onSelectTool: @escaping (CaptureAnnotationTool?) -> Void,
        @ViewBuilder style: @escaping () -> Style
    ) {
        self.activeTool = activeTool
        self.selectsTool = selectsTool
        self.localize = localize
        self.onSelectTool = onSelectTool
        self.style = style
    }

    private var annotationTools: [(tool: CaptureAnnotationTool?, icon: JadeIconName, titleKey: String)] {
        [
            (nil, .cursor, "capture.tool.select"),
            (.rectangle, CaptureAnnotationTool.rectangle.jadeIcon, "capture.tool.rectangle"),
            (.ellipse, CaptureAnnotationTool.ellipse.jadeIcon, "capture.tool.ellipse"),
            (.arrow, CaptureAnnotationTool.arrow.jadeIcon, "capture.tool.arrow"),
            (.line, CaptureAnnotationTool.line.jadeIcon, "capture.tool.line"),
            (.brush, CaptureAnnotationTool.brush.jadeIcon, "capture.tool.brush"),
            (.highlighter, CaptureAnnotationTool.highlighter.jadeIcon, "capture.tool.highlighter"),
            (.stepCounter, CaptureAnnotationTool.stepCounter.jadeIcon, "capture.tool.stepCounter"),
            (.mosaic, CaptureAnnotationTool.mosaic.jadeIcon, "capture.tool.mosaic"),
            (.blur, CaptureAnnotationTool.blur.jadeIcon, "capture.tool.blur"),
            (.solidRedact, CaptureAnnotationTool.solidRedact.jadeIcon, "capture.tool.solidRedact"),
            (.seamlessErase, CaptureAnnotationTool.seamlessErase.jadeIcon, "capture.tool.seamlessErase"),
            (.spotlight, CaptureAnnotationTool.spotlight.jadeIcon, "capture.tool.spotlight"),
            (.magnifier, CaptureAnnotationTool.magnifier.jadeIcon, "capture.tool.magnifier"),
            (.text, CaptureAnnotationTool.text.jadeIcon, "capture.tool.text")
        ]
    }

    public var body: some View {
        // 15 tools × 30 pt + 14 × 3 pt gaps + 14 pt horizontal padding = 506 pt.
        // Using a single bounded ScrollView eliminates ViewThatFits double-instantiation
        // while staying centered and non-scrolling whenever the canvas is >= 506 pt wide.
        let toolRow = HStack(spacing: 3) {
            ForEach(annotationTools.indices, id: \.self) { index in
                let entry = annotationTools[index]
                JadeIconButton(
                    icon: entry.icon,
                    title: localize(entry.titleKey),
                    selected: selectsTool && activeTool == entry.tool,
                    size: 30,
                    standAlone: false
                ) {
                    onSelectTool(entry.tool)
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .jadeSurface(.inset, radius: 15)

        return VStack(spacing: 6) {
            style()

            ScrollView(.horizontal, showsIndicators: false) {
                toolRow
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: 506)
        }
        .frame(maxWidth: .infinity)
    }
}

public struct CaptureStudioStyleStrip: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding public var workingDocument: CaptureAnnotationDocument
    @Binding public var cropSession: CaptureCropSessionState
    public let selectedAnnotationID: UUID?
    public let activeTool: CaptureAnnotationTool?
    @Binding public var activeColorHex: UInt32
    @Binding public var activeLineWidthScale: CGFloat
    @Binding public var activeArrowStyle: CaptureArrowStyle
    @Binding public var activeFillStyle: CaptureShapeFillStyle
    @Binding public var activeHandDrawn: Bool
    @Binding public var activeRedactBrushShape: CaptureRedactBrushShape
    public let baseImage: CGImage?
    public let localize: (String) -> String
    public let deleteSelectedAnnotation: () -> Void

    private let palette: [UInt32] = [0xD94F3D, 0x67D0B1, 0xE6A23C, 0xFFFFFF]

    public init(
        workingDocument: Binding<CaptureAnnotationDocument>,
        cropSession: Binding<CaptureCropSessionState>,
        selectedAnnotationID: UUID?,
        activeTool: CaptureAnnotationTool?,
        activeColorHex: Binding<UInt32>,
        activeLineWidthScale: Binding<CGFloat>,
        activeArrowStyle: Binding<CaptureArrowStyle>,
        activeFillStyle: Binding<CaptureShapeFillStyle>,
        activeHandDrawn: Binding<Bool>,
        activeRedactBrushShape: Binding<CaptureRedactBrushShape>,
        baseImage: CGImage?,
        localize: @escaping (String) -> String,
        deleteSelectedAnnotation: @escaping () -> Void
    ) {
        self._workingDocument = workingDocument
        self._cropSession = cropSession
        self.selectedAnnotationID = selectedAnnotationID
        self.activeTool = activeTool
        self._activeColorHex = activeColorHex
        self._activeLineWidthScale = activeLineWidthScale
        self._activeArrowStyle = activeArrowStyle
        self._activeFillStyle = activeFillStyle
        self._activeHandDrawn = activeHandDrawn
        self._activeRedactBrushShape = activeRedactBrushShape
        self.baseImage = baseImage
        self.localize = localize
        self.deleteSelectedAnnotation = deleteSelectedAnnotation
    }

    private var selectedAnnotation: CaptureAnnotationItem? {
        selectedAnnotationID.flatMap { workingDocument.item(for: $0) }
    }

    public var body: some View {
        let effectiveTool = activeTool ?? selectedAnnotation?.tool
        let isRedactionTool = effectiveTool == .mosaic || effectiveTool == .blur
        let isCircularBrushPicker = isRedactionTool || effectiveTool == .seamlessErase

        let content = HStack(spacing: 10) {
            if cropSession.isActive {
                if let baseImage {
                    let previewSize = workingDocument.transform.transformedPixelSize(
                        width: baseImage.width,
                        height: baseImage.height
                    )
                    let px = CaptureCropGeometry.pixelRect(
                        for: cropSession.draftRect,
                        inImageWidth: previewSize.width,
                        height: previewSize.height
                    )
                    Text("\(Int(px.width)) × \(Int(px.height)) px")
                        .font(JadeTypography.caption.monospacedDigit())
                        .foregroundStyle(JadePalette.ink)
                }

                JadePill(
                    localize("capture.crop.reset"),
                    emphasis: .soft,
                    height: 24,
                    horizontalPadding: 9
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        cropSession.resetDraft()
                    }
                }
                .jadeTooltip(localize("capture.crop.reset"))

                JadePill(
                    localize("capture.crop.cancel"),
                    emphasis: .regular,
                    height: 24,
                    horizontalPadding: 9
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        cropSession.cancel()
                    }
                }
                .jadeTooltip(localize("capture.crop.cancel"), shortcut: "Esc")
                .keyboardShortcut(.cancelAction)

                JadePill(
                    localize("capture.crop.apply"),
                    icon: .check,
                    emphasis: .prominent,
                    height: 24,
                    horizontalPadding: 10
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        _ = cropSession.confirm(applyingTo: &workingDocument)
                    }
                }
                .jadeHoverTrigger()
                .jadeTooltip(localize("capture.crop.apply"), shortcut: "↩")
                .keyboardShortcut(.return, modifiers: [])
                .disabled(!cropSession.canApply)
                .opacity(cropSession.canApply ? 1.0 : 0.45)
            } else {
            if !isCircularBrushPicker {
                HStack(spacing: 5) {
                    ForEach(palette, id: \.self) { hex in
                        let isSelected = activeColorHex == hex
                        Button {
                            activeColorHex = hex
                            if let id = selectedAnnotationID {
                                _ = workingDocument.updateItem(id: id) { $0.strokeHex = hex }
                            }
                        } label: {
                            ZStack {
                                JadeStoneSurface(
                                    shape: Circle(),
                                    material: swatchMaterial(for: hex),
                                    elevation: isSelected ? 1.05 : 0.72
                                )
                                .frame(width: 17, height: 17)
                                if isSelected {
                                    Circle()
                                        .strokeBorder(JadePalette.deep, lineWidth: 1.7)
                                        .frame(width: 22, height: 22)
                                }
                            }
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.94))
                        .jadeTooltip(swatchLabel(for: hex))
                        .accessibilityLabel(swatchLabel(for: hex))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }

            HStack(spacing: 4) {
                ForEach([CGFloat(0.65), 1.0, 1.55, 2.25], id: \.self) { w in
                    let selected = abs(activeLineWidthScale - w) < 0.2
                    let dotSize = isCircularBrushPicker
                        ? min(19.0, 6.0 + w * 5.6)
                        : min(15.5, 4.2 + w * 4.2)
                    Button {
                        activeLineWidthScale = w
                        if let id = selectedAnnotationID {
                            _ = workingDocument.updateItem(id: id) { $0.lineWidthScale = w }
                        }
                    } label: {
                        if isCircularBrushPicker {
                            ZStack {
                                Circle()
                                    .fill(selected ? JadePalette.gemMid.opacity(0.26) : JadePalette.secondaryInk.opacity(0.08))
                                Circle()
                                    .strokeBorder(selected ? JadePalette.gemMid : JadePalette.secondaryInk.opacity(0.70), lineWidth: selected ? 2.0 : 1.4)
                            }
                            .frame(width: dotSize, height: dotSize)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                        } else {
                            Circle()
                                .fill(selected ? JadePalette.gemMid : JadePalette.secondaryInk.opacity(0.58))
                                .frame(width: dotSize, height: dotSize)
                                .frame(width: 24, height: 26)
                                .contentShape(Rectangle())
                        }
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.94))
                    .jadeTooltip("\(Int(w * 100))%")
                    .accessibilityLabel("\(Int(w * 100))%")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            if isRedactionTool {
                HStack(spacing: 4) {
                    JadePill(
                        localize("capture.redact.shape.brush"),
                        selected: activeRedactBrushShape == .brush,
                        height: 24,
                        horizontalPadding: 9
                    ) {
                        activeRedactBrushShape = .brush
                    }
                    JadePill(
                        localize("capture.redact.shape.rect"),
                        selected: activeRedactBrushShape == .rectangle,
                        height: 24,
                        horizontalPadding: 9
                    ) {
                        activeRedactBrushShape = .rectangle
                    }
                }
            } else if effectiveTool == .arrow {
                JadePill(
                    arrowStyleTitle(activeArrowStyle),
                    icon: .arrowDiagonal,
                    emphasis: .soft,
                    height: 24,
                    horizontalPadding: 9
                ) {
                    let all = CaptureArrowStyle.allCases
                    let next = all[((all.firstIndex(of: activeArrowStyle) ?? 0) + 1) % all.count]
                    activeArrowStyle = next
                    if let id = selectedAnnotationID {
                        _ = workingDocument.updateItem(id: id) { $0.arrowStyle = next }
                    }
                }
            } else if effectiveTool == .rectangle || effectiveTool == .ellipse {
                HStack(spacing: 4) {
                    JadePill(
                        localize(activeFillStyle == .filled ? "capture.style.filled" : "capture.style.stroke"),
                        icon: effectiveTool == .ellipse ? .ovalShape : .rectShape,
                        selected: activeFillStyle == .filled,
                        height: 24,
                        horizontalPadding: 9
                    ) {
                        activeFillStyle = activeFillStyle == .filled ? .stroke : .filled
                        if let id = selectedAnnotationID {
                            _ = workingDocument.updateItem(id: id) { $0.fillStyle = activeFillStyle }
                        }
                    }
                    JadePill(
                        localize("capture.style.handDrawn"),
                        selected: activeHandDrawn,
                        height: 24,
                        horizontalPadding: 9
                    ) {
                        activeHandDrawn.toggle()
                        if let id = selectedAnnotationID {
                            _ = workingDocument.updateItem(id: id) { $0.isHandDrawn = activeHandDrawn }
                        }
                    }
                }
            } else if effectiveTool == .text {
                JadePill(
                    localize("capture.text.backdrop"),
                    icon: .text,
                    selected: activeFillStyle == .filled,
                    height: 24,
                    horizontalPadding: 9
                ) {
                    activeFillStyle = activeFillStyle == .filled ? .stroke : .filled
                    if let id = selectedAnnotationID {
                        _ = workingDocument.updateItem(id: id) { $0.fillStyle = activeFillStyle }
                    }
                }
            }

            if selectedAnnotationID != nil {
                JadeIconButton(
                    icon: .trash,
                    title: localize("capture.annotate.deleteSelected"),
                    size: 24,
                    standAlone: false
                ) {
                    deleteSelectedAnnotation()
                }
                .keyboardShortcut(.delete, modifiers: [])
            }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .jadeSurface(.inset, radius: 13)

        return ViewThatFits(in: .horizontal) {
            content
            ScrollView(.horizontal, showsIndicators: false) {
                content
            }
        }
    }

    private func arrowStyleTitle(_ style: CaptureArrowStyle) -> String {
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

    private func swatchLabel(for hex: UInt32) -> String {
        switch hex {
        case 0x67D0B1: localize("gallery.asset.color.jade")
        case 0xD94F3D: localize("gallery.asset.color.red")
        case 0xE6A23C: localize("gallery.asset.color.amber")
        default: localize("gallery.asset.color.white")
        }
    }
}
