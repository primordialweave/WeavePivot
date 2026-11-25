import Foundation
import XCTest

final class M5HardeningAndSecurityTests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-m5-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: base,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return base
    }

    func testSQLitePersistenceAcrossReopenAndOrphanBlobReconciliation() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("db/weavepivot.sqlite")
        let blobDir = tempDir.appendingPathComponent("blobs", isDirectory: true)

        let blobStore1 = try ManagedBlobStore(mode: .persistent(rootURL: blobDir))
        let repo1 = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore1)

        let blobID = UUID()
        _ = try await repo1.storeManagedBlob(id: blobID, data: Data("persisted-payload".utf8), fileExtension: "txt")
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "txt"),
            contentFingerprint: "m5-reopen-fp",
            isPinned: true,
            byteCount: 17
        )
        _ = try await repo1.upsert(asset, title: "Persisted Desk Item", searchText: "persisted desk item")
        await repo1.close()

        // Plant an orphan blob file simulating an unclean crash before metadata commit.
        let orphanBlob = blobDir.appendingPathComponent("\(UUID().uuidString).dat")
        try Data("orphan".utf8).write(to: orphanBlob, options: .atomic)

        let blobStore2 = try ManagedBlobStore(mode: .persistent(rootURL: blobDir))
        let repo2 = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore2)
        let cleaned = try await repo2.reconcileOrphanedBlobs()
        XCTAssertEqual(cleaned, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanBlob.path))

        let reloaded = try await repo2.query(AssetQuery(scope: .deskResident, searchText: "Persisted"))
        XCTAssertEqual(reloaded.count, 1)
        XCTAssertEqual(reloaded.first?.id, asset.id)
        let readBlob = try await repo2.readManagedBlob(id: blobID, fileExtension: "txt")
        XCTAssertEqual(String(data: readBlob, encoding: .utf8), "persisted-payload")
        await repo2.close()
    }

    func testFiveHundredItemFTS5SearchLatencyAndOversizedBlobRejection() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let blobStore = try ManagedBlobStore(mode: .memoryOnly, maxPayloadBytes: Int(UserSettings.defaultMaxSinglePayloadBytes))
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)

        for i in 0..<500 {
            let content = i == 342
                ? "Synthetic celadon needle token entry #342"
                : "Synthetic clipboard entry number \(i) payload"
            let item = WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText(content),
                contentFingerprint: "m5-batch-\(i)",
                byteCount: Int64(content.utf8.count)
            )
            _ = try await repo.upsert(item)
        }

        let start = CFAbsoluteTimeGetCurrent()
        let hits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "needle"))
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        XCTAssertEqual(hits.count, 1)
        XCTAssertLessThan(elapsedMs, 250.0)

        let oversizedData = Data(count: Int(UserSettings.defaultMaxSinglePayloadBytes) + 1)
        do {
            _ = try await blobStore.writeBlob(id: UUID(), data: oversizedData, fileExtension: "bin")
            XCTFail("Expected sizeLimitExceeded error")
        } catch ManagedBlobStoreError.sizeLimitExceeded {
            // Expected TC-CLIP-05 cap enforcement.
        }
        await repo.close()
    }

    func testSettingsStoreAtomicSavePermissionsClampingAndShortcutPersistence() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsURL = tempDir.appendingPathComponent("Preferences/settings.json")
        let store = SettingsStore(mode: .persistent(fileURL: settingsURL))

        var prefs = PersistedPreferences(
            language: .zhHans,
            userSettings: UserSettings(
                clipboardPersistenceEnabled: false,
                clipboardRetentionDays: 999,
                clipboardMaxItems: 42,
                excludedClipboardBundleIDs: ["com.agilebits.onepassword7"]
            ),
            customShortcuts: [
                .captureRegion: KeyCombination(keyCode: KeyCode.ansi7, modifiers: [.shift, .command])
            ]
        )
        prefs.userSettings = PersistedPreferences.clamped(prefs.userSettings)
        XCTAssertEqual(prefs.userSettings.clipboardRetentionDays, UserSettings.defaults.clipboardRetentionDays)
        XCTAssertEqual(prefs.userSettings.clipboardMaxItems, UserSettings.defaults.clipboardMaxItems)

        try store.save(prefs)
        let attrs = try FileManager.default.attributesOfItem(atPath: settingsURL.path)
        let posix = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(posix, 0o600)

        let reloaded = SettingsStore(mode: .persistent(fileURL: settingsURL))
        XCTAssertEqual(reloaded.current.language, .zhHans)
        XCTAssertFalse(reloaded.current.userSettings.clipboardPersistenceEnabled)
        XCTAssertEqual(
            reloaded.current.customShortcuts[.captureRegion],
            KeyCombination(keyCode: KeyCode.ansi7, modifiers: [.shift, .command])
        )
    }

    func testCaptureSelectionGeometryNudgeClampingAndSecurityGuards() throws {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let initial = CGRect(x: 1390, y: 10, width: 100, height: 50)
        let nudgedRightUp = CaptureSelectionGeometry.nudged(rect: initial, dx: 50, dy: -20, within: bounds)
        XCTAssertEqual(nudgedRightUp, CGRect(x: 1340, y: 0, width: 100, height: 50))

        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let validFile = tempDir.appendingPathComponent("note.txt")
        try Data("ok".utf8).write(to: validFile)
        guard case .success(let resolved) = PathSafetyGuard.validateIncomingFileURL(validFile, allowedRoot: tempDir) else {
            return XCTFail("Expected valid file inside root")
        }
        XCTAssertEqual(resolved.lastPathComponent, "note.txt")

        // Cyclic symlink pair must fail safely without infinite recursion.
        let linkA = tempDir.appendingPathComponent("loopA")
        let linkB = tempDir.appendingPathComponent("loopB")
        try FileManager.default.createSymbolicLink(at: linkA, withDestinationURL: linkB)
        try FileManager.default.createSymbolicLink(at: linkB, withDestinationURL: linkA)
        XCTAssertEqual(
            PathSafetyGuard.validateIncomingFileURL(linkA),
            .failure(.cyclicOrUnresolvableSymlink)
        )

        let syntheticHome = "/" + "Users" + "/synthetic_person/Documents/private-note.txt"
        let redacted = LogRedactor.redact("Failed to open \(syntheticHome)")
        XCTAssertFalse(redacted.contains("synthetic_person"))
        XCTAssertTrue(redacted.contains(LogRedactor.redactedHomeToken))
    }
}
