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
@Observable
final class ShellWindowVisibilityState {
    var isVisible: Bool = false
}

/// Per-window latched theme snapshot read by `ShellHubView` and `ShellSettingsView`.
/// Keeps hidden windows frozen during an active theme wavefront in another window, then syncs
/// quietly during idle so subsequent window opens incur zero Frame-0 SwiftUI `body` invalidation.
@MainActor
@Observable
final class ShellWindowThemeLatch {
    private(set) var snapshot: ShellWindowThemeSnapshot?

    func syncIfChanged(_ next: ShellWindowThemeSnapshot) {
        if snapshot != next {
            snapshot = next
        }
    }
}

@MainActor
final class ShellWindow: NSWindow {
    enum Kind: Equatable { case hub, settings }
    let kind: Kind
    let visibilityState = ShellWindowVisibilityState()
    let themeLatch = ShellWindowThemeLatch()
    init(kind: Kind, frame: CGRect) {
        self.kind = kind
        super.init(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        backgroundColor = .clear
    }
    override func orderFront(_ sender: Any?) {
        if !visibilityState.isVisible { visibilityState.isVisible = true }
        super.orderFront(sender)
    }
    override func orderFrontRegardless() {
        if !visibilityState.isVisible { visibilityState.isVisible = true }
        super.orderFrontRegardless()
    }
    override func makeKeyAndOrderFront(_ sender: Any?) {
        if !visibilityState.isVisible { visibilityState.isVisible = true }
        super.makeKeyAndOrderFront(sender)
    }
    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        if visibilityState.isVisible { visibilityState.isVisible = false }
    }
    override func close() {
        super.close()
        if visibilityState.isVisible { visibilityState.isVisible = false }
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            if kind == .hub,
               QLPreviewPanel.sharedPreviewPanelExists(),
               let previewPanel = QLPreviewPanel.shared(),
               previewPanel.isVisible {
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    previewPanel.orderOut(nil)
                } else {
                    previewPanel.close()
                }
                return
            }
            performClose(nil)
        } else {
            super.keyDown(with: event)
        }
    }

    /// Bypasses AppKit's synchronous 100 ms red-button highlight spin-loop inside `NSWindow.performClose:`
    /// so `⌘W`, `Esc`, and programmatic closes dispatch `windowShouldClose` -> GPU portal close immediately.
    override func performClose(_ sender: Any?) {
        guard attachedSheet == nil else {
            super.performClose(sender)
            return
        }
        guard styleMask.contains(.closable) else {
            NSSound.beep()
            return
        }
        if delegate?.windowShouldClose?(self) ?? true {
            close()
        }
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

struct ExternalAppCandidate: Equatable, Sendable {
    let pid: pid_t
    let isRegularActivationPolicy: Bool
    let isTerminated: Bool
    let isHidden: Bool
}

struct ForegroundWindowSnapshot: Equatable, Sendable {
    let isVisible: Bool
    let isMiniaturized: Bool
    let isNonActivatingPanel: Bool
    let canBecomeKey: Bool
    let isExcludedFromWindowsMenu: Bool
    let isStatusBarWindow: Bool
    let isInteractiveOwnedWindow: Bool
    let isModalOrSheet: Bool
}

enum ForegroundActivationYieldPolicy {
    static func isForegroundInteractiveWindow(_ snapshot: ForegroundWindowSnapshot) -> Bool {
        guard snapshot.isVisible, !snapshot.isMiniaturized else { return false }
        if snapshot.isInteractiveOwnedWindow || snapshot.isModalOrSheet { return true }
        if snapshot.isNonActivatingPanel || snapshot.isStatusBarWindow || snapshot.isExcludedFromWindowsMenu {
            return false
        }
        return snapshot.canBecomeKey
    }

    static func resolveYieldTargetPID(
        selfPID: pid_t,
        lastExternal: ExternalAppCandidate?,
        frontmostOnScreenWindowPIDs: [pid_t],
        runningAppsByPID: [pid_t: ExternalAppCandidate],
        finderPID: pid_t?
    ) -> pid_t? {
        if let lastExternal,
           lastExternal.pid != selfPID,
           lastExternal.isRegularActivationPolicy,
           !lastExternal.isTerminated,
           !lastExternal.isHidden {
            return lastExternal.pid
        }
        for pid in frontmostOnScreenWindowPIDs where pid != selfPID {
            if let app = runningAppsByPID[pid],
               app.isRegularActivationPolicy,
               !app.isTerminated,
               !app.isHidden {
                return pid
            }
        }
        if let finderPID,
           finderPID != selfPID,
           let finder = runningAppsByPID[finderPID],
           finder.isRegularActivationPolicy,
           !finder.isTerminated {
            return finderPID
        }
        return nil
    }
}

@MainActor
private final class QuitConfirmHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

@MainActor
private final class QuitConfirmPanel: JadeUtilityPanel {
    var onCancel: (@MainActor () -> Void)?

    override init(title: String, size: CGSize, minimumSize: CGSize? = nil) {
        super.init(title: title, size: size, minimumSize: minimumSize)
        level = .modalPanel
        hidesOnDeactivate = false
        worksWhenModal = true
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func performClose(_ sender: Any?) {
        onCancel?()
    }
}

@MainActor
final class ShellWindowController: NSObject, NSWindowDelegate {
    private weak var controller: ApplicationController?
    private(set) var hub: ShellWindow?
    private(set) var settings: ShellWindow?
    private var quitConfirmPanel: QuitConfirmPanel?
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
        controller.appearanceState.onThemeChanged = { [weak self] in
            self?.syncVisibleWindowThemes()
        }
    }

    /// Syncs latched theme snapshots for currently visible Shell windows immediately (so visible
    /// theme wavefronts apply on Frame 0), while keeping hidden windows frozen until idle.
    func syncVisibleWindowThemes() {
        guard let controller else { return }
        let snapshot = controller.appearanceState.themeSnapshot
        for window in [hub, settings].compactMap({ $0 }) where window.visibilityState.isVisible {
            window.themeLatch.syncIfChanged(snapshot)
        }
    }

    /// Quietly catches up all Shell windows (including hidden ones) after active transitions settle
    /// so the next Hub/Settings open incurs zero Frame-0 SwiftUI root `body` invalidation.
    func syncAllWindowThemes() {
        guard let controller else { return }
        let snapshot = controller.appearanceState.themeSnapshot
        for window in [hub, settings].compactMap({ $0 }) {
            window.themeLatch.syncIfChanged(snapshot)
        }
    }

    isolated deinit {
        tearDownFocusAndDragMonitors()
        if let quitConfirmPanel {
            quitConfirmPanel.onCancel = nil
            quitConfirmPanel.contentView = nil
            quitConfirmPanel.orderOut(nil)
            self.quitConfirmPanel = nil
        }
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

    private static func rectsApproximatelyEqual(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 0.5) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) <= tolerance
            && abs(lhs.origin.y - rhs.origin.y) <= tolerance
            && abs(lhs.size.width - rhs.size.width) <= tolerance
            && abs(lhs.size.height - rhs.size.height) <= tolerance
    }

    private func makeHubWindow(targetFrame: CGRect, controller: ApplicationController) -> ShellWindow {
        let window = ShellWindow(kind: .hub, frame: targetFrame)
        window.themeLatch.syncIfChanged(controller.appearanceState.themeSnapshot)
        window.animationBehavior = .none
        window.minSize = NSSize(
            width: min(JadeLayout.windowMinWidth, targetFrame.width),
            height: min(JadeLayout.windowMinHeight, targetFrame.height)
        )
        if let contentViewControllerFactory {
            window.contentViewController = contentViewControllerFactory(.hub)
        } else {
            window.contentViewController = JadePortalHostingContainerController(
                rootView: ShellHubView(controller: controller, chromeWindow: window)
            )
        }
        window.applyJadeTitlebar(toolbarIdentifier: "WeavePivotHubTitlebar")
        window.setFrame(targetFrame, display: false)
        if !controller.automated {
            window.appearance = controller.currentUserSettings.appearance.themeMode.nsAppearance
        }
        window.initialFirstResponder = nil
        window.delegate = self
        window.ignoresMouseEvents = controller.automated
        return window
    }

    private func makeSettingsWindow(targetFrame: CGRect, controller: ApplicationController) -> ShellWindow {
        let window = ShellWindow(kind: .settings, frame: targetFrame)
        window.themeLatch.syncIfChanged(controller.appearanceState.themeSnapshot)
        window.animationBehavior = .none
        window.contentMinSize = NSSize(width: min(820, targetFrame.width), height: min(540, targetFrame.height))
        if let contentViewControllerFactory {
            window.contentViewController = contentViewControllerFactory(.settings)
        } else {
            window.contentViewController = JadePortalHostingContainerController(
                rootView: ShellSettingsView(controller: controller, standaloneWindow: true, chromeWindow: window)
            )
        }
        window.applyJadeTitlebar(toolbarIdentifier: "WeavePivotSettingsTitlebar")
        window.setFrame(targetFrame, display: false)
        if !controller.automated {
            window.appearance = controller.currentUserSettings.appearance.themeMode.nsAppearance
        }
        window.initialFirstResponder = nil
        window.delegate = self
        window.ignoresMouseEvents = controller.automated
        return window
    }

    /// Performs a single zero-alpha, non-activating off-screen display commit during post-launch idle
    /// so WindowServer allocates the backing store and compiles Metal / Liquid Glass pipelines before
    /// the user's first Hub or Settings open instead of stalling Frame 0.
    private func primeHiddenWindowBackingStore(_ window: ShellWindow) {
        window.layoutIfNeeded()
        guard !NSScreen.screens.isEmpty else { return }
        let previousAlpha = window.alphaValue
        let previousIgnoresMouse = window.ignoresMouseEvents
        let previousShadow = window.hasShadow
        window.alphaValue = 0.0
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.orderBack(nil)
        window.displayIfNeeded()
        window.orderOut(nil)
        window.alphaValue = previousAlpha
        window.ignoresMouseEvents = previousIgnoresMouse
        window.hasShadow = previousShadow
    }

    /// Lazily builds, lays out, and primes the hidden Hub window once after launch so the very first
    /// user open incurs 0 ms SwiftUI construction + GPU backing-store stall and starts at 120 Hz on Frame 0.
    func prewarmHubIfNeeded() {
        guard let controller,
              !controller.suppressesMotion,
              hub == nil,
              contentViewControllerFactory == nil else { return }
        let general = controller.currentUserSettings.general
        let targetFrame = hubFrame(for: general.hubTargetScreen)
        let window = makeHubWindow(targetFrame: targetFrame, controller: controller)
        hub = window
        applyGeneralWindowPreferences(general, syncMonitors: false)
        relabel()
        primeHiddenWindowBackingStore(window)
        controller.windowPortalCoordinator.preparkHiddenWindow(window)
    }

    /// Lazily builds, lays out, and primes the hidden Settings window during post-launch idle settle so
    /// the very first `⌘,` / Settings open animates at 120 Hz on Frame 0 without a cold-build stall.
    func prewarmSettingsIfNeeded() {
        guard let controller,
              !controller.suppressesMotion,
              settings == nil,
              contentViewControllerFactory == nil else { return }
        let targetPolicy = controller.currentUserSettings.general.hubTargetScreen
        let settingsFrame = frame(width: 1120, height: 700, on: targetVisibleArea(for: targetPolicy))
        let window = makeSettingsWindow(targetFrame: settingsFrame, controller: controller)
        settings = window
        relabel()
        primeHiddenWindowBackingStore(window)
        controller.windowPortalCoordinator.preparkHiddenWindow(window)
    }

    func showHub(activate: Bool, source: WindowLaunchSource? = nil) {
        guard let controller else { return }
        controller.cancelPendingForegroundYield()
        let general = controller.currentUserSettings.general
        let targetFrame = hubFrame(for: general.hubTargetScreen)
        let wasIdleVisible = hub.map {
            $0.isVisible && !controller.windowPortalCoordinator.isFlightActive(for: $0)
        } ?? false
        if hub == nil {
            hub = makeHubWindow(targetFrame: targetFrame, controller: controller)
        } else if let existing = hub, !existing.isVisible,
                  !controller.windowPortalCoordinator.isFlightActive(for: existing) {
            repositionHiddenWindow(existing, policy: general.hubTargetScreen)
        }
        applyGeneralWindowPreferences(general, syncMonitors: wasIdleVisible)
        restoreHubFromDragYieldIfNeeded()
        relabel()
        if let hubWindow = hub {
            hubWindow.themeLatch.syncIfChanged(controller.appearanceState.themeSnapshot)
            if !controller.automated {
                let desiredNSAppearance = controller.currentUserSettings.appearance.themeMode.nsAppearance
                if hubWindow.appearance?.name != desiredNSAppearance?.name {
                    hubWindow.appearance = desiredNSAppearance
                }
            }
            if wasIdleVisible {
                show(hubWindow, activate: activate)
                syncWindowMonitors(general: general)
            } else {
                let launchSource = source ?? controller.makeIslandLaunchSource()
                let reduceMotion = controller.suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                controller.windowPortalCoordinator.present(
                    window: hubWindow,
                    source: launchSource,
                    activate: activate,
                    rhythm: controller.currentUserSettings.appearance.motionRhythm,
                    reduceMotion: reduceMotion
                ) { [weak self, weak hubWindow] in
                    guard let self, hubWindow != nil else { return }
                    if let currentGeneral = self.controller?.currentUserSettings.general {
                        self.syncWindowMonitors(general: currentGeneral)
                    }
                }
            }
        }
        if activate, let hubWindow = hub, hubWindow.firstResponder !== hubWindow {
            hubWindow.makeFirstResponder(nil)
        }
    }

    func showSettings(activate: Bool, source: WindowLaunchSource? = nil) {
        guard let controller else { return }
        controller.cancelPendingForegroundYield()
        let wasIdleVisible = settings.map {
            $0.isVisible && !controller.windowPortalCoordinator.isFlightActive(for: $0)
        } ?? false
        let targetPolicy = controller.currentUserSettings.general.hubTargetScreen
        if settings == nil {
            let settingsFrame = frame(width: 1120, height: 700, on: targetVisibleArea(for: targetPolicy))
            settings = makeSettingsWindow(targetFrame: settingsFrame, controller: controller)
        } else if let existing = settings, !existing.isVisible,
                  !controller.windowPortalCoordinator.isFlightActive(for: existing) {
            repositionHiddenWindow(existing, policy: targetPolicy)
        }
        relabel()
        if let settingsWindow = settings {
            settingsWindow.themeLatch.syncIfChanged(controller.appearanceState.themeSnapshot)
            if !controller.automated {
                let desiredNSAppearance = controller.currentUserSettings.appearance.themeMode.nsAppearance
                if settingsWindow.appearance?.name != desiredNSAppearance?.name {
                    settingsWindow.appearance = desiredNSAppearance
                }
            }
            if wasIdleVisible {
                show(settingsWindow, activate: activate)
            } else {
                let launchSource = source ?? controller.makeHubSettingsLaunchSource()
                let reduceMotion = controller.suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                controller.windowPortalCoordinator.present(
                    window: settingsWindow,
                    source: launchSource,
                    activate: activate,
                    rhythm: controller.currentUserSettings.appearance.motionRhythm,
                    reduceMotion: reduceMotion
                )
            }
        }
    }

    func applyGeneralWindowPreferences(_ general: GeneralPreferences, syncMonitors: Bool = true) {
        if let hub {
            let desiredBehavior: NSWindow.CollectionBehavior = switch general.hubSpacesBehavior {
            case .moveToActiveSpace:
                [.moveToActiveSpace]
            case .stayOnAssignedSpace:
                []
            }
            if hub.collectionBehavior != desiredBehavior {
                hub.collectionBehavior = desiredBehavior
            }
        }
        if syncMonitors {
            syncWindowMonitors(general: general)
        }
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

    private func repositionHiddenWindow(_ window: NSWindow, policy: HubWindowTargetScreen) {
        guard let area = targetVisibleArea(for: policy) else { return }
        let preservedSize = CGSize(
            width: min(window.frame.size.width, area.width),
            height: min(window.frame.size.height, area.height)
        )
        let repositioned = CGRect(
            x: area.midX - preservedSize.width / 2,
            y: area.midY - preservedSize.height / 2,
            width: preservedSize.width,
            height: preservedSize.height
        )
        if !Self.rectsApproximatelyEqual(window.frame, repositioned) {
            window.setFrame(repositioned, display: false)
        }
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
                    Task { @MainActor [weak self] in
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
        if let hub {
            let hubTitle = controller.text("app.name")
            if hub.title != hubTitle { hub.title = hubTitle }
            if hub.accessibilityLabel() != hubTitle { hub.setAccessibilityLabel(hubTitle) }
        }
        if let settings {
            let settingsTitle = controller.text("settings.title").replacingOccurrences(of: "…", with: "")
            if settings.title != settingsTitle { settings.title = settingsTitle }
            if settings.accessibilityLabel() != settingsTitle { settings.setAccessibilityLabel(settingsTitle) }
        }
    }
    func closeHub(immediate: Bool = false) {
        restoreHubFromDragYieldIfNeeded()
        if let hub {
            if immediate || (controller?.automated ?? true) {
                controller?.windowPortalCoordinator.cancelImmediate(for: hub, approveFinalClose: true)
                hub.close()
            } else if hub.isVisible || (controller?.windowPortalCoordinator.isFlightActive(for: hub) ?? false) {
                hub.performClose(nil)
            } else {
                hub.close()
            }
        }
        // Only sync monitors synchronously here when the window already closed (immediate/automated);
        // animated portal closes tear down monitors cleanly in `windowWillClose` after landing.
        if hub?.isVisible != true, let general = controller?.currentUserSettings.general {
            syncWindowMonitors(general: general)
        }
    }

    func closeSettings(immediate: Bool = false) {
        guard let settings else { return }
        if immediate || (controller?.automated ?? true) {
            controller?.windowPortalCoordinator.cancelImmediate(for: settings, approveFinalClose: true)
            settings.close()
        } else if settings.isVisible || (controller?.windowPortalCoordinator.isFlightActive(for: settings) ?? false) {
            settings.performClose(nil)
        } else {
            settings.close()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let controller, let shellWindow = sender as? ShellWindow else { return true }
        let reduceMotion = controller.suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        return controller.windowPortalCoordinator.interceptClose(
            window: shellWindow,
            rhythm: controller.currentUserSettings.appearance.motionRhythm,
            reduceMotion: reduceMotion
        ) { [weak shellWindow] in
            shellWindow?.close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? ShellWindow else { return }
        controller?.windowPortalCoordinator.cancelImmediate(for: window)
        window.alphaValue = 1.0
        window.ignoresMouseEvents = controller?.automated ?? false
        controller?.apply(window.kind == .hub ? .hubDidClose : .settingsDidClose)
        if window.kind == .hub, let general = controller?.currentUserSettings.general {
            syncWindowMonitors(general: general)
        }
        controller?.scheduleForegroundYieldIfNoInteractiveWindowsRemain(excluding: window)
    }

    var activeQuitConfirmationPanel: NSPanel? {
        quitConfirmPanel
    }

    func presentQuitConfirmation(
        onConfirm: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        guard let controller else {
            onConfirm()
            return
        }
        controller.cancelPendingForegroundYield()
        if let existing = quitConfirmPanel, existing.isVisible {
            if !controller.automated {
                NSApp?.activate()
                existing.orderFrontRegardless()
                existing.makeKeyAndOrderFront(nil)
            } else {
                existing.orderFrontRegardless()
            }
            return
        }
        dismissQuitConfirmation()

        let appearanceState = controller.appearanceState
        let accent = appearanceState.accentMaterial
        let appearance = appearanceState.appearancePreferences
        let resolvedScheme = appearanceState.resolvedColorScheme
        let title = controller.text("settings.general.quitConfirm.title")

        let panel = QuitConfirmPanel(title: title, size: CGSize(width: 400, height: 210))
        panel.appearance = NSAppearance(named: resolvedScheme == .dark ? .darkAqua : .aqua)

        var resolved = false
        let finish: @MainActor (Bool) -> Void = { [weak self] confirmed in
            guard !resolved else { return }
            resolved = true
            self?.dismissQuitConfirmation()
            if confirmed {
                onConfirm()
            } else {
                onCancel()
            }
        }
        panel.onCancel = { finish(false) }

        let dialog = JadeAlertDialog(
            tone: .warning,
            title: title,
            message: controller.text("settings.general.quitConfirm.message"),
            confirmTitle: controller.text("settings.general.quitConfirm.confirm"),
            cancelTitle: controller.text("component.action.cancel"),
            destructive: true,
            onCancel: { finish(false) },
            onConfirm: { finish(true) }
        )
        .jadeSurface(.shell, radius: 21)
        .foregroundStyle(JadePalette.ink)
        .tint(accent.resolvedSpec(for: resolvedScheme).body)
        .environment(\.jadeAccentMaterial, accent)
        .environment(\.jadeAppearance, appearance)
        .environment(\.jadeTypography, JadeTypographyScale(preferences: appearance))
        .environment(\.jadeLanguage, appearanceState.language)
        .environment(\.colorScheme, resolvedScheme)

        let hosting: NSView = controller.automated
            ? QuitConfirmHostingView(rootView: dialog.environment(\.accessibilityEnabled, true))
            : QuitConfirmHostingView(rootView: dialog)
        let fitting = hosting.fittingSize
        let size = CGSize(
            width: max(360, ceil(fitting.width)),
            height: max(168, ceil(fitting.height))
        )
        let area = targetVisibleArea(for: controller.currentUserSettings.general.hubTargetScreen)
            ?? NSScreen.main?.visibleFrame
        if let area {
            panel.setFrame(
                CGRect(
                    x: area.midX - size.width / 2,
                    y: area.midY - size.height / 2,
                    width: size.width,
                    height: size.height
                ),
                display: false
            )
        }
        hosting.frame = CGRect(origin: .zero, size: size)
        panel.contentView = hosting
        quitConfirmPanel = panel
        if !controller.automated {
            NSApp?.activate()
            panel.orderFrontRegardless()
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    func bringQuitConfirmationToFrontIfPresent() -> Bool {
        guard let existing = quitConfirmPanel else { return false }
        controller?.cancelPendingForegroundYield()
        if controller?.automated == true {
            existing.orderFrontRegardless()
        } else {
            NSApp?.activate()
            existing.orderFrontRegardless()
            existing.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func dismissQuitConfirmation() {
        guard let panel = quitConfirmPanel else { return }
        quitConfirmPanel = nil
        panel.onCancel = nil
        panel.orderOut(nil)
        panel.contentView = nil
        controller?.scheduleForegroundYieldIfNoInteractiveWindowsRemain(excluding: panel)
    }

    func shutDown() {
        dismissQuitConfirmation()
        tearDownFocusAndDragMonitors()
        controller?.windowPortalCoordinator.cancelAllImmediately()
        if let hub {
            controller?.windowPortalCoordinator.cancelImmediate(for: hub, approveFinalClose: true)
            hub.close()
        }
        if let settings {
            controller?.windowPortalCoordinator.cancelImmediate(for: settings, approveFinalClose: true)
            settings.close()
        }
        hub?.contentViewController = nil; settings?.contentViewController = nil
        hub?.contentView = nil; settings?.contentView = nil
        hub = nil; settings = nil
    }
}
