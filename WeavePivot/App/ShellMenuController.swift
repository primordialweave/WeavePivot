import AppKit
import CoreGraphics
import os
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Revoked synchronously when a status item is removed, including while its menu is tracking.
final class PinnedPluginStatusAccess: Sendable {
    private let valid = OSAllocatedUnfairLock(initialState: true)

    var isValid: Bool { valid.withLock { $0 } }

    func revoke() {
        valid.withLock { $0 = false }
    }
}

struct PinnedPluginMenuSelection: Sendable {
    let pluginID: String
    let registrationID: UUID
    let access: PinnedPluginStatusAccess
    var itemID: String? = nil
}

enum ShellMenuAction: String {
    case toggleIsland, captureRegion, captureRepeatLast, captureFullscreen, captureDelayed, captureScrolling, captureQuickRecord, openHub, settings, quit
    case openClipboard, clipboardStatus, pauseClipboard, resumeClipboard, startClipboard, clipboardAccessSettings
    case skipNextClipboardCopy, cancelSkippingClipboardCopy
}

@MainActor
final class ShellMenuController: NSObject, NSMenuDelegate {
    private struct PinnedStatusItem {
        let item: NSStatusItem
        let registrationID: UUID
        let access = PinnedPluginStatusAccess()
    }

    private weak var controller: ApplicationController?
    private(set) var statusItem: NSStatusItem?
    private var applicationMenu: NSMenu?
    private let statusMenuToken = UUID()
    private var pinnedStatusItems: [String: PinnedStatusItem] = [:]
    private var lastStatusIconSignature: String?

    init(controller: ApplicationController) {
        self.controller = controller
        super.init()
    }

    func install() {
        guard statusItem == nil else { return }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button { configureStatusButton(button) }
        relabel()
    }

    /// Live visible AppKit screen rect of the Menu Bar status icon button for Cross-Window Portal
    /// Spatial Consistency and Dynamic Anchor Re-Query.
    func statusItemButtonScreenRect() -> CGRect? {
        guard let button = statusItem?.button,
              let window = button.window,
              window.isVisible,
              window.alphaValue > 0.05 else {
            return nil
        }
        let rectInWindow = button.convert(button.bounds, to: nil)
        let screenRect = window.convertToScreen(rectInWindow)
        guard screenRect.width >= 4, screenRect.height >= 4 else { return nil }
        return screenRect
    }

    func relabel() {
        guard let controller else { return }
        let name = controller.text("app.name")
        updateStatusIcon()
        statusItem?.button?.setAccessibilityLabel(name)
        JadeMenuPresenter.shared.dismiss(token: statusMenuToken, immediately: true)
        applicationMenu = makeMenu()
        let main = NSMenu()
        let application = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        application.submenu = applicationMenu
        main.addItem(application)
        NSApp?.mainMenu = main
        syncPinnedPluginStatusItems()
    }

    func syncPinnedPluginStatusItems() {
        guard statusItem != nil, let controller else { return }
        if controller.clipboardStore.mistEnabled {
            JadeMenuPresenter.shared.dismiss(token: statusMenuToken, immediately: true)
        }
        let desired = controller.visiblePinnedPluginMenus
        let desiredRegistrations = Dictionary(uniqueKeysWithValues: desired.map { ($0.manifest.id, $0.registrationID) })
        for (id, entry) in pinnedStatusItems where desiredRegistrations[id] != entry.registrationID {
            removePinnedStatusItem(id)
        }
        for plugin in desired {
            let id = plugin.manifest.id
            let title = controller.localizedPluginText(plugin.manifest.displayNameKey, pluginID: id)
            if let existing = pinnedStatusItems[id] {
                existing.item.button?.setAccessibilityLabel(title)
                existing.item.button?.image?.accessibilityDescription = title
                JadeMenuPresenter.shared.dismiss(token: existing.registrationID, immediately: true)
                continue
            }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            if !controller.automated {
                item.autosaveName = NSStatusItem.AutosaveName("WeavePivot.Plugin.\(id)")
            }
            let entry = PinnedStatusItem(item: item, registrationID: plugin.registrationID)
            item.button?.image = Self.pinnedPluginIcon(plugin, title: title)
            item.button?.setAccessibilityLabel(title)
            if let button = item.button { configureStatusButton(button) }
            pinnedStatusItems[id] = entry
        }
    }

