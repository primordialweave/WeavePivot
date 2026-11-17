import AppKit

enum ShellMenuAction: String { case openHub, settings, quit }

@MainActor
final class ShellMenuController {
    private weak var controller: ApplicationController?
    private(set) var statusItem: NSStatusItem?
    private(set) var statusMenu: NSMenu?

    init(controller: ApplicationController) { self.controller = controller }

    func install() {
        guard statusItem == nil else { return }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        relabel()
    }

    func relabel() {
        guard let controller else { return }
        let name = controller.text("app.name")
        let image = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: name)
        image?.isTemplate = true
        statusItem?.button?.image = image
        statusItem?.button?.setAccessibilityLabel(name)
        statusMenu = makeMenu()
        statusItem?.menu = statusMenu
        let main = NSMenu()
        let application = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        application.submenu = makeMenu(); main.addItem(application)
        NSApp.mainMenu = main
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        guard let controller else { return menu }
        let entries: [(ShellMenuAction, String, Selector, String)] = [
            (.openHub, "shell.open", #selector(ApplicationController.openHub(_:)), "o"),
            (.settings, "settings.title", #selector(ApplicationController.openSettings(_:)), ","),
            (.quit, "app.quit", #selector(ApplicationController.quit(_:)), "q")
        ]
        for (action, key, selector, equivalent) in entries {
            if action == .quit { menu.addItem(.separator()) }
            let item = NSMenuItem(title: controller.text(key), action: selector, keyEquivalent: equivalent)
            item.target = controller
            item.isEnabled = !controller.automated
            item.identifier = NSUserInterfaceItemIdentifier(action.rawValue)
            menu.addItem(item)
        }
        return menu
    }

    func item(_ action: ShellMenuAction) -> NSMenuItem? {
        statusMenu?.items.first { $0.identifier?.rawValue == action.rawValue }
    }

    /// Native target/action route used by smoke; physical menu clicks are separate.
    func perform(_ action: ShellMenuAction) -> Bool {
        guard let item = item(action), let selector = item.action else { return false }
        return NSApp.sendAction(selector, to: item.target, from: item)
    }

    func uninstall() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil; statusMenu = nil
    }
}
