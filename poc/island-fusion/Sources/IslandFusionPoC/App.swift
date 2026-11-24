import AppKit
import FusionDomain

@main
@MainActor
enum IslandFusionPoCApp {
    static func main() {
        let options = Options.parse(CommandLine.arguments)
        if let directory = options.renderDirectory {
            exit(OffscreenRenderer.run(directory: directory) ? 0 : 1)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate(options: options)
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
        exit(delegate.exitCode)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let options: Options
    private var coordinator: IslandCoordinator?
    private var statusItem: NSStatusItem?
    private let hotkey = HotkeyBridge()
    var exitCode: Int32 = 0

    init(options: Options) { self.options = options }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let coordinator = IslandCoordinator(options: options) else {
            emit(["error": "no-usable-display-for-fixed-canvas"])
            exitCode = 2
            finish()
            return
        }
        self.coordinator = coordinator
        if options.smoke {
            Task {
                exitCode = await SmokeHarness.run(coordinator, hotkey: hotkey, originalFrontmost: frontmost) ? 0 : 1
                finish()
            }
            return
        }
        if options.frameProbe {
            Task {
                await Probes.frames(coordinator)
                finish()
            }
            return
        }
        if let seconds = options.idleProbe {
            Task {
                await Probes.idle(coordinator, seconds: seconds)
                finish()
            }
            return
        }
        emit(["mode": coordinator.model.layout.mode.rawValue, "panelFrame": NSStringFromRect(coordinator.panel.frame),
              "screenFrame": NSStringFromRect(coordinator.screenFrame), "level": coordinator.panel.level.rawValue,
              "reduceMotion": coordinator.model.reduceMotion, "reduceTransparency": coordinator.model.reduceTransparency])
        installMenu()
        if options.hotkey {
            HotkeyBridge.action = { [weak self] in self?.coordinator?.hotkeyPressed() }
            emit(["hotkey": "option-space", "registerStatus": Int(hotkey.register())])
        }
    }

    private func installMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "circle.hexagongrid", accessibilityDescription: T.s("织岛融合实验", "Island fusion PoC"))
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, key: String = "") {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
        }
        add(T.s("唤起检索", "Open search"), #selector(search))
        add(T.s("模拟截图入岛", "Simulate capture"), #selector(capture))
        add(T.s("模拟被动剪贴板记录", "Simulate passive clipboard record"), #selector(passive))
        add(T.s("模拟失败", "Simulate failure"), #selector(fail))
        menu.addItem(.separator())
        add(T.s("切换雾隐", "Toggle mist shield"), #selector(mist))
        add(T.s("切换无刘海胶囊", "Toggle notch-free capsule"), #selector(detached))
        add(T.s("切换减少动态效果（仅本实验）", "Toggle reduce motion (PoC only)"), #selector(reduceMotion))
        add(T.s("墨晕慢放 ×5", "Slow ink bloom ×5"), #selector(slowBloom))
        menu.addItem(.separator())
        add(T.s("退出", "Quit"), #selector(quit), key: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func search() { coordinator?.hotkeyPressed() }
    @objc private func capture() { coordinator?.simulateCapture() }
    @objc private func passive() { coordinator?.deliver(.passiveClipboard, from: NSEvent.mouseLocation) }
    @objc private func fail() {
        guard let coordinator else { return }
        if coordinator.model.context.state == .dormant { coordinator.send(.hoverElapsed); coordinator.send(.clicked) }
        coordinator.send(.failed)
    }
    @objc private func mist() { coordinator?.toggleMist() }
    @objc private func detached() { coordinator.map { $0.setDetached(!$0.forceDetached) } }
    @objc private func reduceMotion() { coordinator.map { $0.model.reduceMotion.toggle() } }
    @objc private func slowBloom() {
        coordinator.map { $0.model.bloomDuration = $0.model.bloomDuration > InkBloom.duration ? InkBloom.duration : InkBloom.duration * 5 }
    }
    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) { cleanUp() }

    private func cleanUp() {
        hotkey.unregister()
        coordinator?.stop()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    /// `terminate` would exit 0 before `main` can return the check status.
    private func finish() {
        cleanUp()
        NSApp.stop(nil)
        if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(wake, atStart: false)
        }
    }
}
