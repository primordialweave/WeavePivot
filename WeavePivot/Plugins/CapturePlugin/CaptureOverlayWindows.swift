import AppKit
import QuartzCore
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Interactive selection handle identifier for live 8-handle frozen-screen region adjustment (`CAP-P1-02`).
enum CaptureLiveSelectionHandle: CaseIterable {
    case topLeft, topCenter, topRight
    case middleLeft, middleRight
    case bottomLeft, bottomCenter, bottomRight

    var resizePosition: NSCursor.FrameResizePosition {
        switch self {
        case .topLeft: .topLeft
        case .topCenter: .top
        case .topRight: .topRight
        case .middleLeft: .left
        case .middleRight: .right
        case .bottomLeft: .bottomLeft
        case .bottomCenter: .bottom
        case .bottomRight: .bottomRight
        }
    }

    func position(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .topCenter: CGPoint(x: rect.midX, y: rect.maxY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.maxY)
        case .middleLeft: CGPoint(x: rect.minX, y: rect.midY)
        case .middleRight: CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .bottomCenter: CGPoint(x: rect.midX, y: rect.minY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.minY)
        }
    }

    static func hitTest(_ point: CGPoint, in rect: CGRect) -> Self? {
        var closestHandle: Self?
        var closestDistance = CGFloat.infinity
        for handle in allCases {
            let position = handle.position(in: rect)
            let distance = hypot(point.x - position.x, point.y - position.y)
            if distance <= 10, distance < closestDistance {
                closestHandle = handle
                closestDistance = distance
            }
        }
        return closestHandle
    }
}

enum CaptureSelectionPointer: Equatable {
    case crosshair, target, grab, grabbing
    case resize(CaptureLiveSelectionHandle)

    @MainActor private static let resizeCursors = Dictionary(
        uniqueKeysWithValues: CaptureLiveSelectionHandle.allCases.map { handle in
            (handle, NSCursor.frameResize(position: handle.resizePosition, directions: .all))
        }
    )

    @MainActor var cursor: NSCursor {
        switch self {
        case .crosshair: .crosshair
        case .target: .pointingHand
        case .grab: .openHand
        case .grabbing: .closedHand
        case .resize(let handle): Self.resizeCursors[handle] ?? .crosshair
        }
    }
}

/// Shared cross-display marquee, smart-snap, loupe, and live 8-handle adjustment state (`CAP-P0-02`, `CAP-P1-01..03`).
@MainActor
final class CaptureSelectionSharedState {
    enum InteractionPhase {
        case selecting
        case adjusting
    }

    enum DragInteraction {
        case marquee
        case moving
        case resizing(CaptureLiveSelectionHandle)
    }

    var phase: InteractionPhase = .selecting
    var dragInteraction: DragInteraction?
    var dragOriginGlobal: CGPoint?
    var currentGlobal: CGPoint?
    var hoverGlobalPoint: CGPoint?
    var hoveredWindowHint: CaptureWindowHint?
    var hoveredAXRect: CGRect?
    var selectedWindowID: CGWindowID?
    var activeSnapGuides: [CaptureSnapGuide] = []
    var aspectLock: CaptureAspectRatioLock = .free
    var isSpacePanning = false
    var lastPanGlobalPoint: CGPoint?
    var copiedHexFeedback: String?

    var observers: [ObjectIdentifier: () -> Void] = [:]

    var activeGlobalRect: CGRect? {
        guard let origin = dragOriginGlobal, let current = currentGlobal else { return nil }
        return CaptureSelectionGeometry.normalizedRect(from: origin, to: current)
    }

    var highlightedCandidateRect: CGRect? {
        guard phase == .selecting, activeGlobalRect == nil else { return nil }
        return hoveredAXRect ?? hoveredWindowHint?.frameGlobalPoints
    }

    func pointer(at point: CGPoint) -> CaptureSelectionPointer {
        switch dragInteraction {
        case .marquee: return isSpacePanning ? .grabbing : .crosshair
        case .moving: return .grabbing
        case .resizing(let handle): return .resize(handle)
        case nil: break
        }

        if phase == .adjusting, let rect = activeGlobalRect {
            if let handle = CaptureLiveSelectionHandle.hitTest(point, in: rect) {
                return .resize(handle)
            }
            return rect.contains(point) ? .grab : .crosshair
        }
        if isSpacePanning { return .grab }
        return highlightedCandidateRect?.contains(point) == true ? .target : .crosshair
    }

    func notifyChanged() {
        for callback in observers.values {
            callback()
        }
    }

    func reset() {
        phase = .selecting
        dragInteraction = nil
        dragOriginGlobal = nil
        currentGlobal = nil
        hoverGlobalPoint = nil
        hoveredWindowHint = nil
        hoveredAXRect = nil
        selectedWindowID = nil
        activeSnapGuides = []
        aspectLock = .free
        isSpacePanning = false
        lastPanGlobalPoint = nil
        copiedHexFeedback = nil
        notifyChanged()
    }
}

