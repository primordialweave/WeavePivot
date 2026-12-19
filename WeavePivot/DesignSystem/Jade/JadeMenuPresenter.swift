import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Single Floating Jade Menu Presenter (Dropdown + Split + Submenu + Context Menu)

@MainActor
private final class JadeMenuPanel: NSPanel {
    var acceptsMenuBarKeyboard = false

    override var canBecomeKey: Bool {
        acceptsMenuBarKeyboard || super.canBecomeKey
    }
}

@MainActor
public final class JadeMenuPresenter {
    public static let shared = JadeMenuPresenter()

    private var panel: JadeMenuPanel?
    private var submenuPanel: JadeMenuPanel?
    private var rootStageView: JadeFloatingStageView?
    private var submenuStageView: JadeFloatingStageView?
    private var rootHostingView: JadeCalloutHostingView<AnyView>?
    private var submenuHostingView: JadeCalloutHostingView<AnyView>?
    private let rootMotion = JadeFloatingSurfaceMotion()
    private let submenuMotion = JadeFloatingSurfaceMotion()
    private var activeToken: UUID?
    private weak var activeTriggerView: NSView?
    private weak var hostWindow: NSWindow?
    private var currentEntries: [JadeMenuEntry] = []
    private var currentSubmenuEntries: [JadeMenuEntry] = []
    private var currentAccent: JadeMaterial = .celadonJade
    private var currentPalette: JadeSurfacePalette = .celadon
    private var currentRootArrow: JadeCalloutArrow? = JadeCalloutArrow(edge: .top)
    private var currentRootPadding: JadeCalloutShadowPadding = .forElevation(.menu, arrowEdge: .top)
    private var activeRootCalloutLocalRect: CGRect = .zero
    private var activeSubmenuCalloutLocalRect: CGRect = .zero
    private var rootHighlight = JadeMenuHighlightModel()
    private var submenuHighlight = JadeMenuHighlightModel()
    private var onDismiss: (@MainActor () -> Void)?
    private var presentationGeneration: UInt64 = 0

    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var localScrollMonitor: Any?
    private var resignWindowObserver: NSObjectProtocol?
    private var resignAppObserver: NSObjectProtocol?

    public private(set) var isVisible = false
    /// Optional host hook invoked synchronously right before any Jade menu presents (e.g. to cancel
    /// pending notch hover-wake timers or dismiss unrelated top-edge overlays).
    public var onWillPresent: (@MainActor (_ hostWindow: NSWindow?) -> Void)?

    private init() {}

    isolated deinit {
        removeMonitors()
    }

    public func isShowing(token: UUID) -> Bool {
        isVisible && activeToken == token
    }

    /// Returns whether the currently visible menu is anchored to `window`.
    public func isAnchored(to window: NSWindow?) -> Bool {
        guard isVisible, let window else { return false }
        return hostWindow === window
    }

    /// Returns whether `window` is an active root or submenu panel managed by `JadeMenuPresenter`.
    public func ownsWindow(_ window: NSWindow?) -> Bool {
        guard isVisible, let window else { return false }
        return window === panel || window === submenuPanel
    }

