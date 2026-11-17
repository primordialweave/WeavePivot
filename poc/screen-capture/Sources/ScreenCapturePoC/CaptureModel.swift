import AppKit
import CaptureDomain
import SwiftUI
import ScreenCaptureKit

@MainActor
final class CaptureModel: ObservableObject {
    @Published private(set) var session = CaptureSession()
    @Published private(set) var image: CGImage?
    @Published private(set) var message: String?
    let automated: Bool
    private var selectionWindow: RegionSelectionWindow?
    private var captureTask: Task<Void, Never>?

    init(automated: Bool) { self.automated = automated }

    func beginRegion() {
        guard !automated else { return }
        cancel()
        session.begin(permissionGranted: CGPreflightScreenCaptureAccess())
        guard session.phase == .selecting else { return }
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main else {
            cancel(); message = L10n.text("capture.failure"); return
        }
        let window = RegionSelectionWindow(screen: screen, accepted: { [weak self] rect in
            self?.selected(rect, screen: screen)
        }, cancelled: { [weak self] in self?.cancel() })
        selectionWindow = window
        window.makeKeyAndOrderFront(nil) // Explicit user request only.
    }

    private func selected(_ rect: CGRect, screen: NSScreen) {
        guard session.phase == .selecting else { return }
        selectionWindow?.orderOut(nil); selectionWindow?.close(); selectionWindow = nil
        session.selectRegion()
        let generation = session.generation
        captureTask = Task { [weak self] in
            do {
                let image = try await CaptureService.captureRegion(screen: screen, globalRect: rect)
                guard !Task.isCancelled, let self, self.session.generation == generation else { return }
                self.session.complete(generation: generation)
                if self.session.hasAsset { self.image = image }
            } catch {
                guard !Task.isCancelled, let self, self.session.generation == generation else { return }
                let cocoa = error as NSError
                if (error as? CaptureService.Failure) == .notAuthorized
                    || (cocoa.domain == SCStreamErrorDomain && cocoa.code == -3801) {
                    self.session.begin(permissionGranted: false)
                } else { self.session.fail(generation: generation) }
                self.message = L10n.text("capture.failure")
            }
        }
    }

    func requestPermission() {
        guard !automated else { return }
        _ = CGRequestScreenCaptureAccess() // User clicked this labeled permission action.
        beginRegion()
    }

    func openSettings() {
        guard !automated, let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") else { return }
        NSWorkspace.shared.open(appURL)
    }

    func cancel() {
        captureTask?.cancel(); captureTask = nil
        selectionWindow?.orderOut(nil); selectionWindow?.close(); selectionWindow = nil
        session.cancel(); image = nil; message = nil
    }

    func copy() {
        guard !automated, let image else { return }
        do {
            let data = try CaptureService.png(image)
            let board = NSPasteboard.general
            // Explicit manual Copy stays on this Mac; do not opt into Universal Clipboard.
            board.prepareForNewContents(with: [.currentHostOnly])
            if !board.setData(data, forType: .png) { message = L10n.text("capture.failure") }
        } catch { message = L10n.text("capture.failure") }
    }

    func save() {
        guard !automated, let image else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]; panel.nameFieldStringValue = "Capture.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try CaptureService.png(image).write(to: url, options: .atomic) }
        catch { message = L10n.text("capture.failure") }
    }
}
