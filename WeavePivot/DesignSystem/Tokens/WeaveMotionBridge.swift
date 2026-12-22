import CoreGraphics
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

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

    /// Interruptible SwiftUI animation derived strictly from the token values, scaled by `MotionRhythm`.
    /// Under Reduce Motion, transitions degrade to linear opacity fades (or instant `nil` when 0 ms).
    public func animation(reduceMotion: Bool) -> Animation? {
        guard isAnimated(reduceMotion: reduceMotion) else { return nil }
        if reduceMotion {
            return .linear(duration: reducedMotionDurationSeconds)
        }
        let scale = JadeMotion.currentRhythm.durationScale
        guard scale > 0 else { return nil }
        switch curve {
        case .easeOut:
            return .spring(duration: durationSeconds * scale, bounce: 0.0)
        case .easeIn:
            return .spring(duration: durationSeconds * scale, bounce: 0.0)
        case .spring(let bounce):
            let resolvedBounce = scale < 0.8 ? bounce * 0.55 : bounce
            return .spring(duration: durationSeconds * scale, bounce: resolvedBounce)
        case .hold:
            return nil
        }
    }
}

// MARK: - Weave Island 2.0 Fluid Motion Engine (ADR-024 / MOTION_STANDARD V3.0)

/// Pure mathematical rubber-band stretch physics for interactive pull-to-expand and push-to-dismiss gestures.
public enum IslandRubberBandPhysics {
    /// Progressive asymptotic resistance: `f(d) = (d * c) / (d + c)`.
    public static func stretch(distance: CGFloat, coefficient: CGFloat = 48, maxOutput: CGFloat = 44) -> CGFloat {
        guard distance.isFinite, distance > 0, coefficient > 0, maxOutput > 0 else { return 0 }
        let raw = (distance * coefficient) / (distance + coefficient)
        return min(maxOutput, raw)
    }

    /// Volume-conserving horizontal waist pinch during vertical pull (`-0.18 * deltaY`),
    /// or gentle horizontal bloom during upward squash (`+0.14 * squashY`).
    public static func widthDelta(forPullDeltaY deltaY: CGFloat) -> CGFloat {
        guard deltaY.isFinite else { return 0 }
        if deltaY >= 0 {
            return -min(10, deltaY * 0.18)
        } else {
            return min(8, abs(deltaY) * 0.14)
        }
    }
}

/// Centralized 120 Hz native perceptual spring factory for Weave Island (`ADR-024`, `MOTION_STANDARD V3.0`).
/// Decoupled single-layer rhythm resolution:
/// - Global `.reduced` or `reduceMotion` always collapses cleanly to reduced motion.
/// - `.followSystem` inherits global `MotionRhythm` once; explicit styles (`.fluidSpring`, `.snappy`, `.inkCalm`)
///   apply their own Tier 3 personality directly without double-multiplying `MotionRhythm`.
public enum IslandMotion {
    private static func resolvedRhythm(_ rhythm: MotionRhythm? = nil) -> MotionRhythm {
        rhythm ?? JadeMotion.currentRhythm
    }

    public static func styleMultipliers(for style: IslandMotionStyle) -> (duration: Double, bounce: Double) {
        switch style {
        case .fluidSpring: (1.0, 1.0)
        case .snappy: (0.76, 0.55)
        case .inkCalm: (1.12, 0.35)
        case .followSystem: (1.0, 0.85)
        }
    }

    /// Resolves single-layer `(durationScale, bounceScale)` without multiplying `MotionRhythm` and `IslandMotionStyle` twice.
    public static func effectiveFactors(
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring
    ) -> (duration: Double, bounce: Double)? {
        let activeRhythm = resolvedRhythm(rhythm)
        guard activeRhythm != .reduced else { return nil }
        if style == .followSystem {
            let scale = activeRhythm.durationScale
            return (scale, scale < 0.8 ? 0.55 : 0.85)
        }
        return styleMultipliers(for: style)
    }

    /// Underlying `Spring` descriptor for Island expand/collapse so callers can inject C¹ release velocity.
    public static func expandSpringSpec(
        isFullExpand: Bool,
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring
    ) -> Spring {
        let factors = effectiveFactors(rhythm: rhythm, style: style) ?? (duration: 0.01, bounce: 0.0)
        let baseDuration = isFullExpand ? 0.26 : 0.23
        let baseBounce = isFullExpand ? 0.08 : 0.09
        return Spring(
            duration: max(0.08, baseDuration * factors.duration),
            bounce: min(0.14, baseBounce * factors.bounce)
        )
    }

    /// Tier 3 fluid opening spring (Dynamic-Island buoyant drop-down feel).
    /// When `initialVelocityNormalized != 0`, preserves C¹ hand momentum across gesture release.
    public static func expand(
        isFullExpand: Bool,
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring,
        initialVelocityNormalized: Double = 0
    ) -> Animation? {
        if reduceMotion {
            return .linear(duration: isFullExpand ? 0.11 : 0.09)
        }
        guard effectiveFactors(rhythm: rhythm, style: style) != nil else { return nil }
        let spec = expandSpringSpec(isFullExpand: isFullExpand, rhythm: rhythm, style: style)
        if abs(initialVelocityNormalized) > 0.001 {
            let clamped = max(-14.0, min(14.0, initialVelocityNormalized))
            return .interpolatingSpring(spec, initialVelocity: clamped)
        }
        return .spring(spec)
    }

