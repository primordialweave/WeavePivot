import AppKit
import CryptoKit
import Foundation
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
    @ObservationIgnored public let permissionProvider: any ScreenCapturePermissionProviding
    @ObservationIgnored public let capturer: any ScreenRegionCapturing
    @ObservationIgnored private let pasteboardWriter: @MainActor (Data, CGImage) -> Void
    @ObservationIgnored private let localize: (String) -> String
    @ObservationIgnored private let presentsOverlays: Bool
    @ObservationIgnored public var onAssetCollected: (@MainActor (WeaveAsset) -> Void)?

    @ObservationIgnored private var isSelectionOverlayActive = false
    @ObservationIgnored private var isPreviewOverlayActive = false
    @ObservationIgnored private var isPermissionOverlayActive = false
    @ObservationIgnored private var selectionWindows: [CaptureSelectionWindow] = []
    @ObservationIgnored private var previewPanel: CapturePreviewPanel?
    @ObservationIgnored private var permissionWindow: CapturePermissionWindow?
    @ObservationIgnored private var escapeMonitor: Any?

    public init(
        repository: SQLiteAssetRepository,
        permissionProvider: any ScreenCapturePermissionProviding = SystemScreenCapturePermissionProvider(),
        capturer: any ScreenRegionCapturing = SystemScreenCaptureBroker(),
        pasteboardWriter: @escaping @MainActor (Data, CGImage) -> Void = CaptureCoordinator.defaultPasteboardWrite,
        localize: @escaping (String) -> String = { $0 },
        presentsOverlays: Bool = true
    ) {
        self.repository = repository
        self.permissionProvider = permissionProvider
        self.capturer = capturer
        self.pasteboardWriter = pasteboardWriter
        self.localize = localize
        self.presentsOverlays = presentsOverlays
        self.permissionState = permissionProvider.currentPermissionState()
    }

    public var hasActiveOverlays: Bool {
        isSelectionOverlayActive
            || isPreviewOverlayActive
            || isPermissionOverlayActive
            || !selectionWindows.isEmpty
            || previewPanel != nil
            || permissionWindow != nil
    }

    /// Starts interactive region selection, or presents the permission recovery sheet when ungranted.
    @discardableResult
    public func beginInteractiveCapture() -> CapturePhase {
        lastErrorMessage = nil
        dismissAllOverlays(resetSession: false)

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
        permissionProvider.openScreenRecordingSettings()
    }

    /// Completes region selection against explicit display geometries (also used by deterministic unit tests).
    public func completeSelection(globalRect: CGRect, displays: [CaptureDisplayGeometry]) async {
        dismissSelectionOverlays()
        switch CaptureSelectionGeometry.resolveRegion(globalRect: globalRect, displays: displays) {
        case .failure:
            session.cancelOrDismiss()
            return
        case .success(let region):
            session.commitSelection(region)
            // Yield one display frame so WindowServer clears selection scrim overlays before SCScreenshotManager captures.
            try? await Task.sleep(for: .milliseconds(30))
            do {
                let output = try await capturer.capture(region: region)
                lastOutput = output
                session.finishCapture(region)
                presentPreviewPanel(output)
            } catch {
                lastErrorMessage = error.localizedDescription
                session.failCapture(error.localizedDescription)
            }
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
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        let stamp = Int(Date().timeIntervalSince1970)
        panel.nameFieldStringValue = "WeavePivot-Capture-\(stamp).png"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try output.pngData.write(to: url, options: .atomic)
                dismissPreviewPanel()
                session.cancelOrDismiss()
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }
    }

    /// Persists the captured PNG into `ManagedBlobStore` and registers it in Weave Desk.
    @discardableResult
    public func collectLastCaptureToDesk() async -> WeaveAsset? {
        guard let output = lastOutput else { return nil }
        let asset = await collectCaptureToDesk(output)
        dismissPreviewPanel()
        session.cancelOrDismiss()
        return asset
    }

    @discardableResult
    public func collectCaptureToDesk(_ output: CaptureOutput) async -> WeaveAsset? {
        let blobID = UUID()
        do {
            _ = try await repository.storeManagedBlob(id: blobID, data: output.pngData, fileExtension: "png")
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
            let stored = try await repository.upsert(
                asset,
                title: title,
                searchText: "\(title) screenshot capture png"
            )
            lastCollectedAssetID = stored.id
            onAssetCollected?(stored)
            return stored
        } catch {
            lastErrorMessage = error.localizedDescription
            session.failCapture(error.localizedDescription)
            return nil
        }
    }

    public func cancelOrDismiss() {
        dismissAllOverlays(resetSession: true)
    }

    public func replaceRepository(_ repository: SQLiteAssetRepository) {
        self.repository = repository
    }

    public func shutDown() {
        dismissAllOverlays(resetSession: true)
        lastOutput = nil
        lastErrorMessage = nil
    }

    // MARK: - Window Helpers

    private func presentSelectionOverlays() {
        isSelectionOverlayActive = true
        guard presentsOverlays, NSApp != nil else { return }

        let screens = NSScreen.screens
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
                badgeFormatter: { w, h in "\(w) × \(h) px" },
                onComplete: { [weak self] globalRect in
                    guard let self else { return }
                    Task {
                        await self.completeSelection(globalRect: globalRect, displays: geometries)
                    }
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

        let panel = CapturePreviewPanel(
            output: output,
            localize: localize,
            onCopy: { [weak self] in
                self?.copyLastCapture()
            },
            onSave: { [weak self] in
                self?.presentSavePanelForLastCapture()
            },
            onCollectToDesk: { [weak self] in
                guard let self else { return }
                Task { @MainActor in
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

    private func dismissAllOverlays(resetSession: Bool) {
        dismissSelectionOverlays()
        dismissPreviewPanel()
        dismissPermissionWindow()
        if resetSession {
            session.cancelOrDismiss()
        }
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

    private func dismissPermissionWindow() {
        isPermissionOverlayActive = false
        permissionWindow?.orderOut(nil)
        permissionWindow?.close()
        permissionWindow = nil
    }

    public static func defaultPasteboardWrite(pngData: Data, cgImage: CGImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setData(pngData, forType: .png)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        if let tiff = rep.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        pasteboard.writeObjects([item])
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
            version: "0.1.0",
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
    }

    public func deactivate() async {
        activeContext = nil
        await MainActor.run {
            coordinator.shutDown()
        }
    }

    public var isActivated: Bool { activeContext != nil }
}
