import AppKit
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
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
        XCTAssertEqual(expandOnSnappy.duration, 0.26 * 0.76, accuracy: 0.001)
        XCTAssertEqual(expandOnSnappy.bounce, 0.08 * 0.55, accuracy: 0.001)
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

    func testGridListMorphComputeItemRectPairsAndFlipArcEffectEndpoints() {
        // Multi-section 2-column layout (Clipboard-style) produces exact paired Grid/List slots.
        let pairs = JadeGridListMorphLayout.computeItemRectPairs(
            availableWidth: 510,
            sectionItemCounts: [2, 2],
            firstSectionHeaderHeight: 20,
            subsequentSectionHeaderHeight: 26,
            columns: .fixed(2),
            gridColumnSpacing: 10,
            gridRowSpacing: 10,
            listRowSpacing: 6,
            gridItemHeight: 170,
            listItemHeight: 82
        )
        XCTAssertEqual(pairs.count, 4)
        // Grid rects: 2 columns of width (510 - 10) / 2 = 250
        XCTAssertEqual(pairs[0].gridRect, CGRect(x: 0, y: 0, width: 250, height: 170))
        XCTAssertEqual(pairs[1].gridRect, CGRect(x: 260, y: 0, width: 250, height: 170))
        XCTAssertEqual(pairs[2].gridRect, CGRect(x: 0, y: 180, width: 250, height: 170))
        XCTAssertEqual(pairs[3].gridRect, CGRect(x: 260, y: 180, width: 250, height: 170))
        // List rects include header heights + 6 pt spacing between entries
        // Header 0: [0, 20], Item 0: [26, 108], Item 1: [114, 196], Header 1: [202, 228], Item 2: [234, 316]
        XCTAssertEqual(pairs[0].listRect, CGRect(x: 0, y: 26, width: 510, height: 82))
        XCTAssertEqual(pairs[1].listRect, CGRect(x: 0, y: 114, width: 510, height: 82))
        XCTAssertEqual(pairs[2].listRect, CGRect(x: 0, y: 234, width: 510, height: 82))

        // Invalid width or empty sections fail safely to an empty array.
        XCTAssertTrue(
            JadeGridListMorphLayout.computeItemRectPairs(
                availableWidth: 0,
                sectionItemCounts: [4],
                columns: .fixed(2),
                gridItemHeight: 170,
                listItemHeight: 82
            ).isEmpty
        )

        // Zero-reflow FLIP + arc GeometryEffect returns exact identity at settled endpoints.
        let pair = pairs[0]
        let settledList = JadeGridListMorphFlipArcModifier(
            progress: 1,
            layoutIsList: true,
            gridRect: pair.gridRect,
            listRect: pair.listRect,
            containerWidth: pair.containerWidth,
            side: 16,
            lift: -7,
            tilt: 2.8,
            swell: 0.035
        ).effectValue(size: pair.listRect.size)
        XCTAssertEqual(settledList, ProjectionTransform(.identity))

        let settledGrid = JadeGridListMorphFlipArcModifier(
            progress: 0,
            layoutIsList: false,
            gridRect: pair.gridRect,
            listRect: pair.listRect,
            containerWidth: pair.containerWidth,
            side: 16,
            lift: -7,
            tilt: 2.8,
            swell: 0.035
        ).effectValue(size: pair.gridRect.size)
        XCTAssertEqual(settledGrid, ProjectionTransform(.identity))

        // Mid-flight (progress = 0.5) yields a non-identity finite affine transform with arc + scale.
        let midFlight = JadeGridListMorphFlipArcModifier(
            progress: 0.5,
            layoutIsList: true,
            gridRect: pair.gridRect,
            listRect: pair.listRect,
            containerWidth: pair.containerWidth,
            side: 16,
            lift: -7,
            tilt: 2.8,
            swell: 0.035
        ).effectValue(size: pair.listRect.size)
        XCTAssertNotEqual(midFlight, ProjectionTransform(.identity))
        XCTAssertTrue(midFlight.isAffine)

        // Start of Grid -> List flight (progress = 0, layoutIsList = true) keeps the scaled card
        // horizontally clamped within [0, containerWidth] so edge columns never clip off-canvas.
        let startTransform = JadeGridListMorphFlipArcModifier(
            progress: 0,
            layoutIsList: true,
            gridRect: pair.gridRect,
            listRect: pair.listRect,
            containerWidth: pair.containerWidth,
            side: 0,
            lift: 0,
            tilt: 0,
            swell: 0
        ).effectValue(size: pair.listRect.size)
        let affine = CGAffineTransform(
            a: startTransform.m11,
            b: startTransform.m12,
            c: startTransform.m21,
            d: startTransform.m22,
            tx: startTransform.m31,
            ty: startTransform.m32
        )
        let localBounds = CGRect(origin: .zero, size: pair.listRect.size)
        let renderedBounds = localBounds.applying(affine)
        XCTAssertGreaterThanOrEqual(renderedBounds.minX, -0.5)
        XCTAssertLessThanOrEqual(renderedBounds.maxX, pair.containerWidth + 0.5)
    }

    // MARK: - Weave Island Zero-Reflow Choreography & Pre-Warmed Panel Geometry (MOTION_STANDARD V3.1)

    func testIslandMotionContentChoreographyAndReduceMotionParity() {
        XCTAssertNotNil(
            IslandMotion.contentChoreography(isOpening: true, reduceMotion: true),
            "Reduce Motion uses a short linear crossfade for Island content choreography"
        )
        XCTAssertNil(
            IslandMotion.contentChoreography(isOpening: false, reduceMotion: false, rhythm: .reduced, style: .fluidSpring),
            "Global .reduced rhythm must override IslandMotionStyle in contentChoreography"
        )
        XCTAssertNotNil(
            IslandMotion.contentChoreography(isOpening: true, reduceMotion: false, rhythm: .spring, style: .fluidSpring)
        )
        XCTAssertNotNil(
            IslandMotion.contentChoreography(isOpening: false, reduceMotion: false, rhythm: .snappy, style: .snappy)
        )
    }

    func testIslandZeroReflowClipShapeAnimatableDataAndTopExtendBounds() {
        var clip = IslandAnimatedRoundedClipShape(
            midX: 370,
            minY: 0,
            width: 220,
            height: 36,
            cornerRadius: 16,
            topExtend: 16
        )
        let target = IslandAnimatedRoundedClipShape(
            midX: 370,
            minY: 6,
            width: 636,
            height: 312,
            cornerRadius: 24,
            topExtend: 24
        )
        clip.animatableData = target.animatableData
        XCTAssertEqual(clip.midX, 370, accuracy: 0.001)
        XCTAssertEqual(clip.minY, 6, accuracy: 0.001)
        XCTAssertEqual(clip.width, 636, accuracy: 0.001)
        XCTAssertEqual(clip.height, 312, accuracy: 0.001)
        XCTAssertEqual(clip.cornerRadius, 24, accuracy: 0.001)
        XCTAssertEqual(clip.topExtend, 24, accuracy: 0.001)

        let pathBounds = clip.path(in: CGRect(x: 0, y: 0, width: 740, height: 480)).boundingRect
        XCTAssertEqual(pathBounds.minX, 370 - 318, accuracy: 0.5)
        XCTAssertEqual(pathBounds.minY, 6 - 24, accuracy: 0.5)
        XCTAssertEqual(pathBounds.width, 636, accuracy: 0.5)
        XCTAssertEqual(pathBounds.height, 312 + 24, accuracy: 0.5)
    }

    // MARK: - Window Portal Prepark, Parked Close Landing & Quiet Cooldown (MOTION_STANDARD V3.1 §7.2)

    @MainActor
    func testTransitionActivityQuietCooldownAndPortalPreparkStyleRestoration() async {
        JadeTransitionActivity.shared.clear()
        XCTAssertTrue(JadeTransitionActivity.shared.hasBeenQuiet(for: 0.5))

        JadeTransitionActivity.shared.markTransition(duration: 0.04)
        XCTAssertTrue(JadeTransitionActivity.shared.isTransitioning)
        XCTAssertFalse(JadeTransitionActivity.shared.hasBeenQuiet(for: 0.05))

        try? await Task.sleep(for: .milliseconds(110))
        XCTAssertFalse(JadeTransitionActivity.shared.isTransitioning)
        XCTAssertTrue(JadeTransitionActivity.shared.hasBeenQuiet(for: 0.04))
        JadeTransitionActivity.shared.clear()

        guard !NSScreen.screens.isEmpty else { return }
        let screen = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let coordinator = JadeWindowPortalCoordinator()
        let window = NSWindow(
            contentRect: CGRect(x: screen.midX - 220, y: screen.midY - 150, width: 440, height: 300),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = true
        window.hasShadow = true
        let stageController = JadePortalHostingContainerController(rootView: Text("PortalPrepark"))
        window.contentViewController = stageController
        defer {
            coordinator.cancelAllImmediately()
            window.orderOut(nil)
            window.contentViewController = nil
        }

        // Preparking a hidden window switches it into portal-ready non-opaque state while preserving
        // its resting opaque/shadow style for subsequent restoration.
        coordinator.preparkHiddenWindow(window)
        XCTAssertFalse(window.isOpaque)
        XCTAssertFalse(window.hasShadow)
        XCTAssertEqual(stageController.portalAnimStageView.layer?.opacity ?? 1, 0.0, accuracy: 0.001)

        // Opening under Reduce Motion unparks and restores full resting opacity + shadow synchronously.
        let source = WindowLaunchSource(id: "test.prepark", cornerRadius: 16) {
            CGRect(x: screen.midX - 50, y: screen.maxY - 80, width: 100, height: 36)
        }
        coordinator.present(
            window: window,
            source: source,
            activate: false,
            rhythm: .spring,
            reduceMotion: true
        )
        XCTAssertTrue(window.isOpaque)
        XCTAssertTrue(window.hasShadow)
        XCTAssertEqual(stageController.portalAnimStageView.layer?.opacity ?? 0, 1.0, accuracy: 0.001)
    }

    // MARK: - Theme Wavefront Transition Activity & Pure sRGB Token Parity (MOTION_STANDARD V3.1 §7.3)

    @MainActor
    func testThemeWavefrontMarksTransitionActivityAndResolvedPaletteColorsMatchSRGB() {
        for token in JadePalette.AdaptiveToken.allCases {
            for isDark in [false, true] {
                for highContrast in [false, true] {
                    let srgb = JadePalette.resolvedSRGB(for: token, isDark: isDark, highContrast: highContrast)
                    let color = JadePalette.resolvedColor(token, isDark: isDark, highContrast: highContrast)
                    let converted = NSColor(color).usingColorSpace(.sRGB)
                    XCTAssertNotNil(converted)
                    XCTAssertEqual(converted?.redComponent ?? -1, srgb.red, accuracy: 0.004)
                    XCTAssertEqual(converted?.greenComponent ?? -1, srgb.green, accuracy: 0.004)
                    XCTAssertEqual(converted?.blueComponent ?? -1, srgb.blue, accuracy: 0.004)
                }
            }
        }

        let coordinator = JadeWindowThemeTransitionCoordinator()
        let window = NSWindow(
            contentRect: CGRect(x: 100, y: 100, width: 480, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 480, height: 320))
        defer {
            coordinator.cancelAllImmediately()
            window.orderOut(nil)
            JadeTransitionActivity.shared.clear()
        }

        JadeTransitionActivity.shared.clear()
        let token = coordinator.prepareTransition(
            windows: [window],
            primaryWindow: window,
            screenOrigin: CGPoint(x: 420, y: 380),
            accentMaterial: .imperialEmerald,
            rhythm: .spring,
            reduceMotion: false,
            previousIsDark: false
        )
        XCTAssertNotNil(token)
        XCTAssertTrue(
            JadeTransitionActivity.shared.isTransitioning,
            "Preparing a theme wavefront must mark JadeTransitionActivity so background prewarmers yield immediately"
        )
        coordinator.commitTransition(token)
        XCTAssertTrue(JadeTransitionActivity.shared.isTransitioning)
    }

    // MARK: - Batch 1: JadeAcousticService, CaptureArrival Curve & Edge Rubber-Band

    func testJadeAcousticSynthesizerProducesValidPCMHeadersAndRespectsAccessibilityGates() {
        for cue in JadeAcousticCue.allCases {
            XCTAssertLessThanOrEqual(cue.durationSeconds, 0.120, "\(cue) must stay <= 120 ms per MOTION_STANDARD §8.4")
            let wav = JadeAcousticSynthesizer.synthesizeWAVData(for: cue)
            let expectedFrames = max(1, Int((cue.durationSeconds * Double(JadeAcousticSynthesizer.sampleRate)).rounded()))
            XCTAssertEqual(wav.count, 44 + expectedFrames * 2, "\(cue) WAV byte length must match 48kHz 16-bit mono")
            XCTAssertEqual(String(data: wav.subdata(in: 0..<4), encoding: .ascii), "RIFF")
            XCTAssertEqual(String(data: wav.subdata(in: 8..<12), encoding: .ascii), "WAVE")
            XCTAssertEqual(String(data: wav.subdata(in: 12..<16), encoding: .ascii), "fmt ")
            XCTAssertEqual(String(data: wav.subdata(in: 36..<40), encoding: .ascii), "data")

            // Verify non-silent waveform energy
            var maxAbsSample: Int32 = 0
            for offset in stride(from: 44, to: wav.count, by: 2) {
                let lo = UInt16(wav[offset])
                let hi = UInt16(wav[offset + 1]) << 8
                let sample = Int16(bitPattern: lo | hi)
                maxAbsSample = max(maxAbsSample, abs(Int32(sample)))
            }
            XCTAssertGreaterThan(maxAbsSample, 500, "\(cue) PCM waveform must contain audible energy")
        }

        // Preference, automation, and Reduce Motion gating
        for cue in JadeAcousticCue.allCases {
            XCTAssertFalse(JadeAcousticService.shouldPlay(cue, enabled: false, reduceMotion: false, automated: false))
            XCTAssertFalse(JadeAcousticService.shouldPlay(cue, enabled: true, reduceMotion: false, automated: true))
            XCTAssertTrue(JadeAcousticService.shouldPlay(cue, enabled: true, reduceMotion: false, automated: false))
        }
        XCTAssertFalse(JadeAcousticService.shouldPlay(.islandBloom, enabled: true, reduceMotion: true, automated: false))
        XCTAssertFalse(JadeAcousticService.shouldPlay(.liquidSwallow, enabled: true, reduceMotion: true, automated: false))
        XCTAssertTrue(JadeAcousticService.shouldPlay(.jadeSettle, enabled: true, reduceMotion: true, automated: false))
        XCTAssertTrue(JadeAcousticService.shouldPlay(.flowChime, enabled: true, reduceMotion: true, automated: false))
        XCTAssertTrue(JadeAcousticService.shouldPlay(.softFault, enabled: true, reduceMotion: true, automated: false))
    }

    func testReturnFlightCaptureArrivalDistanceAdaptiveCurveAndAspectPlaque() {
        let islandTop = CGPoint(x: 720, y: 880)
        let nearStart = CGPoint(x: 680, y: 760)
        let farStart = CGPoint(x: 80, y: 80)

        let nearSpec = ReturnFlightSpec.captureArrival(start: nearStart, end: islandTop)
        let farSpec = ReturnFlightSpec.captureArrival(start: farStart, end: islandTop)

        XCTAssertGreaterThanOrEqual(nearSpec.flightDuration, ReturnFlightSpec.minCaptureArrivalDuration)
        XCTAssertLessThanOrEqual(farSpec.flightDuration, ReturnFlightSpec.maxCaptureArrivalDuration)
        XCTAssertLessThanOrEqual(farSpec.flightDuration, ReturnFlightSpec.maxAllowedDuration)
        XCTAssertLessThan(nearSpec.flightDuration, farSpec.flightDuration)

        let p0 = farSpec.point(at: 0)
        let p1 = farSpec.point(at: 1)
        XCTAssertEqual(p0.x, farStart.x, accuracy: 0.01)
        XCTAssertEqual(p0.y, farStart.y, accuracy: 0.01)
        XCTAssertEqual(p1.x, islandTop.x, accuracy: 0.01)
        XCTAssertEqual(p1.y, islandTop.y, accuracy: 0.01)
        XCTAssertGreaterThan(farSpec.control.y, (farStart.y + islandTop.y) * 0.5)

        // Aspect-preserving plaque shrinks from 64 pt max side to 18 pt min side
        let wideStart = farSpec.capturePlaqueSize(aspectRatio: 16.0 / 9.0, at: 0)
        let wideEnd = farSpec.capturePlaqueSize(aspectRatio: 16.0 / 9.0, at: 1)
        XCTAssertEqual(wideStart.width, ReturnFlightSpec.maxCapturePlaqueSide, accuracy: 0.01)
        XCTAssertEqual(wideStart.width / wideStart.height, 16.0 / 9.0, accuracy: 0.02)
        XCTAssertEqual(wideEnd.width, ReturnFlightSpec.minCapturePlaqueSide, accuracy: 0.01)

        let tallStart = farSpec.capturePlaqueSize(aspectRatio: 9.0 / 16.0, at: 0)
        XCTAssertEqual(tallStart.height, ReturnFlightSpec.maxCapturePlaqueSide, accuracy: 0.01)
        XCTAssertEqual(tallStart.width / tallStart.height, 9.0 / 16.0, accuracy: 0.02)
    }

    func testIslandSwipeCompartmentRecognizerEdgeBoundaryRubberBand() {
        var recognizer = IslandSwipeCompartmentRecognizer()
        var lastScrub: CGFloat = 0

        // At leftmost compartment (`canStepPrevious: false`), swiping right (positive deltaX -> delta -1)
        // must clamp tightly within `edgeBoundaryMaxScrubOffset` (12 pt) and never switch.
        for i in 0..<8 {
            let outcome = recognizer.process(.init(
                isBeganOrMayBegin: i == 0,
                deltaX: 25,
                deltaY: 0,
                canStepPrevious: false,
                canStepNext: true,
                timestamp: Double(i) * (1.0 / 120.0)
            ))
            if case .scrubbing(offsetX: let offset, progress: _) = outcome {
                lastScrub = offset
                XCTAssertLessThanOrEqual(abs(offset), IslandSwipeCompartmentRecognizer.edgeBoundaryMaxScrubOffset + 0.001)
            } else {
                XCTFail("Edge rub must stay in .scrubbing, got \(outcome)")
            }
        }
        XCTAssertGreaterThan(lastScrub, 4.0)

        let ended = recognizer.process(.init(
            isEndedOrCancelled: true,
            deltaX: 0,
            deltaY: 0,
            canStepPrevious: false,
            canStepNext: true,
            timestamp: 8.0 / 120.0
        ))
        XCTAssertEqual(ended, .cancelScrub, "Blocked edge swipe must bounce back instead of switching")

        // Swiping toward an available compartment (`canStepNext: true`, negative deltaX -> delta +1) still switches cleanly.
        var switchedDelta: Int?
        for i in 0..<6 {
            let outcome = recognizer.process(.init(
                isBeganOrMayBegin: i == 0,
                deltaX: -18,
                deltaY: 0,
                canStepPrevious: false,
                canStepNext: true,
                timestamp: 1.0 + Double(i) * (1.0 / 120.0)
            ))
            if case .switchCompartment(let delta) = outcome {
                switchedDelta = delta
            }
        }
        let committed = recognizer.process(.init(
            isEndedOrCancelled: true,
            deltaX: 0,
            deltaY: 0,
            canStepPrevious: false,
            canStepNext: true,
            timestamp: 1.0 + 6.0 / 120.0
        ))
        if case .switchCompartment(let delta) = committed {
            switchedDelta = delta
        }
        XCTAssertEqual(switchedDelta, 1)
    }

    // MARK: - Batch 2: Dual-Mode Drag Physics & Offscreen Jade Plaque Renderer

    func testJadeDragPhysicsSpecSourceLiftDropMagnetAndPlaqueGeometry() {
        // Mode A source lift transforms honor Reduce Motion (opacity-only, scale locked to 1.0)
        let resting = JadeDragPhysicsSpec.resolveSourceLift(isDragging: false, reduceMotion: false)
        XCTAssertEqual(resting.opacity, 1.0, accuracy: 0.001)
        XCTAssertEqual(resting.scale, 1.0, accuracy: 0.001)

        let lifted = JadeDragPhysicsSpec.resolveSourceLift(isDragging: true, reduceMotion: false)
        XCTAssertEqual(lifted.opacity, JadeDragPhysicsSpec.sourceGhostOpacity, accuracy: 0.001)
        XCTAssertEqual(lifted.scale, JadeDragPhysicsSpec.sourceGhostScale, accuracy: 0.001)

        let liftedReduced = JadeDragPhysicsSpec.resolveSourceLift(isDragging: true, reduceMotion: true)
        XCTAssertEqual(liftedReduced.opacity, JadeDragPhysicsSpec.reduceMotionSourceGhostOpacity, accuracy: 0.001)
        XCTAssertEqual(liftedReduced.scale, 1.0, accuracy: 0.001)

        // Mode B drop magnet aura locks scale to 1.0 under Reduce Motion while keeping highlight glow
        let untargeted = JadeDragPhysicsSpec.resolveDropMagnet(isTargeted: false, reduceMotion: false)
        XCTAssertEqual(untargeted.scale, 1.0, accuracy: 0.001)
        XCTAssertEqual(untargeted.glowOpacity, 0.0, accuracy: 0.001)

        let targeted = JadeDragPhysicsSpec.resolveDropMagnet(isTargeted: true, reduceMotion: false)
        XCTAssertEqual(targeted.scale, JadeDragPhysicsSpec.dropMagnetScale, accuracy: 0.001)
        XCTAssertEqual(targeted.glowOpacity, JadeDragPhysicsSpec.dropAuraGlowOpacity, accuracy: 0.001)

        let targetedReduced = JadeDragPhysicsSpec.resolveDropMagnet(isTargeted: true, reduceMotion: true)
        XCTAssertEqual(targetedReduced.scale, 1.0, accuracy: 0.001)
        XCTAssertEqual(targetedReduced.glowOpacity, JadeDragPhysicsSpec.dropAuraGlowOpacity, accuracy: 0.001)

        // Plaque sizing: text plaque vs aspect-preserving image plaque + multi-item stack margin
        let singleText = JadeDragPhysicsSpec.plaqueSize(hasThumbnail: false, aspectRatio: nil, itemCount: 1)
        let multiText = JadeDragPhysicsSpec.plaqueSize(hasThumbnail: false, aspectRatio: nil, itemCount: 4)
        XCTAssertEqual(singleText, JadeDragPhysicsSpec.plaqueTextSize)
        XCTAssertEqual(multiText.width, singleText.width + JadeDragPhysicsSpec.plaqueStackOffset, accuracy: 0.01)
        XCTAssertEqual(multiText.height, singleText.height + JadeDragPhysicsSpec.plaqueStackOffset, accuracy: 0.01)

        let wideThumb = JadeDragPhysicsSpec.plaqueSize(hasThumbnail: true, aspectRatio: 16.0 / 9.0, itemCount: 1)
        XCTAssertGreaterThan(wideThumb.width, wideThumb.height)
        XCTAssertGreaterThanOrEqual(wideThumb.height, JadeDragPhysicsSpec.plaqueMinImageHeight)
        XCTAssertLessThanOrEqual(wideThumb.width, JadeDragPhysicsSpec.plaqueMaxImageWidth)

        let tallThumb = JadeDragPhysicsSpec.plaqueSize(hasThumbnail: true, aspectRatio: 0.65, itemCount: 1)
        XCTAssertLessThan(tallThumb.width, tallThumb.height)

        // Pointer-centered dragging frame
        let frame = JadeDragPhysicsSpec.draggingFrame(around: NSPoint(x: 200, y: 120), plaqueSize: singleText)
        XCTAssertEqual(frame.midX, 200, accuracy: 1.0)
        XCTAssertEqual(frame.midY, 120, accuracy: 1.0)
        XCTAssertEqual(frame.size, singleText)
    }

    func testJadeDragPlaqueRendererProducesRetinaBitmapsAcrossPalettes() {
        let sampleThumb = NSImage(size: NSSize(width: 160, height: 100))
        sampleThumb.lockFocus()
        NSColor(srgbRed: 0.16, green: 0.58, blue: 0.44, alpha: 1.0).setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 160, height: 100)).fill()
        sampleThumb.unlockFocus()

        let specs: [JadeDragPlaqueSpec] = [
            JadeDragPlaqueSpec(title: "Celadon Light.txt", thumbnail: nil, itemCount: 1, palette: .celadon, isDark: false),
            JadeDragPlaqueSpec(title: "Celadon Dark Stack", thumbnail: nil, itemCount: 7, palette: .celadon, isDark: true),
            JadeDragPlaqueSpec(title: "Obsidian Preview.png", thumbnail: sampleThumb, itemCount: 1, palette: .obsidianGold, isDark: true),
            JadeDragPlaqueSpec(title: "Multi Weft Bundle", thumbnail: sampleThumb, itemCount: 12, palette: .obsidianGold, isDark: true),
        ]

        for spec in specs {
            let rendered = JadeDragPlaqueRenderer.render(spec, scale: 2.0)
            XCTAssertGreaterThan(rendered.size.width, 0)
            XCTAssertGreaterThan(rendered.size.height, 0)
            XCTAssertEqual(rendered.image.size, rendered.size)
            let bitmap = rendered.image.representations.compactMap { $0 as? NSBitmapImageRep }.first
            XCTAssertNotNil(bitmap, "Renderer must emit a concrete 2x Retina NSBitmapImageRep")
            XCTAssertEqual(bitmap?.pixelsWide, Int((rendered.size.width * 2.0).rounded(.up)))
            XCTAssertEqual(bitmap?.pixelsHigh, Int((rendered.size.height * 2.0).rounded(.up)))
        }
    }

    // MARK: - Site-Wide Card Cascade & Zero-Reflow Filter FLIP Choreography

    func testJadeCardChoreographyRowGroupedCascadeDelayAndClosedFormSpringDecay() {
        // 1. Row-grouped stagger: same-row items advance by 10 ms, next-row items advance by 22 ms,
        //    capped strictly at `maxCascadeDelaySeconds` (108 ms), and tail items (>= maxItems) return 0.
        XCTAssertEqual(JadeCardChoreography.cascadeDelay(index: 0, columns: 3, rhythm: .spring, maxItems: 12), 0.0, accuracy: 0.0001)
        XCTAssertEqual(JadeCardChoreography.cascadeDelay(index: 1, columns: 3, rhythm: .spring, maxItems: 12), 0.010, accuracy: 0.0001)
        XCTAssertEqual(JadeCardChoreography.cascadeDelay(index: 2, columns: 3, rhythm: .spring, maxItems: 12), 0.020, accuracy: 0.0001)
        XCTAssertEqual(JadeCardChoreography.cascadeDelay(index: 3, columns: 3, rhythm: .spring, maxItems: 12), 0.022, accuracy: 0.0001)
        XCTAssertLessThanOrEqual(
            JadeCardChoreography.cascadeDelay(index: 11, columns: 1, rhythm: .spring, maxItems: 12),
            JadeCardChoreography.maxCascadeDelaySeconds + 0.0001
        )
        XCTAssertEqual(JadeCardChoreography.cascadeDelay(index: 12, columns: 3, rhythm: .spring, maxItems: 12), 0.0, accuracy: 0.0001)
        XCTAssertEqual(JadeCardChoreography.cascadeDelay(index: 4, columns: 3, rhythm: .reduced, maxItems: 12), 0.0, accuracy: 0.0001)
        XCTAssertLessThan(
            JadeCardChoreography.cascadeDelay(index: 4, columns: 3, rhythm: .snappy, maxItems: 12),
            JadeCardChoreography.cascadeDelay(index: 4, columns: 3, rhythm: .spring, maxItems: 12)
        )

        // 2. Closed-form critically damped spring decay for rapid mid-typing FLIP retargeting.
        XCTAssertEqual(JadeCardChoreography.remainingFlipFraction(elapsed: 0, duration: 0.22), 1.0, accuracy: 0.0001)
        let mid70ms = JadeCardChoreography.remainingFlipFraction(elapsed: 0.070, duration: 0.22)
        let mid140ms = JadeCardChoreography.remainingFlipFraction(elapsed: 0.140, duration: 0.22)
        XCTAssertGreaterThan(mid70ms, 0.25)
        XCTAssertLessThan(mid70ms, 0.55)
        XCTAssertGreaterThan(mid140ms, 0.04)
        XCTAssertLessThan(mid140ms, mid70ms)
        XCTAssertEqual(JadeCardChoreography.remainingFlipFraction(elapsed: 0.32, duration: 0.22), 0.0, accuracy: 0.0001)

        // 3. Nonisolated GeometryEffect returns exact identity at rest and center-anchored transform in flight.
        let restEffect = JadeCardChoreographyEffect(offsetX: 0, offsetY: 0, scale: 1.0)
        XCTAssertEqual(restEffect.effectValue(size: CGSize(width: 200, height: 180)), ProjectionTransform(.identity))

        let flightEffect = JadeCardChoreographyEffect(offsetX: 24, offsetY: -12, scale: 0.95)
        let p = flightEffect.effectValue(size: CGSize(width: 200, height: 100))
        let m = CGAffineTransform(a: p.m11, b: p.m12, c: p.m21, d: p.m22, tx: p.m31, ty: p.m32)
        // Center (100, 50) under uniform scale around center + translation (24, -12) maps to (124, 38).
        let mappedCenter = CGPoint(x: 100, y: 50).applying(m)
        XCTAssertEqual(mappedCenter.x, 124, accuracy: 0.01)
        XCTAssertEqual(mappedCenter.y, 38, accuracy: 0.01)
    }

    @MainActor
    func testJadeCardChoreographyCoordinatorFilterFlipRapidTypingInterruptAndReset() {
        let coordinator = JadeCardChoreographyCoordinator<UUID>()
        coordinator.allowsHeadlessExecution = true

        let idA = UUID()
        let idB = UUID()
        let idC = UUID()
        let idD = UUID()

        let cell0 = CGRect(x: 0, y: 0, width: 180, height: 160)
        let cell1 = CGRect(x: 190, y: 0, width: 180, height: 160)
        let cell2 = CGRect(x: 0, y: 170, width: 180, height: 160)
        let cell3 = CGRect(x: 190, y: 170, width: 180, height: 160)

        // 1. Initial baseline mount: records geometry without triggering spurious motion.
        coordinator.reconcileLayout(
            orderedIDs: [idA, idB, idC, idD],
            rectsByID: [idA: cell0, idB: cell1, idC: cell2, idD: cell3],
            isList: false,
            groupSignature: "all",
            isTabActive: true,
            isMorphingGridList: false,
            reduceMotion: false,
            rhythm: .spring,
            now: 10.0
        )
        XCTAssertFalse(coordinator.slot(for: idB).isInFlight)
        XCTAssertNil(coordinator.slot(for: idB).activeAnimation)

        // 2. Narrow search to [idB, idD]: surviving cards settle to (0,0) with active filterReflow spring,
        //    and flightInitialOffset records exact delta from cell1 -> cell0 (+190, 0) and cell3 -> cell1 (0, +170).
        coordinator.reconcileLayout(
            orderedIDs: [idB, idD],
            rectsByID: [idB: cell0, idD: cell1],
            isList: false,
            groupSignature: "all",
            isTabActive: true,
            isMorphingGridList: false,
            reduceMotion: false,
            rhythm: .spring,
            now: 10.5
        )
        let slotB = coordinator.slot(for: idB)
        let slotD = coordinator.slot(for: idD)
        XCTAssertNotNil(slotB.activeAnimation)
        XCTAssertNotNil(slotD.activeAnimation)
        XCTAssertEqual(slotB.offsetX, 0, accuracy: 0.01)
        XCTAssertEqual(slotD.offsetY, 0, accuracy: 0.01)

        // 3. Rapid second keystroke 70 ms later (`[idD]` moves from cell1 -> cell0 while still mid-flight from cell3 -> cell1):
        //    initial offset incorporates remaining vertical travel from cell3 so there is zero vertical snap!
        coordinator.reconcileLayout(
            orderedIDs: [idD],
            rectsByID: [idD: cell0],
            isList: false,
            groupSignature: "all",
            isTabActive: true,
            isMorphingGridList: false,
            reduceMotion: false,
            rhythm: .spring,
            now: 10.57
        )
        XCTAssertGreaterThan(slotD.flightInitialOffset.width, 180, "Horizontal delta cell1 -> cell0 must be ~190 pt")
        XCTAssertGreaterThan(slotD.flightInitialOffset.height, 40, "Mid-flight vertical remainder from cell3 -> cell1 must be preserved")

        // 4. Clearing search restores [idA, idB, idC, idD]: newly returned cards bloom while idD glides back.
        coordinator.reconcileLayout(
            orderedIDs: [idA, idB, idC, idD],
            rectsByID: [idA: cell0, idB: cell1, idC: cell2, idD: cell3],
            isList: false,
            groupSignature: "all",
            isTabActive: true,
            isMorphingGridList: false,
            reduceMotion: false,
            rhythm: .spring,
            now: 11.0
        )
        XCTAssertNotNil(coordinator.slot(for: idA).activeAnimation)
        XCTAssertEqual(coordinator.slot(for: idA).opacity, 1.0, accuracy: 0.001)

        // 5. Mist Shield / tab exit `resetImmediately()` snaps all slots to exact rest synchronously.
        coordinator.resetImmediately()
        XCTAssertNil(coordinator.slot(for: idA).activeAnimation)
        XCTAssertNil(coordinator.slot(for: idD).activeAnimation)
        XCTAssertFalse(coordinator.slot(for: idD).isInFlight)

        // 6. JadeSimpleCascadeWave settles cleanly and respects Reduce Motion.
        let wave = JadeSimpleCascadeWave()
        wave.allowsHeadlessExecution = true
        XCTAssertTrue(wave.isSettled)
        wave.trigger(isTabEntry: true, reduceMotion: false, rhythm: .spring, now: 20.0)
        XCTAssertTrue(wave.isSettled)
        wave.trigger(isTabEntry: false, reduceMotion: true, rhythm: .spring, now: 21.0)
        XCTAssertTrue(wave.isSettled)
    }

    @MainActor
    func testGridListMorphCoordinatorSettledIsListOffsetKeyAndZeroSettleInvalidation() async {
        XCTAssertFalse(JadeMorphItemOffsetPlacedKey.defaultValue)

        let ids = (0..<4).map { _ in UUID() }
        let coordinator = JadeGridListMorphCoordinator(initialIsList: false)
        XCTAssertFalse(coordinator.targetIsList)
        XCTAssertFalse(coordinator.settledIsList)

        let slots = ids.map { coordinator.itemState(for: $0) }
        XCTAssertTrue(slots.allSatisfy { !$0.isList && !$0.inFlight && $0.flightAnimation == nil })

        // 1. Animated transition flips `targetIsList` immediately while keeping `settledIsList`
        //    pinned to the prior mode until the stagger wave settles so off-screen lazy tails
        //    never tear down on Frame 0.
        coordinator.transition(
            to: true,
            orderedItemIDs: ids,
            reduceMotion: false,
            rhythm: .snappy,
            maxStaggeredItems: 4
        )
        XCTAssertTrue(coordinator.targetIsList)
        XCTAssertFalse(coordinator.settledIsList)
        XCTAssertTrue(coordinator.isMorphing)

        // Wait for the leading stagger step to launch slot[0] with GPU flight metadata.
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(slots[0].isList)
        XCTAssertNotNil(slots[0].flightAnimation)
        XCTAssertGreaterThan(slots[0].flightToken, 0)

        // 2. Reduce Motion transition snaps both `targetIsList` and `settledIsList` synchronously
        //    and clears all `flightAnimation` tokens cleanly.
        coordinator.transition(
            to: false,
            orderedItemIDs: ids,
            reduceMotion: true,
            rhythm: .spring
        )
        XCTAssertFalse(coordinator.targetIsList)
        XCTAssertFalse(coordinator.settledIsList)
        XCTAssertFalse(coordinator.isMorphing)
        XCTAssertTrue(slots.allSatisfy { !$0.isList && $0.flightAnimation == nil && $0.flightToken == 0 })

        // 3. `snap(to:)` also updates `settledIsList` synchronously.
        coordinator.snap(to: true)
        XCTAssertTrue(coordinator.targetIsList)
        XCTAssertTrue(coordinator.settledIsList)
        XCTAssertTrue(slots.allSatisfy(\.isList))
    }

    func testDistanceScaledLayoutFlightDurationAndV32MotionTokens() {
        let short = JadeMotion.distanceScaledDuration(distance: 20)
        let medium = JadeMotion.distanceScaledDuration(distance: 200)
        let long = JadeMotion.distanceScaledDuration(distance: 900)

        XCTAssertEqual(short, 0.20, accuracy: 0.001, "Short flights clamp to 200 ms floor")
        XCTAssertGreaterThan(medium, short, "Longer flights scale duration smoothly upward")
        XCTAssertLessThan(medium, long)
        XCTAssertEqual(long, 0.31, accuracy: 0.001, "Long diagonal flights cap at 310 ms ceiling")

        let spring = JadeMotion.layoutFlightSpring(distance: 260)
        XCTAssertEqual(spring.bounce, 0.0, accuracy: 0.0001, "Tool-area FLIP flights must stay critically damped")
        XCTAssertEqual(JadeMotion.heroPageSpring.duration, 0.24, accuracy: 0.001)
        XCTAssertEqual(JadeMotion.heroPageSpring.bounce, 0.0, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.dragLiftSpring.duration, 0.14, accuracy: 0.001)
        XCTAssertEqual(JadeMotion.dragSettleSpring.bounce, 0.10, accuracy: 0.0001)
    }

    @MainActor
    func testCardChoreographyCoordinatorTriggersDiscreteWidthFlipAndSuppressesMicroResizeJitter() {
        let coordinator = JadeCardChoreographyCoordinator<UUID>()
        coordinator.allowsHeadlessExecution = true
        let idA = UUID()
        let idB = UUID()
        let idC = UUID()

        let baselineRects: [UUID: CGRect] = [
            idA: CGRect(x: 0, y: 0, width: 180, height: 160),
            idB: CGRect(x: 190, y: 0, width: 180, height: 160),
            idC: CGRect(x: 380, y: 0, width: 180, height: 160),
        ]
        coordinator.reconcileLayout(
            orderedIDs: [idA, idB, idC],
            rectsByID: baselineRects,
            isList: false,
            groupSignature: "all",
            isTabActive: true,
            isMorphingGridList: false,
            reduceMotion: false,
            rhythm: .spring,
            now: 1.0
        )

        // Small per-frame live window-resize delta (+6 pt span) must NOT trigger spurious FLIP wobble.
        let microResizeRects: [UUID: CGRect] = [
            idA: CGRect(x: 0, y: 0, width: 182, height: 160),
            idB: CGRect(x: 192, y: 0, width: 182, height: 160),
            idC: CGRect(x: 384, y: 0, width: 182, height: 160),
        ]
        coordinator.reconcileLayout(
            orderedIDs: [idA, idB, idC],
            rectsByID: microResizeRects,
            isList: false,
            groupSignature: "all",
            isTabActive: true,
            isMorphingGridList: false,
            reduceMotion: false,
            rhythm: .spring,
            now: 1.2
        )
        XCTAssertNil(coordinator.slot(for: idC).activeAnimation, "Sub-threshold resize ticks must not trigger FLIP")

        // Discrete width jump (e.g. sidebar collapse +76 pt) with unchanged `orderedIDs` MUST FLIP smoothly.
        let collapsedSidebarRects: [UUID: CGRect] = [
            idA: CGRect(x: 0, y: 0, width: 208, height: 160),
            idB: CGRect(x: 218, y: 0, width: 208, height: 160),
            idC: CGRect(x: 436, y: 0, width: 208, height: 160),
        ]
        coordinator.reconcileLayout(
            orderedIDs: [idA, idB, idC],
            rectsByID: collapsedSidebarRects,
            isList: false,
            groupSignature: "all",
            isTabActive: true,
            isMorphingGridList: false,
            reduceMotion: false,
            rhythm: .spring,
            now: 1.5
        )
        let slotC = coordinator.slot(for: idC)
        XCTAssertNotNil(slotC.activeAnimation, "Discrete panel collapse width jump should launch GPU FLIP")
        XCTAssertLessThan(slotC.flightInitialOffset.width, -40, "Card C should glide rightward from its prior x position")
        XCTAssertGreaterThanOrEqual(slotC.flightDuration, 0.20)
        XCTAssertLessThanOrEqual(slotC.flightDuration, 0.31)
    }

    func testGlidingSelectionRailSupportsTier0InstantSnapAndOverlayPlacement() {
        XCTAssertTrue(
            JadeGlidingSelectionGeometry.shouldAnimateGlide(
                wasVisible: true,
                hasTarget: true,
                reduceMotion: false,
                animatesChange: true
            )
        )
        XCTAssertFalse(
            JadeGlidingSelectionGeometry.shouldAnimateGlide(
                wasVisible: true,
                hasTarget: true,
                reduceMotion: false,
                animatesChange: false
            ),
            "Tier 0 keyboard navigation (`animatesChange: false`) must snap instantaneously"
        )
        XCTAssertNotEqual(JadeGlidingRailPlacement.background, JadeGlidingRailPlacement.overlay)
    }

    @MainActor
    func testCardChoreographyPersistentSlotAndCurvedArcFilterFlip() {
        let coordinator = JadeCardChoreographyCoordinator<UUID>()
        coordinator.allowsHeadlessExecution = true

        let idA = UUID()
        let idB = UUID()
        let idC = UUID()
        let idD = UUID()

        let cell0 = CGRect(x: 0, y: 0, width: 220, height: 186)
        let cell1 = CGRect(x: 230, y: 0, width: 220, height: 186)
        let cell2 = CGRect(x: 460, y: 0, width: 220, height: 186)
        let cell3 = CGRect(x: 0, y: 196, width: 220, height: 186)

        // Capture slots BEFORE first reconcile (mirrors real SwiftUI view body mounting before `.onChange`).
        let mountedSlotB = coordinator.slot(for: idB)
        let mountedSlotD = coordinator.slot(for: idD)
        XCTAssertTrue(mountedSlotB === coordinator.slot(for: idB), "Slot lookup must return persistent per-ID instance")
        XCTAssertEqual(mountedSlotB.flipArcParity, 0, accuracy: 0.0001)
        XCTAssertFalse(mountedSlotB.flipArcActive)

        // 1. Baseline hydration records rects without firing spurious arc flight.
        coordinator.reconcileLayout(
            orderedIDs: [idA, idB, idC, idD],
            rectsByID: [idA: cell0, idB: cell1, idC: cell2, idD: cell3],
            isList: false,
            groupSignature: "all",
            isTabActive: true,
            isMorphingGridList: false,
            usesLayoutPositionAnimation: true,
            reduceMotion: false,
            rhythm: .spring,
            now: 1.0
        )
        XCTAssertEqual(mountedSlotB.flipArcParity, 0, accuracy: 0.0001)
        XCTAssertFalse(mountedSlotB.flipArcActive)

        // 2. Search narrows to [idB, idD]: surviving mounted slots launch curved-arc FLIP parity (0 -> 1)
        //    with zero duplicate offset displacement (layout animates exact x/y).
        coordinator.reconcileLayout(
            orderedIDs: [idB, idD],
            rectsByID: [idB: cell0, idD: cell1],
            isList: false,
            groupSignature: "all",
            isTabActive: true,
            isMorphingGridList: false,
            usesLayoutPositionAnimation: true,
            reduceMotion: false,
            rhythm: .spring,
            now: 1.5
        )
        XCTAssertEqual(mountedSlotB.flipArcParity, 1.0, accuracy: 0.0001)
        XCTAssertTrue(mountedSlotB.flipArcActive)
        XCTAssertNotNil(mountedSlotB.flipArcAnimation)
        XCTAssertGreaterThan(abs(mountedSlotB.flipArcSide), 1.0)
        XCTAssertLessThan(mountedSlotB.flipArcLift, -1.0)
        XCTAssertGreaterThan(mountedSlotB.flipArcSwell, 0.005)
        XCTAssertEqual(mountedSlotB.offsetX, 0, accuracy: 0.0001)
        XCTAssertEqual(mountedSlotB.offsetY, 0, accuracy: 0.0001)

        XCTAssertEqual(mountedSlotD.flipArcParity, 1.0, accuracy: 0.0001)
        XCTAssertTrue(mountedSlotD.flipArcActive)

        // 3. Rapid next keystroke narrows to [idD] at cell0: parity flips 1 -> 0 for continuous C1 retargeting.
        coordinator.reconcileLayout(
            orderedIDs: [idD],
            rectsByID: [idD: cell0],
            isList: false,
            groupSignature: "all",
            isTabActive: true,
            isMorphingGridList: false,
            usesLayoutPositionAnimation: true,
            reduceMotion: false,
            rhythm: .spring,
            now: 1.62
        )
        XCTAssertEqual(mountedSlotD.flipArcParity, 0.0, accuracy: 0.0001)
        XCTAssertTrue(mountedSlotD.flipArcActive)

        // 4. Overlapping group switch (e.g. Pinboard filter keeping idD moved to cell2) preserves FLIP arc.
        coordinator.reconcileLayout(
            orderedIDs: [idA, idB, idD],
            rectsByID: [idA: cell0, idB: cell1, idD: cell2],
            isList: false,
            groupSignature: "pinboard-design",
            isTabActive: true,
            isMorphingGridList: false,
            usesLayoutPositionAnimation: true,
            reduceMotion: false,
            rhythm: .spring,
            now: 2.0
        )
        XCTAssertEqual(mountedSlotD.flipArcParity, 1.0, accuracy: 0.0001)
        XCTAssertTrue(mountedSlotD.flipArcActive)

        // 5. Completely disjoint group switch resets curved arc and runs clean cascade.
        let idE = UUID()
        coordinator.reconcileLayout(
            orderedIDs: [idE],
            rectsByID: [idE: cell0],
            isList: false,
            groupSignature: "pinboard-other",
            isTabActive: true,
            isMorphingGridList: false,
            usesLayoutPositionAnimation: true,
            reduceMotion: false,
            rhythm: .spring,
            now: 2.5
        )
        XCTAssertEqual(coordinator.slot(for: idE).opacity, 1.0, accuracy: 0.001)
    }

    func testDeckMasterTimelineTokensAndAnalyticalCriticallyDampedSpring() {
        XCTAssertEqual(JadeMotion.deckEnterSpring.duration, 0.170, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.deckEnterSpring.bounce, 0.0, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.deckExitSpring.duration, 0.105, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.deckExitSpring.bounce, 0.0, accuracy: 0.0001)
        XCTAssertEqual(JadeMotion.deckEnterDelay, 0.016, accuracy: 0.0001)

        if case let .layeredDepthDissolve(incomingScale, outgoingScale, enterDelay, enterDuration, exitDuration) =
            JadeWarmTabTransitionStyle.layeredDepthDissolve()
        {
            XCTAssertEqual(incomingScale, 0.992, accuracy: 0.0001)
            XCTAssertEqual(outgoingScale, 0.992, accuracy: 0.0001)
            XCTAssertEqual(enterDelay, JadeMotion.deckEnterDelay, accuracy: 0.0001)
            XCTAssertEqual(enterDuration, JadeMotion.deckEnterSpring.duration, accuracy: 0.0001)
            XCTAssertEqual(exitDuration, JadeMotion.deckExitSpring.duration, accuracy: 0.0001)
        } else {
            XCTFail("Expected layeredDepthDissolve default transition style")
        }

        // t = 0 preserves exact initial position & velocity.
        let atZero = JadeMotion.evaluateCriticallyDampedSpring(
            from: 0.992,
            to: 1.0,
            duration: 0.170,
            elapsed: 0.0,
            initialVelocity: 0.0
        )
        XCTAssertEqual(atZero.value, 0.992, accuracy: 0.0001)
        XCTAssertEqual(atZero.velocity, 0.0, accuracy: 0.0001)

        // Mid-flight at 45 ms moves strictly between from and to with positive velocity.
        let atMid = JadeMotion.evaluateCriticallyDampedSpring(
            from: 0.992,
            to: 1.0,
            duration: 0.170,
            elapsed: 0.045,
            initialVelocity: 0.0
        )
        XCTAssertGreaterThan(atMid.value, 0.992)
        XCTAssertLessThan(atMid.value, 1.0)
        XCTAssertGreaterThan(atMid.velocity, 0.0)

        // Reversing toward 0.992 from a positive-velocity mid-flight sample yields negative CASpring initialVelocity.
        let reversalVelocity = JadeMotion.normalizedCASpringVelocity(
            rawVelocity: atMid.velocity,
            from: atMid.value,
            to: 0.992
        )
        XCTAssertLessThan(reversalVelocity, 0.0)
        XCTAssertGreaterThanOrEqual(reversalVelocity, -12.0)

        // Extreme raw velocities clamp cleanly to [-12, 12].
        let clamped = JadeMotion.normalizedCASpringVelocity(
            rawVelocity: 500.0,
            from: 0.999,
            to: 1.0
        )
        XCTAssertEqual(clamped, 12.0, accuracy: 0.0001)
    }

    func testJadeStageLayerTightenedDelaysAndOpacityFloors() {
        XCTAssertEqual(JadeStageLayer.chrome.delay, 0.0, accuracy: 0.0001)
        XCTAssertEqual(JadeStageLayer.primary.delay, 0.010, accuracy: 0.0001)
        XCTAssertEqual(JadeStageLayer.inspector.delay, 0.020, accuracy: 0.0001)
        XCTAssertEqual(JadeStageLayer.chrome.initialOffset, CGSize(width: 0, height: 4))
        XCTAssertEqual(JadeStageLayer.primary.initialOffset, CGSize(width: 0, height: 6))
        XCTAssertEqual(JadeStageLayer.inspector.initialOffset, CGSize(width: 5, height: 3))
        XCTAssertEqual(JadeStageLayer.chrome.minimumStartOpacity, 0.28, accuracy: 0.0001)
        XCTAssertEqual(JadeStageLayer.primary.minimumStartOpacity, 0.16, accuracy: 0.0001)
        XCTAssertEqual(JadeStageLayer.inspector.minimumStartOpacity, 0.12, accuracy: 0.0001)
    }
}



