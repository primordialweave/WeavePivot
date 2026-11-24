import CoreGraphics
import XCTest
@testable import MagnetDomain

final class DragApproachTests: XCTestCase {
    private let zone = MagnetZone(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982))
    private var time: TimeInterval = 0

    private func sample(_ down: Bool, y: CGFloat, count: Int, x: CGFloat = 400) -> DragSample {
        time += 0.016
        return DragSample(time: time, primaryButtonDown: down, pointer: CGPoint(x: x, y: y), changeCount: count)
    }

    private func run(_ detector: inout DragApproachDetector, _ s: DragSample, files: Bool = true,
                     asked: inout Int) -> [DragMagnetEvent] {
        detector.process(s, zone: zone) { asked += 1; return files }
    }

    func testFileDragApproachesAtSixtyPoints() {
        var d = DragApproachDetector(), asked = 0
        XCTAssertEqual(run(&d, sample(false, y: 500, count: 7), asked: &asked), [])
        XCTAssertEqual(run(&d, sample(true, y: 500, count: 7), asked: &asked), [])
        XCTAssertEqual(d.phase, .pressed)
        XCTAssertEqual(run(&d, sample(true, y: 600, count: 8), asked: &asked), [])
        XCTAssertEqual(d.phase, .draggingFiles)
        XCTAssertEqual(run(&d, sample(true, y: 982 - 61, count: 8), asked: &asked), [])
        XCTAssertEqual(run(&d, sample(true, y: 982 - 60, count: 8), asked: &asked), [.approached])
        XCTAssertEqual(asked, 1, "the pasteboard is inspected once per change")
    }

    func testHysteresisThenRetreat() {
        var d = DragApproachDetector(), asked = 0
        _ = run(&d, sample(false, y: 500, count: 1), asked: &asked)
        _ = run(&d, sample(true, y: 500, count: 2), asked: &asked)
        XCTAssertEqual(run(&d, sample(true, y: 982 - 30, count: 2), asked: &asked), [.approached])
        XCTAssertEqual(run(&d, sample(true, y: 982 - 80, count: 2), asked: &asked), [], "inside the leave band")
        XCTAssertEqual(run(&d, sample(true, y: 982 - 85, count: 2), asked: &asked), [.retreated])
        XCTAssertEqual(run(&d, sample(true, y: 982 - 70, count: 2), asked: &asked), [], "must come back to 60")
    }

    func testButtonUpEndsAndCollapses() {
        var d = DragApproachDetector(), asked = 0
        _ = run(&d, sample(false, y: 500, count: 1), asked: &asked)
        _ = run(&d, sample(true, y: 982 - 10, count: 2), asked: &asked)
        XCTAssertTrue(d.isNear)
        XCTAssertEqual(run(&d, sample(false, y: 982 - 10, count: 2), asked: &asked), [.retreated, .ended(.files)])
        XCTAssertEqual(d.phase, .idle)
        XCTAssertFalse(d.isNear)
    }

    func testStaleDragPasteboardNeverFires() {
        var d = DragApproachDetector(), asked = 0
        // A file drag happened earlier; its contents are still on the drag pasteboard.
        _ = run(&d, sample(false, y: 500, count: 9), asked: &asked)
        // Now the user drags a window by its title bar along the top edge.
        XCTAssertEqual(run(&d, sample(true, y: 982 - 20, count: 9), asked: &asked), [])
        XCTAssertEqual(run(&d, sample(true, y: 982 - 5, count: 9), asked: &asked), [])
        XCTAssertEqual(d.phase, .pressed)
        XCTAssertEqual(run(&d, sample(false, y: 982 - 5, count: 9), asked: &asked), [])
        XCTAssertEqual(asked, 0, "an unchanged pasteboard is never inspected")
    }

    func testNonFileDragIsIgnored() {
        var d = DragApproachDetector(), asked = 0
        _ = run(&d, sample(false, y: 500, count: 1), asked: &asked)
        XCTAssertEqual(run(&d, sample(true, y: 982 - 10, count: 2), files: false, asked: &asked), [])
        XCTAssertEqual(d.phase, .draggingOther)
        XCTAssertEqual(run(&d, sample(false, y: 982 - 10, count: 2), files: false, asked: &asked), [.ended(.other)])
    }

    func testDragStartedBetweenTwoPollsIsStillSeen() {
        var d = DragApproachDetector(), asked = 0
        _ = run(&d, sample(false, y: 500, count: 4), asked: &asked)
        // Button went down and the source wrote the pasteboard before the next poll.
        XCTAssertEqual(run(&d, sample(true, y: 982 - 40, count: 5), asked: &asked), [.approached])
    }

    func testFirstSampleWithButtonAlreadyDownNeverFires() {
        var d = DragApproachDetector(), asked = 0
        XCTAssertEqual(run(&d, sample(true, y: 982 - 10, count: 5), asked: &asked), [])
        XCTAssertEqual(d.phase, .pressed)
        XCTAssertEqual(asked, 0)
    }

    func testPasteboardReplacedMidPressIsReclassified() {
        var d = DragApproachDetector(), asked = 0
        _ = run(&d, sample(false, y: 500, count: 1), asked: &asked)
        XCTAssertEqual(run(&d, sample(true, y: 982 - 10, count: 2), asked: &asked), [.approached])
        XCTAssertEqual(run(&d, sample(true, y: 982 - 10, count: 3), files: false, asked: &asked), [.retreated])
        XCTAssertEqual(d.phase, .draggingOther)
        XCTAssertEqual(asked, 2)
    }

    func testOtherDisplayAndHorizontalLimit() {
        var d = DragApproachDetector(), asked = 0
        _ = run(&d, sample(false, y: 500, count: 1), asked: &asked)
        XCTAssertEqual(run(&d, sample(true, y: 982 - 10, count: 2, x: 1600), asked: &asked), [], "pointer is on another display")
        let narrow = MagnetZone(screenFrame: zone.screenFrame, horizontalRange: 526...986)
        XCTAssertFalse(narrow.contains(CGPoint(x: 400, y: 972), alreadyInside: false))
        XCTAssertTrue(narrow.contains(CGPoint(x: 756, y: 972), alreadyInside: false))
    }

    func testZoneRejectsBadGeometry() {
        let broken = MagnetZone(screenFrame: CGRect(x: 0, y: 0, width: -10, height: 982))
        XCTAssertFalse(broken.contains(CGPoint(x: -5, y: 980), alreadyInside: false))
        XCTAssertFalse(zone.contains(CGPoint(x: CGFloat.nan, y: 980), alreadyInside: false))
        XCTAssertFalse(zone.contains(CGPoint(x: 400, y: 990), alreadyInside: false), "above the display")
        XCTAssertTrue(zone.contains(CGPoint(x: 400, y: 982), alreadyInside: false), "exactly on the top edge")
        XCTAssertEqual(MagnetZone(screenFrame: zone.screenFrame, enterDistance: 60, leaveDistance: 10).leaveDistance, 60)
    }

    func testSessionEndedWhileButtonDownStaysQuietUntilRelease() {
        var d = DragApproachDetector(), asked = 0
        _ = run(&d, sample(false, y: 500, count: 1), asked: &asked)
        XCTAssertEqual(run(&d, sample(true, y: 982 - 10, count: 2), asked: &asked), [.approached])
        XCTAssertEqual(d.sessionEnded(), [.retreated, .ended(.files)])
        XCTAssertEqual(d.phase, .spent)
        XCTAssertFalse(d.isNear)
        // Still holding the button after a cancel: nothing reopens, even if the pasteboard changes.
        XCTAssertEqual(run(&d, sample(true, y: 982 - 10, count: 2), asked: &asked), [])
        XCTAssertEqual(run(&d, sample(true, y: 982 - 10, count: 3), asked: &asked), [])
        XCTAssertEqual(run(&d, sample(false, y: 982 - 10, count: 3), asked: &asked), [])
        XCTAssertEqual(d.phase, .idle)
        XCTAssertEqual(asked, 1)
        // The next drag works as usual.
        XCTAssertEqual(run(&d, sample(true, y: 982 - 10, count: 4), asked: &asked), [.approached])
    }

    func testSessionEndedAwayFromTheTopAndForOtherKinds() {
        var d = DragApproachDetector(), asked = 0
        _ = run(&d, sample(false, y: 500, count: 1), asked: &asked)
        _ = run(&d, sample(true, y: 500, count: 2), asked: &asked)
        XCTAssertEqual(d.sessionEnded(), [.ended(.files)])
        _ = run(&d, sample(false, y: 500, count: 2), asked: &asked)
        _ = run(&d, sample(true, y: 500, count: 3), files: false, asked: &asked)
        XCTAssertEqual(d.sessionEnded(), [.ended(.other)])
        XCTAssertEqual(d.phase, .spent)
    }

    func testSessionEndedWithoutADragDoesNothing() {
        var d = DragApproachDetector(), asked = 0
        XCTAssertEqual(d.sessionEnded(), [])
        _ = run(&d, sample(false, y: 500, count: 1), asked: &asked)
        _ = run(&d, sample(true, y: 500, count: 1), asked: &asked)
        XCTAssertEqual(d.sessionEnded(), [])
        XCTAssertEqual(d.phase, .pressed)
    }

    func testSamplingIntervals() {
        XCTAssertEqual(MagnetSampling.interval(primaryButtonDown: false), 0.125, accuracy: 1e-9)
        XCTAssertEqual(MagnetSampling.interval(primaryButtonDown: true), 1.0 / 60, accuracy: 1e-9)
    }
}

