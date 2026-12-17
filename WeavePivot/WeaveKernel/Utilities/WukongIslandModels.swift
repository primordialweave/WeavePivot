import CoreGraphics
import Foundation
import WeavePluginKit

// MARK: - ADR-029 Four-Layer Orthogonal Wukong Diegetic Statechart (Pure Foundation / BKD-01)

/// Conserved polymorphic transformations of Wukong's Ruyi Jingu Bang (`一棒万象 · 幻耙敛宝`, `ADR-029`).
public enum RuyiPropForm: String, CaseIterable, Sendable, Equatable {
    /// Dormant hairline golden needle resting along the lower notch rim (`定海神针`).
    case dormantNeedle
    /// Awake rim shimmer with twin embossed crimson-gold ferrules (`金箍微舒`).
    case awakeShimmer
    /// Compact search ring framing the Island command input (`金箍搜索环`).
    case searchRing
    /// Expanded horizontal load-bearing beam with twin terminal ferrules (`如意承梁`).
    case expandedFrame
    /// Dual-zone Drop Dock welcoming Nine-Toothed Rake fulcrum (`九齿迎客耙`).
    case fulcrumRake
    /// Plucked golden string resonating with live media playback (`金箍弦歌`).
    case audioWaveString
    /// Vertical warning pillar forming the `"!"` stem in error state (`擎天感叹棒`).
    case pillarBang
    /// Full-width catenary suspension beam supporting Golden Weft cards (`金纬横梁`).
    case goldenWeftBeam
    /// Cross-screen Nine-Toothed Rake shooting out to hook and haul an asset (`九齿钉耙摄物`).
    case nineToothedRake
}

/// Orthogonal gaze target modes for Wukong's spherical Rodrigues eye & head rig (`ADR-029 §10.2`).
public enum WukongGazeMode: Sendable, Equatable {
    case dormantRest
    case pointerTracking
    case searchRowScan(rowIndex: Int, totalRows: Int)
    case fieryGoldenLock(target: CGPoint)
    case mistClosed
}

/// Six core eye temperaments plus non-activating playful micro-reactions (`ADR-029 §10.2`).
public enum WukongTemperament: String, CaseIterable, Sendable, Equatable {
    /// Curved serene closed eyelids (`禅定闭目`: dormant or Mist Shield).
    case zenClosed
    /// Warm celadon-gold alert pupils (`温润警觉`: awake / compact / expanded).
    case calmAlert
    /// Blazing crimson-gold vertical slit pupils + scan aura (`火眼金睛`: drag magnet, rake haul, 3rd poke).
    case fieryGolden
    /// Happy upward crescent eyes (`弯月喜悦`: collect / drop result).
    case joyCrescent
    /// Focused cinnabar warning glare + tightened golden fillet (`朱砂嗔目`: error).
    case cinnabarWarn
    /// Quick double-blink curiosity (`灵动眨眼`: hover / wake).
    case curiousBlink
    /// 1st poke: playful squint with ear bounce (`挤眼抖耳`).
    case playfulSquint
    /// 2nd poke: cheeky single-eye wink + fillet scratch (`单眼俏皮眨`).
    case cheekyWink
    /// Cursor shake: counter-rotating golden spiral eyes (`金星眩晕`).
    case dizzySwirl
    /// Wake-zone idle: relaxed sleepy squint (`打盹哈欠`).
    case yawnStretch
    /// V4.2 Nine-Toothed Rake haul / Tray drop satisfaction (`吞宝满足 ◡ ◡`, `ADR-030`).
    case savorSmile
    /// V4.2 Screen recording / active privacy sentinel (`警觉护法 朱砂金核`, `ADR-030`).
    case sentinelGuard
    /// Music playback vibing with burnished-gold headphones & floating notes (`聆音律动 ♪ ♫`).
    case musicGroove
}

/// Autonomous wake-zone micro-idle gestures (`ADR-029`, strictly suppressed in `dormant` for `0%` idle CPU).
public enum WukongMicroIdleAction: String, CaseIterable, Sendable, Equatable {
    case none
    case earTwitch
    case filletScratch
    case lookAround
    case yawn
}

/// Projected immutable snapshot of all 4 orthogonal Wukong regions for a given Island state.
public struct WukongStageProjection: Sendable, Equatable {
    public let companionMode: IslandCompanionMode
    public let propForm: RuyiPropForm
    public let gazeMode: WukongGazeMode
    public let temperament: WukongTemperament
    /// Active Hair Clone mini-monkeys (`毫毛分身`, capped `0...3`) mirroring running background tasks.
    public let hairCloneCount: Int
    /// Whether the Somersault Cloud (`筋斗云`) base renders under a notchless `detachedCapsule` island.
    public let showsSomersaultCloud: Bool
    /// Whether the Fiery Golden scan cone renders outward from Wukong's eyes.
    public let showsFieryScanCone: Bool

    public init(
        companionMode: IslandCompanionMode,
        propForm: RuyiPropForm,
        gazeMode: WukongGazeMode,
        temperament: WukongTemperament,
        hairCloneCount: Int,
        showsSomersaultCloud: Bool,
        showsFieryScanCone: Bool
    ) {
        self.companionMode = companionMode
        self.propForm = propForm
        self.gazeMode = gazeMode
        self.temperament = temperament
        self.hairCloneCount = hairCloneCount
        self.showsSomersaultCloud = showsSomersaultCloud
        self.showsFieryScanCone = showsFieryScanCone
    }
}

/// Pure kernel mirror of the 6 Weave Island display states (`BKD-01`, decoupled from `StageHosts`).
public enum WukongShellState: String, CaseIterable, Sendable, Equatable {
    case dormant
    case awake
    case compact
    case expanded
    case result
    case error
}

/// Pure deterministic projector mapping Island shell state + transient triggers into `WukongStageProjection`.
public enum WukongStateProjector {
    public static let maxVisibleHairClones = 3

