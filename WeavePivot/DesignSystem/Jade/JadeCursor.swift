import AppKit
import SwiftUI

// MARK: - Semantic Cursor Affordances (`JadeCursorStyle`)

/// Unified semantic pointer vocabulary across WeavePivot (Weave Island, Golden Weft, and all Jade surfaces).
///
/// macOS-native KISS policy (Apple HIG):
/// - Standard buttons, rows, tabs, pills, menus, and idle draggable cards keep the system default arrow
///   (`.automatic`) so AppKit and SwiftUI never fight over `.pointingHand` / `.openHand`.
/// - Only genuine semantic affordance changes activate custom cursors:
///   - `.text`: editable text input area (`NSCursor.iBeam` / `.horizontalText`).
///   - `.resizeHorizontal` / `.resizeVertical`: split / timeline / edge resize handle.
///   - `.grabbing`: active drag / scrub in progress (`NSCursor.closedHand` / `.grabActive`).
/// - `.pointer` and `.grab` remain part of the enum for source compatibility and pure resolver testing,
///   and normalize to `.automatic` via `nativeEffectiveStyle` in `View.jadeCursor(_:isActive:)`.
public enum JadeCursorStyle: String, Sendable, Equatable, Hashable, CaseIterable {
    case automatic
    case pointer
    case grab
    case grabbing
    case text
    case resizeHorizontal
    case resizeVertical

    /// Normalizes cursor styles to WeavePivot's macOS-native HIG policy:
    /// buttons (`.pointer`) and idle draggable surfaces (`.grab`) remain `.automatic` (system arrow);
    /// text entry, resize dividers, and active dragging preserve their distinct semantic cursors.
    public var nativeEffectiveStyle: JadeCursorStyle {
        switch self {
        case .automatic, .pointer, .grab:
            .automatic
        case .grabbing, .text, .resizeHorizontal, .resizeVertical:
            self
        }
    }

    /// Resolution priority when nested views overlap inside `.nonactivatingPanel` hosts.
    /// Active drag (`.grabbing`) wins over everything; inner clickable buttons (`.pointer`) beat
    /// enclosing search wells (`.text`) and draggable cards (`.grab`), which beat passive surfaces.
    public var resolutionPriority: Int {
        switch self {
        case .automatic: 0
        case .grab: 20
        case .text: 30
        case .pointer: 40
        case .resizeHorizontal, .resizeVertical: 60
        case .grabbing: 100
        }
    }

    public var pointerStyle: PointerStyle {
        switch self {
        case .automatic: .default
        case .pointer: .link
        case .grab: .grabIdle
        case .grabbing: .grabActive
        case .text: .horizontalText
        case .resizeHorizontal: .columnResize
        case .resizeVertical: .rowResize
        }
    }

    @MainActor
    public var nsCursor: NSCursor {
        switch self {
        case .automatic: .arrow
        case .pointer: .pointingHand
        case .grab: .openHand
        case .grabbing: .closedHand
        case .text: .iBeam
        case .resizeHorizontal: .resizeLeftRight
        case .resizeVertical: .resizeUpDown
        }
    }
}

// MARK: - Deterministic Priority Stack (Pure Logic, Unit-Testable)

/// Pure priority stack resolving the active cursor when multiple tracking areas overlap
/// (for example, a clickable close/pin button nested inside a draggable Golden Weft card).
public struct JadeCursorStackResolver: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public let token: UUID
        public let style: JadeCursorStyle
        public let order: UInt64

        public init(token: UUID, style: JadeCursorStyle, order: UInt64) {
            self.token = token
            self.style = style
            self.order = order
        }
    }

    private var entries: [Entry] = []
    private var nextOrder: UInt64 = 1

    public init() {}

    public var isEmpty: Bool { entries.isEmpty }

    public var resolvedStyle: JadeCursorStyle {
        guard let top = entries.max(by: { lhs, rhs in
            if lhs.style.resolutionPriority != rhs.style.resolutionPriority {
                return lhs.style.resolutionPriority < rhs.style.resolutionPriority
            }
            return lhs.order < rhs.order
        }) else {
            return .automatic
        }
        return top.style
    }

    @discardableResult
    public mutating func upsert(token: UUID, style: JadeCursorStyle) -> JadeCursorStyle {
        if style == .automatic {
            return remove(token: token)
        }
        let order = nextOrder
        nextOrder &+= 1
        if let index = entries.firstIndex(where: { $0.token == token }) {
            let existingOrder = entries[index].order
            entries[index] = Entry(token: token, style: style, order: existingOrder)
        } else {
            entries.append(Entry(token: token, style: style, order: order))
        }
        return resolvedStyle
    }

    @discardableResult
    public mutating func remove(token: UUID) -> JadeCursorStyle {
        entries.removeAll { $0.token == token }
        return resolvedStyle
    }

    public mutating func removeAll() {
        entries.removeAll()
    }
}

