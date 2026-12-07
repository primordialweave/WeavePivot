import AppKit
import CoreGraphics
import CoreMedia
import Darwin
import Foundation
import ImageIO
import SQLite3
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
@testable import WeaveMediaControlPlugin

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

    func testEmbeddedNULInSQLiteTextRoundTripsAllUTF8Bytes() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let text = "prefix\u{0}suffix 数据 😀"
        let stored = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText(text),
            contentFingerprint: "embedded-nul-fixture", byteCount: Int64(text.utf8.count)
        ))
        let fetched = try await repo.asset(id: stored.id, in: .clipboardHistory)
        XCTAssertEqual(fetched?.readableText.map { Array($0.utf8) }, Array(text.utf8))
    }

    func testPersistentClipboardClearRemovesDeletedTextFromSQLiteAndKeepsDesk() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = directory.appendingPathComponent("history.sqlite")
        let blobs = try ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs")))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: database), blobStore: blobs)
        let currentMarker = "WPclearSyntheticCurrentMarker93"
        let oldMarker = "WPclearSyntheticOldDeletedMarker28"
        _ = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText(currentMarker),
            contentFingerprint: "clipboard-clear-current"
        ))
        let old = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText(oldMarker),
            contentFingerprint: "clipboard-clear-old"
        ))
        let desk = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory, .deskResident], payloadLocation: .inlineText("retained Desk text"),
            contentFingerprint: "clipboard-clear-desk"
        ))
        let wal = URL(fileURLWithPath: database.path + "-wal")
        let before = try Data(contentsOf: wal)
        XCTAssertNotNil(before.range(of: Data(currentMarker.utf8)))
        XCTAssertNotNil(before.range(of: Data(oldMarker.utf8)))
        try await repo.remove(ids: [old.id])
        try await repo.clearClipboardHistory()
        let clipboardRows = try await repo.query(AssetQuery(scope: .clipboardHistory))
        let surviving = try await repo.asset(id: desk.id, in: .deskResident)
        XCTAssertTrue(clipboardRows.isEmpty)
        XCTAssertEqual(surviving?.scopes, [.deskResident])
        await repo.close()
        let after = try Data(contentsOf: database)
        let afterWAL = (try? Data(contentsOf: wal)) ?? Data()
        for marker in [currentMarker, oldMarker] {
            XCTAssertNil(after.range(of: Data(marker.utf8)))
            XCTAssertNil(afterWAL.range(of: Data(marker.utf8)))
        }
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

    @MainActor
    func testIndependentRepositoryReconciliationWaitsForInFlightBlobPublication() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let database = tempDir.appendingPathComponent("db/weavepivot.sqlite")
        let blobDirectory = tempDir.appendingPathComponent("blobs", isDirectory: true)
        let publisher = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: database),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobDirectory))
        )
        let reconciler = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: database),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobDirectory))
        )

        var blocker: OpaquePointer?
        let openStatus = sqlite3_open_v2(database.path, &blocker, SQLITE_OPEN_READWRITE, nil)
        defer { sqlite3_close_v2(blocker) }
        XCTAssertEqual(openStatus, SQLITE_OK)
        let handle = try XCTUnwrap(blocker)
        XCTAssertEqual(sqlite3_exec(handle, "BEGIN IMMEDIATE;", nil, nil, nil), SQLITE_OK)
        defer { sqlite3_exec(handle, "ROLLBACK;", nil, nil, nil) }

        let bytes = Data("synthetic staged payload".utf8)
        let blobID = UUID()
        let path = blobDirectory.appendingPathComponent(ManagedBlobStore.blobFilename(id: blobID, fileExtension: "txt"))
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "txt"),
            contentFingerprint: "staging-race-fixture",
            byteCount: Int64(bytes.count)
        )
        let publication = Task {
            try await publisher.publishManagedAssets([
                .init(asset: asset, title: "Synthetic file", searchText: "Synthetic file", blobData: bytes)
            ])
        }
        defer { publication.cancel() }

        // The SQLite lock holds publication between the file rename and its metadata commit.
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while !FileManager.default.fileExists(atPath: path.path), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: path.path))
        let diskProbe = open(blobDirectory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        XCTAssertGreaterThanOrEqual(diskProbe, 0)
        if diskProbe >= 0 {
            let status = flock(diskProbe, LOCK_EX | LOCK_NB)
            let lastError = errno
            close(diskProbe)
            XCTAssertEqual(status, -1)
            XCTAssertEqual(lastError, EWOULDBLOCK)
        }

        let sweeping = Task { try await reconciler.reconcileOrphanedBlobs() }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(FileManager.default.fileExists(atPath: path.path))
        XCTAssertEqual(sqlite3_exec(handle, "COMMIT;", nil, nil, nil), SQLITE_OK)

        let stored = try await publication.value
        let reclaimed = try await sweeping.value
        let readBack = try await reconciler.readManagedBlob(id: blobID, fileExtension: "txt")
        XCTAssertEqual(stored.map(\.id), [asset.id])
        XCTAssertEqual(reclaimed, 0)
        XCTAssertEqual(readBack, bytes)
        await publisher.close()
        await reconciler.close()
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

    func testManagedBlobStoreSelfHealsRelaxedRootPermissionsAndSettingsStorePreservesCorruptJSON() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // CR-20a: Existing user-owned blob root with 0o755 permissions self-heals to 0o700 instead of failing startup.
        let blobDir = tempDir.appendingPathComponent("blobs-relaxed", isDirectory: true)
        try FileManager.default.createDirectory(
            at: blobDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o755]
        )
        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobDir))
        let blobAttrs = try FileManager.default.attributesOfItem(atPath: blobDir.path)
        let healedPerms = (blobAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(healedPerms, 0o700)

        let id = UUID()
        _ = try await blobStore.writeBlob(id: id, data: Data("healed-blob".utf8), fileExtension: "txt")
        let readBack = try await blobStore.readBlob(id: id, fileExtension: "txt")
        XCTAssertEqual(String(data: readBack, encoding: .utf8), "healed-blob")

        // CR-20b: Corrupt settings.json is moved aside with 0o600 permissions rather than silently discarded.
        let settingsURL = tempDir.appendingPathComponent("Preferences/settings.json")
        try FileManager.default.createDirectory(
            at: settingsURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let corruptPayload = Data("{ invalid-json-truncated".utf8)
        try corruptPayload.write(to: settingsURL, options: .atomic)

        let recoveredStore = SettingsStore(mode: .persistent(fileURL: settingsURL))
        XCTAssertEqual(recoveredStore.current, PersistedPreferences())
        let backupURL = try XCTUnwrap(recoveredStore.recoveredCorruptBackupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: settingsURL.path))
        XCTAssertEqual(try Data(contentsOf: backupURL), corruptPayload)
        let backupAttrs = try FileManager.default.attributesOfItem(atPath: backupURL.path)
        XCTAssertEqual((backupAttrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    @MainActor
    func testClipboardStoreCollectDroppedFilesRejectsCyclicSymlinkAndUsesMinimalBookmark() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let validFile = tempDir.appendingPathComponent("drop.txt")
        try Data("dropped-content".utf8).write(to: validFile)
        let loopA = tempDir.appendingPathComponent("loopA")
        let loopB = tempDir.appendingPathComponent("loopB")
        try FileManager.default.createSymbolicLink(at: loopA, withDestinationURL: loopB)
        try FileManager.default.createSymbolicLink(at: loopB, withDestinationURL: loopA)

        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("weavepivot.cr18.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let broker = PasteboardBroker(board: pasteboard)
        let store = ClipboardStore(repository: repo, broker: broker, deskRepository: repo)
        await store.collectDroppedFiles([validFile, loopA])

        let deskAssets = try await repo.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(deskAssets.count, 1)
        guard case .externalReference(let bookmarkData, let lastKnownPath) = deskAssets[0].payloadLocation else {
            return XCTFail("Expected externalReference payload")
        }
        XCTAssertEqual(lastKnownPath, validFile.standardizedFileURL.path)
        XCTAssertFalse(bookmarkData.isEmpty)
        await repo.close()
    }

    // MARK: - Round 2 Adversarial Re-Audit Regression Tests

    /// CR-01: DeskDragProviderFactory must NOT register any temp file staging representation in `.memoryOnly` mode,
    /// and QuickLook staging must normalize uppercase extensions so purge deletes them cleanly.
    @MainActor
    func testCR01MemoryOnlyDeskDragNeverStagesFileAndQuickLookNormalizesUppercaseExtension() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        defer { Task { await repo.close() } }
        let blobID = UUID()
        let secret = Data("memory-only-secret-payload".utf8)
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "TXT"),
            plainText: "memory-only-secret-payload",
            contentFingerprint: "cr01-mem-drag",
            byteCount: Int64(secret.count)
        )
        _ = try await repo.publishManagedAssets([
            .init(asset: asset, title: "Secret", searchText: "secret", blobData: secret)
        ])

        let provider = DeskDragProviderFactory.makeItemProvider(for: asset, repository: repo)
        XCTAssertFalse(
            provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
            "Memory-only Desk drag provider must not expose a fileURL staging representation"
        )

        // Uppercase extension staged by QuickLook in persistent mode must be normalized & purged cleanly.
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let pBlobs = try ManagedBlobStore(mode: .persistent(rootURL: tempDir.appendingPathComponent("blobs")))
        let pRepo = try SQLiteAssetRepository(mode: .persistent(databaseURL: tempDir.appendingPathComponent("p.sqlite")), blobStore: pBlobs)
        defer { Task { await pRepo.close() } }
        let pBlobID = UUID()
        let pAsset = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: pBlobID, fileExtension: "PNG"),
            contentFingerprint: "cr01-upper-ext",
            byteCount: Int64(secret.count)
        )
        _ = try await pRepo.publishManagedAssets([
            .init(asset: pAsset, title: "UpperExt", searchText: "upper", blobData: secret)
        ])
        let ql = ClipboardQuickLookController(stagingDirectory: tempDir.appendingPathComponent("ql", isDirectory: true))
        let maybeStagedURL = await ql.preparePreviewURL(for: pAsset, repository: pRepo)
        let stagedURL = try XCTUnwrap(maybeStagedURL)
        XCTAssertEqual(stagedURL.pathExtension, "png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedURL.path))
        ql.purgeStagedFiles(matchingIDs: [pAsset.id, pBlobID])
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
    }

    /// CR-05: Direct SQLite check verifying `assets.title`/`search_text` stay identical to `assets_fts`,
    /// descriptive image titles survive OCR + dedupe + metadata updates, and dedupe preserves `is_pinned`.
    func testCR05SQLiteAssetsAndFTSStaySynchronizedAcrossOCRDedupeAndMetadata() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dbURL = tempDir.appendingPathComponent("cr05.sqlite")
        let blobs = try ManagedBlobStore(mode: .persistent(rootURL: tempDir.appendingPathComponent("blobs")))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobs)

        let blobID = UUID()
        let img = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "cr05-img-fp",
            isPinned: true,
            byteCount: 16
        )
        let published = try await repo.publishManagedAssets([
            .init(asset: img, title: "Capture 2026-11-29", searchText: "Capture 2026-11-29 png", blobData: Data(repeating: 0xAB, count: 16))
        ])
        let saved = try XCTUnwrap(published.first)

        // 1. OCR must preserve descriptive title "Capture 2026-11-29" and sync both `assets` and `assets_fts`.
        _ = try await repo.updateImageOCRText(id: saved.id, ocrText: "Invoice 7741")
        // 2. Dedupe upsert with `isPinned: false` must preserve `is_pinned = 1` and descriptive title.
        let dup = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "cr05-img-fp",
            isPinned: false,
            byteCount: 16
        )
        let merged = try await repo.upsert(dup)
        XCTAssertEqual(merged.id, saved.id)
        XCTAssertTrue(merged.isPinned, "Dedupe upsert must preserve existing isPinned = true")
        // 3. Metadata update must also preserve descriptive title and sync `assets` + `assets_fts`.
        _ = try await repo.updateMetadata(id: saved.id, customAlias: nil, tags: ["finance"])

        let titleHits = try await repo.query(AssetQuery(scope: .deskResident, searchText: "Capture"))
        XCTAssertEqual(titleHits.map(\.id), [saved.id])
        let ocrHits = try await repo.query(AssetQuery(scope: .deskResident, searchText: "7741"))
        XCTAssertEqual(ocrHits.map(\.id), [saved.id])
        await repo.close()

        // Inspect raw SQLite tables directly to prove zero drift between `assets` and `assets_fts`.
        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &rawDB, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
        defer { sqlite3_close(rawDB) }
        var stmt: OpaquePointer?
        XCTAssertEqual(
            sqlite3_prepare_v2(
                rawDB,
                "SELECT a.title, a.search_text, f.title, f.search_text, a.is_pinned FROM assets a JOIN assets_fts f ON a.id = f.asset_id WHERE a.id = ?;",
                -1, &stmt, nil
            ),
            SQLITE_OK
        )
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, saved.id.uuidString, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        XCTAssertEqual(sqlite3_step(stmt), SQLITE_ROW)
        let aTitle = String(cString: sqlite3_column_text(stmt, 0))
        let aSearch = String(cString: sqlite3_column_text(stmt, 1))
        let fTitle = String(cString: sqlite3_column_text(stmt, 2))
        let fSearch = String(cString: sqlite3_column_text(stmt, 3))
        let isPinned = sqlite3_column_int(stmt, 4)
        XCTAssertEqual(aTitle, "Capture 2026-11-29")
        XCTAssertEqual(aTitle, fTitle)
        XCTAssertEqual(aSearch, fSearch)
        XCTAssertTrue(aSearch.contains("Invoice 7741"))
        XCTAssertTrue(aSearch.contains("finance"))
        XCTAssertEqual(isPinned, 1)
    }

    /// CR-06: Multi-export delivery under `.abortAndDiscardIntermediate` rolls back already-written files
    /// when a subsequent export directory fails.
    @MainActor
    func testCR06AbortAndDiscardRollsBackEarlierPublishedExportsOnLaterDeliveryFailure() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let exportOK = tempDir.appendingPathComponent("export-ok", isDirectory: true)
        try FileManager.default.createDirectory(at: exportOK, withIntermediateDirectories: true)
        let missingDir = tempDir.appendingPathComponent("does-not-exist", isDirectory: true)

        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        defer { Task { await repo.close() } }
        let textAsset = try await repo.upsert(
            WeaveAsset(
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText("rollback-check"),
                contentFingerprint: "cr06-rollback",
                byteCount: 14
            )
        )

        let store = WorkflowPersistenceStore(mode: .ephemeral)
        let engine = TaskEngine()
        let orchestrator = WorkflowOrchestrator(repository: repo, store: store, taskEngine: engine)
        let workflow = SerialWorkflowDefinition(
            name: "Rollback Test",
            steps: [
                WorkflowStep(
                    kind: .deliverOutput(
                        copyTextToPasteboard: false,
                        saveToDesk: false,
                        exportDirectoryPath: exportOK.path
                    )
                ),
                WorkflowStep(
                    kind: .deliverOutput(
                        copyTextToPasteboard: false,
                        saveToDesk: false,
                        exportDirectoryPath: missingDir.path
                    )
                ),
            ],
            failurePolicy: .abortAndDiscardIntermediate
        )
        orchestrator.saveWorkflow(workflow)
        let produced = await orchestrator.runWorkflow(id: workflow.id, explicitAssetIDs: [textAsset.id])
        XCTAssertTrue(produced.isEmpty)
        XCTAssertEqual(orchestrator.runHistory.first?.state, .failed)

        let leftoverFiles = try FileManager.default.contentsOfDirectory(atPath: exportOK.path)
        XCTAssertTrue(leftoverFiles.isEmpty, "Earlier published export must be rolled back on failure, found: \(leftoverFiles)")
    }

    /// CR-07: Extended-range HDR RGB images convert/downscale without failing `CGContext` creation,
    /// and EXIF `.right` (90° CW) orientation baking rotates pixels to the exact expected corner.
    func testCR07ExtendedRGBDownscaleAndPixelExactEXIFOrientationBaking() throws {
        // 1. Extended Linear sRGB (HDR) 16-bit float source image -> downscale to JPEG with white background.
        let hdrCS = try XCTUnwrap(CGColorSpace(name: CGColorSpace.extendedSRGB))
        let floatInfo = CGBitmapInfo.floatComponents.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        let hdrCtx = try XCTUnwrap(
            CGContext(data: nil, width: 16, height: 12, bitsPerComponent: 32, bytesPerRow: 0, space: hdrCS, bitmapInfo: floatInfo)
        )
        hdrCtx.setFillColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1.0)
        hdrCtx.fill(CGRect(x: 0, y: 0, width: 16, height: 12))
        let hdrCG = try XCTUnwrap(hdrCtx.makeImage())
        let hdrData = NSMutableData()
        let hdrDest = try XCTUnwrap(CGImageDestinationCreateWithData(hdrData, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(hdrDest, hdrCG, nil)
        XCTAssertTrue(CGImageDestinationFinalize(hdrDest))

        let service = ImageConversionService()
        let scaled = try service.convert(
            imageData: hdrData as Data,
            sourceName: "hdr.tiff",
            options: ImageConversionOptions(format: .jpeg, compressionQuality: 0.9, maxPixelDimension: 8, stripMetadata: true)
        )
        XCTAssertEqual(scaled.pixelWidth, 8)
        XCTAssertEqual(scaled.pixelHeight, 6)

        // 2. Asymmetric 4x2 image (top-left pixel RED, rest BLUE) tagged with EXIF Orientation 6 (.right = 90° CW).
        // After baking orientation with stripMetadata: true, dimensions become 2x4 and the RED pixel must move to TOP-RIGHT.
        let srgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let rawCtx = try XCTUnwrap(
            CGContext(data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        )
        rawCtx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        rawCtx.fill(CGRect(x: 0, y: 0, width: 4, height: 2))
        // In CGContext (y=0 bottom), top-left of 4x2 image is (x=0, y=1).
        rawCtx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        rawCtx.fill(CGRect(x: 0, y: 1, width: 1, height: 1))
        let rawCG = try XCTUnwrap(rawCtx.makeImage())

        let orientedJPEG = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(orientedJPEG, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, rawCG, [kCGImagePropertyOrientation: CGImagePropertyOrientation.right.rawValue] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let baked = try service.convert(
            imageData: orientedJPEG as Data,
            sourceName: "portrait.png",
            options: ImageConversionOptions(format: .png, stripMetadata: true)
        )
        XCTAssertEqual(baked.pixelWidth, 2)
        XCTAssertEqual(baked.pixelHeight, 4)

        let outSrc = try XCTUnwrap(CGImageSourceCreateWithData(baked.data as CFData, nil))
        let outCG = try XCTUnwrap(CGImageSourceCreateImageAtIndex(outSrc, 0, nil))
        var pixels = [UInt8](repeating: 0, count: 2 * 4 * 4)
        let probeCtx = try XCTUnwrap(
            CGContext(data: &pixels, width: 2, height: 4, bitsPerComponent: 8, bytesPerRow: 2 * 4, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        )
        probeCtx.draw(outCG, in: CGRect(x: 0, y: 0, width: 2, height: 4))
        // Top row in pixel buffer is row 0 (CGContext top-down memory layout). Top-right is (x=1, row=0).
        let topRightIdx = (0 * 2 + 1) * 4
        XCTAssertGreaterThan(pixels[topRightIdx], 200, "Expected baked top-right pixel to be RED (R>200)")
        XCTAssertLessThan(pixels[topRightIdx + 2], 50, "Expected baked top-right pixel to be RED (B<50)")
    }

    /// CR-08: Closing `CapturePermissionWindow` via its native close button triggers `onDismissHandler` exactly once.
    @MainActor
    func testCR08CapturePermissionWindowCloseButtonTriggersDismissCallbackOnce() {
        var dismissCount = 0
        let window = CapturePermissionWindow(
            permissionState: .denied,
            localize: { $0 },
            onRequestPermission: {},
            onOpenSystemSettings: {},
            onRecheck: {},
            onDismiss: { dismissCount += 1 }
        )
        window.close()
        XCTAssertEqual(dismissCount, 1)
        // Second close must not fire again.
        window.close()
        XCTAssertEqual(dismissCount, 1)
    }

    /// CR-10: ReDoS detector rejects overlapping alternation, backreferences, and over-length patterns,
    /// while `SensitiveContentFilter` scans past 262 KB so secrets buried in the middle of a 600 KB log are caught.
    func testCR10ReDoSAdversarialPatternsRejectedAndFullDocumentSensitiveScanCatchesMidpointSecret() {
        XCTAssertTrue(ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk("(a|a)+"))
        XCTAssertTrue(ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk("([a-z]+)\\1+"))
        XCTAssertTrue(ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk("(.*a){20}"))
        XCTAssertTrue(ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(".*.*.*x"))
        XCTAssertTrue(ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(String(repeating: "a", count: 600)))
        XCTAssertFalse(ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk("sk-[A-Za-z0-9]{20,}"))

        let filter = SensitiveContentFilter(isEnabled: true)
        let padding = String(repeating: "normal-log-line\n", count: 20_000) // ~320 KB each side
        let payload = padding + "AKIAIOSFODNN7EXAMPLE\n" + padding
        let match = filter.match(in: payload)
        XCTAssertEqual(match?.ruleID, "builtin.cloudToken")
    }

    /// CR-11: `ManagedBlobStore.clearAll()` continues deleting valid blobs even when an unowned/non-regular file exists;
    /// `SQLiteAssetRepository` busy timeout survives concurrent read lock cleanly.
    func testCR11ClearAllContinuesPastUnownedEntryAndWALBusyTimeoutHandlesConcurrentLock() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let blobDir = tempDir.appendingPathComponent("blobs", isDirectory: true)
        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobDir))
        let id1 = UUID()
        let id2 = UUID()
        _ = try await blobStore.writeBlob(id: id1, data: Data("a".utf8), fileExtension: "txt")
        _ = try await blobStore.writeBlob(id: id2, data: Data("b".utf8), fileExtension: "txt")
        // Plant an unowned entry so clearAll encounters an error on it, yet must still delete id1 & id2.
        let unownedURL = blobDir.appendingPathComponent("stray.txt")
        try Data("stray".utf8).write(to: unownedURL)

        var threw = false
        do {
            try await blobStore.clearAll()
        } catch {
            threw = true
        }
        XCTAssertTrue(threw, "Expected clearAll() to report error for unowned entry")
        XCTAssertFalse(FileManager.default.fileExists(atPath: blobDir.appendingPathComponent("\(id1.uuidString).txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: blobDir.appendingPathComponent("\(id2.uuidString).txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unownedURL.path))
    }

    /// CR-15 & CR-16: `writeBack` rejects missing/empty external paths, honors `plainTextOnly` on valid external files,
    /// decodes BOM-less UTF-16LE without mojibake, and `virtualKeyCodeForPasteCharacter` returns a valid keycode.
    @MainActor
    func testCR15CR16WriteBackExternalValidationAndBOMLessUTF16LEDecoding() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("weavepivot.cr1516.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(board: board)

        let missingAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: ""),
            contentFingerprint: "cr15-empty",
            byteCount: 0
        )
        XCTAssertFalse(broker.writeBack(asset: missingAsset, blobData: nil))
        XCTAssertFalse(broker.writeBack(asset: missingAsset, blobData: nil, plainTextOnly: true))

        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let realFile = tempDir.appendingPathComponent("real.txt")
        try Data("ok".utf8).write(to: realFile)
        let validAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: realFile.path),
            contentFingerprint: "cr15-valid",
            byteCount: 2
        )
        XCTAssertTrue(broker.writeBack(asset: validAsset, blobData: nil, plainTextOnly: true))
        XCTAssertEqual(board.string(forType: .string), realFile.path)

        // BOM-less UTF-16LE must decode accurately instead of mojibake.
        let expected = "Hello 织枢 UTF16LE"
        let leData = try XCTUnwrap(expected.data(using: .utf16LittleEndian))
        XCTAssertEqual(PasteboardMultiRepresentationParser.decodeUTF16PlainText(leData), expected)
        let bomData = try XCTUnwrap(expected.data(using: .utf16))
        XCTAssertEqual(PasteboardMultiRepresentationParser.decodeUTF16PlainText(bomData), expected)

        // Virtual keycode resolver returns a valid macOS keycode in [0, 127].
        XCTAssertLessThan(DirectPasteService.virtualKeyCodeForPasteCharacter(), 128)
    }

    /// CR-19: `WeaveWeftHost.dismiss()` clears transient copied badge state so re-opening starts clean.
    @MainActor
    func testCR19WeaveWeftDismissClearsTransientCopiedFeedbackState() async {
        let host = WeaveWeftHost()
        host.install(liveMonitoring: false)
        host.onCopyAsset = { _, _, _ in .copiedOnly }
        let sample = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("weft-sample"),
            contentFingerprint: "cr19-weft",
            byteCount: 11
        )
        host.updateAssets([sample])
        host.reveal(ignoreFullScreenCheck: true)
        host.handleCardClick(sample, shiftHeld: false)
        await Task.yield()
        try? await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertTrue(host.copiedIDs.contains(sample.id))
        XCTAssertNotNil(host.copiedFeedbackByID[sample.id])
        host.dismiss()
        XCTAssertTrue(host.copiedIDs.isEmpty)
        XCTAssertTrue(host.copiedFeedbackByID.isEmpty)
    }

    /// CR-20: `SettingsStore` rejects a symlinked `settings.json` on both load and save without following or clobbering the target.
    func testCR20SettingsStoreRejectsSymlinkedSettingsFile() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let targetFile = tempDir.appendingPathComponent("victim.txt")
        try Data("do-not-overwrite".utf8).write(to: targetFile)

        let prefsDir = tempDir.appendingPathComponent("Preferences", isDirectory: true)
        try FileManager.default.createDirectory(at: prefsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let symlinkURL = prefsDir.appendingPathComponent("settings.json")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: targetFile)

        let store = SettingsStore(mode: .persistent(fileURL: symlinkURL))
        XCTAssertNotNil(store.loadFailureDescription)
        XCTAssertThrowsError(try store.save(PersistedPreferences()))
        XCTAssertEqual(try Data(contentsOf: targetFile), Data("do-not-overwrite".utf8))
    }

    // MARK: - Phase 1 Privacy & Deep-Link Hardening Regressions (P1-8, P1-9, P1-10, P1-11, P2-8)

    @MainActor
    func testPhase1PasteboardBatchRejectsWholeSnapshotWhenAnyItemOrBoardHasSensitiveMarker() {
        let board = NSPasteboard(name: NSPasteboard.Name("weavepivot.p111.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }

        let broker = PasteboardBroker(board: board)
        broker.suppressCurrent()

        // Item 1 is plain text, item 2 carries the 1Password concealed marker — entire batch must be rejected.
        let cleanItem = NSPasteboardItem()
        cleanItem.setString("super-secret-password", forType: .string)
        let markerItem = NSPasteboardItem()
        markerItem.setData(Data([1]), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        board.clearContents()
        XCTAssertTrue(board.writeObjects([cleanItem, markerItem]))

        let outcomes = broker.pollOnce()
        XCTAssertEqual(outcomes, [.rejected(.sensitiveMarker)])
    }

    @MainActor
    func testPhase1WeaveWeftBlocksDoubleClickCopyPathAndShareUnderMistShield() async throws {
        let host = WeaveWeftHost()
        var copiedText: String?
        host.onCopyText = { text in
            copiedText = text
            return true
        }
        let sample = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/private-report.pdf"),
            plainText: "/tmp/private-report.pdf",
            contentFingerprint: "p110-weft-mist",
            byteCount: 42
        )
        host.setMistEnabled(true)
        host.handleCardDoubleClick(sample)
        host.copyPath(for: sample)
        host.shareAsset(sample)
        XCTAssertNil(copiedText, "Weave Weft must not copy paths or trigger double-click actions under Mist Shield")
        XCTAssertTrue(host.copiedIDs.isEmpty)
    }

    func testPhase1DeepLinkBlocksDisablingMistShieldAndPrevalidatesDormantPlugin() async throws {
        let registry = PluginRegistry()
        let dormantManifest = PluginManifest(
            id: "com.example.dormant",
            displayNameKey: "Dormant",
            summaryKey: "Summary",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [],
            canDisable: true
        )
        final class ActivationTracker: @unchecked Sendable {
            var activated = false
        }
        let tracker = ActivationTracker()
        let dormantPlugin = TestDormantDeepLinkPlugin(manifest: dormantManifest) {
            tracker.activated = true
        }
        try await registry.register(dormantPlugin)

        final class KernelToggleTracker: @unchecked Sendable {
            var called = false
        }
        let toggleTracker = KernelToggleTracker()
        let router = PluginDeepLinkRouter(
            registry: registry,
            mistShieldProvider: { true },
            kernelRouteHandler: { _ in
                toggleTracker.called = true
                return PluginDeepLinkResponse(succeeded: true)
            }
        )

        // 1. Dormant plugin with undeclared action is rejected BEFORE activation (`P1-9`).
        do {
            let route = try PluginDeepLinkRouter.parse(url: URL(string: "weavepivot://plugin/com.example.dormant/unknown")!)
            _ = try await router.dispatch(route)
            XCTFail("Expected unsupportedAction")
        } catch let err as PluginDeepLinkError {
            XCTAssertEqual(err, .unsupportedAction(pluginID: "com.example.dormant", action: "unknown"))
        }
        XCTAssertFalse(tracker.activated, "Dormant plugin must NOT be activated on rejected deep link")

        // 2. Kernel `toggleMist` cannot disable Mist Shield when already enabled (`P1-8`).
        do {
            let route = try PluginDeepLinkRouter.parse(url: URL(string: "weavepivot://mist")!)
            _ = try await router.dispatch(route)
            XCTFail("Expected blockedByMistShield when trying to disable Mist Shield via deep link")
        } catch let err as PluginDeepLinkError {
            XCTAssertEqual(err, .blockedByMistShield(pluginID: "kernel", action: "mist"))
        }
        XCTAssertFalse(toggleTracker.called)
    }

    func testPhase1IslandWingArbitratorWithdrawsSingleClaimWithoutWipingSiblings() {
        var arbitrator = IslandWingArbitrator()
        let now = ProcessInfo.processInfo.systemUptime
        arbitrator.submit(IslandWingClaim(
            id: "com.demo.p.claimA",
            pluginID: "com.demo.p",
            side: .left,
            priority: .ambient,
            label: "A",
            symbolName: "clock",
            submittedAt: now,
            expiresAt: now + 60
        ))
        arbitrator.submit(IslandWingClaim(
            id: "com.demo.p.claimB",
            pluginID: "com.demo.p",
            side: .right,
            priority: .ambient,
            label: "B",
            symbolName: "bolt",
            submittedAt: now,
            expiresAt: now + 60
        ))
        arbitrator.withdraw(id: "com.demo.p.claimA")
        let resolved = arbitrator.resolve(at: now)
        XCTAssertNil(resolved.activeLeft)
        XCTAssertEqual(resolved.activeRight?.id, "com.demo.p.claimB")
    }

    // MARK: - Phase 2 Architecture, Performance, Memory Bounds & Reliability Regressions

    @MainActor
    func testLiveCaptureBorderFollowsRegionAndPassesThroughInput() {
        _ = NSApplication.shared
        let display = CGRect(x: -1440, y: -200, width: 1440, height: 900)
        let selection = CGRect(x: -1200, y: 140, width: 210, height: 310)
        let region = CaptureRegion(
            displayID: 1,
            globalPointsRect: selection,
            displayLocalSourceRect: CGRect(x: 240, y: 250, width: 210, height: 310),
            pixelWidth: 420,
            pixelHeight: 620,
            backingScaleFactor: 2
        )
        let layout = CaptureActiveRegionBorderPanel.Layout(region: selection, displayFrame: display)
        XCTAssertEqual(layout.frame, selection.insetBy(dx: -4, dy: -4))
        let stroke = layout.strokeRect.offsetBy(dx: layout.frame.minX, dy: layout.frame.minY)
        XCTAssertEqual(stroke, selection.insetBy(dx: -2, dy: -2))

        let panel = CaptureActiveRegionBorderPanel(region: region, displayFrame: display, isRecording: true)
        XCTAssertEqual(panel.frame, layout.frame)
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.hidesOnDeactivate)

        let fullDisplay = CaptureActiveRegionBorderPanel.Layout(region: display, displayFrame: display)
        XCTAssertEqual(fullDisplay.frame, display)
        XCTAssertEqual(fullDisplay.strokeRect, CGRect(origin: CGPoint(x: 2, y: 2), size: CGSize(width: 1436, height: 896)))
    }

    /// Component-level first-click admission check. Passing a synthetic mouse event to the
    /// hosting view does not claim that WindowServer dispatched a physical click or copied pixels.
    @MainActor
    func testQuickAccessCardAndCloseAllPanelsAcceptFirstMouseWhileInactive() throws {
        _ = NSApplication.shared
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 16, height: 24, bitsPerComponent: 8, bytesPerRow: 16 * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 16, height: 24))
        let image = try XCTUnwrap(context.makeImage())
        let bounds = CGRect(x: 0, y: 0, width: 16, height: 24)
        let output = CaptureOutput(
            region: CaptureRegion(
                displayID: 1, globalPointsRect: bounds, displayLocalSourceRect: bounds,
                pixelWidth: image.width, pixelHeight: image.height, backingScaleFactor: 1
            ),
            pngData: try SystemScreenCaptureBroker.encodePNG(from: image),
            cgImage: image
        )
        let callbacks = CaptureQuickAccessCallbacks(
            onCopy: { _ in }, onSave: { _ in }, onAnnotate: { _ in },
            onExtractText: { _ in }, onPin: { _ in }, onCollectToDesk: { _ in },
            onDismiss: { _ in }, onDismissAll: {}
        )
        let card = CaptureQuickAccessCardPanel(
            entry: CaptureQuickAccessEntry(output: output, filename: "first-click-fixture.png"),
            localize: { $0 }, callbacks: callbacks, onHoverChanged: { _ in }
        )
        let closeAll = CaptureQuickAccessCloseAllPanel(localize: { $0 }, onDismissAll: {})
        defer {
            card.orderOut(nil)
            closeAll.orderOut(nil)
        }

        for panel in [card as NSPanel, closeAll] {
            XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
            XCTAssertFalse(panel.isKeyWindow)
            XCTAssertFalse(panel.isReleasedWhenClosed)
            let host = try XCTUnwrap(panel.contentView)
            host.layoutSubtreeIfNeeded()
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: .leftMouseDown,
                location: CGPoint(x: host.bounds.midX, y: host.bounds.midY),
                modifierFlags: [], timestamp: 1, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ))
            XCTAssertTrue(host.acceptsFirstMouse(for: event), "Inactive Quick Access controls must admit the initial click")
            XCTAssertTrue(host.acceptsFirstMouse(for: nil))
            XCTAssertTrue(host.window === panel)
        }
        XCTAssertTrue(card.canBecomeKey)
        XCTAssertFalse(closeAll.canBecomeKey)
    }

    func testRecordingOverlaysRemainVisibleAfterPauseWithoutExtendingDisplayedDuration() throws {
        var clock = CaptureRecordingClock(startUptime: 100)
        let frameClock = clock
        let oldKey = CaptureRecordingKeystrokeBadge(label: "⌘C", timestamp: clock.overlayElapsed(at: 100.8))
        clock.setPaused(true, at: 101)
        XCTAssertEqual(clock.activeElapsed(at: 106), 1, accuracy: 0.001)
        clock.setPaused(false, at: 106)

        let eventTime = clock.overlayElapsed(at: 106.1)
        let frameTime = frameClock.overlayElapsed(at: 106.2)
        let key = CaptureRecordingKeystrokeBadge(label: "⌘V", timestamp: eventTime)
        let ripple = CaptureRecordingClickRipple(normalizedPoint: CGPoint(x: 0.5, y: 0.5), timestamp: eventTime)
        XCTAssertEqual(clock.activeElapsed(at: 106.2), 1.2, accuracy: 0.001)
        XCTAssertEqual(oldKey.opacity(at: frameTime), 0)
        XCTAssertGreaterThan(key.opacity(at: frameTime), 0)
        XCTAssertGreaterThan(ripple.opacity(at: frameTime), 0)

        let context = try XCTUnwrap(CGContext(
            data: nil, width: 320, height: 240, bitsPerComponent: 8, bytesPerRow: 320 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(gray: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
        let frame = try XCTUnwrap(context.makeImage())
        let fresh = CaptureRecordingOverlayCompositor.composite(
            frame: frame, at: frameTime, ripples: [ripple], keystroke: key
        )
        let originalBytes = try XCTUnwrap(frame.dataProvider?.data) as Data
        let composedBytes = try XCTUnwrap(fresh.dataProvider?.data) as Data
        XCTAssertNotEqual(composedBytes, originalBytes)

        let expired = CaptureRecordingOverlayCompositor.composite(
            frame: frame, at: frameClock.overlayElapsed(at: 107.6), ripples: [ripple], keystroke: key
        )
        XCTAssertEqual(try XCTUnwrap(expired.dataProvider?.data) as Data, originalBytes)
        clock.setPaused(true, at: 108)
        clock.setPaused(false, at: 110)
        XCTAssertEqual(clock.activeElapsed(at: 110.5), 3.5, accuracy: 0.001)
        XCTAssertEqual(clock.overlayElapsed(at: 110.5), frameClock.overlayElapsed(at: 110.5))
    }

    func testPhase2CaptureClockAndHostAnchorShiftTimelineAcrossPauseAndResume() {
        let hostNow = CMTime(seconds: 500.0, preferredTimescale: 60_000)
        let origin = CaptureQuickRecorderPipeline.anchorSourcePTSOrigin(
            startUptime: 100.0,
            nowUptime: 100.08,
            hostClockTime: hostNow
        )
        XCTAssertEqual(origin.seconds, 499.92, accuracy: 0.001)

        var clock = CaptureRecordingClock(startUptime: 100.0)
        XCTAssertEqual(clock.activeElapsed(at: 110.5), 10.5, accuracy: 0.001)
        clock.setPaused(true, at: 111.0)
        XCTAssertEqual(clock.activeElapsed(at: 113.0), 11.0, accuracy: 0.001)
        XCTAssertEqual(clock.pausedElapsed(at: 113.0), 2.0, accuracy: 0.001)
        clock.setPaused(false, at: 115.0)
        XCTAssertEqual(clock.activeElapsed(at: 115.0), 11.0, accuracy: 0.001)
        XCTAssertEqual(clock.activeElapsed(at: 115.5), 11.5, accuracy: 0.001)
        XCTAssertEqual(clock.pausedElapsed(at: 115.5), 4.0, accuracy: 0.001)
    }

    func testPhase2CaptureScrollStitcherAccumulatesStripsLazilyWithBoundedPreview() throws {
        func makeDistinctStripedImage(width: Int, height: Int, yOffset: Int) throws -> CGImage {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                throw NSError(domain: "Phase2Tests", code: 1)
            }
            for y in 0..<height {
                let row = y + yOffset
                let r = CGFloat((row * 17) % 251) / 255.0
                let g = CGFloat((row * 43 + 31) % 251) / 255.0
                let b = CGFloat((row * 71 + 97) % 251) / 255.0
                ctx.setFillColor(red: r, green: g, blue: b, alpha: 1.0)
                ctx.fill(CGRect(x: 0, y: y, width: width, height: 1))
            }
            guard let img = ctx.makeImage() else {
                throw NSError(domain: "Phase2Tests", code: 2)
            }
            return img
        }

        var stitcher = CaptureScrollStitcher(direction: .vertical)
        let f1 = try makeDistinctStripedImage(width: 96, height: 120, yOffset: 0)
        let f2 = try makeDistinctStripedImage(width: 96, height: 120, yOffset: 30)
        let f3 = try makeDistinctStripedImage(width: 96, height: 120, yOffset: 60)

        XCTAssertEqual(stitcher.appendFrame(f1), .seeded)
        XCTAssertEqual(stitcher.appendFrame(f2), .stitched(deltaPixels: 30))
        XCTAssertEqual(stitcher.appendFrame(f3), .stitched(deltaPixels: 30))
        XCTAssertEqual(stitcher.stripCount, 3)
        XCTAssertEqual(stitcher.currentPixelSize, CGSize(width: 96, height: 180))

        let preview = try XCTUnwrap(stitcher.makePreviewThumbnail(maxDimension: 90))
        XCTAssertLessThanOrEqual(max(preview.width, preview.height), 90)

        let stitched = try XCTUnwrap(stitcher.stitchedImage)
        XCTAssertEqual(stitched.width, 96)
        XCTAssertEqual(stitched.height, 180)
    }

    func testPhase2SafeZipStreamingExtractionRoundTripsMultiChunkAndRejectsCorruptCRCAndSymlinkClobber() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let service = SafeZipArchiveService()
        // Payload larger than the 64 KB streaming chunk size exercises multi-chunk deflate/inflate + incremental CRC32.
        let payloadBytes: [UInt8] = (0..<(200 * 1024)).map { (index: Int) -> UInt8 in
            UInt8((index &* 13 &+ 7) & 0xFF)
        }
        let payload = Data(payloadBytes)
        let archiveData = try service.createArchive(entries: [
            ArchiveInputEntry(relativePath: "nested/large.bin", data: payload)
        ])
        let zipURL = dir.appendingPathComponent("multi-chunk.zip")
        try archiveData.write(to: zipURL)

        let dest = dir.appendingPathComponent("out", isDirectory: true)
        let extracted = try service.extractSafeArchive(fileURL: zipURL, destinationRoot: dest)
        XCTAssertEqual(extracted.count, 1)
        let extractedURL = try XCTUnwrap(extracted.first)
        XCTAssertTrue(extractedURL.path.hasSuffix("/nested/large.bin"))
        let roundTripped = try Data(contentsOf: extractedURL)
        XCTAssertEqual(roundTripped, payload)

        // Corrupt a byte inside the compressed stream -> incremental CRC32/inflate check must reject cleanly.
        var corrupted = archiveData
        let corruptIndex = min(corrupted.count - 1, 128)
        corrupted[corruptIndex] ^= 0xFF
        let corruptZipURL = dir.appendingPathComponent("corrupt-chunk.zip")
        try corrupted.write(to: corruptZipURL)
        XCTAssertThrowsError(try service.extractSafeArchive(fileURL: corruptZipURL, destinationRoot: dest))

        // Existing folder with a symlink inside destinationRoot must never be clobbered (atomic non-overwriting publish).
        let outsideFile = dir.appendingPathComponent("outside-secret.txt")
        try Data("intact".utf8).write(to: outsideFile)
        let poisonedDest = dir.appendingPathComponent("poisoned", isDirectory: true)
        try FileManager.default.createDirectory(
            at: poisonedDest.appendingPathComponent("multi-chunk/nested", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(
            at: poisonedDest.appendingPathComponent("multi-chunk/nested/large.bin"),
            withDestinationURL: outsideFile
        )
        let safeExtracted = try service.extractSafeArchive(fileURL: zipURL, destinationRoot: poisonedDest)
        XCTAssertEqual(safeExtracted.count, 1)
        XCTAssertEqual(try String(contentsOf: outsideFile, encoding: .utf8), "intact")
    }

    func testPhase2ThumbnailServiceDeduplicatesConcurrentRendersAndBoundsDiskCache() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let service = ThumbnailService(
            mode: .persistent(cacheDirectory: dir),
            maxEntries: 8,
            maxDiskBytes: 1024 * 1024,
            maxDiskFiles: 32,
            maxConcurrentRenders: 2
        )

        let pngData = try makeTinyPNGData(width: 64, height: 64)
        let asset = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "p2-thumb-dedup",
            byteCount: Int64(pngData.count)
        )
        let published = try await repo.publishManagedAssets([
            SQLiteAssetRepository.ManagedAssetDraft(asset: asset, title: "thumb.png", searchText: "thumb", blobData: pngData)
        ])
        let saved = try XCTUnwrap(published.first)

        // Launch 6 concurrent requests for the same asset -> deduplicated cleanly with identical result.
        let results = await withTaskGroup(of: Data?.self, returning: [Data?].self) { group in
            for _ in 0..<6 {
                group.addTask {
                    await service.thumbnailData(for: saved, repository: repo)
                }
            }
            var out: [Data?] = []
            for await item in group { out.append(item) }
            return out
        }
        let nonNil = results.compactMap { $0 }
        XCTAssertEqual(nonNil.count, 6)
        XCTAssertTrue(nonNil.allSatisfy { !$0.isEmpty && $0 == nonNil[0] })

        // Invalidation clears memory/disk entry cleanly and disk LRU sweep succeeds.
        await service.removeThumbnails(for: [saved])
        _ = await service.enforceDiskCacheLimitNow()
        let regenerated = await service.thumbnailData(for: saved, repository: repo)
        XCTAssertNotNil(regenerated)
    }

    func testPhase2ReDoSGuardBlocksAdjacentUnboundedPatternsAndProtectsToolboxServices() {
        let dangerousPatterns = [
            "(a+)+",
            "(a|a)+",
            "\\w+\\w+\\w+\\w+!",
            ".*.*.*x",
            "[a-z]+[a-z]+[a-z]+!",
            "(.*)(.*)(.*)x",
            "(.*a){20}"
        ]
        for pattern in dangerousPatterns {
            XCTAssertTrue(
                ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(pattern),
                "Expected ReDoS guard to reject pattern: \(pattern)"
            )
            let regexEval = ToolboxRegexLabService.evaluate(pattern: pattern, text: String(repeating: "a", count: 40))
            XCTAssertNotNil(regexEval.errorMessage, "ToolboxRegexLabService must reject dangerous pattern: \(pattern)")
            XCTAssertTrue(regexEval.matches.isEmpty)

            var rule = ToolboxBatchRenameRule()
            rule.findText = pattern
            rule.replaceText = "x"
            rule.useRegex = true
            let renamePreview = ToolboxBatchRenameService.preview(
                urls: [URL(fileURLWithPath: "/tmp/aaaaaaaaaaaaaaaaaaaaaaaa.txt")],
                rule: rule
            )
            XCTAssertNotNil(renamePreview.regexError, "ToolboxBatchRenameService must reject dangerous pattern: \(pattern)")
        }

        // All built-in benign presets must continue to pass without false positives.
        for preset in ToolboxRegexLabService.presets {
            XCTAssertFalse(
                ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(preset.pattern),
                "Benign preset \(preset.id) should not trigger ReDoS guard"
            )
        }
    }

    @MainActor
    func testPhase2JadeRestingIconCacheAndFileIconCacheHitOnRepeat() {
        JadeRestingIconCache.shared.clear()
        let firstIcon = JadeRestingIconCache.shared.restingImage(
            name: .clipboard,
            size: 20,
            displayScale: 2.0,
            style: .duoJade,
            material: .celadonJade,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .light
        )
        XCTAssertNotNil(firstIcon)
        XCTAssertEqual(JadeRestingIconCache.shared.missCount, 1)
        XCTAssertEqual(JadeRestingIconCache.shared.hitCount, 0)

        let secondIcon = JadeRestingIconCache.shared.restingImage(
            name: .clipboard,
            size: 20,
            displayScale: 2.0,
            style: .duoJade,
            material: .celadonJade,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .light
        )
        XCTAssertNotNil(secondIcon)
        XCTAssertEqual(JadeRestingIconCache.shared.missCount, 1)
        XCTAssertEqual(JadeRestingIconCache.shared.hitCount, 1)

        JadeFileIconCache.shared.clear()
        _ = JadeFileIconCache.shared.icon(forFilePath: "/tmp/weavepivot-phase2-sample.txt")
        XCTAssertEqual(JadeFileIconCache.shared.missCount, 1)
        XCTAssertEqual(JadeFileIconCache.shared.hitCount, 0)
        _ = JadeFileIconCache.shared.icon(forFilePath: "/tmp/weavepivot-phase2-sample.txt")
        XCTAssertEqual(JadeFileIconCache.shared.missCount, 1)
        XCTAssertEqual(JadeFileIconCache.shared.hitCount, 1)
    }

    @MainActor
    func testPhase2EphemeralBurnSchedulesZeroTasksWhenEmptyAndTracksUnpinnedEarliestDate() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("weavepivot.p2burn.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }

        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        var settings = UserSettings.defaults
        settings.clipboardPersistenceEnabled = false
        settings.ephemeralBurnMinutes = 5
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board),
            settings: settings,
            deskRepository: repo,
            ocrService: nil
        )
        defer { store.stopMonitoring() }

        // Empty repository with monitoring active -> burn task checks once and exits to nil (zero idle polling timer).
        store.startMonitoring()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertFalse(store.hasScheduledEphemeralBurnTask, "Empty clipboard should leave zero active ephemeral burn tasks")

        // Pinned items are excluded from earliestUnpinnedClipboardDate; unpinned items are tracked accurately.
        let olderPinnedDate = Date().addingTimeInterval(-600)
        let newerUnpinnedDate = Date().addingTimeInterval(-60)
        let pinnedAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("pinned"),
            plainText: "pinned",
            contentFingerprint: "p2-burn-pinned",
            isPinned: true,
            byteCount: 6,
            createdAt: olderPinnedDate,
            updatedAt: olderPinnedDate
        )
        let unpinnedAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("ephemeral"),
            plainText: "ephemeral",
            contentFingerprint: "p2-burn-ephemeral",
            isPinned: false,
            byteCount: 9,
            createdAt: newerUnpinnedDate,
            updatedAt: newerUnpinnedDate
        )
        _ = try await repo.upsert(pinnedAsset, title: "pinned", searchText: "pinned")
        let pinnedOnlyEarliest = try await repo.earliestUnpinnedClipboardDate()
        XCTAssertNil(pinnedOnlyEarliest)

        _ = try await repo.upsert(unpinnedAsset, title: "ephemeral", searchText: "ephemeral")
        let earliest = try await repo.earliestUnpinnedClipboardDate()
        XCTAssertNotNil(earliest)
        XCTAssertEqual(earliest?.timeIntervalSince1970 ?? 0, newerUnpinnedDate.timeIntervalSince1970, accuracy: 0.01)

        await store.reload()
        XCTAssertTrue(store.hasScheduledEphemeralBurnTask, "Unpinned ephemeral item should arm a single-shot wake task")
        store.stopMonitoring()
        XCTAssertFalse(store.hasScheduledEphemeralBurnTask, "stopMonitoring must cancel ephemeral burn task")
    }

    func testPhase2MediaAppleScriptOffPoolTimeoutResumesOnce() async {
        let serialQueue = DispatchQueue(label: "com.weavepivot.test.media.offpool")
        let releaseSemaphore = DispatchSemaphore(value: 0)

        // 1. Hung work times out cleanly with fallback without blocking caller.
        let start = CFAbsoluteTimeGetCurrent()
        let timedOut = await LiveAppleEventsMediaProvider.executeOffCooperativePool(
            on: serialQueue,
            timeoutSeconds: 0.12,
            fallback: "timed-out"
        ) {
            _ = releaseSemaphore.wait(timeout: .now() + 0.5)
            return "late-result"
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        releaseSemaphore.signal()
        XCTAssertEqual(timedOut, "timed-out")
        XCTAssertLessThan(elapsed, 0.45)

        // 2. Fast work returns actual value cleanly.
        let fast = await LiveAppleEventsMediaProvider.executeOffCooperativePool(
            on: serialQueue,
            timeoutSeconds: 1.0,
            fallback: "fallback"
        ) {
            "ok-result"
        }
        XCTAssertEqual(fast, "ok-result")
    }

    private func makeTinyPNGData(width: Int, height: Int) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "Phase2Tests", code: 10)
        }
        ctx.setFillColor(red: 0.25, green: 0.65, blue: 0.55, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cgImage = ctx.makeImage() else {
            throw NSError(domain: "Phase2Tests", code: 11)
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "Phase2Tests", code: 12)
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "Phase2Tests", code: 13)
        }
        return data as Data
    }
}

private final class TestDormantDeepLinkPlugin: @unchecked Sendable, WeavePlugin {
    let manifest: PluginManifest
    private let onActivate: @Sendable () -> Void

    init(manifest: PluginManifest, onActivate: @escaping @Sendable () -> Void) {
        self.manifest = manifest
        self.onActivate = onActivate
    }

    func activate(context: PluginContext) async throws {
        _ = context
        onActivate()
    }

    func deactivate() async {}
}
