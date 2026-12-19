import CoreGraphics
import Foundation

/// Pure gesture recognizer for two-finger horizontal swipe compartment switching on `IslandPanel`.
/// Supports interactive scrubbing, lift-off velocity projection, and C¹ release velocity capture (`MOTION_STANDARD V2.0`).
public struct IslandSwipeCompartmentRecognizer: Sendable, Equatable {
    public enum AxisLock: Sendable, Equatable {
        case undecided
        case horizontalSwitch
        case passThrough
    }

    public private(set) var axisLock: AxisLock = .undecided
    public private(set) var accumX: CGFloat = 0
    public private(set) var accumY: CGFloat = 0
    public private(set) var consumed = false
    /// Filtered horizontal velocity (`pt/s`) captured at commit/release for C¹ spring handoff.
    public private(set) var lastReleaseVelocity: CGFloat = 0
    private var velocityTracker = MotionVelocityTracker()
    private var lastDirectionInverted = true

    public static let axisLockThreshold: CGFloat = 6
    public static let switchTriggerThreshold: CGFloat = 36
    /// Projected swipe distance threshold on lift-off allowing brisk short flicks to switch compartments.
    public static let projectedSwitchThreshold: CGFloat = 48
    /// Stiffer max rubber-band travel (`pt`) when pushing against the leading/trailing edge compartment.
    public static let edgeBoundaryMaxScrubOffset: CGFloat = 12

    public init() {}

    public struct EventSample: Sendable, Equatable {
        public let isBeganOrMayBegin: Bool
        public let isEndedOrCancelled: Bool
        public let isMomentum: Bool
        public let hasPreciseDeltas: Bool
        public let deltaX: CGFloat
        public let deltaY: CGFloat
        public let isDirectionInverted: Bool
        public let isInsideHorizontalScrollable: Bool
        public let canStepPrevious: Bool
        public let canStepNext: Bool
        public let timestamp: TimeInterval

        public init(
            isBeganOrMayBegin: Bool = false,
            isEndedOrCancelled: Bool = false,
            isMomentum: Bool = false,
            hasPreciseDeltas: Bool = true,
            deltaX: CGFloat = 0,
            deltaY: CGFloat = 0,
            isDirectionInverted: Bool = true,
            isInsideHorizontalScrollable: Bool = false,
            canStepPrevious: Bool = true,
            canStepNext: Bool = true,
            timestamp: TimeInterval = 0
        ) {
            self.isBeganOrMayBegin = isBeganOrMayBegin
            self.isEndedOrCancelled = isEndedOrCancelled
            self.isMomentum = isMomentum
            self.hasPreciseDeltas = hasPreciseDeltas
            self.deltaX = deltaX
            self.deltaY = deltaY
            self.isDirectionInverted = isDirectionInverted
            self.isInsideHorizontalScrollable = isInsideHorizontalScrollable
            self.canStepPrevious = canStepPrevious
            self.canStepNext = canStepNext
            self.timestamp = timestamp
        }
    }

    public enum Action: Sendable, Equatable {
        /// Forward the event normally to `super.sendEvent`.
        case passThrough
        /// Swallow the event while tracking a locked horizontal swipe.
        case swallow
        /// Live finger-following horizontal scrub offset (`pt`) and normalized progress (`-1...1`) during drag.
        case scrubbing(offsetX: CGFloat, progress: CGFloat)
        /// Release below commit threshold; spring the scrubbed compartment back to `0`.
        case cancelScrub
        /// Trigger a compartment shift (`+1` next, `-1` previous) and swallow the event.
        case switchCompartment(Int)
    }

    public mutating func reset() {
        axisLock = .undecided
        accumX = 0
        accumY = 0
        consumed = false
        velocityTracker.reset()
    }

