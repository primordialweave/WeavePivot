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
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

/// Loaded non-destructive capture studio state for editing an existing historical capture (`CAP-P0-03`, `CAP-P0-04`).
public struct CaptureLoadedProject: Sendable {
    public let assetID: UUID
    public let originalImage: CGImage
    public let document: CaptureAnnotationDocument
    public let hasSavedEdits: Bool
    public let currentFormat: ImageOutputFormat

    public init(
        assetID: UUID,
        originalImage: CGImage,
        document: CaptureAnnotationDocument,
        hasSavedEdits: Bool,
        currentFormat: ImageOutputFormat
    ) {
        self.assetID = assetID
        self.originalImage = originalImage
        self.document = document
        self.hasSavedEdits = hasSavedEdits
        self.currentFormat = currentFormat
    }
}

/// Dual-track arrival flight intent into Weave Island upon screenshot / recording completion (`MOTION_STANDARD.md §8.2`).
public enum CaptureFlightIntent: Sendable, Equatable {
    /// Tier-A fast zero-I/O quadratic Bézier arc (`260–340 ms`) + `Liquid Swallow` for routine copy/finish completions.
    case quickArc
    /// Tier-B deliberate "Collect to Desk" ritual (Five-Beat Nine-Toothed Rake in Wukong/Zen modes, `.quickArc` in Classic).
    case deliberateCollect
}

/// Zero-I/O Frame-0 flight payload emitted by `CaptureCoordinator` immediately before SQLite persistence finishes.
public struct CaptureFlightPayload {
    public let intent: CaptureFlightIntent
    public let sourcePoint: CGPoint
    public let sourceScreenID: UInt32
    public let aspectRatio: CGFloat?
    public let kind: AssetKind
    public let summary: String
    public let thumbnail: NSImage?

    public init(
        intent: CaptureFlightIntent,
        sourcePoint: CGPoint,
        sourceScreenID: UInt32,
        aspectRatio: CGFloat?,
        kind: AssetKind,
        summary: String,
        thumbnail: NSImage?
    ) {
        self.intent = intent
        self.sourcePoint = sourcePoint
        self.sourceScreenID = sourceScreenID
        self.aspectRatio = aspectRatio
        self.kind = kind
        self.summary = summary
        self.thumbnail = thumbnail
    }
}

/// Main-actor coordinator for Screen Capture (`CAP-01`, `CAP-P0-01..05`, `CAP-P1-01..07`):
/// permission check + explainer, concurrent GPU freeze-frame, smart window & zero-permission visual edge snap,
/// 10× pixel magnifier, 8-handle in-place Liquid Celadon annotation flow, stackable Quick Access corner cards,
/// multi-mode capture (region / window / fullscreen / repeat-last / delayed), and non-destructive SQLite v3 persistence.
@MainActor
@Observable
public final class CaptureCoordinator {
    public internal(set) var session = CaptureSession()
    public internal(set) var permissionState: PermissionState
    public internal(set) var lastOutput: CaptureOutput?
    public internal(set) var lastCollectedAssetID: UUID?
    public internal(set) var lastRecordedCaptureAssetID: UUID?
    public internal(set) var lastErrorMessage: String?
    public internal(set) var lastCapturedGlobalRect: CGRect?

