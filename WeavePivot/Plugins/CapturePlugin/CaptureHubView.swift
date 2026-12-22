import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

/// Precision developer/designer inspection modes inside the Capture Studio (`CAP-P2-06`).
enum CapturePrecisionToolMode: Equatable, Sendable {
    case eyedropper
    case pixelRuler
}

struct CaptureTransformTaskKey: Equatable, Sendable {
    let assetID: UUID?
    let imageID: ObjectIdentifier?
    let transform: CaptureCanvasTransform
}

/// Isolated `@Observable` annotation tool & brush state so clicking a tool icon or
/// style swatch only updates the dock, floating style strip, and vector canvas — never
/// re-evaluating `CaptureHubView.body`, the history rail, the inspector, or replacing
/// `AssetImageScrollView`'s `NSHostingView.rootView`.
@MainActor
@Observable
final class CaptureStudioToolState {
    var activeTool: CaptureAnnotationTool? = nil
    var activeColorHex: UInt32 = 0xD94F3D
    var activeLineWidthScale: CGFloat = 1.0
    var activeArrowStyle: CaptureArrowStyle = .classic
    var activeFillStyle: CaptureShapeFillStyle = .stroke
    var activeHandDrawn = false
    var activeRedactBrushShape: CaptureRedactBrushShape = .brush
}

struct CaptureCanvasContentState: Equatable, Sendable {
    let assetID: UUID
    let baseImageID: ObjectIdentifier
    let transformedImageID: ObjectIdentifier?
    let document: CaptureAnnotationDocument
    let selectedAnnotationID: UUID?
    let textAnnotationInput: String
    let foldCutAxis: CaptureFoldAxis?
    let cropSession: CaptureCropSessionState
    let precisionMode: CapturePrecisionToolMode?
    let activeRulerMeasurement: CapturePixelRulerMeasurement?
    let showsInPlaceTranslationOverlay: Bool
    let inPlaceTranslatedBlocks: [TranslatedImageTextBlock]
}

struct CaptureFramedPreview: Equatable {
    let image: CGImage
    let document: CaptureAnnotationDocument

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.image === rhs.image && lhs.document == rhs.document
    }
}