/// Borderless overlay window covering one display during interactive region selection (`CAP-01`, `CAP-P0-01`, `CAP-P1-01..03`).
final class CaptureSelectionWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    private let selectionView: CaptureSelectionView

    init(
        screen: NSScreen,
        frozenFrame: CGImage? = nil,
        sharedState: CaptureSelectionSharedState? = nil,
        snapEngine: CaptureVisualSnapEngine? = nil,
        primaryDisplayHeight: CGFloat = 0,
        visualSnapEnabled: Bool = true,
        magnifierEnabled: Bool = true,
        staysInPlaceForInlineAnnotation: Bool = false,
        badgeFormatter: @escaping (Int, Int, Int, Int) -> String,
        onComplete: @escaping @MainActor (CGRect, CGWindowID?) -> Void,
        onSelectionSettled: (@MainActor (CGRect, CGWindowID?) -> Void)? = nil,
        onSelectionAdjusted: (@MainActor (CGRect) -> Void)? = nil,
        onResetToSelecting: (@MainActor () -> Void)? = nil,
        onCopyColorHex: (@MainActor (String) -> Void)? = nil,
        onCancel: @escaping @MainActor () -> Void
    ) {
        let view = CaptureSelectionView(
            frame: CGRect(origin: .zero, size: screen.frame.size),
            backingScaleFactor: max(1, screen.backingScaleFactor),
            frozenFrame: frozenFrame,
            sharedState: sharedState ?? CaptureSelectionSharedState(),
            snapEngine: snapEngine,
            primaryDisplayHeight: primaryDisplayHeight > 0 ? primaryDisplayHeight : screen.frame.height,
            visualSnapEnabled: visualSnapEnabled,
            magnifierEnabled: magnifierEnabled,
            staysInPlaceForInlineAnnotation: staysInPlaceForInlineAnnotation,
            badgeFormatter: badgeFormatter,
            onComplete: onComplete,
            onSelectionSettled: onSelectionSettled,
            onSelectionAdjusted: onSelectionAdjusted,
            onResetToSelecting: onResetToSelecting,
            onCopyColorHex: onCopyColorHex,
            onCancel: onCancel
        )
        self.selectionView = view
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        contentView = view
        setFrame(screen.frame, display: true)
    }

    /// Releases the GPU-backed frozen frame immediately on dismissal so display buffers are freed at once.
    func releaseFrozenFrame() {
        selectionView.releaseFrozenFrame()
    }
}

/// Marks the live capture area while allowing the underlying window to receive input.
@MainActor
final class CaptureActiveRegionBorderPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    struct Layout {
        let frame: CGRect
        let strokeRect: CGRect

        init(region: CGRect, displayFrame: CGRect) {
            frame = region.insetBy(dx: -4, dy: -4).intersection(displayFrame)
            // At a display edge the outline stays on-screen. The capture filter excludes this panel.
            strokeRect = CGRect(origin: .zero, size: frame.size).insetBy(dx: 2, dy: 2)
        }
    }

    init(region: CaptureRegion, displayFrame: CGRect, isRecording: Bool = false) {
        let layout = Layout(region: region.globalPointsRect, displayFrame: displayFrame)
        super.init(
            contentRect: layout.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        identifier = NSUserInterfaceItemIdentifier("capture.active-region-border")
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        let border = CaptureSelectionOverlayCanvasView(frame: CGRect(origin: .zero, size: layout.frame.size))
        let color = NSColor(isRecording ? JadePalette.pdfRed : JadePalette.gemInnerGlow)
        border.drawHandler = {
            let path = NSBezierPath(rect: layout.strokeRect)
            path.lineWidth = 3
            NSColor.black.withAlphaComponent(0.80).setStroke()
            path.stroke()
            path.lineWidth = 1.5
            color.setStroke()
            path.stroke()
        }
        contentView = border
    }
}

/// Interactive AppKit freeze-frame canvas with 10× pixel magnifier, smart window/AX/visual edge snapping,
/// aspect ratio lock (`R`), Space-panning, and live 8-handle in-place adjustment (`CAP-P0-01`, `CAP-P1-01..03`).
final class CaptureSelectionView: NSView {
    private let backingScaleFactor: CGFloat
    private var frozenFrame: CGImage?
    private let sharedState: CaptureSelectionSharedState
    private let snapEngine: CaptureVisualSnapEngine?
    private let primaryDisplayHeight: CGFloat
    private let visualSnapEnabled: Bool
    private let magnifierEnabled: Bool
    private let staysInPlaceForInlineAnnotation: Bool
    private let badgeFormatter: (Int, Int, Int, Int) -> String
    private let onComplete: @MainActor (CGRect, CGWindowID?) -> Void
    private let onSelectionSettled: (@MainActor (CGRect, CGWindowID?) -> Void)?
    private let onSelectionAdjusted: (@MainActor (CGRect) -> Void)?
    private let onResetToSelecting: (@MainActor () -> Void)?
    private let onCopyColorHex: (@MainActor (String) -> Void)?
    private let onCancel: @MainActor () -> Void

    private var pointerTrackingArea: NSTrackingArea?
    private let backdropView = NSView()
    private let overlayView = CaptureSelectionOverlayCanvasView()

    // Adjusting-phase drag state
    private var moveStartRect: CGRect?
    private var moveStartGlobal: CGPoint?
    private var mouseDownGlobal: CGPoint?
    private struct AXHoverProbeRequest: Sendable {
        let point: CGPoint
        let targetPID: pid_t
    }

    private var axHoverTask: Task<Void, Never>?
    private var axHoverPendingRequest: AXHoverProbeRequest?
    private var lastAXProbeTime: TimeInterval = 0

