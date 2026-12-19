import XCTest
@testable import WeaveDesignSystem
@testable import WeavePluginKit

@MainActor
final class WeftScrollPerformanceTests: XCTestCase {
    func testRetainedWindowCoversBothEndsOfEachScrollStep() {
        let count = 64
        let width: CGFloat = 1512
        let size = WeaveWeftSize.medium

        for pinnedCount in [0, 2, 12] {
            let layout = WeftTrackLayout(
                count: count, width: width, size: size, pinnedCount: pinnedCount, isFlat: false, isSearchActive: false
            )
            let margin = WeaveWeftLayout.cardWidth(size: size) + 140
            let maximum = WeaveWeftLayout.maxScrollOffset(count: count, width: width, size: size, pinnedCount: pinnedCount)
            let lastStep = Int(maximum / layout.spacing)

            for step in 0...lastStep {
                let retained = Set(layout.retainedIndices(in: step))
                XCTAssertLessThan(retained.count, 20)
                for progress: CGFloat in [0, 0.5, 0.999] {
                    let offset = min(maximum, (CGFloat(step) + progress) * layout.spacing)
                    for index in 0..<count {
                        let x = WeaveWeftLayout.itemX(
                            index: index, count: count, width: width, size: size,
                            scrollOffset: offset, pinnedCount: pinnedCount
                        )
                        let displacement = layout.movesWithScroll(index) ? offset : 0
                        XCTAssertEqual(layout.unscrolledCenterX(at: index) + displacement, x, accuracy: 0.001)
                        if (-margin...(width + margin)).contains(x) {
                            XCTAssertTrue(retained.contains(index), "Missing card \(index) at scroll offset \(offset)")
                        }
                    }
                }
            }
        }
    }

    func testScrollStepRemainsStableBetweenCardBoundaries() {
        let position = WeftScrollPosition()
        let spacing = WeaveWeftLayout.spacing(size: .medium)
        position.set(spacing / 3, spacing: spacing)
        XCTAssertEqual(position.windowStep, 0)
        XCTAssertEqual(position.offset, spacing / 3)

        position.set(spacing, spacing: spacing)
        XCTAssertEqual(position.windowStep, 1)
        position.set(spacing - 1, spacing: spacing)
        XCTAssertEqual(position.windowStep, 0)
        XCTAssertEqual(position.offset, spacing - 1)
    }

    func testWheelFramePreservesPerEventClampsAndBounceDuringReversal() {
        var frame = WeftWheelFrame(offset: 0)
        frame.move(to: 80, reduceMotion: false)
        frame.move(to: 160, reduceMotion: false)
        XCTAssertEqual(frame.angularImpulse, -144, accuracy: 0.001)
        XCTAssertEqual(frame.verticalImpulse, 28, accuracy: 0.001)

        frame.move(to: 80, reduceMotion: false)
        frame.move(to: 0, reduceMotion: false)
        XCTAssertEqual(frame.offset, 0)
        XCTAssertEqual(frame.angularImpulse, 0, accuracy: 0.001)
        XCTAssertEqual(frame.verticalImpulse, 56, accuracy: 0.001)

        frame.clearImpulse()
        frame.move(to: 24, reduceMotion: true)
        XCTAssertEqual(frame.offset, 24)
        XCTAssertEqual(frame.verticalImpulse, 0)
    }

