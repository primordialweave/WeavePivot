import CoreGraphics
import Foundation

/// Pure gesture recognizer for two-finger horizontal swipe compartment switching on `IslandPanel`.
/// Ignores momentum inertia, locks axis after 6 pt movement, yields to vertical/horizontal scroll views,
/// and triggers at most one compartment step per trackpad gesture.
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

    public static let axisLockThreshold: CGFloat = 6
    public static let switchTriggerThreshold: CGFloat = 36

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

        public init(
            isBeganOrMayBegin: Bool = false,
            isEndedOrCancelled: Bool = false,
            isMomentum: Bool = false,
            hasPreciseDeltas: Bool = true,
            deltaX: CGFloat = 0,
            deltaY: CGFloat = 0,
            isDirectionInverted: Bool = true,
            isInsideHorizontalScrollable: Bool = false
        ) {
            self.isBeganOrMayBegin = isBeganOrMayBegin
            self.isEndedOrCancelled = isEndedOrCancelled
            self.isMomentum = isMomentum
            self.hasPreciseDeltas = hasPreciseDeltas
            self.deltaX = deltaX
            self.deltaY = deltaY
            self.isDirectionInverted = isDirectionInverted
            self.isInsideHorizontalScrollable = isInsideHorizontalScrollable
        }
    }

    public enum Action: Sendable, Equatable {
        /// Forward the event normally to `super.sendEvent`.
        case passThrough
        /// Swallow the event while tracking a locked horizontal swipe.
        case swallow
        /// Trigger a compartment shift (`+1` next, `-1` previous) and swallow the event.
        case switchCompartment(Int)
    }

    public mutating func reset() {
        axisLock = .undecided
        accumX = 0
        accumY = 0
        consumed = false
    }

    public mutating func process(_ sample: EventSample) -> Action {
        if sample.isMomentum {
            // Never double-switch on trackpad inertia.
            return axisLock == .horizontalSwitch ? .swallow : .passThrough
        }

        if sample.isBeganOrMayBegin {
            reset()
            if !sample.hasPreciseDeltas || sample.isInsideHorizontalScrollable {
                axisLock = .passThrough
                return .passThrough
            }
        }

        if sample.isEndedOrCancelled {
            let wasHorizontal = axisLock == .horizontalSwitch
            reset()
            return wasHorizontal ? .swallow : .passThrough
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

        accumX += sample.deltaX
        accumY += sample.deltaY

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

        if abs(accumX) >= Self.switchTriggerThreshold {
            consumed = true
            let rawStep = accumX < 0 ? 1 : -1
            let direction = sample.isDirectionInverted ? rawStep : -rawStep
            return .switchCompartment(direction)
        }

        return .swallow
    }
}