    public func presentDropdown(
        token: UUID,
        from anchorView: NSView,
        entries: [JadeMenuEntry],
        accentMaterial: JadeMaterial,
        surfacePalette: JadeSurfacePalette = .celadon,
        fromMenuBar: Bool = false,
        onDismiss: (@MainActor () -> Void)? = nil
    ) {
        guard !entries.isEmpty else {
            onDismiss?()
            return
        }
        let window = anchorView.window
        let buttonFrame: CGRect? = window.flatMap { window in
            guard window.isVisible else { return nil }
            let frame = window.convertToScreen(anchorView.convert(anchorView.bounds, to: nil))
            return frame.isEmpty ? nil : frame
        }
        let screen: NSScreen?
        let anchorInScreen: CGRect
        if fromMenuBar {
            let eventType = NSApp?.currentEvent?.type
            let pointer = eventType == .leftMouseUp || eventType == .rightMouseUp
                ? NSEvent.mouseLocation
                : nil
            screen = pointer.flatMap { point in NSScreen.screens.first { $0.frame.contains(point) } }
                ?? buttonFrame.flatMap { rect in NSScreen.screens.first { $0.frame.intersects(rect) } }
                ?? window?.screen
                ?? NSScreen.main
                ?? NSScreen.screens.first
            guard let screen,
                  let bounds = JadeMenuPlacement.menuBarAnchor(
                      buttonFrame: buttonFrame, pointer: pointer, screenFrame: screen.frame,
                      thickness: NSStatusBar.system.thickness
                  ) else {
                onDismiss?()
                return
            }
            anchorInScreen = bounds
        } else if let buttonFrame {
            screen = window?.screen ?? NSScreen.main
            anchorInScreen = buttonFrame
        } else {
            onDismiss?()
            return
        }

        let boundingFrame = JadeCalloutScreenBounds.boundingFrame(
            for: window,
            anchorRect: anchorInScreen,
            on: screen
        )

        present(
            token: token,
            hostWindow: window,
            triggerView: anchorView,
            entries: entries,
            accentMaterial: accentMaterial,
            surfacePalette: surfacePalette,
            fromMenuBar: fromMenuBar,
            viewportHeight: fromMenuBar || surfacePalette == .obsidianGold ? max(100, boundingFrame.height - 48) : nil,
            layoutResolver: { bodySize in
                JadeMenuPlacement.resolveDropdown(
                    bodySize: bodySize,
                    anchorFrame: anchorInScreen,
                    visibleScreenFrame: boundingFrame
                )
            },
            onDismiss: onDismiss
        )
    }

