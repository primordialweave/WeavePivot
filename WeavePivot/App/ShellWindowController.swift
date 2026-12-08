import AppKit
import CoreGraphics
import QuickLookUI
import ServiceManagement
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

// MARK: - Opt-In Launch at Login Controller (ADR-027)

enum LaunchAtLoginState: Equatable, Sendable {
    case disabled
    case enabled
    case requiresApproval

    var isEffectivelyEnabled: Bool {
        self == .enabled || self == .requiresApproval
    }
}

@MainActor
protocol LaunchAtLoginControlling: AnyObject {
    func currentState() -> LaunchAtLoginState
    @discardableResult
    func setEnabled(_ enabled: Bool) throws -> LaunchAtLoginState
    func openSystemLoginItemsSettings()
}

/// Audited host-only adapter around public `SMAppService.mainApp` (`ADR-027`, `BKD-06` allowlisted).
/// Strictly opt-in; never installs LaunchAgents/LaunchDaemons or background helper processes.
@MainActor
final class SystemLaunchAtLoginController: LaunchAtLoginControlling {
    func currentState() -> LaunchAtLoginState {
        Self.mapStatus(SMAppService.mainApp.status)
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) throws -> LaunchAtLoginState {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
        return currentState()
    }

    func openSystemLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private static func mapStatus(_ status: SMAppService.Status) -> LaunchAtLoginState {
        switch status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered, .notFound:
            return .disabled
        @unknown default:
            return .disabled
        }
    }
}

/// Pure in-memory double used in `--smoke` automation and unit tests so host Login Items are never mutated.
@MainActor
final class InMemoryLaunchAtLoginController: LaunchAtLoginControlling {
    var state: LaunchAtLoginState
    private(set) var setCallHistory: [Bool] = []
    private(set) var openedSystemSettingsCount = 0

    init(initialState: LaunchAtLoginState = .disabled) {
        self.state = initialState
    }

    func currentState() -> LaunchAtLoginState { state }

    @discardableResult
    func setEnabled(_ enabled: Bool) throws -> LaunchAtLoginState {
        setCallHistory.append(enabled)
        state = enabled ? .enabled : .disabled
        return state
    }

    func openSystemLoginItemsSettings() {
        openedSystemSettingsCount += 1
    }
}

// MARK: - Pure Multi-Display Placement Geometry (ADR-027)

struct ScreenPlacementCandidate: Equatable, Sendable {
    let displayID: UInt32
    let frame: CGRect
    let visibleFrame: CGRect
    let isPrimary: Bool
}

@MainActor
extension NSWindow {
    func applyJadeTitlebar(toolbarIdentifier: NSToolbar.Identifier? = nil) {
        styleMask.insert(.fullSizeContentView)
        if let toolbarIdentifier {
            toolbar = NSToolbar(identifier: toolbarIdentifier)
            toolbarStyle = .unified
        }
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
    }
}

@MainActor
final class ShellWindow: NSWindow {
    enum Kind: Equatable { case hub, settings }
    let kind: Kind
    init(kind: Kind, frame: CGRect) {
        self.kind = kind
        super.init(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { performClose(nil) } else { super.keyDown(with: event) }
    }

    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated {
            kind == .hub
        }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let sharedPanel = QLPreviewPanel.shared() else { return }
            (ClipboardQuickLookController.activeController ?? .shared).beginControl(for: sharedPanel)
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let sharedPanel = QLPreviewPanel.shared() else { return }
            (ClipboardQuickLookController.activeController ?? .shared).endControl(for: sharedPanel)
        }
    }
}

@MainActor
final class ShellWindowController: NSObject, NSWindowDelegate {
    private weak var controller: ApplicationController?
    private(set) var hub: ShellWindow?
    private(set) var settings: ShellWindow?
    private var appDidResignActiveObserver: NSObjectProtocol?
    private var localDragMonitor: Any?
    private var globalDragMonitor: Any?
    private let dragPasteboard = NSPasteboard(name: .drag)
    private var dragBaselineChangeCount: Int?
    private(set) var isHubYieldedForExternalDrag = false
    var allowsMonitorsWhenAutomated = false
    /// Lets lifecycle tests supply plain content without requiring a glass renderer.
    var contentViewControllerFactory: ((ShellWindow.Kind) -> NSViewController)?