/// Captures studio and history hub using the unified 3-column Jade layout (`leading recent captures rail / center studio canvas + bottom horizontal annotation dock / trailing inspector`).
/// Supports full-resolution non-destructive vector annotation editing, smart offline redaction (`CAP-P2-01`),
/// Song-Porcelain gallery framing (`CAP-P2-02`), scrolling capture (`CAP-P2-03`), Pin 2.0 recovery (`CAP-P2-04`),
/// offline Vision intelligence/translation/cutout (`CAP-P2-05`), and OKLCH/WCAG/APCA/pixel ruler instruments (`CAP-P2-06`).
public struct CaptureHubView: View {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.jadeWarmTabActivity) var warmTabActivity

    let deskStore: any CaptureDeskBacking
    let permissionState: PermissionState
    let searchQuery: String
    let localize: (String) -> String
    let onStartCapture: @MainActor () -> Void
    let onStartScrollingCapture: @MainActor () -> Void
    let onStartQuickRecording: @MainActor (CaptureRecordingOptions) -> Void
    let quickRecordingShortcut: String?
    let onReopenLastPin: @MainActor () -> Void
    let onOpenPermissionSettings: @MainActor () -> Void
    let onPinAsset: @MainActor (WeaveAsset) -> Void
    let onPinDiffComparison: (@MainActor (CGImage, CGImage) -> Void)?
    let onExportDiffGIF: (@MainActor (CGImage, CGImage, CaptureDiffGIFStyle) async -> WeaveAsset?)?
    let lastRecordingResult: CaptureRecordingResult?
    let onTrimLastRecording: (@MainActor (CaptureRecordingTrimRange) async -> WeaveAsset?)?
    let onLoadRecordingVideo: (@MainActor (UUID) async -> URL?)?
    let onTrimRecordingVideo: (@MainActor (UUID, CaptureRecordingTrimRange) async -> WeaveAsset?)?
    let requestedSelectionID: UUID?
    let onClearRequestedSelection: @MainActor () -> Void
    let onExtractText: @MainActor (WeaveAsset) -> Void
    let onSmartRedactScan: (@MainActor (CGImage) async -> [CaptureRedactionCandidate])?
    let onAnalyzeVision: (@MainActor (CGImage) async -> CaptureVisionAnalysisResult)?
    let onForegroundCutout: (@MainActor (CGImage, String?) async -> WeaveAsset?)?
    let onLoadProject: (@MainActor (WeaveAsset) async -> CaptureLoadedProject?)?
    let onSaveProject: (@MainActor (WeaveAsset, CGImage, CaptureAnnotationDocument) async -> WeaveAsset?)?
    let onRevertProject: (@MainActor (WeaveAsset) async -> WeaveAsset?)?
    let onExportProject: (@MainActor (WeaveAsset, CGImage, CaptureAnnotationDocument) async -> Bool)?
    let onCollectToDesk: (@MainActor (WeaveAsset) async -> WeaveAsset?)?
    let onSendToFlow: (@MainActor (WeaveAsset) -> Void)?
    let matchingFlowsForAsset: (@MainActor (WeaveAsset) -> [FlowQuickRunDescriptor])?
    let onRunFlowForAsset: (@MainActor (UUID, WeaveAsset) -> Void)?

    @State var toolState = CaptureStudioToolState()
    @State var selectedCaptureID: UUID?
    @State var zoomModel = AssetViewportZoomModel()
    @State var fitRequest = 0
    @State var zoomRequest: AssetImageZoomRequest?
    @State var transformedCanvasBase: CapturePretransformedBaseImage?
    @State var framedCanvasImage: CGImage?
    @State var copiedAssetID: UUID?
    @State var pendingRemovalIDs: Set<UUID>?
    @State var cascadeWave = JadeSimpleCascadeWave()

    // Non-destructive live editing state (`CAP-P0-04`, `CAP-P1-04`, `CAP-P1-05`)
    @State var loadedProject: CaptureLoadedProject?
    @State var workingDocument = CaptureAnnotationDocument()
    @State var savedDocument = CaptureAnnotationDocument()
    @State var selectedAnnotationID: UUID?
    @State var foldCutAxis: CaptureFoldAxis? = nil
    @State var cropSession = CaptureCropSessionState()
    @State var textAnnotationInput: String = ""
    @State var isLoadingProject = false
    @State var isSavingProject = false
    @State var loadGeneration: UInt64 = 0

    // Phase 2 Studio State (`CAP-P2-01..06`)
    @State var redactSectionExpanded = false
    @State var frameSectionExpanded = false
    @State var intelligenceSectionExpanded = false
    @State var isScanningRedact = false
    @State var redactCandidates: [CaptureRedactionCandidate] = []
    @State var selectedRedactStyle: CaptureRedactionStyle = .secureMosaic
    @State var frameDraftConfig = CaptureGalleryFrameConfig(isEnabled: false)
    @State var previewFramedOutput = false
    @State var isAnalyzingVision = false
    @State var isExtractingForeground = false
    @State var isTranslatingOffline = false
    @State var isTranslatingInPlace = false
    @State var visionResult: CaptureVisionAnalysisResult?
    @State var selectedTranslationEngineID: TranslationEngineID = TranslationServiceRegistry.shared.activePrimaryEngineID
    @State var offlineTranslationOutcome: CaptureOfflineTranslationOutcome?
    @State var inPlaceTranslatedBlocks: [TranslatedImageTextBlock] = []
    @State var inPlaceTranslationPair: String?
    @State var showsInPlaceTranslationOverlay = false
    @State var offlineTranslationGeneration: UInt64 = 0
    @State var inPlaceTranslationGeneration: UInt64 = 0
    @State var showingTranslationSheet = false
    @State var translationSourceText = ""
    @State var precisionMode: CapturePrecisionToolMode? = nil
    @State var sampledForeground: WeaveRGBA?
    @State var sampledBackground: WeaveRGBA?
    @State var activeRulerMeasurement: CapturePixelRulerMeasurement?

    // Phase 3 Studio State (`CAP-P3-01`, `CAP-P3-02`, `CAP-P3-04`)
    @State var composeRecordSectionExpanded = false
    @State var recordingFormatDraft: CaptureRecordingFormat = .mp4
    @State var recordingAudioDraft = false
    @State var recordingKeystrokesDraft = false
    @State var trimStartFraction: Double = 0.0
    @State var trimEndFraction: Double = 1.0
    @State var isExportingDiffGIF = false
    @State var isTrimmingRecording = false

    var recordingOptions: CaptureRecordingOptions {
        CaptureRecordingOptions(
            format: recordingFormatDraft,
            capturesSystemAudio: recordingAudioDraft,
            showsKeystrokes: recordingKeystrokesDraft
        )
    }

    var filteredCaptures: [WeaveAsset] {
        CaptureHistorySearchFilter.filter(
            deskStore.captureItems,
            query: searchQuery,
            mistEnabled: deskStore.mistEnabled,
            sourceAppNameProvider: { bundleID in
                SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: bundleID).displayName
            }
        )
    }

    var selectedCapture: WeaveAsset? {
        filteredCaptures.first { $0.id == selectedCaptureID }
            ?? deskStore.captureItems.first { $0.id == selectedCaptureID }
            ?? filteredCaptures.first
            ?? deskStore.captureItems.first
    }

    func isRecording(_ asset: WeaveAsset) -> Bool {
        asset.contentFingerprint.hasPrefix("capture-rec-")
    }

    var isSelectedCaptureRecording: Bool {
        selectedCapture.map(isRecording) ?? false
    }

    var hasUnsavedChanges: Bool {
        loadedProject != nil && workingDocument != savedDocument
    }

    var hasAnyEdits: Bool {
        (loadedProject?.hasSavedEdits == true) || !workingDocument.isEmpty
    }

    public init(
        deskStore: any CaptureDeskBacking,
        permissionState: PermissionState,
        searchQuery: String = "",
        localize: @escaping (String) -> String,
        onStartCapture: @escaping @MainActor () -> Void,
        onStartScrollingCapture: @escaping @MainActor () -> Void = {},
        onStartQuickRecording: @escaping @MainActor (CaptureRecordingOptions) -> Void = { _ in },
        quickRecordingShortcut: String? = nil,
        onReopenLastPin: @escaping @MainActor () -> Void = {},
        onOpenPermissionSettings: @escaping @MainActor () -> Void = {},
        onPinAsset: @escaping @MainActor (WeaveAsset) -> Void = { _ in },
        onPinDiffComparison: (@MainActor (CGImage, CGImage) -> Void)? = nil,
        onExportDiffGIF: (@MainActor (CGImage, CGImage, CaptureDiffGIFStyle) async -> WeaveAsset?)? = nil,
        lastRecordingResult: CaptureRecordingResult? = nil,
        onTrimLastRecording: (@MainActor (CaptureRecordingTrimRange) async -> WeaveAsset?)? = nil,
        onLoadRecordingVideo: (@MainActor (UUID) async -> URL?)? = nil,
        onTrimRecordingVideo: (@MainActor (UUID, CaptureRecordingTrimRange) async -> WeaveAsset?)? = nil,
        requestedSelectionID: UUID? = nil,
        onClearRequestedSelection: @escaping @MainActor () -> Void = {},
        onExtractText: @escaping @MainActor (WeaveAsset) -> Void = { _ in },
        onSmartRedactScan: (@MainActor (CGImage) async -> [CaptureRedactionCandidate])? = nil,
        onAnalyzeVision: (@MainActor (CGImage) async -> CaptureVisionAnalysisResult)? = nil,
        onForegroundCutout: (@MainActor (CGImage, String?) async -> WeaveAsset?)? = nil,
        onLoadProject: (@MainActor (WeaveAsset) async -> CaptureLoadedProject?)? = nil,
        onSaveProject: (@MainActor (WeaveAsset, CGImage, CaptureAnnotationDocument) async -> WeaveAsset?)? = nil,
        onRevertProject: (@MainActor (WeaveAsset) async -> WeaveAsset?)? = nil,
        onExportProject: (@MainActor (WeaveAsset, CGImage, CaptureAnnotationDocument) async -> Bool)? = nil,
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
        self.quickRecordingShortcut = quickRecordingShortcut
        self.onReopenLastPin = onReopenLastPin
        self.onOpenPermissionSettings = onOpenPermissionSettings
        self.onPinAsset = onPinAsset
        self.onPinDiffComparison = onPinDiffComparison
        self.onExportDiffGIF = onExportDiffGIF
        self.lastRecordingResult = lastRecordingResult
        self.onTrimLastRecording = onTrimLastRecording
        self.onLoadRecordingVideo = onLoadRecordingVideo
        self.onTrimRecordingVideo = onTrimRecordingVideo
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
                    .jadeStageReveal(wave: cascadeWave, layer: .primary)

                inspectorColumn
                    .frame(width: trailingWidth)
                    .frame(maxHeight: .infinity)
                    .jadeStageReveal(wave: cascadeWave, layer: .inspector)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 2)
        }
        .foregroundStyle(JadePalette.ink)
        .onChange(of: selectedCapture?.id, initial: true) { _, id in
            resetTranslation()
            selectedCaptureID = id
            transformedCanvasBase = nil
            framedCanvasImage = nil
            resetCanvasZoom()
            if let asset = selectedCapture {
                deskStore.ensureThumbnail(for: asset)
                loadProjectForAsset(asset)
            } else {
                resetProjectState()
            }
        }
        .onChange(of: workingDocument.transform) { _, _ in
            if !inPlaceTranslatedBlocks.isEmpty || showsInPlaceTranslationOverlay {
                inPlaceTranslatedBlocks = []
                inPlaceTranslationPair = nil
                showsInPlaceTranslationOverlay = false
            }
        }
        .task(id: transformTaskKey) {
            guard let project = loadedProject,
                  project.assetID == selectedCapture?.id,
                  !workingDocument.transform.isIdentity else {
                transformedCanvasBase = nil
                return
            }
            let snapshot = workingDocument
            let source = project.originalImage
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
            transformedCanvasBase = CapturePretransformedBaseImage(
                baseImageID: baseID,
                transform: targetTransform,
                image: rendered
            )
        }
        .onChange(of: selectedAnnotationID) { _, newID in
            guard let id = newID, let item = workingDocument.item(for: id) else { return }
            toolState.activeColorHex = item.strokeHex
            toolState.activeLineWidthScale = item.lineWidthScale
            toolState.activeArrowStyle = item.arrowStyle
            toolState.activeFillStyle = item.fillStyle
            toolState.activeHandDrawn = item.isHandDrawn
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
        .jadeModal(
            isPresented: Binding(
                get: { pendingRemovalIDs != nil },
                set: { if !$0 { pendingRemovalIDs = nil } }
            )
        ) {
            ConfirmSheet(
                model: ConfirmSheetModel(
                    title: localize("capture.remove.confirmTitle"),
                    scopeSummary: localize("capture.remove.confirmScope"),
                    externalFilesNotice: localize("component.confirm.externalSafe"),
                    confirmTitle: localize("component.asset.removeReference"),
                    cancelTitle: localize("component.action.cancel")
                ),
                safeCancelFocus: true,
                onCancel: { pendingRemovalIDs = nil },
                onConfirm: {
                    let ids = pendingRemovalIDs ?? []
                    pendingRemovalIDs = nil
                    Task { await deskStore.removeCaptures(ids: ids) }
                }
            )
        }
        .jadeModal(isPresented: $showingTranslationSheet, onDismiss: {
            translationSourceText = ""
        }) {
            CaptureTranslationDialog(
                text: translationSourceText,
                initialOutcome: offlineTranslationOutcome,
                initialEngineID: selectedTranslationEngineID,
                localize: localize,
                onSaveToDesk: { translated in
                    await deskStore.saveTextToDesk(translated, title: localize("capture.vision.translate")) != nil
                },
                onClose: { showingTranslationSheet = false }
            )
        }
        .onChange(of: deskStore.mistEnabled) { _, active in
            if active {
                resetTranslation()
                isScanningRedact = false
                isAnalyzingVision = false
                isExtractingForeground = false
                redactCandidates = []
                visionResult = nil
            }
        }
        .onChange(of: requestedSelectionID, initial: true) { _, targetID in
            guard let targetID else { return }
            selectedCaptureID = targetID
            onClearRequestedSelection()
        }
        .onJadeWarmTabActivation { active, kind in
            if active {
                if kind != .initialMount && !deskStore.mistEnabled && isEnabled {
                    cascadeWave.trigger(isTabEntry: true, reduceMotion: reduceMotion)
                }
            } else {
                cascadeWave.snapSettled()
            }
        }
        .task {
            await deskStore.reload()
        }
    }
}
