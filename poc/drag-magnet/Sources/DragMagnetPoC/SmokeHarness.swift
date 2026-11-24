import AppKit
import MagnetDomain

/// Drives the real panel with injected samples and a private pasteboard that stands in
/// for the drag pasteboard. It cannot start a real drag in another app: that takes a
/// person, or a permission this experiment does not ask for.
@MainActor
enum SmokeHarness {
    static func run(_ options: Options) async -> Bool {
        var passed = 0
        var failed = 0
        func check(_ id: String, _ condition: @autoclosure () -> Bool) {
            let success = condition()
            success ? (passed += 1) : (failed += 1)
            emit(["check": id, "status": success ? "pass" : "fail"])
        }
        func settle(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

        let board = NSPasteboard(name: NSPasteboard.Name("local.weavepivot.poc.drag-magnet.\(getpid())"))
        defer { board.releaseGlobally() }
        board.clearContents()
        emit(["os": ProcessInfo.processInfo.operatingSystemVersionString, "screenCount": NSScreen.screens.count,
              "scope": "real panel + injected pointer/button samples + private stand-in pasteboard; no real cross-app drag"])
        guard let c = MagnetCoordinator(options: options, pasteboard: board) else {
            check("coordinator-created", false)
            emit(["total": passed + failed, "passed": passed, "failed": failed, "skipped": 0])
            return false
        }
        defer { c.stop() }
        // Stand-ins for the desktop. The checks never read the physical button or ask any
        // real app to come forward.
        var fakeFront: pid_t? = 4242
        var fakeActive = false
        var fakeDown = false
        var handBackCalls: [pid_t] = []
        c.frontmostPID = { fakeFront }
        c.isAppActive = { fakeActive }
        c.buttonIsDown = { fakeDown }
        c.requestHandBack = { pid in handBackCalls.append(pid); fakeActive = false; fakeFront = pid; return true }
        // The checks never change this process's real activation policy either.
        var policyCalls: [Bool] = []
        c.setPolicyProhibited = { policyCalls.append($0); return true }
        let frame = c.zone.screenFrame
        let base = c.panel.frame
        let me = getpid()
        var clock: TimeInterval = 100
        func inject(_ down: Bool, distance: CGFloat, x: CGFloat? = nil) {
            clock += 0.016
            fakeDown = down
            c.process(DragSample(time: clock, primaryButtonDown: down,
                                 pointer: CGPoint(x: x ?? frame.midX - 300, y: frame.maxY - distance),
                                 changeCount: board.changeCount))
        }
        func passive() -> Bool {
            NSWorkspace.shared.frontmostApplication?.processIdentifier != me && !NSApp.isActive
                && !c.panel.isKeyWindow && !c.panel.isMainWindow
        }
        func writeFile() {
            board.clearContents()
            // A made-up path. Nothing is created on disk and nothing is read back from it.
            board.writeObjects([NSURL(fileURLWithPath: "/private/tmp/weavepivot-poc-synthetic-item")])
        }
        await settle(0.3)

        // MARK: At rest
        check("panel-on-screen", c.panel.isVisible)
        check("panel-top-edge-is-screen-top", c.panel.frame.maxY == frame.maxY)
        check("panel-frame-is-whole-points", base.minX == base.minX.rounded() && base.width == base.width.rounded())
        check("panel-above-menu-bar-level", c.panel.level.rawValue > Int(CGWindowLevelForKey(.mainMenuWindow)))
        check("rest-ignores-mouse", c.panel.ignoresMouseEvents)
        check("rest-is-closed", !c.view.isOpen)
        check("rest-cannot-become-key", !c.panel.canBecomeKey && !c.panel.canBecomeMain)
        check("drop-view-registered-for-file-urls", c.view.registeredDraggedTypes.contains(.fileURL))
        check("rest-is-passive", passive())

        // MARK: A file drag comes near the top
        inject(false, distance: 400)
        let before = board.changeCount
        writeFile()
        check("stand-in-pasteboard-change-count-advances", board.changeCount != before)
        check("stand-in-pasteboard-reports-file-url", board.types?.contains(.fileURL) == true)
        inject(true, distance: 400)
        check("file-drag-far-from-top-stays-closed", !c.view.isOpen && c.detector.phase == .draggingFiles)
        inject(true, distance: 61)
        check("just-outside-sixty-points-stays-closed", !c.view.isOpen)
        inject(true, distance: 60)
        check("at-sixty-points-opens", c.view.isOpen)
        check("open-accepts-mouse-so-it-can-take-the-drop", !c.panel.ignoresMouseEvents)
        check("open-keeps-frame", c.panel.frame == base)
        check("open-is-passive", passive())
        inject(true, distance: 80)
        check("inside-leave-band-stays-open", c.view.isOpen)
        inject(true, distance: 85)
        check("past-leave-band-closes", !c.view.isOpen && c.panel.ignoresMouseEvents)
        inject(true, distance: 20)
        check("reopens-on-return", c.view.isOpen)
        inject(false, distance: 20)
        check("button-up-closes", !c.view.isOpen && c.panel.ignoresMouseEvents && c.detector.phase == .idle)

        // MARK: Things that must not open it
        inject(false, distance: 400)
        inject(true, distance: 10)
        check("stale-file-on-pasteboard-does-not-open", !c.view.isOpen && c.detector.phase == .pressed)
        inject(false, distance: 10)
        board.clearContents()
        board.setString("synthetic text", forType: .string)
        inject(true, distance: 10)
        check("text-drag-does-not-open", !c.view.isOpen && c.detector.phase == .draggingOther)
        inject(false, distance: 10)
        inject(false, distance: 400)
        writeFile()
        inject(true, distance: 10, x: frame.maxX + 200)
        check("pointer-on-another-display-does-not-open", !c.view.isOpen)
        inject(false, distance: 10)
        inject(false, distance: 5)
        check("plain-pointer-at-top-does-not-open", !c.view.isOpen)

        // MARK: Drop target, and the race between the poll and the drop on release
        check("closed-target-refuses-a-drag", !c.targetEntered() && !c.targetDropped(items: 1, hasFileURL: true))
        func approachAndEnter() -> Bool {
            inject(false, distance: 400)
            writeFile()
            inject(true, distance: 300)
            inject(true, distance: 30)
            return c.targetEntered() && c.view.isHovered
        }
        // Order 1: the drop arrives while the button still reads as down.
        check("open-target-accepts-a-drag", approachAndEnter())
        check("drop-before-button-up-is-accepted", c.targetDropped(items: 1, hasFileURL: true) && c.view.isOpen)
        inject(false, distance: 30)
        check("then-button-up-closes", !c.view.isOpen && c.panel.ignoresMouseEvents && !c.isWaitingForDrop)
        // Order 2: the poll sees the button up first. The target must still take the drop.
        _ = approachAndEnter()
        inject(false, distance: 30)
        check("button-up-over-target-keeps-accepting", c.view.isOpen && !c.panel.ignoresMouseEvents && c.isWaitingForDrop)
        inject(false, distance: 30)
        check("idle-samples-do-not-close-it-early", c.view.isOpen && c.isWaitingForDrop)
        check("late-drop-is-accepted", c.targetDropped(items: 1, hasFileURL: true))
        check("late-drop-then-closes", !c.view.isOpen && c.panel.ignoresMouseEvents && !c.isWaitingForDrop)
        // Order 3: released over the target but no drop ever arrives.
        _ = approachAndEnter()
        inject(false, distance: 30)
        check("waiting-for-drop", c.isWaitingForDrop && c.view.isOpen)
        await settle(MagnetCoordinator.dropGrace + 0.25)
        check("no-drop-closes-after-grace", !c.view.isOpen && c.panel.ignoresMouseEvents && !c.isWaitingForDrop)
        check("drop-after-grace-is-refused", !c.targetDropped(items: 1, hasFileURL: true))
        // A new press while waiting settles the old drag first.
        _ = approachAndEnter()
        inject(false, distance: 30)
        inject(true, distance: 400)
        check("next-press-settles-pending-drag", !c.isWaitingForDrop && !c.view.isOpen)
        inject(false, distance: 400)
        // Leaving the target while still near keeps it open; leaving the band closes it.
        _ = approachAndEnter()
        c.targetExited()
        check("leaving-target-inside-band-stays-open", c.view.isOpen && !c.view.isHovered)
        inject(true, distance: 200)
        check("leaving-band-closes", !c.view.isOpen)
        inject(false, distance: 200)
        check("drop-paths-are-passive", passive())

        // MARK: The session ends while the button is still down (a cancel)
        _ = approachAndEnter()
        c.targetExited()
        check("still-open-near-the-top-after-leaving-target", c.view.isOpen)
        c.targetSessionEnded()
        check("session-end-closes-while-button-is-down", !c.view.isOpen && c.panel.ignoresMouseEvents)
        check("session-end-marks-press-spent", c.detector.phase == .spent && !c.isWaitingForDrop)
        inject(true, distance: 20)
        check("held-button-after-cancel-does-not-reopen", !c.view.isOpen)
        writeFile()
        inject(true, distance: 20)
        check("pasteboard-change-after-cancel-does-not-reopen", !c.view.isOpen && c.detector.phase == .spent)
        inject(false, distance: 20)
        check("release-after-cancel-returns-to-idle", c.detector.phase == .idle && !c.view.isOpen)
        check("next-drag-after-cancel-still-opens", approachAndEnter())
        inject(false, distance: 30)
        c.targetSessionEnded()
        check("session-end-after-release-settles-without-waiting", !c.isWaitingForDrop && !c.view.isOpen)
        // A drop followed by the session's own end: reported once, closed once.
        _ = approachAndEnter()
        _ = c.targetDropped(items: 1, hasFileURL: true)
        c.targetSessionEnded()
        check("drop-then-session-end-closes", !c.view.isOpen && c.detector.phase == .spent)
        inject(false, distance: 30)
        check("then-release-is-quiet", c.detector.phase == .idle && !c.isWaitingForDrop)
        // A session end with no drag in progress is ignored.
        c.targetSessionEnded()
        check("stray-session-end-is-ignored", !c.view.isOpen && c.detector.phase == .idle)

        // MARK: Giving the foreground back after a drop (first real run: the drop activated this app)
        handBackCalls = []
        fakeFront = 4242
        fakeActive = false
        _ = approachAndEnter()
        fakeActive = true
        fakeFront = me
        c.appActivityChanged(active: true)
        check("no-hand-back-while-the-drop-may-still-arrive", handBackCalls.isEmpty && c.view.isOpen)
        inject(false, distance: 30)
        _ = c.targetDropped(items: 1, hasFileURL: true)
        await settle(0.15)
        check("activation-during-drag-is-handed-back-once", handBackCalls == [4242])
        check("hand-back-leaves-the-island-closed", !c.view.isOpen && c.panel.ignoresMouseEvents)
        await settle(0.6)
        check("no-second-request-once-inactive", handBackCalls == [4242])
        // The same, with the activation arriving just after the drop.
        handBackCalls = []
        fakeFront = 5151
        fakeActive = false
        _ = approachAndEnter()
        inject(false, distance: 30)
        _ = c.targetDropped(items: 1, hasFileURL: true)
        check("nothing-to-hand-back-before-any-activation", handBackCalls.isEmpty)
        fakeActive = true
        fakeFront = me
        c.appActivityChanged(active: true)
        await settle(0.15)
        check("activation-after-drop-is-handed-back", handBackCalls == [5151])
        await settle(0.6)
        // A later drag that starts with this app already in front must not reuse the old target.
        handBackCalls = []
        fakeFront = me
        fakeActive = true
        _ = approachAndEnter()
        inject(false, distance: 30)
        _ = c.targetDropped(items: 1, hasFileURL: true)
        await settle(0.7)
        check("drag-started-with-this-app-in-front-is-never-handed-back", handBackCalls.isEmpty)
        fakeActive = false
        fakeFront = 4242
        // A drag that never touched the target leaves a later activation alone.
        handBackCalls = []
        fakeFront = 4242
        fakeActive = false
        inject(false, distance: 400)
        writeFile()
        inject(true, distance: 300)
        inject(true, distance: 30)
        inject(false, distance: 30)
        fakeActive = true
        c.appActivityChanged(active: true)
        await settle(0.15)
        check("activation-unrelated-to-a-drop-is-left-alone", handBackCalls.isEmpty)
        fakeActive = false
        // The user opening this app's own menu, with no drag anywhere.
        fakeActive = true
        c.appActivityChanged(active: true)
        await settle(0.15)
        check("activation-with-no-drag-is-left-alone", handBackCalls.isEmpty)
        fakeActive = false
        c.appActivityChanged(active: false)

        // MARK: Remedy B. Hand back the moment the app becomes active, with the file still held.
        func activate() {
            fakeActive = true
            fakeFront = me
            c.appActivityChanged(active: true)
        }
        func dropAndRelease() -> Bool {
            let taken = c.targetDropped(items: 1, hasFileURL: true)
            inject(false, distance: 30)
            return taken
        }
        check("one-remedy-shows-no-mark", c.view.remedyMark == nil && c.remedy == .afterDrag)
        c.remedies = [.atOnce]
        handBackCalls = []
        fakeFront = 4242
        fakeActive = false
        _ = approachAndEnter()
        activate()
        await settle(0.2)
        check("remedy-b-hands-back-during-the-drag", handBackCalls == [4242])
        check("remedy-b-keeps-the-island-open-for-the-drop", c.view.isOpen && !c.panel.ignoresMouseEvents)
        check("remedy-b-still-takes-the-drop", dropAndRelease() && !c.view.isOpen)
        await settle(0.8)
        check("remedy-b-asks-once-when-the-hand-back-holds", handBackCalls == [4242])
        // The system activating the app again after every hand-back must not become a tug of war.
        handBackCalls = []
        _ = approachAndEnter()
        for _ in 0..<5 {
            activate()
            await settle(0.2)
        }
        check("remedy-b-stops-after-three-requests-in-one-drag", handBackCalls.count == 3 && fakeActive)
        _ = dropAndRelease()
        await settle(0.2)
        check("remedy-b-end-of-drag-hands-back-what-is-left", handBackCalls.count == 4 && !fakeActive)
        await settle(0.8)

        // MARK: Remedy C. Forbid activation for the length of the drag.
        c.remedies = [.prohibit]
        handBackCalls = []
        fakeFront = 4242
        fakeActive = false
        check("no-policy-change-before-remedy-c", policyCalls.isEmpty && !c.policyProhibited)
        inject(false, distance: 400)
        writeFile()
        inject(true, distance: 300)
        check("remedy-c-leaves-the-policy-alone-far-from-the-top", policyCalls.isEmpty)
        inject(true, distance: 30)
        check("remedy-c-forbids-activation-as-the-island-opens", policyCalls == [true] && c.policyProhibited && c.view.isOpen)
        check("remedy-c-still-takes-the-drop", c.targetEntered() && dropAndRelease())
        check("remedy-c-stays-forbidden-just-after-the-drop", policyCalls == [true] && c.policyProhibited)
        await settle(0.6)
        // A second drag inside the delay: the first drag's restore must not lift the policy under it.
        _ = approachAndEnter()
        await settle(MagnetCoordinator.policyRestoreDelay - 0.6 + 0.4)
        check("remedy-c-earlier-restore-does-not-fire-under-a-later-drag", policyCalls == [true] && c.policyProhibited && c.view.isOpen)
        _ = dropAndRelease()
        await settle(MagnetCoordinator.policyRestoreDelay + 0.5)
        check("remedy-c-restores-the-policy-afterwards", policyCalls == [true, false] && !c.policyProhibited)
        // An activation that gets through anyway still falls back to remedy A.
        _ = approachAndEnter()
        activate()
        check("remedy-c-does-not-hand-back-mid-drag", handBackCalls.isEmpty)
        _ = dropAndRelease()
        await settle(0.2)
        check("remedy-c-falls-back-to-handing-back-after-the-drag", handBackCalls == [4242])
        await settle(MagnetCoordinator.policyRestoreDelay + 0.5)
        check("remedy-c-restored-again", policyCalls == [true, false, true, false] && !c.policyProhibited)

        // MARK: Rotation, one remedy per drag that comes near
        c.remedies = [.afterDrag, .atOnce, .prohibit]
        var order: [String] = []
        var marks: [String?] = []
        for _ in 0..<4 {
            _ = approachAndEnter()
            order.append(c.remedy.rawValue)
            marks.append(c.view.remedyMark)
            _ = dropAndRelease()
        }
        check("rotation-runs-a-b-c-then-a-again", order == ["A", "B", "C", "A"])
        check("rotation-shows-the-remedy-on-the-island", marks == ["A", "B", "C", "A"])
        // A drag that never comes near does not use up a turn.
        inject(false, distance: 400)
        writeFile()
        inject(true, distance: 300)
        inject(false, distance: 300)
        _ = approachAndEnter()
        check("drag-away-from-the-top-does-not-use-a-turn", c.remedy == .atOnce)
        _ = dropAndRelease()
        await settle(MagnetCoordinator.policyRestoreDelay + 0.5)
        check("rotation-leaves-the-policy-restored", !c.policyProhibited && policyCalls.last == false)
        c.remedies = [.afterDrag]
        handBackCalls = []
        fakeFront = 4242
        fakeActive = false

        // MARK: Twenty rounds
        var stable = true
        for _ in 0..<20 {
            inject(false, distance: 400)
            writeFile()
            inject(true, distance: 300)
            inject(true, distance: 30)
            stable = stable && c.view.isOpen && !c.panel.ignoresMouseEvents
            inject(false, distance: 30)
            stable = stable && !c.view.isOpen && c.panel.ignoresMouseEvents
        }
        check("twenty-rounds-open-and-close", stable)
        check("after-rounds-frame-unchanged", c.panel.frame == base)
        check("after-rounds-is-passive", passive())
        check("only-one-panel", NSApp.windows.filter { $0 is MagnetPanel }.count == 1)

        // MARK: What the real system lets this process read without any permission
        let drag = NSPasteboard(name: .drag)
        let count = drag.changeCount
        emit(["dragPasteboardChangeCountReadable": true, "dragPasteboardAccessBehavior": drag.accessBehavior.rawValue,
              "listenEventAccess": CGPreflightListenEventAccess()])
        check("real-drag-pasteboard-change-count-is-stable-at-rest", drag.changeCount == count)

        // Cost of the poll at both rates. Reads the button state, pointer position and
        // change count, and throws all three away. An observation, not a check.
        for (label, rate, seconds) in [("poll-8hz", 8.0, 5.0), ("poll-60hz", 60.0, 3.0)] {
            let cpu = cpuSeconds()
            let began = ProcessInfo.processInfo.systemUptime
            var reads = 0
            while ProcessInfo.processInfo.systemUptime - began < seconds {
                _ = NSEvent.pressedMouseButtons
                _ = NSEvent.mouseLocation
                _ = drag.changeCount
                reads += 1
                try? await Task.sleep(for: .seconds(1 / rate))
            }
            let wall = ProcessInfo.processInfo.systemUptime - began
            emit(["probe": label, "readsPerSecond": (Double(reads) / wall * 10).rounded() / 10,
                  "cpuPercent": ((cpuSeconds() - cpu) / wall * 10000).rounded() / 100])
        }

        if options.negativeControl { check("negative-control-must-fail", false) }
        emit(["total": passed + failed, "passed": passed, "failed": failed, "skipped": 0])
        return failed == 0
    }
}
