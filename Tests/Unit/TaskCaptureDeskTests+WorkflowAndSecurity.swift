import AppKit
@preconcurrency import AVFoundation
import CoreMedia
import ImageIO
import CoreGraphics
import Foundation
import SQLite3
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveDeskPlugin
@testable import WeaveFlowPlugin

extension TaskCaptureDeskTests {
    @MainActor
    func testQuickAccessCopyFailureKeepsCardAndRetryPublishesBothHistories() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.capture-copy-retry.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        XCTAssertTrue(board.setString("Synthetic previous clipboard", forType: .string))
        @MainActor final class WriterState {
            var succeeds = false
            var attempts = 0
        }
        let writer = WriterState()
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in XCTFail("The checked writer must own the copy operation") },
            pasteboardResultWriter: { data, _ in
                writer.attempts += 1
                guard writer.succeeds else { return false }
                board.prepareForNewContents(with: [.currentHostOnly])
                return board.setData(data, forType: .png)
            },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        coordinator.autoIndexCapturesInBackground = false
        let image = makeSolidCGImage(width: 64, height: 180, r: 0.2, g: 0.6, b: 0.4)
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let output = try SystemScreenCaptureBroker.finalizeOutput(
            cgImage: image,
            region: CaptureRegion(
                displayID: 1, globalPointsRect: rect, displayLocalSourceRect: rect,
                pixelWidth: image.width, pixelHeight: image.height, backingScaleFactor: 1
            ),
            options: CaptureOutputOptions()
        )
        coordinator.presentQuickAccessCard(output: output, originalOutput: output, document: CaptureAnnotationDocument())
        let cardID = try XCTUnwrap(coordinator.quickAccessStack.entries.first?.id)

        coordinator.makeQuickAccessCallbacks().onCopy(cardID)
        XCTAssertEqual(writer.attempts, 1)
        XCTAssertEqual(board.string(forType: .string), "Synthetic previous clipboard")
        XCTAssertNotNil(coordinator.quickAccessStack.entry(for: cardID), "A failed copy must leave the image available for retry")
        XCTAssertEqual(coordinator.lastErrorMessage, "capture.copy.failed")
        let failedClipboard = try await repository.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertTrue(failedClipboard.isEmpty, "A failed copy must not claim clipboard history ownership")

        let recorded = expectation(description: "Successful retry publishes both histories")
        coordinator.onCaptureHistoryRecorded = { _, _ in recorded.fulfill() }
        writer.succeeds = true
        coordinator.makeQuickAccessCallbacks().onCopy(cardID)
        await fulfillment(of: [recorded], timeout: 2)
        XCTAssertEqual(writer.attempts, 2)
        XCTAssertEqual(board.data(forType: .png), output.pngData)
        XCTAssertNil(coordinator.quickAccessStack.entry(for: cardID))
        XCTAssertNil(coordinator.lastErrorMessage)
        let captures = try await repository.query(AssetQuery(scope: .captureHistory))
        XCTAssertEqual(captures.count, 1)
        XCTAssertEqual(captures.first?.scopes, [.captureHistory, .clipboardHistory])
        await repository.close()
    }

    @MainActor
    func testShutdownCancelsQueuedCompletedCapturePublication() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        var clipboardWrites = 0
        var publishedCallbacks = 0
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in clipboardWrites += 1 },
            presentsOverlays: false
        )
        coordinator.autoIndexCapturesInBackground = false
        coordinator.onCaptureHistoryRecorded = { _, _ in publishedCallbacks += 1 }
        let image = makeSolidCGImage(width: 64, height: 180, r: 0.2, g: 0.6, b: 0.4)
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let output = try SystemScreenCaptureBroker.finalizeOutput(
            cgImage: image,
            region: CaptureRegion(
                displayID: 1, globalPointsRect: rect, displayLocalSourceRect: rect,
                pixelWidth: image.width, pixelHeight: image.height, backingScaleFactor: 1
            ),
            options: CaptureOutputOptions()
        )
        coordinator.lastOutput = output
        coordinator.lastOriginalOutput = output

        coordinator.copyLastCapture()
        let queued = Array(coordinator.completedCaptureTasks.values)
        XCTAssertFalse(queued.isEmpty, "The test must cover a queued completed capture")
        coordinator.shutDown()
        for task in queued { _ = await task.value }

        let captures = try await repository.query(AssetQuery(scope: .captureHistory))
        let clipboard = try await repository.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertTrue(captures.isEmpty)
        XCTAssertTrue(clipboard.isEmpty)
        XCTAssertEqual(clipboardWrites, 1, "Only the user's synchronous Copy may write before shutdown")
        XCTAssertEqual(publishedCallbacks, 0)
        XCTAssertNil(coordinator.lastRecordedCaptureAssetID)
        await repository.close()
    }

    @MainActor
    func testTrimmedRecordingUsesBothHistoriesAndCopiesOriginalGIFBytes() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.recording-trim-copy.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(board: board)
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in XCTFail("An animated recording must preserve its native media representation") },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        var copied: [UUID] = []
        coordinator.onRecordingHistoryRecorded = { asset, result in
            XCTAssertTrue(broker.writeBack(asset: asset, blobData: result.data))
            copied.append(asset.id)
        }
        let frames = (0..<8).map { index -> (image: CGImage, delaySeconds: Double) in
            let image = makeSolidCGImage(width: 64, height: 48, r: CGFloat(index) / 8, g: 0.4, b: 0.6)
            return (image: image, delaySeconds: 0.1)
        }
        let fullGIF = try XCTUnwrap(CaptureDiffCurtainEngine.encodeAnimatedGIF(frames: frames))
        coordinator.lastRecordingResult = CaptureRecordingResult(
            format: .gif, data: fullGIF, pixelWidth: 64, pixelHeight: 48,
            durationSeconds: 0.8, frameCount: 8
        )

        let published = await coordinator.trimLastRecording(
            range: CaptureRecordingTrimRange(startFraction: 0.25, endFraction: 0.75)
        )
        let asset = try XCTUnwrap(published)
        let trimmed = try XCTUnwrap(coordinator.lastRecordingResult)
        let imageSource = try XCTUnwrap(CGImageSourceCreateWithData(trimmed.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(imageSource), 4)
        XCTAssertEqual(asset.scopes, [.captureHistory, .clipboardHistory])
        XCTAssertEqual(copied, [asset.id], "Trimming must publish its clipboard callback exactly once")
        XCTAssertEqual(board.data(forType: NSPasteboard.PasteboardType(UTType.gif.identifier)), trimmed.data)
        let desk = try await repository.query(AssetQuery(scope: .deskResident))
        XCTAssertTrue(desk.isEmpty)
        guard case .managedBlob(let blobID, let ext) = asset.payloadLocation else {
            return XCTFail("Trimmed recording must own its media payload")
        }
        try await repository.clearClipboardHistory()
        let surviving = try await repository.asset(id: asset.id, in: .captureHistory)
        let bytes = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
        XCTAssertEqual(surviving?.scopes, [.captureHistory])
        XCTAssertEqual(bytes, trimmed.data)
        await repository.close()
    }

    @MainActor
    func testGeneratedAnimationsDefaultToBothHistoriesAndNativeClipboard() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.generated-media-copy.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(board: board)
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in XCTFail("Native GIF/MP4 bytes must use the media clipboard path") },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        var copiedIDs: [UUID] = []
        coordinator.onRecordingHistoryRecorded = { asset, result in
            XCTAssertTrue(broker.writeBack(asset: asset, blobData: result.data))
            copiedIDs.append(asset.id)
        }
        let before = makeSolidCGImage(width: 64, height: 48, r: 0.2, g: 0.4, b: 0.6)
        let after = makeSolidCGImage(width: 64, height: 48, r: 0.6, g: 0.4, b: 0.2)
        let gif = try XCTUnwrap(CaptureDiffCurtainEngine.encodeAnimatedGIF(
            frames: [(image: before, delaySeconds: 0.1), (image: after, delaySeconds: 0.1)]
        ))
        let fixtures: [(format: CaptureRecordingFormat, data: Data)] = [
            (.gif, gif),
            (.mp4, Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70]))
        ]
        for fixture in fixtures {
            let published = await coordinator.publishRecordingOrAnimationBlob(
                data: fixture.data, fileExtension: fixture.format.fileExtension,
                kind: fixture.format == .gif ? .image : .file,
                titlePrefix: "Generated", pixelWidth: 64, pixelHeight: 48,
                fingerprintPrefix: "capture-generated-\(fixture.format.rawValue)"
            )
            let asset = try XCTUnwrap(published)
            XCTAssertEqual(asset.scopes, [.captureHistory, .clipboardHistory])
            XCTAssertEqual(copiedIDs.filter { $0 == asset.id }.count, 1)
            let type = fixture.format == .gif ? UTType.gif : UTType.mpeg4Movie
            XCTAssertEqual(board.data(forType: NSPasteboard.PasteboardType(type.identifier)), fixture.data)
        }
        let diffResult = await coordinator.exportDiffGIFToDesk(before: before, after: after)
        let diff = try XCTUnwrap(diffResult)
        XCTAssertEqual(diff.scopes, [.captureHistory, .clipboardHistory])
        XCTAssertEqual(copiedIDs.filter { $0 == diff.id }.count, 1)
        guard case .managedBlob(let blobID, let ext) = diff.payloadLocation else {
            return XCTFail("Comparison GIF must own its media payload")
        }
        let storedGIF = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
        XCTAssertEqual(board.data(forType: NSPasteboard.PasteboardType(UTType.gif.identifier)), storedGIF)
        let captures = try await repository.query(AssetQuery(scope: .captureHistory))
        let clipboard = try await repository.query(AssetQuery(scope: .clipboardHistory))
        let desk = try await repository.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(captures.count, 3)
        XCTAssertEqual(Set(captures.map(\.id)), Set(clipboard.map(\.id)))
        XCTAssertTrue(desk.isEmpty)
        await repository.close()
    }

    @MainActor
    func testFinishedRecordingPublishesNativeBytesAndAppearsInCaptureHistory() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let coordinator = CaptureCoordinator(
            repository: repository,
            taskEngine: TaskEngine(),
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in XCTFail("Recording should use the media clipboard callback") },
            presentsOverlays: false
        )
        coordinator.filenameTemplate = "Clip-{app}-{width}x{height}"
        let board = NSPasteboard(name: NSPasteboard.Name("com.weavepivot.test.recording-copy.\(UUID().uuidString)"))
        let broker = PasteboardBroker(board: board)
        var copiedAssetID: UUID?
        coordinator.onRecordingHistoryRecorded = { asset, result in
            if broker.writeBack(asset: asset, blobData: result.data) { copiedAssetID = asset.id }
        }
        let data = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70])
        let result = CaptureRecordingResult(
            format: .mp4, data: data, pixelWidth: 128, pixelHeight: 96,
            durationSeconds: 1, frameCount: 30
        )

        let published = await coordinator.publishFinishedRecording(
            result, sourceBundleID: "org.example.Source", lifecycleGeneration: coordinator.lifecycleGeneration
        )
        let asset = try XCTUnwrap(published)
        let desk = DeskStore(repository: repository, taskEngine: TaskEngine(), thumbnailService: ThumbnailService(mode: .memoryOnly))
        await desk.reload()

        XCTAssertEqual(asset.kind, .file)
        XCTAssertEqual(asset.scopes, [.captureHistory, .clipboardHistory])
        XCTAssertEqual(asset.preferredDisplayTitle, "Clip-Source-128x96.mp4")
        XCTAssertEqual(asset.sourceBundleID, "org.example.Source")
        XCTAssertEqual(copiedAssetID, asset.id)
        XCTAssertEqual(board.data(forType: NSPasteboard.PasteboardType(UTType.mpeg4Movie.identifier)), data)
        XCTAssertEqual(desk.captureItems.map(\.id), [asset.id])
        XCTAssertTrue(desk.items.isEmpty)

        coordinator.shouldIncludeClipboardScopeOnCopy = { false }
        let second = CaptureRecordingResult(
            format: .mp4, data: data + Data([0x01]), pixelWidth: 128, pixelHeight: 96,
            durationSeconds: 1, frameCount: 30
        )
        let captureOnly = await coordinator.publishFinishedRecording(
            second, sourceBundleID: nil, lifecycleGeneration: coordinator.lifecycleGeneration
        )
        XCTAssertEqual(captureOnly?.scopes, [.captureHistory])
        XCTAssertEqual(copiedAssetID, captureOnly?.id)
        XCTAssertEqual(board.data(forType: NSPasteboard.PasteboardType(UTType.mpeg4Movie.identifier)), second.data)
    }

    @MainActor
    func testGeneratedMediaKeepsMemoryOnlyClipboardOwnershipOutOfCaptureDatabase() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let captureRepository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: root.appendingPathComponent("captures.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: root.appendingPathComponent("blobs")))
        )
        let clipboardRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.generated-media-memory.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let clipboard = ClipboardStore(
            repository: clipboardRepository,
            broker: PasteboardBroker(board: board),
            deskRepository: captureRepository,
            thumbnailService: ThumbnailService(mode: .memoryOnly),
            autoOCRImages: false
        )
        let coordinator = CaptureCoordinator(
            repository: captureRepository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in XCTFail("GIF must retain its animated representation") },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        coordinator.shouldIncludeClipboardScopeOnCopy = { false }
        var mirroredTask: Task<WeaveAsset?, Never>?
        var callbacks = 0
        coordinator.onRecordingHistoryRecorded = { asset, result in
            callbacks += 1
            mirroredTask = Task { @MainActor in
                await clipboard.recordCapturedRecordingInMemory(asset, data: result.data)
            }
        }
        let image = makeSolidCGImage(width: 32, height: 24, r: 0.2, g: 0.4, b: 0.6)
        let gif = try XCTUnwrap(CaptureDiffCurtainEngine.encodeAnimatedGIF(frames: [
            (image: image, delaySeconds: 0.1), (image: image, delaySeconds: 0.1)
        ]))
        let published = await coordinator.publishRecordingOrAnimationBlob(
            data: gif, fileExtension: "gif", kind: .image, titlePrefix: "Generated",
            pixelWidth: 32, pixelHeight: 24, fingerprintPrefix: "capture-generated-memory"
        )
        let capture = try XCTUnwrap(published)
        let pendingMirror = try XCTUnwrap(mirroredTask)
        let mirrored = await pendingMirror.value
        let memoryAsset = try XCTUnwrap(mirrored)
        XCTAssertEqual(callbacks, 1)
        XCTAssertEqual(capture.scopes, [.captureHistory])
        XCTAssertEqual(memoryAsset.scopes, [.clipboardHistory])
        XCTAssertEqual(memoryAsset.id, capture.id)
        let diskClipboard = try await captureRepository.query(AssetQuery(scope: .clipboardHistory))
        let diskDesk = try await captureRepository.query(AssetQuery(scope: .deskResident))
        XCTAssertTrue(diskClipboard.isEmpty)
        XCTAssertTrue(diskDesk.isEmpty)
        guard case .managedBlob(let memoryBlobID, let memoryExt) = memoryAsset.payloadLocation,
              case .managedBlob(let captureBlobID, let captureExt) = capture.payloadLocation else {
            return XCTFail("Each repository must own its own media blob")
        }
        XCTAssertNotEqual(memoryBlobID, captureBlobID)
        let memoryData = try await clipboardRepository.readManagedBlob(id: memoryBlobID, fileExtension: memoryExt)
        XCTAssertEqual(memoryData, gif)
        try await clipboardRepository.clearClipboardHistory()
        let survivingCapture = try await captureRepository.asset(id: capture.id, in: .captureHistory)
        let captureData = try await captureRepository.readManagedBlob(id: captureBlobID, fileExtension: captureExt)
        XCTAssertEqual(survivingCapture?.scopes, [.captureHistory])
        XCTAssertEqual(captureData, gif)
        await clipboardRepository.close()
        await captureRepository.close()
    }

    @MainActor
    func testRecordingCopyFailureKeepsHistoryAndSuccessfulRetryClearsError() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.recording-copy-failure.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        XCTAssertTrue(board.setString("Synthetic previous media clipboard", forType: .string))
        let broker = PasteboardBroker(board: board)
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in XCTFail("Recording copy must use native media bytes") },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        @MainActor final class WriterState {
            var succeeds = false
            var attempts = 0
            var publishedIDs: [UUID] = []
        }
        let writer = WriterState()
        coordinator.recordingPasteboardWriter = { asset, data in
            writer.attempts += 1
            return writer.succeeds && broker.writeBack(asset: asset, blobData: data)
        }
        coordinator.onRecordingHistoryRecorded = { asset, _ in writer.publishedIDs.append(asset.id) }
        let image = makeSolidCGImage(width: 32, height: 24, r: 0.2, g: 0.4, b: 0.6)
        let gif = try XCTUnwrap(CaptureDiffCurtainEngine.encodeAnimatedGIF(frames: [
            (image: image, delaySeconds: 0.1), (image: image, delaySeconds: 0.1)
        ]))
        let result = CaptureRecordingResult(
            format: .gif, data: gif, pixelWidth: 32, pixelHeight: 24,
            durationSeconds: 0.2, frameCount: 2
        )
        let failedCopy = await coordinator.publishFinishedRecording(
            result, sourceBundleID: nil, lifecycleGeneration: coordinator.lifecycleGeneration
        )
        let saved = try XCTUnwrap(failedCopy)
        XCTAssertEqual(saved.scopes, [.captureHistory, .clipboardHistory])
        XCTAssertEqual(writer.attempts, 1, "History notification must not retry a failed system clipboard write")
        XCTAssertEqual(writer.publishedIDs, [saved.id])
        XCTAssertEqual(coordinator.lastErrorMessage, "capture.copy.failed")
        XCTAssertEqual(board.string(forType: .string), "Synthetic previous media clipboard")
        guard case .managedBlob(let blobID, let ext) = saved.payloadLocation else {
            return XCTFail("A failed system copy must still preserve the completed recording")
        }
        let storedBytes = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
        XCTAssertEqual(storedBytes, gif)

        writer.succeeds = true
        let retry = await coordinator.publishFinishedRecording(
            result, sourceBundleID: nil, lifecycleGeneration: coordinator.lifecycleGeneration
        )
        XCTAssertEqual(retry?.id, saved.id, "Retry must restore the same result without duplicating history")
        XCTAssertEqual(writer.attempts, 2)
        XCTAssertEqual(writer.publishedIDs, [saved.id, saved.id])
        XCTAssertNil(coordinator.lastErrorMessage)
        XCTAssertEqual(board.data(forType: NSPasteboard.PasteboardType(UTType.gif.identifier)), gif)
        let captures = try await repository.query(AssetQuery(scope: .captureHistory))
        XCTAssertEqual(captures.count, 1)
        await repository.close()
    }

    @MainActor
    func testRecordingMemoryClipboardMirrorPreservesNameAndClearsIndependentlyOfCaptureHistory() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let captureRepository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: root.appendingPathComponent("captures.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: root.appendingPathComponent("blobs")))
        )
        let clipboardRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.recording-memory.\(UUID().uuidString)"))
        let clipboard = ClipboardStore(
            repository: clipboardRepository,
            broker: PasteboardBroker(board: board),
            deskRepository: captureRepository,
            thumbnailService: ThumbnailService(mode: .memoryOnly),
            autoOCRImages: false
        )
        let coordinator = CaptureCoordinator(
            repository: captureRepository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        coordinator.filenameTemplate = "Memory-{width}x{height}"
        coordinator.shouldIncludeClipboardScopeOnCopy = { false }
        let image = makeSolidCGImage(width: 64, height: 48, r: 0.2, g: 0.4, b: 0.6)
        let gif = try XCTUnwrap(CaptureDiffCurtainEngine.encodeAnimatedGIF(frames: [(image: image, delaySeconds: 0.1)]))
        let fixtures: [(CaptureRecordingFormat, Data)] = [
            (.mp4, Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70])),
            (.gif, gif)
        ]

        for (format, data) in fixtures {
            let result = CaptureRecordingResult(
                format: format, data: data, pixelWidth: 64, pixelHeight: 48,
                durationSeconds: 1, frameCount: 1
            )
            let published = await coordinator.publishFinishedRecording(
                result, sourceBundleID: "org.example.Source", lifecycleGeneration: coordinator.lifecycleGeneration
            )
            let capture = try XCTUnwrap(published)
            let mirrored = await clipboard.recordCapturedRecordingInMemory(capture, data: data)
            let memoryItem = try XCTUnwrap(mirrored)
            XCTAssertEqual(capture.scopes, [.captureHistory])
            XCTAssertEqual(memoryItem.scopes, [.clipboardHistory])
            XCTAssertEqual(memoryItem.id, capture.id)
            XCTAssertEqual(memoryItem.preferredDisplayTitle, "Memory-64x48.\(format.fileExtension)")
            XCTAssertEqual(memoryItem.sourceBundleID, capture.sourceBundleID)
            guard case .managedBlob(let captureBlobID, let captureExtension) = capture.payloadLocation,
                  case .managedBlob(let memoryBlobID, let memoryExtension) = memoryItem.payloadLocation else {
                return XCTFail("Both repositories must own their recording payload")
            }
            XCTAssertNotEqual(memoryBlobID, captureBlobID)
            let memoryBytes = try await clipboardRepository.readManagedBlob(id: memoryBlobID, fileExtension: memoryExtension)
            XCTAssertEqual(memoryBytes, data)

            try await clipboardRepository.clearClipboardHistory()
            let remainingClipboard = try await clipboardRepository.query(AssetQuery(scope: .clipboardHistory))
            let persistentClipboard = try await captureRepository.query(AssetQuery(scope: .clipboardHistory))
            let deskItems = try await captureRepository.query(AssetQuery(scope: .deskResident))
            let survivingCapture = try await captureRepository.asset(id: capture.id, in: .captureHistory)
            let survivingBytes = try await captureRepository.readManagedBlob(id: captureBlobID, fileExtension: captureExtension)
            XCTAssertTrue(remainingClipboard.isEmpty)
            XCTAssertTrue(persistentClipboard.isEmpty)
            XCTAssertTrue(deskItems.isEmpty)
            XCTAssertEqual(survivingCapture?.preferredDisplayTitle, capture.preferredDisplayTitle)
            XCTAssertEqual(survivingBytes, data)
        }
        await clipboardRepository.close()
        await captureRepository.close()
    }

    /// Regression test ensuring background OCR metadata indexing never invalidates capture thumbnails,
    /// seeded capture thumbnails survive reloads in DeskStore & ClipboardStore, and Golden Weft prewarms
    /// the newest trailing items on the right (not only the oldest leading items) when > 12 assets exist.
    @MainActor
    func testCaptureThumbnailsSurviveBackgroundOCRAndWeftPrewarmsNewestTrailingItem() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let deskStore = DeskStore(
            repository: repo,
            taskEngine: TaskEngine(),
            thumbnailService: ThumbnailService(mode: .memoryOnly)
        )
        let clipboardStore = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: NSPasteboard(name: NSPasteboard.Name("com.weavepivot.test.weft-thumb.\(UUID().uuidString)"))),
            settings: UserSettings(),
            thumbnailService: ThumbnailService(mode: .memoryOnly),
            autoOCRImages: false
        )

        // 1. Seeded thumbnail survives DeskStore & ClipboardStore reloads without being pruned
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 120 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.44, blue: 0.38, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        let cg = try XCTUnwrap(ctx.makeImage())
        let png = try SystemScreenCaptureBroker.encodeImage(from: cg, format: .png)
        let asset = WeaveAsset(
            kind: .image,
            scopes: [.captureHistory, .clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "capture-png:seed-\(UUID().uuidString)",
            sourceBundleID: "com.apple.TextEdit",
            byteCount: Int64(png.count)
        )
        let published = try await repo.publishManagedAssets([
            .init(asset: asset, title: "Seeded Capture", searchText: "Seeded Capture", blobData: png)
        ])
        let stored = try XCTUnwrap(published.first)
        let thumb = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        deskStore.seedThumbnail(for: stored.id, image: thumb)
        clipboardStore.seedThumbnail(for: stored.id, image: thumb)
        await deskStore.reload()
        await clipboardStore.reload()
        XCTAssertNotNil(deskStore.thumbnails[stored.id], "Seeded capture thumbnail must survive DeskStore.reload()")
        XCTAssertNotNil(clipboardStore.thumbnails[stored.id], "Seeded capture thumbnail must survive ClipboardStore.reload()")

        // 2. Background OCR metadata indexing notifies `onAssetMetadataIndexed`, NOT pixel-changing `onAssetUpdated`
        var pixelUpdatedIDs: [UUID] = []
        var metadataIndexedIDs: [UUID] = []
        let coordinator = CaptureCoordinator(
            repository: repo,
            taskEngine: TaskEngine(),
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        coordinator.onAssetUpdated = { pixelUpdatedIDs.append($0.id) }
        let indexed = expectation(description: "OCR metadata callback preserves seeded thumbnails")
        coordinator.onAssetMetadataIndexed = {
            metadataIndexedIDs.append($0.id)
            indexed.fulfill()
        }
        coordinator.analyzeCaptureImage = { _ in
            CaptureVisionAnalysisResult(cleanedFullText: "Synthetic capture search text")
        }
        defer { coordinator.shutDown() }
        coordinator.autoIndexCapturesInBackground = true
        coordinator.indexCaptureAssetInBackground(asset: stored, renderedImage: cg)
        await fulfillment(of: [indexed], timeout: 3)
        XCTAssertEqual(pixelUpdatedIDs, [], "Background OCR indexing must NOT trigger pixel-invalidating onAssetUpdated")
        XCTAssertEqual(metadataIndexedIDs, [stored.id], "Background OCR indexing must notify onAssetMetadataIndexed")

        // 3. Golden Weft with > 12 image assets must prewarm BOTH pinned leading items AND newest trailing items
        let now = Date()
        var assets: [WeaveAsset] = []
        for idx in 0..<20 {
            assets.append(
                WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "capture-png:weft-\(idx)-\(UUID().uuidString)",
                    isPinned: idx == 0,
                    updatedAt: now.addingTimeInterval(TimeInterval(idx * 10))
                )
            )
        }
        let newestID = try XCTUnwrap(assets.last?.id)
        let pinnedID = try XCTUnwrap(assets.first?.id)
        let weftHost = WeaveWeftHost()
        var requestedIDs: [UUID] = []
        weftHost.requestThumbnail = { requestedIDs.append($0.id) }
        weftHost.updateAssets(assets)
        XCTAssertTrue(requestedIDs.contains(pinnedID), "Weft must prewarm pinned leading item")
        XCTAssertTrue(requestedIDs.contains(newestID), "Weft must prewarm newest trailing item on the right")
    }

    @MainActor
    func testLiveCaptureWindowRestoreUsesWeakRefsAndNeverResurrectsMistClosedOrClosedShellWindows() async throws {
        _ = NSApplication.shared
        let controller = ApplicationController(automated: true)
        controller.windows.contentViewControllerFactory = { _ in
            let content = NSViewController()
            content.view = NSView()
            return content
        }
        controller.launch()
        defer { controller.cleanUp() }

        controller.apply(.openHub)
        controller.apply(.openSettings)
        let hubWindow = try XCTUnwrap(controller.windows.hub)
        let settingsWindow = try XCTUnwrap(controller.windows.settings)
        XCTAssertTrue(hubWindow.isVisible)
        XCTAssertTrue(settingsWindow.isVisible)

        let sampleData = Data("live capture mist window test".utf8)
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("live capture mist window test"),
            contentFingerprint: "live-capture-mist-\(UUID().uuidString)",
            byteCount: Int64(sampleData.count)
        )
        _ = try await controller.clipboardStore.repository.upsert(asset)
        await controller.clipboardStore.reload()

        controller.assetWindows.show(
            asset,
            scope: .clipboardHistory,
            repository: controller.clipboardStore.repository,
            controller: controller
        )
        var assetWindow: AssetImageWindow?
        for _ in 0..<50 {
            if let found = (NSApp?.orderedWindows ?? []).compactMap({ $0 as? AssetImageWindow }).first(where: { $0.isVisible }) {
                assetWindow = found
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        let openedAssetWindow = try XCTUnwrap(assetWindow)
        weak let weakAssetWindow = openedAssetWindow
        XCTAssertTrue(controller.assetWindows.isActiveWindow(openedAssetWindow))

        let restore = try XCTUnwrap(controller.captureCoordinator.suspendWindowsForLiveCapture?())
        XCTAssertFalse(hubWindow.isVisible)
        XCTAssertFalse(settingsWindow.isVisible)
        XCTAssertFalse(openedAssetWindow.isVisible)

        // During capture, enable Mist Shield (closes asset window) and close Settings window.
        controller.setMistEnabled(true)
        controller.apply(.closeSettings)
        XCTAssertFalse(controller.canRestoreSuspendedCaptureWindow(openedAssetWindow))
        XCTAssertFalse(controller.canRestoreSuspendedCaptureWindow(settingsWindow))
        XCTAssertTrue(controller.canRestoreSuspendedCaptureWindow(hubWindow))

        restore()
        XCTAssertTrue(hubWindow.isVisible, "Still-open Hub window must be restored after capture")
        XCTAssertFalse(settingsWindow.isVisible, "Settings window closed during capture must not resurrect")
        XCTAssertFalse(openedAssetWindow.isVisible, "Asset window closed by Mist Shield must not resurrect")
        XCTAssertNil(weakAssetWindow?.contentViewController)
    }

    func testQuickRecorderPipelineResumeForcedFrameHostClockAnchorAndAudioValidation() async throws {
        // 1. Host clock origin stays anchored instead of folding 80ms callback delivery latency into sourcePTSOrigin.
        let anchoredStartUptime = 100.0
        let anchoredHostTime = CMTime(seconds: 500.0, preferredTimescale: 60_000)
        let gifPipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10),
            width: 320,
            height: 240,
            startUptime: anchoredStartUptime,
            nowUptime: anchoredStartUptime,
            hostClockTime: anchoredHostTime
        ) { _ in }
        defer { gifPipeline.abortSync() }

        gifPipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 500.02), type: .screen, effectiveTime: 0.10)
        gifPipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 500.22), type: .screen, effectiveTime: 0.25)
        gifPipeline.endCapture(at: 0.40)
        let rawGifResult = await gifPipeline.finish(totalElapsed: 0.40)
        let gifResult = try XCTUnwrap(rawGifResult)
        let gifSource = try XCTUnwrap(CGImageSourceCreateWithData(gifResult.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(gifSource), 2)
        let props = CGImageSourceCopyPropertiesAtIndex(gifSource, 0, nil) as? [CFString: Any]
        let gifDict = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let firstDelay = try XCTUnwrap(gifDict?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
        XCTAssertEqual(firstDelay, 0.20, accuracy: 0.015)

        // 2. Resume forced frame advances by >= 1/60000s (never dropped), and pre-video audio is discarded.
        let started = ProcessInfo.processInfo.systemUptime
        let hostNow = CMClockGetTime(CMClockGetHostTimeClock())
        let firstFrame = expectation(description: "Writer accepts the first video frame")
        let pauseFrame = expectation(description: "Writer accepts the pause boundary frame")
        let resumeFrame = expectation(description: "Writer accepts the forced resume frame")
        let mp4Pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .mp4, fps: 20, capturesSystemAudio: true, showsClickRipples: false, showsKeystrokes: false),
            width: 320,
            height: 240,
            startUptime: started,
            nowUptime: started,
            hostClockTime: hostNow
        ) { count in
            switch count {
            case 1: firstFrame.fulfill()
            case 2: pauseFrame.fulfill()
            case 3: resumeFrame.fulfill()
            default: break
            }
        }
        defer { mp4Pipeline.abortSync() }
        try mp4Pipeline.prepareMP4WriterIfNeeded()

        mp4Pipeline.enqueueSampleBuffer(try makeRecordingAudioSample(at: hostNow.seconds), type: .audio, effectiveTime: 0.01)
        mp4Pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: hostNow.seconds + 0.05), type: .screen, effectiveTime: 0.06)
        // Wait for first video frame to start session, then verify audio earlier than firstVideoPTS is rejected.
        guard await XCTWaiter.fulfillment(of: [firstFrame], timeout: 5) == .completed else {
            return XCTFail("No initial video frame was accepted")
        }
        // The synthetic first frame uses a PTS 50 ms after the recording's host-clock origin.
        try await Task.sleep(for: .milliseconds(60))
        mp4Pipeline.enqueueSampleBuffer(try makeRecordingAudioSample(at: hostNow.seconds + 0.01), type: .audio, effectiveTime: 0.08)
        mp4Pipeline.setPaused(true)
        guard await XCTWaiter.fulfillment(of: [pauseFrame], timeout: 5) == .completed else {
            return XCTFail("No pause boundary frame was accepted")
        }
        let pauseBegan = ProcessInfo.processInfo.systemUptime
        try await Task.sleep(for: .milliseconds(100))
        let pausedSeconds = ProcessInfo.processInfo.systemUptime - pauseBegan
        mp4Pipeline.setPaused(false)
        guard await XCTWaiter.fulfillment(of: [resumeFrame], timeout: 5) == .completed else {
            return XCTFail("Resuming must append a forced frame with monotonic PTS")
        }

        let postResumeEffective = ProcessInfo.processInfo.systemUptime - started + 0.02
        mp4Pipeline.enqueueSampleBuffer(
            try makeRecordingAudioSample(at: hostNow.seconds + postResumeEffective),
            type: .audio,
            effectiveTime: postResumeEffective
        )
        // Keep the resumed frame and the post-resume audio sample inside the exported range.
        try await Task.sleep(for: .milliseconds(120))
        let end = ProcessInfo.processInfo.systemUptime - started
        mp4Pipeline.endCapture(at: end)
        let rawFinishedMP4 = await mp4Pipeline.finish(totalElapsed: end - pausedSeconds)
        let finishedMP4 = try XCTUnwrap(rawFinishedMP4)

        let tmpDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let mp4URL = tmpDir.appendingPathComponent("resume-check.mp4")
        try finishedMP4.data.write(to: mp4URL)
        let asset = AVURLAsset(url: mp4URL)
        let loadedVideoTracks = try await asset.loadTracks(withMediaType: .video)
        let videoTrack = try XCTUnwrap(loadedVideoTracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        )
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var frameCount = 0
        var lastPTS: CMTime?
        while let sample = output.copyNextSampleBuffer() {
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            if let lastPTS { XCTAssertGreaterThan(CMTimeCompare(pts, lastPTS), 0) }
            lastPTS = pts
            frameCount += 1
        }
        XCTAssertGreaterThanOrEqual(frameCount, 3)
    }

    @MainActor
    func testQuickRecorderSessionUnexpectedStreamStopCleansUpCoordinatorAndRestoresWindows() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }

        var restored = 0
        coordinator.suspendWindowsForLiveCapture = {
            return { restored += 1 }
        }
        XCTAssertEqual(coordinator.beginQuickRecording(), .selecting)

        let recorder = CaptureQuickRecorderSession(options: CaptureRecordingOptions())
        recorder.hudState.isRecording = true
        coordinator.activeRecorderSession = recorder
        coordinator.installUnexpectedStopHandler(on: recorder, generation: coordinator.captureGeneration)

        let leakedPathError = NSError(
            domain: "SCStreamErrorDomain",
            code: -3800,
            userInfo: [NSLocalizedDescriptionKey: "Stream stopped for /Users/alice/secret.txt"]
        )
        recorder.handleStreamDidStopWithError(leakedPathError)

        XCTAssertFalse(recorder.isActive)
        XCTAssertNil(coordinator.activeRecorderSession)
        XCTAssertEqual(restored, 1)
        XCTAssertEqual(coordinator.session.phase, .idle)
        XCTAssertEqual(coordinator.lastErrorMessage?.contains("alice"), false)
        XCTAssertTrue(coordinator.lastErrorMessage?.contains(LogRedactor.redactedHomeToken) ?? false)
        await repository.close()
    }

    @MainActor
    func testCaptureCoordinatorLastRecordingResultClearedOnCancelShutdownAndMist() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        let sampleResult = CaptureRecordingResult(
            format: .mp4,
            data: Data([0x00, 0x00, 0x00, 0x18]),
            pixelWidth: 64,
            pixelHeight: 48,
            durationSeconds: 1.0,
            frameCount: 10
        )

        coordinator.lastRecordingResult = sampleResult
        coordinator.cancelOrDismiss()
        XCTAssertNil(coordinator.lastRecordingResult)

        coordinator.lastRecordingResult = sampleResult
        coordinator.shutDown()
        XCTAssertNil(coordinator.lastRecordingResult)

        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }
        controller.captureCoordinator.lastRecordingResult = sampleResult
        controller.setMistEnabled(true)
        XCTAssertNil(controller.captureCoordinator.lastRecordingResult)
        await repository.close()
    }

    @MainActor
    func testCaptureCoordinatorAsyncGenerationRacesAndSavePanelUsesLifecycleGeneration() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        let image = makeSolidCGImage(width: 48, height: 48, r: 0.3, g: 0.5, b: 0.7)
        let pngData = try XCTUnwrap(SystemScreenCaptureBroker.encodePNG(from: image))
        let region = CaptureRegion(
            displayID: 1,
            globalPointsRect: CGRect(x: 0, y: 0, width: 48, height: 48),
            displayLocalSourceRect: CGRect(x: 0, y: 0, width: 48, height: 48),
            pixelWidth: 48,
            pixelHeight: 48,
            backingScaleFactor: 1
        )
        let output = CaptureOutput(region: region, pngData: pngData, cgImage: image, format: .png)

        let oldCollection = coordinator.queueCompletedCapture(output, tracksCollection: true)
        XCTAssertNotNil(coordinator.completedCollectionID)
        coordinator.cancelTransientCaptureSession()
        XCTAssertNil(coordinator.completedCollectionID)

        let newTask = Task<WeaveAsset?, Never> { nil }
        coordinator.collectionTask = newTask
        _ = await oldCollection.value
        XCTAssertNotNil(coordinator.collectionTask, "Stale completed collection must not nil out newer collectionTask")

        // Repeated background indexing for same assetID retains newer task entry in backgroundIndexTasks.
        let queuedAsset = await coordinator.queueCompletedCapture(output).value
        let asset = try XCTUnwrap(queuedAsset)
        coordinator.autoIndexCapturesInBackground = true
        coordinator.indexCaptureAssetInBackground(asset: asset, renderedImage: image)
        let firstID = coordinator.backgroundIndexTasks[asset.id]?.id
        coordinator.indexCaptureAssetInBackground(asset: asset, renderedImage: image)
        let secondID = coordinator.backgroundIndexTasks[asset.id]?.id
        XCTAssertNotNil(firstID)
        XCTAssertNotNil(secondID)
        XCTAssertNotEqual(firstID, secondID)

        var updatedCount = 0
        coordinator.onAssetUpdated = { _ in updatedCount += 1 }
        coordinator.shutDown()
        XCTAssertTrue(coordinator.backgroundIndexTasks.isEmpty)
        let loadedProject = await coordinator.loadEditableProject(for: asset)
        let savedProject = await coordinator.saveEditableProject(for: asset, originalImage: image, document: CaptureAnnotationDocument())
        let revertedProject = await coordinator.revertAssetToOriginal(asset)
        XCTAssertNil(loadedProject)
        XCTAssertNil(savedProject)
        XCTAssertNil(revertedProject)
        XCTAssertEqual(updatedCount, 0)
        await repository.close()
    }

    @MainActor
    func testCaptureBrokerWindowRectQuartzToAppKitAndOwnWindowExclusion() {
        let converted = SystemScreenCaptureBroker.appKitGlobalRect(
            fromQuartzRect: CGRect(x: 120, y: 80, width: 400, height: 300),
            primaryDisplayHeight: 1080
        )
        XCTAssertEqual(converted, CGRect(x: 120, y: 700, width: 400, height: 300))

        XCTAssertTrue(
            SystemScreenCaptureBroker.excludesOwnWindow(
                windowID: 42, ownerPID: 100, currentPID: 100, includingOwnWindowIDs: []
            )
        )
        XCTAssertFalse(
            SystemScreenCaptureBroker.excludesOwnWindow(
                windowID: 42, ownerPID: 100, currentPID: 100, includingOwnWindowIDs: [42]
            )
        )

        let hudPanel = CaptureRecordingHUDPanel(
            state: CaptureRecordingHUDState(),
            localize: { $0 },
            onTogglePause: {},
            onStop: {},
            onCancel: {}
        )
        defer { hudPanel.orderOut(nil) }
        XCTAssertEqual(hudPanel.contentView?.acceptsFirstMouse(for: nil), true)
    }

    @MainActor
    func testManagedMP4PasteboardWriteIncludesReadOnlyFileURLInPersistentModeOnly() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let board = NSPasteboard(name: .init("com.weavepivot.test.mp4-pasteboard.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }

        let persistentRepo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: root.appendingPathComponent("library.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: root.appendingPathComponent("blobs")))
        )
        let deskRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let stagingDir = root.appendingPathComponent("staging", isDirectory: true)
        let mp4Bytes = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x6D, 0x70, 0x34, 0x32])
        let blobID = UUID()
        let mp4Asset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "mp4"),
            contentFingerprint: "mp4-paste-\(UUID().uuidString)",
            byteCount: Int64(mp4Bytes.count),
            customAlias: "Clip.mp4"
        )
        let publishedPersistent = try await persistentRepo.publishManagedAssets([
            .init(asset: mp4Asset, title: "Clip.mp4", searchText: "Clip mp4", blobData: mp4Bytes)
        ])
        let storedPersistent = try XCTUnwrap(publishedPersistent.first)

        let store = ClipboardStore(
            repository: persistentRepo,
            broker: PasteboardBroker(board: board),
            deskRepository: deskRepo,
            thumbnailService: ThumbnailService(mode: .memoryOnly),
            autoOCRImages: false
        )
        let stagedURL = await ClipboardDragProviderFactory.stageReadOnlyManagedFile(
            mp4Bytes,
            id: blobID,
            fileExtension: "mp4",
            directory: stagingDir,
            generation: ClipboardDragProviderFactory.stagingGeneration(for: stagingDir)
        )
        let resolvedURL = try XCTUnwrap(stagedURL)
        defer { try? FileManager.default.removeItem(at: resolvedURL) }
        var info = stat()
        XCTAssertEqual(lstat(resolvedURL.path, &info), 0)
        XCTAssertEqual(info.st_mode & 0o777, 0o400)

        let wrotePersistent = store.broker.writeBack(
            asset: storedPersistent,
            blobData: mp4Bytes,
            managedFileURL: resolvedURL
        )
        XCTAssertTrue(wrotePersistent)
        XCTAssertEqual(board.data(forType: NSPasteboard.PasteboardType(UTType.mpeg4Movie.identifier)), mp4Bytes)
        XCTAssertEqual(board.string(forType: .fileURL), resolvedURL.absoluteString)

        // Memory-only writeBack must NOT write .fileURL onto the pasteboard.
        let memoryRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let memoryStore = ClipboardStore(
            repository: memoryRepo,
            broker: PasteboardBroker(board: board),
            deskRepository: deskRepo,
            thumbnailService: ThumbnailService(mode: .memoryOnly),
            autoOCRImages: false
        )
        let publishedMemory = try await memoryRepo.publishManagedAssets([
            .init(asset: mp4Asset, title: "Clip.mp4", searchText: "Clip mp4", blobData: mp4Bytes)
        ])
        let storedMemory = try XCTUnwrap(publishedMemory.first)
        _ = try await memoryStore.writeBack(storedMemory, plainTextOnly: false, canWrite: { true })
        XCTAssertEqual(board.data(forType: NSPasteboard.PasteboardType(UTType.mpeg4Movie.identifier)), mp4Bytes)
        XCTAssertNil(board.string(forType: .fileURL))

        await persistentRepo.close()
        await memoryRepo.close()
        await deskRepo.close()
    }

    func testNonOverwritingExportSupportsSymlinkParentAndENOTSUPFallback() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // 1. Symlinked parent directory exports cleanly without chmodding the user folder.
        let realTargetDir = root.appendingPathComponent("real-target", isDirectory: true)
        try FileManager.default.createDirectory(
            at: realTargetDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o755]
        )
        let symlinkParent = root.appendingPathComponent("linked-folder", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: symlinkParent, withDestinationURL: realTargetDir)

        let symlinkOut = try NonOverwritingExport.publish(
            in: symlinkParent,
            stem: "Shot",
            fileExtension: "png",
            suffixSeparator: " "
        ) { staged in
            try Data("png-bytes".utf8).write(to: staged)
        }
        XCTAssertEqual(symlinkOut.lastPathComponent, "Shot.png")
        XCTAssertEqual(try Data(contentsOf: realTargetDir.appendingPathComponent("Shot.png")), Data("png-bytes".utf8))
        let attrs = try FileManager.default.attributesOfItem(atPath: realTargetDir.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o755)

        // 2. Simulated ENOTSUP (exFAT/SMB) falls back to O_CREAT|O_EXCL copy without overwriting existing files.
        let enotsupDir = root.appendingPathComponent("exfat-like", isDirectory: true)
        try FileManager.default.createDirectory(at: enotsupDir, withIntermediateDirectories: true)
        let existing = enotsupDir.appendingPathComponent("Export.png")
        try Data("ORIGINAL".utf8).write(to: existing)

        let fallbackFile = try NonOverwritingExport.publish(
            in: enotsupDir,
            stem: "Export",
            fileExtension: "png",
            suffixSeparator: " ",
            renameExclusive: { _, _, _, _ in ENOTSUP }
        ) { staged in
            try Data("NEW_COPY".utf8).write(to: staged)
        }
        XCTAssertEqual(fallbackFile.lastPathComponent, "Export 2.png")
        XCTAssertEqual(try Data(contentsOf: existing), Data("ORIGINAL".utf8))
        XCTAssertEqual(try Data(contentsOf: fallbackFile), Data("NEW_COPY".utf8))

        // 3. Simulated ENOTSUP for directory export (SafeZipArchiveService extraction case).
        let existingFolder = enotsupDir.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: existingFolder, withIntermediateDirectories: true)
        try Data("KEEP".utf8).write(to: existingFolder.appendingPathComponent("keep.txt"))

        let fallbackFolder = try NonOverwritingExport.publish(
            in: enotsupDir,
            stem: "Archive",
            fileExtension: "",
            suffixSeparator: "-",
            renameExclusive: { _, _, _, _ in ENOTSUP }
        ) { stagedFolder in
            try FileManager.default.createDirectory(at: stagedFolder, withIntermediateDirectories: false)
            let nested = stagedFolder.appendingPathComponent("nested", isDirectory: true)
            try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
            try Data("EXTRACTED".utf8).write(to: nested.appendingPathComponent("entry.txt"))
        }
        XCTAssertEqual(fallbackFolder.lastPathComponent, "Archive-2")
        XCTAssertEqual(try Data(contentsOf: existingFolder.appendingPathComponent("keep.txt")), Data("KEEP".utf8))
        XCTAssertEqual(
            try Data(contentsOf: fallbackFolder.appendingPathComponent("nested/entry.txt")),
            Data("EXTRACTED".utf8)
        )
    }

    func testRenderMosaicBackdropOntoTransformedMatchesFullRender() throws {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 48, height: 32, bitsPerComponent: 8, bytesPerRow: 48 * 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(red: 0.15, green: 0.45, blue: 0.38, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 24, height: 16))
        ctx.setFillColor(red: 0.85, green: 0.25, blue: 0.18, alpha: 1)
        ctx.fill(CGRect(x: 24, y: 0, width: 24, height: 16))
        ctx.setFillColor(red: 0.20, green: 0.32, blue: 0.82, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 16, width: 24, height: 16))
        ctx.setFillColor(red: 0.92, green: 0.80, blue: 0.22, alpha: 1)
        ctx.fill(CGRect(x: 24, y: 16, width: 24, height: 16))
        let base = try XCTUnwrap(ctx.makeImage())

        var doc = CaptureAnnotationDocument()
        doc.rotateClockwise90()
        doc.append(CaptureAnnotationItem(
            tool: .mosaic,
            startNormalized: CGPoint(x: 0.2, y: 0.2),
            endNormalized: CGPoint(x: 0.7, y: 0.7),
            strokeHex: 0x000000
        ))
        let transformed = doc.transformedBaseImage(from: base)
        let fromPretransformed = try XCTUnwrap(doc.renderMosaicBackdrop(ontoTransformed: transformed))
        let fromBase = try XCTUnwrap(doc.renderMosaicBackdrop(onto: base))
        XCTAssertEqual(fromPretransformed.width, fromBase.width)
        XCTAssertEqual(fromPretransformed.height, fromBase.height)

        func rgbaBytes(of image: CGImage) throws -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
                guard let basePtr = ptr.baseAddress,
                      let checkCtx = CGContext(
                          data: basePtr,
                          width: image.width,
                          height: image.height,
                          bitsPerComponent: 8,
                          bytesPerRow: image.width * 4,
                          space: colorSpace,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                      ) else { return false }
                checkCtx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return true
            }
            XCTAssertTrue(ok)
            return bytes
        }

        let preBytes = try rgbaBytes(of: fromPretransformed)
        let fullBytes = try rgbaBytes(of: fromBase)
        let plainTransformedBytes = try rgbaBytes(of: transformed)
        XCTAssertEqual(preBytes, fullBytes, "Mosaic backdrop from pretransformed image must match full render pixel-for-pixel")
        XCTAssertNotEqual(preBytes, plainTransformedBytes, "Mosaic effect must visibly alter transformed backdrop pixels")
    }

    func testCaptureCanvasTransformPixelSizeMatchesRenderedImageAndHandles48MP() throws {
        let base = makeSolidCGImage(width: 120, height: 80, r: 0.3, g: 0.6, b: 0.5)
        let variants: [CaptureCanvasTransform] = [
            CaptureCanvasTransform(),
            CaptureCanvasTransform(quarterTurns: 1),
            CaptureCanvasTransform(quarterTurns: 2),
            CaptureCanvasTransform(quarterTurns: 3),
            CaptureCanvasTransform(flipHorizontal: true, flipVertical: false),
            CaptureCanvasTransform(quarterTurns: 1, flipHorizontal: true, flipVertical: true),
            CaptureCanvasTransform(cropRectNormalized: CGRect(x: 0.125, y: 0.25, width: 0.5, height: 0.6)),
            CaptureCanvasTransform(
                foldCuts: [CaptureFoldCut(axis: .horizontal, startFraction: 0.3, endFraction: 0.5)],
                quarterTurns: 1
            ),
            CaptureCanvasTransform(
                cropRectNormalized: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.75),
                foldCuts: [
                    CaptureFoldCut(axis: .vertical, startFraction: 0.25, endFraction: 0.45),
                    CaptureFoldCut(axis: .horizontal, startFraction: 0.4, endFraction: 0.6)
                ],
                quarterTurns: 3,
                flipHorizontal: true
            )
        ]

        for variant in variants {
            let rendered = try XCTUnwrap(CaptureAnnotationDocument.applyTransform(variant, to: base))
            let algebraic = variant.transformedPixelSize(width: base.width, height: base.height)
            XCTAssertEqual(algebraic.width, rendered.width)
            XCTAssertEqual(algebraic.height, rendered.height)
        }

        // Tiny boundary image where fold cut cannot shrink below minimum dimensions stays safe and matches applyTransform.
        let tiny = makeSolidCGImage(width: 4, height: 4, r: 0.2, g: 0.2, b: 0.2)
        let tinyFold = CaptureCanvasTransform(
            foldCuts: [CaptureFoldCut(axis: .horizontal, startFraction: 0.25, endFraction: 0.75)],
            quarterTurns: 1
        )
        let tinyRendered = try XCTUnwrap(CaptureAnnotationDocument.applyTransform(tinyFold, to: tiny))
        let tinyAlg = tinyFold.transformedPixelSize(width: 4, height: 4)
        XCTAssertEqual(tinyAlg.width, tinyRendered.width)
        XCTAssertEqual(tinyAlg.height, tinyRendered.height)
        let zeroAlg = CaptureCanvasTransform(quarterTurns: 1).transformedPixelSize(width: 0, height: 0)
        XCTAssertEqual(zeroAlg.width, 0)
        XCTAssertEqual(zeroAlg.height, 0)

        // 48MP algebraic pixel dimensions (8000x6000) without rasterizing any CGImage.
        let rotated48MP = CaptureCanvasTransform(
            cropRectNormalized: CGRect(x: 0.25, y: 0.0, width: 0.5, height: 0.5),
            quarterTurns: 1
        ).transformedPixelSize(width: 8000, height: 6000)
        XCTAssertEqual(rotated48MP.width, 3000)
        XCTAssertEqual(rotated48MP.height, 4000)
    }

    func testCaptureDetectedBarcodeRejectsEmptyHostURLs() {
        XCTAssertEqual(CaptureDetectedBarcode.classify(payload: "https://:8080"), .plainText)
        XCTAssertEqual(CaptureDetectedBarcode.classify(payload: "https://"), .plainText)
        XCTAssertEqual(CaptureDetectedBarcode.classify(payload: "http:///etc/passwd"), .plainText)
        XCTAssertEqual(CaptureDetectedBarcode.classify(payload: "javascript:alert(1)"), .plainText)
        XCTAssertEqual(
            CaptureDetectedBarcode.classify(payload: "https://primordialweave.dev/docs"),
            .webURL(URL(string: "https://primordialweave.dev/docs")!)
        )
    }

    @MainActor
    func testCaptureCoordinatorMistAndClearBlockInFlightRecordingResultWriteback() async throws {
        @MainActor
        final class MistBox {
            var enabled = false
        }
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let mistBox = MistBox()
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        coordinator.isMistShieldActive = { mistBox.enabled }
        defer { coordinator.shutDown() }

        let image = makeSolidCGImage(width: 32, height: 24, r: 0.1, g: 0.5, b: 0.4)
        let gifData = try XCTUnwrap(CaptureDiffCurtainEngine.encodeAnimatedGIF(
            frames: (0..<4).map { _ in (image: image, delaySeconds: 0.1) }
        ))
        let result = CaptureRecordingResult(
            format: .gif,
            data: gifData,
            pixelWidth: 32,
            pixelHeight: 24,
            durationSeconds: 0.4,
            frameCount: 4
        )

        // 1. Stale generation after clearLastRecordingResult() blocks delayed writeback.
        let initialGen = coordinator.recordingResultGeneration
        coordinator.clearLastRecordingResult()
        XCTAssertEqual(coordinator.recordingResultGeneration, initialGen &+ 1)
        XCTAssertFalse(coordinator.storeLastRecordingResultIfAllowed(result, expectedResultGeneration: initialGen))
        XCTAssertNil(coordinator.lastRecordingResult)

        // 2. Mist shield active blocks both storeLastRecordingResultIfAllowed and trimLastRecording.
        let freshGen = coordinator.recordingResultGeneration
        XCTAssertTrue(coordinator.storeLastRecordingResultIfAllowed(result, expectedResultGeneration: freshGen))
        XCTAssertNotNil(coordinator.lastRecordingResult)

        mistBox.enabled = true
        let blockedTrim = await coordinator.trimLastRecording(
            range: CaptureRecordingTrimRange(startFraction: 0.25, endFraction: 0.75)
        )
        XCTAssertNil(blockedTrim)
        coordinator.clearLastRecordingResult()
        let mistGen = coordinator.recordingResultGeneration
        XCTAssertFalse(coordinator.storeLastRecordingResultIfAllowed(result, expectedResultGeneration: mistGen))
        XCTAssertNil(coordinator.lastRecordingResult)
        await repository.close()
    }
}
