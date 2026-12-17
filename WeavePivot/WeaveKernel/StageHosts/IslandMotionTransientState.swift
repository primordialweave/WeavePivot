import CoreGraphics
import Foundation
import Observation
import WeaveKernelCore
import WeavePluginKit

/// Shared coordinate space name spanning `IslandAnimatedShellContainer`, the Island Bento deck,
/// and the detached below-Island widget gallery so gallery widgets drag smoothly across the gap.
enum IslandCanvasCoordinateSpace {
    static let name = "weave.island.stageCanvas"
}

/// Live drag payload for dragging a 1:1 true-scale widget from the below-Island gallery onto the Island Bento deck.
struct IslandGalleryDragSession: Equatable {
    let widgetID: String
    let size: IslandWidgetSize
    let cardSize: CGSize
    var pointerInCanvas: CGPoint
    var grabOffset: CGSize
    var isOverIslandDropZone: Bool
    var hoveredTargetSlotID: String?
    var hoveredDropIntent: WukongBentoDragPhysics.DropIntent?
    var velocityTilt: Double
}

/// Isolated high-frequency transient animation slice for Weave Island 2.0 & Wukong Companion (`ADR-024`, `ADR-029`).
/// Observed exclusively by the outer shell, specular rim, and procedural Wukong `Canvas` layer so 120 Hz gesture stretches,
/// spherical gaze springs, and swallow impulses NEVER trigger body diffs inside Shelf/Search/Hub views.
@MainActor
@Observable
final class IslandMotionTransientState {
    /// Interactive vertical rubber-band stretch offset (`+` pull down, `-` upward push compression).
    var pullDeltaY: CGFloat = 0
    /// Volume-conserving horizontal waist pinch (`-` during pull) or gentle bloom (`+` during upward squash).
    var pullWidthDelta: CGFloat = 0
    /// Interactive horizontal two-finger compartment scrub offset (`pt`) while swiping in `.expanded` (`MOTION_STANDARD V2.0`).
    var swipeScrubOffset: CGFloat = 0
    /// Liquid Swallow vertical impulse (`+4.2 pt` pre-arrival receptive dip -> `-3.8 pt` impact squash -> `0`).
    var swallowHeightDelta: CGFloat = 0
    /// Volume-conserving Liquid Swallow horizontal impulse (`-5.0 pt` receptive waist pinch -> `+7.4 pt` landing bloom -> `0`).
    var swallowWidthDelta: CGFloat = 0
    /// Normalized `0...1` cursor X along the open island body for interactive jade specular rim tracking (`nil` when idle/dormant).
    var cursorSpecularX: CGFloat? = nil
    /// Monotonic token triggering native 120 Hz SwiftUI `Animatable` Jade Ripple (zero polling timers).
    var rippleToken: UInt64 = 0
    /// Monotonic token triggering a 120 Hz Flying Champagne-Gold Bead arc into the top-left `金箍火眼` visor on copy (`ADR-030`).
    var copyGoldBeadToken: UInt64 = 0
    /// Island-local launch coordinate of the latest copied Bento/Tray item for the Flying Gold Bead arc.
    var copyGoldBeadOrigin: CGPoint = CGPoint(x: 180, y: 120)
    /// Monotonic token triggering Wukong's 360° backflip vault between his external left-of-notch perch and the expanded left wing (`ADR-030` V4.4).
    var wukongWingVaultToken: UInt64 = 0
    /// `+1` when backflipping from external left perch INTO the expanding left wing; `-1` when hopping back out to the external perch.
    var wukongWingVaultDirection: CGFloat = 1.0

    // MARK: - Wukong Procedural Rig Outputs (Observed Only by `IslandWukongStageOverlay`)

