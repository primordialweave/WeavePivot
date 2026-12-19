import AppKit
import CoreGraphics
import Foundation
import Observation
import os
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem
@testable import WeaveMediaUI

extension IslandStageTests {
    @MainActor
    func testNonActivatingThreePokeEscalationAndZeroFPSDormantSnap() {
        let isolatedDragBoard = NSPasteboard(name: NSPasteboard.Name("test.wukong.poke.\(UUID().uuidString)"))
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        host.reduceMotion = false
        var prefs = IslandPreferences.defaults
        prefs.companionMode = .wukong
        prefs.companionLiveliness = .lively
        host.applyIslandPreferences(prefs)

        // Wake into non-activating `.awake` (`holdsKey == false`).
        host.debugDispatchForProof(.pointerEntered)
        let gen = host.context.generation
        host.debugDispatchForProof(.hoverWakeExpired(generation: gen))
        XCTAssertEqual(host.context.state, .awake)
        XCTAssertFalse(host.context.holdsKey)

        // 1st poke -> playfulSquint without taking keyboard focus.
        host.handleWukongPoke()
        XCTAssertEqual(host.motion.wukongOverrideTemperament, .playfulSquint)
        XCTAssertFalse(host.context.holdsKey)

        // 2nd poke -> cheekyWink.
        host.handleWukongPoke()
        XCTAssertEqual(host.motion.wukongOverrideTemperament, .cheekyWink)
        XCTAssertFalse(host.context.holdsKey)

        // 3rd poke -> fieryGolden + backflip impulse.
        host.handleWukongPoke()
        XCTAssertEqual(host.motion.wukongOverrideTemperament, .fieryGolden)
        XCTAssertTrue(host.motion.needsWukongVSyncTick)

        // Collapsing back to `.dormant` immediately snaps all Wukong springs to 0-FPS rest (`needsWukongVSyncTick == false`).
        host.debugDispatchForProof(.pointerLeft)
        XCTAssertEqual(host.context.state, .dormant)
        XCTAssertNil(host.motion.wukongOverrideTemperament)
        XCTAssertFalse(host.motion.needsWukongVSyncTick)
        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testVolumeConservingSwallowAppliesOrthogonalHeightAndWidthImpulses() {
        let isolatedDragBoard = NSPasteboard(name: NSPasteboard.Name("test.wukong.swallow.\(UUID().uuidString)"))
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        host.reduceMotion = false
        var prefs = IslandPreferences.defaults
        prefs.companionMode = .wukong
        host.applyIslandPreferences(prefs)

        host.triggerSwallowReceptiveDip()
        XCTAssertEqual(host.motion.swallowHeightDelta, WukongLiquidSwallowSpec.receptiveHeightDelta, accuracy: 0.01)
        XCTAssertEqual(host.motion.swallowWidthDelta, WukongLiquidSwallowSpec.receptiveWidthDelta, accuracy: 0.01)

        host.triggerSwallowSettle()
        XCTAssertEqual(host.motion.swallowHeightDelta, WukongLiquidSwallowSpec.impactHeightDelta, accuracy: 0.01)
        XCTAssertEqual(host.motion.swallowWidthDelta, WukongLiquidSwallowSpec.impactWidthDelta, accuracy: 0.01)
        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testWeaveWeftCoupledWindBrushPropagatesToNeighborsWithCooldown() {
        let weft = WeaveWeftHost()
        let a0 = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Alpha"),
            plainText: "Alpha",
            contentFingerprint: "wukong-weft-alpha",
            updatedAt: Date(timeIntervalSinceReferenceDate: 1)
        )
        let a1 = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Beta"),
            plainText: "Beta",
            contentFingerprint: "wukong-weft-beta",
            updatedAt: Date(timeIntervalSinceReferenceDate: 2)
        )
        let a2 = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Gamma"),
            plainText: "Gamma",
            contentFingerprint: "wukong-weft-gamma",
            updatedAt: Date(timeIntervalSinceReferenceDate: 3)
        )
        weft.updateAssets([a0, a1, a2])
        XCTAssertEqual(weft.displayedItems.map(\.id), [a0.id, a1.id, a2.id])

        var settings = UserSettings.defaults
        var island = IslandPreferences.defaults
        island.companionMode = .wukong
        island.companionLiveliness = .lively
        settings.applyIslandPreferences(island)
        weft.applySettings(settings)

        guard !weft.reduceMotion else {
            weft.shutDown()
            return
        }

        weft.applyCoupledWindBrush(primaryID: a1.id, horizontalVelocityPtPerSec: 460, timestamp: 20.0)
        weft.pendulumPhysics.step(dt: 1.0 / 60.0)
        let primary = weft.pendulumPhysics.channel(for: a1.id).angleDegrees
        let left = weft.pendulumPhysics.channel(for: a0.id).angleDegrees
        let right = weft.pendulumPhysics.channel(for: a2.id).angleDegrees
        XCTAssertGreaterThan(primary, 0.8)
        XCTAssertEqual(left, primary * Double(WukongWeftPendulumBank.neighborCoupling), accuracy: 0.05)
        XCTAssertEqual(right, left, accuracy: 0.001)

        // Cooldown deduplicates opposite brush within 180 ms.
        weft.applyCoupledWindBrush(primaryID: a1.id, horizontalVelocityPtPerSec: -600, timestamp: 20.08)
        weft.pendulumPhysics.step(dt: 1.0 / 120.0)
        XCTAssertGreaterThan(weft.pendulumPhysics.channel(for: a1.id).angleDegrees, primary)

        // Stepping until convergence sleeps the pendulum driver automatically (`isAwake == false`).
        for _ in 0..<260 {
            weft.pendulumPhysics.step(dt: 1.0 / 60.0)
        }
        XCTAssertFalse(weft.pendulumPhysics.isAwake)
        XCTAssertEqual(weft.pendulumPhysics.channel(for: a1.id).angleDegrees, 0, accuracy: 0.001)

