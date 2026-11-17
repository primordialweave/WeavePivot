import AppKit
import Darwin

@main
@MainActor
enum NotchWindowPoCApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = PoCApplicationDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
        exit(delegate.exitCode)
    }
}

@MainActor
final class PoCApplicationDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: IslandWindowCoordinator?
    private var statusItem: NSStatusItem?
    var exitCode: Int32 = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let originalFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let coordinator = IslandWindowCoordinator(automated: CommandLine.arguments.contains("--smoke"))
        self.coordinator = coordinator
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: L10n.text("island.title"))
        let menu = NSMenu()
        menu.addItem(withTitle: L10n.text("island.open"), action: #selector(openIsland), keyEquivalent: "")
        menu.addItem(withTitle: L10n.text("island.expand"), action: #selector(expandIsland), keyEquivalent: "")
        menu.addItem(withTitle: L10n.text("island.detached"), action: #selector(toggleDetached), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.text("app.quit"), action: #selector(quit), keyEquivalent: "q")
        for entry in menu.items { entry.target = self }
        item.menu = menu
        statusItem = item
        if CommandLine.arguments.contains("--smoke") {
            Task {
                exitCode = await NativeSmokeHarness.run(coordinator, originalFrontmost: originalFrontmost) ? 0 : 1
                // NSApplication.terminate exits with 0 before main can return our smoke status.
                // Stop this experiment's run loop and wake it so main returns the check status.
                cleanUp()
                NSApp.stop(nil)
                if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero,
                                                modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                context: nil, subtype: 0, data1: 0, data2: 0) {
                    NSApp.postEvent(wake, atStart: false)
                }
            }
        }
    }

    @objc private func openIsland() { coordinator?.invoke() }
    @objc private func expandIsland() { coordinator?.invoke(expanded: true) }
    @objc private func toggleDetached() { coordinator?.toggleDetached() }
    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        cleanUp()
    }

    private func cleanUp() {
        coordinator?.stop()
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }
}