// MARK: - Deterministic Geometry Hit Resolver (Pure Logic, Unit-Testable)

/// Geometry-aware cursor candidate evaluated at a live pointer coordinate inside a `.nonactivatingPanel`.
public struct JadeCursorCandidate: Sendable, Equatable {
    public let token: UUID
    public let style: JadeCursorStyle
    public let hierarchyDepth: Int
    public let area: CGFloat
    public let order: UInt64

    public init(
        token: UUID,
        style: JadeCursorStyle,
        hierarchyDepth: Int,
        area: CGFloat,
        order: UInt64
    ) {
        self.token = token
        self.style = style
        self.hierarchyDepth = hierarchyDepth
        self.area = area
        self.order = order
    }
}

/// Pure tie-breaker resolving overlapping live cursor regions at the current pointer location:
/// 1. Higher semantic `resolutionPriority` (`.grabbing` > `.resize*` > `.pointer` > `.text` > `.grab`)
/// 2. Deeper `NSView` hierarchy nesting (`hierarchyDepth`)
/// 3. Smaller visible bounding area (inner control beats enclosing container in flat `ZStack`s)
/// 4. Newer registration order (`order`)
public enum JadeCursorHitResolver {
    public static func resolve(_ candidates: [JadeCursorCandidate]) -> JadeCursorStyle? {
        let actionable = candidates.filter { $0.style != .automatic }
        guard let winner = actionable.max(by: { lhs, rhs in
            if lhs.style.resolutionPriority != rhs.style.resolutionPriority {
                return lhs.style.resolutionPriority < rhs.style.resolutionPriority
            }
            if lhs.hierarchyDepth != rhs.hierarchyDepth {
                return lhs.hierarchyDepth < rhs.hierarchyDepth
            }
            if abs(lhs.area - rhs.area) > 0.5 {
                return lhs.area > rhs.area
            }
            return lhs.order < rhs.order
        }) else {
            return nil
        }
        return winner.style
    }
}

// MARK: - Environment Flag for Non-Activating Panel Cursors

private struct JadeCursorActiveAlwaysKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set to `true` on `.nonactivatingPanel` roots (`JadeMenu`, `JadePopover`, `ClipboardQuickMenuHost`,
    /// Weave Island, Golden Weft, JadePin) so `.jadeCursor(...)` routes exclusively through the single
    /// window-level `JadeActiveCursorCoordinator` instead of `.pointerStyle(...)` (avoiding both
    /// non-key suppression and dual-engine cursor fighting).
    public var jadeCursorActiveAlways: Bool {
        get { self[JadeCursorActiveAlwaysKey.self] }
        set { self[JadeCursorActiveAlwaysKey.self] = newValue }
    }
}

// MARK: - Non-Activating Panel Active-Always Cursor Coordinator

/// Single-source-of-truth cursor coordinator for `.nonactivatingPanel` surfaces (Weave Island,
/// Golden Weft, JadeMenu, JadePopover, ClipboardQuickMenu, CaptureQuickAccess, JadePin).
///
/// Architecture (first-principles):
/// - Zero per-control `NSTrackingArea`s: each `.jadeCursor` control inside a non-activating panel only
///   registers a lightweight geometry region (`weak NSView`).
/// - One shared `JadePanelCursorMonitor` (`NSResponder`) per tracked panel installs ONE window-level
///   `[.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect]` tracking area
///   on `window.contentView`, plus KVO on `ignoresMouseEvents` / `alphaValue` and occlusion/close observers.
/// - Every pointer move, `cursorUpdate`, panel visibility flip, or warm-tab switch resolves the exact
///   cursor deterministically from live view geometry (`visibleRect`, `warmTabActivity`, `hitTest`) —
///   eliminating missed `mouseExited` zombie tokens, rogue `super.cursorUpdate` arrow resets, and
///   tracking-area churn during animations.
@MainActor
public final class JadeActiveCursorCoordinator {
    public static let shared = JadeActiveCursorCoordinator()

