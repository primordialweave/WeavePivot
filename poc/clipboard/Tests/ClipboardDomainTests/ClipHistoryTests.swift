import Foundation
import XCTest
@testable import ClipboardDomain

final class ClipHistoryTests: XCTestCase {
    private func history(count: Int = 10, payloadBytes: Int = 1024, bytes: Int = 4096,
                         dedup: ClipDedupPolicy = .moveExistingToFront,
                         unknown: UnknownSourcePolicy = .allowWithLimitations) -> ClipHistory {
        ClipHistory(maxCount: count, maxPayloadBytes: payloadBytes, maxHistoryBytes: bytes,
                    dedup: dedup, unknownSourcePolicy: unknown)
    }

    private func payload(_ text: String, kind: ClipKind = .text,
                         type: String = "public.utf8-plain-text",
                         source: ClipProvenance = .unknown, sensitive: Bool = false) -> ClipPayload {
        ClipPayload(kind: kind, data: Data(text.utf8), contentType: type,
                    provenance: source, sensitive: sensitive)
    }

    private func insertedID(_ result: ClipInsertResult, file: StaticString = #filePath,
                            line: UInt = #line) throws -> UUID {
        guard case .inserted(let id) = result else {
            XCTFail("Expected an inserted record", file: file, line: line)
            throw TestFailure.unexpectedResult
        }
        return id
    }

    private enum TestFailure: Error { case unexpectedResult }

    func testUnicodeMultilineBytesAndSearchArePreserved() throws {
        var subject = history()
        let text = "织枢 café\n🧵 second line"
        let id = try insertedID(subject.insert(payload(text)))
        XCTAssertEqual(subject.entries.first?.payload.data, Data(text.utf8))
        XCTAssertEqual(subject.totalBytes, Data(text.utf8).count)
        XCTAssertEqual(subject.search("织枢").map(\.id), [id])
        XCTAssertEqual(subject.search("CAFE").map(\.id), [id])
    }

    func testPauseRejectsInsertWithoutRetainingPayload() {
        var subject = history()
        subject.insert(payload("kept"))
        let previous = subject.entries
        subject.setPaused(true)
        XCTAssertEqual(subject.insert(payload("must not be collected")), .rejected(.paused))
        XCTAssertEqual(subject.entries, previous)
        XCTAssertEqual(subject.totalBytes, 4)
    }

    func testResumeAllowsOnlyExplicitNewInsert() {
        var subject = history()
        subject.setPaused(true)
        XCTAssertEqual(subject.insert(payload("while paused")), .rejected(.paused))
        subject.setPaused(false)
        subject.insert(payload("after resume"))
        XCTAssertEqual(subject.entries.count, 1)
        XCTAssertEqual(subject.entries.first?.payload.data, Data("after resume".utf8))
    }

    func testSensitiveMarkerRejectsBeforeStorage() {
        var subject = history()
        XCTAssertEqual(subject.insert(payload("synthetic secret", sensitive: true)), .rejected(.sensitiveMarked))
        XCTAssertTrue(subject.entries.isEmpty)
        XCTAssertEqual(subject.totalBytes, 0)
    }

    func testVerifiedExcludedApplicationIsRejected() {
        var subject = history()
        subject.excludedApplications = ["synthetic.private.application"]
        XCTAssertEqual(subject.insert(payload("fixture", source: .verifiedApplication("synthetic.private.application"))),
                       .rejected(.excludedApplication))
        XCTAssertTrue(subject.entries.isEmpty)
    }

    func testUnknownSourceAllowsOnlyExplicitLimitedPolicy() {
        var subject = history()
        subject.excludedApplications = ["synthetic.private.application"]
        subject.insert(payload("unknown source fixture"))
        XCTAssertEqual(subject.entries.first?.payload.provenance, .unknown)
    }

    func testUnknownSourceStrictPolicyRejects() {
        var subject = history(unknown: .reject)
        XCTAssertEqual(subject.insert(payload("unknown source fixture")), .rejected(.unknownSource))
        XCTAssertTrue(subject.entries.isEmpty)
        subject.insert(payload("verified fixture", source: .verifiedApplication("synthetic.allowed")))
        XCTAssertEqual(subject.entries.count, 1)
    }

