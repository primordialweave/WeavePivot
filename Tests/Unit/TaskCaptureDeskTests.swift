import AppKit
@preconcurrency import AVFoundation
import CoreMedia
import ImageIO
import CoreGraphics
import Foundation
import os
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

final class StubCapturePermissionProvider: ScreenCapturePermissionProviding, @unchecked Sendable {
    var state: PermissionState
    var promptGrantResult: Bool
    var requestedPromptCount = 0
    var openedSettingsCount = 0

    init(state: PermissionState, promptGrantResult: Bool = false) {
        self.state = state
        self.promptGrantResult = promptGrantResult
    }

    func currentPermissionState() -> PermissionState {
        state
    }

    @MainActor
    func requestPermission() -> Bool {
        requestedPromptCount += 1
        if promptGrantResult {
            state = .granted
        }
        return promptGrantResult
    }

    @MainActor
    func openScreenRecordingSettings() {
        openedSettingsCount += 1
    }
}

final class StubRegionCapturer: ScreenRegionCapturing, @unchecked Sendable {
    var capturedRegions: [CaptureRegion] = []
    var shouldThrow: Error?

    func capture(region: CaptureRegion) async throws -> CaptureOutput {
        capturedRegions.append(region)
        if let shouldThrow {
            throw shouldThrow
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let width = max(1, min(64, region.pixelWidth))
        let height = max(1, min(64, region.pixelHeight))
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.145, green: 0.565, blue: 0.431, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = ctx.makeImage()!
        let png = try SystemScreenCaptureBroker.encodePNG(from: image)
        return CaptureOutput(region: region, pngData: png, cgImage: image)
    }
}

actor SuspendedRegionCapturer: ScreenRegionCapturing {
    let started: XCTestExpectation
    var release: CheckedContinuation<Void, Never>?
    var released = false
    private(set) var wasCancelled = false

    init(started: XCTestExpectation) {
        self.started = started
    }

    func capture(region: CaptureRegion) async throws -> CaptureOutput {
        await withCheckedContinuation { continuation in
            if released {
                continuation.resume()
            } else {
                release = continuation
            }
            started.fulfill()
        }
        wasCancelled = Task.isCancelled
        return try await StubRegionCapturer().capture(region: region)
    }

    func finish() {
        released = true
        release?.resume()
        release = nil
    }
}

actor CaptureActionGate {
    let started: XCTestExpectation
    var continuation: CheckedContinuation<Void, Never>?
    var released = false

    init(started: XCTestExpectation) {
        self.started = started
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            if released {
                continuation.resume()
            } else {
                self.continuation = continuation
                started.fulfill()
            }
        }
    }

    func finish() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

struct GatedCaptureOCR: TextRecognizing {
    let gate: CaptureActionGate

    func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
        await gate.wait()
        return "Synthetic capture text"
    }
}

final class TaskCaptureDeskTests: XCTestCase {
    func makeTempDirectory() throws -> URL {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-m4-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: base,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return base
    }

    func testTaskEngineExecutesFailsAndCancelsCleanly() async throws {
        let engine = TaskEngine()
        let outID = UUID()

        let successID = await engine.run(TaskSubmission(kind: "test.ok", isCancellable: true)) { _, report in
            await report(0.5)
            return [outID]
        }
        await engine.awaitCompletion(id: successID)
        let okRecord = await engine.record(id: successID)
        XCTAssertEqual(okRecord?.state, .succeeded)
        XCTAssertEqual(okRecord?.progress, 1.0)
        XCTAssertEqual(okRecord?.outputAssetIDs, [outID])

        enum SampleError: Error { case boom }
        let failID = await engine.run(TaskSubmission(kind: "test.fail", isCancellable: false)) { _, _ in
            throw SampleError.boom
        }
        await engine.awaitCompletion(id: failID)
        let failRecord = await engine.record(id: failID)
        XCTAssertEqual(failRecord?.state, .failed)
        XCTAssertNotNil(failRecord?.errorSummary)

        let cancelID = await engine.run(TaskSubmission(kind: "test.cancel", isCancellable: true)) { _, _ in
            try await Task.sleep(for: .seconds(5))
            return []
        }
        await engine.cancel(id: cancelID)
        await engine.awaitCompletion(id: cancelID)
        let cancelled = await engine.record(id: cancelID)
        XCTAssertEqual(cancelled?.state, .cancelled)

        let active = await engine.activeCount()
        XCTAssertEqual(active, 0)
    }

    func testCaptureGeometryConvertsMultiDisplayAppKitToTopLeftPixelRect() {
        let primary = CaptureDisplayGeometry(
            displayID: 1,
            framePoints: CGRect(x: 0, y: 0, width: 1440, height: 900),
            backingScaleFactor: 2.0
        )
        let secondary = CaptureDisplayGeometry(
            displayID: 2,
            framePoints: CGRect(x: 1440, y: -180, width: 1920, height: 1080),
            backingScaleFactor: 1.0
        )

        let tiny = CaptureSelectionGeometry.resolveRegion(
            globalRect: CGRect(x: 10, y: 10, width: 2, height: 2),
            displays: [primary, secondary]
        )
        XCTAssertEqual(tiny, .failure(.emptySelection))

        let offscreen = CaptureSelectionGeometry.resolveRegion(
            globalRect: CGRect(x: 5000, y: 5000, width: 100, height: 100),
            displays: [primary, secondary]
        )
        XCTAssertEqual(offscreen, .failure(.selectionOutsideDisplay))

        // Select 100x50 pt at AppKit bottom-left (x: 100, y: 200) on primary (height 900).
        // Top in AppKit = 250 -> top-left y = 900 - 250 = 650. Retina 2x -> 200x100 px.
        let primaryResult = CaptureSelectionGeometry.resolveRegion(
            globalRect: CGRect(x: 100, y: 200, width: 100, height: 50),
            displays: [primary, secondary]
        )
        guard case .success(let pRegion) = primaryResult else {
            return XCTFail("Expected primary region match")
        }
        XCTAssertEqual(pRegion.displayID, 1)
        XCTAssertEqual(pRegion.displayLocalSourceRect, CGRect(x: 100, y: 650, width: 100, height: 50))
        XCTAssertEqual(pRegion.pixelWidth, 200)
        XCTAssertEqual(pRegion.pixelHeight, 100)

        // Select on secondary display: global (x: 1540, y: 0, width: 200, height: 100).
        // Secondary maxY = -180 + 1080 = 900, minX = 1440. Local x = 100, local y = 900 - 100 = 800.
        let secondaryResult = CaptureSelectionGeometry.resolveRegion(
            globalRect: CGRect(x: 1540, y: 0, width: 200, height: 100),
            displays: [primary, secondary]
        )
        guard case .success(let sRegion) = secondaryResult else {
            return XCTFail("Expected secondary region match")
        }
        XCTAssertEqual(sRegion.displayID, 2)
        XCTAssertEqual(sRegion.displayLocalSourceRect, CGRect(x: 100, y: 800, width: 200, height: 100))
        XCTAssertEqual(sRegion.pixelWidth, 200)
        XCTAssertEqual(sRegion.pixelHeight, 100)
    }

    @MainActor
    func testCaptureCoordinatorPermissionDeactivationAndCollectToDesk() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let permissions = StubCapturePermissionProvider(state: .notDetermined)
        let capturer = StubRegionCapturer()
        let coordinator = CaptureCoordinator(
            repository: repo,
            permissionProvider: permissions,
            capturer: capturer,
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )

        let phase = coordinator.beginInteractiveCapture()
        XCTAssertEqual(phase, .permissionRequired)
        XCTAssertTrue(coordinator.hasActiveOverlays)
        XCTAssertEqual(capturer.capturedRegions.count, 0)