    private func removePinnedStatusItem(_ pluginID: String) {
        guard let entry = pinnedStatusItems.removeValue(forKey: pluginID) else { return }
        entry.access.revoke()
        JadeMenuPresenter.shared.dismiss(token: entry.registrationID, immediately: true)
        NSStatusBar.system.removeStatusItem(entry.item)
    }

    private func configureStatusButton(_ button: NSStatusBarButton) {
        button.target = self
        button.action = #selector(showStatusMenu(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func showStatusMenu(_ button: NSStatusBarButton) {
        guard let controller else { return }
        let token: UUID
        let pinned: (id: String, entry: PinnedStatusItem)?
        if button === statusItem?.button {
            token = statusMenuToken
            pinned = nil
        } else if let (pluginID, entry) = pinnedStatusItems.first(where: { $0.value.item.button === button }) {
            token = entry.registrationID
            pinned = (pluginID, entry)
        } else {
            return
        }
        let presenter = JadeMenuPresenter.shared
        if presenter.isShowing(token: token) {
            presenter.dismiss(token: token)
        } else {
            let entries = pinned.map { pinnedEntries(for: $0.id, entry: $0.entry) } ?? jadeStatusEntries()
            presenter.presentDropdown(
                token: token, from: button, entries: entries,
                accentMaterial: controller.accentMaterial,
                surfacePalette: pinned == nil ? .obsidianGold : .celadon,
                fromMenuBar: true
            )
        }
    }

    func jadeStatusEntries() -> [JadeMenuEntry] {
        guard let controller else { return [] }
        let applicationMenu = self.applicationMenu ?? makeMenu()
        menuNeedsUpdate(applicationMenu)
        let islandOptions: [JadeMenuEntry] = [
            .submenu(
                controller.text("menu.island.compartments"), id: "island-compartments",
                icon: .columns, enabled: !controller.automated,
                items: controller.islandHost.islandCompartmentMenuEntries(enabled: !controller.automated)
            )
        ]
        let weftOption: [JadeMenuEntry] = controller.isPluginEnabled(BuiltInPluginID.clipboard)
            ? [.item(
                controller.text("menu.island.openWeft"), id: "show-weft",
                icon: .goldenWeft, enabled: !controller.automated
            ) { [weak controller] in
                controller?.islandHost.triggerShortcut(.showClipboard)
            }] : []
        return islandOptions + weftOption + [.divider(id: "island-status-actions")] + Self.jadeEntries(from: applicationMenu)
    }

    private static func jadeEntries(from menu: NSMenu) -> [JadeMenuEntry] {
        menu.items.enumerated().compactMap { index, item in
            guard !item.isHidden else { return nil }
            let id = item.identifier?.rawValue ?? "menu-\(index)"
            if item.isSeparatorItem { return .divider(id: id) }
            if let submenu = item.submenu {
                return .submenu(item.title, id: id, enabled: item.isEnabled, items: jadeEntries(from: submenu))
            }
            guard let action = item.action else { return .section(item.title, id: id) }
            return .item(
                item.title, id: id, shortcut: keycap(for: item),
                selected: item.state == .on, enabled: item.isEnabled
            ) {
                guard item.isEnabled, !item.isHidden else { return }
                NSApp?.sendAction(action, to: item.target, from: item)
            }
        }
    }

