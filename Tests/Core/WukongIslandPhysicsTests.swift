import CoreGraphics
import Foundation
import XCTest
@testable import WeaveKernelCore
@testable import WeavePluginKit

final class WukongIslandPhysicsTests: XCTestCase {
    func testCompanionPreferencesBackwardCompatibleDecodeAndScenarioPresets() throws {
        // Legacy JSON payload omitting companionMode / companionLiveliness must default to .wukong / .lively.
        let legacyJSON = Data("""
        {
            "surfaceStyle": "obsidianGlass",
            "sizePreset": "standard"
        }
        """.utf8)
        let decodedLegacy = try JSONDecoder().decode(IslandPreferences.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.companionMode, .wukong)
        XCTAssertEqual(decodedLegacy.companionLiveliness, .lively)
        XCTAssertTrue(decodedLegacy.companionMode.showsWukongCharacter)
        XCTAssertTrue(decodedLegacy.companionMode.usesRuyiStaffProps)

        var prefs = IslandPreferences.defaults
        IslandScenarioPreset.minimalFocus.apply(to: &prefs)
        XCTAssertEqual(prefs.companionMode, .classic)
        XCTAssertEqual(prefs.companionLiveliness, .serene)
        XCTAssertFalse(prefs.companionMode.showsWukongCharacter)
        XCTAssertFalse(prefs.companionMode.usesRuyiStaffProps)

        IslandScenarioPreset.warmJade.apply(to: &prefs)
        XCTAssertEqual(prefs.companionMode, .wukong)
        XCTAssertEqual(prefs.companionLiveliness, .lively)

        IslandScenarioPreset.powerCollector.apply(to: &prefs)
        XCTAssertEqual(prefs.companionMode, .wukong)
        XCTAssertEqual(prefs.companionLiveliness, .playful)

        let roundTrip = try JSONDecoder().decode(IslandPreferences.self, from: JSONEncoder().encode(prefs))
        XCTAssertEqual(roundTrip.companionMode, .wukong)
        XCTAssertEqual(roundTrip.companionLiveliness, .playful)
    }

    func testFourLayerOrthogonalProjectorAndSingleStaffConservationLaw() {
        // 1. Dormant notchFused vs detachedCapsule Somersault Cloud & Hair Clones cap.
        let dormantNotch = WukongStateProjector.project(
            state: .dormant,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 5,
            mistEnabled: false,
            isWeftVisible: false
        )
        XCTAssertEqual(dormantNotch.propForm, .dormantNeedle)
        XCTAssertEqual(dormantNotch.gazeMode, .dormantRest)
        XCTAssertEqual(dormantNotch.temperament, .zenClosed)
        XCTAssertEqual(dormantNotch.hairCloneCount, 3)
        XCTAssertFalse(dormantNotch.showsSomersaultCloud)

        let detached = WukongStateProjector.project(
            state: .awake,
            isDetachedCapsule: true,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 1,
            mistEnabled: false,
            isWeftVisible: false,
            isMediaPlaying: true
        )
        XCTAssertTrue(detached.showsSomersaultCloud)
        XCTAssertEqual(detached.propForm, .audioWaveString)
        XCTAssertEqual(detached.temperament, .calmAlert)

        // 2. Single-Staff Conservation Law: Weft & Nine-Toothed Rake claim the Ruyi Staff exclusively.
        let weftActive = WukongStateProjector.project(
            state: .dormant,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: true
        )
        XCTAssertEqual(weftActive.propForm, .goldenWeftBeam)
        XCTAssertEqual(weftActive.temperament, .calmAlert)

        let rakeTarget = CGPoint(x: 420, y: 520)
        let rakeHaul = WukongStateProjector.project(
            state: .result,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: true,
            rakeLockTarget: rakeTarget,
            overrideTemperament: .dizzySwirl
        )
        XCTAssertEqual(rakeHaul.propForm, .nineToothedRake)
        XCTAssertEqual(rakeHaul.gazeMode, .fieryGoldenLock(target: rakeTarget))
        // Rake haul overrides transient dizzy/yawn so Fiery Golden tracking locks immediately.
        XCTAssertEqual(rakeHaul.temperament, .fieryGolden)
        XCTAssertTrue(rakeHaul.showsFieryScanCone)

        // 3. Drag Magnet Drop Dock & Error state.
        let dropDock = WukongStateProjector.project(
            state: .awake,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: true,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: false
        )
        XCTAssertEqual(dropDock.propForm, .fulcrumRake)
        XCTAssertEqual(dropDock.temperament, .fieryGolden)

        let errorState = WukongStateProjector.project(
            state: .error,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: false
        )
        XCTAssertEqual(errorState.propForm, .pillarBang)
        XCTAssertEqual(errorState.temperament, .cinnabarWarn)
    }

