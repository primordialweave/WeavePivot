import AppKit
@preconcurrency import AVFoundation
import XCTest
@testable import WeaveCapturePlugin
@testable import WeaveKernelCore
@testable import WeavePluginKit

extension TaskCaptureDeskTests {
    @MainActor
    func testHistoricalMP4EditorSavesShorterCopyAndRejectsOtherScopesAndMist() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: root.appendingPathComponent("assets.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: root.appendingPathComponent("blobs")))
        )
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in XCTFail("The video requires its own native copy representation") },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        let source = try await makeVideoEditorFixture()
        let inputBlobID = UUID()
        let input = WeaveAsset(
            kind: .file,
            scopes: [.captureHistory],
            payloadLocation: .managedBlob(blobID: inputBlobID, fileExtension: "mp4"),
            contentFingerprint: "capture-rec-mp4:synthetic-editor-history",
            sourceBundleID: "example.test.recorder",
            byteCount: Int64(source.data.count)
        )
        _ = try await repository.publishManagedAssets([
            .init(asset: input, title: "Synthetic recording", searchText: "", blobData: source.data)
        ])

        let returnedURL = await coordinator.recordingVideoURL(for: input.id)
        let sourceURL = try XCTUnwrap(returnedURL)
        let playback = CaptureVideoPlayback()
        await playback.load { sourceURL }
        XCTAssertFalse(playback.isUnavailable)
        XCTAssertGreaterThan(playback.duration, 1)
        playback.scrub(to: playback.duration / 2)
        XCTAssertEqual(playback.position, playback.duration / 2, accuracy: 0.001)
        defer { playback.unload() }

        let range = CaptureRecordingTrimRange(startFraction: 0.25, endFraction: 0.75)
        coordinator.isMistShieldActive = { true }
        let mistSource = await coordinator.recordingVideoURL(for: input.id)
        let mistClip = await coordinator.trimRecordingVideo(assetID: input.id, range: range)
        XCTAssertNil(mistSource)
        XCTAssertNil(mistClip)
        coordinator.isMistShieldActive = { false }

        let inputDuration = playback.duration
        let derivative = await coordinator.trimRecordingVideo(assetID: input.id, range: range)
        XCTAssertNotNil(derivative, coordinator.lastErrorMessage ?? "")
        let clip = try XCTUnwrap(derivative)
        XCTAssertNotEqual(input.id, clip.id)
        XCTAssertEqual(clip.scopes, [.captureHistory, .clipboardHistory])
        XCTAssertEqual(clip.customAlias, "capture.video.trimmedTitle")
        XCTAssertEqual(clip.sourceBundleID, input.sourceBundleID)
        let clipURL = await coordinator.recordingVideoURL(for: clip.id)
        let edited = AVURLAsset(url: try XCTUnwrap(clipURL))
        let duration = try await edited.load(.duration).seconds
        XCTAssertEqual(duration, inputDuration * 0.5, accuracy: 0.12)
        let unchangedInput = try await repository.readManagedBlob(id: inputBlobID, fileExtension: "mp4")
        XCTAssertEqual(unchangedInput, source.data)

        let deskOnly = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "mp4"),
            contentFingerprint: "capture-rec-mp4:synthetic-desk-only"
        )
        _ = try await repository.publishManagedAssets([
            .init(asset: deskOnly, title: "Synthetic Desk item", searchText: "", blobData: source.data)
        ])
        let foreignScope = await coordinator.recordingVideoURL(for: deskOnly.id)
        XCTAssertNil(foreignScope)
        await repository.close()
    }

    @MainActor
    func testCancelledCountdownDoesNotStartSelection() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        coordinator.beginDelayedCapture(seconds: 1)
        let pending = try XCTUnwrap(coordinator.countdownTask)
        coordinator.cancelOrDismiss()
        await pending.value
        XCTAssertNil(coordinator.countdownTask)
        XCTAssertEqual(coordinator.session.phase, .idle)
        await repository.close()
    }

    @MainActor
    private func makeVideoEditorFixture() async throws -> CaptureRecordingResult {
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .mp4, fps: 10, showsClickRipples: false),
            width: 320, height: 240, allowsHardwareEncoding: false
        ) { _ in }
        defer { pipeline.abortSync() }
        try pipeline.prepareMP4WriterIfNeeded()
        for index in 0..<12 {
            let time = Double(index) / 10
            let sample = try makeStaticRecordingSample(at: time, red: UInt8(32 + index * 10))
            pipeline.enqueueSampleBuffer(sample, type: .screen, effectiveTime: time)
        }
        pipeline.endCapture(at: 1.2)
        let result = await pipeline.finish(totalElapsed: 1.2)
        return try XCTUnwrap(result)
    }
}
