import AppKit
import SwiftUI

@MainActor
final class ShellWindow: NSWindow {
    enum Kind: Equatable { case hub, settings }
    let kind: Kind
    init(kind: Kind, frame: CGRect) {
        self.kind = kind
        super.init(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { performClose(nil) } else { super.keyDown(with: event) }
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
            let hubFrame = frame(width: 1280, height: 800)
            let window = ShellWindow(kind: .hub, frame: hubFrame)
            window.minSize = NSSize(width: min(1024, hubFrame.width), height: min(640, hubFrame.height))
            window.contentView = NSHostingView(rootView: ShellHubView(controller: controller))
            window.delegate = self; window.ignoresMouseEvents = controller.automated
            hub = window
        }
        relabel(); show(hub, activate: activate)
    }

    func showSettings(activate: Bool) {
        guard let controller else { return }
        if settings == nil {
            let window = ShellWindow(kind: .settings, frame: frame(width: 560, height: 480))
            window.contentView = NSHostingView(rootView: ShellSettingsView(controller: controller))
            window.delegate = self; window.ignoresMouseEvents = controller.automated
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
        hub?.contentView = nil; settings?.contentView = nil
        hub = nil; settings = nil
    }
}