    func testScrollKeepsPinnedCardsNearbyAndStopsSwayOnDepartedCards() {
        let layout = WeftTrackLayout(
            count: 500, width: 1512, size: .medium, pinnedCount: 2, isFlat: false, isSearchActive: false
        )
        let firstWindow = layout.nearbyIndices(at: 0)
        let secondWindow = layout.nearbyIndices(at: 100 * layout.spacing)
        XCTAssertEqual(Array(firstWindow.prefix(2)), [0, 1])
        XCTAssertEqual(Array(secondWindow.prefix(2)), [0, 1])
        XCTAssertLessThan(firstWindow.count, 14)
        XCTAssertLessThan(secondWindow.count, 14)
        XCTAssertEqual(Set(firstWindow).intersection(secondWindow), [0, 1])

        let physics = WeftPendulumPhysics()
        let ids = (0..<layout.count).map { _ in UUID() }
        guard let departingIndex = firstWindow.last, let arrivingIndex = secondWindow.last else {
            return XCTFail("Expected visible loose cards at both offsets")
        }
        let departing = physics.channel(for: ids[departingIndex])
        let arriving = physics.channel(for: ids[arrivingIndex])
        var frame = WeftWheelFrame(offset: 0)
        frame.move(to: 12, reduceMotion: false)
        physics.applyScrollImpulse(frame, cardIDs: firstWindow.map { ($0, ids[$0]) }, window: nil)
        physics.step(dt: 1.0 / 120.0)
        XCTAssertNotEqual(departing.angleDegrees, 0)
        XCTAssertEqual(arriving.angleDegrees, 0)

        physics.applyScrollImpulse(frame, cardIDs: secondWindow.map { ($0, ids[$0]) }, window: nil)
        physics.step(dt: 1.0 / 120.0)
        XCTAssertEqual(departing.angleDegrees, 0)
        XCTAssertNotEqual(arriving.angleDegrees, 0)
    }

