import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit
import WeaveServices

/// Borderless-titlebar rounded shell window dedicated to WeavePivot's first-launch onboarding.
final class OnboardingWindow: NSWindow {
    init(frame: CGRect) {
        super.init(
            contentRect: frame,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        collectionBehavior = [.moveToActiveSpace]
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        minSize = frame.size
        maxSize = frame.size
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Manages lifecycle, keyboard navigation, shortcut recording, passive permission refresh,
/// and portal handoff for WeavePivot's 4-Act "Celadon Unboxing" onboarding window.
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private weak var controller: ApplicationController?
    let model = OnboardingModel()
    private(set) var window: OnboardingWindow?
    private var localKeyMonitor: Any?
    private var appDidBecomeActiveObserver: NSObjectProtocol?
    private var permissionProbeTask: Task<Void, Never>?
    private var hasMarkedCompletionForSession = false

    var isVisible: Bool {
        window?.isVisible == true
    }

    init(controller: ApplicationController) {
        self.controller = controller
        super.init()
    }

    isolated deinit {
        tearDownObserversAndMonitors()
        if let window {
            window.delegate = nil
            window.contentViewController = nil
            window.contentView = nil
            window.close()
        }
        window = nil
    }

    func present(isReplay: Bool) {
        guard let controller else { return }
        hasMarkedCompletionForSession = false

        let primaryScreen = NSScreen.main ?? NSScreen.screens.first
        let hasNotch = primaryScreen.map {
            $0.auxiliaryTopLeftArea != nil && $0.auxiliaryTopRightArea != nil
        } ?? false

        model.reset(
            hasPhysicalNotch: hasNotch,
            activeProfile: controller.activeWorkspaceProfile,
            launchAtLoginEnabled: controller.currentUserSettings.general.launchAtLoginEnabled,
            isReplay: isReplay
        )

        let targetFrame = OnboardingGeometry.centeredFrame(
            in: primaryScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        )

        let onboardingWindow: OnboardingWindow
        if let existing = window {
            onboardingWindow = existing
            onboardingWindow.minSize = targetFrame.size
            onboardingWindow.maxSize = targetFrame.size
            onboardingWindow.setFrame(targetFrame, display: true)
        } else {
            let created = OnboardingWindow(frame: targetFrame)
            created.delegate = self
            let hosting = NSHostingController(rootView: makeRootView(controller: controller))
            hosting.sizingOptions = []
            created.contentViewController = hosting
            created.minSize = targetFrame.size
            created.maxSize = targetFrame.size
            created.setFrame(targetFrame, display: true)
            window = created
            onboardingWindow = created
        }

        syncWindowAppearance()
        onboardingWindow.title = controller.text("onboarding.window.title")

        installKeyboardMonitor()
        installAppActiveObserver()
        refreshPermissionsAsync()

        if !controller.automated {
            if controller.islandHost.livePreviewMode != .off {
                controller.islandHost.setLivePreviewMode(.off)
            }
            NSApp?.activate()
        }
        onboardingWindow.makeKeyAndOrderFront(nil)

        // Act 1 entrance: subtle non-locking gold-rim sweep on the real Island (never locks livePreviewMode).
        if !controller.automated {
            controller.islandHost.triggerGoldRimPulse()
            controller.playOnboardingCue(.islandBloom)
        }
    }

    func syncWindowAppearance() {
        guard let controller, let window else { return }
        guard !controller.automated else { return }
        let desired = controller.currentUserSettings.appearance.themeMode.nsAppearance
        if window.appearance?.name != desired?.name {
            window.appearance = desired
        }
    }

    func dismiss(openHubAfterward: Bool) {
        guard let controller else { return }
        stopRecordingShortcut()
        markCompletedIfNeeded()
        tearDownObserversAndMonitors()
        if controller.islandHost.livePreviewMode != .off {
            controller.islandHost.setLivePreviewMode(.off)
        }

        let launchOriginRect = window?.frame
        window?.orderOut(nil)

        if openHubAfterward {
            controller.playOnboardingCue(.flowChime)
            let source: WindowLaunchSource? = launchOriginRect.map { frame in
                let portalRect = CGRect(
                    x: frame.midX - 44,
                    y: frame.midY - 22,
                    width: 88,
                    height: 44
                )
                return WindowLaunchSource(id: "onboarding.complete", cornerRadius: 21) {
                    portalRect
                }
            }
            controller.openHubAfterOnboarding(source: source)
        }
    }

    func tearDownForTermination() {
        stopRecordingShortcut()
        tearDownObserversAndMonitors()
        if let window {
            window.delegate = nil
            window.orderOut(nil)
            window.contentViewController = nil
            window.contentView = nil
        }
        window = nil
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        stopRecordingShortcut()
        markCompletedIfNeeded()
        tearDownObserversAndMonitors()
        if let controller, controller.islandHost.livePreviewMode != .off {
            controller.islandHost.setLivePreviewMode(.off)
        }
    }

    // MARK: - Root View Wiring

    private func makeRootView(controller: ApplicationController) -> OnboardingShellView {
        OnboardingShellView(
            controller: controller,
            appearanceState: controller.appearanceState,
            model: model,
            onPulseIsland: { [weak self] in
                self?.pulseIslandForAct2()
            },
            onSendWelcomeCard: { [weak self] explicitOrigin in
                self?.deliverWelcomeCard(explicitOrigin: explicitOrigin)
            },
            onSelectProfile: { [weak self] profile in
                self?.selectWorkspaceProfile(profile)
            },
            onTryWeft: { [weak self] in
                self?.tryGoldenWeft()
            },
            onStartRecordingShortcut: { [weak self] action in
                self?.startRecordingShortcut(for: action)
            },
            onStopRecordingShortcut: { [weak self] in
                self?.stopRecordingShortcut()
            },
            onRequestPermission: { [weak self] kind in
                self?.requestPermission(kind)
            },
            onToggleLaunchAtLogin: { [weak self] enabled in
                self?.toggleLaunchAtLogin(enabled)
            },
            onSkip: { [weak self] in
                self?.dismiss(openHubAfterward: false)
            },
            onComplete: { [weak self] in
                guard let self else { return }
                self.model.isCompleting = true
                self.dismiss(openHubAfterward: true)
            }
        )
    }

    // MARK: - Act Interactions

    private func pulseIslandForAct2() {
        guard let controller else { return }
        if controller.islandHost.livePreviewMode != .off {
            controller.islandHost.setLivePreviewMode(.off)
        }
        model.markIslandAwakened()
        controller.playOnboardingCue(.islandBloom)
        // Defer one runloop turn so the button's mouseUp inside OnboardingWindow finishes
        // before the real Island opens via its normal non-preview user-action path.
        Task { @MainActor [weak controller] in
            guard let controller else { return }
            if controller.islandHost.context.state == .dormant {
                controller.islandHost.toggleFromUserAction()
            } else {
                controller.islandHost.triggerGoldRimPulse()
            }
        }
    }

    private func deliverWelcomeCard(explicitOrigin: CGPoint?) {
        guard let controller, !model.isDeliveringWelcomeCard else { return }
        model.isDeliveringWelcomeCard = true
        let fallbackOrigin: CGPoint? = window.map { CGPoint(x: $0.frame.midX + 120, y: $0.frame.midY) }
        let origin = explicitOrigin ?? fallbackOrigin

        Task { @MainActor [weak self, weak controller] in
            guard let self, let controller else { return }
            await controller.deliverOnboardingWelcomeCard(fromScreenPoint: origin)
            self.model.isDeliveringWelcomeCard = false
            self.model.welcomeCardDelivered = true
        }
    }

    private func selectWorkspaceProfile(_ profile: WorkspaceProfile) {
        guard let controller else { return }
        model.selectedProfile = profile
        controller.playOnboardingCue(.jadeSettle)
        Task { @MainActor [weak controller] in
            await controller?.applyWorkspaceProfile(profile)
        }
    }

    func noteCaptureShortcutTriggered() {
        guard model.currentAct == .setStage, !model.testedCaptureShortcut else { return }
        model.testedCaptureShortcut = true
        controller?.playOnboardingCue(.jadeSettle)
    }

    private func tryGoldenWeft() {
        guard let controller else { return }
        model.testedWeftShortcut = true
        controller.playOnboardingCue(.jadeSettle)
        // Defer one MainActor turn so the button's mouseUp inside OnboardingWindow finishes
        // before Golden Weft installs its outside-click monitor and claims key focus, and summon
        // via `.showClipboard` (`openSearch: true`) so Weft stays visible while the pointer rests
        // over the Onboarding window instead of auto-collapsing after the 160 ms hover-leave grace.
        Task { @MainActor [weak controller] in
            guard let controller else { return }
            if controller.weftHost.isRevealed {
                controller.weftHost.dismiss()
            } else {
                controller.islandHost.triggerShortcut(.showClipboard)
            }
        }
    }

    private func startRecordingShortcut(for action: GlobalShortcutAction) {
        guard let controller else { return }
        model.recordingAction = action
        model.shortcutFeedbackText = nil
        controller.setShortcutRecordingSuspended(true)
    }

    private func stopRecordingShortcut() {
        guard model.recordingAction != nil else { return }
        model.recordingAction = nil
        controller?.setShortcutRecordingSuspended(false)
    }

    private func requestPermission(_ kind: OSPermissionKind) {
        guard let controller else { return }
        let sourceRect = window.map {
            CGRect(x: $0.frame.midX - 36, y: $0.frame.midY - 18, width: 72, height: 36)
        }
        let source = sourceRect.map { rect in
            WindowLaunchSource(id: "onboarding.permission", cornerRadius: 16) { rect }
        }
        controller.presentPermissionCenter(focusing: kind, openSystemSettings: true, source: source)
    }

    private func toggleLaunchAtLogin(_ enabled: Bool) {
        guard let controller else { return }
        let applied = controller.setLaunchAtLoginEnabled(enabled)
        model.launchAtLoginEnabled = applied
        controller.playOnboardingCue(.jadeSettle)
    }

    private func refreshPermissionsAsync() {
        guard let controller else { return }
        permissionProbeTask?.cancel()
        permissionProbeTask = Task { @MainActor [weak self, weak controller] in
            guard let self, let controller else { return }
            let previous = self.model.permissionSnapshot
            let snapshot = await controller.probeAllLivePermissionsAsync()
            guard !Task.isCancelled else { return }
            self.model.permissionSnapshot = snapshot
            let newlyGranted = snapshot.newlyGranted(comparedTo: previous)
            if !newlyGranted.isEmpty {
                await controller.handleLivePermissionsGranted(newlyGranted)
                controller.playOnboardingCue(.jadeSettle)
            }
        }
    }

    private func markCompletedIfNeeded() {
        guard !hasMarkedCompletionForSession else { return }
        hasMarkedCompletionForSession = true
        controller?.markOnboardingCompleted()
    }

    // MARK: - Keyboard & Activation Lifecycle

    private func installKeyboardMonitor() {
        guard localKeyMonitor == nil else { return }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKeyEvent(event)
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> NSEvent? {
        guard let window, window.isKeyWindow else { return event }

        // 1. Active shortcut recording in Act 3
        if let recordingAction = model.recordingAction {
            if event.keyCode == 53 { // Escape cancels recording
                stopRecordingShortcut()
                return nil
            }
            var mods: ShortcutModifiers = []
            if event.modifierFlags.contains(.control) { mods.insert(.control) }
            if event.modifierFlags.contains(.option) { mods.insert(.option) }
            if event.modifierFlags.contains(.shift) { mods.insert(.shift) }
            if event.modifierFlags.contains(.command) { mods.insert(.command) }
            if !mods.isEmpty {
                let combo = KeyCombination(keyCode: UInt32(event.keyCode), modifiers: mods)
                applyRecordedShortcut(combo, for: recordingAction)
            }
            return nil
        }

        // 2. Escape dismisses onboarding
        if event.keyCode == 53 {
            dismiss(openHubAfterward: false)
            return nil
        }

        // 3. Return advances act or completes onboarding
        if event.keyCode == 36 || event.keyCode == 76 {
            if model.currentAct.next != nil {
                _ = model.goNext()
                controller?.playOnboardingCue(.jadeSettle)
            } else {
                model.isCompleting = true
                dismiss(openHubAfterward: true)
            }
            return nil
        }

        return event
    }

    private func applyRecordedShortcut(_ combination: KeyCombination, for action: GlobalShortcutAction) {
        guard let controller else { return }
        defer { stopRecordingShortcut() }

        if let conflict = controller.validateShortcut(combination, forActionID: action.namespacedID) {
            model.shortcutFeedbackText = controller.text(conflict.localizationKey)
            controller.playOnboardingCue(.softFault)
            return
        }
        let status = controller.rebindShortcut(combination, for: action)
        if case .registered = status {
            model.shortcutFeedbackText = nil
            controller.playOnboardingCue(.jadeSettle)
        } else {
            model.shortcutFeedbackText = controller.text("onboarding.act3.shortcut.unavailable")
            controller.playOnboardingCue(.softFault)
        }
    }

    private func installAppActiveObserver() {
        guard appDidBecomeActiveObserver == nil else { return }
        appDidBecomeActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isVisible else { return }
                self.refreshPermissionsAsync()
            }
        }
    }

    private func tearDownObserversAndMonitors() {
        permissionProbeTask?.cancel()
        permissionProbeTask = nil
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let appDidBecomeActiveObserver {
            NotificationCenter.default.removeObserver(appDidBecomeActiveObserver)
            self.appDidBecomeActiveObserver = nil
        }
    }
}
