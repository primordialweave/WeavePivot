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

/// Pure-math 2D rigid-body free-fall state for a detached Golden Weft (`金纬`) card.
/// Zero AppKit / SwiftUI / QuartzCore dependencies so kinematics, C¹ pendulum handoff,
/// Reduce Motion behavior, and finite termination are deterministically verifiable in `WeaveCoreTests`.
public struct WeftFreeFallState: Sendable, Equatable {
    /// Horizontal displacement from the release anchor, in points.
    public var offsetX: Double
    /// Vertical downward displacement from the release anchor, in points (`+y` is downward).
    public var offsetY: Double
    /// Horizontal velocity in points per second.
    public var velocityX: Double
    /// Downward vertical velocity in points per second.
    public var velocityY: Double
    /// Live card rotation angle in degrees.
    public var angleDegrees: Double
    /// Angular tumble velocity in degrees per second.
    public var angularVelocity: Double
    /// Depth-recession scale factor (`1.0` at release tapering smoothly as the card falls away).
    public var scale: Double
    /// Card opacity (`1.0` through the initial drop, dissolving smoothly before panel exit).
    public var opacity: Double
    /// Normalized clasp-recoil progress (`0...1` over the first ~85 ms after release).
    public var claspReleaseProgress: Double
    /// Elapsed simulation time in seconds.
    public var elapsed: TimeInterval
    /// Total free-fall duration in seconds.
    public var duration: TimeInterval
    /// When `true`, skips spatial fall/rotation and runs a short opacity-only fade (`Reduce Motion`).
    public var isReduceMotion: Bool

    public init(
        offsetX: Double = 0,
        offsetY: Double = 0,
        velocityX: Double = 0,
        velocityY: Double = 0,
        angleDegrees: Double = 0,
        angularVelocity: Double = 0,
        scale: Double = 1.0,
        opacity: Double = 1.0,
        claspReleaseProgress: Double = 0,
        elapsed: TimeInterval = 0,
        duration: TimeInterval = 0.48,
        isReduceMotion: Bool = false
    ) {
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.velocityX = velocityX
        self.velocityY = velocityY
        self.angleDegrees = angleDegrees
        self.angularVelocity = angularVelocity
        self.scale = scale
        self.opacity = opacity
        self.claspReleaseProgress = claspReleaseProgress
        self.elapsed = elapsed
        self.duration = duration
        self.isReduceMotion = isReduceMotion
    }
}

/// Symplectic-Euler free-fall kinematics solver for detached Golden Weft cards.
/// Preserves $C^1$ position, angle, and angular momentum from `WeftPendulumState` at clasp release,
/// accelerates downward under real gravity (`y = y₀ + v₀ t + ½ g t²`), and auto-terminates cleanly.
public struct WeftFreeFallSolver: Sendable, Equatable {
    /// Downward gravitational acceleration in points/second².
    public var gravity: Double
    /// Linear horizontal aerodynamic drag coefficient in s⁻¹.
    public var airDragX: Double
    /// Linear angular tumble drag coefficient in s⁻¹.
    public var angularDrag: Double
    /// Instantaneous downward release velocity when the jade clasp pops open (pt/s).
    public var initialDropVelocityY: Double
    /// Subtle asymmetrical tumble torque injected when one corner slips off the clasp (deg/s).
    public var releaseTumbleVelocity: Double
    /// Subtle lateral drift velocity at release (pt/s).
    public var releaseDriftVelocityX: Double
    /// Maximum absolute angular tumble speed (deg/s).
    public var maxAngularVelocity: Double
    /// Normalized progress threshold `[0, 1]` at which smooth quadratic opacity fade begins.
    public var fadeStartProgress: Double
    /// Duration of the initial jade-clasp pop/recoil visual phase in seconds.
    public var claspReleaseDuration: TimeInterval

    public static let silkCard = WeftFreeFallSolver(
        gravity: 3200.0,
        airDragX: 1.35,
        angularDrag: 0.85,
        initialDropVelocityY: 95.0,
        releaseTumbleVelocity: 112.0,
        releaseDriftVelocityX: 34.0,
        maxAngularVelocity: 215.0,
        fadeStartProgress: 0.88,
        claspReleaseDuration: 0.085
    )

