import ClipboardDomain
import ClipboardPlatform
import XCTest

@MainActor
private final class FakeClipReader: ClipReading {
    var changeCount = 0
    var provenance: ClipProvenance = .unknown
    var reads = 0
    var outcomes: [ClipReadOutcome] = [.payload(ClipPayload(kind: .text, data: Data("合成\nfixture".utf8), contentType: "public.utf8-plain-text"))]
    func readPayloads() -> [ClipReadOutcome] { reads += 1; return outcomes }
}

final class ClipboardObserverTests: XCTestCase {
    @MainActor private func make(_ reader: FakeClipReader, policy: UnknownSourcePolicy = .allowWithLimitations) -> ClipboardObserver {
        ClipboardObserver(reader: reader, history: ClipHistory(maxCount: 10, maxPayloadBytes: 1024,
                          maxHistoryBytes: 4096, dedup: .moveExistingToFront, unknownSourcePolicy: policy),
                          minimumInterval: 0.1, maximumInterval: 1.6)
    }

    @MainActor func testBaselineAndUnchangedPollNeverReadPayload() {
        let reader = FakeClipReader(); let observer = make(reader)
        observer.poll()
        XCTAssertEqual(reader.reads, 0)
        XCTAssertTrue(observer.history.entries.isEmpty)
    }

    @MainActor func testPauseBeforeReadAndResumeSkipsCopiesMadeDuringPause() {
        let reader = FakeClipReader(); let observer = make(reader)
        observer.pause(); reader.changeCount = 1; observer.poll()
        XCTAssertEqual(reader.reads, 0)
        XCTAssertEqual(observer.counters.changeCountReads, 0)
        observer.resume(); observer.stop(); observer.poll()
        XCTAssertEqual(reader.reads, 0)
        reader.changeCount = 2; observer.poll()
        XCTAssertEqual(reader.reads, 1)
        XCTAssertEqual(observer.history.entries.count, 1)
    }

    @MainActor func testClearDoesNotRecollectUnchangedClip() {
        let reader = FakeClipReader(); let observer = make(reader)
        reader.changeCount = 1; observer.poll(); observer.clear(); observer.poll()
        XCTAssertEqual(reader.reads, 1)
        XCTAssertTrue(observer.history.entries.isEmpty)
    }

    @MainActor func testKnownExcludedSourceIsGatedBeforePayloadRead() {
        let reader = FakeClipReader(); reader.provenance = .verifiedApplication("synthetic.excluded")
        let observer = make(reader); observer.setExcludedApplications(["synthetic.excluded"])
        reader.changeCount = 1; observer.poll()
        XCTAssertEqual(reader.reads, 0)
        XCTAssertTrue(observer.history.entries.isEmpty)
    }

    @MainActor func testUnknownStrictPolicyDoesNotReadPayload() {
        let reader = FakeClipReader(); let observer = make(reader, policy: .reject)
        reader.changeCount = 1; observer.poll()
        XCTAssertEqual(reader.reads, 0)
    }

    @MainActor func testReadFailureIsRetainedWithoutInventingEmptySuccess() {
        let reader = FakeClipReader(); reader.outcomes = [.skipped(.emptyOrUnavailable)]
        let observer = make(reader); reader.changeCount = 1; observer.poll()
        XCTAssertEqual(observer.issues, [.emptyOrUnavailable])
        XCTAssertTrue(observer.history.entries.isEmpty)
    }

    @MainActor func testCountJumpIsRecordedAsObservationNotExactLoss() {
        let reader = FakeClipReader(); let observer = make(reader)
        reader.changeCount = 9; observer.poll()
        XCTAssertEqual(observer.counters.changeJumpObservations, 1)
        XCTAssertEqual(reader.reads, 1)
    }

    func testBackoffIsBoundedAndResetsWhenChanged() {
        var backoff = PollBackoff(minimum: 0.1, maximum: 1.6)
        for _ in 0..<20 { backoff.update(changed: false) }
        XCTAssertEqual(backoff.interval, 1.6)
        backoff.update(changed: true)
        XCTAssertEqual(backoff.interval, 0.1)
    }

    @MainActor func testReleasedObserverDoesNotKeepPollingThroughTaskCycle() async throws {
        let reader = FakeClipReader()
        weak var weakObserver: ClipboardObserver?
        do {
            let observer = make(reader)
            weakObserver = observer
            observer.start()
        }
        reader.changeCount = 1
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertNil(weakObserver)
        XCTAssertEqual(reader.reads, 0)
    }
}
