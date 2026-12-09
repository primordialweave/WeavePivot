import Foundation

/// Pure-math 2D damped pendulum state for one hanging Golden Weft (`金纬`) card.
/// Zero AppKit / SwiftUI / QuartzCore dependencies so physics convergence and auto-sleep
/// invariants are deterministically verifiable in headless `WeaveCoreTests`.
public struct WeftPendulumState: Sendable, Equatable {
    /// Rotation angle around the top jade clasp anchor, in degrees.
    public var angleDegrees: Double
    /// Angular velocity in degrees per second.
    public var angularVelocity: Double
    /// Subtle vertical silk compliance offset, in points.
    public var offsetY: Double
    /// Vertical velocity in points per second.
    public var velocityY: Double

    public static let rest = WeftPendulumState(
        angleDegrees: 0,
        angularVelocity: 0,
        offsetY: 0,
        velocityY: 0
    )

    public init(
        angleDegrees: Double = 0,
        angularVelocity: Double = 0,
        offsetY: Double = 0,
        velocityY: Double = 0
    ) {
        self.angleDegrees = angleDegrees
        self.angularVelocity = angularVelocity
        self.offsetY = offsetY
        self.velocityY = velocityY
    }
}

/// Symplectic-Euler 2D damped harmonic pendulum solver with automatic kinetic-energy sleep cutoff.
/// Designed to run on-demand at 120Hz ProMotion and immediately converge to exact rest (`0%` idle CPU).
public struct WeftPendulumSolver: Sendable, Equatable {
    /// Angular natural frequency squared (`ω²`). `ω ≈ 14.5 rad/s` yields crisp silk oscillation (~0.43 s period).
    public var angularStiffness: Double
    /// Linear angular damping coefficient (`2 ζ ω`). `ζ ≈ 0.25` yields 2–3 organic oscillations before settling.
    public var angularDamping: Double
    /// Vertical silk compliance stiffness (`ω_y²`).
    public var verticalStiffness: Double
    /// Vertical silk compliance damping (`2 ζ_y ω_y`).
    public var verticalDamping: Double
    /// Soft clamp on pendulum swing angle in degrees to prevent cards from colliding visually.
    public var maxAngleDegrees: Double
    /// Soft clamp on vertical silk bounce in points.
    public var maxOffsetY: Double
    /// Auto-sleep angle threshold in degrees.
    public var restAngleEpsilon: Double
    /// Auto-sleep angular velocity threshold in degrees/sec.
    public var restAngularVelocityEpsilon: Double
    /// Auto-sleep vertical displacement threshold in points.
    public var restOffsetYEpsilon: Double
    /// Auto-sleep vertical velocity threshold in points/sec.
    public var restVelocityYEpsilon: Double

    public static let silkCard = WeftPendulumSolver(
        angularStiffness: 210.0,
        angularDamping: 7.4,
        verticalStiffness: 280.0,
        verticalDamping: 12.0,
        maxAngleDegrees: 10.5,
        maxOffsetY: 6.0,
        restAngleEpsilon: 0.04,
        restAngularVelocityEpsilon: 0.40,
        restOffsetYEpsilon: 0.05,
        restVelocityYEpsilon: 0.45
    )

    public init(
        angularStiffness: Double = 210.0,
        angularDamping: Double = 7.4,
        verticalStiffness: Double = 280.0,
        verticalDamping: Double = 12.0,
        maxAngleDegrees: Double = 10.5,
        maxOffsetY: Double = 6.0,
        restAngleEpsilon: Double = 0.04,
        restAngularVelocityEpsilon: Double = 0.40,
        restOffsetYEpsilon: Double = 0.05,
        restVelocityYEpsilon: Double = 0.45
    ) {
        self.angularStiffness = angularStiffness
        self.angularDamping = angularDamping
        self.verticalStiffness = verticalStiffness
        self.verticalDamping = verticalDamping
        self.maxAngleDegrees = maxAngleDegrees
        self.maxOffsetY = maxOffsetY
        self.restAngleEpsilon = restAngleEpsilon
        self.restAngularVelocityEpsilon = restAngularVelocityEpsilon
        self.restOffsetYEpsilon = restOffsetYEpsilon
        self.restVelocityYEpsilon = restVelocityYEpsilon
    }

    public func isAtRest(_ state: WeftPendulumState) -> Bool {
        abs(state.angleDegrees) <= restAngleEpsilon
            && abs(state.angularVelocity) <= restAngularVelocityEpsilon
            && abs(state.offsetY) <= restOffsetYEpsilon
            && abs(state.velocityY) <= restVelocityYEpsilon
    }

    /// Injects an instantaneous angular and optional vertical impulse into `state`.
    public func applyImpulse(
        to state: inout WeftPendulumState,
        angularVelocityDelta: Double,
        verticalVelocityDelta: Double = 0
    ) {
        state.angularVelocity = Self.clamp(
            state.angularVelocity + angularVelocityDelta,
            limit: maxAngleDegrees * 18.0
        )
        state.velocityY = Self.clamp(
            state.velocityY + verticalVelocityDelta,
            limit: maxOffsetY * 20.0
        )
    }

    /// Advances `state` by `dt` seconds using symplectic Euler integration.
    /// Returns `true` if the card is still in motion, or `false` once snapped cleanly to `.rest`.
    @discardableResult
    public func step(_ state: inout WeftPendulumState, dt rawDeltaTime: TimeInterval) -> Bool {
        guard rawDeltaTime > 0 else { return !isAtRest(state) }
        // Clamp large stalls (e.g. app wake) so explicit integration stays unconditionally stable.
        let clampedDT = min(rawDeltaTime, 1.0 / 30.0)
        // Sub-step if dt exceeds 1/90s so 60Hz and 120Hz displays converge identically.
        let substeps = clampedDT > (1.0 / 90.0) ? 2 : 1
        let dt = clampedDT / Double(substeps)

        for _ in 0..<substeps {
            let angularAccel = -angularStiffness * state.angleDegrees - angularDamping * state.angularVelocity
            state.angularVelocity += angularAccel * dt
            state.angleDegrees += state.angularVelocity * dt

            if abs(state.angleDegrees) > maxAngleDegrees {
                state.angleDegrees = state.angleDegrees > 0 ? maxAngleDegrees : -maxAngleDegrees
                state.angularVelocity *= -0.35
            }

            let verticalAccel = -verticalStiffness * state.offsetY - verticalDamping * state.velocityY
            state.velocityY += verticalAccel * dt
            state.offsetY += state.velocityY * dt

            if abs(state.offsetY) > maxOffsetY {
                state.offsetY = state.offsetY > 0 ? maxOffsetY : -maxOffsetY
                state.velocityY *= -0.30
            }
        }

        if isAtRest(state) {
            state = .rest
            return false
        }
        return true
    }

    private static func clamp(_ value: Double, limit: Double) -> Double {
        guard limit > 0 else { return 0 }
        return min(limit, max(-limit, value))
    }
}