    private struct RegionEntry {
        let token: UUID
        weak var view: NSView?
        weak var window: NSWindow?
        var style: JadeCursorStyle
        var warmTabActivity: JadeWarmTabSlotActivity?
        let order: UInt64
    }

    private var regions: [UUID: RegionEntry] = [:]
    private var monitors: [ObjectIdentifier: JadePanelCursorMonitor] = [:]
    private var dragOverrides = JadeCursorStackResolver()
    private var nextOrder: UInt64 = 1
    private var hasOwnedPanelCursor = false
    private var lastAppliedStyle: JadeCursorStyle = .automatic
    private var pendingCoalescedRefresh = false

    private init() {}

    // MARK: - Region Registration (Zero Tracking Areas per Control)

    public func registerRegion(
        token: UUID,
        view: NSView,
        style: JadeCursorStyle,
        warmTabActivity: JadeWarmTabSlotActivity? = nil
    ) {
        let effectiveStyle = style.nativeEffectiveStyle
        guard effectiveStyle != .automatic, let window = view.window else {
            unregisterRegion(token: token)
            return
        }

        let previous = regions[token]
        let order = previous?.order ?? {
            let assigned = nextOrder
            nextOrder &+= 1
            return assigned
        }()
        let previousWindow = previous?.window
        let styleChanged = previous?.style != effectiveStyle

        regions[token] = RegionEntry(
            token: token,
            view: view,
            window: window,
            style: effectiveStyle,
            warmTabActivity: warmTabActivity,
            order: order
        )

        ensureMonitor(for: window)
        if let previousWindow, previousWindow !== window {
            pruneMonitorIfUnused(for: previousWindow)
        }

        if effectiveStyle == .grabbing && warmTabActivity.isActive && view.jadeIsEffectivelyVisibleInHierarchy {
            setDragOverride(token: token, style: .grabbing)
            return
        } else if previous?.style == .grabbing {
            clearDragOverride(token: token)
            return
        }

        if styleChanged && window.isVisible && !window.ignoresMouseEvents && window.frame.contains(NSEvent.mouseLocation) {
            refreshForCurrentPointer()
        } else {
            schedulePointerRefreshIfInside(window)
        }
    }

    public func unregisterRegion(token: UUID) {
        let removed = regions.removeValue(forKey: token)
        let hadDragOverride = !dragOverrides.isEmpty
        if hadDragOverride {
            dragOverrides.remove(token: token)
        }
        guard let removed else {
            if hadDragOverride {
                refreshForCurrentPointer()
            }
            return
        }

        if let oldWindow = removed.window {
            pruneMonitorIfUnused(for: oldWindow)
            if hadDragOverride || hasOwnedPanelCursor && !oldWindow.isVisible {
                refreshForCurrentPointer()
            } else if oldWindow.isVisible && oldWindow.frame.contains(NSEvent.mouseLocation) {
                schedulePointerRefreshIfInside(oldWindow)
            } else if hasOwnedPanelCursor {
                refreshForCurrentPointer()
            }
        } else if hasOwnedPanelCursor || hadDragOverride {
            refreshForCurrentPointer()
        }
    }

    // MARK: - Active Drag Overrides (Survive Leaving Originating Panel)

    public func setDragOverride(token: UUID, style: JadeCursorStyle) {
        let effectiveStyle = style.nativeEffectiveStyle
        if effectiveStyle == .automatic {
            clearDragOverride(token: token)
            return
        }
        let resolved = dragOverrides.upsert(token: token, style: effectiveStyle)
        apply(resolved: resolved, forceApply: true)
    }

    public func clearDragOverride(token: UUID) {
        guard !dragOverrides.isEmpty else { return }
        dragOverrides.remove(token: token)
        refreshForCurrentPointer()
    }

    // MARK: - Legacy Compatibility Shims

