import AppKit
import FusionDomain
import SwiftUI

@MainActor
final class IslandCoordinator: NSObject, NSWindowDelegate {
    let options: Options
    private(set) var screenTop: ScreenTop
    private(set) var screenFrame: CGRect
    private(set) var forceDetached: Bool
    let model: IslandModel
    let panel: FusionPanel
    let sampler = PointerSampler()
    private var session = SearchSession()
    private var generation = 0
    private var clickMonitor: Any?
    private var observers: [NSObjectProtocol] = []
    /// Automated runs inject every event and never read the real pointer.
    var automated: Bool { options.smoke }
    /// Probes that replay transitions many times must not take the user's keyboard.
    var suppressKey = false
    /// Where the pointer is. Automated runs replace this so the real pointer is never read.
    var pointerLocation: @MainActor () -> CGPoint = { NSEvent.mouseLocation }

    init?(options: Options) {
        guard let screen = Self.targetScreen() else { return nil }
        let top = Self.describe(screen)
        guard let layout = FusionLayout.layout(.dormant, on: top, forceDetached: options.detached) else { return nil }
        self.options = options
        screenTop = top
        screenFrame = screen.frame
        forceDetached = options.detached
        model = IslandModel(layout: layout)
        panel = FusionPanel(frame: layout.canvasFrame)
        super.init()

        let workspace = NSWorkspace.shared
        model.reduceMotion = options.reduceMotion ?? workspace.accessibilityDisplayShouldReduceMotion
        model.reduceTransparency = options.reduceTransparency ?? workspace.accessibilityDisplayShouldReduceTransparency
        model.bloomDuration = options.bloomDuration
        model.asyncInk = options.asyncInk
        if automated { pointerLocation = { CGPoint(x: -100_000, y: -100_000) } }

        var actions = IslandActions()
        actions.tap = { [weak self] in self?.send(.clicked) }
        actions.query = { [weak self] in self?.setQuery($0) }
        actions.choose = { [weak self] in self?.choose($0) }
        actions.capture = { [weak self] in self?.simulateCapture() }
        actions.collect = { [weak self] in self?.collectFromPointer() }
        actions.dismissError = { [weak self] in self?.send(.dismissError) }
        let host = FirstMouseHostingView(rootView: IslandRootView(model: model, actions: actions).ignoresSafeArea())
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
        panel.delegate = self
        panel.setAccessibilityLabel(T.s("织岛", "Weave Island"))
        panel.keyHandler = { [weak self] in self?.handleKey($0) ?? false }
        panel.setFrame(layout.canvasFrame, display: false)
        panel.orderFrontRegardless()

        sampler.layout = { [weak self] in self?.model.layout }
        sampler.context = { [weak self] in self?.model.context ?? IslandContext() }
        sampler.onInteractive = { [weak self] in self?.setInteractive($0) }
        sampler.onEvent = { [weak self] in self?.send($0) }

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshScreen() }
        })
        let shared = workspace.notificationCenter
        observers.append(shared.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sampler.displayAsleep = true }
        })
        observers.append(shared.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sampler.displayAsleep = false }
        })
        observers.append(shared.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.model.reduceMotion = self.options.reduceMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                self.model.reduceTransparency = self.options.reduceTransparency ?? NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            }
        })
        if !automated && !options.frameProbe {
            sampler.start()
            // Mouse-down monitoring needs no permission. Key monitoring would, and is not used.
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.model.layout.zone(at: self.pointerLocation()) != .island else { return }
                    self.send(.outsideClick)
                }
            }
        }
    }

    static func targetScreen() -> NSScreen? {
        NSScreen.screens.first { describe($0).cameraGap != nil } ?? NSScreen.main ?? NSScreen.screens.first
    }

    static func describe(_ screen: NSScreen) -> ScreenTop {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return ScreenTop(displayID: number?.uint32Value ?? 0, frame: screen.frame, visibleFrame: screen.visibleFrame,
                         safeAreaTop: screen.safeAreaInsets.top,
                         auxiliaryTopLeft: screen.auxiliaryTopLeftArea, auxiliaryTopRight: screen.auxiliaryTopRightArea)
    }

    func layout(_ state: IslandState) -> IslandLayout? {
        FusionLayout.layout(state, on: screenTop, forceDetached: forceDetached)
    }

    // MARK: State

    func send(_ event: IslandEvent) {
        let old = model.context
        let next = IslandReducer.reduce(old, event)
        guard next != old, let newLayout = layout(next.state) else { return }
        let before = model.layout.islandRect
        let growing = newLayout.islandRect.height > before.height || newLayout.islandRect.width > before.width
        generation += 1
        let token = generation
        let change = { self.model.context = next; self.model.layout = newLayout }
        if automated {
            change()
        } else if model.reduceMotion {
            withAnimation(.easeOut(duration: InkBloom.reducedMotionFade), change)
        } else {
            withAnimation(Motion.animation(to: next.state, growing: growing), change)
        }
        if growing && next.state != .dormant && !model.reduceMotion { model.bloomTrigger += 1 }
        if old.keyboardActive && !next.keyboardActive {
            session = SearchSession()
            model.queryText = ""
            model.hits = []
            model.selection = 0
        }
        // Key status follows explicit activation only; hover never reaches this branch.
        if old.holdsKey && !next.holdsKey { panel.releaseKeyboard() }
        if next.holdsKey && !old.holdsKey && !suppressKey {
            panel.acceptsKeyboard = true
            panel.makeKey()
        }
        if next.keyboardActive && !old.keyboardActive { model.focusToken += 1 }
        if next.state == .dormant { setInteractive(false) }
        if next.state == .result { armHold(token) }
        if !automated && !options.frameProbe {
            emit(["event": "\(event)".components(separatedBy: "(").first ?? "", "state": next.state.rawValue,
                  "keyboard": next.keyboardActive, "holdsKey": next.holdsKey, "panelFrame": NSStringFromRect(panel.frame),
                  "occludedLeft": newLayout.occludedLeft, "occludedRight": newLayout.occludedRight])
        }
    }

    /// Stale holds are dropped by generation. A result stays while the pointer rests on it
    /// (WEAVE_ISLAND_SPEC section 5), re-checked once per hold period.
    private func armHold(_ token: Int) {
        Task {
            try? await Task.sleep(for: Motion.completionHold)
            guard self.generation == token else { return }
            if self.model.layout.closeRect.contains(self.pointerLocation()) {
                self.armHold(token)
            } else {
                self.send(.holdExpired)
            }
        }
    }

    func setInteractive(_ interactive: Bool) {
        if panel.ignoresMouseEvents == interactive { panel.ignoresMouseEvents = !interactive }
    }

    func hotkeyPressed() { send(.hotkey) }

    func windowDidResignKey(_ notification: Notification) {
        // Another window took the keyboard: stop holding a field nobody can type into.
        send(.keyLost)
    }

    // MARK: Search (SIG-03)

    func setQuery(_ text: String) {
        guard model.context.keyboardActive else { return }
        session.input(text)
        model.queryText = text
        refreshHits()
        if !text.isEmpty { send(.firstCharacter) }
    }

    private func refreshHits() {
        model.hits = SearchEngine.search(session.query, in: SampleData.items, mist: model.mist)
        model.selection = session.selection
    }

    /// Runs before the responder chain. Only reachable while the panel is the key window.
    func handleKey(_ event: NSEvent) -> Bool {
        let context = model.context
        guard context.holdsKey else { return false }
        guard context.keyboardActive else {
            // Opened by a click, or showing an error: Escape is the only key the island takes.
            guard event.keyCode == 53 else { return false }
            send(context.state == .error ? .dismissError : .escape(hasQuery: false))
            return true
        }
        // While an input method is composing, every key belongs to it.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        switch event.keyCode {
        case 53:
            if session.escape() == .cleared {
                model.queryText = ""
                refreshHits()
            } else {
                send(.escape(hasQuery: false))
            }
            return true
        case 125, 126:
            session.move(event.keyCode == 125 ? 1 : -1, count: model.hits.count)
            model.selection = session.selection
            return true
        case 36, 76:
            guard case .execute(let id) = session.submit(hits: model.hits) else { return true }
            if event.modifierFlags.contains(.command) { collect(id) } else { execute(id) }
            return true
        default:
            return false
        }
    }

    func choose(_ index: Int) {
        guard model.hits.indices.contains(index) else { return }
        execute(model.hits[index].id)
    }

    func execute(_ id: Int) {
        switch id {
        case SampleData.mistCommand:
            toggleMist()
        case SampleData.failureCommand:
            send(.failed)
        case SampleData.captureCommand:
            send(.escape(hasQuery: false))
            simulateCapture()
        default:
            send(.escape(hasQuery: false))
            model.resultText = id == SampleData.deskCommand ? T.s("已打开织台", "Desk opened") : T.s("已复制", "Copied")
            send(.assetArrived)
        }
    }

    /// Command-Return. A row inside the island has no place to fly from, so no flight is drawn.
    func collect(_ id: Int) {
        guard SampleData.items.contains(where: { $0.id == id && $0.group != .command }) else { return }
        send(.escape(hasQuery: false))
        model.resultText = T.s("已收入织台", "Saved to Desk")
        send(.assetArrived)
    }

    func collectFromPointer() { deliver(.collectToDesk, from: pointerLocation()) }

    func toggleMist() {
        model.mist.toggle()
        refreshHits()
    }

    // MARK: Flight (SIG-02)

    /// A stand-in for a finished region capture. No screen content is read.
    func simulateCapture() {
        let center = CGPoint(x: screenFrame.minX + screenFrame.width * 0.3, y: screenFrame.minY + screenFrame.height * 0.35)
        deliver(.captureFinished, from: center)
    }

    func deliver(_ trigger: FlightTrigger, from start: CGPoint) {
        // Passive history capture is deliberately silent: no flight and no result state.
        guard trigger != .passiveClipboard else {
            if !automated { emit(["event": "passiveClipboard", "flight": false]) }
            return
        }
        model.resultText = T.s("已收入织台", "Saved to Desk")
        let island = model.layout.islandScreenRect
        let end = CGPoint(x: island.midX, y: island.minY)
        if FlightPath.shouldDraw(trigger, sameDisplay: screenFrame.contains(start), reduceMotion: model.reduceMotion) {
            FlightOverlay.present(start: start, end: end, screenFrame: screenFrame, below: panel.level)
            Task {
                try? await Task.sleep(for: .seconds(FlightPath.duration))
                self.send(.assetArrived)
            }
        } else {
            send(.assetArrived)
        }
    }

    // MARK: Display

    func setDetached(_ detached: Bool) {
        forceDetached = detached
        relayout()
    }

    func refreshScreen() {
        guard let screen = Self.targetScreen() else { return }
        screenTop = Self.describe(screen)
        screenFrame = screen.frame
        relayout()
    }

    private func relayout() {
        guard let next = layout(model.context.state) else {
            panel.orderOut(nil)
            return
        }
        model.layout = next
        if panel.frame != next.canvasFrame { panel.setFrame(next.canvasFrame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func stop() {
        sampler.stop()
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        observers.forEach {
            NotificationCenter.default.removeObserver($0)
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
        observers = []
        panel.releaseKeyboard()
        panel.orderOut(nil)
    }
}