    public static func project(
        state: WukongShellState,
        isDetachedCapsule: Bool,
        companionMode: IslandCompanionMode,
        isDragMagnetActive: Bool,
        activeTasks: Int,
        mistEnabled: Bool,
        isWeftVisible: Bool,
        isHoveringDormant: Bool = false,
        rakeLockTarget: CGPoint? = nil,
        isMediaPlaying: Bool = false,
        searchRowIndex: Int? = nil,
        searchRowCount: Int = 0,
        overrideTemperament: WukongTemperament? = nil
    ) -> WukongStageProjection {
        let clones = companionMode.showsWukongCharacter
            ? min(maxVisibleHairClones, max(0, activeTasks))
            : 0
        let showsCloud = companionMode.showsWukongCharacter && isDetachedCapsule

        // 1. Conserved Ruyi Staff polymorphic form (single-staff conservation law).
        let propForm: RuyiPropForm
        if rakeLockTarget != nil {
            propForm = .nineToothedRake
        } else if isWeftVisible {
            propForm = .goldenWeftBeam
        } else if state == .error {
            propForm = .pillarBang
        } else if isDragMagnetActive {
            propForm = .fulcrumRake
        } else {
            switch state {
            case .dormant:
                propForm = isMediaPlaying ? .audioWaveString : .dormantNeedle
            case .awake:
                propForm = isMediaPlaying ? .audioWaveString : .awakeShimmer
            case .compact:
                propForm = isMediaPlaying ? .audioWaveString : .searchRing
            case .expanded:
                propForm = isMediaPlaying ? .audioWaveString : .expandedFrame
            case .result:
                propForm = isMediaPlaying ? .audioWaveString : .awakeShimmer
            case .error:
                propForm = .pillarBang
            }
        }

        // 2. Gaze target mode.
        let gazeMode: WukongGazeMode
        if let rakeLockTarget {
            gazeMode = .fieryGoldenLock(target: rakeLockTarget)
        } else if mistEnabled {
            gazeMode = .mistClosed
        } else if state == .dormant && !isDragMagnetActive && !isWeftVisible && !isHoveringDormant {
            gazeMode = .dormantRest
        } else if (state == .compact || state == .expanded),
                  let row = searchRowIndex,
                  searchRowCount > 0 {
            gazeMode = .searchRowScan(rowIndex: min(max(0, row), searchRowCount - 1), totalRows: searchRowCount)
        } else {
            gazeMode = .pointerTracking
        }

        // 3. Eye temperament (rake haul & Mist Shield take top priority over transient pokes/dizzy).
        let temperament: WukongTemperament
        if rakeLockTarget != nil || isDragMagnetActive {
            temperament = .fieryGolden
        } else if state == .error {
            temperament = .cinnabarWarn
        } else if mistEnabled {
            temperament = .zenClosed
        } else if let overrideTemperament {
            temperament = overrideTemperament
        } else if state == .result {
            temperament = .joyCrescent
        } else if isMediaPlaying {
            temperament = .musicGroove
        } else if state == .dormant && !isWeftVisible && !isHoveringDormant {
            temperament = .zenClosed
        } else {
            temperament = .calmAlert
        }

        let showsScanCone = companionMode.showsWukongCharacter
            && temperament == .fieryGolden
            && (isDragMagnetActive || rakeLockTarget != nil)

        return WukongStageProjection(
            companionMode: companionMode,
            propForm: propForm,
            gazeMode: gazeMode,
            temperament: temperament,
            hairCloneCount: clones,
            showsSomersaultCloud: showsCloud,
            showsFieryScanCone: showsScanCone
        )
    }
}

// MARK: - Dimension 2 & 3: Semi-Implicit Euler Spring & Spherical Rodrigues Gaze

/// Stable 1D semi-implicit Euler harmonic oscillator (`WEAVE_ISLAND_SPEC.md §10.4`).
/// Substeps large frame deltas (`dt <= 1/120 s`) so 60 Hz and 120 Hz ProMotion converge identically.
public struct WukongSpring1D: Sendable, Equatable {
    public var value: CGFloat
    public var target: CGFloat
    public var velocity: CGFloat
    public var stiffness: CGFloat
    public var damping: CGFloat

    public init(
        value: CGFloat = 0,
        target: CGFloat = 0,
        velocity: CGFloat = 0,
        stiffness: CGFloat,
        damping: CGFloat
    ) {
        self.value = value
        self.target = target
        self.velocity = velocity
        self.stiffness = stiffness
        self.damping = damping
    }

    /// Analytical damping ratio `zeta = d / (2 * sqrt(k))` for unit mass.
    public var dampingRatio: CGFloat {
        guard stiffness > 0 else { return 1 }
        return damping / (2 * sqrt(stiffness))
    }

    /// Natural angular frequency `omega_n = sqrt(k)`.
    public var naturalFrequency: CGFloat {
        guard stiffness > 0 else { return 1 }
        return sqrt(stiffness)
    }

    public var isSettled: Bool {
        isSettled(positionEpsilon: 0.0015, velocityEpsilon: 0.008)
    }

    public func isSettled(positionEpsilon: CGFloat, velocityEpsilon: CGFloat) -> Bool {
        abs(target - value) <= positionEpsilon && abs(velocity) <= velocityEpsilon
    }

    public mutating func snap(to newValue: CGFloat) {
        value = newValue
        target = newValue
        velocity = 0
    }

    public mutating func impulse(_ deltaVelocity: CGFloat) {
        guard deltaVelocity.isFinite else { return }
        velocity += deltaVelocity
    }

    public mutating func step(dt: TimeInterval) {
        guard dt.isFinite, dt > 0 else { return }
        let clampedDt = min(dt, 0.1)
        let maxSubstep: TimeInterval = 1.0 / 120.0
        let steps = max(1, Int(ceil(clampedDt / maxSubstep)))
        let h = CGFloat(clampedDt / Double(steps))

        for _ in 0..<steps {
            let force = stiffness * (target - value) - damping * velocity
            velocity += force * h
            value += velocity * h
        }

        if isSettled {
            value = target
            velocity = 0
        }
    }

    // Finalized First-Principles Spring Presets (`WEAVE_ISLAND_SPEC.md §10.4`)
    public static let shellWidthExpand = WukongSpring1D(stiffness: 360, damping: 28.5)
    public static let shellHeightExpand = WukongSpring1D(stiffness: 315, damping: 22.6)
    public static let shellHeightSwitch = WukongSpring1D(stiffness: 315, damping: 25.6)
    public static let shellWidthCollapse = WukongSpring1D(stiffness: 390, damping: 40.2)
    public static let shellHeightCollapse = WukongSpring1D(stiffness: 420, damping: 42.2)

    public static let eyeGaze = WukongSpring1D(stiffness: 430, damping: 31.0)
    public static let headFollow = WukongSpring1D(stiffness: 205, damping: 20.5)
    public static let jellyQuadrupole = WukongSpring1D(stiffness: 330, damping: 14.5)
    public static let earBounce = WukongSpring1D(stiffness: 310, damping: 15.0)
    public static let tailSway = WukongSpring1D(stiffness: 190, damping: 13.0)
}

/// Spherical Rodrigues gaze projection with eye-lead and 64% delayed head-follow (`WEAVE_ISLAND_SPEC.md §10.4.3`).
public struct WukongSphericalGaze: Sendable, Equatable {
    public static let virtualSphereRadius: CGFloat = 26.0
    public static let headFollowRatio: CGFloat = 0.64

    /// Normalized spherical eye coordinates (`[-1, 1]` horizontal, `[-0.82, 0.88]` vertical).
    public let eyeUnit: CGPoint
    /// Delayed head-turn target (`64%` of eye lead).
    public let headTarget: CGPoint
    /// Perspective foreshortening factor (`cos(theta)` in `[0.72, 1.0]`) applied to outer pupil width.
    public let foreshortening: CGFloat
    /// Head roll tilt in radians (`±7.5°` max).
    public let headTiltRadians: CGFloat

    public static let rest = WukongSphericalGaze(
        eyeUnit: .zero,
        headTarget: .zero,
        foreshortening: 1.0,
        headTiltRadians: 0
    )

    public static func project(from headOrigin: CGPoint, to targetPoint: CGPoint, gain: CGFloat = 1.0) -> WukongSphericalGaze {
        let dx = (targetPoint.x - headOrigin.x) * gain
        let dy = (targetPoint.y - headOrigin.y) * gain
        let distanceScale: CGFloat = 190.0
        let rawX = tanh(dx / distanceScale)
        let rawY = tanh(dy / (distanceScale * 0.85))
        let clampedX = min(1.0, max(-1.0, rawX))
        let clampedY = min(0.88, max(-0.82, rawY))

        let radial = min(1.0, hypot(clampedX, clampedY))
        let theta = radial * (.pi * 0.28)
        let foreshortening = max(0.72, cos(theta))
        let headTarget = CGPoint(x: clampedX * headFollowRatio, y: clampedY * headFollowRatio)
        let tilt = clampedX * (7.5 * .pi / 180.0)

        return WukongSphericalGaze(
            eyeUnit: CGPoint(x: clampedX, y: clampedY),
            headTarget: headTarget,
            foreshortening: foreshortening,
            headTiltRadians: tilt
        )
    }
}