    func testAnisotropicSpringDampingRatiosAndOverdampedCollapseSafety() {
        XCTAssertEqual(WukongSpring1D.shellWidthExpand.dampingRatio, 0.751, accuracy: 0.01)
        XCTAssertEqual(WukongSpring1D.shellHeightExpand.dampingRatio, 0.637, accuracy: 0.01)
        XCTAssertGreaterThan(WukongSpring1D.shellWidthCollapse.dampingRatio, 1.01)
        XCTAssertGreaterThan(WukongSpring1D.shellHeightCollapse.dampingRatio, 1.01)

        // Overdamped collapse from 220 pt -> 0 pt must never dip below 0 (no physical top-bezel penetration).
        var collapse = WukongSpring1D.shellHeightCollapse
        collapse.value = 220
        collapse.target = 0
        for _ in 0..<180 {
            collapse.step(dt: 1.0 / 120.0)
            XCTAssertGreaterThanOrEqual(collapse.value, -0.0001)
        }
        XCTAssertTrue(collapse.isSettled)
        XCTAssertEqual(collapse.value, 0, accuracy: 0.001)
    }

    func testSphericalRodriguesGazeTurningPointShakeAndThreePokeEscalation() {
        let origin = CGPoint(x: 100, y: 24)
        let gaze = WukongSphericalGaze.project(from: origin, to: CGPoint(x: 340, y: 180))
        XCTAssertGreaterThan(gaze.eyeUnit.x, 0.7)
        XCTAssertEqual(gaze.headTarget.x, gaze.eyeUnit.x * WukongSphericalGaze.headFollowRatio, accuracy: 0.0001)
        XCTAssertLessThan(gaze.foreshortening, 1.0)
        XCTAssertGreaterThanOrEqual(gaze.foreshortening, 0.72)

        // 1. Turning-point shake detector ignores 120 Hz micro-jitter (< 24 pt) and triggers on 4 real reversals.
        var shake = WukongTurningPointShakeDetector()
        for frame in 0..<24 {
            let jitterX: CGFloat = 500 + ((frame % 2 == 0) ? 8 : -8)
            XCTAssertFalse(shake.ingest(x: jitterX, timestamp: Double(frame) * (1.0 / 120.0)))
        }

        shake.reset()
        let waypoints: [(CGFloat, TimeInterval)] = [
            (400, 1.00),
            (450, 1.08), // dir +1
            (390, 1.16), // rev 1 (-60 pt)
            (455, 1.24), // rev 2 (+65 pt)
            (385, 1.32), // rev 3 (-70 pt)
            (460, 1.40)  // rev 4 (+75 pt) -> triggers!
        ]
        var triggeredAt: Int?
        for (idx, wp) in waypoints.enumerated() {
            if shake.ingest(x: wp.0, timestamp: wp.1) {
                triggeredAt = idx
            }
        }
        XCTAssertEqual(triggeredAt, 5)
        // Cooldown blocks immediate re-trigger within 2.2 s.
        XCTAssertFalse(shake.ingest(x: 380, timestamp: 1.48))
        XCTAssertFalse(shake.ingest(x: 470, timestamp: 1.56))

        // 2. Non-activating 3-poke escalation & window expiry.
        var poke = WukongPokeTracker()
        let r1 = poke.registerPoke(at: 10.0)
        XCTAssertEqual(r1.temperament, .playfulSquint)
        XCTAssertFalse(r1.triggersBackflip)

        let r2 = poke.registerPoke(at: 10.7)
        XCTAssertEqual(r2.temperament, .cheekyWink)
        XCTAssertFalse(r2.triggersBackflip)

        let r3 = poke.registerPoke(at: 11.3)
        XCTAssertEqual(r3.temperament, .fieryGolden)
        XCTAssertTrue(r3.triggersBackflip)

        // Next poke after 3rd or after > 1.6 s restarts cleanly at streak 1.
        let rAfter = poke.registerPoke(at: 14.0)
        XCTAssertEqual(rAfter.streak, 1)
        XCTAssertEqual(rAfter.temperament, .playfulSquint)
    }

