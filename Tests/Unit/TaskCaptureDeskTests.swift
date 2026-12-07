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

private final class StubCapturePermissionProvider: ScreenCapturePermissionProviding, @unchecked Sendable {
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

private final class StubRegionCapturer: ScreenRegionCapturing, @unchecked Sendable {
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

private actor SuspendedRegionCapturer: ScreenRegionCapturing {
    private let started: XCTestExpectation
    private var release: CheckedContinuation<Void, Never>?
    private var released = false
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

private actor CaptureActionGate {
    private let started: XCTestExpectation
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false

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

private struct GatedCaptureOCR: TextRecognizing {
    let gate: CaptureActionGate

    func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
        await gate.wait()
        return "Synthetic capture text"
    }
}

final class TaskCaptureDeskTests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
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
            scopes: [.deskResident],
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
        window.close()
        window.close()
        XCTAssertEqual(cancelCount, 1)

        // Programmatic dismissal suppresses cancel callback so cancelOrDismiss does not re-present preview.
        var suppressedCancelCount = 0
        let suppressedWindow = CaptureAnnotationWindow(
            output: output,
            localize: { $0 },
            onCommit: { _ in },
            onCancel: { suppressedCancelCount += 1 }
        )
        suppressedWindow.suppressCancelOnClose()
        suppressedWindow.close()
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

    private func makeSolidCGImage(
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

    private func sampleRGBA(from image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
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

    // MARK: - Phase 2 Tests (`CAP-P2-01` ~ `CAP-P2-06`)

    func testSmartRedactEngineDetectsSecretsPIIAndAppliesIrreversibleCrafts() throws {
        // Test synthetic fake patterns (non-real credentials)
        let sample = "Contact alice@example.com or 192.168.1.42 token=sk-1234567890abcdefghijklmno custom=PROJ-9988"
        let spans = CaptureSmartRedactEngine.detectSensitiveSpans(
            in: sample,
            customPatterns: [#"PROJ-\d{4}"#]
        )
        XCTAssertTrue(spans.contains { $0.category == .email })
        XCTAssertTrue(spans.contains { $0.category == .ipAddress })
        XCTAssertTrue(spans.contains { $0.category == .secretToken })
        // Masked previews must NEVER expose the raw secret verbatim
        XCTAssertFalse(spans.contains { $0.maskedPreview.contains("1234567890") })
        XCTAssertFalse(spans.contains { $0.maskedPreview.contains("PROJ-9988") })

        // Render solid obsidian bar & seamless erase onto a 100x100 bright image with a dark stripe in the center
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.94, green: 0.96, blue: 0.95, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1.0))
        ctx.fill(CGRect(x: 20, y: 40, width: 60, height: 20))
        let base = try XCTUnwrap(ctx.makeImage())

        let candidate = CaptureRedactionCandidate(
            category: .secretToken,
            label: "Secret · sk••••no",
            normalizedRect: CGRect(x: 0.2, y: 0.4, width: 0.6, height: 0.2),
            isEnabled: true
        )
        var docErase = CaptureAnnotationDocument()
        XCTAssertEqual(CaptureSmartRedactEngine.applyCandidates([candidate], style: .seamlessErase, to: &docErase), 1)
        let erased = try XCTUnwrap(docErase.render(onto: base))
        let centerAfterErase = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: erased, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        // Seamless erase must lift the dark stripe back to bright perimeter background (> 200 RGB)!
        XCTAssertGreaterThan(centerAfterErase.red, 200)

        var docSolid = CaptureAnnotationDocument()
        XCTAssertEqual(CaptureSmartRedactEngine.applyCandidates([candidate], style: .solidObsidian, to: &docSolid), 1)
        let redacted = try XCTUnwrap(docSolid.render(onto: base))
        let centerAfterSolid = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: redacted, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertLessThan(centerAfterSolid.red, 35)
    }

    func testSongPorcelainGalleryFrameStudioAutoBalancePresetsAndUndo() throws {
        // Create an image with uneven left/right uniform borders (left=24px, right=4px)
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 160, height: 100, bitsPerComponent: 8, bytesPerRow: 160 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 100))
        ctx.setFillColor(CGColor(red: 0.12, green: 0.48, blue: 0.36, alpha: 1.0))
        ctx.fill(CGRect(x: 24, y: 10, width: 132, height: 80))
        let base = try XCTUnwrap(ctx.makeImage())

        let balanced = CaptureGalleryFrameRenderer.autoBalancedImage(from: base)
        XCTAssertLessThan(balanced.width, base.width)

        var doc = CaptureAnnotationDocument()
        for backdrop in CaptureFrameBackdrop.allCases {
            let cfg = CaptureGalleryFrameConfig(
                isEnabled: true,
                backdrop: backdrop,
                aspectPreset: .wide16x9,
                windowChrome: .minimalMacOS,
                autoBalancePadding: true,
                showsVermilionSeal: true
            )
            doc.setGalleryFrame(cfg)
            let framed = try XCTUnwrap(doc.render(onto: base))
            let ratio = CGFloat(framed.width) / CGFloat(framed.height)
            XCTAssertEqual(ratio, 16.0 / 9.0, accuracy: 0.03)
        }

        // JSON persistence & undo restore clean unframed state
        let json = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(json))
        XCTAssertEqual(decoded.galleryFrame?.isEnabled, true)
        XCTAssertEqual(decoded.galleryFrame?.showsVermilionSeal, true)