/// 120 Hz ProMotion-safe turning-point cursor shake detector (`HANDOFF.MD §1.1`, `WEAVE_ISLAND_SPEC.md §10.4.3`).
/// Accumulates signed horizontal travel between extremum reversals (`>= 24 pt`) rather than per-frame `dx`,
/// preventing micro-jitter false positives and missing fast 120 Hz sweeps (`4` reversals within `580 ms`, `2.2 s` cooldown).
public struct WukongTurningPointShakeDetector: Sendable, Equatable {
    public var reversalTravelThreshold: CGFloat = 24.0
    public var windowSeconds: TimeInterval = 0.58
    public var requiredReversals: Int = 4
    public var cooldownSeconds: TimeInterval = 2.2

    private var lastX: CGFloat?
    private var extremumX: CGFloat?
    private var currentDirection: Int = 0
    private var reversalTimestamps: [TimeInterval] = []
    private var cooldownUntil: TimeInterval = -Double.greatestFiniteMagnitude

    public init() {}

    public mutating func reset() {
        lastX = nil
        extremumX = nil
        currentDirection = 0
        reversalTimestamps.removeAll()
    }

    public mutating func ingest(x: CGFloat, timestamp: TimeInterval) -> Bool {
        guard x.isFinite, timestamp.isFinite else { return false }
        guard let prevX = lastX, let anchorX = extremumX else {
            lastX = x
            extremumX = x
            return false
        }

        // Gap > window resets stale stroke state cleanly.
        if let latest = reversalTimestamps.last, timestamp - latest > windowSeconds * 1.5 {
            reversalTimestamps.removeAll()
            currentDirection = 0
            extremumX = prevX
        }

        let stepDx = x - prevX
        lastX = x
        if abs(stepDx) < 0.25 {
            return false
        }

        if currentDirection == 0 {
            let travel = x - anchorX
            if abs(travel) >= reversalTravelThreshold {
                currentDirection = travel > 0 ? 1 : -1
                extremumX = x
            }
            return false
        }

        if (currentDirection > 0 && x > anchorX) || (currentDirection < 0 && x < anchorX) {
            extremumX = x
            return false
        }

        let reversalTravel = abs(x - anchorX)
        if reversalTravel >= reversalTravelThreshold {
            currentDirection = -currentDirection
            extremumX = x
            reversalTimestamps.append(timestamp)
            reversalTimestamps.removeAll { timestamp - $0 > windowSeconds }

            if timestamp >= cooldownUntil && reversalTimestamps.count >= requiredReversals {
                cooldownUntil = timestamp + cooldownSeconds
                reversalTimestamps.removeAll()
                return true
            }
        }
        return false
    }
}

/// Non-activating 3-poke escalation tracker (`1 -> playfulSquint`, `2 -> cheekyWink`, `3+ -> fieryGolden` + backflip).
public struct WukongPokeTracker: Sendable, Equatable {
    public struct Reaction: Sendable, Equatable {
        public let streak: Int
        public let temperament: WukongTemperament
        public let triggersBackflip: Bool
        public let holdDuration: TimeInterval
    }

    public var streakWindowSeconds: TimeInterval = 1.6
    private(set) public var streak: Int = 0
    private var lastPokeTimestamp: TimeInterval = -Double.greatestFiniteMagnitude

    public init() {}

    public mutating func reset() {
        streak = 0
        lastPokeTimestamp = -Double.greatestFiniteMagnitude
    }

    public mutating func registerPoke(at timestamp: TimeInterval) -> Reaction {
        if timestamp - lastPokeTimestamp <= streakWindowSeconds {
            streak += 1
        } else {
            streak = 1
        }
        lastPokeTimestamp = timestamp

        switch streak {
        case 1:
            return Reaction(streak: 1, temperament: .playfulSquint, triggersBackflip: false, holdDuration: 1.35)
        case 2:
            return Reaction(streak: 2, temperament: .cheekyWink, triggersBackflip: false, holdDuration: 1.45)
        default:
            streak = 0
            return Reaction(streak: 3, temperament: .fieryGolden, triggersBackflip: true, holdDuration: 1.65)
        }
    }
}

// MARK: - Dimension 1: Five-Beat Martial Nine-Toothed Rake Kinematics (`SIG-02`, `WEAVE_ISLAND_SPEC.md §10.4.1`)

/// Volume-conserving orthogonal swallow deltas (`WEAVE_ISLAND_SPEC.md §10.4.2`).
public enum WukongLiquidSwallowSpec {
    public static let receptiveHeightDelta: CGFloat = 4.2
    public static let receptiveWidthDelta: CGFloat = -5.0
    public static let impactHeightDelta: CGFloat = -3.8
    public static let impactWidthDelta: CGFloat = 7.4
}

/// Pure 5-beat martial kinematics for Zhu Bajie's Nine-Toothed Rake morphed from Wukong's Ruyi Staff (`SIG-02`).
/// Note: Classic `ReturnFlightSpec` (`<= 400 ms`) remains untouched for `.classic` mode compatibility;
/// `WukongRakeFlightSpec` drives `.wukong` and `.goldenZen` companion collect animations (`1.15 s`).
public struct WukongRakeFlightSpec: Sendable, Equatable {
    public enum Beat: String, CaseIterable, Sendable, Equatable {
        /// `0.000 ... 0.048` (`~55 ms`): `-6.5 pt` shoulder recoil before firing.
        case windUpRecoil
        /// `0.048 ... 0.285` (`~273 ms`): quintic whip-out `1 - (1-p)^3.15` & center-out 9-tine sprout (`+6.5%` lock overshoot).
        case whipExtendAndSprout
        /// `0.285 ... 0.415` (`~150 ms`): `+8.4 pt` bite sink into `70 ms` hit-stop clamp + 9 golden sparks.
        case clampHitStop
        /// `0.415 ... 0.575` (`~184 ms`): monotonic `p^0.68` tension + `6.4 pt` bronze-rod string harmonics + `4.8%` creep.
        case tautLinePluck
        /// `0.575 ... 1.000` (`~488 ms`): `C^1` breakaway quadratic heavy haul, `-25 pt` load bow, 9 wind streaks, tine fold.
        case breakawayHeavyHaul
    }

    public struct Sample: Sendable, Equatable {
        public let beat: Beat
        public let anchorPoint: CGPoint
        public let rakeHeadPoint: CGPoint
        public let shaftAngleRadians: CGFloat
        public let shaftNormalBow: CGFloat
        /// 9 tine extension ratios (`0...1.065`), symmetric outward from center tine index `4`.
        public let tineExtensions: [CGFloat]
        public let earRingSwingRadians: CGFloat
        public let assetPoint: CGPoint
        public let assetScale: CGFloat
        public let assetTiltRadians: CGFloat
        public let assetOpacity: Double
        /// `0...1` during `clampHitStop` for 9-point golden clamp sparks; `nil` outside beat 3.
        public let sparkProgress: CGFloat?
        /// `0...1` during `breakawayHeavyHaul` for 9 golden-celadon wind streaks.
        public let windStreakIntensity: CGFloat
    }

