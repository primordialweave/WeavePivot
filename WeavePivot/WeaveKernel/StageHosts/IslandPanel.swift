import AppKit
import os
import SwiftUI
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Callback bridge connecting AppKit drag-destination, gesture & key events back to `IslandStageHost`.
@MainActor
final class IslandPanelCallbacks {
    var onDragEntered: ((CGPoint) -> Bool)?
    var onDragLocationChanged: ((CGPoint) -> Bool)?
    var onDragExited: (() -> Void)?
    var onDragDropped: (([URL], CGPoint) -> Bool)?
    var onDragSessionEnded: (() -> Void)?
    var isOutboundDragActive: (() -> Bool)?
    var isDormantForClick: (() -> Bool)?
    var isDormantClickHit: ((CGPoint) -> Bool)?
    var onDormantClick: (() -> Void)?
    var onShellContextMenu: ((CGPoint) -> Bool)?
    var isExpandedForSwipe: (() -> Bool)?
    var swipeEdgeAvailability: (() -> (canStepPrevious: Bool, canStepNext: Bool))?
    var onSwipeScrub: ((CGFloat) -> Void)?
    var onSwipeScrubCancelled: ((CGFloat) -> Void)?
    var onSwipeCompartment: ((Int, CGFloat) -> Void)?
    /// Processes a trackpad `.scrollWheel` vertical pull/push sample; returns `true` when swallowed.
    var onVerticalScrollSample: ((IslandVerticalPullRecognizer.EventSample) -> Bool)?
    var onEscapePressed: (() -> Void)?
    var onFocusSearch: (() -> Bool)?
    var onMoveSelection: ((Int) -> Void)?
    var onSubmitSelection: (() -> Void)?
    var onKeyFocusLost: (() -> Void)?
}

/// Borderless, non-activating panel fused cleanly to the top screen edge (ADR-004 / ADR-017).
@MainActor
final class IslandPanel: NSPanel {
    /// True ONLY when explicit click or hotkey opens compact/expanded; hover & drag magnet never take key.
    var holdsKey = false
    /// Active island silhouette rect in top-down canvas coordinates for exact `hitTest` passthrough.
    var activeHitCanvasRect: CGRect = .zero
    /// Optional standalone left-of-notch Wukong companion perch rect in top-down canvas coordinates (`ADR-030` V4.4).
    var companionHitCanvasRect: CGRect = .zero
    /// Optional trailing Liquid Glass satellite pearl rect in top-down canvas coordinates (`ADR-024` Phase 3).
    var satelliteHitCanvasRect: CGRect = .zero
    /// Optional detached below-Island accessory card rect in top-down canvas coordinates (two-tier widget gallery).
    var accessoryHitCanvasRect: CGRect = .zero
    var activeHitEarRadius: CGFloat = 0
    var activeHitBottomPadding: CGFloat = 2
    /// Horizontal exclusion zone in top-down canvas coordinates (e.g., Shelf horizontal strip).
    var horizontalScrollExclusionCanvasRect: CGRect = .zero

    private var swipeRecognizer = IslandSwipeCompartmentRecognizer()
    private var trackingDormantClick = false

    override var canBecomeKey: Bool { holdsKey }
    override var canBecomeMain: Bool { false }

    init(frame: CGRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        appearance = NSAppearance(named: .darkAqua)
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
    }