        let plugin = CapturePlugin(coordinator: coordinator)
        let context = PluginContext(
            pluginID: CapturePlugin.pluginID,
            grantedCapabilities: [.screenCapture, .assetStoreReadWrite, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
        )
        try await plugin.activate(context: context)
        await plugin.deactivate()
        XCTAssertFalse(coordinator.hasActiveOverlays)
        XCTAssertEqual(coordinator.session.phase, .idle)

        // Grant permission and run selection -> preview -> Collect to Desk.
        permissions.state = .granted
        XCTAssertEqual(coordinator.beginInteractiveCapture(), .idle)
        try await plugin.activate(context: context)
        let display = CaptureDisplayGeometry(
            displayID: 1,
            framePoints: CGRect(x: 0, y: 0, width: 1440, height: 900),
            backingScaleFactor: 2.0
        )
        await coordinator.completeSelection(
            globalRect: CGRect(x: 20, y: 20, width: 40, height: 30),
            displays: [display]
        )
        XCTAssertEqual(capturer.capturedRegions.count, 1)
        if case .previewing(let region) = coordinator.session.phase {
            XCTAssertEqual(region.pixelWidth, 80)
            XCTAssertEqual(region.pixelHeight, 60)
        } else {
            XCTFail("Expected previewing phase after capture")
        }

        let collected = await coordinator.collectLastCaptureToDesk()
        XCTAssertNotNil(collected)
        XCTAssertFalse(coordinator.hasActiveOverlays)
        let deskItems = try await repo.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(deskItems.count, 1)
        XCTAssertEqual(deskItems.first?.kind, .image)
    }

    @MainActor
    func testCaptureShutdownCancelsUncooperativeBrokerWithoutPublishing() async throws {
        let display = CaptureDisplayGeometry(
            displayID: 1,
            framePoints: CGRect(x: 0, y: 0, width: 1440, height: 900),
            backingScaleFactor: 2.0
        )

        for autoHang in [false, true] {
            let blobStore = try ManagedBlobStore(mode: .memoryOnly)
            let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
            let started = expectation(description: "Capture enters the broker before shutdown, auto-hang \(autoHang)")
            let capturer = SuspendedRegionCapturer(started: started)
            var clipboardWrites = 0
            var collections = 0
            let coordinator = CaptureCoordinator(
                repository: repo,
                permissionProvider: StubCapturePermissionProvider(state: .granted),
                capturer: capturer,
                pasteboardWriter: { _, _ in clipboardWrites += 1 },
                presentsOverlays: false
            )
            coordinator.onAssetCollected = { _, _ in collections += 1 }
            coordinator.autoHangToWeft = autoHang
            XCTAssertEqual(coordinator.beginInteractiveCapture(), .selecting)
            let work = Task {
                await coordinator.completeSelection(
                    globalRect: CGRect(x: 20, y: 20, width: 40, height: 30),
                    displays: [display]
                )
            }

            await fulfillment(of: [started], timeout: 3)
            coordinator.shutDown()
            await capturer.finish()
            await work.value

            let brokerWasCancelled = await capturer.wasCancelled
            let deskItems = try await repo.query(AssetQuery(scope: .deskResident))
            XCTAssertTrue(brokerWasCancelled)
            XCTAssertTrue(deskItems.isEmpty)
            XCTAssertEqual(coordinator.session.phase, .idle)
            XCTAssertFalse(coordinator.hasActiveOverlays)
            XCTAssertNil(coordinator.lastOutput)
            XCTAssertNil(coordinator.lastErrorMessage)
            XCTAssertEqual(clipboardWrites, 0)
            XCTAssertEqual(collections, 0)
        }
    }

    @MainActor
    func testSupersededCaptureDoesNotOverwriteNewSelectionOrPreview() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let started = expectation(description: "Capture enters the broker before a second selection")
        started.assertForOverFulfill = false
        let capturer = SuspendedRegionCapturer(started: started)
        let coordinator = CaptureCoordinator(
            repository: repo,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: capturer,
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        let display = CaptureDisplayGeometry(
            displayID: 1,
            framePoints: CGRect(x: 0, y: 0, width: 1440, height: 900),
            backingScaleFactor: 2.0
        )
        XCTAssertEqual(coordinator.beginInteractiveCapture(), .selecting)
        let priorWork = Task {
            await coordinator.completeSelection(
                globalRect: CGRect(x: 20, y: 20, width: 40, height: 30),
                displays: [display]
            )
        }
        await fulfillment(of: [started], timeout: 3)
        XCTAssertEqual(coordinator.beginInteractiveCapture(), .selecting)
        await capturer.finish()
        await priorWork.value
        XCTAssertEqual(coordinator.session.phase, .selecting)
        XCTAssertTrue(coordinator.hasActiveOverlays)
        XCTAssertNil(coordinator.lastOutput)

        let latestSelection = CGRect(x: 60, y: 40, width: 20, height: 10)
        await coordinator.completeSelection(globalRect: latestSelection, displays: [display])
        XCTAssertEqual(coordinator.lastOutput?.region.globalPointsRect, latestSelection)
        coordinator.cancelOrDismiss()
        XCTAssertEqual(coordinator.session.phase, .idle)
        XCTAssertFalse(coordinator.hasActiveOverlays)
        XCTAssertNil(coordinator.lastOutput)
    }

