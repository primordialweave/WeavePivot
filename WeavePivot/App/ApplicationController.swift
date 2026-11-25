import AppKit
import Observation

/// Composition/lifecycle only. No feature/PoC/data/permission adapter is imported.
@MainActor
@Observable
final class ApplicationController: NSObject {
    /// The only property the SwiftUI shell views observe.
    private(set) var state = ShellState()
    let automated: Bool
    @ObservationIgnored var exitCode: Int32 = 0
    @ObservationIgnored lazy var windows = ShellWindowController(controller: self)
    @ObservationIgnored lazy var menus = ShellMenuController(controller: self)

    init(automated: Bool) { self.automated = automated; super.init() }

    func text(_ key: String) -> String { ShellL10n.text(key, language: state.language) }
    func launch() { menus.install() }

    func apply(_ action: ShellAction) {
        for effect in state.apply(action) {
            switch effect {
            case .showHub: windows.showHub(activate: !automated)
            case .showSettings: windows.showSettings(activate: !automated)
            case .closeHub: windows.closeHub()
            case .closeSettings: windows.closeSettings()
            case .relabel: menus.relabel(); windows.relabel()
            case .terminate:
                cleanUp()
                // The smoke owner must record its result before stopping the run loop.
                if !automated { NSApp.terminate(nil) }
            }
        }
    }

    @objc func openHub(_ sender: Any?) { apply(.openHub) }
    @objc func openSettings(_ sender: Any?) { apply(.openSettings) }
    @objc func quit(_ sender: Any?) { apply(.quit) }

    func cleanUp() { windows.shutDown(); menus.uninstall() }

    func finishAutomation() { if automated { stopRunLoop() } }

    private func stopRunLoop() {
        NSApp.stop(nil)
        if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                         timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(wake, atStart: false)
        }
    }
}
