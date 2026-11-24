import CoreGraphics
import XCTest
@testable import FusionDomain

final class IslandReducerTests: XCTestCase {
    private func run(_ events: [IslandEvent], from start: IslandContext = IslandContext()) -> IslandContext {
        events.reduce(start) { IslandReducer.reduce($0, $1) }
    }

    private let typing = IslandContext(state: .compact, keyboardActive: true, holdsKey: true)

    func testHoverAloneNeverTakesTheKeyboard() {
        XCTAssertEqual(run([.hoverElapsed]), IslandContext(state: .awake))
        XCTAssertEqual(run([.hoverElapsed, .pointerLeft]), IslandContext())
        XCTAssertEqual(run([.firstCharacter], from: IslandContext(state: .compact, holdsKey: true)).state, .compact)
    }

    func testClickHoldsKeyForEscapeButDoesNotStartSearch() {
        let compact = run([.hoverElapsed, .clicked])
        XCTAssertEqual(compact, IslandContext(state: .compact, keyboardActive: false, holdsKey: true))
        let expanded = run([.clicked], from: compact)
        XCTAssertEqual(expanded, IslandContext(state: .expanded, keyboardActive: false, holdsKey: true))
        XCTAssertEqual(run([.escape(hasQuery: false)], from: expanded), IslandContext())
        XCTAssertEqual(run([.pointerLeft], from: expanded), IslandContext())
        XCTAssertEqual(run([.keyLost], from: expanded), IslandContext())
        XCTAssertEqual(run([.clicked], from: IslandContext()), IslandContext(), "a dormant island has nothing to click")
    }

    func testHotkeyOpensTypingAndTogglesClosed() {
        XCTAssertEqual(run([.hotkey]), typing)
        XCTAssertEqual(run([.firstCharacter], from: typing).state, .expanded)
        XCTAssertEqual(run([.pointerLeft], from: typing), typing)
        XCTAssertEqual(run([.hotkey], from: typing), IslandContext())
        XCTAssertEqual(run([.hoverElapsed, .clicked, .clicked, .hotkey]),
                       IslandContext(state: .expanded, keyboardActive: true, holdsKey: true))
    }

    func testEscapeClearsBeforeItCollapses() {
        let searching = run([.hotkey, .firstCharacter])
        XCTAssertEqual(run([.escape(hasQuery: true)], from: searching), searching)
        XCTAssertEqual(run([.escape(hasQuery: false)], from: searching), IslandContext())
        XCTAssertEqual(run([.outsideClick], from: searching), IslandContext())
        XCTAssertEqual(run([.keyLost], from: searching), IslandContext())
    }

    func testArrivingAssetNeverInterruptsTypingAndReleasesKeyOtherwise() {
        XCTAssertEqual(run([.assetArrived]), IslandContext(state: .result))
        XCTAssertEqual(run([.assetArrived, .holdExpired]), IslandContext())
        XCTAssertEqual(run([.hotkey, .assetArrived]), typing)
        // WEAVE_ISLAND_SPEC section 5: a visible compact or expanded panel shows the result.
        XCTAssertEqual(run([.hoverElapsed, .clicked, .assetArrived]), IslandContext(state: .result))
        XCTAssertEqual(run([.hoverElapsed, .clicked, .clicked, .assetArrived]), IslandContext(state: .result))
        XCTAssertEqual(run([.holdExpired], from: IslandContext(state: .compact, holdsKey: true)).state, .compact)
    }

    func testFailureOnlySurfacesWhileVisibleAndMustBeDismissed() {
        XCTAssertEqual(run([.failed]).state, .dormant)
        XCTAssertEqual(run([.hoverElapsed, .failed]).state, .awake)
        let failed = run([.hotkey, .failed])
        XCTAssertEqual(failed, IslandContext(state: .error, keyboardActive: false, holdsKey: true),
                       "key is kept so Escape still reaches the island")
        XCTAssertEqual(run([.outsideClick, .hotkey, .assetArrived, .holdExpired, .pointerLeft], from: failed), failed)
        XCTAssertEqual(run([.keyLost], from: failed), IslandContext(state: .error))
        XCTAssertEqual(run([.dismissError], from: failed), IslandContext())
        XCTAssertEqual(run([.escape(hasQuery: false)], from: failed), IslandContext())
        XCTAssertEqual(run([.assetArrived, .failed]), IslandContext(state: .error),
                       "a failure during a passive result never claims key")
    }
}

final class SignatureTests: XCTestCase {
    func testInkBloomSettlesAndRespectsReduceMotion() {
        XCTAssertEqual(InkBloom.blurRadius(amount: 1, reduceMotion: false), 10)
        XCTAssertEqual(InkBloom.blurRadius(amount: 0, reduceMotion: false), 0)
        XCTAssertEqual(InkBloom.blurRadius(amount: 1, reduceMotion: true), 0)
        XCTAssertEqual(InkBloom.blurRadius(amount: 7, reduceMotion: false), 10)
        XCTAssertEqual(InkBloom.alphaThreshold(amount: 0), 0.5)
        XCTAssertEqual(InkBloom.alphaThreshold(amount: 1), 0.2, accuracy: 0.0001)
        XCTAssertLessThanOrEqual(InkBloom.duration, 0.22)
    }

