import Foundation
import CoreGraphics
import XCTest
@testable import NotchDomain

final class DisplayGeometryTests: XCTestCase {
    private func display(
        origin: CGPoint = .zero,
        scale: CGFloat = 2,
        width: CGFloat = 1512,
        height: CGFloat = 982,
        topInset: CGFloat = 37,
        hasAuxiliaryAreas: Bool = true
    ) -> DisplayGeometry {
        let frame = CGRect(origin: origin, size: CGSize(width: width, height: height))
        let sideWidth = (width - 196) / 2
        return DisplayGeometry(
            id: 1,
            frame: frame,
            visibleFrame: CGRect(x: origin.x, y: origin.y + 70, width: width, height: height - 107),
            safeAreaTop: topInset,
            scale: scale,
            auxiliaryTopLeft: hasAuxiliaryAreas
                ? CGRect(x: frame.minX, y: frame.maxY - topInset, width: sideWidth, height: topInset) : nil,
            auxiliaryTopRight: hasAuxiliaryAreas
                ? CGRect(x: frame.maxX - sideWidth, y: frame.maxY - topInset, width: sideWidth, height: topInset) : nil
        )
    }

    func testDormantWidthComesFromMeasuredGap() {
        let placement = display().placement(for: .dormant)
        XCTAssertEqual(placement.mode, .notchAdjacent)
        XCTAssertEqual(placement.frame.width, 196)
        XCTAssertEqual(placement.frame.midX, 756)
        XCTAssertEqual(placement.frame.height, 45)
        XCTAssertEqual(placement.frame.minY, 937)
        XCTAssertEqual(placement.frame.maxY, 982)
    }

    func testEveryStateStaysBelowSafeAreaAndVisibleMenuBar() {
        let geometry = display()
        for state in [IslandPresentation.compact, .expanded, .result, .error] {
            let placement = geometry.placement(for: state)
            XCTAssertLessThanOrEqual(placement.frame.maxY, geometry.frame.maxY - geometry.safeAreaTop - 8)
            XCTAssertLessThanOrEqual(placement.frame.maxY, geometry.visibleFrame.maxY - 8)
            XCTAssertTrue(geometry.visibleFrame.contains(placement.frame))
        }
    }

    func testRestingStripTouchesNotchOnlyWithinMeasuredGap() {
        let geometry = display()
        for state in [IslandPresentation.dormant, .awake] {
            let strip = geometry.placement(for: state).frame
            XCTAssertEqual(strip.minY, geometry.frame.maxY - geometry.safeAreaTop - 8)
            XCTAssertEqual(strip.maxY, geometry.frame.maxY)
            XCTAssertEqual(strip.minX, geometry.auxiliaryTopLeft!.maxX)
            XCTAssertEqual(strip.maxX, geometry.auxiliaryTopRight!.minX)
            XCTAssertTrue(geometry.frame.contains(strip))
        }
    }

    func testRestingCornerOverlapNeverExceedsVerifiedCameraBand() {
        let geometry = display(topInset: 4)
        let strip = geometry.placement(for: .dormant).frame
        XCTAssertEqual(strip.height, 12)
        XCTAssertLessThanOrEqual(strip.maxY, geometry.frame.maxY)
        XCTAssertEqual(strip.minX, geometry.auxiliaryTopLeft!.maxX)
        XCTAssertEqual(strip.maxX, geometry.auxiliaryTopRight!.minX)
    }

