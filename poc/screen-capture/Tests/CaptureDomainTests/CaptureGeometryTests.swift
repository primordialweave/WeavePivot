import CoreGraphics
import Foundation
import XCTest
@testable import CaptureDomain

final class CaptureGeometryTests: XCTestCase {
    private let frame = CGRect(x: 0, y: 0, width: 100, height: 80)

    private func display(scale: CGFloat = 2, pixels: Int = 64_000_000) -> CaptureDisplayGeometry {
        CaptureDisplayGeometry(id: 7, frame: frame, scale: scale, maxPixelCount: pixels)
    }

    private func assertError(_ expected: CaptureGeometryError, display: CaptureDisplayGeometry,
                             selection: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try display.region(fromGlobal: selection), file: file, line: line) {
            XCTAssertEqual($0 as? CaptureGeometryError, expected, file: file, line: line)
        }
    }

    func testWholeDisplayBecomesLocalTopLeftPointsAndRetinaPixels() throws {
        let region = try display().region(fromGlobal: frame)
        XCTAssertEqual(region, CaptureRegion(displayID: 7, sourceRect: frame, pixelWidth: 200, pixelHeight: 160))
    }

    func testBottomLeftSelectionIsFlippedToTopLeftPointSpace() throws {
        let region = try display().region(fromGlobal: CGRect(x: 10, y: 10, width: 30, height: 20))
        XCTAssertEqual(region.sourceRect, CGRect(x: 10, y: 50, width: 30, height: 20))
        XCTAssertEqual(region.pixelWidth, 60)
        XCTAssertEqual(region.pixelHeight, 40)
    }

    func testNegativeDisplayOriginIsPreservedBeforeLocalConversion() throws {
        let geometry = CaptureDisplayGeometry(id: 2, frame: CGRect(x: -1920, y: -200, width: 1920, height: 1080), scale: 1)
        let region = try geometry.region(fromGlobal: CGRect(x: -1900, y: -100, width: 100, height: 50))
        XCTAssertEqual(region.sourceRect, CGRect(x: 20, y: 930, width: 100, height: 50))
        XCTAssertEqual(region.displayID, 2)
        XCTAssertEqual(region.pixelWidth, 100)
    }

    func testPositiveNonzeroDisplayOriginIsRemoved() throws {
        let geometry = CaptureDisplayGeometry(id: 8, frame: CGRect(x: 200, y: 300, width: 500, height: 400), scale: 2)
        let region = try geometry.region(fromGlobal: CGRect(x: 250, y: 600, width: 100, height: 50))
        XCTAssertEqual(region.sourceRect, CGRect(x: 50, y: 50, width: 100, height: 50))
    }

    func testReversedDragStandardizesBothAxes() throws {
        let reverse = CGRect(x: 70, y: 60, width: -40, height: -30)
        let forward = CGRect(x: 30, y: 30, width: 40, height: 30)
        XCTAssertEqual(try display().region(fromGlobal: reverse), try display().region(fromGlobal: forward))
    }

    func testPartlyOutsideSelectionIsClampedToDisplay() throws {
        let region = try display().region(fromGlobal: CGRect(x: -10, y: -10, width: 40, height: 30))
        XCTAssertEqual(region.sourceRect, CGRect(x: 0, y: 60, width: 30, height: 20))
        XCTAssertEqual(region.pixelWidth, 60)
        XCTAssertEqual(region.pixelHeight, 40)
    }

    func testMixedScaleDoesNotMultiplySourceRectPoints() throws {
        let selection = CGRect(x: 10, y: 10, width: 20, height: 30)
        let normal = try display(scale: 1).region(fromGlobal: selection)
        let retina = try display(scale: 2).region(fromGlobal: selection)
        XCTAssertEqual(normal.sourceRect, retina.sourceRect)
        XCTAssertEqual(retina.pixelWidth, normal.pixelWidth * 2)
        XCTAssertEqual(retina.pixelHeight, normal.pixelHeight * 2)
    }

    func testFractionalPixelEdgesUseFloorMinimumAndCeilMaximum() throws {
        let region = try display().region(fromGlobal: CGRect(x: 10.2, y: 10.25, width: 0.3, height: 0.4))
        XCTAssertEqual(region.sourceRect.minX, 10.2, accuracy: 0.00001)
        XCTAssertEqual(region.sourceRect.minY, 69.35, accuracy: 0.00001)
        XCTAssertEqual(region.sourceRect.width, 0.3, accuracy: 0.00001)
        XCTAssertEqual(region.sourceRect.height, 0.4, accuracy: 0.00001)
        XCTAssertEqual(region.pixelWidth, 1)
        XCTAssertEqual(region.pixelHeight, 2)
    }

    func testOutsideOrOnlyTouchingSelectionCannotProduceRegion() {
        assertError(.outsideDisplay, display: display(), selection: CGRect(x: 110, y: 10, width: 20, height: 20))
        assertError(.outsideDisplay, display: display(), selection: CGRect(x: 100, y: 10, width: 20, height: 20))
    }

    func testEmptySelectionIsRejected() {
        assertError(.emptySelection, display: display(), selection: .zero)
        assertError(.emptySelection, display: display(), selection: CGRect(x: 10, y: 10, width: 20, height: 0))
    }

    func testNonfiniteAndOverflowedSelectionEdgesAreRejected() {
        let selections = [
            CGRect(x: CGFloat.infinity, y: 0, width: 1, height: 1),
            CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1),
            CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 1),
            CGRect(x: CGFloat.greatestFiniteMagnitude, y: 0, width: CGFloat.greatestFiniteMagnitude, height: 1)
        ]
        for selection in selections { assertError(.invalidSelection, display: display(), selection: selection) }
    }

    func testInvalidDisplayAndScaleAreRejected() {
        let geometries = [
            CaptureDisplayGeometry(id: 1, frame: .zero, scale: 1),
            CaptureDisplayGeometry(id: 1, frame: CGRect(x: 0, y: 0, width: -100, height: 80), scale: 1),
            display(scale: 0), display(scale: -.infinity), display(scale: .nan),
            CaptureDisplayGeometry(id: 1,
                                   frame: CGRect(x: CGFloat.greatestFiniteMagnitude, y: 0,
                                                 width: CGFloat.greatestFiniteMagnitude, height: 1), scale: 1)
        ]
        for geometry in geometries { assertError(.invalidDisplay, display: geometry, selection: frame) }
    }

    func testExplicitPixelBudgetHasExactBoundary() throws {
        XCTAssertEqual(try display(scale: 1, pixels: 8000).region(fromGlobal: frame).pixelWidth, 100)
        assertError(.pixelBudgetExceeded, display: display(scale: 1, pixels: 7999), selection: frame)
    }

    func testInvalidPixelBudgetRejectsRatherThanTrapping() {
        assertError(.invalidPixelBudget, display: display(pixels: 0), selection: frame)
    }

    func testHugeFiniteDimensionsDoNotOverflowIntegerConversion() {
        let hugeFrame = CGRect(x: 0, y: 0, width: CGFloat(Int.max), height: 2)
        let geometry = CaptureDisplayGeometry(id: 1, frame: hugeFrame, scale: 1, maxPixelCount: Int.max)
        assertError(.pixelBudgetExceeded, display: geometry, selection: hugeFrame)
    }

    func testScaleMultiplicationOverflowCannotAllocateImage() {
        assertError(.pixelBudgetExceeded, display: display(scale: CGFloat.greatestFiniteMagnitude), selection: frame)
    }

    func testSelectionSpanningDisplaysProducesOnlyEachDisplayIntersection() throws {
        let left = CaptureDisplayGeometry(id: 1, frame: CGRect(x: -100, y: 0, width: 100, height: 80), scale: 1)
        let right = CaptureDisplayGeometry(id: 2, frame: frame, scale: 2)
        let selection = CGRect(x: -25, y: 10, width: 50, height: 20)
        let leftRegion = try left.region(fromGlobal: selection)
        let rightRegion = try right.region(fromGlobal: selection)
        XCTAssertEqual(leftRegion.displayID, 1)
        XCTAssertEqual(rightRegion.displayID, 2)
        XCTAssertEqual(leftRegion.sourceRect, CGRect(x: 75, y: 50, width: 25, height: 20))
        XCTAssertEqual(rightRegion.sourceRect, CGRect(x: 0, y: 50, width: 25, height: 20))
        XCTAssertEqual(leftRegion.pixelWidth, 25)
        XCTAssertEqual(rightRegion.pixelWidth, 50)
    }
}
