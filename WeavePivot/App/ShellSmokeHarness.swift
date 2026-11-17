#if DEBUG
import AppKit
import Foundation

@MainActor
enum ShellSmokeHarness {
    static func emit(_ record: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
              let line = String(data: data, encoding: .utf8) else { return }
        print(line); fflush(stdout)
    }
    static func run(_ controller: ApplicationController) async -> Bool {
        var passed = 0; var failed = 0
        func check(_ id: String, _ value: @autoclosure () -> Bool) {
            let ok = value(); ok ? (passed += 1) : (failed += 1)
            emit(["check": id, "status": ok ? "pass" : "fail"])
        }
        emit(["scope": "native M0 shell + injected target/actions; no feature/PoC/data services",
              "os": ProcessInfo.processInfo.operatingSystemVersionString])
        check("status-entry-created", controller.menus.statusItem != nil)
        check("status-symbol-exists", controller.menus.statusItem?.button?.image != nil)
        check("launch-has-no-shell-window", NSApp.windows.filter { $0 is ShellWindow && $0.isVisible }.isEmpty)
        check("native-open-action", controller.menus.perform(.openHub))
        let firstHub = controller.windows.hub
        check("hub-visible", firstHub?.isVisible == true)
        check("repeat-open-action", controller.menus.perform(.openHub))
        check("hub-window-reused", controller.windows.hub === firstHub)
        check("single-hub-window", NSApp.windows.filter { ($0 as? ShellWindow)?.kind == .hub && $0.isVisible }.count == 1)
        check("native-settings-action", controller.menus.perform(.settings))
        let firstSettings = controller.windows.settings
        check("settings-visible", firstSettings?.isVisible == true)
        check("repeat-settings-action", controller.menus.perform(.settings))
        check("settings-window-reused", controller.windows.settings === firstSettings)
        check("settings-key-equivalent", controller.menus.item(.settings)?.keyEquivalent == ",")
        check("quit-key-equivalent", controller.menus.item(.quit)?.keyEquivalent == "q")
        controller.apply(.chooseLanguage(.en))
        check("english-native-menu", controller.menus.item(.settings)?.title == "Settings…")
        check("english-settings-title", controller.windows.settings?.title == "Settings…")
        controller.apply(.chooseLanguage(.zhHans))
        check("chinese-native-menu", controller.menus.item(.settings)?.title == "设置…")
        check("chinese-window-title", controller.windows.hub?.title == "织枢")
        controller.apply(.closeHub)
        check("hub-close-keeps-app-running", controller.state.isRunning && controller.windows.hub?.isVisible == false)
        controller.apply(.openHub)
        check("reopen-reuses-hub", controller.windows.hub === firstHub && firstHub?.isVisible == true)
        controller.apply(.closeHub); controller.apply(.closeSettings)
        check("last-window-close-keeps-menu", controller.menus.statusItem != nil && controller.state.isRunning)
        for run in 1...3 {
            let start = ShellProcessMetrics.sample(); let wall = ProcessInfo.processInfo.systemUptime
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            let finish = ShellProcessMetrics.sample(); let elapsed = ProcessInfo.processInfo.systemUptime - wall
            var record: [String: Any] = ["idleSample": run, "seconds": elapsed, "processCPUPercent": 100 * (finish.cpu - start.cpu) / elapsed]
            if let resident = finish.residentBytes { record["residentBytes"] = resident }
            emit(record)
        }
        // Actual native Quit target/action before checking closed resources.
        check("native-quit-action", controller.menus.perform(.quit))
        check("quit-state-stopped", !controller.state.isRunning)
        check("quit-removed-status", controller.menus.statusItem == nil)
        check("quit-no-visible-shell-window", NSApp.windows.filter { $0 is ShellWindow && $0.isVisible }.isEmpty)
        emit(["total": passed + failed, "passed": passed, "failed": failed, "skipped": 0])
        return failed == 0
    }
}
#endif
