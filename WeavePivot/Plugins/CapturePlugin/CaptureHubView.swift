import AppKit
import ImageIO
import SwiftUI
import Translation
import UniformTypeIdentifiers

/// Precision developer/designer inspection modes inside the Capture Studio (`CAP-P2-06`).
private enum CapturePrecisionToolMode: Equatable {
    case eyedropper
    case pixelRuler
}

/// Captures studio and history hub using the unified 3-column Jade layout (`leading recent captures rail / center studio canvas + bottom horizontal annotation dock / trailing inspector`).
/// Supports full-resolution non-destructive vector annotation editing, smart offline redaction (`CAP-P2-01`),
/// Song-Porcelain gallery framing (`CAP-P2-02`), scrolling capture (`CAP-P2-03`), Pin 2.0 recovery (`CAP-P2-04`),
/// offline Vision intelligence/translation/cutout (`CAP-P2-05`), and OKLCH/WCAG/APCA/pixel ruler instruments (`CAP-P2-06`).
public struct CaptureHubView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let deskStore: any CaptureDeskBacking
    let permissionState: PermissionState
    let searchQuery: String
    let localize: (String) -> String
    let onStartCapture: @MainActor () -> Void
    let onStartScrollingCapture: @MainActor () -> Void
    let onStartQuickRecording: @MainActor (CaptureRecordingOptions) -> Void
    let onReopenLastPin: @MainActor () -> Void
    let onOpenPermissionSettings: @MainActor () -> Void
    let onPinAsset: @MainActor (WeaveAsset) -> Void
    let onPinDiffComparison: (@MainActor (CGImage, CGImage) -> Void)?
    let onExportDiffGIF: (@MainActor (CGImage, CGImage, CaptureDiffGIFStyle) async -> WeaveAsset?)?
    let lastRecordingResult: CaptureRecordingResult?
    let onTrimLastRecording: (@MainActor (CaptureRecordingTrimRange) async -> WeaveAsset?)?
    let requestedSelectionID: UUID?
    let onClearRequestedSelection: @MainActor () -> Void
    let onExtractText: @MainActor (WeaveAsset) -> Void
    let onSmartRedactScan: (@MainActor (CGImage) async -> [CaptureRedactionCandidate])?
    let onAnalyzeVision: (@MainActor (CGImage) async -> CaptureVisionAnalysisResult)?
    let onForegroundCutout: (@MainActor (CGImage, String?) async -> WeaveAsset?)?
    let onLoadProject: (@MainActor (WeaveAsset) async -> CaptureLoadedProject?)?
    let onSaveProject: (@MainActor (WeaveAsset, CGImage, CaptureAnnotationDocument) async -> WeaveAsset?)?
    let onRevertProject: (@MainActor (WeaveAsset) async -> WeaveAsset?)?
    let onExportProject: (@MainActor (WeaveAsset, CGImage, CaptureAnnotationDocument) -> Bool)?
    let onCollectToDesk: (@MainActor (WeaveAsset) async -> WeaveAsset?)?
    let onSendToFlow: (@MainActor (WeaveAsset) -> Void)?
    let matchingFlowsForAsset: (@MainActor (WeaveAsset) -> [FlowQuickRunDescriptor])?
    let onRunFlowForAsset: (@MainActor (UUID, WeaveAsset) -> Void)?

    @State private var activeTool: CaptureAnnotationTool? = nil
    @State private var selectedCaptureID: UUID?
    @State private var zoomPercent = 100
    @State private var copiedAssetID: UUID?
    @State private var pendingRemovalIDs: Set<UUID>?

    // Non-destructive live editing state (`CAP-P0-04`, `CAP-P1-04`, `CAP-P1-05`)
    @State private var loadedProject: CaptureLoadedProject?
    @State private var workingDocument = CaptureAnnotationDocument()
    @State private var savedDocument = CaptureAnnotationDocument()
    @State private var selectedAnnotationID: UUID?
    @State private var activeColorHex: UInt32 = 0xD94F3D
    @State private var activeLineWidthScale: CGFloat = 1.0
    @State private var activeArrowStyle: CaptureArrowStyle = .classic
    @State private var activeFillStyle: CaptureShapeFillStyle = .stroke
    @State private var activeHandDrawn = false
    @State private var activeRedactBrushShape: CaptureRedactBrushShape = .brush
    @State private var foldCutAxis: CaptureFoldAxis? = nil
    @State private var cropSession = CaptureCropSessionState()
    @State private var textAnnotationInput: String = ""
    @State private var isLoadingProject = false
    @State private var isSavingProject = false
    @State private var loadGeneration: UInt64 = 0

    // Phase 2 Studio State (`CAP-P2-01..06`)
    @State private var redactSectionExpanded = false
    @State private var frameSectionExpanded = false
    @State private var intelligenceSectionExpanded = false
    @State private var isScanningRedact = false
    @State private var redactCandidates: [CaptureRedactionCandidate] = []
    @State private var selectedRedactStyle: CaptureRedactionStyle = .secureMosaic
    @State private var frameDraftConfig = CaptureGalleryFrameConfig(isEnabled: false)
    @State private var previewFramedOutput = false
    @State private var isAnalyzingVision = false
    @State private var isExtractingForeground = false
    @State private var isTranslatingOffline = false
    @State private var visionResult: CaptureVisionAnalysisResult?
    @State private var offlineTranslationOutcome: CaptureOfflineTranslationOutcome?
    @State private var showingTranslationSheet = false
    @State private var translationSourceText = ""
    @State private var precisionMode: CapturePrecisionToolMode? = nil
    @State private var sampledForeground: WeaveRGBA?
    @State private var sampledBackground: WeaveRGBA?
    @State private var activeRulerMeasurement: CapturePixelRulerMeasurement?

    // Phase 3 Studio State (`CAP-P3-01`, `CAP-P3-02`, `CAP-P3-04`)
    @State private var composeRecordSectionExpanded = false
    @State private var recordingFormatDraft: CaptureRecordingFormat = .mp4
    @State private var recordingAudioDraft = false
    @State private var trimStartFraction: Double = 0.0
    @State private var trimEndFraction: Double = 1.0
    @State private var isExportingDiffGIF = false
    @State private var isTrimmingRecording = false

    private let palette: [UInt32] = [0xD94F3D, 0x67D0B1, 0xE6A23C, 0xFFFFFF]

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

    private var filteredCaptures: [WeaveAsset] {
        CaptureHistorySearchFilter.filter(
            deskStore.captureItems,
            query: searchQuery,
            mistEnabled: deskStore.mistEnabled,
            sourceAppNameProvider: { bundleID in
                SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: bundleID).displayName
            }
        )
    }

    private var selectedCapture: WeaveAsset? {
        filteredCaptures.first { $0.id == selectedCaptureID }
            ?? deskStore.captureItems.first { $0.id == selectedCaptureID }
            ?? filteredCaptures.first
            ?? deskStore.captureItems.first
    }

    private var hasUnsavedChanges: Bool {
        loadedProject != nil && workingDocument != savedDocument
    }

    private var hasAnyEdits: Bool {
        (loadedProject?.hasSavedEdits == true) || !workingDocument.isEmpty
    }

    private var selectedAnnotation: CaptureAnnotationItem? {
        selectedAnnotationID.flatMap { workingDocument.item(for: $0) }
    }

    public init(
        deskStore: any CaptureDeskBacking,
        permissionState: PermissionState,
        searchQuery: String = "",
        localize: @escaping (String) -> String,
        onStartCapture: @escaping @MainActor () -> Void,
        onStartScrollingCapture: @escaping @MainActor () -> Void = {},
        onStartQuickRecording: @escaping @MainActor (CaptureRecordingOptions) -> Void = { _ in },
        onReopenLastPin: @escaping @MainActor () -> Void = {},
        onOpenPermissionSettings: @escaping @MainActor () -> Void = {},
        onPinAsset: @escaping @MainActor (WeaveAsset) -> Void = { _ in },
        onPinDiffComparison: (@MainActor (CGImage, CGImage) -> Void)? = nil,
        onExportDiffGIF: (@MainActor (CGImage, CGImage, CaptureDiffGIFStyle) async -> WeaveAsset?)? = nil,
        lastRecordingResult: CaptureRecordingResult? = nil,
        onTrimLastRecording: (@MainActor (CaptureRecordingTrimRange) async -> WeaveAsset?)? = nil,
        requestedSelectionID: UUID? = nil,
        onClearRequestedSelection: @escaping @MainActor () -> Void = {},
        onExtractText: @escaping @MainActor (WeaveAsset) -> Void = { _ in },
        onSmartRedactScan: (@MainActor (CGImage) async -> [CaptureRedactionCandidate])? = nil,
        onAnalyzeVision: (@MainActor (CGImage) async -> CaptureVisionAnalysisResult)? = nil,
        onForegroundCutout: (@MainActor (CGImage, String?) async -> WeaveAsset?)? = nil,
        onLoadProject: (@MainActor (WeaveAsset) async -> CaptureLoadedProject?)? = nil,
        onSaveProject: (@MainActor (WeaveAsset, CGImage, CaptureAnnotationDocument) async -> WeaveAsset?)? = nil,
        onRevertProject: (@MainActor (WeaveAsset) async -> WeaveAsset?)? = nil,
        onExportProject: (@MainActor (WeaveAsset, CGImage, CaptureAnnotationDocument) -> Bool)? = nil,
        onCollectToDesk: (@MainActor (WeaveAsset) async -> WeaveAsset?)? = nil,
        onSendToFlow: (@MainActor (WeaveAsset) -> Void)? = nil,
        matchingFlowsForAsset: (@MainActor (WeaveAsset) -> [FlowQuickRunDescriptor])? = nil,
        onRunFlowForAsset: (@MainActor (UUID, WeaveAsset) -> Void)? = nil
    ) {
        self.deskStore = deskStore
        self.permissionState = permissionState
        self.searchQuery = searchQuery
        self.localize = localize
        self.onStartCapture = onStartCapture
        self.onStartScrollingCapture = onStartScrollingCapture
        self.onStartQuickRecording = onStartQuickRecording
        self.onReopenLastPin = onReopenLastPin
        self.onOpenPermissionSettings = onOpenPermissionSettings
        self.onPinAsset = onPinAsset
        self.onPinDiffComparison = onPinDiffComparison
        self.onExportDiffGIF = onExportDiffGIF
        self.lastRecordingResult = lastRecordingResult
        self.onTrimLastRecording = onTrimLastRecording
        self.requestedSelectionID = requestedSelectionID
        self.onClearRequestedSelection = onClearRequestedSelection
        self.onExtractText = onExtractText
        self.onSmartRedactScan = onSmartRedactScan
        self.onAnalyzeVision = onAnalyzeVision
        self.onForegroundCutout = onForegroundCutout
        self.onLoadProject = onLoadProject
        self.onSaveProject = onSaveProject
        self.onRevertProject = onRevertProject
        self.onExportProject = onExportProject
        self.onCollectToDesk = onCollectToDesk
        self.onSendToFlow = onSendToFlow
        self.matchingFlowsForAsset = matchingFlowsForAsset
        self.onRunFlowForAsset = onRunFlowForAsset
    }

    public var body: some View {
        GeometryReader { geometry in
            let leadingWidth = max(184, min(220, geometry.size.width * 0.172))
            let trailingWidth = max(272, min(332, geometry.size.width * JadeLayout.trailingColumnRatio))
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                recentCapturesRail
                    .frame(width: leadingWidth)
                    .frame(maxHeight: .infinity)

                canvasColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                inspectorColumn
                    .frame(width: trailingWidth)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 2)
        }
        .foregroundStyle(JadePalette.ink)
        .onChange(of: selectedCapture?.id, initial: true) { _, id in
            selectedCaptureID = id
            if let asset = selectedCapture {
                deskStore.ensureThumbnail(for: asset)
                loadProjectForAsset(asset)
            } else {
                resetProjectState()
            }
        }
        .onChange(of: selectedAnnotationID) { _, newID in
            guard let id = newID, let item = workingDocument.item(for: id) else { return }
            activeColorHex = item.strokeHex
            activeLineWidthScale = item.lineWidthScale
            activeArrowStyle = item.arrowStyle
            activeFillStyle = item.fillStyle
            activeHandDrawn = item.isHandDrawn
            if item.tool == .text {
                textAnnotationInput = item.text
            }
        }
        .onChange(of: textAnnotationInput) { _, newText in
            guard let id = selectedAnnotationID,
                  let item = workingDocument.item(for: id),
                  item.tool == .text,
                  item.text != newText else { return }
            _ = workingDocument.updateItem(id: id) { $0.text = newText }
        }
        .sheet(
            isPresented: Binding(
                get: { pendingRemovalIDs != nil },
                set: { if !$0 { pendingRemovalIDs = nil } }
            )
        ) {
            ConfirmSheet(
                model: ConfirmSheetModel(
                    title: localize("desk.remove.confirmTitle"),
                    scopeSummary: localize("desk.remove.confirmScope"),
                    externalFilesNotice: localize("component.confirm.externalSafe"),
                    confirmTitle: localize("component.asset.removeReference"),
                    cancelTitle: localize("component.action.cancel")
                ),
                onCancel: { pendingRemovalIDs = nil },
                onConfirm: {
                    let ids = pendingRemovalIDs ?? []
                    pendingRemovalIDs = nil
                    Task { await deskStore.removeCaptures(ids: ids) }
                }
            )
        }
        .translationPresentation(isPresented: $showingTranslationSheet, text: translationSourceText)
        .onChange(of: requestedSelectionID, initial: true) { _, targetID in
            guard let targetID else { return }
            selectedCaptureID = targetID
            onClearRequestedSelection()
        }
        .task {
            await deskStore.reload()
        }
    }

    // MARK: - Leading Recent Captures & Quick Capture Rail

    private var recentCapturesRail: some View {
        VStack(alignment: .leading, spacing: 9) {
            // Fixed capture trigger controls & section header outside ScrollView (`JADE_UI_STANDARD` §2.3)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    JadeIconButton(
                        icon: .capture,
                        title: localize("shortcut.action.captureRegion"),
                        selected: true,
                        size: 34,
                        standAlone: false,
                        shortcut: "⇧⌘6",
                        tooltipPlacement: .bottom,
                        action: onStartCapture
                    )
                    .frame(maxWidth: .infinity)

                    JadeIconButton(
                        icon: .scrollCapture,
                        title: localize("capture.scroll.short"),
                        size: 34,
                        standAlone: false,
                        tooltipPlacement: .bottom,
                        action: onStartScrollingCapture
                    )
                    .frame(maxWidth: .infinity)

                    JadeIconButton(
                        icon: .screenRecord,
                        title: localize("shortcut.action.captureQuickRecord"),
                        size: 34,
                        standAlone: false,
                        tooltipPlacement: .bottom
                    ) {
                        onStartQuickRecording(
                            CaptureRecordingOptions(
                                format: recordingFormatDraft,
                                capturesSystemAudio: recordingAudioDraft
                            )
                        )
                    }
                    .frame(maxWidth: .infinity)

                    JadeIconButton(
                        icon: .pinOnScreen,
                        title: localize("capture.pin.reopenLast"),
                        size: 34,
                        standAlone: false,
                        tooltipPlacement: .bottom,
                        action: onReopenLastPin
                    )
                    .frame(maxWidth: .infinity)
                }
                .padding(4)
                .jadeSurface(.inset, radius: 13)

                JadeDivider(opacity: 0.22)
                    .padding(.vertical, 1)

                HStack(spacing: 6) {
                    Text(localize("capture.filmstrip.title"))
                        .font(JadeTypography.control)
                        .foregroundStyle(JadePalette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    JadeBadge(count: filteredCaptures.count, style: .subtle, compact: true)
                }
                .padding(.horizontal, 2)
            }

            ScrollView(.vertical) {
                if filteredCaptures.isEmpty {
                    let isSearching = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    VStack(spacing: 8) {
                        JadeIcon(name: isSearching ? .search : .image, size: 26, style: .duoJade)
                        Text(localize(isSearching ? "component.results.none" : "capture.empty.title"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                    .padding(.horizontal, 8)
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredCaptures) { asset in
                            let isSelected = selectedCapture?.id == asset.id
                            let sourceInfo = SourceAppMetadataResolver.shared.resolve(
                                bundleID: asset.sourceBundleID,
                                fallbackName: asset.preferredDisplayTitle
                            )
                            CaptureHistoryRailTile(
                                title: asset.preferredDisplayTitle,
                                sourceName: deskStore.mistEnabled ? MistShieldMask.fixedPlaceholder : sourceInfo.displayName,
                                sourceIcon: deskStore.mistEnabled ? nil : sourceInfo.icon,
                                timeLabel: WeaveAssetFormatting.relativeTimeLabel(for: asset.updatedAt, localize: localize),
                                thumbnail: deskStore.thumbnails[asset.id],
                                mistEnabled: deskStore.mistEnabled,
                                isSelected: isSelected
                            ) {
                                withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                                    selectedCaptureID = asset.id
                                }
                            }
                            .task(id: "\(asset.id.uuidString)|\(asset.payloadLocation.ownedBlobID?.uuidString ?? "")") {
                                deskStore.ensureThumbnail(for: asset)
                            }
                            .onDrag { deskStore.dragItemProvider(for: asset) }
                            .jadeContextMenu { captureContextMenuEntries(for: asset) }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(false)
            .clipped()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 9)
        .padding(.top, 11)
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }

    private func arrowStyleTitle(_ style: CaptureArrowStyle) -> String {
        switch style {
        case .classic: localize("capture.arrow.classic")
        case .filled: localize("capture.arrow.filled")
        case .curved: localize("capture.arrow.curved")
        case .doubleHeaded: localize("capture.arrow.double")
        }
    }

    // MARK: - Center Canvas & Bottom Horizontal Annotation Studio (`.infinity`)

    private var showsBottomStyleBar: Bool {
        selectedCapture != nil && !deskStore.mistEnabled && (cropSession.isActive || activeTool != nil || selectedAnnotationID != nil)
    }

    @ViewBuilder
    private var canvasHistoryControls: some View {
        if selectedCapture != nil, !deskStore.mistEnabled {
            JadeIconGroup {
                JadeIconButton(
                    icon: .undo,
                    title: localize("gallery.asset.annotation.undo"),
                    size: 30,
                    standAlone: false,
                    shortcut: "⌘Z"
                ) {
                    _ = workingDocument.undo()
                    if let id = selectedAnnotationID, workingDocument.item(for: id) == nil {
                        selectedAnnotationID = nil
                    }
                }
                .disabled(!workingDocument.canUndo)
                .keyboardShortcut("z", modifiers: .command)

                JadeIconButton(
                    icon: .redo,
                    title: localize("gallery.asset.annotation.redo"),
                    size: 30,
                    standAlone: false,
                    shortcut: "⇧⌘Z"
                ) {
                    _ = workingDocument.redo()
                }
                .disabled(!workingDocument.canRedo)
                .keyboardShortcut("z", modifiers: [.shift, .command])
            }
        }
    }

    private var canvasZoomControls: some View {
        HStack(spacing: 6) {
            canvasHistoryControls

            JadeDropdown(
                label: localize("capture.sidebar.title"),
                value: Binding(
                    get: { "\(zoomPercent)%" },
                    set: { next in
                        let parsed = Int(next.replacingOccurrences(of: "%", with: "")) ?? 100
                        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                            zoomPercent = parsed
                        }
                    }
                ),
                options: ["50%", "75%", "100%", "125%", "150%", "200%"],
                height: 32,
                radius: 16,
                fontSize: 13.5,
                horizontalPadding: 9,
                fixedWidth: 84
            )

            JadeIconButton(icon: .actualSize, title: "100%", size: 32) {
                withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                    zoomPercent = 100
                }
            }

            if let asset = selectedCapture,
               !deskStore.mistEnabled,
               hasUnsavedChanges || hasAnyEdits {
                JadeIconButton(
                    icon: .revertOriginal,
                    title: localize("capture.studio.revertOriginal"),
                    size: 32
                ) {
                    revertToOriginal(for: asset)
                }
                .disabled(isSavingProject)
            }

            if workingDocument.galleryFrame?.isEnabled == true,
               selectedCapture != nil,
               !deskStore.mistEnabled {
                JadeIconButton(
                    icon: .galleryFrame,
                    title: localize(previewFramedOutput ? "capture.frame.editLayers" : "capture.frame.previewFramed"),
                    selected: previewFramedOutput,
                    size: 32
                ) {
                    previewFramedOutput.toggle()
                    if previewFramedOutput {
                        cropSession.cancel()
                        precisionMode = nil
                        foldCutAxis = nil
                    }
                }
            }
        }
    }

    private var canvasTransformAndPrecisionControls: some View {
        HStack(spacing: 2) {
            JadeIconButton(
                icon: .crop,
                title: localize("capture.transform.crop"),
                selected: cropSession.isActive,
                size: 28,
                standAlone: false
            ) {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    if cropSession.isActive {
                        cropSession.cancel()
                    } else {
                        previewFramedOutput = false
                        precisionMode = nil
                        foldCutAxis = nil
                        activeTool = nil
                        selectedAnnotationID = nil
                        cropSession.begin()
                    }
                }
            }
            .jadeHoverTrigger()
            JadeIconButton(icon: .rotateClockwise, title: localize("capture.transform.rotate90"), size: 28, standAlone: false) {
                cropSession.cancel()
                workingDocument.rotateClockwise90()
            }
            JadeIconButton(icon: .flipHorizontal, title: localize("capture.transform.flipH"), selected: workingDocument.transform.flipHorizontal, size: 28, standAlone: false) {
                cropSession.cancel()
                workingDocument.toggleFlipHorizontal()
            }
            JadeIconButton(icon: .flipVertical, title: localize("capture.transform.flipV"), selected: workingDocument.transform.flipVertical, size: 28, standAlone: false) {
                cropSession.cancel()
                workingDocument.toggleFlipVertical()
            }
            JadeIconButton(icon: .foldCutHorizontal, title: localize("capture.transform.foldHorizontal"), selected: foldCutAxis == .horizontal, size: 28, standAlone: false) {
                cropSession.cancel()
                previewFramedOutput = false
                precisionMode = nil
                foldCutAxis = (foldCutAxis == .horizontal) ? nil : .horizontal
                if foldCutAxis != nil { activeTool = nil }
            }
            JadeIconButton(icon: .foldCutVertical, title: localize("capture.transform.foldVertical"), selected: foldCutAxis == .vertical, size: 28, standAlone: false) {
                cropSession.cancel()
                previewFramedOutput = false
                precisionMode = nil
                foldCutAxis = (foldCutAxis == .vertical) ? nil : .vertical
                if foldCutAxis != nil { activeTool = nil }
            }
            JadeIconButton(
                icon: .eyedropper,
                title: localize("capture.instrument.eyedropper"),
                selected: precisionMode == .eyedropper,
                size: 28,
                standAlone: false
            ) {
                cropSession.cancel()
                previewFramedOutput = false
                foldCutAxis = nil
                activeTool = nil
                precisionMode = (precisionMode == .eyedropper) ? nil : .eyedropper
            }
            JadeIconButton(
                icon: .pixelRuler,
                title: localize("capture.instrument.pixelRuler"),
                selected: precisionMode == .pixelRuler,
                size: 28,
                standAlone: false
            ) {
                cropSession.cancel()
                previewFramedOutput = false
                foldCutAxis = nil
                activeTool = nil
                precisionMode = (precisionMode == .pixelRuler) ? nil : .pixelRuler
            }
            if !workingDocument.transform.isIdentity {
                JadeIconButton(icon: .resetTransform, title: localize("capture.transform.reset"), size: 28, standAlone: false) {
                    cropSession.cancel()
                    workingDocument.resetTransforms()
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .jadeSurface(.inset, radius: 13)
    }

    @ViewBuilder
    private var canvasExportControls: some View {
        if let asset = selectedCapture, !deskStore.mistEnabled {
            HStack(spacing: 6) {
                if hasUnsavedChanges {
                    JadeIconButton(
                        icon: .save,
                        title: localize("capture.studio.saveEdits"),
                        selected: true,
                        size: 32,
                        shortcut: "⌘S"
                    ) {
                        savePendingEdits(for: asset)
                    }
                    .disabled(isSavingProject)
                    .keyboardShortcut("s", modifiers: .command)
                }

                JadeIconButton(
                    icon: .export,
                    title: localize("capture.action.save"),
                    size: 32
                ) {
                    exportCurrentCapture(for: asset)
                }
            }
        }
    }

    private var canvasTopBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                canvasZoomControls
                Spacer(minLength: 6)
                if selectedCapture != nil && !deskStore.mistEnabled {
                    canvasTransformAndPrecisionControls
                }
                Spacer(minLength: 6)
                canvasExportControls
            }

            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    canvasZoomControls
                    Spacer(minLength: 4)
                    canvasExportControls
                }
                if selectedCapture != nil && !deskStore.mistEnabled {
                    ScrollView(.horizontal, showsIndicators: false) {
                        canvasTransformAndPrecisionControls
                    }
                }
            }
        }
    }

    private var annotationContextualStyleStrip: some View {
        let effectiveTool = activeTool ?? selectedAnnotation?.tool
        let isRedactionTool = effectiveTool == .mosaic || effectiveTool == .blur
        let isCircularBrushPicker = isRedactionTool || effectiveTool == .seamlessErase

        let content = HStack(spacing: 10) {
            if cropSession.isActive {
                if let project = loadedProject,
                   let previewImg = CaptureAnnotationDocument.applyTransform(
                       workingDocument.transform,
                       to: project.originalImage
                   ) {
                    let px = CaptureCropGeometry.pixelRect(
                        for: cropSession.draftRect,
                        inImageWidth: previewImg.width,
                        height: previewImg.height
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
                    emphasis: .soft,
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
                    selected: true,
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

    private var bottomAnnotationDock: some View {
        let toolRow = HStack(spacing: 3) {
            ForEach(annotationTools.indices, id: \.self) { index in
                let entry = annotationTools[index]
                let isSelected = !cropSession.isActive && precisionMode == nil && foldCutAxis == nil && activeTool == entry.tool
                JadeIconButton(
                    icon: entry.icon,
                    title: localize(entry.titleKey),
                    selected: isSelected,
                    size: 30,
                    standAlone: false
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        cropSession.cancel()
                        previewFramedOutput = false
                        precisionMode = nil
                        foldCutAxis = nil
                        if entry.tool != nil {
                            selectedAnnotationID = nil
                        }
                        activeTool = entry.tool
                    }
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .jadeSurface(.inset, radius: 15)

        return VStack(spacing: 6) {
            if showsBottomStyleBar {
                annotationContextualStyleStrip
            }

            ViewThatFits(in: .horizontal) {
                toolRow
                ScrollView(.horizontal, showsIndicators: false) {
                    toolRow
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var canvasColumn: some View {
        VStack(spacing: 9) {
            canvasTopBar

            if permissionState == .denied || permissionState == .revoked {
                permissionNotice
            }

            ZStack {
                if let asset = selectedCapture {
                    if deskStore.mistEnabled {
                        VStack(spacing: 8) {
                            JadeIcon(name: .mistVeil, size: 38, style: .relief)
                            Text(MistShieldMask.fixedPlaceholder)
                                .font(JadeTypography.label)
                                .foregroundStyle(JadePalette.muted)
                        }
                    } else if let project = loadedProject, project.assetID == asset.id {
                        if previewFramedOutput,
                           workingDocument.galleryFrame?.isEnabled == true,
                           let framedCG = workingDocument.render(onto: project.originalImage) {
                            GeometryReader { proxy in
                                let scale = CGFloat(zoomPercent) / 100.0
                                Image(decorative: framedCG, scale: 1.0)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(
                                        maxWidth: max(140, (proxy.size.width - 28) * scale),
                                        maxHeight: max(140, (proxy.size.height - 28) * scale)
                                    )
                                    .clipShape(.rect(cornerRadius: 12))
                                    .shadow(color: JadePalette.deep.opacity(0.16), radius: 12, y: 5)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .jadeContextMenu { captureContextMenuEntries(for: asset) }
                        } else {
                            CaptureVectorAnnotationCanvas(
                                baseImage: project.originalImage,
                                document: $workingDocument,
                                activeTool: $activeTool,
                                selectedItemID: $selectedAnnotationID,
                                activeColorHex: activeColorHex,
                                activeLineWidthScale: activeLineWidthScale,
                                activeArrowStyle: activeArrowStyle,
                                activeFillStyle: activeFillStyle,
                                activeHandDrawn: activeHandDrawn,
                                redactBrushShape: activeRedactBrushShape,
                                defaultText: textAnnotationInput,
                                zoomScale: CGFloat(zoomPercent) / 100.0,
                                foldCutAxis: foldCutAxis,
                                isCropping: cropSession.isActive,
                                cropDraftRect: $cropSession.draftRect,
                                onInspectNormalizedPoint: precisionMode != nil
                                    ? { normPt in handlePrecisionInspect(at: normPt, baseImage: project.originalImage) }
                                    : nil,
                                isEyedropperActive: precisionMode == .eyedropper,
                                activeRulerMeasurement: activeRulerMeasurement,
                                onAdjustBrushScale: { delta in
                                    activeLineWidthScale = min(3.0, max(0.5, activeLineWidthScale + delta))
                                },
                                localize: localize
                            )
                            .jadeContextMenu { captureContextMenuEntries(for: asset) }
                        }
                    } else if let thumb = deskStore.thumbnails[asset.id] {
                        GeometryReader { proxy in
                            let scale = CGFloat(zoomPercent) / 100.0
                            Image(nsImage: thumb)
                                .resizable()
                                .scaledToFit()
                                .frame(
                                    maxWidth: max(120, (proxy.size.width - 36) * scale),
                                    maxHeight: max(120, (proxy.size.height - 32) * scale)
                                )
                                .clipShape(.rect(cornerRadius: 12))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(.white.opacity(0.72), lineWidth: 1)
                                }
                                .shadow(color: JadePalette.deep.opacity(0.14), radius: 10, y: 4)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .onDrag { deskStore.dragItemProvider(for: asset) }
                        .jadeContextMenu { captureContextMenuEntries(for: asset) }
                    } else {
                        ZStack {
                            JadeSkeleton(height: 210, cornerRadius: 12)
                            JadeSpinner(size: 22, lineWidth: 2.2)
                        }
                        .padding(12)
                        .onAppear { deskStore.ensureThumbnail(for: asset) }
                    }
                } else {
                    VStack(spacing: 12) {
                        JadeIcon(name: .capture, size: 44, style: .relief)
                        Text(localize("capture.empty.title"))
                            .font(JadeTypography.sectionHeader)
                            .foregroundStyle(JadePalette.secondaryInk)
                        Text(localize("capture.empty.subtitle"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 320)
                        JadePill(localize("shortcut.action.captureRegion"), icon: .capture, selected: true, height: 38) {
                            onStartCapture()
                        }
                    }
                    .padding(20)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if precisionMode != nil,
                   !previewFramedOutput,
                   !deskStore.mistEnabled,
                   sampledForeground != nil || activeRulerMeasurement != nil {
                    precisionCanvasReadoutBar
                        .padding(.bottom, 10)
                        .padding(.horizontal, 12)
                }
            }
            .jadeSurface(.inset, radius: 18)
            .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: zoomPercent)
            .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: selectedCapture?.id)

            bottomAnnotationDock
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 9)
        .frame(maxHeight: .infinity)
        .jadeSurface(.shell, radius: 21)
    }

    // MARK: - Trailing Inspector (`26.4%`)

    private var inspectorColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 8) {
                        JadeGlyph(.capture, size: 36)
                        Text(localize("capture.sidebar.title"))
                            .font(.system(size: 18, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }

                    if let asset = selectedCapture {
                        let mist = deskStore.mistEnabled
                        let sourceInfo = SourceAppMetadataResolver.shared.resolve(
                            bundleID: asset.sourceBundleID,
                            fallbackName: localize("desk.preview.managedCopy")
                        )
                        let dimensionLabel: String = {
                            if mist { return MistShieldMask.fixedPlaceholder }
                            if let project = loadedProject, project.assetID == asset.id {
                                return "\(project.originalImage.width) × \(project.originalImage.height) · \(project.currentFormat.displayName)"
                            }
                            return localize("clipboard.filter.image")
                        }()

                        JadeSectionHeader(localize("detail.section.info"), showsRule: true)

                        VStack(spacing: 0) {
                            JadeDetailRow(
                                title: localize("detail.field.name"),
                                value: mist ? MistShieldMask.fixedPlaceholder : asset.preferredDisplayTitle,
                                jadeIcon: .document
                            )
                            JadeDetailRow(
                                title: localize("detail.field.type"),
                                value: dimensionLabel,
                                jadeIcon: .image
                            )
                            JadeDetailRow(
                                title: localize("detail.field.size"),
                                value: mist ? MistShieldMask.fixedPlaceholder : WeaveAssetFormatting.formattedByteCount(asset.byteCount),
                                jadeIcon: .fileSize
                            )
                            JadeDetailRow(
                                title: localize("detail.field.source"),
                                value: mist ? MistShieldMask.fixedPlaceholder : sourceInfo.displayName,
                                jadeIcon: .sourceApp,
                                valueImage: mist ? nil : sourceInfo.icon
                            )
                            JadeDetailRow(
                                title: localize("detail.field.time"),
                                value: WeaveAssetFormatting.relativeTimeLabel(for: asset.updatedAt, localize: localize),
                                jadeIcon: .clock
                            )
                        }

                        if !mist && !workingDocument.isEmpty {
                            HStack(spacing: 6) {
                                JadeTagPill(
                                    title: String(format: localize("capture.studio.layerCount"), workingDocument.items.count),
                                    material: hasUnsavedChanges ? .amberHoney : .celadonJade
                                )
                                if hasUnsavedChanges {
                                    JadeTagPill(title: localize("capture.studio.unsavedBadge"), material: .amberHoney)
                                }
                            }
                        }

                        if !mist, let project = loadedProject, project.assetID == asset.id {
                            if sampledForeground != nil || activeRulerMeasurement != nil {
                                precisionInstrumentReadoutCard
                            }
                            smartRedactDisclosure(for: project.originalImage)
                            galleryFrameDisclosure
                            visionIntelligenceDisclosure(for: asset, image: project.originalImage)
                            composeAndRecordDisclosure(for: asset, originalImage: project.originalImage)
                        }
                    } else {
                        VStack(spacing: 8) {
                            JadeIcon(name: .image, size: 34, style: .relief)
                            Text(localize("capture.empty.title"))
                                .font(JadeTypography.label)
                                .foregroundStyle(JadePalette.muted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 220)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if let asset = selectedCapture {
                let copied = copiedAssetID == asset.id
                let inDesk = asset.scopes.contains(.deskResident)
                // Unified icon-only carved jade inspector action dock (matches Clipboard & Desk)
                HStack(spacing: 4) {
                    JadeCaptionAction(
                        icon: copied ? .check : .copy,
                        title: localize(copied ? "clipboard.copied" : "capture.action.copy"),
                        height: 42,
                        selected: copied,
                        showsTitle: false
                    ) {
                        copyCapture(asset)
                    }

                    JadeCaptionAction(
                        icon: .saveToDesk,
                        title: localize(inDesk ? "island.result.collected" : "capture.action.collect"),
                        height: 42,
                        selected: inDesk,
                        showsTitle: false
                    ) {
                        collectCaptureToDesk(asset)
                    }

                    JadeCaptionAction(
                        icon: .pinOnScreen,
                        title: localize("capture.action.pin"),
                        height: 42,
                        showsTitle: false
                    ) {
                        commitThenRun(for: asset) { updated in onPinAsset(updated) }
                    }

                    JadeCaptionAction(
                        icon: .ocr,
                        title: localize("capture.action.ocr"),
                        height: 42,
                        showsTitle: false
                    ) {
                        commitThenRun(for: asset) { updated in onExtractText(updated) }
                    }

                    if let onSendToFlow {
                        JadeCaptionAction(
                            icon: .flow,
                            title: localize("desk.batch.sendToFlow"),
                            height: 42,
                            showsTitle: false
                        ) {
                            commitThenRun(for: asset) { updated in onSendToFlow(updated) }
                        }
                    }

                    JadeCaptionAction(
                        icon: .trash,
                        title: localize("component.asset.removeReference"),
                        height: 42,
                        showsTitle: false
                    ) {
                        pendingRemovalIDs = [asset.id]
                    }
                }
                .padding(4)
                .jadeSurface(.inset, radius: 13)
            }
        }
        .padding(13)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: selectedCapture?.id)
    }

    // MARK: - Phase 2 Pro Inspector Panels (`CAP-P2-01`, `CAP-P2-02`, `CAP-P2-05`, `CAP-P2-06`)

    /// Compact transient HUD over the bottom of the canvas so Eyedropper & Pixel Ruler readouts are immediately visible (`CMT-11`).
    private var precisionCanvasReadoutBar: some View {
        HStack(spacing: 8) {
            if precisionMode == .eyedropper, let fg = sampledForeground {
                let hex = AssetContextDetector.hexColorString(for: fg)
                let oklch = AssetContextDetector.oklchColorString(for: fg)
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(.sRGB, red: Double(fg.red) / 255, green: Double(fg.green) / 255, blue: Double(fg.blue) / 255))
                    .frame(width: 15, height: 15)
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.65), lineWidth: 1))
                Text(hex)
                    .font(JadeTypography.code)
                Text(oklch)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .lineLimit(1)
                if let bg = sampledBackground {
                    let report = CaptureContrastAnalyzer.analyze(foreground: fg, background: bg)
                    JadeTagPill(
                        title: report.wcagSummary,
                        material: report.wcagGrade == .fail ? .cinnabarRed : .imperialEmerald,
                        emphasis: .soft
                    )
                    JadeTagPill(
                        title: report.apcaSummary,
                        material: report.passesAPCABodyText ? .celadonJade : .amberHoney,
                        emphasis: .soft
                    )
                }
            } else if precisionMode == .pixelRuler, let ruler = activeRulerMeasurement {
                JadeTagPill(title: ruler.label, icon: .pixelRuler, material: .cinnabarRed, emphasis: .soft)
                JadePill(localize("capture.instrument.stampRuler"), emphasis: .soft, height: 24, horizontalPadding: 8) {
                    stampRulerIntoAnnotations(ruler)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .jadeSurface(.floatingGlass, radius: 14)
    }

    private var precisionInstrumentReadoutCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let fg = sampledForeground {
                let hex = AssetContextDetector.hexColorString(for: fg)
                let oklch = AssetContextDetector.oklchColorString(for: fg)
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(.sRGB, red: Double(fg.red) / 255, green: Double(fg.green) / 255, blue: Double(fg.blue) / 255))
                        .frame(width: 18, height: 18)
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.6), lineWidth: 1))
                    Text(hex)
                        .font(JadeTypography.code)
                    Spacer(minLength: 0)
                    JadePill("HEX", emphasis: .soft, height: 22, horizontalPadding: 7) {
                        CaptureCoordinator.defaultTextPasteboardWrite(hex)
                        JadeToastPresenter.shared.show(hex, tone: .success)
                    }
                    JadePill("OKLCH", emphasis: .soft, height: 22, horizontalPadding: 7) {
                        CaptureCoordinator.defaultTextPasteboardWrite(oklch)
                        JadeToastPresenter.shared.show(oklch, tone: .success)
                    }
                }
                Text(oklch)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .lineLimit(1)

                if let bg = sampledBackground {
                    let report = CaptureContrastAnalyzer.analyze(foreground: fg, background: bg)
                    HStack(spacing: 6) {
                        JadeTagPill(
                            title: report.wcagSummary,
                            material: report.wcagGrade == .fail ? .cinnabarRed : .imperialEmerald,
                            emphasis: .soft
                        )
                        JadeTagPill(
                            title: report.apcaSummary,
                            material: report.passesAPCABodyText ? .celadonJade : .amberHoney,
                            emphasis: .soft
                        )
                    }
                }
            }

            if let ruler = activeRulerMeasurement {
                HStack(spacing: 6) {
                    JadeTagPill(title: ruler.label, icon: .pixelRuler, material: .cinnabarRed, emphasis: .soft)
                    Spacer(minLength: 0)
                    JadePill(localize("capture.instrument.stampRuler"), emphasis: .soft, height: 24, horizontalPadding: 8) {
                        stampRulerIntoAnnotations(ruler)
                    }
                }
            }
        }
        .padding(9)
        .jadeSurface(.inset, radius: 13)
    }

    private func smartRedactDisclosure(for originalImage: CGImage) -> some View {
        JadeFoundationDisclosure(
            title: localize("capture.redact.sectionTitle"),
            icon: .textRedact,
            expanded: $redactSectionExpanded,
            expandedLabel: localize("gallery.base.expanded"),
            collapsedLabel: localize("gallery.base.collapsed")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                JadePill(
                    localize(isScanningRedact ? "capture.redact.scanning" : "capture.redact.scanAction"),
                    icon: .search,
                    selected: redactCandidates.isEmpty,
                    height: 30,
                    fullWidth: true
                ) {
                    runSmartRedactScan(on: originalImage)
                }
                .disabled(isScanningRedact)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                    ForEach(CaptureRedactionStyle.allCases, id: \.self) { style in
                        JadePill(
                            redactStyleLabel(style),
                            selected: selectedRedactStyle == style,
                            height: 26,
                            horizontalPadding: 6,
                            fullWidth: true
                        ) {
                            selectedRedactStyle = style
                        }
                    }
                }

                if !redactCandidates.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(redactCandidates.indices, id: \.self) { idx in
                            Toggle(isOn: $redactCandidates[idx].isEnabled) {
                                Text(redactCandidates[idx].label)
                                    .font(JadeTypography.caption)
                                    .lineLimit(1)
                            }
                            .toggleStyle(.jadeCheckbox)
                        }
                    }

                    JadePill(
                        localize("capture.redact.applyAll"),
                        icon: .textRedact,
                        emphasis: .prominent,
                        height: 30,
                        fullWidth: true
                    ) {
                        let applied = CaptureSmartRedactEngine.applyCandidates(
                            redactCandidates,
                            style: selectedRedactStyle,
                            to: &workingDocument
                        )
                        if applied > 0 {
                            redactCandidates.removeAll()
                            JadeToastPresenter.shared.show(localize("capture.redact.appliedToast"), tone: .success)
                        }
                    }
                }
            }
        }
    }

    private var galleryFrameDisclosure: some View {
        JadeFoundationDisclosure(
            title: localize("capture.frame.sectionTitle"),
            icon: .galleryFrame,
            expanded: $frameSectionExpanded,
            expandedLabel: localize("gallery.base.expanded"),
            collapsedLabel: localize("gallery.base.collapsed")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { frameDraftConfig.isEnabled },
                    set: { enabled in
                        frameDraftConfig.isEnabled = enabled
                        workingDocument.setGalleryFrame(enabled ? frameDraftConfig : nil)
                        previewFramedOutput = enabled
                    }
                )) {
                    Text(localize("capture.frame.enableToggle"))
                        .font(JadeTypography.captionMedium)
                }
                .toggleStyle(.jadeSwitch)

                if frameDraftConfig.isEnabled {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                        ForEach(CaptureFrameBackdrop.allCases) { backdrop in
                            JadePill(
                                localize(backdrop.localizationKey),
                                selected: frameDraftConfig.backdrop == backdrop,
                                height: 25,
                                horizontalPadding: 6,
                                fullWidth: true
                            ) {
                                frameDraftConfig.backdrop = backdrop
                                workingDocument.setGalleryFrame(frameDraftConfig)
                                previewFramedOutput = true
                            }
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                        ForEach(CaptureFrameAspectPreset.allCases) { preset in
                            JadePill(
                                preset.badgeLabel,
                                selected: frameDraftConfig.aspectPreset == preset,
                                height: 24,
                                horizontalPadding: 5,
                                fullWidth: true
                            ) {
                                frameDraftConfig.aspectPreset = preset
                                workingDocument.setGalleryFrame(frameDraftConfig)
                                previewFramedOutput = true
                            }
                        }
                    }

                    HStack(spacing: 4) {
                        ForEach(CaptureFrameWindowChrome.allCases, id: \.self) { chrome in
                            JadePill(
                                chromeLabel(chrome),
                                selected: frameDraftConfig.windowChrome == chrome,
                                height: 24,
                                horizontalPadding: 6,
                                fullWidth: true
                            ) {
                                frameDraftConfig.windowChrome = chrome
                                workingDocument.setGalleryFrame(frameDraftConfig)
                                previewFramedOutput = true
                            }
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { frameDraftConfig.autoBalancePadding },
                        set: { val in
                            frameDraftConfig.autoBalancePadding = val
                            workingDocument.setGalleryFrame(frameDraftConfig)
                        }
                    )) {
                        Text(localize("capture.frame.autoBalance"))
                            .font(JadeTypography.caption)
                    }
                    .toggleStyle(.jadeCheckbox)

                    Toggle(isOn: Binding(
                        get: { frameDraftConfig.showsVermilionSeal },
                        set: { val in
                            frameDraftConfig.showsVermilionSeal = val
                            workingDocument.setGalleryFrame(frameDraftConfig)
                        }
                    )) {
                        Text(localize("capture.frame.vermilionSeal"))
                            .font(JadeTypography.caption)
                    }
                    .toggleStyle(.jadeCheckbox)
                }
            }
        }
    }

    private func visionIntelligenceDisclosure(for asset: WeaveAsset, image: CGImage) -> some View {
        JadeFoundationDisclosure(
            title: localize("capture.vision.sectionTitle"),
            icon: .ocr,
            expanded: $intelligenceSectionExpanded,
            expandedLabel: localize("gallery.base.expanded"),
            collapsedLabel: localize("gallery.base.collapsed")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    JadePill(
                        localize(isAnalyzingVision ? "capture.vision.analyzing" : "capture.vision.analyzeAction"),
                        icon: .ocr,
                        emphasis: .soft,
                        height: 28,
                        fullWidth: true
                    ) {
                        runVisionAnalysis(on: image)
                    }
                    .disabled(isAnalyzingVision)

                    JadePill(
                        localize(isExtractingForeground ? "capture.vision.cuttingOut" : "capture.vision.cutoutAction"),
                        icon: .subjectCutout,
                        emphasis: .soft,
                        height: 28,
                        fullWidth: true
                    ) {
                        runForegroundCutout(from: image, sourceBundleID: asset.sourceBundleID)
                    }
                    .disabled(isExtractingForeground)
                }

                if let result = visionResult {
                    if !result.cleanedFullText.isEmpty {
                        HStack(spacing: 5) {
                            JadePill(localize("capture.vision.copyCleaned"), icon: .copy, emphasis: .regular, height: 26, fullWidth: true) {
                                CaptureCoordinator.defaultTextPasteboardWrite(result.cleanedFullText)
                                JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                            }
                            JadePill(
                                localize(isTranslatingOffline ? "capture.vision.translating" : "capture.vision.translate"),
                                icon: .translateText,
                                emphasis: .soft,
                                height: 26,
                                fullWidth: true
                            ) {
                                runOfflineTranslation(for: result.cleanedFullText)
                            }
                            .disabled(isTranslatingOffline)
                        }

                        if let outcome = offlineTranslationOutcome {
                            offlineTranslationOutcomeCard(outcome, sourceText: result.cleanedFullText)
                        }
                    }

                    if let tsv = result.tableTSV {
                        JadePill(localize("capture.vision.copyTable"), icon: .fileSpreadsheet, emphasis: .soft, height: 26, fullWidth: true) {
                            CaptureCoordinator.defaultTextPasteboardWrite(tsv)
                            JadeToastPresenter.shared.show(localize("capture.vision.tableCopied"), tone: .success)
                        }
                    }

                    ForEach(result.barcodes) { barcode in
                        JadePill(barcode.payload, icon: .qrCode, emphasis: .regular, height: 26, fullWidth: true) {
                            if case .webURL(let url) = barcode.actionKind {
                                NSWorkspace.shared.open(url)
                            } else {
                                CaptureCoordinator.defaultTextPasteboardWrite(barcode.payload)
                                JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                            }
                        }
                    }
                }
            }
        }
    }

    private var permissionNotice: some View {
        HStack(spacing: 10) {
            JadeIcon(name: .warning, size: 20, style: .relief, material: .amberHoney)
            Text(localize("capture.permission.status.denied"))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.ink)
            Spacer()
            JadePill(
                localize("component.permission.openSettings"),
                emphasis: .soft,
                height: 30,
                horizontalPadding: 11,
                action: onOpenPermissionSettings
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 13)
    }

    @JadeMenuBuilder
    private func captureContextMenuEntries(for asset: WeaveAsset) -> [JadeMenuEntry] {
        JadeMenuEntry.item(localize("capture.action.copy"), icon: .copy) {
            copyCapture(asset)
        }
        JadeMenuEntry.item(localize("capture.action.collect"), icon: .saveToDesk) {
            collectCaptureToDesk(asset)
        }
        JadeMenuEntry.item(localize("capture.action.save"), icon: .export) {
            exportCurrentCapture(for: asset)
        }
        JadeMenuEntry.item(localize("capture.action.pin"), icon: .pinOnScreen) {
            commitThenRun(for: asset) { onPinAsset($0) }
        }
        JadeMenuEntry.item(localize("capture.action.ocr"), icon: .ocr) {
            commitThenRun(for: asset) { onExtractText($0) }
        }
        if let onSendToFlow {
            let matchingFlows = deskStore.mistEnabled ? [] : (matchingFlowsForAsset?(asset) ?? [])
            if !matchingFlows.isEmpty, let onRunFlowForAsset {
                JadeMenuEntry.submenu(
                    localize("desk.batch.sendToFlow"),
                    icon: .flow,
                    items: matchingFlows.prefix(6).map { flow in
                        JadeMenuEntry.item(
                            flow.name,
                            id: "capture.flow.run.\(flow.id.uuidString)",
                            icon: JadeIconName.resolve(flow.iconName, fallback: .flow)
                        ) {
                            commitThenRun(for: asset) { onRunFlowForAsset(flow.id, $0) }
                        }
                    } + [
                        JadeMenuEntry.divider(id: "capture.flow.div.\(asset.id)"),
                        JadeMenuEntry.item(
                            localize("flow.action.openInStudio"),
                            id: "capture.flow.open.\(asset.id)",
                            icon: .openExternal
                        ) {
                            commitThenRun(for: asset) { onSendToFlow($0) }
                        }
                    ]
                )
            } else {
                JadeMenuEntry.item(localize("desk.batch.sendToFlow"), icon: .flow) {
                    commitThenRun(for: asset) { onSendToFlow($0) }
                }
            }
        }
        if hasAnyEdits, loadedProject?.assetID == asset.id {
            JadeMenuEntry.item(localize("capture.studio.revertOriginal"), icon: .revertOriginal) {
                revertToOriginal(for: asset)
            }
        }
        JadeMenuEntry.divider(id: "capture.ctx.\(asset.id)")
        JadeMenuEntry.item(localize("component.asset.removeReference"), icon: .trash, role: .destructive) {
            pendingRemovalIDs = [asset.id]
        }
    }

    // MARK: - Studio Actions

    private func loadProjectForAsset(_ asset: WeaveAsset) {
        loadGeneration &+= 1
        let generation = loadGeneration
        selectedAnnotationID = nil
        cropSession.cancel()
        textAnnotationInput = ""
        guard let onLoadProject else {
            loadedProject = nil
            workingDocument = CaptureAnnotationDocument()
            savedDocument = CaptureAnnotationDocument()
            return
        }
        isLoadingProject = true
        Task { @MainActor in
            let loaded = await onLoadProject(asset)
            guard loadGeneration == generation else { return }
            isLoadingProject = false
            loadedProject = loaded
            workingDocument = loaded?.document ?? CaptureAnnotationDocument()
            savedDocument = workingDocument
            frameDraftConfig = workingDocument.galleryFrame ?? CaptureGalleryFrameConfig(isEnabled: false)
            previewFramedOutput = frameDraftConfig.isEnabled
            redactCandidates = []
            visionResult = nil
            offlineTranslationOutcome = nil
            isTranslatingOffline = false
            sampledForeground = nil
            sampledBackground = nil
            activeRulerMeasurement = nil
        }
    }

    private func resetProjectState() {
        loadGeneration &+= 1
        loadedProject = nil
        workingDocument = CaptureAnnotationDocument()
        savedDocument = CaptureAnnotationDocument()
        selectedAnnotationID = nil
        cropSession.cancel()
        textAnnotationInput = ""
        isLoadingProject = false
        frameDraftConfig = CaptureGalleryFrameConfig(isEnabled: false)
        previewFramedOutput = false
        redactCandidates = []
        visionResult = nil
        offlineTranslationOutcome = nil
        isTranslatingOffline = false
        sampledForeground = nil
        sampledBackground = nil
        activeRulerMeasurement = nil
    }

    // MARK: - Phase 2 Helper Actions

    private func handlePrecisionInspect(at normalizedPoint: CGPoint, baseImage: CGImage) {
        let effective = workingDocument.transformedBaseImage(from: baseImage)
        switch precisionMode {
        case .eyedropper:
            let preferDarkest = NSEvent.modifierFlags.contains(.shift)
            guard let rgba = CapturePrecisionInstrumentEngine.sampleRGBA(
                in: effective,
                normalizedPoint: normalizedPoint,
                preferDarkestTextPixel: preferDarkest
            ) else { return }
            if let existing = sampledForeground {
                sampledBackground = existing
            }
            sampledForeground = rgba
            let hex = AssetContextDetector.hexColorString(for: rgba)
            CaptureCoordinator.defaultTextPasteboardWrite(hex)
            JadeToastPresenter.shared.show(hex, tone: .info)

        case .pixelRuler:
            activeRulerMeasurement = CapturePrecisionInstrumentEngine.measureFourWayRuler(
                in: effective,
                normalizedSeed: normalizedPoint
            )

        case nil:
            break
        }
    }

    private func stampRulerIntoAnnotations(_ ruler: CapturePixelRulerMeasurement) {
        let rect = ruler.normalizedRect
        workingDocument.append(
            CaptureAnnotationItem(
                tool: .rectangle,
                startNormalized: rect.origin,
                endNormalized: CGPoint(x: rect.maxX, y: rect.maxY),
                strokeHex: 0xD94F3D,
                lineWidthScale: 0.75
            )
        )
        workingDocument.append(
            CaptureAnnotationItem(
                tool: .text,
                startNormalized: CGPoint(x: rect.minX, y: max(0.02, rect.minY - 0.04)),
                endNormalized: CGPoint(x: rect.minX, y: max(0.02, rect.minY - 0.04)),
                text: ruler.label,
                strokeHex: 0xFFFFFF,
                lineWidthScale: 0.85,
                fillStyle: .filled
            )
        )
        activeRulerMeasurement = nil
        precisionMode = nil
    }

    private func runSmartRedactScan(on image: CGImage) {
        isScanningRedact = true
        let target = workingDocument.transformedBaseImage(from: image)
        Task { @MainActor in
            let results: [CaptureRedactionCandidate]
            if let onSmartRedactScan {
                results = await onSmartRedactScan(target)
            } else {
                results = await CaptureSmartRedactEngine.detectCandidates(in: target)
            }
            isScanningRedact = false
            redactCandidates = results
            if results.isEmpty {
                JadeToastPresenter.shared.show(localize("capture.redact.noneFound"), tone: .info)
            }
        }
    }

    private func runVisionAnalysis(on image: CGImage) {
        isAnalyzingVision = true
        offlineTranslationOutcome = nil
        let target = workingDocument.render(onto: image) ?? image
        Task { @MainActor in
            let result: CaptureVisionAnalysisResult
            if let onAnalyzeVision {
                result = await onAnalyzeVision(target)
            } else {
                result = await CaptureVisionIntelligenceEngine.analyze(image: target)
            }
            isAnalyzingVision = false
            visionResult = result
            if result.cleanedFullText.isEmpty && result.barcodes.isEmpty {
                JadeToastPresenter.shared.show(localize("capture.vision.empty"), tone: .info)
            }
        }
    }

    private func runOfflineTranslation(for text: String) {
        guard !isTranslatingOffline else { return }
        isTranslatingOffline = true
        Task { @MainActor in
            let outcome = await CaptureOfflineTranslationEngine.translateStrictlyOffline(text)
            isTranslatingOffline = false
            offlineTranslationOutcome = outcome
        }
    }

    @ViewBuilder
    private func offlineTranslationOutcomeCard(
        _ outcome: CaptureOfflineTranslationOutcome,
        sourceText: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch outcome {
            case .translated(let translated, let src, let dst):
                HStack(spacing: 6) {
                    JadeTagPill(title: "\(src) → \(dst)", material: .celadonJade, emphasis: .soft)
                    Spacer(minLength: 0)
                    JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 22, horizontalPadding: 7) {
                        CaptureCoordinator.defaultTextPasteboardWrite(translated)
                        JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                    }
                }
                Text(translated)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

            case .languagePackNotInstalled(let src, let dst):
                HStack(alignment: .top, spacing: 6) {
                    JadeIcon(name: .warning, size: 14, style: .relief, material: .amberHoney)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(localize("capture.vision.translation.packMissing"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.ink)
                        JadeTagPill(title: "\(src) → \(dst)", material: .amberHoney, emphasis: .soft)
                    }
                }
                HStack(spacing: 5) {
                    JadePill(localize("capture.vision.translation.openSettings"), emphasis: .soft, height: 24, horizontalPadding: 6, fullWidth: true) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    JadePill(localize("capture.vision.translation.systemOnline"), emphasis: .regular, height: 24, horizontalPadding: 6, fullWidth: true) {
                        translationSourceText = sourceText
                        showingTranslationSheet = true
                    }
                }

            case .unsupportedLanguagePair(let src, let dst):
                HStack(spacing: 6) {
                    JadeIcon(name: .warning, size: 14, style: .relief, material: .amberHoney)
                    Text(localize("capture.vision.translation.unsupported"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer(minLength: 0)
                    JadeTagPill(title: "\(src) → \(dst)", material: .amberHoney, emphasis: .soft)
                }

            case .failed(let message):
                Text(message)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
            }
        }
        .padding(8)
        .jadeSurface(.inset, radius: 11)
    }

    private func runForegroundCutout(from image: CGImage, sourceBundleID: String?) {
        guard let onForegroundCutout else { return }
        isExtractingForeground = true
        let target = workingDocument.transformedBaseImage(from: image)
        Task { @MainActor in
            let created = await onForegroundCutout(target, sourceBundleID)
            isExtractingForeground = false
            if created != nil {
                JadeToastPresenter.shared.show(localize("capture.vision.cutoutSuccess"), tone: .success)
            } else {
                JadeToastPresenter.shared.show(localize("capture.vision.cutoutFailed"), tone: .warning)
            }
        }
    }

    private func redactStyleLabel(_ style: CaptureRedactionStyle) -> String {
        switch style {
        case .solidObsidian: localize("capture.redact.style.solid")
        case .secureMosaic: localize("capture.redact.style.mosaic")
        case .gaussianBlur: localize("capture.redact.style.blur")
        case .seamlessErase: localize("capture.redact.style.erase")
        }
    }

    private func chromeLabel(_ chrome: CaptureFrameWindowChrome) -> String {
        switch chrome {
        case .none: localize("capture.frame.chrome.none")
        case .minimalMacOS: "macOS"
        case .jadeBezel: localize("capture.frame.chrome.jade")
        }
    }

    private func deleteSelectedAnnotation() {
        guard let id = selectedAnnotationID else { return }
        if workingDocument.removeItem(id: id) || workingDocument.removeCompositeImage(id: id) {
            selectedAnnotationID = nil
        }
    }

    // MARK: - Phase 3 Multi-Image Compose, Diff Curtain & Quick Record (`CAP-P3-01`, `CAP-P3-04`)

    private func composeAndRecordDisclosure(for asset: WeaveAsset, originalImage: CGImage) -> some View {
        JadeFoundationDisclosure(
            title: localize("capture.phase3.sectionTitle"),
            icon: .overlayLayers,
            expanded: $composeRecordSectionExpanded,
            expandedLabel: localize("gallery.base.expanded"),
            collapsedLabel: localize("gallery.base.collapsed")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    JadePill(
                        localize("capture.compose.pasteLayer"),
                        icon: .clipboard,
                        emphasis: .soft,
                        height: 28,
                        horizontalPadding: 8,
                        fullWidth: true
                    ) {
                        appendImageFromPasteboard()
                    }
                    JadePill(
                        localize("capture.compose.addFile"),
                        icon: .folderOpen,
                        emphasis: .regular,
                        height: 28,
                        horizontalPadding: 8,
                        fullWidth: true
                    ) {
                        appendImageFromFilePicker()
                    }
                }

                if !workingDocument.compositeImages.isEmpty {
                    JadeTagPill(
                        title: String(format: localize("capture.compose.layerCount"), workingDocument.compositeImages.count),
                        material: .celadonJade,
                        emphasis: .soft
                    )
                }

                JadeDivider()

                HStack(spacing: 5) {
                    JadePill(
                        localize("capture.diff.openPin"),
                        icon: .layoutSplit,
                        emphasis: .soft,
                        height: 28,
                        horizontalPadding: 8,
                        fullWidth: true
                    ) {
                        let afterImage = workingDocument.render(onto: originalImage) ?? originalImage
                        onPinDiffComparison?(originalImage, afterImage)
                    }
                    JadePill(
                        localize("capture.diff.exportGIF"),
                        icon: .export,
                        emphasis: .regular,
                        height: 28,
                        horizontalPadding: 8,
                        fullWidth: true
                    ) {
                        guard !isExportingDiffGIF, let onExportDiffGIF else { return }
                        isExportingDiffGIF = true
                        let afterImage = workingDocument.render(onto: originalImage) ?? originalImage
                        Task { @MainActor in
                            let saved = await onExportDiffGIF(originalImage, afterImage, .curtainWipe)
                            isExportingDiffGIF = false
                            if saved != nil {
                                JadeToastPresenter.shared.show(localize("capture.diff.exportedToast"), tone: .success)
                            }
                        }
                    }
                    .disabled(isExportingDiffGIF)
                }

                JadeDivider()

                HStack(spacing: 6) {
                    JadeSegmentedControl(
                        titles: ["MP4", "GIF"],
                        selection: Binding(
                            get: { recordingFormatDraft == .mp4 ? 0 : 1 },
                            set: { recordingFormatDraft = $0 == 0 ? .mp4 : .gif }
                        ),
                        style: .gem,
                        height: 26,
                        fontSize: 12
                    )
                    .frame(width: 112)

                    Spacer(minLength: 0)

                    JadePill(
                        localize("capture.record.startShort"),
                        icon: .screenRecord,
                        selected: true,
                        height: 26,
                        horizontalPadding: 9
                    ) {
                        onStartQuickRecording(
                            CaptureRecordingOptions(
                                format: recordingFormatDraft,
                                capturesSystemAudio: recordingAudioDraft
                            )
                        )
                    }
                }

                if recordingFormatDraft == .mp4 {
                    Toggle(localize("capture.record.systemAudio"), isOn: $recordingAudioDraft)
                        .toggleStyle(.jadeCheckbox)
                        .font(JadeTypography.caption)
                }

                if let recording = lastRecordingResult, let onTrimLastRecording {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(recording.format.displayLabel) · \(String(format: "%.1fs", recording.durationSeconds))")
                            .font(JadeTypography.caption.monospacedDigit())
                            .foregroundStyle(JadePalette.secondaryInk)
                        JadeSlider(
                            label: localize("capture.record.trimStart"),
                            value: Binding(
                                get: { trimStartFraction * 100.0 },
                                set: { trimStartFraction = min($0 / 100.0, trimEndFraction - 0.05) }
                            ),
                            range: 0...90,
                            step: 5,
                            display: "\(Int((trimStartFraction * 100).rounded()))%",
                            readoutWidth: 42
                        )
                        JadeSlider(
                            label: localize("capture.record.trimEnd"),
                            value: Binding(
                                get: { trimEndFraction * 100.0 },
                                set: { trimEndFraction = max($0 / 100.0, trimStartFraction + 0.05) }
                            ),
                            range: 10...100,
                            step: 5,
                            display: "\(Int((trimEndFraction * 100).rounded()))%",
                            readoutWidth: 42
                        )
                        JadePill(
                            localize("capture.record.trimSave"),
                            icon: .videoTrim,
                            emphasis: .soft,
                            height: 28,
                            fullWidth: true
                        ) {
                            guard !isTrimmingRecording else { return }
                            isTrimmingRecording = true
                            let range = CaptureRecordingTrimRange(startFraction: trimStartFraction, endFraction: trimEndFraction)
                            Task { @MainActor in
                                let saved = await onTrimLastRecording(range)
                                isTrimmingRecording = false
                                if saved != nil {
                                    trimStartFraction = 0.0
                                    trimEndFraction = 1.0
                                    JadeToastPresenter.shared.show(localize("capture.record.trimmedToast"), tone: .success)
                                }
                            }
                        }
                        .disabled(isTrimmingRecording)
                    }
                    .padding(8)
                    .jadeSurface(.inset, radius: 11)
                }
            }
        }
    }

    private func appendImageFromPasteboard() {
        guard let nsImage = NSImage(pasteboard: .general),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let layer = CaptureCompositeImageLayer.make(from: cgImage) else {
            JadeToastPresenter.shared.show(localize("capture.compose.noClipboardImage"), tone: .info)
            return
        }
        workingDocument.appendCompositeImage(layer)
        selectedAnnotationID = layer.id
    }

    private func appendImageFromFilePicker() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK,
              let url = panel.url,
              let data = try? Data(contentsOf: url),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let layer = CaptureCompositeImageLayer.make(from: cgImage) else {
            return
        }
        workingDocument.appendCompositeImage(layer)
        selectedAnnotationID = layer.id
    }

    private func savePendingEdits(for asset: WeaveAsset) {
        guard let project = loadedProject,
              project.assetID == asset.id,
              let onSaveProject else {
            return
        }
        if cropSession.isActive {
            if cropSession.canApply {
                _ = cropSession.confirm(applyingTo: &workingDocument)
            } else {
                cropSession.cancel()
            }
        }
        isSavingProject = true
        let docSnapshot = workingDocument
        Task { @MainActor in
            let updated = await onSaveProject(asset, project.originalImage, docSnapshot)
            isSavingProject = false
            guard loadedProject?.assetID == asset.id else { return }
            if updated != nil {
                savedDocument = docSnapshot
                loadedProject = CaptureLoadedProject(
                    assetID: project.assetID,
                    originalImage: project.originalImage,
                    document: docSnapshot,
                    hasSavedEdits: !docSnapshot.isEmpty,
                    currentFormat: project.currentFormat
                )
                JadeToastPresenter.shared.show(localize("capture.studio.savedToast"), tone: .success)
            }
        }
    }

    private func revertToOriginal(for asset: WeaveAsset) {
        guard let project = loadedProject, project.assetID == asset.id else { return }
        selectedAnnotationID = nil
        cropSession.cancel()
        foldCutAxis = nil
        activeRulerMeasurement = nil
        if let onRevertProject, project.hasSavedEdits {
            isSavingProject = true
            Task { @MainActor in
                let reverted = await onRevertProject(asset)
                isSavingProject = false
                guard loadedProject?.assetID == asset.id else { return }
                if reverted != nil {
                    let empty = CaptureAnnotationDocument()
                    workingDocument = empty
                    savedDocument = empty
                    frameDraftConfig = CaptureGalleryFrameConfig(isEnabled: false)
                    previewFramedOutput = false
                    loadedProject = CaptureLoadedProject(
                        assetID: project.assetID,
                        originalImage: project.originalImage,
                        document: empty,
                        hasSavedEdits: false,
                        currentFormat: project.currentFormat
                    )
                    JadeToastPresenter.shared.show(localize("capture.studio.revertedToast"), tone: .info)
                }
            }
        } else {
            workingDocument.clearAll()
            frameDraftConfig = CaptureGalleryFrameConfig(isEnabled: false)
            previewFramedOutput = false
            JadeToastPresenter.shared.show(localize("capture.studio.revertedToast"), tone: .info)
        }
    }

    private func exportCurrentCapture(for asset: WeaveAsset) {
        guard let project = loadedProject,
              project.assetID == asset.id,
              let onExportProject else {
            return
        }
        if cropSession.isActive {
            if cropSession.canApply {
                _ = cropSession.confirm(applyingTo: &workingDocument)
            } else {
                cropSession.cancel()
            }
        }
        if onExportProject(asset, project.originalImage, workingDocument) {
            JadeToastPresenter.shared.show(localize("capture.studio.exportedToast"), tone: .success)
        }
    }

    private func commitThenRun(
        for asset: WeaveAsset,
        action: @escaping @MainActor (WeaveAsset) -> Void
    ) {
        if hasUnsavedChanges,
           let project = loadedProject,
           project.assetID == asset.id,
           let onSaveProject {
            isSavingProject = true
            let docSnapshot = workingDocument
            Task { @MainActor in
                let updated = await onSaveProject(asset, project.originalImage, docSnapshot) ?? asset
                isSavingProject = false
                if loadedProject?.assetID == asset.id {
                    savedDocument = docSnapshot
                    loadedProject = CaptureLoadedProject(
                        assetID: project.assetID,
                        originalImage: project.originalImage,
                        document: docSnapshot,
                        hasSavedEdits: !docSnapshot.isEmpty,
                        currentFormat: project.currentFormat
                    )
                }
                action(updated)
            }
        } else {
            action(asset)
        }
    }

    private func copyCapture(_ asset: WeaveAsset) {
        commitThenRun(for: asset) { updated in
            Task { @MainActor in
                guard await deskStore.copyToPasteboard(updated) else { return }
                copiedAssetID = updated.id
                try? await Task.sleep(for: .seconds(0.9))
                if copiedAssetID == updated.id { copiedAssetID = nil }
            }
        }
    }

    private func collectCaptureToDesk(_ asset: WeaveAsset) {
        commitThenRun(for: asset) { updated in
            Task { @MainActor in
                let promoted: WeaveAsset?
                if let onCollectToDesk {
                    promoted = await onCollectToDesk(updated)
                } else {
                    promoted = await deskStore.promoteCaptureToDesk(updated)
                }
                if promoted != nil {
                    JadeToastPresenter.shared.show(localize("island.result.collected"), tone: .success)
                }
            }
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

private struct CaptureHistoryRailTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    let sourceName: String
    let sourceIcon: NSImage?
    let timeLabel: String
    let thumbnail: NSImage?
    let mistEnabled: Bool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                Group {
                    if let thumb = thumbnail, !mistEnabled {
                        Color.clear
                            .overlay {
                                Image(nsImage: thumb)
                                    .resizable()
                                    .scaledToFill()
                            }
                    } else {
                        ZStack {
                            JadePalette.recessedWell
                            JadeIcon(name: mistEnabled ? .mistVeil : .image, size: 22, style: .relief)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 86)
                .clipShape(.rect(cornerRadius: 8))
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        JadeCheckBadge(selected: true, size: 19)
                            .padding(5)
                            .transition(JadeMotion.scaleRevealTransition(reduceMotion: reduceMotion, scale: 0.72))
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            isSelected ? JadePalette.gemMid.opacity(0.85) : .white.opacity(0.65),
                            lineWidth: isSelected ? 1.5 : 0.8
                        )
                }

                HStack(spacing: 4) {
                    if let sourceIcon, !mistEnabled {
                        Image(nsImage: sourceIcon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 12, height: 12)
                            .clipShape(.rect(cornerRadius: 2.5))
                    }
                    Text(sourceName)
                        .font(JadeTypography.micro)
                        .foregroundStyle(isSelected ? JadePalette.ink : JadePalette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 3)
                    Text(timeLabel)
                        .font(JadeTypography.micro.monospacedDigit())
                        .foregroundStyle(JadePalette.muted)
                        .lineLimit(1)
                }
                .padding(.horizontal, 1)
            }
            .padding(6)
            .jadeSurface(.card, radius: 13, selected: isSelected)
            .overlay {
                if isHovered && !isSelected {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(JadePalette.gemMid.opacity(0.45), lineWidth: 1.1)
                }
            }
            .scaleEffect(isHovered && !reduceMotion ? 1.015 : 1.0)
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { isHovered = $0 }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: isSelected)
        .accessibilityLabel("\(title) · \(sourceName)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
