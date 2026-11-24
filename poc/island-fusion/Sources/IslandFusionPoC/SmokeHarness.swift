import AppKit
import Carbon.HIToolbox
import FusionDomain

/// One on-screen window as the window server reports it. Geometry and layer only:
/// no titles, no owner names, no pixels.
struct ServerWindow {
    let number: Int
    let layer: Int
    let bounds: CGRect
    /// Position in the front-to-back list. Smaller is nearer the viewer.
    let order: Int
    let owner: pid_t

    static func onScreen() -> [ServerWindow] {
        guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return raw.enumerated().compactMap { order, entry in
            guard let number = entry[kCGWindowNumber as String] as? Int,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  let box = entry[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: box as CFDictionary) else { return nil }
            return ServerWindow(number: number, layer: layer, bounds: bounds, order: order,
                                owner: pid_t(entry[kCGWindowOwnerPID as String] as? Int ?? 0))
        }
    }
}

/// Drives the real panel with injected pointer samples and key events.
/// Never reads the physical pointer, the pasteboard, the screen or disk.
@MainActor
enum SmokeHarness {
    static func run(_ c: IslandCoordinator, hotkey: HotkeyBridge, originalFrontmost: pid_t?) async -> Bool {
        var passed = 0
        var failed = 0
        func check(_ id: String, _ condition: @autoclosure () -> Bool) {
            let success = condition()
            success ? (passed += 1) : (failed += 1)
            emit(["check": id, "status": success ? "pass" : "fail"])
        }
        func settle(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        func frontmost() -> pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        let me = getpid()
        var frontmostChanges = 0
        /// Three separate facts about focus, recorded at every checkpoint. Which other app is
        /// frontmost belongs to whoever is using the Mac, so a change there is reported, not failed.
        func focus(_ checkpoint: String) -> (frontmostIsSelf: Bool, menuBarIsSelf: Bool, appActive: Bool) {
            if frontmost() != originalFrontmost { frontmostChanges += 1 }
            let value = (frontmost() == me, NSWorkspace.shared.menuBarOwningApplication?.processIdentifier == me, NSApp.isActive)
            emit(["checkpoint": checkpoint, "frontmostIsSelf": value.0, "menuBarOwnerIsSelf": value.1,
                  "appIsActive": value.2, "panelIsKey": c.panel.isKeyWindow])
            return value
        }
        /// Passive paths: nothing about this process may come forward.
        func passive(_ checkpoint: String) -> Bool {
            let value = focus(checkpoint)
            return !value.frontmostIsSelf && !value.menuBarIsSelf && !value.appActive
        }
        /// Explicit paths take the keyboard on purpose, but the frontmost app and its menu bar stay.
        func foreign(_ checkpoint: String) -> Bool {
            let value = focus(checkpoint)
            return !value.frontmostIsSelf && !value.menuBarIsSelf
        }

        let panel = c.panel
        let model = c.model
        let far = CGPoint(x: -100_000, y: -100_000)
        var clock: TimeInterval = 1000
        /// One pointer sample at a synthetic time, so debounce checks do not depend on scheduling.
        func point(_ location: CGPoint, after delay: TimeInterval) {
            clock += delay
            c.pointerLocation = { location }
            c.sampler.process(location: location, now: clock)
        }
        var editor: NSTextView? { panel.firstResponder as? NSTextView }
        func escapeEvent() -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: uptime(),
                             windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}",
                             charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) ?? NSEvent()
        }
        let untouched = NSRange(location: NSNotFound, length: 0)
        func key(_ code: UInt16, _ characters: String = "", flags: NSEvent.ModifierFlags = []) {
            guard let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: uptime(),
                windowNumber: panel.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
            panel.sendEvent(event)
        }
        var state: IslandState { model.context.state }
        func inside() -> CGPoint {
            let rect = model.layout.islandScreenRect
            return CGPoint(x: rect.midX, y: rect.maxY - min(8, rect.height / 2))
        }
        func wake() {
            point(inside(), after: 1)
            point(inside(), after: Motion.hoverWake + 0.01)
        }
        func rest() { c.pointerLocation = { far } }

        // Text is committed straight into the field editor, the call an input method makes when
        // it finishes a word, so the run does not depend on which keyboard layout is active.
        let source = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        let asciiLayout = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsASCIICapable).map {
            CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue())
        } ?? false
        emit(["scope": "native panel + injected pointer samples and key events; not physical mouse, keyboard, IME or VoiceOver QA",
              "asciiCapableInputSource": asciiLayout,
              "os": ProcessInfo.processInfo.operatingSystemVersionString,
              "screenCount": NSScreen.screens.count,
              "reduceMotion": model.reduceMotion, "reduceTransparency": model.reduceTransparency,
              "realPointerRead": !c.automated])
        for screen in NSScreen.screens {
            emit(["frame": NSStringFromRect(screen.frame), "visibleFrame": NSStringFromRect(screen.visibleFrame),
                  "safeAreaTop": screen.safeAreaInsets.top, "scale": screen.backingScaleFactor,
                  "maximumFramesPerSecond": screen.maximumFramesPerSecond,
                  "auxiliaryLeft": screen.auxiliaryTopLeftArea.map(NSStringFromRect) ?? "none",
                  "auxiliaryRight": screen.auxiliaryTopRightArea.map(NSStringFromRect) ?? "none"])
        }

        // MARK: Rest and fixed canvas
        c.refreshScreen()
        await settle(0.15)
        let base = panel.frame
        let fused = model.layout.mode == .notchFused
        emit(["mode": model.layout.mode.rawValue, "panelFrame": NSStringFromRect(base), "level": panel.level.rawValue])
        check("native-panel-visible", panel.isVisible)
        check("native-one-fusion-panel", NSApp.windows.filter { $0 is FusionPanel && $0.isVisible }.count == 1)
        check("native-nonactivating-style", panel.styleMask.contains(.nonactivatingPanel))
        check("native-accessible-name", panel.accessibilityLabel() == T.s("织岛", "Weave Island"))
        check("rest-not-key", !panel.isKeyWindow && !panel.canBecomeKey)
        check("rest-ignores-mouse", panel.ignoresMouseEvents)
        check("rest-stays-in-background", passive("rest"))
        check("canvas-frame-integral", base == base.integral)
        var layouts: [IslandState: IslandLayout] = [:]
        for candidate in IslandState.allCases {
            guard let layout = c.layout(candidate) else {
                check("canvas-shared-\(candidate.rawValue)", false)
                continue
            }
            layouts[candidate] = layout
            check("canvas-shared-\(candidate.rawValue)", layout.canvasFrame == base)
            emit(["state": candidate.rawValue, "islandSize": "\(layout.islandRect.width)x\(layout.islandRect.height)",
                  "occludedLeft": layout.occludedLeft, "occludedRight": layout.occludedRight])
        }
        if fused {
            check("fused-panel-top-is-screen-top", panel.frame.maxY == c.screenFrame.maxY)
            check("fused-rest-occludes-no-menu-bar", layouts[.dormant].map { $0.occludedLeft == 0 && $0.occludedRight == 0 } ?? false)
        }

        // MARK: Window server view of the panel
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        func quartz(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
        }
        let server = ServerWindow.onScreen()
        let own = server.first { $0.number == panel.windowNumber }
        check("server-lists-panel-on-screen", own != nil)
        check("server-panel-bounds-match", own.map { $0.bounds == quartz(base) } ?? false)
        check("server-panel-layer-matches-level", own.map { $0.layer == panel.level.rawValue } ?? false)
        let display = quartz(c.screenFrame)
        let menuLayers = Int(CGWindowLevelForKey(.mainMenuWindow))...Int(CGWindowLevelForKey(.statusWindow))
        func menuBar(_ list: [ServerWindow]) -> [ServerWindow] {
            list.filter { menuLayers.contains($0.layer) && $0.owner != getpid() && $0.bounds.intersects(display) }
        }
        let bar = menuBar(server)
        // Other apps' status items are not separate windows on every macOS release, so
        // per-item coverage is not counted here; covered width comes from the geometry above.
        emit(["menuBarWindows": bar.count, "menuBarLayers": Array(Set(bar.map(\.layer))).sorted(),
              "menuBarHeights": Array(Set(bar.map { Double($0.bounds.height) })).sorted()])
        if fused {
            // Front-to-back order is the evidence that the open island composites over the menu bar.
            check("server-panel-in-front-of-menu-bar", !bar.isEmpty && own.map { mine in bar.allSatisfy { $0.order > mine.order } } ?? false)
            // WEAVE_ISLAND_SPEC names `.statusBar`; measure whether that level alone is enough here.
            let chosen = panel.level
            panel.level = .statusBar
            await settle(0.1)
            let lowered = ServerWindow.onScreen()
            let mine = lowered.first { $0.number == panel.windowNumber }
            let lowerBar = menuBar(lowered)
            emit(["probe": "status-bar-level", "layer": mine?.layer ?? -1,
                  "inFrontOfMenuBar": !lowerBar.isEmpty && mine.map { me in lowerBar.allSatisfy { $0.order > me.order } } ?? false,
                  "note": "window order only; other apps' status items share this level and may order above"])
            panel.level = chosen
            await settle(0.1)
            check("server-level-restored", ServerWindow.onScreen().first { $0.number == panel.windowNumber }?.layer == chosen.rawValue)
        }

        // MARK: Hover (ISL-02): debounce, never the keyboard
        for cycle in 1...10 {
            point(inside(), after: 1)
            point(inside(), after: 0.10)
            check("hover-debounce-\(cycle)", state == .dormant)
            point(inside(), after: 0.06)
            check("hover-wake-\(cycle)", state == .awake && !panel.isKeyWindow && !panel.canBecomeKey && panel.frame == base)
            point(far, after: 0.05)
            point(far, after: Motion.leaveGrace + 0.01)
            check("hover-leave-\(cycle)", state == .dormant && panel.ignoresMouseEvents)
        }
        point(inside(), after: 1)
        point(far, after: 0.05)
        point(inside(), after: 0.05)
        point(inside(), after: 0.10)
        check("hover-skim-does-not-wake", state == .dormant)
        point(far, after: 1)
        check("hover-stays-in-background", passive("after-hover-cycles"))

        // MARK: Click, dynamic click-through, Escape
        wake()
        point(inside(), after: 0.02)
        check("awake-island-accepts-mouse", !panel.ignoresMouseEvents)
        c.send(.clicked)
        await settle(0.15)
        check("click-compact", state == .compact && panel.frame == base)
        check("click-takes-key-for-escape", panel.isKeyWindow)
        check("click-does-not-start-search", !model.context.keyboardActive)
        check("click-keeps-frontmost-app-and-menu-bar", foreign("click-compact-key"))
        var body = model.layout.islandScreenRect
        point(CGPoint(x: body.minX - 6, y: body.minY + 6), after: 0.02)
        check("compact-margin-is-click-through", panel.ignoresMouseEvents && state == .compact)
        point(inside(), after: 0.02)
        c.send(.clicked)
        await settle(0.1)
        check("second-click-expanded", state == .expanded && panel.frame == base)
        body = model.layout.islandScreenRect
        point(CGPoint(x: body.minX - 6, y: body.minY + 6), after: 0.02)
        check("expanded-margin-is-click-through", panel.ignoresMouseEvents && state == .expanded)
        point(CGPoint(x: base.minX + 2, y: base.minY + 2), after: 0.02)
        check("expanded-canvas-corner-is-click-through", panel.ignoresMouseEvents)
        point(inside(), after: 0.02)
        check("expanded-island-accepts-mouse", !panel.ignoresMouseEvents)
        key(53)
        await settle(0.15)
        check("escape-collapses", state == .dormant && panel.ignoresMouseEvents)
        check("escape-releases-key", !panel.isKeyWindow && !panel.canBecomeKey)
        check("escape-keeps-panel-visible", panel.isVisible && panel.frame == base)
        check("escape-stays-in-background", passive("after-escape"))
        rest()

        wake()
        c.send(.clicked)
        await settle(0.1)
        c.send(.outsideClick)
        await settle(0.1)
        check("outside-click-collapses", state == .dormant && !panel.isKeyWindow)
        wake()
        c.send(.clicked)
        await settle(0.1)
        c.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        await settle(0.1)
        check("key-loss-collapses", state == .dormant && !panel.canBecomeKey)
        rest()

        // MARK: Search (SIG-03)
        let status = hotkey.register()
        emit(["hotkey": "option-space", "registerStatus": Int(status), "note": "registration only; the physical chord is not pressed"])
        hotkey.unregister()

        c.hotkeyPressed()
        await settle(0.35)
        check("hotkey-opens-compact-search", state == .compact && model.context.keyboardActive && panel.frame == base)
        check("hotkey-key-window", panel.isKeyWindow)
        check("hotkey-keeps-frontmost-app-and-menu-bar", foreign("hotkey-search-key"))
        check("search-field-is-first-responder", panel.firstResponder is NSTextView)
        editor?.insertText("j", replacementRange: untouched)
        await settle(0.15)
        check("first-committed-character-filters", model.queryText == "j")
        check("first-committed-character-expands", state == .expanded && panel.frame == base)
        // While an input method is composing, Escape belongs to it and must not close the island.
        editor?.setMarkedText("zhi", selectedRange: NSRange(location: 3, length: 0), replacementRange: untouched)
        check("composition-is-marked", editor?.hasMarkedText() == true)
        check("composition-key-is-left-to-the-input-method", !c.handleKey(escapeEvent()))
        check("composition-keeps-island-open", state == .expanded && model.context.keyboardActive && panel.isKeyWindow)
        editor?.unmarkText()
        c.setQuery("capture")
        let groups = Set(model.hits.map(\.group))
        check("search-covers-three-groups", groups == Set(SearchGroup.allCases))
        check("search-group-limit", SearchGroup.allCases.allSatisfy { group in model.hits.filter { $0.group == group }.count <= SearchEngine.limitPerGroup })
        key(125)
        check("arrow-down-moves-selection", model.selection == 1)
        key(126)
        key(126)
        check("arrow-up-clamps-at-first", model.selection == 0)
        c.toggleMist()
        let redacted = model.hits.allSatisfy { hit in
            guard let item = SampleData.items.first(where: { $0.id == hit.id }) else { return false }
            return hit.group == .command ? hit.display == item.title : (hit.display == item.kindLabel && hit.detail == item.timeLabel)
        }
        check("mist-hides-content-keeps-commands", redacted && !model.hits.isEmpty)
        c.toggleMist()
        key(53)
        await settle(0.05)
        check("escape-clears-query-first", model.queryText.isEmpty && model.context.keyboardActive && panel.isKeyWindow)
        key(53)
        await settle(0.15)
        check("second-escape-collapses", state == .dormant && !panel.isKeyWindow)

        c.hotkeyPressed()
        await settle(0.2)
        c.hotkeyPressed()
        await settle(0.15)
        check("hotkey-toggles-closed", state == .dormant && !panel.isKeyWindow)

        c.hotkeyPressed()
        await settle(0.2)
        c.setQuery("capture")
        key(125)
        key(36)
        await settle(0.15)
        check("return-runs-selection-and-shows-result", state == .result && !model.context.keyboardActive)
        check("return-releases-key", !panel.isKeyWindow)
        await settle(0.8)
        check("result-hold-returns-to-rest", state == .dormant)

        c.hotkeyPressed()
        await settle(0.2)
        c.setQuery("capture")
        key(36, flags: .command)
        await settle(0.15)
        check("command-return-collects", state == .result && model.resultText == T.s("已收入织台", "Saved to Desk"))
        check("command-return-draws-no-flight", FlightOverlay.live.isEmpty)
        await settle(0.8)

        // MARK: Flight (SIG-02)
        let origin = CGPoint(x: c.screenFrame.minX + c.screenFrame.width * 0.3, y: c.screenFrame.minY + c.screenFrame.height * 0.35)
        c.hotkeyPressed()
        await settle(0.2)
        let typing = model.context
        c.deliver(.passiveClipboard, from: origin)
        check("passive-clipboard-is-silent", FlightOverlay.live.isEmpty && model.context == typing)
        c.deliver(.collectToDesk, from: origin)
        check("flight-while-typing-draws", FlightOverlay.live.count == 1)
        await settle(0.45)
        check("arriving-asset-never-interrupts-typing", model.context == typing && panel.isKeyWindow)
        check("flight-while-typing-overlay-destroyed", FlightOverlay.live.isEmpty)
        key(53)
        await settle(0.15)

        c.deliver(.captureFinished, from: origin)
        check("flight-overlay-present", FlightOverlay.live.count == 1)
        if let overlay = FlightOverlay.live.first {
            check("flight-overlay-click-through", overlay.ignoresMouseEvents && !overlay.canBecomeKey)
            check("flight-overlay-below-island", overlay.level.rawValue < panel.level.rawValue)
            check("flight-overlay-covers-one-display", overlay.frame == c.screenFrame)
        }
        check("flight-takes-no-key", !panel.isKeyWindow && passive("during-flight"))
        await settle(0.45)
        check("flight-overlay-destroyed", FlightOverlay.live.isEmpty)
        check("flight-ends-in-result", state == .result && panel.frame == base)
        await settle(0.8)
        check("flight-result-returns-to-rest", state == .dormant)
        for _ in 0..<4 {
            c.deliver(.captureFinished, from: origin)
            await settle(0.45)
        }
        await settle(1.2)
        let lifetimes = FlightOverlay.lifetimes
        emit(["flightOverlayLifetimesMs": lifetimes.map { ($0 * 10).rounded() / 10 }])
        check("flight-overlay-lifetimes-within-cap", lifetimes.count == 6 && lifetimes.allSatisfy { $0 <= FlightPath.overlayCap * 1000 })
        check("repeated-flights-leave-no-overlay", FlightOverlay.live.isEmpty && state == .dormant)

        c.deliver(.captureFinished, from: CGPoint(x: c.screenFrame.maxX + 500, y: c.screenFrame.midY))
        check("other-display-start-draws-no-flight", FlightOverlay.live.isEmpty && state == .result)
        await settle(0.8)

        // MARK: Reduce motion and the live bloom (SIG-01)
        model.reduceMotion = true
        var bloom = model.bloomTrigger
        InkTrace.shared.start()
        wake()
        c.send(.clicked)
        await settle(0.3)
        check("reduce-motion-skips-bloom", model.bloomTrigger == bloom && state == .compact)
        check("reduce-motion-draws-no-blur", InkTrace.shared.stop().blurs.isEmpty)
        c.deliver(.captureFinished, from: origin)
        check("reduce-motion-skips-flight", FlightOverlay.live.isEmpty && state == .result)
        rest()
        await settle(0.8)
        model.reduceMotion = false
        await settle(0.2)
        bloom = model.bloomTrigger
        wake()
        check("growth-triggers-bloom", model.bloomTrigger == bloom + 1)
        await settle(0.3)
        // The real window, on the real display: the canvas must draw a blur that tightens.
        InkTrace.shared.start()
        c.send(.clicked)
        await settle(0.3)
        let live = InkTrace.shared.stop().blurs
        emit(["liveBloomCanvasDraws": live.count, "blurRadii": live.map { ($0 * 10).rounded() / 10 }])
        check("live-bloom-draws-on-screen", live.count >= 3 && (live.first ?? 0) > 5)
        check("live-bloom-tightens", !live.isEmpty && zip(live, live.dropFirst()).allSatisfy { $1 <= $0 + 0.001 })
        InkTrace.shared.start()
        await settle(0.25)
        check("settled-island-draws-no-canvas", InkTrace.shared.stop().blurs.isEmpty && state == .compact)
        InkTrace.shared.start()
        point(far, after: 0.05)
        point(far, after: Motion.leaveGrace + 0.01)
        await settle(0.3)
        check("collapse-triggers-no-bloom", model.bloomTrigger == bloom + 2 && state == .dormant)
        check("collapse-draws-no-blur", InkTrace.shared.stop().blurs.isEmpty)

        // MARK: Result hold and error
        c.pointerLocation = { inside() }
        model.resultText = T.s("已收入织台", "Saved to Desk")
        c.send(.assetArrived)
        await settle(0.75)
        check("result-stays-while-pointer-rests", state == .result)
        rest()
        await settle(0.8)
        check("result-leaves-after-pointer-leaves", state == .dormant)

        c.send(.failed)
        check("hidden-failure-stays-hidden", state == .dormant)
        wake()
        c.send(.clicked)
        await settle(0.1)
        c.send(.failed)
        await settle(0.1)
        check("visible-failure-shows-error", state == .error && panel.frame == base && panel.isKeyWindow)
        c.send(.outsideClick)
        point(far, after: 1)
        point(far, after: 1)
        check("error-survives-outside-click-and-leave", state == .error)
        key(53)
        await settle(0.15)
        check("escape-dismisses-error", state == .dormant && !panel.isKeyWindow)
        rest()

        // MARK: Notch-free capsule and display refresh
        c.setDetached(true)
        await settle(0.1)
        let capsule = panel.frame
        check("capsule-mode", model.layout.mode == .detachedCapsule)
        check("capsule-below-menu-bar", capsule.maxY <= c.screenTop.visibleFrame.maxY)
        check("capsule-occludes-no-menu-bar", IslandState.allCases.allSatisfy { candidate in
            c.layout(candidate).map { $0.occludedLeft == 0 && $0.occludedRight == 0 && $0.canvasFrame == capsule } ?? false
        })
        wake()
        check("capsule-hover-wakes", state == .awake && !panel.canBecomeKey)
        c.send(.clicked)
        c.send(.clicked)
        await settle(0.1)
        check("capsule-expands-in-place", state == .expanded && panel.frame == capsule)
        key(53)
        await settle(0.15)
        check("capsule-escape-collapses", state == .dormant && !panel.isKeyWindow)
        rest()
        c.setDetached(false)
        await settle(0.1)
        check("fused-frame-restored", panel.frame == base && model.layout.mode == (fused ? .notchFused : .detachedCapsule))
        c.refreshScreen()
        check("display-refresh-keeps-frame", panel.frame == base && panel.isVisible)

        // MARK: Teardown
        c.stop()
        check("stop-hides-panel", !panel.isVisible && FlightOverlay.live.isEmpty)
        check("final-stays-in-background", passive("after-stop"))
        emit(["frontmostAppUnchangedAtEveryCheckpoint": frontmostChanges == 0,
              "note": "informational; another app coming forward during the run is not a failure"])
        if c.options.negativeControl { check("negative-control-must-fail", false) }

        emit(["total": passed + failed, "passed": passed, "failed": failed, "skipped": 0])
        return failed == 0
    }
}