    public static let duration: TimeInterval = 1.15
    public static let receptiveLeadSeconds: TimeInterval = 0.14
    public static let tineCount: Int = 9

    public static let windUpEnd: CGFloat = 0.048
    public static let whipExtendEnd: CGFloat = 0.285
    public static let clampHitStopEnd: CGFloat = 0.415
    public static let tautPluckEnd: CGFloat = 0.575

    public let islandAnchor: CGPoint
    public let assetOrigin: CGPoint

    public init(islandAnchor: CGPoint, assetOrigin: CGPoint) {
        self.islandAnchor = islandAnchor
        self.assetOrigin = assetOrigin
    }

    /// Strict `[0, 1]` clamp preventing IEEE-754 negative-zero (`-4.44e-16`) fractional `pow` `NaN` (`HANDOFF.MD §1.1`).
    @inline(__always)
    public static func clampedUnit(_ x: CGFloat) -> CGFloat {
        guard x.isFinite else { return 0 }
        return min(1.0, max(0.0, x))
    }

    @inline(__always)
    private static func safePow(_ base: CGFloat, _ exponent: CGFloat) -> CGFloat {
        CGFloat(pow(Double(clampedUnit(base)), Double(exponent)))
    }

    public func sample(at rawProgress: CGFloat) -> Sample {
        let u = Self.clampedUnit(rawProgress)
        let dx = assetOrigin.x - islandAnchor.x
        let dy = assetOrigin.y - islandAnchor.y
        let dist = max(1.0, hypot(dx, dy))
        let dirX = dx / dist
        let dirY = dy / dist
        let shaftAngle = atan2(dy, dx)

        let beat: Beat
        var reachDistance: CGFloat = 0
        var shaftBow: CGFloat = 0
        var earRingSwing: CGFloat = 0
        var assetReachDistance: CGFloat = dist
        var assetScale: CGFloat = 1.0
        var assetTilt: CGFloat = 0
        var assetOpacity: Double = 1.0
        var sparkProgress: CGFloat? = nil
        var windStreak: CGFloat = 0
        var tineSproutPhase: CGFloat = 0
        var tineFoldMultiplier: CGFloat = 1.0

        if u < Self.windUpEnd {
            beat = .windUpRecoil
            let p = Self.clampedUnit(u / Self.windUpEnd)
            let recoil = sin(.pi * p) * 6.5
            reachDistance = -recoil
            tineSproutPhase = 0.08 * p
            assetScale = 1.0
        } else if u < Self.whipExtendEnd {
            beat = .whipExtendAndSprout
            let p = Self.clampedUnit((u - Self.windUpEnd) / (Self.whipExtendEnd - Self.windUpEnd))
            let whip = 1.0 - Self.safePow(1.0 - p, 3.15)
            reachDistance = whip * dist
            shaftBow = sin(.pi * p) * 7.5
            earRingSwing = -0.34 * sin(.pi * p)
            tineSproutPhase = Self.clampedUnit((p - 0.14) / 0.86)
        } else if u < Self.clampHitStopEnd {
            beat = .clampHitStop
            let p = Self.clampedUnit((u - Self.whipExtendEnd) / (Self.clampHitStopEnd - Self.whipExtendEnd))
            // First 46% sinks +8.4 pt into the target, remaining ~70 ms holds locked hit-stop clamp.
            let bite: CGFloat
            if p < 0.46 {
                let bp = Self.clampedUnit(p / 0.46)
                bite = sin(.pi * 0.5 * bp) * 8.4
            } else {
                let settleP = Self.clampedUnit((p - 0.46) / 0.54)
                bite = 8.4 * (1.0 - 0.38 * settleP)
            }
            reachDistance = dist + bite
            assetReachDistance = dist + bite * 0.42
            assetScale = 1.0 - 0.09 * sin(.pi * min(1.0, p * 1.3))
            assetTilt = -0.065 * sin(.pi * p)
            earRingSwing = 0.28 * sin(p * .pi * 2.5) * (1.0 - 0.45 * p)
            tineSproutPhase = 1.0
            sparkProgress = p
        } else if u < Self.tautPluckEnd {
            beat = .tautLinePluck
            let p = Self.clampedUnit((u - Self.clampHitStopEnd) / (Self.tautPluckEnd - Self.clampHitStopEnd))
            let tension = Self.safePow(p, 0.68)
            let creep = 0.048 * tension
            reachDistance = dist * (1.0 - creep)
            assetReachDistance = reachDistance
            // Decaying 2.5-cycle bronze-rod string harmonic (`6.4 pt` amplitude).
            let envelope = sin(.pi * p) * (1.0 - 0.35 * p)
            shaftBow = 6.4 * sin(p * .pi * 5.0) * envelope
            earRingSwing = 0.24 * cos(p * .pi * 4.0) * envelope
            assetScale = 0.94 - 0.04 * tension
            assetTilt = 0.05 * sin(p * .pi * 3.0)
            tineSproutPhase = 1.0
        } else {
            beat = .breakawayHeavyHaul
            let p = Self.clampedUnit((u - Self.tautPluckEnd) / (1.0 - Self.tautPluckEnd))
            // C^1 continuous breakaway blending initial creep velocity v0 = 0.22 into quadratic heavy haul.
            let v0: CGFloat = 0.22
            let accelWeight = 1.0 - v0
            let haulFraction = Self.clampedUnit(v0 * p + accelWeight * p * p)
            let remaining = (1.0 - 0.048) * (1.0 - haulFraction)
            reachDistance = dist * remaining
            assetReachDistance = reachDistance

            // Heavy parabolic load bow (`-25 pt` peak) releasing smoothly into arrival.
            let bowRelease = p > 0.60
                ? Self.safePow(1.0 - (p - 0.60) / 0.40, 1.65)
                : 1.0
            shaftBow = -25.0 * sin(.pi * min(1.0, p * 1.08)) * bowRelease
            earRingSwing = 0.32 * sin(.pi * p)
            windStreak = sin(.pi * Self.clampedUnit((p - 0.04) / 0.88))

            // Tines fold cleanly over the final 36% before entering the notch rim.
            if p > 0.64 {
                let foldP = Self.clampedUnit((p - 0.64) / 0.36)
                tineFoldMultiplier = 1.0 - 0.82 * foldP * foldP
            }
            tineSproutPhase = 1.0

            // Asset shrinks smoothly into swallow pearl in final 28%.
            assetScale = max(0.16, 0.90 - 0.72 * Self.safePow(p, 1.45))
            assetTilt = -0.11 * sin(.pi * p)
            if p > 0.78 {
                let fadeP = Self.clampedUnit((p - 0.78) / 0.22)
                assetOpacity = Double(1.0 - 0.85 * fadeP)
            }
        }

        let tines: [CGFloat] = (0..<Self.tineCount).map { idx in
            let ringOrder = CGFloat(abs(idx - 4)) / 4.0 // 0 at center tine 4, 1 at outer tines 0 & 8
            if tineSproutPhase <= 0 {
                return 0
            }
            let delay = ringOrder * 0.34
            let local = Self.clampedUnit((tineSproutPhase - delay) / max(0.01, 1.0 - delay))
            // Snappy springy lock overshoot (+6.5%) settling to 1.0 at local == 1.0 during clamp/haul.
            let overshoot: CGFloat = beat == .whipExtendAndSprout
                ? (local + 0.065 * sin(.pi * local))
                : 1.0
            return max(0, overshoot * tineFoldMultiplier)
        }

        let headPoint = CGPoint(
            x: islandAnchor.x + dirX * reachDistance,
            y: islandAnchor.y + dirY * reachDistance
        )
        let assetPoint = CGPoint(
            x: islandAnchor.x + dirX * assetReachDistance,
            y: islandAnchor.y + dirY * assetReachDistance
        )

        return Sample(
            beat: beat,
            anchorPoint: islandAnchor,
            rakeHeadPoint: headPoint,
            shaftAngleRadians: shaftAngle,
            shaftNormalBow: shaftBow,
            tineExtensions: tines,
            earRingSwingRadians: earRingSwing,
            assetPoint: assetPoint,
            assetScale: assetScale,
            assetTiltRadians: assetTilt,
            assetOpacity: assetOpacity,
            sparkProgress: sparkProgress,
            windStreakIntensity: windStreak
        )
    }
}

