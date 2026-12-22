#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// MOTION_STANDARD V3.0 (Frequency × Spatial Tiered Motion) & ADR-012.
/// All motion tokens use perceptual `Spring(duration:bounce:)` (zero `.easeIn` / `.easeOut`);
/// `reducedMotionMilliseconds` is the linear opacity transition duration under Reduce Motion (no size bounce).
public enum WeaveMotion: String, CaseIterable, Sendable {
    case hoverWake = "motion.hoverWake"
    case compactExpand = "motion.compactExpand"
    case fullExpand = "motion.fullExpand"
    case collapse = "motion.collapse"
    case completionHold = "motion.completionHold"

    public enum Curve: Equatable, Sendable {
        case easeOut, easeIn
        case spring(bounce: Double)
        case hold
    }

    public var milliseconds: Int {
        switch self {
        case .hoverWake: 110
        case .compactExpand: 240
        case .fullExpand: 300
        case .collapse: 190
        case .completionHold: 600
        }
    }

    public var curve: Curve {
        switch self {
        case .hoverWake: .spring(bounce: 0.0)
        case .compactExpand: .spring(bounce: 0.14)
        case .fullExpand: .spring(bounce: 0.14)
        case .collapse: .spring(bounce: 0.0)
        case .completionHold: .hold
        }
    }

    public var reducedMotionMilliseconds: Int {
        switch self {
        case .hoverWake: 0
        case .compactExpand: 100
        case .fullExpand: 120
        case .collapse: 80
        case .completionHold: 600
        }
    }
}
