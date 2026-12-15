import AppKit
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveDesignSystem

final class FluidMotionContinuityTests: XCTestCase {

    // MARK: - MotionVelocityTracker (Raw HID Fixture Replay)

    func testVelocityTrackerEstimatesSmooth120HzFlick() {
        var tracker = MotionVelocityTracker()
        let stepDT: TimeInterval = 1.0 / 120.0
        // 10 frames at 6 pt/frame = 720 pt/s
        for i in 0..<10 {
            tracker.record(delta: 6.0, timestamp: Double(i) * stepDT)
        }
        let v = tracker.velocity(at: 9.0 * stepDT)
        XCTAssertEqual(v, 720.0, accuracy: 85.0)
    }

    func testVelocityTrackerRejectsLiftOffReverseJitterWithin20ms() {
        var tracker = MotionVelocityTracker()
        let stepDT: TimeInterval = 1.0 / 120.0
        for i in 0..<8 {
            tracker.record(delta: 7.0, timestamp: Double(i) * stepDT)
        }
        // Simulate noisy trackpad lift-off reverse micro-twitch 8 ms later.
        let liftOffTime = 7.0 * stepDT + 0.008
        tracker.record(delta: -0.6, timestamp: liftOffTime)
        let v = tracker.velocity(at: liftOffTime)
        XCTAssertGreaterThan(v, 450.0, "Lift-off micro-twitch must not erase or invert flick momentum")
    }

    func testVelocityTrackerDecaysToZeroAfterHesitantPause() {
        var tracker = MotionVelocityTracker()
        let stepDT: TimeInterval = 1.0 / 120.0
        for i in 0..<8 {
            tracker.record(delta: 8.0, timestamp: Double(i) * stepDT)
        }
        // User pauses fingers for 55 ms before lifting off (> 35 ms pause cutoff).
        let releaseTime = 7.0 * stepDT + 0.055
        let v = tracker.velocity(at: releaseTime)
        XCTAssertEqual(v, 0.0, accuracy: 0.001, "Hesitant pause must decay release velocity to zero")
    }

    func testProjectionAndNormalizedSpringVelocityClampCorrectly() {
        let projected = MotionVelocityTracker.project(distance: 18, velocity: 600, decelerationRate: 0.992)
        // 18 + (600 / 1000) * 0.992 / 0.008 = 18 + 74.4 = 92.4
        XCTAssertEqual(projected, 92.4, accuracy: 0.1)

        let normal = MotionVelocityTracker.normalizedSpringVelocity(
            velocityPtPerSec: 360,
            remainingDistancePt: 120
        )
        XCTAssertEqual(normal, 3.0, accuracy: 0.01)

        let clampedPos = MotionVelocityTracker.normalizedSpringVelocity(
            velocityPtPerSec: 10_000,
            remainingDistancePt: 10
        )
        XCTAssertEqual(clampedPos, 14.0, accuracy: 0.001)

        let clampedNeg = MotionVelocityTracker.normalizedSpringVelocity(
            velocityPtPerSec: -10_000,
            remainingDistancePt: 10
        )
        XCTAssertEqual(clampedNeg, -14.0, accuracy: 0.001)
    }

    // MARK: - IslandSwipeCompartmentRecognizer (Interactive Scrubbing + Projection)

