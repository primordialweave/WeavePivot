import AppKit
import Foundation
import SQLite3
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveClipboardPlugin

@MainActor
final class AsyncSQLiteBootstrapTests: XCTestCase {
    private final class WorkerThreadTraceBox: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [(stage: SQLiteAssetRepository.OpenStage, isMainThread: Bool)] = []

        func record(stage: SQLiteAssetRepository.OpenStage, isMainThread: Bool) {
            lock.withLock {
                entries.append((stage, isMainThread))
            }
        }

        func snapshot() -> [(stage: SQLiteAssetRepository.OpenStage, isMainThread: Bool)] {
            lock.withLock { entries }
        }
    }

    private actor StageGateController {
        private var armedStages: Set<SQLiteAssetRepository.OpenStage>
        private var enteredStages: [SQLiteAssetRepository.OpenStage] = []
        private var cancelledCount = 0
        private var enteredWaiters: [(minCount: Int, continuation: CheckedContinuation<Void, Never>)] = []
        private var cancellationWaiters: [(minCount: Int, continuation: CheckedContinuation<Void, Never>)] = []
        private var blockedContinuations: [UUID: CheckedContinuation<Void, Error>] = [:]

        init(blocking stages: Set<SQLiteAssetRepository.OpenStage>) {
            self.armedStages = stages
        }

        func arm(_ stages: Set<SQLiteAssetRepository.OpenStage>) {
            armedStages.formUnion(stages)
        }

        func disarmAllAndRelease() {
            armedStages.removeAll()
            let pending = blockedContinuations
            blockedContinuations.removeAll()
            for (_, continuation) in pending {
                continuation.resume()
            }
        }

        func waitUntilEntered(count: Int = 1) async {
            if enteredStages.count >= count { return }
            await withCheckedContinuation { continuation in
                enteredWaiters.append((count, continuation))
            }
        }

        func waitUntilCancelled(count: Int = 1) async {
            if cancelledCount >= count { return }
            await withCheckedContinuation { continuation in
                cancellationWaiters.append((count, continuation))
            }
        }

        func currentCancelledCount() -> Int { cancelledCount }

        func awaitGateIfNeeded(stage: SQLiteAssetRepository.OpenStage) async throws {
            try Task.checkCancellation()
            guard armedStages.contains(stage) else { return }
            let token = UUID()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    if Task.isCancelled {
                        self.recordCancellation()
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    self.blockedContinuations[token] = continuation
                    self.enteredStages.append(stage)
                    let count = self.enteredStages.count
                    self.enteredWaiters.removeAll { waiter in
                        if count >= waiter.minCount {
                            waiter.continuation.resume()
                            return true
                        }
                        return false
                    }
                }
            } onCancel: {
                Task {
                    await self.cancelBlocked(token: token)
                }
            }
        }

        private func cancelBlocked(token: UUID) {
            if let continuation = blockedContinuations.removeValue(forKey: token) {
                recordCancellation()
                continuation.resume(throwing: CancellationError())
            }
        }

        private func recordCancellation() {
            cancelledCount += 1
            let count = cancelledCount
            cancellationWaiters.removeAll { waiter in
                if count >= waiter.minCount {
                    waiter.continuation.resume()
                    return true
                }
                return false
            }
        }
    }

    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("s2w2-async-fixture-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return dir
    }

    private func makeTinyPNGData(width: Int = 16, height: Int = 12) throws -> Data {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "AsyncSQLiteBootstrapTests", code: 1)
        }
        ctx.setFillColor(CGColor(srgbRed: 0.145, green: 0.565, blue: 0.431, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = ctx.makeImage() else {
            throw NSError(domain: "AsyncSQLiteBootstrapTests", code: 2)
        }
        return try SystemScreenCaptureBroker.encodePNG(from: image)
    }

    private func createSeededV4Database(
        at dbURL: URL,
        externalGoPath: String,
        externalTSPath: String
    ) throws -> (htmlID: String, goID: String, tsID: String, proseID: String) {
        try FileManager.default.createDirectory(
            at: dbURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &rawDB, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil), SQLITE_OK)
        defer {
            if let rawDB {
                XCTAssertEqual(sqlite3_close(rawDB), SQLITE_OK)
            }
        }
        guard let rawDB else {
            throw NSError(domain: "AsyncSQLiteBootstrapTests", code: 3)
        }

        let v4DDL = """
        CREATE TABLE assets (
            id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            scopes_mask INTEGER NOT NULL,
            storage_kind TEXT NOT NULL,
            inline_text TEXT,
            blob_id TEXT,
            blob_ext TEXT,
            bookmark_data BLOB,
            last_known_path TEXT,
            title TEXT NOT NULL,
            search_text TEXT NOT NULL,
            content_fingerprint TEXT NOT NULL UNIQUE,
            source_bundle_id TEXT,
            is_pinned INTEGER NOT NULL,
            source_availability TEXT NOT NULL,
            byte_count INTEGER NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            custom_alias TEXT,
            tags_json TEXT,
            capture_project_json TEXT,
            original_blob_id TEXT,
            original_blob_ext TEXT,
            bundled_file_paths_json TEXT,
            qr_payloads_json TEXT,
            smart_group_mask INTEGER NOT NULL DEFAULT 0,
            pinyin_search TEXT
        );
        CREATE VIRTUAL TABLE assets_fts USING fts5(asset_id UNINDEXED, title, search_text, tokenize = 'unicode61');
        CREATE INDEX IF NOT EXISTS idx_assets_scope_smart ON assets(scopes_mask, smart_group_mask, updated_at DESC);
        PRAGMA user_version = 4;
        """
        XCTAssertEqual(sqlite3_exec(rawDB, v4DDL, nil, nil, nil), SQLITE_OK)

        let nowTs = Date().timeIntervalSince1970
        let htmlID = UUID().uuidString
        let goID = UUID().uuidString
        let tsID = UUID().uuidString
        let proseID = UUID().uuidString
        let escapedGoPath = externalGoPath.replacingOccurrences(of: "'", with: "''")
        let escapedTSPath = externalTSPath.replacingOccurrences(of: "'", with: "''")
        let seedRows = """
        INSERT INTO assets (id, kind, scopes_mask, storage_kind, inline_text, last_known_path, title, search_text, content_fingerprint, is_pinned, source_availability, byte_count, created_at, updated_at, smart_group_mask) VALUES
        ('\(htmlID)', 'text', 1, 'inline', '<!doctype html><html><body><main>WeavePivot</main></body></html>', NULL, 'index.html', 'WeavePivot HTML', 's2-v4-html', 0, 'available', 64, \(nowTs), \(nowTs), 0),
        ('\(goID)', 'file', 1, 'external', NULL, '\(escapedGoPath)', 'main.go', '\(escapedGoPath)', 's2-v4-go', 0, 'available', 120, \(nowTs), \(nowTs), 0),
        ('\(tsID)', 'file', 1, 'external', NULL, '\(escapedTSPath)', 'app.ts', '\(escapedTSPath)', 's2-v4-ts', 0, 'available', 140, \(nowTs), \(nowTs), 0),
        ('\(proseID)', 'text', 1, 'inline', 'Ordinary desktop note without markup or code', NULL, 'note', 'Ordinary desktop note', 's2-v4-prose', 0, 'available', 44, \(nowTs), \(nowTs), 0);
        INSERT INTO assets_fts (asset_id, title, search_text) VALUES
        ('\(htmlID)', 'index.html', 'WeavePivot HTML'),
        ('\(goID)', 'main.go', '\(escapedGoPath)'),
        ('\(tsID)', 'app.ts', '\(escapedTSPath)'),
        ('\(proseID)', 'note', 'Ordinary desktop note');
        """
        XCTAssertEqual(sqlite3_exec(rawDB, seedRows, nil, nil, nil), SQLITE_OK)
        return (htmlID, goID, tsID, proseID)
    }

    // MARK: - 1. Off-MainActor Open & Cancellation Safety

    func testOpenAsyncRunsOpenAndMigrationOffMainThreadAndCleansUpOnCancel() async throws {
        XCTAssertTrue(Thread.isMainThread)
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
        let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
        _ = try createSeededV4Database(
            at: dbURL,
            externalGoPath: root.appendingPathComponent("main.go").path,
            externalTSPath: root.appendingPathComponent("app.ts").path
        )

        let trace = WorkerThreadTraceBox()
        let hooks = SQLiteAssetRepository.OpenHooks(
            onWorkerStage: { stage in
                trace.record(stage: stage, isMainThread: Thread.isMainThread)
            }
        )
        let blobStore = try await ManagedBlobStore.openAsync(mode: .persistent(rootURL: blobsURL))
        let repo = try await SQLiteAssetRepository.openAsync(
            mode: .persistent(databaseURL: dbURL),
            blobStore: blobStore,
            hooks: hooks
        )

        let stages = trace.snapshot()
        XCTAssertEqual(stages.map(\.stage), [.beforeOpen, .afterOpenBeforeSchema, .beforeMigrate, .afterMigrate])
        XCTAssertTrue(stages.allSatisfy { !$0.isMainThread }, "openAsync stages must run off @MainActor")
        let version = try await repo.schemaVersion()
        XCTAssertEqual(version, SQLiteAssetRepository.currentSchemaVersion)
        await repo.close()

        // Mid-open cancellation closes sqlite3 handle without leaking locks so immediate reopen succeeds.
        let gate = StageGateController(blocking: [.afterOpenBeforeSchema])
        let cancelHooks = SQLiteAssetRepository.OpenHooks(
            onStageGate: { stage in
                try await gate.awaitGateIfNeeded(stage: stage)
            }
        )
        let cancelledTask = Task {
            try await SQLiteAssetRepository.openAsync(
                mode: .persistent(databaseURL: dbURL),
                blobStore: blobStore,
                hooks: cancelHooks
            )
        }
        await gate.waitUntilEntered(count: 1)
        cancelledTask.cancel()
        await gate.waitUntilCancelled(count: 1)
        do {
            let unexpected = try await cancelledTask.value
            await unexpected.close()
            XCTFail("Expected CancellationError when openAsync is cancelled mid-open")
        } catch is CancellationError {
            // Expected cancellation path.
        }

        let reopened = try await SQLiteAssetRepository.openAsync(
            mode: .persistent(databaseURL: dbURL),
            blobStore: blobStore
        )
        let reopenedVersion = try await reopened.schemaVersion()
        XCTAssertEqual(reopenedVersion, SQLiteAssetRepository.currentSchemaVersion)
        await reopened.close()
    }

    // MARK: - 2. Rapid Storage-Mode Switching Race Protection

    func testRapidStorageModeSwitchingCancelsStaleOpenAndMatchesLastTarget() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
        let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        // Part A: Standalone ClipboardStore rapid mode switching with gated openAsync.
        let gate = StageGateController(blocking: [.beforeOpen])
        let hooks = SQLiteAssetRepository.OpenHooks(
            onStageGate: { stage in
                try await gate.awaitGateIfNeeded(stage: stage)
            }
        )
        let memRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let store = ClipboardStore(
            repository: memRepo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            deskRepository: nil,
            persistentDatabaseURL: dbURL,
            persistentBlobsURL: blobsURL
        )
        store.storageOpenHooks = hooks

        let staleOpen = Task { @MainActor in
            await store.setMemoryOnly(false)
        }
        await gate.waitUntilEntered(count: 1)
        await store.setMemoryOnly(true)
        await gate.waitUntilCancelled(count: 1)
        await gate.disarmAllAndRelease()

        let finalPersistent = Task { @MainActor in
            await store.setMemoryOnly(false)
        }
        await staleOpen.value
        await finalPersistent.value
        await store.waitUntilStorageReady()

        XCTAssertFalse(store.isMemoryOnly)
        XCTAssertEqual(store.repository.mode, .persistent(databaseURL: dbURL))
        let cancelledFirst = await gate.currentCancelledCount()
        XCTAssertEqual(cancelledFirst, 1)

        // Rapid reverse switch: .persistent -> .memoryOnly -> .persistent (gated) -> .memoryOnly
        await store.setMemoryOnly(true)
        XCTAssertTrue(store.isMemoryOnly)
        await gate.arm([.beforeOpen])
        let staleSecondOpen = Task { @MainActor in
            await store.setMemoryOnly(false)
        }
        await gate.waitUntilEntered(count: 2)
        await store.setMemoryOnly(true)
        await gate.waitUntilCancelled(count: 2)
        await staleSecondOpen.value
        await store.waitUntilStorageReady()

        XCTAssertTrue(store.isMemoryOnly)
        XCTAssertEqual(store.repository.mode, .memoryOnly)
        let cancelledSecond = await gate.currentCancelledCount()
        XCTAssertEqual(cancelledSecond, 2)
        await store.repository.close()

        // Part B: ApplicationController cold-start + rapid settings switching.
        let appDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: appDir) }
        let appDB = appDir.appendingPathComponent("Database/weavepivot.sqlite")
        let appBlobs = appDir.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let appGate = StageGateController(blocking: [.beforeOpen])
        let appHooks = SQLiteAssetRepository.OpenHooks(
            onStageGate: { stage in
                try await appGate.awaitGateIfNeeded(stage: stage)
            }
        )
        let appBoard = NSPasteboard.withUniqueName()
        defer { appBoard.releaseGlobally() }

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                persistentURLs: (appDB, appBlobs),
                enablePersistentBootstrapInAutomatedMode: true,
                initialClipboardPersistenceOverride: true,
                openHooks: appHooks,
                pasteboard: appBoard
            )
        )
        controller.launch()
        defer { controller.cleanUp() }

        await appGate.waitUntilEntered(count: 1)

        var memSettings = controller.currentUserSettings
        memSettings.clipboardPersistenceEnabled = false
        var persistSettings = controller.currentUserSettings
        persistSettings.clipboardPersistenceEnabled = true

        controller.updateClipboardSettings(memSettings)
        controller.updateClipboardSettings(persistSettings)
        controller.updateClipboardSettings(memSettings)

        await appGate.disarmAllAndRelease()
        await controller.waitUntilStorageReady()

        XCTAssertTrue(controller.clipboardStore.isMemoryOnly)
        XCTAssertEqual(controller.clipboardStore.repository.mode, .memoryOnly)
        XCTAssertEqual(controller.deskStore.repository.mode, .persistent(databaseURL: appDB))

        controller.updateClipboardSettings(persistSettings)
        controller.updateClipboardSettings(memSettings)
        controller.updateClipboardSettings(persistSettings)
        await controller.waitUntilStorageReady()

        XCTAssertFalse(controller.clipboardStore.isMemoryOnly)
        XCTAssertEqual(controller.clipboardStore.repository.mode, .persistent(databaseURL: appDB))
    }

    // MARK: - 3. Async v4 -> v7 Migration & External User File Protection

    func testRejectsFutureSchemaBeforeCreatingTablesOrChangingJournalMode() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("future.sqlite")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, "PRAGMA user_version = 999; CREATE TABLE future(id INTEGER);", nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        let original = try Data(contentsOf: url)
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        XCTAssertThrowsError(try SQLiteAssetRepository(mode: .persistent(databaseURL: url), blobStore: blobs))
        do {
            let repo = try await SQLiteAssetRepository.openAsync(mode: .persistent(databaseURL: url), blobStore: blobs)
            await repo.close()
            XCTFail("Future database accepted")
        } catch SQLiteRepositoryError.openFailed(let code, _) {
            XCTAssertEqual(code, SQLITE_SCHEMA)
        }
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testOpenAsyncMigratesV4ToV7AndProtectsExternalFiles() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let goFile = root.appendingPathComponent("main.go")
        let tsFile = root.appendingPathComponent("app.ts")
        let goBytes = Data("package main\nfunc main() { println(\"weavepivot\") }\n".utf8)
        let tsBytes = Data("export const pivot: string = 'celadon';\n".utf8)
        try goBytes.write(to: goFile)
        try tsBytes.write(to: tsFile)

        let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
        let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let seeded = try createSeededV4Database(
            at: dbURL,
            externalGoPath: goFile.path,
            externalTSPath: tsFile.path
        )

        let blobStore = try await ManagedBlobStore.openAsync(mode: .persistent(rootURL: blobsURL))
        let repo = try await SQLiteAssetRepository.openAsync(
            mode: .persistent(databaseURL: dbURL),
            blobStore: blobStore
        )

        let version = try await repo.schemaVersion()
        XCTAssertEqual(version, SQLiteAssetRepository.currentSchemaVersion)

        let counts = try await repo.smartGroupCounts(scope: .clipboardHistory)
        XCTAssertEqual(counts.code, 3)

        let codeHits = try await repo.query(AssetQuery(scope: .clipboardHistory, smartGroupBit: AssetSmartGroupMask.code))
        XCTAssertEqual(Set(codeHits.map { $0.id.uuidString }), [seeded.htmlID, seeded.goID, seeded.tsID])

        let allAssets = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(Set(allAssets.map { $0.id.uuidString }), [seeded.htmlID, seeded.goID, seeded.tsID, seeded.proseID])

        let ftsHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "WeavePivot"))
        XCTAssertEqual(ftsHits.map { $0.id.uuidString }, [seeded.htmlID])

        let boardID = UUID()
        let updatedGo = try await repo.updateBoardMembership(
            id: try XCTUnwrap(UUID(uuidString: seeded.goID)),
            boardIDs: [boardID]
        )
        XCTAssertEqual(updatedGo?.boardIDs, [boardID])

        XCTAssertEqual(try Data(contentsOf: goFile), goBytes)
        XCTAssertEqual(try Data(contentsOf: tsFile), tsBytes)
        await repo.close()
    }

    // MARK: - 4. Lossless Early-Event Merge During Cold-Start Bootstrap + Deterministic Wait

    func testColdStartEarlyEventsMergeLosslesslyAndWaitUntilStorageReadyIsDeterministic() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
        let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)

        let histClipText = "historical-clip-entry"
        let histClipFP = ParsedPasteboardPayload.computeFingerprint(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: Data(histClipText.utf8)
        )
        let seedBlobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
        let seedRepo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: seedBlobStore)
        let histClipAsset = try await seedRepo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText(histClipText),
            contentFingerprint: histClipFP
        ))
        let histDeskAsset = try await seedRepo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("historical-desk-entry"),
            contentFingerprint: "s2-hist-desk-fp"
        ))
        await seedRepo.close()

        let externalUserFile = root.appendingPathComponent("early-desk-doc.txt")
        let externalBytes = Data("important user document untouched".utf8)
        try externalBytes.write(to: externalUserFile)

        let gate = StageGateController(blocking: [.beforeOpen])
        let hooks = SQLiteAssetRepository.OpenHooks(
            onStageGate: { stage in
                try await gate.awaitGateIfNeeded(stage: stage)
            }
        )
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                persistentURLs: (dbURL, blobsURL),
                enablePersistentBootstrapInAutomatedMode: true,
                initialClipboardPersistenceOverride: true,
                openHooks: hooks,
                pasteboard: board
            )
        )
        controller.launch()
        defer { controller.cleanUp() }

        // Cold start must return immediately without blocking @MainActor on disk SQLite.
        XCTAssertEqual(controller.clipboardStore.repository.mode, .memoryOnly)
        XCTAssertEqual(controller.deskStore.repository.mode, .memoryOnly)
        await gate.waitUntilEntered(count: 1)

        // Write early clipboard text, PNG managed blob, duplicate fingerprint, and Desk external file during open window.
        let earlyTextPayload = ParsedPasteboardPayload(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: Data("early-cold-start-copy".utf8),
            searchableText: "early-cold-start-copy",
            fileExtension: "txt"
        )
        let earlyTextSaved = await controller.clipboardStore.ingest(payload: earlyTextPayload, sourceBundleID: "com.example.early")
        XCTAssertNotNil(earlyTextSaved)

        let earlyPNGBytes = try makeTinyPNGData(width: 24, height: 18)
        let earlyPNGPayload = ParsedPasteboardPayload(
            kind: .image,
            contentType: "public.png",
            data: earlyPNGBytes,
            searchableText: "early-png",
            fileExtension: "png"
        )
        let earlyPNGSaved = await controller.clipboardStore.ingest(payload: earlyPNGPayload, sourceBundleID: "com.example.early")
        XCTAssertNotNil(earlyPNGSaved)

        let dupPayload = ParsedPasteboardPayload(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: Data(histClipText.utf8),
            searchableText: histClipText,
            fileExtension: "txt"
        )
        let dupSaved = await controller.clipboardStore.ingest(payload: dupPayload, sourceBundleID: nil)
        XCTAssertNotNil(dupSaved)

        let earlyDeskSaved = await controller.deskStore.ingestDroppedURLs([externalUserFile])
        XCTAssertEqual(earlyDeskSaved.count, 1)

        // Release gate and wait deterministically without sleep.
        await gate.disarmAllAndRelease()
        await controller.waitUntilStorageReady()

        XCTAssertFalse(controller.isStorageDegraded)
        XCTAssertEqual(controller.clipboardStore.repository.mode, .persistent(databaseURL: dbURL))
        XCTAssertEqual(controller.deskStore.repository.mode, .persistent(databaseURL: dbURL))

        let finalClipItems = try await controller.clipboardStore.repository.query(AssetQuery(scope: .clipboardHistory))
        let matchingHist = finalClipItems.filter { $0.contentFingerprint == histClipFP }
        XCTAssertEqual(matchingHist.count, 1)
        XCTAssertEqual(matchingHist.first?.id, histClipAsset.id)
        XCTAssertTrue(controller.clipboardStore.items.contains { $0.readableText == "early-cold-start-copy" })

        let mergedPNG = try XCTUnwrap(finalClipItems.first { $0.contentFingerprint == earlyPNGPayload.fingerprint })
        if case .managedBlob(let blobID, let ext) = mergedPNG.payloadLocation {
            let loadedPNG = try await controller.clipboardStore.repository.readManagedBlob(id: blobID, fileExtension: ext)
            XCTAssertEqual(loadedPNG, earlyPNGBytes)
        } else {
            XCTFail("Expected early PNG to migrate with an owned managed blob")
        }

        XCTAssertTrue(controller.deskStore.items.contains { $0.id == histDeskAsset.id })
        XCTAssertTrue(controller.deskStore.items.contains {
            if case .externalReference(_, let path) = $0.payloadLocation {
                return path == externalUserFile.path
            }
            return false
        })
        XCTAssertEqual(try Data(contentsOf: externalUserFile), externalBytes)

        // Verify memory-only cold-start keeps early clipboard items off disk while persisting Desk items.
        let memClipDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: memClipDir) }
        let memDB = memClipDir.appendingPathComponent("Database/weavepivot.sqlite")
        let memBlobs = memClipDir.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let memGate = StageGateController(blocking: [.beforeOpen])
        let memHooks = SQLiteAssetRepository.OpenHooks(
            onStageGate: { stage in
                try await memGate.awaitGateIfNeeded(stage: stage)
            }
        )
        let memBoard = NSPasteboard.withUniqueName()
        defer { memBoard.releaseGlobally() }

        let memController = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                persistentURLs: (memDB, memBlobs),
                enablePersistentBootstrapInAutomatedMode: true,
                initialClipboardPersistenceOverride: false,
                openHooks: memHooks,
                pasteboard: memBoard
            )
        )
        memController.launch()
        defer { memController.cleanUp() }

        await memGate.waitUntilEntered(count: 1)
        let secretSession = await memController.clipboardStore.createSnippet(text: "ephemeral-cold-start-secret", pinned: false)
        XCTAssertNotNil(secretSession)
        let deskEarlyInMem = await memController.deskStore.ingestDroppedURLs([externalUserFile])
        XCTAssertEqual(deskEarlyInMem.count, 1)

        await memGate.disarmAllAndRelease()
        await memController.waitUntilStorageReady()

        XCTAssertTrue(memController.clipboardStore.isMemoryOnly)
        XCTAssertEqual(memController.clipboardStore.repository.mode, .memoryOnly)
        XCTAssertEqual(memController.deskStore.repository.mode, .persistent(databaseURL: memDB))
        let diskClipboardRows = try await memController.deskStore.repository.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertTrue(diskClipboardRows.isEmpty, "Memory-only early clipboard entries must never be written to persistent SQLite")
        XCTAssertEqual(memController.deskStore.items.count, 1)
    }

    // MARK: - 5. Failure Degradation to Memory-Only Mode

    func testInvalidPersistentPathDegradesCleanlyToMemoryOnlyWithoutCrashing() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        // Place a regular file where parent directories would need to be created so directory creation fails reliably.
        let blockerFile = root.appendingPathComponent("blocker-file")
        try Data("not-a-directory".utf8).write(to: blockerFile)

        let invalidDB = blockerFile.appendingPathComponent("Database/weavepivot.sqlite")
        let invalidBlobs = blockerFile.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                persistentURLs: (invalidDB, invalidBlobs),
                enablePersistentBootstrapInAutomatedMode: true,
                initialClipboardPersistenceOverride: true,
                pasteboard: board
            )
        )
        controller.launch()
        defer { controller.cleanUp() }

        await controller.waitUntilStorageReady()

        XCTAssertTrue(controller.isStorageDegraded)
        let reason = try XCTUnwrap(controller.storageDegradedReason)
        XCTAssertFalse(reason.isEmpty)
        let rawHomePrefix = "/" + "Users" + "/"
        XCTAssertFalse(reason.contains(rawHomePrefix))
        XCTAssertTrue(controller.clipboardStore.isMemoryOnly)
        XCTAssertEqual(controller.clipboardStore.repository.mode, .memoryOnly)
        XCTAssertEqual(controller.deskStore.repository.mode, .memoryOnly)

        let saved = await controller.clipboardStore.createSnippet(text: "degraded-still-works", pinned: false)
        XCTAssertNotNil(saved)
        XCTAssertTrue(controller.clipboardStore.items.contains { $0.id == saved?.id })
    }

    // MARK: - 6. Stage 2 Rework Concurrency & Durability Regression Suite (S2-P1-1..3, D2-P2-1..5)

    private actor AsyncGate {
        private var released = false
        private var entered = 0
        private var entryWaiters: [(minCount: Int, continuation: CheckedContinuation<Void, Never>)] = []
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func enterAndWait() async {
            entered += 1
            let count = entered
            entryWaiters.removeAll { waiter in
                if count >= waiter.minCount {
                    waiter.continuation.resume()
                    return true
                }
                return false
            }
            guard !released else { return }
            await withCheckedContinuation { continuation in
                waiters.append(continuation)
            }
        }

        func waitUntilEntered(count: Int = 1) async {
            if entered >= count { return }
            await withCheckedContinuation { continuation in
                entryWaiters.append((count, continuation))
            }
        }

        func releaseAll() {
            released = true
            let pending = waiters
            waiters.removeAll()
            for continuation in pending {
                continuation.resume()
            }
        }
    }

    private actor MutableBox<T: Sendable> {
        var value: T
        init(_ initial: T) { self.value = initial }
        func set(_ next: T) { value = next }
        func get() -> T { value }
    }

    private final class AtomicCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func increment() { lock.withLock { value += 1 } }
        func read() -> Int { lock.withLock { value } }
    }

    private func closeControllerRepositories(_ controller: ApplicationController) async {
        await controller.cleanUpAsync()
        let clipRepo = controller.clipboardStore.repository
        let deskRepo = controller.deskStore.repository
        await deskRepo.close()
        if clipRepo !== deskRepo {
            await clipRepo.close()
        }
    }

    private final class OnceFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false
        func tryAcquire() -> Bool {
            lock.withLock {
                guard !fired else { return false }
                fired = true
                return true
            }
        }
    }

    private func waitForClipboardRepositorySwap(
        on store: ClipboardStore,
        trigger: () -> Void
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = OnceFlag()
            withObservationTracking {
                _ = store.repository
            } onChange: {
                Task { @MainActor in
                    guard once.tryAcquire() else { return }
                    continuation.resume()
                }
            }
            trigger()
        }
    }

    /// `[S2-P1-1]` Subpath 1: Queued passive harvests survive cold-start bootstrap hot-swap
    /// even when an early copy is mid-write during swap and subsequent payloads in the same
    /// batch (plus captures arriving during merge) run after `self.repository` has switched.
    func testQueuedPassiveHarvestSurvivesBootstrapHotSwap() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
        let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let bootstrapGate = StageGateController(blocking: [.beforeOpen])
        let hooks = SQLiteAssetRepository.OpenHooks(
            onStageGate: { stage in
                try await bootstrapGate.awaitGateIfNeeded(stage: stage)
            }
        )
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                persistentURLs: (dbURL, blobsURL),
                enablePersistentBootstrapInAutomatedMode: true,
                initialClipboardPersistenceOverride: true,
                openHooks: hooks,
                pasteboard: board
            )
        )
        controller.launch()
        defer { controller.cleanUp() }

        await bootstrapGate.waitUntilEntered(count: 1)
        XCTAssertEqual(controller.clipboardStore.repository.mode, .memoryOnly)

        let oldRepo = controller.clipboardStore.repository
        let writeGate = AsyncGate()
        await oldRepo.setWriteGateForTesting {
            await writeGate.enterAndWait()
        }

        controller.clipboardStore.startMonitoring()

        let firstText = "queued-passive-before-swap-\(UUID().uuidString)"
        let secondText = "queued-passive-after-swap-\(UUID().uuidString)"
        let firstItem = NSPasteboardItem()
        firstItem.setString(firstText, forType: .string)
        let secondItem = NSPasteboardItem()
        secondItem.setString(secondText, forType: .string)
        board.clearContents()
        XCTAssertTrue(board.writeObjects([firstItem, secondItem]))

        let outcomes = controller.clipboardStore.broker.pollOnce()
        XCTAssertEqual(outcomes.count, 2)
        await writeGate.waitUntilEntered(count: 1)

        // Advance bootstrap across `attachPersistentDeskRepository` while `oldRepo` still holds item 1 in-flight.
        await waitForClipboardRepositorySwap(on: controller.clipboardStore) {
            Task { await bootstrapGate.disarmAllAndRelease() }
        }
        XCTAssertTrue(controller.clipboardStore.repository !== oldRepo)
        XCTAssertEqual(controller.clipboardStore.repository.mode, .persistent(databaseURL: dbURL))

        // Capture an additional passive copy mid-merge while `oldRepo` is draining.
        let thirdText = "queued-passive-during-merge-\(UUID().uuidString)"
        board.clearContents()
        board.setString(thirdText, forType: .string)
        _ = controller.clipboardStore.broker.pollOnce()

        // Release old repo write gate so item 1 finishes on oldRepo, item 2 continues onto newRepo, and drain unblocks.
        await writeGate.releaseAll()
        await controller.waitUntilStorageReady()

        let finalItems = try await controller.clipboardStore.repository.query(AssetQuery(scope: .clipboardHistory))
        let texts = Set(finalItems.compactMap(\.readableText))
        XCTAssertTrue(texts.contains(firstText), "First passive item blocked at hot-swap must migrate to persistent store")
        XCTAssertTrue(texts.contains(secondText), "Queued second item in same passive batch must redirect to persistent store")
        XCTAssertTrue(texts.contains(thirdText), "Passive copy arriving during bootstrap merge must persist")
        await closeControllerRepositories(controller)
    }

    /// `[S2-P1-1]` Subpath 2: Actor-internal `inFlightWriteCount` / `drainInFlightWrites()` ensures `close()`
    /// awaits all in-flight repository writes directly on the actor as well as end-to-end during bootstrap.
    func testActorInFlightWriteDrainPreventsClosedErrorDuringBootstrap() async throws {
        // Part A: Direct actor `close()` drains in-flight mutation before closing SQLite connection.
        let directRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let seeded = try await directRepo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("direct-drain-note"),
            contentFingerprint: "s2p1-sub2-direct-\(UUID().uuidString)"
        ))

        let directGate = AsyncGate()
        await directRepo.setWriteGateForTesting {
            await directGate.enterAndWait()
        }

        let directMutationTask = Task {
            try await directRepo.updateMetadata(id: seeded.id, customAlias: "drained-alias", tags: ["drain"])
        }
        await directGate.waitUntilEntered(count: 1)

        let closeTask = Task {
            await directRepo.close()
        }
        await Task.yield()
        await directGate.releaseAll()

        let mutated = try await directMutationTask.value
        XCTAssertEqual(mutated?.customAlias, "drained-alias")
        await closeTask.value

        do {
            _ = try await directRepo.query(AssetQuery())
            XCTFail("Expected repository to report .closed after drained close()")
        } catch let error as SQLiteRepositoryError {
            XCTAssertEqual(error, .closed)
        }

        // Part B: End-to-end bootstrap drains external actor mutation before exporting and closing oldDeskRepo.
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
        let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let openGate = StageGateController(blocking: [.beforeOpen])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                persistentURLs: (dbURL, blobsURL),
                enablePersistentBootstrapInAutomatedMode: true,
                initialClipboardPersistenceOverride: true,
                openHooks: SQLiteAssetRepository.OpenHooks(onStageGate: { stage in
                    try await openGate.awaitGateIfNeeded(stage: stage)
                }),
                pasteboard: board
            )
        )
        controller.launch()
        defer { controller.cleanUp() }

        await openGate.waitUntilEntered(count: 1)
        let oldDeskRepo = controller.clipboardStore.deskRepository
        let earlyDesk = try await oldDeskRepo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("early-desk-drain"),
            contentFingerprint: "s2p1-sub2-e2e-\(UUID().uuidString)"
        ))

        let e2eWriteGate = AsyncGate()
        await oldDeskRepo.setWriteGateForTesting {
            await e2eWriteGate.enterAndWait()
        }
        let inFlightMetaTask = Task {
            try await oldDeskRepo.updateMetadata(id: earlyDesk.id, customAlias: "bootstrap-in-flight", tags: ["ok"])
        }
        await e2eWriteGate.waitUntilEntered(count: 1)

        await waitForClipboardRepositorySwap(on: controller.clipboardStore) {
            Task { await openGate.disarmAllAndRelease() }
        }
        await e2eWriteGate.releaseAll()

        let updatedBeforeClose = try await inFlightMetaTask.value
        XCTAssertEqual(updatedBeforeClose?.customAlias, "bootstrap-in-flight")
        await controller.waitUntilStorageReady()

        do {
            _ = try await oldDeskRepo.query(AssetQuery())
            XCTFail("oldDeskRepo must close after draining and merging")
        } catch let error as SQLiteRepositoryError {
            XCTAssertEqual(error, .closed)
        }

        let persisted = try await controller.deskStore.repository.asset(id: earlyDesk.id)
        XCTAssertEqual(persisted?.customAlias, "bootstrap-in-flight")
        XCTAssertEqual(persisted?.tags, ["ok"])
        await closeControllerRepositories(controller)
    }

    /// `[S2-P1-1]` Subpath 3: Merge failure in first pass retries in second pass; incremental edits
    /// (pin, alias/tags, text edit changing fingerprint) between passes sync without PK conflict;
    /// double merge failure preserves `oldDeskRepo` in `unmergedBootstrapRepositories` until cleanup.
    func testBootstrapMergeFailureRetriesSecondPassTracksIncrementalUpdatesAndPreservesRepoOnDoubleFailure() async throws {
        // Part A: First pass fails transiently, second pass merges cleanly.
        do {
            let root = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
            let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
            let gate = StageGateController(blocking: [.beforeOpen])
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }

            let hooks = SQLiteAssetRepository.OpenHooks(
                onStageGate: { stage in try await gate.awaitGateIfNeeded(stage: stage) },
                onMergeMigrationAttempt: { attempt in
                    if attempt == 1 {
                        throw NSError(domain: "AsyncSQLiteBootstrapTests", code: 1001)
                    }
                }
            )
            let controller = ApplicationController(
                automated: true,
                storageConfiguration: ApplicationStorageConfiguration(
                    persistentURLs: (dbURL, blobsURL),
                    enablePersistentBootstrapInAutomatedMode: true,
                    initialClipboardPersistenceOverride: true,
                    openHooks: hooks,
                    pasteboard: board
                )
            )
            controller.launch()
            defer { controller.cleanUp() }

            await gate.waitUntilEntered(count: 1)
            let oldDeskRepo = controller.clipboardStore.deskRepository
            let early = await controller.clipboardStore.createSnippet(text: "retry-on-second-pass", pinned: false)
            let earlyID = try XCTUnwrap(early?.id)

            await gate.disarmAllAndRelease()
            await controller.waitUntilStorageReady()

            XCTAssertTrue(controller.unmergedBootstrapRepositories.isEmpty)
            let migrated = try await controller.clipboardStore.repository.asset(id: earlyID)
            XCTAssertEqual(migrated?.readableText, "retry-on-second-pass")
            do {
                _ = try await oldDeskRepo.query(AssetQuery())
                XCTFail("oldDeskRepo should close after secondPass succeeds")
            } catch let error as SQLiteRepositoryError {
                XCTAssertEqual(error, .closed)
            }
            await controller.cleanUpAsync()
        }

        // Part B: Incremental pin + metadata + text edit (changing fingerprint) after firstPass export syncs in secondPass without PK clash.
        do {
            let root = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
            let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
            let gate = StageGateController(blocking: [.beforeOpen])
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let repoBox = MutableBox<SQLiteAssetRepository?>(nil)
            let targetIDBox = MutableBox<UUID?>(nil)

            let hooks = SQLiteAssetRepository.OpenHooks(
                onStageGate: { stage in try await gate.awaitGateIfNeeded(stage: stage) },
                onMergeMigrationAttempt: { attempt in
                    guard attempt == 1,
                          let oldRepo = await repoBox.get(),
                          let id = await targetIDBox.get() else { return }
                    _ = try await oldRepo.setPinned(id: id, pinned: true)
                    _ = try await oldRepo.updateMetadata(id: id, customAlias: "between-pass-alias", tags: ["updated", "v2"])
                    _ = try await oldRepo.updateTextContent(
                        id: id,
                        newText: "edited-between-passes",
                        newFingerprint: "fp-after-edit-\(UUID().uuidString)"
                    )
                }
            )
            let controller = ApplicationController(
                automated: true,
                storageConfiguration: ApplicationStorageConfiguration(
                    persistentURLs: (dbURL, blobsURL),
                    enablePersistentBootstrapInAutomatedMode: true,
                    initialClipboardPersistenceOverride: true,
                    openHooks: hooks,
                    pasteboard: board
                )
            )
            controller.launch()
            defer { controller.cleanUp() }

            await gate.waitUntilEntered(count: 1)
            let oldDeskRepo = controller.clipboardStore.deskRepository
            let early = await controller.clipboardStore.createSnippet(text: "before-between-passes", pinned: false)
            let earlyID = try XCTUnwrap(early?.id)
            await repoBox.set(oldDeskRepo)
            await targetIDBox.set(earlyID)

            await gate.disarmAllAndRelease()
            await controller.waitUntilStorageReady()

            let migrated = try await controller.clipboardStore.repository.asset(id: earlyID)
            XCTAssertEqual(migrated?.isPinned, true)
            XCTAssertEqual(migrated?.customAlias, "between-pass-alias")
            XCTAssertEqual(migrated?.tags, ["updated", "v2"])
            XCTAssertEqual(migrated?.readableText, "edited-between-passes")
            XCTAssertTrue(controller.unmergedBootstrapRepositories.isEmpty)
            await closeControllerRepositories(controller)
        }

        // Part C: Double failure retains `oldDeskRepo` unclosed until explicit controller cleanup.
        do {
            let root = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
            let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
            let gate = StageGateController(blocking: [.beforeOpen])
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }

            let hooks = SQLiteAssetRepository.OpenHooks(
                onStageGate: { stage in try await gate.awaitGateIfNeeded(stage: stage) },
                onMergeMigrationAttempt: { _ in
                    throw NSError(domain: "AsyncSQLiteBootstrapTests", code: 1002)
                }
            )
            let controller = ApplicationController(
                automated: true,
                storageConfiguration: ApplicationStorageConfiguration(
                    persistentURLs: (dbURL, blobsURL),
                    enablePersistentBootstrapInAutomatedMode: true,
                    initialClipboardPersistenceOverride: true,
                    openHooks: hooks,
                    pasteboard: board
                )
            )
            controller.launch()
            defer { controller.cleanUp() }

            await gate.waitUntilEntered(count: 1)
            let oldDeskRepo = controller.clipboardStore.deskRepository
            let earlyDesk = try await oldDeskRepo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText("survives-double-merge-failure"),
                contentFingerprint: "s2p1-sub3-double-\(UUID().uuidString)"
            ))

            await gate.disarmAllAndRelease()
            await controller.waitUntilStorageReady()

            XCTAssertTrue(controller.unmergedBootstrapRepositories.contains { $0 === oldDeskRepo })
            let stillReadable = try await oldDeskRepo.asset(id: earlyDesk.id)
            XCTAssertEqual(stillReadable?.id, earlyDesk.id)

            await controller.cleanUpAsync()
            do {
                _ = try await oldDeskRepo.query(AssetQuery())
                XCTFail("cleanUpAsync must close retained unmerged bootstrap repositories")
            } catch let error as SQLiteRepositoryError {
                XCTAssertEqual(error, .closed)
            }
        }
    }

    /// `[S2-P1-1]` Subpath 4: Early `clearClipboardHistory()` during cold-start wipes prior disk
    /// clipboard history on attach (without resurrecting deleted entries) while retaining post-clear copies and Desk items.
    func testEarlyClearClipboardHistoryPreventsDiskResurrectionWhileKeepingPostClearCopy() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
        let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)

        let seedBlobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
        let seedRepo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: seedBlobStore)
        _ = try await seedRepo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("stale-disk-clipboard-entry"),
            contentFingerprint: "s2p1-sub4-stale-clip-\(UUID().uuidString)"
        ))
        let keptDesk = try await seedRepo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("preserved-disk-desk-entry"),
            contentFingerprint: "s2p1-sub4-desk-\(UUID().uuidString)"
        ))
        await seedRepo.close()

        let gate = StageGateController(blocking: [.beforeOpen])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                persistentURLs: (dbURL, blobsURL),
                enablePersistentBootstrapInAutomatedMode: true,
                initialClipboardPersistenceOverride: true,
                openHooks: SQLiteAssetRepository.OpenHooks(onStageGate: { stage in
                    try await gate.awaitGateIfNeeded(stage: stage)
                }),
                pasteboard: board
            )
        )
        controller.launch()
        defer { controller.cleanUp() }

        await gate.waitUntilEntered(count: 1)

        _ = await controller.clipboardStore.createSnippet(text: "early-wiped-before-clear", pinned: false)
        await controller.clipboardStore.clearClipboardHistory()
        let postClear = await controller.clipboardStore.createSnippet(text: "valid-post-clear-copy", pinned: false)
        XCTAssertNotNil(postClear)

        await gate.disarmAllAndRelease()
        await controller.waitUntilStorageReady()

        let clipItems = try await controller.clipboardStore.repository.query(AssetQuery(scope: .clipboardHistory))
        let clipTexts = Set(clipItems.compactMap(\.readableText))
        XCTAssertEqual(clipTexts, ["valid-post-clear-copy"])

        let deskItems = try await controller.deskStore.repository.query(AssetQuery(scope: .deskResident))
        XCTAssertTrue(deskItems.contains { $0.id == keptDesk.id })
        await closeControllerRepositories(controller)
    }

    /// `[S2-P1-2]` Mid-bootstrap `persistent -> memoryOnly` switch detaches clipboard into a fresh
    /// `.memoryOnly` store, closes `oldDeskRepo`, clears volatile state and drag staging, and keeps disk free of clipboard rows.
    func testMidBootstrapPersistentToMemoryOnlySwitchDetachesClosesOldRepoAndRunsCleanup() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
        let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let gate = StageGateController(blocking: [.beforeOpen])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                persistentURLs: (dbURL, blobsURL),
                enablePersistentBootstrapInAutomatedMode: true,
                initialClipboardPersistenceOverride: true,
                openHooks: SQLiteAssetRepository.OpenHooks(onStageGate: { stage in
                    try await gate.awaitGateIfNeeded(stage: stage)
                }),
                pasteboard: board
            )
        )
        controller.launch()
        defer { controller.cleanUp() }

        await gate.waitUntilEntered(count: 1)
        let oldDeskRepo = controller.clipboardStore.deskRepository
        XCTAssertTrue(controller.clipboardStore.repository === oldDeskRepo)

        _ = await controller.clipboardStore.createSnippet(text: "early-secret-before-mem-switch", pinned: false)
        let earlyDesk = try await oldDeskRepo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("early-desk-stays-persistent"),
            contentFingerprint: "s2p1-2-desk-\(UUID().uuidString)"
        ))

        let stagingDir = controller.clipboardStore.dragStagingDirectory
        defer { try? FileManager.default.removeItem(at: stagingDir) }
        let sentinelID = UUID()
        let stagedSentinel = try XCTUnwrap(ClipboardDragProviderFactory.stageReadOnlyManagedFileSync(
            Data("staged".utf8),
            id: sentinelID,
            fileExtension: "png",
            directory: stagingDir
        ))
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedSentinel.path))

        var next = controller.currentUserSettings
        next.clipboardPersistenceEnabled = false
        controller.updateClipboardSettings(next)

        await gate.disarmAllAndRelease()
        await controller.waitUntilStorageReady()

        XCTAssertTrue(controller.clipboardStore.isMemoryOnly)
        XCTAssertEqual(controller.clipboardStore.repository.mode, .memoryOnly)
        XCTAssertTrue(controller.clipboardStore.repository !== controller.deskStore.repository)
        XCTAssertTrue(controller.clipboardStore.repository !== oldDeskRepo)
        XCTAssertEqual(controller.deskStore.repository.mode, .persistent(databaseURL: dbURL))
        XCTAssertTrue(controller.clipboardStore.items.isEmpty)
        XCTAssertEqual(controller.clipboardStore.totalClipboardCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedSentinel.path))

        do {
            _ = try await oldDeskRepo.query(AssetQuery())
            XCTFail("Detached oldDeskRepo must be closed cleanly")
        } catch let error as SQLiteRepositoryError {
            XCTAssertEqual(error, .closed)
        }

        let diskDesk = try await controller.deskStore.repository.asset(id: earlyDesk.id)
        XCTAssertNotNil(diskDesk)
        let diskClip = try await controller.deskStore.repository.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertTrue(diskClip.isEmpty, "Detached memory-only clipboard items must never leak to disk")
        await closeControllerRepositories(controller)
    }

    /// `[S2-P1-3]` After cold-start persistent open failure degrades to memory-only, clearing the failure condition
    /// and re-enabling persistence re-runs async bootstrap to unify all 6 components on the persistent store.
    func testDegradedRecoveryReenablingPersistenceUnifiesAllSixComponents() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let parentBlocker = root.appendingPathComponent("Database")
        try Data("not-a-dir".utf8).write(to: parentBlocker)

        let dbURL = parentBlocker.appendingPathComponent("weavepivot.sqlite")
        let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                persistentURLs: (dbURL, blobsURL),
                enablePersistentBootstrapInAutomatedMode: true,
                initialClipboardPersistenceOverride: true,
                pasteboard: board
            )
        )
        controller.launch()
        defer { controller.cleanUp() }

        await controller.waitUntilStorageReady()
        XCTAssertTrue(controller.isStorageDegraded)
        XCTAssertTrue(controller.clipboardStore.isMemoryOnly)

        let degradedRepo = controller.deskStore.repository
        let degradedDesk = try await degradedRepo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("degraded-desk-item"),
            contentFingerprint: "s2p1-3-desk-\(UUID().uuidString)"
        ))
        let degradedClip = await controller.clipboardStore.createSnippet(text: "degraded-clip-item", pinned: false)
        let degradedClipID = try XCTUnwrap(degradedClip?.id)

        // Remove blocker file so persistent database directory can now be created.
        try FileManager.default.removeItem(at: parentBlocker)

        var next = controller.currentUserSettings
        next.clipboardPersistenceEnabled = true
        controller.updateClipboardSettings(next)
        await controller.waitUntilStorageReady()

        XCTAssertFalse(controller.isStorageDegraded)
        XCTAssertNil(controller.storageDegradedReason)
        XCTAssertFalse(controller.clipboardStore.isMemoryOnly)

        let persistentRepo = controller.deskStore.repository
        XCTAssertEqual(persistentRepo.mode, .persistent(databaseURL: dbURL))
        XCTAssertTrue(controller.clipboardStore.repository === persistentRepo)
        XCTAssertTrue(controller.clipboardStore.deskRepository === persistentRepo)
        XCTAssertTrue(controller.captureCoordinator.repository === persistentRepo)
        XCTAssertTrue(controller.flowRunner.repository === persistentRepo)
        XCTAssertTrue(controller.workflowOrchestrator.repository === persistentRepo)
        XCTAssertTrue(controller.archiveConvertStore.repository === persistentRepo)

        let persistedDesk = try await persistentRepo.asset(id: degradedDesk.id)
        let persistedClip = try await persistentRepo.asset(id: degradedClipID)
        XCTAssertNotNil(persistedDesk)
        XCTAssertNotNil(persistedClip)
        do {
            _ = try await degradedRepo.query(AssetQuery())
            XCTFail("Degraded memory repo must be closed after recovery bootstrap")
        } catch let error as SQLiteRepositoryError {
            XCTAssertEqual(error, .closed)
        }
        await closeControllerRepositories(controller)
    }

    /// `[D2-P2-1..5]` Covers atomic v4->v7 migration rollback, text edit undo repo guard, bootstrap retention
    /// revalidation, non-destructive capture merge alignment + hot-swap thumbnail lookup, and `isolated deinit` observer cleanup.
    func testAtomicV4MigrationRollbackUndoGuardRetentionRevalidationCaptureMergeAndDeinitObservers() async throws {
        // [D2-P2-1] Atomic v4->v7 migration rollback on failure before COMMIT leaves user_version == 4 and no partial columns.
        do {
            let root = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
            let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
            _ = try createSeededV4Database(
                at: dbURL,
                externalGoPath: root.appendingPathComponent("main.go").path,
                externalTSPath: root.appendingPathComponent("app.ts").path
            )
            let blobStore = try await ManagedBlobStore.openAsync(mode: .persistent(rootURL: blobsURL))
            let failingHooks = SQLiteAssetRepository.OpenHooks(beforeMigrationCommit: {
                throw NSError(domain: "AsyncSQLiteBootstrapTests", code: 2001)
            })
            do {
                let unexpected = try await SQLiteAssetRepository.openAsync(
                    mode: .persistent(databaseURL: dbURL),
                    blobStore: blobStore,
                    hooks: failingHooks
                )
                await unexpected.close()
                XCTFail("Expected migration failure to abort openAsync")
            } catch {
                // Expected rollback error.
            }

            var rawDB: OpaquePointer?
            XCTAssertEqual(sqlite3_open_v2(dbURL.path, &rawDB, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
            defer { if let rawDB { _ = sqlite3_close(rawDB) } }
            var verStmt: OpaquePointer?
            XCTAssertEqual(sqlite3_prepare_v2(rawDB, "PRAGMA user_version;", -1, &verStmt, nil), SQLITE_OK)
            defer { sqlite3_finalize(verStmt) }
            XCTAssertEqual(sqlite3_step(verStmt), SQLITE_ROW)
            XCTAssertEqual(sqlite3_column_int(verStmt, 0), 4, "Rolled-back migration must keep user_version at 4")

            var colStmt: OpaquePointer?
            XCTAssertEqual(sqlite3_prepare_v2(rawDB, "PRAGMA table_info(assets);", -1, &colStmt, nil), SQLITE_OK)
            defer { sqlite3_finalize(colStmt) }
            var colNames = Set<String>()
            while sqlite3_step(colStmt) == SQLITE_ROW {
                if let c = sqlite3_column_text(colStmt, 1) {
                    colNames.insert(String(cString: c))
                }
            }
            XCTAssertFalse(colNames.contains("board_ids_json"), "ALTER TABLE column must roll back atomically")

            let cleanRepo = try await SQLiteAssetRepository.openAsync(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
            let migratedVersion = try await cleanRepo.schemaVersion()
            XCTAssertEqual(migratedVersion, SQLiteAssetRepository.currentSchemaVersion)
            await cleanRepo.close()
        }

        // [D2-P2-2] Attaching persistent repo clears `textEditUndoStack`, and `undoLastTextEdit` guards repo identity.
        do {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let repoA = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
            let repoB = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
            let store = ClipboardStore(repository: repoA, broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }))
            let snippetCandidate = await store.createSnippet(text: "before-undo-guard", pinned: false)
            let snippet = try XCTUnwrap(snippetCandidate)
            let editedCandidate = await store.updateTextAsset(snippet, newText: "after-undo-guard")
            let edited = try XCTUnwrap(editedCandidate)
            XCTAssertEqual(edited.readableText, "after-undo-guard")
            XCTAssertTrue(store.canUndoLastTextEdit)

            // Cross-repo switch clears stack; undoLastTextEdit returns false and leaves repoB/repoA untouched.
            _ = store.attachPersistentDeskRepository(repoB, useForClipboard: true)
            XCTAssertFalse(store.canUndoLastTextEdit)
            let undone = await store.undoLastTextEdit()
            XCTAssertFalse(undone)

            // Re-seed undo on repoB and verify explicit stack mismatch guard when store switches repo without clearing.
            let snippetBCandidate = await store.createSnippet(text: "b-v1", pinned: false)
            let snippetB = try XCTUnwrap(snippetBCandidate)
            _ = await store.updateTextAsset(snippetB, newText: "b-v2")
            XCTAssertTrue(store.canUndoLastTextEdit)
            store.repository = repoA
            let mismatchedUndo = await store.undoLastTextEdit()
            XCTAssertFalse(mismatchedUndo)
            let repoBText = try await repoB.asset(id: snippetB.id)?.readableText
            XCTAssertEqual(repoBText, "b-v2")

            await repoA.close()
            await repoB.close()
        }

        // [D2-P2-3] Bootstrap revalidates `!isMemoryOnly && repository === persistentRepo` after merge before retention eviction.
        do {
            let root = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
            let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)

            let seedBlobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
            let seedRepo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: seedBlobStore)
            for idx in 1...3 {
                _ = try await seedRepo.upsert(WeaveAsset(
                    kind: .text,
                    scopes: [.clipboardHistory],
                    payloadLocation: .inlineText("keep-preexisting-\(idx)"),
                    contentFingerprint: "d2p2-3-seed-\(idx)",
                    createdAt: Date(timeIntervalSince1970: 1_000 + Double(idx)),
                    updatedAt: Date(timeIntervalSince1970: 1_000 + Double(idx))
                ))
            }
            await seedRepo.close()

            let gate = StageGateController(blocking: [.beforeOpen])
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let controllerBox = MutableBox<ApplicationController?>(nil)

            let hooks = SQLiteAssetRepository.OpenHooks(
                onStageGate: { stage in try await gate.awaitGateIfNeeded(stage: stage) },
                onMergeMigrationAttempt: { _ in
                    guard let ctrl = await controllerBox.get() else { return }
                    await MainActor.run {
                        var next = ctrl.currentUserSettings
                        next.clipboardMaxItems = 1
                        next.clipboardPersistenceEnabled = false
                        ctrl.updateClipboardSettings(next)
                    }
                    await ctrl.clipboardStore.setMemoryOnly(true)
                }
            )
            let controller = ApplicationController(
                automated: true,
                storageConfiguration: ApplicationStorageConfiguration(
                    persistentURLs: (dbURL, blobsURL),
                    enablePersistentBootstrapInAutomatedMode: true,
                    initialClipboardPersistenceOverride: true,
                    openHooks: hooks,
                    pasteboard: board
                )
            )
            await controllerBox.set(controller)
            controller.launch()
            defer { controller.cleanUp() }

            var tight = controller.currentUserSettings
            tight.clipboardMaxItems = 1
            controller.updateClipboardSettings(tight)
            await gate.waitUntilEntered(count: 1)
            _ = try await controller.clipboardStore.deskRepository.upsert(WeaveAsset(
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText("trigger-merge-hook"),
                contentFingerprint: "d2p2-3-trigger-\(UUID().uuidString)"
            ))

            await gate.disarmAllAndRelease()
            await controller.waitUntilStorageReady()

            XCTAssertTrue(controller.clipboardStore.isMemoryOnly)
            let diskClipCount = try await controller.deskStore.repository.query(AssetQuery(scope: .clipboardHistory)).count
            XCTAssertEqual(diskClipCount, 3, "Persistent clipboard retention must not run after switching to memory-only mid-merge")
            await closeControllerRepositories(controller)
        }

        // [D2-P2-4] Same-fingerprint capture edit merge aligns blob_id / original_blob_id / capture_project_json
        // and `onAssetCollected` resolves hot-swapped asset by `contentFingerprint`.
        do {
            let origPNG = try makeTinyPNGData(width: 16, height: 16)
            let editedPNG = try makeTinyPNGData(width: 32, height: 24)
            let fp = "d2p2-4-shared-fp-\(UUID().uuidString)"
            let projectJSON = "{\"version\":1,\"annotations\":[{\"tool\":\"rectangle\"}]}"

            let root = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
            let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)
            let persistentBlobStore = try await ManagedBlobStore.openAsync(mode: .persistent(rootURL: blobsURL))
            let persistentRepo = try await SQLiteAssetRepository.openAsync(
                mode: .persistent(databaseURL: dbURL),
                blobStore: persistentBlobStore
            )
            let origBlobID = UUID()
            let origAsset = WeaveAsset(
                kind: .image,
                scopes: [.deskResident, .captureHistory],
                payloadLocation: .managedBlob(blobID: origBlobID, fileExtension: "png"),
                contentFingerprint: fp,
                byteCount: Int64(origPNG.count),
                updatedAt: Date(timeIntervalSince1970: 1_000)
            )
            _ = try await persistentRepo.publishManagedAssets([
                SQLiteAssetRepository.ManagedAssetDraft(asset: origAsset, title: "Orig", searchText: "Orig", blobData: origPNG)
            ])

            let memRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
            let memBlobID = UUID()
            let memInitial = WeaveAsset(
                kind: .image,
                scopes: [.deskResident, .captureHistory],
                payloadLocation: .managedBlob(blobID: memBlobID, fileExtension: "png"),
                contentFingerprint: fp,
                byteCount: Int64(origPNG.count),
                updatedAt: Date(timeIntervalSince1970: 1_500)
            )
            _ = try await memRepo.publishManagedAssets([
                SQLiteAssetRepository.ManagedAssetDraft(asset: memInitial, title: "Mem", searchText: "Mem", blobData: origPNG)
            ])
            _ = try await memRepo.saveCaptureProjectEdit(
                id: memInitial.id,
                renderedBlobData: editedPNG,
                renderedExtension: "png",
                projectJSON: projectJSON,
                now: Date(timeIntervalSince1970: 2_000)
            )
            let records = try await memRepo.exportMigrationRecords()
            _ = try await persistentRepo.mergeMigrationRecords(records)

            let projectCandidate = try await persistentRepo.fetchCaptureProject(id: origAsset.id)
            let project = try XCTUnwrap(projectCandidate)
            XCTAssertTrue(project.hasNonDestructiveEdits)
            XCTAssertEqual(project.projectJSON, projectJSON)
            XCTAssertNotEqual(project.currentBlobID, project.originalBlobID)
            let currentBytes = try await persistentRepo.readManagedBlob(id: project.currentBlobID, fileExtension: project.currentBlobExtension)
            let pristineBytes = try await persistentRepo.readManagedBlob(id: project.originalBlobID, fileExtension: project.originalBlobExtension)
            XCTAssertEqual(currentBytes, editedPNG)
            XCTAssertEqual(pristineBytes, origPNG)
            let fetchedByFP = try await persistentRepo.asset(contentFingerprint: fp)
            XCTAssertEqual(fetchedByFP?.id, origAsset.id)
            XCTAssertEqual(fetchedByFP?.payloadLocation.ownedBlobID, project.currentBlobID)

            await memRepo.close()
            await persistentRepo.close()

            // End-to-end `onAssetCollected` fallback lookup by `contentFingerprint` after hot-swap.
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let controller = ApplicationController(
                automated: true,
                storageConfiguration: ApplicationStorageConfiguration(
                    persistentURLs: (dbURL, blobsURL),
                    enablePersistentBootstrapInAutomatedMode: true,
                    initialClipboardPersistenceOverride: true,
                    pasteboard: board
                )
            )
            controller.launch()
            defer { controller.cleanUp() }
            await controller.waitUntilStorageReady()

            let mismatchedStaleAsset = WeaveAsset(
                id: UUID(),
                kind: .image,
                scopes: [.deskResident, .captureHistory],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: fp,
                byteCount: Int64(origPNG.count)
            )
            let region = CaptureRegion(
                displayID: CGMainDisplayID(),
                globalPointsRect: CGRect(x: 10, y: 10, width: 32, height: 24),
                displayLocalSourceRect: CGRect(x: 10, y: 10, width: 32, height: 24),
                pixelWidth: 32,
                pixelHeight: 24,
                backingScaleFactor: 1
            )
            if controller.deskStore.thumbnails[origAsset.id] == nil {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    let once = OnceFlag()
                    withObservationTracking {
                        _ = controller.deskStore.thumbnails
                    } onChange: {
                        Task { @MainActor in
                            guard once.tryAcquire() else { return }
                            continuation.resume()
                        }
                    }
                    controller.captureCoordinator.onAssetCollected?(mismatchedStaleAsset, region)
                }
            } else {
                controller.captureCoordinator.onAssetCollected?(mismatchedStaleAsset, region)
            }
            XCTAssertNotNil(
                controller.deskStore.thumbnails[origAsset.id],
                "onAssetCollected must resolve renamed/merged persistent asset by contentFingerprint and seed thumbnail"
            )
            await closeControllerRepositories(controller)
        }

        // [D2-P2-5] `ApplicationController.isolated deinit` removes NotificationCenter observers without `cleanUp()`.
        do {
            let activeHits = AtomicCounter()
            let themeHits = AtomicCounter()
            let activeName = Notification.Name("AsyncSQLiteBootstrapTests.ActiveApp.\(UUID().uuidString)")
            let themeName = Notification.Name("AsyncSQLiteBootstrapTests.Theme.\(UUID().uuidString)")

            actor DistributedDeliveryGate {
                private var remaining: Int = 0
                private var continuation: CheckedContinuation<Void, Never>?

                func arm(expectedDeliveries: Int, post: @Sendable () -> Void) async {
                    await withCheckedContinuation { cont in
                        remaining = expectedDeliveries
                        continuation = cont
                        post()
                    }
                }

                func recordDelivery() {
                    guard remaining > 0 else { return }
                    remaining -= 1
                    if remaining == 0 {
                        let cont = continuation
                        continuation = nil
                        cont?.resume()
                    }
                }
            }

            let gate = DistributedDeliveryGate()
            let t1 = NSWorkspace.shared.notificationCenter.addObserver(forName: activeName, object: nil, queue: nil) { _ in
                activeHits.increment()
            }
            let t2 = DistributedNotificationCenter.default().addObserver(forName: themeName, object: nil, queue: nil) { _ in
                themeHits.increment()
                Task { await gate.recordDelivery() }
            }
            let controlThemeObserver = DistributedNotificationCenter.default().addObserver(forName: themeName, object: nil, queue: nil) { _ in
                Task { await gate.recordDelivery() }
            }
            defer {
                NSWorkspace.shared.notificationCenter.removeObserver(t1)
                DistributedNotificationCenter.default().removeObserver(t2)
                DistributedNotificationCenter.default().removeObserver(controlThemeObserver)
            }

            func postDistributedAndWait(expectedDeliveries: Int) async {
                await gate.arm(expectedDeliveries: expectedDeliveries) {
                    DistributedNotificationCenter.default().postNotificationName(
                        themeName,
                        object: nil,
                        userInfo: nil,
                        deliverImmediately: true
                    )
                }
            }

            weak var weakEphemeral: ApplicationController?
            do {
                let ephemeral = ApplicationController(automated: true)
                weakEphemeral = ephemeral
                ephemeral.activeAppObserver = t1
                ephemeral.systemThemeObserver = t2

                NSWorkspace.shared.notificationCenter.post(name: activeName, object: nil)
                XCTAssertEqual(activeHits.read(), 1)
                await postDistributedAndWait(expectedDeliveries: 2)
                XCTAssertEqual(themeHits.read(), 1)
            }
            await Task.yield()
            XCTAssertNil(weakEphemeral, "Ephemeral ApplicationController must deallocate without cleanUp()")

            NSWorkspace.shared.notificationCenter.post(name: activeName, object: nil)
            XCTAssertEqual(activeHits.read(), 1, "isolated deinit must remove activeAppObserver without cleanUp()")
            await postDistributedAndWait(expectedDeliveries: 1)
            await Task.yield()
            XCTAssertEqual(themeHits.read(), 1, "isolated deinit must remove systemThemeObserver without cleanUp()")
        }
    }

    /// `[P2-New-3]` Cold-start conditional `.unpinned` clear (both pre-attach and in the post-attach
    /// microsecond window before early-record merge) removes unpinned entries while preserving pinned
    /// clipboard items and Desk items; full `.all` clear in the same window still wipes all pre-clear history.
    func testColdStartConditionalUnpinnedClearPreservesPinnedWhileFullClearWipesAll() async throws {
        // Part A: Pre-attach `.unpinned` clear during cold-start bootstrap.
        do {
            let root = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
            let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)

            let seedBlobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
            let seedRepo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: seedBlobStore)
            _ = try await seedRepo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("pre-disk-pinned"),
                contentFingerprint: "p2new3-pre-disk-pinned-\(UUID().uuidString)",
                isPinned: true
            ))
            _ = try await seedRepo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("pre-disk-unpinned"),
                contentFingerprint: "p2new3-pre-disk-unpinned-\(UUID().uuidString)",
                isPinned: false
            ))
            let keptDiskDesk = try await seedRepo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText("pre-disk-desk"),
                contentFingerprint: "p2new3-pre-disk-desk-\(UUID().uuidString)"
            ))
            await seedRepo.close()

            let gate = StageGateController(blocking: [.beforeOpen])
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let controller = ApplicationController(
                automated: true,
                storageConfiguration: ApplicationStorageConfiguration(
                    persistentURLs: (dbURL, blobsURL),
                    enablePersistentBootstrapInAutomatedMode: true,
                    initialClipboardPersistenceOverride: true,
                    openHooks: SQLiteAssetRepository.OpenHooks(onStageGate: { stage in
                        try await gate.awaitGateIfNeeded(stage: stage)
                    }),
                    pasteboard: board
                )
            )
            controller.launch()
            defer { controller.cleanUp() }

            await gate.waitUntilEntered(count: 1)
            _ = await controller.clipboardStore.createSnippet(text: "pre-early-pinned", pinned: true)
            _ = await controller.clipboardStore.createSnippet(text: "pre-early-unpinned", pinned: false)
            await controller.clipboardStore.clearClipboardHistory(matching: .unpinned)

            await gate.disarmAllAndRelease()
            await controller.waitUntilStorageReady()

            let clipItems = try await controller.clipboardStore.repository.query(AssetQuery(scope: .clipboardHistory))
            XCTAssertEqual(Set(clipItems.compactMap(\.readableText)), ["pre-disk-pinned", "pre-early-pinned"])
            let deskItems = try await controller.deskStore.repository.query(AssetQuery(scope: .deskResident))
            XCTAssertTrue(deskItems.contains { $0.id == keptDiskDesk.id })
            await closeControllerRepositories(controller)
        }

        // Part B: Post-attach microsecond-window `.unpinned` clear before early-record merge.
        do {
            let root = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
            let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)

            let seedBlobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
            let seedRepo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: seedBlobStore)
            _ = try await seedRepo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("post-disk-pinned"),
                contentFingerprint: "p2new3-post-disk-pinned-\(UUID().uuidString)",
                isPinned: true
            ))
            _ = try await seedRepo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("post-disk-unpinned"),
                contentFingerprint: "p2new3-post-disk-unpinned-\(UUID().uuidString)",
                isPinned: false
            ))
            await seedRepo.close()

            let gate = StageGateController(blocking: [.beforeOpen])
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let controller = ApplicationController(
                automated: true,
                storageConfiguration: ApplicationStorageConfiguration(
                    persistentURLs: (dbURL, blobsURL),
                    enablePersistentBootstrapInAutomatedMode: true,
                    initialClipboardPersistenceOverride: true,
                    openHooks: SQLiteAssetRepository.OpenHooks(onStageGate: { stage in
                        try await gate.awaitGateIfNeeded(stage: stage)
                    }),
                    pasteboard: board
                )
            )
            controller.launch()
            defer { controller.cleanUp() }

            await gate.waitUntilEntered(count: 1)
            let oldDeskRepo = controller.clipboardStore.deskRepository
            let earlyPinned = await controller.clipboardStore.createSnippet(text: "post-early-pinned", pinned: true)
            XCTAssertNotNil(earlyPinned)
            let earlyUnpinned = await controller.clipboardStore.createSnippet(text: "post-early-unpinned", pinned: false)
            XCTAssertNotNil(earlyUnpinned)
            let earlyDesk = try await oldDeskRepo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText("post-early-desk"),
                contentFingerprint: "p2new3-post-early-desk-\(UUID().uuidString)"
            ))

            // Hold bootstrap cleanly after attachPersistentDeskRepository and before exportMigrationRecords.
            let holdToken = controller.clipboardStore.beginRepositoryWrite(on: oldDeskRepo)
            await waitForClipboardRepositorySwap(on: controller.clipboardStore) {
                Task { await gate.disarmAllAndRelease() }
            }

            await controller.clipboardStore.clearClipboardHistory(matching: .unpinned)
            controller.clipboardStore.endRepositoryWrite(holdToken)
            await controller.waitUntilStorageReady()

            let clipItems = try await controller.clipboardStore.repository.query(AssetQuery(scope: .clipboardHistory))
            XCTAssertEqual(Set(clipItems.compactMap(\.readableText)), ["post-disk-pinned", "post-early-pinned"])
            let deskItems = try await controller.deskStore.repository.query(AssetQuery(scope: .deskResident))
            XCTAssertTrue(deskItems.contains { $0.id == earlyDesk.id })
            await closeControllerRepositories(controller)
        }

        // Part C: Post-attach microsecond-window full `.all` clear still wipes all pre-clear history
        // (including pinned entries) while preserving Desk items and post-clear copies.
        do {
            let root = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let dbURL = root.appendingPathComponent("Database/weavepivot.sqlite")
            let blobsURL = root.appendingPathComponent("ManagedBlobs", isDirectory: true)

            let seedBlobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
            let seedRepo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: seedBlobStore)
            _ = try await seedRepo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("full-disk-pinned"),
                contentFingerprint: "p2new3-full-disk-pinned-\(UUID().uuidString)",
                isPinned: true
            ))
            await seedRepo.close()

            let gate = StageGateController(blocking: [.beforeOpen])
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let controller = ApplicationController(
                automated: true,
                storageConfiguration: ApplicationStorageConfiguration(
                    persistentURLs: (dbURL, blobsURL),
                    enablePersistentBootstrapInAutomatedMode: true,
                    initialClipboardPersistenceOverride: true,
                    openHooks: SQLiteAssetRepository.OpenHooks(onStageGate: { stage in
                        try await gate.awaitGateIfNeeded(stage: stage)
                    }),
                    pasteboard: board
                )
            )
            controller.launch()
            defer { controller.cleanUp() }

            await gate.waitUntilEntered(count: 1)
            let oldDeskRepo = controller.clipboardStore.deskRepository
            _ = await controller.clipboardStore.createSnippet(text: "full-early-pinned", pinned: true)
            _ = await controller.clipboardStore.createSnippet(text: "full-early-unpinned", pinned: false)
            let earlyDesk = try await oldDeskRepo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText("full-early-desk"),
                contentFingerprint: "p2new3-full-early-desk-\(UUID().uuidString)"
            ))

            let holdToken = controller.clipboardStore.beginRepositoryWrite(on: oldDeskRepo)
            await waitForClipboardRepositorySwap(on: controller.clipboardStore) {
                Task { await gate.disarmAllAndRelease() }
            }

            await controller.clipboardStore.clearClipboardHistory()
            let postClearCopy = await controller.clipboardStore.createSnippet(text: "full-post-clear-copy", pinned: false)
            XCTAssertNotNil(postClearCopy)
            controller.clipboardStore.endRepositoryWrite(holdToken)
            await controller.waitUntilStorageReady()

            let clipItems = try await controller.clipboardStore.repository.query(AssetQuery(scope: .clipboardHistory))
            XCTAssertEqual(Set(clipItems.compactMap(\.readableText)), ["full-post-clear-copy"])
            let deskItems = try await controller.deskStore.repository.query(AssetQuery(scope: .deskResident))
            XCTAssertTrue(deskItems.contains { $0.id == earlyDesk.id })
            await closeControllerRepositories(controller)
        }
    }
}