    func testFiveBeatNineToothedRakeKinematicsAndIEEE754BoundarySafety() {
        let anchor = CGPoint(x: 756, y: 28)
        let target = CGPoint(x: 980, y: 460)
        let spec = WukongRakeFlightSpec(islandAnchor: anchor, assetOrigin: target)
        let fullDist = hypot(target.x - anchor.x, target.y - anchor.y)

        // Beat 1: Wind-up recoil pulls back slightly behind anchor.
        let b1 = spec.sample(at: 0.024)
        XCTAssertEqual(b1.beat, .windUpRecoil)
        let b1Proj = (b1.rakeHeadPoint.x - anchor.x) * (target.x - anchor.x)
            + (b1.rakeHeadPoint.y - anchor.y) * (target.y - anchor.y)
        XCTAssertLessThan(b1Proj, 0)

        // Beat 2: Center tine (index 4) sprouts ahead of outer tines (indices 0 & 8).
        let b2 = spec.sample(at: 0.14)
        XCTAssertEqual(b2.beat, .whipExtendAndSprout)
        XCTAssertEqual(b2.tineExtensions.count, 9)
        XCTAssertGreaterThan(b2.tineExtensions[4], b2.tineExtensions[0])
        XCTAssertEqual(b2.tineExtensions[0], b2.tineExtensions[8], accuracy: 0.0001)

        // Beat 3: Clamp bite sinks past fullDist (+8.4 pt peak) and emits clamp sparks.
        let b3 = spec.sample(at: 0.34)
        XCTAssertEqual(b3.beat, .clampHitStop)
        let b3Reach = hypot(b3.rakeHeadPoint.x - anchor.x, b3.rakeHeadPoint.y - anchor.y)
        XCTAssertGreaterThan(b3Reach, fullDist)
        XCTAssertNotNil(b3.sparkProgress)

        // Beat 4: Taut bronze-rod pluck vibrates transversely while creeping ~4.8% toward Island.
        let b4 = spec.sample(at: 0.46)
        XCTAssertEqual(b4.beat, .tautLinePluck)
        XCTAssertNotEqual(b4.shaftNormalBow, 0)

        // Beat 5: Breakaway heavy haul bows shaft under load (< 0) and emits wind streaks.
        let b5 = spec.sample(at: 0.76)
        XCTAssertEqual(b5.beat, .breakawayHeavyHaul)
        XCTAssertLessThan(b5.shaftNormalBow, -5.0)
        XCTAssertGreaterThan(b5.windStreakIntensity, 0.2)

        // IEEE-754 negative-zero / boundary sweep including exact 1.0, >1.0, <0.0, and NaN.
        let criticalPoints: [CGFloat] = [-0.25, 0.0, 0.048, 0.285, 0.415, 0.575, 0.916, 0.9999999999999999, 1.0, 1.0000000000000002, 1.5, .nan]
        for u in criticalPoints {
            let s = spec.sample(at: u)
            XCTAssertTrue(s.rakeHeadPoint.x.isFinite && s.rakeHeadPoint.y.isFinite)
            XCTAssertTrue(s.assetPoint.x.isFinite && s.assetPoint.y.isFinite)
            XCTAssertTrue(s.shaftNormalBow.isFinite)
            XCTAssertTrue(s.assetScale.isFinite && s.assetOpacity.isFinite)
            XCTAssertTrue(s.tineExtensions.allSatisfy(\.isFinite))
        }

        let endSample = spec.sample(at: 1.0)
        XCTAssertEqual(endSample.rakeHeadPoint.x, anchor.x, accuracy: 0.01)
        XCTAssertEqual(endSample.rakeHeadPoint.y, anchor.y, accuracy: 0.01)
    }

