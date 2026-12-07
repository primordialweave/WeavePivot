import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveCalendarPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveFlowPlugin
@testable import WeaveMediaControlPlugin
@testable import WeaveQuickNotePlugin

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
            showDormantGoldRim: true,
            goldShimmerPhase: 0.45,
            goldShimmerIntensity: 0.85,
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

    func testCompartmentNavigationAndDropZoneStateMachineInvariants() {
        var ctx = IslandContext()
        XCTAssertEqual(ctx.activeCompartment, .hub)
        XCTAssertNil(ctx.hoveredDropZone)

        // Switching compartments opens expanded (unless in error) and updates activeCompartment cleanly.
        _ = IslandStateMachine.reduce(&ctx, event: .compartmentSelected(.shelf))
        XCTAssertEqual(ctx.activeCompartment, .shelf)
        XCTAssertEqual(ctx.state, .expanded)
        XCTAssertTrue(ctx.holdsKey)

        _ = IslandStateMachine.reduce(&ctx, event: .compartmentSelected(.activity))
        XCTAssertEqual(ctx.activeCompartment, .activity)
        XCTAssertEqual(ctx.state, .expanded)

        // Collapse back to dormant before testing drag magnet.
        _ = IslandStateMachine.reduce(&ctx, event: .escapePressed)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertFalse(ctx.holdsKey)

        // Drag magnet tracks hovered drop zone and clears it on retreat / drop / collapse.
        _ = IslandStateMachine.reduce(&ctx, event: .dragApproached)
        XCTAssertEqual(ctx.state, .awake)
        XCTAssertTrue(ctx.isDragMagnetActive)

        _ = IslandStateMachine.reduce(&ctx, event: .dropZoneChanged(.weft))
        XCTAssertEqual(ctx.hoveredDropZone, .weft)
        _ = IslandStateMachine.reduce(&ctx, event: .dropZoneChanged(.desk))
        XCTAssertEqual(ctx.hoveredDropZone, .desk)

        _ = IslandStateMachine.reduce(&ctx, event: .dragRetreated)
        XCTAssertNil(ctx.hoveredDropZone)
        XCTAssertEqual(ctx.state, .dormant)

        _ = IslandStateMachine.reduce(&ctx, event: .dragApproached)
        _ = IslandStateMachine.reduce(&ctx, event: .dropZoneChanged(.weft))
        _ = IslandStateMachine.reduce(&ctx, event: .dragDropped(fileCount: 1, summary: "note.txt"))
        XCTAssertNil(ctx.hoveredDropZone)
        XCTAssertEqual(ctx.state, .result)
    }

    func testDualDropDockSplitHysteresisAndLiveDormantWingsGeometry() {
        let notch = notchedScreen()

        // Dormant without live wings fits snugly over hardware notch.
        let dormantPlain = IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: false)!
        // Dormant with live wings expands horizontally while keeping belowNeckHeight == 0.
        let dormantWings = IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: true)!
        XCTAssertGreaterThan(dormantWings.islandRect.width, dormantPlain.islandRect.width)
        XCTAssertEqual(dormantWings.islandRect.height, dormantPlain.islandRect.height, accuracy: 0.01)

        // Dual-Zone Drop Dock (SIG-05) enlarges awake panel and splits 60/40 with ±6 pt deadband.
        let dropLayout = IslandLayoutEngine.layout(state: .awake, on: notch, isDragMagnetActive: true)!
        XCTAssertGreaterThanOrEqual(dropLayout.islandRect.width, 460)
        XCTAssertGreaterThanOrEqual(dropLayout.islandRect.height, notch.safeAreaTop + 96)

        let splitX = dropLayout.dropDockSplitX
        let expectedSplit = dropLayout.islandRect.minX + dropLayout.islandRect.width * 0.60
        XCTAssertEqual(splitX, expectedSplit, accuracy: 0.01)

        let panelH = dropLayout.panelFrame.height
        // Window coordinates are AppKit bottom-left; body center Y is near the top of the panel.
        let bodyWindowY = panelH - (dropLayout.islandRect.midY)

        // Far left -> Desk; far right -> Weft.
        XCTAssertEqual(
            dropLayout.dropZone(atWindowPoint: CGPoint(x: splitX - 24, y: bodyWindowY), panelHeight: panelH, previousZone: nil),
            .desk
        )
        XCTAssertEqual(
            dropLayout.dropZone(atWindowPoint: CGPoint(x: splitX + 24, y: bodyWindowY), panelHeight: panelH, previousZone: nil),
            .weft
        )

        // Inside ±6 pt deadband preserves previous zone to eliminate border jitter.
        XCTAssertEqual(
            dropLayout.dropZone(atWindowPoint: CGPoint(x: splitX + 4, y: bodyWindowY), panelHeight: panelH, previousZone: .desk),
            .desk
        )
        XCTAssertEqual(
            dropLayout.dropZone(atWindowPoint: CGPoint(x: splitX - 4, y: bodyWindowY), panelHeight: panelH, previousZone: .weft),
            .weft
        )

        // Outside drop dock silhouette returns nil.
        XCTAssertNil(
            dropLayout.dropZone(atWindowPoint: CGPoint(x: 2, y: 2), panelHeight: panelH, previousZone: .desk)
        )

        // Detached capsule mode also lays out live dormant wings & drop dock cleanly.
        let external = externalScreen()
        let detachedWings = IslandLayoutEngine.layout(state: .dormant, on: external, hasLiveDormantWings: true)!
        XCTAssertEqual(detachedWings.mode, .detachedCapsule)
        XCTAssertGreaterThanOrEqual(detachedWings.islandRect.width, 176)
        let detachedDrop = IslandLayoutEngine.layout(state: .awake, on: external, isDragMagnetActive: true)!
        XCTAssertGreaterThanOrEqual(detachedDrop.islandRect.height, 104)

        // Dormant click zone matches notch/capsule silhouette while keeping flanking menu bar strictly click-through.
        XCTAssertTrue(dormantPlain.containsDormantClickPoint(CGPoint(x: dormantPlain.islandScreenRect.midX, y: dormantPlain.islandScreenRect.midY)))
        XCTAssertTrue(dormantPlain.containsDormantClickPoint(CGPoint(x: dormantPlain.islandScreenRect.midX, y: dormantPlain.islandScreenRect.minY - 1)))
        // Flanking menu bar (even 4 pt outside the notch) stays 100% click-through (no ear-inflated box).
        XCTAssertFalse(dormantPlain.containsDormantClickPoint(CGPoint(x: dormantPlain.islandScreenRect.minX - 4, y: dormantPlain.islandScreenRect.midY)))
        XCTAssertFalse(dormantPlain.containsDormantClickPoint(CGPoint(x: dormantPlain.islandScreenRect.maxX + 4, y: dormantPlain.islandScreenRect.midY)))
        // Below the 1.5 pt visible gold rim stays click-through so app titlebars / Weft are never hijacked.
        XCTAssertFalse(dormantPlain.containsDormantClickPoint(CGPoint(x: dormantPlain.islandScreenRect.midX, y: dormantPlain.islandScreenRect.minY - 4)))

        // When Golden Weft is visible on notchFused: physical notch band stays clickable, below safeAreaTop yields to Weft.
        XCTAssertTrue(dormantPlain.containsDormantClickPoint(CGPoint(x: dormantPlain.islandScreenRect.midX, y: dormantPlain.islandScreenRect.midY), isWeftVisible: true))
        XCTAssertFalse(dormantPlain.containsDormantClickPoint(CGPoint(x: dormantPlain.islandScreenRect.midX, y: dormantPlain.screenFrame.maxY - dormantPlain.safeAreaTop - 1), isWeftVisible: true))

        // When Golden Weft is visible on detachedCapsule (notchless): yields 100% to Weft since both occupy the same band.
        let detachedDormant = IslandLayoutEngine.layout(state: .dormant, on: external)!
        XCTAssertTrue(detachedDormant.containsDormantClickPoint(CGPoint(x: detachedDormant.islandScreenRect.midX, y: detachedDormant.islandScreenRect.midY), isWeftVisible: false))
        XCTAssertFalse(detachedDormant.containsDormantClickPoint(CGPoint(x: detachedDormant.islandScreenRect.midX, y: detachedDormant.islandScreenRect.midY), isWeftVisible: true))
    }

    @MainActor
    func testDormantGoldRimRendersVisibleOutsetPixelsOutsidePhysicalNotchCutout() {
        let notchRect = CGRect(x: 201.5, y: 0, width: 185, height: 32)
        let shape = NotchIslandShape(
            midX: notchRect.midX,
            width: notchRect.width,
            height: notchRect.height,
            earRadius: 0,
            bottomRadius: 10,
            isNotchFused: true
        )
        let view = IslandObsidianSurface(
            shape: shape,
            bloomAmount: 0,
            safeAreaTop: 32,
            canvasHeight: 310,
            showSheen: false,
            showDormantGoldRim: true,
            goldShimmerPhase: 0.5,
            goldShimmerIntensity: 0.9,
            reduceMotion: false,
            reduceTransparency: false
        )
        .frame(width: 588, height: 310, alignment: .topLeading)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        guard let cgImage = renderer.cgImage else {
            XCTFail("Expected ImageRenderer to render IslandObsidianSurface")
            return
        }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        // Sample directly below the physical 32 pt notch bottom edge (y = 33.5 pt -> pixel y = 67 at 2x),
        // where the outward-offset gold rim must be clearly visible (warm gold R > B, strong alpha).
        let centerX = Int(notchRect.midX * 2.0)
        var maxGoldAlpha: CGFloat = 0
        var sawWarmGold = false
        for py in 64...71 {
            guard let color = bitmap.colorAt(x: centerX, y: py)?.usingColorSpace(.sRGB) else { continue }
            maxGoldAlpha = max(maxGoldAlpha, color.alphaComponent)
            if color.alphaComponent > 0.80 && color.redComponent > color.blueComponent + 0.25 {
                sawWarmGold = true
            }
        }
        XCTAssertGreaterThan(maxGoldAlpha, 0.80, "Expected strong visible gold rim pixels outside the 32 pt physical notch bottom edge")
        XCTAssertTrue(sawWarmGold, "Expected rich warm gold tint along the outward dormant rim")

        // Sample along BOTH left (x = 200 pt -> px = 400) and right (x = 388 pt -> px = 776) vertical outer edges
        // outside the 185 pt physical cutout; sides must maintain high burnished-gold opacity (not crushed to 0.42).
        let sideEdgeY = Int(16.0 * 2.0)
        var maxLeftAlpha: CGFloat = 0
        var sawLeftRim = false
        for px in 397...403 {
            guard let color = bitmap.colorAt(x: px, y: sideEdgeY)?.usingColorSpace(.sRGB) else { continue }
            maxLeftAlpha = max(maxLeftAlpha, color.alphaComponent)
            if color.alphaComponent > 0.75 && color.redComponent > color.blueComponent + 0.30 {
                sawLeftRim = true
            }
        }
        XCTAssertGreaterThan(maxLeftAlpha, 0.75, "Expected high-visibility gold rim opacity along the left vertical notch edge")
        XCTAssertTrue(sawLeftRim, "Expected rich burnished gold along the left vertical notch edge")

        var maxRightAlpha: CGFloat = 0
        var sawRightRim = false
        for px in 773...779 {
            guard let color = bitmap.colorAt(x: px, y: sideEdgeY)?.usingColorSpace(.sRGB) else { continue }
            maxRightAlpha = max(maxRightAlpha, color.alphaComponent)
            if color.alphaComponent > 0.75 && color.redComponent > color.blueComponent + 0.30 {
                sawRightRim = true
            }
        }
        XCTAssertGreaterThan(maxRightAlpha, 0.75, "Expected high-visibility gold rim opacity along the right vertical notch edge")
        XCTAssertTrue(sawRightRim, "Expected rich burnished gold along the right vertical notch edge")

        // Verify the top notch hardware seam (y = 0 pt -> pixel y = 0) stays strictly black without gold leak.
        if let seamColor = bitmap.colorAt(x: centerX, y: 0)?.usingColorSpace(.sRGB) {
            XCTAssertLessThan(seamColor.redComponent, 0.05)
            XCTAssertLessThan(seamColor.greenComponent, 0.05)
            XCTAssertLessThan(seamColor.blueComponent, 0.05)
        }

        // Verify static dormant gold rim (shimmer = 0) maintains clear chromatic & luminance contrast
        // against a pure white (#FFFFFF) maximized window / light menu bar on bottom, left, and right edges.
        let whiteBackdropView = ZStack(alignment: .topLeading) {
            Color.white
            IslandObsidianSurface(
                shape: shape,
                bloomAmount: 0,
                safeAreaTop: 32,
                canvasHeight: 310,
                showSheen: false,
                showDormantGoldRim: true,
                goldShimmerPhase: 0.5,
                goldShimmerIntensity: 0.0,
                reduceMotion: false,
                reduceTransparency: false
            )
        }
        .frame(width: 588, height: 310, alignment: .topLeading)
        let whiteRenderer = ImageRenderer(content: whiteBackdropView)
        whiteRenderer.scale = 2.0
        guard let whiteCG = whiteRenderer.cgImage else {
            XCTFail("Expected ImageRenderer to render white-backdrop IslandObsidianSurface")
            return
        }
        let whiteBitmap = NSBitmapImageRep(cgImage: whiteCG)
        let relativeLuminance: (NSColor) -> CGFloat = { c in
            0.2126 * pow(c.redComponent, 2.2) + 0.7152 * pow(c.greenComponent, 2.2) + 0.0722 * pow(c.blueComponent, 2.2)
        }

        var sawBottomWhiteContrast = false
        for py in 65...70 {
            guard let color = whiteBitmap.colorAt(x: centerX, y: py)?.usingColorSpace(.sRGB) else { continue }
            if color.redComponent - color.blueComponent > 0.35 && relativeLuminance(color) < 0.55 {
                sawBottomWhiteContrast = true
            }
        }
        XCTAssertTrue(sawBottomWhiteContrast, "Expected dormant bottom gold rim to remain clearly visible over a white window")

        var sawLeftWhiteContrast = false
        for px in 398...402 {
            guard let color = whiteBitmap.colorAt(x: px, y: sideEdgeY)?.usingColorSpace(.sRGB) else { continue }
            if color.redComponent - color.blueComponent > 0.35 && relativeLuminance(color) < 0.45 {
                sawLeftWhiteContrast = true
            }
        }
        XCTAssertTrue(sawLeftWhiteContrast, "Expected left vertical gold rim to maintain strong contrast over a light menu bar / white window")

        var sawRightWhiteContrast = false
        for px in 774...778 {
            guard let color = whiteBitmap.colorAt(x: px, y: sideEdgeY)?.usingColorSpace(.sRGB) else { continue }
            if color.redComponent - color.blueComponent > 0.35 && relativeLuminance(color) < 0.45 {
                sawRightWhiteContrast = true
            }
        }
        XCTAssertTrue(sawRightWhiteContrast, "Expected right vertical gold rim to maintain strong contrast over a light menu bar / white window")

        // Verify flat / reduceTransparency mode renders a crisp opaque rim without clipping.
        let flatView = IslandObsidianSurface(
            shape: shape,
            bloomAmount: 0,
            safeAreaTop: 32,
            canvasHeight: 310,
            showSheen: false,
            showDormantGoldRim: true,
            goldShimmerPhase: 0.5,
            goldShimmerIntensity: 0.0,
            reduceMotion: true,
            reduceTransparency: true
        )
        .frame(width: 588, height: 310, alignment: .topLeading)
        let flatRenderer = ImageRenderer(content: flatView)
        flatRenderer.scale = 2.0
        guard let flatCG = flatRenderer.cgImage else {
            XCTFail("Expected ImageRenderer to render flat IslandObsidianSurface")
            return
        }
        let flatBitmap = NSBitmapImageRep(cgImage: flatCG)
        var sawFlatGold = false
        for py in 65...70 {
            guard let color = flatBitmap.colorAt(x: centerX, y: py)?.usingColorSpace(.sRGB) else { continue }
            if color.alphaComponent > 0.85 && color.redComponent > color.blueComponent + 0.35 {
                sawFlatGold = true
            }
        }
        XCTAssertTrue(sawFlatGold, "Expected crisp opaque gold rim in reduceTransparency mode")
    }

    func testSwipeCompartmentRecognizerDebounceMomentumAndHorizontalScrollYield() {
        var recognizer = IslandSwipeCompartmentRecognizer()

        // Non-precise (mouse wheel) events pass through untouched.
        let mouseWheel = IslandSwipeCompartmentRecognizer.EventSample(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: false,
            isMomentum: false,
            hasPreciseDeltas: false,
            deltaX: 80,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false
        )
        XCTAssertEqual(recognizer.process(mouseWheel), .passThrough)

        // Inside horizontal scroll strip (Shelf) yields to scroll view.
        let insideShelf = IslandSwipeCompartmentRecognizer.EventSample(
            isBeganOrMayBegin: true,
            isEndedOrCancelled: false,
            isMomentum: false,
            hasPreciseDeltas: true,
            deltaX: -60,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: true
        )
        XCTAssertEqual(recognizer.process(insideShelf), .passThrough)

        // Vertical dominant gesture locks out horizontal switch until ended.
        let verticalStart = IslandSwipeCompartmentRecognizer.EventSample(
            isBeganOrMayBegin: true,
            isEndedOrCancelled: false,
            isMomentum: false,
            hasPreciseDeltas: true,
            deltaX: -4,
            deltaY: -18,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false
        )
        XCTAssertEqual(recognizer.process(verticalStart), .passThrough)
        let verticalFollow = IslandSwipeCompartmentRecognizer.EventSample(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: false,
            isMomentum: false,
            hasPreciseDeltas: true,
            deltaX: -90,
            deltaY: -2,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false
        )
        XCTAssertEqual(recognizer.process(verticalFollow), .passThrough)
        _ = recognizer.process(IslandSwipeCompartmentRecognizer.EventSample(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: true,
            isMomentum: false,
            hasPreciseDeltas: true,
            deltaX: 0,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false
        ))

        // Horizontal gesture triggers exactly ONCE per swipe, swallowing remainder & momentum.
        _ = recognizer.process(IslandSwipeCompartmentRecognizer.EventSample(
            isBeganOrMayBegin: true,
            isEndedOrCancelled: false,
            isMomentum: false,
            hasPreciseDeltas: true,
            deltaX: -20,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false
        ))
        let triggered = recognizer.process(IslandSwipeCompartmentRecognizer.EventSample(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: false,
            isMomentum: false,
            hasPreciseDeltas: true,
            deltaX: -36,
            deltaY: 1,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false
        ))
        XCTAssertEqual(triggered, .switchCompartment(1))

        // Subsequent drag frames in the same gesture are swallowed (no double-advance).
        let afterTrigger = recognizer.process(IslandSwipeCompartmentRecognizer.EventSample(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: false,
            isMomentum: false,
            hasPreciseDeltas: true,
            deltaX: -60,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false
        ))
        XCTAssertEqual(afterTrigger, .swallow)

        // Momentum frames after gesture end are also swallowed so trackpad inertia never jumps again.
        let momentum = IslandSwipeCompartmentRecognizer.EventSample(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: false,
            isMomentum: true,
            hasPreciseDeltas: true,
            deltaX: -80,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false
        )
        XCTAssertEqual(recognizer.process(momentum), .swallow)
    }

    func testIslandInteractiveHitRectIncludesBodyAndEarsAndExcludesOuterCanvas() {
        let notch = notchedScreen()
        let compact = IslandLayoutEngine.layout(state: .compact, on: notch)!

        // Center of island body in screen coordinates is interactive.
        let centerScreen = CGPoint(x: compact.islandScreenRect.midX, y: compact.islandScreenRect.midY)
        XCTAssertTrue(compact.containsInteractivePoint(centerScreen))

        // Outside the island body (far edge of the fixed canvas) must pass clicks through.
        let farOutside = CGPoint(x: compact.panelFrame.minX + 1, y: compact.panelFrame.minY + 1)
        XCTAssertFalse(compact.containsInteractivePoint(farOutside))

        // Notched awake wings must preserve >= 24 pt usable width per side outside cameraExclusionRect.
        let awake = IslandLayoutEngine.layout(state: .awake, on: notch, isDragMagnetActive: false)!
        XCTAssertNotNil(awake.leftWingRect)
        XCTAssertNotNil(awake.rightWingRect)
        XCTAssertGreaterThanOrEqual(awake.leftWingRect?.width ?? 0, 24)
        XCTAssertGreaterThanOrEqual(awake.rightWingRect?.width ?? 0, 24)
    }

    // MARK: - Phase 2: Golden Weft (`金纬`, ADR-021, CLP-12..CLP-17)

    func testWeaveWeftLayoutCatenaryKnotScrollAndAspectFitting() {
        let width: CGFloat = 1440
        let leftY = WeaveWeftLayout.ropeY(x: 0, width: width)
        let midY = WeaveWeftLayout.ropeY(x: width / 2, width: width)
        let rightY = WeaveWeftLayout.ropeY(x: width, width: width)
        XCTAssertEqual(leftY, WeaveWeftLayout.ropeTop, accuracy: 0.01)
        XCTAssertEqual(rightY, WeaveWeftLayout.ropeTop, accuracy: 0.01)
        XCTAssertEqual(midY, WeaveWeftLayout.ropeTop + WeaveWeftLayout.sag(width: width), accuracy: 0.01)
        XCTAssertGreaterThan(midY, leftY)

        XCTAssertNil(WeaveWeftLayout.knotX(pinnedCount: 0, totalCount: 5, width: width, size: .medium, scrollOffset: 0))

        let visible = WeaveWeftLayout.visibleCapacity(width: width, size: .medium)
        XCTAssertGreaterThanOrEqual(visible, 4)
        XCTAssertEqual(WeaveWeftLayout.maxScrollOffset(count: visible, width: width, size: .medium, pinnedCount: 1), 0)

        let overflowCount = visible + 4
        let maxOffset = WeaveWeftLayout.maxScrollOffset(count: overflowCount, width: width, size: .medium, pinnedCount: 2)
        XCTAssertGreaterThan(maxOffset, 0)

        let pinnedAtZero = WeaveWeftLayout.itemX(index: 0, count: overflowCount, width: width, size: .medium, scrollOffset: 0, pinnedCount: 2)
        let pinnedScrolled = WeaveWeftLayout.itemX(index: 0, count: overflowCount, width: width, size: .medium, scrollOffset: 160, pinnedCount: 2)
        XCTAssertEqual(pinnedAtZero, pinnedScrolled, accuracy: 0.01)

        let looseAtZero = WeaveWeftLayout.itemX(index: 3, count: overflowCount, width: width, size: .medium, scrollOffset: 0, pinnedCount: 2)
        let looseScrolled = WeaveWeftLayout.itemX(index: 3, count: overflowCount, width: width, size: .medium, scrollOffset: 160, pinnedCount: 2)
        XCTAssertEqual(looseScrolled - looseAtZero, 160, accuracy: 0.01)

        let knot = WeaveWeftLayout.knotX(pinnedCount: 2, totalCount: overflowCount, width: width, size: .medium, scrollOffset: 0)
        XCTAssertNotNil(knot)
        let lastPinnedX = WeaveWeftLayout.itemX(index: 1, count: overflowCount, width: width, size: .medium, scrollOffset: 0, pinnedCount: 2)
        XCTAssertGreaterThan(knot ?? 0, lastPinnedX)

        let wideFitted = WeaveWeftLayout.fittedContentSize(for: CGSize(width: 1920, height: 1080), size: .medium)
        XCTAssertLessThanOrEqual(wideFitted.width, WeaveWeftLayout.cardWidth(size: .medium))
        XCTAssertLessThanOrEqual(wideFitted.height, WeaveWeftLayout.photoMaxHeight(size: .medium))
        XCTAssertGreaterThanOrEqual(wideFitted.height, 54)
    }

    func testWeaveWeftCatalogOrdersPinnedLeftNewestRightAndRespectsOCRAndMistShield() {
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let t3 = Date(timeIntervalSince1970: 3_000)

        let pinned = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Pinned Contract"),
            contentFingerprint: "p1",
            isPinned: true,
            createdAt: t1,
            updatedAt: t1
        )
        let olderLoose = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            plainText: "InvoiceTotal 4280 RMB",
            contentFingerprint: "i1",
            isPinned: false,
            createdAt: t2,
            updatedAt: t2
        )
        let newestLoose = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Latest Note"),
            contentFingerprint: "n1",
            isPinned: false,
            createdAt: t3,
            updatedAt: t3
        )

        let normal = WeaveWeftCatalog.orderedItems(
            from: [newestLoose, olderLoose, pinned],
            hiddenIDs: [],
            searchQuery: "",
            mistEnabled: false
        )
        XCTAssertEqual(normal.pinnedCount, 1)
        XCTAssertEqual(normal.items.map(\.id), [pinned.id, olderLoose.id, newestLoose.id])

        // OCR image search matches while Mist Shield is off (`CLP-16`).
        let ocrHit = WeaveWeftCatalog.orderedItems(
            from: [newestLoose, olderLoose, pinned],
            hiddenIDs: [],
            searchQuery: "4280",
            mistEnabled: false
        )
        XCTAssertEqual(ocrHit.pinnedCount, 0)
        XCTAssertEqual(ocrHit.items.map(\.id), [olderLoose.id])

        // Mist Shield prevents searching secret text or OCR strings.
        let mistBlocked = WeaveWeftCatalog.orderedItems(
            from: [newestLoose, olderLoose, pinned],
            hiddenIDs: [],
            searchQuery: "4280",
            mistEnabled: true
        )
        XCTAssertTrue(mistBlocked.items.isEmpty)

        // Hidden IDs are filtered non-destructively.
        let hidden = WeaveWeftCatalog.orderedItems(
            from: [newestLoose, olderLoose, pinned],
            hiddenIDs: [olderLoose.id],
            searchQuery: "",
            mistEnabled: false
        )
        XCTAssertEqual(hidden.items.map(\.id), [pinned.id, newestLoose.id])
    }

    @MainActor
    func testWeaveWeftSearchRanksLatestMatchesBeforeCutoffAndCopiesFirstRank() async {
        let assets = (1...17).map { index in
            WeaveAsset(
                id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!,
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("Match \(index)"),
                contentFingerprint: "match-\(index)",
                isPinned: index == 16,
                updatedAt: Date(timeIntervalSince1970: Double(index == 16 ? 17 : index))
            )
        }
        let host = WeaveWeftHost()
        host.updateAssets(assets)
        host.reveal(openSearch: true, ignoreFullScreenCheck: true)
        defer { host.dismiss() }

        // A blank query also ranks pinned and loose cards together by recency.
        XCTAssertEqual(host.itemForShortcut(rank: 1)?.id, assets[15].id)
        host.searchQuery = "match"
        XCTAssertEqual(host.displayedItems.count, 16)
        XCTAssertFalse(host.displayedItems.contains { $0.id == assets[0].id })
        XCTAssertEqual(host.itemForShortcut(rank: 1)?.id, assets[15].id)
        XCTAssertEqual(host.itemForShortcut(rank: 2)?.id, assets[16].id)
        XCTAssertNil(host.itemForShortcut(rank: 9))
        XCTAssertNil(host.itemForShortcut(rank: 10))

        let orderedIDs = host.displayedItems.map(\.id)
        host.updateAssets(Array(assets.reversed()))
        XCTAssertEqual(host.displayedItems.map(\.id), orderedIDs)

        let copied = expectation(description: "Return copies the first ranked asset")
        host.onCopyAsset = { asset, plainTextOnly, _ in
            XCTAssertEqual(asset.id, assets[15].id)
            XCTAssertTrue(plainTextOnly)
            copied.fulfill()
            return .copiedOnly
        }
        host.submitSearchMatch(plainTextOnly: true)
        let completion = await XCTWaiter.fulfillment(of: [copied], timeout: 1)
        XCTAssertEqual(completion, .completed)
    }

    @MainActor
    func testWeaveWeftOffscreenSearchShortcutRevealsBeforeItCopies() async {
        let assets = (1...16).map { index in
            WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("Match \(index)"),
                contentFingerprint: "offscreen-\(index)",
                updatedAt: Date(timeIntervalSince1970: Double(index))
            )
        }
        let host = WeaveWeftHost()
        host.updateAssets(assets)
        host.reveal(openSearch: true, ignoreFullScreenCheck: true)
        defer { host.dismiss() }

        let copiedWhileOffscreen = expectation(description: "An offscreen search shortcut only scrolls")
        copiedWhileOffscreen.isInverted = true
        host.onCopyAsset = { _, _, _ in
            copiedWhileOffscreen.fulfill()
            return .copiedOnly
        }
        XCTAssertNil(host.itemForShortcut(rank: 8))
        XCTAssertNil(host.itemForShortcut(rank: 9))
        XCTAssertTrue(host.performShortcut(rank: 9, plainTextOnly: false))
        XCTAssertGreaterThan(host.scrollOffset, 0)
        XCTAssertEqual(host.itemForShortcut(rank: 9)?.id, assets[7].id)
        XCTAssertNil(host.itemForShortcut(rank: 1))

        host.submitSearchMatch(plainTextOnly: false)
        XCTAssertEqual(host.scrollOffset, 0)
        XCTAssertEqual(host.itemForShortcut(rank: 1)?.id, assets[15].id)
        let revealOnly = await XCTWaiter.fulfillment(of: [copiedWhileOffscreen], timeout: 0.1)
        XCTAssertEqual(revealOnly, .completed)

        let copied = expectation(description: "A second shortcut copies the now-visible card")
        host.onCopyAsset = { asset, _, _ in
            XCTAssertEqual(asset.id, assets[7].id)
            copied.fulfill()
            return .copiedOnly
        }
        XCTAssertTrue(host.performShortcut(rank: 9, plainTextOnly: false))
        XCTAssertTrue(host.performShortcut(rank: 9, plainTextOnly: false))
        let completion = await XCTWaiter.fulfillment(of: [copied], timeout: 1)
        XCTAssertEqual(completion, .completed)
    }

    @MainActor
    func testWeaveWeftMistHidesEditorAndPreservesDraftAcrossDismissal() {
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Initial text"),
            contentFingerprint: "mist-draft"
        )
        let host = WeaveWeftHost()
        host.updateAssets([asset])
        host.reveal(ignoreFullScreenCheck: true)
        defer { host.shutDown() }
        host.handleCardLongPress(asset)
        host.editingDraftText = "Unsaved draft"
        XCTAssertTrue(host.isInlineEditorVisible)

        host.setMistEnabled(true)
        XCTAssertFalse(host.isInlineEditorVisible)
        host.commitInlineEdit()
        host.dismiss()
        XCTAssertEqual(host.editingAsset?.id, asset.id)
        XCTAssertEqual(host.editingDraftText, "Unsaved draft")

        host.setMistEnabled(false)
        XCTAssertFalse(host.isInlineEditorVisible)
        host.reveal(ignoreFullScreenCheck: true)
        XCTAssertTrue(host.isInlineEditorVisible)
        XCTAssertEqual(host.editingDraftText, "Unsaved draft")
    }

    @MainActor
    func testWeaveWeftChecksOriginalScopeBeforeRestoringHiddenDraft() async throws {
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let clipboard = try await repository.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .inlineText("Synthetic dual-scope row"),
            contentFingerprint: "mist-deleted-draft"
        ))
        var clipboardVersion = clipboard
        clipboardVersion.scopes = [.clipboardHistory]
        var deskVersion = clipboard
        deskVersion.scopes = [.deskResident]

        let host = WeaveWeftHost()
        defer { host.shutDown() }
        let checkedBeyondSnapshot = expectation(description: "Check the original scope after it moves past the overlay snapshot")
        host.isInlineEditSourceAvailable = { asset in
            XCTAssertEqual(asset.scopes, [.clipboardHistory])
            let exists = try await repository.asset(id: asset.id, in: .clipboardHistory) != nil
            checkedBeyondSnapshot.fulfill()
            return exists
        }
        host.updateAssets([clipboardVersion])
        host.reveal(ignoreFullScreenCheck: true)
        host.handleCardLongPress(clipboardVersion)
        host.editingDraftText = "Unsaved privacy fixture"
        host.setMistEnabled(true)
        host.updateAssets([deskVersion])
        let initialCheck = await XCTWaiter.fulfillment(of: [checkedBeyondSnapshot], timeout: 1)
        XCTAssertEqual(initialCheck, .completed)
        XCTAssertEqual(host.editingDraftText, "Unsaved privacy fixture")

        host.dismiss()
        try await repository.clearClipboardHistory()
        let checkedAfterClear = expectation(description: "Check after clipboard history is cleared")
        host.isInlineEditSourceAvailable = { asset in
            let exists = try await repository.asset(id: asset.id, in: .clipboardHistory) != nil
            checkedAfterClear.fulfill()
            return exists
        }
        host.updateAssets([deskVersion])
        host.setMistEnabled(false)
        host.reveal(ignoreFullScreenCheck: true)
        XCTAssertFalse(host.isInlineEditorVisible)
        let clearCheck = await XCTWaiter.fulfillment(of: [checkedAfterClear], timeout: 1)
        XCTAssertEqual(clearCheck, .completed)
        let remainingDesk = try await repository.asset(id: clipboard.id, in: .deskResident)
        XCTAssertNotNil(remainingDesk)
        XCTAssertNil(host.editingAsset)
        XCTAssertTrue(host.editingDraftText.isEmpty)
    }

    @MainActor
    func testWeaveWeftMistBlocksPreviewActionsFromAnExistingMenu() async {
        let asset = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "mist-preview-action"
        )
        let host = WeaveWeftHost()
        let leakedPreview = expectation(description: "Masked assets cannot open a detached preview")
        leakedPreview.isInverted = true
        host.onQuickLook = { _ in leakedPreview.fulfill() }
        let existingEntry = host.contextMenuEntries(for: asset).first { $0.id.hasPrefix("item:desk.action.preview:") }
        guard case let .action(_, _, _, _, _, _, action)? = existingEntry?.kind else {
            XCTFail("Expected the preview option before enabling Mist Shield")
            return
        }
        host.setMistEnabled(true)
        XCTAssertFalse(host.contextMenuEntries(for: asset).contains { $0.id.hasPrefix("item:desk.action.preview:") })
        action()
        host.handleCardDoubleClick(asset)
        let completion = await XCTWaiter.fulfillment(of: [leakedPreview], timeout: 0.1)
        XCTAssertEqual(completion, .completed)
    }

    @MainActor
    func testWeaveWeftMistClosesVisibleZoomAndCancelsPendingPreview() async throws {
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Synthetic preview"),
            contentFingerprint: "mist-hover-zoom"
        )
        var settings = UserSettings.defaults
        settings.weftHoverZoomEnabled = true
        let host = WeaveWeftHost()
        host.applySettings(settings)
        host.updateAssets([asset])
        // Install after reveal to avoid ordering the main Weft panel on screen.
        host.reveal(ignoreFullScreenCheck: true)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        host.setCardHovering(asset, hovering: true)
        host.setMistEnabled(true)
        host.setMistEnabled(false)
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertFalse(NSApp.windows.contains {
            String(describing: type(of: $0)) == "WeaveWeftZoomPanel" && $0.isVisible
        })

        host.setCardHovering(asset, hovering: true)
        try await Task.sleep(for: .milliseconds(450))
        let zoom = try XCTUnwrap(NSApp.windows.first {
            String(describing: type(of: $0)) == "WeaveWeftZoomPanel" && $0.isVisible
        })
        host.setMistEnabled(true)
        XCTAssertFalse(zoom.isVisible)
        XCTAssertNil(zoom.contentView)
    }

    @MainActor
    func testWeaveWeftKeyRoutingRespectsWindowAndMarkedText() {
        final class FieldEditor: NSTextView {
            var composing = false
            override func hasMarkedText() -> Bool { composing }
        }

        let editor = FieldEditor(frame: .zero)
        let panel = WeaveWeftPanel(contentView: editor)
        let otherWindow = WeaveWeftPanel(contentView: NSView())
        XCTAssertTrue(panel.makeFirstResponder(editor))

        XCTAssertFalse(panel.shouldRouteKeyEvent(in: otherWindow, characters: "\r", modifiers: []))
        XCTAssertFalse(panel.shouldRouteKeyEvent(in: nil, characters: "\r", modifiers: []))
        editor.composing = true
        XCTAssertFalse(panel.shouldRouteKeyEvent(in: panel, characters: "\r", modifiers: []))
        XCTAssertFalse(panel.shouldRouteKeyEvent(in: panel, characters: nil, modifiers: []))
        XCTAssertFalse(panel.shouldRouteKeyEvent(in: panel, characters: "1", modifiers: .command))

        editor.composing = false
        XCTAssertTrue(panel.shouldRouteKeyEvent(in: panel, characters: "\r", modifiers: []))
        XCTAssertTrue(panel.shouldRouteKeyEvent(in: panel, characters: "1", modifiers: .command))
        XCTAssertFalse(panel.shouldRouteKeyEvent(in: panel, characters: "c", modifiers: .command))
        XCTAssertFalse(panel.shouldRouteKeyEvent(in: panel, characters: "z", modifiers: .command))
    }

    @MainActor
    func testWeaveWeftHostMultiSelectUndoInlineEditAndExternalFileSafety() async {
        @MainActor final class CaptureBox {
            var copiedTexts: [String] = []
            var toggledPinIDs: [UUID] = []
            var editedUpdates: [(UUID, String)] = []
        }
        let box = CaptureBox()

        let host = WeaveWeftHost()
        host.onCopyText = { text in
            box.copiedTexts.append(text)
            return true
        }
        host.onTogglePin = { asset in
            box.toggledPinIDs.append(asset.id)
        }
        host.onUpdateText = { asset, next in
            box.editedUpdates.append((asset.id, next))
        }

        let textA = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("First line"),
            contentFingerprint: "ta",
            createdAt: Date(timeIntervalSince1970: 10),
            updatedAt: Date(timeIntervalSince1970: 10)
        )
        let textB = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Second line"),
            contentFingerprint: "tb",
            createdAt: Date(timeIntervalSince1970: 20),
            updatedAt: Date(timeIntervalSince1970: 20)
        )
        let externalFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/non-destructive-spec.pdf"),
            contentFingerprint: "ef",
            createdAt: Date(timeIntervalSince1970: 30),
            updatedAt: Date(timeIntervalSince1970: 30)
        )
        let pinnedItem = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Pinned"),
            contentFingerprint: "tp",
            isPinned: true,
            createdAt: Date(timeIntervalSince1970: 5),
            updatedAt: Date(timeIntervalSince1970: 5)
        )

        host.updateAssets([textA, textB, externalFile, pinnedItem])
        host.reveal(openSearch: true, ignoreFullScreenCheck: true)
        XCTAssertTrue(host.isRevealed)
        XCTAssertTrue(host.isSearchActive)

        // Shift-click multi-select + merged copy (`CLP-15`).
        host.handleCardClick(textA, shiftHeld: true)
        host.handleCardClick(textB, shiftHeld: true)
        XCTAssertEqual(host.selectedIDs, [textA.id, textB.id])
        host.copySelectedItemsMerged()
        XCTAssertEqual(box.copiedTexts.last, "First line\nSecond line")

        // Escape clears selection first before closing the Golden Weft.
        host.handleEscape()
        XCTAssertTrue(host.selectedIDs.isEmpty)
        XCTAssertTrue(host.isRevealed)

        // Taking down an external reference affects only the Weft. Cmd+Z makes it visible again.
        host.takeDown(externalFile)
        XCTAssertTrue(host.hiddenFromWeftIDs.contains(externalFile.id))
        XCTAssertFalse(host.displayedItems.contains { $0.id == externalFile.id })
        XCTAssertTrue(host.undoLastAction())
        XCTAssertFalse(host.hiddenFromWeftIDs.contains(externalFile.id))
        XCTAssertTrue(host.displayedItems.contains { $0.id == externalFile.id })

        // Taking down a pinned item unpins rather than deleting.
        host.takeDown(pinnedItem)
        try? await Task.sleep(nanoseconds: 40_000_000)
        XCTAssertEqual(box.toggledPinIDs, [pinnedItem.id])
        XCTAssertTrue(host.displayedItems.contains { $0.id == pinnedItem.id })

        // Inline text follows the same visibility-only behavior.
        host.takeDown(textA)
        XCTAssertFalse(host.displayedItems.contains { $0.id == textA.id })
        XCTAssertTrue(host.undoLastAction())
        XCTAssertTrue(host.displayedItems.contains { $0.id == textA.id })

        // Long-press inline edit commits cleanly (`CLP-15`).
        host.handleCardLongPress(textB)
        XCTAssertEqual(host.editingAsset?.id, textB.id)
        host.editingDraftText = "Edited Second Line"
        host.commitInlineEdit()
        try? await Task.sleep(nanoseconds: 40_000_000)
        XCTAssertNil(host.editingAsset)
        XCTAssertEqual(box.editedUpdates.last?.0, textB.id)
        XCTAssertEqual(box.editedUpdates.last?.1, "Edited Second Line")

        // Instantiate WeaveWeftView cleanly on main actor.
        _ = WeaveWeftView(host: host)
        host.dismiss()
        XCTAssertFalse(host.isRevealed)
    }

    @MainActor
    func testWeaveWeftTakeDownAndUndoPreserveManagedPayloadAndDeskScope() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let blobID = UUID()
        let richText = Data(#"{\rtf1\ansi Weft regression}"#.utf8)
        let fingerprint = try await repository.storeManagedBlob(id: blobID, data: richText, fileExtension: "rtf")
        let managed = try await repository.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "rtf"),
            plainText: "Weft regression",
            contentFingerprint: fingerprint,
            byteCount: Int64(richText.count)
        ))
        let external = try await repository.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/synthetic/reference.txt"),
            contentFingerprint: "weft-external-reference"
        ))

        let host = WeaveWeftHost()
        host.updateAssets([managed, external])
        host.handleCardClick(managed, shiftHeld: true)
        host.handleCardClick(external, shiftHeld: true)
        host.takeDown(managed)

        let persistedWhileHidden = try await repository.query(AssetQuery(scope: .deskResident))
        let payloadWhileHidden = try await repository.readManagedBlob(id: blobID, fileExtension: "rtf")
        XCTAssertEqual(Set(persistedWhileHidden.map(\.id)), [managed.id, external.id])
        XCTAssertEqual(persistedWhileHidden.first(where: { $0.id == managed.id })?.scopes, managed.scopes)
        XCTAssertEqual(payloadWhileHidden, richText)
        XCTAssertEqual(host.hiddenFromWeftIDs, [managed.id, external.id])
        XCTAssertTrue(host.selectedIDs.isEmpty)
        host.updateAssets(persistedWhileHidden)
        XCTAssertTrue(host.displayedItems.isEmpty)

        XCTAssertTrue(host.undoLastAction())
        XCTAssertFalse(host.undoLastAction())
        XCTAssertEqual(Set(host.displayedItems.map(\.id)), [managed.id, external.id])
        let payloadAfterUndo = try await repository.readManagedBlob(id: blobID, fileExtension: "rtf")
        XCTAssertEqual(payloadAfterUndo, richText)
    }

    @MainActor
    func testJadePinOverlayManagerSupportsImageAndSelectableTextHold() {
        @MainActor final class HoldBox {
            var observedSets: [Set<UUID>] = []
        }
        let box = HoldBox()
        let manager = JadePinOverlayManager()
        manager.onHeldAssetIDsChanged = { ids in
            box.observedSets.append(ids)
        }

        let imageID = UUID()
        let textID = UUID()
        let sampleImage = NSImage(size: NSSize(width: 240, height: 160))

        manager.pin(assetID: imageID, payload: .image(sampleImage), presentWindow: false)
        manager.pin(assetID: textID, payload: .text(title: "Snippet", body: "let jade = true", onCopy: { _ in }), presentWindow: false)

        XCTAssertEqual(manager.count, 2)
        XCTAssertTrue(manager.isHeld(imageID))
        XCTAssertTrue(manager.isHeld(textID))
        XCTAssertEqual(box.observedSets.last, [imageID, textID])

        // Idempotent re-pin does not duplicate windows.
        manager.pin(assetID: textID, payload: .text(title: "Snippet", body: "let jade = true", onCopy: { _ in }), presentWindow: false)
        XCTAssertEqual(manager.count, 2)

        manager.unpin(assetID: imageID)
        XCTAssertEqual(manager.heldAssetIDs, [textID])

        manager.dismissAll()
        XCTAssertEqual(manager.count, 0)
        XCTAssertEqual(box.observedSets.last, [])
    }

    func testUserSettingsPhase2GoldRimAndWeftDefaultsAndLegacyDecoding() throws {
        let defaults = UserSettings.defaults
        XCTAssertEqual(defaults.islandGoldRimStyle, .pulseOnEvent)
        XCTAssertTrue(defaults.weftHoverEnabled)
        XCTAssertFalse(defaults.weftHoverZoomEnabled)
        XCTAssertEqual(defaults.weftSize, .medium)

        // Legacy JSON missing all Phase 2 fields decodes safely with approved defaults.
        let legacyJSON = #"{"clipboardPersistenceEnabled":true,"clipboardRetentionDays":30,"clipboardMaxItems":500}"#
        let decodedLegacy = try JSONDecoder().decode(UserSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.islandGoldRimStyle, .pulseOnEvent)
        XCTAssertTrue(decodedLegacy.weftHoverEnabled)
        XCTAssertFalse(decodedLegacy.weftHoverZoomEnabled)
        XCTAssertEqual(decodedLegacy.weftSize, .medium)

        var custom = UserSettings.defaults
        custom.islandGoldRimStyle = .ambientFlow
        custom.weftHoverEnabled = false
        custom.weftHoverZoomEnabled = true
        custom.weftSize = .large
        let roundTrip = try JSONDecoder().decode(UserSettings.self, from: JSONEncoder().encode(custom))
        XCTAssertEqual(roundTrip, custom)
    }

    @MainActor
    func testWeaveWeftFullScreenDetectorHandlesNotchedMacNativeFullScreenAndDesktopWindows() {
        let notchFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let notchVisible = CGRect(x: 0, y: 77, width: 1512, height: 872)

        // Native macOS full-screen TextEdit on notched 14" screen has bounds (0, 33, 1512, 949) (`MT-14`).
        XCTAssertTrue(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: notchVisible,
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: nil,
                frontmostWindowRects: [CGRect(x: 0, y: 33, width: 1512, height: 949)]
            )
        )
        // Authoritative AXFullScreen == true is always recognized immediately.
        XCTAssertTrue(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: notchVisible,
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: true,
                frontmostWindowRects: [CGRect(x: 0, y: 33, width: 1512, height: 949)]
            )
        )
        // Standard desktop window must NOT trigger full-screen guard.
        XCTAssertFalse(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: notchVisible,
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: false,
                frontmostWindowRects: [CGRect(x: 66, y: 48, width: 1380, height: 840)]
            )
        )
        // Maximized non-fullscreen window above Dock (height 872, stops above Dock) must NOT trigger full-screen guard.
        XCTAssertFalse(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: notchVisible,
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: nil,
                frontmostWindowRects: [CGRect(x: 0, y: 33, width: 1512, height: 872)]
            )
        )
        // Manually zoomed non-fullscreen window when Dock is auto-hidden AND AXFullScreen explicitly reports false.
        XCTAssertFalse(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 949),
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: false,
                frontmostWindowRects: [CGRect(x: 0, y: 33, width: 1512, height: 949)]
            )
        )
        // Fullscreen video player covering entire notched display (0, 0, 1512, 982) triggers even without AX.
        XCTAssertTrue(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: notchVisible,
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: false,
                frontmostWindowRects: [CGRect(x: 0, y: 0, width: 1512, height: 982)]
            )
        )
    }

    @MainActor
    func testWeaveWeftPassiveHoverAcquiresNonActivatingKeyForSpaceAndReleasesOnExit() {
        let host = WeaveWeftHost()
        let item = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Hover Space Preview"),
            contentFingerprint: "hover-space"
        )
        host.updateAssets([item])
        // Reveal before installing panel so the panel stays unordered/invisible during unit tests.
        host.reveal(openSearch: false, ignoreFullScreenCheck: true)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        guard let panel = NSApp.windows.first(where: { String(describing: type(of: $0)).contains("WeaveWeftPanel") }) else {
            XCTFail("Expected WeaveWeftPanel to be created")
            return
        }
        // Before hovering any card, passive panel does NOT claim key (`MT-15`).
        XCTAssertFalse(panel.canBecomeKey)

        // Hovering a hanging card enables non-activating key status so Space/Backspace reach the panel (`MT-17`).
        host.setCardHovering(item, hovering: true)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)

        // Leaving the card releases keyboard focus cleanly back to the underlying app.
        host.setCardHovering(item, hovering: false)
        XCTAssertFalse(panel.canBecomeKey)
    }

    // MARK: - Regression Tests for 2026-11-28 Hover Flicker & Island Manual Report Fixes

    func testDragApproachDetectorLatchesMouseDownBaselineAndClearsPointerInsideOnApproach() {
        // ISL-MT-13: synchronous `.leftMouseDown` latches pre-drag pasteboard count so an 8 Hz idle
        // poll cannot miss the baseline even if Finder bumps changeCount before the next poll tick.
        var detector = DragApproachDetector()
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let range: ClosedRange<CGFloat> = 462...1050

        detector.noteMouseDown(pasteboardChangeCount: 42)
        XCTAssertEqual(detector.phase, .pressed)
        XCTAssertEqual(detector.baselineChangeCount, 42)

        // Rapid second `.leftMouseDown` before an 8 Hz mouse-up poll must still latch the fresh baseline.
        detector.noteMouseDown(pasteboardChangeCount: 44)
        XCTAssertEqual(detector.phase, .pressed)
        XCTAssertEqual(detector.baselineChangeCount, 44)
        XCTAssertFalse(detector.isNear)

        // First poll arrives AFTER Finder already bumped drag pasteboard to 45 while moving near top edge.
        let signals = detector.process(
            DragSample(time: 1.0, primaryButtonDown: true, pointer: CGPoint(x: 756, y: 952), pasteboardChangeCount: 45),
            screenFrame: screen,
            horizontalRange: range,
            hasFileURL: { true }
        )
        XCTAssertEqual(detector.phase, .draggingFiles)
        XCTAssertTrue(detector.isNear)
        XCTAssertEqual(signals, [.approached])

        // ISL-MT-14: State machine clears stale `pointerInside` on `.dragApproached`, clears `isDropHovered`
        // when `.dropZoneChanged(nil)` arrives, and collapses back to `.dormant` on `.dragRetreated`.
        var ctx = IslandContext()
        ctx.pointerInside = true
        _ = IslandStateMachine.reduce(&ctx, event: .dragApproached)
        XCTAssertEqual(ctx.state, .awake)
        XCTAssertTrue(ctx.isDragMagnetActive)
        XCTAssertFalse(ctx.pointerInside)

        _ = IslandStateMachine.reduce(&ctx, event: .dropZoneChanged(.desk))
        XCTAssertTrue(ctx.isDropHovered)
        XCTAssertEqual(ctx.hoveredDropZone, .desk)

        _ = IslandStateMachine.reduce(&ctx, event: .dropZoneChanged(nil))
        XCTAssertFalse(ctx.isDropHovered)
        XCTAssertNil(ctx.hoveredDropZone)

        _ = IslandStateMachine.reduce(&ctx, event: .dragRetreated)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertFalse(ctx.isDragMagnetActive)
        XCTAssertFalse(ctx.isDropHovered)

        // `.dragApproached` must never override `.error`, and from `.compact` must release key into `.awake`.
        var errCtx = IslandContext(state: .error)
        _ = IslandStateMachine.reduce(&errCtx, event: .dragApproached)
        XCTAssertEqual(errCtx.state, .error)
        XCTAssertFalse(errCtx.isDragMagnetActive)

        var compactCtx = IslandContext(state: .compact, holdsKey: true)
        let compactEffects = IslandStateMachine.reduce(&compactCtx, event: .dragApproached)
        XCTAssertEqual(compactCtx.state, .awake)
        XCTAssertFalse(compactCtx.holdsKey)
        XCTAssertTrue(compactCtx.isDragMagnetActive)
        XCTAssertTrue(compactEffects.contains(.releaseKeyboard))
    }

    func testDormantLiveWingsShoulderClickAndWeftBoundaryExclusivity() {
        let notch = notchedScreen()
        // ISL-MT-03: Dormant live mist wings (`earRadius == 8`) accept clicks on both left/right wing
        // bodies and the top concave shoulder flare without inflating the lower body into menu bar items.
        let liveDormant = IslandLayoutEngine.layout(
            state: .dormant,
            on: notch,
            isDragMagnetActive: false,
            hasLiveDormantWings: true
        )!
        XCTAssertEqual(liveDormant.earRadius, 8)
        let leftWingCenter = CGPoint(x: liveDormant.islandScreenRect.minX + 18, y: liveDormant.islandScreenRect.midY)
        let rightWingCenter = CGPoint(x: liveDormant.islandScreenRect.maxX - 18, y: liveDormant.islandScreenRect.midY)
        XCTAssertTrue(liveDormant.containsDormantClickPoint(leftWingCenter, isWeftVisible: false))
        XCTAssertTrue(liveDormant.containsDormantClickPoint(rightWingCenter, isWeftVisible: false))

        // Top concave shoulder flare accepts clicks and hover, while lower body outside 1.5 pt remains menu-bar pass-through,
        // and points far above `screenFrame.maxY` (upper stacked display) do NOT falsely match.
        let leftShoulder = CGPoint(x: liveDormant.islandScreenRect.minX - 5, y: liveDormant.screenFrame.maxY - 2)
        let adjacentMenuIcon = CGPoint(x: liveDormant.islandScreenRect.minX - 5, y: liveDormant.islandScreenRect.minY + 4)
        let upperStackedMonitorPoint = CGPoint(x: liveDormant.islandScreenRect.minX - 5, y: liveDormant.screenFrame.maxY + 200)
        XCTAssertTrue(liveDormant.containsDormantClickPoint(leftShoulder, isWeftVisible: false))
        XCTAssertTrue(liveDormant.containsInHoverZone(leftShoulder, currentlyInside: false))
        XCTAssertFalse(liveDormant.containsDormantClickPoint(adjacentMenuIcon, isWeftVisible: false))
        XCTAssertFalse(liveDormant.containsDormantClickPoint(upperStackedMonitorPoint, isWeftVisible: false))
        XCTAssertFalse(liveDormant.containsInHoverZone(upperStackedMonitorPoint, currentlyInside: false))

        // While Weft is visible, exact seam pixel `y == screenFrame.maxY - safeAreaTop` yields strictly to Weft.
        let seamPixel = CGPoint(x: liveDormant.islandScreenRect.midX, y: notch.screenFrame.maxY - notch.safeAreaTop)
        let aboveSeam = CGPoint(x: liveDormant.islandScreenRect.midX, y: notch.screenFrame.maxY - notch.safeAreaTop + 1)
        XCTAssertFalse(liveDormant.containsDormantClickPoint(seamPixel, isWeftVisible: true))
        XCTAssertTrue(liveDormant.containsDormantClickPoint(aboveSeam, isWeftVisible: true))
    }

    func testDormantHoverZoneAppliesExitHysteresisToPreventJitter() {
        let notch = notchedScreen()
        let dormant = IslandLayoutEngine.layout(state: .dormant, on: notch)!
        // 4 pt outside dormant edge does NOT enter fresh, but stays inside once hovered (hysteresis).
        let edgeJitter = CGPoint(x: dormant.islandScreenRect.minX - 4, y: dormant.islandScreenRect.midY)
        XCTAssertFalse(dormant.containsInHoverZone(edgeJitter, currentlyInside: false))
        XCTAssertTrue(dormant.containsInHoverZone(edgeJitter, currentlyInside: true))
    }

    @MainActor
    func testNotchIslandOpenRimPathStartsBelowTopSeamAndGPUGoldRimLayerUpdatesCleanly() {
        let shape = NotchIslandShape(
            midX: 150,
            width: 186,
            height: 32,
            earRadius: 8,
            bottomRadius: 10,
            isNotchFused: true
        )
        let openPath = shape.openRimPath(topClipY: 1.5)
        XCTAssertFalse(openPath.isEmpty)
        XCTAssertGreaterThanOrEqual(openPath.boundingRect.minY, 1.49)
        XCTAssertEqual(openPath.boundingRect.maxY, 32, accuracy: 0.5)

        // ISL-MT-23: Verify GPU CoreAnimation rim view updates across normal, flat, high-contrast,
        // and reduceMotion states and stops cleanly with zero timers.
        let rimView = DormantGoldRimNSView(frame: NSRect(x: 0, y: 0, width: 220, height: 42))
        rimView.update(
            shape: shape,
            ambientActive: true,
            pulseToken: 1,
            reduceMotion: false,
            flat: false,
            increasedContrast: false
        )
        XCTAssertNil(rimView.hitTest(NSPoint(x: 110, y: 20)))
        rimView.update(
            shape: shape,
            ambientActive: false,
            pulseToken: 2,
            reduceMotion: false,
            flat: true,
            increasedContrast: true
        )
        rimView.update(
            shape: shape,
            ambientActive: true,
            pulseToken: 3,
            reduceMotion: true,
            flat: false,
            increasedContrast: false
        )
        rimView.stopAnimations()
    }

    @MainActor
    func testNonActivatingPanelsEnableMouseMovedAndTooltipActiveAlways() {
        // ISL-MT-18: Verify WeaveWeftPanel and JadePinnedWindow accept mouseMoved events and do not hide on deactivate,
        // and JadeTooltipPresenter keeps tooltips visible over non-activating panels (`hidesOnDeactivate == false`).
        let weftPanel = WeaveWeftPanel(contentView: NSView())
        XCTAssertTrue(weftPanel.acceptsMouseMovedEvents)
        XCTAssertFalse(weftPanel.hidesOnDeactivate)

        let pinned = JadePinnedWindow(
            payload: .text(title: "Pin", body: "Hello", onCopy: { _ in }),
            onClose: {}
        )
        XCTAssertTrue(pinned.acceptsMouseMovedEvents)
        XCTAssertFalse(pinned.hidesOnDeactivate)

        // Verify passive reveal does not trigger an extra `gustToken` breeze kick (single smooth slide-down),
        // and passive re-reveal while already visible keeps state intact without flicker.
        let weftHost = WeaveWeftHost()
        let item = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Stable Hover Card"),
            contentFingerprint: "stable-hover-card"
        )
        weftHost.updateAssets([item])
        let gustBeforeReveal = weftHost.gustToken
        weftHost.reveal(openSearch: false, ignoreFullScreenCheck: true)
        XCTAssertEqual(weftHost.gustToken, gustBeforeReveal)
        weftHost.reveal(openSearch: false, ignoreFullScreenCheck: true)
        XCTAssertEqual(weftHost.gustToken, gustBeforeReveal)
        XCTAssertTrue(weftHost.isRevealed)
        // Explicit breeze on live new-item arrival still bumps gustToken when revealed.
        weftHost.triggerBreeze()
        XCTAssertEqual(weftHost.gustToken, gustBeforeReveal + 1)
        weftHost.dismiss()
        XCTAssertFalse(weftHost.isRevealed)
    }

    @MainActor
    func testNonActivatingKeyReleaseKeepsVisiblePanelOrderedAndReleasesKeyCleanly() {
        let weftPanel = WeaveWeftPanel(contentView: NSView())
        weftPanel.setFrame(NSRect(x: 100, y: 600, width: 400, height: 180), display: false)
        weftPanel.holdsKey = true
        weftPanel.orderFrontRegardless()
        weftPanel.makeKey()
        XCTAssertTrue(weftPanel.isVisible)

        weftPanel.releaseKeyboard()
        XCTAssertFalse(weftPanel.holdsKey)
        XCTAssertFalse(weftPanel.isKeyWindow)
        // Crucial regression guard: releasing non-activating key must NEVER orderOut/blink the visible panel.
        XCTAssertTrue(weftPanel.isVisible)

        weftPanel.orderOut(nil)
    }

    @MainActor
    func testWeftKeepAliveMinScreenYHugsLowestCardBottomAndIgnoresCollapsedRects() {
        let panelFrame = CGRect(x: 0, y: 760, width: 1440, height: 208) // maxY = 968
        let cardA = UUID()
        let cardB = UUID()
        // Cards hang from y=25..138 in top-down window coords (well above panel bottom 208).
        let minY = WeaveWeftHost.keepAliveMinScreenY(
            panelFrame: panelFrame,
            cardHitRectsInWindow: [
                cardA: CGRect(x: 400, y: 25, width: 140, height: 100),
                cardB: CGRect(x: 560, y: 30, width: 140, height: 108)
            ],
            weftSize: .medium
        )
        // 968 - (138 + 12) = 818, which is 58 pt tighter than panelFrame.minY (760).
        XCTAssertEqual(minY, 818, accuracy: 0.5)
        XCTAssertGreaterThan(minY, panelFrame.minY + 40)

        // Collapsed / off-top transient rects (maxY <= 40) fall back to card-height geometry instead of
        // prematurely collapsing the keep-alive band to the top seam.
        let fallbackMinY = WeaveWeftHost.keepAliveMinScreenY(
            panelFrame: panelFrame,
            cardHitRectsInWindow: [
                cardA: CGRect(x: 400, y: -120, width: 140, height: 100)
            ],
            weftSize: .medium
        )
        let expectedFallbackBottom = WeaveWeftLayout.ropeTop
            + WeaveWeftLayout.sag(width: panelFrame.width)
            + WeaveWeftLayout.photoMaxHeight(size: .medium)
            + WeaveWeftLayout.cardFrameInset * 2
            + 18
        XCTAssertEqual(fallbackMinY, panelFrame.maxY - (expectedFallbackBottom + 12), accuracy: 0.5)

        // Empty weft hugs the compact empty hint pill rather than falling back to full card height.
        let emptyMinY = WeaveWeftHost.keepAliveMinScreenY(
            panelFrame: panelFrame,
            cardHitRectsInWindow: [:],
            weftSize: .large,
            isEmpty: true
        )
        let expectedEmptyBottom = WeaveWeftLayout.ropeTop
            + WeaveWeftLayout.sag(width: panelFrame.width)
            + 58
        XCTAssertEqual(emptyMinY, panelFrame.maxY - (expectedEmptyBottom + 12), accuracy: 0.5)
        XCTAssertGreaterThan(emptyMinY, fallbackMinY + 60)
    }

    @MainActor
    func testWeftPrunesStaleCardHitRectsAndAvoidsDoubleSearchFocusBump() {
        let weftHost = WeaveWeftHost()
        let itemA = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Item A"),
            contentFingerprint: "item-a"
        )
        weftHost.updateAssets([itemA])
        weftHost.updateCardHitRects([itemA.id: CGRect(x: 100, y: 24, width: 120, height: 96)])

        weftHost.reveal(openSearch: false, ignoreFullScreenCheck: true)
        let tokenBefore = weftHost.searchFocusToken
        weftHost.reveal(openSearch: true, ignoreFullScreenCheck: true)
        XCTAssertEqual(weftHost.searchFocusToken, tokenBefore + 1)

        // Removing all assets while dismissed/revealed must clear stale hit rects so phantom cards never hit-test.
        weftHost.updateAssets([])
        XCTAssertTrue(weftHost.displayedItems.isEmpty)
        XCTAssertNil(weftHost.hoveredAssetID)
    }

    @MainActor
    func testJadePinWindowDragGeometryAndClickThroughControlEscape() {
        let imageWindow = JadePinnedWindow(
            payload: .image(NSImage(size: NSSize(width: 360, height: 240))),
            onClose: {}
        )
        let frame = CGRect(x: 200, y: 200, width: 360, height: 240)
        imageWindow.setFrame(frame, display: false)

        // 1. Top bar drag works for image pin (outside top-right control strip and outer 6pt resize border).
        XCTAssertTrue(
            JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: CGPoint(x: 140, y: 220),
                windowSize: frame.size,
                isTextPayload: false,
                buttonCount: 2
            )
        )
        // Clicking the top-right control strip must NOT hijack button clicks as a window drag.
        XCTAssertFalse(
            JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: CGPoint(x: 335, y: 220),
                windowSize: frame.size,
                isTextPayload: false,
                buttonCount: 2
            )
        )
        // Outer resize border must remain resizable.
        XCTAssertFalse(
            JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: CGPoint(x: 180, y: 238),
                windowSize: frame.size,
                isTextPayload: false,
                buttonCount: 2
            )
        )
        // Text pins drag from top header strip, while body keeps text selection free.
        XCTAssertTrue(
            JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: CGPoint(x: 80, y: 215),
                windowSize: frame.size,
                isTextPayload: true,
                buttonCount: 3
            )
        )
        XCTAssertFalse(
            JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: CGPoint(x: 80, y: 120),
                windowSize: frame.size,
                isTextPayload: true,
                buttonCount: 3
            )
        )

        // 2. Enabling click-through (PIN) makes the body pass clicks through, EXCEPT when hovering the
        //    top-right control strip so the user can always unlock PIN or click X to close.
        imageWindow.setClickThrough(true)
        XCTAssertTrue(imageWindow.clickThroughEnabled)

        // Pointer over image body -> clicks pass through.
        imageWindow.updatePassThroughHitTesting(forScreenPoint: CGPoint(x: frame.minX + 120, y: frame.minY + 120))
        XCTAssertTrue(imageWindow.ignoresMouseEvents)

        // Pointer moves onto top-right control strip (PIN / X) -> hit-testing re-enabled!
        imageWindow.updatePassThroughHitTesting(forScreenPoint: CGPoint(x: frame.maxX - 24, y: frame.maxY - 20))
        XCTAssertFalse(imageWindow.ignoresMouseEvents)

        // User clicks PIN again to unlock -> full window becomes interactive again.
        imageWindow.toggleClickThrough()
        XCTAssertFalse(imageWindow.clickThroughEnabled)
        XCTAssertFalse(imageWindow.ignoresMouseEvents)

        imageWindow.close()
    }

    @MainActor
    func testWeftToggleSearchModeRestoresMouseHitTestingAndCancelsStaleCopiedFlash() async throws {
        let host = WeaveWeftHost()
        let item = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Weft CR-19 Fixture"),
            contentFingerprint: "weft-cr19"
        )
        host.updateAssets([item])
        host.reveal(openSearch: false, ignoreFullScreenCheck: true)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        let panel = try XCTUnwrap(host.panel)
        // Simulate passive click-through state when pointer is outside cards, then activate search via shortcut.
        panel.ignoresMouseEvents = true
        host.toggleSearchMode()
        XCTAssertTrue(host.isSearchActive)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertTrue(panel.canBecomeKey)

        // Rapid double copy cancels the first flash task so the second feedback is not cleared prematurely.
        host.onCopyAsset = { _, _, _ in .copiedOnly }
        host.triggerCopy(for: item, plainTextOnly: false, autoDismiss: false)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(host.copiedIDs.contains(item.id))

        host.triggerCopy(for: item, plainTextOnly: true, autoDismiss: false)
        // 650 ms later (> 1.15 s from the first copy, < 1.15 s from the second copy), badge must still be visible.
        try await Task.sleep(for: .milliseconds(650))
        XCTAssertTrue(host.copiedIDs.contains(item.id))
        XCTAssertEqual(host.copiedFeedbackByID[item.id], "clipboard.copiedPlainText")

        // After the second flash completes (~600 ms more), badge clears cleanly.
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertFalse(host.copiedIDs.contains(item.id))
        XCTAssertNil(host.copiedFeedbackByID[item.id])
    }

    private struct SilentTestHaptics: WeaveHapticsPerforming {
        @MainActor func perform(_ kind: WeaveHapticKind, reduceMotion: Bool) {}
    }

    @MainActor
    func testWeftRetainsKeyForImmediateUndoAfterTakingDownLastCardAndReleasesOnExit() throws {
        let host = WeaveWeftHost(haptics: SilentTestHaptics())
        let item = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Last Card Undo Fixture"),
            contentFingerprint: "mt17-last-card"
        )
        host.updateAssets([item])
        host.reveal(openSearch: false, ignoreFullScreenCheck: true)
        let beforeWindows = Set(NSApp.windows.map(ObjectIdentifier.init))
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        let panel = try XCTUnwrap(NSApp.windows.first {
            !beforeWindows.contains(ObjectIdentifier($0)) && String(describing: type(of: $0)).contains("WeaveWeftPanel")
        })
        panel.setFrame(CGRect(x: -9000, y: -9000, width: 1440, height: 208), display: false)
        host.updateCardHitRects([item.id: CGRect(x: 640, y: 20, width: 160, height: 120)])

        // 1. Blank area releases keyboard and stays click-through.
        let blankPoint = CGPoint(x: panel.frame.minX + 1400, y: panel.frame.maxY - 75)
        host.handlePointerSample(location: blankPoint, insideIslandZone: true)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertTrue(panel.ignoresMouseEvents)

        // 2. Hovering card acquires non-activating key eligibility.
        let cardPoint = CGPoint(x: panel.frame.minX + 720, y: panel.frame.maxY - 75)
        host.handlePointerSample(location: cardPoint, insideIslandZone: true)
        XCTAssertEqual(host.hoveredAssetID, item.id)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.ignoresMouseEvents)

        // 3. Taking down the last card keeps panel key-eligible for an immediate `⌘Z` even across 60 Hz pointer polls (`MT-17`).
        host.takeDown(item)
        XCTAssertTrue(host.displayedItems.isEmpty)
        XCTAssertNil(host.hoveredAssetID)
        XCTAssertTrue(panel.canBecomeKey)

        host.handlePointerSample(location: cardPoint, insideIslandZone: true)
        XCTAssertTrue(panel.canBecomeKey)

        // 4. Immediate `⌘Z` restores the card and clears pending-undo key hold once stack empties.
        let cmdZ = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            characters: "z",
            charactersIgnoringModifiers: "z",
            isARepeat: false,
            keyCode: 6
        ))
        panel.keyDown(with: cmdZ)
        XCTAssertEqual(host.displayedItems.map(\.id), [item.id])
        XCTAssertFalse(panel.canBecomeKey)

        // 5. Taking down again and moving pointer below the Weft band releases keyboard immediately.
        host.takeDown(item)
        XCTAssertTrue(panel.canBecomeKey)
        let outsideBelow = CGPoint(x: panel.frame.minX + 720, y: panel.frame.minY - 120)
        host.handlePointerSample(location: outsideBelow, insideIslandZone: false)
        XCTAssertFalse(panel.canBecomeKey)
    }

    @MainActor
    func testMistShieldClearsPreExistingWeftSearchQuery() {
        let weftHost = WeaveWeftHost(haptics: SilentTestHaptics())
        let item = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Confidential Query Target"),
            contentFingerprint: "mt21-weft-query"
        )
        weftHost.updateAssets([item])
        weftHost.reveal(openSearch: true, ignoreFullScreenCheck: true)
        weftHost.searchQuery = "Confidential"
        XCTAssertEqual(weftHost.displayedItems.count, 1)

        weftHost.setMistEnabled(true)
        XCTAssertTrue(weftHost.mistEnabled)
        XCTAssertEqual(weftHost.searchQuery, "")
    }

    @MainActor
    func testOpenWeftAcceptsExternalFileDragWithoutDismissingOnFocusLoss() throws {
        @MainActor final class DragProbeBox {
            var active = false
        }
        let dragProbe = DragProbeBox()
        let weftHost = WeaveWeftHost(haptics: SilentTestHaptics())
        weftHost.externalFileDragProbe = { dragProbe.active }
        weftHost.reveal(openSearch: true, ignoreFullScreenCheck: true)
        let beforeWindows = Set(NSApp.windows.map(ObjectIdentifier.init))
        weftHost.install(liveMonitoring: true)
        defer { weftHost.shutDown() }

        let panel = try XCTUnwrap(NSApp.windows.first {
            !beforeWindows.contains(ObjectIdentifier($0)) && String(describing: type(of: $0)).contains("WeaveWeftPanel")
        })
        panel.setFrame(CGRect(x: -9000, y: -9000, width: 1440, height: 256), display: false)

        let emptyCordPoint = CGPoint(x: panel.frame.minX + 300, y: panel.frame.maxY - 80)
        weftHost.handlePointerSample(location: emptyCordPoint, insideIslandZone: false)
        XCTAssertTrue(panel.ignoresMouseEvents, "Blank Weft cord must remain click-through outside external file drags")

        dragProbe.active = true
        weftHost.handlePointerSample(location: emptyCordPoint, insideIslandZone: false)
        XCTAssertFalse(panel.ignoresMouseEvents, "Open Weft must accept mouse/drop delivery during external .fileURL drags")
        XCTAssertTrue(weftHost.isRevealed)

        // Focus shift during an active external file drag must not dismiss search-revealed Weft (`MT-18`).
        if let weftPanel = panel as? WeaveWeftPanel {
            weftPanel.onKeyFocusLost?()
        }
        XCTAssertTrue(weftHost.isRevealed)
    }

    @MainActor
    func testWeftSharingPreservesSourceWindowAndUsesOriginalFile() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("weft-share-\(UUID().uuidString).txt")
        try Data("Synthetic share fixture".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let host = WeaveWeftHost(haptics: SilentTestHaptics())
        host.reveal(openSearch: true, ignoreFullScreenCheck: true)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }
        let panel = try XCTUnwrap(host.panel)
        panel.setFrame(CGRect(x: -9000, y: -9000, width: 1440, height: 256), display: false)
        let asset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: file.path),
            contentFingerprint: "weft-share-file"
        )
        host.thumbnailProvider = { _ in NSImage(size: NSSize(width: 16, height: 16)) }
        XCTAssertEqual(host.sharingItems(for: asset) as? [URL], [file])

        host.sharingSession = WeaveWeftSharingSession(items: [file]) { _ in }
        let outside = CGPoint(x: panel.frame.midX, y: panel.frame.minY - 100)
        host.handlePointerSample(location: outside, insideIslandZone: false)
        XCTAssertNil(host.hoverLeaveTimer)
        host.dismissIfClickedOutside(at: outside)
        panel.onKeyFocusLost?()
        XCTAssertTrue(host.isRevealed)
        XCTAssertNotNil(host.sharingSession)
        host.handleEscape()
        XCTAssertNil(host.sharingSession)
        XCTAssertTrue(host.isRevealed)

        host.sharingSession = WeaveWeftSharingSession(items: [file]) { _ in }
        host.setMistEnabled(true)
        XCTAssertNil(host.sharingSession)
        XCTAssertTrue(host.sharingItems(for: asset).isEmpty)
        host.setMistEnabled(false)
        try FileManager.default.removeItem(at: file)
        XCTAssertTrue(host.sharingItems(for: asset).isEmpty)
        host.dismissIfClickedOutside(at: outside)
        XCTAssertFalse(host.isRevealed)
    }

    @MainActor
    func testWeftAndIslandRetainedSearchKeepInstantHitsDuringDebounceAndInvertShiftFormat() async throws {
        let weftHost = WeaveWeftHost(haptics: SilentTestHaptics())
        let richData = Data("<b>Styled</b>".utf8)
        let recent = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "html"),
            plainText: "Recent alpha match",
            contentFingerprint: "weft-instant-recent",
            byteCount: Int64(richData.count)
        )
        let archived = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Archived alpha match"),
            contentFingerprint: "weft-instant-archived"
        )
        weftHost.updateAssets([recent])
        weftHost.onSearchRetainedAssets = { query, _ in
            query.lowercased().contains("alpha") ? [recent, archived] : []
        }
        weftHost.reveal(openSearch: true, ignoreFullScreenCheck: true)
        weftHost.searchQuery = "alpha"

        // Immediately (before the 150ms retained-search debounce completes), the fast in-memory match stays visible.
        XCTAssertEqual(weftHost.displayedItems.map(\.id), [recent.id])

        // After debounce completes, the older retained archive match is merged in smoothly.
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(Set(weftHost.displayedItems.map(\.id)), Set([recent.id, archived.id]))

        // When default format is Plain Text, Shift shortcut inverts to copy Original Format (`plainTextOnly == false`).
        var settings = UserSettings.defaults
        settings.clipboardPrefersPlainText = true
        weftHost.applySettings(settings)
        var capturedFlags: [Bool] = []
        weftHost.onCopyAsset = { _, plainTextOnly, _ in
            capturedFlags.append(plainTextOnly)
            return .copiedOnly
        }
        weftHost.searchQuery = ""
        weftHost.updateAssets([recent])
        XCTAssertTrue(weftHost.performShortcut(rank: 1, plainTextOnly: false))
        XCTAssertTrue(weftHost.performShortcut(rank: 1, plainTextOnly: true))
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(capturedFlags, [true, false])
    }

    func testDetachedCapsuleTrailingPositionAndFlatWeftGeometry() throws {
        // 1. Notchless display supports centered vs trailing detached capsule while staying in screen bounds.
        let external = externalScreen()
        let centered = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: external, detachedPosition: .center)
        )
        let trailing = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: external, detachedPosition: .trailing)
        )
        XCTAssertEqual(centered.mode, .detachedCapsule)
        XCTAssertEqual(trailing.mode, .detachedCapsule)
        XCTAssertGreaterThan(trailing.islandScreenRect.midX, centered.islandScreenRect.midX + 400)
        XCTAssertLessThanOrEqual(trailing.islandScreenRect.maxX, external.screenFrame.maxX)
        XCTAssertGreaterThanOrEqual(trailing.islandScreenRect.minX, external.screenFrame.minX)

        let trailingExpanded = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: external, detachedPosition: .trailing)
        )
        XCTAssertLessThanOrEqual(trailingExpanded.islandScreenRect.maxX, external.screenFrame.maxX)
        XCTAssertGreaterThanOrEqual(trailingExpanded.islandScreenRect.minX, external.screenFrame.minX)

        // 2. Physical notched display ignores trailing preference and remains fused to camera cutout.
        let notch = notchedScreen()
        let notchCenter = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, detachedPosition: .center)
        )
        let notchTrailing = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, detachedPosition: .trailing)
        )
        XCTAssertEqual(notchTrailing.mode, .notchFused)
        XCTAssertEqual(notchTrailing.islandScreenRect.midX, notchCenter.islandScreenRect.midX, accuracy: 0.01)

        // 3. Golden Weft flat layout stays completely horizontal at ropeTop while catenary sags in center.
        let width: CGFloat = 1440
        XCTAssertEqual(WeaveWeftLayout.ropeY(x: width / 2, width: width, flat: true), WeaveWeftLayout.ropeTop, accuracy: 0.001)
        XCTAssertEqual(WeaveWeftLayout.ropeY(x: 200, width: width, flat: true), WeaveWeftLayout.ropeTop, accuracy: 0.001)
        XCTAssertGreaterThan(WeaveWeftLayout.ropeY(x: width / 2, width: width, flat: false), WeaveWeftLayout.ropeTop + 10)
    }

    @MainActor
    func testWeftArtifactClassifierCoversAllTraditionalFormsAndRendersDualTheme() throws {
        // 1. Regular image vs WeavePivot capture screenshot -> Song scroll painting (`宋画立轴`)
        let photo = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "img-photo-1",
            sourceBundleID: "com.apple.Preview"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(photo), .scrollPainting(isScreenshot: false))

        let capture = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "capture-png:deadbeef",
            sourceBundleID: "com.willxue.pw.weavepivot"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(capture), .scrollPainting(isScreenshot: true))

        // 2. Plain text vs Rich text -> Xuan paper note (`乌丝栏宣纸花笺`)
        let plainText = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("青玉温润，清雅有序"),
            contentFingerprint: "txt-plain-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(plainText), .xuanPaperNote(isRichText: false))

        let richText = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "rtf"),
            plainText: "宋版花笺富文本",
            contentFingerprint: "txt-rich-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(richText), .xuanPaperNote(isRichText: true))

        // 3. Code & JSON snippets -> Bamboo code slip (`墨竹简牍`)
        let swiftCode = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("struct JadeCard: View {\n    func body() -> Int { return 1 }\n}"),
            contentFingerprint: "code-swift-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(swiftCode), .bambooCodeSlip(languageTag: "SWIFT"))

        let jsonSnippet = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("{\"theme\": \"celadon\", \"version\": 2}"),
            contentFingerprint: "code-json-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(jsonSnippet), .bambooCodeSlip(languageTag: "JSON"))

        // 4. Color values -> Pigment color dish (`丹青颜料碟`)
        let hexColor = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("#2D9E75"),
            contentFingerprint: "color-1"
        )
        if case let .pigmentColorDish(normalizedHex, _) = WeftArtifactClassifier.classify(hexColor) {
            XCTAssertEqual(normalizedHex, "#2D9E75")
        } else {
            XCTFail("Expected .pigmentColorDish for #2D9E75")
        }

        // 5. Links & URL text -> Notched jade plaque (`削肩青玉牌`)
        let linkAsset = WeaveAsset(
            kind: .link,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("https://developer.apple.com/design"),
            contentFingerprint: "link-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(linkAsset), .jadeLinkPlaque)

        let urlTextAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("https://swift.org/documentation"),
            contentFingerprint: "link-text-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(urlTextAsset), .jadeLinkPlaque)

        // 6. Local file vs directory -> Thread-bound folio (`线装书匣`)
        let docFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-Design.pdf"),
            contentFingerprint: "file-doc-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(docFile, isDirectoryOverride: false), .threadBoundFolio(isDirectory: false))
        XCTAssertEqual(WeftArtifactClassifier.classify(docFile, isDirectoryOverride: true), .threadBoundFolio(isDirectory: true))

        // 7. Multi-file Finder bundle -> Song brocade slipcase (`玉别书函 · 一函多册`)
        // Even if the lead file is a `.zip` or `.png`, a multi-file bundle must stay `.folioSlipcase`.
        let multiFileBundle = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-Release.zip"),
            contentFingerprint: "file-bundle-3",
            bundledFilePaths: [
                "/tmp/WeavePivot-Release.zip",
                "/tmp/WeavePivot-Design.pdf",
                "/tmp/WeavePivot-Preview.png"
            ]
        )
        XCTAssertEqual(
            WeftArtifactClassifier.classify(multiFileBundle, isDirectoryOverride: false),
            .folioSlipcase(fileCount: 3)
        )

        let twoFileBundle = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/draft-a.md"),
            contentFingerprint: "file-bundle-2",
            bundledFilePaths: ["/tmp/draft-a.md", "/tmp/draft-b.md"]
        )
        XCTAssertEqual(
            WeftArtifactClassifier.classify(twoFileBundle, isDirectoryOverride: false),
            .folioSlipcase(fileCount: 2)
        )

        // 8. Archive package -> Sealed archive casket (`封缄锦匣`)
        let zipFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-Release.zip"),
            contentFingerprint: "file-zip-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(zipFile, isDirectoryOverride: false), .sealedArchiveCasket(extensionLabel: "ZIP"))

        // 9. Legacy AppearancePreferences JSON without `weftCardStyle` migrates safely to `.artifact`.
        let legacyAppearanceJSON = """
        {
          "themeMode": "celadonLight",
          "weftLayoutStyle": "catenary"
        }
        """.data(using: .utf8)!
        let decodedAppearance = try JSONDecoder().decode(AppearancePreferences.self, from: legacyAppearanceJSON)
        XCTAssertEqual(decodedAppearance.weftCardStyle, .artifact)

        // 10. Smoke-render all 8 sculpted forms + Mist Shield veil in both Celadon Light and Obsidian Dark.
        let renderSamples: [(WeaveAsset, WeftArtifactForm)] = [
            (capture, .scrollPainting(isScreenshot: true)),
            (richText, .xuanPaperNote(isRichText: true)),
            (swiftCode, .bambooCodeSlip(languageTag: "SWIFT")),
            (hexColor, WeftArtifactClassifier.classify(hexColor)),
            (linkAsset, .jadeLinkPlaque),
            (docFile, .threadBoundFolio(isDirectory: true)),
            (multiFileBundle, .folioSlipcase(fileCount: 3)),
            (twoFileBundle, .folioSlipcase(fileCount: 2)),
            (zipFile, .sealedArchiveCasket(extensionLabel: "ZIP"))
        ]
        XCTAssertEqual(Set(renderSamples.map(\.1.kind)), Set(WeftArtifactKind.allCases))
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            for masked in [false, true] {
                for (asset, form) in renderSamples {
                    let view = WeftArtifactBodyView(
                        asset: asset,
                        form: form,
                        contentSize: CGSize(width: 148, height: 102),
                        thumbnail: nil,
                        isMasked: masked,
                        isSelected: false,
                        isHovering: false,
                        reduceTransparency: false
                    )
                    .padding(10)
                    .environment(\.colorScheme, scheme)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 1.0
                    XCTAssertNotNil(renderer.cgImage, "Failed to render \(form.kind.rawValue) in \(scheme) masked=\(masked)")
                }
            }
        }

        // 10. Smoke-render the carved Han Miuzhuan `織` cinnabar seal across scroll sizes.
        for sealSize in [CGFloat(16), 20, 48] {
            let sealRenderer = ImageRenderer(content: WeftAncientZhiSealView(size: sealSize).padding(4))
            sealRenderer.scale = 2.0
            XCTAssertNotNil(sealRenderer.cgImage, "Failed to render WeftAncientZhiSealView at size \(sealSize)")
        }
    }

    @MainActor
    func testWeftTextPreviewDoesNotUseFilenameFiligree() throws {
        let path = "/Users/Fixture/Projects/RELEASE-NOTES.md"
        let notes = [
            WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText(path),
                       contentFingerprint: "weft-path-text"),
            WeaveAsset(kind: .text, scopes: [.clipboardHistory],
                       payloadLocation: .inlineText("<!DOCTYPE html>\n<html lang=\"zh-CN\">\n<head>"),
                       contentFingerprint: "weft-html-text"),
            WeaveAsset(kind: .text, scopes: [.clipboardHistory],
                       payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "rtf"),
                       plainText: "First line of copied rich text\nSecond line",
                       contentFingerprint: "weft-rich-text", customAlias: "Text snippet")
        ]
        let file = WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: path),
            contentFingerprint: "weft-path-file"
        )

        func pixels(for asset: WeaveAsset, filigree: Bool) throws -> Data {
            var appearance = AppearancePreferences.defaults
            appearance.showsFiligree = filigree
            let view = WeftArtifactBodyView(
                asset: asset, form: WeftArtifactClassifier.classify(asset, isDirectoryOverride: false),
                contentSize: CGSize(width: 148, height: 102), thumbnail: nil,
                isMasked: false, isSelected: false, isHovering: false, reduceTransparency: false
            )
            .environment(\.jadeAppearance, appearance)
            .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            let stride = image.width * 4
            let bitmap = try XCTUnwrap(CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: stride,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return Data(bytes: try XCTUnwrap(bitmap.data), count: stride * image.height)
        }

        func changedChannelCount(_ lhs: Data, _ rhs: Data) -> Int {
            XCTAssertEqual(lhs.count, rhs.count)
            return zip(lhs, rhs).reduce(into: 0) { count, pair in
                if abs(Int(pair.0) - Int(pair.1)) > 12 { count += 1 }
            }
        }

        for note in notes {
            guard case .xuanPaperNote = WeftArtifactClassifier.classify(note) else {
                return XCTFail("Expected a text preview for \(note.contentFingerprint)")
            }
            let withFiligree = try pixels(for: note, filigree: true)
            let withoutFiligree = try pixels(for: note, filigree: false)
            XCTAssertEqual(changedChannelCount(withFiligree, withoutFiligree), 0, note.contentFingerprint)
        }
        let fileWithFiligree = try pixels(for: file, filigree: true)
        let fileWithoutFiligree = try pixels(for: file, filigree: false)
        XCTAssertGreaterThan(changedChannelCount(fileWithFiligree, fileWithoutFiligree), 0, "The filename plaque retains its border motif")

        if let path = ProcessInfo.processInfo.environment["WEFT_TEXT_PREVIEW_PROOF_DIR"] {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for style in [WeftCardStyle.artifact, .classic] {
                let host = WeaveWeftHost()
                var appearance = AppearancePreferences.defaults
                appearance.weftCardStyle = style
                appearance.motionRhythm = .reduced
                host.setAppearance(appearance, colorScheme: .light)
                host.updateAssets(notes + [file])
                host.reveal(ignoreFullScreenCheck: true)

                let image = try XCTUnwrap(renderInteractivePillCGImage(
                    WeaveWeftView(host: host).frame(width: 860, height: 220),
                    size: CGSize(width: 860, height: 220),
                    scale: 2
                ))
                let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try data.write(to: folder.appendingPathComponent("weft-text-\(style.rawValue).png"), options: .atomic)
            }
        }
    }

    @MainActor
    func testCodeFileUsesBambooAndFallbackFolioSpineStaysAtLeadingEdge() throws {
        let source = WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/Fixture/sync.ts"),
            contentFingerprint: "source-bamboo-ts"
        )
        let document = WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/Fixture/x.txt"),
            contentFingerprint: "folio-short-fallback-title"
        )
        let fileForm = WeftArtifactForm.threadBoundFolio(isDirectory: false)
        XCTAssertEqual(WeftArtifactClassifier.classify(source), .bambooCodeSlip(languageTag: "TS"))
        XCTAssertEqual(JadeInspectorArtifactPreviewCard.resolvedForm(for: source, hasThumbnail: false), .bambooCodeSlip(languageTag: "TS"))
        XCTAssertEqual(WeftArtifactClassifier.classify(source, isDirectoryOverride: true), .threadBoundFolio(isDirectory: true))
        XCTAssertEqual(WeftArtifactClassifier.classify(document), fileForm)

        func verifySpine(_ image: CGImage, label: String) throws {
            let bitmap = NSBitmapImageRep(cgImage: image)
            let edgeColors = try (12..<(bitmap.pixelsHigh - 12)).map { row in
                try XCTUnwrap(bitmap.colorAt(x: 5, y: row)?.usingColorSpace(.deviceRGB)).greenComponent
            }
            let darkest = try XCTUnwrap(edgeColors.min())
            let brightest = try XCTUnwrap(edgeColors.max())
            XCTAssertGreaterThan(brightest - darkest, 0.26, "\(label) should have stitches at the leading edge")
        }

        func card(_ asset: WeaveAsset, form: WeftArtifactForm, theme: ColorScheme) -> some View {
            WeftArtifactBodyView(
                asset: asset, form: form, contentSize: CGSize(width: 148, height: 102),
                thumbnail: nil, isMasked: false, isSelected: false, isHovering: false,
                reduceTransparency: false
            )
            .environment(\.colorScheme, theme)
        }

        for theme in [ColorScheme.light, .dark] {
            let folio = try XCTUnwrap(ImageRenderer(content: card(document, form: fileForm, theme: theme)).cgImage)
            try verifySpine(folio, label: "Hanging folio \(theme)")

            let inspector = JadeInspectorArtifactPreviewCard(asset: document, height: 160, thumbnail: nil, isMasked: false)
                .frame(width: 260)
                .environment(\.colorScheme, theme)
            let inspectorImage = try XCTUnwrap(ImageRenderer(content: inspector).cgImage)
            try verifySpine(inspectorImage, label: "Inspector folio \(theme)")

            if let output = ProcessInfo.processInfo.environment["WEFT_SOURCE_PROOF_DIR"] {
                let directory = URL(fileURLWithPath: output, isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let bamboo = try XCTUnwrap(ImageRenderer(
                    content: card(source, form: .bambooCodeSlip(languageTag: "TS"), theme: theme)
                ).cgImage)
                let samples = [("folio-card", folio), ("folio-inspector", inspectorImage), ("bamboo-card", bamboo)]
                for (name, image) in samples {
                    let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    try png.write(to: directory.appendingPathComponent("\(name)-\(theme).png"), options: .atomic)
                }
            }
        }
    }

    @MainActor
    func testInspectorArtifactPreviewCardAllEightFormsDualThemeAndMistShield() throws {
        _ = NSApplication.shared

        // 1. Verify external image files with a loaded thumbnail promote to Song Hanging Scroll while
        // non-image files, missing files, and archives keep their folio / casket forms.
        let externalPhotoFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/mountain-scroll.png"),
            contentFingerprint: "desk-ext-img-1"
        )
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: externalPhotoFile, hasThumbnail: true),
            .scrollPainting(isScreenshot: false)
        )
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: externalPhotoFile, hasThumbnail: false, isDirectoryOverride: false),
            .threadBoundFolio(isDirectory: false)
        )

        var missingPhotoFile = externalPhotoFile
        missingPhotoFile.sourceAvailability = .missingExternalFile
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: missingPhotoFile, hasThumbnail: true, isDirectoryOverride: false),
            .threadBoundFolio(isDirectory: false)
        )

        let pdfFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/Architecture-Spec.pdf"),
            contentFingerprint: "desk-ext-pdf-1"
        )
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: pdfFile, hasThumbnail: true, isDirectoryOverride: false),
            .threadBoundFolio(isDirectory: false)
        )

        let zipArchive = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-v0.2.zip"),
            contentFingerprint: "desk-ext-zip-1"
        )
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: zipArchive, hasThumbnail: true, isDirectoryOverride: false),
            .sealedArchiveCasket(extensionLabel: "ZIP")
        )

        let multiFilePhotoBundle = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/mountain-scroll.png"),
            contentFingerprint: "desk-ext-bundle-3",
            bundledFilePaths: [
                "/tmp/mountain-scroll.png",
                "/tmp/Architecture-Spec.pdf",
                "/tmp/WeavePivot-v0.2.zip"
            ]
        )
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: multiFilePhotoBundle, hasThumbnail: true, isDirectoryOverride: false),
            .folioSlipcase(fileCount: 3)
        )

        // 2. Build realistic specimens across all sculpted forms and verify rendering across Light, Dark, Opaque, and Mist Shield.
        let tempFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("WeavePivot-Inspector-Folder-\(UUID().uuidString.prefix(6))", isDirectory: true)
        try FileManager.default.createDirectory(at: tempFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempFolder) }

        let landscapeThumb: NSImage = {
            let img = NSImage(size: NSSize(width: 260, height: 150))
            img.lockFocus()
            NSGradient(
                starting: NSColor(calibratedRed: 0.85, green: 0.94, blue: 0.90, alpha: 1),
                ending: NSColor(calibratedRed: 0.48, green: 0.76, blue: 0.66, alpha: 1)
            )?.draw(in: NSRect(x: 0, y: 0, width: 260, height: 150), angle: -90)
            let hill = NSBezierPath()
            hill.move(to: NSPoint(x: 0, y: 0))
            hill.line(to: NSPoint(x: 0, y: 58))
            hill.curve(to: NSPoint(x: 260, y: 52), controlPoint1: NSPoint(x: 84, y: 98), controlPoint2: NSPoint(x: 176, y: 24))
            hill.line(to: NSPoint(x: 260, y: 0))
            hill.close()
            NSColor(calibratedRed: 0.14, green: 0.42, blue: 0.34, alpha: 0.86).setFill()
            hill.fill()
            img.unlockFocus()
            return img
        }()

        let captureThumb: NSImage = {
            let img = NSImage(size: NSSize(width: 260, height: 150))
            img.lockFocus()
            NSColor(calibratedRed: 0.08, green: 0.14, blue: 0.13, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 260, height: 150).fill()
            NSColor(calibratedRed: 0.16, green: 0.30, blue: 0.26, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 16, y: 18, width: 228, height: 114), xRadius: 10, yRadius: 10).fill()
            NSColor(calibratedRed: 0.28, green: 0.78, blue: 0.60, alpha: 0.92).setFill()
            NSBezierPath(roundedRect: NSRect(x: 32, y: 88, width: 88, height: 22), xRadius: 6, yRadius: 6).fill()
            NSColor.white.withAlphaComponent(0.75).setFill()
            NSBezierPath(roundedRect: NSRect(x: 32, y: 56, width: 164, height: 12), xRadius: 4, yRadius: 4).fill()
            NSBezierPath(roundedRect: NSRect(x: 32, y: 34, width: 124, height: 10), xRadius: 4, yRadius: 4).fill()
            img.unlockFocus()
            return img
        }()

        let pdfThumb: NSImage = {
            let img = NSImage(size: NSSize(width: 210, height: 260))
            img.lockFocus()
            NSColor(calibratedRed: 0.99, green: 0.985, blue: 0.965, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 210, height: 260).fill()
            NSColor(calibratedRed: 0.14, green: 0.46, blue: 0.38, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 20, y: 212, width: 170, height: 24), xRadius: 5, yRadius: 5).fill()
            NSColor(calibratedRed: 0.30, green: 0.36, blue: 0.34, alpha: 0.72).setFill()
            for row in 0..<6 {
                let w: CGFloat = row == 5 ? 105 : 164
                NSBezierPath(roundedRect: NSRect(x: 22, y: CGFloat(182 - row * 24), width: w, height: 9), xRadius: 3, yRadius: 3).fill()
            }
            img.unlockFocus()
            return img
        }()

        let sampleBundleThumbs: [String: NSImage] = [
            "/tmp/mountain-scroll.png": landscapeThumb,
            "/tmp/Architecture-Spec.pdf": pdfThumb
        ]

        let samples: [(WeaveAsset, NSImage?)] = [
            (
                WeaveAsset(
                    kind: .image,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "insp-scroll-photo",
                    sourceBundleID: "com.apple.Preview"
                ),
                landscapeThumb
            ),
            (
                WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "capture-png:insp-demo",
                    sourceBundleID: "com.willxue.pw.weavepivot"
                ),
                captureThumb
            ),
            (
                WeaveAsset(
                    kind: .text,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "rtf"),
                    plainText: "青玉流光·宋版摘录\n温润青玉与液态玻璃相融，织台与剪贴板右侧预览同步呈现八雅器物。",
                    contentFingerprint: "insp-xuan-rich"
                ),
                nil
            ),
            (
                WeaveAsset(
                    kind: .text,
                    scopes: [.clipboardHistory],
                    payloadLocation: .inlineText("struct JadeCard: View {\n    func body() -> some View {\n        return JadeInspectorArtifactPreviewCard(...)\n    }\n}"),
                    contentFingerprint: "insp-bamboo-code"
                ),
                nil
            ),
            (
                WeaveAsset(
                    kind: .text,
                    scopes: [.clipboardHistory],
                    payloadLocation: .inlineText("#2D9E75"),
                    contentFingerprint: "insp-pigment-hex"
                ),
                nil
            ),
            (
                WeaveAsset(
                    kind: .link,
                    scopes: [.clipboardHistory],
                    payloadLocation: .inlineText("https://developer.apple.com/design/human-interface-guidelines"),
                    contentFingerprint: "insp-link-plaque"
                ),
                nil
            ),
            (
                WeaveAsset(
                    kind: .file,
                    scopes: [.deskResident],
                    payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: tempFolder.path),
                    contentFingerprint: "insp-folder-folio"
                ),
                nil
            ),
            (
                multiFilePhotoBundle,
                nil
            ),
            (
                zipArchive,
                nil
            )
        ]

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            for opaque in [false, true] {
                for masked in [false, true] {
                    for (asset, thumb) in samples {
                        let card = JadeInspectorArtifactPreviewCard(
                            asset: asset,
                            height: 158,
                            thumbnail: masked ? nil : thumb,
                            bundleThumbnails: (masked || !asset.isMultiFileBundle) ? [:] : sampleBundleThumbs,
                            isMasked: masked,
                            missingSourceBadgeText: "源文件已移动",
                            relocateActionTitle: "重新定位",
                            onRelocate: {},
                            onOpenURL: { _ in }
                        )
                        .frame(width: 296)
                        .padding(10)
                        .environment(\.colorScheme, scheme)
                        .environment(\.jadeForceOpaqueFallback, opaque)

                        let rendered = renderInteractivePillCGImage(card)
                        XCTAssertNotNil(
                            rendered,
                            "Inspector card failed render for \(asset.contentFingerprint) scheme=\(scheme) opaque=\(opaque) masked=\(masked)"
                        )
                    }
                }
            }
        }

        // 3. Also verify missing-external-file recovery card, focused sub-file preview, and sub-file list render cleanly.
        let missingCard = JadeInspectorArtifactPreviewCard(
            asset: missingPhotoFile,
            height: 158,
            thumbnail: nil,
            isMasked: false,
            missingSourceBadgeText: "Missing source",
            relocateActionTitle: "Relocate",
            onRelocate: {}
        )
        .frame(width: 296)
        .padding(8)
        .environment(\.colorScheme, .dark)
        XCTAssertNotNil(renderInteractivePillCGImage(missingCard))

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let focusedInspector = VStack(spacing: 10) {
                JadeInspectorArtifactPreviewCard(
                    asset: multiFilePhotoBundle,
                    height: 158,
                    thumbnail: nil,
                    bundleThumbnails: sampleBundleThumbs,
                    focusedBundlePath: "/tmp/Architecture-Spec.pdf",
                    isMasked: false,
                    onClearFocusedBundlePath: {},
                    onQuickLookBundlePath: { _ in }
                )
                JadeBundleFileListView(
                    paths: multiFilePhotoBundle.allExternalFilePaths,
                    thumbnails: sampleBundleThumbs,
                    focusedPath: "/tmp/Architecture-Spec.pdf",
                    moreOverflowText: { "+\($0)" },
                    quickLookTitle: "Quick Look",
                    onToggleFocus: { _ in },
                    onQuickLookIndex: { _ in }
                )
            }
            .frame(width: 296)
            .padding(12)
            .jadeSurface(.shell, radius: 20)
            .environment(\.colorScheme, scheme)
            XCTAssertNotNil(renderInteractivePillCGImage(focusedInspector))

            let weftRealPreviewSlipcase = WeftArtifactBodyView(
                asset: multiFilePhotoBundle,
                form: .folioSlipcase(fileCount: 3),
                contentSize: CGSize(width: 148, height: 102),
                thumbnail: nil,
                bundleThumbnails: sampleBundleThumbs,
                isMasked: false,
                isSelected: false,
                isHovering: false,
                reduceTransparency: false
            )
            .padding(10)
            .environment(\.colorScheme, scheme)
            XCTAssertNotNil(ImageRenderer(content: weftRealPreviewSlipcase).cgImage)
        }

        // 4. Optional high-res visual QA sheet output when TEST_RUNNER_INSPECTOR_ARTIFACT_PROOF_DIR is set.
        if let proofDir = ProcessInfo.processInfo.environment["INSPECTOR_ARTIFACT_PROOF_DIR"], !proofDir.isEmpty {
            let folder = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (scheme, tag) in [(ColorScheme.light, "light"), (ColorScheme.dark, "dark")] {
                let sheet = VStack(spacing: 16) {
                    ForEach([false, true], id: \.self) { masked in
                        VStack(spacing: 12) {
                            ForEach([0..<3, 3..<6, 6..<samples.count], id: \.lowerBound) { rowRange in
                                HStack(spacing: 14) {
                                    ForEach(rowRange, id: \.self) { idx in
                                        let (asset, thumb) = samples[idx]
                                        JadeInspectorArtifactPreviewCard(
                                            asset: asset,
                                            height: 158,
                                            thumbnail: masked ? nil : thumb,
                                            bundleThumbnails: (masked || !asset.isMultiFileBundle) ? [:] : sampleBundleThumbs,
                                            isMasked: masked,
                                            onOpenURL: { _ in }
                                        )
                                        .frame(width: 296)
                                        .padding(12)
                                        .jadeSurface(.shell, radius: 20)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(20)
                .background(JadeWallpaper(backdropOverride: .landscape))
                .environment(\.colorScheme, scheme)

                let hosting = NSHostingView(rootView: sheet)
                hosting.appearance = scheme == .dark ? NSAppearance(named: .darkAqua) : NSAppearance(named: .aqua)
                let fitting = hosting.fittingSize
                hosting.frame = CGRect(origin: .zero, size: fitting)
                hosting.layoutSubtreeIfNeeded()
                if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                    hosting.cacheDisplay(in: hosting.bounds, to: rep)
                    if let png = rep.representation(using: .png, properties: [:]) {
                        try png.write(to: folder.appendingPathComponent("inspector-8-artifacts-\(tag).png"), options: .atomic)
                    }
                }

                // Also capture dedicated slipcase comparison sheet: Weft fanned card + Inspector fanned + Inspector focused + sub-file list
                let detailSheet = HStack(alignment: .top, spacing: 18) {
                    VStack(spacing: 12) {
                        JadeInspectorArtifactPreviewCard(
                            asset: multiFilePhotoBundle,
                            height: 158,
                            thumbnail: nil,
                            bundleThumbnails: sampleBundleThumbs,
                            focusedBundlePath: nil,
                            isMasked: false,
                            onOpenURL: { _ in }
                        )
                        JadeBundleFileListView(
                            paths: multiFilePhotoBundle.allExternalFilePaths,
                            thumbnails: sampleBundleThumbs,
                            focusedPath: nil,
                            moreOverflowText: { "+\($0)" },
                            quickLookTitle: "预览",
                            onToggleFocus: { _ in },
                            onQuickLookIndex: { _ in }
                        )
                        WeftArtifactBodyView(
                            asset: multiFilePhotoBundle,
                            form: .folioSlipcase(fileCount: 3),
                            contentSize: CGSize(width: 148, height: 102),
                            thumbnail: nil,
                            bundleThumbnails: sampleBundleThumbs,
                            isMasked: false,
                            isSelected: false,
                            isHovering: false,
                            reduceTransparency: false
                        )
                    }
                    .frame(width: 296)
                    .padding(12)
                    .jadeSurface(.shell, radius: 20)

                    VStack(spacing: 12) {
                        JadeInspectorArtifactPreviewCard(
                            asset: multiFilePhotoBundle,
                            height: 158,
                            thumbnail: nil,
                            bundleThumbnails: sampleBundleThumbs,
                            focusedBundlePath: "/tmp/Architecture-Spec.pdf",
                            isMasked: false,
                            onClearFocusedBundlePath: {},
                            onQuickLookBundlePath: { _ in }
                        )
                        JadeBundleFileListView(
                            paths: multiFilePhotoBundle.allExternalFilePaths,
                            thumbnails: sampleBundleThumbs,
                            focusedPath: "/tmp/Architecture-Spec.pdf",
                            moreOverflowText: { "+\($0)" },
                            quickLookTitle: "预览",
                            onToggleFocus: { _ in },
                            onQuickLookIndex: { _ in }
                        )
                    }
                    .frame(width: 296)
                    .padding(12)
                    .jadeSurface(.shell, radius: 20)
                }
                .padding(20)
                .background(JadeWallpaper(backdropOverride: .landscape))
                .environment(\.colorScheme, scheme)

                let detailHost = NSHostingView(rootView: detailSheet)
                detailHost.appearance = scheme == .dark ? NSAppearance(named: .darkAqua) : NSAppearance(named: .aqua)
                let detailSize = detailHost.fittingSize
                detailHost.frame = CGRect(origin: .zero, size: detailSize)
                detailHost.layoutSubtreeIfNeeded()
                if let rep = detailHost.bitmapImageRepForCachingDisplay(in: detailHost.bounds) {
                    detailHost.cacheDisplay(in: detailHost.bounds, to: rep)
                    if let png = rep.representation(using: .png, properties: [:]) {
                        try png.write(to: folder.appendingPathComponent("slipcase-bundle-detail-\(tag).png"), options: .atomic)
                    }
                }
            }
        }
    }

    func testIslandDropToFlowGeometryHysteresisAndBackwardCompatibility() throws {
        let notchedScreen = IslandScreenTop(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            safeAreaTop: 32,
            auxLeft: CGRect(x: 0, y: 950, width: 656, height: 32),
            auxRight: CGRect(x: 856, y: 950, width: 656, height: 32)
        )

        // 1. Without flow slots, geometry matches exact baseline Dual-Zone Drop Dock (96 pt below neck).
        let baseLayout = try XCTUnwrap(IslandLayoutEngine.layout(
            state: .awake,
            on: notchedScreen,
            isDragMagnetActive: true,
            hasFlowDropSlots: false
        ))
        XCTAssertEqual(baseLayout.islandRect.height, 32 + 96)

        // 2. With pinned flow slots, Drop Dock grows by +44 pt while staying well within maxCanvasHeight.
        let flowLayout = try XCTUnwrap(IslandLayoutEngine.layout(
            state: .awake,
            on: notchedScreen,
            isDragMagnetActive: true,
            hasFlowDropSlots: true
        ))
        XCTAssertEqual(flowLayout.islandRect.height, 32 + 96 + 44)
        XCTAssertLessThanOrEqual(flowLayout.islandRect.height, IslandLayoutEngine.maxCanvasHeight)

        let slotA = UUID()
        let slotB = UUID()
        let slotC = UUID()
        let slots = [slotA, slotB, slotC]
        let panelH = flowLayout.panelFrame.height

        func winPt(canvasX: CGFloat, canvasY: CGFloat) -> CGPoint {
            CGPoint(x: canvasX, y: panelH - canvasY)
        }

        // Upper band maps left 60% -> Desk, right 40% -> Weft
        let upperY = flowLayout.bodyRect.minY + 30
        XCTAssertEqual(
            flowLayout.dropZone(atWindowPoint: winPt(canvasX: flowLayout.islandRect.minX + 40, canvasY: upperY), panelHeight: panelH, flowSlotIDs: slots),
            .desk
        )
        XCTAssertEqual(
            flowLayout.dropZone(atWindowPoint: winPt(canvasX: flowLayout.islandRect.maxX - 40, canvasY: upperY), panelHeight: panelH, flowSlotIDs: slots),
            .weft
        )

        // Lower flow strip maps horizontally across the 3 pinned flow slots
        let lowerY = flowLayout.islandRect.maxY - 22
        let innerMinX = flowLayout.islandRect.minX + 14
        let innerW = flowLayout.islandRect.width - 28
        let hitA = flowLayout.dropZone(atWindowPoint: winPt(canvasX: innerMinX + innerW * 0.15, canvasY: lowerY), panelHeight: panelH, flowSlotIDs: slots)
        let hitB = flowLayout.dropZone(atWindowPoint: winPt(canvasX: innerMinX + innerW * 0.50, canvasY: lowerY), panelHeight: panelH, flowSlotIDs: slots)
        let hitC = flowLayout.dropZone(atWindowPoint: winPt(canvasX: innerMinX + innerW * 0.85, canvasY: lowerY), panelHeight: panelH, flowSlotIDs: slots)
        XCTAssertEqual(hitA, .flow(slotA))
        XCTAssertEqual(hitB, .flow(slotB))
        XCTAssertEqual(hitC, .flow(slotC))

        // Horizontal hysteresis around boundary between slotA and slotB prevents flicker
        let boundaryAB = innerMinX + innerW / 3.0
        let stickyA = flowLayout.dropZone(
            atWindowPoint: winPt(canvasX: boundaryAB + 2, canvasY: lowerY),
            panelHeight: panelH,
            previousZone: .flow(slotA),
            flowSlotIDs: slots
        )
        XCTAssertEqual(stickyA, .flow(slotA))
    }

    // MARK: - Weave Island 2.0 Phase 1 (`ADR-024`)

    func testIsland2DynamicFluidSizingCornerSoftnessAndSneakPeekGeometry() throws {
        let notch = notchedScreen()

        // Dynamic fluid sizing eliminates fixed 280 pt empty black box across compartments.
        let hubEmpty = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .hub(hasShelfItems: false)))
        let hubFilled = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .hub(hasShelfItems: true)))
        let shelfEmpty = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .shelf(itemCount: 0)))
        let shelfFilled = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .shelf(itemCount: 5)))
        let activityIdle = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .activity(taskCount: 0, hasActiveQueue: false)))
        let activityBusy = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .activity(taskCount: 3, hasActiveQueue: true)))
        let searchNone = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .search(hitCount: 0)))
        let searchMany = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .search(hitCount: 6)))

        XCTAssertLessThan(hubEmpty.islandRect.height, hubFilled.islandRect.height)
        XCTAssertLessThan(hubFilled.islandRect.height, 260)
        XCTAssertLessThan(shelfEmpty.islandRect.height, shelfFilled.islandRect.height)
        XCTAssertLessThan(activityIdle.islandRect.height, activityBusy.islandRect.height)
        XCTAssertLessThan(searchNone.islandRect.height, searchMany.islandRect.height)
        XCTAssertLessThanOrEqual(searchMany.islandRect.maxY, searchMany.panelFrame.height)

        // Sneak Peek slim tag is markedly slimmer than the hovered 3-action result strip.
        let sneakPeek = try XCTUnwrap(IslandLayoutEngine.layout(state: .result, on: notch, resultPresentation: .sneakPeekSlim))
        let fullResult = try XCTUnwrap(IslandLayoutEngine.layout(state: .result, on: notch, resultPresentation: .expandedActionStrip))
        XCTAssertLessThan(sneakPeek.islandRect.width, fullResult.islandRect.width - 80)
        XCTAssertLessThan(sneakPeek.islandRect.height, fullResult.islandRect.height)

        // CornerSoftness proportionally scales concentric island corners.
        let crisp = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, cornerSoftness: .crisp))
        let warm = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, cornerSoftness: .warm))
        let plush = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, cornerSoftness: .plush))
        XCTAssertLessThan(crisp.bottomRadius, warm.bottomRadius)
        XCTAssertLessThan(warm.bottomRadius, plush.bottomRadius)
    }

    func testIsland2VerticalPullPushRubberBandAndSneakPeekStateMachine() {
        // 1. Rubber-band math stays finite, bounded, and volume-conserving.
        let smallStretch = IslandRubberBandPhysics.stretch(distance: 20)
        let hugeStretch = IslandRubberBandPhysics.stretch(distance: 900)
        XCTAssertGreaterThan(smallStretch, 0)
        XCTAssertLessThan(smallStretch, hugeStretch)
        XCTAssertLessThanOrEqual(hugeStretch, 44)
        XCTAssertLessThan(IslandRubberBandPhysics.widthDelta(forPullDeltaY: 24), 0)
        XCTAssertGreaterThan(IslandRubberBandPhysics.widthDelta(forPullDeltaY: -18), 0)

        // 2. Vertical pull recognizer: yields to horizontal swipes, mouse wheel, vertical scroll views, and momentum.
        var rec = IslandVerticalPullRecognizer()
        XCTAssertEqual(
            rec.process(.init(hasPreciseDeltas: false, deltaY: 50), isCollapsed: true),
            .passThrough
        )
        XCTAssertEqual(
            rec.process(.init(isBeganOrMayBegin: true, deltaY: 30, isInsideVerticalScrollable: true), isCollapsed: false),
            .passThrough
        )
        _ = rec.process(.init(isEndedOrCancelled: true), isCollapsed: false)

        // Pull down from collapsed across primary threshold -> commits compact.
        _ = rec.process(.init(isBeganOrMayBegin: true, deltaY: 16), isCollapsed: true)
        let pulled = rec.process(.init(deltaY: 24), isCollapsed: true)
        if case let .pulling(progress, _, crossed) = pulled {
            XCTAssertGreaterThanOrEqual(progress, 1.0)
            XCTAssertTrue(crossed)
        } else {
            XCTFail("Expected .pulling across primary threshold, got \(pulled)")
        }
        XCTAssertEqual(rec.process(.init(isEndedOrCancelled: true), isCollapsed: true), .commitOpen(expanded: false))

        // Deep pull crosses openExpandedThreshold -> commits expanded directly.
        _ = rec.process(.init(isBeganOrMayBegin: true, deltaY: 45), isCollapsed: true)
        _ = rec.process(.init(deltaY: 50), isCollapsed: true)
        XCTAssertEqual(rec.process(.init(isEndedOrCancelled: true), isCollapsed: true), .commitOpen(expanded: true))

        // Upward push from open state commits dismiss.
        _ = rec.process(.init(isBeganOrMayBegin: true, deltaY: -20), isCollapsed: false)
        let pushed = rec.process(.init(deltaY: -22), isCollapsed: false)
        if case let .pushing(progress, _, crossed) = pushed {
            XCTAssertGreaterThanOrEqual(progress, 1.0)
            XCTAssertTrue(crossed)
        } else {
            XCTFail("Expected .pushing across dismiss threshold, got \(pushed)")
        }
        XCTAssertEqual(rec.process(.init(isEndedOrCancelled: true), isCollapsed: false), .commitDismiss)

        // 3. State machine: vertical pull/push, compartment direction, and Sneak Peek hover upgrade.
        var ctx = IslandContext()
        _ = IslandStateMachine.reduce(&ctx, event: .verticalPullCommitted(expanded: false))
        XCTAssertEqual(ctx.state, .compact)
        XCTAssertTrue(ctx.holdsKey)

        _ = IslandStateMachine.reduce(&ctx, event: .compartmentSelected(.activity))
        XCTAssertEqual(ctx.state, .expanded)
        XCTAssertEqual(ctx.compartmentTransitionDirection, 1)

        _ = IslandStateMachine.reduce(&ctx, event: .compartmentSelected(.hub))
        XCTAssertEqual(ctx.compartmentTransitionDirection, -1)

        _ = IslandStateMachine.reduce(&ctx, event: .verticalPushDismissed)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertFalse(ctx.holdsKey)

        // Deliberate collect starts as calm Sneak Peek slim tag and expands on hover.
        _ = IslandStateMachine.reduce(&ctx, event: .deliberateCollect(summary: "screenshot.png"))
        XCTAssertEqual(ctx.state, .result)
        XCTAssertEqual(ctx.resultPresentation, .sneakPeekSlim)

        _ = IslandStateMachine.reduce(&ctx, event: .pointerEntered)
        XCTAssertEqual(ctx.state, .result)
        XCTAssertEqual(ctx.resultPresentation, .expandedActionStrip)
    }

    @MainActor
    func testIsland2ThreePersonasMultiJadeOpticsReduceTransparencyAndVisualProof() throws {
        // 1. All 9 JadeMaterials resolve high-legibility dark-island optics and valid shader RGB.
        for stone in JadeMaterial.accentChoices {
            let optics = IslandAccentOptics.resolve(for: stone)
            XCTAssertGreaterThan(optics.shaderRGB.x + optics.shaderRGB.y + optics.shaderRGB.z, 0.5, "Expected luminous dark-island RGB for \(stone.rawValue)")
        }

        // 2. Render all 3 surface personas (obsidianGlass / pureObsidian / celadonLustre) + flat Reduce Transparency
        //    over bright white backdrop to prove crisp collar protection, zero white-wash bugs, and valid optics.
        let proofDir = ProcessInfo.processInfo.environment["ISLAND_PHASE1_PROOF_DIR"]
        if let proofDir, !proofDir.isEmpty {
            try? FileManager.default.createDirectory(atPath: proofDir, withIntermediateDirectories: true)
        }

        let notchShape = NotchIslandShape(
            midX: 294,
            width: 508,
            height: 228,
            earRadius: 10,
            bottomRadius: 24,
            isNotchFused: true
        )
        let optics = IslandAccentOptics.resolve(for: .imperialEmerald)

        for style in IslandSurfaceStyle.allCases {
            for flat in [false, true] {
                let sampleView = ZStack(alignment: .topLeading) {
                    LinearGradient(
                        colors: [Color(red: 0.92, green: 0.95, blue: 0.94), Color(red: 0.80, green: 0.88, blue: 0.85)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    IslandObsidianSurface(
                        shape: notchShape,
                        bloomAmount: 0,
                        safeAreaTop: 32,
                        canvasHeight: 280,
                        showSheen: true,
                        surfaceStyle: style,
                        translucency: .warm,
                        showsFiligree: true,
                        cursorSpecularX: 0.62,
                        reduceMotion: flat,
                        reduceTransparency: flat,
                        accentColor: optics.body,
                        accentHighlightColor: optics.crown
                    )
                    .weaveJadeRipple(
                        in: notchShape,
                        origin: CGPoint(x: 294, y: 210),
                        progress: flat ? 0 : 0.35,
                        safeTop: 32,
                        maxRadius: 260,
                        accentColor: optics.body,
                        accentHighlight: optics.crown,
                        accentRGB: optics.shaderRGB,
                        reduceMotion: flat
                    )
                    VStack(spacing: 10) {
                        Spacer().frame(height: 38)
                        HStack(spacing: 8) {
                            ForEach(0..<4, id: \.self) { idx in
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Color.clear)
                                    .frame(height: 58)
                                    .background {
                                        IslandObsidianSlotBackground(
                                            cornerRadius: 11,
                                            accentColor: optics.body,
                                            accentHighlight: optics.crown,
                                            isHighlighted: idx == 1
                                        )
                                    }
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                    .frame(width: 508, height: 228, alignment: .top)
                    .offset(x: 294 - 254, y: 0)
                    .clipShape(notchShape)
                }
                .frame(width: 588, height: 280, alignment: .topLeading)

                let renderer = ImageRenderer(content: sampleView)
                renderer.scale = 2.0
                let cgImage = try XCTUnwrap(renderer.cgImage, "Expected render for \(style.rawValue) flat=\(flat)")
                let bitmap = NSBitmapImageRep(cgImage: cgImage)

                // Hardware collar center (y = 8 pt -> px = 16) must stay strictly pure black (ADR-015).
                if let collarColor = bitmap.colorAt(x: 294 * 2, y: 16)?.usingColorSpace(.sRGB) {
                    XCTAssertLessThan(collarColor.redComponent, 0.04)
                    XCTAssertLessThan(collarColor.greenComponent, 0.04)
                    XCTAssertLessThan(collarColor.blueComponent, 0.04)
                }
                // Body center (y = 130 pt -> px = 260) must stay deep obsidian (never white-washed to #FFFFFF).
                if let bodyColor = bitmap.colorAt(x: 294 * 2, y: 260)?.usingColorSpace(.sRGB) {
                    XCTAssertLessThan(bodyColor.redComponent, 0.35, "Expected dark obsidian interior for \(style.rawValue) flat=\(flat)")
                    XCTAssertLessThan(bodyColor.greenComponent, 0.45)
                }

                if let proofDir, !proofDir.isEmpty, let pngData = bitmap.representation(using: .png, properties: [:]) {
                    let filename = "island-v2-\(style.rawValue)-\(flat ? "flat" : "glass").png"
                    try? pngData.write(to: URL(fileURLWithPath: proofDir).appendingPathComponent(filename))
                }
            }
        }
    }

    func testDormantVerticalPullHitGeometryAndMomentumReset() {
        // 1. Dormant vertical pull hit geometry covers physical notch + immediate hover rim (where users park
        //    the visible cursor tip after hover-opening Golden Weft), while staying strictly above Weft cards.
        let notch = notchedScreen()
        let dormantNotch = IslandLayoutEngine.layout(state: .dormant, on: notch)!
        let notchInterior = CGPoint(x: dormantNotch.islandScreenRect.midX, y: dormantNotch.islandScreenRect.midY)
        let notchBottomRim = CGPoint(x: dormantNotch.islandScreenRect.midX, y: notch.screenFrame.maxY - notch.safeAreaTop - 3)
        let weftCardZone = CGPoint(x: dormantNotch.islandScreenRect.midX, y: notch.screenFrame.maxY - notch.safeAreaTop - 28)
        let flankingMenuBar = CGPoint(x: dormantNotch.islandScreenRect.minX - 14, y: dormantNotch.islandScreenRect.midY)

        XCTAssertTrue(dormantNotch.containsDormantVerticalPullPoint(notchInterior, currentlyInsideHover: true, isWeftVisible: true))
        XCTAssertTrue(dormantNotch.containsDormantVerticalPullPoint(notchBottomRim, currentlyInsideHover: true, isWeftVisible: true))
        XCTAssertFalse(dormantNotch.containsDormantVerticalPullPoint(weftCardZone, currentlyInsideHover: true, isWeftVisible: true))
        XCTAssertFalse(dormantNotch.containsDormantVerticalPullPoint(flankingMenuBar, currentlyInsideHover: true, isWeftVisible: true))

        // Notchless display covers detached capsule hover zone while rejecting off-capsule regions.
        let external = externalScreen()
        let detachedDormant = IslandLayoutEngine.layout(state: .dormant, on: external)!
        XCTAssertTrue(
            detachedDormant.containsDormantVerticalPullPoint(
                CGPoint(x: detachedDormant.islandScreenRect.midX, y: detachedDormant.islandScreenRect.midY),
                currentlyInsideHover: true,
                isWeftVisible: true
            )
        )
        XCTAssertFalse(
            detachedDormant.containsDormantVerticalPullPoint(
                CGPoint(x: external.screenFrame.minX + 40, y: external.screenFrame.midY),
                currentlyInsideHover: true,
                isWeftVisible: true
            )
        )

        // 2. Recognizer momentum frame after locked gesture resets cleanly so subsequent momentum passes through.
        var rec = IslandVerticalPullRecognizer()
        _ = rec.process(.init(isBeganOrMayBegin: true, deltaY: 12), isCollapsed: true)
        XCTAssertEqual(rec.process(.init(isMomentum: true, deltaY: 4), isCollapsed: true), .cancel)
        XCTAssertEqual(rec.process(.init(isMomentum: true, deltaY: 2), isCollapsed: true), .passThrough)
    }

    func testIsland2Phase2PreferencesMigrationSanitizationSizingDetachedFormsAndScenarios() throws {
        // 1. Legacy UserSettings JSON without `island` migrates rimStyle, weftHoverEnabled, and detachedPosition losslessly.
        let legacyJSON = """
        {
          "islandGoldRimStyle": "ambientFlow",
          "weftHoverEnabled": false,
          "appearance": {
            "detachedCapsulePosition": "trailing"
          }
        }
        """
        let decodedLegacy = try JSONDecoder().decode(UserSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.island.rimStyle, .ambientFlow)
        XCTAssertEqual(decodedLegacy.island.hoverAction, .peekIsland)
        XCTAssertEqual(decodedLegacy.island.detachedPosition, .trailing)
        XCTAssertEqual(decodedLegacy.island.surfaceStyle, .obsidianGlass)

        // 2. Full IslandPreferences round-trip preserves all fields and keeps mirrored legacy fields synced.
        var customSettings = UserSettings.defaults
        var customIsland = IslandPreferences(
            surfaceStyle: .celadonLustre,
            sizePreset: .spacious,
            rimStyle: .ambientFlow,
            rimPalette: .followAccent,
            detachedStyle: .autoHideThread,
            detachedPosition: .leading,
            motionStyle: .inkCalm,
            returnFlightEnabled: false,
            jadeRippleEnabled: false,
            cursorSpecularEnabled: false,
            hapticsEnabled: false,
            hoverAction: .rimShimmerOnly,
            hoverDelayMilliseconds: 280,
            clickAction: .openExpanded,
            verticalSwipeEnabled: false,
            dragMagnetEnabled: false,
            cursorShakePouchEnabled: false,
            sneakPeekStyle: .inlineWings,
            displayPolicy: .builtInNotchOnly,
            fullScreenPolicy: .hideCompletely,
            hideInScreenCaptureAndSharing: true,
            defaultCompartment: .shelf,
            enabledCompartments: [.hub, .shelf],
            quickActionIDs: [.clipboard, .captureScroll, .openToolbox, .pinnedFlow],
            showsDormantLiveWings: false
        )
        customSettings.applyIslandPreferences(customIsland)
        XCTAssertEqual(customSettings.islandGoldRimStyle, .ambientFlow)
        XCTAssertFalse(customSettings.weftHoverEnabled)
        XCTAssertEqual(customSettings.appearance.detachedCapsulePosition, .leading)

        let roundTripped = try JSONDecoder().decode(UserSettings.self, from: JSONEncoder().encode(customSettings))
        XCTAssertEqual(roundTripped.island, customIsland.sanitized())
        XCTAssertTrue(roundTripped.island.hideInScreenCaptureAndSharing)
        XCTAssertEqual(roundTripped.island.defaultCompartment, .shelf)

        // 3. Sanitization clamps delay, enforces 3–5 unique quick actions, and guards non-empty compartments.
        customIsland.hoverDelayMilliseconds = 12
        customIsland.enabledCompartments = []
        customIsland.defaultCompartment = .activity
        customIsland.quickActionIDs = [.clipboard, .clipboard]
        let clampedLow = customIsland.sanitized()
        XCTAssertEqual(clampedLow.hoverDelayMilliseconds, 80)
        XCTAssertEqual(clampedLow.enabledCompartments, [.hub])
        XCTAssertEqual(clampedLow.defaultCompartment, .hub)
        XCTAssertEqual(clampedLow.quickActionIDs.count, IslandPreferences.minQuickActions)

        customIsland.hoverDelayMilliseconds = 900
        customIsland.quickActionIDs = IslandQuickActionID.allCases
        let clampedHigh = customIsland.sanitized()
        XCTAssertEqual(clampedHigh.hoverDelayMilliseconds, 400)
        XCTAssertEqual(clampedHigh.quickActionIDs.count, IslandPreferences.maxQuickActions)

        // 4. Scenario presets apply coherent, distinct configurations.
        var focus = IslandPreferences.defaults
        IslandScenarioPreset.minimalFocus.apply(to: &focus)
        XCTAssertEqual(focus.surfaceStyle, .pureObsidian)
        XCTAssertEqual(focus.hoverAction, .rimShimmerOnly)
        XCTAssertEqual(focus.sneakPeekStyle, .inlineWings)

        var warm = IslandPreferences.defaults
        IslandScenarioPreset.warmJade.apply(to: &warm)
        XCTAssertEqual(warm.surfaceStyle, .celadonLustre)
        XCTAssertEqual(warm.rimPalette, .followAccent)

        var power = IslandPreferences.defaults
        IslandScenarioPreset.powerCollector.apply(to: &power)
        XCTAssertEqual(power.sizePreset, .spacious)
        XCTAssertEqual(power.clickAction, .openExpanded)
        XCTAssertEqual(power.quickActionIDs.count, 5)

        // 5. IslandSizePreset scales layout width monotonically (.compact < .standard < .spacious).
        let notch = notchedScreen()
        let compactW = IslandLayoutEngine.layout(state: .expanded, on: notch, sizePreset: .compact)!.islandRect.width
        let standardW = IslandLayoutEngine.layout(state: .expanded, on: notch, sizePreset: .standard)!.islandRect.width
        let spaciousW = IslandLayoutEngine.layout(state: .expanded, on: notch, sizePreset: .spacious)!.islandRect.width
        XCTAssertLessThan(compactW, standardW)
        XCTAssertLessThan(standardW, spaciousW)

        // 6. Inline wings sneak peek drops 0 pt below notch safeAreaTop.
        let inlineResult = IslandLayoutEngine.layout(state: .result, on: notch, resultPresentation: .inlineWings)!
        XCTAssertEqual(inlineResult.islandRect.height, notch.safeAreaTop, accuracy: 0.5)

        // 7. Notchless detached styles & 3 horizontal positions (.leading < .center < .trailing).
        let external = externalScreen()
        let pill = IslandLayoutEngine.layout(state: .dormant, on: external, detachedStyle: .floatingPill)!
        let thread = IslandLayoutEngine.layout(state: .dormant, on: external, detachedStyle: .autoHideThread)!
        let docked = IslandLayoutEngine.layout(state: .dormant, on: external, detachedStyle: .topDockedNotch)!
        XCTAssertEqual(pill.islandRect.height, 28, accuracy: 0.5)
        XCTAssertEqual(thread.islandRect.height, 4, accuracy: 0.5)
        XCTAssertTrue(docked.isTopDocked)
        XCTAssertEqual(docked.earRadius, 8, accuracy: 0.5)
        XCTAssertFalse(pill.isTopDocked)

        let leadingX = IslandLayoutEngine.layout(state: .dormant, on: external, detachedPosition: .leading)!.islandScreenRect.midX
        let centerX = IslandLayoutEngine.layout(state: .dormant, on: external, detachedPosition: .center)!.islandScreenRect.midX
        let trailingX = IslandLayoutEngine.layout(state: .dormant, on: external, detachedPosition: .trailing)!.islandScreenRect.midX
        XCTAssertLessThan(leadingX, centerX)
        XCTAssertLessThan(centerX, trailingX)
    }

    func testIsland2Phase3SatelliteGeometryJadeBeamAndWorkspaceProfileLinkage() throws {
        // 1. Satellite orb geometry fits cleanly inside panelFrame for dormant/compact/result and merges away on expanded/error/drag.
        let notch = notchedScreen()
        let dormantLayout = IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: true)!
        let compactLayout = IslandLayoutEngine.layout(state: .compact, on: notch)!
        let resultLayout = IslandLayoutEngine.layout(state: .result, on: notch, resultPresentation: .sneakPeekSlim)!
        let expandedLayout = IslandLayoutEngine.layout(state: .expanded, on: notch)!
        let errorLayout = IslandLayoutEngine.layout(state: .error, on: notch)!

        let dormantOrb = try XCTUnwrap(dormantLayout.satelliteOrbRect(hasBadge: true))
        XCTAssertEqual(dormantOrb.width, 28, accuracy: 0.5)
        XCTAssertEqual(dormantOrb.minX, dormantLayout.islandRect.maxX + 10, accuracy: 0.5)
        XCTAssertLessThanOrEqual(dormantOrb.maxX, dormantLayout.panelFrame.width - 4)

        let compactOrb = try XCTUnwrap(compactLayout.satelliteOrbRect(hasBadge: true))
        XCTAssertLessThanOrEqual(compactOrb.maxX, compactLayout.panelFrame.width - 4)
        XCTAssertGreaterThan(compactOrb.minY, 0)
        XCTAssertNotNil(compactLayout.satelliteOrbScreenRect(hasBadge: true))

        XCTAssertNotNil(resultLayout.satelliteOrbRect(hasBadge: true))
        XCTAssertNil(compactLayout.satelliteOrbRect(hasBadge: false))
        XCTAssertNil(compactLayout.satelliteOrbRect(hasBadge: true, isDragMagnetActive: true))
        XCTAssertNil(expandedLayout.satelliteOrbRect(hasBadge: true))
        XCTAssertNil(errorLayout.satelliteOrbRect(hasBadge: true))

        // 2. Satellite badge model metadata & icon uniqueness.
        XCTAssertEqual(IslandSatelliteBadgeModel.activeTask(count: 3).countText, "3")
        XCTAssertEqual(IslandSatelliteBadgeModel.activeTask(count: 3).iconName, .bolt)
        XCTAssertTrue(IslandSatelliteBadgeModel.activeTask(count: 1).isTaskProgress)
        XCTAssertEqual(IslandSatelliteBadgeModel.pasteQueue(count: 4).countText, "4")
        XCTAssertEqual(IslandSatelliteBadgeModel.pasteQueue(count: 4).iconName, .queue)
        XCTAssertNil(IslandSatelliteBadgeModel.mistActive.countText)
        XCTAssertEqual(IslandSatelliteBadgeModel.mistActive.iconName, .mistVeil)

        // 3. Built-in WorkspaceProfile Island linkage + capture stealth mapping.
        XCTAssertNil(WorkspaceProfile.allRound.linkedIslandScenario)
        XCTAssertNil(WorkspaceProfile.allRound.hidesIslandInScreenCapture)
        XCTAssertEqual(WorkspaceProfile.coding.linkedIslandScenario, .minimalFocus)
        XCTAssertEqual(WorkspaceProfile.visualCapture.linkedIslandScenario, .powerCollector)
        XCTAssertEqual(WorkspaceProfile.focusPresentation.linkedIslandScenario, .minimalFocus)
        XCTAssertEqual(WorkspaceProfile.focusPresentation.hidesIslandInScreenCapture, true)

        // 4. CustomWorkspaceProfile lossless legacy JSON decoding + Phase 3 round-trip.
        let legacyProfileID = UUID()
        let legacyJSON = """
        {
          "id": "\(legacyProfileID.uuidString)",
          "name": "Legacy Focus",
          "disabledPluginIDs": ["builtin.capture"],
          "enablesMistShield": true,
          "recommendedCategories": []
        }
        """.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(CustomWorkspaceProfile.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.id, legacyProfileID)
        XCTAssertNil(decodedLegacy.islandScenario)
        XCTAssertNil(decodedLegacy.hidesIslandInScreenCapture)

        let linkedProfile = CustomWorkspaceProfile(
            name: "Keynote Stealth",
            disabledPluginIDs: ["builtin.clipboard"],
            enablesMistShield: true,
            islandScenario: .minimalFocus,
            hidesIslandInScreenCapture: true
        )
        let roundTripped = try JSONDecoder().decode(CustomWorkspaceProfile.self, from: JSONEncoder().encode(linkedProfile))
        XCTAssertEqual(roundTripped, linkedProfile)
        XCTAssertEqual(roundTripped.islandScenario, .minimalFocus)
        XCTAssertEqual(roundTripped.hidesIslandInScreenCapture, true)

        // 5. PersistedPreferences preserves islandPreferencesBeforeProfileOverride across JSON round-trip.
        var saved = IslandPreferences.defaults
        saved.surfaceStyle = .celadonLustre
        saved.rimPalette = .followAccent
        let persisted = PersistedPreferences(
            activeProfile: .focusPresentation,
            islandPreferencesBeforeProfileOverride: saved
        )
        let decodedPersisted = try JSONDecoder().decode(PersistedPreferences.self, from: JSONEncoder().encode(persisted))
        XCTAssertEqual(decodedPersisted.islandPreferencesBeforeProfileOverride, saved)
    }

    func testIsland3Step1ElasticCanvasBentoSolverDeskFilterAndPluginCompartments() throws {
        // 1. Default Hub (0 widgets) shrinks elastically to sleek iPhone-proportioned compact form (`102 pt` below neck).
        let notch = notchedScreen()
        let emptyHub = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .hubBento(.empty))
        )
        XCTAssertEqual(emptyHub.islandRect.height - notch.safeAreaTop, 102, accuracy: 0.5)
        XCTAssertEqual(emptyHub.islandRect.width, 436, accuracy: 0.5)

        // 2. Horizontal 2D Bento Grid Solver (`4 × 2` max capacity = up to 4 width-2 plugins, max height = 2 rows).
        let oneWide = [IslandWidgetPlacementConfig(widgetID: "w.music", pluginID: "p.music", enabled: true, size: .wide2x1)]
        let singleSol = IslandBentoGridSolver.solve(widgets: oneWide, maxCanvasWidth: 604)
        XCTAssertEqual(singleSol.columnBudget, 2)
        XCTAssertEqual(singleSol.usedRows, 1)
        XCTAssertEqual(singleSol.gridHeight, IslandBentoGridSolver.unitCellHeight, accuracy: 0.5)

        // Two width-2 widgets arrange horizontally side-by-side in 1 sleek row (4 cols × 1 row).
        let twoWide = [
            IslandWidgetPlacementConfig(widgetID: "w.note", pluginID: "p.note", enabled: true, size: .wide2x1),
            IslandWidgetPlacementConfig(widgetID: "w.cal", pluginID: "p.cal", enabled: true, size: .wide2x1)
        ]
        let twoWideSol = IslandBentoGridSolver.solve(widgets: twoWide, maxCanvasWidth: 604)
        XCTAssertEqual(twoWideSol.usedColumns, 4)
        XCTAssertEqual(twoWideSol.usedRows, 1)
        XCTAssertEqual(twoWideSol.placements.map(\.column), [0, 2])
        XCTAssertEqual(twoWideSol.placements.map(\.row), [0, 0])

        // Four width-2 widgets fill exact 4 × 2 max capacity; a 5th overflows instead of growing to 3 rows.
        let fiveWide = (1...5).map { idx in
            IslandWidgetPlacementConfig(widgetID: "w.\(idx)", pluginID: "p.\(idx)", enabled: true, size: .wide2x1)
        }
        let fiveWideSol = IslandBentoGridSolver.solve(widgets: fiveWide, maxCanvasWidth: 604)
        XCTAssertEqual(fiveWideSol.placements.count, 4)
        XCTAssertEqual(fiveWideSol.usedColumns, 4)
        XCTAssertEqual(fiveWideSol.usedRows, 2)
        XCTAssertEqual(fiveWideSol.occupiedCells, 8)
        XCTAssertEqual(fiveWideSol.overflowWidgetIDs, ["w.5"])

        // True 2D iPhone packing: 2×2 left + two stacked 2×1 on right fill 4 × 2 with zero holes.
        let mixedWidgets = [
            IslandWidgetPlacementConfig(widgetID: "w.note", pluginID: "p.note", enabled: true, size: .canvas2x2),
            IslandWidgetPlacementConfig(widgetID: "w.cal", pluginID: "p.cal", enabled: true, size: .wide2x1),
            IslandWidgetPlacementConfig(widgetID: "w.flow", pluginID: "p.flow", enabled: true, size: .wide2x1)
        ]
        let multiSol = IslandBentoGridSolver.solve(widgets: mixedWidgets, maxCanvasWidth: 604)
        XCTAssertEqual(multiSol.columnBudget, 4)
        XCTAssertEqual(multiSol.usedRows, 2)
        XCTAssertEqual(multiSol.occupiedCells, 8)
        XCTAssertTrue(multiSol.overflowWidgetIDs.isEmpty)
        XCTAssertEqual(multiSol.placements.map { "\($0.column),\($0.row)" }, ["0,0", "2,0", "2,1"])
        XCTAssertGreaterThan(multiSol.suggestedBodyWidth, singleSol.suggestedBodyWidth)
        XCTAssertGreaterThan(multiSol.gridHeight, singleSol.gridHeight)

        let multiHubLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .hubBento(multiSol))
        )
        XCTAssertGreaterThan(multiHubLayout.islandRect.width, IslandLayoutEngine.maxBodyWidth)
        XCTAssertLessThanOrEqual(multiHubLayout.islandRect.width, IslandLayoutEngine.maxElasticWidth(for: notch))
        XCTAssertLessThanOrEqual(
            multiHubLayout.islandRect.height - notch.safeAreaTop,
            IslandLayoutEngine.maxElasticBelowNeckHeight(for: notch)
        )
        XCTAssertGreaterThanOrEqual(multiHubLayout.panelFrame.height, multiHubLayout.islandRect.height + IslandLayoutEngine.canvasBleed)

        // 3. Dedicated Plugin Compartment scales elastically and respects screen percentage caps.
        let pluginLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .expanded,
                on: notch,
                expandedContent: .plugin(preferredWidth: 960, preferredHeight: 620)
            )
        )
        XCTAssertLessThanOrEqual(pluginLayout.islandRect.width, IslandLayoutEngine.maxElasticWidth(for: notch))
        XCTAssertLessThanOrEqual(
            pluginLayout.islandRect.height - notch.safeAreaTop,
            IslandLayoutEngine.maxElasticBelowNeckHeight(for: notch)
        )

        // 4. IslandStateMachine handles dedicated plugin compartment transitions cleanly.
        var ctx = IslandContext()
        _ = IslandStateMachine.reduce(&ctx, event: .pluginCompartmentSelected(widgetID: "builtin.flow.quickRuns", direction: 1))
        XCTAssertEqual(ctx.state, .expanded)
        XCTAssertEqual(ctx.activePluginCompartmentID, "builtin.flow.quickRuns")
        XCTAssertTrue(ctx.holdsKey)
        _ = IslandStateMachine.reduce(&ctx, event: .compartmentSelected(.shelf))
        XCTAssertNil(ctx.activePluginCompartmentID)
        XCTAssertEqual(ctx.activeCompartment, .shelf)
        XCTAssertEqual(ctx.compartmentTransitionDirection, -1)
        _ = IslandStateMachine.reduce(&ctx, event: .pluginCompartmentSelected(widgetID: "builtin.flow.quickRuns", direction: 1))
        _ = IslandStateMachine.reduce(&ctx, event: .escapePressed)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertNil(ctx.activePluginCompartmentID)

        // 5. Pure Desk Shelf kind filter matches accurately.
        XCTAssertTrue(IslandShelfKindFilter.all.matches(.file))
        XCTAssertTrue(IslandShelfKindFilter.image.matches(.image))
        XCTAssertFalse(IslandShelfKindFilter.image.matches(.file))
        XCTAssertTrue(IslandShelfKindFilter.document.matches(.file))
        XCTAssertTrue(IslandShelfKindFilter.document.matches(.text))
        XCTAssertFalse(IslandShelfKindFilter.document.matches(.link))
        XCTAssertTrue(IslandShelfKindFilter.link.matches(.link))

        // 6. IslandPreferences.widgetPlacements deduplicates by widgetID and round-trips losslessly.
        var prefs = IslandPreferences.defaults
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(widgetID: "builtin.flow.quickRuns", pluginID: "builtin.flow", enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: true),
            IslandWidgetPlacementConfig(widgetID: "builtin.flow.quickRuns", pluginID: "builtin.flow", enabled: false, size: .small1x1)
        ]
        let sanitized = prefs.sanitized()
        XCTAssertEqual(sanitized.widgetPlacements.count, 1)
        XCTAssertTrue(sanitized.widgetPlacements[0].showAsCompartment)
        let decoded = try JSONDecoder().decode(IslandPreferences.self, from: JSONEncoder().encode(sanitized))
        XCTAssertEqual(decoded.widgetPlacements, sanitized.widgetPlacements)
    }

    func testIsland3Step2QuickNotePluginLifecyclePersistenceDeskExportAndMistShield() async throws {
        final class TestMistBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isEnabled: Bool { lock.withLock { value } }
            func set(_ next: Bool) { lock.withLock { value = next } }
        }
        final class TestPasteboardBox: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var written: [String] = []
            var lastWritten: String? { lock.withLock { written.last } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { written.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }
        actor TestAssetBox: PluginAssetBroker {
            private(set) var savedTexts: [(text: String, alias: String?, tags: [String])] = []
            func query(_ filter: AssetQuery) async throws -> [WeaveAsset] { [] }
            func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset { asset }
            func saveTextToDesk(_ text: String, alias: String?, tags: [String], triggerReturnFlight: Bool) async throws -> WeaveAsset {
                savedTexts.append((text, alias, tags))
                return WeaveAsset(
                    kind: .text,
                    scopes: [.deskResident],
                    payloadLocation: .inlineText(text),
                    plainText: text,
                    contentFingerprint: "note-\(savedTexts.count)"
                )
            }
            func saveManagedBlobToDesk(data: Data, fileExtension: String, kind: AssetKind, plainText: String?, alias: String?, tags: [String], triggerReturnFlight: Bool) async throws -> WeaveAsset {
                WeaveAsset(
                    kind: kind,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: fileExtension),
                    plainText: plainText,
                    contentFingerprint: "blob-\(data.count)"
                )
            }
            func readManagedBlob(id: UUID, fileExtension: String) async throws -> Data { Data() }
            func remove(ids: Set<UUID>) async throws {}
        }
        struct TestDataDirectoryBroker: PluginDataDirectoryBroker {
            let store: PluginDataStore
            let pluginID: String
            func readFile(relativePath: String) async throws -> Data {
                try await store.readFile(pluginID: pluginID, relativePath: relativePath)
            }
            func writeFile(_ data: Data, relativePath: String) async throws {
                try await store.writeFile(data, pluginID: pluginID, relativePath: relativePath)
            }
            func deleteFile(relativePath: String) async throws {
                try await store.deleteFile(pluginID: pluginID, relativePath: relativePath)
            }
            func listFiles() async throws -> [String] {
                try await store.listFiles(pluginID: pluginID)
            }
            func removeAllData() async throws {
                try await store.removeAllData(for: pluginID)
            }
        }

        let dataStore = PluginDataStore(mode: .ephemeral)
        let pasteboard = TestPasteboardBox()
        let assets = TestAssetBox()
        let mist = TestMistBox()

        let plugin = QuickNotePlugin(
            hostActions: QuickNotePluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            )
        )
        let services = PluginContextServices(
            assets: assets,
            pasteboard: pasteboard,
            dataDirectory: TestDataDirectoryBroker(store: dataStore, pluginID: QuickNotePlugin.pluginID)
        )
        let ctx = PluginContext(
            pluginID: QuickNotePlugin.pluginID,
            grantedCapabilities: [.assetStoreReadWrite, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: services
        )
        try await plugin.activate(context: ctx)

        // 1. Add notes via both button action and Return submit action
        let snap1 = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("Review Jade Island Step 2")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        XCTAssertNotNil(snap1)
        let snap2 = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "submit:draft",
                fieldValues: ["draft": .string("Ship Quick Note & Calendar")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertNotNil(snap2)
        let items = await plugin.currentItems()
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].text, "Ship Quick Note & Calendar")

        // 2. Toggle completion & verify persistence across fresh plugin activation
        let toggledID = items[1].id
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "toggle:note.\(toggledID.uuidString)"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let reloadedPlugin = QuickNotePlugin()
        try await reloadedPlugin.activate(context: ctx)
        let reloadedItems = await reloadedPlugin.currentItems()
        XCTAssertEqual(reloadedItems.count, 2)
        XCTAssertEqual(reloadedItems.first(where: { $0.id == toggledID })?.isDone, true)

        // 3. Copy to pasteboard & Save to Desk export only active items when active items exist
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.copy"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.lastWritten, "- Ship Quick Note & Calendar")

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.saveToDesk"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let savedToDesk = await assets.savedTexts
        XCTAssertEqual(savedToDesk.count, 1)
        XCTAssertEqual(savedToDesk.first?.text, "- Ship Quick Note & Calendar")
        XCTAssertEqual(savedToDesk.first?.tags, ["quick-note"])

        // 4. Clear completed items removes done entries cleanly
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.clearDone"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let afterClear = await plugin.currentItems()
        XCTAssertEqual(afterClear.count, 1)

        // 5. Mist Shield hides all note text, and diagnostics never leak raw note content
        mist.set(true)
        let mistSnapshot = await plugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let mistEncoded = try String(data: JSONEncoder().encode(mistSnapshot), encoding: .utf8) ?? ""
        XCTAssertFalse(mistEncoded.contains("Ship Quick Note"))
        let diag = await plugin.diagnosticMetrics()
        XCTAssertEqual(diag["totalNotes"], "1")
        XCTAssertFalse(diag.values.joined(separator: " ").contains("Ship Quick Note"))

        await plugin.deactivate()
        await reloadedPlugin.deactivate()
    }

    func testIsland3Step2CalendarPluginAuthorizationCountdownMistShieldAndStudioBento() async throws {
        final class TestMistBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isEnabled: Bool { lock.withLock { value } }
            func set(_ next: Bool) { lock.withLock { value = next } }
        }
        final class TestPasteboardBox: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var written: [String] = []
            var lastWritten: String? { lock.withLock { written.last } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { written.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }

        let fixedNow = Date(timeIntervalSince1970: 1_796_280_000)
        let sampleEvents = [
            CalendarAgendaItem(
                id: "ev-1",
                title: "Liquid Jade Design Review",
                startDate: fixedNow.addingTimeInterval(15 * 60),
                endDate: fixedNow.addingTimeInterval(45 * 60),
                isAllDay: false,
                calendarTitle: "Work",
                location: "Studio A",
                meetingURLString: "https://meet.example.com/jade-review"
            ),
            CalendarAgendaItem(
                id: "ev-2",
                title: "Release Planning",
                startDate: fixedNow.addingTimeInterval(3 * 3600),
                endDate: fixedNow.addingTimeInterval(4 * 3600),
                isAllDay: false,
                calendarTitle: "Work"
            ),
            CalendarAgendaItem(
                id: "ev-all-day",
                title: "Sprint Milestone Day",
                startDate: fixedNow,
                endDate: fixedNow.addingTimeInterval(12 * 3600),
                isAllDay: true,
                calendarTitle: "Team"
            )
        ]

        let provider = MockCalendarEventProvider(state: .notDetermined, grantOnRequest: true, events: sampleEvents)
        let pasteboard = TestPasteboardBox()
        let mist = TestMistBox()
        let plugin = CalendarPlugin(
            provider: provider,
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            ),
            nowProvider: { fixedNow }
        )
        let ctx = PluginContext(
            pluginID: CalendarPlugin.pluginID,
            grantedCapabilities: [.pasteboardWrite],
            optionalGrantedCapabilities: [.calendarRead],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: PluginContextServices(pasteboard: pasteboard)
        )
        try await plugin.activate(context: ctx)

        // 1. Unauthorized state passively renders explicit authorization button without touching events
        let unauthSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let unauthJSON = try String(data: JSONEncoder().encode(unauthSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(unauthJSON.contains("calendar.authorize"))
        XCTAssertFalse(unauthJSON.contains("Liquid Jade Design Review"))

        // 2. Explicit user action requests access and renders upcoming agenda + meeting URL copy
        let rawAuthSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                actionID: "calendar.authorize"
            ),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let authSnap = try XCTUnwrap(rawAuthSnap)
        let authJSON = try String(data: JSONEncoder().encode(authSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(authJSON.contains("Liquid Jade Design Review"))
        XCTAssertTrue(authJSON.contains("Release Planning"))
        XCTAssertTrue(authJSON.contains("calendar.copyMeetingLink"))

        // 3. Copy meeting link writes exact https URL to pasteboard
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                actionID: "calendar.copyMeetingLink"
            ),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.lastWritten, "https://meet.example.com/jade-review")

        // 4. All-day toggle filters out all-day events cleanly
        await plugin.handleSettingChanged(key: "includeAllDayEvents", value: .bool(false))
        let noAllDaySnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: [:]
        )
        let noAllDayJSON = try String(data: JSONEncoder().encode(noAllDaySnap), encoding: .utf8) ?? ""
        XCTAssertFalse(noAllDayJSON.contains("Sprint Milestone Day"))

        // 5. Mist Shield hides event titles/locations while preserving relative ETA + redacted diagnostics
        mist.set(true)
        let mistSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let mistJSON = try String(data: JSONEncoder().encode(mistSnap), encoding: .utf8) ?? ""
        XCTAssertFalse(mistJSON.contains("Liquid Jade Design Review"))
        XCTAssertFalse(mistJSON.contains("Studio A"))
        let diag = await plugin.diagnosticMetrics()
        XCTAssertEqual(diag["authorizationState"], "authorized")
        XCTAssertFalse(diag.values.joined(separator: " ").contains("Liquid Jade"))

        // 6. 3-widget Studio Bento (`QuickNote 2×1 + Calendar 1×1 + Flow 2×1`) packs horizontally into 4 cols × 2 rows within iPhone bounds
        let studioSolution = IslandBentoGridSolver.solve(
            widgets: [
                IslandWidgetPlacementConfig(widgetID: QuickNotePlugin.widgetID, pluginID: QuickNotePlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: true),
                IslandWidgetPlacementConfig(widgetID: CalendarPlugin.widgetID, pluginID: CalendarPlugin.pluginID, enabled: true, size: .small1x1, showInHub: true, showAsCompartment: true),
                IslandWidgetPlacementConfig(widgetID: "builtin.flow.quickRuns", pluginID: FlowPlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: false)
            ],
            maxCanvasWidth: 604
        )
        XCTAssertEqual(studioSolution.columnBudget, 3)
        XCTAssertEqual(studioSolution.usedRows, 2)
        XCTAssertEqual(studioSolution.occupiedCells, 5)
        XCTAssertTrue(studioSolution.overflowWidgetIDs.isEmpty)
        XCTAssertLessThanOrEqual(studioSolution.suggestedBodyWidth, 604)

        await plugin.deactivate()
    }

    @MainActor
    private func renderInteractivePillCGImage<V: View>(
        _ content: V,
        size explicitSize: CGSize? = nil,
        scale: CGFloat = 1
    ) -> CGImage? {
        _ = NSApplication.shared
        let host = NSHostingView(
            rootView: content
                .transaction {
                    $0.animation = nil
                    $0.disablesAnimations = true
                }
        )
        let fitting = host.fittingSize
        let size = explicitSize ?? CGSize(width: max(1, ceil(fitting.width)), height: max(1, ceil(fitting.height)))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        let effectiveScale = max(1, scale)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: max(1, Int((size.width * effectiveScale).rounded())),
            pixelsHigh: max(1, Int((size.height * effectiveScale).rounded())),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.cgImage
    }

    @MainActor
    func testIsland3WidgetSizeAndCompartmentReconfigUpdatesSnapshotsAndJadePillSelection() async throws {
        // 1. Regression guard: JadePill(selected: true, emphasis: .soft) MUST render prominently (never silently overwritten by `.soft`).
        let selectedPill = JadePill("2×1", icon: .check, selected: true, emphasis: .soft, height: 26, horizontalPadding: 9)
            .padding(6)
            .environment(\.colorScheme, .dark)
        let unselectedPill = JadePill("2×1", icon: .check, selected: false, emphasis: .soft, height: 26, horizontalPadding: 9)
            .padding(6)
            .environment(\.colorScheme, .dark)
        let selImg = try XCTUnwrap(renderInteractivePillCGImage(selectedPill, size: CGSize(width: 84, height: 42)))
        let unselImg = try XCTUnwrap(renderInteractivePillCGImage(unselectedPill, size: CGSize(width: 84, height: 42)))
        let selData = try XCTUnwrap(selImg.dataProvider?.data as Data?)
        let unselData = try XCTUnwrap(unselImg.dataProvider?.data as Data?)
        XCTAssertNotEqual(selData, unselData, "Selected JadePill must visually differ from unselected soft JadePill")

        // 2. Regression guard: Rendering the same widget across small1x1 / wide2x1 / canvas2x2 produces distinct adaptive layouts.
        let notePlugin = QuickNotePlugin()
        await notePlugin.seedItemsForTesting([
            QuickNoteItem(text: "Check Bento resize", isDone: false),
            QuickNoteItem(text: "Check top-wing compartment", isDone: false)
        ])
        let wideSnap = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let smallSnap = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .small1x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let canvasSnap = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false,
            fieldValues: [:]
        )
        let wideJSON = try String(data: JSONEncoder().encode(wideSnap), encoding: .utf8) ?? ""
        let smallJSON = try String(data: JSONEncoder().encode(smallSnap), encoding: .utf8) ?? ""
        let canvasJSON = try String(data: JSONEncoder().encode(canvasSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(wideJSON.contains("quicknote.composer"), "wide2x1 should render composer HStack")
        XCTAssertFalse(smallJSON.contains("quicknote.composer"), "small1x1 should render compact single input without wide composer row")
        XCTAssertTrue(canvasJSON.contains("quicknote.footer"), "canvas2x2 should render footer action bar")
    }

    @MainActor
    func testIsland3Step3MediaControlDormantLiveWingPriorityAndSatelliteTap() async throws {
        final class TestMistBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isEnabled: Bool { lock.withLock { value } }
            func set(_ next: Bool) { lock.withLock { value = next } }
        }

        let mist = TestMistBox()
        let tracks = [
            MediaPlaybackSnapshot(
                player: .appleMusic,
                state: .playing,
                trackTitle: "Celadon Rain",
                artist: "Studio Jade",
                album: "Primordial",
                automationState: .authorized
            ),
            MediaPlaybackSnapshot(
                player: .appleMusic,
                state: .playing,
                trackTitle: "Obsidian Moon",
                artist: "Studio Jade",
                album: "Primordial",
                automationState: .authorized
            )
        ]
        let mockMedia = MockMediaControlProvider(tracks: tracks, automationState: .authorized)
        let mediaPlugin = MediaControlPlugin(
            provider: mockMedia,
            hostActions: MediaControlPluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            )
        )

        let now = Date()
        let mockCal = MockCalendarEventProvider(
            state: .authorized,
            events: [
                CalendarAgendaItem(
                    id: "wing-ev-1",
                    title: "Island Review",
                    startDate: now.addingTimeInterval(12 * 60),
                    endDate: now.addingTimeInterval(42 * 60),
                    calendarTitle: "Work"
                )
            ]
        )
        let calPlugin = CalendarPlugin(
            provider: mockCal,
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            ),
            nowProvider: { now }
        )

        let registry = PluginRegistry()
        try await registry.register(mediaPlugin)
        try await registry.register(calPlugin)
        try await registry.activate(id: MediaControlPlugin.pluginID)
        try await registry.activate(id: CalendarPlugin.pluginID)

        // 1. Media widget renders distinct adaptive 1x1, 2x1, and compartment views with dedicated skipPrevious/pause/skipNext icons.
        let wideSnap = await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: .wide2x1, isCompartment: false, fieldValues: [:])
        let wideJSON = try String(data: JSONEncoder().encode(wideSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(wideJSON.contains("Celadon Rain"))
        XCTAssertTrue(wideJSON.contains("skipPrevious"))
        XCTAssertTrue(wideJSON.contains("pause"))
        XCTAssertTrue(wideJSON.contains("skipNext"))

        let compSnap = await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: .wide2x1, isCompartment: true, fieldValues: [:])
        let compJSON = try String(data: JSONEncoder().encode(compSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(compJSON.contains("media.action.previous"))
        XCTAssertTrue(compJSON.contains("media.action.pause"))
        XCTAssertTrue(compJSON.contains("media.action.next"))

        // 2. Transport actions advance track and toggle play/pause cleanly.
        let nextSnap = await mediaPlugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: MediaControlPlugin.pluginID, surfaceID: MediaControlPlugin.widgetID, actionID: "media.next"),
            widgetID: MediaControlPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        let nextJSON = try String(data: JSONEncoder().encode(nextSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(nextJSON.contains("Obsidian Moon"))

        // 3. Dormant Live Wing arbitration via PluginRegistry: urgent Calendar meeting (priority 25) preempts playing Music (priority 18).
        let bothWings = await registry.activeIslandLiveWingSnapshots()
        XCTAssertEqual(bothWings.count, 2)
        XCTAssertEqual(bothWings[0].snapshot.widgetID, CalendarPlugin.widgetID)
        XCTAssertEqual(bothWings[0].snapshot.rightLabel, "12m")
        XCTAssertEqual(bothWings[0].snapshot.badgeCount, 12)
        XCTAssertEqual(bothWings[0].snapshot.priority, 25)
        XCTAssertEqual(bothWings[1].snapshot.widgetID, MediaControlPlugin.widgetID)
        XCTAssertEqual(bothWings[1].snapshot.rightLabel, "♪")
        XCTAssertEqual(bothWings[1].snapshot.priority, 18)

        let calSatellite = IslandSatelliteBadgeModel.widget(
            widgetID: bothWings[0].snapshot.widgetID,
            iconName: bothWings[0].snapshot.iconName,
            badgeText: bothWings[0].snapshot.badgeCount.map { "\($0)" },
            isUrgent: bothWings[0].snapshot.priority >= 20
        )
        XCTAssertEqual(calSatellite.countText, "12")
        XCTAssertEqual(calSatellite.iconName, .calendar)

        // When no imminent meeting exists, playing Music seamlessly wins the dormant live wing.
        await mockCal.setState(.authorized, events: [])
        let musicOnlyWings = await registry.activeIslandLiveWingSnapshots()
        XCTAssertEqual(musicOnlyWings.count, 1)
        XCTAssertEqual(musicOnlyWings[0].snapshot.widgetID, MediaControlPlugin.widgetID)
        XCTAssertEqual(musicOnlyWings[0].snapshot.rightLabel, "♪")
        let musicSatellite = IslandSatelliteBadgeModel.widget(
            widgetID: musicOnlyWings[0].snapshot.widgetID,
            iconName: musicOnlyWings[0].snapshot.iconName,
            badgeText: nil,
            isUrgent: false
        )
        XCTAssertNil(musicSatellite.countText)
        XCTAssertEqual(musicSatellite.iconName, .music)

        // Pausing playback clears Music live wing cleanly.
        _ = await mediaPlugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: MediaControlPlugin.pluginID, surfaceID: MediaControlPlugin.widgetID, actionID: "media.playPause"),
            widgetID: MediaControlPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        let pausedWings = await registry.activeIslandLiveWingSnapshots()
        XCTAssertTrue(pausedWings.isEmpty)

        // Re-playing + enabling Mist Shield redacts track title and suppresses dormant live wing.
        _ = await mediaPlugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: MediaControlPlugin.pluginID, surfaceID: MediaControlPlugin.widgetID, actionID: "media.playPause"),
            widgetID: MediaControlPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        mist.set(true)
        let mistSnap = await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: .wide2x1, isCompartment: false, fieldValues: [:])
        let mistJSON = try String(data: JSONEncoder().encode(mistSnap), encoding: .utf8) ?? ""
        XCTAssertFalse(mistJSON.contains("Obsidian Moon"))
        let mistWing = await mediaPlugin.islandLiveWingSnapshot(widgetID: MediaControlPlugin.widgetID)
        XCTAssertNil(mistWing)

        await registry.deactivateAll()
    }

    @MainActor
    func testIsland3Step3ExternalJSCAndExtensionKitPluginsContributeDualFormIslandWidgets() async throws {
        // 1. Real third-party `.weaveplugin` JSC bundle with `contributions.json` declaring `islandWidgets` + isolated localization.
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-ext-island-\(UUID().uuidString)", isDirectory: true)
        let bundleURL = tempRoot.appendingPathComponent("com.demo.pomodoro.weaveplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: bundleURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let manifest = PluginManifest(
            id: "com.demo.pomodoro",
            displayNameKey: "pomodoro.plugin.title",
            summaryKey: "pomodoro.plugin.summary",
            iconName: "clock",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.localProcessStatus],
            activationEvents: [.onLaunch],
            canDisable: true
        )
        try JSONEncoder().encode(manifest).write(to: bundleURL.appendingPathComponent("manifest.json"))

        // Include both a valid widget (with attempted spoofed pluginID) and a forbidden `builtin.` widget ID.
        let contributionsJSON = """
        {
          "islandWidgets": [
            {
              "id": "com.demo.pomodoro.timer",
              "pluginID": "builtin.calendar",
              "displayNameKey": "pomodoro.widget.title",
              "iconName": "clock",
              "supportedSizes": ["small1x1", "wide2x1"],
              "defaultSize": "wide2x1",
              "placement": "both",
              "supportsDormantLiveWing": true
            },
            {
              "id": "builtin.spoofed.widget",
              "displayNameKey": "bad",
              "iconName": "bolt"
            }
          ]
        }
        """
        try Data(contributionsJSON.utf8).write(to: bundleURL.appendingPathComponent("contributions.json"))

        let stringsJSON = """
        {
          "sourceLanguage": "en",
          "strings": {
            "pomodoro.widget.title": {
              "localizations": {
                "en": { "stringUnit": { "state": "translated", "value": "Pomodoro Focus" } },
                "zh-Hans": { "stringUnit": { "state": "translated", "value": "番茄专注" } }
              }
            }
          }
        }
        """
        try Data(stringsJSON.utf8).write(to: bundleURL.appendingPathComponent("Localizable.xcstrings"))

        let script = """
        let running = false;
        let rev = 1;
        function buildSnapshot(widgetID, size, isComp) {
          return {
            title: "pomodoro.widget.title",
            subtitle: running ? "24:59" : "25:00",
            iconName: "clock",
            revision: rev,
            nodes: [
              {
                text: { id: "p.status", content: running ? "Focusing" : "Ready", style: "sectionHeader" }
              },
              {
                actionButton: {
                  id: "p.toggle",
                  title: running ? "Pause" : "Start",
                  iconName: running ? "pause" : "play",
                  actionID: "pomodoro.toggle",
                  emphasis: "primary"
                }
              }
            ]
          };
        }
        module.exports = {
          activate() {},
          renderIslandWidget(widgetID, size, isComp, fields) {
            return buildSnapshot(widgetID, size, isComp);
          },
          handleIslandWidgetAction(actionID, widgetID, size, isComp, fields) {
            if (actionID === "pomodoro.toggle") {
              running = !running;
              rev += 1;
            }
            return buildSnapshot(widgetID, size, isComp);
          },
          islandLiveWingSnapshot(widgetID) {
            return running ? {
              widgetID: widgetID,
              iconName: "clock",
              leftLabel: "Focus",
              rightLabel: "25m",
              badgeCount: 25,
              priority: 99
            } : null;
          }
        };
        """
        try Data(script.utf8).write(to: bundleURL.appendingPathComponent("index.js"))

        let registry = PluginRegistry()
        let localizer = PluginLocalizer()
        await registry.setLocalizer(localizer)
        let manager = ExternalPluginManager(
            mode: .ephemeral,
            registry: registry,
            settingsStore: PluginSettingsStore(mode: .ephemeral),
            dataStore: PluginDataStore(mode: .ephemeral)
        )
        _ = try await manager.installBundle(at: bundleURL, approvedCapabilities: true, activateImmediately: true)

        // Security check: reserved `builtin.` widget rejected & owner pluginID re-stamped to `com.demo.pomodoro`.
        let widgets = await registry.activeIslandWidgetDescriptors()
        XCTAssertEqual(widgets.count, 1)
        XCTAssertEqual(widgets[0].id, "com.demo.pomodoro.timer")
        XCTAssertEqual(widgets[0].pluginID, "com.demo.pomodoro")

        // Plugin-isolated localization resolves cleanly.
        XCTAssertEqual(
            localizer.resolve(key: "pomodoro.widget.title", pluginID: "com.demo.pomodoro", languageCode: "zh-Hans", hostFallback: { $0 }),
            "番茄专注"
        )
        XCTAssertEqual(
            localizer.resolve(key: "pomodoro.widget.title", pluginID: "com.demo.pomodoro", languageCode: "en", hostFallback: { $0 }),
            "Pomodoro Focus"
        )

        // Render initial widget snapshot & dispatch toggle action inside isolated JSC worker.
        let rawInitial = await registry.renderIslandWidget(pluginID: "com.demo.pomodoro", widgetID: "com.demo.pomodoro.timer", size: .wide2x1, isCompartment: false)
        let initial = try XCTUnwrap(rawInitial)
        XCTAssertEqual(initial.subtitle, "25:00")
        let wingBefore = await registry.activeIslandLiveWingSnapshots()
        XCTAssertTrue(wingBefore.isEmpty)

        let rawToggled = await registry.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: "com.demo.pomodoro", surfaceID: "com.demo.pomodoro.timer", actionID: "pomodoro.toggle"),
            widgetID: "com.demo.pomodoro.timer",
            size: .wide2x1,
            isCompartment: false
        )
        let toggled = try XCTUnwrap(rawToggled)
        XCTAssertEqual(toggled.subtitle, "24:59")

        // External live wing priority is clamped <= 19 so untrusted plugins cannot hijack urgent built-in Calendar (25).
        let wingsAfter = await registry.activeIslandLiveWingSnapshots()
        XCTAssertEqual(wingsAfter.count, 1)
        XCTAssertEqual(wingsAfter[0].snapshot.widgetID, "com.demo.pomodoro.timer")
        XCTAssertEqual(wingsAfter[0].snapshot.rightLabel, "25m")
        XCTAssertLessThanOrEqual(wingsAfter[0].snapshot.priority, 19)

        // 2. ExtensionKit out-of-process XPC bridge round-trip for renderIslandWidget / handleIslandWidgetAction / islandLiveWingSnapshot.
        final class MockIslandXPCTransport: @unchecked Sendable, ExtensionKitTransport {
            func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws {}
            func invalidateProcess() async {}
            func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope {
                switch request.command {
                case .activate, .deactivate:
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
                case .renderIslandWidget:
                    let snap = JadeDeclarativeViewSnapshot(title: "ext.widget", subtitle: "XPC", iconName: "plugins", nodes: [], revision: 1)
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: try JSONEncoder().encode(snap))
                case .handleIslandWidgetAction:
                    let snap = JadeDeclarativeViewSnapshot(title: "ext.widget", subtitle: "Acted", iconName: "plugins", nodes: [], revision: 2)
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: try JSONEncoder().encode(snap))
                case .islandLiveWingSnapshot:
                    let wing = IslandWidgetLiveWingSnapshot(widgetID: "com.ext.xpc.card", iconName: "plugins", leftLabel: "Sync", rightLabel: "OK", priority: 50)
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: try JSONEncoder().encode(wing))
                default:
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: false)
                }
            }
        }

        let extManifest = PluginManifest(
            id: "com.ext.xpc",
            displayNameKey: "ext.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .extensionKit,
            requiredCapabilities: [.localProcessStatus],
            canDisable: true
        )
        let extPlugin = ExtensionKitHostPlugin(
            manifest: extManifest,
            contributions: ExternalPluginContributionsManifest(
                islandWidgets: [
                    IslandWidgetDescriptor(
                        id: "com.ext.xpc.card",
                        pluginID: "spoofed",
                        displayNameKey: "ext.card",
                        iconName: "plugins",
                        supportsDormantLiveWing: true
                    )
                ]
            ),
            transport: MockIslandXPCTransport()
        )
        try await registry.register(extPlugin)
        try await registry.activate(id: extManifest.id)

        XCTAssertEqual(extPlugin.islandWidgets.first?.pluginID, "com.ext.xpc")
        let rawExtSnap = await registry.renderIslandWidget(pluginID: "com.ext.xpc", widgetID: "com.ext.xpc.card", size: .wide2x1, isCompartment: true)
        let extSnap = try XCTUnwrap(rawExtSnap)
        XCTAssertEqual(extSnap.subtitle, "XPC")
        let rawExtActed = await registry.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: "com.ext.xpc", surfaceID: "com.ext.xpc.card", actionID: "refresh"),
            widgetID: "com.ext.xpc.card",
            size: .wide2x1,
            isCompartment: true
        )
        let extActed = try XCTUnwrap(rawExtActed)
        XCTAssertEqual(extActed.subtitle, "Acted")
        let rawExtWing = await extPlugin.islandLiveWingSnapshot(widgetID: "com.ext.xpc.card")
        let extWing = try XCTUnwrap(rawExtWing)
        XCTAssertEqual(extWing.rightLabel, "OK")
        XCTAssertLessThanOrEqual(extWing.priority, 19)

        await registry.deactivateAll()
    }

    @MainActor
    func testPointerSamplingPolicyStaysIdleOnPlainMouseDownAndDormantScrollMonitorsDetach() async throws {
        // 1. Plain mouse down without drag pasteboard change stays at 8Hz idle; drag change elevates to 60Hz.
        XCTAssertEqual(
            PointerSamplingPolicy.interval(
                nearTopEdge: false,
                islandVisible: false,
                primaryButtonDown: true,
                dragChangedDuringPress: false
            ),
            PointerSamplingPolicy.idleInterval
        )
        XCTAssertEqual(
            PointerSamplingPolicy.interval(
                nearTopEdge: false,
                islandVisible: false,
                primaryButtonDown: true,
                dragChangedDuringPress: true
            ),
            PointerSamplingPolicy.activeInterval
        )

        // 2. Dormant scroll monitors do not stay attached away from top edge, and stale .drag pasteboard
        //    never activates floating pouch on a plain left-mouse press + shake.
        let dragBoard = NSPasteboard.withUniqueName()
        defer { dragBoard.releaseGlobally() }
        dragBoard.clearContents()
        dragBoard.setString("file:///tmp/stale-file.txt", forType: .fileURL)

        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: dragBoard
        )
        var prefs = IslandPreferences.defaults
        prefs.cursorShakePouchEnabled = true
        host.applyIslandPreferences(prefs)
        host.liveMonitoringEnabled = true
        host.installDormantClickMonitorIfNeeded()
        defer { host.shutDown() }

        let screenFrame = host.layout.screenFrame
        let midX = screenFrame.midX
        let awayY = max(screenFrame.minY + 10, screenFrame.maxY - 240)
        let topY = screenFrame.maxY - 20

        // Away from top edge: dormant scroll monitors stay detached.
        host.handlePointerSnapshot(PointerSnapshot(
            time: 1.0,
            location: CGPoint(x: midX - 200, y: awayY),
            primaryButtonDown: false,
            dragPasteboardChangeCount: dragBoard.changeCount
        ))
        XCTAssertFalse(host.hasActiveDormantScrollMonitors)

        // Plain mouse down + shake with pre-existing (stale) drag pasteboard count must NOT open pouch.
        let staleCount = dragBoard.changeCount
        for step in 0..<8 {
            let x = step % 2 == 0 ? midX - 90 : midX + 90
            host.handlePointerSnapshot(PointerSnapshot(
                time: 2.0 + Double(step) * 0.04,
                location: CGPoint(x: x, y: awayY),
                primaryButtonDown: true,
                dragPasteboardChangeCount: staleCount
            ))
        }
        XCTAssertFalse(host.isFloatingPouchVisible, "Stale .drag pasteboard without changeCount bump must not trigger pouch")
        XCTAssertFalse(host.isActiveExternalFileDrag)

        // Moving near top edge attaches dormant scroll monitors; retreating detaches them cleanly.
        host.handlePointerSnapshot(PointerSnapshot(
            time: 3.0,
            location: CGPoint(x: midX, y: topY),
            primaryButtonDown: false,
            dragPasteboardChangeCount: staleCount
        ))
        XCTAssertTrue(host.hasActiveDormantScrollMonitors)

        host.handlePointerSnapshot(PointerSnapshot(
            time: 3.2,
            location: CGPoint(x: midX - 200, y: awayY),
            primaryButtonDown: false,
            dragPasteboardChangeCount: staleCount
        ))
        XCTAssertFalse(host.hasActiveDormantScrollMonitors)
    }

    @MainActor
    func testWeftShareDismissRestoresOwnershipStagesManagedMediaAndMistMenuAndMultiDrag() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-weftshare-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // 1. makeSharingItems stages full file URL in persistent mode and stays memory-safe in memoryOnly mode.
        let persistentRepo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("clip.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs", isDirectory: true)))
        )
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: persistentRepo,
            broker: PasteboardBroker(board: board)
        )
        let persistentStagingDir = store.dragStagingDirectory
        defer { try? FileManager.default.removeItem(at: persistentStagingDir) }
        let mp4Bytes = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x6D, 0x70, 0x34, 0x32])
        let mp4Published = try await persistentRepo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .file,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "mp4"),
                    contentFingerprint: "share-mp4",
                    byteCount: Int64(mp4Bytes.count)
                ),
                title: "recording.mp4",
                searchText: "recording.mp4",
                blobData: mp4Bytes
            )
        ])
        let mp4Asset = try XCTUnwrap(mp4Published.first)

        let sharedPersistent = await store.makeSharingItems(for: mp4Asset)
        let sharedURL = try XCTUnwrap(sharedPersistent.first as? URL)
        XCTAssertEqual(try Data(contentsOf: sharedURL), mp4Bytes)

        store.setMistEnabled(true)
        let maskedShare = await store.makeSharingItems(for: mp4Asset)
        XCTAssertTrue(maskedShare.isEmpty)
        store.setMistEnabled(false)
        await persistentRepo.close()

        // Memory-only mode must NOT stage files onto disk for managed image or mp4.
        let memRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let memStore = ClipboardStore(repository: memRepo, broker: PasteboardBroker(board: board))
        let memStagingDir = memStore.dragStagingDirectory
        defer { try? FileManager.default.removeItem(at: memStagingDir) }
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 20, height: 16, bitsPerComponent: 8, bytesPerRow: 20 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let cgImg = try XCTUnwrap(ctx.makeImage())
        let pngOut = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(pngOut, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let memPublished = try await memRepo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "mem-share-png",
                    byteCount: Int64(pngOut.length)
                ),
                title: "mem.png",
                searchText: "mem.png",
                blobData: pngOut as Data
            )
        ])
        let memImgAsset = try XCTUnwrap(memPublished.first)
        let memItems = await memStore.makeSharingItems(for: memImgAsset)
        XCTAssertTrue(memItems.first is NSImage)
        XCTAssertTrue((try? FileManager.default.contentsOfDirectory(atPath: memStagingDir.path))?.isEmpty ?? true)
        await memRepo.close()

        // 2. Mist Shield hides copyPath and share from WeaveWeft card context menu.
        let host = WeaveWeftHost(haptics: SilentTestHaptics())
        host.reveal(openSearch: false, ignoreFullScreenCheck: true)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        let externalAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/doc.txt"),
            contentFingerprint: "ctx-ext"
        )
        host.setMistEnabled(true)
        let mistMenuIDs = host.contextMenuEntries(for: externalAsset).map(\.id)
        XCTAssertFalse(mistMenuIDs.contains(where: { $0.contains("weft.action.copyPath") || $0.contains("weft.action.share") }))
        host.setMistEnabled(false)
        let normalMenuIDs = host.contextMenuEntries(for: externalAsset).map(\.id)
        XCTAssertTrue(normalMenuIDs.contains(where: { $0.contains("weft.action.copyPath") }))
        XCTAssertTrue(normalMenuIDs.contains(where: { $0.contains("weft.action.share") }))

        // 3. Multi-selection outbound drag skips missing item instead of aborting entire batch.
        let existingAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("valid item"),
            contentFingerprint: "multi-valid"
        )
        let missingAsset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/does-not-exist-\(UUID().uuidString).txt"),
            contentFingerprint: "multi-missing"
        )
        host.prepareDragItems = { asset in
            if asset.id == missingAsset.id { return [] }
            let item = NSPasteboardItem()
            item.setString("valid item", forType: .string)
            return [item]
        }
        let dropHost = try XCTUnwrap(host.dropHostView)
        let batchItems = await dropHost.prepareDragItems?([missingAsset, existingAsset]) ?? []
        XCTAssertEqual(batchItems.count, 1)

        // 4. WeaveWeftSharingSession dismissal restores keyboard ownership & pointer state.
        let panel = try XCTUnwrap(host.panel)
        panel.holdsKey = true
        host.sharingSession = WeaveWeftSharingSession(items: ["hello"]) { [weak host] session in
            guard let host, host.sharingSession === session else { return }
            host.sharingSession = nil
            host.syncPanelKeyboardOwnership()
            if host.isRevealed {
                host.handlePointerSample(location: NSEvent.mouseLocation, insideIslandZone: false)
            }
        }
        host.sharingSession?.sharingServicePicker(NSSharingServicePicker(items: ["hello"]), didChoose: nil)
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertNil(host.sharingSession)
        XCTAssertFalse(panel.holdsKey)
    }

    @MainActor
    func testShellWindowControllerDragYieldMonitorsFollowHubVisibilityAndCheckEventWindow() throws {
        let controller = ApplicationController(automated: true)
        controller.currentUserSettings.general.autoYieldHubOnExternalDrag = true
        controller.windows.allowsMonitorsWhenAutomated = true
        defer { controller.windows.shutDown() }

        // Hub closed initially -> zero monitors attached.
        controller.windows.applyGeneralWindowPreferences(controller.currentUserSettings.general)
        XCTAssertFalse(controller.windows.hasActiveDragYieldMonitors)

        // Show Hub -> monitors attach.
        controller.windows.showHub(activate: false)
        let hub = try XCTUnwrap(controller.windows.hub)
        XCTAssertTrue(hub.isVisible)
        XCTAssertTrue(controller.windows.hasActiveDragYieldMonitors)

        // Left-mouse-down targeting a different window (Settings/other) must NOT yield Hub even inside Hub frame.
        let foreignWindow = NSWindow(
            contentRect: hub.frame,
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        foreignWindow.isReleasedWhenClosed = false
        defer { foreignWindow.orderOut(nil) }

        let foreignMouseDown = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: CGPoint(x: hub.frame.midX, y: hub.frame.midY),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: foreignWindow.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        controller.windows.handleDragMonitorEvent(foreignMouseDown)
        let dragOutside = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDragged,
            location: CGPoint(x: hub.frame.maxX + 100, y: hub.frame.midY),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: foreignWindow.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 1
        ))
        controller.windows.handleDragMonitorEvent(dragOutside)
        XCTAssertFalse(controller.windows.isHubYieldedForExternalDrag)

        // Close Hub -> monitors tear down immediately.
        controller.windows.closeHub()
        XCTAssertFalse(controller.windows.hasActiveDragYieldMonitors)
    }

    @MainActor
    func testIslandShelfMakeDraggingItemBlockedWhenMistEnabled() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-shelf-mist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let tempFile = dir.appendingPathComponent("secret.txt")
        try Data("confidential".utf8).write(to: tempFile)

        let dragBoard = NSPasteboard.withUniqueName()
        defer { dragBoard.releaseGlobally() }
        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: dragBoard
        )
        defer { host.shutDown() }

        let thumbImg = NSImage(size: NSSize(width: 16, height: 16))
        thumbImg.lockFocus()
        NSColor.systemTeal.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
        thumbImg.unlockFocus()

        let fileItem = IslandShelfItem(
            id: "shelf-file",
            kind: .file,
            title: "secret.txt",
            subtitle: "12 B",
            filePath: tempFile.path
        )
        let imageItem = IslandShelfItem(
            id: "shelf-image",
            kind: .image,
            title: "snap.png",
            subtitle: "16x16"
        )
        let linkItem = IslandShelfItem(
            id: "shelf-link",
            kind: .link,
            title: "Internal Portal",
            subtitle: "https",
            previewText: "https://primordialweave.dev/internal"
        )
        let textItem = IslandShelfItem(
            id: "shelf-text",
            kind: .text,
            title: "Secret Note",
            subtitle: "Text",
            previewText: "Top secret payload"
        )
        host.shelfThumbnails[imageItem.id] = thumbImg

        let sourceView = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 120))
        XCTAssertNotNil(host.makeDraggingItem(for: fileItem, in: sourceView))
        XCTAssertNotNil(host.makeDraggingItem(for: imageItem, in: sourceView))
        XCTAssertNotNil(host.makeDraggingItem(for: linkItem, in: sourceView))
        XCTAssertNotNil(host.makeDraggingItem(for: textItem, in: sourceView))

        host.setMistEnabled(true)
        XCTAssertNil(host.makeDraggingItem(for: fileItem, in: sourceView))
        XCTAssertNil(host.makeDraggingItem(for: imageItem, in: sourceView))
        XCTAssertNil(host.makeDraggingItem(for: linkItem, in: sourceView))
        XCTAssertNil(host.makeDraggingItem(for: textItem, in: sourceView))
    }

    @MainActor
    func testWeaveWeftDoubleClickLinkEnforcesNonEmptyHostWhitelist() {
        let host = WeaveWeftHost()
        defer { host.shutDown() }

        var openedURLs: [URL] = []
        var openedInHubIDs: [UUID] = []
        host.openExternalURL = { openedURLs.append($0) }
        host.onOpenInHub = { openedInHubIDs.append($0.id) }

        let invalidPayloads = [
            "https://",
            "http:///etc/passwd",
            "https://:8080",
            "file:///etc/passwd",
            "javascript:alert(1)"
        ]
        for (idx, payload) in invalidPayloads.enumerated() {
            let badAsset = WeaveAsset(
                kind: .link,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText(payload),
                contentFingerprint: "bad-link-\(idx)"
            )
            host.handleCardDoubleClick(badAsset)
            XCTAssertTrue(openedURLs.isEmpty, "Hostless or disallowed URL '\(payload)' must not open externally")
            XCTAssertEqual(openedInHubIDs.last, badAsset.id)
        }

        let validAsset = WeaveAsset(
            kind: .link,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("  https://primordialweave.dev/path  "),
            contentFingerprint: "good-link"
        )
        host.handleCardDoubleClick(validAsset)
        XCTAssertEqual(openedURLs, [URL(string: "https://primordialweave.dev/path")!])
        XCTAssertEqual(openedInHubIDs.count, invalidPayloads.count)
    }

    func testSourceSymlinkResolutionUnifiedAcrossWeftThumbnailAndWindowPolicy() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-symlink-policy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let targetSwift = dir.appendingPathComponent("target.swift")
        let swiftContent = "struct SymlinkPreview { let value = 42 }\n"
        try Data(swiftContent.utf8).write(to: targetSwift)
        let swiftSymlink = dir.appendingPathComponent("current.swift")
        try FileManager.default.createSymbolicLink(at: swiftSymlink, withDestinationURL: targetSwift)

        // Direct SourceFileReader rejects unresolved symlinks (TOCTOU protection),
        // while PathSafetyGuard.validateIncomingFileURL resolves final symlinks consistently across Weft/Thumbnail/AssetWindow.
        XCTAssertNil(SourceFileReader.readUTF8(at: swiftSymlink, byteLimit: 4096, allowPrefix: true))
        guard case .success(let resolvedSwift) = PathSafetyGuard.validateIncomingFileURL(swiftSymlink) else {
            return XCTFail("Expected PathSafetyGuard to resolve safe external symlink")
        }
        XCTAssertEqual(resolvedSwift.path, targetSwift.resolvingSymlinksInPath().path)
        XCTAssertEqual(SourceFileReader.readUTF8(at: resolvedSwift, byteLimit: 4096, allowPrefix: true), swiftContent)

        var tsData = Data(count: 4 * 188)
        for packetIndex in 0..<4 {
            let offset = packetIndex * 188
            tsData[offset] = 0x47
            tsData[offset + 3] = 0x10
        }
        let targetTS = dir.appendingPathComponent("video.ts")
        try tsData.write(to: targetTS)
        let tsSymlink = dir.appendingPathComponent("stream.ts")
        try FileManager.default.createSymbolicLink(at: tsSymlink, withDestinationURL: targetTS)

        XCTAssertFalse(SourceFileReader.isMPEGTransportStream(at: tsSymlink))
        guard case .success(let resolvedTS) = PathSafetyGuard.validateIncomingFileURL(tsSymlink) else {
            return XCTFail("Expected PathSafetyGuard to resolve safe TS symlink")
        }
        XCTAssertTrue(SourceFileReader.isMPEGTransportStream(at: resolvedTS))
    }
}