    /// Horizontal wing & pill axis spring (leads body height by a beat for organic two-axis desync).
    public static func wingAxis(
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring
    ) -> Animation? {
        if reduceMotion {
            return .linear(duration: 0.09)
        }
        guard let factors = effectiveFactors(rhythm: rhythm, style: style) else { return nil }
        return .spring(
            duration: max(0.08, 0.25 * factors.duration),
            bounce: min(0.20, 0.16 * factors.bounce)
        )
    }

    /// Strictly critically-damped (`bounce: 0.0`) collapse spring so the island snaps cleanly back into the notch.
    /// Supports C¹ velocity injection when dismissed by an upward flick.
    public static func collapse(
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring,
        initialVelocityNormalized: Double = 0
    ) -> Animation? {
        if reduceMotion {
            return .linear(duration: 0.08)
        }
        guard let factors = effectiveFactors(rhythm: rhythm, style: style) else { return nil }
        let spec = Spring(duration: max(0.08, 0.20 * factors.duration), bounce: 0.0)
        if abs(initialVelocityNormalized) > 0.001 {
            let clamped = max(-14.0, min(14.0, initialVelocityNormalized))
            return .interpolatingSpring(spec, initialVelocity: clamped)
        }
        return .spring(spec)
    }

    /// Lightweight hover wake & sneak peek reveal curve (Tier 2 critically damped).
    public static func peek(
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring
    ) -> Animation? {
        if reduceMotion {
            return .linear(duration: 0.08)
        }
        guard let factors = effectiveFactors(rhythm: rhythm, style: style) else { return nil }
        return .spring(
            duration: max(0.08, 0.20 * factors.duration),
            bounce: min(0.10, 0.08 * factors.bounce)
        )
    }

    /// Tier 2 compartment switch curve (`190 ms`, strictly `bounce: 0.0` — zero overshoot, supports C¹ swipe release velocity).
    public static func compartmentSwitch(
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring,
        initialVelocityNormalized: Double = 0
    ) -> Animation? {
        if reduceMotion {
            return .linear(duration: 0.09)
        }
        guard let factors = effectiveFactors(rhythm: rhythm, style: style) else { return nil }
        let spec = Spring(duration: max(0.08, 0.19 * factors.duration), bounce: 0.0)
        if abs(initialVelocityNormalized) > 0.001 {
            let clamped = max(-14.0, min(14.0, initialVelocityNormalized))
            return .interpolatingSpring(spec, initialVelocity: clamped)
        }
        return .spring(spec)
    }

    /// Interactive gesture-follow perceptual spring (critically damped, low latency, tracks fingers closely without lag).
    public static func interactiveFollow(reduceMotion: Bool) -> Animation? {
        if reduceMotion { return nil }
        let activeRhythm = resolvedRhythm()
        guard activeRhythm != .reduced else { return nil }
        let scale = activeRhythm.durationScale
        return .spring(duration: 0.12 * max(0.75, scale), bounce: 0.0)
    }

    /// Subtle liquid-swallow settle impulse when a flying thumbnail lands inside the notch.
    public static func swallowSettle(reduceMotion: Bool) -> Animation? {
        if reduceMotion { return nil }
        let activeRhythm = resolvedRhythm()
        guard activeRhythm != .reduced else { return nil }
        return .spring(duration: 0.28 * activeRhythm.durationScale, bounce: 0.18)
    }

    /// Dynamic-Island-inspired crisp GPU-composited content reveal transition (zero per-frame Gaussian blur).
    @MainActor
    public static func contentRevealTransition(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion || JadeMotion.currentRhythm == .reduced {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.96, anchor: .top))
                .combined(with: .offset(y: -4)),
            removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
        )
    }

    /// Reverse-staggered content fade curve (`MOTION_STANDARD §7.1`):
    /// on Expand, content reveals smoothly alongside the leading outer shell;
    /// on Collapse, content fades out quickly (`100 ms`) before the outer shell finishes its critically-damped retraction.
    public static func contentChoreography(
        isOpening: Bool,
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring
    ) -> Animation? {
        if reduceMotion {
            return .linear(duration: isOpening ? 0.09 : 0.06)
        }
        guard let factors = effectiveFactors(rhythm: rhythm, style: style) else { return nil }
        if isOpening {
            return .easeOut(duration: max(0.08, 0.16 * factors.duration))
        }
        return .easeOut(duration: max(0.06, 0.10 * factors.duration))
    }

    /// Directional GPU-composited slide transition matching two-finger horizontal swipe direction (`+1` next, `-1` prev).
    @MainActor
    public static func compartmentSlideTransition(direction: Int, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion || JadeMotion.currentRhythm == .reduced {
            return .opacity
        }
        let offsetX: CGFloat = direction >= 0 ? 18 : -18
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.985))
                .combined(with: .offset(x: offsetX)),
            removal: .opacity
                .combined(with: .offset(x: -offsetX * 0.65))
        )
    }

    /// In-place depth dissolve transition for click-triggered Island compartment switches (zero whole-compartment slide).
    @MainActor
    public static func compartmentDepthTransition(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion || JadeMotion.currentRhythm == .reduced {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.986, anchor: .top)),
            removal: .opacity.combined(with: .scale(scale: 0.992, anchor: .top))
        )
    }
}

public extension EnvironmentValues {
    /// Propagates host-level reduced-motion overrides (such as `IslandStageHost.reduceMotion`)
    /// into embedded declarative plugin decks that otherwise only observe system `accessibilityReduceMotion`.
    @Entry var jadeReduceMotionOverride: Bool = false
}
