import CoreGraphics
import XCTest
@testable import FusionDomain

final class FusionGeometryTests: XCTestCase {
    /// Values measured on the 14-inch built-in display (see POC-NOTCH report).
    static let notched = ScreenTop(
        displayID: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 86, width: 1512, height: 863), safeAreaTop: 32,
        auxiliaryTopLeft: CGRect(x: 0, y: 950, width: 663.5, height: 32),
        auxiliaryTopRight: CGRect(x: 848.5, y: 950, width: 663.5, height: 32))
    static let external = ScreenTop(
        displayID: 2, frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1055), safeAreaTop: 0,
        auxiliaryTopLeft: nil, auxiliaryTopRight: nil)

    func testCameraGapNeedsBothAuxiliaryAreas() {
        XCTAssertEqual(Self.notched.cameraGap, CGRect(x: 663.5, y: 950, width: 185, height: 32))
        XCTAssertNil(Self.external.cameraGap)
        let insetOnly = ScreenTop(displayID: 3, frame: Self.notched.frame, visibleFrame: Self.notched.visibleFrame,
                                  safeAreaTop: 32, auxiliaryTopLeft: nil, auxiliaryTopRight: nil)
        XCTAssertNil(insetOnly.cameraGap)
        XCTAssertEqual(FusionLayout.mode(for: insetOnly), .detachedCapsule)
    }

    func testRawNegativeAndNonFiniteSizesAreRejected() {
        let negative = ScreenTop(displayID: 4, frame: CGRect(x: 0, y: 0, width: -1512, height: 982),
                                 visibleFrame: Self.notched.visibleFrame, safeAreaTop: 32,
                                 auxiliaryTopLeft: nil, auxiliaryTopRight: nil)
        XCTAssertFalse(negative.isUsable)
        XCTAssertNil(FusionLayout.layout(.compact, on: negative))
        let nan = ScreenTop(displayID: 5, frame: CGRect(x: 0, y: 0, width: CGFloat.nan, height: 982),
                            visibleFrame: Self.notched.visibleFrame, safeAreaTop: 32,
                            auxiliaryTopLeft: nil, auxiliaryTopRight: nil)
        XCTAssertNil(FusionLayout.layout(.dormant, on: nan))
    }

    func testEveryFusedStateSharesOneCanvasAnchoredToTheScreenTop() throws {
        let frames = try IslandState.allCases.map { state -> CGRect in
            let layout = try XCTUnwrap(FusionLayout.layout(state, on: Self.notched))
            XCTAssertEqual(layout.mode, .notchFused)
            XCTAssertEqual(layout.canvasFrame.maxY, 982, "\(state)")
            XCTAssertEqual(layout.islandRect.minY, 0, "\(state)")
            XCTAssertEqual(layout.islandScreenRect.maxY, 982, "\(state)")
            XCTAssertEqual(layout.islandScreenRect.midX, 756, accuracy: 0.001, "\(state)")
            XCTAssertGreaterThanOrEqual(layout.islandRect.minX - layout.earRadius, FusionLayout.bleed)
            XCTAssertLessThanOrEqual(layout.islandRect.maxY + FusionLayout.bleed, layout.canvasFrame.height)
            return layout.canvasFrame
        }
        XCTAssertTrue(frames.allSatisfy { $0 == frames[0] })
        XCTAssertEqual(frames[0].minX, frames[0].minX.rounded())
        XCTAssertEqual(frames[0].width, frames[0].width.rounded())
    }

    func testFusedSizesFollowTheIslandSpec() throws {
        let expected: [IslandState: CGSize] = [
            .dormant: CGSize(width: 185, height: 32), .awake: CGSize(width: 241, height: 38),
            .compact: CGSize(width: 460, height: 70), .result: CGSize(width: 450, height: 44),
            .expanded: CGSize(width: 520, height: 252), .error: CGSize(width: 480, height: 156)]
        for (state, size) in expected {
            let layout = try XCTUnwrap(FusionLayout.layout(state, on: Self.notched))
            XCTAssertEqual(layout.islandRect.size, size, "\(state)")
            XCTAssertEqual(layout.neckHeight, 32)
            XCTAssertEqual(layout.cameraExclusion?.width, 185)
            XCTAssertEqual(layout.cameraExclusion?.midX ?? 0, layout.islandRect.midX, accuracy: 0.001)
        }
        XCTAssertEqual(try XCTUnwrap(FusionLayout.layout(.dormant, on: Self.notched)).earRadius, 0)
    }

    func testMenuBarOcclusionIsZeroAtRestAndMeasuredWhenOpen() throws {
        func sides(_ state: IslandState) throws -> (CGFloat, CGFloat) {
            let layout = try XCTUnwrap(FusionLayout.layout(state, on: Self.notched))
            return (layout.occludedLeft, layout.occludedRight)
        }
        XCTAssertEqual(try sides(.dormant).0, 0)
        XCTAssertEqual(try sides(.dormant).1, 0)
        XCTAssertEqual(try sides(.awake).0, 36)
        XCTAssertEqual(try sides(.compact).0, 147.5)
        XCTAssertEqual(try sides(.expanded).0, 177.5)
        XCTAssertEqual(try sides(.expanded).1, 177.5)
    }

    func testPointerZones() throws {
        let dormant = try XCTUnwrap(FusionLayout.layout(.dormant, on: Self.notched))
        XCTAssertEqual(dormant.zone(at: CGPoint(x: 756, y: 970)), .wake)
        XCTAssertEqual(dormant.zone(at: CGPoint(x: 600, y: 970)), .outside)
        XCTAssertEqual(dormant.zone(at: CGPoint(x: 756, y: 900)), .outside)
        let compact = try XCTUnwrap(FusionLayout.layout(.compact, on: Self.notched))
        XCTAssertEqual(compact.zone(at: CGPoint(x: 600, y: 930)), .island)
        XCTAssertEqual(compact.zone(at: CGPoint(x: 600, y: 900)), .outside)
        XCTAssertEqual(compact.zone(at: CGPoint(x: 500, y: 970)), .outside)
        XCTAssertTrue(compact.closeRect.contains(CGPoint(x: 600, y: 905)))
    }

    func testNotchFreeScreenGetsACapsuleBelowTheMenuBar() throws {
        for state in IslandState.allCases {
            let layout = try XCTUnwrap(FusionLayout.layout(state, on: Self.external))
            XCTAssertEqual(layout.mode, .detachedCapsule)
            XCTAssertEqual(layout.canvasFrame.maxY, 1047)
            XCTAssertEqual(layout.earRadius, 0)
            XCTAssertNil(layout.cameraExclusion)
            XCTAssertEqual(layout.occludedLeft + layout.occludedRight, 0)
            XCTAssertEqual(layout.islandScreenRect.midX, -960, accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(layout.islandRect.height, 28)
            XCTAssertLessThanOrEqual(layout.bottomRadius, layout.islandRect.height / 2)
        }
    }

    func testForcedDetachedOnANotchedScreenStaysBelowTheSafeArea() throws {
        let layout = try XCTUnwrap(FusionLayout.layout(.expanded, on: Self.notched, forceDetached: true))
        XCTAssertEqual(layout.mode, .detachedCapsule)
        XCTAssertEqual(layout.canvasFrame.maxY, 941)
        XCTAssertEqual(layout.neckHeight, 0)
    }

    func testScreenTooSmallForTheCanvasIsRefused() {
        let tiny = ScreenTop(displayID: 6, frame: CGRect(x: 0, y: 0, width: 500, height: 300),
                             visibleFrame: CGRect(x: 0, y: 0, width: 500, height: 275), safeAreaTop: 0,
                             auxiliaryTopLeft: nil, auxiliaryTopRight: nil)
        XCTAssertNil(FusionLayout.layout(.compact, on: tiny))
    }

    func testPointerSamplingSchedule() {
        XCTAssertNil(PointerSamplingPolicy.interval(sinceMovement: 0, nearTopEdge: true, islandOpen: true, displayAsleep: true))
        XCTAssertEqual(PointerSamplingPolicy.interval(sinceMovement: 0.5, nearTopEdge: true, islandOpen: false, displayAsleep: false), 1.0 / 60.0)
        XCTAssertEqual(PointerSamplingPolicy.interval(sinceMovement: 0.5, nearTopEdge: false, islandOpen: true, displayAsleep: false), 1.0 / 60.0)
        XCTAssertEqual(PointerSamplingPolicy.interval(sinceMovement: 0.5, nearTopEdge: false, islandOpen: false, displayAsleep: false), 1.0 / 8.0)
        XCTAssertEqual(PointerSamplingPolicy.interval(sinceMovement: 3, nearTopEdge: true, islandOpen: true, displayAsleep: false), 1.0 / 8.0)
    }
}