    func testHorizontalSwipeEmitsInteractiveScrubbingAndProjectsFastShortFlick() {
        var recognizer = IslandSwipeCompartmentRecognizer()
        var t: TimeInterval = 1.0
        let dt: TimeInterval = 1.0 / 120.0

        // Begin gesture
        _ = recognizer.process(.init(
            isBeganOrMayBegin: true,
            isEndedOrCancelled: false,
            deltaX: -6,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false,
            timestamp: t
        ))
        t += dt

        // 4 fast frames totaling -24 pt (below 36 pt raw threshold, but ~720 pt/s velocity).
        var sawScrubbing = false
        for _ in 0..<3 {
            let action = recognizer.process(.init(
                isBeganOrMayBegin: false,
                isEndedOrCancelled: false,
                deltaX: -6,
                deltaY: 0,
                isDirectionInverted: true,
                isInsideHorizontalScrollable: false,
                timestamp: t
            ))
            if case .scrubbing(let offsetX, let progress) = action {
                sawScrubbing = true
                XCTAssertLessThan(offsetX, 0)
                XCTAssertLessThan(progress, 0)
            }
            t += dt
        }
        XCTAssertTrue(sawScrubbing, "Active horizontal swipe should emit live .scrubbing offsets")

        // Release immediately with momentum -> projected distance exceeds 48 pt -> commits switch!
        let releaseAction = recognizer.process(.init(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: true,
            deltaX: 0,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false,
            timestamp: t
        ))
        XCTAssertEqual(releaseAction, .switchCompartment(1))
        XCTAssertNotEqual(recognizer.lastReleaseVelocity, 0, "Committed flick should expose release velocity for C¹ injection")
    }

    func testHorizontalSwipeCancelsScrubWhenHesitantAndBelowThreshold() {
        var recognizer = IslandSwipeCompartmentRecognizer()
        var t: TimeInterval = 2.0

        _ = recognizer.process(.init(
            isBeganOrMayBegin: true,
            isEndedOrCancelled: false,
            deltaX: -12,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false,
            timestamp: t
        ))
        // Hesitate for 80 ms before lifting fingers at only 18 pt total.
        t += 0.080
        _ = recognizer.process(.init(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: false,
            deltaX: -6,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false,
            timestamp: t
        ))
        t += 0.060
        let releaseAction = recognizer.process(.init(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: true,
            deltaX: 0,
            deltaY: 0,
            isDirectionInverted: true,
            isInsideHorizontalScrollable: false,
            timestamp: t
        ))
        XCTAssertEqual(releaseAction, .cancelScrub)
    }

    // MARK: - WeftPendulumSolver (Auto-Sleeping 2D Damped Pendulum Physics)

    func testPendulumSolverOscillatesAndAutoSleepsAt60HzAnd120Hz() {
        let solver = WeftPendulumSolver.silkCard

        for hz in [60.0, 120.0] {
            var state = WeftPendulumState.rest
            solver.applyImpulse(to: &state, angularVelocityDelta: 90.0, verticalVelocityDelta: 20.0)
            XCTAssertFalse(solver.isAtRest(state))

            let dt = 1.0 / hz
            var steps = 0
            var sawPositive = false
            var sawNegative = false
            var maxAbsAngle = 0.0
            let maxSteps = Int(hz * 3.0)

            while steps < maxSteps {
                steps += 1
                let moving = solver.step(&state, dt: dt)
                maxAbsAngle = max(maxAbsAngle, abs(state.angleDegrees))
                if state.angleDegrees > 0.5 { sawPositive = true }
                if state.angleDegrees < -0.2 { sawNegative = true }
                if !moving { break }
            }

            XCTAssertTrue(sawPositive && sawNegative, "Underdamped silk pendulum at \(hz)Hz should oscillate cleanly")
            XCTAssertLessThanOrEqual(maxAbsAngle, solver.maxAngleDegrees + 0.001)
            XCTAssertTrue(solver.isAtRest(state), "Pendulum at \(hz)Hz must converge to exact rest and auto-sleep")
            XCTAssertEqual(state, .rest)
            XCTAssertLessThan(Double(steps) * dt, 2.2, "Pendulum must settle within 2.2s to guarantee 0% idle CPU")
        }
    }

    func testPendulumSolverRemainsStableUnderLargeFrameStall() {
        let solver = WeftPendulumSolver.silkCard
        var state = WeftPendulumState.rest
        solver.applyImpulse(to: &state, angularVelocityDelta: 150.0, verticalVelocityDelta: 40.0)
        // Simulate 5-second app sleep stall
        _ = solver.step(&state, dt: 5.0)
        XCTAssertTrue(state.angleDegrees.isFinite)
        XCTAssertTrue(state.angularVelocity.isFinite)
        XCTAssertTrue(state.offsetY.isFinite)
        XCTAssertLessThanOrEqual(abs(state.angleDegrees), solver.maxAngleDegrees + 0.001)
    }