    init(
        frame: CGRect,
        backingScaleFactor: CGFloat,
        frozenFrame: CGImage?,
        sharedState: CaptureSelectionSharedState,
        snapEngine: CaptureVisualSnapEngine?,
        primaryDisplayHeight: CGFloat,
        visualSnapEnabled: Bool,
        magnifierEnabled: Bool,
        staysInPlaceForInlineAnnotation: Bool,
        badgeFormatter: @escaping (Int, Int, Int, Int) -> String,
        onComplete: @escaping @MainActor (CGRect, CGWindowID?) -> Void,
        onSelectionSettled: (@MainActor (CGRect, CGWindowID?) -> Void)?,
        onSelectionAdjusted: (@MainActor (CGRect) -> Void)?,
        onResetToSelecting: (@MainActor () -> Void)? = nil,
        onCopyColorHex: (@MainActor (String) -> Void)?,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.backingScaleFactor = backingScaleFactor
        self.frozenFrame = frozenFrame
        self.sharedState = sharedState
        self.snapEngine = snapEngine
        self.primaryDisplayHeight = primaryDisplayHeight
        self.visualSnapEnabled = visualSnapEnabled
        self.magnifierEnabled = magnifierEnabled
        self.staysInPlaceForInlineAnnotation = staysInPlaceForInlineAnnotation
        self.badgeFormatter = badgeFormatter
        self.onComplete = onComplete
        self.onSelectionSettled = onSelectionSettled
        self.onSelectionAdjusted = onSelectionAdjusted
        self.onResetToSelecting = onResetToSelecting
        self.onCopyColorHex = onCopyColorHex
        self.onCancel = onCancel
        super.init(frame: frame)

        wantsLayer = true

        backdropView.frame = bounds
        backdropView.autoresizingMask = [.width, .height]
        backdropView.wantsLayer = true
        if let bgLayer = backdropView.layer {
            bgLayer.contentsScale = backingScaleFactor
            bgLayer.contentsGravity = .resize
            bgLayer.magnificationFilter = .nearest
            bgLayer.contents = frozenFrame
        }
        backdropView.isHidden = (frozenFrame == nil)
        addSubview(backdropView)

        overlayView.frame = bounds
        overlayView.autoresizingMask = [.width, .height]
        overlayView.drawHandler = { [weak self] in
            self?.drawOverlay()
        }
        addSubview(overlayView)
        overlayView.needsDisplay = true

        let token = ObjectIdentifier(self)
        sharedState.observers[token] = { [weak self] in
            self?.overlayView.needsDisplay = true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        axHoverTask?.cancel()
        axHoverTask = nil
        axHoverPendingRequest = nil
        sharedState.observers.removeValue(forKey: ObjectIdentifier(self))
    }

    func releaseFrozenFrame() {
        axHoverTask?.cancel()
        axHoverTask = nil
        axHoverPendingRequest = nil
        frozenFrame = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdropView.layer?.contents = nil
        backdropView.isHidden = true
        CATransaction.commit()
        sharedState.observers.removeValue(forKey: ObjectIdentifier(self))
    }

    override func layout() {
        super.layout()
        backdropView.frame = bounds
        overlayView.frame = bounds
        overlayView.needsDisplay = true
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(visibleRect, cursor: .crosshair)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTrackingArea {
            removeTrackingArea(pointerTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect, .enabledDuringMouseDrag],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        pointerTrackingArea = area
    }

    override func cursorUpdate(with event: NSEvent) {
        if let point = globalPoint(for: event) {
            updatePointer(at: point)
        }
    }

    private func updatePointer(at globalPoint: CGPoint) {
        guard let window, window.isVisible else { return }
        if sharedState.dragInteraction == nil {
            let topmostNumber = NSWindow.windowNumber(at: globalPoint, belowWindowWithWindowNumber: 0)
            if topmostNumber != 0, topmostNumber != window.windowNumber {
                return
            }
        }
        let cursor = sharedState.pointer(at: globalPoint).cursor
        if NSCursor.current !== cursor { cursor.set() }
    }

    private func updatePointerAfterKeyboardInput() {
        let point = NSEvent.mouseLocation
        if sharedState.dragInteraction != nil {
            updatePointer(at: point)
            return
        }
        // Keyboard focus can stay on a selection overlay on the other display.
        let windowNumber = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        if let view = NSApp?.window(withWindowNumber: windowNumber)?.contentView as? CaptureSelectionView,
           view.sharedState === sharedState {
            view.updatePointer(at: point)
        }
    }

    // MARK: - Keyboard Interaction (`Esc`, `Space`, `R`, `C`, Arrows, `Return`)

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onCancel()
            return
        }
        if event.keyCode == 49 { // Space starts live panning while dragging
            guard !sharedState.isSpacePanning else { return }
            sharedState.isSpacePanning = true
            sharedState.lastPanGlobalPoint = sharedState.hoverGlobalPoint ?? sharedState.currentGlobal
            updatePointerAfterKeyboardInput()
            return
        }
        // `R` cycles aspect-ratio lock (`Free → 1:1 → 4:3 → 16:9 → 3:4`)
        if event.keyCode == 15, event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            sharedState.aspectLock = sharedState.aspectLock.next
            if let origin = sharedState.dragOriginGlobal, let current = sharedState.currentGlobal {
                sharedState.currentGlobal = sharedState.aspectLock.constrainedEndPoint(from: origin, to: current)
                sharedState.selectedWindowID = nil
                if sharedState.phase == .adjusting, let rect = sharedState.activeGlobalRect {
                    onSelectionAdjusted?(rect)
                }
            }
            sharedState.notifyChanged()
            updatePointerAfterKeyboardInput()
            return
        }
        // `C` copies hovered pixel `#RRGGBB` hex color (`CAP-P1-02`)
        if event.keyCode == 8, event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
           sharedState.phase == .selecting,
           let pt = sharedState.hoverGlobalPoint,
           let hex = sampledHexColor(atGlobalPoint: pt) {
            sharedState.copiedHexFeedback = hex
            onCopyColorHex?(hex)
            sharedState.notifyChanged()
            return
        }

        let screenBounds = window?.screen?.frame ?? .zero
        guard screenBounds != .zero else {
            super.keyDown(with: event)
            return
        }

        let arrowKeyCodes: Set<UInt16> = [123, 124, 125, 126]
        if sharedState.dragOriginGlobal == nil || sharedState.currentGlobal == nil {
            if arrowKeyCodes.contains(event.keyCode) {
                let defaultWidth = min(320, screenBounds.width * 0.6)
                let defaultHeight = min(200, screenBounds.height * 0.6)
                let initialRect = CGRect(
                    x: (screenBounds.midX - defaultWidth / 2).rounded(),
                    y: (screenBounds.midY - defaultHeight / 2).rounded(),
                    width: defaultWidth,
                    height: defaultHeight
                )
                sharedState.dragOriginGlobal = initialRect.origin
                sharedState.currentGlobal = CGPoint(x: initialRect.maxX, y: initialRect.maxY)
                sharedState.notifyChanged()
                updatePointerAfterKeyboardInput()
                return
            }
            super.keyDown(with: event)
            return
        }

        guard let currentRect = sharedState.activeGlobalRect else {
            super.keyDown(with: event)
            return
        }
        let step: CGFloat = event.modifierFlags.contains(.option) ? 1 : 10
        let resizeMode = event.modifierFlags.contains(.shift)
        let desktopBounds = NSScreen.screens.map(\.frame).reduce(screenBounds) { $0.union($1) }

