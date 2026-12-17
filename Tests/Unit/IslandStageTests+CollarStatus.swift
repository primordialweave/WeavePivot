import AppKit
import SwiftUI
import XCTest
@testable import WeaveKernelCore
@testable import WeavePluginKit
import WeaveServices

extension IslandStageTests {
    @MainActor
    func testDormantMistAndEmptyQueueLeaveTheRestingGeometryIntact() {
        let board = NSPasteboard.withUniqueName()
        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {}, dragPasteboard: board)
        defer { host.shutDown(); board.releaseGlobally() }
        host.recomputeLayout(for: host.activeScreen())
        let resting = host.layout

        host.updatePasteQueue(active: true, count: 0, mode: .fifo)
        host.setMistEnabled(true)
        XCTAssertFalse(host.hasLiveDormantWings)
        XCTAssertEqual(host.layout, resting)
        host.debugDispatchForProof(.pointerEntered)
        XCTAssertGreaterThan(host.layout.islandRect.width, resting.islandRect.width)
        XCTAssertEqual(IslandWingStatusView.indicators(for: host).map(\.id), ["mist"])
        host.debugDispatchForProof(.pointerLeft)
        XCTAssertEqual(host.layout, resting)

        host.updatePasteQueue(active: true, count: 2, mode: .fifo)
        XCTAssertTrue(host.hasLiveDormantWings)
        XCTAssertGreaterThan(host.layout.islandRect.width, resting.islandRect.width)
        XCTAssertEqual(IslandWingStatusView.indicators(for: host).map(\.id), ["mist", "queue"])
        host.setMistEnabled(false)
        XCTAssertTrue(host.hasLiveDormantWings)
        host.updatePasteQueue(active: true, count: 0, mode: .fifo)
        XCTAssertFalse(host.hasLiveDormantWings)
        XCTAssertEqual(host.layout, resting)