    public mutating func process(_ sample: EventSample) -> Action {
        if sample.isMomentum {
            // Never double-switch on trackpad inertia.
            return axisLock == .horizontalSwitch ? .swallow : .passThrough
        }

        if sample.isBeganOrMayBegin {
            reset()
            lastReleaseVelocity = 0
            lastDirectionInverted = sample.isDirectionInverted
            if !sample.hasPreciseDeltas || sample.isInsideHorizontalScrollable {
                axisLock = .passThrough
                return .passThrough
            }
        }

        if sample.isEndedOrCancelled {
            let wasHorizontal = axisLock == .horizontalSwitch
            let wasConsumed = consumed
            let finalAccumX = accumX
            let velocity = velocityTracker.velocity(at: sample.timestamp)
            lastReleaseVelocity = velocity
            let inverted = lastDirectionInverted
            reset()
            guard wasHorizontal else { return .passThrough }
            if !wasConsumed {
                let projectedX = MotionVelocityTracker.project(distance: finalAccumX, velocity: velocity)
                if abs(finalAccumX) >= Self.switchTriggerThreshold || abs(projectedX) >= Self.projectedSwitchThreshold {
                    let signBasis = abs(projectedX) >= abs(finalAccumX) ? projectedX : finalAccumX
                    let rawStep = signBasis < 0 ? 1 : -1
                    let direction = inverted ? rawStep : -rawStep
                    let canStep = direction < 0 ? sample.canStepPrevious : sample.canStepNext
                    if canStep {
                        return .switchCompartment(direction)
                    }
                }
                return .cancelScrub
            }
            return .swallow
        }

        guard sample.hasPreciseDeltas else {
            return .passThrough
        }

        if axisLock == .passThrough {
            return .passThrough
        }

        if consumed {
            return axisLock == .horizontalSwitch ? .swallow : .passThrough
        }

        lastDirectionInverted = sample.isDirectionInverted
        accumX += sample.deltaX
        accumY += sample.deltaY
        velocityTracker.record(delta: sample.deltaX, timestamp: sample.timestamp)

        if axisLock == .undecided {
            if hypot(accumX, accumY) < Self.axisLockThreshold {
                return .passThrough
            }
            if abs(accumY) * 1.4 >= abs(accumX) {
                axisLock = .passThrough
                return .passThrough
            }
            axisLock = .horizontalSwitch
        }

        let candidateRawStep = accumX < 0 ? 1 : -1
        let candidateDirection = sample.isDirectionInverted ? candidateRawStep : -candidateRawStep
        let canStepInDirection = candidateDirection < 0 ? sample.canStepPrevious : sample.canStepNext

        if canStepInDirection, abs(accumX) >= Self.switchTriggerThreshold {
            consumed = true
            lastReleaseVelocity = velocityTracker.velocity(at: sample.timestamp)
            return .switchCompartment(candidateDirection)
        }

        let signedVisualOffset = sample.isDirectionInverted ? accumX : -accumX
        if !canStepInDirection {
            // Stiffer asymptotic edge rubber-band (`max 12 pt`) when pulling past first/last compartment;
            // releasing springs cleanly back via `.cancelScrub` with C¹ release velocity.
            let edgeRubber = (abs(signedVisualOffset) * 14.0) / (abs(signedVisualOffset) + 28.0)
            let clampedEdge = min(Self.edgeBoundaryMaxScrubOffset, edgeRubber)
            let scrubOffset = signedVisualOffset >= 0 ? clampedEdge : -clampedEdge
            let progress = max(-0.35, min(0.35, scrubOffset / Self.switchTriggerThreshold))
            return .scrubbing(offsetX: scrubOffset, progress: progress)
        }
        let rubberMagnitude = (abs(signedVisualOffset) * 32.0) / (abs(signedVisualOffset) + 32.0)
        let scrubOffset = signedVisualOffset >= 0 ? min(26, rubberMagnitude) : -min(26, rubberMagnitude)
        let progress = max(-1, min(1, signedVisualOffset / Self.switchTriggerThreshold))
        return .scrubbing(offsetX: scrubOffset, progress: progress)
    }
}
