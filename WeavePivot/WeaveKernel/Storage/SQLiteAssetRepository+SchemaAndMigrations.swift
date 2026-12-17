import Foundation
import SQLite3
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension SQLiteAssetRepository {
    static func configurePragmas(on db: OpaquePointer, persistent: Bool) throws {
        var pragmas = [
            "PRAGMA foreign_keys = ON;",
            "PRAGMA busy_timeout = 5000;"
        ]
        if persistent {
            pragmas.insert("PRAGMA journal_mode = WAL;", at: 0)
            pragmas.insert("PRAGMA synchronous = NORMAL;", at: 1)
        }
        for sql in pragmas {
            var errMsg: UnsafeMutablePointer<CChar>?
            let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
            let msg = errMsg.map { String(cString: $0) } ?? ""
            sqlite3_free(errMsg)
            if rc != SQLITE_OK {
                throw SQLiteRepositoryError.executionFailed(rc, msg)
            }
        }
    }

    static func createSchema(on db: OpaquePointer) throws {
        let sql = """
            CREATE TABLE IF NOT EXISTS assets (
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
                pinyin_search TEXT,
                board_ids_json TEXT,
                pinned_scopes_mask INTEGER NOT NULL DEFAULT 0
            );
            CREATE INDEX IF NOT EXISTS idx_assets_order ON assets(is_pinned DESC, updated_at DESC);
            CREATE INDEX IF NOT EXISTS idx_assets_kind_order ON assets(kind, is_pinned DESC, updated_at DESC);
            CREATE INDEX IF NOT EXISTS idx_assets_scopes_order ON assets(scopes_mask, is_pinned DESC, updated_at DESC);
            CREATE VIRTUAL TABLE IF NOT EXISTS assets_fts USING fts5(
                asset_id UNINDEXED,
                title,
                search_text,
                tokenize = 'unicode61'
            );
            \(deskWorksetSchema)
            """
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        let msg = errMsg.map { String(cString: $0) } ?? ""
        sqlite3_free(errMsg)
        if rc != SQLITE_OK {
            throw SQLiteRepositoryError.executionFailed(rc, msg)
        }
    }

    static func checkedSchemaVersion(on db: OpaquePointer) throws -> Int32 {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, "PRAGMA user_version;", -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else { throw SQLiteRepositoryError.prepareFailed(rc, lastErrorMessage(db)) }
        defer { sqlite3_finalize(stmt) }
        let step = sqlite3_step(stmt)
        guard step == SQLITE_ROW else { throw SQLiteRepositoryError.executionFailed(step, lastErrorMessage(db)) }
        let version = sqlite3_column_int(stmt, 0)
        guard version >= 0, version <= currentSchemaVersion else {
            throw SQLiteRepositoryError.openFailed(SQLITE_SCHEMA, "Unsupported database version")
        }
        return version
    }

    static func migrateSchemaIfNeeded(
        on db: OpaquePointer,
        beforeCommit: (@Sendable () throws -> Void)? = nil
    ) throws {
        let version = try checkedSchemaVersion(on: db)
        try Task.checkCancellation()
        guard version < currentSchemaVersion else { return }

        try execStatic("BEGIN IMMEDIATE;", on: db)
        do {
            if version < 2 {
                // Smooth v1 -> v2 migration (`CLP-20`): add custom_alias and tags_json if missing.
                let existingColumns = try tableColumnNames("assets", on: db)
                if !existingColumns.contains("custom_alias") {
                    try execStatic("ALTER TABLE assets ADD COLUMN custom_alias TEXT;", on: db)
                }
                if !existingColumns.contains("tags_json") {
                    try execStatic("ALTER TABLE assets ADD COLUMN tags_json TEXT;", on: db)
                }
            }
            if version < 3 {
                // Smooth v2 -> v3 migration (`CAP-P0-03`): add non-destructive capture project columns if missing.
                let existingColumns = try tableColumnNames("assets", on: db)
                if !existingColumns.contains("capture_project_json") {
                    try execStatic("ALTER TABLE assets ADD COLUMN capture_project_json TEXT;", on: db)
                }
                if !existingColumns.contains("original_blob_id") {
                    try execStatic("ALTER TABLE assets ADD COLUMN original_blob_id TEXT;", on: db)
                }
                if !existingColumns.contains("original_blob_ext") {
                    try execStatic("ALTER TABLE assets ADD COLUMN original_blob_ext TEXT;", on: db)
                }
            }
            if version < 4 {
                // Smooth v3 -> v4 migration (`CLP-P0-01/02/04`): add multi-file bundle, QR payloads,
                // smart-group bitmask, and Pinyin index columns, then backfill existing rows once.
                let existingColumns = try tableColumnNames("assets", on: db)
                if !existingColumns.contains("bundled_file_paths_json") {
                    try execStatic("ALTER TABLE assets ADD COLUMN bundled_file_paths_json TEXT;", on: db)
                }
                if !existingColumns.contains("qr_payloads_json") {
                    try execStatic("ALTER TABLE assets ADD COLUMN qr_payloads_json TEXT;", on: db)
                }
                if !existingColumns.contains("smart_group_mask") {
                    try execStatic("ALTER TABLE assets ADD COLUMN smart_group_mask INTEGER NOT NULL DEFAULT 0;", on: db)
                }
                if !existingColumns.contains("pinyin_search") {
                    try execStatic("ALTER TABLE assets ADD COLUMN pinyin_search TEXT;", on: db)
                }
                try execStatic(
                    "CREATE INDEX IF NOT EXISTS idx_assets_scope_smart ON assets(scopes_mask, smart_group_mask, updated_at DESC);",
                    on: db
                )
                try backfillV4SmartGroupAndPinyinIndex(on: db)
            }
            if version < 5 {
                // Smooth v4 -> v5 migration (`CLP-P1-01`): add custom Pinboard membership column if missing.
                let existingColumns = try tableColumnNames("assets", on: db)
                if !existingColumns.contains("board_ids_json") {
                    try execStatic("ALTER TABLE assets ADD COLUMN board_ids_json TEXT;", on: db)
                }
            }
            if (4..<7).contains(version) {
                try backfillCodeGroup(on: db, includeHTMLText: version < 6)
            }
            if version < 8 {
                // Smooth v7 -> v8 migration (`P2-5`): align `assets_fts.rowid` with `assets.rowid`
                // so FTS updates/deletes use O(log N) rowid B-tree lookup instead of O(N) unindexed scans.
                try realignFTSRowidsStatic(on: db, insideTransaction: true)
            }
            if version < 9 {
                // Smooth v8 -> v9 migration: decouple pin state per retention scope (`pinned_scopes_mask`),
                // backfilling existing pinned rows across their current scopes so no pins are lost on upgrade.
                let existingColumns = try tableColumnNames("assets", on: db)
                if !existingColumns.contains("pinned_scopes_mask") {
                    try execStatic("ALTER TABLE assets ADD COLUMN pinned_scopes_mask INTEGER NOT NULL DEFAULT 0;", on: db)
                }
                try execStatic(
                    "UPDATE assets SET pinned_scopes_mask = scopes_mask WHERE is_pinned != 0 AND pinned_scopes_mask = 0;",
                    on: db
                )
            }
            try beforeCommit?()
            try execStatic("PRAGMA user_version = \(currentSchemaVersion);", on: db)
            try execStatic("COMMIT;", on: db)
        } catch {
            Self.rollbackStaticTransaction(on: db, operation: "migrateSchema.rollback")
            throw error
        }
    }

    // v6 added HTML text and initial source file matching. v7 extends the source file registry.
    private static func backfillCodeGroup(on db: OpaquePointer, includeHTMLText: Bool) throws {
        let codeBit = AssetSmartGroupMask.code
        let textCandidate = includeHTMLText
            ? "OR (kind = 'text' AND storage_kind IN ('inline', 'blob') AND inline_text IS NOT NULL)"
            : ""
        var candidates: OpaquePointer?
        let selectSQL = """
            SELECT id, kind, inline_text, last_known_path, bundled_file_paths_json
            FROM assets
            WHERE (smart_group_mask & \(codeBit)) = 0
              AND ((kind = 'file' AND storage_kind = 'external')
                   \(textCandidate));
            """
        let selectResult = sqlite3_prepare_v2(db, selectSQL, -1, &candidates, nil)
        guard selectResult == SQLITE_OK, let candidates else {
            throw SQLiteRepositoryError.prepareFailed(selectResult, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(candidates) }

        var matchedIDs: [String] = []
        var result = sqlite3_step(candidates)
        while result == SQLITE_ROW {
            try Task.checkCancellation()
            if let id = columnText(at: 0, in: candidates) {
                let matches: Bool
                if columnText(at: 1, in: candidates) == AssetKind.file.rawValue {
                    let paths = WeaveAsset.normalizedOrderedPaths(decodeStringListJSON(columnText(at: 4, in: candidates)))
                    let path = columnText(at: 3, in: candidates) ?? ""
                    matches = paths.count <= 1 && SourceCodeLanguage.infer(fromPath: path) != nil
                } else {
                    matches = AssetSmartGroupMask.looksLikeHTMLSource(columnText(at: 2, in: candidates) ?? "")
                }
                if matches { matchedIDs.append(id) }
            }
            result = sqlite3_step(candidates)
        }
        guard result == SQLITE_DONE else {
            throw SQLiteRepositoryError.executionFailed(result, lastErrorMessage(db))
        }

        var update: OpaquePointer?
        let updateSQL = "UPDATE assets SET smart_group_mask = smart_group_mask | \(codeBit) WHERE id = ?;"
        let updateResult = sqlite3_prepare_v2(db, updateSQL, -1, &update, nil)
        guard updateResult == SQLITE_OK, let update else {
            throw SQLiteRepositoryError.prepareFailed(updateResult, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(update) }
        for id in matchedIDs {
            try Task.checkCancellation()
            sqlite3_reset(update)
            let bindResult = id.withCString { sqlite3_bind_text(update, 1, $0, -1, Self.sqliteTransientDestructor) }
            guard bindResult == SQLITE_OK else {
                throw SQLiteRepositoryError.executionFailed(bindResult, lastErrorMessage(db))
            }
            let step = sqlite3_step(update)
            guard step == SQLITE_DONE else {
                throw SQLiteRepositoryError.executionFailed(step, lastErrorMessage(db))
            }
        }
    }

    private static func backfillV4SmartGroupAndPinyinIndex(on db: OpaquePointer) throws {
        var selectStmt: OpaquePointer?
        let selectSQL = """
            SELECT id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, NULL AS board_ids_json, title, search_text
            FROM assets;
            """
        let rc = sqlite3_prepare_v2(db, selectSQL, -1, &selectStmt, nil)
        guard rc == SQLITE_OK, let selectStmt else {
            throw SQLiteRepositoryError.prepareFailed(rc, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(selectStmt) }

        struct RowUpdate {
            let id: String
            let title: String
            let searchText: String
            let smartMask: Int
            let pinyin: String?
        }
        var updates: [RowUpdate] = []
        while true {
            try Task.checkCancellation()
            let step = sqlite3_step(selectStmt)
            if step == SQLITE_ROW {
                let asset = try decodeAsset(from: selectStmt, pinnedScopesColumnIndex: nil)
                let title = columnText(at: 21, in: selectStmt) ?? asset.preferredDisplayTitle
                let searchText = columnText(at: 22, in: selectStmt) ?? asset.defaultSearchableText
                let mask = AssetSmartGroupMask.compute(for: asset)
                let pinyin = computePinyinSearch(title: title, searchText: searchText)
                updates.append(RowUpdate(
                    id: asset.id.uuidString,
                    title: title,
                    searchText: searchText,
                    smartMask: mask,
                    pinyin: pinyin
                ))
            } else if step == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(step, lastErrorMessage(db))
            }
        }
        guard !updates.isEmpty else { return }

        var updateStmt: OpaquePointer?
        let uRC = sqlite3_prepare_v2(
            db,
            "UPDATE assets SET smart_group_mask = ?, pinyin_search = ? WHERE id = ?;",
            -1,
            &updateStmt,
            nil
        )
        guard uRC == SQLITE_OK, let updateStmt else {
            throw SQLiteRepositoryError.prepareFailed(uRC, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(updateStmt) }

        var delFTS: OpaquePointer?
        let dRC = sqlite3_prepare_v2(db, "DELETE FROM assets_fts WHERE rowid = (SELECT rowid FROM assets WHERE id = ?);", -1, &delFTS, nil)
        guard dRC == SQLITE_OK, let delFTS else {
            throw SQLiteRepositoryError.prepareFailed(dRC, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(delFTS) }

        var insFTS: OpaquePointer?
        let iRC = sqlite3_prepare_v2(
            db,
            "INSERT INTO assets_fts (rowid, asset_id, title, search_text) SELECT rowid, ?, ?, ? FROM assets WHERE id = ?;",
            -1,
            &insFTS,
            nil
        )
        guard iRC == SQLITE_OK, let insFTS else {
            throw SQLiteRepositoryError.prepareFailed(iRC, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(insFTS) }

        for row in updates {
            try Task.checkCancellation()
            sqlite3_reset(updateStmt)
            sqlite3_clear_bindings(updateStmt)
            sqlite3_bind_int64(updateStmt, 1, Int64(row.smartMask))
            if let pinyin = row.pinyin {
                _ = pinyin.withCString { ptr in
                    sqlite3_bind_text64(updateStmt, 2, ptr, UInt64(pinyin.utf8.count), Self.sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
            } else {
                sqlite3_bind_null(updateStmt, 2)
            }
            _ = row.id.withCString { ptr in
                sqlite3_bind_text64(updateStmt, 3, ptr, UInt64(row.id.utf8.count), Self.sqliteTransientDestructor, UInt8(SQLITE_UTF8))
            }
            guard sqlite3_step(updateStmt) == SQLITE_DONE else {
                throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), lastErrorMessage(db))
            }

            if let pinyin = row.pinyin, !pinyin.isEmpty {
                sqlite3_reset(delFTS)
                sqlite3_clear_bindings(delFTS)
                _ = row.id.withCString { ptr in
                    sqlite3_bind_text64(delFTS, 1, ptr, UInt64(row.id.utf8.count), Self.sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
                guard sqlite3_step(delFTS) == SQLITE_DONE else {
                    throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), lastErrorMessage(db))
                }

                let combinedSearch = "\(row.searchText)\n\(pinyin)"
                sqlite3_reset(insFTS)
                sqlite3_clear_bindings(insFTS)
                _ = row.id.withCString { ptr in
                    sqlite3_bind_text64(insFTS, 1, ptr, UInt64(row.id.utf8.count), Self.sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
                _ = row.title.withCString { ptr in
                    sqlite3_bind_text64(insFTS, 2, ptr, UInt64(row.title.utf8.count), Self.sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
                _ = combinedSearch.withCString { ptr in
                    sqlite3_bind_text64(insFTS, 3, ptr, UInt64(combinedSearch.utf8.count), Self.sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
                _ = row.id.withCString { ptr in
                    sqlite3_bind_text64(insFTS, 4, ptr, UInt64(row.id.utf8.count), Self.sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
                guard sqlite3_step(insFTS) == SQLITE_DONE else {
                    throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), lastErrorMessage(db))
                }
            }
        }
    }

    /// Rebuilds `assets_fts` with explicit `rowid = assets.rowid` whenever counts or rowid alignment drift
    /// (for example on v7 -> v8 migration or immediately after `VACUUM`, which renumbers implicit rowids).
    @discardableResult
    nonisolated static func realignFTSRowidsStatic(
        on db: OpaquePointer,
        insideTransaction: Bool
    ) throws -> Bool {
        let assetCount = try scalarCountStatic("SELECT COUNT(*) FROM assets;", on: db)
        let ftsCount = try scalarCountStatic("SELECT COUNT(*) FROM assets_fts;", on: db)
        let alignedCount = try scalarCountStatic(
            "SELECT COUNT(*) FROM assets a INNER JOIN assets_fts f ON a.rowid = f.rowid AND a.id = f.asset_id;",
            on: db
        )
        if assetCount == ftsCount && assetCount == alignedCount {
            return false
        }
        if !insideTransaction {
            try execStatic("BEGIN IMMEDIATE;", on: db)
        }
        do {
            try execStatic("DELETE FROM assets_fts;", on: db)
            try execStatic(
                """
                INSERT INTO assets_fts(rowid, asset_id, title, search_text)
                SELECT rowid, id, title,
                       CASE WHEN pinyin_search IS NOT NULL AND pinyin_search != ''
                            THEN search_text || char(10) || pinyin_search
                            ELSE search_text END
                FROM assets;
                """,
                on: db
            )
            if !insideTransaction {
                try execStatic("COMMIT;", on: db)
            }
            return true
        } catch {
            if !insideTransaction {
                rollbackStaticTransaction(on: db, operation: "realignFTSRowids.rollback")
            }
            throw error
        }
    }

    private nonisolated static func scalarCountStatic(_ sql: String, on db: OpaquePointer) throws -> Int64 {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else {
            throw SQLiteRepositoryError.prepareFailed(rc, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), lastErrorMessage(db))
        }
        return sqlite3_column_int64(stmt, 0)
    }

    private static func rollbackStaticTransaction(on db: OpaquePointer, operation: String) {
        WeaveBoundaryDiagnostics.run(domain: .sqlite, operation: operation) {
            try execStatic("ROLLBACK;", on: db)
        }
    }

    private static func execStatic(_ sql: String, on db: OpaquePointer) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        let msg = errMsg.map { String(cString: $0) } ?? ""
        sqlite3_free(errMsg)
        if rc != SQLITE_OK {
            throw SQLiteRepositoryError.executionFailed(rc, msg)
        }
    }

    private static func tableColumnNames(_ table: String, on db: OpaquePointer) throws -> Set<String> {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, "PRAGMA table_info(\(table));", -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else {
            throw SQLiteRepositoryError.prepareFailed(rc, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        var names = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let name = columnText(at: 1, in: stmt) {
                names.insert(name)
            }
        }
        return names
    }
}