    private static func keycap(for item: NSMenuItem) -> String? {
        guard !item.keyEquivalent.isEmpty else { return nil }
        let modifiers: [(NSEvent.ModifierFlags, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")
        ]
        let keys = modifiers.compactMap { item.keyEquivalentModifierMask.contains($0.0) ? $0.1 : nil }
        return keys.joined() + item.keyEquivalent.uppercased()
    }

    private static func pinnedPluginIcon(_ plugin: PinnedPluginMenu, title: String) -> NSImage? {
        if let data = plugin.iconTemplateData,
           let provider = CGDataProvider(data: data as CFData),
           let document = CGPDFDocument(provider), document.numberOfPages == 1,
           let page = document.page(at: 1) {
            let bounds = page.getBoxRect(.cropBox)
            if bounds.origin.x.isFinite, bounds.origin.y.isFinite,
               (1...512).contains(bounds.width), (1...512).contains(bounds.height) {
                let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
                    guard let context = NSGraphicsContext.current?.cgContext else { return false }
                    let fit = rect.insetBy(dx: 1, dy: 1)
                    context.saveGState()
                    context.clip(to: fit)
                    context.concatenate(page.getDrawingTransform(.cropBox, rect: fit, rotate: 0, preserveAspectRatio: true))
                    context.drawPDFPage(page)
                    context.restoreGState()
                    return true
                }
                image.isTemplate = true
                image.accessibilityDescription = title
                return image
            }
        }
        if plugin.manifest.id == BuiltInPluginID.flow {
            return WeaveIcons.systemNSImage(.flowStart, accessibilityDescription: title)
        }
        return WeaveIcons.systemNSImage("puzzlepiece.extension", fallback: "puzzlepiece", accessibilityDescription: title)
    }

    func updateStatusIcon() {
        guard let controller, let button = statusItem?.button else { return }
        let name = controller.text("app.name")
        let prefs = controller.appearancePreferences
        let mistEnabled = controller.clipboardStore.mistEnabled
        let clipboardPaused: Bool = {
            if case .paused = controller.clipboardStore.captureState { return true }
            return false
        }()
        let signature = "\(prefs.menuBarIconStyle.rawValue)|\(prefs.menuBarShowsStatusDot)|\(mistEnabled)|\(clipboardPaused)|\(name)"
        guard button.image == nil || lastStatusIconSignature != signature else {
            return
        }
        lastStatusIconSignature = signature
        let dotColor = Self.statusDotColor(
            showsDot: prefs.menuBarShowsStatusDot,
            mistEnabled: mistEnabled,
            clipboardPaused: clipboardPaused
        )
        button.image = Self.menuBarIconImage(
            style: prefs.menuBarIconStyle,
            statusDotColor: dotColor,
            accessibilityDescription: name
        )
    }

    static func statusDotColor(
        showsDot: Bool,
        mistEnabled: Bool,
        clipboardPaused: Bool
    ) -> NSColor? {
        guard showsDot else { return nil }
        if clipboardPaused {
            return NSColor(srgbRed: 0.90, green: 0.60, blue: 0.14, alpha: 1) // Amber honey
        }
        if mistEnabled {
            return NSColor(srgbRed: 0.18, green: 0.68, blue: 0.66, alpha: 1) // Celadon mist
        }
        return nil
    }

    static func menuBarTemplateImage(accessibilityDescription: String) -> NSImage? {
        menuBarIconImage(
            style: .monochromeTemplate,
            statusDotColor: nil,
            accessibilityDescription: accessibilityDescription
        )
    }