        host.setActiveTaskCount(1)
        host.setMistEnabled(true)
        XCTAssertGreaterThan(host.layout.islandRect.width, resting.islandRect.width)
        host.setActiveTaskCount(0)
        XCTAssertEqual(host.layout, resting)
        host.setMistEnabled(false)
        XCTAssertEqual(host.layout, resting)
    }

    @MainActor
    func testLastDormantTaskEventReturnsTheWingsToRest() {
        let board = NSPasteboard.withUniqueName()
        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {}, dragPasteboard: board)
        defer { host.shutDown(); board.releaseGlobally() }
        host.recomputeLayout(for: host.activeScreen())
        let resting = host.layout
        host.setMistEnabled(true)
        host.debugDispatchForProof(.taskStarted)
        let busy = host.layout
        XCTAssertGreaterThan(busy.islandRect.width, resting.islandRect.width)
        host.debugDispatchForProof(.taskStarted)
        host.debugDispatchForProof(.taskCompleted(summary: "fixture"))
        XCTAssertEqual(host.layout, busy)
        host.debugDispatchForProof(.taskFailed(message: "fixture"))
        XCTAssertEqual(host.context.state, .dormant)
        XCTAssertEqual(host.layout, resting)
    }

    @MainActor
    func testClosingWeftUnderThePointerRestoresHoverThenRetractsOnExit() {
        let board = NSPasteboard.withUniqueName()
        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {}, dragPasteboard: board)
        defer { host.shutDown(); board.releaseGlobally() }
        host.recomputeLayout(for: host.activeScreen())
        let resting = host.layout
        func movePointer(to point: CGPoint) {
            host.handlePointerSnapshot(PointerSnapshot(time: ProcessInfo.processInfo.systemUptime, location: point,
                                                       primaryButtonDown: false, dragPasteboardChangeCount: board.changeCount))
        }
        let inside = CGPoint(x: resting.islandScreenRect.midX, y: resting.islandScreenRect.midY)
        let outside = CGPoint(x: inside.x, y: resting.islandScreenRect.minY - 150)

        movePointer(to: inside)
        let hovering = host.layout
        XCTAssertGreaterThan(hovering.islandRect.width, resting.islandRect.width)
        host.setWeftVisible(true)
        host.setMistEnabled(true)
        host.setWeftVisible(false)
        XCTAssertTrue(host.context.pointerInside)
        XCTAssertEqual(host.layout, hovering)
        movePointer(to: outside)
        XCTAssertEqual(host.layout, resting)

        host.setWeftVisible(true)
        host.setMistEnabled(false)
        movePointer(to: outside)
        host.setWeftVisible(false)
        XCTAssertFalse(host.context.pointerInside)
        XCTAssertEqual(host.layout, resting)
    }

    @MainActor
    func testOpenCollarKeepsCompanionAndMistOnOppositeSidesOfCameraAfterPointerExit() async throws {
        let board = NSPasteboard.withUniqueName()
        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {}, dragPasteboard: board)
        defer { host.shutDown(); board.releaseGlobally() }
        host.reduceMotion = true
        host.reduceTransparency = true
        host.mistEnabled = true
        let view = NSHostingView(rootView: IslandStageView(host: host).environment(\.accessibilityEnabled, true))
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.orderOut(nil) }

        func element(_ id: String, in object: AnyObject) -> AnyObject? {
            if object.accessibilityIdentifier?() == id { return object }
            for child in object.accessibilityChildren?() ?? [] {
                if let found = element(id, in: child as AnyObject) { return found }
            }
            return nil
        }

        for mode in IslandCompanionMode.allCases {
            host.islandPreferences.companionMode = mode
            for state: IslandDisplayState in [.compact, .expanded] {
                let geometry = try XCTUnwrap(IslandLayoutEngine.layout(state: state, on: notchedScreen()))
                host.context = IslandContext(state: state, pointerInside: true)
                host.layout = geometry
                window.setFrame(CGRect(origin: CGPoint(x: 80, y: 80), size: geometry.panelFrame.size), display: true)
                window.orderBack(nil)
                host.debugDispatchForProof(.pointerLeft)
                XCTAssertEqual(host.context.state, state)
                XCTAssertFalse(host.context.pointerInside)
                // Pause the pointer-exit auto-collapse timer while inspecting the transient post-exit collar layout.
                host.cancelAllTimers()
                let camera = try XCTUnwrap(geometry.cameraExclusionRect)
                let left = window.frame.minX + camera.minX
                let right = window.frame.minX + camera.maxX
                for _ in 0..<50 {
                    view.layoutSubtreeIfNeeded()
                    if let face = element("island.collar.wukong", in: view)?.accessibilityFrame?(),
                       let status = element("island.collar.status", in: view)?.accessibilityFrame?(),
                       face.width > 0, face.maxX <= left, status.minX >= right { break }
                    try await Task.sleep(for: .milliseconds(10))
                }
                let face = try XCTUnwrap(element("island.collar.wukong", in: view)?.accessibilityFrame?(), "\(mode) \(state)")
                let status = try XCTUnwrap(element("island.collar.status", in: view)?.accessibilityFrame?(), "\(mode) \(state)")
                XCTAssertGreaterThan(face.width, 0)
                XCTAssertGreaterThan(status.width, 0)
                XCTAssertLessThanOrEqual(face.maxX, left)
                XCTAssertGreaterThanOrEqual(status.minX, right)
            }
        }
    }

    @MainActor
    func testWingStatusCountsClaimsAndPrivateWidgetLabels() {
        let board = NSPasteboard.withUniqueName()
        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {}, dragPasteboard: board)
        defer { host.shutDown(); board.releaseGlobally() }
        host.islandPreferences.companionMode = .wukong
        host.context = IslandContext(state: .awake, activeTasks: 7)
        host.updatePasteQueue(active: true, count: 4, mode: .fifo)
        host.mistEnabled = true
        let claim = IslandWingClaim(id: "fixture", pluginID: "fixture", side: .left, priority: .ambient,
                                    label: "fixture claim", symbolName: "calendar", submittedAt: 0)
        host.wingResult = IslandWingArbitrationResult(activeLeft: claim)
        host.activeWidgetLiveWing = IslandWidgetLiveWingSnapshot(widgetID: "widget", iconName: "calendar",
                                                                  leftLabel: "fixture event", rightLabel: "12:30")
        let masked = IslandWingStatusView.indicators(for: host)
        XCTAssertEqual(masked.map(\.id), ["mist", "tasks", "queue"])
        XCTAssertEqual(masked.compactMap(\.value), ["7", "4"])
        XCTAssertEqual(masked.first(where: { $0.id == "tasks" })?.sparks, 3)

        host.mistEnabled = false
        host.context.activeTasks = 0
        host.updatePasteQueue(active: true, count: 0, mode: .fifo)
        let visible = IslandWingStatusView.indicators(for: host)
        XCTAssertEqual(visible.map(\.id), ["widget", "claim.fixture"])
        XCTAssertEqual(visible.map(\.detail), ["fixture event", "fixture claim"])

        // Expanded compartments reserve the trailing collar for compartment tabs + utility cluster;
        // active widget live wings must not crowd out plugin tabs such as Qingyin.
        host.context = IslandContext(state: .expanded, activeCompartment: .activity)
        let expandedIndicators = IslandWingStatusView.indicators(for: host)
        XCTAssertFalse(expandedIndicators.contains { $0.id == "widget" })
    }

    @MainActor
    func testWeftRevealAndDismissWithActiveLiveWingRestoresExactRestingGeometry() throws {
        let board = NSPasteboard.withUniqueName()
        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {}, dragPasteboard: board)
        defer { host.shutDown(); board.releaseGlobally() }
        host.activeWidgetLiveWing = IslandWidgetLiveWingSnapshot(
            widgetID: "builtin.media.nowPlaying",
            iconName: "musicNote",
            leftLabel: "Fixture Song",
            rightLabel: "♪"
        )
        host.recomputeLayout(for: host.activeScreen())
        let resting = host.layout
        XCTAssertTrue(host.hasLiveDormantWings)
        XCTAssertFalse(host.isHoveringDormantIsland)

        func movePointer(to point: CGPoint) {
            host.handlePointerSnapshot(PointerSnapshot(
                time: ProcessInfo.processInfo.systemUptime,
                location: point,
                primaryButtonDown: false,
                dragPasteboardChangeCount: board.changeCount
            ))
        }

        let inside = CGPoint(x: resting.islandScreenRect.midX, y: resting.islandScreenRect.midY)
        let outside = CGPoint(x: inside.x, y: resting.islandScreenRect.minY - 180)

        movePointer(to: inside)
        host.setWeftVisible(true)
        XCTAssertTrue(host.isWeftVisible)
        let weftOpen = host.layout
        // On notched displays the dormant collar preserves its resting footprint while Weft is open;
        // on notchless displays the detached floating pill yields its live wing (120 pt) so Golden Weft
        // owns the below-menu-bar band, then restores `resting` on dismiss.
        let expectedWeftOpenWidth: CGFloat = resting.mode == .notchFused ? resting.islandRect.width : 120
        XCTAssertEqual(weftOpen.islandRect.width, expectedWeftOpenWidth, accuracy: 0.5)
        XCTAssertEqual(weftOpen.islandRect.height, resting.islandRect.height, accuracy: 0.5)

        movePointer(to: outside)
        host.setWeftVisible(false)
        XCTAssertFalse(host.isWeftVisible)
        XCTAssertFalse(host.context.pointerInside)
        XCTAssertFalse(host.isHoveringDormantIsland)
        XCTAssertTrue(host.hasLiveDormantWings)
        XCTAssertEqual(host.layout, resting)

        // Verify self-healing if dormant layout ever drifts wider than resting while pointer is outside.
        let driftedWider = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .awake, on: notchedScreen(), hasLiveDormantWings: true)
        )
        host.layout = driftedWider
        movePointer(to: outside)
        XCTAssertEqual(host.layout, resting)
    }

    @MainActor
    func testExpandedCompartmentRightCollarFitsAllTabsAndUtilityClusterOnNotchedScreen() throws {
        let screen = notchedScreen()
        let compactSwitcherWidth = IslandCompartmentSwitcher.requiredWidth(
            builtInCount: 3,
            pluginCount: 1,
            compact: true
        )
        XCTAssertEqual(IslandTopCollarUtilityCluster.requiredWidth(isHubActive: false), 26)
        XCTAssertEqual(IslandTopCollarUtilityCluster.requiredWidth(isHubActive: true), 55)
        let nonHubNeeded = compactSwitcherWidth + IslandTopCollarUtilityCluster.requiredWidth(isHubActive: false) + 4
        let hubNeeded = compactSwitcherWidth + IslandTopCollarUtilityCluster.requiredWidth(isHubActive: true) + 4

        let nonHubCases: [IslandExpandedContentMetrics] = [
            .activity(taskCount: 0, hasActiveQueue: false),
            .shelf(itemCount: 0, hasFilterBar: false),
            .search(hitCount: 0),
            .plugin(preferredWidth: 468, preferredHeight: 280)
        ]
        for metrics in nonHubCases {
            let layout = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: screen, expandedContent: metrics))
            let available = (layout.rightWingRect?.width ?? 0) - 4
            XCTAssertGreaterThanOrEqual(
                available,
                nonHubNeeded,
                "Expanded compartment \(metrics) right wing (\(available) pt) must fit 4 tabs + utility cluster (\(nonHubNeeded) pt)"
            )
        }

        let emptyBento = IslandLayoutEngine.layout(
            state: .expanded,
            on: screen,
            expandedContent: .modularBento(
                solution: .empty,
                hasWidgetDrawer: false
            )
        )
        let hubAvailable = (try XCTUnwrap(emptyBento).rightWingRect?.width ?? 0) - 4
        XCTAssertGreaterThanOrEqual(
            hubAvailable,
            hubNeeded,
            "Hub right wing (\(hubAvailable) pt) must fit 4 tabs + 2-button utility cluster (\(hubNeeded) pt)"
        )
    }

    @MainActor
    func testDormantHoverAndAwakeRightWingFitMusicStatusAndPairedActionsWithoutClipping() throws {
        let screen = notchedScreen()
        let minimumWingWidthForMusicAndTwoButtons: CGFloat = 80

        let dormantHover = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .dormant,
                on: screen,
                hasLiveDormantWings: true,
                hasResidentCompanion: true,
                isPointerHoveringDormant: true
            )
        )
        let dormantHoverLeft = try XCTUnwrap(dormantHover.leftWingRect).width
        let dormantHoverRight = try XCTUnwrap(dormantHover.rightWingRect).width
        XCTAssertEqual(dormantHoverLeft, dormantHoverRight, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(
            dormantHoverRight,
            40,
            "Dormant hover keeps exact Wukong-width iconless right wing (\(dormantHoverRight) pt)"
        )

        let awake = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .awake,
                on: screen,
                hasLiveDormantWings: true
            )
        )
        let awakeRight = try XCTUnwrap(awake.rightWingRect).width
        XCTAssertGreaterThanOrEqual(
            awakeRight,
            minimumWingWidthForMusicAndTwoButtons,
            "Awake right wing (\(awakeRight) pt) must fit 22pt music status + 4pt gap + 56pt paired actions without clipping"
        )
    }

    @MainActor
    func testCompartmentSwitcherOverflowPlanPartitionsGracefullyWithoutClipping() {
        // 1. Single compartment needs neither switcher nor overflow button.
        let single = IslandCompartmentSwitcher.overflowPlan(builtInCount: 1, pluginCount: 0, availableWidth: 200)
        XCTAssertFalse(single.showsOverflowButton)
        XCTAssertEqual(single.requiredWidth, 0)

        // 2. Generous width uses standard spacing without overflow.
        let standard = IslandCompartmentSwitcher.overflowPlan(builtInCount: 3, pluginCount: 2, availableWidth: 240)
        XCTAssertFalse(standard.compact)
        XCTAssertFalse(standard.showsOverflowButton)
        XCTAssertEqual(standard.visibleBuiltInCount, 3)
        XCTAssertEqual(standard.visiblePluginCount, 2)
        XCTAssertLessThanOrEqual(standard.requiredWidth, 240)

        // 3. Moderate width shrinks to compact spacing before showing the overflow menu.
        let compactFit = IslandCompartmentSwitcher.overflowPlan(builtInCount: 3, pluginCount: 2, availableWidth: 150)
        XCTAssertTrue(compactFit.compact)
        XCTAssertFalse(compactFit.showsOverflowButton)
        XCTAssertEqual(compactFit.visibleBuiltInCount, 3)
        XCTAssertEqual(compactFit.visiblePluginCount, 2)
        XCTAssertLessThanOrEqual(compactFit.requiredWidth, 150)

        // 4. Many plugin compartments (3 built-in + 5 plugin) on a notched expanded right wing (~165 pt)
        //    automatically fold excess plugins behind the `…` button without clipping.
        let pluginOverflow = IslandCompartmentSwitcher.overflowPlan(builtInCount: 3, pluginCount: 5, availableWidth: 165)
        XCTAssertTrue(pluginOverflow.compact)
        XCTAssertTrue(pluginOverflow.showsOverflowButton)
        XCTAssertEqual(pluginOverflow.visibleBuiltInCount, 3)
        XCTAssertGreaterThanOrEqual(pluginOverflow.visiblePluginCount, 1)
        XCTAssertLessThan(pluginOverflow.visiblePluginCount, 5)
        XCTAssertLessThanOrEqual(pluginOverflow.requiredWidth, 165)

        // 5. Tight budget hides all plugins first (no dangling separator dot) and trims trailing built-ins.
        let builtInOverflow = IslandCompartmentSwitcher.overflowPlan(builtInCount: 3, pluginCount: 4, availableWidth: 82)
        XCTAssertTrue(builtInOverflow.showsOverflowButton)
        XCTAssertEqual(builtInOverflow.visiblePluginCount, 0)
        XCTAssertEqual(builtInOverflow.visibleBuiltInCount, 2)
        XCTAssertLessThanOrEqual(builtInOverflow.requiredWidth, 82)

        // 6. Extreme tiny budget still guarantees a 26 pt overflow menu button so every compartment stays reachable.
        let extreme = IslandCompartmentSwitcher.overflowPlan(builtInCount: 3, pluginCount: 4, availableWidth: 10)
        XCTAssertTrue(extreme.showsOverflowButton)
        XCTAssertEqual(extreme.visibleBuiltInCount, 0)
        XCTAssertEqual(extreme.visiblePluginCount, 0)
        XCTAssertEqual(extreme.requiredWidth, 26)
    }

    @MainActor
    func testDormantWinglessNotchOmitsCollarPillAndSatelliteAnchorsToLiveIslandRect() throws {
        let screen = notchedScreen()
        // Wingless dormant notch (185 pt): leftWingRect is nil, so Wukong collar pill MUST be nil
        // (never rendered inside the hardware camera cutout).
        let wingless = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .dormant,
                on: screen,
                hasLiveDormantWings: false,
                isPointerHoveringDormant: false
            )
        )
        XCTAssertNil(wingless.leftWingRect)
        XCTAssertNil(wingless.wukongCollarPillRect(hasDormantCollar: true))

        // Live-wing dormant notch: leftWingRect exists and Wukong sits strictly left of the camera cutout.
        let withWings = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .dormant,
                on: screen,
                hasLiveDormantWings: true,
                isPointerHoveringDormant: false
            )
        )
        let collar = try XCTUnwrap(withWings.wukongCollarPillRect(hasDormantCollar: true))
        let exclusion = try XCTUnwrap(withWings.cameraExclusionRect)
        XCTAssertLessThanOrEqual(collar.maxX, exclusion.minX)

        // Satellite orb anchored via `overrideIslandRect` tracks the live rendered rect (`wingless.islandRect`)
        // instead of detaching out to a wider `withWings.islandRect.maxX`.
        let satelliteOnWingless = try XCTUnwrap(
            withWings.satelliteOrbRect(hasBadge: true, overrideIslandRect: wingless.islandRect)
        )
        XCTAssertEqual(satelliteOnWingless.minX, wingless.islandRect.maxX + 10, accuracy: 0.5)
    }

    func testCompactAndExpandedAutoCollapseAfterPointerExitAndCancelOnReentry() {
        var ctx = IslandContext()

        // 1. Single-click open -> .compact (pointerInside becomes true).
        _ = IslandStateMachine.reduce(&ctx, event: .clickedIsland)
        XCTAssertEqual(ctx.state, .compact)
        XCTAssertTrue(ctx.pointerInside)

        // Moving pointer outside schedules generation-stamped pointer-exit collapse.
        let compactLeaveEffects = IslandStateMachine.reduce(&ctx, event: .pointerLeft)
        let firstGen = ctx.generation
        XCTAssertFalse(ctx.pointerInside)
        XCTAssertEqual(ctx.state, .compact)
        XCTAssertTrue(compactLeaveEffects.contains(.schedulePointerExitCollapse(generation: firstGen)))

        // Re-entering cancels the pending timer; stale token must be ignored.
        let reenterEffects = IslandStateMachine.reduce(&ctx, event: .pointerEntered)
        XCTAssertTrue(reenterEffects.contains(.cancelPendingTimers))
        _ = IslandStateMachine.reduce(&ctx, event: .pointerExitCollapseExpired(generation: firstGen))
        XCTAssertEqual(ctx.state, .compact)

        // Leaving again and expiring with the current generation collapses cleanly to .dormant.
        _ = IslandStateMachine.reduce(&ctx, event: .pointerLeft)
        let compactExpireGen = ctx.generation
        let compactCollapseEffects = IslandStateMachine.reduce(
            &ctx,
            event: .pointerExitCollapseExpired(generation: compactExpireGen)
        )
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertFalse(ctx.holdsKey)
        XCTAssertTrue(compactCollapseEffects.contains(.releaseKeyboard))

        // 2. Expanded state also auto-collapses after pointer exit + timer expiry.
        _ = IslandStateMachine.reduce(&ctx, event: .clickedIsland)
        _ = IslandStateMachine.reduce(&ctx, event: .clickedIsland)
        XCTAssertEqual(ctx.state, .expanded)
        XCTAssertTrue(ctx.pointerInside)

        let expandedLeaveEffects = IslandStateMachine.reduce(&ctx, event: .pointerLeft)
        let expandedGen = ctx.generation
        XCTAssertTrue(expandedLeaveEffects.contains(.schedulePointerExitCollapse(generation: expandedGen)))

        let expandedCollapseEffects = IslandStateMachine.reduce(
            &ctx,
            event: .pointerExitCollapseExpired(generation: expandedGen)
        )
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertFalse(ctx.holdsKey)
        XCTAssertTrue(expandedCollapseEffects.contains(.releaseKeyboard))
    }
}