        doc.setGalleryFrame(nil)
        XCTAssertNil(doc.galleryFrame)
        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.galleryFrame?.isEnabled, true)
    }

    func testScrollingStitcherVerticalHorizontalStickyHeaderAndMemoryCap() throws {
        // Synthesize a 120x320 rich striped scrolling page with unique band colors every 20px
        let cs = CGColorSpaceCreateDeviceRGB()
        let fullW = 120, fullH = 320
        let fullCtx = try XCTUnwrap(CGContext(
            data: nil, width: fullW, height: fullH, bitsPerComponent: 8, bytesPerRow: fullW * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for band in 0..<16 {
            let r = CGFloat((band * 53 + 20) % 230) / 255.0
            let g = CGFloat((band * 97 + 40) % 230) / 255.0
            let b = CGFloat((band * 131 + 60) % 230) / 255.0
            fullCtx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1.0))
            fullCtx.fill(CGRect(x: 0, y: band * 20, width: fullW, height: 20))
        }
        let fullPage = try XCTUnwrap(fullCtx.makeImage())

        let viewportH = 140
        let frame0 = try XCTUnwrap(fullPage.cropping(to: CGRect(x: 0, y: 0, width: fullW, height: viewportH)))
        let frame1 = try XCTUnwrap(fullPage.cropping(to: CGRect(x: 0, y: 50, width: fullW, height: viewportH)))
        let frame2 = try XCTUnwrap(fullPage.cropping(to: CGRect(x: 0, y: 100, width: fullW, height: viewportH)))

        var stitcher = CaptureScrollStitcher(direction: .vertical, maxOutputDimension: 600, maxOutputPixels: 2_000_000)
        XCTAssertEqual(stitcher.appendFrame(frame0), .seeded)
        XCTAssertEqual(stitcher.appendFrame(frame0), .unchanged)
        if case .stitched(let delta1) = stitcher.appendFrame(frame1) {
            XCTAssertTrue(abs(delta1 - 50) <= 2, "Expected ~50px vertical shift, got \(delta1)")
        } else {
            XCTFail("Expected vertical stitch for frame1")
        }
        if case .stitched(let delta2) = stitcher.appendFrame(frame2) {
            XCTAssertTrue(abs(delta2 - 50) <= 2, "Expected ~50px vertical shift, got \(delta2)")
        } else {
            XCTFail("Expected vertical stitch for frame2")
        }
        XCTAssertTrue(abs(Int(stitcher.currentPixelSize.height) - 240) <= 4)

        // Head/tail trim reduces final height non-destructively
        stitcher.headTrimFraction = 0.1
        stitcher.tailTrimFraction = 0.1
        let trimmed = try XCTUnwrap(stitcher.finalTrimmedImage())
        XCTAssertLessThan(trimmed.height, Int(stitcher.currentPixelSize.height))

        // Horizontal scroll stitching test
        let hW = 300, hH = 100
        let hCtx = try XCTUnwrap(CGContext(
            data: nil, width: hW, height: hH, bitsPerComponent: 8, bytesPerRow: hW * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for band in 0..<15 {
            hCtx.setFillColor(CGColor(
                red: CGFloat((band * 47 + 30) % 230) / 255.0,
                green: CGFloat((band * 89 + 50) % 230) / 255.0,
                blue: CGFloat((band * 127 + 70) % 230) / 255.0,
                alpha: 1.0
            ))
            hCtx.fill(CGRect(x: band * 20, y: 0, width: 20, height: hH))
        }
        let widePage = try XCTUnwrap(hCtx.makeImage())
        let hFrame0 = try XCTUnwrap(widePage.cropping(to: CGRect(x: 0, y: 0, width: 140, height: hH)))
        let hFrame1 = try XCTUnwrap(widePage.cropping(to: CGRect(x: 50, y: 0, width: 140, height: hH)))
        var hStitcher = CaptureScrollStitcher(direction: .horizontal)
        XCTAssertEqual(hStitcher.appendFrame(hFrame0), .seeded)
        if case .stitched(let dx) = hStitcher.appendFrame(hFrame1) {
            XCTAssertTrue(abs(dx - 50) <= 2, "Expected ~50px horizontal shift, got \(dx)")
        } else {
            XCTFail("Expected horizontal stitch for hFrame1")
        }
    }

    @MainActor
    func testJadePinning2ZoomEdgeFoldAndReopenLastClosed() {
        // 1. Zoom scale clamping & center preservation
        let zoomed = JadePinZoomModel.adjustedScale(current: 1.0, deltaY: 20)
        XCTAssertGreaterThan(zoomed, 1.0)
        XCTAssertEqual(JadePinZoomModel.adjustedScale(current: 3.0, deltaY: 50), JadePinZoomModel.maxScale)
        let scaled = JadePinZoomModel.scaledFrame(
            currentFrame: CGRect(x: 100, y: 100, width: 300, height: 200),
            baseSize: CGSize(width: 300, height: 200),
            nextScale: 1.5
        )
        XCTAssertEqual(scaled.width, 450)
        XCTAssertEqual(scaled.height, 300)

        // 2. Screen-edge micro-tab detection & folding/unfolding
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        XCTAssertEqual(JadePinEdgeDock.detectedFlushEdge(frame: CGRect(x: 1, y: 200, width: 280, height: 180), in: screen), .leading)
        XCTAssertEqual(JadePinEdgeDock.detectedFlushEdge(frame: CGRect(x: 1160, y: 200, width: 280, height: 180), in: screen), .trailing)
        let folded = JadePinEdgeDock.foldedFrame(for: CGRect(x: 1160, y: 200, width: 280, height: 180), edge: .trailing, on: screen)
        XCTAssertEqual(folded.width, JadePinEdgeDock.microTabWidth)
        XCTAssertEqual(folded.maxX, screen.maxX)

        // 3. JadePinOverlayManager reopen last closed pin
        let manager = JadePinOverlayManager()
        let id = UUID()
        manager.pin(assetID: id, payload: .image(NSImage(size: NSSize(width: 240, height: 160))), presentWindow: false)
        XCTAssertEqual(manager.count, 1)
        manager.unpin(assetID: id)
        XCTAssertEqual(manager.count, 0)
        XCTAssertTrue(manager.canReopenLastClosed)
        XCTAssertTrue(manager.reopenLastClosed(presentWindow: false))
        XCTAssertEqual(manager.count, 1)
        manager.dismissAll()
    }

    func testVisionIntelligenceTableTSVExtractionAndBarcodeClassification() throws {
        let blocks = [
            CaptureRecognizedTextBlock(rawText: "Item", normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.04)),
            CaptureRecognizedTextBlock(rawText: "Price", normalizedRect: CGRect(x: 0.5, y: 0.1, width: 0.2, height: 0.04)),
            CaptureRecognizedTextBlock(rawText: "Celadon", normalizedRect: CGRect(x: 0.1, y: 0.2, width: 0.2, height: 0.04)),
            CaptureRecognizedTextBlock(rawText: "120", normalizedRect: CGRect(x: 0.5, y: 0.2, width: 0.2, height: 0.04))
        ]
        let tsv = try XCTUnwrap(CaptureVisionIntelligenceEngine.extractTableTSV(from: blocks))
        XCTAssertEqual(tsv, "Item\tPrice\nCeladon\t120")

        XCTAssertEqual(CaptureDetectedBarcode.classify(payload: "https://primordialweave.dev"), .webURL(URL(string: "https://primordialweave.dev")!))
        XCTAssertEqual(CaptureDetectedBarcode.classify(payload: "WIFI:T:WPA;S:WeaveStudio;P:secret;;"), .wifi(ssid: "WeaveStudio"))
        XCTAssertEqual(CaptureDetectedBarcode.classify(payload: "plain-code-123"), .plainText)
    }

    func testPrecisionInstrumentsOKLCHWCAGAPCAAndFourWayPixelRuler() throws {
        // 1. OKLCH conversion accuracy on canonical white, black & celadon jade
        let white = WeaveRGBA(hex: 0xFFFFFF)
        let black = WeaveRGBA(hex: 0x000000)
        let jade = WeaveRGBA(hex: 0x67D0B1)
        XCTAssertEqual(AssetContextDetector.formattedColor(white, as: .oklch), "oklch(100.0% 0.000 0.0)")
        XCTAssertEqual(AssetContextDetector.formattedColor(black, as: .oklch), "oklch(0.0% 0.000 0.0)")
        let jadeOKLCH = WeaveOKLCH.from(rgba: jade)
        XCTAssertGreaterThan(jadeOKLCH.lightness, 0.72)
        XCTAssertGreaterThan(jadeOKLCH.chroma, 0.08)

        // 2. WCAG 2.2 + APCA W3 contrast analysis
        let bw = CaptureContrastAnalyzer.analyze(foreground: black, background: white)
        XCTAssertEqual(bw.wcagRatio, 21.0, accuracy: 0.05)
        XCTAssertEqual(bw.wcagGrade, .aaa)
        XCTAssertGreaterThan(bw.apcaLc, 100.0)
        XCTAssertTrue(bw.passesAPCABodyText)

        let ww = CaptureContrastAnalyzer.analyze(foreground: white, background: white)
        XCTAssertEqual(ww.wcagRatio, 1.0, accuracy: 0.01)
        XCTAssertEqual(ww.wcagGrade, .fail)

        // 3. 4-Way Automatic Pixel Ruler on a sharp 80x50 card inside a 200x150 canvas
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 200, height: 150, bitsPerComponent: 8, bytesPerRow: 200 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.08, green: 0.12, blue: 0.10, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 150))
        ctx.setFillColor(CGColor(red: 0.96, green: 0.98, blue: 0.97, alpha: 1.0))
        // Card occupies x=[60..<140] (80px), top-left y=[50..<100] (50px)
        ctx.fill(CGRect(x: 60, y: 50, width: 80, height: 50))
        let img = try XCTUnwrap(ctx.makeImage())

        let ruler = try XCTUnwrap(
            CapturePrecisionInstrumentEngine.measureFourWayRuler(
                in: img,
                normalizedSeed: CGPoint(x: 0.5, y: 0.5)
            )
        )
        XCTAssertEqual(ruler.widthPixels, 80)
        XCTAssertEqual(ruler.heightPixels, 50)
        XCTAssertEqual(ruler.label, "80 × 50 px")
    }

    // MARK: - Phase 3 Tests (`CAP-P3-01` ~ `CAP-P3-04`)

    @MainActor
    func testMultiImageNonDestructiveCompositionDiffCurtainAndAnimatedGIFExport() throws {
        // Build distinct 160x100 "Before" (dark obsidian) and "After" (celadon jade) test images
        func solidImage(width: Int, height: Int, r: CGFloat, g: CGFloat, b: CGFloat) throws -> CGImage {
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return try XCTUnwrap(ctx.makeImage())
        }

        let before = try solidImage(width: 160, height: 100, r: 0.08, g: 0.10, b: 0.12)
        let after = try solidImage(width: 160, height: 100, r: 0.40, g: 0.82, b: 0.69)

        // 1. Non-destructive multi-image canvas composition: append, hit-test, drag, resize, undo/redo, JSON round-trip & render
        let layer = try XCTUnwrap(
            CaptureCompositeImageLayer.make(
                from: after,
                rectNormalized: CGRect(x: 0.20, y: 0.20, width: 0.40, height: 0.40)
            )
        )
        var doc = CaptureAnnotationDocument()
        doc.appendCompositeImage(layer)
        XCTAssertEqual(doc.compositeImages.count, 1)
        XCTAssertFalse(doc.isEmpty)
        XCTAssertEqual(doc.hitTestCompositeImage(at: CGPoint(x: 0.35, y: 0.35)), layer.id)
        XCTAssertNil(doc.hitTestCompositeImage(at: CGPoint(x: 0.02, y: 0.02)))

        let moved = layer.translated(by: CGPoint(x: 0.15, y: 0.10))
        XCTAssertEqual(moved.rectNormalized.minX, 0.35, accuracy: 0.001)
        let resized = moved.resized(handle: .bottomRight, to: CGPoint(x: 0.90, y: 0.85))
        XCTAssertEqual(resized.rectNormalized.maxX, 0.90, accuracy: 0.001)

        let snap = doc.compositeImages
        XCTAssertTrue(doc.setCompositeImageLive(resized))
        doc.commitCompositeImageUndoCheckpoint(from: snap)
        XCTAssertTrue(doc.canUndo)

        // JSON persistence round-trip preserves composite layers
        let encoded = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(encoded))
        XCTAssertEqual(decoded.compositeImages.count, 1)
        XCTAssertEqual(decoded.compositeImages.first?.rectNormalized.maxX ?? 0, 0.90, accuracy: 0.001)

        let composited = try XCTUnwrap(decoded.render(onto: before))
        // Center of composite overlay should now sample bright celadon green channel
        let sampledOverlay = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: composited, normalizedPoint: CGPoint(x: 0.60, y: 0.55)))
        XCTAssertGreaterThan(Int(sampledOverlay.green), 170)

        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.compositeImages.first?.rectNormalized.minX ?? 0, 0.20, accuracy: 0.001)
        XCTAssertTrue(doc.undo())
        XCTAssertTrue(doc.compositeImages.isEmpty)
        XCTAssertTrue(doc.redo())
        XCTAssertEqual(doc.compositeImages.count, 1)

        // 2. Diff Curtain split frame & animated GIF exports
        let splitFrame = try XCTUnwrap(
            CaptureDiffCurtainEngine.renderComparisonFrame(
                before: before,
                after: after,
                mode: .curtainSplit,
                splitFraction: 0.5,
                showDivider: true
            )
        )
        let leftPixel = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: splitFrame, normalizedPoint: CGPoint(x: 0.2, y: 0.5)))
        let rightPixel = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: splitFrame, normalizedPoint: CGPoint(x: 0.8, y: 0.5)))
        XCTAssertLessThan(Int(leftPixel.green), 50)
        XCTAssertGreaterThan(Int(rightPixel.green), 170)

        let flipGIF = try XCTUnwrap(CaptureDiffCurtainEngine.exportDiffGIF(before: before, after: after, style: .twoFrameFlip))
        let flipSrc = try XCTUnwrap(CGImageSourceCreateWithData(flipGIF as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(flipSrc), 2)

        let wipeGIF = try XCTUnwrap(CaptureDiffCurtainEngine.exportDiffGIF(before: before, after: after, style: .curtainWipe))
        let wipeSrc = try XCTUnwrap(CGImageSourceCreateWithData(wipeGIF as CFData, nil))
        XCTAssertGreaterThanOrEqual(CGImageSourceGetCount(wipeSrc), 8)

        // 3. Headless Diff Curtain Jade Pin lifecycle
        let manager = JadePinOverlayManager()
        let beforeNS = NSImage(cgImage: before, size: NSSize(width: 160, height: 100))
        let afterNS = NSImage(cgImage: after, size: NSSize(width: 160, height: 100))
        manager.pinDiffComparison(before: beforeNS, after: afterNS, presentWindow: false)
        XCTAssertEqual(manager.count, 1)
        manager.dismissAll()
        XCTAssertEqual(manager.count, 0)
    }

    func testCaptureHistorySmartSearchOCRQRSourceAppPinyinAndMistZeroLeak() async throws {
        let vision = CaptureVisionAnalysisResult(
            textBlocks: [],
            cleanedFullText: "季度架构评审 Quarterly Review",
            tableTSV: nil,
            barcodes: [
                CaptureDetectedBarcode(
                    payload: "https://primordialweave.dev/release",
                    symbology: "VNBarcodeSymbologyQR",
                    normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)
                )
            ]
        )
        let indexPayload = CaptureSearchIndexBuilder.buildPayload(
            from: vision,
            sourceBundleID: "com.figma.Desktop",
            sourceAppName: "Figma"
        )
        XCTAssertTrue(indexPayload.contains("季度架构评审"))
        XCTAssertTrue(indexPayload.contains("[QR] https://primordialweave.dev/release"))
        XCTAssertTrue(indexPayload.contains("Figma"))

        let now = Date()
        let captureA = WeaveAsset(
            id: UUID(),
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            plainText: indexPayload,
            contentFingerprint: "capture-png:aaa",
            sourceBundleID: "com.figma.Desktop",
            isPinned: false,
            sourceAvailability: .available,
            byteCount: 2048,
            createdAt: now,
            updatedAt: now,
            tags: ["design-spec"]
        )
        let captureB = WeaveAsset(
            id: UUID(),
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            plainText: "Swift 6 Concurrency Diagnostics",
            contentFingerprint: "capture-png:bbb",
            sourceBundleID: "com.apple.dt.Xcode",
            isPinned: false,
            sourceAvailability: .available,
            byteCount: 1024,
            createdAt: now,
            updatedAt: now,
            tags: ["build-log"]
        )

        let resolver: (String) -> String? = { id in
            id == "com.figma.Desktop" ? "Figma" : "Xcode"
        }
        // Match by OCR text, QR payload, source App, tag, and Chinese Pinyin initials
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "Quarterly", mistEnabled: false, sourceAppNameProvider: resolver).map(\.id), [captureA.id])
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "primordialweave.dev", mistEnabled: false, sourceAppNameProvider: resolver).map(\.id), [captureA.id])
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "Xcode", mistEnabled: false, sourceAppNameProvider: resolver).map(\.id), [captureB.id])
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "design-spec", mistEnabled: false, sourceAppNameProvider: resolver).map(\.id), [captureA.id])
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "jdjgps", mistEnabled: false, sourceAppNameProvider: resolver).map(\.id), [captureA.id])

        // Mist Mode (`雾隐护盾`) zero side-channel leakage: OCR/QR/App queries must return empty
        XCTAssertTrue(CaptureHistorySearchFilter.filter([captureA, captureB], query: "Quarterly", mistEnabled: true, sourceAppNameProvider: resolver).isEmpty)
        XCTAssertTrue(CaptureHistorySearchFilter.filter([captureA, captureB], query: "Figma", mistEnabled: true, sourceAppNameProvider: resolver).isEmpty)
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "image", mistEnabled: true, sourceAppNameProvider: resolver).count, 2)

        // Persist OCR+QR payload into SQLite FTS5 and verify retrieval
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let published = try await repo.publishManagedAssets([
            .init(asset: captureA, title: "160 × 100 PNG", searchText: "screenshot", blobData: Data([0x89, 0x50, 0x4E, 0x47]))
        ])
        let storedID = try XCTUnwrap(published.first?.id)
        let indexed = try await repo.updateImageOCRText(id: storedID, ocrText: indexPayload)
        XCTAssertEqual(indexed?.ocrText, indexPayload)
        let ftsHits = try await repo.query(AssetQuery(scope: .deskResident, searchText: "primordialweave"))
        XCTAssertEqual(ftsHits.map(\.id), [storedID])
        await repo.close()
    }

    @MainActor
    func testCaptureFlowOperatorsSmartRedactGalleryFrameStitchAndMultiPagePDF() async throws {
        func makeBlockImage(width: Int, height: Int, hex: UInt32) throws -> CGImage {
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return try XCTUnwrap(ctx.makeImage())
        }

        let img1 = try makeBlockImage(width: 120, height: 80, hex: 0x67D0B1)
        let img2 = try makeBlockImage(width: 100, height: 60, hex: 0xD94F3D)

        // 1. Direct horizontal & vertical stitching math
        let vertical = try XCTUnwrap(CaptureFlowImageService.stitchImages([img1, img2], axis: .vertical, spacing: 10))
        XCTAssertEqual(vertical.width, 120)
        XCTAssertEqual(vertical.height, 80 + 60 + 10)

        let horizontal = try XCTUnwrap(CaptureFlowImageService.stitchImages([img1, img2], axis: .horizontal, spacing: 12))
        XCTAssertEqual(horizontal.width, 120 + 100 + 12)
        XCTAssertEqual(horizontal.height, 80)

        // 2. Direct multi-page PDF generation verified by CoreGraphics CGPDFDocument
        let pdfData = try XCTUnwrap(CaptureFlowImageService.exportMultiPagePDF(images: [img1, img2], title: "SpecPack"))
        let provider = try XCTUnwrap(CGDataProvider(data: pdfData as CFData))
        let pdfDoc = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertEqual(pdfDoc.numberOfPages, 2)

        // 3. End-to-end WorkflowOrchestrator execution chaining Smart Redact -> Gallery Frame -> Multi-Page PDF
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let png1 = try XCTUnwrap(CaptureFlowImageService.encodePNG(img1))
        let png2 = try XCTUnwrap(CaptureFlowImageService.encodePNG(img2))
        let now = Date()
        let a1 = WeaveAsset(
            id: UUID(), kind: .image, scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "capture-png:flow1", sourceBundleID: nil,
            isPinned: false, sourceAvailability: .available, byteCount: Int64(png1.count),
            createdAt: now, updatedAt: now
        )
        let a2 = WeaveAsset(
            id: UUID(), kind: .image, scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "capture-png:flow2", sourceBundleID: nil,
            isPinned: false, sourceAvailability: .available, byteCount: Int64(png2.count),
            createdAt: now, updatedAt: now
        )
        _ = try await repo.publishManagedAssets([
            .init(asset: a1, title: "Shot 1", searchText: "shot1", blobData: png1),
            .init(asset: a2, title: "Shot 2", searchText: "shot2", blobData: png2)
        ])

        let coordinator = CaptureCoordinator(repository: repo, pasteboardWriter: { _, _ in }, presentsOverlays: false)
        coordinator.autoIndexCapturesInBackground = false
        let capturePlugin = CapturePlugin(coordinator: coordinator)
        XCTAssertEqual(capturePlugin.flowSteps.count, 4)

        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: TaskEngine()
        )
        orchestrator.captureOperatorProvider = capturePlugin.flowOperatorProvider

        let pdfWorkflow = SerialWorkflowDefinition(
            name: "Capture Redact Frame PDF",
            steps: [
                WorkflowStep(kind: .captureSmartRedact(styleRaw: "secureMosaic", includeFaces: false)),
                WorkflowStep(kind: .captureGalleryFrame(backdropRaw: "songCeladon", aspectRaw: "auto", chromeRaw: "minimalMacOS", autoBalance: true, sealEnabled: true)),
                WorkflowStep(kind: .captureExportPDF(documentBaseName: "WeaveReport")),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
            ]
        )
        XCTAssertTrue(WorkflowValidator.validate(pdfWorkflow).isEmpty)
        orchestrator.saveWorkflow(pdfWorkflow)
        orchestrator.stageAssets([a1.id, a2.id])

        let produced = await orchestrator.runWorkflow(id: pdfWorkflow.id)
        XCTAssertEqual(orchestrator.runHistory.first?.state, .succeeded)
        let producedAsset = try XCTUnwrap(produced.first)
        XCTAssertEqual(producedAsset.kind, .file)
        if case .managedBlob(let blobID, let ext) = producedAsset.payloadLocation {
            XCTAssertEqual(ext, "pdf")
            let storedPDF = try await repo.readManagedBlob(id: blobID, fileExtension: ext)
            let storedProvider = try XCTUnwrap(CGDataProvider(data: storedPDF as CFData))
            let storedPDFDoc = try XCTUnwrap(CGPDFDocument(storedProvider))
            XCTAssertEqual(storedPDFDoc.numberOfPages, 2)
        } else {
            XCTFail("Expected managed PDF blob output")
        }

        coordinator.shutDown()
        await repo.close()
    }

    func testQuickRecorderStaticGIFRefreshesAndClearsInputOverlays() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let counter = OSAllocatedUnfairLock(initialState: 0)
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10), width: 320, height: 240, startUptime: started
        ) { count in counter.withLock { $0 = count } }
        defer { pipeline.abortSync() }
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000), type: .screen, effectiveTime: 0)
        try await Task.sleep(for: .milliseconds(100))
        pipeline.setLatestKeystroke(CaptureRecordingKeystrokeBadge(label: "⌘K", timestamp: ProcessInfo.processInfo.systemUptime - started))
        try await Task.sleep(for: .milliseconds(1_650))
        let afterExpiry = counter.withLock { $0 }
        XCTAssertGreaterThan(afterExpiry, 8, "A stationary desktop still needs frames while the badge is visible")
        XCTAssertLessThan(afterExpiry, 20, "Supplemental frames must respect the GIF rate")
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(counter.withLock { $0 }, afterExpiry, "The refresh chain must stop after the clean frame")
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        pipeline.endCapture(at: elapsed)
        let finished = await pipeline.finish(totalElapsed: elapsed)
        let result = try XCTUnwrap(finished)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(result.data as CFData, nil))
        let count = CGImageSourceGetCount(source)
        let base = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let last = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, count - 1, nil))
        var maxChanged = 0
        var duration = 0.0
        for index in 0..<count {
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, index, nil))
            maxChanged = max(maxChanged, try recordingChangedPixelCount(image, comparedTo: base))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            duration += (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? 0
        }
        XCTAssertGreaterThan(maxChanged, 100, "The exported GIF must contain the actual shortcut bubble")
        XCTAssertLessThan(try recordingChangedPixelCount(last, comparedTo: base), 10, "The final frame must be clean")
        XCTAssertEqual(duration, elapsed, accuracy: 0.12, "A long static tail must retain its elapsed duration")
    }

    func testQuickRecorderStaticMP4PauseResumeClearsDynamicOverlaysAndPreservesDuration() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let counter = OSAllocatedUnfairLock(initialState: 0)
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .mp4, fps: 20, capturesSystemAudio: true, showsClickRipples: false, showsKeystrokes: false),
            width: 320, height: 240, startUptime: started
        ) { count in counter.withLock { $0 = count } }
        defer { pipeline.abortSync() }
        try pipeline.prepareMP4WriterIfNeeded()
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000), type: .screen, effectiveTime: 0)
        try await Task.sleep(for: .milliseconds(120))
        let pauseStarted = ProcessInfo.processInfo.systemUptime
        pipeline.setPaused(true)
        try await Task.sleep(for: .milliseconds(450))
        let resumeTime = ProcessInfo.processInfo.systemUptime
        pipeline.setPaused(false)
        pipeline.enqueueSampleBuffer(
            try makeRecordingAudioSample(at: 1_000 + resumeTime - started + 0.01),
            type: .audio, effectiveTime: resumeTime - started + 0.01
        )
        // Simulates enabling the existing input monitor after recording has begun.
        pipeline.setLatestKeystroke(CaptureRecordingKeystrokeBadge(label: "⌘L", timestamp: resumeTime - started))
        try await Task.sleep(for: .milliseconds(300))
        pipeline.setLatestKeystroke(nil)
        pipeline.appendRipple(CaptureRecordingClickRipple(normalizedPoint: CGPoint(x: 0.5, y: 0.5), timestamp: ProcessInfo.processInfo.systemUptime - started))
        try await Task.sleep(for: .milliseconds(120))
        pipeline.clearRipples()
        try await Task.sleep(for: .milliseconds(180))
        let afterClear = counter.withLock { $0 }
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertEqual(counter.withLock { $0 }, afterClear, "Disabling both overlays must stop supplemental encoding")
        let end = ProcessInfo.processInfo.systemUptime
        pipeline.endCapture(at: end - started)
        // A late SCK callback during stopCapture must not extend the frozen endpoint.
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_100), type: .screen, effectiveTime: end - started + 1)
        let activeDuration = end - started - (resumeTime - pauseStarted)
        let finished = await pipeline.finish(totalElapsed: activeDuration)
        let result = try XCTUnwrap(finished)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("weavepivot-recorder-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("static.mp4")
        try result.data.write(to: url)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, activeDuration, accuracy: 0.12)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        let context = CIContext()
        var images: [CGImage] = []
        var shortcutImages: [CGImage] = []
        var lastPTS: CMTime?
        while let sample = output.copyNextSampleBuffer() {
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            if let lastPTS { XCTAssertGreaterThan(CMTimeCompare(pts, lastPTS), 0) }
            lastPTS = pts
            let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
            let image = CIImage(cvPixelBuffer: buffer)
            let decoded = try XCTUnwrap(context.createCGImage(image, from: image.extent))
            images.append(decoded)
            if pts.seconds < pauseStarted - started + 0.25 {
                shortcutImages.append(decoded)
            }
        }
        XCTAssertEqual(reader.status, .completed)
        let base = try XCTUnwrap(images.first)
        let last = try XCTUnwrap(images.last)
        let maximumDifference = try shortcutImages.map { try recordingChangedPixelCount($0, comparedTo: base) }.max() ?? 0
        XCTAssertGreaterThan(maximumDifference, 100, "A new shortcut after a static pause must appear in the encoded MP4")
        XCTAssertLessThan(try recordingChangedPixelCount(last, comparedTo: base), 20)
        XCTAssertEqual(result.durationSeconds, activeDuration, accuracy: 0.12)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let audioTrack = try XCTUnwrap(audioTracks.first)
        let audioRange = try await audioTrack.load(.timeRange)
        XCTAssertLessThan(audioRange.start.seconds, 0.35, "The first audio packet after resume must already exclude the pause")
    }

    func testQuickRecorderPreservesSourceFrameTimingDespiteCallbackDelay() async throws {
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10), width: 320, height: 240
        ) { _ in }
        defer { pipeline.abortSync() }
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000), type: .screen, effectiveTime: 0)
        // The second frame was captured at 200 ms but its callback was delayed to 700 ms.
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000.2), type: .screen, effectiveTime: 0.7)
        pipeline.endCapture(at: 1)
        let finished = await pipeline.finish(totalElapsed: 1)
        let result = try XCTUnwrap(finished)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(result.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let delay = try XCTUnwrap(gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
        XCTAssertEqual(delay, 0.2, accuracy: 0.01, "Encoding must use capture time, preserving audio/video alignment")
    }

    func testQuickRecorderFinishingWhilePausedRetainsTheStaticTail() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .mp4, fps: 20), width: 320, height: 240, startUptime: started
        ) { _ in }
        defer { pipeline.abortSync() }
        try pipeline.prepareMP4WriterIfNeeded()
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000), type: .screen, effectiveTime: 0)
        try await Task.sleep(for: .milliseconds(350))
        let pauseElapsed = ProcessInfo.processInfo.systemUptime - started
        pipeline.setPaused(true)
        try await Task.sleep(for: .milliseconds(150))
        pipeline.endCapture(at: ProcessInfo.processInfo.systemUptime - started)
        let finished = await pipeline.finish(totalElapsed: pauseElapsed)
        let result = try XCTUnwrap(finished)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("weavepivot-paused-recorder-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("paused.mp4")
        try result.data.write(to: url)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, pauseElapsed, accuracy: 0.08)
        XCTAssertEqual(result.durationSeconds, pauseElapsed, accuracy: 0.02)
    }

    func testQuickRecorderLatePreResumeFrameCannotReplaceOverlayBackground() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10), width: 320, height: 240, startUptime: started
        ) { _ in }
        defer { pipeline.abortSync() }
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000), type: .screen, effectiveTime: 0)
        try await Task.sleep(for: .milliseconds(100))
        let pauseStarted = ProcessInfo.processInfo.systemUptime
        pipeline.setPaused(true)
        try await Task.sleep(for: .milliseconds(100))
        let greenElapsed = ProcessInfo.processInfo.systemUptime - started
        pipeline.enqueueSampleBuffer(
            try makeStaticRecordingSample(at: 1_000 + greenElapsed, red: 20, green: 180, blue: 30),
            type: .screen, effectiveTime: greenElapsed
        )
        try await Task.sleep(for: .milliseconds(100))
        let resumeTime = ProcessInfo.processInfo.systemUptime
        pipeline.setPaused(false)
        // Captured later than the last cached frame but before resume: this callback
        // must neither encode nor overwrite the background used for later key frames.
        let staleElapsed = (greenElapsed + resumeTime - started) * 0.5
        pipeline.enqueueSampleBuffer(
            try makeStaticRecordingSample(at: 1_000 + staleElapsed, red: 220, green: 20, blue: 30),
            type: .screen, effectiveTime: ProcessInfo.processInfo.systemUptime - started
        )
        pipeline.setLatestKeystroke(CaptureRecordingKeystrokeBadge(label: "⌘K", timestamp: resumeTime - started))
        try await Task.sleep(for: .milliseconds(350))
        let end = ProcessInfo.processInfo.systemUptime
        pipeline.endCapture(at: end - started)
        let finished = await pipeline.finish(totalElapsed: end - started - (resumeTime - pauseStarted))
        let result = try XCTUnwrap(finished)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(result.data as CFData, nil))
        var greenFrames = 0
        var redFrames = 0
        for index in 0..<CGImageSourceGetCount(source) {
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, index, nil))
            let pixel = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: image, normalizedPoint: CGPoint(x: 0.1, y: 0.1)))
            if Int(pixel.green) > Int(pixel.red) + 80 { greenFrames += 1 }
            if Int(pixel.red) > Int(pixel.green) + 80 { redFrames += 1 }
        }
        XCTAssertGreaterThan(greenFrames, 2, "Frames captured while paused must remain available after resume")
        XCTAssertEqual(redFrames, 0, "A late pre-resume frame must never become the background of a new overlay")
    }

    func testQuickRecorderGIFFrameLimitCannotRetainAnOverlay() async throws {
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10, maxGIFFrames: 30), width: 320, height: 240
        ) { _ in }
        defer { pipeline.abortSync() }
        // A burst with deterministic source timestamps fills the bounded GIF buffer
        // while a badge is still visible; the extra source frame must erase it.
        pipeline.setLatestKeystroke(CaptureRecordingKeystrokeBadge(label: "⌘K", timestamp: 2.7))
        for index in 0...30 {
            let elapsed = Double(index) * 0.101
            pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000 + elapsed), type: .screen, effectiveTime: elapsed)
        }
        pipeline.endCapture(at: 3.2)
        let finished = await pipeline.finish(totalElapsed: 3.2)
        let result = try XCTUnwrap(finished)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(result.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 30)
        let first = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let last = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 29, nil))
        XCTAssertLessThan(try recordingChangedPixelCount(last, comparedTo: first), 10)
    }

    func testQuickRecorderCancelStopsPendingOverlayRefresh() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let counter = OSAllocatedUnfairLock(initialState: 0)
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10), width: 320, height: 240, startUptime: started
        ) { count in counter.withLock { $0 = count } }
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000), type: .screen, effectiveTime: 0)
        try await Task.sleep(for: .milliseconds(100))
        pipeline.setLatestKeystroke(CaptureRecordingKeystrokeBadge(label: "⌘K", timestamp: ProcessInfo.processInfo.systemUptime - started))
        try await Task.sleep(for: .milliseconds(150))
        pipeline.abortSync()
        let count = counter.withLock { $0 }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(counter.withLock { $0 }, count)
        let result = await pipeline.finish(totalElapsed: ProcessInfo.processInfo.systemUptime - started)
        XCTAssertNil(result, "Cancellation must discard the cached source and encoded GIF frames")
    }

    private func makeStaticRecordingSample(at seconds: Double, red: UInt8 = 26, green: UInt8 = 26, blue: UInt8 = 30) throws -> SendableSampleBufferBox {
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 320, 240, kCVPixelFormatType_32BGRA, nil, &buffer), kCVReturnSuccess)
        let pixelBuffer = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        let address = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixelBuffer))
        let pixels = address.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(pixelBuffer)
        for y in 0..<240 {
            for x in 0..<320 {
                let offset = y * stride + x * 4
                pixels[offset] = blue
                pixels[offset + 1] = green
                pixels[offset + 2] = red
                pixels[offset + 3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        var description: CMVideoFormatDescription?
        XCTAssertEqual(CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescriptionOut: &description), noErr)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 60_000), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescription: try XCTUnwrap(description), sampleTiming: &timing, sampleBufferOut: &sample), noErr)
        return SendableSampleBufferBox(buffer: try XCTUnwrap(sample))
    }

    private func makeRecordingAudioSample(at seconds: Double) throws -> SendableSampleBufferBox {
        var format = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0
        )
        var description: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description), noErr)
        var block: CMBlockBuffer?
        let byteCount = 4_800 * 4
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: byteCount, flags: 0, blockBufferOut: &block), noErr)
        let data = try XCTUnwrap(block)
        XCTAssertEqual(CMBlockBufferFillDataBytes(with: 0, blockBuffer: data, offsetIntoDestination: 0, dataLength: byteCount), noErr)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 60_000), decodeTimeStamp: .invalid)
        var size = 4
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: data, formatDescription: try XCTUnwrap(description), sampleCount: 4_800, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample), noErr)
        return SendableSampleBufferBox(buffer: try XCTUnwrap(sample))
    }

    private func recordingChangedPixelCount(_ image: CGImage, comparedTo base: CGImage) throws -> Int {
        func pixels(_ source: CGImage) throws -> [UInt8] {
            let context = try XCTUnwrap(CGContext(data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: source.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
            return Array(UnsafeBufferPointer(start: try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self), count: source.width * source.height * 4))
        }
        let actual = try pixels(image)
        let reference = try pixels(base)
        return stride(from: 0, to: min(actual.count, reference.count), by: 4).filter { index in
            (0..<3).contains { abs(Int(actual[index + $0]) - Int(reference[index + $0])) > 15 }
        }.count
    }

    func testQuickRecorderOverlaysClickRipplesKeystrokesAndGIFHeadTailTrimmer() throws {
        // 1. Options & conflict-free 6th shortcut registration (`⌃⇧⌘7`)
        let gifOpts = CaptureRecordingOptions(format: .gif, fps: 30)
        XCTAssertEqual(gifOpts.effectiveFPS, 10)
        let mp4Opts = CaptureRecordingOptions(format: .mp4, fps: 30)
        XCTAssertEqual(mp4Opts.effectiveFPS, 30)

        let defaults = GlobalShortcutAction.allCases.map(\.defaultCombination)
        XCTAssertEqual(Set(defaults).count, defaults.count)
        XCTAssertEqual(GlobalShortcutAction.captureQuickRecord.ownerPluginID, CapturePlugin.pluginID)

        // 2. Click ripple & keystroke badge lifecycle + privacy guard (plain typing suppressed)
        let ripple = CaptureRecordingClickRipple(normalizedPoint: CGPoint(x: 0.5, y: 0.5), timestamp: 1.0)
        XCTAssertNil(ripple.progress(at: 0.5))
        XCTAssertNotNil(ripple.progress(at: 1.2))
        XCTAssertGreaterThan(ripple.opacity(at: 1.1), ripple.opacity(at: 1.4))
        XCTAssertNil(ripple.progress(at: 2.0))

        XCTAssertEqual(
            CaptureRecordingKeystrokeBadge.formatKeystroke(characters: "c", modifiers: [.command], keyCode: 8),
            "⌘C"
        )
        XCTAssertEqual(
            CaptureRecordingKeystrokeBadge.formatKeystroke(characters: nil, modifiers: [], keyCode: 36),
            "⏎"
        )
        // Plain typing without primary modifier must NOT leak into overlay bubbles
        XCTAssertNil(
            CaptureRecordingKeystrokeBadge.formatKeystroke(characters: "p", modifiers: [], keyCode: 35)
        )

        // 3. Overlay compositor draws ripple & keystroke pill visibly onto frame
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 240, height: 160, bitsPerComponent: 8, bytesPerRow: 240 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
        let baseFrame = try XCTUnwrap(ctx.makeImage())

        let composited = CaptureRecordingOverlayCompositor.composite(
            frame: baseFrame,
            at: 1.15,
            ripples: [ripple],
            keystroke: CaptureRecordingKeystrokeBadge(label: "⇧⌘6", timestamp: 1.0)
        )
        let centerPixel = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: composited, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertGreaterThan(Int(centerPixel.green), 40)

        // 4. Native ImageIO GIF head/tail frame trimmer
        let frames = (0..<10).map { _ in (image: baseFrame, delaySeconds: 0.1) }
        let fullGIF = try XCTUnwrap(CaptureDiffCurtainEngine.encodeAnimatedGIF(frames: frames, maxDimension: 320))
        let fullSrc = try XCTUnwrap(CGImageSourceCreateWithData(fullGIF as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(fullSrc), 10)

        let trimmedGIF = try XCTUnwrap(
            CaptureRecordingTrimmer.trimGIF(
                data: fullGIF,
                range: CaptureRecordingTrimRange(startFraction: 0.2, endFraction: 0.7)
            )
        )
        let trimmedSrc = try XCTUnwrap(CGImageSourceCreateWithData(trimmedGIF as CFData, nil))
        let trimmedCount = CGImageSourceGetCount(trimmedSrc)
        XCTAssertGreaterThanOrEqual(trimmedCount, 4)
        XCTAssertLessThanOrEqual(trimmedCount, 6)
    }

    /// Regression for `F-02` (`CMT-12`): Smart Redact must catch both clean API keys and Vision OCR
    /// spellcheck-corrupted tokens (`SK-test..123456789Q...`) without false-positiving on normal prose.
    func testSmartRedactCatchesOCRNoisySecretTokensWithoutFalsePositives() {
        let cleanHits = CaptureSmartRedactEngine.detectSensitiveSpans(
            in: "API Key: sk-test_1234567890abcdefghijklmnop"
        )
        XCTAssertEqual(cleanHits.count, 1)
        XCTAssertEqual(cleanHits.first?.category, .secretToken)

        // Exact Vision OCR output observed in 2026-12-01 test report when red spellcheck underline touched `_`
        let noisyHits = CaptureSmartRedactEngine.detectSensitiveSpans(
            in: "Fake Key: SK-test..123456789QabcdetghiikImnop"
        )
        XCTAssertEqual(noisyHits.count, 1)
        XCTAssertEqual(noisyHits.first?.category, .secretToken)

        let ghHits = CaptureSmartRedactEngine.detectSensitiveSpans(
            in: "Token ghp.1234567890abcdef12345678"
        )
        XCTAssertEqual(ghHits.count, 1)
        XCTAssertEqual(ghHits.first?.category, .secretToken)

        // Normal hyphenated identifiers/filenames must NOT false-positive
        let benignHits = CaptureSmartRedactEngine.detectSensitiveSpans(
            in: "desk-grid-layout-component and capture-studio-preview-surface"
        )
        XCTAssertTrue(benignHits.isEmpty, "Unexpected false positive on benign text: \(benignHits)")
    }

    /// Regression for `F-03` (`CMT-16`): Strictly offline translation infers `zh-Hans ↔ en` locally with zero network calls.
    func testOfflineTranslationLanguagePairInferenceAndEmptyGuard() async {
        let zhPair = CaptureOfflineTranslationEngine.inferLanguagePair(for: "青玉织枢离线截图工作台")
        XCTAssertEqual(zhPair.sourceCode, "zh-Hans")
        XCTAssertEqual(zhPair.targetCode, "en")

        let enPair = CaptureOfflineTranslationEngine.inferLanguagePair(for: "WeavePivot offline capture studio")
        XCTAssertEqual(enPair.sourceCode, "en")
        XCTAssertEqual(enPair.targetCode, "zh-Hans")

        let emptyOutcome = await CaptureOfflineTranslationEngine.translateStrictlyOffline("   \n  ")
        if case .failed = emptyOutcome {
            // expected
        } else {
            XCTFail("Expected .failed for blank text, got \(emptyOutcome)")
        }
    }

    /// Regression for `F-04` & `O-01` (`CMT-15`): Jade Pinning preserves zoomScale, opacity, and frame across close & reopen,
    /// and resolves localized accessibility keys cleanly.
    @MainActor
    func testJadePinOverlayManagerPreservesZoomOpacityAndFrameOnReopen() throws {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 320, height: 200, bitsPerComponent: 8, bytesPerRow: 320 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.5, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 200))
        let cg = try XCTUnwrap(ctx.makeImage())
        let img = NSImage(cgImage: cg, size: NSSize(width: 320, height: 200))

        let manager = JadePinOverlayManager(localize: { key in "L:\(key)" })
        let id = UUID()
        manager.pin(assetID: id, payload: .image(img), presentWindow: false)

        let expectedFrame = CGRect(x: 240, y: 180, width: 720, height: 450)
        let customState = JadePinnedWindowRestoreState(zoomScale: 2.25, opacity: 0.65, frame: expectedFrame)
        manager.applyRestoreState(customState, to: id)

        manager.unpin(assetID: id)
        XCTAssertFalse(manager.isHeld(id))
        XCTAssertTrue(manager.canReopenLastClosed)

        XCTAssertTrue(manager.reopenLastClosed(presentWindow: false))
        let restored = try XCTUnwrap(manager.restoreState(for: id))
        XCTAssertEqual(restored.zoomScale, 2.25, accuracy: 0.001)
        XCTAssertEqual(restored.opacity, 0.65, accuracy: 0.001)
        XCTAssertEqual(restored.frame.size.width, expectedFrame.size.width, accuracy: 1.0)
        XCTAssertEqual(restored.frame.size.height, expectedFrame.size.height, accuracy: 1.0)

        manager.dismissAll()
    }

    /// Verifies Song-Porcelain Gallery Frame's lower-right Vermilion Seal uses the optically-aligned
    /// pure-vector Han Miuzhuan `織` cinnabar seal (`汉印满白文 · 缪篆「織」字朱砂印章`) matching Song Scroll Painting.
    func testGalleryFrameHanMiuzhuanZhiSealRendersCinnabarAndIvoryIntaglioStrokes() throws {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 1280, height: 800, bitsPerComponent: 8, bytesPerRow: 1280 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.14, green: 0.22, blue: 0.20, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 1280, height: 800))
        let src = try XCTUnwrap(ctx.makeImage())

        let config = CaptureGalleryFrameConfig(
            isEnabled: true,
            backdrop: .xuanPaperInk,
            aspectPreset: .auto,
            windowChrome: .minimalMacOS,
            autoBalancePadding: false,
            showsVermilionSeal: true
        )
        let framed = try XCTUnwrap(CaptureGalleryFrameRenderer.render(image: src, config: config))

        // Crop bottom-right 96×96 px around the lower-right outer-margin seal
        let cropSize = min(96, min(framed.width, framed.height))
        let cropRect = CGRect(
            x: framed.width - cropSize,
            y: framed.height - cropSize,
            width: cropSize,
            height: cropSize
        )
        let corner = try XCTUnwrap(framed.cropping(to: cropRect))

        var cinnabarPixels = 0
        var ivoryGlyphPixels = 0
        let sampleGrid = 36
        for gy in 0..<sampleGrid {
            for gx in 0..<sampleGrid {
                let pt = CGPoint(x: (Double(gx) + 0.5) / Double(sampleGrid), y: (Double(gy) + 0.5) / Double(sampleGrid))
                if let px = CapturePrecisionInstrumentEngine.sampleRGBA(in: corner, normalizedPoint: pt) {
                    if Int(px.red) > 135 && Int(px.green) < 75 && Int(px.blue) < 60 {
                        cinnabarPixels += 1
                    } else if Int(px.red) > 225 && Int(px.green) > 215 && Int(px.blue) > 200 {
                        ivoryGlyphPixels += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(cinnabarPixels, 80, "Expected rich cinnabar seal field in lower-right corner")
        XCTAssertGreaterThan(ivoryGlyphPixels, 15, "Expected crisp paper-ivory Miuzhuan `織` intaglio strokes inside seal")

        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            if let png = try? SystemScreenCaptureBroker.encodePNG(from: corner) {
                try png.write(to: dirURL.appendingPathComponent("gallery-frame-han-zhi-seal.png"), options: .atomic)
            }
        }
    }

    /// Regression for in-place annotation double-click activation & toolbar clipping bugs (`CAP-P1-03`):
    /// verifies first-mouse delivery, non-focus-stealing panel behavior, immediate pass-through toggle,
    /// stationary main toolbar anchoring, and unclipped panel sizing when the contextual style strip expands.
    @MainActor
    func testInlineAnnotationPanelsAcceptFirstMouseAndExpandWithoutClipping() throws {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let midSelection = CGRect(x: 260, y: 320, width: 800, height: 320)

        // 1. Expanding below selection keeps top edge (`maxY`) stationary so main toolbar buttons never jump under pointer
        let compact = CaptureInlineToolbarGeometry.resolvePlacement(
            selectionRect: midSelection,
            contentSize: CGSize(width: 784, height: 64),
            visibleBounds: bounds
        )
        let expanded = CaptureInlineToolbarGeometry.resolvePlacement(
            selectionRect: midSelection,
            contentSize: CGSize(width: 784, height: 112),
            visibleBounds: bounds
        )
        XCTAssertFalse(compact.dockedAbove)
        XCTAssertFalse(expanded.dockedAbove)
        XCTAssertEqual(compact.frame.maxY, expanded.frame.maxY, accuracy: 1.0)
        XCTAssertGreaterThanOrEqual(expanded.frame.height, 112)
        XCTAssertGreaterThanOrEqual(expanded.frame.width, 784)

        // 2. Near bottom edge flips above selection and keeps bottom edge (`minY`) stationary as style strip expands upward
        let lowSelection = CGRect(x: 260, y: 40, width: 800, height: 300)
        let aboveCompact = CaptureInlineToolbarGeometry.resolvePlacement(
            selectionRect: lowSelection,
            contentSize: CGSize(width: 784, height: 64),
            visibleBounds: bounds
        )
        let aboveExpanded = CaptureInlineToolbarGeometry.resolvePlacement(
            selectionRect: lowSelection,
            contentSize: CGSize(width: 960, height: 116),
            visibleBounds: bounds
        )
        XCTAssertTrue(aboveCompact.dockedAbove)
        XCTAssertTrue(aboveExpanded.dockedAbove)
        XCTAssertEqual(aboveCompact.frame.minY, aboveExpanded.frame.minY, accuracy: 1.0)
        XCTAssertGreaterThanOrEqual(aboveExpanded.frame.width, 960)
        XCTAssertGreaterThanOrEqual(aboveExpanded.frame.height, 116)

        // 3. Live NSPanel instances accept first mouse without stealing key focus and sync mouse pass-through immediately
        let state = CaptureInlineAnnotationState()
        let canvasPanel = CaptureInlineCanvasOverlayPanel(state: state, localize: { $0 })
        let toolbarPanel = CaptureInlineToolbarPanel(
            state: state,
            localize: { $0 },
            onToolChanged: {},
            onCopyAndDone: {},
            onCollectToDesk: {},
            onSave: {},
            onPin: {},
            onOCR: {},
            onCancel: {}
        )
        defer {
            canvasPanel.orderOut(nil)
            toolbarPanel.orderOut(nil)
        }

        XCTAssertTrue(canvasPanel.becomesKeyOnlyIfNeeded)
        XCTAssertTrue(toolbarPanel.becomesKeyOnlyIfNeeded)
        XCTAssertEqual(canvasPanel.contentView?.acceptsFirstMouse(for: nil), true)
        XCTAssertEqual(toolbarPanel.contentView?.acceptsFirstMouse(for: nil), true)

        XCTAssertTrue(canvasPanel.ignoresMouseEvents)
        state.activeTool = .rectangle
        canvasPanel.updateSelectionFrame(midSelection)
        XCTAssertFalse(canvasPanel.ignoresMouseEvents)

        toolbarPanel.reposition(around: midSelection, explicitContentSize: CGSize(width: 820, height: 114))
        XCTAssertGreaterThanOrEqual(toolbarPanel.frame.width, 820)
        XCTAssertGreaterThanOrEqual(toolbarPanel.frame.height, 114)
    }

    /// Regression for circular brush Mosaic/Blur, single-dot Brush/dark-mode Highlighter,
    /// and hollow Rectangle/Ellipse direct handle resizing (`CAP-P1-04`, `CAP-P2-01`).
    func testCircularBrushMosaicBlurDarkHighlighterAndHollowShapeHitAndResize() throws {
        // 1. Build a crisp 320×200 high-contrast checkerboard image on a dark background
        let w = 320, h = 200
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.08, green: 0.10, blue: 0.12, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1.0))
        for y in stride(from: 0, to: h, by: 4) {
            for x in stride(from: 0, to: w, by: 4) where ((x / 4 + y / 4) % 2 == 0) {
                ctx.fill(CGRect(x: x, y: y, width: 4, height: 4))
            }
        }
        let checkerboard = try XCTUnwrap(ctx.makeImage())

        // 2. Circular brush diameter scales monotonically with lineWidthScale
        let dSmall = CaptureAnnotationDocument.redactionBrushDiameter(lineWidthScale: 0.65, canvasMinDimension: 600)
        let dMed = CaptureAnnotationDocument.redactionBrushDiameter(lineWidthScale: 1.0, canvasMinDimension: 600)
        let dLarge = CaptureAnnotationDocument.redactionBrushDiameter(lineWidthScale: 2.25, canvasMinDimension: 600)
        XCTAssertLessThan(dSmall, dMed)
        XCTAssertLessThan(dMed, dLarge)

        // 3. Circular brush Mosaic & Blur only alter pixels under their brush strokes and round-trip cleanly via JSON
        var doc = CaptureAnnotationDocument()
        let mosaicBrush = CaptureAnnotationItem(
            tool: .mosaic,
            startNormalized: CGPoint(x: 0.15, y: 0.25),
            endNormalized: CGPoint(x: 0.45, y: 0.25),
            lineWidthScale: 1.5,
            points: [CGPoint(x: 0.15, y: 0.25), CGPoint(x: 0.30, y: 0.25), CGPoint(x: 0.45, y: 0.25)]
        )
        let blurBrush = CaptureAnnotationItem(
            tool: .blur,
            startNormalized: CGPoint(x: 0.15, y: 0.72),
            endNormalized: CGPoint(x: 0.45, y: 0.72),
            lineWidthScale: 1.5,
            points: [CGPoint(x: 0.15, y: 0.72), CGPoint(x: 0.30, y: 0.72), CGPoint(x: 0.45, y: 0.72)]
        )
        doc.append(mosaicBrush)
        doc.append(blurBrush)

        XCTAssertTrue(mosaicBrush.hitTest(normalizedPoint: CGPoint(x: 0.30, y: 0.25)))
        XCTAssertFalse(mosaicBrush.hitTest(normalizedPoint: CGPoint(x: 0.85, y: 0.85)))
        let movedBrush = mosaicBrush.translated(by: CGPoint(x: 0.1, y: 0.0))
        XCTAssertEqual(movedBrush.points[1].x, 0.40, accuracy: 0.001)

        let json = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(json))
        XCTAssertEqual(decoded.items.count, 2)
        XCTAssertEqual(decoded.items[0].points.count, 3)

        let renderedRedacted = try XCTUnwrap(doc.render(onto: checkerboard))
        // Untouched corner (0.90, 0.90) stays identical to original checkerboard; brushed centers are blurred/averaged
        let origUntouched = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: checkerboard, normalizedPoint: CGPoint(x: 0.90, y: 0.90)))
        let afterUntouched = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: renderedRedacted, normalizedPoint: CGPoint(x: 0.90, y: 0.90)))
        XCTAssertEqual(origUntouched, afterUntouched)

        // 4. Highlighter remains vividly visible over a solid dark background (no dark-mode multiply blackout!)
        let darkCtx = try XCTUnwrap(CGContext(
            data: nil, width: 200, height: 120, bitsPerComponent: 8, bytesPerRow: 200 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        darkCtx.setFillColor(CGColor(red: 0.05, green: 0.06, blue: 0.07, alpha: 1.0))
        darkCtx.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        let darkImg = try XCTUnwrap(darkCtx.makeImage())

        var hlDoc = CaptureAnnotationDocument()
        hlDoc.append(CaptureAnnotationItem(
            tool: .highlighter,
            startNormalized: CGPoint(x: 0.5, y: 0.5),
            endNormalized: CGPoint(x: 0.5, y: 0.5),
            strokeHex: 0xE6A23C,
            lineWidthScale: 1.5,
            points: [CGPoint(x: 0.5, y: 0.5)] // Single-click dot!
        ))
        let renderedHL = try XCTUnwrap(hlDoc.render(onto: darkImg))
        let centerHL = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: renderedHL, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertGreaterThan(Int(centerHL.red), 75, "Amber highlighter dot must remain brightly visible over dark backgrounds")

        // 5. Hollow rectangle hits border for dragging, skips empty interior for nested drawing, and resizes cleanly via handle
        let rectItem = CaptureAnnotationItem(
            tool: .rectangle,
            startNormalized: CGPoint(x: 0.2, y: 0.2),
            endNormalized: CGPoint(x: 0.7, y: 0.7),
            fillStyle: .stroke
        )
        XCTAssertTrue(rectItem.hitTest(normalizedPoint: CGPoint(x: 0.2, y: 0.45)))
        XCTAssertFalse(rectItem.hitTest(normalizedPoint: CGPoint(x: 0.45, y: 0.45)))
        let resizedRect = rectItem.resized(handle: .bottomRight, to: CGPoint(x: 0.85, y: 0.82))
        XCTAssertEqual(resizedRect.normalizedBoundingRect.maxX, 0.85, accuracy: 0.001)
        XCTAssertEqual(resizedRect.normalizedBoundingRect.maxY, 0.82, accuracy: 0.001)

        // 6. Text corner handle scales font size (`lineWidthScale`), and Magnifier rim handle scales loupe radius
        let textItem = CaptureAnnotationItem(
            tool: .text,
            startNormalized: CGPoint(x: 0.2, y: 0.2),
            endNormalized: CGPoint(x: 0.2, y: 0.2),
            text: "WeavePivot",
            lineWidthScale: 1.0
        )
        let enlargedText = textItem.resized(handle: .bottomRight, to: CGPoint(x: 0.5, y: 0.34))
        XCTAssertGreaterThan(enlargedText.lineWidthScale, 1.4)

        let magItem = CaptureAnnotationItem(
            tool: .magnifier,
            startNormalized: CGPoint(x: 0.5, y: 0.5),
            endNormalized: CGPoint(x: 0.5, y: 0.5),
            lineWidthScale: 1.0
        )
        let enlargedMag = magItem.resized(handle: .middleRight, to: CGPoint(x: 0.68, y: 0.5), canvasAspectRatio: 1.0)
        XCTAssertGreaterThan(enlargedMag.magnifierRadiusNormalized, magItem.magnifierRadiusNormalized)
    }

    /// Regression for circular optical Spotlight (matching Magnifier ring) and borderless direct-in-rectangle canvas text editor (`CAP-P1-04`).
    @MainActor
    func testCircularSpotlightGeometryRenderingResizeAndBorderlessTextEditor() throws {
        // 1. Bright uniform 300×200 canvas to inspect circular even-odd dimming cutout
        let w = 300, h = 200
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.92, green: 0.94, blue: 0.93, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let brightCanvas = try XCTUnwrap(ctx.makeImage())

        // Single-click circular spotlight stamps a centered circle
        let clickSpot = CaptureAnnotationItem(
            tool: .spotlight,
            startNormalized: CGPoint(x: 0.5, y: 0.5),
            endNormalized: CGPoint(x: 0.5, y: 0.5),
            strokeHex: 0x67D0B1,
            lineWidthScale: 1.2
        )
        let geom = clickSpot.spotlightCircle(in: CGSize(width: w, height: h))
        XCTAssertEqual(geom.center.x, 150, accuracy: 0.5)
        XCTAssertEqual(geom.center.y, 100, accuracy: 0.5)
        XCTAssertGreaterThan(geom.radius, 20)

        // Hit-test hits inside the circular beam and misses far outside
        XCTAssertTrue(clickSpot.hitTest(normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertFalse(clickSpot.hitTest(normalizedPoint: CGPoint(x: 0.08, y: 0.08)))

        // Resizing cardinal handle grows the circular spotlight smoothly
        let grownSpot = clickSpot.resized(handle: .middleRight, to: CGPoint(x: 0.78, y: 0.5), canvasAspectRatio: 1.5)
        let grownGeom = grownSpot.spotlightCircle(in: CGSize(width: w, height: h))
        XCTAssertGreaterThan(grownGeom.radius, geom.radius + 15)

        // Render circular spotlight: center stays bright, outer corner is dimmed
        var doc = CaptureAnnotationDocument()
        doc.append(clickSpot)
        let rendered = try XCTUnwrap(doc.render(onto: brightCanvas))
        let centerPx = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rendered, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        let cornerPx = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rendered, normalizedPoint: CGPoint(x: 0.06, y: 0.06)))
        XCTAssertGreaterThan(Int(centerPx.green), 220, "Spotlight circular interior must remain bright")
        XCTAssertLessThan(Int(cornerPx.green), 140, "Area outside circular spotlight must be dimmed")

        // 2. Borderless inline canvas text editor view instantiates with zero background / zero focus ring
        var draft = "测试直输"
        let editor = JadeCanvasInlineTextEditor(
            text: Binding(get: { draft }, set: { draft = $0 }),
            fontSize: 18,
            textColor: .white,
            castsShadow: true,
            onCommit: {},
            onCancelOrCommit: {}
        )
        let host = NSHostingView(rootView: editor.frame(width: 140, height: 32))
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
    }

    /// Offscreen layout & visual regression for the refactored Capture Hub (Left Recent Captures Rail + Bottom Horizontal Annotation Dock).
    @MainActor
    func testCaptureHubSwappedLayoutRendersLightDarkOpaqueAndCompact() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let deskStore = DeskStore(
            repository: repo,
            taskEngine: TaskEngine(),
            thumbnailService: ThumbnailService(mode: .memoryOnly)
        )

        // Seed 3 realistic synthetic captures with thumbnails so both left vertical gallery & center canvas render richly
        let colors: [(CGFloat, CGFloat, CGFloat, String, String)] = [
            (0.11, 0.14, 0.15, "com.apple.Terminal", "Terminal · 终端"),
            (0.92, 0.96, 0.94, "com.apple.Safari", "Safari · 浏览器"),
            (0.16, 0.22, 0.26, "com.apple.TextEdit", "TextEdit · 文本编辑")
        ]
        var seededImages: [UUID: CGImage] = [:]
        for (idx, spec) in colors.enumerated() {
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = try XCTUnwrap(CGContext(
                data: nil, width: 640, height: 420, bitsPerComponent: 8, bytesPerRow: 640 * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            ctx.setFillColor(CGColor(red: spec.0, green: spec.1, blue: spec.2, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 420))
            ctx.setFillColor(CGColor(red: 0.40, green: 0.82, blue: 0.69, alpha: 0.95))
            ctx.fill(CGRect(x: 44, y: 310, width: 220, height: 44))
            ctx.setFillColor(CGColor(red: 0.88, green: 0.93, blue: 0.91, alpha: 0.85))
            ctx.fill(CGRect(x: 44, y: 240, width: 420, height: 22))
            ctx.fill(CGRect(x: 44, y: 196, width: 340, height: 22))
            let cg = try XCTUnwrap(ctx.makeImage())
            let png = try SystemScreenCaptureBroker.encodeImage(from: cg, format: .png)
            let blobID = UUID()
            _ = try await blobStore.writeBlob(id: blobID, data: png, fileExtension: "png")
            let asset = WeaveAsset(
                kind: .image,
                scopes: [.deskResident],
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
                contentFingerprint: "capture-png:cap-hub-visual-\(idx)-\(UUID().uuidString)",
                sourceBundleID: spec.3,
                byteCount: Int64(png.count),
                tags: ["capture"]
            )
            _ = try await repo.upsert(asset, title: spec.4, searchText: spec.4)
            seededImages[asset.id] = cg
        }
        await deskStore.reload()
        for item in deskStore.captureItems {
            deskStore.ensureThumbnail(for: item)
        }
        try? await Task.sleep(for: .milliseconds(160))
        XCTAssertEqual(deskStore.captureItems.count, 3)

        let localize: (String) -> String = { key in
            switch key {
            case "shortcut.action.captureRegion": "发起区域截图"
            case "capture.scroll.short": "滚动长图"
            case "capture.filmstrip.title": "最近截图"
            case "capture.sidebar.title": "截图"
            case "detail.section.info": "详细信息"
            case "detail.field.name": "名称"
            case "detail.field.type": "类型"
            case "detail.field.size": "大小"
            case "detail.field.source": "来源"
            case "detail.field.time": "时间"
            case "capture.action.copy": "复制"
            case "capture.action.pin": "贴屏"
            case "capture.action.ocr": "提字"
            case "component.asset.removeReference": "移除引用"
            case "capture.redact.sectionTitle": "智能脱敏"
            case "capture.frame.sectionTitle": "宋瓷装裱"
            case "capture.vision.sectionTitle": "视觉识别"
            case "capture.phase3.sectionTitle": "合成与快录"
            case "gallery.base.collapsed": "已收起"
            case "gallery.base.expanded": "已展开"
            default: key
            }
        }

        let proofDir = ProcessInfo.processInfo.environment["CAPTURE_HUB_PROOF_DIR"]
        let cases: [(name: String, size: CGSize, dark: Bool, opaque: Bool)] = [
            ("capture-hub-light-1220x780", CGSize(width: 1220, height: 780), false, false),
            ("capture-hub-dark-1220x780", CGSize(width: 1220, height: 780), true, false),
            ("capture-hub-dark-opaque-1220x780", CGSize(width: 1220, height: 780), true, true),
            ("capture-hub-compact-860x580", CGSize(width: 860, height: 580), false, false)
        ]

        for entry in cases {
            let prefs = AppearancePreferences(
                themeMode: entry.dark ? .obsidianDark : .celadonLight,
                backdropStyle: .landscape,
                surfaceTranslucency: entry.opaque ? .solid : .warm
            )
            JadeAppearanceRuntime.shared.sync(preferences: prefs, systemIsDark: entry.dark)
            let root = ZStack {
                JadeWallpaper()
                CaptureHubView(
                    deskStore: deskStore,
                    permissionState: .granted,
                    localize: localize,
                    onStartCapture: {},
                    onLoadProject: { asset in
                        guard let cg = seededImages[asset.id] else { return nil }
                        return CaptureLoadedProject(
                            assetID: asset.id,
                            originalImage: cg,
                            document: CaptureAnnotationDocument(),
                            hasSavedEdits: false,
                            currentFormat: .png
                        )
                    }
                )
                .padding(10)
            }
            .environment(\.jadeAppearance, prefs)
            .environment(\.colorScheme, entry.dark ? .dark : .light)
            .environment(\.jadeForceOpaqueFallback, entry.opaque)
            .frame(width: entry.size.width, height: entry.size.height)

            let host = NSHostingView(rootView: root)
            host.appearance = NSAppearance(named: entry.dark ? .darkAqua : .aqua)
            host.frame = CGRect(origin: .zero, size: entry.size)
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(120))
            host.layoutSubtreeIfNeeded()

            let rep: NSBitmapImageRep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let cgOut: CGImage = try XCTUnwrap(rep.cgImage)
            XCTAssertGreaterThanOrEqual(cgOut.width, Int(entry.size.width))
            XCTAssertGreaterThanOrEqual(cgOut.height, Int(entry.size.height))

            if let proofDir, !proofDir.isEmpty {
                let outDir = URL(fileURLWithPath: proofDir, isDirectory: true)
                try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
                let png = try SystemScreenCaptureBroker.encodeImage(from: cgOut, format: .png)
                try png.write(to: outDir.appendingPathComponent("\(entry.name).png"), options: .atomic)
            }
        }
    }

    @MainActor
    func testCaptureViewportBoundsLongImageAndPreservesManualZoomWhenPanned() throws {
        let image = makeSolidCGImage(width: 720, height: 4800, r: 0.2, g: 0.45, b: 0.65)
        let content = Color.clear
        let scroll = AssetImageScrollView(content: content)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 400, height: 280),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = scroll
        defer { window.orderOut(nil) }

        func update(fitRequest: Int, zoomRequest: AssetImageZoomRequest? = nil) {
            scroll.update(
                image: image, content: content, textSelectionEnabled: false, fitRequest: fitRequest,
                zoomRequest: zoomRequest, zoomRelativeToFit: true, showsMounting: false, showsScrollers: false
            )
        }

        update(fitRequest: 0)
        scroll.layoutSubtreeIfNeeded()
        let document = try XCTUnwrap(scroll.documentView)
        let fitScale = scroll.magnification
        XCTAssertFalse(scroll.hasHorizontalScroller)
        XCTAssertFalse(scroll.hasVerticalScroller)
        XCTAssertLessThan(fitScale, 1)
        XCTAssertEqual(document.frame.height, 1600, accuracy: 0.001)
        XCTAssertEqual(document.frame.width / document.frame.height, 720.0 / 4800.0, accuracy: 0.001)
        XCTAssertLessThanOrEqual(document.frame.height, scroll.contentView.bounds.height)

        let request = AssetImageZoomRequest(scale: 2, revision: 1)
        update(fitRequest: 0, zoomRequest: request)
        XCTAssertEqual(scroll.magnification, 2 * fitScale, accuracy: 0.001)
        let clip = scroll.contentView
        XCTAssertGreaterThan(document.frame.height, clip.bounds.height)
        let originalOrigin = clip.bounds.origin
        let panned = clip.constrainBoundsRect(CGRect(origin: CGPoint(x: 0, y: 120), size: clip.bounds.size))
        clip.scroll(to: panned.origin)
        scroll.reflectScrolledClipView(clip)
        XCTAssertGreaterThan(abs(clip.bounds.minY - originalOrigin.y), 40)
        let pannedOrigin = clip.bounds.origin

        update(fitRequest: 0, zoomRequest: request)
        XCTAssertEqual(clip.bounds.origin, pannedOrigin)
        update(fitRequest: 1, zoomRequest: request)
        XCTAssertEqual(scroll.magnification, fitScale, accuracy: 0.001)
        XCTAssertLessThanOrEqual(document.frame.height, clip.bounds.height)
    }

    @MainActor
    func testCaptureViewportControlWheelZoomsBothWays() throws {
        let image = makeSolidCGImage(width: 1024, height: 2048, r: 0.2, g: 0.45, b: 0.65)
        let content = Color.clear
        let scroll = AssetImageScrollView(content: content)
        scroll.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        scroll.update(image: image, content: content, textSelectionEnabled: false, fitRequest: 0)
        scroll.layoutSubtreeIfNeeded()
        let fittedScale = scroll.magnification

        func controlWheel(_ delta: Int32) throws -> NSEvent {
            let event = try XCTUnwrap(CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0
            ))
            event.flags = .maskControl
            event.location = CGPoint(x: 200, y: 150)
            return try XCTUnwrap(NSEvent(cgEvent: event))
        }

        scroll.scrollWheel(with: try controlWheel(2))
        let enlarged = scroll.magnification
        XCTAssertGreaterThan(enlarged, fittedScale)
        scroll.scrollWheel(with: try controlWheel(-2))
        XCTAssertLessThan(scroll.magnification, enlarged)
        XCTAssertEqual(scroll.magnification, fittedScale, accuracy: 0.001)
    }

    @MainActor
    func testCaptureBrushWheelLetsControlZoomAndPrecisePanningThrough() throws {
        func wheel(
            units: CGScrollEventUnit, flags: CGEventFlags = [], momentum: Bool = false
        ) throws -> NSEvent {
            let event = try XCTUnwrap(CGEvent(
                scrollWheelEvent2Source: nil, units: units, wheelCount: 1, wheel1: 8, wheel2: 0, wheel3: 0
            ))
            event.flags = flags
            if momentum { event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2) }
            return try XCTUnwrap(NSEvent(cgEvent: event))
        }

        let mouseScroll = try wheel(units: .line)
        XCTAssertFalse(mouseScroll.hasPreciseScrollingDeltas)
        XCTAssertGreaterThan(try XCTUnwrap(CaptureCanvasScrollWheelController.brushDelta(for: mouseScroll)), 0)

        let trackpadScroll = try wheel(units: .pixel)
        XCTAssertTrue(trackpadScroll.hasPreciseScrollingDeltas)
        XCTAssertNil(CaptureCanvasScrollWheelController.brushDelta(for: trackpadScroll))
        let optionScroll = try wheel(units: .pixel, flags: .maskAlternate)
        XCTAssertGreaterThan(try XCTUnwrap(CaptureCanvasScrollWheelController.brushDelta(for: optionScroll)), 0)

        XCTAssertNil(CaptureCanvasScrollWheelController.brushDelta(for: try wheel(units: .line, flags: .maskControl)))
        let controlAndOptionScroll = try wheel(units: .pixel, flags: [.maskControl, .maskAlternate])
        XCTAssertNil(CaptureCanvasScrollWheelController.brushDelta(for: controlAndOptionScroll))
        let momentumScroll = try wheel(units: .pixel, flags: .maskAlternate, momentum: true)
        XCTAssertFalse(momentumScroll.momentumPhase.isEmpty)
        XCTAssertNil(CaptureCanvasScrollWheelController.brushDelta(for: momentumScroll))
    }

    // MARK: - Screenshot Crop Geometry, Bitmap Cropping, Annotation Sync & State Machine

    func testCaptureCropGeometryNormalizationBoundsHandlesAndPixelRect() {
        // 1. Normalization, clamping, and minimum edge enforcement
        let clamped = CaptureCropGeometry.sanitized(CGRect(x: -0.25, y: 0.99, width: 0.01, height: 0.005))
        XCTAssertGreaterThanOrEqual(clamped.minX, 0)
        XCTAssertGreaterThanOrEqual(clamped.minY, 0)
        XCTAssertLessThanOrEqual(clamped.maxX, 1)
        XCTAssertLessThanOrEqual(clamped.maxY, 1)
        XCTAssertGreaterThanOrEqual(clamped.width, CaptureCropGeometry.minNormalizedEdge - 0.0001)
        XCTAssertGreaterThanOrEqual(clamped.height, CaptureCropGeometry.minNormalizedEdge - 0.0001)

        let oversized = CaptureCropGeometry.sanitized(CGRect(x: -0.5, y: -0.5, width: 2.0, height: 2.0))
        XCTAssertTrue(CaptureCropGeometry.isFullImage(oversized))

        // 2. All 8 handles resize accurately and respect minEdge & [0, 1] bounds
        let initial = CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
        let movedTopLeft = CaptureCropGeometry.resized(initial, handle: .topLeft, to: CGPoint(x: 0.1, y: 0.15))
        XCTAssertEqual(movedTopLeft.minX, 0.1, accuracy: 0.001)
        XCTAssertEqual(movedTopLeft.minY, 0.15, accuracy: 0.001)
        XCTAssertEqual(movedTopLeft.maxX, 0.7, accuracy: 0.001)
        XCTAssertEqual(movedTopLeft.maxY, 0.7, accuracy: 0.001)

        let collapsedRight = CaptureCropGeometry.resized(initial, handle: .middleRight, to: CGPoint(x: 0.05, y: 0.5))
        XCTAssertEqual(collapsedRight.minX, 0.2, accuracy: 0.001)
        XCTAssertEqual(collapsedRight.width, CaptureCropGeometry.minNormalizedEdge, accuracy: 0.001)

        let lockedCorner = CaptureCropGeometry.resized(
            initial,
            handle: .bottomRight,
            to: CGPoint(x: 0.9, y: 0.6),
            aspectRatio: 1.0
        )
        XCTAssertEqual(lockedCorner.width, lockedCorner.height, accuracy: 0.002)

        for handle in CaptureCropHandle.allCases {
            let r = CaptureCropGeometry.resized(initial, handle: handle, to: CGPoint(x: 0.5, y: 0.5))
            XCTAssertGreaterThanOrEqual(r.width, CaptureCropGeometry.minNormalizedEdge - 0.0001)
            XCTAssertGreaterThanOrEqual(r.height, CaptureCropGeometry.minNormalizedEdge - 0.0001)
            XCTAssertGreaterThanOrEqual(r.minX, 0)
            XCTAssertLessThanOrEqual(r.maxX, 1)
            XCTAssertGreaterThanOrEqual(r.minY, 0)
            XCTAssertLessThanOrEqual(r.maxY, 1)
        }

        // 3. Translation preserves size and clamps cleanly to [0, 1]
        let shifted = CaptureCropGeometry.translated(initial, by: CGPoint(x: 0.8, y: -0.6))
        XCTAssertEqual(shifted.width, initial.width, accuracy: 0.0001)
        XCTAssertEqual(shifted.height, initial.height, accuracy: 0.0001)
        XCTAssertEqual(shifted.maxX, 1.0, accuracy: 0.0001)
        XCTAssertEqual(shifted.minY, 0.0, accuracy: 0.0001)

        // 4. Reverse marquee drag normalizes and enforces min edge
        let marquee = CaptureCropGeometry.rectFromDrag(
            start: CGPoint(x: 0.65, y: 0.75),
            current: CGPoint(x: 0.25, y: 0.35)
        )
        XCTAssertEqual(marquee.minX, 0.25, accuracy: 0.001)
        XCTAssertEqual(marquee.minY, 0.35, accuracy: 0.001)
        XCTAssertEqual(marquee.width, 0.40, accuracy: 0.001)
        XCTAssertEqual(marquee.height, 0.40, accuracy: 0.001)

        // 5. Pixel rect maps normalized crop to exact integer pixel dimensions
        let px = CaptureCropGeometry.pixelRect(
            for: CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.25),
            inImageWidth: 400,
            height: 200
        )
        XCTAssertEqual(Int(px.origin.x), 100)
        XCTAssertEqual(Int(px.origin.y), 100)
        XCTAssertEqual(Int(px.width), 200)
        XCTAssertEqual(Int(px.height), 50)
    }

    func testCaptureDocumentApplyCropBitmapDimensionsAnnotationsCompositeLayersAndUndoRedo() throws {
        // Build a 4-quadrant 400×200 synthetic CGImage in top-left visual coordinates:
        // Top-Left = Red, Top-Right = Green, Bottom-Left = Blue, Bottom-Right = Yellow
        let w = 400, h = 200
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        // CoreGraphics origin is bottom-left: y in [100..200] is top half, y in [0..100] is bottom half
        ctx.setFillColor(CGColor(red: 0.90, green: 0.12, blue: 0.12, alpha: 1)) // Top-Left Red
        ctx.fill(CGRect(x: 0, y: 100, width: 200, height: 100))
        ctx.setFillColor(CGColor(red: 0.12, green: 0.85, blue: 0.20, alpha: 1)) // Top-Right Green
        ctx.fill(CGRect(x: 200, y: 100, width: 200, height: 100))
        ctx.setFillColor(CGColor(red: 0.14, green: 0.28, blue: 0.92, alpha: 1)) // Bottom-Left Blue
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        ctx.setFillColor(CGColor(red: 0.94, green: 0.86, blue: 0.14, alpha: 1)) // Bottom-Right Yellow
        ctx.fill(CGRect(x: 200, y: 0, width: 200, height: 100))
        let baseImage = try XCTUnwrap(ctx.makeImage())

        // Create a small synthetic composite sticker
        let stickerCtx = try XCTUnwrap(CGContext(
            data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 80 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        stickerCtx.setFillColor(CGColor(red: 0.4, green: 0.8, blue: 0.7, alpha: 1))
        stickerCtx.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
        let stickerImage = try XCTUnwrap(stickerCtx.makeImage())

        var doc = CaptureAnnotationDocument()
        // Inside top-right quadrant [0.5..1.0, 0.0..0.5]
        let insideRect = CaptureAnnotationItem(
            tool: .rectangle,
            startNormalized: CGPoint(x: 0.60, y: 0.10),
            endNormalized: CGPoint(x: 0.90, y: 0.40)
        )
        // Completely outside top-right quadrant (in bottom-left)
        let outsideRect = CaptureAnnotationItem(
            tool: .rectangle,
            startNormalized: CGPoint(x: 0.05, y: 0.60),
            endNormalized: CGPoint(x: 0.30, y: 0.90)
        )
        // Straddling horizontal arrow from x=0.25 to x=0.75 at y=0.25
        let straddlingArrow = CaptureAnnotationItem(
            tool: .arrow,
            startNormalized: CGPoint(x: 0.25, y: 0.25),
            endNormalized: CGPoint(x: 0.75, y: 0.25)
        )
        // Inside composite image layer
        let composite = try XCTUnwrap(CaptureCompositeImageLayer.make(
            from: stickerImage,
            rectNormalized: CGRect(x: 0.55, y: 0.05, width: 0.20, height: 0.20)
        ))

        doc.append(insideRect)
        doc.append(outsideRect)
        doc.append(straddlingArrow)
        doc.appendCompositeImage(composite)

        // 1. Crop to top-right green quadrant: (0.5, 0.0, 0.5, 0.5) -> 200×100 px
        let applied1 = doc.applyCrop(CGRect(x: 0.5, y: 0.0, width: 0.5, height: 0.5))
        XCTAssertTrue(applied1)
        XCTAssertEqual(doc.items.count, 2, "Outside rect must be pruned, inside rect and straddling arrow kept")

        let remappedRect = try XCTUnwrap(doc.items.first(where: { $0.id == insideRect.id }))
        XCTAssertEqual(remappedRect.startNormalized.x, 0.20, accuracy: 0.002)
        XCTAssertEqual(remappedRect.startNormalized.y, 0.20, accuracy: 0.002)
        XCTAssertEqual(remappedRect.endNormalized.x, 0.80, accuracy: 0.002)
        XCTAssertEqual(remappedRect.endNormalized.y, 0.80, accuracy: 0.002)

        let clippedArrow = try XCTUnwrap(doc.items.first(where: { $0.id == straddlingArrow.id }))
        XCTAssertEqual(clippedArrow.startNormalized.x, 0.0, accuracy: 0.002)
        XCTAssertEqual(clippedArrow.endNormalized.x, 0.5, accuracy: 0.002)
        XCTAssertEqual(clippedArrow.startNormalized.y, 0.5, accuracy: 0.002)

        let remappedComposite = try XCTUnwrap(doc.compositeImages.first(where: { $0.id == composite.id }))
        XCTAssertEqual(remappedComposite.rectNormalized.minX, 0.10, accuracy: 0.002)
        XCTAssertEqual(remappedComposite.rectNormalized.minY, 0.10, accuracy: 0.002)
        XCTAssertEqual(remappedComposite.rectNormalized.width, 0.40, accuracy: 0.002)
        XCTAssertEqual(remappedComposite.rectNormalized.height, 0.40, accuracy: 0.002)

        // Real bitmap output dimensions and pixel verification (use transform-only to inspect untouched quadrant color)
        let croppedBase = try XCTUnwrap(CaptureAnnotationDocument.applyTransform(doc.transform, to: baseImage))
        XCTAssertEqual(croppedBase.width, 200)
        XCTAssertEqual(croppedBase.height, 100)
        let greenSample = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: croppedBase, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertGreaterThan(Int(greenSample.green), 180)
        XCTAssertLessThan(Int(greenSample.red), 60)

        let renderedCropped = try XCTUnwrap(doc.render(onto: baseImage))
        XCTAssertEqual(renderedCropped.width, 200)
        XCTAssertEqual(renderedCropped.height, 100)

        // 2. Nested second crop: top-left quarter of current cropped canvas -> 100×50 px
        let applied2 = doc.applyCrop(CGRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5))
        XCTAssertTrue(applied2)
        let nestedCropped = try XCTUnwrap(doc.render(onto: baseImage))
        XCTAssertEqual(nestedCropped.width, 100)
        XCTAssertEqual(nestedCropped.height, 50)
        let composedCrop = try XCTUnwrap(doc.transform.cropRectNormalized)
        XCTAssertEqual(composedCrop.minX, 0.5, accuracy: 0.001)
        XCTAssertEqual(composedCrop.minY, 0.0, accuracy: 0.001)
        XCTAssertEqual(composedCrop.width, 0.25, accuracy: 0.001)
        XCTAssertEqual(composedCrop.height, 0.25, accuracy: 0.001)

        // 3. Undo/Redo atomically restores nested crop -> first crop -> original uncropped document
        XCTAssertTrue(doc.undo())
        let afterUndo1 = try XCTUnwrap(doc.render(onto: baseImage))
        XCTAssertEqual(afterUndo1.width, 200)
        XCTAssertEqual(afterUndo1.height, 100)

        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.items.count, 3, "Undoing crop must restore previously pruned annotations")
        XCTAssertNil(doc.transform.cropRectNormalized)
        let afterUndo2 = try XCTUnwrap(doc.render(onto: baseImage))
        XCTAssertEqual(afterUndo2.width, 400)
        XCTAssertEqual(afterUndo2.height, 200)

        XCTAssertTrue(doc.redo())
        let afterRedo = try XCTUnwrap(doc.render(onto: baseImage))
        XCTAssertEqual(afterRedo.width, 200)
        XCTAssertEqual(afterRedo.height, 100)

        // 4. Orientation + crop composition: rotate 90° CW (400×200 -> 200×400), crop top half -> 200×200
        var rotatedDoc = CaptureAnnotationDocument()
        rotatedDoc.rotateClockwise90()
        XCTAssertTrue(rotatedDoc.applyCrop(CGRect(x: 0.0, y: 0.0, width: 1.0, height: 0.5)))
        let rotatedCropped = try XCTUnwrap(CaptureAnnotationDocument.applyTransform(rotatedDoc.transform, to: baseImage))
        XCTAssertEqual(rotatedCropped.width, 200)
        XCTAssertEqual(rotatedCropped.height, 200)
        // After 90° CW rotation, original Top-Left (Red) sits at Top-Right of rotated image,
        // and original Bottom-Left (Blue) sits at Top-Left of rotated image.
        let topRightAfterRot = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rotatedCropped, normalizedPoint: CGPoint(x: 0.75, y: 0.5)))
        XCTAssertGreaterThan(Int(topRightAfterRot.red), 180)
        XCTAssertLessThan(Int(topRightAfterRot.green), 60)

        // 5. Fold-cut + crop composition produces exact valid cropped dimensions
        var foldedDoc = CaptureAnnotationDocument()
        foldedDoc.appendFoldCut(CaptureFoldCut(axis: .horizontal, startFraction: 0.4, endFraction: 0.6))
        XCTAssertTrue(foldedDoc.applyCrop(CGRect(x: 0.0, y: 0.0, width: 0.5, height: 1.0)))
        let foldedCropped = try XCTUnwrap(foldedDoc.render(onto: baseImage))
        XCTAssertEqual(foldedCropped.width, 200)
        XCTAssertEqual(foldedCropped.height, 160)
    }

    @MainActor
    func testCaptureCropSessionAndInlineAnnotationStateTransitions() {
        // 1. Pure CaptureCropSessionState lifecycle
        var session = CaptureCropSessionState()
        XCTAssertFalse(session.isActive)
        XCTAssertFalse(session.canApply)

        session.begin()
        XCTAssertTrue(session.isActive)
        XCTAssertTrue(CaptureCropGeometry.isFullImage(session.draftRect))
        XCTAssertFalse(session.canApply, "Full-frame draft should not enable Apply until inset")

        session.updateDraft(CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.5))
        XCTAssertTrue(session.canApply)

        session.resetDraft()
        XCTAssertTrue(session.isActive)
        XCTAssertFalse(session.canApply)

        session.updateDraft(CGRect(x: 0.15, y: 0.15, width: 0.5, height: 0.5))
        session.cancel()
        XCTAssertFalse(session.isActive)
        XCTAssertTrue(CaptureCropGeometry.isFullImage(session.draftRect))

        var doc = CaptureAnnotationDocument()
        session.begin()
        session.updateDraft(CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6))
        XCTAssertTrue(session.confirm(applyingTo: &doc))
        XCTAssertFalse(session.isActive)
        XCTAssertNotNil(doc.transform.cropRectNormalized)
        XCTAssertTrue(doc.canUndo)

        // 2. Inline annotation state & canvas overlay panel crop coordination
        let inlineState = CaptureInlineAnnotationState()
        let canvasPanel = CaptureInlineCanvasOverlayPanel(state: inlineState, localize: { $0 })
        defer { canvasPanel.orderOut(nil) }

        inlineState.activeTool = .arrow
        inlineState.beginCropping()
        XCTAssertTrue(inlineState.isCropping)
        XCTAssertNil(inlineState.activeTool)
        XCTAssertNil(inlineState.selectedItemID)
        XCTAssertTrue(inlineState.hasInteractiveToolOrEdits)

        let selection = CGRect(x: 200, y: 200, width: 600, height: 400)
        canvasPanel.updateSelectionFrame(selection)
        XCTAssertFalse(canvasPanel.ignoresMouseEvents)
        XCTAssertEqual(canvasPanel.frame.width, selection.width, accuracy: 1.0)
        XCTAssertEqual(canvasPanel.frame.height, selection.height, accuracy: 1.0)

        inlineState.cropSession.updateDraft(CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
        XCTAssertTrue(inlineState.confirmCrop())
        XCTAssertFalse(inlineState.isCropping)
        XCTAssertNotNil(inlineState.document.transform.cropRectNormalized)
        XCTAssertTrue(inlineState.document.canUndo)

        inlineState.beginCropping()
        inlineState.cancelCrop()
        XCTAssertFalse(inlineState.isCropping)
    }

    /// Regression test covering brushed Seamless Erase (WYSIWYG live patch, final CoreGraphics circular inpainting,
    /// zero Y-flip, Smart Redact rect compatibility, crop remap) and circular Mosaic/Blur/Eraser brush sizing.
    func testBrushedSeamlessEraseInpaintingLivePatchAndBrushSizeScaling() throws {
        // 1. Tool circular-brush semantics & strictly increasing 4-preset brush diameters
        XCTAssertTrue(CaptureAnnotationTool.seamlessErase.usesCircularBrush(redactShape: .brush))
        XCTAssertTrue(CaptureAnnotationTool.seamlessErase.usesCircularBrush(redactShape: .rectangle))
        XCTAssertTrue(CaptureAnnotationTool.mosaic.usesCircularBrush(redactShape: .brush))
        XCTAssertFalse(CaptureAnnotationTool.mosaic.usesCircularBrush(redactShape: .rectangle))
        XCTAssertTrue(CaptureAnnotationTool.blur.usesCircularBrush(redactShape: .brush))
        XCTAssertFalse(CaptureAnnotationTool.blur.usesCircularBrush(redactShape: .rectangle))

        let presets: [CGFloat] = [0.65, 1.0, 1.55, 2.25]
        let diameters = presets.map {
            CaptureAnnotationDocument.redactionBrushDiameter(lineWidthScale: $0, canvasMinDimension: 600)
        }
        for i in 0..<(diameters.count - 1) {
            XCTAssertGreaterThan(diameters[i + 1], diameters[i] + 5.0, "Each circular brush preset must noticeably grow diameter")
        }

        // 2. Build a 320×200 test screenshot (CG bottom-left origin):
        //    - Top half (normalized y 0.0..0.5): bright light paper (245, 248, 246) with a dark bar at y=0.25
        //    - Bottom half (normalized y 0.5..1.0): dark slate (24, 28, 30) with a bright crimson bar at y=0.75
        let w = 320, h = 200
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        // Bottom half (CG y: 0..100 -> normalized y: 0.5..1.0)
        ctx.setFillColor(CGColor(srgbRed: 24.0 / 255.0, green: 28.0 / 255.0, blue: 30.0 / 255.0, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: 100))
        // Bright crimson stripe at normalized y=0.75 (CG y=46..54)
        ctx.setFillColor(CGColor(srgbRed: 0.90, green: 0.16, blue: 0.16, alpha: 1.0))
        ctx.fill(CGRect(x: 80, y: 46, width: 160, height: 8))

        // Top half (CG y: 100..200 -> normalized y: 0.0..0.5)
        ctx.setFillColor(CGColor(srgbRed: 245.0 / 255.0, green: 248.0 / 255.0, blue: 246.0 / 255.0, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 100, width: w, height: 100))
        // Dark text-like bar at normalized y=0.25 (CG y=146..154)
        ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.09, blue: 0.10, alpha: 1.0))
        ctx.fill(CGRect(x: 80, y: 146, width: 160, height: 8))

        let baseImage = try XCTUnwrap(ctx.makeImage())
        let beforeTopBar = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: baseImage, normalizedPoint: CGPoint(x: 0.5, y: 0.25)))
        XCTAssertLessThan(Int(beforeTopBar.red), 35, "Sanity check: dark bar exists at top normalized y=0.25 before erasing")

        // 3. Live WYSIWYG ROI preview patch erases the dark bar cleanly into surrounding paper
        let strokePoints = [
            CGPoint(x: 0.24, y: 0.25),
            CGPoint(x: 0.50, y: 0.25),
            CGPoint(x: 0.76, y: 0.25)
        ]
        let livePatch = try XCTUnwrap(
            CaptureAnnotationDocument.renderLiveBrushedSeamlessErasePatch(
                from: baseImage,
                points: strokePoints,
                lineWidthScale: 1.0
            )
        )
        XCTAssertLessThan(livePatch.normalizedRect.height, 0.55, "Live preview patch should stay scoped to tight ROI")
        let liveCenter = try XCTUnwrap(
            CapturePrecisionInstrumentEngine.sampleRGBA(in: livePatch.image, normalizedPoint: CGPoint(x: 0.5, y: 0.5))
        )
        XCTAssertGreaterThan(Int(liveCenter.red), 225, "Live brushed erase preview must seamlessly infill paper color")
        XCTAssertGreaterThan(Int(liveCenter.green), 225)
        XCTAssertGreaterThan(Int(liveCenter.blue), 225)

        // 4. Final CoreGraphics brushed seamless erase + JSON round-trip + hit-test + crop remap
        let brushedErase = CaptureAnnotationItem(
            tool: .seamlessErase,
            startNormalized: strokePoints[0],
            endNormalized: strokePoints[2],
            lineWidthScale: 1.0,
            points: strokePoints
        )
        XCTAssertTrue(brushedErase.hitTest(normalizedPoint: CGPoint(x: 0.50, y: 0.25)))
        XCTAssertFalse(brushedErase.hitTest(normalizedPoint: CGPoint(x: 0.50, y: 0.75)))

        var doc = CaptureAnnotationDocument()
        doc.append(brushedErase)
        let json = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(json))
        XCTAssertEqual(decoded.items.first?.points.count, 3)

        let rendered = try XCTUnwrap(decoded.render(onto: baseImage))
        let erasedCenter = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rendered, normalizedPoint: CGPoint(x: 0.5, y: 0.25)))
        let untouchedCrimson = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rendered, normalizedPoint: CGPoint(x: 0.5, y: 0.75)))
        XCTAssertGreaterThan(Int(erasedCenter.red), 225, "Brushed erase must dissolve the dark bar into surrounding paper")
        XCTAssertGreaterThan(Int(erasedCenter.green), 225)
        XCTAssertGreaterThan(Int(erasedCenter.blue), 225)
        XCTAssertGreaterThan(Int(untouchedCrimson.red), 200, "Bottom-half crimson stripe must remain untouched (proves zero Y-flip)")
        XCTAssertLessThan(Int(untouchedCrimson.green), 60)

        // Crop remap retains brushed seamless erase strokes
        let remapped = CaptureCropGeometry.remapItem(brushedErase, intoCrop: CGRect(x: 0.0, y: 0.0, width: 1.0, height: 0.5))
        XCTAssertEqual(remapped?.points.count, 3)

        // 5. Legacy rectangular seamlessErase (`points.isEmpty`, used by Smart Redact) stays 100% compatible
        var rectDoc = CaptureAnnotationDocument()
        rectDoc.append(
            CaptureAnnotationItem(
                tool: .seamlessErase,
                startNormalized: CGPoint(x: 0.23, y: 0.71),
                endNormalized: CGPoint(x: 0.77, y: 0.79)
            )
        )
        let rectRendered = try XCTUnwrap(rectDoc.render(onto: baseImage))
        let erasedBottom = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rectRendered, normalizedPoint: CGPoint(x: 0.5, y: 0.75)))
        XCTAssertLessThan(Int(erasedBottom.red), 55, "Rectangular Smart Redact seamlessErase must dissolve crimson into dark slate")
    }

    /// Offscreen visual regression for edited Capture Hub top bar (icon-only Save + Revert icon right of 100% actualSize).
    @MainActor
    func testCaptureHubEditedTopBarIconOnlySaveAndRevertNextToActualSizeRendersCleanly() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let deskStore = DeskStore(
            repository: repo,
            taskEngine: TaskEngine(),
            thumbnailService: ThumbnailService(mode: .memoryOnly)
        )

        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 640, height: 420, bitsPerComponent: 8, bytesPerRow: 640 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(srgbRed: 0.96, green: 0.98, blue: 0.97, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 420))
        ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.15, blue: 0.14, alpha: 1))
        ctx.fill(CGRect(x: 60, y: 260, width: 320, height: 26))
        ctx.fill(CGRect(x: 60, y: 210, width: 420, height: 22))
        let cg = try XCTUnwrap(ctx.makeImage())
        let png = try SystemScreenCaptureBroker.encodeImage(from: cg, format: .png)
        let blobID = UUID()
        _ = try await blobStore.writeBlob(id: blobID, data: png, fileExtension: "png")
        let asset = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "capture-png:edited-topbar-\(UUID().uuidString)",
            sourceBundleID: "com.apple.TextEdit",
            byteCount: Int64(png.count),
            tags: ["capture"]
        )
        _ = try await repo.upsert(asset, title: "Edited Capture", searchText: "Edited Capture")
        await deskStore.reload()

        var editedDoc = CaptureAnnotationDocument()
        editedDoc.append(
            CaptureAnnotationItem(
                tool: .rectangle,
                startNormalized: CGPoint(x: 0.15, y: 0.20),
                endNormalized: CGPoint(x: 0.65, y: 0.55),
                strokeHex: 0xD94F3D
            )
        )

        let proofDir = ProcessInfo.processInfo.environment["CAPTURE_HUB_PROOF_DIR"]
        for isDark in [false, true] {
            let prefs = AppearancePreferences(
                themeMode: isDark ? .obsidianDark : .celadonLight,
                backdropStyle: .landscape,
                surfaceTranslucency: .warm
            )
            JadeAppearanceRuntime.shared.sync(preferences: prefs, systemIsDark: isDark)
            let root = ZStack {
                JadeWallpaper()
                CaptureHubView(
                    deskStore: deskStore,
                    permissionState: .granted,
                    localize: { $0 },
                    onStartCapture: {},
                    onLoadProject: { loadedAsset in
                        CaptureLoadedProject(
                            assetID: loadedAsset.id,
                            originalImage: cg,
                            document: editedDoc,
                            hasSavedEdits: true,
                            currentFormat: .png
                        )
                    },
                    onSendToFlow: { _ in }
                )
                .padding(10)
            }
            .environment(\.jadeAppearance, prefs)
            .environment(\.colorScheme, isDark ? .dark : .light)
            .frame(width: 1220, height: 780)

            let host = NSHostingView(rootView: root)
            host.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            host.frame = CGRect(x: 0, y: 0, width: 1220, height: 780)
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(140))
            host.layoutSubtreeIfNeeded()

            let rep: NSBitmapImageRep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let cgOut = try XCTUnwrap(rep.cgImage)
            XCTAssertGreaterThanOrEqual(cgOut.width, 1220)
            XCTAssertGreaterThanOrEqual(cgOut.height, 780)

            if let proofDir, !proofDir.isEmpty {
                let outDir = URL(fileURLWithPath: proofDir, isDirectory: true)
                try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
                let outPng = try SystemScreenCaptureBroker.encodeImage(from: cgOut, format: .png)
                try outPng.write(
                    to: outDir.appendingPathComponent(isDark ? "capture-hub-edited-topbar-dark.png" : "capture-hub-edited-topbar-light.png"),
                    options: .atomic
                )
            }
        }
    }

    /// Regression test verifying inline capture Copy / Return writes valid PNG to pasteboard,
    /// records into BOTH Recent Captures (`.captureHistory`) AND Clipboard History (`.clipboardHistory`)
    /// without auto-adding to Weave Desk (`.deskResident`), supports memory-only clipboard isolation,
    /// and promotes to `.deskResident` only when explicitly collected.
    @MainActor
    func testInlineCaptureCopyActionCopiesToPasteboardAndPersistsToCaptureHistory() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let deskStore = DeskStore(
            repository: repo,
            taskEngine: TaskEngine(),
            thumbnailService: ThumbnailService(mode: .memoryOnly)
        )
        let testBoard = NSPasteboard(name: NSPasteboard.Name("com.weavepivot.test.capture-copy.\(UUID().uuidString)"))
        let clipboardStore = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: testBoard),
            settings: UserSettings(),
            thumbnailService: ThumbnailService(mode: .memoryOnly),
            autoOCRImages: false
        )

        let displayID: CGDirectDisplayID = 77
        let display = CaptureDisplayGeometry(
            displayID: displayID,
            framePoints: CGRect(x: 0, y: 0, width: 600, height: 400),
            backingScaleFactor: 2.0
        )

        // Synthetic 1200×800 frozen display frame
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 1200, height: 800, bitsPerComponent: 8, bytesPerRow: 1200 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(srgbRed: 0.22, green: 0.54, blue: 0.46, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
        let frozenCG = try XCTUnwrap(ctx.makeImage())

        var copiedPayloads: [(Data, Int, Int)] = []
        var historyAssets: [WeaveAsset] = []
        var collectedAssets: [WeaveAsset] = []

        let coordinator = CaptureCoordinator(
            repository: repo,
            taskEngine: TaskEngine(),
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { data, cg in
                copiedPayloads.append((data, cg.width, cg.height))
            },
            presentsOverlays: false
        )
        coordinator.autoIndexCapturesInBackground = false
        coordinator.filenameTemplate = "Still-{width}x{height}"
        coordinator.onCaptureHistoryRecorded = { asset, _ in
            historyAssets.append(asset)
        }
        coordinator.onAssetCollected = { asset, _ in
            collectedAssets.append(asset)
        }

        coordinator.installFrozenSnapshotForTesting(
            CaptureFrozenSnapshot(
                displays: [display],
                framesByDisplayID: [displayID: frozenCG],
                windowHints: []
            )
        )
        let rect = CGRect(x: 100, y: 80, width: 200, height: 120)
        coordinator.presentInlineAnnotationStage(globalRect: rect, windowID: nil, displays: [display])

        // 1. Copy / Return commits immediately: writes PNG + records in Recent Captures AND Clipboard (NOT Weave Desk)
        await coordinator.commitInlineCapture(action: .copy)
        XCTAssertEqual(copiedPayloads.count, 1, "Copy/Return must write image to pasteboard")
        XCTAssertEqual(copiedPayloads[0].1, 400)
        XCTAssertEqual(copiedPayloads[0].2, 240)
        XCTAssertTrue(copiedPayloads[0].0.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        XCTAssertEqual(historyAssets.count, 1, "Copy/Return must record into Recent Captures & Clipboard")
        XCTAssertEqual(historyAssets[0].scopes, [.captureHistory, .clipboardHistory])
        XCTAssertEqual(historyAssets[0].preferredDisplayTitle, "Still-400x240.png")
        XCTAssertEqual(collectedAssets.count, 0, "Copy/Return must NOT auto-collect into Weave Desk")
        XCTAssertNotNil(coordinator.lastRecordedCaptureAssetID)
        XCTAssertNil(coordinator.lastCollectedAssetID)
        XCTAssertEqual(coordinator.session.phase, .idle)

        await deskStore.reload()
        await clipboardStore.reload()
        XCTAssertEqual(deskStore.captureItems.count, 1)
        XCTAssertEqual(deskStore.captureItems[0].scopes, [.captureHistory, .clipboardHistory])
        XCTAssertTrue(deskStore.captureItems[0].contentFingerprint.hasPrefix("capture-png:"))
        XCTAssertEqual(clipboardStore.items.count, 1, "Copy/Return must appear in Clipboard history")
        XCTAssertEqual(clipboardStore.items[0].id, deskStore.captureItems[0].id)
        XCTAssertEqual(clipboardStore.items[0].preferredDisplayTitle, "Still-400x240.png")
        XCTAssertEqual(deskStore.items.count, 0, "Weave Desk must remain empty after Copy/Return")
        XCTAssertEqual(deskStore.totalDeskCount, 0)

        // 2. Duplicate commit after dismissal is safely ignored (zero double-record)
        await coordinator.commitInlineCapture(action: .copy)
        XCTAssertEqual(copiedPayloads.count, 1)
        XCTAssertEqual(historyAssets.count, 1)
        XCTAssertEqual(collectedAssets.count, 0)

        // 3. Clearing clipboard history strips ONLY `.clipboardHistory` and preserves `.captureHistory` + owned blob
        let copiedCapture = try XCTUnwrap(deskStore.captureItems.first)
        XCTAssertFalse(copiedCapture.canDeleteOwnedBlobWhenClearingClipboard)
        try await repo.clearClipboardHistory()
        await clipboardStore.reload()
        await deskStore.reload()
        XCTAssertEqual(clipboardStore.items.count, 0)
        let surviving = try await repo.asset(id: copiedCapture.id, in: .captureHistory)
        XCTAssertEqual(surviving?.scopes, [.captureHistory])
        XCTAssertEqual(deskStore.captureItems.count, 1)

        // 4. Sending a `.captureHistory`-only screenshot to Flow resolves cleanly without requiring `.deskResident`
        let flowInputs = try await AssetPayloadReader.workflowInputs(
            selection: [copiedCapture.id],
            kind: .image,
            limit: 10,
            desk: repo,
            clipboard: nil,
            scopes: [copiedCapture.id: .captureHistory]
        )
        XCTAssertEqual(flowInputs.count, 1)
        XCTAssertEqual(flowInputs[0].asset.id, copiedCapture.id)
        XCTAssertEqual(flowInputs[0].scope, .captureHistory)

        // 5. Explicit promotion from Recent Captures (context menu / bottom-right Collect button) adds `.deskResident`
        let promoted = await deskStore.promoteCaptureToDesk(copiedCapture)
        XCTAssertEqual(promoted?.scopes, [.captureHistory, .deskResident])
        XCTAssertEqual(deskStore.items.count, 1)
        XCTAssertEqual(deskStore.totalDeskCount, 1)
        XCTAssertEqual(deskStore.captureItems.count, 1, "Promoting to Desk must not duplicate capture history rows")

        // 6. Removing from Desk strips only `.deskResident` and keeps the capture in Recent Captures
        await deskStore.removeAssets(ids: [copiedCapture.id])
        XCTAssertEqual(deskStore.items.count, 0)
        XCTAssertEqual(deskStore.captureItems.count, 1)
        XCTAssertEqual(deskStore.captureItems[0].scopes, [.captureHistory])

        // 7. Removing from Recent Captures deletes the `.captureHistory`-only screenshot cleanly
        await deskStore.removeCaptures(ids: [copiedCapture.id])
        XCTAssertEqual(deskStore.captureItems.count, 0)
        XCTAssertEqual(deskStore.items.count, 0)

        // 8. Memory-only clipboard isolation: desk repo keeps `.captureHistory` only while in-memory ClipboardStore receives `.clipboardHistory`
        let memoryClipboardRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: try ManagedBlobStore(mode: .memoryOnly))
        let memoryClipboardStore = ClipboardStore(
            repository: memoryClipboardRepo,
            broker: PasteboardBroker(board: NSPasteboard(name: NSPasteboard.Name("com.weavepivot.test.capture-mem.\(UUID().uuidString)"))),
            settings: UserSettings(),
            deskRepository: repo,
            thumbnailService: ThumbnailService(mode: .memoryOnly),
            autoOCRImages: false
        )
        var memoryCopyTask: Task<WeaveAsset?, Never>?
        coordinator.shouldIncludeClipboardScopeOnCopy = { false }
        coordinator.onCaptureHistoryRecorded = { asset, output in
            historyAssets.append(asset)
            memoryCopyTask = Task { @MainActor in
                await memoryClipboardStore.recordCapturedImageInClipboardHistory(
                    imageData: output.pngData,
                    fileExtension: output.format.fileExtension,
                    pixelWidth: output.region.pixelWidth,
                    pixelHeight: output.region.pixelHeight,
                    sourceBundleID: output.sourceBundleID,
                    filename: asset.customAlias
                )
            }
        }
        let memRect = CGRect(x: 20, y: 20, width: 120, height: 80)
        coordinator.installFrozenSnapshotForTesting(
            CaptureFrozenSnapshot(displays: [display], framesByDisplayID: [displayID: frozenCG], windowHints: [])
        )
        coordinator.presentInlineAnnotationStage(globalRect: memRect, windowID: nil, displays: [display])
        await coordinator.commitInlineCapture(action: .copy)
        let pendingMemoryCopy = try XCTUnwrap(memoryCopyTask)
        _ = await pendingMemoryCopy.value
        await deskStore.reload()
        await memoryClipboardStore.reload()
        XCTAssertEqual(deskStore.captureItems.count, 1)
        XCTAssertEqual(deskStore.captureItems[0].scopes, [.captureHistory])
        XCTAssertEqual(deskStore.items.count, 0)
        XCTAssertEqual(memoryClipboardStore.items.count, 1)
        XCTAssertEqual(memoryClipboardStore.items[0].scopes, [.clipboardHistory])
        XCTAssertEqual(memoryClipboardStore.items[0].preferredDisplayTitle, "Still-240x160.png")
        XCTAssertEqual(deskStore.captureItems[0].preferredDisplayTitle, "Still-240x160.png")

        // 9. Explicit Collect adds Desk ownership while preserving both default histories.
        coordinator.shouldIncludeClipboardScopeOnCopy = nil
        let collectRect = CGRect(x: 40, y: 40, width: 160, height: 100)
        coordinator.installFrozenSnapshotForTesting(
            CaptureFrozenSnapshot(displays: [display], framesByDisplayID: [displayID: frozenCG], windowHints: [])
        )
        coordinator.presentInlineAnnotationStage(globalRect: collectRect, windowID: nil, displays: [display])
        await coordinator.commitInlineCapture(action: .collectToDesk)
        XCTAssertEqual(collectedAssets.count, 1)
        XCTAssertEqual(collectedAssets[0].scopes, [.captureHistory, .clipboardHistory, .deskResident])
        XCTAssertEqual(collectedAssets[0].preferredDisplayTitle, "Still-320x200.png")
        XCTAssertEqual(coordinator.lastCollectedAssetID, collectedAssets[0].id)

        await deskStore.reload()
        XCTAssertEqual(deskStore.items.count, 1, "Toolbar Collect to Desk must add screenshot to Weave Desk")
        XCTAssertEqual(deskStore.totalDeskCount, 1)
        XCTAssertEqual(deskStore.captureItems.count, 2)
    }

    @MainActor
    func testLiveCaptureWindowSuspensionFollowsOwnWindowPreferenceAndPermission() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let permission = StubCapturePermissionProvider(state: .granted)
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: permission,
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        var suspensions = 0
        var restorations = 0
        coordinator.suspendWindowsForLiveCapture = {
            suspensions += 1
            return { restorations += 1 }
        }

        for includesOwnWindows in [false, true] {
            coordinator.includesOwnWindowsInScreenshots = includesOwnWindows
            for recordsVideo in [false, true] {
                let before = suspensions
                let phase = recordsVideo ? coordinator.beginQuickRecording() : coordinator.beginScrollingCapture()
                XCTAssertEqual(phase, .selecting)
                XCTAssertEqual(suspensions, before + (includesOwnWindows ? 0 : 1))
                coordinator.cancelOrDismiss()
                XCTAssertEqual(restorations, suspensions)
                coordinator.cancelOrDismiss()
                XCTAssertEqual(restorations, suspensions, "A dismissed session must not restore windows twice")
            }
        }

        permission.state = .denied
        coordinator.includesOwnWindowsInScreenshots = false
        let beforeDenied = suspensions
        XCTAssertEqual(coordinator.beginScrollingCapture(), .permissionRequired)
        coordinator.cancelOrDismiss()
        XCTAssertEqual(coordinator.beginQuickRecording(), .permissionRequired)
        coordinator.cancelOrDismiss()
        XCTAssertEqual(suspensions, beforeDenied, "Permission guidance must leave existing windows visible")
        await repository.close()
    }

    @MainActor
    func testFinishedScrollingCaptureCopiesAndKeepsTemplateNameInHistory() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        var copied: Data?
        var observedAsset: WeaveAsset?
        var observedOutput: CaptureOutput?
        let coordinator = CaptureCoordinator(
            repository: repository,
            taskEngine: TaskEngine(),
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { data, _ in copied = data },
            presentsOverlays: false
        )
        coordinator.autoIndexCapturesInBackground = false
        coordinator.filenameTemplate = "Long-{width}x{height}"
        coordinator.onCaptureHistoryRecorded = { asset, output in
            observedAsset = asset
            observedOutput = output
        }
        let image = makeSolidCGImage(width: 120, height: 240, r: 0.2, g: 0.4, b: 0.6)
        let rect = CGRect(x: 10, y: 20, width: 120, height: 240)
        var stitcher = CaptureScrollStitcher(direction: .vertical)
        XCTAssertEqual(stitcher.appendFrame(image), .seeded)
        coordinator.activeScrollingStitcher = stitcher
        coordinator.activeScrollingSourceBundleID = "org.example.Source"
        coordinator.activeScrollingRegion = CaptureRegion(
            displayID: 1, globalPointsRect: rect, displayLocalSourceRect: rect,
            pixelWidth: image.width, pixelHeight: image.height, backingScaleFactor: 1
        )

        coordinator.finishScrollingSession()
        let pending = try XCTUnwrap(coordinator.collectionTask)
        let published = await pending.value
        let asset = try XCTUnwrap(published)
        let output = try XCTUnwrap(observedOutput)

        XCTAssertEqual(copied, output.pngData)
        XCTAssertEqual(observedAsset?.id, asset.id)
        XCTAssertEqual(asset.scopes, [.captureHistory, .clipboardHistory])
        XCTAssertEqual(asset.preferredDisplayTitle, "Long-120x240.png")
        XCTAssertEqual(asset.sourceBundleID, "org.example.Source")
        XCTAssertNil(coordinator.activeScrollingSourceBundleID)
        XCTAssertNil(coordinator.lastCollectedAssetID)
    }

    @MainActor
    func testLegacyCaptureCopyWritesNamedPasteboardAndPreservesCaptureAfterHistoryClear() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.capture-legacy-copy.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let recorded = expectation(description: "Legacy Copy records the completed image")
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { data, _ in
                board.prepareForNewContents(with: [.currentHostOnly])
                XCTAssertTrue(board.setData(data, forType: .png))
            },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        coordinator.autoIndexCapturesInBackground = false
        coordinator.onCaptureHistoryRecorded = { _, _ in recorded.fulfill() }
        let image = makeSolidCGImage(width: 96, height: 180, r: 0.2, g: 0.6, b: 0.4)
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
        XCTAssertEqual(board.data(forType: .png), output.pngData)
        await fulfillment(of: [recorded], timeout: 2)
        let captures = try await repository.query(AssetQuery(scope: .captureHistory))
        let asset = try XCTUnwrap(captures.first)
        XCTAssertEqual(captures.count, 1)
        XCTAssertEqual(asset.scopes, [.captureHistory, .clipboardHistory])
        let desk = try await repository.query(AssetQuery(scope: .deskResident))
        XCTAssertTrue(desk.isEmpty)
        guard case .managedBlob(let blobID, let ext) = asset.payloadLocation else {
            return XCTFail("Legacy Copy must own the saved image payload")
        }
        try await repository.clearClipboardHistory()
        let survivingCapture = try await repository.asset(id: asset.id, in: .captureHistory)
        let survivingBytes = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
        XCTAssertEqual(survivingCapture?.scopes, [.captureHistory])
        XCTAssertEqual(survivingBytes, output.pngData)
        await repository.close()
    }

    @MainActor
    func testScrollingQuickAccessCopySurvivesNextCaptureAndRestoresClipboardHistory() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.scrolling-quick-copy.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { data, _ in
                board.prepareForNewContents(with: [.currentHostOnly])
                XCTAssertTrue(board.setData(data, forType: .png))
            },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        coordinator.autoIndexCapturesInBackground = false
        let image = makeSolidCGImage(width: 120, height: 420, r: 0.2, g: 0.4, b: 0.6)
        let rect = CGRect(x: 10, y: 20, width: image.width, height: image.height)
        var stitcher = CaptureScrollStitcher(direction: .vertical)
        XCTAssertEqual(stitcher.appendFrame(image), .seeded)
        coordinator.activeScrollingStitcher = stitcher
        coordinator.activeScrollingRegion = CaptureRegion(
            displayID: 1, globalPointsRect: rect, displayLocalSourceRect: rect,
            pixelWidth: image.width, pixelHeight: image.height, backingScaleFactor: 1
        )
        coordinator.finishScrollingSession()
        let pending = try XCTUnwrap(coordinator.collectionTask)
        let firstResult = await pending.value
        let first = try XCTUnwrap(firstResult)
        let output = try XCTUnwrap(coordinator.lastOutput)
        let cardID = try XCTUnwrap(coordinator.quickAccessStack.entries.first?.id)
        XCTAssertEqual(board.data(forType: .png), output.pngData)

        // Re-copying a completed card is an explicit action, even after the original clipboard
        // ownership was cleared and another capture starts before its async publication runs.
        try await repository.clearClipboardHistory()
        board.prepareForNewContents(with: [.currentHostOnly])
        XCTAssertTrue(board.setString("Synthetic intervening copy", forType: .string))
        let recopied = expectation(description: "Completed long capture is recorded after Copy")
        coordinator.onCaptureHistoryRecorded = { _, _ in recopied.fulfill() }
        coordinator.makeQuickAccessCallbacks().onCopy(cardID)
        coordinator.cancelTransientCaptureSession()
        let nextImage = makeSolidCGImage(width: 48, height: 32, r: 0.8, g: 0.2, b: 0.1)
        let nextRect = CGRect(x: 0, y: 0, width: nextImage.width, height: nextImage.height)
        let nextOutput = try SystemScreenCaptureBroker.finalizeOutput(
            cgImage: nextImage,
            region: CaptureRegion(
                displayID: 1, globalPointsRect: nextRect, displayLocalSourceRect: nextRect,
                pixelWidth: nextImage.width, pixelHeight: nextImage.height, backingScaleFactor: 1
            ),
            options: CaptureOutputOptions()
        )
        coordinator.lastOriginalOutput = nextOutput
        coordinator.lastOutput = nextOutput
        coordinator.lastAnnotationDocument = CaptureAnnotationDocument(items: [
            CaptureAnnotationItem(
                tool: .rectangle,
                startNormalized: CGPoint(x: 0.1, y: 0.1),
                endNormalized: CGPoint(x: 0.9, y: 0.9)
            )
        ])
        XCTAssertEqual(board.data(forType: .png), output.pngData)
        await fulfillment(of: [recopied], timeout: 2)

        let clipboard = try await repository.query(AssetQuery(scope: .clipboardHistory))
        let capture = try await repository.asset(id: first.id, in: .captureHistory)
        let desk = try await repository.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(clipboard.map(\.id), [first.id], "Copy must restore history without duplicating the capture")
        XCTAssertEqual(capture?.scopes, [.captureHistory, .clipboardHistory])
        XCTAssertTrue(desk.isEmpty)
        XCTAssertEqual(coordinator.quickAccessCardCount, 0)
        let project = try await repository.fetchCaptureProject(id: first.id)
        XCTAssertFalse(project?.hasNonDestructiveEdits ?? true, "The next capture's annotations must not enter the completed card")
        guard case .managedBlob(let blobID, let ext) = try XCTUnwrap(capture).payloadLocation else {
            return XCTFail("The completed long capture must retain its own image payload")
        }
        let storedBytes = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
        XCTAssertEqual(storedBytes, output.pngData)
        await repository.close()
    }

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
        let image = makeSolidCGImage(width: 64, height: 48, r: 0.2, g: 0.4, b: 0.6)
        let fullGIF = try XCTUnwrap(CaptureDiffCurtainEngine.encodeAnimatedGIF(
            frames: (0..<8).map { _ in (image: image, delaySeconds: 0.1) }
        ))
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
        XCTAssertGreaterThan(CGImageSourceGetCount(imageSource), 1)
        XCTAssertLessThan(CGImageSourceGetCount(imageSource), 8)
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
        coordinator.onAssetMetadataIndexed = { metadataIndexedIDs.append($0.id) }
        coordinator.autoIndexCapturesInBackground = true
        coordinator.indexCaptureAssetInBackground(asset: stored, renderedImage: cg)
        for _ in 0..<25 where metadataIndexedIDs.isEmpty {
            try? await Task.sleep(for: .milliseconds(40))
        }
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
        let counter = OSAllocatedUnfairLock(initialState: 0)
        let mp4Pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .mp4, fps: 20, capturesSystemAudio: true, showsClickRipples: false, showsKeystrokes: false),
            width: 320,
            height: 240,
            startUptime: started,
            nowUptime: started,
            hostClockTime: hostNow
        ) { count in counter.withLock { $0 = count } }
        defer { mp4Pipeline.abortSync() }
        try mp4Pipeline.prepareMP4WriterIfNeeded()

        mp4Pipeline.enqueueSampleBuffer(try makeRecordingAudioSample(at: hostNow.seconds), type: .audio, effectiveTime: 0.01)
        mp4Pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: hostNow.seconds + 0.05), type: .screen, effectiveTime: 0.06)
        // Wait for first video frame to start session, then verify audio earlier than firstVideoPTS is rejected.
        try await Task.sleep(for: .milliseconds(80))
        mp4Pipeline.enqueueSampleBuffer(try makeRecordingAudioSample(at: hostNow.seconds + 0.01), type: .audio, effectiveTime: 0.08)
        mp4Pipeline.setPaused(true)
        try await Task.sleep(for: .milliseconds(120))
        let countBeforeResume = counter.withLock { $0 }
        XCTAssertGreaterThanOrEqual(countBeforeResume, 2)
        mp4Pipeline.setPaused(false)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertGreaterThan(counter.withLock { $0 }, countBeforeResume, "Resuming must append a forced frame with monotonic PTS")

        let postResumeEffective = ProcessInfo.processInfo.systemUptime - started + 0.02
        mp4Pipeline.enqueueSampleBuffer(
            try makeRecordingAudioSample(at: hostNow.seconds + postResumeEffective),
            type: .audio,
            effectiveTime: postResumeEffective
        )
        let end = ProcessInfo.processInfo.systemUptime - started
        mp4Pipeline.endCapture(at: end)
        let rawFinishedMP4 = await mp4Pipeline.finish(totalElapsed: end)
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
