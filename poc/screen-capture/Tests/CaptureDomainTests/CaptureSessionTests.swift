import XCTest
@testable import CaptureDomain

final class CaptureSessionTests: XCTestCase {
    func testInitialSessionHasNoAsset() {
        let session = CaptureSession()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertEqual(session.generation, 0)
        XCTAssertFalse(session.hasAsset)
    }

    func testDeniedPermissionHasActionableStateAndNoAsset() {
        var session = CaptureSession()
        session.begin(permissionGranted: false)
        XCTAssertEqual(session.phase, .permissionNeeded)
        XCTAssertEqual(session.generation, 1)
        XCTAssertFalse(session.hasAsset)
        session.selectRegion()
        XCTAssertEqual(session.phase, .permissionNeeded)
        XCTAssertEqual(session.generation, 1)
    }

    func testPermissionRetryCanBeginFreshSelection() {
        var session = CaptureSession()
        session.begin(permissionGranted: false)
        session.begin(permissionGranted: true)
        XCTAssertEqual(session.phase, .selecting)
        XCTAssertEqual(session.generation, 2)
        XCTAssertFalse(session.hasAsset)
    }

    func testSelectingRegionStartsCaptureWithNewGeneration() {
        var session = CaptureSession()
        session.begin(permissionGranted: true)
        let selectionGeneration = session.generation
        session.selectRegion()
        XCTAssertEqual(session.phase, .capturing)
        XCTAssertGreaterThan(session.generation, selectionGeneration)
        XCTAssertFalse(session.hasAsset)
    }

    func testCancelSelectionDoesNotCreateAsset() {
        var session = CaptureSession()
        session.begin(permissionGranted: true)
        let generation = session.generation
        session.cancel()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertGreaterThan(session.generation, generation)
        XCTAssertFalse(session.hasAsset)
    }

    func testCancelCaptureInvalidatesLateCompletionAndFailure() {
        var session = CaptureSession()
        session.begin(permissionGranted: true)
        session.selectRegion()
        let captureGeneration = session.generation
        session.cancel()
        let cancelled = session
        session.complete(generation: captureGeneration)
        session.fail(generation: captureGeneration)
        XCTAssertEqual(session, cancelled)
        XCTAssertFalse(session.hasAsset)
    }

    func testOnlyCurrentCapturingGenerationCanComplete() {
        var session = CaptureSession()
        session.begin(permissionGranted: true)
        session.selectRegion()
        let generation = session.generation
        session.complete(generation: generation - 1)
        XCTAssertEqual(session.phase, .capturing)
        XCTAssertFalse(session.hasAsset)
        session.complete(generation: generation)
        XCTAssertEqual(session.phase, .preview)
        XCTAssertTrue(session.hasAsset)
    }

    func testPreviewIgnoresRepeatedAndLateTerminalCallbacks() {
        var session = CaptureSession()
        session.begin(permissionGranted: true)
        session.selectRegion()
        let generation = session.generation
        session.complete(generation: generation)
        let preview = session
        session.complete(generation: generation)
        session.fail(generation: generation)
        XCTAssertEqual(session, preview)
        XCTAssertTrue(session.hasAsset)
    }

    func testCancelPreviewClearsAssetAndCanRestart() {
        var session = CaptureSession()
        session.begin(permissionGranted: true)
        session.selectRegion()
        session.complete(generation: session.generation)
        session.cancel()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertFalse(session.hasAsset)
        session.begin(permissionGranted: true)
        XCTAssertEqual(session.phase, .selecting)
        XCTAssertFalse(session.hasAsset)
    }

    func testFailureDoesNotProduceAssetAndCanBeRetried() {
        var session = CaptureSession()
        session.begin(permissionGranted: true)
        session.selectRegion()
        let generation = session.generation
        session.fail(generation: generation)
        XCTAssertEqual(session.phase, .error)
        XCTAssertFalse(session.hasAsset)
        session.begin(permissionGranted: true)
        XCTAssertEqual(session.phase, .selecting)
        XCTAssertGreaterThan(session.generation, generation)
    }

    func testRestartInvalidatesEarlierCaptureCallback() {
        var session = CaptureSession()
        session.begin(permissionGranted: true)
        session.selectRegion()
        let oldGeneration = session.generation
        session.begin(permissionGranted: true)
        session.selectRegion()
        session.complete(generation: oldGeneration)
        XCTAssertEqual(session.phase, .capturing)
        XCTAssertFalse(session.hasAsset)
        session.complete(generation: session.generation)
        XCTAssertEqual(session.phase, .preview)
    }

    func testCallsInIdleOrSelectingCannotFabricatePreview() {
        var session = CaptureSession()
        session.complete(generation: 0)
        session.fail(generation: 0)
        session.selectRegion()
        XCTAssertEqual(session.phase, .idle)
        session.begin(permissionGranted: true)
        let selecting = session
        session.complete(generation: session.generation)
        session.fail(generation: session.generation)
        XCTAssertEqual(session, selecting)
        XCTAssertFalse(session.hasAsset)
    }

    func testBeginNewDeniedAttemptClearsPriorPreviewAsset() {
        var session = CaptureSession()
        session.begin(permissionGranted: true)
        session.selectRegion()
        session.complete(generation: session.generation)
        XCTAssertTrue(session.hasAsset)
        session.begin(permissionGranted: false)
        XCTAssertEqual(session.phase, .permissionNeeded)
        XCTAssertFalse(session.hasAsset)
    }
}
