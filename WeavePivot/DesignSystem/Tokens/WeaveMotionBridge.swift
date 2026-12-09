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
            return .spring(duration: durationSeconds * scale, bounce: 0.06)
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

// MARK: - Weave Island 2.0 Fluid Motion Engine (ADR-024 / MOTION_STANDARD V2.0)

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

/// Centralized 120 Hz native perceptual spring factory for Weave Island 2.0 (`ADR-024`, `MOTION_STANDARD V2.0`).
/// Tuned to the 「灵动轻弹」 profile, scaling with global `MotionRhythm` and degrading cleanly under `reduceMotion`.
public enum IslandMotion {
    private static func resolvedScale(rhythm: MotionRhythm? = nil) -> Double {
        (rhythm ?? JadeMotion.currentRhythm).durationScale
    }

    private static func styleMultipliers(for style: IslandMotionStyle) -> (duration: Double, bounce: Double) {
        switch style {
        case .fluidSpring: (1.0, 1.0)
        case .snappy: (0.74, 0.55)
        case .inkCalm: (1.16, 0.42)
        case .followSystem: (1.0, 0.88)
        }
    }

    /// Underlying `Spring` descriptor for Island expand/collapse so callers can inject C¹ release velocity.
    public static func expandSpringSpec(
        isFullExpand: Bool,
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring
    ) -> Spring {
        let scale = max(0.01, resolvedScale(rhythm: rhythm))
        let mult = styleMultipliers(for: style)
        let baseDuration = (isFullExpand ? 0.36 : 0.31) * mult.duration
        let rawBounce = scale < 0.8 ? (isFullExpand ? 0.10 : 0.12) : (isFullExpand ? 0.18 : 0.20)
        return Spring(duration: baseDuration * scale, bounce: min(0.26, rawBounce * mult.bounce))
    }

    /// Fluid opening spring (lively Dynamic-Island buoyant drop-down feel).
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
        let scale = resolvedScale(rhythm: rhythm)
        guard scale > 0 else { return nil }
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
        let scale = resolvedScale(rhythm: rhythm)
        guard scale > 0 else { return nil }
        let mult = styleMultipliers(for: style)
        let rawBounce = scale < 0.8 ? 0.12 : 0.20
        return .spring(duration: 0.28 * mult.duration * scale, bounce: min(0.26, rawBounce * mult.bounce))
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
        let scale = resolvedScale(rhythm: rhythm)
        guard scale > 0 else { return nil }
        let mult = styleMultipliers(for: style)
        let spec = Spring(duration: 0.24 * mult.duration * scale, bounce: 0.0)
        if abs(initialVelocityNormalized) > 0.001 {
            let clamped = max(-14.0, min(14.0, initialVelocityNormalized))
            return .interpolatingSpring(spec, initialVelocity: clamped)
        }
        return .spring(spec)
    }

    /// Lightweight hover wake & sneak peek reveal curve.
    public static func peek(
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring
    ) -> Animation? {
        if reduceMotion {
            return .linear(duration: 0.08)
        }
        let scale = resolvedScale(rhythm: rhythm)
        guard scale > 0 else { return nil }
        let mult = styleMultipliers(for: style)
        let rawBounce = scale < 0.8 ? 0.08 : 0.16
        return .spring(duration: 0.25 * mult.duration * scale, bounce: min(0.22, rawBounce * mult.bounce))
    }

    /// Compartment switch & dynamic content-height breathing curve (supports C¹ swipe release velocity).
    public static func compartmentSwitch(
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        style: IslandMotionStyle = .fluidSpring,
        initialVelocityNormalized: Double = 0
    ) -> Animation? {
        if reduceMotion {
            return .linear(duration: 0.09)
        }
        let scale = resolvedScale(rhythm: rhythm)
        guard scale > 0 else { return nil }
        let mult = styleMultipliers(for: style)
        let rawBounce = scale < 0.8 ? 0.08 : 0.16
        let spec = Spring(duration: 0.27 * mult.duration * scale, bounce: min(0.22, rawBounce * mult.bounce))
        if abs(initialVelocityNormalized) > 0.001 {
            let clamped = max(-14.0, min(14.0, initialVelocityNormalized))
            return .interpolatingSpring(spec, initialVelocity: clamped)
        }
        return .spring(spec)
    }

    /// Interactive gesture-follow perceptual spring (critically damped, low latency, tracks fingers closely without lag).
    public static func interactiveFollow(reduceMotion: Bool) -> Animation? {
        if reduceMotion { return nil }
        let scale = resolvedScale()
        guard scale > 0 else { return nil }
        return .spring(duration: 0.16 * max(0.7, scale), bounce: 0.0)
    }

    /// Subtle liquid-swallow settle impulse when a flying thumbnail lands inside the notch.
    public static func swallowSettle(reduceMotion: Bool) -> Animation? {
        if reduceMotion { return nil }
        let scale = resolvedScale()
        guard scale > 0 else { return nil }
        return .spring(duration: 0.32 * scale, bounce: 0.24)
    }

    /// Dynamic-Island-inspired blur-focus content reveal transition (falls back to clean opacity under Reduce Motion).
    @MainActor
    public static func contentRevealTransition(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion || JadeMotion.currentRhythm == .reduced {
            return .opacity
        }
        return .asymmetric(
            insertion: AnyTransition(.blurReplace)
                .combined(with: .scale(scale: 0.96, anchor: .top))
                .combined(with: .offset(y: -4)),
            removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
        )
    }

    /// Directional slide + blur focus transition matching two-finger horizontal swipe direction (`+1` next, `-1` prev).
    @MainActor
    public static func compartmentSlideTransition(direction: Int, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion || JadeMotion.currentRhythm == .reduced {
            return .opacity
        }
        let offsetX: CGFloat = direction >= 0 ? 18 : -18
        return .asymmetric(
            insertion: AnyTransition(.blurReplace)
                .combined(with: .offset(x: offsetX)),
            removal: .opacity
                .combined(with: .offset(x: -offsetX * 0.65))
        )
    }
}