// MARK: - Dimension 4: Golden Weft Coupled Catenary Pendulums (`WEAVE_ISLAND_SPEC.md §10.4.4`)

/// Coupled harmonic pendulum bank for cards hanging along Wukong's Ruyi Golden Weft cord.
public struct WukongWeftPendulumBank: Sendable, Equatable {
    public static let stiffness: CGFloat = 148.0
    public static let damping: CGFloat = 8.4
    public static let neighborCoupling: CGFloat = 0.28
    public static let brushCooldownSeconds: TimeInterval = 0.18
    public static let maxAngleRadians: CGFloat = 14.0 * .pi / 180.0
    public static let maxBrushImpulse: CGFloat = 0.26
    public static let velocityToImpulseScale: CGFloat = 0.00056

    private var springs: [UUID: WukongSpring1D] = [:]
    private var lastBrushTimestamp: [UUID: TimeInterval] = [:]

    public init() {}

    /// Analytical tangent plumb angle (radians) along the parabolic Golden Weft cord `y = ropeTop + 4 * sag * f * (1 - f)`.
    public static func catenaryPlumbAngleRadians(x: CGFloat, width: CGFloat, sag: CGFloat, flat: Bool = false) -> CGFloat {
        guard !flat, width > 1, sag > 0 else { return 0 }
        let f = min(1.0, max(0.0, x / width))
        let dyDx = 4.0 * sag * (1.0 - 2.0 * f) / width
        // Modulated to 38% so cards hang with realistic gravity counter-torque under their top jade pin.
        return atan(dyDx) * 0.38
    }

    public var isSettled: Bool {
        springs.values.allSatisfy { $0.isSettled(positionEpsilon: 0.0012, velocityEpsilon: 0.006) }
    }

    public func angleRadians(for id: UUID) -> CGFloat {
        let raw = springs[id]?.value ?? 0
        return min(Self.maxAngleRadians, max(-Self.maxAngleRadians, raw))
    }

    public mutating func syncVisibleIDs(_ orderedIDs: [UUID]) {
        let valid = Set(orderedIDs)
        springs = springs.filter { valid.contains($0.key) }
        lastBrushTimestamp = lastBrushTimestamp.filter { valid.contains($0.key) }
        for id in orderedIDs where springs[id] == nil {
            springs[id] = WukongSpring1D(stiffness: Self.stiffness, damping: Self.damping)
        }
    }

    /// Applies a deduplicated directional wind-brush impulse (`180 ms` shared cooldown) to `id`
    /// and transmits `28%` coupled rope impulse to immediate left/right neighbors.
    @discardableResult
    public mutating func brushCard(
        id: UUID,
        orderedIDs: [UUID],
        horizontalVelocityPtPerSec: CGFloat,
        timestamp: TimeInterval,
        gain: CGFloat = 1.0
    ) -> Bool {
        guard horizontalVelocityPtPerSec.isFinite, timestamp.isFinite else { return false }
        if let prev = lastBrushTimestamp[id], timestamp - prev < Self.brushCooldownSeconds {
            return false
        }
        syncVisibleIDs(orderedIDs)
        let angularDisplacement = min(
            Self.maxBrushImpulse,
            max(-Self.maxBrushImpulse, horizontalVelocityPtPerSec * Self.velocityToImpulseScale * gain)
        )
        guard abs(angularDisplacement) >= 0.012 else { return false }
        lastBrushTimestamp[id] = timestamp

        // Convert target angular deflection into initial harmonic velocity `deltaV = omega_n * deltaTheta`.
        let omega = sqrt(Self.stiffness)
        let primaryDeltaV = angularDisplacement * omega
        springs[id, default: WukongSpring1D(stiffness: Self.stiffness, damping: Self.damping)].impulse(primaryDeltaV)

        if let index = orderedIDs.firstIndex(of: id) {
            let neighborDeltaV = primaryDeltaV * Self.neighborCoupling
            if index > 0 {
                let leftID = orderedIDs[index - 1]
                springs[leftID]?.impulse(neighborDeltaV)
            }
            if index + 1 < orderedIDs.count {
                let rightID = orderedIDs[index + 1]
                springs[rightID]?.impulse(neighborDeltaV)
            }
        }
        return true
    }

    /// Plucks the Golden Weft cord when a new asset hangs onto the weft.
    public mutating func pluckArrival(targetID: UUID?, orderedIDs: [UUID], gain: CGFloat = 1.0) {
        syncVisibleIDs(orderedIDs)
        let omega = sqrt(Self.stiffness)
        let anchorIndex = targetID.flatMap { orderedIDs.firstIndex(of: $0) } ?? max(0, orderedIDs.count - 1)
        for (idx, id) in orderedIDs.enumerated() {
            let dist = abs(idx - anchorIndex)
            let attenuation = pow(0.55, CGFloat(dist))
            let sign: CGFloat = (idx >= anchorIndex) ? 1.0 : -1.0
            springs[id]?.impulse(sign * 0.085 * attenuation * gain * omega)
        }
    }

    public mutating func step(dt: TimeInterval) {
        guard !springs.isEmpty else { return }
        for key in Array(springs.keys) {
            springs[key]?.step(dt: dt)
        }
    }

    public mutating func reset() {
        springs.removeAll()
        lastBrushTimestamp.removeAll()
    }
}

// MARK: - V4.2 Ten-State Black-Gold Procedural Wukong Micro-Rig & Bento Drag Physics (`ADR-030`)

/// Semantic Live Activity hint projected from active transient pulses & live wings into Wukong's expression (`ADR-034`).
public enum WukongLiveActivityHint: String, CaseIterable, Sendable, Equatable {
    case focusClock
    case acoustic
    case acousticMuted
    case downloadFlow
    case charging
    case lowBattery
    case sentinel
    case headset
    case network
    case networkOffline
    case display
    case focusQuiet
    case inputSwitch
    case externalDrive
    case agentWorking
    case agentAttention
    case sunBright
    case keyGlow
}