    var hasActiveDragYieldMonitors: Bool {
        localDragMonitor != nil || globalDragMonitor != nil
    }

    var hasActiveFocusLossObserver: Bool {
        appDidResignActiveObserver != nil
    }

    private var shouldAttachWindowMonitors: Bool {
        guard let controller else { return false }
        return !controller.automated || allowsMonitorsWhenAutomated
    }

    init(controller: ApplicationController) {
        self.controller = controller
        super.init()
    }

    isolated deinit {
        tearDownFocusAndDragMonitors()
        let windowsToClose = [hub, settings].compactMap { $0 }
        hub = nil
        settings = nil
        for window in windowsToClose {
            window.delegate = nil
            window.contentViewController = nil
            window.contentView = nil
            window.close()
        }
    }

    static func resolveTargetVisibleFrame(
        policy: HubWindowTargetScreen,
        screens: [ScreenPlacementCandidate],
        mouseLocation: CGPoint,
        activeWindowDisplayID: UInt32?
    ) -> CGRect? {
        let valid = screens.filter { $0.frame.size.width > 0 && $0.frame.size.height > 0 && $0.visibleFrame.size.width > 0 && $0.visibleFrame.size.height > 0 }
        guard !valid.isEmpty else { return nil }
        let primary = valid.first(where: \.isPrimary) ?? valid[0]

        switch policy {
        case .primaryDisplay:
            return primary.visibleFrame
        case .mouseCursor:
            if let hit = valid.first(where: { $0.frame.contains(mouseLocation) }) {
                return hit.visibleFrame
            }
            return primary.visibleFrame
        case .activeWindow:
            if let activeID = activeWindowDisplayID,
               let hit = valid.first(where: { $0.displayID == activeID }) {
                return hit.visibleFrame
            }
            if let hit = valid.first(where: { $0.frame.contains(mouseLocation) }) {
                return hit.visibleFrame
            }
            return primary.visibleFrame
        }
    }

    func showHub(activate: Bool) {
        guard let controller else { return }
        let general = controller.currentUserSettings.general
        let targetFrame = hubFrame(for: general.hubTargetScreen)
        if hub == nil {
            let window = ShellWindow(kind: .hub, frame: targetFrame)
            window.minSize = NSSize(
                width: min(JadeLayout.windowMinWidth, targetFrame.width),
                height: min(JadeLayout.windowMinHeight, targetFrame.height)
            )
            // Attach an empty unified NSToolbar (0 items) so macOS 26 positions the traffic lights
            // at the modern inset (19, 19) concentrically inside the floatingGlass sidebar rail,
            // while keeping the top bar 100% custom Jade controls with zero system toolbar chrome.
            window.applyJadeTitlebar(toolbarIdentifier: "WeavePivotHubTitlebar")
            if let contentViewControllerFactory {
                window.contentViewController = contentViewControllerFactory(.hub)
            } else {
                let hosting = NSHostingController(rootView: ShellHubView(controller: controller))
                hosting.sizingOptions = []
                window.contentViewController = hosting
            }
            window.setFrame(targetFrame, display: false)
            window.initialFirstResponder = nil
            window.delegate = self
            window.ignoresMouseEvents = controller.automated
            hub = window
        } else if let existing = hub, !existing.isVisible {
            let preservedSize = CGSize(
                width: min(existing.frame.size.width, targetFrame.size.width),
                height: min(existing.frame.size.height, targetFrame.size.height)
            )
            if let area = targetVisibleArea(for: general.hubTargetScreen) {
                let repositioned = CGRect(
                    x: area.midX - preservedSize.width / 2,
                    y: area.midY - preservedSize.height / 2,
                    width: preservedSize.width,
                    height: preservedSize.height
                )
                existing.setFrame(repositioned, display: false)
            }
        }
        applyGeneralWindowPreferences(general)
        restoreHubFromDragYieldIfNeeded()
        relabel()
        show(hub, activate: activate)
        syncWindowMonitors(general: general)
        if activate {
            hub?.makeFirstResponder(nil)
        }
    }