    func testFractionalGapUsesIntegralWindowAndExactBlackContentBounds() {
        let geometry = DisplayGeometry(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 84, width: 1512, height: 865), safeAreaTop: 32, scale: 2,
            auxiliaryTopLeft: CGRect(x: 0, y: 950, width: 663.5, height: 32),
            auxiliaryTopRight: CGRect(x: 848.5, y: 950, width: 663.5, height: 32))
        let placement = geometry.placement(for: .dormant)
        XCTAssertEqual(placement.frame, CGRect(x: 663, y: 942, width: 186, height: 40))
        XCTAssertEqual(placement.restingContentRect, CGRect(x: 0.5, y: 0, width: 185, height: 40))
        XCTAssertEqual(placement.frame.minX + placement.restingContentRect!.minX, 663.5)
        XCTAssertEqual(placement.frame.minX + placement.restingContentRect!.maxX, 848.5)
    }

    func testNegativeScreenOriginIsPreserved() {
        let base = display().placement(for: .compact)
        let translated = display(origin: CGPoint(x: -1920, y: -200)).placement(for: .compact)
        XCTAssertEqual(translated.frame.origin.x, base.frame.origin.x - 1920)
        XCTAssertEqual(translated.frame.origin.y, base.frame.origin.y - 200)
        XCTAssertEqual(translated.frame.size, base.frame.size)
    }

    func testMixedDPIDoesNotMultiplyPointCoordinates() {
        let retina = display(scale: 2).placement(for: .expanded)
        let standard = display(scale: 1).placement(for: .expanded)
        XCTAssertEqual(retina.frame, standard.frame)
    }

    func testTopInsetWithoutAuxiliaryAreasDoesNotClaimNotch() {
        let placement = display(hasAuxiliaryAreas: false).placement(for: .awake)
        XCTAssertEqual(placement.mode, .detachedCapsule)
        XCTAssertEqual(placement.frame.size, CGSize(width: 120, height: 28))
    }

    func testNotchlessDisplayUsesDetachedCapsule() {
        let placement = display(topInset: 0, hasAuxiliaryAreas: false).placement(for: .compact)
        XCTAssertEqual(placement.mode, .detachedCapsule)
        XCTAssertEqual(placement.frame.width, 420)
    }

    func testForcedDetachedIsExplicitExperiment() {
        let placement = display().placement(for: .dormant, forceDetached: true)
        XCTAssertEqual(placement.mode, .detachedCapsule)
        XCTAssertEqual(placement.reason, "forced-detached-experiment")
    }

    func testSmallDisplayClampsBothDimensions() {
        let geometry = display(width: 300, height: 220, hasAuxiliaryAreas: false)
        let placement = geometry.placement(for: .expanded)
        XCTAssertEqual(placement.frame.width, 284)
        XCTAssertEqual(placement.frame.height, 97)
        XCTAssertTrue(geometry.visibleFrame.contains(placement.frame))
    }

    func testOverlappingAuxiliaryAreasAreRejected() {
        let geometry = DisplayGeometry(
            id: 7, frame: CGRect(x: 0, y: 0, width: 1000, height: 800),
            visibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 763), safeAreaTop: 37, scale: 2,
            auxiliaryTopLeft: CGRect(x: 0, y: 763, width: 600, height: 37),
            auxiliaryTopRight: CGRect(x: 400, y: 763, width: 600, height: 37)
        )
        XCTAssertEqual(geometry.placement(for: .dormant).mode, .detachedCapsule)
    }

    func testAuxiliaryAreasFromWrongScreenAreRejected() {
        let geometry = DisplayGeometry(
            id: 7, frame: CGRect(x: -1000, y: 0, width: 1000, height: 800),
            visibleFrame: CGRect(x: -1000, y: 0, width: 1000, height: 763), safeAreaTop: 37, scale: 2,
            auxiliaryTopLeft: CGRect(x: 0, y: 763, width: 400, height: 37),
            auxiliaryTopRight: CGRect(x: 600, y: 763, width: 400, height: 37)
        )
        XCTAssertEqual(geometry.placement(for: .dormant).mode, .detachedCapsule)
    }

    func testInvalidGeometryReturnsNoRenderableFrame() {
        let geometry = DisplayGeometry(
            id: 3, frame: CGRect(x: 0, y: 0, width: 0, height: 800),
            visibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 763), safeAreaTop: 37, scale: 2,
            auxiliaryTopLeft: nil, auxiliaryTopRight: nil
        )
        let placement = geometry.placement(for: .expanded)
        XCTAssertEqual(placement.frame, .zero)
        XCTAssertEqual(placement.reason, "invalid-display-geometry")
    }

    func testVisibleAreaOutsideDisplayIsRejected() {
        let geometry = DisplayGeometry(
            id: 3, frame: CGRect(x: 0, y: 0, width: 1000, height: 800),
            visibleFrame: CGRect(x: 2000, y: 0, width: 1000, height: 763), safeAreaTop: 37, scale: 2,
            auxiliaryTopLeft: nil, auxiliaryTopRight: nil
        )
        XCTAssertEqual(geometry.placement(for: .compact).reason, "no-visible-screen-area")
    }

    func testFiniteOriginAndSizeWhoseEdgesOverflowAreRejected() {
        let enormous = CGFloat.greatestFiniteMagnitude
        let frame = CGRect(x: enormous, y: enormous, width: enormous, height: enormous)
        XCTAssertTrue(frame.origin.x.isFinite)
        XCTAssertTrue(frame.origin.y.isFinite)
        XCTAssertTrue(frame.width.isFinite)
        XCTAssertTrue(frame.height.isFinite)
        XCTAssertFalse(frame.maxX.isFinite)
        XCTAssertFalse(frame.maxY.isFinite)
        let geometry = DisplayGeometry(
            id: 3, frame: frame, visibleFrame: frame, safeAreaTop: 0, scale: 1,
            auxiliaryTopLeft: nil, auxiliaryTopRight: nil
        )
        let placement = geometry.placement(for: .expanded)
        XCTAssertEqual(placement.frame, .zero)
        XCTAssertEqual(placement.reason, "invalid-display-geometry")
    }

    func testNegativeRawFrameOrVisibleFrameSizesAreRejected() {
        let validFrame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let validVisible = CGRect(x: 0, y: 0, width: 1000, height: 763)
        let inputs = [
            (CGRect(x: 1000, y: 0, width: -1000, height: 800), validVisible),
            (CGRect(x: 0, y: 800, width: 1000, height: -800), validVisible),
            (validFrame, CGRect(x: 1000, y: 0, width: -1000, height: 763)),
            (validFrame, CGRect(x: 0, y: 763, width: 1000, height: -763))
        ]
        for (frame, visibleFrame) in inputs {
            let geometry = DisplayGeometry(
                id: 3, frame: frame, visibleFrame: visibleFrame, safeAreaTop: 37, scale: 2,
                auxiliaryTopLeft: nil, auxiliaryTopRight: nil
            )
            let placement = geometry.placement(for: .expanded)
            XCTAssertEqual(placement.frame, .zero)
            XCTAssertEqual(placement.reason, "invalid-display-geometry")
        }
    }
}
