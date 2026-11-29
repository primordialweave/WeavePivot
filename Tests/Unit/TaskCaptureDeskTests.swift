import AppKit
import CoreGraphics
import Foundation
import os
import UniformTypeIdentifiers
import XCTest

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
        await initialRepo.close()

        let failed = await coordinator.collectLastCaptureToDesk()
        XCTAssertNil(failed)
        XCTAssertEqual(coordinator.session.phase, previewPhase)
        XCTAssertEqual(coordinator.lastOutput?.pngData, originalPNG)
        XCTAssertTrue(coordinator.hasActiveOverlays)
        XCTAssertNotNil(coordinator.lastErrorMessage)
        let stagedBytes = try await initialBlobStore.totalManagedBytes()
        XCTAssertEqual(stagedBytes, 0)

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
        let coordinator = CaptureCoordinator(repository: repo, permissionProvider: StubCapturePermissionProvider(state: .granted), presentsOverlays: false)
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
}