/// Synchronized procedural Wukong expressions shared by the Top-Left Collar Visor (`金箍火眼`)
/// and the `1 × 1` `灵猴化身` Bento widget (`WEAVE_ISLAND_SPEC.md §11.3`, `ADR-034`).
public enum WukongVisorExpression: String, CaseIterable, Sendable, Equatable, Identifiable {
    /// 1. 灵台澄明 — warm champagne-gold pupils with spherical cursor parallax.
    case calm
    /// 2. 喜笑颜开 (`⌒ ⌒`) — upward golden crescent arcs + lifted fillet + star sparks.
    case joy
    /// 3. 火眼洞悉 (`\ /`) — slanted heroic brows + molten vertical slit pupils + golden corona.
    case fiery
    /// 4. 狡黠挤眼 (`> ●`) — left chevron wink + `6°` fillet tilt.
    case wink
    /// 5. 好奇凝视 — `1.28×` dilated pupils leaning toward hovered/dragged items.
    case curious
    /// 6. 吞宝满足 (`◡ ◡`) — downward closed-eye smile + gentle nod after Rake collect / Tray drop.
    case savor
    /// 7. 紧箍微眩 (`@ @`) — tightened golden fillet + counter-rotating golden ring eyes.
    case dizzy
    /// 8. 瞌睡打盹 (`– –`) — half-lidded serene breathing eyelids on idle.
    case doze
    /// 9. 警觉护法 — cinnabar-amber core lock, zero-blink guard during camera/mic/recording/alert.
    case sentinel
    /// 10. 大圣翻天 — 360° 3D somersault backflip + hair-clone golden sparks on 3-poke combo.
    case backflip
    /// 11. 聆音律动 — sculpted ink-nephrite & gold headphones + relaxed humming smile + floating golden notes during music playback.
    case groove
    /// 12. 凝神司时 — focused chrono gaze + mini champagne-gold hourglass crest during Pomodoro/timer/stopwatch.
    case focusClock
    /// 13. 顺风听音 — perked ears + twin golden soundwave arcs during volume adjustment & audio route change.
    case acoustic
    /// 14. 掩耳静听 — tucked ears + calm quiet eyes + cinnabar-gold mute cross when output or mic is muted.
    case acousticMuted
    /// 15. 袖里纳流 — expectant gaze + cascading celadon-gold stream arrow during active browser downloads.
    case downloadFlow
    /// 16. 蓄雷充盈 — energized eyes + emerald-gold lightning crest while charging / plugged in.
    case charging
    /// 17. 倦息告急 — heavy drooping lids + weary ears + cinnabar low-power drop on low battery alert.
    case lowBattery
    /// 18. 玉耳合鸣 — joyful crescent eyes + sky-gold wireless earbuds with outward pairing ripples.
    case headsetConnect
    /// 19. 灵网通脉 — luminous sky-jade eyes + perked ears + staggered radiating Wi-Fi/VPN signal arcs.
    case networkPulse
    /// 20. 断脉寻讯 — scanning cinnabar-amber eyes + worried brows + pulsing broken signal slash.
    case networkOffline
    /// 21. 双境开瞳 — bright dual-glint eyes + animated sliding secondary display frame sigil.
    case displayLink
    /// 22. 玄月入定 — serene closed zen eyes + lavender-gold aura + rocking crescent moon & twinkling star.
    case focusQuiet
    /// 23. 文心切韵 — lively brow flick + luminous sky-gold eyes + animated switching glyph glint.
    case inputSwitch
    /// 24. 行匣纳藏 — eager sparkling sky eyes + rising golden eject/mount chevron sigil.
    case externalDrive
    /// 25. 灵猴炼码 — focused violet-gold coding eyes + orbiting golden code bracket runes (`< >`).
    case agentWorking
    /// 26. 待命请示 — alert amber-gold eyes + raised brow + pulsing amber attention chime beacon.
    case agentAttention
    /// 27. 金睛映日 — radiant molten-gold eyes + perked sunlit brow + rotating golden sunbeam crest during display brightness change.
    case sunBright
    /// 28. 键辉点星 — warm glowing amber eyes + subtle nod + rising key-bar backlight rays during keyboard backlight change.
    case keyGlow

    public var id: String { rawValue }

    /// True when this Live Activity expression drives continuous event-driven VSync micro-animation
    /// while visible (hibernates at `0 fps` when idle, occluded, asleep, Low Power Mode, or Reduce Motion).
    public var hasContinuousLiveAnimation: Bool {
        switch self {
        case .groove, .focusClock, .acoustic, .acousticMuted, .downloadFlow, .charging, .lowBattery, .sentinel,
             .headsetConnect, .networkPulse, .networkOffline, .displayLink, .focusQuiet,
             .inputSwitch, .externalDrive, .agentWorking, .agentAttention, .sunBright, .keyGlow:
            true
        default:
            false
        }
    }

    public var moodTitleKey: String {
        switch self {
        case .calm: "island.v4.mood.calm"
        case .joy: "island.v4.mood.joy"
        case .fiery: "island.v4.mood.fiery"
        case .wink: "island.v4.mood.wink"
        case .curious: "island.v4.mood.curious"
        case .savor: "island.v4.mood.savor"
        case .dizzy: "island.v4.mood.dizzy"
        case .doze: "island.v4.mood.doze"
        case .sentinel: "island.v4.mood.sentinel"
        case .backflip: "island.v4.mood.backflip"
        case .groove: "island.v4.mood.groove"
        case .focusClock: "island.v4.mood.focusClock"
        case .acoustic: "island.v4.mood.acoustic"
        case .acousticMuted: "island.v4.mood.acousticMuted"
        case .downloadFlow: "island.v4.mood.downloadFlow"
        case .charging: "island.v4.mood.charging"
        case .lowBattery: "island.v4.mood.lowBattery"
        case .headsetConnect: "island.v4.mood.headsetConnect"
        case .networkPulse: "island.v4.mood.networkPulse"
        case .networkOffline: "island.v4.mood.networkOffline"
        case .displayLink: "island.v4.mood.displayLink"
        case .focusQuiet: "island.v4.mood.focusQuiet"
        case .inputSwitch: "island.v4.mood.inputSwitch"
        case .externalDrive: "island.v4.mood.externalDrive"
        case .agentWorking: "island.v4.mood.agentWorking"
        case .agentAttention: "island.v4.mood.agentAttention"
        case .sunBright: "island.v4.mood.sunBright"
        case .keyGlow: "island.v4.mood.keyGlow"
        }
    }