    func testTakeDownLaunchesFreeFallCompletesAndCancelsOnUndo() {
        let host = WeaveWeftHost()
        let first = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Alpha"),
            plainText: "Alpha",
            contentFingerprint: "weft-freefall-a",
            byteCount: 5
        )
        let second = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Beta"),
            plainText: "Beta",
            contentFingerprint: "weft-freefall-b",
            byteCount: 4
        )
        let third = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Gamma"),
            plainText: "Gamma",
            contentFingerprint: "weft-freefall-c",
            byteCount: 5
        )
        host.updateAssets([first, second, third])

        host.takeDown(second)
        XCTAssertEqual(host.displayedItems.map(\.id), [first.id, third.id])
        XCTAssertEqual(host.fallingCards.map(\.id), [second.id])
        XCTAssertTrue(host.pendulumPhysics.hasActiveFreeFalls)

        // Step 10 frames and verify the detached card actually drops downward under gravity.
        let snapshot = host.fallingCards[0]
        let initialY = snapshot.channel.offsetY
        for _ in 0..<10 {
            host.pendulumPhysics.step(dt: 1.0 / 120.0)
        }
        if !host.reduceMotion {
            XCTAssertGreaterThan(snapshot.channel.offsetY, initialY + 10.0)
        }

        // Undo mid-fall immediately cancels the falling card and restores it cleanly to the cord.
        XCTAssertTrue(host.undoLastAction())
        XCTAssertTrue(host.fallingCards.isEmpty)
        XCTAssertFalse(host.pendulumPhysics.hasActiveFreeFalls)
        XCTAssertTrue(host.displayedItems.contains(where: { $0.id == second.id }))

        // Take down again and step to natural completion; physics must auto-clean and go idle.
        host.takeDown(second)
        XCTAssertEqual(host.fallingCards.count, 1)
        for _ in 0..<120 {
            host.pendulumPhysics.step(dt: 1.0 / 120.0)
        }
        XCTAssertTrue(host.fallingCards.isEmpty)
        XCTAssertFalse(host.pendulumPhysics.hasActiveFreeFalls)
    }

    func testTakeDownDropsToScreenBottomSurvivesDismissAndFreeFallPanelInvariants() async {
        let host = WeaveWeftHost()
        host.activeScreenFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        host.panelWidth = 1512
        let card = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Screen Bottom Fall"),
            plainText: "Screen Bottom Fall",
            contentFingerprint: "weft-screen-bottom-fall",
            byteCount: 18
        )
        host.updateAssets([card])

        let stageFrame = host.resolveFreeFallStageFrame()
        XCTAssertEqual(stageFrame.height, 982, accuracy: 0.5)

        host.takeDown(card)
        guard let snapshot = host.fallingCards.first else {
            return XCTFail("Expected falling snapshot after takeDown")
        }

        // Dismissing the weft mid-fall must NOT kill the free-falling card mid-air.
        host.dismiss()
        XCTAssertEqual(host.fallingCards.count, 1)
        XCTAssertTrue(host.pendulumPhysics.hasActiveFreeFalls)

        var maxDropY: Double = 0
        for _ in 0..<140 {
            host.pendulumPhysics.step(dt: 1.0 / 120.0)
            maxDropY = max(maxDropY, snapshot.channel.offsetY)
            if host.fallingCards.isEmpty { break }
        }
        if !host.reduceMotion {
            XCTAssertGreaterThan(maxDropY, 850.0, "Detached card must free-fall all the way to the bottom of the screen")
        }
        XCTAssertTrue(host.fallingCards.isEmpty)
        XCTAssertFalse(host.pendulumPhysics.hasActiveFreeFalls)

        // Verify FreeFallPanel non-activating click-through & TST-02 invariants.
        let freeFallPanel = WeaveWeftFreeFallPanel()
        defer { freeFallPanel.orderOut(nil) }
        XCTAssertTrue(freeFallPanel.ignoresMouseEvents)
        XCTAssertFalse(freeFallPanel.canBecomeKey)
        XCTAssertFalse(freeFallPanel.canBecomeMain)
        XCTAssertFalse(freeFallPanel.canHide)
        XCTAssertFalse(freeFallPanel.hidesOnDeactivate)
        XCTAssertFalse(freeFallPanel.isReleasedWhenClosed)

        // Verify Golden Clasp togglePin triggers callback & records undo cleanly.
        var toggledIDs: [UUID] = []
        host.onTogglePin = { asset in
            toggledIDs.append(asset.id)
        }
        host.togglePin(card)
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(toggledIDs, [card.id])
        XCTAssertEqual(host.undoStack.count, 2)

        host.shutDown()
        XCTAssertTrue(host.fallingCards.isEmpty)
    }

    func testLiveFreeFallOverlayPanelReachesScreenBottom() async {
        let host = WeaveWeftHost()
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        let card = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Live Screen Bottom Fall"),
            plainText: "Live Screen Bottom Fall",
            contentFingerprint: "weft-live-screen-bottom-fall",
            byteCount: 23
        )
        host.updateAssets([card])
        host.reveal(on: NSScreen.main ?? NSScreen.screens.first, openSearch: false, ignoreFullScreenCheck: true)
        // CI VMs may enable system Reduce Motion; disable it here to verify full gravity free-fall.
        host.reduceMotion = false
        await Task.yield()

        host.takeDown(card)
        guard let overlay = host.freeFallPanel, let snapshot = host.fallingCards.first else {
            return XCTFail("Expected live freeFallPanel and falling snapshot")
        }

        // Regression lock: NSPanel.init always allocates a default empty NSView as contentView;
        // ensure WeaveWeftHost mounts NSHostingView<WeftFreeFallStageView> via freeFallHostingView.
        XCTAssertNotNil(host.freeFallHostingView)
        XCTAssertTrue(overlay.contentView === host.freeFallHostingView)
        XCTAssertEqual(overlay.level.rawValue, NSWindow.Level.statusBar.rawValue + 2)

        let stageH = overlay.frame.height
        let contentH = overlay.contentView?.frame.height ?? -1
        var maxOffsetY: Double = 0
        var maxSublayerMidY: CGFloat = 0

        func collectMaxMidY(_ layer: CALayer) -> CGFloat {
            var best: CGFloat = 0
            for sub in layer.sublayers ?? [] {
                if sub.frame.height > 10 && sub.frame.height < stageH * 0.8 {
                    best = max(best, sub.frame.midY)
                }
                best = max(best, collectMaxMidY(sub))
            }
            return best
        }

        for _ in 0..<50 {
            try? await Task.sleep(for: .milliseconds(20))
            maxOffsetY = max(maxOffsetY, snapshot.channel.offsetY)
            if let rootLayer = overlay.contentView?.layer {
                maxSublayerMidY = max(maxSublayerMidY, collectMaxMidY(rootLayer))
            }
            if host.fallingCards.isEmpty { break }
        }

        XCTAssertGreaterThan(stageH, 500)
        XCTAssertEqual(contentH, stageH, accuracy: 1.0)
        XCTAssertGreaterThan(maxOffsetY, Double(stageH) * 0.8)
        XCTAssertGreaterThan(maxSublayerMidY, stageH * 0.75)

        host.clearFreeFalls()
        XCTAssertNil(host.freeFallHostingView)
        XCTAssertFalse(overlay.isVisible)
    }

    func testDismissedWeftStageActivityAndContextMenuRegistryIsolation() async {
        let host = WeaveWeftHost()
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        let card = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Context Isolation"),
            plainText: "Context Isolation",
            contentFingerprint: "weft-context-isolation",
            byteCount: 17
        )
        host.updateAssets([card])
        XCTAssertFalse(host.stageActivity.isActive)

        host.reveal(on: NSScreen.main ?? NSScreen.screens.first, openSearch: false, ignoreFullScreenCheck: true)
        XCTAssertTrue(host.stageActivity.isActive)

        let shellWindow = NSWindow(
            contentRect: NSRect(x: 120, y: 120, width: 640, height: 420),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        shellWindow.isReleasedWhenClosed = false
        shellWindow.orderFrontRegardless()
        defer { shellWindow.orderOut(nil) }

        let floatingPanel = NSPanel(
            contentRect: NSRect(x: 120, y: 480, width: 420, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        floatingPanel.isReleasedWhenClosed = false
        floatingPanel.orderFrontRegardless()
        defer { floatingPanel.orderOut(nil) }

        let shellCardView = NSView(frame: NSRect(x: 40, y: 40, width: 160, height: 120))
        shellCardView.clipsToBounds = true
        shellWindow.contentView?.addSubview(shellCardView)

        let floatingView = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 80))
        floatingView.clipsToBounds = true
        floatingPanel.contentView?.addSubview(floatingView)

        let hiddenToken = UUID()
        let floatingToken = UUID()
        let activeToken = UUID()
        defer {
            JadeContextMenuRegistry.shared.leave(token: hiddenToken)
            JadeContextMenuRegistry.shared.leave(token: floatingToken)
            JadeContextMenuRegistry.shared.leave(token: activeToken)
        }

        // 1. A registration owned by another floating panel (e.g. Island / MenuBar popover) must NEVER
        //    resolve on ShellWindow — even if it stays hovered with higher depth and active warmTabActivity.
        JadeContextMenuRegistry.shared.enter(
            token: floatingToken,
            accent: .obsidianGold,
            palette: .obsidianGold,
            depth: 9,
            warmTabActivity: .alwaysActive,
            anchorView: floatingView,
            provider: { [JadeMenuEntry.item("织岛设置...", icon: .copy) {}] }
        )
        XCTAssertNil(
            JadeContextMenuRegistry.shared.resolveMenu(
                for: shellWindow,
                locationInWindow: CGPoint(x: 100, y: 100)
            )
        )
        XCTAssertEqual(
            JadeContextMenuRegistry.shared.resolveMenu(
                for: floatingPanel,
                locationInWindow: CGPoint(x: 100, y: 40)
            )?.entries.count,
            1
        )
        // Flipping the floating panel click-through prunes its stale registration immediately.
        floatingPanel.ignoresMouseEvents = true
        XCTAssertNil(
            JadeContextMenuRegistry.shared.resolveMenu(
                for: floatingPanel,
                locationInWindow: CGPoint(x: 100, y: 40)
            )
        )

        // 2. Dismissing Golden Weft keeps panel warm (alpha = 0, ignoresMouseEvents = true)
        //    and immediately deactivates stageActivity so right-clicks on ShellWindow are never hijacked.
        JadeContextMenuRegistry.shared.enter(
            token: hiddenToken,
            accent: .obsidianGold,
            palette: .obsidianGold,
            depth: 5,
            warmTabActivity: host.stageActivity,
            targetWindow: shellWindow,
            provider: { [JadeMenuEntry.item("从金纬取下", icon: .copy) {}] }
        )
        host.dismiss()
        XCTAssertFalse(host.stageActivity.isActive)
        XCTAssertNil(JadeContextMenuRegistry.shared.resolveMenu(for: shellWindow))

        // 3. Same-window registration resolves ONLY when pointer falls inside the anchor's visible frame
        //    and the window is visible, opaque, and accepting mouse events.
        let activeActivity = JadeWarmTabSlotActivity(isActive: true)
        JadeContextMenuRegistry.shared.enter(
            token: activeToken,
            accent: .imperialEmerald,
            palette: .celadon,
            depth: 1,
            warmTabActivity: activeActivity,
            anchorView: shellCardView,
            provider: { [JadeMenuEntry.item("复制", icon: .copy) {}] }
        )
        // Right-clicking empty space outside the card must not fire the card's stale menu.
        XCTAssertNil(
            JadeContextMenuRegistry.shared.resolveMenu(
                for: shellWindow,
                locationInWindow: CGPoint(x: 500, y: 350)
            )
        )
        // Right-clicking inside the card resolves cleanly.
        XCTAssertEqual(
            JadeContextMenuRegistry.shared.resolveMenu(
                for: shellWindow,
                locationInWindow: CGPoint(x: 100, y: 90)
            )?.entries.count,
            1
        )

        shellWindow.ignoresMouseEvents = true
        XCTAssertNil(
            JadeContextMenuRegistry.shared.resolveMenu(
                for: shellWindow,
                locationInWindow: CGPoint(x: 100, y: 90)
            )
        )
        shellWindow.ignoresMouseEvents = false
        shellWindow.alphaValue = 0
        XCTAssertNil(
            JadeContextMenuRegistry.shared.resolveMenu(
                for: shellWindow,
                locationInWindow: CGPoint(x: 100, y: 90)
            )
        )
    }

    func testGapBetweenCardsAcceptsHorizontalScrollWhilePreservingRestClickThroughAndIslandRim() throws {
        func makeScrollEvent(
            deltaX: Int32,
            deltaY: Int32 = 0,
            phase: CGScrollPhase? = nil,
            momentumPhase: CGMomentumScrollPhase = .none
        ) throws -> NSEvent {
            let cgEvent = try XCTUnwrap(CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 2,
                wheel1: deltaY,
                wheel2: deltaX,
                wheel3: 0
            ))
            cgEvent.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase?.rawValue ?? 0))
            cgEvent.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentumPhase.rawValue))
            return try XCTUnwrap(NSEvent(cgEvent: cgEvent))
        }

        let host = WeaveWeftHost()
        let items = (0..<14).map { idx in
            WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("Weft Gap Scroll Item \(idx)"),
                plainText: "Weft Gap Scroll Item \(idx)",
                contentFingerprint: "weft-gap-scroll-\(idx)",
                byteCount: 24
            )
        }
        host.updateAssets(items)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }
        host.reveal(openSearch: false, ignoreFullScreenCheck: true)

        let panel = try XCTUnwrap(host.panel)
        panel.setFrame(CGRect(x: -9000, y: -9000, width: 1440, height: 208), display: false)
        host.panelWidth = 1440
        XCTAssertGreaterThan(host.maximumScrollOffset, 0)
        XCTAssertNotNil(host.scrollMonitor)
        XCTAssertNotNil(host.localScrollMonitor)

        // Pick the exact transparent midpoint between two adjacent visible hanging cards.
        let sortedRects = host.effectiveCardHitRects().values.sorted { $0.minX < $1.minX }
        XCTAssertGreaterThanOrEqual(sortedRects.count, 3)
        let leftCard = sortedRects[1]
        let rightCard = sortedRects[2]
        let gapWindowPoint = CGPoint(
            x: (leftCard.maxX + rightCard.minX) / 2,
            y: (leftCard.midY + rightCard.midY) / 2
        )
        let gapScreenPoint = CGPoint(
            x: panel.frame.minX + gapWindowPoint.x,
            y: panel.frame.maxY - gapWindowPoint.y
        )
        XCTAssertNil(host.resolvedCardHit(atWindowPoint: gapWindowPoint), "Midpoint between cards must not hit a card")
        XCTAssertTrue(host.isPointInCardScrollTrack(inWindow: gapWindowPoint))

        // 1. At rest in the gap, MT-15 transparent click-through must remain 100% active.
        host.handlePointerSample(location: gapScreenPoint, insideIslandZone: false)
        XCTAssertTrue(panel.ignoresMouseEvents, "Resting in a gap between cards must remain click-through")
        XCTAssertFalse(host.isGapScrollCaptureActive)

        // 2. Trackpad `.mayBegin` in the gap pre-captures mouse ownership with zero scroll delta so
        //    subsequent `.began`/`.changed` route directly to WeaveWeftPanel without scrolling apps behind.
        let mayBegin = try makeScrollEvent(deltaX: 0, phase: .mayBegin)
        XCTAssertEqual(mayBegin.phase, .mayBegin)
        XCTAssertTrue(host.handleFallbackScrollWheel(mayBegin, location: gapScreenPoint))
        XCTAssertTrue(host.isGapScrollCaptureActive)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertEqual(host.scrollOffset, 0, accuracy: 0.001)

        // 3. Horizontal scroll in the gap moves scrollOffset immediately and survives 60 Hz pointer polls.
        let swipeChanged = try makeScrollEvent(deltaX: 64, phase: .changed)
        XCTAssertEqual(swipeChanged.phase, .changed)
        XCTAssertTrue(host.handleFallbackScrollWheel(swipeChanged, location: gapScreenPoint))
        XCTAssertEqual(host.scrollOffset, 64, accuracy: 0.5)
        host.handlePointerSample(location: gapScreenPoint, insideIslandZone: false)
        XCTAssertFalse(panel.ignoresMouseEvents, "Active gap scroll capture must hold mouse ownership across pointer polls")

        // 4. Terminal momentum phase immediately restores click-through in the gap.
        let momentumEnded = try makeScrollEvent(deltaX: 0, momentumPhase: .end)
        XCTAssertEqual(momentumEnded.momentumPhase, .ended)
        host.handlePanelScrollWheel(momentumEnded)
        XCTAssertFalse(host.isGapScrollCaptureActive)
        XCTAssertTrue(panel.ignoresMouseEvents, "Click-through must resume immediately once scroll momentum ends")

        // 5. Top 0...8 pt Island vertical pull rim and desktop area below cards must stay excluded.
        let notchRimPoint = CGPoint(x: panel.frame.midX, y: panel.frame.maxY - 4)
        XCTAssertFalse(host.handleFallbackScrollWheel(swipeChanged, location: notchRimPoint))
        let belowCardsPoint = CGPoint(x: gapScreenPoint.x, y: panel.frame.minY - 40)
        XCTAssertFalse(host.handleFallbackScrollWheel(swipeChanged, location: belowCardsPoint))
        XCTAssertEqual(host.scrollOffset, 64, accuracy: 0.5)

        // 6. While pointer is inside Island hover zone (e.g. notchless detached capsule), vertical pull
        //    yields to Island while horizontal swipe still scrolls Weft.
        host.handlePointerSample(location: gapScreenPoint, insideIslandZone: true)
        let verticalPull = try makeScrollEvent(deltaX: 0, deltaY: -40, phase: .changed)
        XCTAssertFalse(host.handleFallbackScrollWheel(verticalPull, location: gapScreenPoint))
        XCTAssertEqual(host.scrollOffset, 64, accuracy: 0.5)
        let horizontalSwipe = try makeScrollEvent(deltaX: 28, deltaY: -4, phase: .changed)
        XCTAssertTrue(host.handleFallbackScrollWheel(horizontalSwipe, location: gapScreenPoint))
        host.pendulumPhysics.step(dt: 1.0 / 120.0)
        XCTAssertEqual(host.scrollOffset, 92, accuracy: 0.5)

        // 7. Moving pointer outside the card track immediately drops gap scroll capture.
        host.handlePointerSample(location: belowCardsPoint, insideIslandZone: false)
        XCTAssertFalse(host.isGapScrollCaptureActive)
        XCTAssertTrue(panel.ignoresMouseEvents)

        // 8. When all cards fit on screen (maximumScrollOffset == 0), gap scroll stays passive.
        host.updateAssets(Array(items.prefix(2)))
        XCTAssertEqual(host.maximumScrollOffset, 0, accuracy: 0.001)
        XCTAssertFalse(host.handleFallbackScrollWheel(horizontalSwipe, location: gapScreenPoint))
        XCTAssertTrue(panel.ignoresMouseEvents)

        // 9. Dismissing Weft removes both fallback scroll monitors cleanly (BKD-12).
        host.dismiss()
        XCTAssertNil(host.scrollMonitor)
        XCTAssertNil(host.localScrollMonitor)
        XCTAssertNil(host.gapScrollReleaseTimer)
        XCTAssertFalse(host.isGapScrollCaptureActive)
    }
}