    static func menuBarIconImage(
        style: MenuBarIconStyle,
        statusDotColor: NSColor?,
        accessibilityDescription: String
    ) -> NSImage? {
        let base = NSImage(named: NSImage.Name("icon-weavepivot-menu-bar-template"))
            ?? NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: accessibilityDescription)
        guard let base else { return nil }
        let targetSize = NSSize(width: 20, height: 18)
        if style == .monochromeTemplate, statusDotColor == nil {
            let copy = base.copy() as? NSImage ?? base
            copy.isTemplate = true
            copy.size = targetSize
            copy.accessibilityDescription = accessibilityDescription
            return copy
        }
        let image = NSImage(size: targetSize, flipped: false) { rect in
            let tintColor: NSColor = switch style {
            case .monochromeTemplate:
                NSColor.labelColor
            case .celadonTinted:
                NSColor(srgbRed: 0.118, green: 0.624, blue: 0.431, alpha: 1)
            }
            let drawRect = NSRect(origin: .zero, size: targetSize)
            if let tinted = base.copy() as? NSImage {
                tinted.isTemplate = false
                tinted.size = targetSize
                NSGraphicsContext.saveGraphicsState()
                if let cgImage = tinted.cgImage(forProposedRect: nil, context: NSGraphicsContext.current, hints: nil),
                   let ctx = NSGraphicsContext.current?.cgContext {
                    ctx.clip(to: drawRect, mask: cgImage)
                    tintColor.setFill()
                    ctx.fill(drawRect)
                } else {
                    tinted.draw(in: drawRect)
                }
                NSGraphicsContext.restoreGraphicsState()
            }
            if let dotColor = statusDotColor {
                let dotRect = NSRect(x: rect.maxX - 5.4, y: 1.0, width: 4.8, height: 4.8)
                let halo = NSBezierPath(ovalIn: dotRect.insetBy(dx: -0.9, dy: -0.9))
                NSColor.black.withAlphaComponent(0.28).setFill()
                halo.fill()
                let dot = NSBezierPath(ovalIn: dotRect)
                dotColor.setFill()
                dot.fill()
            }
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = accessibilityDescription
        return image
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        guard let controller else { return menu }
        let entries: [(ShellMenuAction, String, Selector, String)] = [
            (.toggleIsland, "shortcut.action.toggleIsland", #selector(ApplicationController.toggleIsland(_:)), ""),
            (.captureRegion, "shortcut.action.captureRegion", #selector(ApplicationController.captureRegion(_:)), "6"),
            (.captureRepeatLast, "shortcut.action.captureRepeatLast", #selector(ApplicationController.captureRepeatLast(_:)), "6"),
            (.captureFullscreen, "shortcut.action.captureFullscreen", #selector(ApplicationController.captureFullscreen(_:)), "6"),
            (.captureDelayed, "shortcut.action.captureDelayed", #selector(ApplicationController.captureDelayed(_:)), "7"),
            (.captureScrolling, "shortcut.action.captureScrolling", #selector(ApplicationController.captureScrolling(_:)), "6"),
            (.captureQuickRecord, "shortcut.action.captureQuickRecord", #selector(ApplicationController.captureQuickRecord(_:)), "7"),
            (.openHub, "shell.open", #selector(ApplicationController.openHub(_:)), "o"),
            (.settings, "settings.title", #selector(ApplicationController.openSettings(_:)), ","),
            (.quit, "app.quit", #selector(ApplicationController.quit(_:)), "q")
        ]
        let captureActions: Set<ShellMenuAction> = [.captureRegion, .captureRepeatLast, .captureFullscreen, .captureDelayed, .captureScrolling, .captureQuickRecord]
        for (action, key, selector, equivalent) in entries {
            if captureActions.contains(action) && !controller.isPluginEnabled(BuiltInPluginID.capture) {
                continue
            }
            if action == .quit { menu.addItem(.separator()) }
            let item = NSMenuItem(title: controller.text(key), action: selector, keyEquivalent: equivalent)
            switch action {
            case .captureRegion:
                item.keyEquivalentModifierMask = [.shift, .command]
            case .captureRepeatLast:
                item.keyEquivalentModifierMask = [.option, .shift, .command]
            case .captureFullscreen:
                item.keyEquivalentModifierMask = [.control, .shift, .command]
            case .captureDelayed:
                item.keyEquivalentModifierMask = [.option, .shift, .command]
            case .captureScrolling:
                item.keyEquivalentModifierMask = [.control, .option, .command]
            case .captureQuickRecord:
                item.keyEquivalentModifierMask = [.control, .shift, .command]
            default:
                break
            }
            item.target = controller
            item.isEnabled = !controller.automated
            item.identifier = NSUserInterfaceItemIdentifier(action.rawValue)
            menu.addItem(item)
            if action == .openHub, controller.isPluginEnabled(BuiltInPluginID.clipboard) {
                addClipboardItems(to: menu, controller: controller)
            }
            if action == .settings {
                addPluginMenuBarItems(to: menu, controller: controller)
            }
        }
        updateClipboardItems(
            in: menu,
            captureState: controller.clipboardStore.captureState,
            isSkipNextCopyArmed: controller.clipboardStore.isSkipNextCopyArmed
        )
        return menu
    }

    private func addPluginMenuBarItems(to menu: NSMenu, controller: ApplicationController) {
        guard !controller.clipboardStore.mistEnabled else { return }
        let items = controller.activeMenuBarItems
        guard !items.isEmpty else { return }
        menu.addItem(.separator())
        for desc in items {
            let title = controller.localizedPluginText(desc.titleKey, pluginID: desc.pluginID)
            let item = NSMenuItem(
                title: title,
                action: #selector(ApplicationController.triggerPluginMenuBarItem(_:)),
                keyEquivalent: ""
            )
            item.target = controller
            item.isEnabled = !controller.automated && desc.isEnabled
            item.state = desc.isChecked ? .on : .off
            item.representedObject = [desc.pluginID, desc.id]
            item.identifier = NSUserInterfaceItemIdentifier("plugin.menu.\(desc.pluginID).\(desc.id)")
            menu.addItem(item)
        }
    }

    private func addClipboardItems(to menu: NSMenu, controller: ApplicationController) {
        let history = clipboardItem(.openClipboard, key: "clipboard.menu.openHistory", action: #selector(ApplicationController.openClipboardHistory(_:)))
        menu.addItem(history)
        let status = clipboardItem(.clipboardStatus, key: "clipboard.status.inactive", action: nil)
        menu.addItem(status)

        let pause = clipboardItem(.pauseClipboard, key: "clipboard.menu.pauseRecording", action: nil)
        let durations = NSMenu()
        durations.autoenablesItems = false
        let options: [(String, TimeInterval?)] = [
            ("clipboard.pause.15m", 15 * 60),
            ("clipboard.pause.1h", 60 * 60),
            ("clipboard.pause.untilResume", nil)
        ]
        for (key, duration) in options {
            let item = NSMenuItem(
                title: controller.text(key),
                action: #selector(ApplicationController.pauseClipboardFromMenu(_:)),
                keyEquivalent: ""
            )
            item.target = controller
            item.isEnabled = !controller.automated
            item.representedObject = duration
            durations.addItem(item)
        }
        pause.submenu = durations
        pause.isEnabled = !controller.automated
        menu.addItem(pause)
        menu.addItem(clipboardItem(.resumeClipboard, key: "clipboard.resume", action: #selector(ApplicationController.resumeClipboardFromMenu(_:))))
        menu.addItem(clipboardItem(.startClipboard, key: "clipboard.access.start", action: #selector(ApplicationController.startClipboardFromMenu(_:))))
        menu.addItem(clipboardItem(.clipboardAccessSettings, key: "clipboard.access.openSettings", action: #selector(ApplicationController.openClipboardAccessSettings(_:))))
        menu.addItem(clipboardItem(.skipNextClipboardCopy, key: "clipboard.action.skipNextCopy", action: #selector(ApplicationController.skipNextClipboardCopy(_:))))
        menu.addItem(clipboardItem(.cancelSkippingClipboardCopy, key: "clipboard.action.cancelSkipNextCopy", action: #selector(ApplicationController.cancelSkippingClipboardCopy(_:))))
    }

    private func clipboardItem(_ action: ShellMenuAction, key: String, action selector: Selector?) -> NSMenuItem {
        let item = NSMenuItem(title: controller?.text(key) ?? key, action: selector, keyEquivalent: "")
        item.target = controller
        item.isEnabled = selector != nil && controller?.automated == false
        item.identifier = NSUserInterfaceItemIdentifier(action.rawValue)
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let controller, controller.isPluginEnabled(BuiltInPluginID.clipboard) else { return }
        controller.clipboardStore.refreshCaptureState()
        updateClipboardItems(
            in: menu,
            captureState: controller.clipboardStore.captureState,
            isSkipNextCopyArmed: controller.clipboardStore.isSkipNextCopyArmed
        )
        updateStatusIcon()
    }

    private func pinnedEntries(for pluginID: String, entry: PinnedStatusItem) -> [JadeMenuEntry] {
        guard let controller, let plugin = controller.visiblePinnedPluginMenus.first(where: {
            $0.manifest.id == pluginID && $0.registrationID == entry.registrationID
        }) else { return [] }
        let selection = PinnedPluginMenuSelection(
            pluginID: pluginID,
            registrationID: entry.registrationID,
            access: entry.access
        )
        var entries = plugin.items.map { command in
            let selectedCommand = PinnedPluginMenuSelection(
                pluginID: selection.pluginID, registrationID: selection.registrationID,
                access: selection.access, itemID: command.id
            )
            return JadeMenuEntry.item(
                controller.localizedPluginText(command.titleKey, pluginID: pluginID), id: command.id,
                selected: command.isChecked, enabled: !controller.automated && command.isEnabled
            ) { [weak controller] in
                controller?.triggerPinnedPluginMenuBarItem(selectedCommand)
            }
        }
        if !entries.isEmpty { entries.append(.divider(id: "pinned-commands")) }
        entries.append(.item(controller.text("settings.plugins.openSettings"), icon: .settings, enabled: !controller.automated) { [weak controller] in
            controller?.openPinnedPluginSettings(selection)
        })
        entries.append(.item(controller.text("menu.plugin.unpin"), enabled: !controller.automated) { [weak controller] in
            controller?.unpinPluginFromMenuBar(selection)
        })
        return entries
    }

    #if DEBUG
    func pinnedStatusItem(for pluginID: String) -> NSStatusItem? {
        pinnedStatusItems[pluginID]?.item
    }

    func pinnedMenuSelection(for pluginID: String, itemID: String) -> PinnedPluginMenuSelection? {
        guard let entry = pinnedStatusItems[pluginID],
              pinnedEntries(for: pluginID, entry: entry).contains(where: { $0.id == itemID }) else { return nil }
        return PinnedPluginMenuSelection(
            pluginID: pluginID, registrationID: entry.registrationID,
            access: entry.access, itemID: itemID
        )
    }
    #endif

    private func updateClipboardItems(
        in menu: NSMenu,
        captureState: ClipboardCaptureState,
        isSkipNextCopyArmed: Bool
    ) {
        guard let controller else { return }
        let state = captureState
        let actionIDs: Set<ShellMenuAction> = switch state {
        case .inactive: []
        case .recording: [.pauseClipboard, .skipNextClipboardCopy]
        case .skippingNextCopy: [.pauseClipboard]
        case .paused: [.resumeClipboard]
        case .systemAccessRestricted(.notDetermined): [.startClipboard]
        case .systemAccessRestricted: [.clipboardAccessSettings]
        }
        for item in menu.items {
            guard let id = item.identifier?.rawValue, let action = ShellMenuAction(rawValue: id) else { continue }
            switch action {
            case .clipboardStatus:
                item.title = state.localizedTitle(using: controller.text)
            case .pauseClipboard, .resumeClipboard, .startClipboard, .clipboardAccessSettings, .skipNextClipboardCopy:
                item.isHidden = !actionIDs.contains(action)
            case .cancelSkippingClipboardCopy:
                item.isHidden = !isSkipNextCopyArmed
            default:
                break
            }
        }
    }

    func item(_ action: ShellMenuAction) -> NSMenuItem? {
        applicationMenu?.items.first { $0.identifier?.rawValue == action.rawValue }
    }

    /// Native target/action route used by smoke; physical menu clicks are separate.
    func perform(_ action: ShellMenuAction) -> Bool {
        guard let item = item(action), let selector = item.action else { return false }
        return NSApp?.sendAction(selector, to: item.target, from: item) ?? false
    }

    func uninstall() {
        for id in Array(pinnedStatusItems.keys) { removePinnedStatusItem(id) }
        JadeMenuPresenter.shared.dismiss(token: statusMenuToken, immediately: true)
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
        applicationMenu = nil
    }
}