    func showSettings(activate: Bool) {
        guard let controller else { return }
        if settings == nil {
            let settingsFrame = frame(width: 1120, height: 700, on: targetVisibleArea(for: controller.currentUserSettings.general.hubTargetScreen))
            let window = ShellWindow(kind: .settings, frame: settingsFrame)
            window.contentMinSize = NSSize(width: min(820, settingsFrame.width), height: min(540, settingsFrame.height))
            window.applyJadeTitlebar()
            if let contentViewControllerFactory {
                window.contentViewController = contentViewControllerFactory(.settings)
            } else {
                let hosting = NSHostingController(rootView: ShellSettingsView(controller: controller, standaloneWindow: true))
                hosting.sizingOptions = []
                window.contentViewController = hosting
            }
            window.setFrame(settingsFrame, display: false)
            window.delegate = self
            window.ignoresMouseEvents = controller.automated
            settings = window
        }
        relabel()
        show(settings, activate: activate)
    }

    func applyGeneralWindowPreferences(_ general: GeneralPreferences) {
        if let hub {
            switch general.hubSpacesBehavior {
            case .moveToActiveSpace:
                hub.collectionBehavior = [.moveToActiveSpace]
            case .stayOnAssignedSpace:
                hub.collectionBehavior = []
            }
        }
        syncWindowMonitors(general: general)
    }

    private func syncWindowMonitors(general: GeneralPreferences) {
        guard shouldAttachWindowMonitors else {
            tearDownFocusAndDragMonitors()
            return
        }
        let hubVisible = hub?.isVisible == true
        syncFocusLossObserver(enabled: general.autoHideHubOnFocusLoss && hubVisible)
        syncExternalDragYieldMonitors(
            enabled: general.autoYieldHubOnExternalDrag && (hubVisible || isHubYieldedForExternalDrag)
        )
    }

    private func show(_ window: NSWindow?, activate: Bool) {
        if activate { NSApp?.activate(); window?.makeKeyAndOrderFront(nil) }
        else { window?.orderFrontRegardless() }
    }

    private func hubFrame(for policy: HubWindowTargetScreen) -> CGRect {
        frame(
            width: JadeLayout.windowDefaultWidth,
            height: JadeLayout.windowDefaultHeight,
            on: targetVisibleArea(for: policy)
        )
    }

