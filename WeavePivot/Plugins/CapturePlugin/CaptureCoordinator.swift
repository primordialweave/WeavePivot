import AppKit
import ApplicationServices
import CryptoKit
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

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
    @ObservationIgnored let pasteboardWriter: @MainActor (Data, CGImage) -> Void
    @ObservationIgnored let textPasteboardWriter: @MainActor (String) -> Void
    @ObservationIgnored let localize: (String) -> String
    @ObservationIgnored let presentsOverlays: Bool
    @ObservationIgnored public var shouldIncludeClipboardScopeOnCopy: (@MainActor () -> Bool)?
    @ObservationIgnored public var onCaptureHistoryRecorded: (@MainActor (WeaveAsset, CaptureOutput) -> Void)?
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
    /// Auto-dismiss seconds for Quick Access corner cards (`0` = manual close, `CAP-P1-06`).
    @ObservationIgnored public var quickAccessAutoDismissSeconds: Int = 0 {
        didSet { quickAccessStack.autoDismissSeconds = max(0, quickAccessAutoDismissSeconds) }
    }
    /// Configurable encoding & capture output options (`CAP-P0-05`, `CAP-P1-02`, `CAP-P1-07`).
    @ObservationIgnored public var outputOptions = CaptureOutputOptions()
    /// Custom sensitive regex patterns shared with Privacy settings for Jade Smart Redact (`CAP-P2-01`).
    @ObservationIgnored public var sensitiveRegexPatterns: [String] = []

    @ObservationIgnored var isSelectionOverlayActive = false
    @ObservationIgnored var isPreviewOverlayActive = false
    @ObservationIgnored var isAnnotationOverlayActive = false
    @ObservationIgnored var isPermissionOverlayActive = false
    @ObservationIgnored var isScrollingCapturePendingSelection = false
    @ObservationIgnored var pendingScrollingDirection: CaptureScrollDirection = .vertical
    @ObservationIgnored var isQuickRecordingPendingSelection = false
    @ObservationIgnored var pendingRecordingOptions = CaptureRecordingOptions()
    @ObservationIgnored var activeRecorderSession: CaptureQuickRecorderSession?
    @ObservationIgnored var recordingHUDPanel: CaptureRecordingHUDPanel?
    public internal(set) var lastRecordingResult: CaptureRecordingResult?
    @ObservationIgnored var activeScrollingStitcher: CaptureScrollStitcher?
    @ObservationIgnored var activeScrollingRegion: CaptureRegion?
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
    @ObservationIgnored var captureTask: Task<Void, Never>?
    @ObservationIgnored var collectionTask: Task<WeaveAsset?, Never>?
    @ObservationIgnored public var autoIndexCapturesInBackground: Bool = true
    @ObservationIgnored var backgroundIndexTasks: [UUID: Task<Void, Never>] = [:]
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
        pasteboardWriter: @escaping @MainActor (Data, CGImage) -> Void = CaptureCoordinator.defaultPasteboardWrite,
        textPasteboardWriter: @escaping @MainActor (String) -> Void = CaptureCoordinator.defaultTextPasteboardWrite,
        localize: @escaping (String) -> String = { $0 },
        presentsOverlays: Bool = true
    ) {
        self.repository = repository
        self.taskEngine = taskEngine
        self.permissionProvider = permissionProvider
        self.capturer = capturer
        self.textRecognizer = textRecognizer
        self.pasteboardWriter = pasteboardWriter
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
        !closedPinnedSnapshots.isEmpty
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
        presentSelectionOverlays()
        return session.phase
    }

    /// Starts lightweight native region/window Quick Recording (`MP4` / `GIF`, click ripples, keystroke badges, head/tail trim) (`CAP-P3-04`).
    @discardableResult
    public func beginQuickRecording(options: CaptureRecordingOptions = CaptureRecordingOptions()) -> CapturePhase {
        guard isAvailable else { return session.phase }
        if activeRecorderSession?.isActive == true {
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
        presentSelectionOverlays()
        return session.phase
    }

    /// Starts the live `SCStream` recording session over `globalRect` (or `windowID`) with a floating Liquid Celadon HUD (`CAP-P3-04`).
    public func startQuickRecordingSession(
        globalRect: CGRect,
        windowID: CGWindowID? = nil,
        displays: [CaptureDisplayGeometry]
    ) {
        isQuickRecordingPendingSelection = false
        dismissSelectionOverlays()
        guard case .success(let region) = CaptureSelectionGeometry.resolveRegion(globalRect: globalRect, displays: displays) else {
            session.cancelOrDismiss()
            return
        }
        let recorder = CaptureQuickRecorderSession(options: pendingRecordingOptions)
        activeRecorderSession = recorder
        if presentsOverlays, NSApp != nil {
            let panel = CaptureRecordingHUDPanel(
                state: recorder.hudState,
                localize: localize,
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
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await recorder.start(region: region, windowID: windowID)
            } catch {
                self.lastErrorMessage = LogRedactor.redact(error.localizedDescription)
                await self.cancelQuickRecording()
            }
        }
    }

    /// Finishes the active Quick Recording, saves MP4/GIF to Desk + Quick Access, and stores `lastRecordingResult` for optional head/tail trimming (`CAP-P3-04`).
    @discardableResult
    public func finishQuickRecording() async -> WeaveAsset? {
        dismissRecordingHUD()
        guard let recorder = activeRecorderSession else { return nil }
        activeRecorderSession = nil
        guard let result = await recorder.stopAndFinalize() else {
            session.cancelOrDismiss()
            return nil
        }
        lastRecordingResult = result
        let assetKind: AssetKind = result.format == .gif ? .image : .file
        let stored = await publishRecordingOrAnimationBlob(
            data: result.data,
            fileExtension: result.format.fileExtension,
            kind: assetKind,
            titlePrefix: "Recording",
            pixelWidth: result.pixelWidth,
            pixelHeight: result.pixelHeight,
            fingerprintPrefix: "capture-rec-\(result.format.rawValue)"
        )
        session.cancelOrDismiss()
        return stored
    }

    /// Cancels an active Quick Recording and discards temporary buffers (`CAP-P3-04`).
    public func cancelQuickRecording() async {
        dismissRecordingHUD()
        if let recorder = activeRecorderSession {
            activeRecorderSession = nil
            await recorder.cancel()
        }
        session.cancelOrDismiss()
    }

    /// Trims the most recent Quick Recording (GIF or MP4) to `[startFraction...endFraction]` and publishes the trimmed clip to Desk (`CAP-P3-04`).
    @discardableResult
    public func trimLastRecording(range: CaptureRecordingTrimRange) async -> WeaveAsset? {
        guard isAvailable, let latest = lastRecordingResult else { return nil }
        let trimmedData: Data?
        switch latest.format {
        case .gif:
            let sourceData = latest.data
            trimmedData = await Task.detached(priority: .userInitiated) {
                CaptureRecordingTrimmer.trimGIF(data: sourceData, range: range)
            }.value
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
                    return try Data(contentsOf: tmpOut, options: .mappedIfSafe)
                }.value
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
                return nil
            }
        }
        guard let trimmedData, !trimmedData.isEmpty else { return nil }
        let updatedResult = CaptureRecordingResult(
            format: latest.format,
            data: trimmedData,
            pixelWidth: latest.pixelWidth,
            pixelHeight: latest.pixelHeight,
            durationSeconds: latest.durationSeconds * max(0.05, range.endFraction - range.startFraction),
            frameCount: latest.frameCount,
            previewImageData: latest.previewImageData
        )
        lastRecordingResult = updatedResult
        return await publishRecordingOrAnimationBlob(
            data: trimmedData,
            fileExtension: latest.format.fileExtension,
            kind: latest.format == .gif ? .image : .file,
            titlePrefix: "Trimmed",
            pixelWidth: latest.pixelWidth,
            pixelHeight: latest.pixelHeight,
            fingerprintPrefix: "capture-rec-trim-\(latest.format.rawValue)"
        )
    }

    func dismissRecordingHUD() {
        recordingHUDPanel?.orderOut(nil)
        recordingHUDPanel?.close()
        recordingHUDPanel = nil
    }

    /// Reopens the most recently closed pinned screenshot with its saved zoom, opacity, and frame (`CAP-P2-04`, `O-01`).
    @discardableResult
    public func reopenLastClosedPin() -> Bool {
        guard isAvailable, let snapshot = closedPinnedSnapshots.popLast() else { return false }
        presentPinnedWindow(image: snapshot.image, restoreState: snapshot.restoreState)
        return true
    }

    /// Pins a dual-image Diff Curtain comparison window (`CAP-P3-01`) with interactive divider, blend mode & animated GIF export.
    public func pinDiffComparison(before: CGImage, after: CGImage) {
        guard isAvailable else { return }
        let beforeNS = NSImage(cgImage: before, size: NSSize(width: before.width, height: before.height))
        let afterNS = NSImage(cgImage: after, size: NSSize(width: after.width, height: after.height))
        if !presentsOverlays {
            headlessPinCount += 1
            return
        }
        let id = UUID()
        let window = JadePinnedWindow(
            payload: .diffComparison(
                before: beforeNS,
                after: afterNS,
                onExportGIF: { [weak self] style in
                    Task { @MainActor [weak self] in
                        _ = await self?.exportDiffGIFToDesk(before: before, after: after, style: style)
                    }
                }
            ),
            localize: localize,
            onClose: { [weak self] in
                guard let self else { return }
                self.pinnedWindows.removeValue(forKey: id)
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
        guard let gifData = CaptureDiffCurtainEngine.exportDiffGIF(before: before, after: after, style: style) else {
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
        fingerprintPrefix: String
    ) async -> WeaveAsset? {
        guard isAvailable, !data.isEmpty else { return nil }
        let blobID = UUID()
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let now = Date()
        let cleanExt = ManagedBlobStore.sanitizeExtension(fileExtension)
        let title = "\(titlePrefix) \(pixelWidth) × \(pixelHeight) \(cleanExt.uppercased())"
        let asset = WeaveAsset(
            id: UUID(),
            kind: kind,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: cleanExt),
            contentFingerprint: "\(fingerprintPrefix):\(digest)",
            sourceBundleID: Bundle.main.bundleIdentifier,
            isPinned: false,
            sourceAvailability: .available,
            byteCount: Int64(data.count),
            createdAt: now,
            updatedAt: now
        )
        do {
            guard let stored = try await repository.publishManagedAssets([
                .init(
                    asset: asset,
                    title: title,
                    searchText: "\(title) screenshot capture \(cleanExt)",
                    blobData: data
                )
            ]).first else {
                return nil
            }
            let region = CaptureRegion(
                displayID: 0,
                globalPointsRect: CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)),
                displayLocalSourceRect: CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)),
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                backingScaleFactor: 2.0
            )
            onAssetCollected?(stored, region)
            return stored
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    isolated deinit {
        shutDown()
    }
}
