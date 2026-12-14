import AppKit
import CoreGraphics
import os
import SwiftUI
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
    case toggleIsland, captureRegion, captureRepeatLast, captureFullscreen, captureDelayed, captureScrolling, captureQuickRecord, openHub, permissions, settings, quit
    case openClipboard, clipboardStatus, pauseClipboard, resumeClipboard, startClipboard, clipboardAccessSettings
    case skipNextClipboardCopy, cancelSkippingClipboardCopy
}

enum ShellMainMenuSection: String, CaseIterable {
    case app = "menubar.section.app"
    case file = "menubar.section.file"
    case edit = "menubar.section.edit"
    case view = "menubar.section.view"
    case tools = "menubar.section.tools"
    case window = "menubar.section.window"
    case help = "menubar.section.help"
}

@MainActor
final class ShellMenuController: NSObject, NSMenuDelegate {
    private struct PinnedStatusItem {
        let item: NSStatusItem
        let registrationID: UUID
        let access = PinnedPluginStatusAccess()
    }

    private struct BuiltMainMenuBar {
        let mainMenu: NSMenu
        let appMenu: NSMenu
        let servicesMenu: NSMenu
        let viewMenu: NSMenu
        let toolsMenu: NSMenu
        let windowMenu: NSMenu
        let helpMenu: NSMenu
    }

    private weak var controller: ApplicationController?
    private(set) var statusItem: NSStatusItem?
    private var applicationMenu: NSMenu?
    private(set) var mainMenuBar: NSMenu?
    private var appSubmenu: NSMenu?
    private var viewSubmenu: NSMenu?
    private var toolsSubmenu: NSMenu?
    private let statusMenuToken = UUID()
    private let menuBarDeckPopoverToken = UUID()
    private var pinnedWidgetPopoverTokens: [String: UUID] = [:]
    private var pinnedStatusItems: [String: PinnedStatusItem] = [:]
    private var lastStatusIconSignature: String?
    private var menuBarGestureRevealController: MenuBarGestureRevealController?
    private var hoverRevealPopoverEnabled: Bool = false
    private var menuBarScrollRevealEnabled: Bool = false