    private func targetVisibleArea(for policy: HubWindowTargetScreen) -> CGRect? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }
        let candidates: [ScreenPlacementCandidate] = screens.enumerated().map { idx, screen in
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? UInt32(idx)
            return ScreenPlacementCandidate(
                displayID: id,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame,
                isPrimary: idx == 0
            )
        }
        let activeScreen = NSApp?.keyWindow?.screen ?? NSScreen.main
        let activeID = (activeScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        return Self.resolveTargetVisibleFrame(
            policy: policy,
            screens: candidates,
            mouseLocation: NSEvent.mouseLocation,
            activeWindowDisplayID: activeID
        )
    }

    private func frame(width: CGFloat, height: CGFloat, on area: CGRect?) -> CGRect {
        guard let area = area ?? NSScreen.main?.visibleFrame else {
            return CGRect(x: 100, y: 100, width: width, height: height)
        }
        let size = CGSize(width: min(width, area.width), height: min(height, area.height))
        return CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: - Focus-Loss Auto-Hide & External Drag Auto-Yield

    private func syncFocusLossObserver(enabled: Bool) {
        if enabled {
            guard appDidResignActiveObserver == nil else { return }
            appDidResignActiveObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: NSApp,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleApplicationDidResignActive()
                }
            }
        } else if let observer = appDidResignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            appDidResignActiveObserver = nil
        }
    }

    private func handleApplicationDidResignActive() {
        guard let controller,
              !controller.automated,
              controller.currentUserSettings.general.autoHideHubOnFocusLoss,
              let hub,
              hub.isVisible,
              !isHubYieldedForExternalDrag,
              hub.attachedSheet == nil,
              NSApp?.modalWindow == nil,
              settings?.isVisible != true else {
            return
        }
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible {
            return
        }
        closeHub()
    }

    private func syncExternalDragYieldMonitors(enabled: Bool) {
        if enabled {
            if localDragMonitor == nil {
                localDragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                    self?.handleDragMonitorEvent(event)
                    return event
                }
            }
            if globalDragMonitor == nil {
                globalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
                    MainActor.assumeIsolated {
                        self?.handleDragMonitorEvent(event)
                    }
                }
            }
        } else {
            if let localDragMonitor {
                NSEvent.removeMonitor(localDragMonitor)
                self.localDragMonitor = nil
            }
            if let globalDragMonitor {
                NSEvent.removeMonitor(globalDragMonitor)
                self.globalDragMonitor = nil
            }
            dragBaselineChangeCount = nil
            restoreHubFromDragYieldIfNeeded()
        }
    }

    func handleDragMonitorEvent(_ event: NSEvent) {
        guard shouldAttachWindowMonitors, let controller else { return }
        switch event.type {
        case .leftMouseDown:
            if let hub, hub.isVisible,
               event.window === hub,
               hub.frame.contains(NSEvent.mouseLocation) {
                dragBaselineChangeCount = dragPasteboard.changeCount
            } else {
                dragBaselineChangeCount = nil
            }
        case .leftMouseDragged:
            guard controller.currentUserSettings.general.autoYieldHubOnExternalDrag,
                  let hub,
                  hub.isVisible else { return }
            let activeDragFromHub: Bool = {
                if isHubYieldedForExternalDrag { return true }
                guard let baseline = dragBaselineChangeCount else { return false }
                return dragPasteboard.changeCount != baseline
            }()
            guard activeDragFromHub else { return }
            let cursor = NSEvent.mouseLocation
            if !isHubYieldedForExternalDrag && !hub.frame.insetBy(dx: -18, dy: -18).contains(cursor) {
                isHubYieldedForExternalDrag = true
                hub.alphaValue = 0.0
                hub.ignoresMouseEvents = true
                hub.orderBack(nil)
            }
        case .leftMouseUp:
            dragBaselineChangeCount = nil
            restoreHubFromDragYieldIfNeeded()
        default:
            break
        }
    }

    private func restoreHubFromDragYieldIfNeeded() {
        guard isHubYieldedForExternalDrag else { return }
        isHubYieldedForExternalDrag = false
        guard let hub else { return }
        hub.alphaValue = 1.0
        hub.ignoresMouseEvents = controller?.automated ?? false
        if hub.isVisible {
            hub.orderFrontRegardless()
        }
    }

    private func tearDownFocusAndDragMonitors() {
        if let observer = appDidResignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            appDidResignActiveObserver = nil
        }
        if let localDragMonitor {
            NSEvent.removeMonitor(localDragMonitor)
            self.localDragMonitor = nil
        }
        if let globalDragMonitor {
            NSEvent.removeMonitor(globalDragMonitor)
            self.globalDragMonitor = nil
        }
        dragBaselineChangeCount = nil
        restoreHubFromDragYieldIfNeeded()
    }

    func relabel() {
        guard let controller else { return }
        hub?.title = controller.text("app.name"); settings?.title = controller.text("settings.title")
        hub?.setAccessibilityLabel(controller.text("app.name"))
        settings?.setAccessibilityLabel(controller.text("settings.title"))
    }
    func closeHub() {
        restoreHubFromDragYieldIfNeeded()
        hub?.close()
        if let general = controller?.currentUserSettings.general {
            syncWindowMonitors(general: general)
        }
    }
    func closeSettings() { settings?.close() }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? ShellWindow else { return }
        controller?.apply(window.kind == .hub ? .hubDidClose : .settingsDidClose)
        if window.kind == .hub, let general = controller?.currentUserSettings.general {
            syncWindowMonitors(general: general)
        }
    }
    func shutDown() {
        tearDownFocusAndDragMonitors()
        hub?.close(); settings?.close()
        hub?.contentViewController = nil; settings?.contentViewController = nil
        hub?.contentView = nil; settings?.contentView = nil
        hub = nil; settings = nil
    }
}