        weft.shutDown()
    }

    @MainActor
    func testBlackGoldBentoSmartStackPersistentSearchAndFlyingCopyBead() {
        let isolatedDragBoard = NSPasteboard(name: NSPasteboard.Name("test.wukong.v4bento.\(UUID().uuidString)"))
        var copiedShelf: IslandShelfItem?
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            onShelfItemClicked: { copiedShelf = $0 },
            dragPasteboard: isolatedDragBoard
        )
        host.reduceMotion = false
        host.applyIslandPreferences(.defaults)
        XCTAssertEqual(host.islandPreferences.rimPalette, .goldenWeft)
        XCTAssertEqual(host.effectiveIslandOptics.shaderRGB.x, IslandAccentOptics.obsidianGold.shaderRGB.x, accuracy: 0.001)
        XCTAssertEqual(host.bentoDeckSolution.occupiedCells, 8)

        // The same search row stays visible when switching compartments.
        host.selectCompartment(.hub)
        XCTAssertEqual(host.context.state, .expanded)
        XCTAssertTrue(host.showsSearchField)
        for compartment in host.availableCompartments {
            host.selectCompartment(compartment)
            XCTAssertTrue(host.showsSearchField)
        }
        host.selectCompartment(.hub)
        XCTAssertFalse(host.isBentoEditing)
        let basePreferredHeight = host.expandedContentMetrics(for: host.context).belowNeckHeight
        let baseExpandedHeight = host.layout.islandRect.height

        // Toggle below-Island widget gallery card -> Island body stays compact while detached accessory card opens & Wukong becomes `.curious`.
        host.setBentoEditing(true)
        XCTAssertTrue(host.isBentoEditing)
        XCTAssertEqual(host.currentWukongVisorExpression, .curious)
        let editingMetrics = host.expandedContentMetrics(for: host.context)
        XCTAssertEqual(editingMetrics.belowNeckHeight, basePreferredHeight, accuracy: 0.5)
        XCTAssertGreaterThan(editingMetrics.belowIslandAccessoryHeight, 100)
        XCTAssertEqual(host.layout.islandRect.height, baseExpandedHeight, accuracy: 0.5)
        XCTAssertNotNil(host.layout.belowAccessoryRect)

        // First Esc exits Bento edit mode without collapsing the Island.
        XCTAssertTrue(host.handleEscape())
        XCTAssertFalse(host.isBentoEditing)
        XCTAssertEqual(host.context.state, .expanded)

        // Focusing the persistent field does not relayout the current compartment.
        let beforeFocus = host.focusToken
        host.focusSearch()
        XCTAssertTrue(host.showsSearchField)
        XCTAssertGreaterThan(host.focusToken, beforeFocus)
        XCTAssertEqual(host.currentWukongVisorExpression, .fiery)
        XCTAssertEqual(host.layout.islandRect.height, baseExpandedHeight)
        host.queryText = "no-matching-island-result-7a8c"
        XCTAssertLessThan(host.layout.islandRect.height, baseExpandedHeight)
        XCTAssertTrue(host.handleEscape())
        XCTAssertTrue(host.showsSearchField)
        XCTAssertTrue(host.queryText.isEmpty)
        XCTAssertEqual(host.layout.islandRect.height, baseExpandedHeight)
        XCTAssertEqual(host.context.state, .expanded)

        // Smart Stack step increments flip revision and swaps active widget ID cleanly.
        var stackPrefs = host.islandPreferences
        stackPrefs.bentoSlots = [
            IslandBentoSlotConfig(
                id: "slot.clipboardFlow",
                size: .wide2x1,
                stackWidgetIDs: [IslandSystemWidgetID.clipboardVault.rawValue, "builtin.flow.quickRuns"]
            )
        ]
        host.applyIslandPreferences(stackPrefs)
        host.stepBentoSmartStack(slotID: "slot.clipboardFlow", delta: 1)
        XCTAssertEqual(host.bentoStackFlipRevision["slot.clipboardFlow"], 1)
        let activeAfterFlip = host.bentoDeckSolution.placedSlots.first(where: { $0.id == "slot.clipboardFlow" })?.activeWidgetID
        XCTAssertEqual(activeAfterFlip, "builtin.flow.quickRuns")

        // Clicking a clipboard Bento item emits the Flying Gold Copy Bead + Joy visor expression.
        let sampleClip = IslandShelfItem(
            id: "clip-gold-1",
            kind: .text,
            title: "Obsidian Gold",
            subtitle: "Now",
            assetUUID: nil,
            assetScope: .clipboardHistory
        )
        let prevBeadToken = host.motion.copyGoldBeadToken
        host.copyBentoItemWithGoldBead(sampleClip)
        XCTAssertEqual(copiedShelf?.id, "clip-gold-1")
        XCTAssertEqual(host.motion.copyGoldBeadToken, prevBeadToken + 1)
        XCTAssertEqual(host.currentWukongVisorExpression, .joy)

        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testResidentLeftWukongDormantWingHoverBloomEnlargedBentoAndObsidianGoldIsolation() {
        // 1. Enlarged Bento grid & popup proportions.
        XCTAssertEqual(IslandBentoGridSolver.unitCellWidth, 148)
        XCTAssertEqual(IslandBentoGridSolver.unitCellHeight, 100)
        XCTAssertNotEqual(JadeTooltipVisualStyle.obsidianGold, JadeTooltipVisualStyle.celadonJade)

        // 2. Wingless `.dormant` main notch + standalone left-of-notch Wukong perch,
        //    and hover dual-wing expansion + Wukong 360° backflip vault into left wing (`ADR-030` V4.4).
        let notch = notchedScreen()
        let plainDormant = IslandLayoutEngine.layout(
            state: .dormant,
            on: notch,
            hasResidentCompanion: false,
            isPointerHoveringDormant: false
        )!
        let residentDormant = IslandLayoutEngine.layout(
            state: .dormant,
            on: notch,
            hasResidentCompanion: true,
            isPointerHoveringDormant: false
        )!
        let hoveredDormant = IslandLayoutEngine.layout(
            state: .dormant,
            on: notch,
            hasResidentCompanion: true,
            isPointerHoveringDormant: true,
            isWeftVisible: false
        )!
        let weftHoverDormant = IslandLayoutEngine.layout(
            state: .dormant,
            on: notch,
            hasResidentCompanion: true,
            isPointerHoveringDormant: true,
            isWeftVisible: true
        )!
        // Main notch in `.dormant` stays wingless (`width == gapWidth`, `earRadius == 0`), even with resident Wukong.
        XCTAssertEqual(plainDormant.islandRect.width, residentDormant.islandRect.width, accuracy: 0.5)
        XCTAssertEqual(residentDormant.earRadius, 0, accuracy: 0.01)
        XCTAssertNil(plainDormant.externalCompanionRect)

        // Resident Wukong sits as a standalone `40 × 28 pt` menu-bar-height pill to the left of the physical notch.
        let perch = try! XCTUnwrap(residentDormant.externalCompanionRect)
        XCTAssertEqual(perch.width, 40, accuracy: 0.1)
        XCTAssertEqual(perch.height, 28, accuracy: 0.1)
        XCTAssertLessThan(perch.maxX, residentDormant.islandRect.minX - 6)
        let perchScreenCenter = CGPoint(
            x: residentDormant.externalCompanionScreenRect!.midX,
            y: residentDormant.externalCompanionScreenRect!.midY
        )
        XCTAssertTrue(residentDormant.containsDormantClickPoint(perchScreenCenter))
        XCTAssertTrue(residentDormant.containsInHoverZone(perchScreenCenter, currentlyInside: false))

        // On hover (and while Golden Weft is unfurled), dual wings match Wukong's compact width (`+100 pt`), `externalCompanionRect` clears
        // as Wukong vaults inside `leftWingRect`, and hover/Weft keeps clean zero chin bulge (`belowNeckHeight == 0`).
        XCTAssertGreaterThanOrEqual(hoveredDormant.islandRect.width, residentDormant.islandRect.width + 96)
        XCTAssertNil(hoveredDormant.externalCompanionRect)
        let insideWingPill = try! XCTUnwrap(hoveredDormant.wukongCollarPillRect(showsWukong: true, hasDormantCollar: true))
        XCTAssertLessThan(insideWingPill.maxX, hoveredDormant.cameraExclusionRect!.minX - 3)
        XCTAssertEqual(hoveredDormant.islandRect.height, notch.safeAreaTop, accuracy: 0.1)
        XCTAssertEqual(weftHoverDormant.islandRect.height, notch.safeAreaTop, accuracy: 0.1)

        // 3. Host hover wake triggers 360° backflip wing-vault token, keeps dual wings open with Golden Weft,
        //    and retracts back to wingless external perch on leave.
        let isolatedDragBoard = NSPasteboard(name: NSPasteboard.Name("test.wukong.residentwing.\(UUID().uuidString)"))
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        host.reduceMotion = false
        let weft = WeaveWeftHost()
        XCTAssertEqual(host.accentMaterial, .amberHoney)
        XCTAssertEqual(weft.accentMaterial, .amberHoney)

        var prefs = IslandPreferences.defaults
        prefs.companionMode = .wukong
        prefs.hoverAction = .rimShimmerOnly
        host.applyIslandPreferences(prefs)
        XCTAssertFalse(host.isHoveringDormantIsland)
        XCTAssertNotNil(host.layout.externalCompanionRect)
        let initialVaultToken = host.motion.wukongWingVaultToken

        host.debugDispatchForProof(.pointerEntered)
        XCTAssertEqual(host.context.state, .dormant)
        XCTAssertTrue(host.isHoveringDormantIsland)
        XCTAssertNil(host.layout.externalCompanionRect)
        XCTAssertEqual(host.motion.wukongWingVaultToken, initialVaultToken + 1)
        XCTAssertGreaterThan(host.motion.wukongWingVaultDirection, 0)
        XCTAssertTrue(host.motion.isWukongBackflipping)

        host.debugDispatchForProof(.pointerLeft)
        XCTAssertFalse(host.isHoveringDormantIsland)
        XCTAssertNotNil(host.layout.externalCompanionRect)
        XCTAssertEqual(host.motion.wukongWingVaultToken, initialVaultToken + 2)
        XCTAssertLessThan(host.motion.wukongWingVaultDirection, 0)
        XCTAssertFalse(host.motion.needsWukongVSyncTick)

        host.selectCompartment(.hub)
        XCTAssertEqual(host.context.state, .expanded)
        let activeScreenTop = IslandScreenTop(
            displayID: 0,
            screenFrame: host.layout.screenFrame,
            visibleFrame: host.layout.screenFrame,
            safeAreaTop: host.layout.safeAreaTop,
            auxLeft: nil,
            auxRight: nil
        )
        XCTAssertGreaterThanOrEqual(
            host.layout.islandRect.width,
            min(650, IslandLayoutEngine.maxElasticWidth(for: activeScreenTop))
        )
        let wideDeck = IslandBentoDeckReducer.solve(
            slots: host.effectiveBentoSlots,
            availableWidgetIDs: nil,
            maxCanvasWidth: Double(IslandLayoutEngine.maxElasticBodyWidth)
        )
        let wideNotchLayout = IslandLayoutEngine.layout(
            state: .expanded,
            on: notchedScreen(),
            expandedContent: .modularBento(solution: wideDeck.gridSolution, hasWidgetDrawer: false)
        )
        XCTAssertGreaterThanOrEqual(wideNotchLayout?.islandRect.width ?? 0, 650)

        weft.shutDown()
        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testV45ObsidianGoldJadeMaterialAndMenuBarHeightBareWukongInvariants() {
        // 1. 10th stone variety `.obsidianGold` (`鎏金墨玉`) resolves cleanly into `IslandAccentOptics.obsidianGold`.
        let resolvedOptics = IslandAccentOptics.resolve(for: .obsidianGold)
        XCTAssertEqual(resolvedOptics, .obsidianGold)
        XCTAssertEqual(JadeMaterial.obsidianGold.rawValue, "obsidianGold")
        XCTAssertGreaterThan(JadeMaterial.obsidianGold.spec.luster, 0.5)

        // 2. Menu-bar-height bare Wukong collar frame remains `40 × 28 pt` inside the `32 pt` menu-bar band
        //    so the full `38 × 28 pt` 3D Obsidian-Gold Jade Monkey Head perches directly left of the hardware notch.
        XCTAssertEqual(IslandLayout.wukongCollarPillSize.width, 40, accuracy: 0.01)
        XCTAssertEqual(IslandLayout.wukongCollarPillSize.height, 28, accuracy: 0.01)
    }

    @MainActor
    func testWukongObservableBackflipSettlementVSyncWakeupDistinctPokesAndDormantHoverWake() {
        let isolatedDragBoard = NSPasteboard(name: NSPasteboard.Name("test.wukong.expr.fix.\(UUID().uuidString)"))
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        host.reduceMotion = false
        var prefs = IslandPreferences.defaults
        prefs.companionMode = .wukong
        prefs.companionLiveliness = .lively
        prefs.hoverAction = .rimShimmerOnly
        host.applyIslandPreferences(prefs)

        // 1. Resting `.dormant` starts `.doze` with VSync asleep (`0 fps`).
        XCTAssertEqual(host.currentWukongVisorExpression, .doze)
        XCTAssertFalse(host.motion.needsWukongVSyncTick)

        // 2. Hovering in `.dormant` triggers backflip wing vault AND emits an Observation change on `needsWukongVSyncTick`.
        let vsyncNotified = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = host.motion.needsWukongVSyncTick
        } onChange: {
            vsyncNotified.withLock { $0 = true }
        }
        host.debugDispatchForProof(.pointerEntered)
        XCTAssertTrue(vsyncNotified.withLock { $0 }, "Waking Wukong physics must notify Observation so WukongVSyncDriver turns on")
        XCTAssertTrue(host.motion.isWukongBackflipping)
        XCTAssertEqual(host.currentWukongVisorExpression, .backflip)

        // 3. Stepping physics past 0.52s emits an Observation change on `isWukongBackflipping` and settles `.dormant` hover into `.calm` (not `.doze` or stuck `.backflip`).
        let backflipEndedNotified = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = host.currentWukongVisorExpression
        } onChange: {
            backflipEndedNotified.withLock { $0 = true }
        }
        for _ in 0..<45 {
            host.motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: false)
        }
        XCTAssertTrue(backflipEndedNotified.withLock { $0 }, "Finishing backflip must notify Observation so Wukong views leave `.backflip`")
        XCTAssertFalse(host.motion.isWukongBackflipping)
        XCTAssertEqual(host.currentWukongVisorExpression, .calm)

        // 4. Settling all springs puts VSync back to sleep; subsequent gaze input wakes VSync via Observation again.
        for _ in 0..<180 {
            host.motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: false)
        }
        XCTAssertFalse(host.motion.needsWukongVSyncTick)

        let gazeWokeVSync = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = host.motion.needsWukongVSyncTick
        } onChange: {
            gazeWokeVSync.withLock { $0 = true }
        }
        let gaze = WukongSphericalGaze.project(from: CGPoint(x: 100, y: 16), to: CGPoint(x: 260, y: 120), gain: 1.0)
        host.motion.setWukongGazeTarget(gaze, reduceMotion: false)
        XCTAssertTrue(gazeWokeVSync.withLock { $0 }, "Pointer gaze after VSync hibernation must re-wake WukongVSyncDriver")
        XCTAssertTrue(host.motion.needsWukongVSyncTick)

        // 5. Expanded 3-poke combo yields 3 distinct expressions: 1st `.joy` -> 2nd `.wink` -> 3rd `.backflip` -> `.fiery`.
        host.selectCompartment(.hub)
        host.motion.cancelWukongBackflip()
        XCTAssertEqual(host.currentWukongVisorExpression, .calm)

        host.handleWukongPoke()
        XCTAssertEqual(host.currentWukongVisorExpression, .joy)

        host.handleWukongPoke()
        XCTAssertEqual(host.currentWukongVisorExpression, .wink)

        host.handleWukongPoke()
        XCTAssertEqual(host.currentWukongVisorExpression, .backflip)

        for _ in 0..<45 {
            host.motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: false)
        }
        XCTAssertFalse(host.motion.isWukongBackflipping)
        XCTAssertEqual(host.currentWukongVisorExpression, .fiery)

        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testGoldenZenModeAndDormantOverridesDriveFullWukongExpressionsWhileClassicStaysSilent() {
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        host.reduceMotion = false

        var goldenZenPrefs = IslandPreferences.defaults
        goldenZenPrefs.companionMode = .goldenZen
        goldenZenPrefs.companionLiveliness = .lively
        host.applyIslandPreferences(goldenZenPrefs)

        XCTAssertTrue(host.isWukongVisorEnabled, ".goldenZen renders Wukong visor so expressions & pokes must stay active")
        XCTAssertFalse(host.showsResidentWukong, ".goldenZen hides Wukong in wingless dormant")
        XCTAssertEqual(host.currentWukongVisorExpression, .doze)

        // Dormant copy/collect reaction (`savorSmile`) must display even in `.dormant` (`.goldenZen` & `.wukong`).
        host.triggerTemporaryWukongTemperament(.savorSmile, duration: 1.6)
        XCTAssertEqual(host.currentWukongVisorExpression, .savor)

        // Opening Golden Weft while `.dormant` enables Wukong poke & hover greeting in `.goldenZen`.
        host.setWeftVisible(true)
        host.motion.wukongOverrideTemperament = nil
        XCTAssertEqual(host.currentWukongVisorExpression, .curious)

        host.handleWukongHoverGreeting()
        XCTAssertEqual(host.currentWukongVisorExpression, .wink)

        host.handleWukongPoke()
        XCTAssertEqual(host.currentWukongVisorExpression, .joy)
        host.handleWukongPoke()
        XCTAssertEqual(host.currentWukongVisorExpression, .wink)
        host.handleWukongPoke()
        XCTAssertEqual(host.currentWukongVisorExpression, .backflip)
        for _ in 0..<45 {
            host.motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: false)
        }
        XCTAssertEqual(host.currentWukongVisorExpression, .fiery)

        host.setWeftVisible(false)
        XCTAssertEqual(host.currentWukongVisorExpression, .doze)

        // Switching to `.classic` keeps Wukong serene (no pokes/overrides) while preserving the open-collar slot.
        var classicPrefs = IslandPreferences.defaults
        classicPrefs.companionMode = .classic
        host.applyIslandPreferences(classicPrefs)
        XCTAssertFalse(host.isWukongVisorEnabled)
        XCTAssertFalse(host.showsResidentWukong)
        host.selectCompartment(.hub)
        host.handleWukongPoke()
        XCTAssertNil(host.motion.wukongOverrideTemperament)

        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testBelowIslandGallerySingleSizeTrueScaleShowcaseSteppingAndDirectDrop() {
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )

        // 1. Drawer height accommodates Row 1 + full 2-row 1:1 widget showcase (`210pt` stage) + footer.
        XCTAssertGreaterThanOrEqual(IslandExpandedContentMetrics.widgetDrawerHeight, 300)

        // 2. Active gallery plugin flattens its widgets into one-size-per-card showcase items and steps circularly.
        let items = host.activeGalleryShowcaseItems
        XCTAssertGreaterThan(items.count, 1)
        let firstItem = items[0]
        XCTAssertEqual(host.activeGalleryShowcaseItem, firstItem)

        host.stepGalleryShowcase(delta: 1)
        XCTAssertEqual(host.activeGalleryShowcaseIndex, 1)
        XCTAssertEqual(host.activeGalleryShowcaseItem, items[1])

        host.stepGalleryShowcase(delta: -2)
        XCTAssertEqual(host.activeGalleryShowcaseIndex, items.count - 1)

        // 3. Selecting a specific `(widgetID, size)` jumps directly to that single-size showcase card.
        if let multiSizeItem = items.first(where: { $0.widget.supportedSizes.count > 1 }),
           let alternateSize = multiSizeItem.widget.supportedSizes.first(where: { $0 != multiSizeItem.size }) {
            host.selectGalleryShowcase(widgetID: multiSizeItem.widget.id, size: alternateSize)
            XCTAssertEqual(host.activeGalleryShowcaseItem?.widget.id, multiSizeItem.widget.id)
            XCTAssertEqual(host.activeGalleryShowcaseItem?.size, alternateSize)
        }

        // 4. Direct drop from gallery onto a target slot mounts/repositions at that slot, and exiting edit clears drag state.
        //    Free 2 cells first because the default Obsidian Gold deck occupies all 8/8 cells.
        host.setBentoEditing(true)
        if let tallSlot = host.effectiveBentoSlots.first(where: { $0.size == .tall1x2 }) {
            host.removeBentoSlotOrActiveWidget(slotID: tallSlot.id)
        }
        let targetSlotID = host.effectiveBentoSlots.first?.id
        host.dropGalleryWidget(
            IslandSystemWidgetID.trayMini.rawValue,
            size: .wide2x1,
            targetSlotID: targetSlotID,
            insertAfter: false,
            mergeIntoTargetSlot: false
        )
        XCTAssertEqual(host.effectiveBentoSlots.first?.activeWidgetID, IslandSystemWidgetID.trayMini.rawValue)
        XCTAssertEqual(host.effectiveBentoSlots.first?.size, .wide2x1)

        host.motion.galleryDrag = IslandGalleryDragSession(
            widgetID: IslandSystemWidgetID.trayMini.rawValue,
            size: .small1x1,
            cardSize: CGSize(width: 149, height: 100),
            pointerInCanvas: CGPoint(x: 200, y: 120),
            grabOffset: .zero,
            isOverIslandDropZone: true,
            hoveredTargetSlotID: targetSlotID,
            hoveredDropIntent: .reorderBefore,
            velocityTilt: 2.0
        )
        host.setBentoEditing(false)
        XCTAssertNil(host.motion.galleryDrag)

        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testAudioPlaybackAcceleratesIslandGoldRimAndRecoversOnStopOrMist() async {
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        host.reduceMotion = false
        var prefs = IslandPreferences.defaults
        prefs.companionMode = .wukong
        prefs.showsDormantLiveWings = true
        prefs.rimStyle = .pulseOnEvent
        host.applyIslandPreferences(prefs)

        // 1. Silent baseline: calm sweep duration, no expanded media rim beam.
        XCTAssertFalse(host.isMediaPlaybackActive)
        XCTAssertEqual(host.goldRimAmbientCycleDuration, DormantGoldRimPalette.ambientDefaultDuration, accuracy: 0.001)
        XCTAssertEqual(host.borderBeamCycleDuration, IslandJadeBorderBeamLayerView.defaultCycleDuration, accuracy: 0.001)
        XCTAssertFalse(host.showsMediaGoldRimBeam)

        // 2. Active playback detected even when a higher-priority Calendar wing wins dormant display.
        let snapshots: [IslandWidgetLiveWingSnapshot] = [
            IslandWidgetLiveWingSnapshot(
                widgetID: "builtin.calendar.nextMeeting",
                iconName: "calendar",
                leftLabel: "Standup",
                rightLabel: "2m",
                badgeCount: nil,
                priority: 24
            ),
            IslandWidgetLiveWingSnapshot(
                widgetID: "builtin.media.nowplaying",
                iconName: "music",
                leftLabel: "Qingyin",
                rightLabel: "♪",
                badgeCount: nil,
                priority: 18
            )
        ]
        host.onFetchIslandLiveWingSnapshots = { snapshots }
        await host.refreshIslandLiveWingsNow()

        XCTAssertTrue(host.isMediaPlaybackActive)
        XCTAssertEqual(host.goldRimAmbientCycleDuration, DormantGoldRimPalette.ambientMediaPlaybackDuration, accuracy: 0.001)
        XCTAssertLessThan(host.goldRimAmbientCycleDuration, DormantGoldRimPalette.ambientDefaultDuration)
        XCTAssertEqual(host.borderBeamCycleDuration, IslandJadeBorderBeamLayerView.mediaPlaybackCycleDuration, accuracy: 0.001)
        XCTAssertLessThan(host.borderBeamCycleDuration, IslandJadeBorderBeamLayerView.defaultCycleDuration)

        // Soundwave string phase advances while active and resets cleanly to 0 when stopped.
        host.motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: true)
        XCTAssertGreaterThan(host.motion.wukongAudioPhase, 0)
        host.motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: false)
        XCTAssertEqual(host.motion.wukongAudioPhase, 0, accuracy: 0.0001)

        // 3. Expanding the Island enables the accelerated golden rim perimeter flow unless goldRimStyle == .hidden.
        host.selectCompartment(.hub)
        if !ProcessInfo.processInfo.isLowPowerModeEnabled {
            XCTAssertTrue(host.showsMediaGoldRimBeam)
        }
        prefs.rimStyle = .hidden
        host.applyIslandPreferences(prefs)
        XCTAssertFalse(host.showsMediaGoldRimBeam)
        XCTAssertFalse(host.goldRimAmbientActive)

        // 4. Mist Shield immediately suppresses media playback state and restores calm rim cadence.
        prefs.rimStyle = .ambientFlow
        host.applyIslandPreferences(prefs)
        host.setMistEnabled(true)
        XCTAssertFalse(host.isMediaPlaybackActive)
        XCTAssertFalse(host.showsMediaGoldRimBeam)
        XCTAssertEqual(host.goldRimAmbientCycleDuration, DormantGoldRimPalette.ambientDefaultDuration, accuracy: 0.001)

        // 5. Disabling Mist Shield + stopping playback stays cleanly idle.
        host.onFetchIslandLiveWingSnapshots = { [] }
        host.setMistEnabled(false)
        await host.refreshIslandLiveWingsNow()
        XCTAssertFalse(host.isMediaPlaybackActive)
        XCTAssertFalse(host.showsMediaGoldRimBeam)
        XCTAssertEqual(host.goldRimAmbientCycleDuration, DormantGoldRimPalette.ambientDefaultDuration, accuracy: 0.001)

        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testSystemBentoWidgetsLayoutMetricsAndMultiSizeInsetRendering() {
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        host.recentClipboardItems = [
            IslandShelfItem(id: "c1", kind: .text, title: "Release Notes", subtitle: "Text", previewText: "Obsidian Gold inset"),
            IslandShelfItem(id: "c2", kind: .link, title: "https://example.com", subtitle: "URL"),
            IslandShelfItem(id: "c3", kind: .image, title: "shot.png", subtitle: "PNG"),
            IslandShelfItem(id: "c4", kind: .file, title: "spec.pdf", subtitle: "PDF"),
            IslandShelfItem(id: "c5", kind: .text, title: "swift test", subtitle: "Text")
        ]
        host.recentShelfItems = [
            IslandShelfItem(id: "s1", kind: .image, title: "mockup.png", subtitle: "PNG"),
            IslandShelfItem(id: "s2", kind: .file, title: "brief.pdf", subtitle: "PDF"),
            IslandShelfItem(id: "s3", kind: .text, title: "notes.md", subtitle: "MD"),
            IslandShelfItem(id: "s4", kind: .link, title: "https://docs.local", subtitle: "URL")
        ]
        host.clipboardTotalCount = 12
        host.deskTotalCount = 4

        // Capture cluster now exposes all 4 footprints, while Wukong remains compact 1x1 / 2x1.
        XCTAssertEqual(
            IslandSystemWidgetID.captureCluster.descriptor.supportedSizes,
            [.small1x1, .wide2x1, .tall1x2, .canvas2x2]
        )
        XCTAssertEqual(
            IslandSystemWidgetID.clipboardVault.descriptor.supportedSizes,
            [.small1x1, .wide2x1, .tall1x2, .canvas2x2]
        )
        XCTAssertEqual(
            IslandSystemWidgetID.trayMini.descriptor.supportedSizes,
            [.small1x1, .wide2x1, .tall1x2, .canvas2x2]
        )
        XCTAssertEqual(
            IslandSystemWidgetID.wukongStage.descriptor.supportedSizes,
            [.small1x1, .wide2x1]
        )

        // Layout metrics stay deterministic across all 4 footprints.
        XCTAssertEqual(IslandSystemWidgetLayoutMetrics.clipboardItemLimit(for: .small1x1), 1)
        XCTAssertEqual(IslandSystemWidgetLayoutMetrics.clipboardItemLimit(for: .wide2x1), 2)
        XCTAssertEqual(IslandSystemWidgetLayoutMetrics.clipboardItemLimit(for: .tall1x2), 5)
        XCTAssertEqual(IslandSystemWidgetLayoutMetrics.clipboardItemLimit(for: .canvas2x2), 4)
        XCTAssertEqual(IslandSystemWidgetLayoutMetrics.trayItemLimit(for: .small1x1), 1)
        XCTAssertEqual(IslandSystemWidgetLayoutMetrics.trayItemLimit(for: .wide2x1), 2)
        XCTAssertEqual(IslandSystemWidgetLayoutMetrics.trayItemLimit(for: .tall1x2), 4)
        XCTAssertEqual(IslandSystemWidgetLayoutMetrics.trayItemLimit(for: .canvas2x2), 4)
        XCTAssertEqual(IslandSystemWidgetLayoutMetrics.capturePadColumns(for: .tall1x2), 1)
        XCTAssertEqual(IslandSystemWidgetLayoutMetrics.capturePadColumns(for: .canvas2x2), 2)
        let fanBox = IslandSystemWidgetLayoutMetrics.fanBoundingSize(cardWidth: 40, cardHeight: 20)
        XCTAssertGreaterThan(fanBox.width, 40)
        XCTAssertLessThanOrEqual(fanBox.width, 64, "Tray fan bounding box must stay strictly inside its 70pt wide split pillar")
        XCTAssertGreaterThan(fanBox.height, 20)

        // Render every system widget in every supported size (live + preview + Mist Shield)
        // and verify intrinsic fittingSize never overflows the Bento tile bounds.
        let optics = IslandAccentOptics.resolve(for: .obsidianGold)
        for systemWidget in IslandSystemWidgetID.allCases {
            for size in systemWidget.descriptor.supportedSizes {
                for mode in [IslandWidgetRenderMode.live, .preview] {
                    let frameSize = CGSize(
                        width: CGFloat(size.columnSpan) * CGFloat(IslandBentoGridSolver.unitCellWidth)
                            + CGFloat(max(0, size.columnSpan - 1)) * CGFloat(IslandBentoGridSolver.columnSpacing),
                        height: CGFloat(size.rowSpan) * CGFloat(IslandBentoGridSolver.unitCellHeight)
                            + CGFloat(max(0, size.rowSpan - 1)) * CGFloat(IslandBentoGridSolver.rowSpacing)
                    )
                    let innerSize = CGSize(width: frameSize.width - 24, height: frameSize.height - 20)
                    let unconstrainedInnerView = IslandWidgetContentBody(
                        host: host,
                        widgetID: systemWidget.rawValue,
                        size: size,
                        mode: mode,
                        optics: optics,
                        reduceMotion: true
                    )
                    .frame(width: innerSize.width, alignment: .topLeading)
                    .environment(\.jadeSurfacePalette, .obsidianGold)

                    let innerHosting = NSHostingView(rootView: unconstrainedInnerView)
                    innerHosting.sizingOptions = [.intrinsicContentSize]
                    innerHosting.frame = CGRect(origin: .zero, size: innerSize)
                    innerHosting.layoutSubtreeIfNeeded()
                    XCTAssertLessThanOrEqual(
                        innerHosting.fittingSize.width,
                        innerSize.width + 0.5,
                        "\(systemWidget.rawValue) (\(size.rawValue), \(mode)) minimum width must not overflow inner card width"
                    )
                    XCTAssertLessThanOrEqual(
                        innerHosting.fittingSize.height,
                        innerSize.height + 0.5,
                        "\(systemWidget.rawValue) (\(size.rawValue), \(mode)) minimum height must not overflow inner card height"
                    )

                    let cardView = IslandWidgetContentBody(
                        host: host,
                        widgetID: systemWidget.rawValue,
                        size: size,
                        mode: mode,
                        optics: optics,
                        reduceMotion: true
                    )
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(width: frameSize.width, height: frameSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .jadeSurface(.inset, radius: 15, allowsCompactFiligree: true)
                    .environment(\.jadeSurfacePalette, .obsidianGold)

                    let hosting = NSHostingView(rootView: cardView)
                    hosting.frame = CGRect(origin: .zero, size: frameSize)
                    hosting.layoutSubtreeIfNeeded()
                    XCTAssertEqual(hosting.bounds.width, frameSize.width, accuracy: 0.5)
                    XCTAssertEqual(hosting.bounds.height, frameSize.height, accuracy: 0.5)
                }
            }
        }

        // Verify QuickNote (`JadeObsidianNoteDeckView`) fits cleanly inside every Bento footprint with dense items.
        let denseNotes: [JadeNoteDeckItem] = (1...6).map { idx in
            JadeNoteDeckItem(
                id: "note.\(idx)",
                text: "Release milestone checklist item \(idx)",
                tags: ["v1"],
                isDone: idx == 6,
                isPinned: idx == 1,
                relativeTime: "2m"
            )
        }
        let noteSizePairs: [(IslandWidgetSize, JadeNoteDeckLayout)] = [
            (.small1x1, .compact1x1),
            (.wide2x1, .wide2x1),
            (.tall1x2, .tall1x2),
            (.canvas2x2, .canvas2x2)
        ]
        for (size, deckLayout) in noteSizePairs {
            let frameSize = CGSize(
                width: CGFloat(size.columnSpan) * CGFloat(IslandBentoGridSolver.unitCellWidth)
                    + CGFloat(max(0, size.columnSpan - 1)) * CGFloat(IslandBentoGridSolver.columnSpacing),
                height: CGFloat(size.rowSpan) * CGFloat(IslandBentoGridSolver.unitCellHeight)
                    + CGFloat(max(0, size.rowSpan - 1)) * CGFloat(IslandBentoGridSolver.rowSpacing)
            )
            let innerSize = CGSize(width: frameSize.width - 24, height: frameSize.height - 20)
            let noteModel = JadeNoteDeckModel(
                layout: deckLayout,
                status: .active,
                title: "Quick Note",
                draft: "",
                placeholder: "quicknote.placeholder",
                items: denseNotes,
                totalCount: denseNotes.count,
                activeCount: 5,
                doneCount: 1,
                isPreviewMode: false
            )
            let noteView = JadeObsidianNoteDeckView(
                pluginID: "builtin.quicknote",
                surfaceID: "builtin.quicknote.focus",
                model: noteModel,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .frame(width: innerSize.width, alignment: .topLeading)
            .environment(\.jadeSurfacePalette, .obsidianGold)

            let noteHosting = NSHostingView(rootView: noteView)
            noteHosting.sizingOptions = [.intrinsicContentSize]
            noteHosting.frame = CGRect(origin: .zero, size: innerSize)
            noteHosting.layoutSubtreeIfNeeded()
            XCTAssertLessThanOrEqual(
                noteHosting.fittingSize.width,
                innerSize.width + 0.5,
                "QuickNote (\(size.rawValue)) minimum width must not overflow inner card width"
            )
            XCTAssertLessThanOrEqual(
                noteHosting.fittingSize.height,
                innerSize.height + 0.5,
                "QuickNote (\(size.rawValue)) minimum height must not overflow inner card height"
            )
        }

        host.setMistEnabled(true)
        let mistHosting = NSHostingView(
            rootView: IslandWidgetContentBody(
                host: host,
                widgetID: IslandSystemWidgetID.clipboardVault.rawValue,
                size: .canvas2x2,
                mode: .live,
                optics: optics,
                reduceMotion: true
            )
            .frame(width: 306, height: 210)
            .jadeSurface(.inset, radius: 15, allowsCompactFiligree: true)
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        mistHosting.frame = CGRect(x: 0, y: 0, width: 306, height: 210)
        mistHosting.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(mistHosting.fittingSize.width, 0)

        // Resetting Bento layout restores the 4-slot default layout (2×2 Media, 1×2 Calendar, 1×1 Wukong, 1×1 QuickNote).
        host.mountBentoWidget(IslandSystemWidgetID.clipboardVault.rawValue, size: .wide2x1)
        host.resetBentoToDefaultBlackGold()
        let resetSlots = host.effectiveBentoSlots
        XCTAssertEqual(resetSlots.count, 4)
        XCTAssertEqual(resetSlots.map(\.activeWidgetID), [
            "builtin.media.nowPlaying",
            "builtin.calendar.agenda",
            IslandSystemWidgetID.wukongStage.rawValue,
            "builtin.quicknote.scratchpad"
        ])
        XCTAssertEqual(resetSlots.map(\.size), [.canvas2x2, .tall1x2, .small1x1, .small1x1])

        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testExternalDropdownOrMouseDownSuppressesDormantHoverWakeAndGoldenWeft() {
        _ = NSApplication.shared
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 }, onOpenHub: {}, onOpenSettings: {}, dragPasteboard: isolatedDragBoard
        )
        host.islandPreferences.hoverAction = .revealWeft
        host.install(liveMonitoring: false)

        var weftRevealRequests = 0
        host.onWeftRevealRequested = { _, _ in
            weftRevealRequests += 1
        }

        // 1. Active overlay or held mouse button must suppress `.hoverWakeExpired`.
        let insideHoverPoint = CGPoint(
            x: host.layout.islandScreenRect.midX,
            y: host.layout.islandScreenRect.midY
        )
        let outsideHoverPoint = CGPoint(
            x: host.layout.islandScreenRect.midX,
            y: host.layout.islandScreenRect.minY - 240
        )
        XCTAssertTrue(
            host.shouldSuppressHoverWakeForActiveInteraction(
                hasActiveOverlay: true,
                pressedMouseButtons: 0,
                pointerLocation: insideHoverPoint
            )
        )
        XCTAssertTrue(
            host.shouldSuppressHoverWakeForActiveInteraction(
                hasActiveOverlay: false,
                pressedMouseButtons: 1,
                pointerLocation: insideHoverPoint
            )
        )
        XCTAssertTrue(
            host.shouldSuppressHoverWakeForActiveInteraction(
                hasActiveOverlay: false,
                pressedMouseButtons: 0,
                pointerLocation: outsideHoverPoint
            )
        )
        XCTAssertFalse(
            host.shouldSuppressHoverWakeForActiveInteraction(
                hasActiveOverlay: false,
                pressedMouseButtons: 0,
                pointerLocation: insideHoverPoint
            )
        )

        // 2. Cancelling pending hover wake for an external overlay window clears dormant pointerInside
        //    and prevents a subsequent hover wake from opening Golden Weft.
        host.dispatch(.pointerEntered)
        XCTAssertTrue(host.context.pointerInside)
        XCTAssertNotNil(host.hoverWakeTimer)

        let externalWindow = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 200, height: 120),
            styleMask: [.borderless],
            backing: .buffered,
            defer: true
        )
        externalWindow.isReleasedWhenClosed = false

        host.cancelPendingHoverWake(forExternalOverlayHost: externalWindow)
        XCTAssertFalse(host.context.pointerInside)
        XCTAssertNil(host.hoverWakeTimer)
        XCTAssertEqual(host.context.state, .dormant)
        XCTAssertEqual(weftRevealRequests, 0)

        // 3. Passing nil (e.g. menu bar status item click) also cancels armed hover wake cleanly.
        host.dispatch(.pointerEntered)
        XCTAssertTrue(host.context.pointerInside)
        host.cancelPendingHoverWake()
        XCTAssertFalse(host.context.pointerInside)
        XCTAssertNil(host.hoverWakeTimer)

        // 4. Passing Island's own panel preserves hover wake so Island-internal popovers stay alive.
        host.dispatch(.pointerEntered)
        XCTAssertTrue(host.context.pointerInside)
        host.cancelPendingHoverWake(forExternalOverlayHost: host.panel)
        XCTAssertTrue(host.context.pointerInside)

        // 5. WeaveWeftHost recognizes only its own panel when checking overlay hosts.
        let weftHost = WeaveWeftHost()
        XCTAssertFalse(weftHost.isHostingWindow(externalWindow))
        weftHost.shutDown()

        externalWindow.orderOut(nil)
        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testSearchBarShowsOnlyInBuiltInCompartmentsAndCompactsPluginChrome() throws {
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        defer {
            host.shutDown()
            isolatedDragBoard.releaseGlobally()
        }

        let pluginWidgetID = "test.plugin.compartment.searchVisibility"
        host.updateRegisteredIslandWidgets([
            IslandWidgetDescriptor(
                id: pluginWidgetID,
                pluginID: "test.plugin.compartment",
                displayNameKey: "test.plugin.title",
                iconName: "calendar",
                placement: .dedicatedCompartment,
                preferredCompartmentWidth: 520,
                preferredCompartmentHeight: 240
            )
        ])
        var prefs = IslandPreferences.defaults
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(
                widgetID: pluginWidgetID,
                pluginID: "test.plugin.compartment",
                enabled: true,
                size: .wide2x1,
                showInHub: false,
                showAsCompartment: true
            )
        ]
        host.applyIslandPreferences(prefs)

        // 1. All three built-in compartments show the search bar and accept search focus.
        for compartment in IslandCompartment.allCases {
            host.selectCompartment(compartment)
            XCTAssertEqual(host.context.state, .expanded)
            XCTAssertNil(host.context.activePluginCompartmentID)
            XCTAssertTrue(host.showsSearchField, "Expected search bar in built-in compartment \(compartment)")
            let tokenBefore = host.focusToken
            XCTAssertTrue(host.focusSearch())
            XCTAssertGreaterThan(host.focusToken, tokenBefore)
        }

        // 2. Standalone plugin compartment hides the search bar, ignores focusSearch(), and drops search chrome height.
        host.selectPluginCompartment(pluginWidgetID)
        XCTAssertEqual(host.context.state, .expanded)
        XCTAssertEqual(host.context.activePluginCompartmentID, pluginWidgetID)
        XCTAssertFalse(host.showsSearchField, "Plugin compartment must hide the Island search bar")

        let tokenInPlugin = host.focusToken
        XCTAssertFalse(host.focusSearch())
        XCTAssertEqual(host.focusToken, tokenInPlugin)

        let pluginMetrics = host.expandedContentMetrics(for: host.context)
        XCTAssertEqual(pluginMetrics, .plugin(preferredWidth: 520, preferredHeight: 240))
        XCTAssertEqual(
            pluginMetrics.belowNeckHeight,
            IslandExpandedContentMetrics.chromeHeight(for: .notchFused, includesSearchField: false) + 240,
            accuracy: 0.01
        )
        XCTAssertEqual(
            IslandExpandedContentMetrics.chromeHeight(for: .notchFused, includesSearchField: true)
                - IslandExpandedContentMetrics.chromeHeight(for: .notchFused, includesSearchField: false),
            IslandExpandedContentMetrics.searchSpacingBefore + 35 + IslandExpandedContentMetrics.searchSpacingAfter,
            accuracy: 0.01
        )

        // Detached capsule mode still reserves the 36 pt detached header instead of the 10 pt notch divider.
        let nonNotchScreen = IslandScreenTop(
            displayID: 99,
            screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055),
            safeAreaTop: 0,
            auxLeft: nil,
            auxRight: nil,
            backingScale: 2.0
        )
        let detachedPluginLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: nonNotchScreen, expandedContent: pluginMetrics)
        )
        XCTAssertEqual(
            detachedPluginLayout.islandRect.height,
            IslandExpandedContentMetrics.chromeHeight(for: .detachedCapsule, includesSearchField: false) + 240,
            accuracy: 0.5
        )

        // 3. Returning to any built-in compartment restores the search bar cleanly.
        host.selectCompartment(.activity)
        XCTAssertTrue(host.showsSearchField)
    }

    private nonisolated static func verifyNonisolatedAnimatable(_ value: Any) -> Bool {
        value is any Animatable
    }

    func testIslandGoldRimWukongAndRuyiStaffAreNonisolatedAnimatableAndPanelHeightIsInvariant() throws {
        // 1. SE-0470 guard: every Island shell/rim/Wukong/Ruyi animatable bridge must satisfy `as? any Animatable`
        //    in a nonisolated context; `@MainActor Animatable` would silently disable 120 Hz interpolation and detach layers!
        let sampleShape = NotchIslandShape(midX: 350, width: 540, height: 180, earRadius: 10, bottomRadius: 22, isNotchFused: true)
        XCTAssertTrue(Self.verifyNonisolatedAnimatable(IslandMidXPinEffect(midX: 350)))
        XCTAssertTrue(
            Self.verifyNonisolatedAnimatable(
                IslandAnimatedRoundedClipShape(midX: 350, minY: 0, width: 540, height: 180, cornerRadius: 22, topExtend: 22)
            )
        )
        XCTAssertTrue(
            Self.verifyNonisolatedAnimatable(
                DormantGoldRimAnimatableView(
                    shape: sampleShape,
                    ambientActive: false,
                    ambientCycleDuration: 5.4,
                    pulseToken: 0,
                    reduceMotion: false,
                    flat: false,
                    increasedContrast: false,
                    rimPalette: .goldenWeft,
                    accentColor: .green,
                    accentHighlightColor: .mint
                )
            )
        )
        XCTAssertTrue(
            Self.verifyNonisolatedAnimatable(
                IslandGPUElevationShadowAnimatableView(
                    midX: 350,
                    minY: 0,
                    width: 540,
                    height: 180,
                    cornerRadius: 22,
                    isVisible: true
                )
            )
        )
        XCTAssertTrue(Self.verifyNonisolatedAnimatable(IslandNotchCollarAnimatableView(shape: sampleShape)))
        XCTAssertTrue(
            Self.verifyNonisolatedAnimatable(
                IslandGPUBodyGlazeAnimatableView(
                    midX: 350,
                    minY: 0,
                    width: 540,
                    height: 180,
                    cornerRadius: 22,
                    sheenOpacity: 1,
                    collarHoldHeight: 32,
                    minimumBlackHoldFraction: 0,
                    glazeTopColor: .black,
                    glazeMidColor: .black,
                    glazeBottomColor: .black,
                    sheenBottomColor: .clear,
                    sheenMidColor: .clear,
                    celadonBorderColor: nil,
                    fallbackRimColor: nil,
                    fallbackRimWidth: 1
                )
            )
        )
        XCTAssertTrue(
            Self.verifyNonisolatedAnimatable(
                IslandJadeBorderBeamLayerView(
                    shape: sampleShape,
                    isActive: true,
                    reduceMotion: false,
                    flat: false
                )
            )
        )
        XCTAssertTrue(Self.verifyNonisolatedAnimatable(IslandAnimatableVerticalPinEffect(fixedMidX: 350, y: 180)))
        XCTAssertTrue(Self.verifyNonisolatedAnimatable(IslandAnimatableRelativeCenterPinEffect(fixedMidX: 350, offsetXFromMid: -230, y: 16)))
        XCTAssertTrue(
            Self.verifyNonisolatedAnimatable(
                IslandAnimatableSomersaultCloudView(
                    midX: 350,
                    anchorY: 178,
                    span: 96,
                    brightColor: .yellow,
                    warmColor: .orange
                )
            )
        )
        XCTAssertTrue(
            Self.verifyNonisolatedAnimatable(
                RuyiUnifiedHorizontalStaffView(
                    midX: 350,
                    anchorY: 180,
                    span: 220,
                    shaftThickness: 3.8,
                    ferruleLength: 25,
                    ferruleRadius: 4.4,
                    opacity: 0.99,
                    morphProgress: 0,
                    fillProgress: 0,
                    maxCanvasWidth: 720,
                    tone: .amber
                )
            )
        )
        XCTAssertTrue(
            Self.verifyNonisolatedAnimatable(
                IslandAnimatableAudioWaveStringView(
                    midX: 350,
                    anchorY: 180,
                    span: 220,
                    ferruleLength: 20,
                    ferruleRadius: 3.8,
                    maxAmp: 3.8,
                    canvasHeight: 22,
                    maxCanvasWidth: 720,
                    isDormant: false,
                    reduceMotion: false,
                    phase: 0
                )
            )
        )
        XCTAssertTrue(
            Self.verifyNonisolatedAnimatable(
                IslandAnimatableRuyiVerticalSpineView(
                    midX: 350,
                    minY: 0,
                    width: 540,
                    height: 146,
                    form: .fulcrumRake,
                    mode: .notchFused,
                    safeAreaTop: 32,
                    hoveredDropZone: .desk,
                    canvasSize: CGSize(width: 720, height: 504),
                    warmGold: .yellow,
                    brightGold: .white,
                    cinnabarWarn: .red
                )
            )
        )

        // 2. Panel canvas height & width invariance across dormant <-> compact <-> expanded Hub <-> tall plugin compartment (敛星):
        //    prevents synchronous AppKit bottom-left `NSPanel.setFrame` origin jumps on Frame 0.
        let screen = notchedScreen()
        let dormantLayout = try XCTUnwrap(IslandLayoutEngine.layout(state: .dormant, on: screen))
        let compactLayout = try XCTUnwrap(IslandLayoutEngine.layout(state: .compact, on: screen))
        let hubLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .expanded,
                on: screen,
                expandedContent: .modularBento(solution: .empty, hasWidgetDrawer: false)
            )
        )
        let tallPluginLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .expanded,
                on: screen,
                expandedContent: .plugin(preferredWidth: 620, preferredHeight: 332)
            )
        )
        XCTAssertEqual(dormantLayout.panelFrame, compactLayout.panelFrame)
        XCTAssertEqual(dormantLayout.panelFrame, hubLayout.panelFrame)
        XCTAssertEqual(dormantLayout.panelFrame, tallPluginLayout.panelFrame)
        XCTAssertEqual(tallPluginLayout.islandRect.width, 620, accuracy: 0.5)
        XCTAssertEqual(
            tallPluginLayout.islandRect.height,
            screen.safeAreaTop + IslandExpandedContentMetrics.chromeHeight(for: .notchFused, includesSearchField: false) + 332,
            accuracy: 0.5
        )
    }

    @MainActor
    func testIslandCollapseZeroGhostingZeroOffscreenGoldRimBlurAndAllPluginCompartmentsAdaptive() throws {
        // 1. State machine: collapsing from expanded clears stale `pointerInside` in one step
        //    so Island retracts straight to resting dormant instead of a two-stage hover-wing hitch.
        var ctx = IslandContext()
        _ = IslandStateMachine.reduce(&ctx, event: .pointerEntered)
        _ = IslandStateMachine.reduce(&ctx, event: .compartmentSelected(.hub))
        XCTAssertEqual(ctx.state, .expanded)
        XCTAssertTrue(ctx.pointerInside)
        _ = IslandStateMachine.reduce(&ctx, event: .outsideClicked)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertFalse(ctx.pointerInside, "collapseToDormant must clear pointerInside for single-phase collapse")

        // 2. Host: collapsing open -> dormant with resident Wukong must NOT trigger a competing wing-vault arc.
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        defer {
            host.shutDown()
            isolatedDragBoard.releaseGlobally()
        }
        host.reduceMotion = false
        var prefs = IslandPreferences.defaults
        prefs.companionMode = .wukong
        prefs.hoverAction = .rimShimmerOnly
        host.applyIslandPreferences(prefs)
        host.debugDispatchForProof(.pointerEntered)
        host.selectCompartment(.hub)
        XCTAssertEqual(host.context.state, .expanded)
        let vaultTokenBeforeCollapse = host.motion.wukongWingVaultToken
        host.debugDispatchForProof(.outsideClicked)
        XCTAssertEqual(host.context.state, .dormant)
        XCTAssertFalse(host.context.pointerInside)
        XCTAssertEqual(host.motion.wukongWingVaultToken, vaultTokenBeforeCollapse, "Open -> dormant collapse must not fire wing-vault arc")
        XCTAssertEqual(host.motion.wukongWingVaultDirection, 0)

        // 3. DormantGoldRimNSView: pure-vector soft halo strokes with zero unpathed offscreen Gaussian blur.
        let rimView = DormantGoldRimNSView(frame: CGRect(x: 0, y: 0, width: 720, height: 420))
        XCTAssertFalse(rimView.hasUnpathedOffscreenShadow, "DormantGoldRimNSView must avoid unpathed CAShapeLayer shadowRadius blur at 120 Hz")

        // 4. All built-in + sample plugin compartments resolve comfortable adaptive width/height and resist `.compact` width squeeze.
        let screen = notchedScreen()
        let expectedPluginSizes: [(String, CGFloat, CGFloat)] = [
            ("MenuBar", 620, 332),
            ("QuickNote", 584, 268),
            ("MediaControl", 548, 196),
            ("Zhiwei", 648, 304),
            ("Calendar", 620, 264),
            ("Flow", 584, 268),
            ("Weather", 616, 368),
        ]
        for (name, expectedWidth, expectedHeight) in expectedPluginSizes {
            let compactPresetLayout = try XCTUnwrap(
                IslandLayoutEngine.layout(
                    state: .expanded,
                    on: screen,
                    expandedContent: .plugin(preferredWidth: expectedWidth, preferredHeight: expectedHeight),
                    sizePreset: .compact
                ),
                "Missing layout for \(name)"
            )
            XCTAssertGreaterThanOrEqual(
                compactPresetLayout.islandRect.width,
                expectedWidth - 0.5,
                "\(name) compartment width must not be squeezed below declared width under .compact preset"
            )
            let expectedBelowNeck = min(
                IslandLayoutEngine.maxElasticBelowNeckHeight(for: screen),
                IslandExpandedContentMetrics.chromeHeight(for: .notchFused, includesSearchField: false) + expectedHeight
            )
            XCTAssertEqual(
                compactPresetLayout.islandRect.height,
                screen.safeAreaTop + expectedBelowNeck,
                accuracy: 0.5,
                "\(name) compartment height must match declared adaptive height (screen-clamped)"
            )
        }
    }

    @MainActor
    func testPluginCompartmentBidirectionalAutoWidthAndIntrinsicHeightForCalendarAndMedia() throws {
        // 1. Content-driven ideal width adapts dynamically up AND down across live deck states.
        let idleMediaSnap = JadeDeclarativeViewSnapshot(
            title: "media.widget.title",
            nodes: [.mediaDeck(id: "m", model: JadeMediaDeckModel(
                layout: .compartment,
                status: .idle,
                title: "media.empty.idle",
                sourceName: "Apple Music"
            ))]
        )
        let playingMediaSnap = JadeDeclarativeViewSnapshot(
            title: "media.widget.title",
            nodes: [.mediaDeck(id: "m", model: JadeMediaDeckModel(
                layout: .compartment,
                status: .playing,
                title: "Celadon Rain",
                subtitle: "Studio Jade",
                sourceName: "Apple Music",
                artworkBase64: "AAAA",
                lyrics: [
                    JadeMediaDeckLyricEntry(time: 10, text: "檐外青烟落玉盘"),
                    JadeMediaDeckLyricEntry(time: 20, text: "清音入耳万籁安"),
                    JadeMediaDeckLyricEntry(time: 30, text: "琉璃光转金箍影")
                ],
                currentLyric: "清音入耳万籁安",
                showsLyricsMode: false
            ))]
        )
        let lyricsMediaSnap = JadeDeclarativeViewSnapshot(
            title: "media.widget.title",
            nodes: [.mediaDeck(id: "m", model: JadeMediaDeckModel(
                layout: .compartment,
                status: .playing,
                title: "Celadon Rain",
                subtitle: "Studio Jade",
                sourceName: "Apple Music",
                artworkBase64: "AAAA",
                lyrics: [
                    JadeMediaDeckLyricEntry(time: 10, text: "檐外青烟落玉盘"),
                    JadeMediaDeckLyricEntry(time: 20, text: "清音入耳万籁安"),
                    JadeMediaDeckLyricEntry(time: 30, text: "琉璃光转金箍影")
                ],
                previousLyric: "檐外青烟落玉盘",
                currentLyric: "清音入耳万籁安",
                nextLyric: "琉璃光转金箍影",
                showsLyricsMode: true
            ))]
        )

        let idleW = try XCTUnwrap(IslandStageHost.idealPluginCompartmentWidth(for: idleMediaSnap))
        let playingW = try XCTUnwrap(IslandStageHost.idealPluginCompartmentWidth(for: playingMediaSnap))
        let lyricsW = try XCTUnwrap(IslandStageHost.idealPluginCompartmentWidth(for: lyricsMediaSnap))
        XCTAssertLessThan(idleW, playingW, "Qingyin idle width should shrink below playing width")
        XCTAssertLessThan(playingW, lyricsW, "Qingyin lyrics mode should widen slightly for lyric legibility")

        // Detached screen accepts compact 468 pt directly; notched screen applies collar-safe floor (510 pt) instead of hardcoded 584 pt.
        let notched = notchedScreen()
        let detached = IslandScreenTop(
            displayID: 2,
            screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 40, width: 1920, height: 1015),
            safeAreaTop: 0,
            auxLeft: nil,
            auxRight: nil,
            backingScale: 2.0
        )
        let idleNotched = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: notched, expandedContent: .plugin(preferredWidth: idleW, preferredHeight: 150))
        )
        let idleDetached = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: detached, expandedContent: .plugin(preferredWidth: idleW, preferredHeight: 150))
        )
        XCTAssertEqual(idleDetached.islandRect.width, idleW, accuracy: 0.5)
        XCTAssertEqual(idleNotched.islandRect.width, 510, accuracy: 0.5)
        XCTAssertLessThan(idleNotched.islandRect.width, 584, "Notched compact plugin should no longer lock to 584 pt")

        // 2. Real NSHostingView intrinsic height measurement for 月令 (Calendar) & 清音 (Media):
        //    proves zero hardcoded 226 pt clip in Calendar and 3-tier automatic height adaptation in Media.
        func measureDeckHeight<V: View>(_ view: V, width: CGFloat) -> CGFloat {
            let hosting = NSHostingView(
                rootView: view
                    .frame(width: width)
                    .fixedSize(horizontal: false, vertical: true)
            )
            hosting.layoutSubtreeIfNeeded()
            return hosting.fittingSize.height
        }

        let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
        let fiveRowCells = (1...35).map { idx in
            JadeCalendarDeckDayCell(
                id: "2026-12-\(idx)",
                dayNumber: ((idx - 1) % 31) + 1,
                lunarShort: "初一",
                isCurrentMonth: idx <= 31,
                isToday: idx == 18,
                isSelected: idx == 18
            )
        }
        let sixRowCells = (1...42).map { idx in
            JadeCalendarDeckDayCell(
                id: "2026-11-\(idx)",
                dayNumber: ((idx - 1) % 30) + 1,
                lunarShort: "冬至",
                isCurrentMonth: idx <= 30,
                isToday: idx == 18,
                isSelected: idx == 18
            )
        }
        let spotlight = JadeCalendarDeckEvent(
            id: "ev-spot",
            title: "WeavePivot 架构同步与动效验收",
            calendarTitle: "Work",
            accentHex: "#D4AF37",
            timeLabel: "14:00",
            endTimeLabel: "15:00",
            countdownLabel: "12m 后",
            location: "会议室 A",
            meetingURL: "https://meet.example.com/weave",
            isOngoing: false
        )
        let extraEvents = [
            JadeCalendarDeckEvent(id: "ev-all", title: "版本冻结日", timeLabel: "全天", isAllDay: true),
            spotlight,
            JadeCalendarDeckEvent(id: "ev-1", title: "织岛插件自适应回归", timeLabel: "15:30", endTimeLabel: "16:15"),
            JadeCalendarDeckEvent(id: "ev-2", title: "清音歌词排版检查", timeLabel: "16:30", endTimeLabel: "17:00"),
            JadeCalendarDeckEvent(id: "ev-3", title: "晚间发布核对", timeLabel: "19:00", endTimeLabel: "19:30")
        ]

        let emptyCalendarModel = JadeCalendarDeckModel(
            layout: .compartment,
            status: .authorized,
            monthTitle: "2026年12月",
            lunarSubtitle: "丙午年冬月初九",
            selectedDayTitle: "12月18日 周五",
            selectedDayLunar: "冬月初九",
            weekOfYearLabel: "第51周",
            weekdaySymbols: weekdays,
            dayCells: fiveRowCells,
            events: [],
            spotlightEvent: nil,
            isViewingToday: true
        )
        let busyCalendarModel = JadeCalendarDeckModel(
            layout: .compartment,
            status: .authorized,
            monthTitle: "2026年11月",
            lunarSubtitle: "丙午年冬月初九",
            selectedDayTitle: "11月18日 周三",
            selectedDayLunar: "冬月初九",
            weekOfYearLabel: "第47周",
            weekdaySymbols: weekdays,
            dayCells: sixRowCells,
            events: extraEvents,
            spotlightEvent: spotlight,
            isViewingToday: true
        )

        let emptyCalHeight = measureDeckHeight(
            JadeObsidianCalendarDeckView(
                pluginID: "builtin.calendar",
                surfaceID: "builtin.calendar.agenda",
                model: emptyCalendarModel,
                crownColor: .orange,
                resolveText: { $0 },
                onAction: { _ in }
            ),
            width: 568 - 52
        )
        let busyCalHeight = measureDeckHeight(
            JadeObsidianCalendarDeckView(
                pluginID: "builtin.calendar",
                surfaceID: "builtin.calendar.agenda",
                model: busyCalendarModel,
                crownColor: .orange,
                resolveText: { $0 },
                onAction: { _ in }
            ),
            width: 620 - 52
        )
        XCTAssertGreaterThan(
            busyCalHeight,
            230,
            "Busy Calendar compartment must grow past legacy hardcoded 226 pt cap instead of clipping spotlight + timeline (got \(busyCalHeight))"
        )
        XCTAssertGreaterThan(
            busyCalHeight,
            emptyCalHeight + 12,
            "Busy Calendar compartment (\(busyCalHeight)) must auto-expand taller than empty 5-row Calendar (\(emptyCalHeight))"
        )

        let idleMediaModel = JadeMediaDeckModel(
            layout: .compartment,
            status: .idle,
            title: "静待清音",
            sourceName: "Apple Music"
        )
        let playingMediaModel = JadeMediaDeckModel(
            layout: .compartment,
            status: .playing,
            title: "青玉案·元夕",
            subtitle: "原初织界",
            sourceName: "Apple Music",
            duration: 214,
            position: 78,
            lyrics: [JadeMediaDeckLyricEntry(time: 76, text: "清音入耳万籁安")],
            currentLyric: "清音入耳万籁安",
            showsLyricsMode: false
        )
        let lyricsMediaModel = JadeMediaDeckModel(
            layout: .compartment,
            status: .playing,
            title: "青玉案·元夕",
            subtitle: "原初织界",
            sourceName: "Apple Music",
            duration: 214,
            position: 78,
            lyrics: [
                JadeMediaDeckLyricEntry(time: 64, text: "檐外青烟落玉盘"),
                JadeMediaDeckLyricEntry(time: 76, text: "清音入耳万籁安"),
                JadeMediaDeckLyricEntry(time: 88, text: "琉璃光转金箍影")
            ],
            previousLyric: "檐外青烟落玉盘",
            currentLyric: "清音入耳万籁安",
            nextLyric: "琉璃光转金箍影",
            showsLyricsMode: true
        )

        let idleMediaHeight = measureDeckHeight(
            JadeObsidianMediaDeckView(
                pluginID: "builtin.media",
                surfaceID: "builtin.media.nowPlaying",
                model: idleMediaModel,
                crownColor: .orange,
                resolveText: { $0 },
                onAction: { _ in }
            ),
            width: 510 - 52
        )
        let playingMediaHeight = measureDeckHeight(
            JadeObsidianMediaDeckView(
                pluginID: "builtin.media",
                surfaceID: "builtin.media.nowPlaying",
                model: playingMediaModel,
                crownColor: .orange,
                resolveText: { $0 },
                onAction: { _ in }
            ),
            width: 548 - 52
        )
        let lyricsMediaHeight = measureDeckHeight(
            JadeObsidianMediaDeckView(
                pluginID: "builtin.media",
                surfaceID: "builtin.media.nowPlaying",
                model: lyricsMediaModel,
                crownColor: .orange,
                resolveText: { $0 },
                onAction: { _ in }
            ),
            width: 568 - 52
        )
        XCTAssertLessThan(
            idleMediaHeight,
            playingMediaHeight,
            "Qingyin idle (\(idleMediaHeight)) must be more compact than playing (\(playingMediaHeight))"
        )
        XCTAssertLessThan(
            playingMediaHeight,
            lyricsMediaHeight,
            "Qingyin playing (\(playingMediaHeight)) must auto-expand when lyrics open (\(lyricsMediaHeight))"
        )

        // 3. Generic/external declarative plugin width probe supports bidirectional grow AND shrink.
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        defer {
            host.shutDown()
            isolatedDragBoard.releaseGlobally()
        }
        let externalWidgetID = "ext.adaptive.test"
        host.updateRegisteredIslandWidgets([
            IslandWidgetDescriptor(
                id: externalWidgetID,
                pluginID: "ext.adaptive",
                displayNameKey: "External",
                iconName: "plugins",
                placement: .dedicatedCompartment,
                preferredCompartmentWidth: 500,
                preferredCompartmentHeight: 200
            )
        ])
        var prefs = IslandPreferences.defaults
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(
                widgetID: externalWidgetID,
                pluginID: "ext.adaptive",
                enabled: true,
                size: .wide2x1,
                showInHub: false,
                showAsCompartment: true
            )
        ]
        host.applyIslandPreferences(prefs)
        host.selectPluginCompartment(externalWidgetID)

        host.updatePluginCompartmentIdealWidth(640, widgetID: externalWidgetID)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(host.measuredPluginCompartmentWidths[externalWidgetID], 640)

        host.updatePluginCompartmentIdealWidth(472, widgetID: externalWidgetID)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(
            host.measuredPluginCompartmentWidths[externalWidgetID],
            472,
            "External plugin width probe must support shrinking back down when content narrows"
        )
    }
}
