import AppKit
import QuickLookUI
import SwiftUI

@MainActor
final class ShellWindow: NSWindow {
    enum Kind: Equatable { case hub, settings }
    let kind: Kind
    init(kind: Kind, frame: CGRect) {
        self.kind = kind
        super.init(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { performClose(nil) } else { super.keyDown(with: event) }
    }

    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated {
            kind == .hub
        }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let sharedPanel = QLPreviewPanel.shared() else { return }
            (ClipboardQuickLookController.activeController ?? .shared).beginControl(for: sharedPanel)
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let sharedPanel = QLPreviewPanel.shared() else { return }
            (ClipboardQuickLookController.activeController ?? .shared).endControl(for: sharedPanel)
        }
    }
}

@MainActor
final class ShellWindowController: NSObject, NSWindowDelegate {
    private weak var controller: ApplicationController?
    private(set) var hub: ShellWindow?
    private(set) var settings: ShellWindow?
    init(controller: ApplicationController) { self.controller = controller; super.init() }

    func showHub(activate: Bool) {
        guard let controller else { return }
        if hub == nil {
            let hubFrame = frame(width: JadeLayout.windowDefaultWidth, height: JadeLayout.windowDefaultHeight)
            let window = ShellWindow(kind: .hub, frame: hubFrame)
            window.minSize = NSSize(
                width: min(JadeLayout.windowMinWidth, hubFrame.width),
                height: min(JadeLayout.windowMinHeight, hubFrame.height)
            )
            // Attach an empty unified NSToolbar (0 items) so macOS 26 positions the traffic lights
            // at the modern inset (19, 19) concentrically inside the floatingGlass sidebar rail,
            // while keeping the top bar 100% custom Jade controls with zero system toolbar chrome.
            window.toolbar = NSToolbar(identifier: "WeavePivotHubTitlebar")
            window.toolbarStyle = .unified
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            let hosting = NSHostingController(rootView: ShellHubView(controller: controller))
            hosting.sizingOptions = []
            window.contentViewController = hosting
            window.setFrame(hubFrame, display: false)
            window.initialFirstResponder = nil
            window.delegate = self
            window.ignoresMouseEvents = controller.automated
            hub = window
        }
        relabel(); show(hub, activate: activate)
        if activate {
            hub?.makeFirstResponder(nil)
        }
    }

    func showSettings(activate: Bool) {
        guard let controller else { return }
        if settings == nil {
            let settingsFrame = frame(width: 1120, height: 700)
            let window = ShellWindow(kind: .settings, frame: settingsFrame)
            window.contentMinSize = NSSize(width: min(820, settingsFrame.width), height: min(540, settingsFrame.height))
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            let hosting = NSHostingController(rootView: ShellSettingsView(controller: controller, standaloneWindow: true))
            hosting.sizingOptions = []
            window.contentViewController = hosting
            window.setFrame(settingsFrame, display: false)
            window.delegate = self
            window.ignoresMouseEvents = controller.automated
            settings = window
        }
        relabel(); show(settings, activate: activate)
    }

    private func show(_ window: NSWindow?, activate: Bool) {
        if activate { NSApp?.activate(); window?.makeKeyAndOrderFront(nil) }
        else { window?.orderFrontRegardless() }
    }

    private func frame(width: CGFloat, height: CGFloat) -> CGRect {
        guard let area = NSScreen.main?.visibleFrame else { return CGRect(x: 100, y: 100, width: width, height: height) }
        let size = CGSize(width: min(width, area.width), height: min(height, area.height))
        return CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
    }

    func relabel() {
        guard let controller else { return }
        hub?.title = controller.text("app.name"); settings?.title = controller.text("settings.title")
        hub?.setAccessibilityLabel(controller.text("app.name"))
        settings?.setAccessibilityLabel(controller.text("settings.title"))
    }
    func closeHub() { hub?.close() }
    func closeSettings() { settings?.close() }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? ShellWindow else { return }
        controller?.apply(window.kind == .hub ? .hubDidClose : .settingsDidClose)
    }
    func shutDown() {
        hub?.close(); settings?.close()
        hub?.contentViewController = nil; settings?.contentViewController = nil
        hub?.contentView = nil; settings?.contentView = nil
        hub = nil; settings = nil
    }
}
