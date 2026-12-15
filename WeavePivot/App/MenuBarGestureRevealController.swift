import AppKit
import Foundation

/// Pure geometry & guard inputs for deciding whether a scroll wheel event on the top system
/// menu bar blank zone should toggle 敛星's Temporary Reveal (`MB-P3-02`).
struct TopMenuBarScrollContext: Sendable, Equatable {
    let pointerLocation: CGPoint
    let screenFrame: CGRect
    let visibleFrame: CGRect
    let deltaX: CGFloat
    let deltaY: CGFloat
    let isMomentumPhase: Bool
    let islandExclusionRect: CGRect?
    let isMistEnabled: Bool
    let isAutomated: Bool
    let hasActiveOverlay: Bool

    init(
        pointerLocation: CGPoint,
        screenFrame: CGRect,
        visibleFrame: CGRect,
        deltaX: CGFloat,
        deltaY: CGFloat,
        isMomentumPhase: Bool = false,
        islandExclusionRect: CGRect? = nil,
        isMistEnabled: Bool = false,
        isAutomated: Bool = false,
        hasActiveOverlay: Bool = false
    ) {
        self.pointerLocation = pointerLocation
        self.screenFrame = screenFrame
        self.visibleFrame = visibleFrame
        self.deltaX = deltaX
        self.deltaY = deltaY
        self.isMomentumPhase = isMomentumPhase
        self.islandExclusionRect = islandExclusionRect
        self.isMistEnabled = isMistEnabled
        self.isAutomated = isAutomated
        self.hasActiveOverlay = hasActiveOverlay
    }
}

/// Pass-through `NSTrackingArea` overlay attached to 敛星's pinned `NSStatusBarButton` ONLY while
/// `hoverRevealPopoverEnabled == true` (`MB-P3-02`).
/// Obeys `HANDOFF.MD` §1.1 pitfall #3 (`clipsToBounds = true`, `bounds.intersection(visibleRect)`).
@MainActor
private final class MenuBarHoverTrackingOverlayView: NSView {
    private var trackingArea: NSTrackingArea?
    var onMouseEntered: (@MainActor () -> Void)?
    var onMouseExited: (@MainActor () -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        autoresizingMask = [.width, .height]
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        if let trackingArea {
            removeTrackingArea(trackingArea)
            self.trackingArea = nil
        }
    }

