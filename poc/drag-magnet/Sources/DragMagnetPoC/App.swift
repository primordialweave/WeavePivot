import AppKit
import MagnetDomain

struct Options {
    var smoke = false
    /// Adds one check that must fail, to prove a failed check reaches the exit code.
    var negativeControl = false
    /// Limits the band to the island's own width instead of the whole top edge.
    var islandZone = false
    /// Leaves the foreground wherever a drop puts it, to compare against the default.
    var noHandBack = false
    /// What to try against activation by a hovering drag: one per drag, in rotation.
    var remedies: [ActivationRemedy] = [.afterDrag]

    static func parse(_ arguments: [String]) -> Options {
        var options = Options()
        for argument in arguments.dropFirst() {
            switch argument {
            case "--smoke": options.smoke = true
            case "--negative-control": options.negativeControl = true
            case "--island-zone": options.islandZone = true
            case "--no-handback": options.noHandBack = true
            default:
                // `--remedy=ABC` rotates through the three; `--remedy=B` uses one.
                guard argument.hasPrefix("--remedy=") else { break }
                let list = argument.dropFirst("--remedy=".count).compactMap { ActivationRemedy(rawValue: String($0)) }
                if !list.isEmpty { options.remedies = list }
            }
        }
        return options
    }
}

private let firstRecordAt = ProcessInfo.processInfo.systemUptime

func emit(_ fields: [String: Any]) {
    var fields = fields
    // Milliseconds since the first record. The second real run could not tell how long
    // each drag had hovered, because only a few records carried any time at all.
    fields["t"] = ((ProcessInfo.processInfo.systemUptime - firstRecordAt) * 1000).rounded()
    guard let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]),
          let line = String(data: data, encoding: .utf8) else { return }
    print(line)
    fflush(stdout)
}

func cpuSeconds() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
        + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
}

