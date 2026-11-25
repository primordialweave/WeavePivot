import SwiftUI

/// Platform animation bridge for `WeaveMotion` (ADR-012, DESIGN_SYSTEM.md section 7).
/// Returns `nil` for static hold tokens or instant Reduce Motion replacements.
extension WeaveMotion {
    public var durationSeconds: Double {
        Double(milliseconds) / 1000.0
    }

    public var reducedMotionDurationSeconds: Double {
        Double(reducedMotionMilliseconds) / 1000.0
    }

    /// Whether the motion token produces an active animation curve under the given accessibility flag.
    public func isAnimated(reduceMotion: Bool) -> Bool {
        if curve == .hold { return false }
        return reduceMotion ? reducedMotionMilliseconds > 0 : milliseconds > 0
    }

    /// Interruptible SwiftUI animation derived strictly from the token values.
    /// Under Reduce Motion, transitions degrade to linear opacity fades (or instant `nil` when 0 ms).
    public func animation(reduceMotion: Bool) -> Animation? {
        guard isAnimated(reduceMotion: reduceMotion) else { return nil }
        if reduceMotion {
            return .linear(duration: reducedMotionDurationSeconds)
        }
        switch curve {
        case .easeOut:
            return .easeOut(duration: durationSeconds)
        case .easeIn:
            return .easeIn(duration: durationSeconds)
        case .spring(let bounce):
            return .spring(duration: durationSeconds, bounce: bounce)
        case .hold:
            return nil
        }
    }
}