    func testGoldenWeftCatenaryPlumbAndCoupledPendulumDeduplication() {
        let leftPlumb = WukongWeftPendulumBank.catenaryPlumbAngleRadians(x: 180, width: 1440, sag: 23, flat: false)
        let midPlumb = WukongWeftPendulumBank.catenaryPlumbAngleRadians(x: 720, width: 1440, sag: 23, flat: false)
        let rightPlumb = WukongWeftPendulumBank.catenaryPlumbAngleRadians(x: 1260, width: 1440, sag: 23, flat: false)
        let flatPlumb = WukongWeftPendulumBank.catenaryPlumbAngleRadians(x: 180, width: 1440, sag: 23, flat: true)

        XCTAssertGreaterThan(leftPlumb, 0)
        XCTAssertEqual(midPlumb, 0, accuracy: 0.0001)
        XCTAssertLessThan(rightPlumb, 0)
        XCTAssertEqual(leftPlumb, -rightPlumb, accuracy: 0.0001)
        XCTAssertEqual(flatPlumb, 0)

        let id0 = UUID()
        let id1 = UUID()
        let id2 = UUID()
        let ids = [id0, id1, id2]
        var bank = WukongWeftPendulumBank()

        XCTAssertTrue(bank.brushCard(id: id1, orderedIDs: ids, horizontalVelocityPtPerSec: 420, timestamp: 5.0))
        // Immediate duplicate event within 180 ms (e.g. mouseenter + pointermove same frame) must be rejected.
        XCTAssertFalse(bank.brushCard(id: id1, orderedIDs: ids, horizontalVelocityPtPerSec: 420, timestamp: 5.05))

        bank.step(dt: 1.0 / 60.0)
        let centerAngle = bank.angleRadians(for: id1)
        let leftAngle = bank.angleRadians(for: id0)
        let rightAngle = bank.angleRadians(for: id2)
        XCTAssertGreaterThan(centerAngle, 0.02)
        XCTAssertEqual(leftAngle, centerAngle * WukongWeftPendulumBank.neighborCoupling, accuracy: 0.005)
        XCTAssertEqual(rightAngle, leftAngle, accuracy: 0.0001)

        for _ in 0..<240 {
            bank.step(dt: 1.0 / 60.0)
        }
        XCTAssertTrue(bank.isSettled)
    }

    func testTenStateWukongVisorExpressionsAndMicroRigTargets() {
        XCTAssertEqual(WukongVisorExpression.allCases.count, 10)
        let titles = Set(WukongVisorExpression.allCases.map(\.moodTitleKey))
        XCTAssertEqual(titles.count, 10, "Each of the 10 Wukong visor states must map to a distinct bilingual mood key")

        for expr in WukongVisorExpression.allCases {
            let rig = expr.rigTarget
            XCTAssertTrue(rig.filletTightness.isFinite && rig.pupilScale.isFinite)
            XCTAssertGreaterThan(rig.pupilScale, 0.5)
        }

        XCTAssertEqual(
            WukongVisorExpression.resolve(
                temperament: .dizzySwirl,
                state: .expanded,
                isBackflipping: true,
                isSentinelActive: true,
                isSearchingOrScanning: true,
                isDraggingOrBentoEditing: true
            ),
            .backflip
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(
                temperament: .calmAlert,
                state: .expanded,
                isSentinelActive: true,
                isSearchingOrScanning: true
            ),
            .sentinel
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(
                temperament: .calmAlert,
                state: .expanded,
                isSearchingOrScanning: true
            ),
            .fiery
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(
                temperament: .savorSmile,
                state: .result
            ),
            .savor
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(
                temperament: .calmAlert,
                state: .expanded,
                isDraggingOrBentoEditing: true
            ),
            .curious
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(
                temperament: .zenClosed,
                state: .dormant
            ),
            .doze
        )
    }

