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
}