    var hasActiveMenuBarGestureMonitors: Bool {
        guard let gesture = menuBarGestureRevealController else { return false }
        return gesture.hasActiveHoverOverlay || gesture.hasActiveScrollMonitors
    }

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
        let built = makeMainMenuBar(controller: controller)
        mainMenuBar = built.mainMenu
        appSubmenu = built.appMenu
        viewSubmenu = built.viewMenu
        toolsSubmenu = built.toolsMenu
        NSApp?.mainMenu = built.mainMenu
        NSApp?.servicesMenu = built.servicesMenu
        NSApp?.windowsMenu = built.windowMenu
        NSApp?.helpMenu = built.helpMenu
        syncPinnedPluginStatusItems()
    }

    func mainMenuSection(_ section: ShellMainMenuSection) -> NSMenu? {
        mainMenuBar?.items.first { $0.identifier?.rawValue == section.rawValue }?.submenu
    }

    func syncPinnedPluginStatusItems() {
        guard statusItem != nil, let controller else { return }
        if controller.clipboardStore.mistEnabled {
            menuBarGestureRevealController?.cancelPendingHoverReveal()
            JadeMenuPresenter.shared.dismiss(token: statusMenuToken, immediately: true)
            JadePopoverPresenter.shared.dismiss(token: menuBarDeckPopoverToken)
            for popoverToken in pinnedWidgetPopoverTokens.values {
                JadePopoverPresenter.shared.dismiss(token: popoverToken)
            }
        }
        let iconStyle = controller.appearancePreferences.menuBarIconStyle
        let desired = controller.visiblePinnedPluginMenus
        let desiredRegistrations = Dictionary(uniqueKeysWithValues: desired.map { ($0.manifest.id, $0.registrationID) })
        for (id, entry) in pinnedStatusItems where desiredRegistrations[id] != entry.registrationID {
            removePinnedStatusItem(id)
        }
        for plugin in desired {
            let id = plugin.manifest.id
            let title = controller.localizedPluginText(plugin.manifest.displayNameKey, pluginID: id)
            if let existing = pinnedStatusItems[id] {
                if id == BuiltInPluginID.menuBar {
                    existing.item.button?.image = Self.pinnedPluginIcon(plugin, title: title, style: iconStyle)
                }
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
            item.button?.image = Self.pinnedPluginIcon(plugin, title: title, style: iconStyle)
            item.button?.setAccessibilityLabel(title)
            if let button = item.button { configureStatusButton(button) }
            pinnedStatusItems[id] = entry
        }
        menuBarGestureRevealController?.syncTargetButton(
            pinnedStatusItems[BuiltInPluginID.menuBar]?.item.button
        )
    }

    /// Applies 敛星's opt-in hover/scroll reveal switches (`MB-P3-02`), installing zero monitors when both are OFF.
    func updateMenuBarGestureReveal(hoverRevealPopover: Bool, scrollRevealTopBar: Bool) {
        hoverRevealPopoverEnabled = hoverRevealPopover
        menuBarScrollRevealEnabled = scrollRevealTopBar
        guard hoverRevealPopover || scrollRevealTopBar else {
            menuBarGestureRevealController?.stop()
            menuBarGestureRevealController = nil
            return
        }
        let gestureController = ensureMenuBarGestureRevealController()
        gestureController.updateConfiguration(
            hoverRevealPopover: hoverRevealPopover,
            scrollRevealTopBar: scrollRevealTopBar,
            targetButton: pinnedStatusItems[BuiltInPluginID.menuBar]?.item.button
        )
    }

    private func ensureMenuBarGestureRevealController() -> MenuBarGestureRevealController {
        if let existing = menuBarGestureRevealController {
            return existing
        }
        let created = MenuBarGestureRevealController(
            installLiveMonitors: !(controller?.automated ?? false),
            isSuppressed: { [weak self] in
                guard let self, let controller = self.controller else { return true }
                return controller.automated
                    || controller.clipboardStore.mistEnabled
                    || JadePopoverPresenter.shared.isShowing(token: self.menuBarDeckPopoverToken)
                    || JadeMenuPresenter.shared.isVisible
            },
            scrollContextProvider: { [weak self] event in
                guard let self, let controller = self.controller else { return nil }
                let pointer = NSEvent.mouseLocation
                guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) })
                    ?? NSScreen.main else {
                    return nil
                }
                let rawDeltaX = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.deltaX * 10
                let rawDeltaY = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.deltaY * 10
                return TopMenuBarScrollContext(
                    pointerLocation: pointer,
                    screenFrame: screen.frame,
                    visibleFrame: screen.visibleFrame,
                    deltaX: rawDeltaX,
                    deltaY: rawDeltaY,
                    isMomentumPhase: !event.momentumPhase.isEmpty,
                    islandExclusionRect: controller.islandHost.panelFrame,
                    isMistEnabled: controller.clipboardStore.mistEnabled,
                    isAutomated: controller.automated,
                    hasActiveOverlay: JadePopoverPresenter.shared.isVisible || JadeMenuPresenter.shared.isVisible
                )
            },
            onHoverRevealPopover: { [weak self] in
                guard let self, let controller = self.controller else { return }
                guard !controller.automated, !controller.clipboardStore.mistEnabled else { return }
                controller.islandHost.cancelPendingHoverWake()
                if controller.weftHost.isRevealed {
                    controller.weftHost.dismiss()
                }
                _ = self.presentPinnedMenuBarDeckPopover(autoFocusSearch: false)
            },
            onScrollRevealTopBar: { [weak self] in
                guard let self, let controller = self.controller else { return }
                guard !controller.automated, !controller.clipboardStore.mistEnabled else { return }
                controller.islandHost.cancelPendingHoverWake()
                if controller.weftHost.isRevealed {
                    controller.weftHost.dismiss()
                }
                Task {
                    await controller.menuBarPlugin.toggleTemporaryReveal()
                }
            }
        )
        menuBarGestureRevealController = created
        return created
    }

    private func removePinnedStatusItem(_ pluginID: String) {
        guard let entry = pinnedStatusItems.removeValue(forKey: pluginID) else { return }
        entry.access.revoke()
        JadeMenuPresenter.shared.dismiss(token: entry.registrationID, immediately: true)
        if pluginID == BuiltInPluginID.menuBar {
            menuBarGestureRevealController?.syncTargetButton(nil)
            JadePopoverPresenter.shared.dismiss(token: menuBarDeckPopoverToken)
        }
        if let popoverToken = pinnedWidgetPopoverTokens.removeValue(forKey: pluginID) {
            JadePopoverPresenter.shared.dismiss(token: popoverToken)
        }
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

        // Left-clicking the pinned Lianxing (敛星) status icon opens its live Obsidian Gold icon deck popover;
        // right-clicking opens the command dropdown menu.
        if let pinned, pinned.id == BuiltInPluginID.menuBar, NSApp?.currentEvent?.type != .rightMouseUp {
            menuBarGestureRevealController?.cancelPendingHoverReveal()
            JadeMenuPresenter.shared.dismiss(token: token, immediately: true)
            togglePinnedMenuBarDeckPopover(from: button, controller: controller)
            return
        }

        // Left-clicking any pinned plugin that declares an Island widget opens its live Obsidian Gold widget popover;
        // right-clicking opens the plugin's command dropdown menu.
        if let pinned,
           pinned.id != BuiltInPluginID.menuBar,
           NSApp?.currentEvent?.type != .rightMouseUp,
           let widget = controller.islandHost.registeredIslandWidgets.first(where: { $0.pluginID == pinned.id }) {
            JadeMenuPresenter.shared.dismiss(token: token, immediately: true)
            togglePinnedPluginWidgetPopover(
                pluginID: pinned.id,
                widgetID: widget.id,
                from: button,
                controller: controller
            )
            return
        }

        if pinned?.id == BuiltInPluginID.menuBar {
            JadePopoverPresenter.shared.dismiss(token: menuBarDeckPopoverToken)
        } else if let pinned, let popoverToken = pinnedWidgetPopoverTokens[pinned.id] {
            JadePopoverPresenter.shared.dismiss(token: popoverToken)
        }

        let presenter = JadeMenuPresenter.shared
        if presenter.isShowing(token: token) {
            presenter.dismiss(token: token)
        } else {
            controller.islandHost.cancelPendingHoverWake()
            if controller.weftHost.isRevealed {
                controller.weftHost.dismiss()
            }
            let entries = pinned.map { pinnedEntries(for: $0.id, entry: $0.entry) } ?? jadeStatusEntries()
            let palette: JadeSurfacePalette = (pinned == nil || pinned?.id == BuiltInPluginID.menuBar)
                ? .obsidianGold
                : .celadon
            let accentMaterial: JadeMaterial = (pinned?.id == BuiltInPluginID.menuBar)
                ? .obsidianGold
                : controller.accentMaterial
            presenter.presentDropdown(
                token: token, from: button, entries: entries,
                accentMaterial: accentMaterial,
                surfacePalette: palette,
                fromMenuBar: true
            )
        }
    }

    /// Opens 敛星's pinned standalone Obsidian Gold popover if pinned to the menu bar.
    /// Returns `true` when presented, or `false` if 敛星 is not currently pinned as a standalone status item.
    @discardableResult
    func presentPinnedMenuBarDeckPopover(autoFocusSearch: Bool = false) -> Bool {
        guard let controller,
              let button = pinnedStatusItems[BuiltInPluginID.menuBar]?.item.button else {
            return false
        }
        presentPinnedMenuBarDeckPopover(from: button, controller: controller, autoFocusSearch: autoFocusSearch)
        return true
    }

    private func togglePinnedMenuBarDeckPopover(from button: NSStatusBarButton, controller: ApplicationController) {
        let presenter = JadePopoverPresenter.shared
        let token = menuBarDeckPopoverToken
        if presenter.isShowing(token: token) {
            presenter.dismiss(token: token)
            return
        }
        presentPinnedMenuBarDeckPopover(from: button, controller: controller, autoFocusSearch: false)
    }

    private func togglePinnedPluginWidgetPopover(
        pluginID: String,
        widgetID: String,
        from button: NSStatusBarButton,
        controller: ApplicationController
    ) {
        let presenter = JadePopoverPresenter.shared
        let token = pinnedWidgetPopoverTokens[pluginID] ?? {
            let created = UUID()
            pinnedWidgetPopoverTokens[pluginID] = created
            return created
        }()
        if presenter.isShowing(token: token) {
            presenter.dismiss(token: token)
            return
        }
        controller.islandHost.cancelPendingHoverWake()
        if controller.weftHost.isRevealed {
            controller.weftHost.dismiss()
        }
        let content = PinnedPluginWidgetPopoverView(
            controller: controller,
            pluginID: pluginID,
            widgetID: widgetID
        )
        presenter.presentOrUpdate(
            token: token,
            from: button,
            preferredEdge: .bottom,
            accentMaterial: .obsidianGold,
            colorSchemeOverride: .dark,
            surfacePalette: .obsidianGold,
            fromMenuBar: true,
            content: content,
            onDismiss: {}
        )
    }

    private func presentPinnedMenuBarDeckPopover(
        from button: NSStatusBarButton,
        controller: ApplicationController,
        autoFocusSearch: Bool
    ) {
        let presenter = JadePopoverPresenter.shared
        let token = menuBarDeckPopoverToken
        controller.islandHost.cancelPendingHoverWake()
        if controller.weftHost.isRevealed {
            controller.weftHost.dismiss()
        }
        let content = PinnedMenuBarDeckPopoverView(
            controller: controller,
            autoFocusSearch: autoFocusSearch,
            onDismiss: {
                JadePopoverPresenter.shared.dismiss(token: token)
            }
        )
        presenter.presentOrUpdate(
            token: token,
            from: button,
            preferredEdge: .bottom,
            accentMaterial: .obsidianGold,
            colorSchemeOverride: .dark,
            surfacePalette: .obsidianGold,
            fromMenuBar: true,
            content: content,
            onDismiss: {}
        )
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

    private static func pinnedPluginIcon(
        _ plugin: PinnedPluginMenu,
        title: String,
        style: MenuBarIconStyle = .monochromeTemplate
    ) -> NSImage? {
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
        if plugin.manifest.id == BuiltInPluginID.menuBar {
            return menuBarStarsIconImage(style: style, accessibilityDescription: title)
        }
        if plugin.manifest.id == BuiltInPluginID.flow {
            return WeaveIcons.systemNSImage(.flowStart, accessibilityDescription: title)
        }
        return WeaveIcons.systemNSImage("puzzlepiece.extension", fallback: "puzzlepiece", accessibilityDescription: title)
    }

    /// Standalone 18×18 menu-bar status icon for 敛星 (`menuBarStars` · 玉檐敛星):
    /// top transom bar with gathering pips above a sculpted four-point star seal.
    static func menuBarStarsIconImage(
        style: MenuBarIconStyle,
        accessibilityDescription: String
    ) -> NSImage? {
        let targetSize = NSSize(width: 18, height: 18)
        let image = NSImage(size: targetSize, flipped: false) { _ in
            let inkColor: NSColor = switch style {
            case .monochromeTemplate:
                NSColor.black
            case .celadonTinted:
                NSColor(srgbRed: 0.118, green: 0.624, blue: 0.431, alpha: 1)
            }

            // Outer jade transom frame (stroke)
            let frameRect = NSRect(x: 1.8, y: 2.0, width: 14.4, height: 14.0)
            let framePath = NSBezierPath(roundedRect: frameRect, xRadius: 3.3, yRadius: 3.3)
            framePath.lineWidth = 1.35
            inkColor.setStroke()
            framePath.stroke()

            // Top menu-bar transom divider & left bar pill
            let transomBar = NSBezierPath(
                roundedRect: NSRect(x: 3.6, y: 12.1, width: 4.5, height: 1.5),
                xRadius: 0.75,
                yRadius: 0.75
            )
            inkColor.setFill()
            transomBar.fill()

            // Two gathered star pips along the right side of the transom
            let pipA = NSBezierPath(ovalIn: NSRect(x: 10.6, y: 12.0, width: 1.65, height: 1.65))
            let pipB = NSBezierPath(ovalIn: NSRect(x: 13.0, y: 12.0, width: 1.65, height: 1.65))
            pipA.fill()
            pipB.fill()

            // Subtle transom baseline separating bar from drawer pocket
            let transomLine = NSBezierPath()
            transomLine.move(to: NSPoint(x: 2.2, y: 10.4))
            transomLine.line(to: NSPoint(x: 15.8, y: 10.4))
            transomLine.lineWidth = 0.9
            inkColor.withAlphaComponent(0.65).setStroke()
            transomLine.stroke()

            // Four-point Lianxing star seal centered in the drawer pocket
            let cx: CGFloat = 9.0
            let cy: CGFloat = 6.2
            let rOut: CGFloat = 3.25
            let rIn: CGFloat = 1.12
            let star = NSBezierPath()
            for idx in 0..<8 {
                let angle = CGFloat(idx) * (.pi / 4.0) - (.pi / 2.0)
                let radius = (idx % 2 == 0) ? rOut : rIn
                let pt = NSPoint(x: cx + cos(angle) * radius, y: cy + sin(angle) * radius)
                if idx == 0 {
                    star.move(to: pt)
                } else {
                    star.line(to: pt)
                }
            }
            star.close()
            inkColor.setFill()
            star.fill()
            return true
        }
        image.isTemplate = (style == .monochromeTemplate)
        image.accessibilityDescription = accessibilityDescription
        return image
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
        if let lianxingEntry = pinnedStatusItems[BuiltInPluginID.menuBar] {
            let lianxingTitle = controller.localizedPluginText("plugin.menubar.title", pluginID: BuiltInPluginID.menuBar)
            lianxingEntry.item.button?.image = Self.menuBarStarsIconImage(
                style: prefs.menuBarIconStyle,
                accessibilityDescription: lianxingTitle
            )
        }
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

    private func makeMainMenuBar(controller: ApplicationController) -> BuiltMainMenuBar {
        let mainMenu = NSMenu()
        let appName = controller.text("app.name")

        let (appMenu, servicesMenu) = makeAppMainMenu(controller: controller, appName: appName)
        let fileMenu = makeFileMainMenu(controller: controller)
        let editMenu = makeEditMainMenu(controller: controller)
        let viewMenu = makeViewMainMenu(controller: controller)
        let toolsMenu = makeToolsMainMenu(controller: controller)
        let windowMenu = makeWindowMainMenu(controller: controller, appName: appName)
        let helpMenu = makeHelpMainMenu(controller: controller)

        let sections: [(ShellMainMenuSection, String, NSMenu)] = [
            (.app, appName, appMenu),
            (.file, controller.text("menubar.file"), fileMenu),
            (.edit, controller.text("menubar.edit"), editMenu),
            (.view, controller.text("menubar.view"), viewMenu),
            (.tools, controller.text("menubar.tools"), toolsMenu),
            (.window, controller.text("menubar.window"), windowMenu),
            (.help, controller.text("menubar.help"), helpMenu)
        ]
        for (section, title, submenu) in sections {
            let topItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            topItem.identifier = NSUserInterfaceItemIdentifier(section.rawValue)
            topItem.submenu = submenu
            mainMenu.addItem(topItem)
        }
        return BuiltMainMenuBar(
            mainMenu: mainMenu,
            appMenu: appMenu,
            servicesMenu: servicesMenu,
            viewMenu: viewMenu,
            toolsMenu: toolsMenu,
            windowMenu: windowMenu,
            helpMenu: helpMenu
        )
    }

    private func makeAppMainMenu(controller: ApplicationController, appName: String) -> (NSMenu, NSMenu) {
        let menu = NSMenu(title: appName)
        menu.delegate = self

        menu.addItem(makeMenuItem(
            title: controller.text("menubar.about"),
            action: #selector(ApplicationController.openAbout(_:)),
            target: controller,
            identifier: "menubar.app.about"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("settings.update.check"),
            action: #selector(ApplicationController.checkForUpdatesFromMenu(_:)),
            target: controller,
            identifier: "menubar.app.checkUpdates"
        ))
        menu.addItem(.separator())
        menu.addItem(makeMenuItem(
            title: controller.text("settings.title"),
            action: #selector(ApplicationController.openSettings(_:)),
            keyEquivalent: ",",
            target: controller,
            identifier: "menubar.app.settings"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("settings.permissionCenter.menuTitle"),
            action: #selector(ApplicationController.openPermissionCenter(_:)),
            target: controller,
            identifier: "menubar.app.permissions"
        ))
        let mistItem = makeMenuItem(
            title: controller.text("shortcut.action.toggleMist"),
            action: #selector(ApplicationController.toggleMistFromMenu(_:)),
            target: controller,
            identifier: "menubar.app.toggleMist"
        )
        mistItem.state = controller.clipboardStore.mistEnabled ? .on : .off
        menu.addItem(mistItem)
        menu.addItem(.separator())

        let servicesMenu = NSMenu(title: controller.text("menubar.services"))
        let servicesItem = NSMenuItem(title: controller.text("menubar.services"), action: nil, keyEquivalent: "")
        servicesItem.identifier = NSUserInterfaceItemIdentifier("menubar.app.services")
        servicesItem.submenu = servicesMenu
        menu.addItem(servicesItem)
        menu.addItem(.separator())

        menu.addItem(makeMenuItem(
            title: controller.text("menubar.hide"),
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h",
            target: nil,
            identifier: "menubar.app.hide"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.hideOthers"),
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h",
            modifiers: [.option, .command],
            target: nil,
            identifier: "menubar.app.hideOthers"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.showAll"),
            action: #selector(NSApplication.unhideAllApplications(_:)),
            target: nil,
            identifier: "menubar.app.showAll"
        ))
        menu.addItem(.separator())
        menu.addItem(makeMenuItem(
            title: controller.text("app.quit"),
            action: #selector(ApplicationController.quit(_:)),
            keyEquivalent: "q",
            target: controller,
            identifier: "menubar.app.quit"
        ))
        return (menu, servicesMenu)
    }

    private func makeFileMainMenu(controller: ApplicationController) -> NSMenu {
        let menu = NSMenu(title: controller.text("menubar.file"))
        menu.addItem(makeMenuItem(
            title: controller.text("shell.open"),
            action: #selector(ApplicationController.openHub(_:)),
            keyEquivalent: "o",
            target: controller,
            identifier: "menubar.file.openHub"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.file.pasteToDesk"),
            action: #selector(ApplicationController.pasteToDeskFromMenu(_:)),
            keyEquivalent: "v",
            modifiers: [.option, .command],
            target: controller,
            identifier: "menubar.file.pasteToDesk"
        ))
        menu.addItem(.separator())
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.file.closeWindow"),
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w",
            target: nil,
            identifier: "menubar.file.closeWindow"
        ))
        return menu
    }

    private func makeEditMainMenu(controller: ApplicationController) -> NSMenu {
        let menu = NSMenu(title: controller.text("menubar.edit"))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.edit.undo"),
            action: Selector(("undo:")),
            keyEquivalent: "z",
            target: nil,
            identifier: "menubar.edit.undo"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.edit.redo"),
            action: Selector(("redo:")),
            keyEquivalent: "z",
            modifiers: [.shift, .command],
            target: nil,
            identifier: "menubar.edit.redo"
        ))
        menu.addItem(.separator())
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.edit.cut"),
            action: #selector(NSText.cut(_:)),
            keyEquivalent: "x",
            target: nil,
            identifier: "menubar.edit.cut"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.edit.copy"),
            action: #selector(NSText.copy(_:)),
            keyEquivalent: "c",
            target: nil,
            identifier: "menubar.edit.copy"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.edit.paste"),
            action: #selector(NSText.paste(_:)),
            keyEquivalent: "v",
            target: nil,
            identifier: "menubar.edit.paste"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.edit.delete"),
            action: #selector(NSText.delete(_:)),
            target: nil,
            identifier: "menubar.edit.delete"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.edit.selectAll"),
            action: #selector(NSText.selectAll(_:)),
            keyEquivalent: "a",
            target: nil,
            identifier: "menubar.edit.selectAll"
        ))
        return menu
    }

    private func makeViewMainMenu(controller: ApplicationController) -> NSMenu {
        let menu = NSMenu(title: controller.text("menubar.view"))
        menu.delegate = self

        let tabEntries: [(ShellHubSidebarTab, String, Selector, String, String?)] = [
            (.desk, "island.action.desk", #selector(ApplicationController.openDeskTab(_:)), "1", nil),
            (.flow, "flow.sidebar.title", #selector(ApplicationController.openFlowTab(_:)), "2", BuiltInPluginID.flow),
            (.clipboard, "island.action.clipboard", #selector(ApplicationController.openClipboardHistory(_:)), "3", BuiltInPluginID.clipboard),
            (.captures, "capture.sidebar.title", #selector(ApplicationController.openCapturesTab(_:)), "4", BuiltInPluginID.capture),
            (.toolbox, "toolbox.sidebar.title", #selector(ApplicationController.openToolboxTab(_:)), "5", BuiltInPluginID.archiveConvert)
        ]
        for (tab, key, selector, equivalent, requiredPluginID) in tabEntries {
            if let requiredPluginID, !controller.isPluginEnabled(requiredPluginID) {
                continue
            }
            let item = makeMenuItem(
                title: controller.text(key),
                action: selector,
                keyEquivalent: equivalent,
                target: controller,
                identifier: "menubar.view.tab.\(tab.rawValue)"
            )
            item.representedObject = tab.rawValue
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(makeMenuItem(
            title: controller.text("shortcut.action.toggleIsland"),
            action: #selector(ApplicationController.toggleIsland(_:)),
            target: controller,
            identifier: "menubar.view.toggleIsland"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("menu.island.openWeft"),
            action: #selector(ApplicationController.openWeftFromMenu(_:)),
            target: controller,
            identifier: "menubar.view.toggleWeft"
        ))
        if controller.isPluginEnabled(BuiltInPluginID.clipboard) {
            menu.addItem(makeMenuItem(
                title: controller.text("shortcut.action.clipboardQuickMenu"),
                action: #selector(ApplicationController.toggleClipboardQuickMenuFromMenu(_:)),
                target: controller,
                identifier: "menubar.view.clipboardQuickMenu"
            ))
        }
        menu.addItem(.separator())
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.view.toggleFullScreen"),
            action: #selector(NSWindow.toggleFullScreen(_:)),
            keyEquivalent: "f",
            modifiers: [.control, .command],
            target: nil,
            identifier: "menubar.view.fullScreen"
        ))
        updateViewMenuTabCheckmarks(in: menu, controller: controller)
        return menu
    }

    private func makeToolsMainMenu(controller: ApplicationController) -> NSMenu {
        let menu = NSMenu(title: controller.text("menubar.tools"))
        menu.autoenablesItems = false
        menu.delegate = self

        let captureEnabled = controller.isPluginEnabled(BuiltInPluginID.capture)
        let clipboardEnabled = controller.isPluginEnabled(BuiltInPluginID.clipboard)

        if captureEnabled {
            addCaptureItems(to: menu, controller: controller)
        }
        if clipboardEnabled {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            addClipboardItems(to: menu, controller: controller)
            updateClipboardItems(
                in: menu,
                captureState: controller.clipboardStore.captureState,
                isSkipNextCopyArmed: controller.clipboardStore.isSkipNextCopyArmed
            )
        }
        addPluginMenuBarItems(to: menu, controller: controller)
        if menu.items.isEmpty {
            let pluginsItem = makeMenuItem(
                title: controller.text("settings.tab.plugins"),
                action: #selector(ApplicationController.openPluginsSettings(_:)),
                target: controller,
                identifier: "menubar.tools.plugins"
            )
            pluginsItem.isEnabled = !controller.automated
            menu.addItem(pluginsItem)
        }
        return menu
    }

    private func makeWindowMainMenu(controller: ApplicationController, appName: String) -> NSMenu {
        let menu = NSMenu(title: controller.text("menubar.window"))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.window.minimize"),
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m",
            target: nil,
            identifier: "menubar.window.minimize"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.window.zoom"),
            action: #selector(NSWindow.performZoom(_:)),
            target: nil,
            identifier: "menubar.window.zoom"
        ))
        menu.addItem(.separator())
        menu.addItem(makeMenuItem(
            title: appName,
            action: #selector(ApplicationController.openHub(_:)),
            target: controller,
            identifier: "menubar.window.hub"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("settings.permissionCenter.title"),
            action: #selector(ApplicationController.openPermissionCenter(_:)),
            target: controller,
            identifier: "menubar.window.permissions"
        ))
        menu.addItem(.separator())
        menu.addItem(makeMenuItem(
            title: controller.text("menubar.window.bringAllToFront"),
            action: #selector(NSApplication.arrangeInFront(_:)),
            target: nil,
            identifier: "menubar.window.bringAllToFront"
        ))
        return menu
    }

    private func makeHelpMainMenu(controller: ApplicationController) -> NSMenu {
        let menu = NSMenu(title: controller.text("menubar.help"))
        menu.addItem(makeMenuItem(
            title: controller.text("settings.tab.shortcuts"),
            action: #selector(ApplicationController.openShortcutsSettings(_:)),
            target: controller,
            identifier: "menubar.help.shortcuts"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("settings.tab.privacy"),
            action: #selector(ApplicationController.openPrivacySettings(_:)),
            target: controller,
            identifier: "menubar.help.privacy"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("settings.tab.plugins"),
            action: #selector(ApplicationController.openPluginsSettings(_:)),
            target: controller,
            identifier: "menubar.help.plugins"
        ))
        menu.addItem(.separator())
        menu.addItem(makeMenuItem(
            title: controller.text("settings.about.copyDiagnostics"),
            action: #selector(ApplicationController.copyRedactedDiagnosticsFromMenu(_:)),
            target: controller,
            identifier: "menubar.help.copyDiagnostics"
        ))
        menu.addItem(makeMenuItem(
            title: controller.text("settings.about.revealDataDir"),
            action: #selector(ApplicationController.revealDataDirectoryFromMenu(_:)),
            target: controller,
            identifier: "menubar.help.revealDataDir"
        ))
        return menu
    }

    private func makeMenuItem(
        title: String,
        action: Selector?,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags? = nil,
        target: AnyObject?,
        identifier: String
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        if let modifiers {
            item.keyEquivalentModifierMask = modifiers
        }
        item.target = target
        item.identifier = NSUserInterfaceItemIdentifier(identifier)
        return item
    }

    private func addCaptureItems(to menu: NSMenu, controller: ApplicationController) {
        let captureEntries: [(ShellMenuAction, String, Selector, String, NSEvent.ModifierFlags)] = [
            (.captureRegion, "shortcut.action.captureRegion", #selector(ApplicationController.captureRegion(_:)), "6", [.shift, .command]),
            (.captureRepeatLast, "shortcut.action.captureRepeatLast", #selector(ApplicationController.captureRepeatLast(_:)), "6", [.option, .shift, .command]),
            (.captureFullscreen, "shortcut.action.captureFullscreen", #selector(ApplicationController.captureFullscreen(_:)), "6", [.control, .shift, .command]),
            (.captureDelayed, "shortcut.action.captureDelayed", #selector(ApplicationController.captureDelayed(_:)), "7", [.option, .shift, .command]),
            (.captureScrolling, "shortcut.action.captureScrolling", #selector(ApplicationController.captureScrolling(_:)), "6", [.control, .option, .command]),
            (.captureQuickRecord, "shortcut.action.captureQuickRecord", #selector(ApplicationController.captureQuickRecord(_:)), "7", [.control, .shift, .command])
        ]
        for (action, key, selector, equivalent, modifiers) in captureEntries {
            let item = NSMenuItem(title: controller.text(key), action: selector, keyEquivalent: equivalent)
            item.keyEquivalentModifierMask = modifiers
            item.target = controller
            item.isEnabled = !controller.automated
            item.identifier = NSUserInterfaceItemIdentifier(action.rawValue)
            menu.addItem(item)
        }
    }

    private func updateViewMenuTabCheckmarks(in menu: NSMenu, controller: ApplicationController) {
        let hubVisible = controller.windows.hub?.isVisible == true
        let activeTabRaw = controller.selectedHubTab.rawValue
        for item in menu.items {
            guard let tabRaw = item.representedObject as? String else { continue }
            item.state = (hubVisible && tabRaw == activeTabRaw) ? .on : .off
        }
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
            (.permissions, "settings.permissionCenter.menuTitle", #selector(ApplicationController.openPermissionCenter(_:)), ""),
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
        if !menu.items.isEmpty { menu.addItem(.separator()) }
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
        guard let controller else { return }
        if menu === appSubmenu {
            if let mistItem = menu.items.first(where: { $0.identifier?.rawValue == "menubar.app.toggleMist" }) {
                mistItem.state = controller.clipboardStore.mistEnabled ? .on : .off
            }
            return
        }
        if menu === viewSubmenu {
            updateViewMenuTabCheckmarks(in: menu, controller: controller)
            return
        }
        guard controller.isPluginEnabled(BuiltInPluginID.clipboard) else { return }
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
        menuBarGestureRevealController?.stop()
        menuBarGestureRevealController = nil
        for id in Array(pinnedStatusItems.keys) { removePinnedStatusItem(id) }
        JadeMenuPresenter.shared.dismiss(token: statusMenuToken, immediately: true)
        JadePopoverPresenter.shared.dismiss(token: menuBarDeckPopoverToken)
        for popoverToken in pinnedWidgetPopoverTokens.values {
            JadePopoverPresenter.shared.dismiss(token: popoverToken)
        }
        pinnedWidgetPopoverTokens.removeAll()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
        applicationMenu = nil
        mainMenuBar = nil
        appSubmenu = nil
        viewSubmenu = nil
        toolsSubmenu = nil
    }
}

/// Live Obsidian Gold popover content anchored directly to 敛星's pinned standalone menu-bar icon.
private struct PinnedMenuBarDeckPopoverView: View {
    let controller: ApplicationController
    let autoFocusSearch: Bool
    let onDismiss: @MainActor () -> Void

    private let widgetID: String
    @State private var snapshot: JadeDeclarativeViewSnapshot?

    init(
        controller: ApplicationController,
        autoFocusSearch: Bool,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.controller = controller
        self.autoFocusSearch = autoFocusSearch
        self.onDismiss = onDismiss
        let resolvedWidgetID = controller.islandHost.registeredIslandWidgets
            .first(where: { $0.pluginID == BuiltInPluginID.menuBar })?.id
            ?? "builtin.menubar.drawer"
        self.widgetID = resolvedWidgetID
        self._snapshot = State(
            initialValue: controller.islandHost.widgetSnapshot(
                widgetID: resolvedWidgetID,
                isCompartment: true
            )
        )
    }

    var body: some View {
        Group {
            if let snapshot, let first = snapshot.nodes.first, case .menuBarDeck(_, let model) = first {
                JadeObsidianMenuBarDeckView(
                    pluginID: BuiltInPluginID.menuBar,
                    surfaceID: widgetID,
                    model: model,
                    viewportHeight: JadeObsidianMenuBarDeckView.standalonePopoverViewportHeight,
                    showsBackdrop: false,
                    autoFocusOnAppear: autoFocusSearch,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: BuiltInPluginID.menuBar)
                    },
                    onAction: { event in
                        handleDeckAction(event, model: model)
                    },
                    onDismiss: onDismiss
                )
            } else {
                Color.clear
                    .frame(height: JadeObsidianMenuBarDeckView.standalonePopoverPlaceholderHeight)
            }
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .task {
            await loadSnapshot(scanIfEmpty: true)
        }
    }

    private func loadSnapshot(scanIfEmpty: Bool) async {
        let initial = await controller.pluginRegistry.renderIslandWidget(
            pluginID: BuiltInPluginID.menuBar,
            widgetID: widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true
        )
        snapshot = initial
        guard scanIfEmpty,
              let initial,
              let first = initial.nodes.first,
              case .menuBarDeck(_, let model) = first,
              model.status == .active,
              model.items.isEmpty else {
            return
        }
        let refreshed = await controller.pluginRegistry.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: BuiltInPluginID.menuBar,
                surfaceID: widgetID,
                actionID: model.scanActionID
            ),
            widgetID: widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        if let refreshed {
            snapshot = refreshed
        }
    }

    private func handleDeckAction(_ event: JadeDeclarativeActionEvent, model: JadeMenuBarDeckModel) {
        let isTriggerPress = event.actionID.hasPrefix(model.pressActionPrefix)
        if isTriggerPress {
            onDismiss()
        }
        Task { @MainActor in
            let updated = await controller.pluginRegistry.handleIslandWidgetAction(
                event,
                widgetID: widgetID,
                size: .canvas2x2,
                isCompartment: true
            )
            if !isTriggerPress, let updated {
                snapshot = updated
            }
            controller.islandHost.refreshActiveIslandWidgetSnapshots()
        }
    }
}

/// Live Obsidian Gold popover anchored to any pinned plugin's standalone menu-bar status icon
/// when that plugin declares an Island widget (e.g. 晴岚 Qinglan Weather & third-party plugins).
private struct PinnedPluginWidgetPopoverView: View {
    let controller: ApplicationController
    let pluginID: String
    let widgetID: String

    @State private var snapshot: JadeDeclarativeViewSnapshot?

    init(
        controller: ApplicationController,
        pluginID: String,
        widgetID: String
    ) {
        self.controller = controller
        self.pluginID = pluginID
        self.widgetID = widgetID
        self._snapshot = State(
            initialValue: controller.islandHost.widgetSnapshot(
                widgetID: widgetID,
                isCompartment: true
            )
        )
    }

    var body: some View {
        Group {
            if let snapshot, snapshot.nodes.count == 1, case .weatherDeck(_, let model) = snapshot.nodes[0] {
                let unframedModel = JadeWeatherDeckModel(
                    layout: .compartment,
                    status: model.status,
                    locationName: model.locationName,
                    regionSubtitle: model.regionSubtitle,
                    condition: model.condition,
                    conditionLabel: model.conditionLabel,
                    temperatureLabel: model.temperatureLabel,
                    feelsLikeLabel: model.feelsLikeLabel,
                    highLowLabel: model.highLowLabel,
                    statusBadge: model.statusBadge,
                    updatedLabel: model.updatedLabel,
                    solarProgress: model.solarProgress,
                    sunriseLabel: model.sunriseLabel,
                    sunsetLabel: model.sunsetLabel,
                    hourly: model.hourly,
                    daily: model.daily,
                    metrics: model.metrics,
                    cities: model.cities,
                    refreshActionID: model.refreshActionID,
                    nextCityActionID: model.nextCityActionID,
                    cycleSceneActionID: model.cycleSceneActionID,
                    toggleUnitActionID: model.toggleUnitActionID,
                    showsCardFrame: true
                )
                JadeObsidianWeatherDeckView(
                    pluginID: pluginID,
                    surfaceID: widgetID,
                    model: unframedModel,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: pluginID)
                    },
                    onAction: handleAction
                )
            } else if let snapshot {
                JadeDeclarativeViewRenderer(
                    pluginID: pluginID,
                    surfaceID: widgetID,
                    snapshot: snapshot,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: pluginID)
                    },
                    onAction: handleAction
                )
                .padding(12)
            } else {
                Color.clear
                    .frame(height: 220)
            }
        }
        .frame(width: 448)
        .fixedSize(horizontal: false, vertical: true)
        .task {
            snapshot = await controller.pluginRegistry.renderIslandWidget(
                pluginID: pluginID,
                widgetID: widgetID,
                size: .canvas2x2,
                mode: .live,
                isCompartment: true
            )
        }
    }

    private func handleAction(_ event: JadeDeclarativeActionEvent) {
        Task { @MainActor in
            if let updated = await controller.pluginRegistry.handleIslandWidgetAction(
                event,
                widgetID: widgetID,
                size: .canvas2x2,
                isCompartment: true
            ) {
                snapshot = updated
            }
            controller.islandHost.refreshActiveIslandWidgetSnapshots()
        }
    }
}