    @MainActor
    func testCaptureCollectionFailurePreservesPreviewForRetry() async throws {
        let initialBlobStore = try ManagedBlobStore(mode: .memoryOnly)
        let initialRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: initialBlobStore)
        let coordinator = CaptureCoordinator(
            repository: initialRepo,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        coordinator.autoIndexCapturesInBackground = false
        let display = CaptureDisplayGeometry(
            displayID: 1,
            framePoints: CGRect(x: 0, y: 0, width: 1440, height: 900),
            backingScaleFactor: 2.0
        )
        await coordinator.completeSelection(globalRect: CGRect(x: 20, y: 20, width: 40, height: 30), displays: [display])
        let previewPhase = coordinator.session.phase
        let originalPNG = try XCTUnwrap(coordinator.lastOutput?.pngData)
        let completedAssets = try await initialRepo.query(AssetQuery(scope: .captureHistory))
        let completedAsset = try XCTUnwrap(completedAssets.first)
        XCTAssertEqual(completedAssets.count, 1)
        XCTAssertEqual(completedAsset.scopes, [.captureHistory, .clipboardHistory])
        let bytesBeforeFailure = try await initialBlobStore.totalManagedBytes()
        XCTAssertEqual(bytesBeforeFailure, Int64(originalPNG.count))
        guard case .managedBlob(let originalBlobID, let originalExtension) = completedAsset.payloadLocation else {
            return XCTFail("Completed capture must already own the preview bytes")
        }
        await initialRepo.close()

        let failed = await coordinator.collectLastCaptureToDesk()
        XCTAssertNil(failed)
        XCTAssertEqual(coordinator.session.phase, previewPhase)
        XCTAssertEqual(coordinator.lastOutput?.pngData, originalPNG)
        XCTAssertTrue(coordinator.hasActiveOverlays)
        XCTAssertNotNil(coordinator.lastErrorMessage)
        let stagedBytes = try await initialBlobStore.totalManagedBytes()
        XCTAssertEqual(stagedBytes, bytesBeforeFailure, "Failed collection must not leak another staged payload")
        let retainedBytes = try await initialBlobStore.readBlob(id: originalBlobID, fileExtension: originalExtension)
        XCTAssertEqual(retainedBytes, originalPNG, "The failure must preserve the automatically saved capture")

        let retryBlobStore = try ManagedBlobStore(mode: .memoryOnly)
        let retryRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: retryBlobStore)
        coordinator.replaceRepository(retryRepo)
        let retry = await coordinator.collectLastCaptureToDesk()
        XCTAssertNotNil(retry)
        XCTAssertFalse(coordinator.hasActiveOverlays)
        XCTAssertNil(coordinator.lastErrorMessage)
    }

    @MainActor
    func testCaptureShutdownSuppressesOCRCopyEvenAfterReactivation() async throws {
        let started = expectation(description: "Recognition is running")
        let gate = CaptureActionGate(started: started)
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let engine = TaskEngine()
        var copiedText: [String] = []
        var deliveredText: [String] = []
        let coordinator = CaptureCoordinator(
            repository: repo,
            taskEngine: engine,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            textRecognizer: GatedCaptureOCR(gate: gate),
            pasteboardWriter: { _, _ in },
            textPasteboardWriter: { copiedText.append($0) },
            presentsOverlays: false
        )
        coordinator.onTextExtracted = { deliveredText.append($0) }
        let screen = CaptureDisplayGeometry(
            displayID: 1, framePoints: CGRect(x: 0, y: 0, width: 1440, height: 900), backingScaleFactor: 1
        )
        let selection = CGRect(x: 20, y: 20, width: 40, height: 30)
        await coordinator.completeSelection(globalRect: selection, displays: [screen])
        let scheduled = await coordinator.extractTextFromLastCapture()
        let id = try XCTUnwrap(scheduled)

        await fulfillment(of: [started], timeout: 3)
        coordinator.shutDown()
        coordinator.resumeCaptureActions()
        await gate.finish()
        await engine.awaitCompletion(id: id)
        let cancelled = await engine.record(id: id)
        XCTAssertEqual(cancelled?.state, .cancelled)
        XCTAssertTrue(copiedText.isEmpty)
        XCTAssertTrue(deliveredText.isEmpty)

        await coordinator.completeSelection(globalRect: selection, displays: [screen])
        let fresh = await coordinator.extractTextFromLastCapture()
        let freshID = try XCTUnwrap(fresh)
        await engine.awaitCompletion(id: freshID)
        XCTAssertEqual(copiedText, ["Synthetic capture text"])
        XCTAssertEqual(deliveredText, copiedText)
    }

    @MainActor
    func testCaptureShutdownDoesNotRestorePinFromPendingRead() async throws {
        let started = expectation(description: "Historical pin read is suspended")
        let gate = CaptureActionGate(started: started)
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let coordinator = CaptureCoordinator(repository: repo, permissionProvider: StubCapturePermissionProvider(state: .granted), pasteboardWriter: { _, _ in }, presentsOverlays: false)
        let region = CaptureRegion(
            displayID: 1, globalPointsRect: CGRect(x: 0, y: 0, width: 8, height: 8),
            displayLocalSourceRect: CGRect(x: 0, y: 0, width: 8, height: 8),
            pixelWidth: 8, pixelHeight: 8, backingScaleFactor: 1
        )
        let pngData = try await StubRegionCapturer().capture(region: region).pngData
        let blobID = UUID()
        _ = try await repo.storeManagedBlob(id: blobID, data: pngData, fileExtension: "png")
        let asset = WeaveAsset(
            kind: .image, scopes: [.deskResident], payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "capture-pin-fixture"
        )
        let pendingPin = Task {
            await coordinator.pinAssetToScreen(asset) { id, ext in
                await gate.wait()
                return try await repo.readManagedBlob(id: id, fileExtension: ext)
            }
        }
        await fulfillment(of: [started], timeout: 3)
        coordinator.shutDown()
        coordinator.resumeCaptureActions()
        await gate.finish()
        await pendingPin.value
        XCTAssertEqual(coordinator.activePinnedWindowCount, 0)
        await coordinator.pinAssetToScreen(asset)
        XCTAssertEqual(coordinator.activePinnedWindowCount, 1)
        coordinator.closeAllPinnedWindows()
    }

    @MainActor
    func testCaptureHistoryIgnoresDeskFiltersAndExcludesOtherImages() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let deskStore = DeskStore(repository: repo, taskEngine: TaskEngine())
        let capture = WeaveAsset(
            kind: .image,
            scopes: [.deskResident, .captureHistory],
            payloadLocation: .inlineText("Screenshot"),
            contentFingerprint: "capture-png:test"
        )
        let otherImage = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Other image"),
            contentFingerprint: "imported-png:test",
            updatedAt: capture.updatedAt.addingTimeInterval(1)
        )
        _ = try await repo.upsert(capture, title: "Screenshot", searchText: "Screenshot")
        _ = try await repo.upsert(otherImage, title: "Other image", searchText: "Other image")

        let limited = try await repo.query(
            AssetQuery(scope: .deskResident, kind: .image, limit: 1, contentFingerprintPrefix: "capture-png:")
        )
        XCTAssertEqual(limited.map(\.id), [capture.id])

        await deskStore.reload()
        XCTAssertEqual(deskStore.items.map(\.id), [otherImage.id, capture.id])
        XCTAssertEqual(deskStore.captureItems.map(\.id), [capture.id])

        await deskStore.setFilter(kind: .text)
        XCTAssertTrue(deskStore.items.isEmpty)
        XCTAssertEqual(deskStore.captureItems.map(\.id), [capture.id])

        await deskStore.setFilter(kind: nil)
        await deskStore.updateSearch("Other image")
        XCTAssertEqual(deskStore.items.map(\.id), [otherImage.id])
        XCTAssertEqual(deskStore.captureItems.map(\.id), [capture.id])

        await deskStore.removeAssets(ids: [capture.id])
        XCTAssertEqual(deskStore.captureItems.map(\.id), [capture.id])
        await deskStore.removeCaptures(ids: [capture.id])
        XCTAssertTrue(deskStore.captureItems.isEmpty)
        XCTAssertEqual(deskStore.items.map(\.id), [otherImage.id])
    }

    @MainActor
    func testDeskStoreExternalNonDestructiveRelocateDragOutAndBatchExport() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let engine = TaskEngine()
        let deskStore = DeskStore(repository: repo, taskEngine: engine)

        // Selection model invariants.
        var selection = DeskSelectionModel()
        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()
        selection.selectSingle(id1)
        selection.extendRange(to: id3, in: [id1, id2, id3])
        XCTAssertEqual(selection.selectedIDs, [id1, id2, id3])
        selection.toggle(id2)
        XCTAssertEqual(selection.selectedIDs, [id1, id3])

        // 1. Ingest external file into Desk.
        let originalFile = tempDir.appendingPathComponent("design-note.txt")
        try Data("celadon-external-payload".utf8).write(to: originalFile)
        let added = await deskStore.ingestDroppedURLs([originalFile])
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(deskStore.items.first?.sourceAvailability, .available)

        // 2. Delete original -> missing-source status surfaced cleanly on reload.
        try FileManager.default.removeItem(at: originalFile)
        await deskStore.reload()
        XCTAssertEqual(deskStore.items.first?.sourceAvailability, .missingExternalFile)

        // 3. Relocate to replacement file -> restored to `.available`.
        let relocatedFile = tempDir.appendingPathComponent("design-note-relocated.txt")
        try Data("celadon-relocated-payload".utf8).write(to: relocatedFile)
        guard let missingAsset = deskStore.items.first else {
            return XCTFail("Expected Desk item before relocate")
        }
        let relocated = await deskStore.relocateMissingAsset(missingAsset, to: relocatedFile)
        XCTAssertEqual(relocated?.sourceAvailability, .available)
        XCTAssertEqual(relocated?.defaultDisplayTitle, "design-note-relocated.txt")

        // 4. Drag-out UTType conformance.
        let extProvider = deskStore.dragItemProvider(for: try XCTUnwrap(relocated))
        XCTAssertTrue(extProvider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))

        let inlineAsset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Weave Desk note"),
            contentFingerprint: "note-fp"
        )
        let textProvider = DeskDragProviderFactory.makeItemProvider(for: inlineAsset, repository: repo)
        XCTAssertTrue(textProvider.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier))

        let pngBlobID = UUID()
        _ = try await repo.storeManagedBlob(id: pngBlobID, data: Data([0x89, 0x50, 0x4E, 0x47]), fileExtension: "png")
        let pngAsset = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: pngBlobID, fileExtension: "png"),
            contentFingerprint: "png-fp"
        )
        let pngProvider = DeskDragProviderFactory.makeItemProvider(for: pngAsset, repository: repo)
        XCTAssertTrue(pngProvider.hasItemConformingToTypeIdentifier(UTType.png.identifier))
        // Memory-only repository never stages temp files to disk for drag-out (CR-01 / ADR-009).
        XCTAssertFalse(pngProvider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))

        // Persistent repository exposes both UTType.png and UTType.fileURL staging for drag-out.
        let persistentBlobStore = try ManagedBlobStore(mode: .persistent(rootURL: tempDir.appendingPathComponent("drag-blobs")))
        let persistentRepo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: tempDir.appendingPathComponent("drag.sqlite")),
            blobStore: persistentBlobStore
        )
        defer { Task { await persistentRepo.close() } }
        let persistentPNGProvider = DeskDragProviderFactory.makeItemProvider(for: pngAsset, repository: persistentRepo)
        XCTAssertTrue(persistentPNGProvider.hasItemConformingToTypeIdentifier(UTType.png.identifier))
        XCTAssertTrue(persistentPNGProvider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))

        // 5. Async batch export via TaskEngine creates copies without disturbing original file.
        let exportDir = tempDir.appendingPathComponent("Exports", isDirectory: true)
        deskStore.selection.selectSingle(try XCTUnwrap(relocated?.id))
        let maybeTaskID = await deskStore.exportSelected(to: exportDir)
        let taskID = try XCTUnwrap(maybeTaskID)
        await engine.awaitCompletion(id: taskID)
        let exportRecord = await engine.record(id: taskID)
        XCTAssertEqual(exportRecord?.state, .succeeded)
        let exportedFile = exportDir.appendingPathComponent("design-note-relocated.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportedFile.path))

        // 6. Non-destructive Desk removal removes index entry while preserving user file on disk.
        await deskStore.removeAssets(ids: [try XCTUnwrap(relocated?.id)])
        XCTAssertTrue(deskStore.items.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: relocatedFile.path))
    }

    @MainActor
    func testCaptureAnnotationWindowCloseButtonTriggersCancelCallbackOnce() throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 32,
            height: 24,
            bitsPerComponent: 8,
            bytesPerRow: 32 * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = ctx.makeImage() else {
            XCTFail("Failed to construct CGImage")
            return
        }
        let region = CaptureRegion(
            displayID: 1,
            globalPointsRect: CGRect(x: 0, y: 0, width: 32, height: 24),
            displayLocalSourceRect: CGRect(x: 0, y: 0, width: 32, height: 24),
            pixelWidth: 32,
            pixelHeight: 24,
            backingScaleFactor: 1.0
        )
        let output = CaptureOutput(region: region, pngData: Data([0x89, 0x50]), cgImage: cgImage)
        var cancelCount = 0
        let window = CaptureAnnotationWindow(
            output: output,
            localize: { $0 },
            onCommit: { _ in },
            onCancel: { cancelCount += 1 }
        )
        defer { window.orderOut(nil) }
        XCTAssertFalse(window.styleMask.contains(.titled))
        XCTAssertTrue(window.styleMask.contains(.resizable))
        XCTAssertNil(window.standardWindowButton(.closeButton))
        XCTAssertTrue(window.canBecomeKey)
        XCTAssertFalse(window.isOpaque)

        window.performClose(nil)
        window.performClose(nil)
        XCTAssertEqual(cancelCount, 1)

        // Programmatic dismissal suppresses cancel callback so cancelOrDismiss does not re-present preview.
        var suppressedCancelCount = 0
        let suppressedWindow = CaptureAnnotationWindow(
            output: output,
            localize: { $0 },
            onCommit: { _ in },
            onCancel: { suppressedCancelCount += 1 }
        )
        defer { suppressedWindow.orderOut(nil) }
        suppressedWindow.suppressCancelOnClose()
        suppressedWindow.performClose(nil)
        XCTAssertEqual(suppressedCancelCount, 0)
    }

    func testTaskEngineAwaitCompletionWaitsForCancelledCleanupAndPrunesTerminalRecords() async throws {
        let engine = TaskEngine()
        let cleanedUp = OSAllocatedUnfairLock(initialState: false)
        let started = expectation(description: "Task started")

        let taskID = await engine.run(TaskSubmission(kind: "test.cancel.cleanup", isCancellable: true)) { _, _ in
            started.fulfill()
            do {
                try await Task.sleep(for: .seconds(5))
            } catch is CancellationError {
                try? await Task.sleep(for: .milliseconds(40))
                cleanedUp.withLock { $0 = true }
                throw CancellationError()
            }
            return []
        }

        await fulfillment(of: [started], timeout: 2.0)
        await engine.cancel(id: taskID)
        await engine.awaitCompletion(id: taskID)
        XCTAssertTrue(cleanedUp.withLock { $0 })

        // Submitting > 200 completed tasks prunes terminal history to bounded capacity.
        for index in 0..<220 {
            let id = await engine.run(TaskSubmission(kind: "test.prune.\(index)")) { _, _ in [] }
            await engine.awaitCompletion(id: id)
        }
        let snapshots = await engine.currentSnapshots()
        XCTAssertLessThanOrEqual(snapshots.count, 200)
    }

    // MARK: - Capture Phase 0 Regression Tests (`CAP-P0-01` .. `CAP-P0-05`)

    func makeSolidCGImage(
        width: Int,
        height: Int,
        r: CGFloat,
        g: CGFloat,
        b: CGFloat,
        colorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    ) -> CGImage {
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [r, g, b, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    func sampleRGBA(from image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let w = image.width
        let h = image.height
        var buffer = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        buffer.withUnsafeMutableBytes { raw in
            let ctx = CGContext(
                data: raw.baseAddress,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let clampedX = max(0, min(w - 1, x))
        let clampedY = max(0, min(h - 1, y))
        let idx = (clampedY * w + clampedX) * 4
        return (buffer[idx], buffer[idx + 1], buffer[idx + 2], buffer[idx + 3])
    }

    func testCrossDisplayCompositionPlanAndMixedDPIStitching() throws {
        let primary = CaptureDisplayGeometry(
            displayID: 10,
            framePoints: CGRect(x: 0, y: 0, width: 400, height: 300),
            backingScaleFactor: 2.0
        )
        let secondary = CaptureDisplayGeometry(
            displayID: 20,
            framePoints: CGRect(x: 400, y: -50, width: 400, height: 300),
            backingScaleFactor: 1.0
        )

        // Selection straddles x = 350...450 (50pt on primary 2x + 50pt on secondary 1x), y = 100...160 (60pt tall).
        let straddleRect = CGRect(x: 350, y: 100, width: 100, height: 60)
        let planResult = CaptureSelectionGeometry.resolveCompositionPlan(
            globalRect: straddleRect,
            displays: [primary, secondary]
        )
        guard case .success(let plan) = planResult else {
            return XCTFail("Expected valid multi-display composition plan")
        }
        XCTAssertTrue(plan.isMultiDisplay)
        XCTAssertEqual(plan.slices.count, 2)
        XCTAssertEqual(plan.targetScaleFactor, 2.0)
        XCTAssertEqual(plan.outputPixelWidth, 200)
        XCTAssertEqual(plan.outputPixelHeight, 120)

        let leftFrame = makeSolidCGImage(width: 800, height: 600, r: 0.15, g: 0.75, b: 0.50)
        let rightFrame = makeSolidCGImage(width: 400, height: 300, r: 0.85, g: 0.25, b: 0.20)
        let stitched = try XCTUnwrap(
            CaptureImageCompositor.compose(
                plan: plan,
                frozenFramesByDisplayID: [10: leftFrame, 20: rightFrame]
            )
        )
        XCTAssertEqual(stitched.width, 200)
        XCTAssertEqual(stitched.height, 120)

        let leftPixel = sampleRGBA(from: stitched, x: 40, y: 60)
        let rightPixel = sampleRGBA(from: stitched, x: 160, y: 60)
        XCTAssertGreaterThan(leftPixel.g, leftPixel.r)
        XCTAssertGreaterThan(rightPixel.r, rightPixel.g)
    }

    @MainActor
    func testFrozenSnapshotCapturesDirectlyResolvesSourceAppAndReleasesOnCancel() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let capturer = StubRegionCapturer()
        let coordinator = CaptureCoordinator(
            repository: repo,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: capturer,
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        coordinator.autoIndexCapturesInBackground = false

        let display = CaptureDisplayGeometry(
            displayID: 1,
            framePoints: CGRect(x: 0, y: 0, width: 200, height: 150),
            backingScaleFactor: 2.0
        )
        let frozenImage = makeSolidCGImage(width: 400, height: 300, r: 0.20, g: 0.65, b: 0.55)
        let ownBundle = Bundle.main.bundleIdentifier
        let hints = [
            CaptureWindowHint(windowID: 1, ownerBundleID: ownBundle, frameGlobalPoints: CGRect(x: 0, y: 0, width: 200, height: 150), layer: 0),
            CaptureWindowHint(windowID: 2, ownerBundleID: "com.apple.Safari", ownerName: "Safari", frameGlobalPoints: CGRect(x: 10, y: 10, width: 120, height: 100), layer: 0),
            CaptureWindowHint(windowID: 3, ownerBundleID: "com.apple.Terminal", ownerName: "Terminal", frameGlobalPoints: CGRect(x: 0, y: 0, width: 200, height: 150), layer: 0)
        ]
        coordinator.installFrozenSnapshotForTesting(
            CaptureFrozenSnapshot(displays: [display], framesByDisplayID: [1: frozenImage], windowHints: hints)
        )
        XCTAssertTrue(coordinator.hasFrozenSnapshotInMemory)

        await coordinator.completeSelection(globalRect: CGRect(x: 20, y: 20, width: 60, height: 40), displays: [display])

        // Direct crop from frozen display frame: zero live capturer IPC, memory snapshot immediately released.
        XCTAssertEqual(capturer.capturedRegions.count, 0)
        XCTAssertFalse(coordinator.hasFrozenSnapshotInMemory)
        let output = try XCTUnwrap(coordinator.lastOutput)
        XCTAssertEqual(output.region.pixelWidth, 120)
        XCTAssertEqual(output.region.pixelHeight, 80)
        XCTAssertEqual(output.sourceBundleID, "com.apple.Safari")

        let collected = await coordinator.collectLastCaptureToDesk()
        XCTAssertEqual(collected?.sourceBundleID, "com.apple.Safari")

        // Installing another snapshot and cancelling must release it immediately.
        coordinator.installFrozenSnapshotForTesting(
            CaptureFrozenSnapshot(displays: [display], framesByDisplayID: [1: frozenImage], windowHints: hints)
        )
        XCTAssertTrue(coordinator.hasFrozenSnapshotInMemory)
        coordinator.cancelOrDismiss()
        XCTAssertFalse(coordinator.hasFrozenSnapshotInMemory)
    }

    func testCaptureOutputOptionsEncodesFormatsDownscales1xAndEmbedsSRGB() throws {
        let p3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let retinaImage = makeSolidCGImage(width: 200, height: 100, r: 0.40, g: 0.80, b: 0.68, colorSpace: p3)
        let region = CaptureRegion(
            displayID: 1,
            globalPointsRect: CGRect(x: 0, y: 0, width: 100, height: 50),
            displayLocalSourceRect: CGRect(x: 0, y: 0, width: 100, height: 50),
            pixelWidth: 200,
            pixelHeight: 100,
            backingScaleFactor: 2.0
        )

        let downscaledJPEG = try SystemScreenCaptureBroker.finalizeOutput(
            cgImage: retinaImage,
            region: region,
            options: CaptureOutputOptions(
                format: .jpeg,
                compressionQuality: 0.82,
                downscaleRetinaTo1x: true,
                stripMetadata: true,
                convertToSRGB: true
            ),
            sourceBundleID: "com.apple.Xcode"
        )
        XCTAssertEqual(downscaledJPEG.format, .jpeg)
        XCTAssertEqual(downscaledJPEG.region.pixelWidth, 100)
        XCTAssertEqual(downscaledJPEG.region.pixelHeight, 50)
        XCTAssertEqual(downscaledJPEG.region.backingScaleFactor, 1.0)
        XCTAssertEqual(downscaledJPEG.cgImage.width, 100)
        XCTAssertEqual(downscaledJPEG.cgImage.height, 50)
        XCTAssertEqual(downscaledJPEG.cgImage.colorSpace?.name, CGColorSpace.sRGB)
        XCTAssertEqual(downscaledJPEG.sourceBundleID, "com.apple.Xcode")
        XCTAssertEqual(Array(downscaledJPEG.pngData.prefix(2)), [0xFF, 0xD8])

        let heicOutput = try SystemScreenCaptureBroker.finalizeOutput(
            cgImage: retinaImage,
            region: region,
            options: CaptureOutputOptions(format: .heic, compressionQuality: 0.8)
        )
        XCTAssertEqual(heicOutput.format, .heic)
        XCTAssertFalse(heicOutput.pngData.isEmpty)
    }

    func testNonDestructiveAnnotationDocumentHitTestTransformUndoJSONAndMosaicSignature() throws {
        var doc = CaptureAnnotationDocument()
        let arrow = CaptureAnnotationItem(
            tool: .arrow,
            startNormalized: CGPoint(x: 0.1, y: 0.1),
            endNormalized: CGPoint(x: 0.5, y: 0.1),
            strokeHex: 0xD94F3D
        )
        let box = CaptureAnnotationItem(
            tool: .rectangle,
            startNormalized: CGPoint(x: 0.2, y: 0.3),
            endNormalized: CGPoint(x: 0.6, y: 0.7),
            strokeHex: 0x67D0B1
        )
        let mosaic = CaptureAnnotationItem(
            tool: .mosaic,
            startNormalized: CGPoint(x: 0.7, y: 0.7),
            endNormalized: CGPoint(x: 0.9, y: 0.9)
        )
        doc.append(arrow)
        doc.append(box)
        doc.append(mosaic)

        XCTAssertEqual(doc.hitTest(at: CGPoint(x: 0.3, y: 0.1)), arrow.id)
        XCTAssertEqual(doc.hitTest(at: CGPoint(x: 0.2, y: 0.5)), box.id)
        XCTAssertEqual(doc.hitTest(at: CGPoint(x: 0.8, y: 0.8)), mosaic.id)
        XCTAssertEqual(doc.mosaicSignature.count, 1)

        // Live drag + single undo checkpoint
        let beforeDrag = doc.items
        let movedArrow = arrow.translated(by: CGPoint(x: 0.1, y: 0.05))
        XCTAssertTrue(doc.setItemLive(movedArrow))
        doc.commitUndoCheckpoint(from: beforeDrag)
        XCTAssertEqual(doc.item(for: arrow.id)?.startNormalized.x ?? 0, 0.2, accuracy: 0.0001)

        // Resize box corner handle + recolor + JSON round-trip
        let resizedBox = box.resized(handle: .bottomRight, to: CGPoint(x: 0.75, y: 0.85))
        XCTAssertTrue(doc.updateItem(id: box.id) { item in
            item = resizedBox
            item.strokeHex = 0xE6A23C
        })
        let json = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(json))
        XCTAssertEqual(decoded.items.count, 3)
        XCTAssertEqual(decoded.item(for: box.id)?.strokeHex, 0xE6A23C)
        XCTAssertEqual(decoded.item(for: box.id)?.endNormalized.x ?? 0, 0.75, accuracy: 0.0001)

        // Undo restores pre-resize, then pre-drag cleanly
        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.item(for: box.id)?.strokeHex, 0x67D0B1)
        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.item(for: arrow.id)?.startNormalized.x ?? 0, 0.1, accuracy: 0.0001)
        XCTAssertTrue(doc.redo())
        XCTAssertEqual(doc.item(for: arrow.id)?.startNormalized.x ?? 0, 0.2, accuracy: 0.0001)
    }

    @MainActor
    func testSQLiteV2ToV3MigrationAndNonDestructiveCaptureProjectLifecycle() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("legacy-v2.sqlite")
        let blobsURL = tempDir.appendingPathComponent("blobs", isDirectory: true)

        // Seed a real v2 SQLite database on disk (missing capture_project_json / original_blob_* columns).
        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
        let v2SQL = """
            CREATE TABLE assets (
                id TEXT PRIMARY KEY, kind TEXT NOT NULL, scopes_mask INTEGER NOT NULL,
                storage_kind TEXT NOT NULL, inline_text TEXT, blob_id TEXT, blob_ext TEXT,
                bookmark_data BLOB, last_known_path TEXT, title TEXT NOT NULL,
                search_text TEXT NOT NULL, content_fingerprint TEXT NOT NULL UNIQUE,
                source_bundle_id TEXT, is_pinned INTEGER NOT NULL,
                source_availability TEXT NOT NULL, byte_count INTEGER NOT NULL,
                created_at REAL NOT NULL, updated_at REAL NOT NULL,
                custom_alias TEXT, tags_json TEXT
            );
            CREATE VIRTUAL TABLE assets_fts USING fts5(asset_id UNINDEXED, title, search_text, tokenize = 'unicode61');
            PRAGMA user_version = 2;
            """
        XCTAssertEqual(sqlite3_exec(rawDB, v2SQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(rawDB)

        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)

        let migratedVersion = try await repo.schemaVersion()
        XCTAssertEqual(migratedVersion, SQLiteAssetRepository.currentSchemaVersion)

        let coordinator = CaptureCoordinator(
            repository: repo,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        coordinator.autoIndexCapturesInBackground = false
        let display = CaptureDisplayGeometry(
            displayID: 1,
            framePoints: CGRect(x: 0, y: 0, width: 200, height: 150),
            backingScaleFactor: 1.0
        )
        await coordinator.completeSelection(globalRect: CGRect(x: 10, y: 10, width: 40, height: 30), displays: [display])
        let collectedRaw = await coordinator.collectLastCaptureToDesk()
        let collected = try XCTUnwrap(collectedRaw)
        let originalBlobID = try XCTUnwrap(collected.payloadLocation.ownedBlobID)

        // Load clean project, add annotation, save non-destructively.
        let initialProjectRaw = await coordinator.loadEditableProject(for: collected)
        let initialProject = try XCTUnwrap(initialProjectRaw)
        XCTAssertFalse(initialProject.hasSavedEdits)
        XCTAssertTrue(initialProject.document.isEmpty)

        var editedDoc = initialProject.document
        editedDoc.append(
            CaptureAnnotationItem(
                tool: .rectangle,
                startNormalized: CGPoint(x: 0.1, y: 0.1),
                endNormalized: CGPoint(x: 0.9, y: 0.9),
                strokeHex: 0xD94F3D
            )
        )
        let savedAssetRaw = await coordinator.saveEditableProject(
            for: collected,
            originalImage: initialProject.originalImage,
            document: editedDoc
        )
        let savedAsset = try XCTUnwrap(savedAssetRaw)
        let renderedBlobID = try XCTUnwrap(savedAsset.payloadLocation.ownedBlobID)
        XCTAssertNotEqual(renderedBlobID, originalBlobID)

        // Orphan reconciliation must keep BOTH original and rendered blobs alive.
        let orphansReclaimed = try await repo.reconcileOrphanedBlobs()
        XCTAssertEqual(orphansReclaimed, 0)

        // Reloading restores pristine original + structured annotation items.
        let reloadedRaw = await coordinator.loadEditableProject(for: savedAsset)
        let reloaded = try XCTUnwrap(reloadedRaw)
        XCTAssertTrue(reloaded.hasSavedEdits)
        XCTAssertEqual(reloaded.document.items.count, 1)
        XCTAssertEqual(reloaded.document.items.first?.strokeHex, 0xD94F3D)

        // Reverting restores original blob and clears saved edits.
        let revertedRaw = await coordinator.revertAssetToOriginal(savedAsset)
        let reverted = try XCTUnwrap(revertedRaw)
        XCTAssertEqual(reverted.payloadLocation.ownedBlobID, originalBlobID)
        let afterRevertRaw = await coordinator.loadEditableProject(for: reverted)
        let afterRevert = try XCTUnwrap(afterRevertRaw)
        XCTAssertFalse(afterRevert.hasSavedEdits)
        XCTAssertTrue(afterRevert.document.isEmpty)

        // Re-edit once more, then delete asset -> BOTH original and rendered blobs must be reclaimed cleanly.
        let reEditedRaw = await coordinator.saveEditableProject(
            for: reverted,
            originalImage: afterRevert.originalImage,
            document: editedDoc
        )
        let reEdited = try XCTUnwrap(reEditedRaw)
        try await repo.remove(ids: [reEdited.id])
        let remainingBytes = try await blobStore.totalManagedBytes()
        XCTAssertEqual(remainingBytes, 0)
        await repo.close()
    }

    @MainActor
    func testCaptureCoordinatorPassivePermissionRefreshPreservesDeniedAndAdoptsGrant() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let provider = StubCapturePermissionProvider(state: .notDetermined, promptGrantResult: false)
        let coordinator = CaptureCoordinator(
            repository: repo,
            permissionProvider: provider,
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )

        // Request while ungranted transitions to .denied; passive refresh must NOT clobber .denied back to .notDetermined.
        coordinator.requestPermissionPrompt()
        XCTAssertEqual(coordinator.permissionState, .denied)
        coordinator.refreshPermissionState()
        XCTAssertEqual(coordinator.permissionState, .denied)

        // Once the user grants in System Settings and returns, passive refresh adopts .granted and clears permissionRequired phase.
        provider.state = .granted
        coordinator.refreshPermissionState()
        XCTAssertEqual(coordinator.permissionState, .granted)
        XCTAssertEqual(coordinator.session.phase, .idle)

        // If permission is later revoked, passive refresh reflects the revocation.
        provider.state = .notDetermined
        coordinator.refreshPermissionState()
        XCTAssertEqual(coordinator.permissionState, .notDetermined)
        await repo.close()
    }

    func testVisualEdgeSnapEngineWindowSnappingAspectLockAndFilenameFormatter() throws {
        // Synthesize a 200x200 image with a sharp bright card inside (x=50...150, top-left y=40...140)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 200 * 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.08, green: 0.12, blue: 0.10, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        ctx.setFillColor(CGColor(red: 0.95, green: 0.98, blue: 0.96, alpha: 1.0))
        // CoreGraphics bottom-left Y for top-left 40...140 is 60...160
        ctx.fill(CGRect(x: 50, y: 60, width: 100, height: 100))
        let image = try XCTUnwrap(ctx.makeImage())

        let frame = CGRect(x: 0, y: 0, width: 200, height: 200)
        let edgeMap = try XCTUnwrap(CaptureDisplayEdgeMap.build(displayID: 1, framePoints: frame, image: image))

        // Cursor near the left card edge (x=53, y=110) must snap cleanly to ~50 with a vertical guide!
        let snapResult = edgeMap.snap(globalPoint: CGPoint(x: 53, y: 110), radiusPoints: 8)
        XCTAssertTrue(abs(snapResult.point.x - 50) <= 2.0, "Expected snap near x=50, got \(snapResult.point.x)")
        XCTAssertTrue(snapResult.guides.contains { $0.axis == .vertical })

        // Window hint lookup must ignore self bundle ID and pick topmost non-self window.
        let selfHint = CaptureWindowHint(windowID: 10, ownerBundleID: "com.willxue.pw.weavepivot", ownerName: "WeavePivot", frameGlobalPoints: frame)
        let safariHint = CaptureWindowHint(windowID: 20, ownerBundleID: "com.apple.Safari", ownerName: "Safari", frameGlobalPoints: CGRect(x: 20, y: 20, width: 160, height: 160))
        let engine = CaptureVisualSnapEngine(
            edgeMapsByDisplayID: [1: edgeMap],
            windowHints: [selfHint, safariHint],
            excludedBundleID: "com.willxue.pw.weavepivot"
        )
        XCTAssertEqual(engine.hoveredWindow(at: CGPoint(x: 100, y: 100))?.windowID, 20)

        // Aspect ratio locks constrain drag end points cleanly.
        let locked1x1 = CaptureAspectRatioLock.square1x1.constrainedEndPoint(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 110, y: 50))
        XCTAssertEqual(abs(locked1x1.x - 10), abs(locked1x1.y - 10), accuracy: 0.001)
        let locked16x9 = CaptureAspectRatioLock.wide16x9.constrainedEndPoint(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 160, y: 40))
        XCTAssertEqual((locked16x9.x / locked16x9.y), 16.0 / 9.0, accuracy: 0.001)

        // Filename template formatter sanitizes unsafe path chars & expands tokens.
        let formatted = CaptureFilenameFormatter.format(
            template: "Shot_{app}_{width}x{height}",
            appName: "Foo/Bar:App",
            pixelWidth: 1920,
            pixelHeight: 1080,
            extension: "heic"
        )
        XCTAssertEqual(formatted, "Shot_Foo-Bar-App_1920x1080.heic")

        // AX hover inspector must refuse zero or own PID even off the main thread (prevents in-process
        // HIServices short-circuit into @MainActor CaptureSelectionOverlayCanvasView.hitTest).
        let ownPID = ProcessInfo.processInfo.processIdentifier
        XCTAssertNil(
            CaptureAXElementInspector.elementFrameGlobalPoints(
                at: CGPoint(x: 400, y: 400),
                primaryDisplayHeight: 1080,
                targetPID: 0,
                excludingPID: ownPID
            )
        )
        XCTAssertNil(
            CaptureAXElementInspector.elementFrameGlobalPoints(
                at: CGPoint(x: 400, y: 400),
                primaryDisplayHeight: 1080,
                targetPID: ownPID,
                excludingPID: ownPID
            )
        )
    }

    func testPro12ToolsVectorDocumentHitTestCurvedArrowCloneStepCounterAndRender() throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 320, height: 220, bitsPerComponent: 8, bytesPerRow: 320 * 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.14, green: 0.35, blue: 0.28, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 220))
        let base = try XCTUnwrap(ctx.makeImage())

        var doc = CaptureAnnotationDocument()
        XCTAssertEqual(doc.nextStepNumber, 1)

        let curvedArrow = CaptureAnnotationItem(
            tool: .arrow,
            startNormalized: CGPoint(x: 0.1, y: 0.2),
            endNormalized: CGPoint(x: 0.5, y: 0.2),
            strokeHex: 0xD94F3D,
            arrowStyle: .curved
        )
        let ellipse = CaptureAnnotationItem(
            tool: .ellipse,
            startNormalized: CGPoint(x: 0.55, y: 0.15),
            endNormalized: CGPoint(x: 0.85, y: 0.45),
            fillStyle: .filled
        )
        let brush = CaptureAnnotationItem(
            tool: .brush,
            startNormalized: CGPoint(x: 0.1, y: 0.6),
            endNormalized: CGPoint(x: 0.3, y: 0.7),
            points: [CGPoint(x: 0.1, y: 0.6), CGPoint(x: 0.2, y: 0.65), CGPoint(x: 0.3, y: 0.7)]
        )
        let highlighter = CaptureAnnotationItem(
            tool: .highlighter,
            startNormalized: CGPoint(x: 0.1, y: 0.8),
            endNormalized: CGPoint(x: 0.4, y: 0.8),
            strokeHex: 0xE6A23C,
            points: [CGPoint(x: 0.1, y: 0.8), CGPoint(x: 0.4, y: 0.8)]
        )
        let step1 = CaptureAnnotationItem(
            tool: .stepCounter,
            startNormalized: CGPoint(x: 0.7, y: 0.7),
            endNormalized: CGPoint(x: 0.82, y: 0.82),
            stepNumber: doc.nextStepNumber
        )
        doc.append(curvedArrow)
        doc.append(ellipse)
        doc.append(brush)
        doc.append(highlighter)
        doc.append(step1)
        XCTAssertEqual(doc.nextStepNumber, 2)

        doc.append(CaptureAnnotationItem(tool: .blur, startNormalized: CGPoint(x: 0.05, y: 0.05), endNormalized: CGPoint(x: 0.2, y: 0.18)))
        doc.append(CaptureAnnotationItem(tool: .spotlight, startNormalized: CGPoint(x: 0.3, y: 0.3), endNormalized: CGPoint(x: 0.65, y: 0.65)))
        doc.append(CaptureAnnotationItem(tool: .magnifier, startNormalized: CGPoint(x: 0.5, y: 0.5), endNormalized: CGPoint(x: 0.75, y: 0.55)))
        doc.append(CaptureAnnotationItem(tool: .line, startNormalized: CGPoint(x: 0.05, y: 0.9), endNormalized: CGPoint(x: 0.25, y: 0.9)))
        doc.append(CaptureAnnotationItem(tool: .rectangle, startNormalized: CGPoint(x: 0.4, y: 0.75), endNormalized: CGPoint(x: 0.55, y: 0.9), isHandDrawn: true))
        doc.append(CaptureAnnotationItem(tool: .text, startNormalized: CGPoint(x: 0.6, y: 0.88), endNormalized: CGPoint(x: 0.6, y: 0.88), text: "Jade", fillStyle: .filled))

        // Dragging curveControl handle updates curved arrow control point
        let bent = curvedArrow.resized(handle: .curveControl, to: CGPoint(x: 0.3, y: 0.05))
        XCTAssertEqual(bent.controlPointNormalized?.y ?? 0, 0.05, accuracy: 0.001)
        // Option-drag cloning produces a distinct ID with preserved properties
        let clone = ellipse.duplicated()
        XCTAssertNotEqual(clone.id, ellipse.id)
        XCTAssertEqual(clone.fillStyle, .filled)

        // JSON v2 round-trip + full deterministic render
        let json = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(json))
        XCTAssertEqual(decoded.items.count, doc.items.count)
        XCTAssertEqual(decoded.mosaicSignature.count, 3) // blur + spotlight + magnifier

        let rendered = try XCTUnwrap(decoded.render(onto: base))
        XCTAssertEqual(rendered.width, 320)
        XCTAssertEqual(rendered.height, 220)
    }

    func testAssetImageCopyRendersEditsAndPreservesExistingFiles() throws {
        let base = makeSolidCGImage(width: 80, height: 60, r: 1, g: 1, b: 1)
        var document = CaptureAnnotationDocument()
        XCTAssertTrue(document.applyCrop(CGRect(x: 0, y: 0, width: 0.5, height: 0.5)))
        document.rotateClockwise90()
        document.append(CaptureAnnotationItem(
            tool: .solidRedact,
            startNormalized: CGPoint(x: 0.2, y: 0.2),
            endNormalized: CGPoint(x: 0.8, y: 0.8),
            text: "",
            strokeHex: 0
        ))

        let output = try XCTUnwrap(document.renderEditedImage(onto: base))
        XCTAssertEqual(output.width, 30)
        XCTAssertEqual(output.height, 40)
        XCTAssertEqual(sampleRGBA(from: output, x: 15, y: 20).r, 0)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("Original.png")
        let originalBytes = try SystemScreenCaptureBroker.encodeImage(from: base)
        let editedBytes = try SystemScreenCaptureBroker.encodeImage(from: output)
        try originalBytes.write(to: source)

        let copy = try NonOverwritingExport.publish(
            in: directory, stem: "Original", fileExtension: "png", suffixSeparator: " "
        ) { staged in
            try editedBytes.write(to: staged)
        }
        XCTAssertEqual(copy.lastPathComponent, "Original 2.png")
        XCTAssertEqual(try Data(contentsOf: source), originalBytes)
        XCTAssertEqual(try Data(contentsOf: copy), editedBytes)

        let tiny = makeSolidCGImage(width: 3, height: 3, r: 1, g: 1, b: 1)
        XCTAssertNil(document.renderEditedImage(onto: tiny))
    }

    func testNonDestructiveCanvasTransformCropRotateFlipAndFoldCut() throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 200 * 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.45, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        let base = try XCTUnwrap(ctx.makeImage())

        var doc = CaptureAnnotationDocument()
        XCTAssertTrue(doc.isEmpty)

        // Horizontal fold cut removes middle 40% (rows 30...70) -> height drops from 100 to 60!
        doc.appendFoldCut(CaptureFoldCut(axis: .horizontal, startFraction: 0.3, endFraction: 0.7, seamStyle: .jadeWave))
        let folded = try XCTUnwrap(doc.render(onto: base))
        XCTAssertEqual(folded.width, 200)
        XCTAssertEqual(folded.height, 60)

        // Rotate 90° CW swaps 200x60 -> 60x200!
        doc.rotateClockwise90()
        doc.toggleFlipHorizontal()
        let rotated = try XCTUnwrap(doc.render(onto: base))
        XCTAssertEqual(rotated.width, 60)
        XCTAssertEqual(rotated.height, 200)

        // JSON preserves non-destructive transform cleanly
        let json = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(json))
        XCTAssertEqual(decoded.transform.quarterTurns, 1)
        XCTAssertTrue(decoded.transform.flipHorizontal)
        XCTAssertEqual(decoded.transform.foldCuts.count, 1)

        // Undo unwinds flip, then rotation, then fold cut cleanly!
        XCTAssertTrue(doc.undo())
        XCTAssertFalse(doc.transform.flipHorizontal)
        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.transform.quarterTurns, 0)
        XCTAssertTrue(doc.undo())
        XCTAssertTrue(doc.isEmpty)
    }

    @MainActor
    func testMultiModeCaptureWindowCaptureRepeatLastFullscreenAndQuickAccessStackCap() async throws {
        final class WindowAwareStubCapturer: ScreenRegionCapturing, @unchecked Sendable {
            let base = StubRegionCapturer()
            var capturedWindowIDs: [CGWindowID] = []
            func capture(region: CaptureRegion) async throws -> CaptureOutput {
                try await base.capture(region: region)
            }
            func captureWindow(windowID: CGWindowID, backingScaleFactor: CGFloat, options: CaptureOutputOptions) async throws -> CaptureOutput {
                capturedWindowIDs.append(windowID)
                let region = CaptureRegion(
                    displayID: 1,
                    globalPointsRect: CGRect(x: 10, y: 10, width: 120, height: 80),
                    displayLocalSourceRect: CGRect(x: 0, y: 0, width: 120, height: 80),
                    pixelWidth: 120,
                    pixelHeight: 80,
                    backingScaleFactor: backingScaleFactor
                )
                return try await base.capture(region: region)
            }
        }

        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let capturer = WindowAwareStubCapturer()
        let coordinator = CaptureCoordinator(
            repository: repo,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: capturer,
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        coordinator.postSelectionMode = .quickAccess

        let display = CaptureDisplayGeometry(
            displayID: 1,
            framePoints: CGRect(x: 0, y: 0, width: 400, height: 300),
            backingScaleFactor: 2.0
        )

        // 1. Independent window capture delegates to captureWindow(windowID:)
        await coordinator.completeSelection(
            globalRect: CGRect(x: 20, y: 20, width: 120, height: 80),
            displays: [display],
            windowID: 9001
        )
        XCTAssertEqual(capturer.capturedWindowIDs, [9001])
        XCTAssertEqual(coordinator.lastCapturedGlobalRect, CGRect(x: 20, y: 20, width: 120, height: 80))
        XCTAssertEqual(coordinator.quickAccessCardCount, 1)

        // 2. Pushing 5 more captures into Quick Access caps stack cleanly at 5!
        for idx in 0..<5 {
            await coordinator.completeSelection(
                globalRect: CGRect(x: CGFloat(10 + idx * 5), y: 20, width: 80, height: 60),
                displays: [display]
            )
        }
        XCTAssertEqual(coordinator.quickAccessCardCount, CaptureQuickAccessStackManager.maxStackedCards)

        // 3. Fullscreen & Repeat Last work deterministically
        let phase = coordinator.beginFullscreenCapture(displays: [display])
        if case .capturing(let region) = phase {
            XCTAssertEqual(region.globalPointsRect, display.framePoints)
        } else {
            XCTFail("Expected .capturing phase, got \(phase)")
        }
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(coordinator.lastCapturedGlobalRect, display.framePoints)

        // 4. Verify all 5 CapturePlugin shortcuts are owned by builtin.capture with unique defaults
        let plugin = CapturePlugin(coordinator: coordinator)
        XCTAssertEqual(plugin.shortcutDescriptors.count, 6)
        XCTAssertEqual(plugin.flowSteps.count, 4)
        XCTAssertTrue(plugin.shortcutDescriptors.allSatisfy { $0.ownerPluginID == CapturePlugin.pluginID })

        coordinator.cancelOrDismiss()
        XCTAssertEqual(coordinator.quickAccessCardCount, 0)
        await repo.close()
    }
}