    /// Overrides AppKit's menu-bar constraint so `panel.frame.maxY == screen.frame.maxY` holds on notched displays.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    func resetDormantClickTracking() {
        trackingDormantClick = false
    }

    private var pendingKeyRelease = false

    func releaseKeyboard(immediate: Bool = false) {
        holdsKey = false
        resetDormantClickTracking()
        guard isKeyWindow else {
            pendingKeyRelease = false
            return
        }
        if immediate {
            pendingKeyRelease = false
            NonActivatingKeyReleaseSink.shared.releaseKey(from: self)
        } else {
            guard !pendingKeyRelease else { return }
            pendingKeyRelease = true
            // Defer WindowServer key transfer (`makeKeyWindow` + `resignKeyAppearance`) off frame 0
            // so the Island collapse spring commits within the 8.33 ms 120 Hz budget.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pendingKeyRelease = false
                guard !self.holdsKey, self.isKeyWindow else { return }
                NonActivatingKeyReleaseSink.shared.releaseKey(from: self, deferOrderOut: true)
            }
        }
    }

    override func resignKey() {
        super.resignKey()
        resetDormantClickTracking()
        guard let container = contentView as? IslandHostContainerView else { return }
        if container.callbacks.isOutboundDragActive?() == true {
            return
        }
        if holdsKey {
            container.callbacks.onKeyFocusLost?()
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if let container = contentView as? IslandHostContainerView {
            if event.type == .rightMouseDown
                || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
                resetDormantClickTracking()
                let screenPoint = convertPoint(toScreen: event.locationInWindow)
                if container.callbacks.onShellContextMenu?(screenPoint) == true {
                    return
                }
            }
            if event.type == .leftMouseDown {
                if container.callbacks.isDormantForClick?() == true {
                    // Never hijack Command-drag / Option-click intended for nearby menu bar items.
                    let relevantMods = event.modifierFlags.intersection([.command, .control, .option])
                    if relevantMods.isEmpty {
                        let screenPoint = convertPoint(toScreen: event.locationInWindow)
                        let isHit = container.callbacks.isDormantClickHit?(screenPoint) ?? {
                            let localPoint = container.convert(event.locationInWindow, from: nil)
                            let canvasPoint = CGPoint(x: localPoint.x, y: container.bounds.height - localPoint.y)
                            let activeRect = activeHitCanvasRect.insetBy(dx: -activeHitEarRadius, dy: -activeHitBottomPadding)
                            let inCompanion = !companionHitCanvasRect.isEmpty
                                && companionHitCanvasRect.insetBy(dx: -2, dy: -2).contains(canvasPoint)
                            return (!activeHitCanvasRect.isEmpty && activeRect.contains(canvasPoint)) || inCompanion
                        }()
                        if isHit {
                            // Claim the entire press-release sequence so the paired `.leftMouseUp`
                            // never fires inside the newly opened `.compact` view.
                            trackingDormantClick = true
                            container.callbacks.onDormantClick?()
                            return
                        }
                    }
                }
                // Any non-dormant or non-hit `.leftMouseDown` starts a fresh interaction sequence
                // and must clear stale dormant-click state (e.g. after a press-and-drag-off).
                trackingDormantClick = false
            } else if trackingDormantClick {
                if event.type == .leftMouseDragged {
                    return
                }
                if event.type == .leftMouseUp {
                    trackingDormantClick = false
                    return
                }
                if event.type == .mouseMoved || event.type == .rightMouseDown || event.type == .otherMouseDown {
                    trackingDormantClick = false
                }
            }
        }
        if event.type == .scrollWheel,
           let container = contentView as? IslandHostContainerView {
            let localPoint = container.convert(event.locationInWindow, from: nil)
            let canvasPoint = CGPoint(x: localPoint.x, y: container.bounds.height - localPoint.y)

            // 1. Vertical pull-to-expand / push-to-dismiss two-finger gesture (`ADR-024`, `MOTION_STANDARD V2.0`).
            let hasVerticalScroll = container.hasVerticalScrollView(at: localPoint)
            let vSample = IslandVerticalPullRecognizer.EventSample(
                isBeganOrMayBegin: event.phase == .began || event.phase == .mayBegin,
                isEndedOrCancelled: event.phase == .ended || event.phase == .cancelled,
                isMomentum: !event.momentumPhase.isEmpty,
                hasPreciseDeltas: event.hasPreciseScrollingDeltas,
                deltaX: event.scrollingDeltaX,
                deltaY: event.scrollingDeltaY,
                isDirectionInverted: event.isDirectionInvertedFromDevice,
                isInsideVerticalScrollable: hasVerticalScroll,
                timestamp: event.timestamp
            )
            if container.callbacks.onVerticalScrollSample?(vSample) == true {
                return
            }

            // 2. Horizontal two-finger swipe compartment scrubbing & switching when expanded.
            if container.callbacks.isExpandedForSwipe?() == true {
                let insideExcluded = (!horizontalScrollExclusionCanvasRect.isEmpty
                    && horizontalScrollExclusionCanvasRect.contains(canvasPoint))
                    || (!accessoryHitCanvasRect.isEmpty && accessoryHitCanvasRect.contains(canvasPoint))
                let hasHorizontalScroll = insideExcluded || container.hasHorizontalScrollView(at: localPoint)

                let edges = container.callbacks.swipeEdgeAvailability?() ?? (canStepPrevious: true, canStepNext: true)
                let sample = IslandSwipeCompartmentRecognizer.EventSample(
                    isBeganOrMayBegin: event.phase == .began || event.phase == .mayBegin,
                    isEndedOrCancelled: event.phase == .ended || event.phase == .cancelled,
                    isMomentum: !event.momentumPhase.isEmpty,
                    hasPreciseDeltas: event.hasPreciseScrollingDeltas,
                    deltaX: event.scrollingDeltaX,
                    deltaY: event.scrollingDeltaY,
                    isDirectionInverted: event.isDirectionInvertedFromDevice,
                    isInsideHorizontalScrollable: hasHorizontalScroll,
                    canStepPrevious: edges.canStepPrevious,
                    canStepNext: edges.canStepNext,
                    timestamp: event.timestamp
                )
                switch swipeRecognizer.process(sample) {
                case .passThrough:
                    super.sendEvent(event)
                case .swallow:
                    return
                case .scrubbing(let offsetX, _):
                    container.callbacks.onSwipeScrub?(offsetX)
                    return
                case .cancelScrub:
                    container.callbacks.onSwipeScrubCancelled?(swipeRecognizer.lastReleaseVelocity)
                    return
                case .switchCompartment(let delta):
                    container.callbacks.onSwipeCompartment?(delta, swipeRecognizer.lastReleaseVelocity)
                    return
                }
                return
            }
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "f",
           let container = contentView as? IslandHostContainerView,
           container.callbacks.onFocusSearch?() == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        // When the persistent search NSTextField's field editor is first responder, its
        // NSTextFieldDelegate (`control(_:textView:doCommandBy:)`) handles arrows/Return/Escape
        // after respecting IME `hasMarkedText()`. Only intercept here if no field editor owns focus.
        if firstResponder is NSTextView {
            super.keyDown(with: event)
            return
        }
        if handleNavigationKey(event) { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        (contentView as? IslandHostContainerView)?.callbacks.onEscapePressed?()
    }

    @discardableResult
    func handleNavigationKey(_ event: NSEvent) -> Bool {
        guard let container = contentView as? IslandHostContainerView else { return false }
        switch event.keyCode {
        case 53: // Escape
            container.callbacks.onEscapePressed?()
            return true
        case 126: // Up arrow
            container.callbacks.onMoveSelection?(-1)
            return true
        case 125: // Down arrow
            container.callbacks.onMoveSelection?(1)
            return true
        case 36, 76: // Return / Enter
            container.callbacks.onSubmitSelection?()
            return true
        default:
            return false
        }
    }
}

extension IslandPanel: JadeKeyAcquiringPanel {
    func acquireKeyForInlineInput() {
        holdsKey = true
        makeKey()
    }

    func releaseKeyForInlineInput() {
        releaseKeyboard()
    }
}

/// First-mouse hosting view so clicks on non-key Island surfaces (such as the dormant download action banner
/// and result strip) fire immediately without requiring app activation or stealing keyboard focus (`ADR-034`).
@MainActor
private final class IslandFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// AppKit container view hosting the SwiftUI island root and serving as `.copy`-only file drop destination.
@MainActor
final class IslandHostContainerView: NSView {
    let callbacks: IslandPanelCallbacks
    private let hostingView: IslandFirstMouseHostingView<AnyView>
    private var pendingDeferredLayoutInvalidation = false

    init(rootView: AnyView, callbacks: IslandPanelCallbacks) {
        self.callbacks = callbacks
        self.hostingView = IslandFirstMouseHostingView(rootView: rootView)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        // The window's content rect owns the viewport, independent of SwiftUI's animated content size.
        hostingView.sizingOptions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Only `public.file-url` in V0.1 (ADR-018); never modifies source files.
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func updateRootView(_ view: AnyView) {
        hostingView.rootView = view
    }

    /// Requests a SwiftUI/AppKit layout pass inside the constant-size `panelFrame` canvas when
    /// inner island geometry (such as width-only plugin compartment resizing) changes without
    /// resizing the hosting `NSPanel`. Also schedules a coalesced post-commit pass so AppKit
    /// `NSScrollView` hosts inside `NSHostingView` commit updated frames after `@Observable`
    /// transactions and `.onChange`/`.task` micro-updates settle on macOS 26.
    func invalidateHostingLayout() {
        hostingView.needsLayout = true
        hostingView.needsDisplay = true
        needsLayout = true
        needsDisplay = true
        guard !pendingDeferredLayoutInvalidation else { return }
        pendingDeferredLayoutInvalidation = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingDeferredLayoutInvalidation = false
            self.hostingView.needsLayout = true
            self.hostingView.needsDisplay = true
            self.needsLayout = true
            self.needsDisplay = true
            self.hostingView.layoutSubtreeIfNeeded()
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let panel = window as? IslandPanel, !panel.activeHitCanvasRect.isEmpty {
            let local = convert(point, from: superview)
            let canvasPoint = CGPoint(x: local.x, y: bounds.height - local.y)
            let activeRect = CGRect(
                x: panel.activeHitCanvasRect.minX - panel.activeHitEarRadius,
                y: panel.activeHitCanvasRect.minY,
                width: panel.activeHitCanvasRect.width + panel.activeHitEarRadius * 2,
                height: panel.activeHitCanvasRect.height + panel.activeHitBottomPadding
            )
            let inCompanion = !panel.companionHitCanvasRect.isEmpty
                && panel.companionHitCanvasRect.insetBy(dx: -2, dy: -2).contains(canvasPoint)
            let inSatellite = !panel.satelliteHitCanvasRect.isEmpty
                && panel.satelliteHitCanvasRect.insetBy(dx: -3, dy: -3).contains(canvasPoint)
            let inAccessory = !panel.accessoryHitCanvasRect.isEmpty
                && panel.accessoryHitCanvasRect.insetBy(dx: -2, dy: -2).contains(canvasPoint)
            if !activeRect.contains(canvasPoint) && !inCompanion && !inSatellite && !inAccessory {
                let screenPoint = panel.convertPoint(toScreen: convert(local, to: nil))
                if callbacks.isDormantForClick?() != true || callbacks.isDormantClickHit?(screenPoint) != true {
                    return nil
                }
            }
        }
        return super.hitTest(point)
    }

    func hasHorizontalScrollView(at localPoint: NSPoint) -> Bool {
        var view = hitTest(convert(localPoint, to: superview))
        while let current = view {
            if let scroll = current as? NSScrollView,
               let doc = scroll.documentView,
               doc.bounds.width > scroll.contentView.bounds.width + 1 {
                return true
            }
            view = current.superview
        }
        return false
    }

    func hasVerticalScrollView(at localPoint: NSPoint) -> Bool {
        var view = hitTest(convert(localPoint, to: superview))
        while let current = view {
            if let scroll = current as? NSScrollView,
               let doc = scroll.documentView,
               doc.bounds.height > scroll.contentView.bounds.height + 1 {
                return true
            }
            view = current.superview
        }
        return false
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil,
              callbacks.isOutboundDragActive?() != true,
              hasFileURLs(in: sender.draggingPasteboard),
              callbacks.onDragEntered?(sender.draggingLocation) == true else {
            return []
        }
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil,
              callbacks.isOutboundDragActive?() != true,
              hasFileURLs(in: sender.draggingPasteboard) else {
            return []
        }
        if let allowed = callbacks.onDragLocationChanged?(sender.draggingLocation), !allowed {
            return []
        }
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        callbacks.onDragExited?()
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        sender.draggingSource == nil
            && callbacks.isOutboundDragActive?() != true
            && hasFileURLs(in: sender.draggingPasteboard)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard sender.draggingSource == nil, callbacks.isOutboundDragActive?() != true else {
            return false
        }
        let urls = extractFileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        return callbacks.onDragDropped?(urls, sender.draggingLocation) ?? false
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        callbacks.onDragSessionEnded?()
    }

    private func hasFileURLs(in pasteboard: NSPasteboard) -> Bool {
        pasteboard.types?.contains(.fileURL) == true
    }

    private func extractFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        return objects ?? []
    }
}

/// Outbound drag-and-drop source overlay for Island Shelf tiles using AppKit `NSDraggingSource`.
/// Supports single click & double click pass-through, 4 pt drag threshold, `.copy`-only outbound
/// drags (`withinApplication` returns `[]` to prevent self-drop), and exact session begin/end callbacks.
struct IslandShelfDragOverlay: NSViewRepresentable {
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity

    let accessibilityTitle: String
    let makeDraggingItem: @MainActor (NSView) -> NSDraggingItem?
    let onTap: @MainActor () -> Void
    let onBeginDrag: @MainActor () -> Void
    let onEndDrag: @MainActor () -> Void

    func makeNSView(context: Context) -> IslandShelfDragSourceNSView {
        let view = IslandShelfDragSourceNSView()
        view.accessibilityTitle = accessibilityTitle
        view.warmTabActivity = warmTabActivity
        view.makeDraggingItem = makeDraggingItem
        view.onTap = onTap
        view.onBeginDrag = onBeginDrag
        view.onEndDrag = onEndDrag
        return view
    }

    func updateNSView(_ nsView: IslandShelfDragSourceNSView, context: Context) {
        nsView.accessibilityTitle = accessibilityTitle
        nsView.warmTabActivity = warmTabActivity
        nsView.makeDraggingItem = makeDraggingItem
        nsView.onTap = onTap
        nsView.onBeginDrag = onBeginDrag
        nsView.onEndDrag = onEndDrag
    }
}

@MainActor
final class IslandShelfDragSourceNSView: NSView, NSDraggingSource {
    var accessibilityTitle: String = ""
    var warmTabActivity: JadeWarmTabSlotActivity?
    var makeDraggingItem: (@MainActor (NSView) -> NSDraggingItem?)?
    var onTap: (@MainActor () -> Void)?
    var onBeginDrag: (@MainActor () -> Void)?
    var onEndDrag: (@MainActor () -> Void)?

    private var mouseDownPoint: NSPoint?
    private var didStartDrag = false
    private let cursorToken = UUID()
    private let activeDragOperationMaskRaw = OSAllocatedUnfairLock(initialState: NSDragOperation.copy.rawValue)

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            didStartDrag = false
            JadeActiveCursorCoordinator.shared.clearDragOverride(token: cursorToken)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    isolated deinit {
        JadeActiveCursorCoordinator.shared.clearDragOverride(token: cursorToken)
    }

    override func isAccessibilityElement() -> Bool { warmTabActivity.isActive }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }

    override func accessibilityLabel() -> String? {
        accessibilityTitle.isEmpty ? nil : accessibilityTitle
    }

    override func accessibilityPerformPress() -> Bool {
        guard warmTabActivity.isActive else { return false }
        onTap?()
        return true
    }

    override func rightMouseDown(with event: NSEvent) {
        super.rightMouseDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let start = mouseDownPoint else { return }
        let current = convert(event.locationInWindow, from: nil)
        guard hypot(current.x - start.x, current.y - start.y) >= JadeDragPhysicsSpec.compactLiftThreshold else { return }
        guard let item = makeDraggingItem?(self) else { return }
        let mask: NSDragOperation = if let pasteboardItem = item.item as? NSPasteboardItem {
            PasteboardBroker.outboundDragOperationMask(for: [pasteboardItem])
        } else {
            .copy
        }
        activeDragOperationMaskRaw.withLock { $0 = mask.rawValue }
        didStartDrag = true
        JadeActiveCursorCoordinator.shared.setDragOverride(token: cursorToken, style: .grabbing)
        JadeDragFeedback.performLiftHaptic()
        onBeginDrag?()
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            mouseDownPoint = nil
            didStartDrag = false
            JadeActiveCursorCoordinator.shared.clearDragOverride(token: cursorToken)
        }
        guard !didStartDrag else { return }
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onTap?()
        }
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        switch context {
        case .outsideApplication: NSDragOperation(rawValue: activeDragOperationMaskRaw.withLock { $0 })
        case .withinApplication: []
        @unknown default: NSDragOperation(rawValue: activeDragOperationMaskRaw.withLock { $0 })
        }
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        Task { @MainActor in
            self.didStartDrag = false
            JadeActiveCursorCoordinator.shared.clearDragOverride(token: self.cursorToken)
            if !operation.isEmpty {
                JadeDragFeedback.performDropSettleHaptic()
            }
            self.onEndDrag?()
        }
    }
}

