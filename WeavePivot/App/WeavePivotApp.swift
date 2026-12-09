import AppKit
import Darwin
import WeavePluginKit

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
    let controller = ApplicationController(
        automated: CommandLine.arguments.contains("--smoke")
            || CommandLine.arguments.contains("--negative-control")
            || CommandLine.arguments.contains("--motion-bench"),
        suppressesMotion: CommandLine.arguments.contains("--smoke")
            || CommandLine.arguments.contains("--negative-control")
    )
    #else
    let controller = ApplicationController(automated: false)
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        let safeModeRequested: Bool = {
            if CommandLine.arguments.contains("--safe-mode") { return true }
            if controller.automated { return false }
            return NSEvent.modifierFlags.contains(.option)
        }()
        controller.launch(safeMode: safeModeRequested)
        #if DEBUG
        if CommandLine.arguments.contains("--negative-control") {
            ShellSmokeHarness.emit(["intentionalNegativeControl": true, "total": 1, "passed": 0, "failed": 1, "skipped": 0])
            controller.exitCode = 1
            controller.apply(.quit)
            controller.finishAutomation()
        } else if CommandLine.arguments.contains("--motion-bench") {
            let outPath: String? = {
                guard let idx = CommandLine.arguments.firstIndex(of: "--motion-bench-out"),
                      idx + 1 < CommandLine.arguments.count else { return nil }
                return CommandLine.arguments[idx + 1]
            }()
            Task {
                controller.exitCode = await MotionBenchmarkHarness.run(controller, outputPath: outPath) ? 0 : 1
                controller.apply(.quit)
                controller.finishAutomation()
            }
        } else if CommandLine.arguments.contains("--smoke") {
            Task {
                controller.exitCode = await ShellSmokeHarness.run(controller) ? 0 : 1
                controller.apply(.quit)
                controller.finishAutomation()
            }
        }
        #endif
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            Task { @MainActor in
                _ = await controller.handleDeepLinkURL(url)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !controller.automated else { return false }
        if !flag {
            controller.openHubAtPreferredTab()
        }
        return true
    }

    private var terminationScheduled = false
    private var terminationReplied = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !controller.automated else {
            controller.cleanUp()
            return .terminateNow
        }
        guard !terminationScheduled else { return .terminateLater }
        terminationScheduled = true
        let finishTermination: @MainActor () -> Void = { [weak self] in
            guard let self, !self.terminationReplied else { return }
            self.terminationReplied = true
            sender.reply(toApplicationShouldTerminate: true)
        }
        Task { @MainActor [controller] in
            await controller.cleanUpAsync()
            finishTermination()
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            finishTermination()
        }
        return .terminateLater
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        controller.refreshLivePermissionStates()
        if !controller.automated {
            controller.refreshLaunchAtLoginState()
        }
    }

    func applicationWillTerminate(_ notification: Notification) { controller.cleanUp() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