    public func set(token: UUID, style: JadeCursorStyle) {
        setDragOverride(token: token, style: style)
    }

    public func clear(token: UUID) {
        clearDragOverride(token: token)
    }

    public func reapplyIfActive() {
        refreshForCurrentPointer(forceApply: true)
    }

    // MARK: - Pointer Resolution & Application

    /// Immediately resolves and applies the live cursor for `NSEvent.mouseLocation` across all
    /// tracked `.nonactivatingPanel` windows. Call after panel visibility/tab/dismiss changes.
    public func refreshForCurrentPointer(forceApply: Bool = false) {
        pendingCoalescedRefresh = false
        resolveAndApply(
            atScreenPoint: NSEvent.mouseLocation,
            preferredWindow: nil,
            forceApply: forceApply
        )
    }

    /// Fast-path refresh for containers (such as `JadeWarmTabDeckView`) that may live inside either
    /// a regular key `NSWindow` (Hub / Settings) or a tracked `.nonactivatingPanel`. Skips pointer
    /// hit resolution completely when `window` is not tracked and no panel currently owns the cursor.
    public func refreshForCurrentPointerIfTracking(window: NSWindow?, forceApply: Bool = false) {
        if !hasOwnedPanelCursor && dragOverrides.isEmpty {
            guard let window, monitors[ObjectIdentifier(window)] != nil else {
                return
            }
        }
        refreshForCurrentPointer(forceApply: forceApply)
    }

    fileprivate func handleMonitorEvent(
        for window: NSWindow,
        atScreenPoint screenPoint: NSPoint,
        forceApply: Bool
    ) {
        pendingCoalescedRefresh = false
        resolveAndApply(
            atScreenPoint: screenPoint,
            preferredWindow: window,
            forceApply: forceApply
        )
    }

    fileprivate func handleMonitorWindowClosed(_ windowID: ObjectIdentifier) {
        if let monitor = monitors.removeValue(forKey: windowID) {
            monitor.tearDown()
        }
        regions = regions.filter { _, entry in
            guard let win = entry.window else { return false }
            return ObjectIdentifier(win) != windowID
        }
        if hasOwnedPanelCursor {
            refreshForCurrentPointer()
        }
    }

    /// Pure-ish query exposed for deterministic unit tests (does not mutate `NSCursor`).
    public func resolveStyle(
        atScreenPoint screenPoint: NSPoint,
        preferredWindow: NSWindow? = nil,
        respectWindowServerTopmost: Bool = true
    ) -> JadeCursorStyle? {
        if !dragOverrides.isEmpty {
            return dragOverrides.resolvedStyle
        }

        pruneDeadEntries()

        guard let targetWindow = selectEligibleWindow(
            atScreenPoint: screenPoint,
            preferredWindow: preferredWindow,
            respectWindowServerTopmost: respectWindowServerTopmost
        ) else {
            return nil
        }

        return resolveStyle(in: targetWindow, atScreenPoint: screenPoint)
    }

    public var activeMonitoredWindowCount: Int {
        pruneDeadEntries()
        return monitors.count
    }

    public var registeredRegionCount: Int {
        pruneDeadEntries()
        return regions.count
    }

    /// Test cleanup helper to reset singleton state between isolated unit tests.
    public func resetForTesting() {
        for monitor in monitors.values {
            monitor.tearDown()
        }
        monitors.removeAll()
        regions.removeAll()
        dragOverrides.removeAll()
        hasOwnedPanelCursor = false
        lastAppliedStyle = .automatic
        pendingCoalescedRefresh = false
    }

    // MARK: - Private Internals

    private func resolveAndApply(
        atScreenPoint screenPoint: NSPoint,
        preferredWindow: NSWindow?,
        forceApply: Bool
    ) {
        let resolved = resolveStyle(
            atScreenPoint: screenPoint,
            preferredWindow: preferredWindow,
            respectWindowServerTopmost: true
        )
        apply(resolved: resolved, forceApply: forceApply)
    }

