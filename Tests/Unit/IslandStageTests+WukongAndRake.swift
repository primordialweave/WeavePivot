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
            contentFingerprint: "wukong-weft-alpha"
        )
        let a1 = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Beta"),
            plainText: "Beta",
            contentFingerprint: "wukong-weft-beta"
        )
        let a2 = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Gamma"),
            plainText: "Gamma",
            contentFingerprint: "wukong-weft-gamma"
        )
        weft.updateAssets([a0, a1, a2])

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
}