    // MARK: - WeftFreeFallSolver (Rigid-Body Gravity Take-Down Physics)

    func testFreeFallSolverAcceleratesUnderGravityAndPreservesPendulumContinuity() {
        let solver = WeftFreeFallSolver.silkCard
        let livePendulum = WeftPendulumState(
            angleDegrees: 4.5,
            angularVelocity: 38.0,
            offsetY: 2.2,
            velocityY: 14.0
        )

        var state = solver.makeInitialState(
            from: livePendulum,
            plumbAngleDegrees: 1.5,
            seedSign: 1.0,
            dropDistance: 320.0,
            reduceMotion: false
        )

        // C¹ release continuity: angle & initial vertical offset match live pendulum + plumb
        XCTAssertEqual(state.angleDegrees, 6.0, accuracy: 0.001)
        XCTAssertEqual(state.offsetY, 2.2, accuracy: 0.001)
        XCTAssertGreaterThan(state.velocityY, 0)
        XCTAssertEqual(state.opacity, 1.0, accuracy: 0.001)

        let dt = 1.0 / 120.0
        var prevOffsetY = state.offsetY
        var prevVelocityY = state.velocityY
        var steps = 0
        while steps < 200 {
            steps += 1
            let stillFalling = solver.step(&state, dt: dt)
            XCTAssertGreaterThan(state.offsetY, prevOffsetY, "Card must fall monotonically downward under gravity")
            XCTAssertGreaterThan(state.velocityY, prevVelocityY, "Downward velocity must accelerate under gravity")
            prevOffsetY = state.offsetY
            prevVelocityY = state.velocityY
            if !stillFalling { break }
        }

        XCTAssertLessThan(steps, 120, "Free-fall must terminate cleanly within 1.0s")
        XCTAssertGreaterThan(state.offsetY, 220.0, "Card must drop visibly clear of the cord")
        XCTAssertLessThanOrEqual(state.opacity, 0.05, "Card must dissolve smoothly by completion")
        XCTAssertLessThan(state.scale, 1.0, "Card should gently recede in depth during fall")
    }

    func testFreeFallSolverTravelsFullScreenHeightBeforeDissolvingAtBottom() {
        let solver = WeftFreeFallSolver.silkCard
        for screenDrop in [940.0, 1420.0] {
            var state = solver.makeInitialState(
                from: .rest,
                plumbAngleDegrees: 0,
                seedSign: 1.0,
                dropDistance: screenDrop,
                reduceMotion: false
            )
            let dt = 1.0 / 120.0
            var opacityAtMidScreen = 0.0
            var capturedMidScreen = false
            var steps = 0
            while steps < 200 {
                steps += 1
                let active = solver.step(&state, dt: dt)
                if !capturedMidScreen && state.offsetY >= screenDrop * 0.55 {
                    opacityAtMidScreen = state.opacity
                    capturedMidScreen = true
                }
                if !active { break }
            }
            XCTAssertTrue(capturedMidScreen, "Card must traverse past mid-screen for \(screenDrop) pt drop")
            XCTAssertEqual(opacityAtMidScreen, 1.0, accuracy: 0.001, "Card must remain crisp and opaque past mid-screen")
            XCTAssertGreaterThanOrEqual(state.offsetY, screenDrop * 0.95, "Card must reach the bottom edge of the screen")
            XCTAssertLessThanOrEqual(state.opacity, 0.05, "Card must dissolve smoothly as it exits the bottom edge")
        }
    }

    func testFreeFallSolverDegradesToOpacityOnlyUnderReduceMotion() {
        let solver = WeftFreeFallSolver.silkCard
        var state = solver.makeInitialState(
            from: WeftPendulumState(angleDegrees: 5.0, angularVelocity: 40.0, offsetY: 3.0, velocityY: 10.0),
            plumbAngleDegrees: 2.0,
            seedSign: -1.0,
            dropDistance: 320.0,
            reduceMotion: true
        )
        XCTAssertTrue(state.isReduceMotion)
        var steps = 0
        while steps < 60 {
            steps += 1
            let active = solver.step(&state, dt: 1.0 / 120.0)
            XCTAssertEqual(state.offsetX, 0, accuracy: 0.0001)
            XCTAssertEqual(state.offsetY, 0, accuracy: 0.0001)
            XCTAssertEqual(state.angleDegrees, 0, accuracy: 0.0001)
            if !active { break }
        }
        XCTAssertLessThan(steps, 35, "Reduce Motion fade should complete swiftly")
        XCTAssertLessThanOrEqual(state.opacity, 0.01)
    }