    func testInkDropsStayBelowTheNeck() {
        let neckOnly = CGRect(x: 100, y: 0, width: 241, height: 38)
        XCTAssertTrue(InkBloom.drops(body: neckOnly, neckHeight: 32, amount: 1).isEmpty)
        let body = CGRect(x: 36, y: 0, width: 520, height: 252)
        XCTAssertTrue(InkBloom.drops(body: body, neckHeight: 32, amount: 0).isEmpty)
        let drops = InkBloom.drops(body: body, neckHeight: 32, amount: 1)
        XCTAssertEqual(drops.count, 8)
        XCTAssertEqual(drops, InkBloom.drops(body: body, neckHeight: 32, amount: 1))
        for drop in drops {
            XCTAssertGreaterThan(drop.minY, 32)
            XCTAssertGreaterThanOrEqual(drop.minX, body.minX)
            XCTAssertLessThanOrEqual(drop.maxX, body.maxX)
            XCTAssertLessThanOrEqual(drop.maxY - body.maxY, FusionLayout.bleed)
        }
    }

    func testFlightOnlyForDeliberateSameDisplayActions() {
        XCTAssertTrue(FlightPath.shouldDraw(.captureFinished, sameDisplay: true, reduceMotion: false))
        XCTAssertTrue(FlightPath.shouldDraw(.collectToDesk, sameDisplay: true, reduceMotion: false))
        XCTAssertFalse(FlightPath.shouldDraw(.passiveClipboard, sameDisplay: true, reduceMotion: false))
        XCTAssertFalse(FlightPath.shouldDraw(.captureFinished, sameDisplay: false, reduceMotion: false))
        XCTAssertFalse(FlightPath.shouldDraw(.captureFinished, sameDisplay: true, reduceMotion: true))
        XCTAssertLessThanOrEqual(FlightPath.duration, FlightPath.overlayLifetime)
        XCTAssertLessThan(FlightPath.overlayLifetime, FlightPath.overlayCap)
        XCTAssertLessThanOrEqual(FlightPath.overlayCap, 0.4, "ADR-019")
    }

    func testFlightPathEndpointsAndShrink() {
        let path = FlightPath(start: CGPoint(x: 300, y: 700), end: CGPoint(x: 756, y: 32))
        XCTAssertEqual(path.point(at: 0), path.start)
        XCTAssertEqual(path.point(at: 1), path.end)
        XCTAssertEqual(path.point(at: -3), path.start)
        XCTAssertEqual(path.point(at: 9), path.end)
        let middle = path.point(at: 0.5)
        XCTAssertTrue((300...756).contains(middle.x) && (32...700).contains(middle.y))
        XCTAssertLessThan(middle.y, 366, "the curve rises before it slides in")
        XCTAssertEqual(path.thumbnailScale(at: 0), 1)
        XCTAssertEqual(path.thumbnailScale(at: 1), 0.3, accuracy: 0.0001)
    }
}

final class SearchTests: XCTestCase {
    private let items: [SearchItem] =
        (0..<7).map { SearchItem(id: $0, group: .clipboard, title: "Jade note \($0)", body: "celadon",
                                 kindLabel: "文本", timeLabel: "\($0) 分钟前") }
        + [SearchItem(id: 20, group: .desk, title: "青玉釉面参考.png", kindLabel: "图片", timeLabel: "昨天"),
           SearchItem(id: 21, group: .desk, title: "Ｊａｄｅ palette", kindLabel: "图片", timeLabel: "今天"),
           SearchItem(id: 30, group: .command, title: "区域截图", body: "capture jade", kindLabel: "命令")]

    func testEmptyQueryReturnsNothing() {
        XCTAssertTrue(SearchEngine.search("", in: items, mist: false).isEmpty)
        XCTAssertTrue(SearchEngine.search("  \n", in: items, mist: false).isEmpty)
    }

    func testGroupsOrderLimitAndFolding() {
        let hits = SearchEngine.search("JADE", in: items, mist: false)
        XCTAssertEqual(hits.map(\.group), Array(repeating: .clipboard, count: 5) + [.desk, .command])
        XCTAssertEqual(hits.first?.display, "Jade note 0")
        XCTAssertEqual(hits[5].id, 21, "full-width letters match")
        XCTAssertEqual(SearchEngine.search("釉面", in: items, mist: false).map(\.id), [20])
        XCTAssertEqual(SearchEngine.search("celadon", in: items, mist: false).count, 5)
    }

    func testMistShieldHidesContentButKeepsCommands() {
        let hits = SearchEngine.search("jade", in: items, mist: true)
        XCTAssertEqual(hits.first?.display, "文本")
        XCTAssertEqual(hits.first?.detail, "0 分钟前")
        XCTAssertFalse(hits.filter { $0.group != .command }.contains { $0.display.lowercased().contains("jade") })
        XCTAssertEqual(hits.last?.display, "区域截图")
    }

    func testSessionEscapeSelectionAndSubmit() {
        var session = SearchSession()
        XCTAssertEqual(session.escape(), .collapse)
        session.input("jade")
        let hits = SearchEngine.search(session.query, in: items, mist: false)
        session.move(1, count: hits.count)
        session.move(1, count: hits.count)
        XCTAssertEqual(session.submit(hits: hits), .execute(2))
        session.move(99, count: hits.count)
        XCTAssertEqual(session.selection, hits.count - 1)
        session.move(-99, count: hits.count)
        XCTAssertEqual(session.selection, 0)
        session.move(1, count: 0)
        XCTAssertEqual(session.submit(hits: []), .none)
        session.move(3, count: hits.count)
        session.input("jad")
        XCTAssertEqual(session.selection, 0, "typing resets the selection")
        XCTAssertEqual(session.escape(), .cleared)
        XCTAssertEqual(session.query, "")
        XCTAssertEqual(session.escape(), .collapse)
    }
}
