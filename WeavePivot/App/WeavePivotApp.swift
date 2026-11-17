import AppKit
import Darwin

@main
@MainActor
enum WeavePivotApp {
    static func main() {
        let application = NSApplication.shared
        let delegate = ShellAppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
        withExtendedLifetime(delegate) {}
        exit(delegate.controller.exitCode)
    }
}

@MainActor
final class ShellAppDelegate: NSObject, NSApplicationDelegate {
    #if DEBUG
    let controller = ApplicationController(automated: CommandLine.arguments.contains("--smoke") || CommandLine.arguments.contains("--negative-control"))
    #else
    let controller = ApplicationController(automated: false)
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.launch()
        #if DEBUG
        if CommandLine.arguments.contains("--negative-control") {
            ShellSmokeHarness.emit(["intentionalNegativeControl": true, "total": 1, "passed": 0, "failed": 1, "skipped": 0])
            controller.exitCode = 1
            controller.apply(.quit)
            controller.finishAutomation()
        } else if CommandLine.arguments.contains("--smoke") {
            Task {
                controller.exitCode = await ShellSmokeHarness.run(controller) ? 0 : 1
                controller.apply(.quit)
                controller.finishAutomation()
            }
        }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) { controller.cleanUp() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
