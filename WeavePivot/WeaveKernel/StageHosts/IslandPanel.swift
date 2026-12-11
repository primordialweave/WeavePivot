import AppKit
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
    var isExpandedForSwipe: (() -> Bool)?
    var onSwipeScrub: ((CGFloat) -> Void)?
    var onSwipeScrubCancelled: (() -> Void)?
    var onSwipeCompartment: ((Int, CGFloat) -> Void)?
    /// Processes a trackpad `.scrollWheel` vertical pull/push sample; returns `true` when swallowed.
    var onVerticalScrollSample: ((IslandVerticalPullRecognizer.EventSample) -> Bool)?
    var onEscapePressed: (() -> Void)?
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
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
    }

    /// Overrides AppKit's menu-bar constraint so `panel.frame.maxY == screen.frame.maxY` holds on notched displays.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    func releaseKeyboard() {
        holdsKey = false
        if isKeyWindow {
            NonActivatingKeyReleaseSink.shared.releaseKey(from: self)
        }
    }

    override func resignKey() {
        super.resignKey()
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
            if event.type == .leftMouseDown,
               container.callbacks.isDormantForClick?() == true {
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
            } else if trackingDormantClick {
                if event.type == .leftMouseDragged {
                    return
                }
                if event.type == .leftMouseUp {
                    trackingDormantClick = false
                    return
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
                let insideExcluded = !horizontalScrollExclusionCanvasRect.isEmpty
                    && horizontalScrollExclusionCanvasRect.contains(canvasPoint)
                let hasHorizontalScroll = insideExcluded || container.hasHorizontalScrollView(at: localPoint)

                let sample = IslandSwipeCompartmentRecognizer.EventSample(
                    isBeganOrMayBegin: event.phase == .began || event.phase == .mayBegin,
                    isEndedOrCancelled: event.phase == .ended || event.phase == .cancelled,
                    isMomentum: !event.momentumPhase.isEmpty,
                    hasPreciseDeltas: event.hasPreciseScrollingDeltas,
                    deltaX: event.scrollingDeltaX,
                    deltaY: event.scrollingDeltaY,
                    isDirectionInverted: event.isDirectionInvertedFromDevice,
                    isInsideHorizontalScrollable: hasHorizontalScroll,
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
                    container.callbacks.onSwipeScrubCancelled?()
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

/// AppKit container view hosting the SwiftUI island root and serving as `.copy`-only file drop destination.
@MainActor
final class IslandHostContainerView: NSView {
    let callbacks: IslandPanelCallbacks
    private let hostingView: NSHostingView<AnyView>

    init(rootView: AnyView, callbacks: IslandPanelCallbacks) {
        self.callbacks = callbacks
        self.hostingView = NSHostingView(rootView: rootView)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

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
            if !activeRect.contains(canvasPoint) && !inCompanion && !inSatellite {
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

/// Persistent borderless AppKit `NSTextField` mounted once across `compact` ↔ `expanded` Island states.
/// Eliminates first-expand field-editor creation hitches and preserves CJK IME `markedText` composition.
struct IslandSearchTextField: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let focusToken: UInt64
    let shouldHoldFocus: Bool
    let accentColor: NSColor
    let onMoveSelection: @MainActor (Int) -> Void
    let onSubmit: @MainActor () -> Void
    let onEscape: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            text: $text,
            focusToken: focusToken,
            onMoveSelection: onMoveSelection,
            onSubmit: onSubmit,
            onEscape: onEscape
        )
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.backgroundColor = .clear
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.font = .systemFont(ofSize: 13, weight: .regular)
        field.textColor = NSColor.white.withAlphaComponent(0.94)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.commitAction(_:))
        field.setAccessibilityIdentifier("island-search-field")
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.text = $text
        coordinator.onMoveSelection = onMoveSelection
        coordinator.onSubmit = onSubmit
        coordinator.onEscape = onEscape

        if field.placeholderAttributedString?.string != placeholder {
            field.placeholderAttributedString = NSAttributedString(
                string: placeholder,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 13, weight: .regular),
                    .foregroundColor: NSColor.white.withAlphaComponent(0.46)
                ]
            )
            field.setAccessibilityLabel(placeholder)
        }

        let editor = field.currentEditor() as? NSTextView
        let editorHasMarkedText = editor?.hasMarkedText() == true
        if text.isEmpty {
            if !field.stringValue.isEmpty || editor?.string.isEmpty == false || editorHasMarkedText {
                editor?.unmarkText()
                field.stringValue = ""
                editor?.string = ""
            }
        } else if !editorHasMarkedText && field.stringValue != text {
            field.stringValue = text
            editor?.string = text
        }

        if let editor = field.currentEditor() as? NSTextView {
            editor.insertionPointColor = accentColor
        }

        if shouldHoldFocus, coordinator.focusToken != focusToken, let window = field.window {
            coordinator.focusToken = focusToken
            if window.firstResponder !== field.currentEditor() {
                window.makeFirstResponder(field)
            }
        } else if !shouldHoldFocus, let window = field.window, window.firstResponder === field.currentEditor() {
            window.makeFirstResponder(nil)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var focusToken: UInt64
        var onMoveSelection: @MainActor (Int) -> Void
        var onSubmit: @MainActor () -> Void
        var onEscape: @MainActor () -> Void

        init(
            text: Binding<String>,
            focusToken: UInt64,
            onMoveSelection: @escaping @MainActor (Int) -> Void,
            onSubmit: @escaping @MainActor () -> Void,
            onEscape: @escaping @MainActor () -> Void
        ) {
            self.text = text
            self.focusToken = focusToken
            self.onMoveSelection = onMoveSelection
            self.onSubmit = onSubmit
            self.onEscape = onEscape
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            let next = field.stringValue
            if text.wrappedValue != next {
                text.wrappedValue = next
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            // Respect active IME composition (Pinyin / Japanese / Korean) before intercepting navigation keys.
            if textView.hasMarkedText() {
                return false
            }
            if commandSelector == #selector(NSResponder.moveUp(_:)) {
                onMoveSelection(-1)
                return true
            }
            if commandSelector == #selector(NSResponder.moveDown(_:)) {
                onMoveSelection(1)
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                onSubmit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                onEscape()
                return true
            }
            return false
        }

        @objc func commitAction(_ sender: NSTextField) {
            onSubmit()
        }
    }
}

/// Outbound drag-and-drop source overlay for Island Shelf tiles using AppKit `NSDraggingSource`.
/// Supports single click & double click pass-through, 4 pt drag threshold, `.copy`-only outbound
/// drags (`withinApplication` returns `[]` to prevent self-drop), and exact session begin/end callbacks.
struct IslandShelfDragOverlay: NSViewRepresentable {
    let accessibilityTitle: String
    let makeDraggingItem: @MainActor (NSView) -> NSDraggingItem?
    let onTap: @MainActor () -> Void
    let onBeginDrag: @MainActor () -> Void
    let onEndDrag: @MainActor () -> Void

    func makeNSView(context: Context) -> IslandShelfDragSourceNSView {
        let view = IslandShelfDragSourceNSView()
        view.accessibilityTitle = accessibilityTitle
        view.makeDraggingItem = makeDraggingItem
        view.onTap = onTap
        view.onBeginDrag = onBeginDrag
        view.onEndDrag = onEndDrag
        return view
    }

    func updateNSView(_ nsView: IslandShelfDragSourceNSView, context: Context) {
        nsView.accessibilityTitle = accessibilityTitle
        nsView.makeDraggingItem = makeDraggingItem
        nsView.onTap = onTap
        nsView.onBeginDrag = onBeginDrag
        nsView.onEndDrag = onEndDrag
    }
}

@MainActor
final class IslandShelfDragSourceNSView: NSView, NSDraggingSource {
    var accessibilityTitle: String = ""
    var makeDraggingItem: (@MainActor (NSView) -> NSDraggingItem?)?
    var onTap: (@MainActor () -> Void)?
    var onBeginDrag: (@MainActor () -> Void)?
    var onEndDrag: (@MainActor () -> Void)?

    private var mouseDownPoint: NSPoint?
    private var didStartDrag = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }

    override func accessibilityLabel() -> String? {
        accessibilityTitle.isEmpty ? nil : accessibilityTitle
    }

    override func accessibilityPerformPress() -> Bool {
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
        guard hypot(current.x - start.x, current.y - start.y) >= 4 else { return }
        guard let item = makeDraggingItem?(self) else { return }
        didStartDrag = true
        onBeginDrag?()
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            mouseDownPoint = nil
            didStartDrag = false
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
        case .outsideApplication: .copy
        case .withinApplication: []
        @unknown default: .copy
        }
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        Task { @MainActor in
            self.onEndDrag?()
        }
    }
}

