import XCTest
@testable import WeavePluginKit

@MainActor
final class WeftScrollPerformanceTests: XCTestCase {
    func testRetainedWindowCoversBothEndsOfEachScrollStep() {
        let count = 64
        let width: CGFloat = 1512
        let size = WeaveWeftSize.medium

        for pinnedCount in [0, 2, 12] {
            let layout = WeftTrackLayout(
                count: count, width: width, size: size, pinnedCount: pinnedCount, isFlat: false, isSearchActive: false
            )
            let margin = WeaveWeftLayout.cardWidth(size: size) + 140
            let maximum = WeaveWeftLayout.maxScrollOffset(count: count, width: width, size: size, pinnedCount: pinnedCount)
            let lastStep = Int(maximum / layout.spacing)

            for step in 0...lastStep {
                let retained = Set(layout.retainedIndices(in: step))
                XCTAssertLessThan(retained.count, 20)
                for progress: CGFloat in [0, 0.5, 0.999] {
                    let offset = min(maximum, (CGFloat(step) + progress) * layout.spacing)
                    for index in 0..<count {
                        let x = WeaveWeftLayout.itemX(
                            index: index, count: count, width: width, size: size,
                            scrollOffset: offset, pinnedCount: pinnedCount
                        )
                        let displacement = layout.movesWithScroll(index) ? offset : 0
                        XCTAssertEqual(layout.unscrolledCenterX(at: index) + displacement, x, accuracy: 0.001)
                        if (-margin...(width + margin)).contains(x) {
                            XCTAssertTrue(retained.contains(index), "Missing card \(index) at scroll offset \(offset)")
                        }
                    }
                }
            }
        }
    }

    func testScrollStepRemainsStableBetweenCardBoundaries() {
        let position = WeftScrollPosition()
        let spacing = WeaveWeftLayout.spacing(size: .medium)
        position.set(spacing / 3, spacing: spacing)
        XCTAssertEqual(position.windowStep, 0)
        XCTAssertEqual(position.offset, spacing / 3)

        position.set(spacing, spacing: spacing)
        XCTAssertEqual(position.windowStep, 1)
        position.set(spacing - 1, spacing: spacing)
        XCTAssertEqual(position.windowStep, 0)
        XCTAssertEqual(position.offset, spacing - 1)
    }

    func testWheelFramePreservesPerEventClampsAndBounceDuringReversal() {
        var frame = WeftWheelFrame(offset: 0)
        frame.move(to: 80, reduceMotion: false)
        frame.move(to: 160, reduceMotion: false)
        XCTAssertEqual(frame.angularImpulse, -144, accuracy: 0.001)
        XCTAssertEqual(frame.verticalImpulse, 28, accuracy: 0.001)

        frame.move(to: 80, reduceMotion: false)
        frame.move(to: 0, reduceMotion: false)
        XCTAssertEqual(frame.offset, 0)
        XCTAssertEqual(frame.angularImpulse, 0, accuracy: 0.001)
        XCTAssertEqual(frame.verticalImpulse, 56, accuracy: 0.001)

        frame.clearImpulse()
        frame.move(to: 24, reduceMotion: true)
        XCTAssertEqual(frame.offset, 24)
        XCTAssertEqual(frame.verticalImpulse, 0)
    }

    func testScrollKeepsPinnedCardsNearbyAndStopsSwayOnDepartedCards() {
        let layout = WeftTrackLayout(
            count: 500, width: 1512, size: .medium, pinnedCount: 2, isFlat: false, isSearchActive: false
        )
        let firstWindow = layout.nearbyIndices(at: 0)
        let secondWindow = layout.nearbyIndices(at: 100 * layout.spacing)
        XCTAssertEqual(Array(firstWindow.prefix(2)), [0, 1])
        XCTAssertEqual(Array(secondWindow.prefix(2)), [0, 1])
        XCTAssertLessThan(firstWindow.count, 14)
        XCTAssertLessThan(secondWindow.count, 14)
        XCTAssertEqual(Set(firstWindow).intersection(secondWindow), [0, 1])

        let physics = WeftPendulumPhysics()
        let ids = (0..<layout.count).map { _ in UUID() }
        guard let departingIndex = firstWindow.last, let arrivingIndex = secondWindow.last else {
            return XCTFail("Expected visible loose cards at both offsets")
        }
        let departing = physics.channel(for: ids[departingIndex])
        let arriving = physics.channel(for: ids[arrivingIndex])
        var frame = WeftWheelFrame(offset: 0)
        frame.move(to: 12, reduceMotion: false)
        physics.applyScrollImpulse(frame, cardIDs: firstWindow.map { ($0, ids[$0]) }, window: nil)
        physics.step(dt: 1.0 / 120.0)
        XCTAssertNotEqual(departing.angleDegrees, 0)
        XCTAssertEqual(arriving.angleDegrees, 0)

        physics.applyScrollImpulse(frame, cardIDs: secondWindow.map { ($0, ids[$0]) }, window: nil)
        physics.step(dt: 1.0 / 120.0)
        XCTAssertEqual(departing.angleDegrees, 0)
        XCTAssertNotEqual(arriving.angleDegrees, 0)
    }

    func testTakeDownLaunchesFreeFallCompletesAndCancelsOnUndo() {
        let host = WeaveWeftHost()
        let first = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Alpha"),
            plainText: "Alpha",
            contentFingerprint: "weft-freefall-a",
            byteCount: 5
        )
        let second = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Beta"),
            plainText: "Beta",
            contentFingerprint: "weft-freefall-b",
            byteCount: 4
        )
        let third = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Gamma"),
            plainText: "Gamma",
            contentFingerprint: "weft-freefall-c",
            byteCount: 5
        )
        host.updateAssets([first, second, third])

        host.takeDown(second)
        XCTAssertEqual(host.displayedItems.map(\.id), [first.id, third.id])
        XCTAssertEqual(host.fallingCards.map(\.id), [second.id])
        XCTAssertTrue(host.pendulumPhysics.hasActiveFreeFalls)

        // Step 10 frames and verify the detached card actually drops downward under gravity.
        let snapshot = host.fallingCards[0]
        let initialY = snapshot.channel.offsetY
        for _ in 0..<10 {
            host.pendulumPhysics.step(dt: 1.0 / 120.0)
        }
        if !host.reduceMotion {
            XCTAssertGreaterThan(snapshot.channel.offsetY, initialY + 10.0)
        }

        // Undo mid-fall immediately cancels the falling card and restores it cleanly to the cord.
        XCTAssertTrue(host.undoLastAction())
        XCTAssertTrue(host.fallingCards.isEmpty)
        XCTAssertFalse(host.pendulumPhysics.hasActiveFreeFalls)
        XCTAssertTrue(host.displayedItems.contains(where: { $0.id == second.id }))

        // Take down again and step to natural completion; physics must auto-clean and go idle.
        host.takeDown(second)
        XCTAssertEqual(host.fallingCards.count, 1)
        for _ in 0..<120 {
            host.pendulumPhysics.step(dt: 1.0 / 120.0)
        }
        XCTAssertTrue(host.fallingCards.isEmpty)
        XCTAssertFalse(host.pendulumPhysics.hasActiveFreeFalls)
    }
}