    func testModularBlackGoldBentoDeckReducerSmartStackAndDragPhysics() {
        var slots = IslandBentoSlotConfig.defaultBlackGoldLayout
        let initial = IslandBentoDeckReducer.solve(slots: slots)
        XCTAssertEqual(initial.placedSlots.count, 6)
        XCTAssertEqual(initial.occupiedCells, 8)
        XCTAssertTrue(initial.overflowSlotIDs.isEmpty)

        // 1. Smart Stack stepping wraps cleanly around stacked widgets (`slot.clipboardFlow` has 2 widgets).
        XCTAssertTrue(initial.placedSlots[3].slot.isSmartStack)
        XCTAssertEqual(initial.placedSlots[3].activeWidgetID, IslandSystemWidgetID.clipboardVault.rawValue)
        slots = IslandBentoDeckReducer.stepStack(slots: slots, slotID: "slot.clipboardFlow", delta: 1)
        XCTAssertEqual(
            IslandBentoDeckReducer.solve(slots: slots).placedSlots[3].activeWidgetID,
            "builtin.flow.quickRuns"
        )
        slots = IslandBentoDeckReducer.stepStack(slots: slots, slotID: "slot.clipboardFlow", delta: 1)
        XCTAssertEqual(
            IslandBentoDeckReducer.solve(slots: slots).placedSlots[3].activeWidgetID,
            IslandSystemWidgetID.clipboardVault.rawValue
        )

        // 2. Drag-merging `slot.trayMini` (1 widget) onto `slot.captureCalendar` (2 widgets) creates a 3-deep Smart Stack.
        slots = IslandBentoDeckReducer.mergeSmartStack(
            slots: slots,
            sourceSlotID: "slot.trayMini",
            targetSlotID: "slot.captureCalendar"
        )
        XCTAssertEqual(slots.count, 5)
        let mergedTarget = slots.first(where: { $0.id == "slot.captureCalendar" })
        XCTAssertEqual(mergedTarget?.stackWidgetIDs.count, 3)
        XCTAssertEqual(mergedTarget?.activeWidgetID, IslandSystemWidgetID.trayMini.rawValue)

        // Exceeding maxStackDepth (3) leaves slots unchanged.
        let overflowAttempt = IslandBentoDeckReducer.mergeSmartStack(
            slots: slots,
            sourceSlotID: "slot.wukong",
            targetSlotID: "slot.captureCalendar"
        )
        XCTAssertEqual(overflowAttempt, slots)

        // 3. Removing from a Smart Stack pops only the active widget; mounting restores the removed widget.
        slots = IslandBentoDeckReducer.removeActiveOrSlot(slots: slots, slotID: "slot.captureCalendar")
        XCTAssertEqual(slots.first(where: { $0.id == "slot.captureCalendar" })?.stackWidgetIDs.count, 2)
        slots = IslandBentoDeckReducer.mountWidget(
            slots: slots,
            widgetID: IslandSystemWidgetID.trayMini.rawValue,
            preferredSize: .small1x1
        )
        XCTAssertEqual(slots.count, 6)

        // 4. Velocity tilt & drop intent classification.
        XCTAssertEqual(WukongBentoDragPhysics.velocityTiltDegrees(horizontalVelocityPtPerSec: 0), 0, accuracy: 0.001)
        XCTAssertGreaterThan(WukongBentoDragPhysics.velocityTiltDegrees(horizontalVelocityPtPerSec: 650), 3.0)
        XCTAssertLessThanOrEqual(WukongBentoDragPhysics.velocityTiltDegrees(horizontalVelocityPtPerSec: 9000), 8.5)

        let tileSize = CGSize(width: 100, height: 84)
        XCTAssertEqual(
            WukongBentoDragPhysics.classifyDropIntent(
                pointerInTile: CGPoint(x: 50, y: 42),
                tileSize: tileSize,
                canMergeStack: true
            ),
            .stackMerge
        )
        XCTAssertEqual(
            WukongBentoDragPhysics.classifyDropIntent(
                pointerInTile: CGPoint(x: 10, y: 42),
                tileSize: tileSize,
                canMergeStack: true
            ),
            .reorderBefore
        )
        XCTAssertEqual(
            WukongBentoDragPhysics.classifyDropIntent(
                pointerInTile: CGPoint(x: 92, y: 42),
                tileSize: tileSize,
                canMergeStack: true
            ),
            .reorderAfter
        )
    }
}