/// Fixed-size transparent panel anchored to the top edge. Never key, never main.
final class MagnetPanel: NSPanel {
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = true
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// AppKit would otherwise push the frame below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Placeholder outline, not the island of the design spec: this experiment is about
/// noticing the drag and catching the drop, not about looks.
final class DropView: NSView {
    var isOpen = false { didSet { needsDisplay = true } }
    var isHovered = false { didSet { needsDisplay = true } }
    /// Which remedy the drag in progress runs under, so a person can say which one looked wrong.
    var remedyMark: String? { didSet { needsDisplay = true } }
    /// The camera gap in view coordinates.
    var restingRect = CGRect.zero
    // The decisions live in the coordinator, where the automated checks can reach them.
    var entered: () -> Bool = { false }
    var exited: () -> Void = {}
    var canAccept: () -> Bool = { false }
    var dropped: (_ items: Int, _ hasFileURL: Bool) -> Bool = { _, _ in false }
    var ended: () -> Void = {}

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        guard isOpen else {
            NSBezierPath(rect: restingRect).fill()
            return
        }
        let b = bounds.insetBy(dx: 1, dy: 1)
        let radius: CGFloat = 14
        let path = NSBezierPath()
        path.move(to: CGPoint(x: b.maxX, y: bounds.maxY))
        path.line(to: CGPoint(x: b.maxX, y: b.minY + radius))
        path.appendArc(withCenter: CGPoint(x: b.maxX - radius, y: b.minY + radius), radius: radius,
                       startAngle: 0, endAngle: 270, clockwise: true)
        path.line(to: CGPoint(x: b.minX + radius, y: b.minY))
        path.appendArc(withCenter: CGPoint(x: b.minX + radius, y: b.minY + radius), radius: radius,
                       startAngle: 270, endAngle: 180, clockwise: true)
        path.line(to: CGPoint(x: b.minX, y: bounds.maxY))
        path.fill()
        // Sides and bottom only, so the edge that meets the notch stays pure black.
        let celadon = NSColor(red: 0x67 / 255, green: 0xD0 / 255, blue: 0xB1 / 255, alpha: isHovered ? 1 : 0.55)
        celadon.setStroke()
        path.lineWidth = isHovered ? 2 : 1
        path.stroke()
        if let remedyMark {
            let mark = NSAttributedString(string: remedyMark, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold), .foregroundColor: celadon.withAlphaComponent(1)])
            // Below the camera gap, in the part that hangs under the menu bar.
            mark.draw(at: CGPoint(x: b.midX - mark.size().width / 2, y: b.minY + 10))
        }
    }

    // MARK: NSDraggingDestination. Only counts and type presence are ever looked at.

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { entered() ? .copy : [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { canAccept() ? .copy : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { exited() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { canAccept() }

    /// Accepts as a copy and does nothing with it: no file is read, moved or opened.
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let board = sender.draggingPasteboard
        return dropped(board.pasteboardItems?.count ?? 0, board.types?.contains(.fileURL) == true)
    }

    /// Sent when a drag that touched this view is over, wherever it ended.
    override func draggingEnded(_ sender: NSDraggingInfo) { ended() }
}

/// What is known about the press in progress. Reported when it ends.
struct PressFacts {
    var monitorDownCount: Int?
    var monitorDragged = 0
    var monitorSawUp = false
    var approaches = 0
    var enteredTarget = false
    var dropped = false
    var reportedPressNearTop = false
    var baseline: Int?
    var hasFilePromise = false
    var typeCount = 0
    /// The pointer was inside the open target's frame at some sample of a file drag.
    var pointerWasOverTarget = false
    /// Smallest distance from the top edge sampled while a drag was in progress.
    var closestDistance: CGFloat?
}

@MainActor
final class MagnetCoordinator {
    let panel: MagnetPanel
    let view: DropView
    let zone: MagnetZone
    let hasNotch: Bool
    private let pasteboard: NSPasteboard
    private let handBackEnabled: Bool
    private(set) var detector = DragApproachDetector()
    private var activation = ActivationGuard()
    /// Tried one per drag, in order. Setting it restarts the rotation.
    var remedies: [ActivationRemedy] { didSet { dragCount = 0 } }
    private var dragCount = 0
    private(set) var remedy = ActivationRemedy.afterDrag
    private(set) var policyProhibited = false
    private var policyGeneration = 0
    /// How long after a drag the app stays unable to activate. A starting value.
    static let policyRestoreDelay: TimeInterval = 1.5
    private var timer: Timer?
    private var interval: TimeInterval = 0
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var press = PressFacts()
    private static let promiseTypes = Set(NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })

    /// How long a drag that ended over the target may still deliver its drop. A starting value.
    static let dropGrace: TimeInterval = 0.5
    /// Set while the button reads as up over the target but the drop has not arrived yet.
    private var pendingEnd: (fields: [String: Any], since: TimeInterval)?
    private var graceTimer: Timer?
    private var followUps: [Timer] = []
    var isWaitingForDrop: Bool { pendingEnd != nil }

    // When the latest drag touched the target, so an activation can be placed against it.
    private var lastEnteredAt: TimeInterval?
    private var lastButtonUpAt: TimeInterval?
    private var lastDropAt: TimeInterval?
    /// Where the foreground was handed back to. Compared against, never logged.
    private var returnedTo: pid_t?
    /// The app in front when the current drag first came near. Compared against, never logged.
    private var approachFront: pid_t?
    private(set) var handBackRequests = 0

    // Seams for the automated checks, which must not touch the real desktop.
    var frontmostPID: @MainActor () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    var buttonIsDown: @MainActor () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 }
    var isAppActive: @MainActor () -> Bool = { NSApp.isActive }
    /// `true` forbids activation, `false` goes back to the accessory policy the app launched with.
    var setPolicyProhibited: @MainActor (Bool) -> Bool = { NSApp.setActivationPolicy($0 ? .prohibited : .accessory) }
    var requestHandBack: @MainActor (pid_t) -> Bool = { pid in
        guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else { return false }
        // Cooperative activation: this app gives the foreground up, the other one takes it.
        NSApp.yieldActivation(to: app)
        return app.activate(from: .current, options: [])
    }

    init?(options: Options, pasteboard: NSPasteboard) {
        guard let screen = NSScreen.screens.first(where: { MagnetCoordinator.cameraGap($0) != nil })
                ?? NSScreen.main ?? NSScreen.screens.first,
              screen.frame.size.width > 0, screen.frame.size.height > 0 else { return nil }
        let frame = screen.frame
        let gap = MagnetCoordinator.cameraGap(screen)
        hasNotch = gap != nil
        let safeTop = gap == nil ? 32 : screen.safeAreaInsets.top
        let gapMinX = gap?.lowerBound ?? frame.midX - 92.5
        let gapMaxX = gap?.upperBound ?? frame.midX + 92.5
        // Whole-point outer frame; the half-point gap edges are drawn inside it (see HANDOFF 1.2).
        let minX = (gapMinX - 36).rounded(.down)
        let maxX = (gapMaxX + 36).rounded(.up)
        let height = (safeTop + 44).rounded(.up)
        let target = CGRect(x: minX, y: frame.maxY - height, width: maxX - minX, height: height)
        zone = MagnetZone(screenFrame: frame,
                          horizontalRange: options.islandZone ? (frame.midX - 230)...(frame.midX + 230) : nil)
        self.pasteboard = pasteboard
        handBackEnabled = !options.noHandBack
        remedies = options.remedies.isEmpty ? [.afterDrag] : options.remedies
        panel = MagnetPanel(frame: target)
        view = DropView(frame: CGRect(origin: .zero, size: target.size))
        view.restingRect = CGRect(x: gapMinX - minX, y: height - safeTop, width: gapMaxX - gapMinX, height: safeTop)
        view.registerForDraggedTypes([.fileURL])
        panel.contentView = view
        panel.setFrame(target, display: false)
        panel.orderFrontRegardless()
        view.entered = { [weak self] in self?.targetEntered() ?? false }
        view.exited = { [weak self] in self?.targetExited() }
        view.canAccept = { [weak self] in self?.view.isOpen ?? false }
        view.dropped = { [weak self] items, hasFileURL in self?.targetDropped(items: items, hasFileURL: hasFileURL) ?? false }
        view.ended = { [weak self] in self?.targetSessionEnded() }
    }

    /// The camera gap is trusted only when both auxiliary areas are reported.
    static func cameraGap(_ screen: NSScreen) -> ClosedRange<CGFloat>? {
        guard screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea, right.minX > left.maxX else { return nil }
        return left.maxX...right.minX
    }

    private func uptime() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: Real input

    func startWatching() {
        // Mouse monitoring needs no permission. Key monitoring would, and is not used.
        // The poll below is what drives the detector; these only tell whether an
        // event-driven version could replace it.
        func watch(_ mask: NSEvent.EventTypeMask, _ body: @escaping @MainActor (MagnetCoordinator) -> Void) {
            let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                MainActor.assumeIsolated { if let self { body(self) } }
            }
            if let monitor { monitors.append(monitor) }
        }
        watch(.leftMouseDown) {
            $0.press.monitorDownCount = $0.pasteboard.changeCount
            $0.press.monitorDragged = 0
            $0.press.monitorSawUp = false
        }
        watch(.leftMouseDragged) { $0.press.monitorDragged += 1 }
        watch(.leftMouseUp) { $0.press.monitorSawUp = true }
        for (name, active) in [(NSApplication.didBecomeActiveNotification, true), (NSApplication.didResignActiveNotification, false)] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.appActivityChanged(active: active) }
            })
        }
        schedule(MagnetSampling.interval(primaryButtonDown: false))
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        graceTimer?.invalidate()
        graceTimer = nil
        followUps.forEach { $0.invalidate() }
        followUps = []
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        if policyProhibited { _ = setPolicyProhibited(false) }
        panel.orderOut(nil)
    }

    private func schedule(_ wanted: TimeInterval) {
        guard wanted != interval else { return }
        interval = wanted
        timer?.invalidate()
        let next = Timer(timeInterval: wanted, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        next.tolerance = wanted * 0.2
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func after(_ delay: TimeInterval, _ body: @escaping @MainActor (MagnetCoordinator) -> Void) {
        followUps.removeAll { !$0.isValid }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self { body(self) } }
        }
        RunLoop.main.add(timer, forMode: .common)
        followUps.append(timer)
    }

    private func tick() {
        let down = buttonIsDown()
        process(DragSample(time: uptime(), primaryButtonDown: down,
                           pointer: NSEvent.mouseLocation, changeCount: pasteboard.changeCount))
        schedule(MagnetSampling.interval(primaryButtonDown: down))
    }

    // MARK: Detection. Also the injection point for automated checks.

    func process(_ sample: DragSample) {
        if sample.primaryButtonDown, pendingEnd != nil { finishEnd(order: "next-press-began") }
        let events = detector.process(sample, zone: zone) {
            // Type names only. No item is read.
            let types = pasteboard.types ?? []
            press.hasFilePromise = types.contains { Self.promiseTypes.contains($0) }
            press.typeCount = types.count
            return types.contains(.fileURL)
        }
        if detector.phase != .idle { press.baseline = detector.baseline ?? press.baseline }
        if detector.phase == .draggingFiles || detector.phase == .draggingOther {
            let distance = zone.distanceFromTop(sample.pointer)
            press.closestDistance = min(press.closestDistance ?? distance, distance)
        }
        if detector.phase == .draggingFiles, view.isOpen, panel.frame.contains(sample.pointer) {
            press.pointerWasOverTarget = true
        }
        if detector.phase == .pressed, !press.reportedPressNearTop, zone.contains(sample.pointer, alreadyInside: false) {
            press.reportedPressNearTop = true
            emit(["event": "pressNearTopWithoutDrag", "distance": Double(zone.distanceFromTop(sample.pointer)).rounded(),
                  "monitorSawDown": press.monitorDownCount != nil, "monitorDraggedEventsSoFar": press.monitorDragged])
        }
        handle(events, pointer: sample.pointer, sessionOver: false)
        // A press that never became a drag ends without an event.
        if !sample.primaryButtonDown, pendingEnd == nil {
            setOpen(false)
            press = PressFacts()
        }
    }

    private func handle(_ events: [DragMagnetEvent], pointer: CGPoint?, sessionOver: Bool) {
        for event in events {
            switch event {
            case .approached:
                press.approaches += 1
                // The app to return to is the one in front when this drag first came near.
                if press.approaches == 1 {
                    remedy = remedies[dragCount % remedies.count]
                    dragCount += 1
                    view.remedyMark = remedies.count > 1 ? remedy.rawValue : nil
                    approachFront = frontmostPID()
                    activation.dragApproached(frontmost: approachFront, selfPID: getpid())
                    // An earlier drag's target must never be reused for this one.
                    returnedTo = nil
                    // Before the panel starts taking the mouse, so no hover is ever seen under the old policy.
                    if remedy == .prohibit { setProhibited(true) }
                }
                setOpen(true)
                var fields: [String: Any] = ["event": "approached", "frontmostIsSelf": frontmostPID() == getpid(),
                                             "remedy": remedy.rawValue, "policyProhibited": policyProhibited,
                                             "appIsActive": isAppActive(), "panelIsKey": panel.isKeyWindow]
                if let pointer {
                    fields["distance"] = Double(zone.distanceFromTop(pointer)).rounded()
                    fields["xFraction"] = (Double((pointer.x - zone.screenFrame.minX) / zone.screenFrame.width) * 100).rounded() / 100
                }
                emit(fields)
            case .retreated:
                if !view.isHovered { setOpen(false) }
                emit(["event": "retreated", "stillOverTarget": view.isHovered])
            case .ended(let kind):
                let now = uptime()
                if !sessionOver { lastButtonUpAt = now }
                var fields: [String: Any] = [
                    "event": "dragEnded", "kind": kind.rawValue, "approaches": press.approaches,
                    "remedy": press.approaches > 0 ? remedy.rawValue : NSNull(),
                    "hasFilePromise": press.hasFilePromise, "typeCount": press.typeCount,
                    "pointerWasOverTarget": press.pointerWasOverTarget,
                    "monitorSawDown": press.monitorDownCount != nil, "monitorDraggedEvents": press.monitorDragged,
                    "monitorSawUp": press.monitorSawUp,
                    // Would a baseline taken in the mouse-down monitor have matched the polled one?
                    "monitorBaselineMatchesPoll": press.monitorDownCount != nil && press.monitorDownCount == press.baseline]
                if let closest = press.closestDistance { fields["closestDistance"] = Double(closest).rounded() }
                pendingEnd = (fields, now)
                if sessionOver {
                    // The session's last callback has arrived, so no drop can follow.
                    finishEnd(order: press.dropped ? "drop-before-button-up" : "session-ended-without-drop")
                } else if view.isHovered, !press.dropped {
                    // The button can read as up before AppKit has delivered the drop.
                    // Closing now would refuse a drop the user has already made.
                    let grace = Timer(timeInterval: Self.dropGrace, repeats: false) { [weak self] _ in
                        MainActor.assumeIsolated { self?.finishEnd(order: "no-drop-within-grace") }
                    }
                    RunLoop.main.add(grace, forMode: .common)
                    graceTimer = grace
                } else {
                    finishEnd(order: press.dropped ? "drop-before-button-up" : "no-drop")
                }
            }
        }
    }

    private func finishEnd(order: String) {
        guard var end = pendingEnd else { return }
        pendingEnd = nil
        graceTimer?.invalidate()
        graceTimer = nil
        let now = uptime()
        end.fields["enteredTarget"] = press.enteredTarget
        end.fields["dropped"] = press.dropped
        end.fields["dropOrder"] = order
        end.fields["waitedForDropMs"] = ((now - end.since) * 1000).rounded()
        emit(end.fields)
        let touched = press.enteredTarget || press.dropped
        setOpen(false)
        press = PressFacts()
        let target = activation.dragFinished(at: now, touchedTarget: touched)
        if handBackEnabled, let target { handBack(to: target, when: "drag-finished") }
        if policyProhibited {
            // A drop may still try to activate the app a moment after it lands.
            let generation = policyGeneration
            after(Self.policyRestoreDelay) { if $0.policyGeneration == generation { $0.setProhibited(false) } }
        }
    }

    /// Every call counts as a new generation, so a restore scheduled by an earlier drag
    /// cannot lift the policy under a later one.
    private func setProhibited(_ on: Bool) {
        policyGeneration += 1
        guard policyProhibited != on else { return }
        let accepted = setPolicyProhibited(on)
        if accepted { policyProhibited = on }
        emit(["event": "policy", "prohibited": on, "accepted": accepted])
    }

    private func setOpen(_ open: Bool) {
        guard view.isOpen != open else { return }
        view.isOpen = open
        if !open { view.isHovered = false }
        // Assumed, not established here: a window that ignores the mouse is skipped as a drag
        // destination too. `draggingEnteredWhileClosed` in the log would show otherwise.
        panel.ignoresMouseEvents = !open
    }

    // MARK: Foreground. Taking a drop made this app active in the first real run.

    /// Called by the notification observers, and directly by the automated checks.
    func appActivityChanged(active: Bool) {
        let now = uptime()
        func ms(_ since: TimeInterval?) -> Any { since.map { ((now - $0) * 1000).rounded() } ?? NSNull() }
        let inDrag = detector.phase == .draggingFiles || pendingEnd != nil
        emit(["event": active ? "becameActive" : "resignedActive", "phase": detector.phase.rawValue,
              "dragInProgress": inDrag, "isOpen": view.isOpen, "msSinceEntered": ms(lastEnteredAt),
              "msSinceButtonUp": ms(lastButtonUpAt), "msSinceDrop": ms(lastDropAt),
              "remedy": remedy.rawValue, "policyProhibited": policyProhibited, "buttonDown": buttonIsDown(),
              "menuBarOwnerIsSelf": NSWorkspace.shared.menuBarOwningApplication?.processIdentifier == getpid()])
        guard active else { return }
        // What the person in front of the screen would see a quarter of a second in.
        after(0.25) { emit($0.foregroundFacts("whileActive")) }
        guard let target = activation.becameActive(at: now, dragInProgress: inDrag, atOnce: remedy == .atOnce),
              handBackEnabled else { return }
        handBack(to: target, when: inDrag ? "during-drag" : "on-activation")
    }

    /// Asks a moment later, so the request is not made from inside the drop callbacks.
    private func handBack(to pid: pid_t, when: String) {
        returnedTo = pid
        after(0.05) {
            guard $0.isAppActive() else {
                emit(["event": "handBack", "when": when, "skipped": "not-active"])
                return
            }
            $0.handBackRequests += 1
            emit(["event": "handBack", "when": when, "requestAllowed": $0.requestHandBack(pid)])
        }
    }

    private func foregroundFacts(_ event: String) -> [String: Any] {
        let front = frontmostPID()
        return ["event": event, "appIsActive": isAppActive(), "panelIsKey": panel.isKeyWindow,
                "frontmostIsSelf": front == getpid(),
                // `null` when there is nothing to compare against. One field used to read
                // `false` both for "it moved" and for "no hand-back was made".
                "frontmostIsApproachFront": approachFront.map { front == $0 } ?? NSNull(),
                "handedBackThisDrag": returnedTo != nil, "policyProhibited": policyProhibited,
                "menuBarOwnerIsSelf": NSWorkspace.shared.menuBarOwningApplication?.processIdentifier == getpid(),
                "isOpen": view.isOpen, "handBackRequests": handBackRequests]
    }

    // MARK: Drop target. Called by the view for a real drag, and directly by the automated checks.

    func targetEntered() -> Bool {
        guard view.isOpen else {
            emit(["event": "draggingEnteredWhileClosed", "panelIgnoresMouse": panel.ignoresMouseEvents])
            return false
        }
        view.isHovered = true
        press.enteredTarget = true
        lastEnteredAt = uptime()
        emit(["event": "draggingEntered", "panelIsKey": panel.isKeyWindow, "appIsActive": isAppActive()])
        return true
    }

    func targetExited() {
        view.isHovered = false
        emit(["event": "draggingExited", "buttonDown": buttonIsDown()])
        if !detector.isNear, pendingEnd == nil { setOpen(false) }
    }

    func targetDropped(items: Int, hasFileURL: Bool) -> Bool {
        guard view.isOpen else { return false }
        press.dropped = true
        view.isHovered = false
        lastDropAt = uptime()
        emit(["event": "dropReceived", "items": items, "hasFileURL": hasFileURL, "buttonAlreadyUp": pendingEnd != nil,
              "panelIsKey": panel.isKeyWindow, "appIsActive": isAppActive()])
        if pendingEnd != nil { finishEnd(order: "button-up-before-drop") }
        // Where the foreground ends up, once the source app has finished its side of the drag.
        after(0.5) {
            var facts = $0.foregroundFacts("afterDrop")
            if $0.handBackEnabled, $0.isAppActive(), let pid = $0.returnedTo {
                // Still in front after the first request. One more try, then report whatever holds.
                $0.handBackRequests += 1
                facts["retryRequestAllowed"] = $0.requestHandBack(pid)
            }
            emit(facts)
        }
        after(1.2) { emit($0.foregroundFacts("afterDropFinal")) }
        return true
    }

    /// The system's last word on a drag that touched this target, wherever it ended.
    func targetSessionEnded() {
        emit(["event": "sessionEndedCallback", "buttonDown": buttonIsDown(), "phase": detector.phase.rawValue,
              "enteredTarget": press.enteredTarget, "dropped": press.dropped, "waitingForDrop": pendingEnd != nil])
        view.isHovered = false
        if pendingEnd != nil {
            // Released over the target, and the session is over without a drop.
            finishEnd(order: "session-ended-without-drop")
            return
        }
        handle(detector.sessionEnded(), pointer: nil, sessionOver: true)
    }
}