    func testDedupMovesExistingRecordAndUpdatesLatestSourceAndDate() throws {
        var subject = history()
        let original = payload("same", source: .verifiedApplication("synthetic.first"))
        let id = try insertedID(subject.insert(original, at: Date(timeIntervalSince1970: 1)))
        subject.insert(payload("other"))
        let updated = payload("same", source: .verifiedApplication("synthetic.second"))
        XCTAssertEqual(subject.insert(updated, at: Date(timeIntervalSince1970: 2)), .deduplicated(id))
        XCTAssertEqual(subject.entries.count, 2)
        XCTAssertEqual(subject.entries.first?.id, id)
        XCTAssertEqual(subject.entries.first?.payload.provenance, .verifiedApplication("synthetic.second"))
        XCTAssertEqual(subject.entries.first?.createdAt, Date(timeIntervalSince1970: 2))
        XCTAssertEqual(subject.totalBytes, 9)
    }

    func testRejectedDuplicateDoesNotReplacePriorProvenance() {
        var subject = history()
        subject.insert(payload("same", source: .verifiedApplication("synthetic.allowed")))
        let previous = subject.entries
        subject.excludedApplications = ["synthetic.excluded"]
        XCTAssertEqual(subject.insert(payload("same", source: .verifiedApplication("synthetic.excluded"))),
                       .rejected(.excludedApplication))
        XCTAssertEqual(subject.entries, previous)
    }

    func testKeepAllPreservesRepeatedCopiesWithDistinctIDs() throws {
        var subject = history(dedup: .keepAll)
        let first = try insertedID(subject.insert(payload("same")))
        let second = try insertedID(subject.insert(payload("same")))
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(subject.entries.count, 2)
        XCTAssertEqual(subject.totalBytes, 8)
    }

    func testKindAndContentTypeArePartOfDedupIdentity() {
        var subject = history()
        subject.insert(payload("same"))
        subject.insert(payload("same", kind: .html))
        subject.insert(payload("same", type: "public.utf16-plain-text"))
        XCTAssertEqual(subject.entries.count, 3)
        XCTAssertEqual(Set(subject.entries.map(\.fingerprint)).count, 3)
    }

    func testLengthDelimitedFingerprintDistinguishesTypePayloadBoundaries() {
        let first = payload("bc", type: "a")
        let second = payload("c", type: "ab")
        XCTAssertNotEqual(ClipHistory.fingerprint(for: first), ClipHistory.fingerprint(for: second))
    }

    func testCountBudgetEvictsOldestRecord() {
        var subject = history(count: 2)
        subject.insert(payload("one"))
        subject.insert(payload("two"))
        subject.insert(payload("three"))
        XCTAssertEqual(subject.entries.map { String(decoding: $0.payload.data, as: UTF8.self) }, ["three", "two"])
        XCTAssertEqual(subject.totalBytes, 8)
    }

    func testByteBudgetEvictsOldestUntilCandidateFits() {
        var subject = history(payloadBytes: 8, bytes: 8)
        subject.insert(payload("123"))
        subject.insert(payload("456"))
        subject.insert(payload("7890"))
        XCTAssertEqual(subject.entries.map { String(decoding: $0.payload.data, as: UTF8.self) }, ["7890", "456"])
        XCTAssertEqual(subject.totalBytes, 7)
    }

    func testCandidateLargerThanEntireHistoryBudgetIsNotAcceptedAndEvicted() {
        var subject = history(payloadBytes: 1024, bytes: 3)
        subject.insert(payload("one"))
        let previous = subject.entries
        XCTAssertEqual(subject.insert(payload("four")), .rejected(.tooLarge))
        XCTAssertEqual(subject.entries, previous)
        XCTAssertEqual(subject.totalBytes, 3)
    }

    func testPayloadLimitAndEmptyInputRejectWithoutMutation() {
        var subject = history(payloadBytes: 3)
        XCTAssertEqual(subject.insert(payload("")), .rejected(.empty))
        XCTAssertEqual(subject.insert(payload("four")), .rejected(.tooLarge))
        XCTAssertTrue(subject.entries.isEmpty)
        XCTAssertEqual(subject.totalBytes, 0)
    }

    func testClearDropsOwnedHistoryButPreservesPauseAndPolicy() {
        var subject = history()
        subject.insert(payload("file:///synthetic/original.txt", kind: .fileReference, type: "public.file-url"))
        subject.excludedApplications = ["synthetic.private"]
        subject.setPaused(true)
        subject.clear()
        XCTAssertTrue(subject.entries.isEmpty)
        XCTAssertEqual(subject.totalBytes, 0)
        XCTAssertTrue(subject.paused)
        XCTAssertEqual(subject.excludedApplications, ["synthetic.private"])
    }