    @ObservationIgnored public internal(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let permissionProvider: any ScreenCapturePermissionProviding
    @ObservationIgnored public let capturer: any ScreenRegionCapturing
    @ObservationIgnored public let textRecognizer: any TextRecognizing
    @ObservationIgnored let pasteboardWriter: @MainActor (Data, CGImage) -> Bool
    @ObservationIgnored let textPasteboardWriter: @MainActor (String) -> Void
    @ObservationIgnored let localize: (String) -> String
    @ObservationIgnored let presentsOverlays: Bool
    @ObservationIgnored public var shouldIncludeClipboardScopeOnCopy: (@MainActor () -> Bool)?
    @ObservationIgnored public var quickRecordingShortcut: @MainActor () -> String? = { nil }
    @ObservationIgnored public var onCaptureHistoryRecorded: (@MainActor (WeaveAsset, CaptureOutput) -> Void)?
    @ObservationIgnored public var recordingPasteboardWriter: (@MainActor (WeaveAsset, Data) -> Bool)?
    @ObservationIgnored public var onRecordingHistoryRecorded: (@MainActor (WeaveAsset, CaptureRecordingResult) -> Void)?
    /// Fired on Frame 0 (zero SQLite I/O wait) to launch a dual-track Island arrival flight (`MOTION_STANDARD.md §8.2`).
    @ObservationIgnored public var onCaptureFlightRequested: (@MainActor (CaptureFlightPayload) -> Void)?
    @ObservationIgnored public var onAssetCollected: (@MainActor (WeaveAsset, CaptureRegion) -> Void)?
    /// Fired when a capture asset's rendered image pixels change (e.g. Save Edits / Revert Original).
    @ObservationIgnored public var onAssetUpdated: (@MainActor (WeaveAsset) -> Void)?
    /// Fired when background OCR / search metadata finishes indexing without altering image pixels.
    @ObservationIgnored public var onAssetMetadataIndexed: (@MainActor (WeaveAsset) -> Void)?
    @ObservationIgnored public var onTextExtracted: (@MainActor (String) -> Void)?
    @ObservationIgnored public var onColorPicked: (@MainActor (String) -> Void)?
    @ObservationIgnored public var onSendCapturedAssetToFlow: (@MainActor (WeaveAsset) -> Void)?

    /// Legacy toggle (`CLP-24`); when true, behaves identically to `.autoHangWeft`.
    @ObservationIgnored public var autoHangToWeft = false
    /// Default post-selection UX (`CAP-P1-03`, `CAP-P1-07`).
    @ObservationIgnored public var postSelectionMode: CapturePostSelectionMode = .inlineAnnotate
    /// Zero-permission visual edge magnetic snapping (`CAP-P1-01`).
    @ObservationIgnored public var visualSnapEnabled = true
    /// 10× freeze-frame pixel loupe (`CAP-P1-02`).
    @ObservationIgnored public var magnifierEnabled = true
    /// Default delayed self-timer duration in seconds (`CAP-P1-02`, `CAP-P1-07`).
    @ObservationIgnored public var delaySeconds = 3
    /// Export & drag-out filename template (`CAP-P1-07`).
    @ObservationIgnored public var filenameTemplate = CaptureFilenameFormatter.defaultTemplate
    /// Subtle shutter feedback sound on capture completion (`CAP-P1-07`).
    @ObservationIgnored public var shutterSoundEnabled = true
    /// Mirrors General `soundEffectsEnabled` so global mute is never clobbered by plugin setting callbacks.
    @ObservationIgnored public var globalSoundEffectsEnabled = true
    /// Effective shutter sound gate combining the Capture plugin switch and the global sound switch.
    public var isShutterFeedbackEffective: Bool {
        shutterSoundEnabled && globalSoundEffectsEnabled
    }
    /// Auto-dismiss seconds for Quick Access corner cards (`0` = manual close, `CAP-P1-06`).
    @ObservationIgnored public var quickAccessAutoDismissSeconds: Int = 0 {
        didSet { quickAccessStack.autoDismissSeconds = max(0, quickAccessAutoDismissSeconds) }
    }
    /// Configurable encoding & capture output options (`CAP-P0-05`, `CAP-P1-02`, `CAP-P1-07`).
    @ObservationIgnored public var outputOptions = CaptureOutputOptions()
    @ObservationIgnored public var includesOwnWindowsInScreenshots = false
    @ObservationIgnored public var ownScreenshotWindowIDs: @MainActor () -> Set<CGWindowID> = { [] }
    @ObservationIgnored public var suspendWindowsForLiveCapture: (@MainActor () -> (@MainActor () -> Void))?
    /// Optional app-host hook that opens the floating drag-to-grant Permission Center focused on
    /// `.screenRecording` alongside System Settings instead of falling back to the legacy static prompt.
    @ObservationIgnored public var onRequestScreenRecordingGuidance: (@MainActor (_ openSystemSettings: Bool) -> Void)?
    @ObservationIgnored var restoreWindowsAfterLiveCapture: (@MainActor () -> Void)?
    @ObservationIgnored public var isMistShieldActive: @MainActor () -> Bool = { false }
    @ObservationIgnored private var mistEnabled = false
    var isMistActive: Bool {
        mistEnabled || isMistShieldActive()
    }
    /// Custom sensitive regex patterns shared with Privacy settings for Jade Smart Redact (`CAP-P2-01`).
    @ObservationIgnored public var sensitiveRegexPatterns: [String] = []
    /// Protocolized strictly on-device translation engine shared across inline OCR-translate, Quick Access, and plugin transforms.
    @ObservationIgnored public var translationService: any OfflineTranslationProviding = RoutedTranslationService()

    @ObservationIgnored var isSelectionOverlayActive = false
    @ObservationIgnored var isPreviewOverlayActive = false
    @ObservationIgnored var isAnnotationOverlayActive = false
    @ObservationIgnored var isPermissionOverlayActive = false
    @ObservationIgnored var isScrollingCapturePendingSelection = false
    @ObservationIgnored var pendingScrollingDirection: CaptureScrollDirection = .vertical
    @ObservationIgnored var isQuickRecordingPendingSelection = false
    @ObservationIgnored var pendingRecordingOptions = CaptureRecordingOptions()
    @ObservationIgnored var activeRecorderSession: CaptureQuickRecorderSession?
    @ObservationIgnored var activeRecordingRegion: CaptureRegion?
    @ObservationIgnored var activeRecordingSourceBundleID: String?
    @ObservationIgnored var recordingStartupTask: Task<Void, Never>?
    @ObservationIgnored var recordingHUDPanel: CaptureRecordingHUDPanel?
    @ObservationIgnored var activeCaptureBorderPanel: CaptureActiveRegionBorderPanel?
    @ObservationIgnored var recordingResultGeneration: UInt64 = 0
    public internal(set) var lastRecordingResult: CaptureRecordingResult?
    @ObservationIgnored var activeScrollingStitcher: CaptureScrollStitcher?
    @ObservationIgnored var activeScrollingRegion: CaptureRegion?
    @ObservationIgnored var activeScrollingSourceBundleID: String?
    @ObservationIgnored let scrollingHUDState = CaptureScrollingHUDState()
    @ObservationIgnored var scrollingHUDPanel: CaptureScrollingHUDPanel?
    @ObservationIgnored var scrollingTask: Task<Void, Never>?
    @ObservationIgnored var closedPinnedSnapshots: [(image: NSImage, restoreState: JadePinnedWindowRestoreState?)] = []
    @ObservationIgnored var selectionWindows: [CaptureSelectionWindow] = []
    @ObservationIgnored var selectionSharedState: CaptureSelectionSharedState?
    @ObservationIgnored var activeSelectionGeometries: [CaptureDisplayGeometry] = []
    @ObservationIgnored var activeInlineSelectionRect: CGRect?
    @ObservationIgnored var activeInlineWindowID: CGWindowID?
    @ObservationIgnored let inlineAnnotationState = CaptureInlineAnnotationState()
    @ObservationIgnored var inlineCanvasPanel: CaptureInlineCanvasOverlayPanel?
    @ObservationIgnored var inlineToolbarPanel: CaptureInlineToolbarPanel?
    @ObservationIgnored var countdownPanel: CaptureCountdownPanel?
    @ObservationIgnored var countdownTask: Task<Void, Never>?
    @ObservationIgnored var frozenSnapshot: CaptureFrozenSnapshot?
    @ObservationIgnored var freezeTask: Task<Void, Never>?
    @ObservationIgnored lazy var quickAccessStack = CaptureQuickAccessStackManager(
        presentsOverlays: presentsOverlays,
        localize: localize
    )
    @ObservationIgnored var editingQuickAccessCardID: UUID?
    @ObservationIgnored var annotationWindow: CaptureAnnotationWindow?
    @ObservationIgnored var permissionWindow: CapturePermissionWindow?
    @ObservationIgnored var lastOriginalOutput: CaptureOutput?
    @ObservationIgnored var lastAnnotationDocument = CaptureAnnotationDocument()
    @ObservationIgnored var pinnedWindows: [UUID: JadePinnedWindow] = [:]
    @ObservationIgnored var headlessPinCount: Int = 0
    @ObservationIgnored var escapeMonitor: Any?
    @ObservationIgnored var captureGeneration: UInt64 = 0
    @ObservationIgnored var scrollingStitchGeneration: UInt64 = 0
    @ObservationIgnored var captureTask: Task<Void, Never>?
    @ObservationIgnored var collectionTask: Task<WeaveAsset?, Never>?
    @ObservationIgnored var completedCollectionID: UUID?
    @ObservationIgnored var completedCaptureTasks: [UUID: Task<WeaveAsset?, Never>] = [:]
    @ObservationIgnored public var autoIndexCapturesInBackground: Bool = true
    @ObservationIgnored var backgroundIndexTasks: [UUID: (id: UUID, task: Task<Void, Never>)] = [:]
    @ObservationIgnored var analyzeCaptureImage: @Sendable (CGImage) async -> CaptureVisionAnalysisResult = {
        await CaptureVisionIntelligenceEngine.analyze(image: $0)
    }
    @ObservationIgnored var isAvailable = true
    @ObservationIgnored var lifecycleGeneration: UInt64 = 0
    @ObservationIgnored var pinGeneration: UInt64 = 0
    @ObservationIgnored var ocrTaskIDs: Set<UUID> = []

    public init(
        repository: SQLiteAssetRepository,
        taskEngine: TaskEngine = TaskEngine(),
        permissionProvider: any ScreenCapturePermissionProviding = SystemScreenCapturePermissionProvider(),
        capturer: any ScreenRegionCapturing = SystemScreenCaptureBroker(),
        textRecognizer: any TextRecognizing = AppleVisionOCRService(),
        pasteboardWriter: (@MainActor (Data, CGImage) -> Void)? = nil,
        pasteboardResultWriter: (@MainActor (Data, CGImage) -> Bool)? = nil,
        textPasteboardWriter: @escaping @MainActor (String) -> Void = CaptureCoordinator.defaultTextPasteboardWrite,
        localize: @escaping (String) -> String = { $0 },
        presentsOverlays: Bool = true
    ) {
        self.repository = repository
        self.taskEngine = taskEngine
        self.permissionProvider = permissionProvider
        self.capturer = capturer
        self.textRecognizer = textRecognizer
        if let pasteboardResultWriter {
            self.pasteboardWriter = pasteboardResultWriter
        } else if let pasteboardWriter {
            self.pasteboardWriter = { data, image in
                pasteboardWriter(data, image)
                return true
            }
        } else {
            self.pasteboardWriter = CaptureCoordinator.defaultPasteboardWriteResult
        }
        self.textPasteboardWriter = textPasteboardWriter
        self.localize = localize
        self.presentsOverlays = presentsOverlays
        self.permissionState = permissionProvider.currentPermissionState()
    }

    public var activePinnedWindowCount: Int {
        max(pinnedWindows.count, headlessPinCount)
    }

    public var quickAccessCardCount: Int {
        quickAccessStack.count
    }

    public var canReopenLastClosedPin: Bool {
        !isMistActive && !closedPinnedSnapshots.isEmpty
    }

    /// Applies Mist Shield visibility state from the kernel event bus, tearing down sensitive capture overlays when enabled.
    public func setMistEnabled(_ enabled: Bool) {
        mistEnabled = enabled
        guard enabled else { return }
        closedPinnedSnapshots.removeAll()
        closeAllPinnedWindows()
        dismissPreviewPanel()
        dismissAnnotationWindow()
        dismissSelectionOverlays()
        clearLastRecordingResult()
        if !ocrTaskIDs.isEmpty {
            let tasks = ocrTaskIDs
            ocrTaskIDs.removeAll()
            Task { [taskEngine] in
                for id in tasks {
                    await taskEngine.cancel(id: id)
                }
            }
        }
    }

    public var hasActiveOverlays: Bool {
        isSelectionOverlayActive
            || isPreviewOverlayActive
            || isAnnotationOverlayActive
            || isPermissionOverlayActive
            || !selectionWindows.isEmpty
            || !quickAccessStack.isEmpty
            || inlineCanvasPanel != nil
            || inlineToolbarPanel != nil
            || countdownPanel != nil
            || scrollingHUDPanel != nil
            || recordingHUDPanel != nil
            || activeCaptureBorderPanel != nil
            || annotationWindow != nil
            || permissionWindow != nil
    }

    public var hasFrozenSnapshotInMemory: Bool {
        frozenSnapshot != nil
    }

    var effectivePostSelectionMode: CapturePostSelectionMode {
        autoHangToWeft ? .autoHangWeft : postSelectionMode
    }

    // MARK: - Multi-Mode Capture Entrypoints (`CAP-01`, `CAP-P1-01..03`)

    /// Starts interactive region selection with concurrent GPU freeze-frame (`CAP-P0-01`, `CAP-P1-01..03`).
    @discardableResult
    public func beginInteractiveCapture() -> CapturePhase {
        guard isAvailable else { return session.phase }
        cancelTransientCaptureSession()

        let state = permissionProvider.currentPermissionState()
        permissionState = state
        session.beginSelection(hasPermission: state == .granted)

        guard state == .granted else {
            presentPermissionExplainer(for: state)
            return session.phase
        }

        presentSelectionOverlays()
        return session.phase
    }

    /// Captures the full active display under the cursor immediately without dragging (`CAP-P1-02`).
    @discardableResult
    public func beginFullscreenCapture(displays explicitDisplays: [CaptureDisplayGeometry]? = nil) -> CapturePhase {
        guard isAvailable else { return session.phase }
        cancelTransientCaptureSession()

        let state = permissionProvider.currentPermissionState()
        permissionState = state
        session.beginSelection(hasPermission: state == .granted)
        guard state == .granted else {
            presentPermissionExplainer(for: state)
            return session.phase
        }

        let displays = explicitDisplays ?? currentScreenGeometries()
        guard !displays.isEmpty else {
            session.cancelOrDismiss()
            return session.phase
        }
        let cursor = NSEvent.mouseLocation
        let targetDisplay = displays.first(where: { $0.framePoints.contains(cursor) }) ?? displays[0]
        _ = startCapture(globalRect: targetDisplay.framePoints, windowID: nil, displays: displays)
        return session.phase
    }

    /// Re-captures the most recently selected global screen rectangle, or falls back to interactive selection (`CAP-P1-02`).
    @discardableResult
    public func repeatLastRegionCapture(displays explicitDisplays: [CaptureDisplayGeometry]? = nil) -> CapturePhase {
        guard isAvailable else { return session.phase }
        guard let lastRect = lastCapturedGlobalRect else {
            return beginInteractiveCapture()
        }
        cancelTransientCaptureSession()

        let state = permissionProvider.currentPermissionState()
        permissionState = state
        session.beginSelection(hasPermission: state == .granted)
        guard state == .granted else {
            presentPermissionExplainer(for: state)
            return session.phase
        }

        let displays = explicitDisplays ?? currentScreenGeometries()
        guard !displays.isEmpty else {
            session.cancelOrDismiss()
            return session.phase
        }
        _ = startCapture(globalRect: lastRect, windowID: nil, displays: displays)
        return session.phase
    }

    /// Starts a zero-Accessibility-permission vertical or horizontal scrolling long-screenshot capture (`CAP-P2-03`).
    @discardableResult
    public func beginScrollingCapture(direction: CaptureScrollDirection = .vertical) -> CapturePhase {
        guard isAvailable else { return session.phase }
        cancelTransientCaptureSession()

        let state = permissionProvider.currentPermissionState()
        permissionState = state
        session.beginSelection(hasPermission: state == .granted)
        guard state == .granted else {
            presentPermissionExplainer(for: state)
            return session.phase
        }

        isScrollingCapturePendingSelection = true
        pendingScrollingDirection = direction
        if !includesOwnWindowsInScreenshots {
            restoreWindowsAfterLiveCapture = suspendWindowsForLiveCapture?()
        }
        presentSelectionOverlays()
        return session.phase
    }

    /// Starts lightweight native region/window Quick Recording (`MP4` / `GIF`, click ripples, keystroke badges, head/tail trim) (`CAP-P3-04`).
    @discardableResult
    public func beginQuickRecording(options: CaptureRecordingOptions = CaptureRecordingOptions()) -> CapturePhase {
        guard isAvailable else { return session.phase }
        if activeRecorderSession != nil {
            Task { @MainActor [weak self] in
                _ = await self?.finishQuickRecording()
            }
            return session.phase
        }
        cancelTransientCaptureSession()

        let state = permissionProvider.currentPermissionState()
        permissionState = state
        session.beginSelection(hasPermission: state == .granted)
        guard state == .granted else {
            presentPermissionExplainer(for: state)
            return session.phase
        }

        isQuickRecordingPendingSelection = true
        pendingRecordingOptions = options
        if !includesOwnWindowsInScreenshots {
            restoreWindowsAfterLiveCapture = suspendWindowsForLiveCapture?()
        }
        presentSelectionOverlays()
        return session.phase
    }

    /// Starts the live `SCStream` recording session over `globalRect` (or `windowID`) with a floating Liquid Celadon HUD (`CAP-P3-04`).
    public func startQuickRecordingSession(
        globalRect: CGRect,
        windowID: CGWindowID? = nil,
        displays: [CaptureDisplayGeometry]
    ) {
        let ownWindowIDs = includesOwnWindowsInScreenshots ? ownScreenshotWindowIDs() : []
        let snapshot = frozenSnapshot
        isQuickRecordingPendingSelection = false
        dismissSelectionOverlays()
        guard case .success(let region) = CaptureSelectionGeometry.resolveRegion(globalRect: globalRect, displays: displays) else {
            endLiveCapturePresentation()
            session.cancelOrDismiss()
            return
        }
        activeRecordingRegion = region
        if let snapshot {
            let hints = snapshot.windowHints
            activeRecordingSourceBundleID = windowID.flatMap { id in
                hints.first { $0.windowID == id }?.ownerBundleID
            } ?? CaptureSelectionGeometry.resolveSourceBundleID(
                for: region.globalPointsRect, windows: hints,
                excludingBundleID: snapshot.includesOwnWindows ? nil : Bundle.main.bundleIdentifier
            )
        }
        let recorder = CaptureQuickRecorderSession(options: pendingRecordingOptions)
        activeRecorderSession = recorder
        installUnexpectedStopHandler(on: recorder, generation: captureGeneration)
        if presentsOverlays, NSApp != nil {
            presentLiveCaptureBorder(region: region, displays: displays, isRecording: true)
            installEscapeMonitor()
            let panel = CaptureRecordingHUDPanel(
                state: recorder.hudState,
                localize: localize,
                stopShortcut: { [weak self] in self?.quickRecordingShortcut() },
                onTogglePause: { [weak self] in
                    self?.activeRecorderSession?.togglePause()
                },
                onStop: { [weak self] in
                    Task { @MainActor [weak self] in
                        _ = await self?.finishQuickRecording()
                    }
                },
                onCancel: { [weak self] in
                    Task { @MainActor [weak self] in
                        await self?.cancelQuickRecording()
                    }
                }
            )
            recordingHUDPanel = panel
            panel.orderFrontRegardless()
        }
        recordingStartupTask = Task { @MainActor [weak self] in
            guard let self, self.activeRecorderSession === recorder else { return }
            let generation = self.captureGeneration
            defer {
                if self.activeRecorderSession === recorder { self.recordingStartupTask = nil }
            }
            do {
                try await recorder.start(region: region, windowID: windowID, includingOwnWindowIDs: ownWindowIDs)
                if self.captureGeneration != generation || self.activeRecorderSession !== recorder {
                    await recorder.cancel()
                }
            } catch {
                guard self.captureGeneration == generation, self.activeRecorderSession === recorder else { return }
                self.lastErrorMessage = LogRedactor.redact(error.localizedDescription)
                await self.cancelQuickRecording()
            }
        }
    }

    /// Finishes the active Quick Recording, publishes MP4/GIF to capture history, and retains the result for trimming (`CAP-P3-04`).
    @discardableResult
    public func finishQuickRecording() async -> WeaveAsset? {
        guard let recorder = activeRecorderSession else { return nil }
        dismissRecordingHUD()
        activeRecorderSession = nil
        let generation = captureGeneration
        let completionGeneration = lifecycleGeneration
        let resultGeneration = recordingResultGeneration
        let recordingRegion = activeRecordingRegion
        activeRecordingRegion = nil
        let sourceBundleID = activeRecordingSourceBundleID
        activeRecordingSourceBundleID = nil
        defer {
            if captureGeneration == generation { endLiveCapturePresentation() }
        }
        guard let result = await recorder.stopAndFinalize() else {
            if captureGeneration == generation { session.cancelOrDismiss() }
            return nil
        }
        guard isAvailable, lifecycleGeneration == completionGeneration, !Task.isCancelled else { return nil }
        guard storeLastRecordingResultIfAllowed(result, expectedResultGeneration: resultGeneration) else {
            if captureGeneration == generation { session.cancelOrDismiss() }
            return nil
        }
        if let recordingRegion {
            let summary = captureFilename(
                sourceBundleID: sourceBundleID,
                pixelWidth: result.pixelWidth,
                pixelHeight: result.pixelHeight,
                fileExtension: result.format.fileExtension
            )
            emitCaptureFlight(
                intent: .quickArc,
                sourceRect: recordingRegion.globalPointsRect,
                displayID: recordingRegion.displayID,
                pixelWidth: result.pixelWidth,
                pixelHeight: result.pixelHeight,
                kind: result.format == .gif ? .image : .file,
                summary: summary,
                thumbnailImage: result.previewImageData.flatMap(NSImage.init(data:))
            )
        }
        let stored = await publishFinishedRecording(
            result,
            sourceBundleID: sourceBundleID,
            sourceRegion: recordingRegion,
            lifecycleGeneration: completionGeneration
        )
        if captureGeneration == generation { session.cancelOrDismiss() }
        return stored
    }

    func installUnexpectedStopHandler(on recorder: CaptureQuickRecorderSession, generation: UInt64) {
        recorder.onUnexpectedStop = { [weak self, weak recorder] error in
            guard let self, let recorder, self.activeRecorderSession === recorder else { return }
            self.lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            self.dismissRecordingHUD()
            self.activeRecorderSession = nil
            self.activeRecordingRegion = nil
            self.activeRecordingSourceBundleID = nil
            if self.captureGeneration == generation {
                self.endLiveCapturePresentation()
                self.session.cancelOrDismiss()
            }
        }
    }

    public func clearLastRecordingResult() {
        recordingResultGeneration &+= 1
        lastRecordingResult = nil
    }

    @discardableResult
    func storeLastRecordingResultIfAllowed(
        _ result: CaptureRecordingResult,
        expectedResultGeneration: UInt64
    ) -> Bool {
        guard isAvailable,
              recordingResultGeneration == expectedResultGeneration,
              !isMistActive else {
            return false
        }
        lastRecordingResult = result
        return true
    }

    func publishFinishedRecording(
        _ result: CaptureRecordingResult,
        sourceBundleID: String?,
        sourceRegion: CaptureRegion? = nil,
        lifecycleGeneration expectedGeneration: UInt64? = nil
    ) async -> WeaveAsset? {
        let targetGeneration = expectedGeneration ?? lifecycleGeneration
        guard isAvailable, targetGeneration == lifecycleGeneration, !Task.isCancelled else { return nil }
        let title = captureFilename(
            sourceBundleID: sourceBundleID,
            pixelWidth: result.pixelWidth,
            pixelHeight: result.pixelHeight,
            fileExtension: result.format.fileExtension
        )
        let asset = await publishRecordingOrAnimationBlob(
            data: result.data,
            fileExtension: result.format.fileExtension,
            kind: result.format == .gif ? .image : .file,
            titlePrefix: "Recording",
            pixelWidth: result.pixelWidth,
            pixelHeight: result.pixelHeight,
            fingerprintPrefix: "capture-rec-\(result.format.rawValue)",
            title: title,
            scopes: copyCaptureScopes(),
            sourceBundleID: sourceBundleID,
            sourceRegion: sourceRegion,
            recordingResult: result
        )
        return asset
    }

    /// Cancels an active Quick Recording and discards temporary buffers (`CAP-P3-04`).
    public func cancelQuickRecording() async {
        dismissRecordingHUD()
        let generation = captureGeneration
        activeRecordingRegion = nil
        activeRecordingSourceBundleID = nil
        if let recorder = activeRecorderSession {
            activeRecorderSession = nil
            await recorder.cancel()
        }
        if captureGeneration == generation {
            endLiveCapturePresentation()
            session.cancelOrDismiss()
        }
    }

    /// Trims the most recent Quick Recording (GIF or MP4) to `[startFraction...endFraction]` and publishes the trimmed clip to Desk (`CAP-P3-04`).
    @discardableResult
    public func trimLastRecording(range: CaptureRecordingTrimRange) async -> WeaveAsset? {
        guard isAvailable, !isMistActive, let latest = lastRecordingResult else { return nil }
        let generation = lifecycleGeneration
        let resultGeneration = recordingResultGeneration
        let trimmedData: Data?
        switch latest.format {
        case .gif:
            let sourceData = latest.data
            // ImageIO decodes and encodes synchronously. Keep those calls off Swift's cooperative pool.
            trimmedData = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: CaptureRecordingTrimmer.trimGIF(data: sourceData, range: range))
                }
            }
        case .mp4:
            let sourceData = latest.data
            let sourceFileURL = latest.fileURL
            do {
                trimmedData = try await Task.detached(priority: .userInitiated) {
                    let tmpIn = FileManager.default.temporaryDirectory.appendingPathComponent("weave-trim-in-\(UUID().uuidString).mp4")
                    let tmpOut = FileManager.default.temporaryDirectory.appendingPathComponent("weave-trim-out-\(UUID().uuidString).mp4")
                    defer {
                        try? FileManager.default.removeItem(at: tmpIn)
                        try? FileManager.default.removeItem(at: tmpOut)
                    }
                    let inputURL: URL
                    if let sourceFileURL, FileManager.default.fileExists(atPath: sourceFileURL.path) {
                        inputURL = sourceFileURL
                    } else {
                        try sourceData.write(to: tmpIn, options: .atomic)
                        inputURL = tmpIn
                    }
                    _ = try await CaptureRecordingTrimmer.trimMP4(sourceURL: inputURL, outputURL: tmpOut, range: range)
                    return try Data(contentsOf: tmpOut)
                }.value
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
                return nil
            }
        }
        guard isAvailable,
              lifecycleGeneration == generation,
              recordingResultGeneration == resultGeneration,
              !isMistActive,
              !Task.isCancelled,
              let trimmedData, !trimmedData.isEmpty else { return nil }
        let updatedResult = CaptureRecordingResult(
            format: latest.format,
            data: trimmedData,
            pixelWidth: latest.pixelWidth,
            pixelHeight: latest.pixelHeight,
            durationSeconds: latest.durationSeconds * max(0.05, range.endFraction - range.startFraction),
            frameCount: latest.frameCount,
            previewImageData: latest.previewImageData
        )
        guard storeLastRecordingResultIfAllowed(updatedResult, expectedResultGeneration: resultGeneration) else {
            return nil
        }
        return await publishRecordingOrAnimationBlob(
            data: trimmedData,
            fileExtension: latest.format.fileExtension,
            kind: latest.format == .gif ? .image : .file,
            titlePrefix: "Trimmed",
            pixelWidth: latest.pixelWidth,
            pixelHeight: latest.pixelHeight,
            fingerprintPrefix: "capture-rec-trim-\(latest.format.rawValue)",
            recordingResult: updatedResult
        )
    }

    func dismissRecordingHUD() {
        recordingStartupTask?.cancel()
        recordingStartupTask = nil
        recordingHUDPanel?.orderOut(nil)
        recordingHUDPanel?.close()
        recordingHUDPanel = nil
    }

    /// Reopens the most recently closed pinned screenshot with its saved zoom, opacity, and frame (`CAP-P2-04`, `O-01`).
    @discardableResult
    public func reopenLastClosedPin() -> Bool {
        guard isAvailable, !isMistActive, let snapshot = closedPinnedSnapshots.popLast() else { return false }
        presentPinnedWindow(image: snapshot.image, restoreState: snapshot.restoreState)
        return true
    }

    /// Pins a dual-image Diff Curtain comparison window (`CAP-P3-01`) with interactive divider, blend mode & animated GIF export.
    public func pinDiffComparison(before: CGImage, after: CGImage) {
        guard isAvailable, !isMistActive else { return }
        let beforeNS = NSImage(cgImage: before, size: NSSize(width: before.width, height: before.height))
        let afterNS = NSImage(cgImage: after, size: NSSize(width: after.width, height: after.height))
        headlessPinCount += 1
        guard presentsOverlays, NSApp != nil else { return }
        let id = UUID()
        let window = JadePinnedWindow(
            payload: .diffComparison(
                before: beforeNS,
                after: afterNS,
                onExportGIF: { [weak self] style in
                    guard let self else { return false }
                    return await self.exportDiffGIFToDesk(before: before, after: after, style: style) != nil
                }
            ),
            localize: localize,
            onClose: { [weak self] in
                guard let self else { return }
                self.headlessPinCount = max(0, self.headlessPinCount - 1)
                if let removed = self.pinnedWindows.removeValue(forKey: id) {
                    removed.orderOut(nil)
                    removed.close()
                }
            }
        )
        let offset = CGFloat(pinnedWindows.count % 6) * 24
        if offset > 0 {
            window.setFrameOrigin(NSPoint(x: window.frame.origin.x + offset, y: window.frame.origin.y - offset))
        }
        pinnedWindows[id] = window
        window.orderFrontRegardless()
    }

    /// Exports an animated Before/After comparison GIF (`CAP-P3-01`) directly into Weave Desk & Pasteboard.
    @discardableResult
    public func exportDiffGIFToDesk(
        before: CGImage,
        after: CGImage,
        style: CaptureDiffGIFStyle = .curtainWipe
    ) async -> WeaveAsset? {
        guard isAvailable else { return nil }
        let gifData = await Task.detached(priority: .userInitiated) {
            CaptureDiffCurtainEngine.exportDiffGIF(before: before, after: after, style: style)
        }.value
        guard isAvailable, !Task.isCancelled, let gifData else {
            return nil
        }
        return await publishRecordingOrAnimationBlob(
            data: gifData,
            fileExtension: "gif",
            kind: .image,
            titlePrefix: "Diff",
            pixelWidth: max(before.width, after.width),
            pixelHeight: max(before.height, after.height),
            fingerprintPrefix: "capture-diff-gif"
        )
    }

    /// Publishes an offline GIF / MP4 capture asset into Weave Desk & triggers `onAssetCollected` (`CAP-P3-01`, `CAP-P3-04`).
    @discardableResult
    public func publishRecordingOrAnimationBlob(
        data: Data,
        fileExtension: String,
        kind: AssetKind,
        titlePrefix: String,
        pixelWidth: Int,
        pixelHeight: Int,
        fingerprintPrefix: String,
        title: String? = nil,
        scopes: Set<RetentionScope>? = nil,
        sourceBundleID: String? = nil,
        sourceRegion: CaptureRegion? = nil,
        recordingResult: CaptureRecordingResult? = nil
    ) async -> WeaveAsset? {
        guard isAvailable, !isMistActive, !Task.isCancelled, !data.isEmpty else { return nil }
        let generation = lifecycleGeneration
        let repository = repository
        let scopes = scopes ?? copyCaptureScopes()
        let blobID = UUID()
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let now = Date()
        let cleanExt = ManagedBlobStore.sanitizeExtension(fileExtension)
        let indexedTitle = title ?? "\(titlePrefix) \(pixelWidth) × \(pixelHeight) \(cleanExt.uppercased())"
        let asset = WeaveAsset(
            id: UUID(),
            kind: kind,
            scopes: scopes,
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: cleanExt),
            contentFingerprint: "\(fingerprintPrefix):\(digest)",
            sourceBundleID: sourceBundleID ?? Bundle.main.bundleIdentifier,
            isPinned: false,
            sourceAvailability: .available,
            byteCount: Int64(data.count),
            createdAt: now,
            updatedAt: now,
            customAlias: title
        )
        let taskID = UUID()
        let completed = Task { @MainActor [weak self] () -> WeaveAsset? in
            guard let self else { return nil }
            defer { self.completedCaptureTasks.removeValue(forKey: taskID) }
            guard self.isAvailable, !self.isMistActive,
                  self.lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            do {
                guard let stored = try await repository.publishManagedAssets([
                    .init(
                        asset: asset,
                        title: indexedTitle,
                        searchText: "\(indexedTitle) screenshot capture \(cleanExt)",
                        blobData: data
                    )
                ]).first else {
                    return nil
                }
                guard self.isAvailable, !self.isMistActive,
                      self.lifecycleGeneration == generation, !Task.isCancelled else { return stored }
                self.lastRecordedCaptureAssetID = stored.id
                let format: CaptureRecordingFormat = cleanExt == "gif" ? .gif : .mp4
                let result = recordingResult ?? CaptureRecordingResult(
                    format: format, data: data, pixelWidth: pixelWidth, pixelHeight: pixelHeight,
                    durationSeconds: 0, frameCount: 0
                )
                if let recordingPasteboardWriter = self.recordingPasteboardWriter {
                    if recordingPasteboardWriter(stored, data) {
                        self.lastErrorMessage = nil
                    } else {
                        self.lastErrorMessage = self.localize("capture.copy.failed")
                        if self.presentsOverlays, NSApp != nil {
                            JadeToastPresenter.shared.show(self.localize("capture.copy.failed"), tone: .warning)
                        }
                    }
                }
                self.onRecordingHistoryRecorded?(stored, result)
                if scopes.contains(.deskResident) {
                    self.lastCollectedAssetID = stored.id
                    let resolvedRegion: CaptureRegion
                    if let sourceRegion {
                        resolvedRegion = sourceRegion
                    } else {
                        let bounds = CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight))
                        resolvedRegion = CaptureRegion(
                            displayID: 0,
                            globalPointsRect: bounds,
                            displayLocalSourceRect: bounds,
                            pixelWidth: pixelWidth,
                            pixelHeight: pixelHeight,
                            backingScaleFactor: 2.0
                        )
                    }
                    self.onAssetCollected?(stored, resolvedRegion)
                }
                return stored
            } catch {
                guard self.isAvailable, self.lifecycleGeneration == generation, !Task.isCancelled else { return nil }
                self.lastErrorMessage = LogRedactor.redact(error.localizedDescription)
                return nil
            }
        }
        completedCaptureTasks[taskID] = completed
        return await completed.value
    }

    isolated deinit {
        shutDown()
    }
}