    public func presentContextMenu(
        at cursorPoint: CGPoint,
        in hostWindow: NSWindow?,
        token: UUID = UUID(),
        entries: [JadeMenuEntry],
        accentMaterial: JadeMaterial,
        surfacePalette: JadeSurfacePalette = .celadon,
        onDismiss: (@MainActor () -> Void)? = nil
    ) {
        guard !entries.isEmpty else {
            onDismiss?()
            return
        }
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursorPoint) })
            ?? hostWindow?.screen
            ?? NSScreen.main
        let cursorRect = CGRect(origin: cursorPoint, size: .zero)
        let boundingFrame = JadeCalloutScreenBounds.boundingFrame(
            for: hostWindow,
            anchorRect: cursorRect,
            on: screen
        )

        present(
            token: token,
            hostWindow: hostWindow,
            triggerView: nil,
            entries: entries,
            accentMaterial: accentMaterial,
            surfacePalette: surfacePalette,
            animatedEntry: false,
            viewportHeight: surfacePalette == .obsidianGold ? max(100, boundingFrame.height - 48) : nil,
            layoutResolver: { bodySize in
                JadeMenuPlacement.resolveContext(
                    bodySize: bodySize,
                    cursorPoint: cursorPoint,
                    visibleScreenFrame: boundingFrame
                )
            },
            onDismiss: onDismiss
        )
    }

    public func dismiss() {
        dismiss(animated: true)
    }

    public func dismiss(token: UUID, immediately: Bool = false) {
        guard isShowing(token: token) else { return }
        dismiss(animated: !immediately)
    }

    private func dismiss(animated: Bool) {
        presentationGeneration &+= 1
        let callback = onDismiss
        onDismiss = nil
        activeToken = nil
        activeTriggerView = nil
        hostWindow = nil
        currentEntries = []
        currentSubmenuEntries = []
        currentRootArrow = JadeCalloutArrow(edge: .top)
        rootHighlight.highlightedID = nil
        rootHighlight.activeSubmenuID = nil
        submenuHighlight.highlightedID = nil
        submenuHighlight.activeSubmenuID = nil
        isVisible = false
        removeMonitors()
        if animated {
            submenuPanel?.ignoresMouseEvents = true
            panel?.ignoresMouseEvents = true
            submenuMotion.dismiss(panel: submenuPanel, exitAnimation: JadeMotion.exit)
            rootMotion.dismiss(panel: panel, exitAnimation: JadeMotion.exit)
        } else {
            submenuMotion.snapHidden(panel: submenuPanel)
            rootMotion.snapHidden(panel: panel)
        }
        JadeActiveCursorCoordinator.shared.refreshForCurrentPointer()
        callback?()
    }

    private func present(
        token: UUID,
        hostWindow: NSWindow?,
        triggerView: NSView?,
        entries: [JadeMenuEntry],
        accentMaterial: JadeMaterial,
        surfacePalette: JadeSurfacePalette,
        fromMenuBar: Bool = false,
        animatedEntry: Bool = true,
        viewportHeight: CGFloat? = nil,
        layoutResolver: (CGSize) -> JadeMenuLayout,
        onDismiss: (@MainActor () -> Void)?
    ) {
        presentationGeneration &+= 1
        let wasPanelVisible = self.panel?.isVisible ?? false
        if isVisible {
            let previousDismiss = self.onDismiss
            self.onDismiss = nil
            self.activeToken = nil
            self.isVisible = false
            dismissSubmenu()
            removeMonitors()
            previousDismiss?()
        }
        JadeTooltipPresenter.shared.hideImmediate()
        onWillPresent?(hostWindow)

        self.activeToken = token
        self.activeTriggerView = triggerView
        self.hostWindow = hostWindow
        self.currentEntries = entries
        let paletteAccent: JadeMaterial = surfacePalette == .obsidianGold ? .obsidianGold : accentMaterial
        let scheme: ColorScheme = surfacePalette == .obsidianGold ? .dark : JadeAppearanceRuntime.shared.resolvedColorScheme
        self.currentAccent = paletteAccent
        self.currentPalette = surfacePalette
        self.rootHighlight = JadeMenuHighlightModel()
        self.submenuHighlight = JadeMenuHighlightModel()
        self.onDismiss = onDismiss

        let seedArrow = JadeCalloutArrow(edge: .top)
        let seedPadding = JadeCalloutShadowPadding.forElevation(.menu, arrowEdge: seedArrow.edge)
        let rootMotion = self.rootMotion
        let makeRootView: @MainActor (JadeCalloutArrow, JadeCalloutShadowPadding) -> AnyView = { [weak self] arrow, padding in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(
                JadeFloatingSurfaceContainer(motion: rootMotion) {
                    JadeMenuSurface(
                        entries: self.currentEntries,
                        highlight: self.rootHighlight,
                        arrow: arrow,
                        onExecute: { [weak self] action in
                            self?.dismiss()
                            action()
                        },
                        onHoverSubmenu: { [weak self] id, rowOffset, children in
                            self?.presentSubmenu(id: id, rowOffset: rowOffset, children: children)
                        },
                        onLeaveSubmenu: { [weak self] in
                            self?.dismissSubmenu()
                        },
                        viewportHeight: viewportHeight
                    )
                }
                .padding(padding.edgeInsets)
                .environment(\.jadeAccentMaterial, paletteAccent)
                .environment(\.jadeAppearance, JadeAppearanceRuntime.shared.preferences)
                .environment(\.jadeSurfacePalette, surfacePalette)
                .environment(\.colorScheme, scheme)
                .environment(\.jadeCursorActiveAlways, true)
                .fontDesign(JadeAppearanceRuntime.shared.preferences.fontStyle.swiftUIDesign)
            )
        }

        let panel = ensurePanel(&self.panel)
        panel.acceptsMenuBarKeyboard = fromMenuBar
        panel.becomesKeyOnlyIfNeeded = !fromMenuBar
        let stage = ensureStageView(&self.rootStageView, on: panel)
        let hosting = ensureHostingView(&self.rootHostingView, rootView: makeRootView(seedArrow, seedPadding))
        let bodySize = JadeMenuPlacement.bodySize(
            from: hosting.fittingSize, padding: seedPadding, arrowEdge: seedArrow.edge,
            entries: entries, viewportHeight: viewportHeight
        )
        let layout = layoutResolver(bodySize)
        let resolvedPadding = JadeCalloutShadowPadding.forElevation(.menu, arrowEdge: layout.arrow.edge)
        let arrowSpan = layout.arrow.edge.isVertical ? layout.totalSize.width : layout.totalSize.height
        self.currentRootArrow = layout.arrow
        self.currentRootPadding = resolvedPadding
        if resolvedPadding != seedPadding || !layout.arrow.isVisuallyEquivalent(to: seedArrow, alongSpan: arrowSpan) {
            hosting.rootView = makeRootView(layout.arrow, resolvedPadding)
        }

        let panelFrame = resolvedPadding.panelFrame(forCalloutOrigin: layout.origin, totalSize: layout.totalSize)
        let calloutLocal = resolvedPadding.calloutLocalRect(forPanelSize: panelFrame.size)
        self.activeRootCalloutLocalRect = calloutLocal
        stage.interactiveRect = calloutLocal
        hosting.interactiveRect = calloutLocal

        panel.ignoresMouseEvents = false
        let requiredLevel = max(
            NSWindow.Level.popUpMenu.rawValue,
            (hostWindow?.level.rawValue ?? NSWindow.Level.statusBar.rawValue) + 2
        )
        panel.level = NSWindow.Level(rawValue: requiredLevel)
        panel.minSize = .zero
        stage.mountHostedView(hosting, size: panelFrame.size)
        panel.setFrame(panelFrame, display: false)
        let directional = JadeFloatingSurfaceMotion.directionalParams(for: layout.arrow.edge, travel: 6, scale: 0.94)
        rootMotion.present(
            on: panel,
            anchor: directional.anchor,
            hiddenOffset: directional.offset,
            hiddenScale: directional.scale,
            enterAnimation: JadeMotion.sheet,
            enterSpring: JadeMotion.Preset.sheet.springSpec,
            isRetargetingVisiblePanel: wasPanelVisible,
            animatedEntry: animatedEntry
        )

        isVisible = true
        if fromMenuBar { panel.makeKey() }
        installMonitors(for: hostWindow, fromMenuBar: fromMenuBar)
    }

    private func presentSubmenu(id: String, rowOffset: CGFloat, children: [JadeMenuEntry]) {
        guard isVisible, let parentPanel = panel else { return }
        let resolvedChildren = JadeMenuPlacement.flattenedSubmenuEntries(children)
        guard !resolvedChildren.isEmpty else { return }
        currentSubmenuEntries = resolvedChildren
        submenuHighlight = JadeMenuHighlightModel()

        let parentCalloutFrame = currentRootPadding.calloutScreenRect(fromPanelFrame: parentPanel.frame)
        let parentBodyFrame = JadeMenuPlacement.bodyFrame(
            fromCalloutFrame: parentCalloutFrame,
            arrow: currentRootArrow
        )
        let boundingFrame = JadeCalloutScreenBounds.boundingFrame(
            for: hostWindow,
            anchorRect: parentBodyFrame,
            on: parentPanel.screen ?? NSScreen.main
        )
        let submenuViewportHeight = max(100, boundingFrame.height - 48)

        let seedArrow = JadeCalloutArrow(edge: .leading)
        let seedPadding = JadeCalloutShadowPadding.forElevation(.menu, arrowEdge: seedArrow.edge)
        let submenuMotion = self.submenuMotion
        let makeSubView: @MainActor (JadeCalloutArrow, JadeCalloutShadowPadding) -> AnyView = { [weak self] arrow, padding in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(
                JadeFloatingSurfaceContainer(motion: submenuMotion) {
                    JadeMenuSurface(
                        entries: self.currentSubmenuEntries,
                        highlight: self.submenuHighlight,
                        arrow: arrow,
                        onExecute: { [weak self] action in
                            self?.dismiss()
                            action()
                        },
                        viewportHeight: submenuViewportHeight
                    )
                }
                .padding(padding.edgeInsets)
                .environment(\.jadeAccentMaterial, self.currentAccent)
                .environment(\.jadeAppearance, JadeAppearanceRuntime.shared.preferences)
                .environment(\.jadeSurfacePalette, self.currentPalette)
                .environment(\.colorScheme, self.currentPalette == .obsidianGold ? .dark : JadeAppearanceRuntime.shared.resolvedColorScheme)
                .environment(\.jadeCursorActiveAlways, true)
                .fontDesign(JadeAppearanceRuntime.shared.preferences.fontStyle.swiftUIDesign)
            )
        }

        let subPanel = ensurePanel(&self.submenuPanel)
        let subStage = ensureStageView(&self.submenuStageView, on: subPanel)
        let wasSubVisible = subPanel.isVisible
        let hosting = ensureHostingView(&self.submenuHostingView, rootView: makeSubView(seedArrow, seedPadding))
        let bodySize = JadeMenuPlacement.bodySize(
            from: hosting.fittingSize, padding: seedPadding, arrowEdge: seedArrow.edge,
            entries: resolvedChildren, viewportHeight: submenuViewportHeight
        )

        let layout = JadeMenuPlacement.resolveSubmenu(
            bodySize: bodySize,
            parentBodyFrame: parentBodyFrame,
            rowTopOffsetFromBodyTop: rowOffset,
            visibleScreenFrame: boundingFrame
        )
        let resolvedPadding = JadeCalloutShadowPadding.forElevation(.menu, arrowEdge: layout.arrow.edge)
        let arrowSpan = layout.arrow.edge.isVertical ? layout.totalSize.width : layout.totalSize.height
        if resolvedPadding != seedPadding || !layout.arrow.isVisuallyEquivalent(to: seedArrow, alongSpan: arrowSpan) {
            hosting.rootView = makeSubView(layout.arrow, resolvedPadding)
        }
        let subFrame = resolvedPadding.panelFrame(forCalloutOrigin: layout.origin, totalSize: layout.totalSize)
        let subLocal = resolvedPadding.calloutLocalRect(forPanelSize: subFrame.size)
        self.activeSubmenuCalloutLocalRect = subLocal
        subStage.interactiveRect = subLocal
        hosting.interactiveRect = subLocal

        subPanel.ignoresMouseEvents = false
        subPanel.level = NSWindow.Level(rawValue: parentPanel.level.rawValue + 1)
        subPanel.minSize = .zero
        subStage.mountHostedView(hosting, size: subFrame.size)
        subPanel.setFrame(subFrame, display: false)
        let directional = JadeFloatingSurfaceMotion.directionalParams(for: layout.arrow.edge, travel: 5, scale: 0.95)
        submenuMotion.present(
            on: subPanel,
            anchor: directional.anchor,
            hiddenOffset: directional.offset,
            hiddenScale: directional.scale,
            enterAnimation: JadeMotion.sheet,
            enterSpring: JadeMotion.Preset.sheet.springSpec,
            isRetargetingVisiblePanel: wasSubVisible
        )
    }

    private func ensureStageView(
        _ slot: inout JadeFloatingStageView?,
        on panel: NSPanel
    ) -> JadeFloatingStageView {
        if let existing = slot {
            if panel.contentView !== existing {
                panel.contentView = existing
            }
            return existing
        }
        let created = JadeFloatingStageView(frame: .zero)
        panel.contentView = created
        slot = created
        return created
    }

    private func ensureHostingView(
        _ slot: inout JadeCalloutHostingView<AnyView>?,
        rootView: AnyView
    ) -> JadeCalloutHostingView<AnyView> {
        if let existing = slot {
            existing.rootView = rootView
            return existing
        }
        let created = JadeCalloutHostingView(rootView: rootView)
        created.sizingOptions = [.intrinsicContentSize]
        created.wantsLayer = true
        slot = created
        return created
    }

    private func dismissSubmenu() {
        currentSubmenuEntries = []
        activeSubmenuCalloutLocalRect = .zero
        submenuHighlight.highlightedID = nil
        rootHighlight.activeSubmenuID = nil
        submenuPanel?.ignoresMouseEvents = true
        submenuMotion.dismiss(panel: submenuPanel, exitAnimation: JadeMotion.exit, exitSpring: JadeMotion.Preset.exit.springSpec)
    }

    private func ensurePanel(_ slot: inout JadeMenuPanel?) -> JadeMenuPanel {
        if let existing = slot { return existing }
        let created = JadeMenuPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.minSize = .zero
        created.ignoresMouseEvents = false
        created.becomesKeyOnlyIfNeeded = true
        created.acceptsMouseMovedEvents = true
        // Must stay false so context menus triggered on non-activating panels (Golden Weft / Weave Island)
        // remain visible while another app is active (`MT-20`). Dismissal is handled by mouse/app monitors.
        created.hidesOnDeactivate = false
        created.level = .popUpMenu
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        slot = created
        return created
    }

    private func installMonitors(for window: NSWindow?, fromMenuBar: Bool) {
        removeMonitors()
        let generation = presentationGeneration

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.window === self.panel {
                if self.activeRootCalloutLocalRect.isEmpty || self.activeRootCalloutLocalRect.contains(event.locationInWindow) {
                    return event
                }
                self.dismiss()
                return event
            }
            if event.window === self.submenuPanel {
                if self.activeSubmenuCalloutLocalRect.isEmpty || self.activeSubmenuCalloutLocalRect.contains(event.locationInWindow) {
                    return event
                }
                self.dismiss()
                return event
            }
            let clickInTrigger = self.isEventInsideTrigger(event)
            self.dismiss()
            return clickInTrigger && event.type == .leftMouseDown ? nil : event
        }

        // A menu-bar click can open the panel while a different application is active.
        if fromMenuBar || window?.styleMask.contains(.nonactivatingPanel) == true {
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.presentationGeneration == generation else { return }
                    self.dismiss()
                }
            }
        }

        localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.window !== self.panel && event.window !== self.submenuPanel {
                self.dismiss()
            }
            return event
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            return self.handleKeyDown(event)
        }

        if let keyWindow = fromMenuBar ? panel : window {
            resignWindowObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: keyWindow,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.presentationGeneration == generation else { return }
                    self.dismiss()
                }
            }
        }

        resignAppObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.presentationGeneration == generation else { return }
                self.dismiss()
            }
        }
    }

    private func isEventInsideTrigger(_ event: NSEvent) -> Bool {
        guard let trigger = activeTriggerView,
              let triggerWindow = trigger.window,
              event.window === triggerWindow else {
            return false
        }
        let point = trigger.convert(event.locationInWindow, from: nil)
        return trigger.bounds.contains(point)
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        let submenuActive = !(submenuPanel?.isVisible ?? false) ? false : !currentSubmenuEntries.isEmpty
        switch event.keyCode {
        case 53: // Escape
            if submenuActive {
                dismissSubmenu()
            } else {
                dismiss()
            }
            return nil
        case 125: // Down Arrow
            if submenuActive {
                submenuHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                    in: currentSubmenuEntries,
                    current: submenuHighlight.highlightedID,
                    step: 1
                )
            } else {
                rootHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                    in: currentEntries,
                    current: rootHighlight.highlightedID,
                    step: 1
                )
            }
            return nil
        case 126: // Up Arrow
            if submenuActive {
                submenuHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                    in: currentSubmenuEntries,
                    current: submenuHighlight.highlightedID,
                    step: -1
                )
            } else {
                rootHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                    in: currentEntries,
                    current: rootHighlight.highlightedID,
                    step: -1
                )
            }
            return nil
        case 124: // Right Arrow -> open submenu if highlighted
            if !submenuActive,
               let id = rootHighlight.highlightedID,
               let idx = currentEntries.firstIndex(where: { $0.id == id }),
               case let .submenu(_, _, isEnabled, children) = currentEntries[idx].kind,
               isEnabled, !children.isEmpty {
                rootHighlight.activeSubmenuID = id
                presentSubmenu(
                    id: id,
                    rowOffset: JadeMenuPlacement.estimateRowOffset(in: currentEntries, at: idx) + rootHighlight.viewportOffset,
                    children: children
                )
                submenuHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                    in: currentSubmenuEntries,
                    current: nil,
                    step: 1
                )
                return nil
            }
            return nil
        case 123: // Left Arrow -> close submenu
            if submenuActive {
                dismissSubmenu()
            }
            return nil
        case 36, 76, 49: // Return, Enter, Space
            if submenuActive,
               let id = submenuHighlight.highlightedID,
               let entry = currentSubmenuEntries.first(where: { $0.id == id }),
               case let .action(_, _, _, _, _, isEnabled, action) = entry.kind,
               isEnabled {
                dismiss()
                action()
                return nil
            }
            if let id = rootHighlight.highlightedID,
               let idx = currentEntries.firstIndex(where: { $0.id == id }) {
                switch currentEntries[idx].kind {
                case let .action(_, _, _, _, _, isEnabled, action) where isEnabled:
                    dismiss()
                    action()
                case let .submenu(_, _, isEnabled, children) where isEnabled && !children.isEmpty:
                    rootHighlight.activeSubmenuID = id
                    presentSubmenu(
                        id: id,
                        rowOffset: JadeMenuPlacement.estimateRowOffset(in: currentEntries, at: idx) + rootHighlight.viewportOffset,
                        children: children
                    )
                    submenuHighlight.highlightedID = JadeMenuPlacement.nextFocusableID(
                        in: currentSubmenuEntries,
                        current: nil,
                        step: 1
                    )
                default:
                    break
                }
            }
            return nil
        default:
            return event
        }
    }

    private func removeMonitors() {
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let localScrollMonitor {
            NSEvent.removeMonitor(localScrollMonitor)
            self.localScrollMonitor = nil
        }
        if let resignWindowObserver {
            NotificationCenter.default.removeObserver(resignWindowObserver)
            self.resignWindowObserver = nil
        }
        if let resignAppObserver {
            NotificationCenter.default.removeObserver(resignAppObserver)
            self.resignAppObserver = nil
        }
    }
}