    public init(
        gravity: Double = 3200.0,
        airDragX: Double = 1.35,
        angularDrag: Double = 0.85,
        initialDropVelocityY: Double = 95.0,
        releaseTumbleVelocity: Double = 112.0,
        releaseDriftVelocityX: Double = 34.0,
        maxAngularVelocity: Double = 215.0,
        fadeStartProgress: Double = 0.88,
        claspReleaseDuration: TimeInterval = 0.085
    ) {
        self.gravity = gravity
        self.airDragX = airDragX
        self.angularDrag = angularDrag
        self.initialDropVelocityY = initialDropVelocityY
        self.releaseTumbleVelocity = releaseTumbleVelocity
        self.releaseDriftVelocityX = releaseDriftVelocityX
        self.maxAngularVelocity = maxAngularVelocity
        self.fadeStartProgress = fadeStartProgress
        self.claspReleaseDuration = claspReleaseDuration
    }

    /// Constructs the release state with $C^1$ continuity from the card's live hanging pendulum state.
    public func makeInitialState(
        from pendulum: WeftPendulumState,
        plumbAngleDegrees: Double,
        seedSign: Double,
        dropDistance: Double,
        reduceMotion: Bool
    ) -> WeftFreeFallState {
        if reduceMotion {
            return WeftFreeFallState(
                offsetX: 0,
                offsetY: 0,
                velocityX: 0,
                velocityY: 0,
                angleDegrees: 0,
                angularVelocity: 0,
                scale: 1.0,
                opacity: 1.0,
                claspReleaseProgress: 1.0,
                elapsed: 0,
                duration: 0.15,
                isReduceMotion: true
            )
        }

        let sign: Double = seedSign >= 0 ? 1.0 : -1.0
        let initialAngle = min(18.0, max(-18.0, plumbAngleDegrees + pendulum.angleDegrees))
        let v0Y = max(initialDropVelocityY, initialDropVelocityY + max(0, pendulum.velocityY) * 0.65)
        let v0X = (-pendulum.angularVelocity * 0.42) + sign * releaseDriftVelocityX
        let rawOmega = (pendulum.angularVelocity * 0.72) + sign * releaseTumbleVelocity
        let clampedOmega = min(maxAngularVelocity, max(-maxAngularVelocity, rawOmega))

        // Solve ½ g t² + v0Y t = targetDrop for the natural free-fall travel time all the way to screen bottom.
        let targetDrop = max(180.0, dropDistance)
        let g = max(200.0, gravity)
        let discriminant = v0Y * v0Y + 2.0 * g * targetDrop
        let kinematicTime = (-v0Y + sqrt(discriminant)) / g
        let duration = min(1.15, max(0.38, kinematicTime))

        return WeftFreeFallState(
            offsetX: 0,
            offsetY: pendulum.offsetY,
            velocityX: v0X,
            velocityY: v0Y,
            angleDegrees: initialAngle,
            angularVelocity: clampedOmega,
            scale: 1.0,
            opacity: 1.0,
            claspReleaseProgress: 0,
            elapsed: 0,
            duration: duration,
            isReduceMotion: false
        )
    }

    /// Advances `state` by `dt` seconds. Returns `true` while still falling, `false` once finished.
    @discardableResult
    public func step(_ state: inout WeftFreeFallState, dt rawDeltaTime: TimeInterval) -> Bool {
        guard rawDeltaTime > 0 else { return state.elapsed < state.duration && state.opacity > 0.001 }
        let clampedDT = min(rawDeltaTime, 1.0 / 30.0)

        if state.isReduceMotion {
            state.elapsed += clampedDT
            let progress = min(1.0, state.elapsed / max(0.05, state.duration))
            state.opacity = max(0.0, 1.0 - progress)
            state.claspReleaseProgress = 1.0
            return state.elapsed < state.duration && state.opacity > 0.001
        }

        let substeps = clampedDT > (1.0 / 90.0) ? 2 : 1
        let dt = clampedDT / Double(substeps)

        for _ in 0..<substeps {
            state.velocityY += gravity * dt
            state.offsetY += state.velocityY * dt

            let dragFactorX = max(0.0, 1.0 - airDragX * dt)
            state.velocityX *= dragFactorX
            state.offsetX += state.velocityX * dt

            let dragFactorAngular = max(0.0, 1.0 - angularDrag * dt)
            state.angularVelocity *= dragFactorAngular
            state.angleDegrees += state.angularVelocity * dt

            state.elapsed += dt
        }

        let progress = min(1.0, state.elapsed / max(0.05, state.duration))
        state.claspReleaseProgress = min(1.0, state.elapsed / max(0.02, claspReleaseDuration))
        state.scale = 1.0 - 0.08 * progress * progress

        if progress <= fadeStartProgress {
            state.opacity = 1.0
        } else {
            let fadeU = min(1.0, (progress - fadeStartProgress) / max(0.05, 1.0 - fadeStartProgress))
            state.opacity = max(0.0, 1.0 - fadeU * fadeU)
        }

        return state.elapsed < state.duration && state.opacity > 0.001
    }
}