    /// Pass all mouse clicks straight through to the underlying `NSStatusBarButton`.
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
            self.trackingArea = nil
        }
        let clipped = bounds.intersection(visibleRect)
        guard !clipped.isEmpty else { return }
        let area = NSTrackingArea(
            rect: clipped,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, let trackingArea {
            removeTrackingArea(trackingArea)
            self.trackingArea = nil
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseEntered(with event: NSEvent) {
        onMouseEntered?()
    }

    override func mouseExited(with event: NSEvent) {
        onMouseExited?()
    }
}

/// Manages 敛星's opt-in low-intrusion gesture triggers (`MB-P3-02`, both default OFF):
/// 1. Hovering 敛星's pinned standalone menu bar icon for 220 ms opens the Obsidian Gold deck popover.
/// 2. Gently scrolling the wheel over the top system menu bar blank zone toggles Temporary Reveal.
///
/// Guarantees:
/// - Zero installed monitors or tracking areas when both switches are OFF.
/// - Primary `isolated deinit` removes all global/local `NSEvent` monitors (`BKD-12`).
/// - Strict anti-accidental-trigger separation from `IslandStageHost` & `WeaveWeftHost`.
@MainActor
final class MenuBarGestureRevealController {
    static let defaultHoverDwellDuration: Duration = .milliseconds(220)
    static let defaultScrollCooldown: TimeInterval = 0.45
    static let islandHorizontalSafetyMargin: CGFloat = 24
    nonisolated static let minimumScrollDelta: CGFloat = 4.0

    private let hoverDwellDuration: Duration
    private let scrollCooldown: TimeInterval
    private let installLiveMonitors: Bool
    private let isSuppressed: @MainActor () -> Bool
    private let scrollContextProvider: @MainActor (_ event: NSEvent) -> TopMenuBarScrollContext?
    private let onHoverRevealPopover: @MainActor () -> Void
    private let onScrollRevealTopBar: @MainActor () -> Void

    private(set) var hoverRevealPopoverEnabled: Bool = false
    private(set) var menuBarScrollRevealEnabled: Bool = false

    private weak var trackedButton: NSStatusBarButton?
    private var hoverOverlayView: MenuBarHoverTrackingOverlayView?
    private var hoverDwellTask: Task<Void, Never>?
    private var isPointerHovering: Bool = false

    private var globalScrollMonitor: Any?
    private var localScrollMonitor: Any?
    private var lastScrollTriggerAt: Date = .distantPast

    var hasActiveHoverOverlay: Bool {
        hoverOverlayView?.superview != nil
    }

    var hasActiveScrollMonitors: Bool {
        globalScrollMonitor != nil || localScrollMonitor != nil
    }

    init(
        hoverDwellDuration: Duration = MenuBarGestureRevealController.defaultHoverDwellDuration,
        scrollCooldown: TimeInterval = MenuBarGestureRevealController.defaultScrollCooldown,
        installLiveMonitors: Bool = true,
        isSuppressed: @escaping @MainActor () -> Bool = { false },
        scrollContextProvider: @escaping @MainActor (_ event: NSEvent) -> TopMenuBarScrollContext? = { _ in nil },
        onHoverRevealPopover: @escaping @MainActor () -> Void,
        onScrollRevealTopBar: @escaping @MainActor () -> Void
    ) {
        self.hoverDwellDuration = hoverDwellDuration
        self.scrollCooldown = scrollCooldown
        self.installLiveMonitors = installLiveMonitors
        self.isSuppressed = isSuppressed
        self.scrollContextProvider = scrollContextProvider
        self.onHoverRevealPopover = onHoverRevealPopover
        self.onScrollRevealTopBar = onScrollRevealTopBar
    }

    isolated deinit {
        hoverDwellTask?.cancel()
        hoverDwellTask = nil
        hoverOverlayView?.removeFromSuperview()
        hoverOverlayView = nil
        if let globalScrollMonitor {
            NSEvent.removeMonitor(globalScrollMonitor)
            self.globalScrollMonitor = nil
        }
        if let localScrollMonitor {
            NSEvent.removeMonitor(localScrollMonitor)
            self.localScrollMonitor = nil
        }
    }

    /// Synchronizes hover tracking & top-bar scroll monitors with the user's opt-in switches.
    func updateConfiguration(
        hoverRevealPopover: Bool,
        scrollRevealTopBar: Bool,
        targetButton: NSStatusBarButton?
    ) {
        hoverRevealPopoverEnabled = hoverRevealPopover
        menuBarScrollRevealEnabled = scrollRevealTopBar
        syncHoverOverlay(targetButton: targetButton)
        syncScrollMonitors()
    }

    /// Re-attaches or detaches the hover overlay when 敛星's pinned status item is created or removed.
    func syncTargetButton(_ targetButton: NSStatusBarButton?) {
        syncHoverOverlay(targetButton: targetButton)
    }

    /// Cancels any armed hover dwell (for example, when the user clicks the button directly).
    func cancelPendingHoverReveal() {
        isPointerHovering = false
        hoverDwellTask?.cancel()
        hoverDwellTask = nil
    }

    /// Tears down all overlays, tasks, and monitors cleanly.
    func stop() {
        hoverRevealPopoverEnabled = false
        menuBarScrollRevealEnabled = false
        cancelPendingHoverReveal()
        detachHoverOverlay()
        removeScrollMonitors()
    }

    // MARK: - Pure Anti-Accidental-Trigger Geometry Gate (`TC-MB-302`)

    static func shouldTriggerScrollReveal(_ ctx: TopMenuBarScrollContext) -> Bool {
        guard !ctx.isMistEnabled,
              !ctx.isAutomated,
              !ctx.hasActiveOverlay,
              !ctx.isMomentumPhase else {
            return false
        }

        let menuBarHeight = max(24, ctx.screenFrame.maxY - ctx.visibleFrame.maxY)
        let topBarRect = CGRect(
            x: ctx.screenFrame.minX,
            y: ctx.screenFrame.maxY - menuBarHeight,
            width: ctx.screenFrame.width,
            height: menuBarHeight
        )
        guard topBarRect.contains(ctx.pointerLocation) else {
            return false
        }

        if let islandRect = ctx.islandExclusionRect, !islandRect.isEmpty {
            let safeIslandExclusion = islandRect.insetBy(dx: -islandHorizontalSafetyMargin, dy: -8)
            if safeIslandExclusion.contains(ctx.pointerLocation) {
                return false
            }
        }

        let magnitude = max(abs(ctx.deltaY), abs(ctx.deltaX))
        return magnitude >= minimumScrollDelta
    }

    // MARK: - Testable Event Entry Points

    func handleHoverEntered() {
        guard hoverRevealPopoverEnabled, !isSuppressed() else { return }
        isPointerHovering = true
        hoverDwellTask?.cancel()
        let dwell = hoverDwellDuration
        hoverDwellTask = Task { @MainActor [weak self] in
            if dwell > .zero {
                try? await Task.sleep(for: dwell)
            }
            guard !Task.isCancelled, let self else { return }
            guard self.hoverRevealPopoverEnabled,
                  self.isPointerHovering,
                  !self.isSuppressed() else {
                return
            }
            self.hoverDwellTask = nil
            self.onHoverRevealPopover()
        }
    }

    func handleHoverExited() {
        cancelPendingHoverReveal()
    }

    @discardableResult
    func handleScrollRevealCandidate(
        _ ctx: TopMenuBarScrollContext,
        now: Date = Date()
    ) -> Bool {
        guard menuBarScrollRevealEnabled,
              Self.shouldTriggerScrollReveal(ctx),
              now.timeIntervalSince(lastScrollTriggerAt) >= scrollCooldown else {
            return false
        }
        lastScrollTriggerAt = now
        onScrollRevealTopBar()
        return true
    }

    // MARK: - Private Monitor Lifecycle

    private func syncHoverOverlay(targetButton: NSStatusBarButton?) {
        guard hoverRevealPopoverEnabled, let targetButton else {
            cancelPendingHoverReveal()
            detachHoverOverlay()
            return
        }
        if trackedButton === targetButton, hoverOverlayView?.superview === targetButton {
            return
        }
        detachHoverOverlay()
        let overlay = MenuBarHoverTrackingOverlayView(frame: targetButton.bounds)
        overlay.onMouseEntered = { [weak self] in
            self?.handleHoverEntered()
        }
        overlay.onMouseExited = { [weak self] in
            self?.handleHoverExited()
        }
        targetButton.addSubview(overlay)
        trackedButton = targetButton
        hoverOverlayView = overlay
    }

    private func detachHoverOverlay() {
        hoverOverlayView?.removeFromSuperview()
        hoverOverlayView = nil
        trackedButton = nil
    }

    private func syncScrollMonitors() {
        guard menuBarScrollRevealEnabled, installLiveMonitors else {
            removeScrollMonitors()
            return
        }
        if globalScrollMonitor == nil {
            globalScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard Self.passesFastScrollPreFilter(event) else { return }
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        self?.processLiveScrollEvent(event)
                    }
                } else {
                    Task { @MainActor [weak self] in
                        self?.processLiveScrollEvent(event)
                    }
                }
            }
        }
        if localScrollMonitor == nil {
            localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, Self.passesFastScrollPreFilter(event) else { return event }
                self.processLiveScrollEvent(event)
                return event
            }
        }
    }

    private nonisolated static func passesFastScrollPreFilter(_ event: NSEvent) -> Bool {
        guard event.momentumPhase.isEmpty else { return false }
        let rawDeltaX = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.deltaX * 10
        let rawDeltaY = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.deltaY * 10
        guard max(abs(rawDeltaY), abs(rawDeltaX)) >= minimumScrollDelta else { return false }
        guard Thread.isMainThread else { return true }
        return MainActor.assumeIsolated {
            let pointer = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) })
                ?? NSScreen.main else {
                return false
            }
            let menuBarHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
            return pointer.y >= screen.frame.maxY - menuBarHeight
        }
    }

    private func removeScrollMonitors() {
        if let globalScrollMonitor {
            NSEvent.removeMonitor(globalScrollMonitor)
            self.globalScrollMonitor = nil
        }
        if let localScrollMonitor {
            NSEvent.removeMonitor(localScrollMonitor)
            self.localScrollMonitor = nil
        }
    }

    private func processLiveScrollEvent(_ event: NSEvent) {
        guard menuBarScrollRevealEnabled,
              let ctx = scrollContextProvider(event) else {
            return
        }
        _ = handleScrollRevealCandidate(ctx)
    }
}