final class ActivationGuardTests: XCTestCase {
    func testActivationDuringDragIsHandedBackWhenTheDragEnds() {
        var g = ActivationGuard()
        g.dragApproached(frontmost: 4242, selfPID: 100)
        XCTAssertNil(g.becameActive(at: 10, dragInProgress: true), "never while the drop may still arrive")
        XCTAssertEqual(g.dragFinished(at: 10.2, touchedTarget: true), 4242)
        XCTAssertNil(g.becameActive(at: 10.3, dragInProgress: false), "once per drag")
        XCTAssertNil(g.dragFinished(at: 10.4, touchedTarget: true))
    }

    func testActivationShortlyAfterTheDropIsHandedBack() {
        var g = ActivationGuard()
        g.dragApproached(frontmost: 4242, selfPID: 100)
        XCTAssertNil(g.dragFinished(at: 20, touchedTarget: true))
        XCTAssertEqual(g.becameActive(at: 20 + ActivationGuard.window, dragInProgress: false), 4242)
        XCTAssertNil(g.becameActive(at: 20.1, dragInProgress: false))
    }

    func testLateOrUnrelatedActivationIsLeftAlone() {
        var g = ActivationGuard()
        XCTAssertNil(g.becameActive(at: 1, dragInProgress: false), "no drag at all")
        g.dragApproached(frontmost: 4242, selfPID: 100)
        XCTAssertNil(g.dragFinished(at: 30, touchedTarget: true))
        XCTAssertNil(g.becameActive(at: 30 + ActivationGuard.window + 0.01, dragInProgress: false), "too late to be the drop")
        g.dragApproached(frontmost: 4242, selfPID: 100)
        XCTAssertNil(g.dragFinished(at: 40, touchedTarget: false))
        XCTAssertNil(g.becameActive(at: 40.1, dragInProgress: false), "the drag never touched the target")
    }