    public var rigTarget: WukongMicroRigTarget {
        switch self {
        case .calm:
            return WukongMicroRigTarget(
                filletLiftPt: 0,
                filletTightness: 0,
                filletTiltDegrees: 0,
                browSlantDegrees: 0,
                upperLidClosure: 0,
                eyeArcCurvature: 0,
                pupilScale: 1.0,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.14,
                cinnabarCore: 0
            )
        case .joy:
            return WukongMicroRigTarget(
                filletLiftPt: -1.8,
                filletTightness: -0.04,
                filletTiltDegrees: 0,
                browSlantDegrees: -6,
                upperLidClosure: 0.92,
                eyeArcCurvature: 1.0,
                pupilScale: 1.0,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.42,
                cinnabarCore: 0
            )
        case .fiery:
            return WukongMicroRigTarget(
                filletLiftPt: 0.6,
                filletTightness: 0.08,
                filletTiltDegrees: 0,
                browSlantDegrees: 16,
                upperLidClosure: 0.08,
                eyeArcCurvature: 0,
                pupilScale: 1.08,
                pupilSlitRatio: 0.42,
                leftChevronWink: 0,
                coronaIntensity: 0.95,
                cinnabarCore: 0.35
            )
        case .wink:
            return WukongMicroRigTarget(
                filletLiftPt: -0.8,
                filletTightness: 0,
                filletTiltDegrees: 6.5,
                browSlantDegrees: -4,
                upperLidClosure: 0,
                eyeArcCurvature: 0,
                pupilScale: 1.06,
                pupilSlitRatio: 1.0,
                leftChevronWink: 1.0,
                coronaIntensity: 0.30,
                cinnabarCore: 0
            )
        case .curious:
            return WukongMicroRigTarget(
                filletLiftPt: -1.4,
                filletTightness: -0.05,
                filletTiltDegrees: 3.5,
                browSlantDegrees: -8,
                upperLidClosure: 0,
                eyeArcCurvature: 0,
                pupilScale: 1.28,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.34,
                cinnabarCore: 0
            )
        case .savor:
            return WukongMicroRigTarget(
                filletLiftPt: 1.1,
                filletTightness: -0.02,
                filletTiltDegrees: 0,
                browSlantDegrees: -5,
                upperLidClosure: 0.95,
                eyeArcCurvature: -1.0,
                pupilScale: 0.92,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.28,
                cinnabarCore: 0
            )
        case .dizzy:
            return WukongMicroRigTarget(
                filletLiftPt: 0.8,
                filletTightness: 0.14,
                filletTiltDegrees: -8.0,
                browSlantDegrees: -10,
                upperLidClosure: 0,
                eyeArcCurvature: 0,
                pupilScale: 1.12,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.45,
                cinnabarCore: 0.15
            )
        case .doze:
            return WukongMicroRigTarget(
                filletLiftPt: 1.2,
                filletTightness: -0.04,
                filletTiltDegrees: -2.0,
                browSlantDegrees: -3,
                upperLidClosure: 0.78,
                eyeArcCurvature: -0.35,
                pupilScale: 0.88,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.06,
                cinnabarCore: 0
            )
        case .sentinel:
            return WukongMicroRigTarget(
                filletLiftPt: 0.4,
                filletTightness: 0.10,
                filletTiltDegrees: 0,
                browSlantDegrees: 11,
                upperLidClosure: 0.04,
                eyeArcCurvature: 0,
                pupilScale: 1.05,
                pupilSlitRatio: 0.62,
                leftChevronWink: 0,
                coronaIntensity: 0.72,
                cinnabarCore: 1.0
            )
        case .backflip:
            return WukongMicroRigTarget(
                filletLiftPt: -2.2,
                filletTightness: 0.06,
                filletTiltDegrees: 0,
                browSlantDegrees: 14,
                upperLidClosure: 0,
                eyeArcCurvature: 0.6,
                pupilScale: 1.18,
                pupilSlitRatio: 0.55,
                leftChevronWink: 0,
                coronaIntensity: 1.0,
                cinnabarCore: 0.25
            )
        case .groove:
            return WukongMicroRigTarget(
                filletLiftPt: -0.9,
                filletTightness: -0.02,
                filletTiltDegrees: 4.5,
                browSlantDegrees: -6,
                upperLidClosure: 0.86,
                eyeArcCurvature: 0.72,
                pupilScale: 0.96,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.48,
                cinnabarCore: 0
            )
        case .focusClock:
            return WukongMicroRigTarget(
                filletLiftPt: -0.3,
                filletTightness: 0.04,
                filletTiltDegrees: 0,
                browSlantDegrees: 6,
                upperLidClosure: 0.14,
                eyeArcCurvature: 0,
                pupilScale: 1.06,
                pupilSlitRatio: 0.88,
                leftChevronWink: 0,
                coronaIntensity: 0.44,
                cinnabarCore: 0
            )
        case .acoustic:
            return WukongMicroRigTarget(
                filletLiftPt: -1.2,
                filletTightness: -0.03,
                filletTiltDegrees: 3.0,
                browSlantDegrees: -5,
                upperLidClosure: 0,
                eyeArcCurvature: 0,
                pupilScale: 1.14,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.48,
                cinnabarCore: 0
            )
        case .acousticMuted:
            return WukongMicroRigTarget(
                filletLiftPt: 0.6,
                filletTightness: 0.03,
                filletTiltDegrees: -2.5,
                browSlantDegrees: 4,
                upperLidClosure: 0.72,
                eyeArcCurvature: 0,
                pupilScale: 0.92,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.24,
                cinnabarCore: 0.35
            )
        case .downloadFlow:
            return WukongMicroRigTarget(
                filletLiftPt: -0.7,
                filletTightness: -0.02,
                filletTiltDegrees: 2.0,
                browSlantDegrees: -4,
                upperLidClosure: 0,
                eyeArcCurvature: 0,
                pupilScale: 1.15,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.46,
                cinnabarCore: 0
            )
        case .charging:
            return WukongMicroRigTarget(
                filletLiftPt: -1.5,
                filletTightness: -0.04,
                filletTiltDegrees: 2.5,
                browSlantDegrees: -7,
                upperLidClosure: 0,
                eyeArcCurvature: 0.2,
                pupilScale: 1.16,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.60,
                cinnabarCore: 0
            )
        case .lowBattery:
            return WukongMicroRigTarget(
                filletLiftPt: 1.4,
                filletTightness: 0.04,
                filletTiltDegrees: -4.0,
                browSlantDegrees: -8,
                upperLidClosure: 0.52,
                eyeArcCurvature: -0.25,
                pupilScale: 0.90,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.50,
                cinnabarCore: 0.74
            )
        case .headsetConnect:
            return WukongMicroRigTarget(
                filletLiftPt: -1.4,
                filletTightness: -0.04,
                filletTiltDegrees: 3.8,
                browSlantDegrees: -6,
                upperLidClosure: 0.92,
                eyeArcCurvature: 0.96,
                pupilScale: 1.08,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.52,
                cinnabarCore: 0
            )
        case .networkPulse:
            return WukongMicroRigTarget(
                filletLiftPt: -1.0,
                filletTightness: -0.03,
                filletTiltDegrees: 3.0,
                browSlantDegrees: -5,
                upperLidClosure: 0,
                eyeArcCurvature: 0.15,
                pupilScale: 1.12,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.44,
                cinnabarCore: 0
            )
        case .networkOffline:
            return WukongMicroRigTarget(
                filletLiftPt: 0.9,
                filletTightness: 0.05,
                filletTiltDegrees: -3.2,
                browSlantDegrees: 10,
                upperLidClosure: 0,
                eyeArcCurvature: -0.15,
                pupilScale: 0.96,
                pupilSlitRatio: 0.88,
                leftChevronWink: 0,
                coronaIntensity: 0.48,
                cinnabarCore: 0.82
            )
        case .displayLink:
            return WukongMicroRigTarget(
                filletLiftPt: -1.3,
                filletTightness: -0.03,
                filletTiltDegrees: 2.2,
                browSlantDegrees: -6,
                upperLidClosure: 0,
                eyeArcCurvature: 0,
                pupilScale: 1.20,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.54,
                cinnabarCore: 0
            )
        case .focusQuiet:
            return WukongMicroRigTarget(
                filletLiftPt: 0.7,
                filletTightness: 0.01,
                filletTiltDegrees: -1.8,
                browSlantDegrees: 0,
                upperLidClosure: 0.96,
                eyeArcCurvature: 0.12,
                pupilScale: 0.95,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.42,
                cinnabarCore: 0
            )
        case .inputSwitch:
            return WukongMicroRigTarget(
                filletLiftPt: -0.9,
                filletTightness: -0.02,
                filletTiltDegrees: 4.2,
                browSlantDegrees: -5,
                upperLidClosure: 0,
                eyeArcCurvature: 0.12,
                pupilScale: 1.12,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.40,
                cinnabarCore: 0
            )
        case .externalDrive:
            return WukongMicroRigTarget(
                filletLiftPt: -1.1,
                filletTightness: -0.03,
                filletTiltDegrees: 2.6,
                browSlantDegrees: -5,
                upperLidClosure: 0,
                eyeArcCurvature: 0.1,
                pupilScale: 1.16,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.48,
                cinnabarCore: 0
            )
        case .agentWorking:
            return WukongMicroRigTarget(
                filletLiftPt: -0.8,
                filletTightness: 0.02,
                filletTiltDegrees: 1.8,
                browSlantDegrees: -4,
                upperLidClosure: 0,
                eyeArcCurvature: 0,
                pupilScale: 1.14,
                pupilSlitRatio: 0.92,
                leftChevronWink: 0,
                coronaIntensity: 0.56,
                cinnabarCore: 0
            )
        case .agentAttention:
            return WukongMicroRigTarget(
                filletLiftPt: -1.6,
                filletTightness: -0.04,
                filletTiltDegrees: -4.5,
                browSlantDegrees: -9,
                upperLidClosure: 0,
                eyeArcCurvature: 0.15,
                pupilScale: 1.22,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.62,
                cinnabarCore: 0.48
            )
        case .sunBright:
            return WukongMicroRigTarget(
                filletLiftPt: -1.4,
                filletTightness: -0.04,
                filletTiltDegrees: 2.0,
                browSlantDegrees: -6,
                upperLidClosure: 0,
                eyeArcCurvature: 0.10,
                pupilScale: 1.18,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.78,
                cinnabarCore: 0
            )
        case .keyGlow:
            return WukongMicroRigTarget(
                filletLiftPt: -0.7,
                filletTightness: -0.02,
                filletTiltDegrees: -2.4,
                browSlantDegrees: -3,
                upperLidClosure: 0,
                eyeArcCurvature: 0.08,
                pupilScale: 1.12,
                pupilSlitRatio: 1.0,
                leftChevronWink: 0,
                coronaIntensity: 0.56,
                cinnabarCore: 0
            )
        }
    }