    private func selectEligibleWindow(
        atScreenPoint screenPoint: NSPoint,
        preferredWindow: NSWindow?,
        respectWindowServerTopmost: Bool
    ) -> NSWindow? {
        let eligible = eligibleTrackedWindows(containing: screenPoint)
        let preferredEligible = preferredWindow.flatMap {
            isWindowEligible($0, containing: screenPoint) ? $0 : nil
        }
        guard !eligible.isEmpty || preferredEligible != nil else {
            return nil
        }

        if respectWindowServerTopmost {
            let topmostNumber = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
            if topmostNumber != 0 {
                // If WindowServer reports a concrete topmost window at this screen point, only claim
                // cursor ownership when that topmost window IS one of our tracked panels — preventing
                // occluded `.activeAlways` panels from hijacking the cursor over foreground windows.
                if let preferredEligible,
                   preferredEligible.windowNumber == topmostNumber {
                    return preferredEligible
                }
                return eligible.first { $0.windowNumber == topmostNumber }
            }
        }

        if let preferredEligible {
            // Even when `preferredWindow` delivered an event, a higher-level tracked overlay panel
            // (e.g. JadeMenu / JadePopover opened above Weave Island) takes precedence at overlap points.
            let higherOverlay = eligible.first { candidate in
                candidate !== preferredEligible && candidate.level.rawValue > preferredEligible.level.rawValue
            }
            return higherOverlay ?? preferredEligible
        }

        return eligible.first
    }

    private func eligibleTrackedWindows(containing screenPoint: NSPoint) -> [NSWindow] {
        var candidates: [NSWindow] = []
        candidates.reserveCapacity(monitors.count)
        for monitor in monitors.values {
            guard let window = monitor.window,
                  isWindowEligible(window, containing: screenPoint) else {
                continue
            }
            candidates.append(window)
        }
        candidates.sort { lhs, rhs in
            if lhs.level.rawValue != rhs.level.rawValue {
                return lhs.level.rawValue > rhs.level.rawValue
            }
            if lhs.isKeyWindow != rhs.isKeyWindow {
                return lhs.isKeyWindow && !rhs.isKeyWindow
            }
            return lhs.orderedIndex < rhs.orderedIndex
        }
        return candidates
    }

    private func isWindowEligible(_ window: NSWindow, containing screenPoint: NSPoint) -> Bool {
        window.isVisible
            && !window.ignoresMouseEvents
            && window.alphaValue > 0.05
            && window.frame.contains(screenPoint)
    }

    private func resolveStyle(in window: NSWindow, atScreenPoint screenPoint: NSPoint) -> JadeCursorStyle? {
        guard let contentView = window.contentView else { return nil }
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        let pointInContent = contentView.convert(windowPoint, from: nil)

        // Transparent shadow padding / non-interactive margins around floating panels return nil from
        // `hitTest(_:)` — never claim cursor ownership outside the interactive callout/capsule bounds.
        guard let hitView = contentView.hitTest(pointInContent) else {
            return nil
        }

        let hitWarmStage = hitView.jadeEnclosingWarmTabStage
        var candidates: [JadeCursorCandidate] = []
        candidates.reserveCapacity(8)

        for entry in regions.values {
            guard entry.window === window,
                  let view = entry.view,
                  view.window === window,
                  entry.style != .automatic,
                  entry.warmTabActivity.isActive,
                  view.jadeIsEffectivelyVisibleInHierarchy else {
                continue
            }

            // Never allow a region from a different warm-tab slot to bleed through the hit-tested slot.
            if let regionStage = view.jadeEnclosingWarmTabStage {
                guard !regionStage.isRestingHidden else { continue }
                if let hitWarmStage, hitWarmStage !== regionStage {
                    continue
                }
            }

            // macOS 14+ defaults `NSView.clipsToBounds` to `false`, so `visibleRect` is NOT clipped
            // to `bounds` and expands to the entire window. Always intersect with `bounds` so a region
            // matches only its own rendered frame (while still respecting enclosing scroll/clip views).
            let visible = view.bounds.intersection(view.visibleRect)
            guard !visible.isNull, !visible.isEmpty else { continue }
            let localPoint = view.convert(windowPoint, from: nil)
            guard visible.contains(localPoint) else { continue }

            let depth = Self.hierarchyDepth(of: view, upTo: contentView)
            let area = visible.width * visible.height
            candidates.append(
                JadeCursorCandidate(
                    token: entry.token,
                    style: entry.style,
                    hierarchyDepth: depth,
                    area: area,
                    order: entry.order
                )
            )
        }

        if let winner = JadeCursorHitResolver.resolve(candidates) {
            return winner
        }

        // Preserve native I-beam cursor over editable text views (e.g., QuickNote `TextEditor`,
        // focused `NSTextField` field editor) even when not explicitly wrapped in `.jadeCursor(.text)`.
        if Self.isEditableTextView(hitView) {
            return .text
        }

        // Release panel cursor ownership when hovering non-special areas so AppKit / VisionKit /
        // native text selections keep full control of the cursor without fighting `NSCursor.arrow.set()`.
        return nil
    }

