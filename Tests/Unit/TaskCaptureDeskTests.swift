import AppKit
import CoreGraphics
import Foundation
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
        try await plugin.activate(
            context: PluginContext(
                pluginID: CapturePlugin.pluginID,
                grantedCapabilities: [.screenCapture, .assetStoreReadWrite, .pasteboardWrite],
                kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
            )
        )
        await plugin.deactivate()
        XCTAssertFalse(coordinator.hasActiveOverlays)
        XCTAssertEqual(coordinator.session.phase, .idle)

        // Grant permission and run selection -> preview -> Collect to Desk.
        permissions.state = .granted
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
        XCTAssertTrue(pngProvider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))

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
}