    var wukongEyeX: CGFloat = 0
    var wukongEyeY: CGFloat = 0
    var wukongEyeForeshortening: CGFloat = 1.0
    var wukongHeadX: CGFloat = 0
    var wukongHeadY: CGFloat = 0
    var wukongHeadTilt: CGFloat = 0
    var wukongEarBounce: CGFloat = 0
    var wukongTailSway: CGFloat = 0
    var wukongJellyOffset: CGFloat = 0
    var wukongBackflipAngle: CGFloat = 0
    var wukongDizzyPhase: CGFloat = 0
    var wukongAudioPhase: CGFloat = 0
    var wukongLivePhase: CGFloat = 0
    var wukongOverrideTemperament: WukongTemperament? = nil
    var wukongMicroIdle: WukongMicroIdleAction = .none
    /// Edge-triggered observable flag for active 360° backflip so `currentWukongVisorExpression` cleanly
    /// exits `.backflip` the instant `backflipRemaining` hits `0` (zero per-frame invalidation).
    var isWukongBackflipping: Bool = false
    /// Edge-triggered observable flag waking/sleeping `WukongVSyncDriver` whenever springs or timers become active.
    private(set) var isWukongPhysicsActive: Bool = false
    /// Target point in `IslandPanel` canvas coordinates while the Nine-Toothed Rake is actively shooting/hauling.
    var wukongRakeLockTargetInPanel: CGPoint? = nil
    /// Active drag session when lifting a 1:1 candidate widget from the below-Island gallery onto the Bento deck.
    var galleryDrag: IslandGalleryDragSession? = nil
    /// Cached Bento deck bounds in `IslandCanvasCoordinateSpace.name` (updated by `IslandBlackGoldBentoDeckView`).
    @ObservationIgnored var bentoDeckCanvasRect: CGRect = .zero
    /// Cached per-slot bounds in `IslandCanvasCoordinateSpace.name` for gallery-to-Bento hit testing.
    @ObservationIgnored var bentoSlotCanvasFrames: [String: CGRect] = [:]

    // MARK: - Internal Semi-Implicit Euler Springs (Not Observed Directly)

    @ObservationIgnored private var eyeXSpring = WukongSpring1D.eyeGaze
    @ObservationIgnored private var eyeYSpring = WukongSpring1D.eyeGaze
    @ObservationIgnored private var headXSpring = WukongSpring1D.headFollow
    @ObservationIgnored private var headYSpring = WukongSpring1D.headFollow
    @ObservationIgnored private var headTiltSpring = WukongSpring1D(stiffness: 195, damping: 19)
    @ObservationIgnored private var earSpring = WukongSpring1D.earBounce
    @ObservationIgnored private var tailSpring = WukongSpring1D.tailSway
    @ObservationIgnored private var jellySpring = WukongSpring1D.jellyQuadrupole
    @ObservationIgnored private var backflipRemaining: TimeInterval = 0
    @ObservationIgnored private var dizzyRemaining: TimeInterval = 0

    func resetInteractiveTransients() {
        pullDeltaY = 0
        pullWidthDelta = 0
        swipeScrubOffset = 0
        cursorSpecularX = nil
        galleryDrag = nil
    }

    func snapWukongToDormantRest() {
        eyeXSpring.snap(to: 0)
        eyeYSpring.snap(to: 0)
        headXSpring.snap(to: 0)
        headYSpring.snap(to: 0)
        headTiltSpring.snap(to: 0)
        earSpring.snap(to: 0)
        tailSpring.snap(to: 0)
        jellySpring.snap(to: 0)
        backflipRemaining = 0
        dizzyRemaining = 0
        wukongEyeX = 0
        wukongEyeY = 0
        wukongEyeForeshortening = 1.0
        wukongHeadX = 0
        wukongHeadY = 0
        wukongHeadTilt = 0
        wukongEarBounce = 0
        wukongTailSway = 0
        wukongJellyOffset = 0
        wukongBackflipAngle = 0
        wukongDizzyPhase = 0
        wukongAudioPhase = 0
        wukongLivePhase = 0
        wukongOverrideTemperament = nil
        wukongMicroIdle = .none
        if isWukongBackflipping { isWukongBackflipping = false }
        if isWukongPhysicsActive { isWukongPhysicsActive = false }
    }