    private func apply(resolved: JadeCursorStyle?, forceApply: Bool) {
        guard let style = resolved else {
            if hasOwnedPanelCursor {
                let previousStyle = lastAppliedStyle
                hasOwnedPanelCursor = false
                lastAppliedStyle = .automatic
                if previousStyle != .automatic, NSCursor.current === previousStyle.nsCursor {
                    NSCursor.arrow.set()
                }
            }
            return
        }

        let targetCursor = style.nsCursor
        if forceApply
            || !hasOwnedPanelCursor
            || style != lastAppliedStyle
            || NSCursor.current !== targetCursor {
            hasOwnedPanelCursor = true
            lastAppliedStyle = style
            targetCursor.set()
        }
    }

    private func ensureMonitor(for window: NSWindow) {
        let id = ObjectIdentifier(window)
        if let existing = monitors[id] {
            existing.reattachIfNeeded()
            return
        }
        let monitor = JadePanelCursorMonitor(window: window, coordinator: self)
        monitors[id] = monitor
    }

    private func pruneMonitorIfUnused(for window: NSWindow) {
        let id = ObjectIdentifier(window)
        let hasLiveRegion = regions.values.contains { entry in
            entry.window === window && entry.view != nil
        }
        if !hasLiveRegion, let monitor = monitors.removeValue(forKey: id) {
            monitor.tearDown()
        }
    }

    private func pruneDeadEntries() {
        var deadTokens: [UUID] = []
        for (token, entry) in regions {
            if entry.view == nil || entry.window == nil {
                deadTokens.append(token)
            }
        }
        for token in deadTokens {
            regions.removeValue(forKey: token)
        }

        var deadMonitorIDs: [ObjectIdentifier] = []
        for (id, monitor) in monitors {
            guard let win = monitor.window else {
                deadMonitorIDs.append(id)
                continue
            }
            let hasRegion = regions.values.contains { $0.window === win }
            if !hasRegion {
                deadMonitorIDs.append(id)
            }
        }
        for id in deadMonitorIDs {
            monitors.removeValue(forKey: id)?.tearDown()
        }
    }

    private func schedulePointerRefreshIfInside(_ window: NSWindow) {
        guard window.isVisible,
              !window.ignoresMouseEvents,
              window.alphaValue > 0.05,
              window.frame.contains(NSEvent.mouseLocation) else {
            return
        }
        guard !pendingCoalescedRefresh else { return }
        pendingCoalescedRefresh = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pendingCoalescedRefresh else { return }
            self.refreshForCurrentPointer()
        }
    }

    private static func hierarchyDepth(of view: NSView, upTo root: NSView) -> Int {
        var depth = 0
        var cursor: NSView? = view
        while let current = cursor, current !== root, depth < 64 {
            depth += 1
            cursor = current.superview
        }
        return depth
    }

    private static func isEditableTextView(_ view: NSView) -> Bool {
        var cursor: NSView? = view
        var hops = 0
        while let current = cursor, hops < 6 {
            if let textView = current as? NSTextView, textView.isEditable || textView.isSelectable {
                return true
            }
            cursor = current.superview
            hops += 1
        }
        return false
    }
}

// MARK: - Single Window-Level Tracking Monitor per Non-Activating Panel

@MainActor
private final class JadePanelCursorMonitor: NSResponder {
    weak var window: NSWindow?
    private weak var hostView: NSView?
    private weak var coordinator: JadeActiveCursorCoordinator?
    private let windowID: ObjectIdentifier

    private var trackingArea: NSTrackingArea?
    private var ignoresMouseEventsObservation: NSKeyValueObservation?
    private var alphaValueObservation: NSKeyValueObservation?
    private var notificationObservers: [NSObjectProtocol] = []

