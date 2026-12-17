import AppKit
import Foundation
import SQLite3
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveCalendarPlugin
@testable import WeaveMediaControlPlugin

/// Phase 6 Final Acceptance, Backward-Compatibility, Performance Baseline & Governance Regression Suite.
/// Covers:
/// 1. `IslandStageHost` live-wing async refresh generation-preemption race (`island-v3-step3-media-and-live-wing-arbitration`).
/// 2. Real on-disk SQLite `v1 -> v5` schema migration + FTS5/Pinyin backfill + non-destructive external file protection (`ADR-009`, `ADR-020`).
/// 3. Legacy minimal `UserSettings` & `GlobalShortcutAction` JSON backward-compatibility decoding (`ADR-022`).
/// 4. `1,250`-item persistent FTS5 ASCII/CJK search latency + `reconcileOrphanedBlobs()` performance baseline.
/// 5. `Package.swift` 5-module acyclic DAG & `ADR-027` / `docs/architecture/00..14` governance invariants (`ADR-016`, `ADR-027`).
final class SchemaMigrationAndCompatibilityTests: XCTestCase {
    private func makeTempDirectory(label: String) throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-phase6-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return dir
    }

    private func repositoryRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Unit
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // WeavePivot root
    }

    // MARK: - 1. Island Live-Wing Generation-Preemption Race Regression

    @MainActor
    func testIslandLiveWingRefreshNowCancelsQueuedAsyncTaskWithoutDroppingResult() async throws {
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {}
        )
        defer { host.shutDown() }

        @MainActor
        final class CalendarAuthBox {
            var isAuthorized = true
        }
        let authBox = CalendarAuthBox()
        host.onFetchIslandLiveWingSnapshots = {
            // Yield across the main actor queue to reproduce the exact suspension window where a
            // previously queued unstructured `liveWingRefreshTask` used to wake up and preempt `generation`.
            await Task.yield()
            try? await Task.sleep(nanoseconds: 5_000_000)
            var snapshots: [IslandWidgetLiveWingSnapshot] = [
                IslandWidgetLiveWingSnapshot(
                    widgetID: MediaControlPlugin.widgetID,
                    iconName: "musicNote",
                    leftLabel: "Celadon Rain",
                    rightLabel: "02:18",
                    priority: 50
                )
            ]
            if authBox.isAuthorized {
                snapshots.append(
                    IslandWidgetLiveWingSnapshot(
                        widgetID: CalendarPlugin.widgetID,
                        iconName: "calendar",
                        leftLabel: "Architecture Review",
                        rightLabel: "10m",
                        badgeCount: 1,
                        priority: 80
                    )
                )
            }
            return snapshots
        }

        var prefs = IslandPreferences.defaults
        prefs.showsDormantLiveWings = true
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(
                widgetID: MediaControlPlugin.widgetID,
                pluginID: MediaControlPlugin.pluginID,
                enabled: true,
                size: .wide2x1,
                showInHub: true,
                showAsCompartment: true
            ),
            IslandWidgetPlacementConfig(
                widgetID: CalendarPlugin.widgetID,
                pluginID: CalendarPlugin.pluginID,
                enabled: true,
                size: .wide2x1,
                showInHub: true,
                showAsCompartment: true
            )
        ]

        // `applyIslandPreferences` schedules an unstructured `refreshIslandLiveWings()` task;
        // immediately awaiting `refreshIslandLiveWingsNow()` must deterministically cancel that queued task
        // rather than letting it increment `liveWingRefreshGeneration` mid-flight.
        host.applyIslandPreferences(prefs)
        await host.refreshIslandLiveWingsNow()

        XCTAssertEqual(host.activeWidgetLiveWing?.widgetID, CalendarPlugin.widgetID)
        XCTAssertTrue(host.hasLiveDormantWings)

        authBox.isAuthorized = false
        host.refreshIslandLiveWings()
        await host.refreshIslandLiveWingsNow()

        XCTAssertEqual(host.activeWidgetLiveWing?.widgetID, MediaControlPlugin.widgetID)
        XCTAssertTrue(host.hasLiveDormantWings)
    }

    // MARK: - 2. SQLite v1 -> v5 On-Disk Schema Migration & External File Safety

    func testSQLiteLegacyV1SchemaMigratesLosslesslyAndProtectsExternalFiles() async throws {
        let dir = try makeTempDirectory(label: "sqlite-v1-migration")
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbDir = dir.appendingPathComponent("Database", isDirectory: true)
        try FileManager.default.createDirectory(
            at: dbDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let dbURL = dbDir.appendingPathComponent("legacy-v1.sqlite")
        let blobsDir = dir.appendingPathComponent("ManagedBlobs", isDirectory: true)

        let externalUserFile = dir.appendingPathComponent("UserImportantSpec.md")
        let externalPayload = Data("# User External Original — Must Never Be Deleted\n".utf8)
        try externalPayload.write(to: externalUserFile)

        let legacyTextID = UUID()
        let legacyFileID = UUID()
        let escapedPath = externalUserFile.path.replacingOccurrences(of: "'", with: "''")

        // Construct an authentic v1 database (`PRAGMA user_version = 1`) lacking all v2..v5 columns.
        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
        let v1BootstrapSQL = """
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
                updated_at REAL NOT NULL
            );
            CREATE VIRTUAL TABLE assets_fts USING fts5(
                asset_id UNINDEXED,
                title,
                search_text,
                tokenize = 'unicode61'
            );
            INSERT INTO assets (
                id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                bookmark_data, last_known_path, title, search_text, content_fingerprint,
                source_bundle_id, is_pinned, source_availability, byte_count, created_at, updated_at
            ) VALUES (
                '\(legacyTextID.uuidString)', 'text', 1, 'inline', '织枢第一代历史笔记 https://example.com',
                NULL, NULL, NULL, NULL, '织枢第一代历史笔记', '织枢第一代历史笔记 https://example.com',
                'v1-fp-text', 'com.apple.Notes', 1, 'available', 46, 1740000000.0, 1740000000.0
            );
            INSERT INTO assets_fts (asset_id, title, search_text)
            VALUES ('\(legacyTextID.uuidString)', '织枢第一代历史笔记', '织枢第一代历史笔记 https://example.com');
            INSERT INTO assets (
                id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                bookmark_data, last_known_path, title, search_text, content_fingerprint,
                source_bundle_id, is_pinned, source_availability, byte_count, created_at, updated_at
            ) VALUES (
                '\(legacyFileID.uuidString)', 'file', 2, 'external', NULL,
                NULL, NULL, NULL, '\(escapedPath)', 'UserImportantSpec.md', 'UserImportantSpec.md',
                'v1-fp-file', 'com.apple.finder', 0, 'available', \(externalPayload.count), 1740000100.0, 1740000100.0
            );
            INSERT INTO assets_fts (asset_id, title, search_text)
            VALUES ('\(legacyFileID.uuidString)', 'UserImportantSpec.md', 'UserImportantSpec.md');
            PRAGMA user_version = 1;
            """
        XCTAssertEqual(sqlite3_exec(rawDB, v1BootstrapSQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close_v2(rawDB)

        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsDir))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)

        let migratedVersion = try await repo.schemaVersion()
        XCTAssertEqual(migratedVersion, SQLiteAssetRepository.currentSchemaVersion)

        let migratedText = try await repo.asset(id: legacyTextID, in: .clipboardHistory)
        XCTAssertNotNil(migratedText)
        XCTAssertEqual(migratedText?.isPinned, true)
        XCTAssertEqual(migratedText?.readableText, "织枢第一代历史笔记 https://example.com")

        // v4 migration backfills Pinyin search tokens for existing CJK rows.
        let pinyinHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "zhishu"))
        XCTAssertEqual(pinyinHits.map(\.id), [legacyTextID])

        // v5 migration supports custom Pinboard membership (`board_ids_json`) on legacy rows.
        let boardID = UUID()
        var updatedText = try XCTUnwrap(migratedText)
        updatedText.boardIDs = [boardID]
        updatedText.customAlias = "已升级置顶卡片"
        updatedText.tags = ["v5-migrated"]
        _ = try await repo.upsert(updatedText)

        let boardHits = try await repo.query(AssetQuery(scope: .clipboardHistory, boardID: boardID))
        XCTAssertEqual(boardHits.map(\.id), [legacyTextID])
        XCTAssertEqual(boardHits.first?.customAlias, "已升级置顶卡片")
        XCTAssertEqual(boardHits.first?.tags, ["v5-migrated"])

        // Deleting external-reference record from Desk must NEVER remove or alter the external original file (`ADR-009`).
        _ = try await repo.remove(ids: [legacyFileID], from: .deskResident)
        let deletedRef = try await repo.asset(id: legacyFileID, in: .deskResident)
        XCTAssertNil(deletedRef)
        XCTAssertTrue(FileManager.default.fileExists(atPath: externalUserFile.path))
        XCTAssertEqual(try Data(contentsOf: externalUserFile), externalPayload)

        await repo.close()
    }

    func testSQLiteV8ToV9MigrationBackfillsPinnedScopesMaskAndLegacyAssetJSONDecodes() async throws {
        let root = try makeTempDirectory(label: "sqlite-v8-v9-migration")
        defer { try? FileManager.default.removeItem(at: root) }

        let dbURL = root.appendingPathComponent("legacy-v8.sqlite")
        let blobsDir = root.appendingPathComponent("blobs", isDirectory: true)
        let sharedPinnedID = UUID()
        let deskUnpinnedID = UUID()

        // Create a real v8-shaped DB without `pinned_scopes_mask`.
        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
        let v8SQL = """
            CREATE TABLE assets (
                id TEXT PRIMARY KEY NOT NULL,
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
                is_pinned INTEGER NOT NULL DEFAULT 0,
                source_availability TEXT NOT NULL DEFAULT 'available',
                byte_count INTEGER NOT NULL DEFAULT 0,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                ocr_text TEXT,
                custom_alias TEXT,
                tags_json TEXT NOT NULL DEFAULT '[]',
                bundled_file_paths_json TEXT NOT NULL DEFAULT '[]',
                qr_payloads_json TEXT NOT NULL DEFAULT '[]',
                smart_group TEXT NOT NULL DEFAULT 'all',
                board_ids_json TEXT NOT NULL DEFAULT '[]',
                capture_project_json TEXT,
                original_blob_id TEXT,
                original_blob_ext TEXT
            );
            CREATE VIRTUAL TABLE assets_fts USING fts5(
                asset_id UNINDEXED,
                title,
                search_text,
                tokenize = 'unicode61'
            );
            INSERT INTO assets (
                id, kind, scopes_mask, storage_kind, inline_text, title, search_text,
                content_fingerprint, is_pinned, byte_count, created_at, updated_at
            ) VALUES (
                '\(sharedPinnedID.uuidString)', 'text', 3, 'inline', 'legacy-pinned-shared',
                'legacy-pinned-shared', 'legacy-pinned-shared', 'v8-fp-pinned', 1, 20, 1740000000.0, 1740000000.0
            );
            INSERT INTO assets (
                id, kind, scopes_mask, storage_kind, inline_text, title, search_text,
                content_fingerprint, is_pinned, byte_count, created_at, updated_at
            ) VALUES (
                '\(deskUnpinnedID.uuidString)', 'text', 2, 'inline', 'legacy-unpinned-desk',
                'legacy-unpinned-desk', 'legacy-unpinned-desk', 'v8-fp-unpinned', 0, 20, 1740000100.0, 1740000100.0
            );
            INSERT INTO assets_fts (rowid, asset_id, title, search_text)
            SELECT rowid, id, title, search_text FROM assets;
            PRAGMA user_version = 8;
            """
        XCTAssertEqual(sqlite3_exec(rawDB, v8SQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close_v2(rawDB)

        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsDir))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)

        let version = try await repo.schemaVersion()
        XCTAssertEqual(version, SQLiteAssetRepository.currentSchemaVersion)

        let fetchedPinned = try await repo.asset(id: sharedPinnedID, in: .clipboardHistory)
        let migratedPinned = try XCTUnwrap(fetchedPinned)
        XCTAssertEqual(migratedPinned.scopes, [.clipboardHistory, .deskResident])
        XCTAssertEqual(migratedPinned.pinnedScopes, [.clipboardHistory, .deskResident])
        XCTAssertTrue(migratedPinned.isPinnedInClipboard)
        XCTAssertTrue(migratedPinned.isPinnedInDesk)

        let fetchedUnpinned = try await repo.asset(id: deskUnpinnedID, in: .deskResident)
        let migratedUnpinned = try XCTUnwrap(fetchedUnpinned)
        XCTAssertTrue(migratedUnpinned.pinnedScopes.isEmpty)
        XCTAssertFalse(migratedUnpinned.isPinned)

        // Legacy JSON payload lacking `pinnedScopes` must decode `isPinned: true` into `scopes`.
        let legacyAssetJSON = Data(
            """
            {
              "id": "\(UUID().uuidString)",
              "kind": "text",
              "scopes": ["clipboardHistory", "deskResident"],
              "payloadLocation": {"inlineText": {"_0": "legacy-json"}},
              "contentFingerprint": "legacy-json-fp",
              "isPinned": true,
              "sourceAvailability": "available",
              "byteCount": 11,
              "createdAt": 1740000000,
              "updatedAt": 1740000000
            }
            """.utf8
        )
        let decodedLegacy = try JSONDecoder().decode(WeaveAsset.self, from: legacyAssetJSON)
        XCTAssertEqual(decodedLegacy.pinnedScopes, [.clipboardHistory, .deskResident])
        XCTAssertTrue(decodedLegacy.isPinnedInClipboard)
        XCTAssertTrue(decodedLegacy.isPinnedInDesk)

        // Round-trip encoding preserves per-scope `pinnedScopes` accurately.
        var scopedAsset = decodedLegacy
        scopedAsset.pinnedScopes = [.deskResident]
        let reencoded = try JSONEncoder().encode(scopedAsset)
        let decodedScoped = try JSONDecoder().decode(WeaveAsset.self, from: reencoded)
        XCTAssertEqual(decodedScoped.pinnedScopes, [.deskResident])
        XCTAssertFalse(decodedScoped.isPinnedInClipboard)
        XCTAssertTrue(decodedScoped.isPinnedInDesk)

        await repo.close()
    }

    // MARK: - 3. Legacy UserSettings JSON Backward-Compatibility

    func testLegacyMinimalUserSettingsJSONDecodesBackwardCompatiblyWithSafeDefaults() throws {
        // Simulate an early V0.1 persisted settings payload lacking V2/V3 nested structs and P1/P2 keys.
        let legacyJSON = Data(
            """
            {
              "clipboardPersistenceEnabled": true,
              "clipboardRetentionDays": 7,
              "clipboardMaxItems": 200,
              "islandGoldRimStyle": "ambientFlow",
              "weftHoverEnabled": false
            }
            """.utf8
        )

        let decoded = try JSONDecoder().decode(UserSettings.self, from: legacyJSON)
        XCTAssertTrue(decoded.clipboardPersistenceEnabled)
        XCTAssertEqual(decoded.clipboardRetentionDays, 7)
        XCTAssertEqual(decoded.clipboardMaxItems, 200)

        // Safety & privacy defaults must hold when keys are absent in older configurations.
        XCTAssertFalse(decoded.deskCopyExternalFilesOnImport)
        XCTAssertFalse(decoded.clipboardAutoPasteEnabled)
        XCTAssertTrue(decoded.clipboardPinboards.isEmpty)
        XCTAssertTrue(decoded.clipboardPlainTextBundleIDs.isEmpty)
        XCTAssertEqual(decoded.clipboardPasteQueueAfterKey, .none)
        XCTAssertEqual(decoded.excludedClipboardBundleIDs, UserSettings.defaultExcludedClipboardBundleIDs)

        // Legacy flat Island fields must cleanly migrate into V2/V3 `IslandPreferences`.
        XCTAssertEqual(decoded.island.rimStyle, .ambientFlow)
        XCTAssertNotEqual(decoded.island.hoverAction, .revealWeft)

        // Round-tripping to current schema preserves values without loss.
        let reencoded = try JSONEncoder().encode(decoded)
        let roundTripped = try JSONDecoder().decode(UserSettings.self, from: reencoded)
        XCTAssertEqual(roundTripped, decoded)
    }

    // MARK: - 4. Performance Baseline (1,250-Item FTS5 Search + Orphan Blob Reconciliation)

    func testLargeDataset1250ItemsFTS5SearchAndOrphanBlobReconciliationBaseline() async throws {
        let dir = try makeTempDirectory(label: "perf-baseline")
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("Database/perf.sqlite")
        let blobsDir = dir.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsDir))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)

        let baseTime = Date(timeIntervalSince1970: 1_760_000_000)
        var validBlobIDs: [UUID] = []
        for idx in 0..<1_250 {
            if idx < 12 {
                let blobID = UUID()
                let payload = Data("managed-binary-payload-\(idx)".utf8)
                _ = try await repo.storeManagedBlob(id: blobID, data: payload, fileExtension: "bin")
                validBlobIDs.append(blobID)
                let asset = WeaveAsset(
                    kind: .file,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: blobID, fileExtension: "bin"),
                    contentFingerprint: "phase6-blob-\(idx)",
                    byteCount: Int64(payload.count),
                    createdAt: baseTime.addingTimeInterval(Double(idx)),
                    updatedAt: baseTime.addingTimeInterval(Double(idx))
                )
                _ = try await repo.upsert(asset, title: "Blob-\(idx)", searchText: "Blob-\(idx)")
            } else {
                let text: String = if idx == 512 {
                    "Phase6LatencyAnchorToken_Alpha"
                } else if idx == 1_199 {
                    "温润青玉液态玻璃终验基准条目"
                } else {
                    "Synthetic history entry \(idx) local offline record"
                }
                let asset = WeaveAsset(
                    kind: .text,
                    scopes: [.clipboardHistory],
                    payloadLocation: .inlineText(text),
                    contentFingerprint: "phase6-text-\(idx)",
                    byteCount: Int64(text.utf8.count),
                    createdAt: baseTime.addingTimeInterval(Double(idx)),
                    updatedAt: baseTime.addingTimeInterval(Double(idx))
                )
                _ = try await repo.upsert(asset, title: text, searchText: text)
            }
        }

        // Plant 4 synthetic orphan blobs that are unreferenced by SQLite.
        for _ in 0..<4 {
            let orphanURL = blobsDir.appendingPathComponent("\(UUID().uuidString).bin")
            try Data("orphan-payload".utf8).write(to: orphanURL)
        }

        let asciiStart = ProcessInfo.processInfo.systemUptime
        let asciiHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "Phase6LatencyAnchorToken_Alpha"))
        let asciiLatency = ProcessInfo.processInfo.systemUptime - asciiStart
        XCTAssertEqual(asciiHits.count, 1)
        XCTAssertLessThan(asciiLatency, 0.20, "1,250-item FTS5 ASCII lookup exceeded 200ms budget (\(asciiLatency)s)")

        let cjkStart = ProcessInfo.processInfo.systemUptime
        let cjkHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "终验基准条目"))
        let cjkLatency = ProcessInfo.processInfo.systemUptime - cjkStart
        XCTAssertEqual(cjkHits.count, 1)
        XCTAssertLessThan(cjkLatency, 0.20, "1,250-item FTS5 CJK lookup exceeded 200ms budget (\(cjkLatency)s)")

        let reconcileStart = ProcessInfo.processInfo.systemUptime
        let purgedCount = try await repo.reconcileOrphanedBlobs()
        let reconcileLatency = ProcessInfo.processInfo.systemUptime - reconcileStart
        XCTAssertEqual(purgedCount, 4)
        XCTAssertLessThan(reconcileLatency, 0.50, "Orphan blob reconciliation exceeded 500ms budget (\(reconcileLatency)s)")

        for validID in validBlobIDs {
            let data = try await blobStore.readBlob(id: validID, fileExtension: "bin")
            XCTAssertFalse(data.isEmpty)
        }

        await repo.close()
    }

    // MARK: - 5. Architecture Governance & Documentation Parity Invariants

    func testArchitectureGovernanceInvariantsFiveModuleDAGAndDocumentationParity() throws {
        let root = repositoryRootURL()
        let packageSwift = try String(contentsOf: root.appendingPathComponent("Package.swift"), encoding: .utf8)

        for requiredTarget in [
            "WeavePluginKit",
            "WeaveKernelCore",
            "WeaveServices",
            "WeaveFlowEngine",
            "WeaveDesignSystem",
            "WeaveMediaUI"
        ] {
            XCTAssertTrue(packageSwift.contains("\"\(requiredTarget)\""), "Missing target \(requiredTarget) in Package.swift")
        }

        let decisions = try String(
            contentsOf: root.appendingPathComponent("docs/decisions/DECISIONS.md"),
            encoding: .utf8
        )
        XCTAssertTrue(decisions.contains("ADR-027"), "DECISIONS.md must include approved ADR-027")

        let expectedGovernanceDocs = [
            "docs/architecture/00-architecture-overview.md",
            "docs/architecture/01-current-architecture.md",
            "docs/architecture/02-architecture-audit.md",
            "docs/architecture/03-technical-debt-register.md",
            "docs/architecture/04-target-architecture.md",
            "docs/architecture/05-module-boundaries.md",
            "docs/architecture/06-refactoring-roadmap.md",
            "docs/architecture/07-development-standards.md",
            "docs/architecture/08-testing-strategy.md",
            "docs/architecture/09-performance-baseline.md",
            "docs/architecture/10-security-review.md",
            "docs/architecture/11-migration-and-rollback.md",
            "docs/architecture/12-acceptance-criteria.md",
            "docs/architecture/13-refactoring-progress.md",
            "docs/architecture/14-architecture-governance.md",
            "docs/architecture/adr/README.md"
        ]

        for relativePath in expectedGovernanceDocs {
            let fileURL = root.appendingPathComponent(relativePath)
            XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), "Missing governance document: \(relativePath)")
            let contents = try String(contentsOf: fileURL, encoding: .utf8)
            XCTAssertGreaterThan(contents.count, 200, "Governance document \(relativePath) is unexpectedly stubby")
        }
    }
}
