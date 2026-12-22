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
        XCTAssertEqual(detached.temperament, .musicGroove)

        // 1b. Single-click compact state must morph the Ruyi Staff into the audioWaveString when media is playing,
        //     and stay .searchRing when silent.
        let compactPlaying = WukongStateProjector.project(
            state: .compact,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: false,
            isMediaPlaying: true
        )
        XCTAssertEqual(compactPlaying.propForm, .audioWaveString)

        let compactSilent = WukongStateProjector.project(
            state: .compact,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: false,
            isMediaPlaying: false
        )
        XCTAssertEqual(compactSilent.propForm, .searchRing)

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
        XCTAssertEqual(WukongVisorExpression.allCases.count, 28)
        let titles = Set(WukongVisorExpression.allCases.map(\.moodTitleKey))
        XCTAssertEqual(titles.count, 28, "Each of the 28 Wukong visor states must map to a distinct bilingual mood key")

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
        XCTAssertEqual(
            WukongVisorExpression.resolve(
                temperament: .musicGroove,
                state: .compact
            ),
            .groove
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(
                temperament: .musicGroove,
                state: .expanded,
                isSearchingOrScanning: true
            ),
            .fiery
        )
        // Live Activity hints project cleanly onto Wukong's dormant & active expressions (outranking ambient music)
        let expectedHints: [(WukongLiveActivityHint, WukongVisorExpression)] = [
            (.focusClock, .focusClock),
            (.acoustic, .acoustic),
            (.acousticMuted, .acousticMuted),
            (.downloadFlow, .downloadFlow),
            (.charging, .charging),
            (.lowBattery, .lowBattery),
            (.sentinel, .sentinel),
            (.headset, .headsetConnect),
            (.network, .networkPulse),
            (.networkOffline, .networkOffline),
            (.display, .displayLink),
            (.focusQuiet, .focusQuiet),
            (.inputSwitch, .inputSwitch),
            (.externalDrive, .externalDrive),
            (.agentWorking, .agentWorking),
            (.agentAttention, .agentAttention),
            (.sunBright, .sunBright),
            (.keyGlow, .keyGlow),
        ]
        for (hint, expected) in expectedHints {
            XCTAssertEqual(
                WukongVisorExpression.resolve(temperament: .zenClosed, state: .dormant, liveActivityHint: hint),
                expected
            )
            XCTAssertEqual(
                WukongVisorExpression.resolve(temperament: .musicGroove, state: .dormant, liveActivityHint: hint),
                expected
            )
        }

        let animatedCases: Set<WukongVisorExpression> = [
            .groove, .focusClock, .acoustic, .acousticMuted, .downloadFlow, .charging, .lowBattery, .sentinel,
            .headsetConnect, .networkPulse, .networkOffline, .displayLink, .focusQuiet,
            .inputSwitch, .externalDrive, .agentWorking, .agentAttention, .sunBright, .keyGlow,
        ]
        for expr in WukongVisorExpression.allCases {
            XCTAssertEqual(
                expr.hasContinuousLiveAnimation,
                animatedCases.contains(expr),
                "Unexpected continuous animation state for \(expr)"
            )
        }
    }

    func testModularBlackGoldBentoDeckReducerSmartStackAndDragPhysics() {
        let defaultInitial = IslandBentoDeckReducer.solve(slots: IslandBentoSlotConfig.defaultBlackGoldLayout)
        XCTAssertEqual(defaultInitial.placedSlots.count, 4)
        XCTAssertEqual(defaultInitial.occupiedCells, 8)
        XCTAssertTrue(defaultInitial.overflowSlotIDs.isEmpty)
        XCTAssertEqual(defaultInitial.placedSlots[0].activeWidgetID, "builtin.media.nowPlaying")
        XCTAssertEqual(defaultInitial.placedSlots[0].slot.size, .canvas2x2)
        XCTAssertEqual(defaultInitial.placedSlots[0].column, 0)
        XCTAssertEqual(defaultInitial.placedSlots[0].row, 0)
        XCTAssertEqual(defaultInitial.placedSlots[1].activeWidgetID, "builtin.calendar.agenda")
        XCTAssertEqual(defaultInitial.placedSlots[1].slot.size, .wide2x1)
        XCTAssertEqual(defaultInitial.placedSlots[1].column, 2)
        XCTAssertEqual(defaultInitial.placedSlots[1].row, 0)
        XCTAssertEqual(defaultInitial.placedSlots[2].activeWidgetID, IslandSystemWidgetID.wukongStage.rawValue)
        XCTAssertEqual(defaultInitial.placedSlots[2].slot.size, .small1x1)
        XCTAssertEqual(defaultInitial.placedSlots[2].column, 2)
        XCTAssertEqual(defaultInitial.placedSlots[2].row, 1)
        XCTAssertEqual(defaultInitial.placedSlots[3].activeWidgetID, "builtin.quicknote.scratchpad")
        XCTAssertEqual(defaultInitial.placedSlots[3].slot.size, .small1x1)
        XCTAssertEqual(defaultInitial.placedSlots[3].column, 3)
        XCTAssertEqual(defaultInitial.placedSlots[3].row, 1)

        // Explicit 6-slot Smart Stack fixture verifies stepping, drag-merging, depth capping, and pop/mount.
        var slots: [IslandBentoSlotConfig] = [
            IslandBentoSlotConfig(id: "slot.media", size: .wide2x1, stackWidgetIDs: ["builtin.media.nowPlaying"]),
            IslandBentoSlotConfig(id: "slot.focus", size: .small1x1, stackWidgetIDs: ["builtin.quicknote.scratchpad"]),
            IslandBentoSlotConfig(id: "slot.wukong", size: .small1x1, stackWidgetIDs: [IslandSystemWidgetID.wukongStage.rawValue]),
            IslandBentoSlotConfig(id: "slot.clipboardFlow", size: .wide2x1, stackWidgetIDs: [IslandSystemWidgetID.clipboardVault.rawValue, "builtin.flow.quickRuns"]),
            IslandBentoSlotConfig(id: "slot.captureCalendar", size: .small1x1, stackWidgetIDs: [IslandSystemWidgetID.captureCluster.rawValue, "builtin.calendar.agenda"]),
            IslandBentoSlotConfig(id: "slot.trayMini", size: .small1x1, stackWidgetIDs: [IslandSystemWidgetID.trayMini.rawValue])
        ]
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

    func testIslandWidgetDescriptorFamilySpecsStringKeyedJSONAndSanitization() throws {
        let rawJSON = """
        {
          "id": "com.example.focus.card",
          "pluginID": "spoofed.plugin",
          "displayNameKey": "focus.title",
          "iconName": "clock",
          "supportedSizes": ["small1x1", "wide2x1", "tall1x2"],
          "defaultSize": "wide2x1",
          "familySpecs": {
            "small1x1": { "summaryKey": "focus.s1", "supportsPreview": true },
            "wide2x1": { "summaryKey": "focus.s2", "supportsPreview": false },
            "canvas2x2": { "summaryKey": "focus.unsupported", "supportsPreview": true }
          }
        }
        """
        let decoded = try JSONDecoder().decode(IslandWidgetDescriptor.self, from: Data(rawJSON.utf8))
        XCTAssertEqual(decoded.familySpecs[.small1x1]?.summaryKey, "focus.s1")
        XCTAssertEqual(decoded.familySpecs[.small1x1]?.supportsPreview, true)
        XCTAssertEqual(decoded.familySpecs[.wide2x1]?.summaryKey, "focus.s2")
        XCTAssertEqual(decoded.familySpecs[.wide2x1]?.supportsPreview, false)
        XCTAssertNil(decoded.familySpecs[.canvas2x2], "Unsupported size familySpecs should be pruned at decode time")

        // Round-trip must emit a string-keyed JSON object (not Swift's default alternating key/value array).
        let reencoded = try JSONEncoder().encode(decoded)
        let jsonObject = try XCTUnwrap(JSONSerialization.jsonObject(with: reencoded) as? [String: Any])
        let familySpecsObject = try XCTUnwrap(jsonObject["familySpecs"] as? [String: Any])
        XCTAssertNotNil(familySpecsObject["small1x1"])
        XCTAssertNotNil(familySpecsObject["wide2x1"])

        // Sanitization rewrites pluginID and strips familySpecs for unsupported sizes.
        let sanitized = try XCTUnwrap(decoded.sanitizedForExternalPlugin(ownerPluginID: "com.example.focus"))
        XCTAssertEqual(sanitized.pluginID, "com.example.focus")
        XCTAssertEqual(Set(sanitized.familySpecs.keys), Set<IslandWidgetSize>([.small1x1, .wide2x1]))
        XCTAssertNil(sanitized.familySpecs[.canvas2x2])

        // Legacy manifests omitting `familySpecs` still decode with an empty dictionary.
        let legacyJSON = """
        {
          "id": "com.example.legacy.card",
          "pluginID": "com.example.legacy",
          "displayNameKey": "legacy.title",
          "iconName": "plugins"
        }
        """
        let legacyDecoded = try JSONDecoder().decode(IslandWidgetDescriptor.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(legacyDecoded.familySpecs.isEmpty)
    }

    func testBentoDeckFourSizeCycleSingleInstanceResizeAndNewDeclarativeNodes() throws {
        // 1. Interactive cycle covers all four Bento sizes (1×1, 2×1, 1×2, 2×2).
        XCTAssertEqual(
            IslandBentoDeckReducer.interactiveCycleSizes,
            [.small1x1, .wide2x1, .tall1x2, .canvas2x2]
        )
        XCTAssertEqual(IslandWidgetSize.tall1x2.shortGridLabel, "1×2")
        XCTAssertEqual(IslandWidgetSize.tall1x2.normalizedInteractiveSize, .tall1x2)
        XCTAssertEqual(IslandWidgetSize.canvas2x2.shortGridLabel, "2×2")

        // Persisted decks preserve 1×2 tall slots cleanly across sanitize.
        let tallDeck: [IslandBentoSlotConfig] = [
            IslandBentoSlotConfig(
                id: "slot.tall",
                size: .tall1x2,
                stackWidgetIDs: ["builtin.media.nowPlaying"]
            )
        ]
        XCTAssertEqual(IslandBentoDeckReducer.sanitizeDeck(tallDeck).first?.size, .tall1x2)

        // Descriptors declaring tall1x2 expose it directly in interactiveSupportedSizes.
        let fourSizeDescriptor = IslandWidgetDescriptor(
            id: "thirdparty.sample",
            pluginID: "thirdparty",
            displayNameKey: "sample",
            iconName: "sparkle",
            supportedSizes: [.small1x1, .tall1x2, .canvas2x2],
            defaultSize: .tall1x2
        )
        XCTAssertEqual(fourSizeDescriptor.interactiveSupportedSizes, [.small1x1, .tall1x2, .canvas2x2])

        // 2. Single-instance in-place resize: mounting an already-mounted widget with updateExistingSize: true
        //    updates its slot size cleanly to 1×2 without duplicating the widget.
        let initial: [IslandBentoSlotConfig] = [
            IslandBentoSlotConfig(
                id: "slot.clip",
                size: .small1x1,
                stackWidgetIDs: [IslandSystemWidgetID.clipboardVault.rawValue]
            ),
            IslandBentoSlotConfig(
                id: "slot.tray",
                size: .small1x1,
                stackWidgetIDs: [IslandSystemWidgetID.trayMini.rawValue]
            ),
        ]
        let resized = IslandBentoDeckReducer.mountWidget(
            slots: initial,
            widgetID: IslandSystemWidgetID.clipboardVault.rawValue,
            preferredSize: .tall1x2,
            updateExistingSize: true
        )
        XCTAssertEqual(resized.count, 2)
        XCTAssertEqual(resized[0].size, .tall1x2)
        XCTAssertEqual(resized[0].activeWidgetID, IslandSystemWidgetID.clipboardVault.rawValue)

        // Default behavior (updateExistingSize: false) focuses without resizing.
        let focusedOnly = IslandBentoDeckReducer.mountWidget(
            slots: initial,
            widgetID: IslandSystemWidgetID.clipboardVault.rawValue,
            preferredSize: .canvas2x2,
            updateExistingSize: false
        )
        XCTAssertEqual(focusedOnly.count, 2)
        XCTAssertEqual(focusedOnly[0].size, .small1x1)

        // 3. New declarative layout nodes (.metric, .grid, .spacer) round-trip cleanly.
        let snapshot = JadeDeclarativeViewSnapshot(
            title: "weather.title",
            iconName: "sunHorizon",
            nodes: [
                .metric(id: "m1", value: "22.5°C", label: "Shanghai", detail: "Clear", iconName: "sunHorizon", tone: .jade),
                .spacer(id: "sp1"),
                .grid(id: "g1", columns: 2, spacing: 6, children: [
                    .keyValue(id: "kv1", label: "Wind", value: "11.2 km/h", monospaced: true),
                    .keyValue(id: "kv2", label: "Humidity", value: "52%", monospaced: true),
                ]),
            ],
            revision: 3
        )
        let encoded = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: encoded)
        XCTAssertEqual(decoded, snapshot)
    }

    func testBentoDeckMountWidgetAtTargetInsertMergeAndReposition() {
        let base: [IslandBentoSlotConfig] = [
            IslandBentoSlotConfig(
                id: "slot.a",
                size: .small1x1,
                stackWidgetIDs: [IslandSystemWidgetID.clipboardVault.rawValue]
            ),
            IslandBentoSlotConfig(
                id: "slot.b",
                size: .small1x1,
                stackWidgetIDs: [IslandSystemWidgetID.trayMini.rawValue]
            ),
        ]

        // 1. Drop a new widget before slot.a inserts at index 0 with requested size.
        let insertedBefore = IslandBentoDeckReducer.mountWidgetAtTarget(
            slots: base,
            widgetID: IslandSystemWidgetID.wukongStage.rawValue,
            preferredSize: .wide2x1,
            targetSlotID: "slot.a",
            insertAfter: false,
            mergeIntoTargetSlot: false
        )
        XCTAssertEqual(insertedBefore.count, 3)
        XCTAssertEqual(insertedBefore[0].activeWidgetID, IslandSystemWidgetID.wukongStage.rawValue)
        XCTAssertEqual(insertedBefore[0].size, .wide2x1)
        XCTAssertEqual(insertedBefore[1].id, "slot.a")

        // 2. Drop a new widget onto slot.b with mergeIntoTargetSlot creates a Smart Stack and focuses the new widget.
        let merged = IslandBentoDeckReducer.mountWidgetAtTarget(
            slots: base,
            widgetID: IslandSystemWidgetID.wukongStage.rawValue,
            preferredSize: .small1x1,
            targetSlotID: "slot.b",
            insertAfter: false,
            mergeIntoTargetSlot: true
        )
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[1].stackWidgetIDs, [
            IslandSystemWidgetID.trayMini.rawValue,
            IslandSystemWidgetID.wukongStage.rawValue,
        ])
        XCTAssertEqual(merged[1].activeWidgetID, IslandSystemWidgetID.wukongStage.rawValue)

        // 3. Dropping an already-mounted widget after slot.b repositions it and updates its size to tall1x2 without duplicating.
        let repositioned = IslandBentoDeckReducer.mountWidgetAtTarget(
            slots: base,
            widgetID: IslandSystemWidgetID.clipboardVault.rawValue,
            preferredSize: .tall1x2,
            targetSlotID: "slot.b",
            insertAfter: true,
            mergeIntoTargetSlot: false
        )
        XCTAssertEqual(repositioned.count, 2)
        XCTAssertEqual(repositioned[0].id, "slot.b")
        XCTAssertEqual(repositioned[1].activeWidgetID, IslandSystemWidgetID.clipboardVault.rawValue)
        XCTAssertEqual(repositioned[1].size, .tall1x2)
    }

    func testAudioPlaybackTransformsJinguBangAcrossIslandStatesPreservingConservation() {
        for state: WukongShellState in [.dormant, .awake, .expanded, .result] {
            let playing = WukongStateProjector.project(
                state: state,
                isDetachedCapsule: false,
                companionMode: .wukong,
                isDragMagnetActive: false,
                activeTasks: 0,
                mistEnabled: false,
                isWeftVisible: false,
                isMediaPlaying: true
            )
            XCTAssertEqual(
                playing.propForm,
                .audioWaveString,
                "Expected Ruyi Jingu Bang to transform into .audioWaveString during playback in state \(state)"
            )
        }

        // Single-click compact state morphs into .audioWaveString during playback (preserving .searchRing when silent),
        // while drag magnet, Weft, rake haul, and error still exclusively claim the Ruyi Staff.
        let compact = WukongStateProjector.project(
            state: .compact,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: false,
            isMediaPlaying: true
        )
        XCTAssertEqual(compact.propForm, .audioWaveString)

        let dragMagnet = WukongStateProjector.project(
            state: .expanded,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: true,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: false,
            isMediaPlaying: true
        )
        XCTAssertEqual(dragMagnet.propForm, .fulcrumRake)

        let weft = WukongStateProjector.project(
            state: .dormant,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: true,
            isMediaPlaying: true
        )
        XCTAssertEqual(weft.propForm, .goldenWeftBeam)

        let rake = WukongStateProjector.project(
            state: .expanded,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: false,
            rakeLockTarget: CGPoint(x: 320, y: 400),
            isMediaPlaying: true
        )
        XCTAssertEqual(rake.propForm, .nineToothedRake)

        let error = WukongStateProjector.project(
            state: .error,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: false,
            isMediaPlaying: true
        )
        XCTAssertEqual(error.propForm, .pillarBang)

        // When playback stops, expanded Jingu Bang returns cleanly to .expandedFrame.
        let silentExpanded = WukongStateProjector.project(
            state: .expanded,
            isDetachedCapsule: false,
            companionMode: .wukong,
            isDragMagnetActive: false,
            activeTasks: 0,
            mistEnabled: false,
            isWeftVisible: false,
            isMediaPlaying: false
        )
        XCTAssertEqual(silentExpanded.propForm, .expandedFrame)
    }
}
