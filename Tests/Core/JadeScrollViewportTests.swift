import XCTest
@testable import WeaveDesignSystem

final class JadeScrollViewportTests: XCTestCase {
    func testThumbFitsItsTrackAndMapsTheFullScrollRange() {
        let scroll = JadeScrollMetrics(viewport: 100, content: 400, offset: 150)
        XCTAssertEqual(scroll.maximumOffset, 300)
        XCTAssertEqual(scroll.fraction, 0.5)
        XCTAssertEqual(scroll.thumbLength(for: 100), 25)
        XCTAssertEqual(scroll.thumbLength(for: 10), 10)
        XCTAssertEqual(scroll.offset(at: 0), 0)
        XCTAssertEqual(scroll.offset(at: 1), 300)
    }

    func testThumbHidesForNonOverflowAndClampsElasticOffsets() {
        let fitted = JadeScrollMetrics(viewport: 100, content: 80, offset: 0)
        XCTAssertEqual(fitted.maximumOffset, 0)
        XCTAssertEqual(fitted.thumbLength(for: 100), 0)
        XCTAssertEqual(JadeScrollMetrics(viewport: 100, content: 140, offset: -8).fraction, 0)
        XCTAssertEqual(JadeScrollMetrics(viewport: 100, content: 140, offset: 48).fraction, 1)
    }
}
