import AppKit
import CryptoKit
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

/// Main-actor coordinator for Region Screen Capture (`CAP-01`):
/// permission check + explainer, multi-display overlay selection, `ScreenCaptureKit` capture,
/// Liquid Glass quick preview, and non-destructive Collect-to-Desk / Copy / Save.
@MainActor
@Observable
public final class CaptureCoordinator {
    public private(set) var session = CaptureSession()
    public private(set) var permissionState: PermissionState
    public private(set) var lastOutput: CaptureOutput?
    public private(set) var lastCollectedAssetID: UUID?
    public private(set) var lastErrorMessage: String?

    @ObservationIgnored public private(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let permissionProvider: any ScreenCapturePermissionProviding
    @ObservationIgnored public let capturer: any ScreenRegionCapturing
    @ObservationIgnored public let textRecognizer: any TextRecognizing
    @ObservationIgnored private let pasteboardWriter: @MainActor (Data, CGImage) -> Void
    @ObservationIgnored private let textPasteboardWriter: @MainActor (String) -> Void
    @ObservationIgnored private let localize: (String) -> String
    @ObservationIgnored private let presentsOverlays: Bool
    @ObservationIgnored public var onAssetCollected: (@MainActor (WeaveAsset, CaptureRegion) -> Void)?
    @ObservationIgnored public var onTextExtracted: (@MainActor (String) -> Void)?
    /// When enabled (`CLP-24`), region capture directly hangs onto Golden Weft & Desk and copies to pasteboard.
    @ObservationIgnored public var autoHangToWeft = false

    @ObservationIgnored private var isSelectionOverlayActive = false
    @ObservationIgnored private var isPreviewOverlayActive = false
    @ObservationIgnored private var isAnnotationOverlayActive = false
    @ObservationIgnored private var isPermissionOverlayActive = false
    @ObservationIgnored private var selectionWindows: [CaptureSelectionWindow] = []
    @ObservationIgnored private var previewPanel: CapturePreviewPanel?
    @ObservationIgnored private var annotationWindow: CaptureAnnotationWindow?
    @ObservationIgnored private var permissionWindow: CapturePermissionWindow?
    @ObservationIgnored private var pinnedWindows: [UUID: JadePinnedWindow] = [:]
    @ObservationIgnored private var headlessPinCount: Int = 0
    @ObservationIgnored private var escapeMonitor: Any?
    @ObservationIgnored private var captureGeneration: UInt64 = 0
    @ObservationIgnored private var captureTask: Task<Void, Never>?
    @ObservationIgnored private var collectionTask: Task<WeaveAsset?, Never>?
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

    public var hasActiveOverlays: Bool {
        isSelectionOverlayActive
            || isPreviewOverlayActive
            || isAnnotationOverlayActive
            || isPermissionOverlayActive
            || !selectionWindows.isEmpty
            || previewPanel != nil
            || annotationWindow != nil
            || permissionWindow != nil
    }

    /// Starts interactive region selection, or presents the permission recovery sheet when ungranted.
    @discardableResult
    public func beginInteractiveCapture() -> CapturePhase {
        guard isAvailable else { return session.phase }
        cancelOrDismiss()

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

    /// Completes region selection against explicit display geometries (also used by deterministic unit tests).
    public func completeSelection(globalRect: CGRect, displays: [CaptureDisplayGeometry]) async {
        guard !Task.isCancelled, let task = startCapture(globalRect: globalRect, displays: displays) else { return }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    @discardableResult
    private func startCapture(globalRect: CGRect, displays: [CaptureDisplayGeometry]) -> Task<Void, Never>? {
        guard isAvailable, captureTask == nil, collectionTask == nil else { return nil }
        dismissSelectionOverlays()
        guard case .success(let region) = CaptureSelectionGeometry.resolveRegion(globalRect: globalRect, displays: displays) else {
            session.cancelOrDismiss()
            return nil
        }
        session.commitSelection(region)
        let generation = captureGeneration
        let task = Task { [weak self] in
            guard let self else { return }
            await self.executeCapture(region, generation: generation)
        }
        captureTask = task
        return task
    }

    private func executeCapture(_ region: CaptureRegion, generation: UInt64) async {
        defer {
            if captureGeneration == generation {
                captureTask = nil
            }
        }
        do {
            // Yield one display frame so WindowServer clears selection scrim overlays before SCScreenshotManager captures.
            try await Task.sleep(for: .milliseconds(30))
            let output = try await capturer.capture(region: region)
            try Task.checkCancellation()
            guard captureGeneration == generation else { return }
            lastOutput = output
            if autoHangToWeft {
                let collected = await collectCaptureToDesk(output, generation: generation)
                try Task.checkCancellation()
                guard captureGeneration == generation else { return }
                if collected != nil {
                    pasteboardWriter(output.pngData, output.cgImage)
                    session.cancelOrDismiss()
                    return
                }
            }
            session.finishCapture(region)
            presentPreviewPanel(output)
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

    /// Copies the active capture PNG & image representation onto the system pasteboard.
    public func copyLastCapture() {
        guard let output = lastOutput else { return }
        pasteboardWriter(output.pngData, output.cgImage)
        dismissPreviewPanel()
        session.cancelOrDismiss()
    }

    /// Saves the active capture PNG directly to a chosen file URL.
    public func saveLastCapture(to url: URL) throws {
        guard let output = lastOutput else { return }
        try output.pngData.write(to: url, options: .atomic)
        dismissPreviewPanel()
        session.cancelOrDismiss()
    }

    /// Presents a native `NSSavePanel` to save the captured PNG non-destructively.
    public func presentSavePanelForLastCapture() {
        guard let output = lastOutput else { return }
        let generation = captureGeneration
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        let stamp = Int(Date().timeIntervalSince1970)
        panel.nameFieldStringValue = "WeavePivot-Capture-\(stamp).png"
        if panel.runModal() == .OK, captureGeneration == generation, let url = panel.url {
            do {
                try output.pngData.write(to: url, options: .atomic)
                dismissPreviewPanel()
                session.cancelOrDismiss()
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            }
        }
    }

    /// Persists the captured PNG into `ManagedBlobStore` and registers it in Weave Desk.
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

    private func collectCaptureToDesk(_ output: CaptureOutput, generation: UInt64) async -> WeaveAsset? {
        guard isAvailable, captureGeneration == generation, !Task.isCancelled else { return nil }
        let blobID = UUID()
        do {
            let digest = SHA256.hash(data: output.pngData)
            let fingerprint = digest.map { String(format: "%02x", $0) }.joined()
            let now = Date()
            let title = "\(output.region.pixelWidth) × \(output.region.pixelHeight) PNG"
            let asset = WeaveAsset(
                id: UUID(),
                kind: .image,
                scopes: [.deskResident],
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
                contentFingerprint: "capture-png:\(fingerprint)",
                sourceBundleID: Bundle.main.bundleIdentifier,
                isPinned: false,
                sourceAvailability: .available,
                byteCount: Int64(output.pngData.count),
                createdAt: now,
                updatedAt: now
            )
            let stored = try await repository.publishManagedAssets([
                .init(asset: asset, title: title, searchText: "\(title) screenshot capture png", blobData: output.pngData)
            ]).first
            guard captureGeneration == generation, !Task.isCancelled, let stored else { return stored }
            lastCollectedAssetID = stored.id
            onAssetCollected?(stored, output.region)
            return stored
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

    /// Runs offline Apple Vision OCR on `lastOutput` via `TaskEngine` (`CAP-02`, `TC-CAP-04`).
    @discardableResult
    public func extractTextFromLastCapture() async -> UUID? {
        guard isAvailable, let output = lastOutput else { return nil }
        dismissPreviewPanel()
        session.cancelOrDismiss()
        return await runOCRTask(cgImage: output.cgImage, inputAssetIDs: [], generation: lifecycleGeneration)
    }

    /// Runs offline Apple Vision OCR on a stored captured image asset via `TaskEngine`.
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

    /// Pins the most recent screenshot as an always-on-top Jade Pinning reference (`ADR-018 #4`).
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

    /// Pins a stored Desk/Captures image asset as a Jade Pinning reference window.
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

    public func cancelOrDismiss() {
        captureGeneration &+= 1
        captureTask?.cancel()
        collectionTask?.cancel()
        captureTask = nil
        collectionTask = nil
        lastOutput = nil
        lastErrorMessage = nil
        dismissSelectionOverlays()
        dismissPreviewPanel()
        dismissAnnotationWindow()
        dismissPermissionWindow()
        session.cancelOrDismiss()
    }

    public func replaceRepository(_ repository: SQLiteAssetRepository) {
        self.repository = repository
    }

    public func shutDown() {
        isAvailable = false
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
            let text = try await recognizer.recognizeText(in: cgImage, languages: ["zh-Hans", "zh-Hant", "en-US"])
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

    private func presentPinnedWindow(image: NSImage) {
        let pinID = UUID()
        headlessPinCount += 1
        guard presentsOverlays, NSApp != nil else { return }
        let window = JadePinnedWindow(image: image) { [weak self] in
            guard let self else { return }
            self.pinnedWindows[pinID]?.orderOut(nil)
            self.pinnedWindows[pinID]?.close()
            self.pinnedWindows.removeValue(forKey: pinID)
            self.headlessPinCount = max(0, self.headlessPinCount - 1)
        }
        pinnedWindows[pinID] = window
        window.orderFrontRegardless()
    }

    // MARK: - Window Helpers

    private func presentSelectionOverlays() {
        isSelectionOverlayActive = true
        guard presentsOverlays, NSApp != nil else { return }

        let screens = NSScreen.screens
        let generation = captureGeneration
        let geometries: [CaptureDisplayGeometry] = screens.compactMap { screen in
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else {
                return nil
            }
            return CaptureDisplayGeometry(
                displayID: id,
                framePoints: screen.frame,
                backingScaleFactor: max(1, screen.backingScaleFactor)
            )
        }

        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                MainActor.assumeIsolated {
                    self?.cancelOrDismiss()
                }
                return nil
            }
            return event
        }

        for screen in screens {
            let window = CaptureSelectionWindow(
                screen: screen,
                badgeFormatter: { ptW, ptH, pxW, pxH in "\(ptW) × \(ptH) pt · \(pxW) × \(pxH) px" },
                onComplete: { [weak self] globalRect in
                    guard let self, self.captureGeneration == generation, self.isSelectionOverlayActive else { return }
                    self.startCapture(globalRect: globalRect, displays: geometries)
                },
                onCancel: { [weak self] in
                    self?.cancelOrDismiss()
                }
            )
            selectionWindows.append(window)
            window.orderFrontRegardless()
        }
        selectionWindows.first?.makeKeyAndOrderFront(nil)
        NSApp?.activate()
    }

    private func presentPreviewPanel(_ output: CaptureOutput) {
        dismissPreviewPanel()
        isPreviewOverlayActive = true
        guard presentsOverlays, NSApp != nil else { return }

        let generation = captureGeneration
        let panel = CapturePreviewPanel(
            output: output,
            localize: localize,
            onCopy: { [weak self] in
                self?.copyLastCapture()
            },
            onSave: { [weak self] in
                self?.presentSavePanelForLastCapture()
            },
            onAnnotate: { [weak self] in
                self?.presentAnnotationEditorForLastCapture()
            },
            onExtractText: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.captureGeneration == generation else { return }
                    _ = await self.extractTextFromLastCapture()
                }
            },
            onPin: { [weak self] in
                self?.pinLastCaptureToScreen()
            },
            onCollectToDesk: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.captureGeneration == generation else { return }
                    _ = await self.collectLastCaptureToDesk()
                }
            },
            onDismiss: { [weak self] in
                self?.cancelOrDismiss()
            }
        )
        previewPanel = panel
        panel.orderFrontRegardless()
    }

    public func presentAnnotationEditorForLastCapture() {
        guard let output = lastOutput else { return }
        dismissPreviewPanel()
        dismissAnnotationWindow()
        isAnnotationOverlayActive = true
        guard presentsOverlays, NSApp != nil else { return }

        let editor = CaptureAnnotationWindow(
            output: output,
            localize: localize,
            onCommit: { [weak self] updated in
                guard let self else { return }
                self.lastOutput = updated
                self.dismissAnnotationWindow()
                self.presentPreviewPanel(updated)
            },
            onCancel: { [weak self] in
                guard let self else { return }
                self.dismissAnnotationWindow()
                if let current = self.lastOutput {
                    self.presentPreviewPanel(current)
                }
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

    private func dismissSelectionOverlays() {
        isSelectionOverlayActive = false
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
        for window in selectionWindows {
            window.orderOut(nil)
            window.close()
        }
        selectionWindows.removeAll()
    }

    private func dismissPreviewPanel() {
        isPreviewOverlayActive = false
        previewPanel?.orderOut(nil)
        previewPanel?.close()
        previewPanel = nil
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
        item.setData(pngData, forType: .png)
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

/// V0.1 Built-in Region Screen Capture Plugin (`CAP-01`, ADR-016).
public final class CapturePlugin: @unchecked Sendable,
    WeavePlugin,
    IslandPanelContributing,
    QuickCommandContributing
{
    public static let pluginID = "builtin.capture"

    public let manifest: PluginManifest
    public let acceptedDropTypeIdentifiers: [String] = []
    public let quickCommands = [
        QuickCommandDescriptor(
            id: "capture.region",
            titleKey: "shortcut.action.captureRegion",
            iconSystemName: WeaveSystemIcon.captureRegion.preferredSymbolName
        )
    ]

    public let coordinator: CaptureCoordinator
    private var activeContext: PluginContext?

    public init(coordinator: CaptureCoordinator) {
        self.coordinator = coordinator
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "island.action.capture",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.screenCapture, .assetStoreReadWrite, .pasteboardWrite],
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
        await coordinator.resumeCaptureActions()
    }

    public func deactivate() async {
        activeContext = nil
        await MainActor.run {
            coordinator.shutDown()
        }
    }

    public var isActivated: Bool { activeContext != nil }
}
