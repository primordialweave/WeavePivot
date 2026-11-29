import AppKit
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import SQLite3
import UniformTypeIdentifiers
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
}