    // MARK: - JadeMotion & JadeFloatingSurfaceMotion

    @MainActor
    func testJadeMotionReduceMotionAndRhythmContracts() {
        XCTAssertNil(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.selection, reduceMotion: false, rhythm: .reduced))
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.hover, reduceMotion: false, rhythm: .spring))
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.sheet, reduceMotion: false, rhythm: .snappy))
        XCTAssertNil(JadeMotion.resolveSpring(JadeMotion.Preset.spatial.springSpec, reduceMotion: true, initialVelocity: 5.0))
        XCTAssertNil(JadeMotion.resolveSpring(JadeMotion.Preset.spatial.springSpec, reduceMotion: false, initialVelocity: 5.0, rhythm: .reduced))
        XCTAssertNotNil(JadeMotion.resolveSpring(JadeMotion.Preset.spatial.springSpec, reduceMotion: false, initialVelocity: 5.0, rhythm: .spring))
    }

    @MainActor
    func testFloatingSurfaceMotionGenerationIncrementsOnInterruptAndSnapHidden() {
        let motion = JadeFloatingSurfaceMotion()
        XCTAssertEqual(motion.generation, 0)
        XCTAssertFalse(motion.isPresented)

        motion.dismiss(panel: nil, reduceMotion: true)
        XCTAssertEqual(motion.generation, 1)
        XCTAssertFalse(motion.isPresented)

        motion.snapHidden(panel: nil)
        XCTAssertEqual(motion.generation, 2)
        XCTAssertFalse(motion.isPresented)
    }

    // MARK: - MOTION_STANDARD V3.0 (Four-Tier Tokens, Single-Layer Rhythm & Tier 0 Fast-Paths)

    @MainActor
    func testMotionStandardV3FourTierTokensAndHeroPreservation() {
        // Tier 0: zero-latency instant token
        XCTAssertNil(JadeMotion.instant)

        // Tier 1 & Tier 2 durations and critically-damped bounce discipline
        XCTAssertEqual(JadeMotion.Preset.hover.milliseconds, 110)
        XCTAssertEqual(JadeMotion.Preset.interactive.milliseconds, 150)
        XCTAssertEqual(JadeMotion.Preset.selection.milliseconds, 160)
        XCTAssertEqual(JadeMotion.Preset.page.milliseconds, 170)
        XCTAssertEqual(JadeMotion.Preset.enter.milliseconds, 200)
        XCTAssertEqual(JadeMotion.Preset.sheet.milliseconds, 200)
        XCTAssertEqual(JadeMotion.Preset.exit.milliseconds, 135)
        XCTAssertEqual(JadeMotion.Preset.spatial.milliseconds, 240)

        // Exits are strictly faster than entrances; only tactile interactive preset has light bounce
        XCTAssertLessThan(JadeMotion.Preset.exit.milliseconds, JadeMotion.Preset.enter.milliseconds)
        XCTAssertEqual(JadeMotion.Preset.interactive.bounce, 0.08, accuracy: 0.0001)
        for preset in [
            JadeMotion.Preset.hover,
            .selection,
            .page,
            .enter,
            .sheet,
            .exit,
            .spatial
        ] {
            XCTAssertEqual(preset.bounce, 0.0, accuracy: 0.0001, "\(preset) must remain critically damped in V3.0")
        }

        // Tier 3 Hero preservation: Golden Weft & iPhone-like Window Portal curves remain 100% intact
        XCTAssertEqual(JadeMotion.Hero.weftRevealSpring.duration, 0.34, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.Hero.weftRevealSpring.bounce, 0.16, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.Hero.weftDismissSpring.duration, 0.17, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.Hero.weftDismissSpring.bounce, 0.0, accuracy: 0.0001)

        XCTAssertEqual(JadeMotion.Hero.portalOpenSpring.duration, 0.36, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.Hero.portalOpenSpring.bounce, 0.14, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.Hero.portalCloseSpring.duration, 0.25, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.Hero.portalCloseSpring.bounce, 0.0, accuracy: 0.0001)
    }

    func testIslandMotionSingleLayerPreferenceDecoupling() throws {
        // Explicit IslandMotionStyle overrides MotionRhythm without double multiplication
        let explicitSnappyOnSnappy = try XCTUnwrap(IslandMotion.effectiveFactors(rhythm: .snappy, style: .snappy))
        let explicitSnappyOnSpring = try XCTUnwrap(IslandMotion.effectiveFactors(rhythm: .spring, style: .snappy))
        XCTAssertEqual(explicitSnappyOnSnappy.duration, 0.76, accuracy: 0.0001)
        XCTAssertEqual(explicitSnappyOnSnappy.duration, explicitSnappyOnSpring.duration, accuracy: 0.0001)
        XCTAssertEqual(explicitSnappyOnSnappy.bounce, 0.55, accuracy: 0.0001)

        // `.followSystem` inherits global MotionRhythm once
        let followSnappy = try XCTUnwrap(IslandMotion.effectiveFactors(rhythm: .snappy, style: .followSystem))
        let followSpring = try XCTUnwrap(IslandMotion.effectiveFactors(rhythm: .spring, style: .followSystem))
        XCTAssertLessThan(followSnappy.duration, followSpring.duration)

        // Global `.reduced` always overrides IslandMotionStyle cleanly
        XCTAssertNil(IslandMotion.effectiveFactors(rhythm: .reduced, style: .fluidSpring))
        XCTAssertNil(IslandMotion.expand(isFullExpand: true, reduceMotion: false, rhythm: .reduced, style: .fluidSpring))
        XCTAssertNil(IslandMotion.compartmentSwitch(reduceMotion: false, rhythm: .reduced, style: .fluidSpring))
        XCTAssertNotNil(IslandMotion.compartmentSwitch(reduceMotion: false, rhythm: .spring, style: .fluidSpring))

        // Expand spring spec honors single-layer duration without double-multiplying snappy x snappy
        let expandOnSnappy = IslandMotion.expandSpringSpec(isFullExpand: true, rhythm: .snappy, style: .snappy)
        let expandOnSpring = IslandMotion.expandSpringSpec(isFullExpand: true, rhythm: .spring, style: .snappy)
        XCTAssertEqual(expandOnSnappy.duration, expandOnSpring.duration, accuracy: 0.0001)
        XCTAssertEqual(expandOnSnappy.duration, 0.32 * 0.76, accuracy: 0.001)
    }

    @MainActor
    func testWarmTooltipZeroDelayAndInstantFloatingSurfaceEntry() {
        XCTAssertEqual(JadeTooltipPresenter.warmDelayNanoseconds, 0)

        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 160, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.contentView?.wantsLayer = true
        defer { panel.orderOut(nil) }

        let motion = JadeFloatingSurfaceMotion()
        motion.present(
            on: panel,
            anchor: .topLeading,
            hiddenOffset: CGSize(width: 0, height: -4),
            animatedEntry: false,
            reduceMotion: false
        )
        XCTAssertEqual(motion.generation, 1)
        XCTAssertTrue(motion.isPresented)
        XCTAssertEqual(panel.contentView?.layer?.opacity ?? 0, 1.0, accuracy: 0.001)
        XCTAssertNil(panel.contentView?.layer?.animation(forKey: "jade.floating.transform"))
        XCTAssertNil(panel.contentView?.layer?.animation(forKey: "jade.floating.opacity"))

        motion.dismiss(panel: panel, reduceMotion: false)
        XCTAssertEqual(motion.generation, 2)
        XCTAssertFalse(motion.isPresented)
    }

    func testProgressiveHydrationPlanClampsStepsAndSlicesGroupedSections() {
        let plan = JadeProgressiveHydrationPlan(initialCount: 18, batchSize: 24)
        XCTAssertEqual(plan.clampedLimit(currentLimit: 0, totalCount: 0), 0)
        XCTAssertEqual(plan.clampedLimit(currentLimit: 0, totalCount: 12), 12)
        XCTAssertEqual(plan.clampedLimit(currentLimit: 0, totalCount: 200), 18)
        XCTAssertEqual(plan.nextLimit(after: 18, totalCount: 200), 42)
        XCTAssertEqual(plan.nextLimit(after: 190, totalCount: 200), 200)

        let sections: [(header: String, items: [Int])] = [
            ("today", Array(1...10)),
            ("yesterday", Array(11...25)),
            ("empty", []),
            ("older", Array(26...40))
        ]
        let sliceFirst = JadeProgressiveHydrationPlan.sliceSections(sections, limit: 18)
        XCTAssertEqual(sliceFirst.map(\.header), ["today", "yesterday"])
        XCTAssertEqual(sliceFirst[0].items.count, 10)
        XCTAssertEqual(sliceFirst[1].items, Array(11...18))

        let sliceAll = JadeProgressiveHydrationPlan.sliceSections(sections, limit: 100)
        XCTAssertEqual(sliceAll.map(\.header), ["today", "yesterday", "older"])
        XCTAssertEqual(sliceAll.flatMap(\.items), Array(1...40))
    }

    @MainActor
    func testWindowPortalFlightSurfaceFrameCorridorAndTransitionActivityCoordination() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let source = CGRect(x: 1180, y: 1380, width: 200, height: 34)
        let target = CGRect(x: 740, y: 360, width: 1080, height: 700)

        let surface = JadeWindowPortalGeometry.flightSurfaceFrame(
            sourceRect: source,
            targetFrame: target,
            screenFrame: screen,
            padding: 44
        )
        XCTAssertTrue(surface.contains(source), "Flight corridor must cover source rect")
        XCTAssertTrue(surface.contains(target), "Flight corridor must cover target window frame")
        XCTAssertTrue(screen.contains(surface), "Flight corridor must stay clamped inside screen bounds")
        XCTAssertEqual(surface, surface.integral, "Flight corridor must stay pixel-aligned")
        XCTAssertLessThan(
            surface.width * surface.height,
            screen.width * screen.height * 0.65,
            "Flight corridor must be significantly smaller than a full-screen 5K Retina IOSurface"
        )

        // Verify coordinator disables offscreen group-opacity FBO & marks transition activity during flight
        // while restoring opaque resting state on cancellation.
        guard !NSScreen.screens.isEmpty else { return }
        let coordinator = JadeWindowPortalCoordinator()
        let window = NSWindow(
            contentRect: target,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = true
        window.contentView = NSView(frame: CGRect(origin: .zero, size: target.size))
        defer {
            coordinator.cancelAllImmediately()
            window.orderOut(nil)
        }

        let launchSource = WindowLaunchSource(id: "test.portal.corridor", cornerRadius: 16) {
            source
        }
        coordinator.present(
            window: window,
            source: launchSource,
            activate: false,
            rhythm: .spring,
            reduceMotion: false
        )
        XCTAssertFalse(window.isOpaque, "Portal flight temporarily flips window non-opaque for GPU scale/fade")
        XCTAssertTrue(JadeTransitionActivity.shared.isTransitioning, "Portal flight must yield background prewarmers")
        XCTAssertEqual(
            window.contentView?.layer?.allowsGroupOpacity,
            false,
            "Portal stage must disable offscreen group-opacity FBO during animated flight"
        )

        coordinator.cancelAllImmediately()
        XCTAssertFalse(JadeTransitionActivity.shared.isTransitioning, "Cancel must immediately release transition activity")
        XCTAssertTrue(window.isOpaque, "Cancel must restore window opaque resting state for 120Hz scroll fast-path")
    }

    // MARK: - Grid-to-List Layout Morph (Zero-matchedGeometryEffect Reference Parity)

    @MainActor
    func testGridListMorphPreservesExactReferenceSpringAndStaggerConstants() {
        // Reference flight: .spring(response: 0.62, dampingFraction: 0.74) ≡ Spring(duration: 0.62, bounce: 0.26)
        XCTAssertEqual(JadeMotion.Hero.layoutMorphFlightSpring.duration, 0.62, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.Hero.layoutMorphFlightSpring.bounce, 0.26, accuracy: 0.0001)
        // Reference control: .spring(response: 0.40, dampingFraction: 0.80) ≡ Spring(duration: 0.40, bounce: 0.20)
        XCTAssertEqual(JadeMotion.Hero.layoutMorphControlSpring.duration, 0.40, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.Hero.layoutMorphControlSpring.bounce, 0.20, accuracy: 0.0001)
        // Reference press: .spring(response: 0.26, dampingFraction: 0.70) ≡ Spring(duration: 0.26, bounce: 0.30)
        XCTAssertEqual(JadeMotion.Hero.layoutMorphPressSpring.duration, 0.26, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.Hero.layoutMorphPressSpring.bounce, 0.30, accuracy: 0.0001)
        // Reference stagger: 55 ms under .spring, scaled under .snappy, 0 under .reduced
        XCTAssertEqual(JadeMotion.Hero.layoutMorphStaggerNanoseconds, 55_000_000)
        XCTAssertEqual(JadeGridListMorphWave.staggerNanoseconds(rhythm: .spring), 55_000_000)
        XCTAssertLessThan(JadeGridListMorphWave.staggerNanoseconds(rhythm: .snappy), 55_000_000)
        XCTAssertEqual(JadeGridListMorphWave.staggerNanoseconds(rhythm: .reduced), 0)
    }

    func testGridListMorphWaveOrderingSwingDirectionAndColumnMetrics() {
        let ids = (0..<16).map { _ in UUID() }

        // Grid → List: forward order on leading wave + trailing batch
        let toList = JadeGridListMorphWave.plan(orderedIDs: ids, toList: true, maxStaggeredItems: 12)
        XCTAssertEqual(toList.staggeredIDs, Array(ids.prefix(12)))
        XCTAssertEqual(toList.trailingBatchIDs, Array(ids.dropFirst(12)))

        // List → Grid: reversed order on leading wave so cards fold back bottom-to-top
        let toGrid = JadeGridListMorphWave.plan(orderedIDs: ids, toList: false, maxStaggeredItems: 12)
        XCTAssertEqual(toGrid.staggeredIDs, Array(ids.prefix(12).reversed()))
        XCTAssertEqual(toGrid.trailingBatchIDs, Array(ids.dropFirst(12)))

        // 2-column swing direction matches exact reference `index % 2 == 0 ? 1 : -1`
        XCTAssertEqual(JadeGridListMorphWave.swingDirection(for: 0, columns: 2), 1)
        XCTAssertEqual(JadeGridListMorphWave.swingDirection(for: 1, columns: 2), -1)
        XCTAssertEqual(JadeGridListMorphWave.swingDirection(for: 2, columns: 2), 1)
        XCTAssertEqual(JadeGridListMorphWave.swingDirection(for: 3, columns: 2), -1)

        // 3-column swing direction bends outer columns inward
        XCTAssertEqual(JadeGridListMorphWave.swingDirection(for: 0, columns: 3), 1)
        XCTAssertEqual(JadeGridListMorphWave.swingDirection(for: 2, columns: 3), -1)

        // Dual layout column metrics match expected fixed column widths
        let twoCol = JadeGridListMorphLayout.columnMetrics(for: 510, columns: .fixed(2), columnSpacing: 10)
        XCTAssertEqual(twoCol.count, 2)
        XCTAssertEqual(twoCol.itemWidth, 250, accuracy: 0.001)

        let threeCol = JadeGridListMorphLayout.columnMetrics(for: 620, columns: .fixed(3), columnSpacing: 10)
        XCTAssertEqual(threeCol.count, 3)
        XCTAssertEqual(threeCol.itemWidth, 200, accuracy: 0.001)
    }

    @MainActor
    func testGridListMorphCoordinatorReduceMotionInstantSnapAndMidFlightRetarget() {
        let ids = (0..<6).map { _ in UUID() }
        let coordinator = JadeGridListMorphCoordinator(initialIsList: false)
        XCTAssertFalse(coordinator.targetIsList)
        XCTAssertFalse(coordinator.isItemInListMode(ids[0]))

        // Reduce Motion snaps synchronously with zero morphing overhead
        coordinator.transition(to: true, orderedItemIDs: ids, reduceMotion: true, rhythm: .spring)
        XCTAssertTrue(coordinator.targetIsList)
        XCTAssertFalse(coordinator.isMorphing)
        XCTAssertTrue(coordinator.isItemInListMode(ids[0]))

        // Animated morph marks transition active and supports immediate retarget + snap cleanup
        coordinator.transition(to: false, orderedItemIDs: ids, reduceMotion: false, rhythm: .spring)
        XCTAssertFalse(coordinator.targetIsList)
        XCTAssertTrue(coordinator.isMorphing)
        XCTAssertTrue(JadeTransitionActivity.shared.isTransitioning)

        // Mid-flight reversal before wave finishes flips target cleanly
        coordinator.transition(to: true, orderedItemIDs: ids, reduceMotion: false, rhythm: .spring)
        XCTAssertTrue(coordinator.targetIsList)
        XCTAssertTrue(coordinator.isMorphing)

        coordinator.snap(to: false)
        XCTAssertFalse(coordinator.targetIsList)
        XCTAssertFalse(coordinator.isMorphing)
        XCTAssertFalse(coordinator.isItemInListMode(ids[0]))
        XCTAssertFalse(coordinator.isItemInFlight(ids[0]))
        JadeTransitionActivity.shared.clear()
    }

    func testGridListMorphSectionSplitPreservesOrderWindowLimitAndDeduplicatesSeamHeader() {
        // Default morph window limit is a common multiple of 2-column and 3-column grids
        // so the virtualized LazyVGrid tail aligns with zero ragged rows.
        XCTAssertEqual(JadeGridListMorphWave.defaultMorphWindowLimit, 24)
        XCTAssertEqual(JadeGridListMorphWave.defaultMorphWindowLimit % 2, 0)
        XCTAssertEqual(JadeGridListMorphWave.defaultMorphWindowLimit % 3, 0)

        // Small collection fits entirely in the morph head with an empty lazy tail.
        let small = JadeGridListMorphWave.splitSections(
            [
                (header: "today", items: Array(0..<6)),
                (header: "yesterday", items: Array(6..<10))
            ],
            headLimit: 24
        )
        XCTAssertEqual(small.headSections.count, 2)
        XCTAssertEqual(small.headSections.flatMap(\.items), Array(0..<10))
        XCTAssertTrue(small.tailSections.isEmpty)

        // Large collection splits across a section boundary without repeating the section header in the tail.
        let split = JadeGridListMorphWave.splitSections(
            [
                (header: "pinned", items: Array(0..<5)),
                (header: "today", items: Array(5..<35)),
                (header: "earlier", items: Array(35..<45))
            ],
            headLimit: 24
        )

        XCTAssertEqual(split.headSections.map(\.id), ["pinned", "today"])
        XCTAssertEqual(split.headSections[0].items, Array(0..<5))
        XCTAssertEqual(split.headSections[1].items, Array(5..<24))

        XCTAssertEqual(split.tailSections.map(\.id), ["today", "earlier"])
        XCTAssertFalse(split.tailSections[0].showsHeader, "Section continuing from morph head must not duplicate its header in the tail")
        XCTAssertEqual(split.tailSections[0].items, Array(24..<35))
        XCTAssertTrue(split.tailSections[1].showsHeader, "Brand new tail section must render its header")
        XCTAssertEqual(split.tailSections[1].items, Array(35..<45))

        // Concatenated items across head + tail preserve 100% of original order.
        let reconstructed = split.headSections.flatMap(\.items) + split.tailSections.flatMap(\.items)
        XCTAssertEqual(reconstructed, Array(0..<45))
    }
}
