import AppKit
import NotchDomain
import SwiftUI

@MainActor
final class IslandWindowCoordinator: NSObject, ObservableObject, NSWindowDelegate {
    @Published private(set) var machine = IslandStateMachine()
    @Published private(set) var placement: IslandPlacement?
    @Published var forceDetached = false
    @Published private(set) var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    @Published private(set) var reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    let panel: IslandPanel
    let automated: Bool
    private(set) var host: TrackingHostingView!
    private var hoverTimer: Task<Void, Never>?
    private var completionTimer: Task<Void, Never>?
    private var hoverGeneration: UInt64?
    private var completionGeneration: UInt64?
    private var hoverPending = false
    private var simulatedTasks: [UUID: Task<Void, Never>] = [:]
    private var observations: [(NotificationCenter, NSObjectProtocol)] = []
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var localPointerMonitor: Any?
    private var globalPointerMonitor: Any?
    private var stopped = false

    init(automated: Bool = false) {
        self.automated = automated
        panel = IslandPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        super.init()
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        // Injected smoke events must not race real desktop mouse events. Manual
        // mode keeps normal input; smoke does not certify physical hit testing.
        panel.ignoresMouseEvents = automated
        panel.title = L10n.text("island.title")
        panel.setAccessibilityLabel(L10n.text("island.title"))
        panel.delegate = self
        panel.escape = { [weak self] in self?.send(.escape) }
        host = TrackingHostingView(rootView: IslandView(model: self))
        if #available(macOS 13.0, *) { host.sizingOptions = [] }
        host.pointerEntered = { [weak self] in
            guard let self, !self.automated else { return }
            self.updatePointerPresence()
        }
        host.pointerExited = { [weak self] in
            guard let self, !self.automated else { return }
            self.updatePointerPresence()
        }
        panel.contentView = host
        observe(NSApplication.didChangeScreenParametersNotification, center: .default)
        observe(NSWorkspace.activeSpaceDidChangeNotification, center: NSWorkspace.shared.notificationCenter)
        observe(NSWorkspace.didWakeNotification, center: NSWorkspace.shared.notificationCenter)
        observe(NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                center: NSWorkspace.shared.notificationCenter)
        if !automated {
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                if event.window !== self?.panel { self?.send(.outsideClick) }
                return event
            }
            // Mouse only. No global keyboard monitoring or permission request.
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.send(.outsideClick)
            }
            // Event-driven bridge for the logical camera band, where the system
            // menu/cutout can prevent the hosting view receiving pointer tracking.
            // Coordinates are only used for hit testing, never logged or retained.
            localPointerMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
                self?.updatePointerPresence()
                return event
            }
            globalPointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
                self?.updatePointerPresence()
            }
        }
        refreshDisplay(animated: false)
        ManualValidationLog.environment(machine, placement: placement)
    }

    private func updatePointerPresence() {
        guard !stopped, !automated, panel.isVisible else { return }
        var hitRect = panel.frame
        if let content = placement?.restingContentRect,
           machine.presentation == .dormant || machine.presentation == .awake {
            hitRect = CGRect(x: panel.frame.minX + content.minX, y: panel.frame.minY,
                             width: content.width, height: content.height)
        }
        let inside = NSMouseInRect(NSEvent.mouseLocation, hitRect, false)
        if inside != machine.pointerInside { send(inside ? .pointerEntered : .pointerExited) }
    }

    private func observe(_ name: Notification.Name, center: NotificationCenter) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                self.reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
                self.refreshDisplay(animated: false)
                ManualValidationLog.workspace(name.rawValue, model: self.machine, placement: self.placement)
            }
        }
        observations.append((center, token))
    }

    func send(_ event: IslandEvent, animated: Bool = true) {
        guard !stopped else { return }
        let before = machine
        // A cancelled timer may already have queued its callback. Reject it before
        // changing adapter bookkeeping, not only inside the pure state machine.
        switch event {
        case .hoverElapsed(let generation), .completionElapsed(let generation):
            guard generation == machine.generation else { return }
        default: break
        }
        switch event {
        case .pointerEntered: hoverPending = true
        case .pointerExited, .invoke, .expand, .escape, .outsideClick, .dragEntered, .hoverElapsed:
            hoverPending = false
        default: break
        }
        machine.send(event)
        refreshDisplay(animated: animated)
        ManualValidationLog.event(event, before: before, model: machine, placement: placement, actualFrame: panel.frame)
    }

    private func reconcileTimers() {
        if hoverPending && machine.presentation == .dormant && machine.pointerInside
            && !machine.dragActive && !machine.childIsPresented && !machine.hasKeyboardFocus {
            let generation = machine.generation
            if hoverGeneration != generation {
                hoverTimer?.cancel()
                hoverGeneration = generation
                hoverTimer = Task { [weak self] in
                    do { try await Task.sleep(nanoseconds: MotionTokens.hoverWake) } catch { return }
                    self?.send(.hoverElapsed(generation: generation))
                }
            }
        } else {
            hoverTimer?.cancel()
            hoverTimer = nil
            hoverGeneration = nil
        }
        if machine.presentation == .result && !machine.pointerInside && !machine.hasKeyboardFocus
            && !machine.dragActive && !machine.childIsPresented {
            let generation = machine.generation
            if completionGeneration != generation {
                completionTimer?.cancel()
                completionGeneration = generation
                completionTimer = Task { [weak self] in
                    do { try await Task.sleep(nanoseconds: MotionTokens.completionHold) } catch { return }
                    self?.send(.completionElapsed(generation: generation))
                }
            }
        } else {
            completionTimer?.cancel()
            completionTimer = nil
            completionGeneration = nil
        }
    }

    func invoke(expanded: Bool = false) {
        send(.invoke)
        if expanded { send(.expand) }
        guard let placement, !placement.frame.isEmpty, panel.isVisible else { return }
        // Explicit invocation can make the nonactivating panel key; passive events never do.
        panel.makeKeyAndOrderFront(nil)
    }

    func toggleDetached() {
        forceDetached.toggle()
        refreshDisplay(animated: false)
        ManualValidationLog.workspace("detachedModeToggled", model: machine, placement: placement)
    }

    func simulateTask(fail: Bool = false) {
        let id = UUID()
        send(.taskStarted(id))
        simulatedTasks[id] = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
            self?.send(fail ? .taskFailed(id) : .taskCompleted(id))
            self?.simulatedTasks[id] = nil
        }
    }

    func cancelTasks() {
        for (id, task) in simulatedTasks {
            task.cancel()
            send(.taskCancelled(id))
        }
        simulatedTasks.removeAll()
    }

    func geometry(for screen: NSScreen) -> DisplayGeometry {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return DisplayGeometry(id: number?.uint32Value ?? 0, frame: screen.frame,
                               visibleFrame: screen.visibleFrame, safeAreaTop: screen.safeAreaInsets.top,
                               scale: screen.backingScaleFactor,
                               auxiliaryTopLeft: screen.auxiliaryTopLeftArea,
                               auxiliaryTopRight: screen.auxiliaryTopRightArea)
    }

    func refreshDisplay(animated: Bool) {
        guard !stopped else { return }
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens.first else {
            panel.orderOut(nil)
            return
        }
        let geometry = geometry(for: screen)
        if machine.displayID != geometry.id { machine.send(.screenChanged(geometry.id)) }
        let next = geometry.placement(for: machine.presentation, forceDetached: forceDetached)
        placement = next
        guard !next.frame.isEmpty, !next.frame.isNull, !next.frame.isInfinite else {
            panel.approvedNotchRestingFrame = nil
            panel.orderOut(nil)
            reconcileTimers()
            return
        }
        let resting = machine.presentation == .dormant || machine.presentation == .awake
        panel.approvedNotchRestingFrame = resting && next.mode == .notchAdjacent ? next.frame : nil
        let level: NSWindow.Level = resting && next.mode == .notchAdjacent ? .statusBar : .floating
        if panel.level != level { panel.level = level }
        let duration = MotionTokens.duration(for: machine.presentation,
                                             reduced: reduceMotion || !animated,
                                             dragging: machine.dragActive)
        // AppKit rounds some window origins. Do not rebuild tracking areas for an
        // effective no-op frame update, especially while the pointer is resting.
        let pixelTolerance = 1 / geometry.scale
        let frameChanged = abs(panel.frame.minX - next.frame.minX) > pixelTolerance
            || abs(panel.frame.minY - next.frame.minY) > pixelTolerance
            || abs(panel.frame.width - next.frame.width) > pixelTolerance
            || abs(panel.frame.height - next.frame.height) > pixelTolerance
        if frameChanged && duration > 0 && panel.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                panel.animator().setFrame(next.frame, display: true)
            }
        } else if frameChanged {
            panel.setFrame(next.frame, display: true)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if (machine.presentation == .dormant || machine.presentation == .awake) && panel.isKeyWindow {
            panel.resignKey()
        }
        reconcileTimers()
    }

    func windowDidBecomeKey(_ notification: Notification) { send(.keyboardFocus(true), animated: false) }
    func windowDidResignKey(_ notification: Notification) { send(.keyboardFocus(false), animated: false) }
    func windowDidChangeBackingProperties(_ notification: Notification) { refreshDisplay(animated: false) }

    func stop() {
        guard !stopped else { return }
        ManualValidationLog.workspace("manual-validation-stopped", model: machine, placement: placement)
        stopped = true
        hoverTimer?.cancel()
        completionTimer?.cancel()
        for task in simulatedTasks.values { task.cancel() }
        simulatedTasks.removeAll()
        for (center, token) in observations { center.removeObserver(token) }
        observations.removeAll()
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localPointerMonitor { NSEvent.removeMonitor(localPointerMonitor) }
        if let globalPointerMonitor { NSEvent.removeMonitor(globalPointerMonitor) }
        panel.orderOut(nil)
        panel.close()
    }
}