    init(window: NSWindow, coordinator: JadeActiveCursorCoordinator) {
        self.window = window
        self.coordinator = coordinator
        self.windowID = ObjectIdentifier(window)
        super.init()
        installObservers(for: window)
        attachTrackingAreaIfPossible()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func reattachIfNeeded() {
        guard let window else { return }
        if hostView !== window.contentView || trackingArea == nil {
            detachTrackingArea()
            attachTrackingAreaIfPossible()
        }
    }

    func tearDown() {
        detachTrackingArea()
        ignoresMouseEventsObservation?.invalidate()
        ignoresMouseEventsObservation = nil
        alphaValueObservation?.invalidate()
        alphaValueObservation = nil
        let center = NotificationCenter.default
        for observer in notificationObservers {
            center.removeObserver(observer)
        }
        notificationObservers.removeAll()
        window = nil
    }

    override func mouseEntered(with event: NSEvent) {
        guard let window else { return }
        let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
        coordinator?.handleMonitorEvent(for: window, atScreenPoint: screenPoint, forceApply: false)
    }

    override func mouseMoved(with event: NSEvent) {
        guard let window else { return }
        let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
        coordinator?.handleMonitorEvent(for: window, atScreenPoint: screenPoint, forceApply: false)
    }

    override func mouseExited(with event: NSEvent) {
        // Re-resolve globally so moving off an overlay panel (e.g. JadeMenu) onto Weave Island
        // seamlessly hands off to Island, while leaving all panels resets to arrow cleanly once.
        coordinator?.refreshForCurrentPointer()
    }

    override func cursorUpdate(with event: NSEvent) {
        // Intentionally do NOT call `super.cursorUpdate(with:)` — `NSResponder.cursorUpdate`
        // unconditionally calls `NSCursor.arrow.set()`, which was causing flicker and arrow stomps.
        guard let window else { return }
        let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
        coordinator?.handleMonitorEvent(for: window, atScreenPoint: screenPoint, forceApply: true)
    }

    private func attachTrackingAreaIfPossible() {
        guard let contentView = window?.contentView else { return }
        let area = NSTrackingArea(
            rect: .zero,
            options: [
                .mouseEnteredAndExited,
                .mouseMoved,
                .cursorUpdate,
                .activeAlways,
                .inVisibleRect
            ],
            owner: self,
            userInfo: nil
        )
        contentView.addTrackingArea(area)
        hostView = contentView
        trackingArea = area
    }

    private func detachTrackingArea() {
        if let area = trackingArea, let hostView {
            hostView.removeTrackingArea(area)
        }
        trackingArea = nil
        hostView = nil
    }

    private func installObservers(for window: NSWindow) {
        ignoresMouseEventsObservation = window.observe(\.ignoresMouseEvents, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.coordinator?.refreshForCurrentPointer()
            }
        }
        alphaValueObservation = window.observe(\.alphaValue, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.coordinator?.refreshForCurrentPointer()
            }
        }

        let center = NotificationCenter.default
        let willClose = center.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.coordinator?.handleMonitorWindowClosed(self.windowID)
            }
        }
        let occlusion = center.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.coordinator?.refreshForCurrentPointer()
            }
        }
        let becameKey = center.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.coordinator?.refreshForCurrentPointer(forceApply: true)
            }
        }
        let resignedKey = center.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.coordinator?.refreshForCurrentPointer()
            }
        }
        notificationObservers = [willClose, occlusion, becameKey, resignedKey]
    }

    isolated deinit {
        detachTrackingArea()
        ignoresMouseEventsObservation?.invalidate()
        ignoresMouseEventsObservation = nil
        alphaValueObservation?.invalidate()
        alphaValueObservation = nil
        let center = NotificationCenter.default
        for observer in notificationObservers {
            center.removeObserver(observer)
        }
        notificationObservers.removeAll()
    }
}

// MARK: - SwiftUI View Modifier

