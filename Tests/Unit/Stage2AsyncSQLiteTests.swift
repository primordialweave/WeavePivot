import AppKit
import Foundation
import SQLite3
import XCTest

@MainActor
final class Stage2AsyncSQLiteTests: XCTestCase {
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
            throw NSError(domain: "Stage2AsyncSQLiteTests", code: 1)
        }
        ctx.setFillColor(CGColor(srgbRed: 0.145, green: 0.565, blue: 0.431, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = ctx.makeImage() else {
            throw NSError(domain: "Stage2AsyncSQLiteTests", code: 2)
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
            throw NSError(domain: "Stage2AsyncSQLiteTests", code: 3)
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
}
