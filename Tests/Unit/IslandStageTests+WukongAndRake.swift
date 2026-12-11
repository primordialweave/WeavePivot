import AppKit
import CoreGraphics
import Foundation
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

        // Toggle inline customization drawer -> elastic height expands & Wukong becomes `.curious`.
        host.setBentoEditing(true)
        XCTAssertTrue(host.isBentoEditing)
        XCTAssertEqual(host.currentWukongVisorExpression, .curious)
        XCTAssertGreaterThan(host.expandedContentMetrics(for: host.context).belowNeckHeight, basePreferredHeight + 50)
        XCTAssertGreaterThanOrEqual(host.layout.islandRect.height, baseExpandedHeight)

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

        // On hover (and while Golden Weft is unfurled), dual wings expand (`+164 pt`), `externalCompanionRect` clears
        // as Wukong vaults inside `leftWingRect`, and when `isWeftVisible == true` `belowNeckHeight == 0` avoids Weft Z-overlap.
        XCTAssertGreaterThanOrEqual(hoveredDormant.islandRect.width, residentDormant.islandRect.width + 160)
        XCTAssertNil(hoveredDormant.externalCompanionRect)
        let insideWingPill = try! XCTUnwrap(hoveredDormant.wukongCollarPillRect(showsWukong: true, hasDormantCollar: true))
        XCTAssertLessThan(insideWingPill.maxX, hoveredDormant.cameraExclusionRect!.minX - 10)
        XCTAssertGreaterThan(hoveredDormant.islandRect.height, notch.safeAreaTop + 4)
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
        XCTAssertGreaterThanOrEqual(host.layout.islandRect.width, 650)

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
}
