import AppKit
import ClipboardDomain
import ClipboardPlatform
import XCTest

final class PasteboardReaderTests: XCTestCase {
    @MainActor private func parse(_ item: NSPasteboardItem, limit: Int = 1024 * 1024) -> (PasteboardReader, [ClipReadOutcome]) {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        XCTAssertTrue(board.writeObjects([item]))
        let reader = PasteboardReader(board: board, maxPayloadBytes: limit)
        return (reader, reader.readPayloads())
    }

    @MainActor func testUnicodeTextUsesActualNamedPasteboard() {
        let item = NSPasteboardItem(); item.setString("织枢 🧵\nline two", forType: .string)
        let (_, results) = parse(item)
        guard case .payload(let payload) = results.first else { return XCTFail("expected typed text") }
        XCTAssertEqual(payload.kind, .text)
        XCTAssertEqual(String(data: payload.data, encoding: .utf8), "织枢 🧵\nline two")
        XCTAssertEqual(payload.provenance, .unknown)
    }

    @MainActor func testFileReferenceIsNotFlattenedToText() {
        let item = NSPasteboardItem()
        item.setString("file:///weavepivot-synthetic-unavailable/fixture.txt", forType: .fileURL)
        item.setString("fallback", forType: .string)
        let (_, results) = parse(item)
        guard case .payload(let payload) = results.first else { return XCTFail("expected file reference") }
        XCTAssertEqual(payload.kind, .fileReference)
    }

    @MainActor func testURLIsTypedWithoutFollowingIt() {
        let item = NSPasteboardItem(); item.setString("https://example.invalid/poc", forType: .URL)
        let (_, results) = parse(item)
        guard case .payload(let payload) = results.first else { return XCTFail("expected URL") }
        XCTAssertEqual(payload.kind, .url)
    }

    @MainActor func testSensitiveConventionSkipsBeforeDataRead() {
        let item = NSPasteboardItem(); item.setString("synthetic secret marker fixture", forType: .string)
        item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        let (reader, results) = parse(item)
        guard case .skipped(.sensitiveMarker) = results.first else { return XCTFail("expected sensitive skip") }
        XCTAssertEqual(reader.dataReads, 0)
    }

    @MainActor func testByteAdmissionLimitAndUnsupportedTypeAreExplicit() {
        let item = NSPasteboardItem(); item.setData(Data(repeating: 65, count: 64), forType: .string)
        let (_, results) = parse(item, limit: 32)
        guard case .skipped(.tooLarge) = results.first else { return XCTFail("expected large refusal") }
        let unsupported = NSPasteboardItem(); unsupported.setData(Data([0]), forType: .init("local.weavepivot.fixture.unsupported"))
        let (_, unsupportedResults) = parse(unsupported)
        guard case .skipped(.unsupportedType) = unsupportedResults.first else { return XCTFail("expected unsupported refusal") }
    }

    @MainActor func testRichFormatsRemainOpaqueAndNeverImportHTML() {
        for (type, kind) in [(NSPasteboard.PasteboardType.rtf, ClipKind.richText), (.html, .html)] {
            let item = NSPasteboardItem(); item.setData(Data("synthetic opaque rich bytes".utf8), forType: type)
            let (_, results) = parse(item)
            guard case .payload(let payload) = results.first else { return XCTFail("expected opaque representation") }
            XCTAssertEqual(payload.kind, kind)
        }
    }

    @MainActor func testMalformedImageIsRefused() {
        let item = NSPasteboardItem(); item.setData(Data([0, 1, 2, 3]), forType: .png)
        let (_, results) = parse(item)
        guard case .skipped(.invalidImage) = results.first else { return XCTFail("expected invalid image refusal") }
    }

    @MainActor func testItemLimitStopsReadingUnboundedMultiItemBoard() {
        let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
        let items = (0..<10).map { index in
            let item = NSPasteboardItem(); item.setString("synthetic \(index)", forType: .string); return item
        }
        XCTAssertTrue(board.writeObjects(items))
        let reader = PasteboardReader(board: board, maxPayloadBytes: 128, maxReadItems: 2, maxReadBytes: 256)
        let outcomes = reader.readPayloads()
        XCTAssertEqual(reader.dataReads, 2)
        XCTAssertEqual(outcomes.count, 3)
        guard case .skipped(.batchLimit) = outcomes.last else { return XCTFail("expected item-budget refusal") }
    }

    @MainActor func testTotalReadBudgetLimitsRetainedPayloadArray() {
        let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
        let items = (0..<3).map { _ in
            let item = NSPasteboardItem(); item.setData(Data(repeating: 65, count: 64), forType: .string); return item
        }
        XCTAssertTrue(board.writeObjects(items))
        let reader = PasteboardReader(board: board, maxPayloadBytes: 128, maxReadItems: 3, maxReadBytes: 64)
        let outcomes = reader.readPayloads()
        let admitted = outcomes.reduce(0) { count, outcome in
            if case .payload(let payload) = outcome { return count + payload.data.count }; return count
        }
        XCTAssertEqual(admitted, 64)
        guard case .skipped(.batchLimit) = outcomes.last else { return XCTFail("expected byte-budget refusal") }
    }
}