    func setWukongGazeTarget(_ gaze: WukongSphericalGaze, reduceMotion: Bool) {
        if reduceMotion {
            eyeXSpring.snap(to: gaze.eyeUnit.x)
            eyeYSpring.snap(to: gaze.eyeUnit.y)
            headXSpring.snap(to: gaze.headTarget.x)
            headYSpring.snap(to: gaze.headTarget.y)
            headTiltSpring.snap(to: gaze.headTiltRadians)
            wukongEyeX = gaze.eyeUnit.x
            wukongEyeY = gaze.eyeUnit.y
            wukongEyeForeshortening = gaze.foreshortening
            wukongHeadX = gaze.headTarget.x
            wukongHeadY = gaze.headTarget.y
            wukongHeadTilt = gaze.headTiltRadians
            syncWukongPhysicsActiveFlag()
            return
        }
        eyeXSpring.target = gaze.eyeUnit.x
        eyeYSpring.target = gaze.eyeUnit.y
        headXSpring.target = gaze.headTarget.x
        headYSpring.target = gaze.headTarget.y
        headTiltSpring.target = gaze.headTiltRadians
        wukongEyeForeshortening = gaze.foreshortening
        syncWukongPhysicsActiveFlag()
    }

    func applyWukongShellImpulse(earVelocity: CGFloat, jellyVelocity: CGFloat, tailVelocity: CGFloat, reduceMotion: Bool) {
        guard !reduceMotion else { return }
        earSpring.impulse(earVelocity)
        jellySpring.impulse(jellyVelocity)
        tailSpring.impulse(tailVelocity)
        syncWukongPhysicsActiveFlag()
    }

    func triggerWukongBackflip(reduceMotion: Bool) {
        guard !reduceMotion else { return }
        backflipRemaining = 0.52
        if !isWukongBackflipping { isWukongBackflipping = true }
        earSpring.impulse(14.0)
        tailSpring.impulse(12.0)
        jellySpring.impulse(9.5)
        syncWukongPhysicsActiveFlag()
    }

    func cancelWukongBackflip() {
        backflipRemaining = 0
        wukongBackflipAngle = 0
        if isWukongBackflipping { isWukongBackflipping = false }
        syncWukongPhysicsActiveFlag()
    }

    func triggerWukongWingVault(enteringWing: Bool, reduceMotion: Bool) {
        wukongWingVaultDirection = enteringWing ? 1.0 : -1.0
        guard !reduceMotion else { return }
        wukongWingVaultToken &+= 1
        if enteringWing {
            triggerWukongBackflip(reduceMotion: false)
        } else {
            earSpring.impulse(6.5)
            tailSpring.impulse(5.5)
            syncWukongPhysicsActiveFlag()
        }
    }

    func triggerFlyingCopyBead(origin: CGPoint, reduceMotion: Bool) {
        copyGoldBeadOrigin = origin
        guard !reduceMotion else { return }
        copyGoldBeadToken &+= 1
        earSpring.impulse(7.2)
        syncWukongPhysicsActiveFlag()
    }

    func triggerWukongDizzy(duration: TimeInterval = 1.45, reduceMotion: Bool) {
        guard !reduceMotion else { return }
        wukongOverrideTemperament = .dizzySwirl
        dizzyRemaining = duration
        headTiltSpring.impulse(6.5)
        earSpring.impulse(9.0)
        syncWukongPhysicsActiveFlag()
    }

    func clearWukongDizzyAndIdleForRake() {
        dizzyRemaining = 0
        wukongDizzyPhase = 0
        wukongMicroIdle = .none
        if wukongOverrideTemperament == .dizzySwirl
            || wukongOverrideTemperament == .yawnStretch
            || wukongOverrideTemperament == .curiousBlink {
            wukongOverrideTemperament = nil
        }
        syncWukongPhysicsActiveFlag()
    }

    var needsWukongVSyncTick: Bool {
        isWukongPhysicsActive
    }

    private func syncWukongPhysicsActiveFlag() {
        let active = backflipRemaining > 0
            || dizzyRemaining > 0
            || !(
                eyeXSpring.isSettled
                && eyeYSpring.isSettled
                && headXSpring.isSettled
                && headYSpring.isSettled
                && headTiltSpring.isSettled
                && earSpring.isSettled
                && tailSpring.isSettled
                && jellySpring.isSettled
            )
        if isWukongPhysicsActive != active {
            isWukongPhysicsActive = active
        }
    }

