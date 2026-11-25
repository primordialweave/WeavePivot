import AppKit
import CoreGraphics
import Foundation
import XCTest

final class M5CompleteV01Tests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-m5-v01-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: base,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return base
    }

    private func makeTestImage(width: Int = 80, height: Int = 80) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.95, green: 0.96, blue: 0.95, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(CGColor(red: 0.145, green: 0.565, blue: 0.431, alpha: 1.0))
        ctx.fill(CGRect(x: 10, y: 10, width: 20, height: 20))
        return ctx.makeImage()!
    }

    func testCursorShakeDetectorTriggersOnRapidHorizontalReversalsAndClampsPouchFrame() {
        var detector = CursorShakeDetector()

        // Vertical motion must never summon the pouch.
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 500, y: 500), timestamp: 1.00)))
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 502, y: 580), timestamp: 1.05)))
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 500, y: 500), timestamp: 1.10)))

        // Three horizontal reversals >= 22 pt inside 0.50 s trigger on the 3rd reversal.
        detector.reset()
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 400, y: 500), timestamp: 2.00)))
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 460, y: 502), timestamp: 2.06)))
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 410, y: 500), timestamp: 2.12))) // 1st reversal
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 470, y: 499), timestamp: 2.18))) // 2nd reversal
        XCTAssertTrue(detector.ingest(.init(point: CGPoint(x: 420, y: 501), timestamp: 2.24)))  // 3rd reversal triggers

        // Cooldown suppresses immediate re-trigger.
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 480, y: 500), timestamp: 2.30)))

        // Screen clamping keeps 88x88 pouch completely inside visible frame.
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let edgeFrame = CursorShakeDetector.pouchFrame(near: CGPoint(x: 1435, y: 870), visibleFrame: visible)
        XCTAssertEqual(edgeFrame.width, 88)
        XCTAssertEqual(edgeFrame.height, 88)
        XCTAssertTrue(visible.contains(edgeFrame))
    }

    func testCaptureSelectionGeometryResizedAndAnnotationUndoRedoRenders() {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let start = CGRect(x: 200, y: 300, width: 120, height: 80)

        let grown = CaptureSelectionGeometry.resized(rect: start, dw: 40, dh: -20, within: bounds)
        XCTAssertEqual(grown.width, 160)
        XCTAssertEqual(grown.height, 60)

        let minClamped = CaptureSelectionGeometry.resized(rect: start, dw: -500, dh: -500, within: bounds)
        XCTAssertEqual(minClamped.width, CaptureSelectionGeometry.minimumSelectionPoints)
        XCTAssertEqual(minClamped.height, CaptureSelectionGeometry.minimumSelectionPoints)

        var doc = CaptureAnnotationDocument()
        XCTAssertFalse(doc.canUndo)
        doc.append(
            CaptureAnnotationItem(
                tool: .rectangle,
                startNormalized: CGPoint(x: 0.1, y: 0.1),
                endNormalized: CGPoint(x: 0.6, y: 0.6)
            )
        )
        doc.append(
            CaptureAnnotationItem(
                tool: .mosaic,
                startNormalized: CGPoint(x: 0.1, y: 0.1),
                endNormalized: CGPoint(x: 0.5, y: 0.5)
            )
        )
        XCTAssertEqual(doc.items.count, 2)
        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.items.count, 1)
        XCTAssertTrue(doc.canRedo)
        XCTAssertTrue(doc.redo())
        XCTAssertEqual(doc.items.count, 2)

        let base = makeTestImage(width: 80, height: 80)
        let rendered = doc.render(onto: base)
        XCTAssertNotNil(rendered)
        XCTAssertEqual(rendered?.width, 80)
        XCTAssertEqual(rendered?.height, 80)
    }

    @MainActor
    func testDeskStoreCopyExternalFilesOnImportCreatesManagedBlobAndPreservesOriginal() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let externalFile = tempDir.appendingPathComponent("design-note.txt")
        let payload = Data("WeavePivot zero-copy vs managed copy check".utf8)
        try payload.write(to: externalFile)

        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: tempDir.appendingPathComponent("Blobs")))
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let desk = DeskStore(repository: repo, taskEngine: TaskEngine())

        // Default is 0B copy external reference.
        let refImported = await desk.ingestDroppedURLs([externalFile])
        XCTAssertEqual(refImported.count, 1)
        XCTAssertTrue(refImported[0].payloadLocation.isExternalUserFile)

        // Switching copyExternalFilesOnImport = true creates a managed copy and deleting Desk entry never removes original.
        desk.copyExternalFilesOnImport = true
        let copyImported = await desk.ingestDroppedURLs([externalFile])
        XCTAssertEqual(copyImported.count, 1)
        guard let blobID = copyImported[0].payloadLocation.ownedBlobID else {
            return XCTFail("Expected managedBlob when copyExternalFilesOnImport is enabled")
        }
        let storedBytes = try await repo.readManagedBlob(id: blobID, fileExtension: "txt")
        XCTAssertEqual(storedBytes, payload)

        await desk.removeAssets(ids: Set(copyImported.map(\.id)))
        XCTAssertTrue(FileManager.default.fileExists(atPath: externalFile.path))
    }

    @MainActor
    func testPluginDisableStopsLivePasteboardBrokerAndSettingsDecodesLegacyPreferences() async throws {
        let boardName = NSPasteboard.Name("com.willxue.pw.weavepivot.unit.\(UUID().uuidString)")
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: try ManagedBlobStore(mode: .memoryOnly))
        let clipboardStore = ClipboardStore(repository: repo, broker: PasteboardBroker(board: NSPasteboard(name: boardName)))
        let plugin = ClipboardPlugin(store: clipboardStore, liveMonitoring: true)
        let registry = PluginRegistry()

        try await registry.register(plugin)
        _ = await registry.activateAllEnabled()
        XCTAssertTrue(clipboardStore.broker.isRunning)

        try await registry.setEnabled(false, id: ClipboardPlugin.pluginID)
        let disabled = await registry.snapshot(id: ClipboardPlugin.pluginID)
        XCTAssertEqual(disabled?.state, .disabled)
        XCTAssertFalse(clipboardStore.broker.isRunning)

        try await registry.setEnabled(true, id: ClipboardPlugin.pluginID)
        let enabled = await registry.snapshot(id: ClipboardPlugin.pluginID)
        XCTAssertEqual(enabled?.state, .active)
        XCTAssertTrue(clipboardStore.broker.isRunning)

        await registry.deactivateAll()
        XCTAssertFalse(clipboardStore.broker.isRunning)

        // Legacy settings JSON without `disabledPluginIDs` must still decode cleanly.
        let encodedSample = try JSONEncoder().encode(PersistedPreferences(language: .zhHans))
        var jsonObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: encodedSample) as? [String: Any])
        jsonObject.removeValue(forKey: "disabledPluginIDs")
        let legacyJSON = try JSONSerialization.data(withJSONObject: jsonObject)
        let decodedLegacy = try JSONDecoder().decode(PersistedPreferences.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.disabledPluginIDs, [])
        XCTAssertEqual(decodedLegacy.language, .zhHans)

        // Round-trip persistence of disabled plugins + Desk copy toggle.
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let settingsURL = tempDir.appendingPathComponent("Preferences/settings.json")
        let settingsStore = SettingsStore(mode: .persistent(fileURL: settingsURL))
        var updatedSettings = UserSettings.defaults
        updatedSettings.deskCopyExternalFilesOnImport = true
        _ = try settingsStore.update { prefs in
            prefs.userSettings = updatedSettings
            prefs.disabledPluginIDs = [CapturePlugin.pluginID]
        }

        let reloaded = SettingsStore(mode: .persistent(fileURL: settingsURL))
        XCTAssertEqual(reloaded.current.disabledPluginIDs, [CapturePlugin.pluginID])
        XCTAssertTrue(reloaded.current.userSettings.deskCopyExternalFilesOnImport)
    }
}