    public static func resolve(
        temperament: WukongTemperament,
        state: WukongShellState,
        isBackflipping: Bool = false,
        isSentinelActive: Bool = false,
        isSearchingOrScanning: Bool = false,
        isDraggingOrBentoEditing: Bool = false,
        liveActivityHint: WukongLiveActivityHint? = nil
    ) -> WukongVisorExpression {
        if isBackflipping {
            return .backflip
        }
        func mappedHint(_ hint: WukongLiveActivityHint) -> WukongVisorExpression {
            switch hint {
            case .focusClock: .focusClock
            case .acoustic: .acoustic
            case .acousticMuted: .acousticMuted
            case .downloadFlow: .downloadFlow
            case .charging: .charging
            case .lowBattery: .lowBattery
            case .sentinel: .sentinel
            case .headset: .headsetConnect
            case .network: .networkPulse
            case .networkOffline: .networkOffline
            case .display: .displayLink
            case .focusQuiet: .focusQuiet
            case .inputSwitch: .inputSwitch
            case .externalDrive: .externalDrive
            case .agentWorking: .agentWorking
            case .agentAttention: .agentAttention
            case .sunBright: .sunBright
            case .keyGlow: .keyGlow
            }
        }
        switch temperament {
        case .dizzySwirl:
            return .dizzy
        case .savorSmile:
            return .savor
        case .sentinelGuard, .cinnabarWarn:
            return .sentinel
        case .cheekyWink:
            return .wink
        case .playfulSquint, .joyCrescent:
            return .joy
        case .yawnStretch:
            return .doze
        case .curiousBlink:
            return .curious
        case .fieryGolden:
            return .fiery
        case .musicGroove:
            if isSentinelActive { return .sentinel }
            if isSearchingOrScanning { return .fiery }
            if let liveActivityHint { return mappedHint(liveActivityHint) }
            return .groove
        case .zenClosed:
            if isSentinelActive { return .sentinel }
            if let liveActivityHint { return mappedHint(liveActivityHint) }
            return .doze
        case .calmAlert:
            if isSentinelActive { return .sentinel }
            if isSearchingOrScanning { return .fiery }
            if let liveActivityHint { return mappedHint(liveActivityHint) }
            if isDraggingOrBentoEditing { return .curious }
            if state == .result { return .savor }
            return .calm
        }
    }
}

/// Parametric vector target for the Black-Gold Wukong Golden Visor & `1 × 1` Stage (`ADR-030`).
public struct WukongMicroRigTarget: Sendable, Equatable {
    public let filletLiftPt: CGFloat
    public let filletTightness: CGFloat
    public let filletTiltDegrees: CGFloat
    public let browSlantDegrees: CGFloat
    public let upperLidClosure: CGFloat
    /// `+1` = upward crescent smile (`⌒ ⌒`), `-1` = downward savor smile (`◡ ◡`), `0` = open pill eye.
    public let eyeArcCurvature: CGFloat
    public let pupilScale: CGFloat
    /// `1.0` = round/pill pupil, `< 0.5` = sharp vertical fiery slit pupil.
    public let pupilSlitRatio: CGFloat
    public let leftChevronWink: CGFloat
    public let coronaIntensity: CGFloat
    public let cinnabarCore: CGFloat
}

/// Pure pointer-drag velocity tilt and Smart Stack vs neighbor reorder hit-zone classifier (`ADR-030`).
public enum WukongBentoDragPhysics {
    public static let maxTiltDegrees: Double = 8.5

    public enum DropIntent: Sendable, Equatable {
        case stackMerge
        case reorderBefore
        case reorderAfter
    }

    public static func velocityTiltDegrees(horizontalVelocityPtPerSec: CGFloat) -> Double {
        guard horizontalVelocityPtPerSec.isFinite else { return 0 }
        let normalized = tanh(Double(horizontalVelocityPtPerSec) / 580.0)
        return min(maxTiltDegrees, max(-maxTiltDegrees, normalized * maxTiltDegrees))
    }

    public static func classifyDropIntent(
        pointerInTile: CGPoint,
        tileSize: CGSize,
        canMergeStack: Bool
    ) -> DropIntent {
        let w = max(1, tileSize.width)
        let h = max(1, tileSize.height)
        let nx = pointerInTile.x / w
        let ny = pointerInTile.y / h
        if canMergeStack && nx >= 0.27 && nx <= 0.73 && ny >= 0.22 && ny <= 0.78 {
            return .stackMerge
        }
        return nx < 0.5 ? .reorderBefore : .reorderAfter
    }
}