    func testNothingToUndoWhenThisAppWasAlreadyInFront() {
        var g = ActivationGuard()
        g.dragApproached(frontmost: 100, selfPID: 100)
        XCTAssertNil(g.becameActive(at: 1, dragInProgress: true))
        XCTAssertNil(g.dragFinished(at: 2, touchedTarget: true))
        g.dragApproached(frontmost: nil, selfPID: 100)
        XCTAssertNil(g.dragFinished(at: 3, touchedTarget: true))
        XCTAssertNil(g.becameActive(at: 3.1, dragInProgress: false))
    }

    func testAtOnceHandsBackDuringTheDragAndAgainWhenItEnds() {
        var g = ActivationGuard()
        g.dragApproached(frontmost: 4242, selfPID: 100)
        XCTAssertEqual(g.becameActive(at: 10, dragInProgress: true, atOnce: true), 4242)
        XCTAssertEqual(g.dragFinished(at: 11, touchedTarget: true), 4242, "the end of the drag covers a hand-back that did not hold")
        XCTAssertNil(g.becameActive(at: 11.1, dragInProgress: false, atOnce: true), "once the drag is settled")
    }

    func testAtOnceStopsAskingAfterThreeTimesPerDrag() {
        var g = ActivationGuard()
        g.dragApproached(frontmost: 4242, selfPID: 100)
        for _ in 0..<ActivationGuard.maxHandBacksDuringDrag {
            XCTAssertEqual(g.becameActive(at: 10, dragInProgress: true, atOnce: true), 4242)
        }
        XCTAssertNil(g.becameActive(at: 10, dragInProgress: true, atOnce: true), "no tug of war with the system")
        XCTAssertEqual(g.dragFinished(at: 11, touchedTarget: true), 4242)
        g.dragApproached(frontmost: 4242, selfPID: 100)
        XCTAssertEqual(g.becameActive(at: 20, dragInProgress: true, atOnce: true), 4242, "the count is per drag")
    }

    func testAtOnceLeavesUnrelatedActivationsAlone() {
        var g = ActivationGuard()
        XCTAssertNil(g.becameActive(at: 1, dragInProgress: true, atOnce: true), "no drag came near")
        g.dragApproached(frontmost: 100, selfPID: 100)
        XCTAssertNil(g.becameActive(at: 2, dragInProgress: true, atOnce: true), "this app was already in front")
        XCTAssertEqual(Set(ActivationRemedy.allCases.map(\.rawValue)), ["A", "B", "C"])
    }

    func testANewApproachForgetsTheOldDrag() {
        var g = ActivationGuard()
        g.dragApproached(frontmost: 4242, selfPID: 100)
        XCTAssertNil(g.becameActive(at: 1, dragInProgress: true))
        g.dragApproached(frontmost: 5151, selfPID: 100)
        XCTAssertNil(g.dragFinished(at: 2, touchedTarget: true), "the earlier activation belonged to the earlier drag")
        XCTAssertEqual(g.becameActive(at: 2.5, dragInProgress: false), 5151)
    }
}