@main
@MainActor
enum DragMagnetPoCApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate(options: Options.parse(CommandLine.arguments))
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
        exit(delegate.exitCode)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let options: Options
    private var coordinator: MagnetCoordinator?
    private var statusItem: NSStatusItem?
    var exitCode: Int32 = 0

    init(options: Options) { self.options = options }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if options.smoke {
            Task {
                exitCode = await SmokeHarness.run(options) ? 0 : 1
                finish()
            }
            return
        }
        let drag = NSPasteboard(name: .drag)
        guard let coordinator = MagnetCoordinator(options: options, pasteboard: drag) else {
            emit(["error": "no-usable-display"])
            exitCode = 2
            finish()
            return
        }
        self.coordinator = coordinator
        emit(["mode": coordinator.hasNotch ? "notch" : "no-notch", "panelFrame": NSStringFromRect(coordinator.panel.frame),
              "screenFrame": NSStringFromRect(coordinator.zone.screenFrame), "level": coordinator.panel.level.rawValue,
              "enterDistance": Double(coordinator.zone.enterDistance), "leaveDistance": Double(coordinator.zone.leaveDistance),
              "zone": options.islandZone ? "island-width" : "full-width",
              "handBack": !options.noHandBack, "launchedActive": NSApp.isActive,
              "remedies": options.remedies.map(\.rawValue).joined(),
              // Whether this process may listen to input events. Asking does not prompt.
              "listenEventAccess": CGPreflightListenEventAccess(),
              "dragPasteboardAccessBehavior": drag.accessBehavior.rawValue,
              // The drag pasteboard keeps what the last drag put there. Type names only, read once.
              "staleFileURLOnDragPasteboard": drag.types?.contains(.fileURL) == true,
              "dragPasteboardTypeCount": drag.types?.count ?? 0])
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let symbol = NSImage(systemSymbolName: "arrow.up.to.line", accessibilityDescription: "Drag magnet PoC")
        item.button?.image = symbol
        // Without an image the item would be invisible, and with it the only way to quit.
        if symbol == nil { item.button?.title = "磁吸" }
        emit(["statusItemHasImage": symbol != nil])
        let menu = NSMenu()
        menu.addItem(withTitle: "退出 / Quit", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
        statusItem = item
        coordinator.startWatching()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) { cleanUp() }

    private func cleanUp() {
        coordinator?.stop()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    /// `terminate` would exit 0 before `main` can return the check status.
    private func finish() {
        cleanUp()
        NSApp.stop(nil)
        if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(wake, atStart: false)
        }
    }
}
