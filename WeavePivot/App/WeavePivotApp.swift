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

    private var hasFinishedLaunching = false
    private var deferredOpenURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let safeModeRequested: Bool = {
            if CommandLine.arguments.contains("--safe-mode") { return true }
            if controller.automated { return false }
            return NSEvent.modifierFlags.contains(.option)
        }()
        controller.launch(safeMode: safeModeRequested)
        hasFinishedLaunching = true
        if !deferredOpenURLs.isEmpty {
            let queued = deferredOpenURLs
            deferredOpenURLs.removeAll()
            for url in queued {
                Task { @MainActor in
                    _ = await controller.handleIncomingOpenURL(url)
                }
            }
        }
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
        guard hasFinishedLaunching else {
            deferredOpenURLs.append(contentsOf: urls)
            return
        }
        for url in urls {
            Task { @MainActor in
                _ = await controller.handleIncomingOpenURL(url)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !controller.automated else { return false }
        if !flag || !controller.hasVisibleForegroundInteractiveWindow() {
            controller.openHubAtPreferredTab()
        }
        return true
    }

    private var terminationScheduled = false
    private var terminationReplied = false
    private var quitConfirmationActive = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !controller.automated else {
            controller.cleanUp()
            return .terminateNow
        }
        guard !terminationScheduled else { return .terminateLater }
        if controller.shouldConfirmBeforeQuit(appleEvent: NSAppleEventManager.shared().currentAppleEvent) {
            if quitConfirmationActive, controller.windows.bringQuitConfirmationToFrontIfPresent() {
                return .terminateCancel
            }
            quitConfirmationActive = true
            controller.windows.presentQuitConfirmation(
                onConfirm: { [weak self] in
                    guard let self else { return }
                    self.quitConfirmationActive = false
                    self.controller.quitSkippingConfirmation()
                },
                onCancel: { [weak self] in
                    guard let self else { return }
                    self.quitConfirmationActive = false
                }
            )
            // Return `.terminateCancel` so AppKit does not spin a nested `NSModalPanelRunLoopMode`
            // loop over a SwiftUI button click stack or starve `DispatchQueue.main` / `@MainActor`.
            return .terminateCancel
        }
        quitConfirmationActive = false
        controller.windows.dismissQuitConfirmation()
        beginAsyncTermination(sender)
        return .terminateLater
    }

    private func beginAsyncTermination(_ sender: NSApplication) {
        guard !terminationScheduled else { return }
        terminationScheduled = true
        var watchdogTask: Task<Void, Never>?
        let finishTermination: @MainActor () -> Void = { [weak self] in
            guard let self, !self.terminationReplied else { return }
            self.terminationReplied = true
            watchdogTask?.cancel()
            watchdogTask = nil
            sender.reply(toApplicationShouldTerminate: true)
        }
        watchdogTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            finishTermination()
        }
        Task { @MainActor [controller] in
            await controller.cleanUpAsync()
            finishTermination()
        }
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
