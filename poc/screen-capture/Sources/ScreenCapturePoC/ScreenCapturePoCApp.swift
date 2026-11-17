import AppKit
import SwiftUI
import Darwin

@main
@MainActor
enum ScreenCapturePoCApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = CaptureAppDelegate()
        app.delegate = delegate; app.setActivationPolicy(.regular)
        app.run()
        withExtendedLifetime(delegate) {}
        exit(delegate.exitCode)
    }
}

@MainActor
final class CaptureAppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var model: CaptureModel?
    var exitCode: Int32 = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let negativeControl = CommandLine.arguments.contains("--negative-control")
        let automated = CommandLine.arguments.contains("--self-test") || negativeControl
        let model = CaptureModel(automated: automated); self.model = model
        let window = NSWindow(contentRect: CGRect(x: 400, y: 300, width: 720, height: 480),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.title = L10n.text("capture.title")
        window.contentView = NSHostingView(rootView: CaptureView(model: model))
        window.orderFrontRegardless(); self.window = window
        let menu = NSMenu()
        let item = NSMenuItem(); let appMenu = NSMenu()
        appMenu.addItem(withTitle: L10n.text("app.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = appMenu; menu.addItem(item); NSApp.mainMenu = menu
        if automated {
            Task {
                if negativeControl {
                    CaptureNativeHarness.emit(["intentionalNegativeControl": true, "total": 1, "passed": 0, "failed": 1, "skipped": 0])
                    exitCode = 1
                } else {
                    exitCode = await CaptureNativeHarness.run(mainWindow: window, model: model) ? 0 : 1
                }
                model.cancel(); window.orderOut(nil); window.close()
                NSApp.stop(nil)
                if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                                timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                    NSApp.postEvent(wake, atStart: false)
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { model?.cancel() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !CommandLine.arguments.contains("--self-test") && !CommandLine.arguments.contains("--negative-control")
    }
}