    func testRemoveUpdatesByteBudgetAndUnknownIDIsNoOp() throws {
        var subject = history()
        let id = try insertedID(subject.insert(payload("fixture")))
        XCTAssertTrue(subject.remove(id: id))
        XCTAssertEqual(subject.totalBytes, 0)
        XCTAssertFalse(subject.remove(id: id))
        XCTAssertTrue(subject.entries.isEmpty)
    }

    func testSearchDoesNotInterpretImageHTMLOrRichText() {
        var subject = history()
        subject.insert(payload("needle", kind: .image, type: "public.png"))
        subject.insert(payload("<b>needle</b>", kind: .html, type: "public.html"))
        subject.insert(payload("needle", kind: .richText, type: "public.rtf"))
        subject.insert(payload("https://synthetic.invalid/needle", kind: .url, type: "public.url"))
        XCTAssertEqual(subject.search("needle").count, 1)
        XCTAssertEqual(subject.search("needle").first?.payload.kind, .url)
        XCTAssertEqual(subject.search("").count, 4)
    }

    func testRestoreValidSnapshotPreservesIDsOrderAndPause() throws {
        var original = history()
        original.insert(payload("first"))
        original.insert(payload("second"))
        var restored = history()
        restored.setPaused(true)
        try restored.restoreEntries(original.entries)
        XCTAssertEqual(restored.entries, original.entries)
        XCTAssertEqual(restored.totalBytes, 11)
        XCTAssertTrue(restored.paused)
    }

    func testRestoreInvalidFingerprintIsAtomic() {
        var subject = history()
        subject.insert(payload("retained"))
        let previous = subject.entries
        let invalid = ClipRecord(id: UUID(), payload: payload("new"), createdAt: Date(), fingerprint: "invalid")
        XCTAssertThrowsError(try subject.restoreEntries([invalid])) {
            XCTAssertEqual($0 as? ClipRestoreError, .invalidFingerprint)
        }
        XCTAssertEqual(subject.entries, previous)
        XCTAssertEqual(subject.totalBytes, 8)
    }

    func testRestoreDuplicateIDsIsRejectedAtomically() {
        var subject = history()
        subject.insert(payload("original"))
        let record = subject.entries[0]
        XCTAssertThrowsError(try subject.restoreEntries([record, record])) {
            XCTAssertEqual($0 as? ClipRestoreError, .duplicateID)
        }
        XCTAssertEqual(subject.entries, [record])
    }

    func testRestoreEnforcesSourceAndSensitivePrivacyPolicies() {
        var original = history()
        original.insert(payload("unknown"))
        var strict = history(unknown: .reject)
        XCTAssertThrowsError(try strict.restoreEntries(original.entries)) {
            XCTAssertEqual($0 as? ClipRestoreError, .invalidPayload(.unknownSource))
        }
        let marked = payload("synthetic marked", sensitive: true)
        let record = ClipRecord(id: UUID(), payload: marked, createdAt: Date(), fingerprint: ClipHistory.fingerprint(for: marked))
        var permissive = history()
        XCTAssertThrowsError(try permissive.restoreEntries([record])) {
            XCTAssertEqual($0 as? ClipRestoreError, .invalidPayload(.sensitiveMarked))
        }
        XCTAssertTrue(strict.entries.isEmpty)
        XCTAssertTrue(permissive.entries.isEmpty)
    }

    func testRestoreCountAndByteBudgetsRejectWholeSnapshot() {
        var original = history()
        original.insert(payload("first"))
        original.insert(payload("second"))
        var countLimited = history(count: 1)
        var byteLimited = history(payloadBytes: 8, bytes: 8)
        XCTAssertThrowsError(try countLimited.restoreEntries(original.entries)) {
            XCTAssertEqual($0 as? ClipRestoreError, .budgetExceeded)
        }
        XCTAssertThrowsError(try byteLimited.restoreEntries(original.entries)) {
            XCTAssertEqual($0 as? ClipRestoreError, .budgetExceeded)
        }
        XCTAssertTrue(countLimited.entries.isEmpty)
        XCTAssertTrue(byteLimited.entries.isEmpty)
    }
}