        switch event.keyCode {
        case 123: // Left
            let updated = resizeMode
                ? CaptureSelectionGeometry.resized(rect: currentRect, dw: -step, dh: 0, within: desktopBounds)
                : CaptureSelectionGeometry.nudged(rect: currentRect, dx: -step, dy: 0, within: desktopBounds)
            applyAdjustedRect(updated)
            updatePointerAfterKeyboardInput()
            return
        case 124: // Right
            let updated = resizeMode
                ? CaptureSelectionGeometry.resized(rect: currentRect, dw: step, dh: 0, within: desktopBounds)
                : CaptureSelectionGeometry.nudged(rect: currentRect, dx: step, dy: 0, within: desktopBounds)
            applyAdjustedRect(updated)
            updatePointerAfterKeyboardInput()
            return
        case 125: // Down
            let updated = resizeMode
                ? CaptureSelectionGeometry.resized(rect: currentRect, dw: 0, dh: -step, within: desktopBounds)
                : CaptureSelectionGeometry.nudged(rect: currentRect, dx: 0, dy: -step, within: desktopBounds)
            applyAdjustedRect(updated)
            updatePointerAfterKeyboardInput()
            return
        case 126: // Up
            let updated = resizeMode
                ? CaptureSelectionGeometry.resized(rect: currentRect, dw: 0, dh: step, within: desktopBounds)
                : CaptureSelectionGeometry.nudged(rect: currentRect, dx: 0, dy: step, within: desktopBounds)
            applyAdjustedRect(updated)
            updatePointerAfterKeyboardInput()
            return
        case 36, 76: // Return / Enter confirms active marquee
            if currentRect.width >= CaptureSelectionGeometry.minimumSelectionPoints,
               currentRect.height >= CaptureSelectionGeometry.minimumSelectionPoints {
                let winID = sharedState.selectedWindowID
                sharedState.reset()
                onComplete(currentRect, winID)
                return
            }
        default:
            break
        }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            sharedState.isSpacePanning = false
            sharedState.lastPanGlobalPoint = nil
            updatePointerAfterKeyboardInput()
            return
        }
        super.keyUp(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel()
    }

    // MARK: - Mouse Hover, Smart Window/Edge Snapping & Live 8-Handle Adjustment

    override func mouseEntered(with event: NSEvent) {
        guard let point = globalPoint(for: event) else { return }
        updatePointer(at: point)
    }

    override func mouseMoved(with event: NSEvent) {
        guard let screenPoint = globalPoint(for: event) else { return }
        sharedState.hoverGlobalPoint = screenPoint
        sharedState.copiedHexFeedback = nil

        if sharedState.phase == .selecting && sharedState.dragOriginGlobal == nil {
            let hoveredHint = snapEngine?.hoveredWindow(at: screenPoint)
            sharedState.hoveredWindowHint = hoveredHint
            // Strictly passive AX element enhancement ONLY if Accessibility is already granted (zero prompts!)
            // and targeting an external app window's PID (never systemWide / own PID, which would synchronously
            // re-enter AppKit NSView.hitTest on the detached cooperative thread and trap Swift 6 @MainActor).
            if visualSnapEnabled,
               !event.modifierFlags.contains(.option),
               let targetPID = hoveredHint?.ownerPID,
               targetPID > 0,
               targetPID != ProcessInfo.processInfo.processIdentifier {
                scheduleAXHoverProbe(at: screenPoint, targetPID: targetPID)
            } else {
                cancelAXHoverProbe()
                sharedState.hoveredAXRect = nil
            }
        } else {
            cancelAXHoverProbe()
        }
        sharedState.notifyChanged()
        updatePointer(at: screenPoint)
    }

    private func cancelAXHoverProbe() {
        axHoverTask?.cancel()
        axHoverTask = nil
        axHoverPendingRequest = nil
    }

    private func scheduleAXHoverProbe(at screenPoint: CGPoint, targetPID: pid_t) {
        axHoverPendingRequest = AXHoverProbeRequest(point: screenPoint, targetPID: targetPID)
        guard axHoverTask == nil else { return }
        let primaryHeight = primaryDisplayHeight
        let minInterval: TimeInterval = 0.04
        let elapsed = ProcessInfo.processInfo.systemUptime - lastAXProbeTime
        let delayNs: UInt64 = elapsed < minInterval ? UInt64((minInterval - elapsed) * 1_000_000_000) : 0

        axHoverTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if delayNs > 0 {
                try? await Task.sleep(nanoseconds: delayNs)
            }
            while !Task.isCancelled, let nextRequest = self.axHoverPendingRequest {
                self.axHoverPendingRequest = nil
                guard self.sharedState.phase == .selecting,
                      self.sharedState.dragOriginGlobal == nil,
                      self.visualSnapEnabled else {
                    self.sharedState.hoveredAXRect = nil
                    break
                }
                self.lastAXProbeTime = ProcessInfo.processInfo.systemUptime
                let rect = await Task.detached(priority: .userInitiated) {
                    CaptureAXElementInspector.elementFrameGlobalPoints(
                        at: nextRequest.point,
                        primaryDisplayHeight: primaryHeight,
                        targetPID: nextRequest.targetPID
                    )
                }.value
                guard !Task.isCancelled,
                      self.sharedState.phase == .selecting,
                      self.sharedState.dragOriginGlobal == nil else {
                    break
                }
                if self.sharedState.hoveredAXRect != rect {
                    self.sharedState.hoveredAXRect = rect
                    self.sharedState.notifyChanged()
                }
                if self.axHoverPendingRequest != nil {
                    try? await Task.sleep(for: .milliseconds(40))
                }
            }
            self.axHoverTask = nil
        }
    }

    override func mouseDown(with event: NSEvent) {
        cancelAXHoverProbe()
        guard let rawPoint = globalPoint(for: event) else { return }
        mouseDownGlobal = rawPoint
        sharedState.hoverGlobalPoint = rawPoint

        if sharedState.phase == .adjusting, let rect = sharedState.activeGlobalRect {
            if let handle = CaptureLiveSelectionHandle.hitTest(rawPoint, in: rect) {
                sharedState.dragInteraction = .resizing(handle)
                moveStartRect = rect
                moveStartGlobal = rawPoint
                updatePointer(at: rawPoint)
                return
            }
            if rect.contains(rawPoint) {
                sharedState.dragInteraction = .moving
                moveStartRect = rect
                moveStartGlobal = rawPoint
                updatePointer(at: rawPoint)
                return
            }
            // Clicking outside resets to a fresh selection drag!
            sharedState.phase = .selecting
            sharedState.selectedWindowID = nil
            onResetToSelecting?()
        }

        let snapped = applyMagneticSnap(rawPoint, event: event)
        sharedState.dragInteraction = .marquee
        sharedState.dragOriginGlobal = snapped.point
        sharedState.currentGlobal = snapped.point
        sharedState.activeSnapGuides = snapped.guides
        sharedState.selectedWindowID = nil
        sharedState.notifyChanged()
        updatePointer(at: rawPoint)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let rawPoint = globalPoint(for: event) else { return }
        sharedState.hoverGlobalPoint = rawPoint
        updatePointer(at: rawPoint)

        // Live 8-handle resizing or interior panning in `.adjusting` phase
        if sharedState.phase == .adjusting, let startRect = moveStartRect, let startPt = moveStartGlobal {
            let desktopBounds = NSScreen.screens.map(\.frame).reduce(window?.screen?.frame ?? startRect) { $0.union($1) }
            if case .resizing(let handle) = sharedState.dragInteraction {
                let snapped = applyMagneticSnap(rawPoint, event: event)
                sharedState.activeSnapGuides = snapped.guides
                let updated = resizedGlobalRect(startRect, handle: handle, to: snapped.point, within: desktopBounds)
                applyAdjustedRect(updated)
                return
            }
            if case .moving = sharedState.dragInteraction {
                let dx = rawPoint.x - startPt.x
                let dy = rawPoint.y - startPt.y
                let moved = CaptureSelectionGeometry.nudged(rect: startRect, dx: dx, dy: dy, within: desktopBounds)
                sharedState.activeSnapGuides = []
                applyAdjustedRect(moved)
                return
            }
        }

        guard let origin = sharedState.dragOriginGlobal else { return }
        // Hold `Space` while dragging to translate the in-progress marquee cleanly (`CAP-P1-02`)
        if sharedState.isSpacePanning {
            let prev = sharedState.lastPanGlobalPoint ?? rawPoint
            let dx = rawPoint.x - prev.x
            let dy = rawPoint.y - prev.y
            sharedState.dragOriginGlobal = CGPoint(x: origin.x + dx, y: origin.y + dy)
            if let cur = sharedState.currentGlobal {
                sharedState.currentGlobal = CGPoint(x: cur.x + dx, y: cur.y + dy)
            }
            sharedState.lastPanGlobalPoint = rawPoint
            sharedState.activeSnapGuides = []
            sharedState.notifyChanged()
            return
        }

        let snapped = applyMagneticSnap(rawPoint, event: event)
        var targetEnd = snapped.point
        if sharedState.aspectLock != .free {
            targetEnd = sharedState.aspectLock.constrainedEndPoint(from: origin, to: targetEnd)
        }
        sharedState.currentGlobal = targetEnd
        sharedState.activeSnapGuides = snapped.guides
        sharedState.notifyChanged()
    }

    override func mouseUp(with event: NSEvent) {
        sharedState.activeSnapGuides = []
        sharedState.dragInteraction = nil
        if sharedState.phase == .adjusting {
            moveStartRect = nil
            moveStartGlobal = nil
            sharedState.notifyChanged()
            if let point = globalPoint(for: event) { updatePointer(at: point) }
            return
        }

        guard let origin = sharedState.dragOriginGlobal else {
            onCancel()
            return
        }
        let rawEnd = globalPoint(for: event) ?? sharedState.currentGlobal ?? origin
        let dragDistance = hypot(rawEnd.x - (mouseDownGlobal?.x ?? origin.x), rawEnd.y - (mouseDownGlobal?.y ?? origin.y))

        // Single-click without drag selects the highlighted window (for clean transparent-corner capture!) or AX element (`CAP-P1-01`).
        var finalRect: CGRect
        var pickedWindowID: CGWindowID? = nil
        if dragDistance < CaptureSelectionGeometry.minimumSelectionPoints {
            if let axRect = sharedState.hoveredAXRect,
               axRect.width >= CaptureSelectionGeometry.minimumSelectionPoints,
               axRect.height >= CaptureSelectionGeometry.minimumSelectionPoints {
                finalRect = axRect
            } else if let win = sharedState.hoveredWindowHint,
                      win.frameGlobalPoints.width >= CaptureSelectionGeometry.minimumSelectionPoints,
                      win.frameGlobalPoints.height >= CaptureSelectionGeometry.minimumSelectionPoints {
                finalRect = win.frameGlobalPoints
                pickedWindowID = win.windowID
            } else {
                sharedState.reset()
                onCancel()
                return
            }
        } else {
            let endPt = sharedState.currentGlobal ?? rawEnd
            finalRect = CaptureSelectionGeometry.normalizedRect(from: origin, to: endPt)
            guard finalRect.width >= CaptureSelectionGeometry.minimumSelectionPoints,
                  finalRect.height >= CaptureSelectionGeometry.minimumSelectionPoints else {
                sharedState.reset()
                onCancel()
                return
            }
        }

        if staysInPlaceForInlineAnnotation {
            // Stay in place on the frozen screen with live 8-handle selection + floating Liquid Celadon toolbar (`CAP-P1-03`).
            sharedState.phase = .adjusting
            sharedState.dragOriginGlobal = finalRect.origin
            sharedState.currentGlobal = CGPoint(x: finalRect.maxX, y: finalRect.maxY)
            sharedState.selectedWindowID = pickedWindowID
            sharedState.hoveredWindowHint = nil
            sharedState.hoveredAXRect = nil
            sharedState.notifyChanged()
            updatePointer(at: rawEnd)
            onSelectionSettled?(finalRect, pickedWindowID)
        } else {
            sharedState.reset()
            onComplete(finalRect, pickedWindowID)
        }
    }

    private func applyAdjustedRect(_ updated: CGRect) {
        sharedState.dragOriginGlobal = updated.origin
        sharedState.currentGlobal = CGPoint(x: updated.maxX, y: updated.maxY)
        sharedState.selectedWindowID = nil
        sharedState.notifyChanged()
        if sharedState.phase == .adjusting {
            onSelectionAdjusted?(updated)
        }
    }

    private func applyMagneticSnap(_ point: CGPoint, event: NSEvent) -> CapturePointSnapResult {
        guard visualSnapEnabled,
              !event.modifierFlags.contains(.option),
              let snapEngine else {
            return CapturePointSnapResult(point: point, guides: [])
        }
        return snapEngine.snap(globalPoint: point)
    }

    private func resizedGlobalRect(
        _ rect: CGRect,
        handle: CaptureLiveSelectionHandle,
        to pt: CGPoint,
        within bounds: CGRect
    ) -> CGRect {
        let minEdge = CaptureSelectionGeometry.minimumSelectionPoints
        var minX = rect.minX
        var maxX = rect.maxX
        var minY = rect.minY
        var maxY = rect.maxY
        let clampedX = min(max(bounds.minX, pt.x), bounds.maxX)
        let clampedY = min(max(bounds.minY, pt.y), bounds.maxY)

        switch handle {
        case .topLeft:
            minX = min(clampedX, maxX - minEdge)
            maxY = max(clampedY, minY + minEdge)
        case .topCenter:
            maxY = max(clampedY, minY + minEdge)
        case .topRight:
            maxX = max(clampedX, minX + minEdge)
            maxY = max(clampedY, minY + minEdge)
        case .middleLeft:
            minX = min(clampedX, maxX - minEdge)
        case .middleRight:
            maxX = max(clampedX, minX + minEdge)
        case .bottomLeft:
            minX = min(clampedX, maxX - minEdge)
            minY = min(clampedY, maxY - minEdge)
        case .bottomCenter:
            minY = min(clampedY, maxY - minEdge)
        case .bottomRight:
            maxX = max(clampedX, minX + minEdge)
            minY = min(clampedY, maxY - minEdge)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: - Overlay Rendering (Scrim, Window Highlight, Magnetic Guides, Handles & 10× Pixel Loupe)

    fileprivate func drawOverlay() {
        let jadeStrokeColor = NSColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: 1.0)
        let scrim = NSBezierPath(rect: bounds)
        var localSelectionRect: CGRect?
        let activeGlobal = sharedState.activeGlobalRect
        let unclippedLocalSelectionRect = activeGlobal.flatMap { convertGlobalToLocal($0, clipped: false) }

        if let local = unclippedLocalSelectionRect?.intersection(bounds), local.width >= 1, local.height >= 1 {
            localSelectionRect = local
            scrim.appendRect(local)
        } else if let candidate = sharedState.highlightedCandidateRect,
                  let localCandidate = convertGlobalToLocal(candidate),
                  localCandidate.width >= 4, localCandidate.height >= 4 {
            scrim.appendRect(localCandidate)
        }

        scrim.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.42).setFill()
        scrim.fill()

        // Smart hovered window / AX element celadon border
        if localSelectionRect == nil,
           let candidate = sharedState.highlightedCandidateRect,
           let localCandidate = convertGlobalToLocal(candidate),
           localCandidate.width >= 4, localCandidate.height >= 4 {
            let border = NSBezierPath(roundedRect: localCandidate.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
            border.lineWidth = 2.2
            jadeStrokeColor.setStroke()
            border.stroke()
            drawDimensionPill(
                globalRect: candidate,
                localRect: localCandidate,
                suffix: sharedState.hoveredWindowHint?.ownerName
            )
        }

        // Visual edge magnetic snap guide lines (`CAP-P1-01`)
        if !sharedState.activeSnapGuides.isEmpty, let window {
            NSColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: 0.78).setStroke()
            for guide in sharedState.activeSnapGuides {
                let line = NSBezierPath()
                line.lineWidth = 1.0
                let pattern: [CGFloat] = [4, 3]
                line.setLineDash(pattern, count: 2, phase: 0)
                switch guide.axis {
                case .vertical:
                    let winPt = window.convertPoint(fromScreen: CGPoint(x: guide.globalCoordinate, y: window.frame.midY))
                    let localX = convert(winPt, from: nil).x
                    if localX >= 0 && localX <= bounds.width {
                        line.move(to: CGPoint(x: localX, y: 0))
                        line.line(to: CGPoint(x: localX, y: bounds.height))
                        line.stroke()
                    }
                case .horizontal:
                    let winPt = window.convertPoint(fromScreen: CGPoint(x: window.frame.midX, y: guide.globalCoordinate))
                    let localY = convert(winPt, from: nil).y
                    if localY >= 0 && localY <= bounds.height {
                        line.move(to: CGPoint(x: 0, y: localY))
                        line.line(to: CGPoint(x: bounds.width, y: localY))
                        line.stroke()
                    }
                }
            }
        }

        // Active selection border, 8 handles, and dimension/aspect badge
        if let rect = localSelectionRect, let unclippedRect = unclippedLocalSelectionRect {
            let border = NSBezierPath(rect: unclippedRect.insetBy(dx: 1.0, dy: 1.0))
            border.lineWidth = 2.0
            jadeStrokeColor.setStroke()
            border.stroke()

            let handleSize: CGFloat = sharedState.phase == .adjusting ? 8.5 : 7.0
            for handle in CaptureLiveSelectionHandle.allCases {
                let center = handle.position(in: unclippedRect)
                guard bounds.insetBy(dx: -handleSize, dy: -handleSize).contains(center) else { continue }
                let handleRect = CGRect(x: center.x - handleSize * 0.5, y: center.y - handleSize * 0.5, width: handleSize, height: handleSize)
                let handlePath = NSBezierPath(ovalIn: handleRect)
                NSColor.white.setFill()
                handlePath.fill()
                handlePath.lineWidth = 1.6
                jadeStrokeColor.setStroke()
                handlePath.stroke()
            }

            let ratioSuffix = sharedState.aspectLock == .free ? nil : sharedState.aspectLock.badgeLabel
            drawDimensionPill(globalRect: activeGlobal ?? rect, localRect: rect, suffix: ratioSuffix)
        }

        // Crosshair + 10× pixel magnifier loupe during `.selecting` phase (`CAP-P1-02`)
        if sharedState.phase == .selecting,
           let hoverGlobal = sharedState.hoverGlobalPoint,
           let window,
           window.frame.contains(hoverGlobal) {
            let localPt = convert(window.convertPoint(fromScreen: hoverGlobal), from: nil)
            drawCrosshair(at: localPt)
            if magnifierEnabled, let frozenFrame {
                drawPixelLoupe(atLocalPoint: localPt, globalPoint: hoverGlobal, frozenFrame: frozenFrame)
            }
        }
    }

    private func drawCrosshair(at localPt: CGPoint) {
        NSColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: 0.46).setStroke()
        let hLine = NSBezierPath()
        hLine.lineWidth = 0.75
        hLine.move(to: CGPoint(x: 0, y: localPt.y.rounded() + 0.5))
        hLine.line(to: CGPoint(x: bounds.width, y: localPt.y.rounded() + 0.5))
        hLine.stroke()

        let vLine = NSBezierPath()
        vLine.lineWidth = 0.75
        vLine.move(to: CGPoint(x: localPt.x.rounded() + 0.5, y: 0))
        vLine.line(to: CGPoint(x: localPt.x.rounded() + 0.5, y: bounds.height))
        vLine.stroke()
    }

    private func drawPixelLoupe(atLocalPoint localPt: CGPoint, globalPoint: CGPoint, frozenFrame: CGImage) {
        let loupeW: CGFloat = 136
        let loupeH: CGFloat = 112
        let footerH: CGFloat = 34
        let totalH = loupeH + footerH
        let offset: CGFloat = 20

        var originX = localPt.x + offset
        var originY = localPt.y - totalH - offset
        if originX + loupeW > bounds.width - 10 {
            originX = localPt.x - loupeW - offset
        }
        if originY < 10 {
            originY = localPt.y + offset
        }
        let cardRect = CGRect(x: originX.rounded(), y: originY.rounded(), width: loupeW, height: totalH)
        let previewRect = CGRect(x: cardRect.minX, y: cardRect.minY + footerH, width: loupeW, height: loupeH)

        // Sample 13×11 pixel patch around cursor from frozen CGImage (10× magnification!)
        let imgW = CGFloat(frozenFrame.width)
        let imgH = CGFloat(frozenFrame.height)
        let pxX = (localPt.x * backingScaleFactor).rounded()
        let pxYTopLeft = ((bounds.height - localPt.y) * backingScaleFactor).rounded()
        let sampleW: CGFloat = 13
        let sampleH: CGFloat = 11
        let cropRect = CGRect(
            x: max(0, min(imgW - sampleW, pxX - floor(sampleW * 0.5))),
            y: max(0, min(imgH - sampleH, pxYTopLeft - floor(sampleH * 0.5))),
            width: min(imgW, sampleW),
            height: min(imgH, sampleH)
        )

        NSGraphicsContext.saveGraphicsState()
        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 12, yRadius: 12)
        NSColor(srgbRed: 0.04, green: 0.09, blue: 0.08, alpha: 0.92).setFill()
        cardPath.fill()

        if let patch = frozenFrame.cropping(to: cropRect), let cgCtx = NSGraphicsContext.current?.cgContext {
            cgCtx.saveGState()
            let clipPath = CGPath(roundedRect: previewRect, cornerWidth: 10, cornerHeight: 10, transform: nil)
            cgCtx.addPath(clipPath)
            cgCtx.clip()
            cgCtx.interpolationQuality = .none
            cgCtx.draw(patch, in: previewRect)

            // Crisp pixel grid lines
            cgCtx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14))
            cgCtx.setLineWidth(0.5)
            let cellW = previewRect.width / sampleW
            let cellH = previewRect.height / sampleH
            for i in 1..<Int(sampleW) {
                let x = previewRect.minX + CGFloat(i) * cellW
                cgCtx.move(to: CGPoint(x: x, y: previewRect.minY))
                cgCtx.addLine(to: CGPoint(x: x, y: previewRect.maxY))
            }
            for j in 1..<Int(sampleH) {
                let y = previewRect.minY + CGFloat(j) * cellH
                cgCtx.move(to: CGPoint(x: previewRect.minX, y: y))
                cgCtx.addLine(to: CGPoint(x: previewRect.maxX, y: y))
            }
            cgCtx.strokePath()

            // Highlight center 1px cell
            let centerCell = CGRect(
                x: previewRect.minX + floor(sampleW * 0.5) * cellW,
                y: previewRect.minY + floor(sampleH * 0.5) * cellH,
                width: cellW,
                height: cellH
            )
            cgCtx.setStrokeColor(CGColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: 1.0))
            cgCtx.setLineWidth(1.6)
            cgCtx.stroke(centerCell)
            cgCtx.restoreGState()
        }

        // Card celadon rim
        NSColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: 0.72).setStroke()
        cardPath.lineWidth = 1.2
        cardPath.stroke()

        // Footer: coordinate + live hex color swatch
        let hex = sampledHexColor(atGlobalPoint: globalPoint) ?? "#000000"
        let infoText = sharedState.copiedHexFeedback != nil
            ? "✓ \(hex)"
            : "\(Int(pxX)),\(Int(pxYTopLeft))  \(hex)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        (infoText as NSString).draw(at: CGPoint(x: cardRect.minX + 10, y: cardRect.minY + 10), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawDimensionPill(globalRect: CGRect, localRect: CGRect, suffix: String?) {
        let pointW = max(1, Int(globalRect.width.rounded()))
        let pointH = max(1, Int(globalRect.height.rounded()))
        let pixelW = max(1, Int((globalRect.width * backingScaleFactor).rounded()))
        let pixelH = max(1, Int((globalRect.height * backingScaleFactor).rounded()))
        var label = badgeFormatter(pointW, pointH, pixelW, pixelH)
        if let suffix, !suffix.isEmpty {
            label += " · \(suffix)"
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = (label as NSString).size(withAttributes: attrs)
        let pillWidth = textSize.width + 16
        let pillHeight = textSize.height + 8
        let pillX = min(max(8, localRect.minX), max(8, bounds.width - pillWidth - 8))
        let pillY = localRect.maxY + 8 + pillHeight <= bounds.height - 8
            ? localRect.maxY + 8
            : max(8, localRect.minY - pillHeight - 8)
        let pillRect = CGRect(x: pillX, y: pillY, width: pillWidth, height: pillHeight)
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillHeight / 2, yRadius: pillHeight / 2)
        NSColor(srgbRed: 0.04, green: 0.09, blue: 0.08, alpha: 0.88).setFill()
        pillPath.fill()
        (label as NSString).draw(at: CGPoint(x: pillRect.minX + 8, y: pillRect.minY + 4), withAttributes: attrs)
    }

    private func sampledHexColor(atGlobalPoint globalPoint: CGPoint) -> String? {
        guard let frozenFrame, let window, window.frame.contains(globalPoint) else { return nil }
        let localPt = convert(window.convertPoint(fromScreen: globalPoint), from: nil)
        let pxX = max(0, min(frozenFrame.width - 1, Int((localPt.x * backingScaleFactor).rounded())))
        let pxY = max(0, min(frozenFrame.height - 1, Int(((bounds.height - localPt.y) * backingScaleFactor).rounded())))
        guard let pixel = frozenFrame.cropping(to: CGRect(x: pxX, y: pxY, width: 1, height: 1)) else { return nil }
        var rgba: [UInt8] = [0, 0, 0, 255]
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        rgba.withUnsafeMutableBytes { ptr in
            if let base = ptr.baseAddress,
               let ctx = CGContext(
                   data: base, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                   space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
               ) {
                ctx.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
        }
        return String(format: "#%02X%02X%02X", rgba[0], rgba[1], rgba[2])
    }

    private func convertGlobalToLocal(_ globalRect: CGRect, clipped: Bool = true) -> CGRect? {
        guard let window else { return nil }
        let windowRect = window.convertFromScreen(globalRect)
        let converted = convert(windowRect, from: nil)
        let local = clipped ? converted.intersection(bounds) : converted
        return local.isNull ? nil : local
    }

    private func globalPoint(for event: NSEvent) -> CGPoint? {
        guard let window else { return nil }
        return window.convertPoint(toScreen: event.locationInWindow)
    }
}

