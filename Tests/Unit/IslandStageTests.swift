import CoreGraphics
import Foundation
import SwiftUI
import XCTest

final class IslandStageTests: XCTestCase {
    private func notchedScreen(
        midXHalfPoint: Bool = false
    ) -> IslandScreenTop {
        let gapX: CGFloat = midXHalfPoint ? 663.5 : 663.0
        let gapWidth: CGFloat = 186.0
        return IslandScreenTop(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 68, width: 1512, height: 882),
            safeAreaTop: 32,
            auxLeft: CGRect(x: 0, y: 950, width: gapX, height: 32),
            auxRight: CGRect(x: gapX + gapWidth, y: 950, width: 1512 - (gapX + gapWidth), height: 32),
            backingScale: 2.0
        )
    }

    private func externalScreen() -> IslandScreenTop {
        IslandScreenTop(
            displayID: 2,
            screenFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1415),
            safeAreaTop: 0,
            auxLeft: nil,
            auxRight: nil,
            backingScale: 2.0
        )
    }

    func testScreenGeometryValidatesNotchFallbackAndHalfPointProtection() {
        let notch = notchedScreen(midXHalfPoint: true)
        XCTAssertEqual(notch.mode, .notchFused)
        XCTAssertNotNil(notch.usableNotchGap)

        let compact = IslandLayoutEngine.layout(state: .compact, on: notch)
        XCTAssertNotNil(compact)
        XCTAssertEqual(compact?.panelFrame.maxY, notch.screenFrame.maxY)
        XCTAssertEqual(compact?.panelFrame.minX, floor(compact!.panelFrame.minX))
        XCTAssertEqual(compact?.panelFrame.width, ceil(compact!.panelFrame.width))
        // Verify centered island body maintains symmetric margins inside fixed canvas (no right-edge clipping).
        let unshiftedNotch = notchedScreen(midXHalfPoint: false)
        if let expanded = IslandLayoutEngine.layout(state: .expanded, on: unshiftedNotch) {
            let leftMargin = expanded.islandRect.minX
            let rightMargin = expanded.panelFrame.width - expanded.islandRect.maxX
            XCTAssertEqual(leftMargin, rightMargin, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(expanded.islandRect.minX, 0)
            XCTAssertLessThanOrEqual(expanded.islandRect.maxX, expanded.panelFrame.width)
        }
        XCTAssertNotNil(compact?.cameraExclusionRect)
        if let leftWing = compact?.leftWingRect, let excl = compact?.cameraExclusionRect, let rightWing = compact?.rightWingRect {
            XCTAssertLessThanOrEqual(leftWing.maxX, excl.minX)
            XCTAssertGreaterThanOrEqual(rightWing.minX, excl.maxX)
        }

        // Negative auxiliary width must fail CGRect usability check and fall back to detachedCapsule.
        let invalidAux = IslandScreenTop(
            displayID: 3,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            safeAreaTop: 32,
            auxLeft: CGRect(x: 0, y: 950, width: -10, height: 32),
            auxRight: CGRect(x: 849, y: 950, width: 663, height: 32)
        )
        XCTAssertEqual(invalidAux.mode, .detachedCapsule)

        let external = externalScreen()
        let capsule = IslandLayoutEngine.layout(state: .compact, on: external)
        XCTAssertEqual(capsule?.mode, .detachedCapsule)
        XCTAssertEqual(capsule?.panelFrame.maxY, floor(external.visibleFrame.maxY - IslandLayoutEngine.detachedTopOffset))
        XCTAssertNil(capsule?.cameraExclusionRect)
        XCTAssertEqual(capsule?.occludedLeft, 0)
        XCTAssertEqual(capsule?.occludedRight, 0)
    }

    func testMagnetZoneRespectsIslandHorizontalBoundsAndVerticalHysteresis() {
        let notch = notchedScreen()
        let layout = IslandLayoutEngine.layout(state: .dormant, on: notch)!
        let centerX = layout.screenFrame.midX

        // Inside horizontal magnet zone & within 60 pt top edge -> enters.
        XCTAssertTrue(layout.containsInDragMagnetZone(CGPoint(x: centerX, y: notch.screenFrame.maxY - 58), alreadyInside: false))
        // Far left menu bar corner -> strictly rejected (island horizontal zone only).
        XCTAssertFalse(layout.containsInDragMagnetZone(CGPoint(x: 24, y: notch.screenFrame.maxY - 20), alreadyInside: false))
        // Between 60 pt and 84 pt: does not enter fresh, stays inside with hysteresis.
        let betweenPoint = CGPoint(x: centerX, y: notch.screenFrame.maxY - 72)
        XCTAssertFalse(layout.containsInDragMagnetZone(betweenPoint, alreadyInside: false))
        XCTAssertTrue(layout.containsInDragMagnetZone(betweenPoint, alreadyInside: true))
        XCTAssertFalse(layout.containsInDragMagnetZone(CGPoint(x: centerX, y: notch.screenFrame.maxY - 90), alreadyInside: true))
    }

    func testStateMachineTransitionsAndOrthogonalTaskInvariants() {
        var ctx = IslandContext()

        // 1. Pointer hover wake waits for generation-matched timer; never holds key.
        let hoverEffects = IslandStateMachine.reduce(&ctx, event: .pointerEntered)
        XCTAssertEqual(ctx.state, .dormant)
        let wakeGen = ctx.generation
        XCTAssertTrue(hoverEffects.contains(.scheduleHoverWake(generation: wakeGen)))

        // Stale timer generation must be ignored.
        _ = IslandStateMachine.reduce(&ctx, event: .hoverWakeExpired(generation: wakeGen &- 1))
        XCTAssertEqual(ctx.state, .dormant)

        // Valid timer wakes into awake without taking Key.
        _ = IslandStateMachine.reduce(&ctx, event: .hoverWakeExpired(generation: wakeGen))
        XCTAssertEqual(ctx.state, .awake)
        XCTAssertFalse(ctx.holdsKey)

        // 2. Background task started while dormant/awake does not force expand.
        _ = IslandStateMachine.reduce(&ctx, event: .pointerLeft)
        XCTAssertEqual(ctx.state, .dormant)
        _ = IslandStateMachine.reduce(&ctx, event: .taskStarted)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertEqual(ctx.activeTasks, 1)

        // Task completion while dormant stays dormant.
        _ = IslandStateMachine.reduce(&ctx, event: .taskCompleted(summary: "Done"))
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertEqual(ctx.activeTasks, 0)

        // 3. Hotkey -> compact -> firstCharacterTyped -> expanded (SIG-03), Escape preserves running tasks.
        _ = IslandStateMachine.reduce(&ctx, event: .taskStarted)
        _ = IslandStateMachine.reduce(&ctx, event: .toggleInvoked)
        XCTAssertEqual(ctx.state, .compact)
        XCTAssertTrue(ctx.holdsKey)

        _ = IslandStateMachine.reduce(&ctx, event: .firstCharacterTyped)
        XCTAssertEqual(ctx.state, .expanded)
        XCTAssertTrue(ctx.holdsKey)

        let escEffects = IslandStateMachine.reduce(&ctx, event: .escapePressed)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertFalse(ctx.holdsKey)
        XCTAssertEqual(ctx.activeTasks, 1)
        XCTAssertTrue(escEffects.contains(.releaseKeyboard))

        // 4. Deliberate collect moves dormant directly into result with Jade Ripple (SIG-02 / SIG-04).
        let collectEffects = IslandStateMachine.reduce(&ctx, event: .deliberateCollect(summary: "Captured"))
        XCTAssertEqual(ctx.state, .result)
        XCTAssertFalse(ctx.holdsKey)
        XCTAssertTrue(collectEffects.contains { if case .triggerJadeRipple = $0 { return true }; return false })
        let holdGen = ctx.generation
        _ = IslandStateMachine.reduce(&ctx, event: .completionHoldExpired(generation: holdGen))
        XCTAssertEqual(ctx.state, .dormant)

        // 5. Drag magnet approaches in non-key awake state and completes to result on drop.
        _ = IslandStateMachine.reduce(&ctx, event: .dragApproached)
        XCTAssertEqual(ctx.state, .awake)
        XCTAssertTrue(ctx.isDragMagnetActive)
        XCTAssertFalse(ctx.holdsKey)

        let dropEffects = IslandStateMachine.reduce(&ctx, event: .dragDropped(fileCount: 2, summary: "2 items"))
        XCTAssertEqual(ctx.state, .result)
        XCTAssertFalse(ctx.isDragMagnetActive)
        XCTAssertFalse(ctx.holdsKey)
        XCTAssertTrue(dropEffects.contains { if case .triggerJadeRipple = $0 { return true }; return false })

        // 6. Task failure while dormant stays silent; failure while compact enters error.
        _ = IslandStateMachine.reduce(&ctx, event: .completionHoldExpired(generation: ctx.generation))
        XCTAssertEqual(ctx.state, .dormant)
        _ = IslandStateMachine.reduce(&ctx, event: .taskFailed(message: "Hidden"))
        XCTAssertEqual(ctx.state, .dormant)
        _ = IslandStateMachine.reduce(&ctx, event: .toggleInvoked)
        _ = IslandStateMachine.reduce(&ctx, event: .taskFailed(message: "Permission required"))
        XCTAssertEqual(ctx.state, .error)
        _ = IslandStateMachine.reduce(&ctx, event: .dismissError)
        XCTAssertEqual(ctx.state, .dormant)
    }

    func testStateMachineIsSendableOffMainActor() async {
        let initial = IslandContext()
        let finalState = await Task.detached { () -> IslandDisplayState in
            var copy = initial
            _ = IslandStateMachine.reduce(&copy, event: .toggleInvoked)
            _ = IslandStateMachine.reduce(&copy, event: .firstCharacterTyped)
            return copy.state
        }.value
        XCTAssertEqual(finalState, .expanded)
    }

    func testWingArbitratorEnforcesPriorityDwellAndOverflow() {
        var arbitrator = IslandWingArbitrator()
        arbitrator.submit(
            IslandWingClaim(
                id: "ambient.paste",
                pluginID: "builtin.clipboard",
                side: .left,
                priority: .ambient,
                label: "Paused",
                symbolName: "pause.circle",
                submittedAt: 1.0
            )
        )
        arbitrator.submit(
            IslandWingClaim(
                id: "task.export",
                pluginID: "builtin.flow",
                side: .left,
                priority: .task,
                label: "42%",
                symbolName: "arrow.triangle.branch",
                progress: 0.42,
                submittedAt: 1.0
            )
        )

        let first = arbitrator.resolve(at: 1.0)
        XCTAssertEqual(first.activeLeft?.id, "task.export")
        XCTAssertEqual(first.overflow.map(\.id), ["ambient.paste"])

        // Same priority submitted within 600 ms dwell must not flicker.
        arbitrator.submit(
            IslandWingClaim(
                id: "task.other",
                pluginID: "builtin.capture",
                side: .left,
                priority: .task,
                label: "Saving",
                symbolName: "viewfinder",
                submittedAt: 0.5
            )
        )
        let withinDwell = arbitrator.resolve(at: 1.2)
        XCTAssertEqual(withinDwell.activeLeft?.id, "task.export")

        // Error priority preempts immediately even during dwell.
        arbitrator.submit(
            IslandWingClaim(
                id: "err.perm",
                pluginID: "builtin.capture",
                side: .left,
                priority: .error,
                label: "Denied",
                symbolName: "exclamationmark.triangle",
                submittedAt: 1.3,
                expiresAt: 2.0
            )
        )
        let preempted = arbitrator.resolve(at: 1.3)
        XCTAssertEqual(preempted.activeLeft?.id, "err.perm")

        // Expired claim drops cleanly.
        let expired = arbitrator.resolve(at: 2.1)
        XCTAssertNotEqual(expired.activeLeft?.id, "err.perm")
    }

    func testDragApproachDetectorAndActivationGuardPreventFalseOpeningsAndSelfProhibit() {
        var detector = DragApproachDetector()
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let zone = (screen.midX - 230)...(screen.midX + 230)
        let nearPoint = CGPoint(x: screen.midX, y: screen.maxY - 30)

        // Establish initial changeCount while mouse button is up (stale file-url already on drag pasteboard).
        XCTAssertEqual(detector.process(DragSample(time: 0, primaryButtonDown: false, pointer: nearPoint, pasteboardChangeCount: 10), screenFrame: screen, horizontalRange: zone) { true }, [])
        // Pressing mouse without changing pasteboardCount must NEVER trigger file drag.
        XCTAssertEqual(detector.process(DragSample(time: 0.1, primaryButtonDown: true, pointer: nearPoint, pasteboardChangeCount: 10), screenFrame: screen, horizontalRange: zone) { true }, [])
        // Changing pasteboardCount to non-file content must stay closed.
        XCTAssertEqual(detector.process(DragSample(time: 0.2, primaryButtonDown: true, pointer: nearPoint, pasteboardChangeCount: 11), screenFrame: screen, horizontalRange: zone) { false }, [])
        XCTAssertEqual(detector.phase, .draggingOther)

        // New mouse press with changed count and `hasFileURL = true` triggers `.approached`.
        _ = detector.process(DragSample(time: 0.3, primaryButtonDown: false, pointer: nearPoint, pasteboardChangeCount: 11), screenFrame: screen, horizontalRange: zone) { false }
        let approached = detector.process(DragSample(time: 0.4, primaryButtonDown: true, pointer: CGPoint(x: screen.midX, y: screen.maxY - 300), pasteboardChangeCount: 12), screenFrame: screen, horizontalRange: zone) { true }
        XCTAssertEqual(approached, [])
        let entered = detector.process(DragSample(time: 0.5, primaryButtonDown: true, pointer: nearPoint, pasteboardChangeCount: 12), screenFrame: screen, horizontalRange: zone) { true }
        XCTAssertEqual(entered, [.approached])

        // DragActivationGuard: NEVER prohibits self when WeavePivot is already frontmost.
        var guardState = DragActivationGuard()
        XCTAssertFalse(guardState.beginApproachedDrag(frontmostPID: 42, selfPID: 42))
        XCTAssertNil(guardState.approachFrontmostPID)

        // External frontmost app triggers prohibition + hand-back cap (max 3).
        XCTAssertTrue(guardState.beginApproachedDrag(frontmostPID: 100, selfPID: 42))
        XCTAssertEqual(guardState.becameActive(at: 1.0, dragInProgress: true), 100)
        XCTAssertEqual(guardState.becameActive(at: 1.1, dragInProgress: true), 100)
        XCTAssertEqual(guardState.becameActive(at: 1.2, dragInProgress: true), 100)
        XCTAssertNil(guardState.becameActive(at: 1.3, dragInProgress: true))
    }

    func testSignatureModelsSamplingAndSearchMistShield() {
        XCTAssertFalse(InkBloomSpec.shouldRenderCanvas(blurRadius: 0.04, reduceMotion: false))
        XCTAssertFalse(InkBloomSpec.shouldRenderCanvas(blurRadius: 5.0, reduceMotion: true))
        XCTAssertTrue(InkBloomSpec.shouldRenderCanvas(blurRadius: 5.0, reduceMotion: false))

        XCTAssertFalse(ReturnFlightSpec.shouldAnimate(sourceScreenID: 1, islandScreenID: 2, reduceMotion: false))
        XCTAssertFalse(ReturnFlightSpec.shouldAnimate(sourceScreenID: 1, islandScreenID: 1, reduceMotion: true))
        XCTAssertTrue(ReturnFlightSpec.shouldAnimate(sourceScreenID: 1, islandScreenID: 1, reduceMotion: false))
        XCTAssertLessThanOrEqual(ReturnFlightSpec.duration, ReturnFlightSpec.maxAllowedDuration)

        XCTAssertFalse(JadeRippleSpec.isEnabled(reduceMotion: true))
        XCTAssertEqual(JadeRippleSpec.collarProtectedY(safeAreaTop: 32), 32)

        XCTAssertEqual(PointerSamplingPolicy.interval(nearTopEdge: false, islandVisible: false, primaryButtonDown: false), 1.0 / 8.0)
        XCTAssertEqual(PointerSamplingPolicy.interval(nearTopEdge: true, islandVisible: false, primaryButtonDown: false), 1.0 / 60.0)

        let items = [
            IslandSearchItem(id: "clip1", group: .clipboard, title: "API_SECRET_TOKEN", kindLabel: "Text", timeLabel: "1m"),
            IslandSearchItem(id: "cmd1", group: .command, title: "Open Settings", kindLabel: "⌘,", timeLabel: "")
        ]
        let maskedHits = IslandSearchEngine.search("o", in: items, mistEnabled: true)
        XCTAssertEqual(maskedHits.count, 2)
        XCTAssertTrue(maskedHits[0].isRedacted)
        XCTAssertEqual(maskedHits[0].displayTitle, "Text")
        XCTAssertFalse(maskedHits[1].isRedacted)
        XCTAssertEqual(maskedHits[1].displayTitle, "Open Settings")

        var session = IslandSearchSession()
        session.setQuery("settings")
        XCTAssertEqual(session.handleEscape(), .clearedQuery)
        XCTAssertEqual(session.query, "")
        XCTAssertEqual(session.handleEscape(), .collapseIsland)
    }

    @MainActor
    func testIslandSurfaceAndRippleViewModifiersInstantiateCleanlyWithoutMetalToolchain() {
        let shape = NotchIslandShape(
            midX: 260,
            width: 460,
            height: 70,
            earRadius: 10,
            bottomRadius: 18,
            isNotchFused: true
        )
        _ = IslandObsidianSurface(
            shape: shape,
            bloomAmount: 0.4,
            safeAreaTop: 32,
            canvasHeight: 310,
            showSheen: true,
            reduceMotion: false,
            reduceTransparency: false
        )
        .weaveJadeRipple(
            in: shape,
            origin: CGPoint(x: 260, y: 64),
            progress: 0.5,
            safeTop: 32,
            maxRadius: 240,
            reduceMotion: false
        )
        _ = WeaveProgressGlowView(activeTasks: 2, reduceMotion: false)
    }
}
