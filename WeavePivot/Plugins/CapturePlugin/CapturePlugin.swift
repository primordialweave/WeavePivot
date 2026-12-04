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
    public private(set) var session = CaptureSession()
    public private(set) var permissionState: PermissionState
    public private(set) var lastOutput: CaptureOutput?
    public private(set) var lastCollectedAssetID: UUID?
    public private(set) var lastRecordedCaptureAssetID: UUID?
    public private(set) var lastErrorMessage: String?
    public private(set) var lastCapturedGlobalRect: CGRect?

    @ObservationIgnored public private(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let permissionProvider: any ScreenCapturePermissionProviding
    @ObservationIgnored public let capturer: any ScreenRegionCapturing
    @ObservationIgnored public let textRecognizer: any TextRecognizing
    @ObservationIgnored private let pasteboardWriter: @MainActor (Data, CGImage) -> Void
    @ObservationIgnored private let textPasteboardWriter: @MainActor (String) -> Void
    @ObservationIgnored private let localize: (String) -> String
    @ObservationIgnored private let presentsOverlays: Bool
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

    @ObservationIgnored private var isSelectionOverlayActive = false
    @ObservationIgnored private var isPreviewOverlayActive = false
    @ObservationIgnored private var isAnnotationOverlayActive = false
    @ObservationIgnored private var isPermissionOverlayActive = false
    @ObservationIgnored private var isScrollingCapturePendingSelection = false
    @ObservationIgnored private var pendingScrollingDirection: CaptureScrollDirection = .vertical
    @ObservationIgnored private var isQuickRecordingPendingSelection = false
    @ObservationIgnored private var pendingRecordingOptions = CaptureRecordingOptions()
    @ObservationIgnored private var activeRecorderSession: CaptureQuickRecorderSession?
    @ObservationIgnored private var recordingHUDPanel: CaptureRecordingHUDPanel?
    public private(set) var lastRecordingResult: CaptureRecordingResult?
    @ObservationIgnored private var activeScrollingStitcher: CaptureScrollStitcher?
    @ObservationIgnored private var activeScrollingRegion: CaptureRegion?
    @ObservationIgnored private let scrollingHUDState = CaptureScrollingHUDState()
    @ObservationIgnored private var scrollingHUDPanel: CaptureScrollingHUDPanel?
    @ObservationIgnored private var scrollingTask: Task<Void, Never>?
    @ObservationIgnored private var closedPinnedSnapshots: [(image: NSImage, restoreState: JadePinnedWindowRestoreState?)] = []
    @ObservationIgnored private var selectionWindows: [CaptureSelectionWindow] = []
    @ObservationIgnored private var selectionSharedState: CaptureSelectionSharedState?
    @ObservationIgnored private var activeSelectionGeometries: [CaptureDisplayGeometry] = []
    @ObservationIgnored private var activeInlineSelectionRect: CGRect?
    @ObservationIgnored private var activeInlineWindowID: CGWindowID?
    @ObservationIgnored private let inlineAnnotationState = CaptureInlineAnnotationState()
    @ObservationIgnored private var inlineCanvasPanel: CaptureInlineCanvasOverlayPanel?
    @ObservationIgnored private var inlineToolbarPanel: CaptureInlineToolbarPanel?
    @ObservationIgnored private var countdownPanel: CaptureCountdownPanel?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var frozenSnapshot: CaptureFrozenSnapshot?
    @ObservationIgnored private var freezeTask: Task<Void, Never>?
    @ObservationIgnored private lazy var quickAccessStack = CaptureQuickAccessStackManager(
        presentsOverlays: presentsOverlays,
        localize: localize
    )
    @ObservationIgnored private var editingQuickAccessCardID: UUID?
    @ObservationIgnored private var annotationWindow: CaptureAnnotationWindow?
    @ObservationIgnored private var permissionWindow: CapturePermissionWindow?
    @ObservationIgnored private var lastOriginalOutput: CaptureOutput?
    @ObservationIgnored private var lastAnnotationDocument = CaptureAnnotationDocument()
    @ObservationIgnored private var pinnedWindows: [UUID: JadePinnedWindow] = [:]
    @ObservationIgnored private var headlessPinCount: Int = 0
    @ObservationIgnored private var escapeMonitor: Any?
    @ObservationIgnored private var captureGeneration: UInt64 = 0
    @ObservationIgnored private var captureTask: Task<Void, Never>?
    @ObservationIgnored private var collectionTask: Task<WeaveAsset?, Never>?
    @ObservationIgnored public var autoIndexCapturesInBackground: Bool = true
    @ObservationIgnored private var backgroundIndexTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var isAvailable = true
    @ObservationIgnored private var lifecycleGeneration: UInt64 = 0
    @ObservationIgnored private var pinGeneration: UInt64 = 0
    @ObservationIgnored private var ocrTaskIDs: Set<UUID> = []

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

    private var effectivePostSelectionMode: CapturePostSelectionMode {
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

    private func dismissRecordingHUD() {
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

    /// Silently indexes OCR text, QR payloads, and source App name into SQLite FTS5 (`CAP-P3-02`).
    /// Always runs on the rendered (post-redaction) image so redacted secrets never enter search history.
    public func indexCaptureAssetInBackground(asset: WeaveAsset, renderedImage: CGImage) {
        guard isAvailable, autoIndexCapturesInBackground, asset.kind == .image else { return }
        backgroundIndexTasks[asset.id]?.cancel()
        let repo = repository
        let bundleID = asset.sourceBundleID
        let assetID = asset.id
        let appName = bundleID.flatMap { id -> String? in
            let info = SourceAppMetadataResolver.shared.resolve(bundleID: id, fallbackName: "")
            return info.displayName.isEmpty ? nil : info.displayName
        }
        backgroundIndexTasks[assetID] = Task(priority: .utility) { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    self?.backgroundIndexTasks.removeValue(forKey: assetID)
                }
            }
            let analysis = await CaptureVisionIntelligenceEngine.analyze(image: renderedImage)
            guard !Task.isCancelled else { return }
            let payload = CaptureSearchIndexBuilder.buildPayload(
                from: analysis,
                sourceBundleID: bundleID,
                sourceAppName: appName
            )
            guard !payload.isEmpty else { return }
            if let updated = try? await repo.updateImageOCRText(id: assetID, ocrText: payload),
               !Task.isCancelled {
                await MainActor.run { [weak self] in
                    self?.onAssetMetadataIndexed?(updated)
                }
            }
        }
    }

    /// Scans a screenshot offline for secrets, PII, and faces using shared privacy rules (`CAP-P2-01`).
    public func smartRedactCandidates(for image: CGImage) async -> [CaptureRedactionCandidate] {
        await CaptureSmartRedactEngine.detectCandidates(in: image, customPatterns: sensitiveRegexPatterns)
    }

    /// Runs offline Vision block OCR (cleaned via `OCRTextCleaner`), TSV table detection & QR/barcode scan (`CAP-P2-05`).
    public func analyzeVisionIntelligence(for image: CGImage) async -> CaptureVisionAnalysisResult {
        await CaptureVisionIntelligenceEngine.analyze(image: image)
    }

    /// Lifts the salient foreground subject onto a transparent PNG and publishes it into Weave Desk + Pasteboard (`CAP-P2-05`).
    @discardableResult
    public func extractForegroundSubjectToDesk(from image: CGImage, sourceBundleID: String? = nil) async -> WeaveAsset? {
        guard isAvailable else { return nil }
        do {
            let cutout = try await CaptureVisionIntelligenceEngine.extractForegroundSubject(from: image)
            let pngData = try SystemScreenCaptureBroker.encodePNG(from: cutout)
            let region = CaptureRegion(
                displayID: 0,
                globalPointsRect: CGRect(x: 0, y: 0, width: CGFloat(cutout.width), height: CGFloat(cutout.height)),
                displayLocalSourceRect: CGRect(x: 0, y: 0, width: CGFloat(cutout.width), height: CGFloat(cutout.height)),
                pixelWidth: cutout.width,
                pixelHeight: cutout.height,
                backingScaleFactor: 2.0
            )
            let output = CaptureOutput(
                region: region,
                pngData: pngData,
                cgImage: cutout,
                format: .png,
                sourceBundleID: sourceBundleID
            )
            pasteboardWriter(pngData, cutout)
            return await collectCaptureToDesk(output, generation: captureGeneration)
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    /// Starts a cancellable self-timer countdown (`3/5/10 s`) before freezing the screen (`CAP-P1-02`).
    public func beginDelayedCapture(seconds: Int? = nil) {
        guard isAvailable else { return }
        let duration = max(1, min(15, seconds ?? delaySeconds))
        cancelTransientCaptureSession()

        let state = permissionProvider.currentPermissionState()
        permissionState = state
        guard state == .granted else {
            session.beginSelection(hasPermission: false)
            presentPermissionExplainer(for: state)
            return
        }

        let generation = captureGeneration
        let model = CaptureCountdownModel(remainingSeconds: duration)
        if presentsOverlays, NSApp != nil {
            let panel = CaptureCountdownPanel(model: model, localize: localize) { [weak self] in
                self?.cancelOrDismiss()
            }
            countdownPanel = panel
            panel.orderFrontRegardless()
            installEscapeMonitor()
        }

        countdownTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for remaining in stride(from: duration, through: 1, by: -1) {
                guard !Task.isCancelled, self.captureGeneration == generation else { return }
                model.remainingSeconds = remaining
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled, self.captureGeneration == generation else { return }
            self.dismissCountdownPanel()
            _ = self.beginInteractiveCapture()
        }
    }

    public func recheckPermissionAndStartIfGranted() {
        guard isAvailable else { return }
        let state = permissionProvider.currentPermissionState()
        permissionState = state
        if state == .granted {
            dismissPermissionWindow()
            _ = beginInteractiveCapture()
        } else {
            presentPermissionExplainer(for: state)
        }
    }

    public func requestPermissionPrompt() {
        guard isAvailable else { return }
        let granted = permissionProvider.requestPermission()
        permissionState = granted ? .granted : .denied
        if granted {
            dismissPermissionWindow()
            _ = beginInteractiveCapture()
        } else {
            presentPermissionExplainer(for: permissionState)
        }
    }

    public func openPermissionSettings() {
        guard isAvailable else { return }
        permissionProvider.openScreenRecordingSettings()
    }

    /// Passively syncs Screen Recording permission state (e.g., when returning from System Settings)
    /// without downgrading an explicit `.denied` banner back to `.notDetermined`.
    public func refreshPermissionState() {
        guard isAvailable else { return }
        let state = permissionProvider.currentPermissionState()
        if state == .granted {
            permissionState = .granted
            if isPermissionOverlayActive {
                dismissPermissionWindow()
            }
            if case .permissionRequired = session.phase {
                session.cancelOrDismiss()
            }
        } else if permissionState == .granted {
            permissionState = state
        }
    }

    /// Installs a pre-captured frozen snapshot (used both after live freeze and by deterministic unit tests).
    public func installFrozenSnapshotForTesting(_ snapshot: CaptureFrozenSnapshot?) {
        frozenSnapshot = snapshot
    }

    /// Completes single- or cross-display region selection against explicit display geometries
    /// (also used by deterministic unit tests, `CAP-P0-01`, `CAP-P0-02`).
    public func completeSelection(
        globalRect: CGRect,
        displays: [CaptureDisplayGeometry],
        windowID: CGWindowID? = nil
    ) async {
        guard !Task.isCancelled, let task = startCapture(globalRect: globalRect, windowID: windowID, displays: displays) else { return }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    @discardableResult
    private func startCapture(
        globalRect: CGRect,
        windowID: CGWindowID?,
        displays: [CaptureDisplayGeometry]
    ) -> Task<Void, Never>? {
        guard isAvailable, captureTask == nil, collectionTask == nil else { return nil }
        let activeFrozen = frozenSnapshot
        dismissSelectionOverlays()
        guard case .success(let plan) = CaptureSelectionGeometry.resolveCompositionPlan(
            globalRect: globalRect,
            displays: displays
        ) else {
            session.cancelOrDismiss()
            return nil
        }
        lastCapturedGlobalRect = globalRect
        session.commitSelection(plan.primaryRegion)
        let generation = captureGeneration
        let options = outputOptions
        let task = Task { [weak self] in
            guard let self else { return }
            await self.executeCapture(
                plan: plan,
                windowID: windowID,
                frozenSnapshot: activeFrozen,
                options: options,
                generation: generation
            )
        }
        captureTask = task
        return task
    }

    private func executeCapture(
        plan: CaptureCompositionPlan,
        windowID: CGWindowID?,
        frozenSnapshot: CaptureFrozenSnapshot?,
        options: CaptureOutputOptions,
        generation: UInt64
    ) async {
        defer {
            if captureGeneration == generation {
                captureTask = nil
            }
        }
        do {
            let output: CaptureOutput
            if let windowID,
               let windowCapture = try? await capturer.captureWindow(
                   windowID: windowID,
                   backingScaleFactor: plan.targetScaleFactor,
                   options: options
               ) {
                output = windowCapture
            } else if let frozenSnapshot,
                      frozenSnapshot.covers(plan: plan),
                      let composed = CaptureImageCompositor.compose(
                          plan: plan,
                          frozenFramesByDisplayID: frozenSnapshot.framesByDisplayID
                      ) {
                try Task.checkCancellation()
                let sourceBundleID = CaptureSelectionGeometry.resolveSourceBundleID(
                    for: plan.globalPointsRect,
                    windows: frozenSnapshot.windowHints,
                    excludingBundleID: Bundle.main.bundleIdentifier
                )
                output = try SystemScreenCaptureBroker.finalizeOutput(
                    cgImage: composed,
                    region: plan.primaryRegion,
                    options: options,
                    sourceBundleID: sourceBundleID
                )
            } else {
                if presentsOverlays {
                    try await Task.sleep(for: .milliseconds(30))
                }
                output = try await capturer.captureComposition(plan: plan, options: options)
            }

            try Task.checkCancellation()
            guard captureGeneration == generation else { return }
            playShutterFeedbackIfEnabled()
            lastOutput = output
            lastOriginalOutput = output
            lastAnnotationDocument = CaptureAnnotationDocument()

            if effectivePostSelectionMode == .autoHangWeft {
                let collected = await collectCaptureToDesk(output, generation: generation)
                try Task.checkCancellation()
                guard captureGeneration == generation else { return }
                if collected != nil {
                    pasteboardWriter(output.pngData, output.cgImage)
                    session.cancelOrDismiss()
                    return
                }
            }
            session.finishCapture(output.region)
            presentQuickAccessCard(output: output, originalOutput: output, document: CaptureAnnotationDocument())
        } catch {
            guard captureGeneration == generation else { return }
            if error is CancellationError || Task.isCancelled {
                cancelOrDismiss()
                return
            }
            let state = permissionProvider.currentPermissionState()
            permissionState = state
            if state != .granted {
                session.beginSelection(hasPermission: false)
                presentPermissionExplainer(for: state)
                return
            }
            let message = LogRedactor.redact(error.localizedDescription)
            lastErrorMessage = message
            session.failCapture(message)
        }
    }

    // MARK: - Default 1-Step In-Place Inline Annotation Stage (`CAP-P1-03`)

    internal func presentInlineAnnotationStage(
        globalRect: CGRect,
        windowID: CGWindowID?,
        displays: [CaptureDisplayGeometry]
    ) {
        activeSelectionGeometries = displays
        activeInlineSelectionRect = globalRect
        activeInlineWindowID = windowID
        lastCapturedGlobalRect = globalRect

        inlineAnnotationState.reset()
        inlineAnnotationState.isWindowCaptureEligible = (windowID != nil)
        refreshInlineBaseSlice(for: globalRect, displays: displays)

        guard presentsOverlays, NSApp != nil else { return }

        if inlineCanvasPanel == nil {
            inlineCanvasPanel = CaptureInlineCanvasOverlayPanel(state: inlineAnnotationState, localize: localize)
        }
        inlineCanvasPanel?.updateSelectionFrame(globalRect)
        inlineCanvasPanel?.orderFrontRegardless()

        if inlineToolbarPanel == nil {
            inlineToolbarPanel = CaptureInlineToolbarPanel(
                state: inlineAnnotationState,
                localize: localize,
                onToolChanged: { [weak self] in
                    guard let self, let rect = self.activeInlineSelectionRect else { return }
                    self.inlineCanvasPanel?.updateSelectionFrame(rect)
                    self.inlineToolbarPanel?.refreshSize()
                },
                onCopyAndDone: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .copy) }
                },
                onCollectToDesk: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .collectToDesk) }
                },
                onSave: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .save) }
                },
                onPin: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .pin) }
                },
                onOCR: { [weak self] in
                    Task { @MainActor [weak self] in await self?.commitInlineCapture(action: .ocr) }
                },
                onCancel: { [weak self] in
                    self?.cancelOrDismiss()
                }
            )
        }
        inlineToolbarPanel?.reposition(around: globalRect)
        inlineToolbarPanel?.orderFrontRegardless()
    }

    private func handleInlineSelectionAdjusted(_ globalRect: CGRect, displays: [CaptureDisplayGeometry]) {
        activeInlineSelectionRect = globalRect
        activeInlineWindowID = nil
        lastCapturedGlobalRect = globalRect
        inlineAnnotationState.cancelCrop()
        inlineAnnotationState.isWindowCaptureEligible = false
        refreshInlineBaseSlice(for: globalRect, displays: displays)
        inlineCanvasPanel?.updateSelectionFrame(globalRect)
        inlineToolbarPanel?.reposition(around: globalRect)
    }

    private func refreshInlineBaseSlice(for globalRect: CGRect, displays: [CaptureDisplayGeometry]) {
        guard let frozen = frozenSnapshot,
              case .success(let plan) = CaptureSelectionGeometry.resolveCompositionPlan(globalRect: globalRect, displays: displays),
              frozen.covers(plan: plan),
              let composed = CaptureImageCompositor.compose(
                  plan: plan,
                  frozenFramesByDisplayID: frozen.framesByDisplayID
              ) else {
            return
        }
        inlineAnnotationState.baseImage = composed
        inlineAnnotationState.selectionSizeLabel = "\(composed.width) × \(composed.height) px"
    }

    internal enum InlineCommitAction {
        case copy
        case collectToDesk
        case save
        case pin
        case ocr
    }

    internal func commitInlineCapture(action: InlineCommitAction) async {
        guard let globalRect = activeInlineSelectionRect else { return }
        if inlineAnnotationState.cropSession.canApply {
            _ = inlineAnnotationState.confirmCrop()
        } else {
            inlineAnnotationState.cancelCrop()
        }
        let displays = activeSelectionGeometries.isEmpty ? currentScreenGeometries() : activeSelectionGeometries
        let document = inlineAnnotationState.document
        let windowID = document.isEmpty ? activeInlineWindowID : nil
        let activeFrozen = frozenSnapshot
        let options = outputOptions
        let generation = captureGeneration

        dismissSelectionOverlays()
        guard case .success(let plan) = CaptureSelectionGeometry.resolveCompositionPlan(
            globalRect: globalRect,
            displays: displays
        ) else {
            session.cancelOrDismiss()
            return
        }
        lastCapturedGlobalRect = globalRect

        do {
            let baseOutput: CaptureOutput
            if let windowID,
               let windowCapture = try? await capturer.captureWindow(
                   windowID: windowID,
                   backingScaleFactor: plan.targetScaleFactor,
                   options: options
               ) {
                baseOutput = windowCapture
            } else if let activeFrozen,
                      activeFrozen.covers(plan: plan),
                      let composed = CaptureImageCompositor.compose(
                          plan: plan,
                          frozenFramesByDisplayID: activeFrozen.framesByDisplayID
                      ) {
                let sourceBundleID = CaptureSelectionGeometry.resolveSourceBundleID(
                    for: plan.globalPointsRect,
                    windows: activeFrozen.windowHints,
                    excludingBundleID: Bundle.main.bundleIdentifier
                )
                baseOutput = try SystemScreenCaptureBroker.finalizeOutput(
                    cgImage: composed,
                    region: plan.primaryRegion,
                    options: options,
                    sourceBundleID: sourceBundleID
                )
            } else {
                baseOutput = try await capturer.captureComposition(plan: plan, options: options)
            }

            let finalOutput: CaptureOutput
            if document.isEmpty {
                finalOutput = baseOutput
            } else {
                let renderedCG = document.render(onto: baseOutput.cgImage) ?? baseOutput.cgImage
                let updatedRegion = CaptureRegion(
                    displayID: baseOutput.region.displayID,
                    globalPointsRect: baseOutput.region.globalPointsRect,
                    displayLocalSourceRect: baseOutput.region.displayLocalSourceRect,
                    pixelWidth: renderedCG.width,
                    pixelHeight: renderedCG.height,
                    backingScaleFactor: baseOutput.region.backingScaleFactor
                )
                let encoded = try SystemScreenCaptureBroker.encodeImage(
                    from: renderedCG,
                    format: options.format,
                    compressionQuality: options.compressionQuality,
                    stripMetadata: options.stripMetadata
                )
                finalOutput = CaptureOutput(
                    region: updatedRegion,
                    pngData: encoded,
                    cgImage: renderedCG,
                    format: options.format,
                    sourceBundleID: baseOutput.sourceBundleID
                )
            }

            guard captureGeneration == generation else { return }
            playShutterFeedbackIfEnabled()
            lastOriginalOutput = baseOutput
            lastOutput = finalOutput
            lastAnnotationDocument = document

            switch action {
            case .copy:
                pasteboardWriter(finalOutput.pngData, finalOutput.cgImage)
                if presentsOverlays, NSApp != nil {
                    JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                }
                _ = await persistCaptureAsset(finalOutput, scopes: copyCaptureScopes(), generation: generation)
                session.cancelOrDismiss()
            case .collectToDesk:
                pasteboardWriter(finalOutput.pngData, finalOutput.cgImage)
                _ = await persistCaptureAsset(finalOutput, scopes: [.captureHistory, .deskResident], generation: generation)
                if presentsOverlays, NSApp != nil {
                    JadeToastPresenter.shared.show(localize("island.result.collected"), tone: .success)
                }
                session.cancelOrDismiss()
            case .save:
                presentSavePanelForOutput(finalOutput, dismissingCardID: nil)
                session.cancelOrDismiss()
            case .pin:
                let image = NSImage(
                    cgImage: finalOutput.cgImage,
                    size: NSSize(width: finalOutput.region.pixelWidth, height: finalOutput.region.pixelHeight)
                )
                presentPinnedWindow(image: image)
                session.cancelOrDismiss()
            case .ocr:
                _ = await runOCRTask(cgImage: finalOutput.cgImage, inputAssetIDs: [], generation: lifecycleGeneration)
                session.cancelOrDismiss()
            }
        } catch {
            let message = LogRedactor.redact(error.localizedDescription)
            lastErrorMessage = message
            session.failCapture(message)
            if presentsOverlays, NSApp != nil {
                JadeToastPresenter.shared.show(message, tone: .warning)
            }
        }
    }

    // MARK: - Quick Access & Legacy Preview Actions (`CAP-P1-06`)

    public func copyLastCapture() {
        guard let output = lastOutput else { return }
        pasteboardWriter(output.pngData, output.cgImage)
        dismissPreviewPanel()
        session.cancelOrDismiss()
    }

    public func saveLastCapture(to url: URL) throws {
        guard let output = lastOutput else { return }
        try output.pngData.write(to: url, options: .atomic)
        dismissPreviewPanel()
        session.cancelOrDismiss()
    }

    public func presentSavePanelForLastCapture() {
        guard let output = lastOutput else { return }
        presentSavePanelForOutput(output, dismissingCardID: nil)
    }

    private func presentSavePanelForOutput(_ output: CaptureOutput, dismissingCardID: UUID?) {
        let generation = captureGeneration
        let panel = NSSavePanel()
        panel.allowedContentTypes = [output.format.utType]
        panel.canCreateDirectories = true
        let appName = output.sourceBundleID.flatMap { bundleID in
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName
                ?? bundleID.split(separator: ".").last.map(String.init)
        }
        panel.nameFieldStringValue = CaptureFilenameFormatter.format(
            template: filenameTemplate,
            appName: appName,
            pixelWidth: output.region.pixelWidth,
            pixelHeight: output.region.pixelHeight,
            extension: output.format.fileExtension
        )
        if panel.runModal() == .OK, captureGeneration == generation, let url = panel.url {
            do {
                try output.pngData.write(to: url, options: .atomic)
                if let cardID = dismissingCardID {
                    quickAccessStack.dismiss(id: cardID, callbacks: makeQuickAccessCallbacks())
                    isPreviewOverlayActive = !quickAccessStack.isEmpty
                } else {
                    dismissPreviewPanel()
                }
                session.cancelOrDismiss()
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            }
        }
    }

    @discardableResult
    public func collectLastCaptureToDesk() async -> WeaveAsset? {
        guard !Task.isCancelled, captureTask == nil, collectionTask == nil, let output = lastOutput else { return nil }
        lastErrorMessage = nil
        let generation = captureGeneration
        let task = Task { [weak self] in
            await self?.collectCaptureToDesk(output, generation: generation)
        }
        collectionTask = task
        let asset = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard captureGeneration == generation else { return asset }
        collectionTask = nil
        if asset != nil {
            dismissPreviewPanel()
            session.cancelOrDismiss()
        }
        return asset
    }

    @discardableResult
    public func collectCaptureToDesk(_ output: CaptureOutput) async -> WeaveAsset? {
        await collectCaptureToDesk(output, generation: captureGeneration)
    }

    private func copyCaptureScopes() -> Set<RetentionScope> {
        let includeClipboard = shouldIncludeClipboardScopeOnCopy?() ?? true
        return includeClipboard ? [.captureHistory, .clipboardHistory] : [.captureHistory]
    }

    private func collectCaptureToDesk(_ output: CaptureOutput, generation: UInt64) async -> WeaveAsset? {
        await persistCaptureAsset(output, scopes: [.captureHistory, .deskResident], generation: generation)
    }

    private func persistCaptureAsset(
        _ output: CaptureOutput,
        scopes: Set<RetentionScope>,
        generation: UInt64
    ) async -> WeaveAsset? {
        guard isAvailable, captureGeneration == generation, !Task.isCancelled else { return nil }
        let hasProjectEdits = !lastAnnotationDocument.isEmpty
        let originalBase = hasProjectEdits ? (lastOriginalOutput ?? output) : output
        let blobID = UUID()
        do {
            let digest = SHA256.hash(data: originalBase.pngData)
            let fingerprint = digest.map { String(format: "%02x", $0) }.joined()
            let now = Date()
            let formatLabel = output.format.displayName
            let title = "\(output.region.pixelWidth) × \(output.region.pixelHeight) \(formatLabel)"
            let ext = originalBase.format.fileExtension
            let resolvedSource = output.sourceBundleID ?? Bundle.main.bundleIdentifier
            let asset = WeaveAsset(
                id: UUID(),
                kind: .image,
                scopes: scopes,
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: ext),
                contentFingerprint: "capture-png:\(fingerprint)",
                sourceBundleID: resolvedSource,
                isPinned: false,
                sourceAvailability: .available,
                byteCount: Int64(originalBase.pngData.count),
                createdAt: now,
                updatedAt: now
            )
            var stored = try await repository.publishManagedAssets([
                .init(
                    asset: asset,
                    title: title,
                    searchText: "\(title) screenshot capture \(ext)",
                    blobData: originalBase.pngData
                )
            ]).first
            guard captureGeneration == generation, !Task.isCancelled, let initialStored = stored else { return stored }

            if hasProjectEdits, let projectJSON = lastAnnotationDocument.encodedJSON() {
                stored = try await repository.saveCaptureProjectEdit(
                    id: initialStored.id,
                    renderedBlobData: output.pngData,
                    renderedExtension: output.format.fileExtension,
                    projectJSON: projectJSON,
                    now: now
                ) ?? initialStored
            }

            guard captureGeneration == generation, !Task.isCancelled, let finalAsset = stored else { return stored }
            lastRecordedCaptureAssetID = finalAsset.id
            if scopes.contains(.deskResident) {
                lastCollectedAssetID = finalAsset.id
                onAssetCollected?(finalAsset, output.region)
            } else {
                onCaptureHistoryRecorded?(finalAsset, output)
            }
            indexCaptureAssetInBackground(asset: finalAsset, renderedImage: output.cgImage)
            return finalAsset
        } catch {
            guard captureGeneration == generation, !Task.isCancelled else { return nil }
            let message = LogRedactor.redact(error.localizedDescription)
            lastErrorMessage = message
            if !isPreviewOverlayActive {
                session.failCapture(message)
            }
            return nil
        }
    }

    // MARK: - Historical Capture Non-Destructive Project Studio (`CAP-P0-03`, `CAP-P0-04`)

    public func loadEditableProject(for asset: WeaveAsset) async -> CaptureLoadedProject? {
        guard isAvailable, asset.kind == .image else { return nil }
        do {
            guard let record = try await repository.fetchCaptureProject(id: asset.id) else { return nil }
            let originalData = try await repository.readManagedBlob(
                id: record.originalBlobID,
                fileExtension: record.originalBlobExtension
            )
            guard let source = CGImageSourceCreateWithData(originalData as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                return nil
            }
            let doc: CaptureAnnotationDocument
            if let rawJSON = record.projectJSON, let decoded = CaptureAnnotationDocument.decodeJSON(rawJSON) {
                doc = decoded
            } else {
                doc = CaptureAnnotationDocument()
            }
            let format = ImageOutputFormat(rawValue: record.currentBlobExtension.lowercased()) ?? .png
            return CaptureLoadedProject(
                assetID: asset.id,
                originalImage: cgImage,
                document: doc,
                hasSavedEdits: record.hasNonDestructiveEdits,
                currentFormat: format
            )
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func saveEditableProject(
        for asset: WeaveAsset,
        originalImage: CGImage,
        document: CaptureAnnotationDocument,
        options: CaptureOutputOptions? = nil
    ) async -> WeaveAsset? {
        guard isAvailable else { return nil }
        let effectiveOptions = options ?? outputOptions
        do {
            if document.isEmpty {
                return await revertAssetToOriginal(asset)
            }
            let renderedCG = document.render(onto: originalImage) ?? originalImage
            let encoded = try SystemScreenCaptureBroker.encodeImage(
                from: renderedCG,
                format: effectiveOptions.format,
                compressionQuality: effectiveOptions.compressionQuality,
                stripMetadata: effectiveOptions.stripMetadata
            )
            let updated = try await repository.saveCaptureProjectEdit(
                id: asset.id,
                renderedBlobData: encoded,
                renderedExtension: effectiveOptions.format.fileExtension,
                projectJSON: document.encodedJSON()
            )
            if let updated {
                onAssetUpdated?(updated)
                indexCaptureAssetInBackground(asset: updated, renderedImage: renderedCG)
            }
            return updated
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func revertAssetToOriginal(_ asset: WeaveAsset) async -> WeaveAsset? {
        guard isAvailable else { return nil }
        do {
            let updated = try await repository.revertCaptureProjectToOriginal(id: asset.id)
            if let updated {
                onAssetUpdated?(updated)
            }
            return updated
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func exportRenderedCapture(
        originalImage: CGImage,
        document: CaptureAnnotationDocument,
        backingScaleFactor: CGFloat = 2.0,
        options: CaptureOutputOptions,
        suggestedBaseName: String? = nil
    ) -> Bool {
        let renderedCG = document.render(onto: originalImage) ?? originalImage
        let region = CaptureRegion(
            displayID: 0,
            globalPointsRect: CGRect(x: 0, y: 0, width: CGFloat(renderedCG.width), height: CGFloat(renderedCG.height)),
            displayLocalSourceRect: CGRect(x: 0, y: 0, width: CGFloat(renderedCG.width), height: CGFloat(renderedCG.height)),
            pixelWidth: renderedCG.width,
            pixelHeight: renderedCG.height,
            backingScaleFactor: backingScaleFactor
        )
        guard let output = try? SystemScreenCaptureBroker.finalizeOutput(
            cgImage: renderedCG,
            region: region,
            options: options
        ) else {
            return false
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [output.format.utType]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = CaptureFilenameFormatter.format(
            template: filenameTemplate,
            appName: suggestedBaseName,
            pixelWidth: output.region.pixelWidth,
            pixelHeight: output.region.pixelHeight,
            extension: output.format.fileExtension
        )
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try output.pngData.write(to: url, options: .atomic)
            return true
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return false
        }
    }

    // MARK: - OCR & Pinning

    @discardableResult
    public func extractTextFromLastCapture() async -> UUID? {
        guard isAvailable, let output = lastOutput else { return nil }
        dismissPreviewPanel()
        session.cancelOrDismiss()
        return await runOCRTask(cgImage: output.cgImage, inputAssetIDs: [], generation: lifecycleGeneration)
    }

    @discardableResult
    public func extractText(from asset: WeaveAsset) async -> UUID? {
        let generation = lifecycleGeneration
        guard isAvailable, asset.kind == .image,
              case .managedBlob(let blobID, let ext) = asset.payloadLocation,
              let data = try? await repository.readManagedBlob(id: blobID, fileExtension: ext),
              lifecycleGeneration == generation, !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return await runOCRTask(cgImage: cgImage, inputAssetIDs: [asset.id], generation: generation)
    }

    public func pinLastCaptureToScreen() {
        guard let output = lastOutput else { return }
        let image = NSImage(
            cgImage: output.cgImage,
            size: NSSize(width: output.region.pixelWidth, height: output.region.pixelHeight)
        )
        dismissPreviewPanel()
        session.cancelOrDismiss()
        presentPinnedWindow(image: image)
    }

    public func pinAssetToScreen(_ asset: WeaveAsset) async {
        let repository = self.repository
        await pinAssetToScreen(asset) { id, ext in
            try await repository.readManagedBlob(id: id, fileExtension: ext)
        }
    }

    func pinAssetToScreen(_ asset: WeaveAsset, readBlob: (UUID, String) async throws -> Data) async {
        let generation = pinGeneration
        guard isAvailable, asset.kind == .image,
              case .managedBlob(let blobID, let ext) = asset.payloadLocation,
              let data = try? await readBlob(blobID, ext),
              pinGeneration == generation, !Task.isCancelled,
              let image = NSImage(data: data) else {
            return
        }
        presentPinnedWindow(image: image)
    }

    public func closeAllPinnedWindows() {
        pinGeneration &+= 1
        headlessPinCount = 0
        for window in pinnedWindows.values {
            window.orderOut(nil)
            window.close()
        }
        pinnedWindows.removeAll()
    }

    /// Cancels active capture overlays while preserving stacked Quick Access cards when starting a new capture.
    private func cancelTransientCaptureSession() {
        captureGeneration &+= 1
        isScrollingCapturePendingSelection = false
        isQuickRecordingPendingSelection = false
        dismissRecordingHUD()
        if let recorder = activeRecorderSession {
            activeRecorderSession = nil
            Task { @MainActor in await recorder.cancel() }
        }
        freezeTask?.cancel()
        freezeTask = nil
        countdownTask?.cancel()
        countdownTask = nil
        scrollingTask?.cancel()
        scrollingTask = nil
        captureTask?.cancel()
        collectionTask?.cancel()
        captureTask = nil
        collectionTask = nil
        frozenSnapshot = nil
        dismissCountdownPanel()
        dismissScrollingHUD()
        dismissSelectionOverlays()
        dismissAnnotationWindow()
        dismissPermissionWindow()
        session.cancelOrDismiss()
    }

    public func cancelOrDismiss() {
        cancelTransientCaptureSession()
        lastOutput = nil
        lastOriginalOutput = nil
        lastAnnotationDocument = CaptureAnnotationDocument()
        lastErrorMessage = nil
        dismissPreviewPanel()
    }

    public func replaceRepository(_ repository: SQLiteAssetRepository) {
        self.repository = repository
    }

    public func shutDown() {
        isAvailable = false
        for task in backgroundIndexTasks.values {
            task.cancel()
        }
        backgroundIndexTasks.removeAll()
        lifecycleGeneration &+= 1
        cancelOrDismiss()
        closeAllPinnedWindows()
        let tasks = ocrTaskIDs
        ocrTaskIDs.removeAll()
        if !tasks.isEmpty {
            Task { [taskEngine] in
                for id in tasks {
                    await taskEngine.cancel(id: id)
                }
            }
        }
    }

    func resumeCaptureActions() {
        isAvailable = true
    }

    private func runOCRTask(cgImage: CGImage, inputAssetIDs: [UUID], generation: UInt64) async -> UUID {
        let recognizer = textRecognizer
        return await taskEngine.run(TaskSubmission(kind: "capture.ocr", inputAssetIDs: inputAssetIDs, isCancellable: true)) { [weak self] id, report in
            try await MainActor.run { [weak self] in
                try Task.checkCancellation()
                guard let self, self.lifecycleGeneration == generation else { throw CancellationError() }
                self.ocrTaskIDs.insert(id)
            }
            defer {
                Task { @MainActor [weak self] in
                    self?.ocrTaskIDs.remove(id)
                }
            }
            await report(0.2)
            let rawText = try await recognizer.recognizeText(in: cgImage, languages: ["zh-Hans", "zh-Hant", "en-US"])
            let text = OCRTextCleaner.clean(rawText)
            try await MainActor.run { [weak self] in
                try Task.checkCancellation()
                guard let self, self.lifecycleGeneration == generation else { throw CancellationError() }
                self.textPasteboardWriter(text)
                self.onTextExtracted?(text)
            }
            await report(1.0)
            return []
        }
    }

    private func presentPinnedWindow(image: NSImage, restoreState: JadePinnedWindowRestoreState? = nil) {
        let pinID = UUID()
        headlessPinCount += 1
        guard presentsOverlays, NSApp != nil else { return }
        let window = JadePinnedWindow(
            image: image,
            localize: localize,
            onRequestAnnotate: { [weak self] currentImg in
                self?.openAnnotationForPinnedWindow(pinID: pinID, image: currentImg)
            },
            onColorPicked: { [weak self] hex in
                guard let self else { return }
                self.textPasteboardWriter(hex)
                self.onColorPicked?(hex)
            },
            onClose: { [weak self] in
                guard let self else { return }
                let latestWindow = self.pinnedWindows[pinID]
                let latestImage = latestWindow?.currentImage ?? image
                let savedState = latestWindow?.captureRestoreState()
                self.closedPinnedSnapshots.append((image: latestImage, restoreState: savedState))
                if self.closedPinnedSnapshots.count > 5 {
                    self.closedPinnedSnapshots.removeFirst(self.closedPinnedSnapshots.count - 5)
                }
                latestWindow?.orderOut(nil)
                latestWindow?.close()
                self.pinnedWindows.removeValue(forKey: pinID)
                self.headlessPinCount = max(0, self.headlessPinCount - 1)
            }
        )
        if let restoreState {
            window.applyRestoreState(restoreState)
        }
        pinnedWindows[pinID] = window
        window.orderFrontRegardless()
    }

    private func openAnnotationForPinnedWindow(pinID: UUID, image: NSImage) {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let pngData = try? SystemScreenCaptureBroker.encodePNG(from: cgImage) else {
            return
        }
        let region = CaptureRegion(
            displayID: 0,
            globalPointsRect: CGRect(origin: .zero, size: image.size),
            displayLocalSourceRect: CGRect(origin: .zero, size: image.size),
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            backingScaleFactor: 2.0
        )
        let baseOutput = CaptureOutput(region: region, pngData: pngData, cgImage: cgImage, format: .png)
        dismissAnnotationWindow()
        isAnnotationOverlayActive = true
        let editor = CaptureAnnotationWindow(
            baseOutput: baseOutput,
            initialDocument: CaptureAnnotationDocument(),
            localize: localize,
            onCommitProject: { [weak self] updated, _ in
                guard let self else { return }
                self.dismissAnnotationWindow()
                let updatedImg = NSImage(
                    cgImage: updated.cgImage,
                    size: NSSize(width: updated.region.pixelWidth, height: updated.region.pixelHeight)
                )
                self.pinnedWindows[pinID]?.updatePinnedImage(updatedImg)
            },
            onCancel: { [weak self] in
                self?.dismissAnnotationWindow()
            }
        )
        annotationWindow = editor
        editor.makeKeyAndOrderFront(nil)
        NSApp?.activate()
    }

    // MARK: - Scrolling Capture Session (`CAP-P2-03`)

    private func startScrollingSession(globalRect: CGRect, displays: [CaptureDisplayGeometry]) {
        let direction = pendingScrollingDirection
        isScrollingCapturePendingSelection = false
        dismissSelectionOverlays()

        guard case .success(let region) = CaptureSelectionGeometry.resolveRegion(globalRect: globalRect, displays: displays) else {
            session.cancelOrDismiss()
            return
        }

        let generation = captureGeneration
        activeScrollingRegion = region
        activeScrollingStitcher = CaptureScrollStitcher(direction: direction)
        scrollingHUDState.direction = direction
        scrollingHUDState.previewImage = nil
        scrollingHUDState.pixelWidth = region.pixelWidth
        scrollingHUDState.pixelHeight = region.pixelHeight
        scrollingHUDState.isScrollingTooFast = false
        scrollingHUDState.reachedMemoryCap = false
        scrollingHUDState.autoScrollEnabled = false
        scrollingHUDState.isAccessibilityAvailable = AXIsProcessTrusted()

        if presentsOverlays, NSApp != nil {
            installEscapeMonitor()
            let panel = CaptureScrollingHUDPanel(
                state: scrollingHUDState,
                anchorRegion: region,
                localize: localize,
                onToggleDirection: { [weak self] nextDir in
                    guard let self else { return }
                    self.scrollingHUDState.direction = nextDir
                    self.activeScrollingStitcher = CaptureScrollStitcher(direction: nextDir)
                    self.scrollingHUDState.previewImage = nil
                    self.scrollingHUDState.isScrollingTooFast = false
                    self.scrollingHUDState.reachedMemoryCap = false
                },
                onToggleAutoScroll: { [weak self] in
                    guard let self, self.scrollingHUDState.isAccessibilityAvailable else { return }
                    self.scrollingHUDState.autoScrollEnabled.toggle()
                },
                onFinish: { [weak self] in
                    self?.finishScrollingSession()
                },
                onCancel: { [weak self] in
                    self?.cancelOrDismiss()
                }
            )
            scrollingHUDPanel = panel
            panel.orderFrontRegardless()
        }

        let capturer = self.capturer
        scrollingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled, self.captureGeneration == generation {
                if let frameOutput = try? await capturer.capture(region: region),
                   !Task.isCancelled,
                   self.captureGeneration == generation,
                   var stitcher = self.activeScrollingStitcher {
                    let status = stitcher.appendFrame(frameOutput.cgImage)
                    self.activeScrollingStitcher = stitcher
                    if case .stitched = status {
                        self.scrollingHUDState.previewImage = stitcher.makePreviewThumbnail(maxDimension: 360)
                    } else if status == .seeded {
                        self.scrollingHUDState.previewImage = stitcher.makePreviewThumbnail(maxDimension: 360)
                    }
                    self.scrollingHUDState.pixelWidth = Int(stitcher.currentPixelSize.width)
                    self.scrollingHUDState.pixelHeight = Int(stitcher.currentPixelSize.height)
                    switch status {
                    case .scrollingTooFast:
                        self.scrollingHUDState.isScrollingTooFast = true
                    case .memoryCapReached:
                        self.scrollingHUDState.reachedMemoryCap = true
                        self.scrollingHUDState.autoScrollEnabled = false
                        return
                    case .stitched, .seeded:
                        self.scrollingHUDState.isScrollingTooFast = false
                    case .unchanged:
                        break
                    }
                }
                if self.scrollingHUDState.autoScrollEnabled, self.scrollingHUDState.isAccessibilityAvailable {
                    Self.emitOptionalAutoScrollTick(direction: self.scrollingHUDState.direction)
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    private func finishScrollingSession() {
        scrollingTask?.cancel()
        scrollingTask = nil
        guard let stitcher = activeScrollingStitcher,
              let finalImage = stitcher.finalTrimmedImage(),
              let baseRegion = activeScrollingRegion else {
            dismissScrollingHUD()
            session.cancelOrDismiss()
            return
        }
        dismissScrollingHUD()
        let region = CaptureRegion(
            displayID: baseRegion.displayID,
            globalPointsRect: baseRegion.globalPointsRect,
            displayLocalSourceRect: baseRegion.displayLocalSourceRect,
            pixelWidth: finalImage.width,
            pixelHeight: finalImage.height,
            backingScaleFactor: baseRegion.backingScaleFactor
        )
        guard let output = try? SystemScreenCaptureBroker.finalizeOutput(
            cgImage: finalImage,
            region: region,
            options: outputOptions
        ) else {
            session.cancelOrDismiss()
            return
        }
        playShutterFeedbackIfEnabled()
        lastOutput = output
        lastOriginalOutput = output
        lastAnnotationDocument = CaptureAnnotationDocument()
        session.finishCapture(region)
        presentQuickAccessCard(output: output, originalOutput: output, document: CaptureAnnotationDocument())
    }

    private func dismissScrollingHUD() {
        scrollingTask?.cancel()
        scrollingTask = nil
        activeScrollingStitcher = nil
        activeScrollingRegion = nil
        scrollingHUDState.autoScrollEnabled = false
        scrollingHUDPanel?.orderOut(nil)
        scrollingHUDPanel?.close()
        scrollingHUDPanel = nil
    }

    private static func emitOptionalAutoScrollTick(direction: CaptureScrollDirection) {
        guard AXIsProcessTrusted() else { return }
        let event: CGEvent?
        switch direction {
        case .vertical:
            event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -140, wheel2: 0, wheel3: 0)
        case .horizontal:
            event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -140, wheel3: 0)
        }
        event?.post(tap: .cghidEventTap)
    }

    private func playShutterFeedbackIfEnabled() {
        guard shutterSoundEnabled, presentsOverlays, NSApp != nil else { return }
        NSSound(named: NSSound.Name("Pop"))?.play()
    }

    // MARK: - Window Helpers

    private func currentScreenGeometries() -> [CaptureDisplayGeometry] {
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
    private var isEditingInlineCanvasText: Bool {
        guard let canvasPanel = inlineCanvasPanel,
              NSApp?.keyWindow === canvasPanel else {
            return false
        }
        return canvasPanel.firstResponder is NSTextView
    }

    private func installEscapeMonitor() {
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

    private func presentSelectionOverlays() {
        isSelectionOverlayActive = true
        guard presentsOverlays, NSApp != nil else { return }

        // Resign any active text/search first responder in main shell windows before entering capture mode.
        NSApp?.keyWindow?.makeFirstResponder(nil)
        let screens = NSScreen.screens
        let generation = captureGeneration
        let geometries = currentScreenGeometries()
        activeSelectionGeometries = geometries
        installEscapeMonitor()

        let showsCursor = outputOptions.showsCursor
        let hideDesktopIcons = outputOptions.hideDesktopIcons
        freezeTask = Task { [weak self] in
            guard let self else { return }
            let snapshot = try? await self.capturer.captureFrozenDisplays(
                displays: geometries,
                showsCursor: showsCursor,
                hideDesktopIcons: hideDesktopIcons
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

    private func mountSelectionWindows(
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
        NSApp?.activate()
        let pointer = NSEvent.mouseLocation
        let keyTarget = selectionWindows.first(where: { $0.frame.contains(pointer) }) ?? selectionWindows.first
        keyTarget?.makeKeyAndOrderFront(nil)
    }

    private func makeQuickAccessCallbacks() -> CaptureQuickAccessCallbacks {
        let sendToFlowHandler: (@MainActor (UUID) -> Void)?
        if onSendCapturedAssetToFlow != nil {
            sendToFlowHandler = { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
                self.lastOriginalOutput = entry.originalOutput
                self.lastOutput = entry.output
                self.lastAnnotationDocument = entry.document
                let generation = self.captureGeneration
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let asset = await self.collectCaptureToDesk(entry.output, generation: generation) {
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
                self.pasteboardWriter(entry.output.pngData, entry.output.cgImage)
                self.lastOriginalOutput = entry.originalOutput
                self.lastOutput = entry.output
                self.lastAnnotationDocument = entry.document
                let generation = self.captureGeneration
                let scopes = self.copyCaptureScopes()
                self.quickAccessStack.dismiss(id: cardID, callbacks: self.makeQuickAccessCallbacks())
                self.isPreviewOverlayActive = !self.quickAccessStack.isEmpty
                Task { @MainActor [weak self] in
                    _ = await self?.persistCaptureAsset(entry.output, scopes: scopes, generation: generation)
                }
            },
            onSave: { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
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
                self.quickAccessStack.dismiss(id: cardID, callbacks: self.makeQuickAccessCallbacks())
                self.isPreviewOverlayActive = !self.quickAccessStack.isEmpty
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    _ = await self.runOCRTask(cgImage: entry.output.cgImage, inputAssetIDs: [], generation: self.lifecycleGeneration)
                }
            },
            onPin: { [weak self] cardID in
                guard let self, let entry = self.quickAccessStack.entry(for: cardID) else { return }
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
                self.lastOriginalOutput = entry.originalOutput
                self.lastOutput = entry.output
                self.lastAnnotationDocument = entry.document
                let generation = self.captureGeneration
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if await self.collectCaptureToDesk(entry.output, generation: generation) != nil {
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

    private func presentQuickAccessCard(
        output: CaptureOutput,
        originalOutput: CaptureOutput,
        document: CaptureAnnotationDocument
    ) {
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
        guard let currentOutput = lastOutput else { return }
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
        editor.makeKeyAndOrderFront(nil)
        NSApp?.activate()
    }

    private func presentPermissionExplainer(for state: PermissionState) {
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
        window.makeKeyAndOrderFront(nil)
        NSApp?.activate()
    }

    private func dismissCountdownPanel() {
        countdownTask?.cancel()
        countdownTask = nil
        countdownPanel?.orderOut(nil)
        countdownPanel?.close()
        countdownPanel = nil
    }

    private func dismissSelectionOverlays() {
        isSelectionOverlayActive = false
        freezeTask?.cancel()
        freezeTask = nil
        frozenSnapshot = nil
        activeInlineSelectionRect = nil
        activeInlineWindowID = nil
        activeSelectionGeometries = []
        inlineAnnotationState.reset()
        inlineToolbarPanel?.orderOut(nil)
        inlineToolbarPanel?.close()
        inlineToolbarPanel = nil
        inlineCanvasPanel?.orderOut(nil)
        inlineCanvasPanel?.close()
        inlineCanvasPanel = nil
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

    private func dismissPreviewPanel() {
        isPreviewOverlayActive = false
        editingQuickAccessCardID = nil
        quickAccessStack.dismissAll()
    }

    private func dismissAnnotationWindow() {
        isAnnotationOverlayActive = false
        annotationWindow?.suppressCancelOnClose()
        annotationWindow?.orderOut(nil)
        annotationWindow?.close()
        annotationWindow = nil
    }

    private func dismissPermissionWindow() {
        isPermissionOverlayActive = false
        permissionWindow?.suppressDismissOnClose()
        permissionWindow?.orderOut(nil)
        permissionWindow?.close()
        permissionWindow = nil
    }

    public static func defaultPasteboardWrite(pngData: Data, cgImage: CGImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.prepareForNewContents(with: [.currentHostOnly])
        let item = NSPasteboardItem()
        if let png = try? SystemScreenCaptureBroker.encodePNG(from: cgImage) {
            item.setData(png, forType: .png)
        } else {
            item.setData(pngData, forType: .png)
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        if let tiff = rep.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        pasteboard.writeObjects([item])
    }

    public static func defaultTextPasteboardWrite(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.prepareForNewContents(with: [.currentHostOnly])
        pasteboard.setString(text, forType: .string)
    }
}

/// Thread-safe bridge connecting `WeaveKernel.WorkflowOrchestrator` to `CapturePlugin`'s offline
/// Smart Redact & Song-Porcelain Gallery Frame engines with zero cross-plugin coupling (`CAP-P3-03`).
public final class CaptureFlowOperatorBridge: CaptureFlowOperatorProviding, @unchecked Sendable {
    private weak var coordinator: CaptureCoordinator?

    public init(coordinator: CaptureCoordinator?) {
        self.coordinator = coordinator
    }

    public func applySmartRedact(to image: CGImage, styleRaw: String, includeFaces: Bool) async -> CGImage? {
        let customPatterns: [String] = await MainActor.run { [weak self] in
            self?.coordinator?.sensitiveRegexPatterns ?? []
        }
        let detected = await CaptureSmartRedactEngine.detectCandidates(
            in: image,
            customPatterns: customPatterns
        )
        let candidates = includeFaces ? detected : detected.filter { $0.category != .face }
        guard !candidates.isEmpty else { return image }
        let style = CaptureRedactionStyle(rawValue: styleRaw) ?? .secureMosaic
        var doc = CaptureAnnotationDocument()
        _ = CaptureSmartRedactEngine.applyCandidates(candidates, style: style, to: &doc)
        return doc.render(onto: image) ?? image
    }

    public func applyGalleryFrame(
        to image: CGImage,
        backdropRaw: String,
        aspectRaw: String,
        chromeRaw: String,
        autoBalance: Bool,
        sealEnabled: Bool
    ) -> CGImage? {
        let config = CaptureGalleryFrameConfig(
            isEnabled: true,
            backdrop: CaptureFrameBackdrop(rawValue: backdropRaw) ?? .songCeladon,
            aspectPreset: CaptureFrameAspectPreset(rawValue: aspectRaw) ?? .auto,
            windowChrome: CaptureFrameWindowChrome(rawValue: chromeRaw) ?? .minimalMacOS,
            autoBalancePadding: autoBalance,
            showsVermilionSeal: sealEnabled
        )
        return CaptureGalleryFrameRenderer.render(image: image, config: config) ?? image
    }
}

/// Decoupled host hooks injected by `App/` so `CapturePlugin` never imports AppKit shell views
/// or sibling plugins (`BKD-03`, `ADR-016`).
public struct CapturePluginHostActions: Sendable {
    public var openCaptureStudio: @MainActor (UUID?) -> Void
    public var onCaptureRequested: @MainActor (String, Int?) -> Void
    public var localize: @Sendable (String) -> String

    public init(
        openCaptureStudio: @escaping @MainActor (UUID?) -> Void = { _ in },
        onCaptureRequested: @escaping @MainActor (String, Int?) -> Void = { _, _ in },
        localize: @escaping @Sendable (String) -> String = { $0 }
    ) {
        self.openCaptureStudio = openCaptureStudio
        self.onCaptureRequested = onCaptureRequested
        self.localize = localize
    }
}

/// Built-in Screen Capture Plugin (`CAP-01`, `CAP-P0-01..05`, `CAP-P1-01..07`, `CAP-P2-01..06`, `CAP-P3-01..04`, `ADR-016`, `ADR-022`).
/// Upgraded to full microkernel contracts: executable Flow steps, QuickCommands, Shortcuts,
/// Desk image actions (Pin / Annotate / OCR), Weft transforms (OCR / Smart Redact),
/// federated search, live `PluginSettingsObserving`, `weavepivot://` deep links, and redacted diagnostics.
public final class CapturePlugin: @unchecked Sendable,
    WeavePlugin,
    IslandPanelContributing,
    FlowStepExecuting,
    QuickCommandExecuting,
    ShortcutExecuting,
    DeskContextExecuting,
    AssetTransformContributing,
    WorkspaceSearchContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DeepLinkContributing,
    DiagnosticContributing
{
    public static let pluginID = "builtin.capture"

    public let manifest: PluginManifest
    public let acceptedDropTypeIdentifiers: [String] = []
    public let flowSteps: [FlowStepDescriptor] = [
        FlowStepDescriptor(
            id: "capture.flow.smartRedact",
            titleKey: "flow.step.kind.captureSmartRedact",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "mosaic",
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "redact mosaic privacy capture tuomin damai"
        ),
        FlowStepDescriptor(
            id: "capture.flow.galleryFrame",
            titleKey: "flow.step.kind.captureGalleryFrame",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "galleryFrame",
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "frame gallery song celadon zhuangbiao"
        ),
        FlowStepDescriptor(
            id: "capture.flow.stitchImages",
            titleKey: "flow.step.kind.captureStitchImages",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "imageStitch",
            category: .imageMedia,
            supportsPerItemConcurrency: false,
            keywords: "stitch combine long image pinjie"
        ),
        FlowStepDescriptor(
            id: "capture.flow.exportPDF",
            titleKey: "flow.step.kind.captureExportPDF",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["com.adobe.pdf"],
            iconName: "filePDF",
            category: .document,
            supportsPerItemConcurrency: false,
            keywords: "pdf export multi page daochu"
        )
    ]
    public lazy var flowOperatorProvider: any CaptureFlowOperatorProviding = CaptureFlowOperatorBridge(coordinator: coordinator)
    public let quickCommands = [
        QuickCommandDescriptor(
            id: "capture.region",
            titleKey: "shortcut.action.captureRegion",
            iconSystemName: "capture"
        ),
        QuickCommandDescriptor(
            id: "capture.repeatLast",
            titleKey: "shortcut.action.captureRepeatLast",
            iconSystemName: "refresh"
        ),
        QuickCommandDescriptor(
            id: "capture.fullscreen",
            titleKey: "shortcut.action.captureFullscreen",
            iconSystemName: "desktop"
        ),
        QuickCommandDescriptor(
            id: "capture.delayed",
            titleKey: "shortcut.action.captureDelayed",
            iconSystemName: "clock"
        ),
        QuickCommandDescriptor(
            id: "capture.scrolling",
            titleKey: "shortcut.action.captureScrolling",
            iconSystemName: "scrollCapture"
        ),
        QuickCommandDescriptor(
            id: "capture.quickRecord",
            titleKey: "shortcut.action.captureQuickRecord",
            iconSystemName: "screenRecord"
        ),
        QuickCommandDescriptor(
            id: "capture.reopenLastPin",
            titleKey: "plugin.capture.cmd.reopenLastPin",
            iconSystemName: "pinOnScreen"
        )
    ]
    public let shortcutDescriptors: [PluginShortcutDescriptor] = [
        GlobalShortcutAction.captureRegion.descriptor,
        GlobalShortcutAction.captureRepeatLast.descriptor,
        GlobalShortcutAction.captureFullscreen.descriptor,
        GlobalShortcutAction.captureDelayed.descriptor,
        GlobalShortcutAction.captureScrolling.descriptor,
        GlobalShortcutAction.captureQuickRecord.descriptor
    ]
    public let deskContextActions: [DeskContextActionDescriptor] = [
        DeskContextActionDescriptor(
            id: "capture.desk.pinToScreen",
            titleKey: "plugin.capture.context.pinToScreen",
            supportedTypeIdentifiers: ["public.image"],
            iconSystemName: "pinOnScreen"
        ),
        DeskContextActionDescriptor(
            id: "capture.desk.openInAnnotator",
            titleKey: "plugin.capture.context.openInAnnotator",
            supportedTypeIdentifiers: ["public.image"],
            iconSystemName: "pencil"
        ),
        DeskContextActionDescriptor(
            id: "capture.desk.extractOCR",
            titleKey: "plugin.capture.context.extractOCR",
            supportedTypeIdentifiers: ["public.image"],
            iconSystemName: "ocr"
        )
    ]
    public let assetTransforms: [PluginAssetTransformDescriptor] = [
        PluginAssetTransformDescriptor(
            id: "capture.transform.ocrExtract",
            pluginID: CapturePlugin.pluginID,
            titleKey: "plugin.capture.transform.ocrExtract",
            iconName: "ocr",
            supportedKinds: [.image]
        ),
        PluginAssetTransformDescriptor(
            id: "capture.transform.smartRedact",
            pluginID: CapturePlugin.pluginID,
            titleKey: "plugin.capture.transform.smartRedact",
            iconName: "mosaic",
            supportedKinds: [.image]
        )
    ]
    public let supportedDeepLinkActions = ["open", "region", "fullscreen", "repeat", "delayed", "scrolling", "record", "reopenPin"]
    public let mistSafeDeepLinkActions: Set<String> = ["open"]
    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: CapturePlugin.pluginID,
        titleKey: "capture.sidebar.title",
        iconName: "capture",
        order: 20,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 3,
                sections: [
                    PluginSettingSection(
                        id: "capture.workflow",
                        titleKey: "settings.capture.workflowSection",
                        fields: [
                            PluginSettingField(
                                id: "capturePostSelectionMode",
                                titleKey: "settings.capture.postSelectionMode",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "inlineAnnotate", titleKey: "settings.capture.mode.inline"),
                                        PluginSettingOption(id: "quickAccess", titleKey: "settings.capture.mode.quickAccess"),
                                        PluginSettingOption(id: "autoHangWeft", titleKey: "settings.capture.mode.weft")
                                    ],
                                    defaultOptionID: "inlineAnnotate"
                                )
                            ),
                            PluginSettingField(
                                id: "captureVisualSnapEnabled",
                                titleKey: "settings.capture.visualSnap",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "captureMagnifierEnabled",
                                titleKey: "settings.capture.magnifier",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "captureHideDesktopIcons",
                                titleKey: "settings.capture.hideDesktopIcons",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: "captureDelaySeconds",
                                titleKey: "settings.capture.delaySeconds",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "3", titleKey: "settings.capture.delay.3s"),
                                        PluginSettingOption(id: "5", titleKey: "settings.capture.delay.5s"),
                                        PluginSettingOption(id: "10", titleKey: "settings.capture.delay.10s")
                                    ],
                                    defaultOptionID: "3"
                                )
                            ),
                            PluginSettingField(
                                id: "watchSystemScreenshotsEnabled",
                                titleKey: "settings.capture.watchSystemScreenshots",
                                control: .toggle(defaultValue: false),
                                requiresCapability: .externalFileBookmark
                            )
                        ]
                    ),
                    PluginSettingSection(
                        id: "capture.output",
                        titleKey: "settings.capture.outputSection",
                        fields: [
                            PluginSettingField(
                                id: "captureOutputFormat",
                                titleKey: "settings.capture.outputFormat",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "png", titleKey: "capture.format.png"),
                                        PluginSettingOption(id: "jpeg", titleKey: "capture.format.jpeg"),
                                        PluginSettingOption(id: "heic", titleKey: "capture.format.heic")
                                    ],
                                    defaultOptionID: "png"
                                )
                            ),
                            PluginSettingField(
                                id: "captureCompressionQuality",
                                titleKey: "settings.capture.quality",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "0.72", titleKey: "settings.capture.quality.compact"),
                                        PluginSettingOption(id: "0.88", titleKey: "settings.capture.quality.balanced"),
                                        PluginSettingOption(id: "0.96", titleKey: "settings.capture.quality.high")
                                    ],
                                    defaultOptionID: "0.88"
                                )
                            ),
                            PluginSettingField(
                                id: "captureDownscale1x",
                                titleKey: "settings.capture.downscale1x",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: "captureConvertToSRGB",
                                titleKey: "settings.capture.convertToSRGB",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: "captureShowsCursor",
                                titleKey: "settings.capture.showsCursor",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: "captureQuickAccessAutoDismiss",
                                titleKey: "settings.capture.quickAccessAutoDismiss",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "0", titleKey: "settings.capture.autoDismiss.off"),
                                        PluginSettingOption(id: "10", titleKey: "settings.capture.autoDismiss.10s"),
                                        PluginSettingOption(id: "30", titleKey: "settings.capture.autoDismiss.30s")
                                    ],
                                    defaultOptionID: "0"
                                )
                            ),
                            PluginSettingField(
                                id: "captureShutterSoundEnabled",
                                titleKey: "settings.capture.shutterSound",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "captureFilenameTemplate",
                                titleKey: "settings.capture.filenameTemplate",
                                control: .text(
                                    placeholderKey: "settings.capture.filenamePlaceholder",
                                    defaultValue: CaptureFilenameFormatter.defaultTemplate,
                                    monospaced: true
                                )
                            )
                        ]
                    ),
                    PluginSettingSection(
                        id: "capture.permissions",
                        titleKey: "settings.privacy.systemPermissionsSection",
                        fields: [
                            PluginSettingField(
                                id: "capture.permission.screenRecording",
                                titleKey: "privacy.permission.screenRecording.title",
                                control: .permissionLink(permission: .screenRecording),
                                requiresCapability: .screenCapture
                            )
                        ]
                    )
                ]
            )
        )
    )

    public let coordinator: CaptureCoordinator
    public var hostActions: CapturePluginHostActions
    private var activeContext: PluginContext?

    public init(
        coordinator: CaptureCoordinator,
        hostActions: CapturePluginHostActions = CapturePluginHostActions()
    ) {
        self.coordinator = coordinator
        self.hostActions = hostActions
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "capture.sidebar.title",
            summaryKey: "plugin.summary.capture",
            iconName: "capture",
            category: .capture,
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.screenCapture, .assetStoreReadWrite, .pasteboardWrite],
            optionalCapabilities: [.externalFileBookmark, .accessibilityEventPost],
            activationEvents: [.onCommand("capture.region"), .onStageVisible("island")],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.screenCapture),
              context.hasCapability(.assetStoreReadWrite),
              context.hasCapability(.pasteboardWrite) else {
            return
        }
        activeContext = context
        await applyAllSettings(from: context.services?.settings)
        await coordinator.resumeCaptureActions()
    }

    public func deactivate() async {
        activeContext = nil
        await MainActor.run {
            coordinator.shutDown()
        }
    }

    public var isActivated: Bool { activeContext != nil }

    // MARK: - Live Settings Observer

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        await applySetting(key: key, value: value)
    }

    private func applyAllSettings(from broker: (any PluginSettingsBroker)?) async {
        guard let broker else { return }
        let all = await broker.allValues()
        for (key, value) in all {
            await applySetting(key: key, value: value)
        }
    }

    private func applySetting(key: String, value: PluginSettingValue?) async {
        await MainActor.run {
            switch key {
            case "capturePostSelectionMode":
                if let raw = value?.stringValue, let mode = CapturePostSelectionMode(rawValue: raw) {
                    coordinator.postSelectionMode = mode
                }
            case "captureVisualSnapEnabled":
                if let flag = value?.boolValue { coordinator.visualSnapEnabled = flag }
            case "captureMagnifierEnabled":
                if let flag = value?.boolValue { coordinator.magnifierEnabled = flag }
            case "captureDelaySeconds":
                if let raw = value?.stringValue, let secs = Int(raw) { coordinator.delaySeconds = secs }
            case "captureQuickAccessAutoDismiss":
                if let raw = value?.stringValue, let secs = Int(raw) { coordinator.quickAccessAutoDismissSeconds = secs }
            case "captureShutterSoundEnabled":
                if let flag = value?.boolValue { coordinator.shutterSoundEnabled = flag }
            case "captureFilenameTemplate":
                if let tpl = value?.stringValue, !tpl.isEmpty { coordinator.filenameTemplate = tpl }
            case "captureOutputFormat":
                if let raw = value?.stringValue, let fmt = ImageOutputFormat(rawValue: raw) {
                    coordinator.outputOptions.format = fmt
                }
            case "captureCompressionQuality":
                if let raw = value?.stringValue, let q = Double(raw) {
                    coordinator.outputOptions.compressionQuality = q
                }
            case "captureDownscale1x":
                if let flag = value?.boolValue { coordinator.outputOptions.downscaleRetinaTo1x = flag }
            case "captureConvertToSRGB":
                if let flag = value?.boolValue { coordinator.outputOptions.convertToSRGB = flag }
            case "captureShowsCursor":
                if let flag = value?.boolValue { coordinator.outputOptions.showsCursor = flag }
            case "captureHideDesktopIcons":
                if let flag = value?.boolValue { coordinator.outputOptions.hideDesktopIcons = flag }
            default:
                break
            }
        }
    }

    // MARK: - Executable Flow Steps

    public func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        let imageItems = inputs.filter { $0.kind == .image }
        guard !imageItems.isEmpty else { return inputs }

        switch stepID {
        case "capture.flow.smartRedact":
            let style = parameters["style"]?.stringValue ?? "mosaic"
            let includeFaces = parameters["includeFaces"]?.boolValue ?? false
            var results: [PluginFlowItem] = []
            for item in imageItems {
                if let payload = try? item.readPayloadData(),
                   let cg = Self.decodeCGImage(from: payload),
                   let redacted = await flowOperatorProvider.applySmartRedact(to: cg, styleRaw: style, includeFaces: includeFaces),
                   let png = CaptureFlowImageService.encodePNG(redacted) {
                    results.append(PluginFlowItem(kind: .image, data: png, stem: "\(item.stem)-redacted", fileExtension: "png", metadata: item.metadata))
                } else {
                    results.append(item)
                }
            }
            return results

        case "capture.flow.galleryFrame":
            let backdrop = parameters["backdrop"]?.stringValue ?? CaptureFrameBackdrop.songCeladon.rawValue
            let aspect = parameters["aspect"]?.stringValue ?? CaptureFrameAspectPreset.auto.rawValue
            let chrome = parameters["chrome"]?.stringValue ?? CaptureFrameWindowChrome.minimalMacOS.rawValue
            let autoBalance = parameters["autoBalance"]?.boolValue ?? true
            let seal = parameters["seal"]?.boolValue ?? false
            var results: [PluginFlowItem] = []
            for item in imageItems {
                if let payload = try? item.readPayloadData(),
                   let cg = Self.decodeCGImage(from: payload),
                   let framed = flowOperatorProvider.applyGalleryFrame(
                       to: cg,
                       backdropRaw: backdrop,
                       aspectRaw: aspect,
                       chromeRaw: chrome,
                       autoBalance: autoBalance,
                       sealEnabled: seal
                   ),
                   let png = CaptureFlowImageService.encodePNG(framed) {
                    results.append(PluginFlowItem(kind: .image, data: png, stem: "\(item.stem)-framed", fileExtension: "png", metadata: item.metadata))
                } else {
                    results.append(item)
                }
            }
            return results

        case "capture.flow.stitchImages":
            let axis: CaptureStitchAxis = (parameters["axis"]?.stringValue == "horizontal") ? .horizontal : .vertical
            let spacing = parameters["spacing"]?.intValue ?? 16
            let images = imageItems.compactMap { item in (try? item.readPayloadData()).flatMap(Self.decodeCGImage(from:)) }
            guard let stitched = CaptureFlowImageService.stitchImages(images, axis: axis, spacing: spacing),
                  let png = CaptureFlowImageService.encodePNG(stitched) else {
                return inputs
            }
            return [PluginFlowItem(kind: .image, data: png, stem: "capture-stitched", fileExtension: "png")]

        case "capture.flow.exportPDF":
            let images = imageItems.compactMap { item in (try? item.readPayloadData()).flatMap(Self.decodeCGImage(from:)) }
            guard let pdf = CaptureFlowImageService.exportMultiPagePDF(images: images) else {
                return inputs
            }
            return [PluginFlowItem(kind: .file, data: pdf, stem: "capture-export", fileExtension: "pdf")]

        default:
            return inputs
        }
    }

    // MARK: - Quick Commands & Shortcuts

    public func executeQuickCommand(commandID: String) async throws {
        switch commandID {
        case "capture.region":
            await hostActions.onCaptureRequested("region", nil)
        case "capture.repeatLast":
            await hostActions.onCaptureRequested("repeat", nil)
        case "capture.fullscreen":
            await hostActions.onCaptureRequested("fullscreen", nil)
        case "capture.delayed":
            await hostActions.onCaptureRequested("delayed", nil)
        case "capture.scrolling":
            await hostActions.onCaptureRequested("scrolling", nil)
        case "capture.quickRecord":
            await hostActions.onCaptureRequested("record", nil)
        case "capture.reopenLastPin":
            _ = await MainActor.run { coordinator.reopenLastClosedPin() }
        default:
            break
        }
    }

    public func executeShortcut(actionID: String) async throws {
        switch actionID {
        case GlobalShortcutAction.captureRegion.descriptor.id, GlobalShortcutAction.captureRegion.rawValue:
            await hostActions.onCaptureRequested("region", nil)
        case GlobalShortcutAction.captureRepeatLast.descriptor.id, GlobalShortcutAction.captureRepeatLast.rawValue:
            await hostActions.onCaptureRequested("repeat", nil)
        case GlobalShortcutAction.captureFullscreen.descriptor.id, GlobalShortcutAction.captureFullscreen.rawValue:
            await hostActions.onCaptureRequested("fullscreen", nil)
        case GlobalShortcutAction.captureDelayed.descriptor.id, GlobalShortcutAction.captureDelayed.rawValue:
            await hostActions.onCaptureRequested("delayed", nil)
        case GlobalShortcutAction.captureScrolling.descriptor.id, GlobalShortcutAction.captureScrolling.rawValue:
            await hostActions.onCaptureRequested("scrolling", nil)
        case GlobalShortcutAction.captureQuickRecord.descriptor.id, GlobalShortcutAction.captureQuickRecord.rawValue:
            await hostActions.onCaptureRequested("record", nil)
        default:
            break
        }
    }

    // MARK: - Desk Image Context Actions

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        let imageAssets = assets.filter { $0.kind == .image }
        guard let first = imageAssets.first else { return }
        switch actionID {
        case "capture.desk.pinToScreen":
            for asset in imageAssets.prefix(4) {
                await coordinator.pinAssetToScreen(asset)
            }
            await activeContext?.services?.feedback?.performHaptic(.confirmation)
        case "capture.desk.openInAnnotator":
            await hostActions.openCaptureStudio(first.id)
        case "capture.desk.extractOCR":
            _ = await coordinator.extractText(from: first)
            await activeContext?.services?.feedback?.performHaptic(.confirmation)
        default:
            break
        }
    }

    // MARK: - Weft Asset Transforms

    public func applyAssetTransform(transformID: String, asset: WeaveAsset) async throws -> PluginAssetTransformOutput {
        guard asset.kind == .image,
              let cgImage = await loadCGImage(for: asset) else {
            return .text("")
        }
        switch transformID {
        case "capture.transform.ocrExtract":
            let text = try await coordinator.textRecognizer.recognizeText(
                in: cgImage,
                languages: ["zh-Hans", "en-US"]
            )
            let cleaned = OCRTextCleaner.clean(text)
            return .text(cleaned.isEmpty ? text : cleaned)

        case "capture.transform.smartRedact":
            guard let redacted = await flowOperatorProvider.applySmartRedact(
                to: cgImage,
                styleRaw: "mosaic",
                includeFaces: false
            ), let png = CaptureFlowImageService.encodePNG(redacted),
                  let broker = activeContext?.services?.assets else {
                return .asset(asset)
            }
            let saved = try await broker.saveManagedBlobToDesk(
                data: png,
                fileExtension: "png",
                kind: .image,
                plainText: nil,
                alias: "\(asset.defaultDisplayTitle)-redacted",
                tags: ["capture", "redacted"],
                triggerReturnFlight: false
            )
            return .asset(saved)

        default:
            return .asset(asset)
        }
    }

    // MARK: - Federated Workspace Search

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lower = trimmed.lowercased()

        let localize = hostActions.localize
        let modes: [(id: String, titleKey: String, keywords: String, icon: String)] = [
            ("region", "shortcut.action.captureRegion", "capture screenshot 截图 区域 region snip", "capture"),
            ("scrolling", "shortcut.action.captureScrolling", "scroll long 长截屏 滚动 截图", "scrollCapture"),
            ("record", "shortcut.action.captureQuickRecord", "record video gif mp4 录屏 视频", "screenRecord"),
            ("reopenPin", "plugin.capture.cmd.reopenLastPin", "pin 贴屏 置顶 恢复", "pinOnScreen")
        ]
        var hits: [PluginSearchResult] = []
        for item in modes {
            let title = localize(item.titleKey)
            guard item.keywords.contains(lower) || title.lowercased().contains(lower) else { continue }
            hits.append(
                PluginSearchResult(
                    id: "capture.mode.\(item.id)",
                    pluginID: Self.pluginID,
                    title: title,
                    subtitle: nil,
                    iconName: item.icon,
                    categoryLabel: localize("capture.sidebar.title"),
                    score: 0.85
                )
            )
        }
        return hits
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        let mode = String(result.id.dropFirst("capture.mode.".count))
        if mode == "reopenPin" {
            _ = await MainActor.run { coordinator.reopenLastClosedPin() }
        } else {
            await hostActions.onCaptureRequested(mode, nil)
        }
    }

    // MARK: - Deep Links

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        switch request.action {
        case "open":
            let assetID = request.parameters["asset"].flatMap(UUID.init(uuidString:))
            await hostActions.openCaptureStudio(assetID)
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        case "region", "fullscreen", "repeat", "scrolling", "record":
            await hostActions.onCaptureRequested(request.action, nil)
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        case "delayed":
            let secs = request.parameters["seconds"].flatMap(Int.init)
            await hostActions.onCaptureRequested("delayed", secs)
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        case "reopenPin":
            let ok = await MainActor.run { coordinator.reopenLastClosedPin() }
            return PluginDeepLinkResponse(succeeded: ok, message: nil)
        default:
            throw PluginDeepLinkError.unsupportedAction(pluginID: Self.pluginID, action: request.action)
        }
    }

    // MARK: - Redacted Diagnostics

    public func diagnosticMetrics() async -> [String: String] {
        await MainActor.run {
            [
                "permissionState": coordinator.permissionState.rawValue,
                "postSelectionMode": coordinator.postSelectionMode.rawValue,
                "outputFormat": coordinator.outputOptions.format.rawValue,
                "activePinCount": "\(coordinator.activePinnedWindowCount)",
                "quickAccessCount": "\(coordinator.quickAccessCardCount)",
                "hasLastRect": coordinator.lastCapturedGlobalRect != nil ? "true" : "false"
            ]
        }
    }

    // MARK: - Helpers

    private func loadCGImage(for asset: WeaveAsset) async -> CGImage? {
        let repo = await MainActor.run { coordinator.repository }
        let data: Data?
        switch asset.payloadLocation {
        case .managedBlob(let blobID, let ext):
            data = try? await repo.readManagedBlob(id: blobID, fileExtension: ext)
        case .externalReference(let bookmark, let lastPath):
            if let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath) {
                data = try? Data(contentsOf: url)
            } else {
                data = nil
            }
        case .inlineText:
            data = nil
        }
        guard let data else { return nil }
        return Self.decodeCGImage(from: data)
    }

    private static func decodeCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
