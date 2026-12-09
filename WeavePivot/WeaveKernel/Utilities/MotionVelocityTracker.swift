import CoreGraphics
import Foundation

/// Pure timestamped 1D gesture velocity estimator and momentum projector (`MOTION_STANDARD V2.0`).
///
/// Design invariants:
/// - **55 ms sliding window**: Smooths 60 Hz / 120 Hz trackpad jitter while preserving brisk flick responsiveness.
/// - **Pause decay (> 35 ms silence)**: Prevents hesitant drag-and-stop releases from falsely projecting into a commit.
/// - **Lift-off artifact filter (<= 20 ms)**: Rejects the 1–2 trailing zero or sign-reversed frames macOS trackpads emit as fingers separate.
/// - **Zero UI dependencies**: Lives in `WeaveKernelCore` so headless unit tests can replay raw HID fixtures deterministically.
public struct MotionVelocityTracker: Sendable, Equatable {
    private struct Sample: Sendable, Equatable {
        let timestamp: TimeInterval
        let delta: CGFloat
    }

    private var samples: [Sample] = []

    /// Sliding window width in seconds (empirically calibrated on 60 Hz & 120 Hz trackpad fixtures).
    public static let windowDuration: TimeInterval = 0.055
    /// Silence before release beyond which user intent is considered paused/stopped.
    public static let pauseCutoffDuration: TimeInterval = 0.035
    /// Maximum age of trailing zero/sign-reversed lift-off jitter samples to strip.
    public static let liftoffJitterWindow: TimeInterval = 0.020
    /// Default Fluid Interfaces deceleration rate (`UIScrollView.DecelerationRate.normal` tuned for short island gestures).
    public static let defaultDecelerationRate: CGFloat = 0.994

    public init() {}

    public mutating func reset() {
        samples.removeAll(keepingCapacity: true)
    }

    /// Records a signed gesture delta (`pt`) at real hardware event `timestamp` (`seconds`).
    /// Legacy synthetic calls without timestamps (`timestamp <= 0`) are ignored so untimed tests
    /// fall back deterministically to pure distance thresholds instead of fabricating velocity.
    public mutating func record(delta: CGFloat, timestamp: TimeInterval) {
        guard timestamp > 0, delta.isFinite else { return }
        samples.append(Sample(timestamp: timestamp, delta: delta))
        let cutoff = timestamp - Self.windowDuration
        while samples.count > 2, let first = samples.first, first.timestamp < cutoff {
            samples.removeFirst()
        }
    }

    /// Returns filtered release velocity in `points / second` at `releaseTimestamp`.
    public func velocity(at releaseTimestamp: TimeInterval = 0) -> CGFloat {
        guard let lastSample = samples.last else { return 0 }
        let effectiveRelease = releaseTimestamp > 0 ? releaseTimestamp : lastSample.timestamp
        let valid = samples.filter { effectiveRelease - $0.timestamp <= Self.windowDuration }
        guard valid.count >= 2 else { return 0 }

        // Hesitant stop check: if user paused > 35 ms before lifting, velocity is strictly 0.
        if let lastSignificant = valid.last(where: { abs($0.delta) > 0.15 }),
           effectiveRelease - lastSignificant.timestamp > Self.pauseCutoffDuration {
            return 0
        }

        // Trim up to 2 trailing lift-off jitter frames (zero or tiny sign-reversed frames within 20 ms).
        var trimmed = valid
        let dominantSum = valid.dropLast(min(2, valid.count - 1)).reduce(CGFloat(0)) { $0 + $1.delta }
        var removed = 0
        while removed < 2, trimmed.count > 2, let tail = trimmed.last {
            let isZero = abs(tail.delta) < 0.2
            let isReverseJitter = dominantSum != 0 && (tail.delta * dominantSum < 0) && abs(tail.delta) < 2.2
            if (isZero || isReverseJitter) && (effectiveRelease - tail.timestamp) <= Self.liftoffJitterWindow {
                trimmed.removeLast()
                removed += 1
            } else {
                break
            }
        }

        guard let first = trimmed.first, let last = trimmed.last else { return 0 }
        let rawSpan = last.timestamp - first.timestamp
        guard rawSpan >= 0.004 else { return 0 }
        let dt = max(0.008, rawSpan)
        // Sum deltas over the elapsed span after the earliest anchor sample.
        let totalDelta = trimmed.dropFirst().reduce(CGFloat(0)) { $0 + $1.delta }
        return totalDelta / CGFloat(dt)
    }

    /// Apple Fluid Interfaces deceleration projection: `d + (v / 1000) * r / (1 - r)`.
    public static func project(
        distance: CGFloat,
        velocity: CGFloat,
        decelerationRate: CGFloat = defaultDecelerationRate
    ) -> CGFloat {
        guard distance.isFinite, velocity.isFinite, decelerationRate > 0, decelerationRate < 1 else {
            return distance
        }
        return distance + (velocity / 1000.0) * decelerationRate / (1.0 - decelerationRate)
    }

    /// Converts physical release velocity (`pt/s`) into SwiftUI `interpolatingSpring(initialVelocity:)` normalized units (`1/s`).
    /// Positive normalized velocity moves toward the target; clamped to `[-14, 14]` so tiny remaining spans never explode.
    public static func normalizedSpringVelocity(
        velocityPtPerSec: CGFloat,
        remainingDistancePt: CGFloat,
        clampLimit: Double = 14.0
    ) -> Double {
        guard velocityPtPerSec.isFinite, remainingDistancePt.isFinite else { return 0 }
        let absDist = abs(remainingDistancePt)
        guard absDist >= 4.0 else { return 0 }
        let raw = Double(velocityPtPerSec / remainingDistancePt)
        return max(-clampLimit, min(clampLimit, raw))
    }
}
