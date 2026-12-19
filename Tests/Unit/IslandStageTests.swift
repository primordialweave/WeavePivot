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
    func notchedScreen(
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

    func externalScreen() -> IslandScreenTop {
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

        // Detached capsule mode also lays out compact symmetric live dormant wings & drop dock cleanly.
        let external = externalScreen()
        let detachedPlain = IslandLayoutEngine.layout(state: .dormant, on: external, hasLiveDormantWings: false)!
        let detachedWings = IslandLayoutEngine.layout(state: .dormant, on: external, hasLiveDormantWings: true)!
        XCTAssertEqual(detachedWings.mode, .detachedCapsule)
        XCTAssertGreaterThan(detachedWings.islandRect.width, detachedPlain.islandRect.width)
        XCTAssertGreaterThanOrEqual(detachedWings.islandRect.width, 132)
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
        let assets: [WeaveAsset] = (1...17).map { (index: Int) -> WeaveAsset in
            let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!
            let timestamp = Double(index == 16 ? 17 : index)
            return WeaveAsset(
                id: id,
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("Match \(index)"),
                contentFingerprint: "match-\(index)",
                isPinned: index == 16,
                updatedAt: Date(timeIntervalSince1970: timestamp)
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
        let assets: [WeaveAsset] = (1...16).map { (index: Int) -> WeaveAsset in
            let timestamp = Double(index)
            return WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("Match \(index)"),
                contentFingerprint: "offscreen-\(index)",
                updatedAt: Date(timeIntervalSince1970: timestamp)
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
    func testWeaveWeftMistClosesVisibleZoomAndCancelsPendingPreview() throws {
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
        let pendingPreview = try XCTUnwrap(host.hoverZoomTimer)
        host.setMistEnabled(true)
        XCTAssertFalse(pendingPreview.isValid)
        host.setMistEnabled(false)
        pendingPreview.fire()
        XCTAssertNil(host.zoomPanel)

        host.setCardHovering(asset, hovering: true)
        let preview = try XCTUnwrap(host.hoverZoomTimer)
        preview.fire()
        let zoom = try XCTUnwrap(host.zoomPanel)
        XCTAssertTrue(zoom.isVisible)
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

    func testConstantPanelCanvasWidthAndPreWarmedBaselineHeightAcrossLifecycle() throws {
        let screen = IslandScreenTop(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38,
            auxLeft: CGRect(x: 0, y: 944, width: 648, height: 38),
            auxRight: CGRect(x: 864, y: 944, width: 648, height: 38)
        )
        let dormant = try XCTUnwrap(IslandLayoutEngine.layout(state: .dormant, on: screen))
        let compact = try XCTUnwrap(IslandLayoutEngine.layout(state: .compact, on: screen))
        let expandedHub = try XCTUnwrap(IslandLayoutEngine.layout(
            state: .expanded,
            on: screen,
            expandedContent: .hub(hasShelfItems: true)
        ))
        let expandedShelf = try XCTUnwrap(IslandLayoutEngine.layout(
            state: .expanded,
            on: screen,
            expandedContent: .shelf(itemCount: 4)
        ))
        let expandedActivity = try XCTUnwrap(IslandLayoutEngine.layout(
            state: .expanded,
            on: screen,
            expandedContent: .activity(taskCount: 2, hasActiveQueue: true)
        ))

        XCTAssertEqual(dormant.panelFrame.width, compact.panelFrame.width, accuracy: 0.001)
        XCTAssertEqual(dormant.panelFrame.width, expandedHub.panelFrame.width, accuracy: 0.001)
        XCTAssertEqual(expandedHub.panelFrame.width, expandedShelf.panelFrame.width, accuracy: 0.001)
        XCTAssertEqual(expandedShelf.panelFrame.width, expandedActivity.panelFrame.width, accuracy: 0.001)
        XCTAssertEqual(dormant.panelFrame.height, compact.panelFrame.height, accuracy: 0.001)
        XCTAssertEqual(dormant.panelFrame.height, expandedShelf.panelFrame.height, accuracy: 0.001)
        XCTAssertEqual(dormant.panelFrame.height, expandedActivity.panelFrame.height, accuracy: 0.001)
    }
}