private final class CaptureSelectionOverlayCanvasView: NSView {
    var drawHandler: (@MainActor () -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawHandler?()
    }
}

/// Recovery prompt panel using `PermissionExplainer` when Screen Recording permission is required.
final class CapturePermissionWindow: JadeUtilityPanel, NSWindowDelegate {
    private let onDismissHandler: @MainActor () -> Void
    private var dismissedExplicitly = false
    private let portalCoordinator = JadeWindowPortalCoordinator()
    private var usesPortalTransition = false

    init(
        permissionState: PermissionState,
        localize: @escaping (String) -> String,
        onRequestPermission: @escaping @MainActor () -> Void,
        onOpenSystemSettings: @escaping @MainActor () -> Void,
        onRecheck: @escaping @MainActor () -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.onDismissHandler = onDismiss
        let title = localize("capture.permission.title")
        super.init(title: title, size: CGSize(width: 490, height: 330))
        animationBehavior = .none
        delegate = self

        let statusKey: String
        switch permissionState {
        case .granted:
            statusKey = "capture.permission.status.granted"
        case .notDetermined:
            statusKey = "capture.permission.status.notDetermined"
        case .denied, .revoked:
            statusKey = "capture.permission.status.denied"
        }

        let model = PermissionExplainerModel(
            permissionTitle: title,
            purposeText: localize("capture.permission.purpose"),
            dataScopeText: localize("capture.permission.dataScope"),
            state: permissionState
        )

        let targetSize = frame.size
        contentViewController = JadePortalHostingContainerController(
            rootView: JadeUtilityWindowContent(
                title: title,
                closeTitle: localize("component.action.cancel"),
                onClose: { [weak self] in self?.performClose(nil) }
            ) {
                PermissionExplainer(
                    model: model,
                    statusText: localize(statusKey),
                    requestTitle: localize("component.permission.request"),
                    openSettingsTitle: localize("component.permission.openSettings"),
                    recheckTitle: localize("component.permission.recheck"),
                    onRequestPermission: onRequestPermission,
                    onOpenSystemSettings: onOpenSystemSettings,
                    onRecheck: onRecheck
                )
                .padding(JadeSpacing.md)
            }
            .onExitCommand { [weak self] in self?.performClose(nil) }
        )
        setContentSize(targetSize)
    }

    func presentWithPortal(source: WindowLaunchSource = .fallback(id: "capture.permission")) {
        usesPortalTransition = true
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        portalCoordinator.present(
            window: self,
            source: source,
            activate: true,
            rhythm: JadeMotion.currentRhythm,
            reduceMotion: reduceMotion
        )
    }

    func suppressDismissOnClose() {
        dismissedExplicitly = true
        usesPortalTransition = false
        portalCoordinator.cancelImmediate(for: self, approveFinalClose: true)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard usesPortalTransition, isVisible else { return true }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        return portalCoordinator.interceptClose(
            window: sender,
            rhythm: JadeMotion.currentRhythm,
            reduceMotion: reduceMotion
        ) { [weak sender] in
            sender?.close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        portalCoordinator.forget(window: self)
        guard !dismissedExplicitly else { return }
        dismissedExplicitly = true
        onDismissHandler()
    }
}