    func stepWukongPhysics(dt: TimeInterval, isAudioWaveActive: Bool, isLiveExpressionActive: Bool = false) {
        eyeXSpring.step(dt: dt)
        eyeYSpring.step(dt: dt)
        headXSpring.step(dt: dt)
        headYSpring.step(dt: dt)
        headTiltSpring.step(dt: dt)
        earSpring.step(dt: dt)
        tailSpring.step(dt: dt)
        jellySpring.step(dt: dt)

        let epsilon: CGFloat = 0.0005
        if abs(wukongEyeX - eyeXSpring.value) > epsilon || (eyeXSpring.isSettled && wukongEyeX != eyeXSpring.value) {
            wukongEyeX = eyeXSpring.value
        }
        if abs(wukongEyeY - eyeYSpring.value) > epsilon || (eyeYSpring.isSettled && wukongEyeY != eyeYSpring.value) {
            wukongEyeY = eyeYSpring.value
        }
        if abs(wukongHeadX - headXSpring.value) > epsilon || (headXSpring.isSettled && wukongHeadX != headXSpring.value) {
            wukongHeadX = headXSpring.value
        }
        if abs(wukongHeadY - headYSpring.value) > epsilon || (headYSpring.isSettled && wukongHeadY != headYSpring.value) {
            wukongHeadY = headYSpring.value
        }
        if abs(wukongHeadTilt - headTiltSpring.value) > epsilon || (headTiltSpring.isSettled && wukongHeadTilt != headTiltSpring.value) {
            wukongHeadTilt = headTiltSpring.value
        }
        if abs(wukongEarBounce - earSpring.value) > epsilon || (earSpring.isSettled && wukongEarBounce != earSpring.value) {
            wukongEarBounce = earSpring.value
        }
        if abs(wukongTailSway - tailSpring.value) > epsilon || (tailSpring.isSettled && wukongTailSway != tailSpring.value) {
            wukongTailSway = tailSpring.value
        }
        if abs(wukongJellyOffset - jellySpring.value) > epsilon || (jellySpring.isSettled && wukongJellyOffset != jellySpring.value) {
            wukongJellyOffset = jellySpring.value
        }

        if backflipRemaining > 0 {
            backflipRemaining = max(0, backflipRemaining - dt)
            let p = 1.0 - (backflipRemaining / 0.52)
            let eased = 1.0 - pow(1.0 - min(1.0, max(0.0, p)), 2.2)
            wukongBackflipAngle = backflipRemaining > 0 ? CGFloat(eased * .pi * 2.0) : 0
            if backflipRemaining <= 0.001 {
                backflipRemaining = 0
                wukongBackflipAngle = 0
                if isWukongBackflipping { isWukongBackflipping = false }
            }
        } else {
            if wukongBackflipAngle != 0 {
                wukongBackflipAngle = 0
            }
            if isWukongBackflipping {
                isWukongBackflipping = false
            }
        }

        if dizzyRemaining > 0 {
            dizzyRemaining = max(0, dizzyRemaining - dt)
            wukongDizzyPhase += CGFloat(dt * 9.5)
            if dizzyRemaining == 0 && wukongOverrideTemperament == .dizzySwirl {
                wukongOverrideTemperament = nil
                wukongDizzyPhase = 0
            }
        }

        if isAudioWaveActive {
            wukongAudioPhase = (wukongAudioPhase + CGFloat(dt * 7.2)).truncatingRemainder(dividingBy: .pi * 20)
        } else if wukongAudioPhase != 0 {
            wukongAudioPhase = 0
        }

        if isLiveExpressionActive {
            wukongLivePhase = (wukongLivePhase + CGFloat(dt * 4.8)).truncatingRemainder(dividingBy: .pi * 200)
        } else if wukongLivePhase != 0 {
            wukongLivePhase = 0
        }

        syncWukongPhysicsActiveFlag()
    }
}