private struct JadeCursorModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.jadeCursorActiveAlways) private var cursorActiveAlways
    @Environment(\.jadeTooltipActiveAlways) private var tooltipActiveAlways
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @State private var token = UUID()

    let style: JadeCursorStyle
    let isActive: Bool

    private var usesPanelCoordinator: Bool {
        cursorActiveAlways || tooltipActiveAlways
    }

    private var effectiveStyle: JadeCursorStyle {
        guard isEnabled, isActive else { return .automatic }
        return style.nativeEffectiveStyle
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if usesPanelCoordinator {
            // Single source of truth inside `.nonactivatingPanel` surfaces: route EXCLUSIVELY
            // through `JadeActiveCursorCoordinator` (never attach `.pointerStyle` simultaneously,
            // which would fight `NSCursor.set()` whenever the panel becomes key).
            content
                .background {
                    if effectiveStyle != .automatic {
                        JadeCursorRegionAnchor(
                            token: token,
                            style: effectiveStyle,
                            warmTabActivity: warmTabActivity
                        )
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .onChange(of: effectiveStyle) { _, newStyle in
                    if newStyle == .automatic {
                        JadeActiveCursorCoordinator.shared.unregisterRegion(token: token)
                    }
                }
                .onDisappear {
                    JadeActiveCursorCoordinator.shared.unregisterRegion(token: token)
                }
        } else {
            // Standard windows: zero extra NSViews or tracking areas — use native SwiftUI `.pointerStyle`.
            // Pass `nil` for `.automatic` so disabled/inactive outer modifiers never overwrite inner cursors.
            content
                .pointerStyle(effectiveStyle == .automatic ? nil : effectiveStyle.pointerStyle)
        }
    }
}

public extension View {
    /// Applies a semantic macOS-native cursor (`.text`, `.resizeHorizontal`, `.resizeVertical`,
    /// or active `.grabbing`) that respects `.disabled(...)`, uses native `.pointerStyle(...)`
    /// in standard windows, and stays active inside `.nonactivatingPanel` surfaces via
    /// `JadeActiveCursorCoordinator`. Legacy `.pointer` / `.grab` values normalize to `.automatic`.
    func jadeCursor(_ style: JadeCursorStyle, isActive: Bool = true) -> some View {
        modifier(JadeCursorModifier(style: style, isActive: isActive))
    }
}

// MARK: - Lightweight Geometry Region Anchor (Non-Activating Panels Only, Zero Tracking Areas)

private struct JadeCursorRegionAnchor: NSViewRepresentable {
    let token: UUID
    let style: JadeCursorStyle
    let warmTabActivity: JadeWarmTabSlotActivity?

    func makeNSView(context: Context) -> JadeCursorRegionNSView {
        let view = JadeCursorRegionNSView()
        view.configure(token: token, style: style, warmTabActivity: warmTabActivity)
        return view
    }

    func updateNSView(_ nsView: JadeCursorRegionNSView, context: Context) {
        nsView.configure(token: token, style: style, warmTabActivity: warmTabActivity)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: JadeCursorRegionNSView,
        context: Context
    ) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    static func dismantleNSView(_ nsView: JadeCursorRegionNSView, coordinator: ()) {
        nsView.tearDown()
    }
}

@MainActor
private final class JadeCursorRegionNSView: NSView {
    private var token: UUID = UUID()
    private var cursorStyle: JadeCursorStyle = .automatic
    private var warmTabActivity: JadeWarmTabSlotActivity?

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(
        token: UUID,
        style: JadeCursorStyle,
        warmTabActivity: JadeWarmTabSlotActivity?
    ) {
        if self.token != token {
            JadeActiveCursorCoordinator.shared.unregisterRegion(token: self.token)
            self.token = token
        }
        self.cursorStyle = style
        self.warmTabActivity = warmTabActivity
        syncRegistration()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncRegistration()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            JadeActiveCursorCoordinator.shared.unregisterRegion(token: token)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    func tearDown() {
        JadeActiveCursorCoordinator.shared.unregisterRegion(token: token)
    }

    private func syncRegistration() {
        guard window != nil, cursorStyle != .automatic else {
            JadeActiveCursorCoordinator.shared.unregisterRegion(token: token)
            return
        }
        JadeActiveCursorCoordinator.shared.registerRegion(
            token: token,
            view: self,
            style: cursorStyle,
            warmTabActivity: warmTabActivity
        )
    }

    isolated deinit {
        JadeActiveCursorCoordinator.shared.unregisterRegion(token: token)
    }
}
