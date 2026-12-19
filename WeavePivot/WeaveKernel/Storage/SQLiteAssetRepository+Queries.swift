import Foundation
import SQLite3
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension SQLiteAssetRepository {
    public func asset(id: UUID, in scope: RetentionScope? = nil) async throws -> WeaveAsset? {
        let db = try await openHandle()
        guard let asset = try fetchByID(id, on: db),
              scope.map(asset.scopes.contains) ?? true else {
            return nil
        }
        return asset
    }

    public func asset(contentFingerprint: String) async throws -> WeaveAsset? {
        let db = try await openHandle()
        return try fetchByFingerprint(contentFingerprint, on: db)
    }

    public func query(_ filter: AssetQuery) async throws -> [WeaveAsset] {
        try await query(filter, excludingPinned: false)
    }

    public func clipboardBackupCandidates(pinnedOrBoardedOnly: Bool, limit: Int) async throws -> [WeaveAsset] {
        try await query(
            AssetQuery(scope: .clipboardHistory, limit: limit), excludingPinned: false,
            pinnedOrBoardedOnly: pinnedOrBoardedOnly
        )
    }

    public func overlayInventory(in scope: RetentionScope, limit: Int) async throws -> [WeaveAsset] {
        let loose = try await query(AssetQuery(scope: scope, limit: limit), excludingPinned: true)
        let pinned = try await query(AssetQuery(scope: scope, pinnedOnly: true, limit: limit), excludingPinned: false)
        return loose + pinned
    }

    /// Pages use the last row's stable sort keys, so inserting a newer item cannot shift the next page.
    public func queryPage(
        _ filter: AssetQuery,
        after cursor: WeaveAsset? = nil,
        reversed: Bool = false,
        externalReferencesOnly: Bool = false,
        sourceAvailability: SourceAvailability? = nil,
        includingSubstrings: Bool = false
    ) async throws -> [WeaveAsset] {
        try await query(filter, excludingPinned: false, after: cursor, reversed: reversed,
                        externalReferencesOnly: externalReferencesOnly, sourceAvailability: sourceAvailability,
                        includingSubstrings: includingSubstrings)
    }

    func query(
        _ filter: AssetQuery, excludingPinned: Bool, after cursor: WeaveAsset? = nil,
        reversed: Bool = false, externalReferencesOnly: Bool = false,
        sourceAvailability: SourceAvailability? = nil, includingSubstrings: Bool = false,
        pinnedOrBoardedOnly: Bool = false
    ) async throws -> [WeaveAsset] {
        let db = try await openHandle()
        var clauses: [String] = []
        enum BindValue {
            case text(String)
            case int(Int64)
            case double(Double)
        }
        var bindings: [BindValue] = []

        let pinExpr: String
        let cursorPinned: Bool?
        if let scope = filter.scope {
            let bit = Self.scopeBit(for: scope)
            pinExpr = "((a.pinned_scopes_mask & \(bit)) != 0)"
            cursorPinned = cursor?.isPinned(in: scope)
        } else {
            pinExpr = "(a.pinned_scopes_mask != 0)"
            cursorPinned = cursor?.isPinned
        }

        if externalReferencesOnly { clauses.append("a.storage_kind = 'external'") }
        if let sourceAvailability {
            clauses.append("a.source_availability = ?")
            bindings.append(.text(sourceAvailability.rawValue))
        }
        if let cursor, let cursorPinned {
            // The UUID tiebreaker has the opposite direction to pin and time.
            let next = reversed ? ">" : "<"
            let nextID = reversed ? "<" : ">"
            clauses.append("""
                (\(pinExpr) \(next) ? OR (\(pinExpr) = ? AND
                 (a.updated_at \(next) ? OR (a.updated_at = ? AND a.id \(nextID) ?))))
                """)
            let pinned: BindValue = .int(cursorPinned ? 1 : 0)
            let time: BindValue = .double(cursor.updatedAt.timeIntervalSince1970)
            bindings += [pinned, pinned, time, time, .text(cursor.id.uuidString)]
        }
        if let scope = filter.scope {
            let bit = Self.scopeBit(for: scope)
            clauses.append("(a.scopes_mask & ?) != 0")
            bindings.append(.int(Int64(bit)))
        }
        if let kind = filter.kind {
            clauses.append("a.kind = ?")
            bindings.append(.text(kind.rawValue))
        }
        if let sourceBundleID = filter.sourceBundleID, !sourceBundleID.isEmpty {
            clauses.append("a.source_bundle_id = ?")
            bindings.append(.text(sourceBundleID))
        }
        if pinnedOrBoardedOnly {
            clauses.append("(\(pinExpr) OR (a.board_ids_json IS NOT NULL AND a.board_ids_json != '[]'))")
        }
        if filter.pinnedOnly {
            clauses.append(pinExpr)
        } else if excludingPinned {
            clauses.append("NOT \(pinExpr)")
        }
        if let prefix = filter.contentFingerprintPrefix {
            clauses.append("instr(a.content_fingerprint, ?) = 1")
            bindings.append(.text(prefix))
        }
        if let smartBit = filter.smartGroupBit, smartBit != 0 {
            clauses.append("(a.smart_group_mask & ?) != 0")
            bindings.append(.int(Int64(smartBit)))
        }
        if let updatedSince = filter.updatedSince {
            clauses.append("a.updated_at >= ?")
            bindings.append(.double(updatedSince.timeIntervalSince1970))
        }
        let requiredTags = filter.effectiveTags
        if !requiredTags.isEmpty {
            clauses.append("a.tags_json IS NOT NULL")
            for requiredTag in requiredTags {
                clauses.append("EXISTS (SELECT 1 FROM json_each(a.tags_json) WHERE LOWER(value) = LOWER(?))")
                bindings.append(.text(requiredTag))
            }
        }
        if let boardID = filter.boardID {
            clauses.append("a.board_ids_json IS NOT NULL AND EXISTS (SELECT 1 FROM json_each(a.board_ids_json) WHERE LOWER(value) = LOWER(?))")
            bindings.append(.text(boardID.uuidString))
        }

        let trimmedQuery = filter.searchText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedQuery.isEmpty {
            let escapedLike = "%" + Self.escapeLike(trimmedQuery) + "%"
            if !includingSubstrings, Self.isPureASCIITokenQuery(trimmedQuery),
               let ftsQuery = Self.buildFTSMatchExpression(for: trimmedQuery) {
                clauses.append("a.rowid IN (SELECT rowid FROM assets_fts WHERE assets_fts MATCH ?)")
                bindings.append(.text(ftsQuery))
            } else if Self.isPureTokenOrWhitespaceQuery(trimmedQuery),
                      let ftsQuery = Self.buildFTSMatchExpression(for: trimmedQuery) {
                clauses.append(
                    """
                    (a.rowid IN (SELECT rowid FROM assets_fts WHERE assets_fts MATCH ?)
                     OR LOWER(a.title) LIKE LOWER(?) ESCAPE '\\'
                     OR LOWER(a.search_text) LIKE LOWER(?) ESCAPE '\\')
                    """
                )
                bindings.append(.text(ftsQuery))
                bindings.append(.text(escapedLike))
                bindings.append(.text(escapedLike))
            } else {
                clauses.append(
                    """
                    (LOWER(a.title) LIKE LOWER(?) ESCAPE '\\'
                     OR LOWER(a.search_text) LIKE LOWER(?) ESCAPE '\\'
                     OR (a.pinyin_search IS NOT NULL AND LOWER(a.pinyin_search) LIKE LOWER(?) ESCAPE '\\')
                     OR (a.source_bundle_id IS NOT NULL AND LOWER(a.source_bundle_id) LIKE LOWER(?) ESCAPE '\\'))
                    """
                )
                bindings.append(.text(escapedLike))
                bindings.append(.text(escapedLike))
                bindings.append(.text(escapedLike))
                bindings.append(.text(escapedLike))
            }
        }

        let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        let limitClause = filter.limit.map { _ in "LIMIT ?" } ?? ""
        let order = reversed
            ? "\(pinExpr) ASC, a.updated_at ASC, a.id DESC"
            : "\(pinExpr) DESC, a.updated_at DESC, a.id ASC"
        let sql = """
            SELECT a.id, a.kind, a.scopes_mask, a.storage_kind, a.inline_text, a.blob_id, a.blob_ext,
                   a.bookmark_data, a.last_known_path, a.content_fingerprint, a.source_bundle_id,
                   a.is_pinned, a.source_availability, a.byte_count, a.created_at, a.updated_at,
                   a.custom_alias, a.tags_json, a.bundled_file_paths_json, a.qr_payloads_json, a.board_ids_json,
                   a.pinned_scopes_mask
            FROM assets a
            \(whereClause)
            ORDER BY \(order)
            \(limitClause);
            """

        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }

        var paramIndex: Int32 = 1
        for value in bindings {
            switch value {
            case .text(let s): bindText(s, at: paramIndex, in: stmt)
            case .int(let n): bindInt64(n, at: paramIndex, in: stmt)
            case .double(let d): bindDouble(d, at: paramIndex, in: stmt)
            }
            paramIndex += 1
        }
        if let limit = filter.limit {
            bindInt64(Int64(max(0, limit)), at: paramIndex, in: stmt)
        }

        var results: [WeaveAsset] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                results.append(try Self.decodeAsset(from: stmt))
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return results
    }

    /// Reads `PRAGMA user_version` for schema migration & diagnostic inspection (`DATA-01`).
    public func schemaVersion() async throws -> Int32 {
        let db = try await openHandle()
        let stmt = try prepare("PRAGMA user_version;", on: db)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), Self.lastErrorMessage(db))
        }
        return Int32(sqlite3_column_int(stmt, 0))
    }

    /// Aggregates top recorded source application bundle IDs for filtering (`CLP-05`).
    public func distinctSourceBundleIDs(scope: RetentionScope, limit: Int = 12) async throws -> [SourceAppCount] {
        let db = try await openHandle()
        let sql = """
            SELECT source_bundle_id, COUNT(*) AS item_count
            FROM assets
            WHERE (scopes_mask & ?) != 0 AND source_bundle_id IS NOT NULL AND source_bundle_id != ''
            GROUP BY source_bundle_id
            ORDER BY item_count DESC, MAX(updated_at) DESC
            LIMIT ?;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 1, in: stmt)
        bindInt64(Int64(max(1, limit)), at: 2, in: stmt)

        var results: [SourceAppCount] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                if let bundleID = Self.columnText(at: 0, in: stmt), !bundleID.isEmpty {
                    results.append(SourceAppCount(bundleID: bundleID, count: Int(sqlite3_column_int64(stmt, 1))))
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return results
    }

    /// Aggregates per-Pinboard item counts via SQL `json_each` without decoding asset payloads (`CLP-P1-01`).
    public func boardCounts(scope: RetentionScope) async throws -> [UUID: Int] {
        let db = try await openHandle()
        let sql = """
            SELECT j.value, COUNT(*)
            FROM assets a, json_each(a.board_ids_json) j
            WHERE (a.scopes_mask & ?) != 0 AND a.board_ids_json IS NOT NULL
            GROUP BY j.value;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 1, in: stmt)

        var counts: [UUID: Int] = [:]
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                if let raw = Self.columnText(at: 0, in: stmt), let id = UUID(uuidString: raw) {
                    counts[id, default: 0] += Int(sqlite3_column_int64(stmt, 1))
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return counts
    }

    /// Returns distinct custom tags with usage counts currently attached to assets in `scope`,
    /// sorted by frequency descending then alphabetically (`CLP-20`).
    public func distinctTagCounts(scope: RetentionScope, limit: Int = 24) async throws -> [AssetTagCount] {
        let db = try await openHandle()
        let sql = "SELECT tags_json FROM assets WHERE (scopes_mask & ?) != 0 AND tags_json IS NOT NULL;"
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 1, in: stmt)

        var counts: [String: (label: String, count: Int)] = [:]
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                if let raw = Self.columnText(at: 0, in: stmt) {
                    for tag in Self.decodeTagsJSON(raw) {
                        let key = tag.lowercased()
                        if var entry = counts[key] {
                            entry.count += 1
                            counts[key] = entry
                        } else {
                            counts[key] = (label: tag, count: 1)
                        }
                    }
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return counts.values
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
            }
            .prefix(max(0, limit))
            .map { AssetTagCount(tag: $0.label, count: $0.count) }
    }

    /// Returns distinct custom tags currently attached to assets in `scope`, sorted by frequency (`CLP-20`).
    public func distinctTags(scope: RetentionScope, limit: Int = 24) async throws -> [String] {
        try await distinctTagCounts(scope: scope, limit: limit).map(\.tag)
    }

    /// Aggregates per-kind and pinned counts via SQL `GROUP BY` without decoding payloads.
    public func summaryCounts(scope: RetentionScope) async throws -> AssetScopeSummary {
        let db = try await openHandle()
        let sql = """
            SELECT kind, ((pinned_scopes_mask & ?1) != 0) AS scope_pinned, COUNT(*)
            FROM assets
            WHERE (scopes_mask & ?1) != 0
            GROUP BY kind, scope_pinned;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 1, in: stmt)

        var total = 0
        var pinned = 0
        var byKind: [AssetKind: Int] = [:]
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                let count = Int(sqlite3_column_int64(stmt, 2))
                total += count
                if sqlite3_column_int64(stmt, 1) != 0 {
                    pinned += count
                }
                if let rawKind = Self.columnText(at: 0, in: stmt),
                   let kind = AssetKind(rawValue: rawKind) {
                    byKind[kind, default: 0] += count
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return AssetScopeSummary(totalCount: total, pinnedCount: pinned, countsByKind: byKind)
    }

    /// Aggregates smart-group counts (`today`, `code`, `color`, `link`, `email`) in a single SQL pass
    /// without decoding asset payloads (`CLP-P0-02`).
    public func smartGroupCounts(
        scope: RetentionScope,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async throws -> AssetSmartGroupCounts {
        let db = try await openHandle()
        let startOfToday = calendar.startOfDay(for: now).timeIntervalSince1970
        let endOfToday = (calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            ?? calendar.startOfDay(for: now).addingTimeInterval(86_400)).timeIntervalSince1970
        let sql = """
            SELECT
                COALESCE(SUM(CASE WHEN updated_at >= ? AND updated_at < ? THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN (smart_group_mask & ?) != 0 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN (smart_group_mask & ?) != 0 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN (smart_group_mask & ?) != 0 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN (smart_group_mask & ?) != 0 THEN 1 ELSE 0 END), 0)
            FROM assets
            WHERE (scopes_mask & ?) != 0;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindDouble(startOfToday, at: 1, in: stmt)
        bindDouble(endOfToday, at: 2, in: stmt)
        bindInt64(Int64(AssetSmartGroupMask.code), at: 3, in: stmt)
        bindInt64(Int64(AssetSmartGroupMask.color), at: 4, in: stmt)
        bindInt64(Int64(AssetSmartGroupMask.link), at: 5, in: stmt)
        bindInt64(Int64(AssetSmartGroupMask.email), at: 6, in: stmt)
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 7, in: stmt)

        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), Self.lastErrorMessage(db))
        }
        return AssetSmartGroupCounts(
            today: Int(sqlite3_column_int64(stmt, 0)),
            code: Int(sqlite3_column_int64(stmt, 1)),
            color: Int(sqlite3_column_int64(stmt, 2)),
            link: Int(sqlite3_column_int64(stmt, 3)),
            email: Int(sqlite3_column_int64(stmt, 4))
        )
    }

    /// Fetches non-destructive capture project metadata for a managed image asset (`CAP-P0-03`).
    public func fetchCaptureProject(id: UUID) async throws -> CaptureProjectRecord? {
        let db = try await openHandle()
        return try fetchCaptureProjectRow(id: id, on: db)
    }

    func fetchCaptureProjectRow(id: UUID, on db: OpaquePointer) throws -> CaptureProjectRecord? {
        let sql = """
            SELECT blob_id, blob_ext, original_blob_id, original_blob_ext, capture_project_json
            FROM assets
            WHERE id = ? AND storage_kind = 'blob'
            LIMIT 1;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(id.uuidString, at: 1, in: stmt)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_DONE { return nil }
        guard rc == SQLITE_ROW else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
        guard let currentBlobStr = Self.columnText(at: 0, in: stmt),
              let currentBlobID = UUID(uuidString: currentBlobStr) else {
            return nil
        }
        let currentExt = Self.columnText(at: 1, in: stmt) ?? "png"
        let origBlobID = Self.columnText(at: 2, in: stmt).flatMap(UUID.init(uuidString:)) ?? currentBlobID
        let origExt = Self.columnText(at: 3, in: stmt) ?? currentExt
        let projectJSON = Self.columnText(at: 4, in: stmt)
        return CaptureProjectRecord(
            assetID: id,
            currentBlobID: currentBlobID,
            currentBlobExtension: currentExt,
            originalBlobID: origBlobID,
            originalBlobExtension: origExt,
            projectJSON: projectJSON
        )
    }

    func fetchStoredTitle(id: UUID, on db: OpaquePointer) throws -> String? {
        try fetchIndexedFields(id: id, includingSearch: false, on: db)?.title
    }

    func fetchIndexedFields(id: UUID, includingSearch: Bool = true, on db: OpaquePointer) throws -> (title: String, search: String)? {
        let columns = includingSearch ? "title, search_text" : "title, NULL"
        let stmt = try prepare("SELECT \(columns) FROM assets WHERE id = ? LIMIT 1;", on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(id.uuidString, at: 1, in: stmt)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW {
            return (Self.columnText(at: 0, in: stmt) ?? "", Self.columnText(at: 1, in: stmt) ?? "")
        } else if rc == SQLITE_DONE {
            return nil
        } else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
    }

    static func preservedDescriptiveTitle(storedTitle: String?, asset: WeaveAsset) -> String? {
        guard let candidate = storedTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !candidate.isEmpty else {
            return nil
        }
        if let alias = asset.customAlias?.trimmingCharacters(in: .whitespacesAndNewlines),
           !alias.isEmpty,
           candidate == alias {
            return nil
        }
        if candidate == asset.defaultDisplayTitle {
            return nil
        }
        return candidate
    }

    static func indexedFields(
        for asset: WeaveAsset,
        fallbackTitle: String? = nil,
        supplementalSearchText: String? = nil
    ) -> (title: String, searchText: String) {
        let effectiveTitle: String
        if let alias = asset.customAlias, !alias.isEmpty {
            effectiveTitle = alias
        } else if let fallbackTitle, !fallbackTitle.isEmpty {
            effectiveTitle = fallbackTitle
        } else {
            effectiveTitle = asset.defaultDisplayTitle
        }

        let baseSearch = asset.defaultSearchableText
        var extraParts: [String] = []
        if let supplemental = supplementalSearchText {
            for line in supplemental.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty,
                      !baseSearch.localizedCaseInsensitiveContains(trimmed),
                      !extraParts.contains(where: { $0.localizedCaseInsensitiveContains(trimmed) }) else {
                    continue
                }
                extraParts.append(trimmed)
            }
        }
        if !extraParts.isEmpty {
            return (effectiveTitle, ([baseSearch] + extraParts).joined(separator: "\n"))
        }
        return (effectiveTitle, baseSearch)
    }

    static func computePinyinSearch(title: String, searchText: String) -> String? {
        let combined = title.isEmpty ? searchText : "\(title)\n\(searchText)"
        return AssetPinyinIndex.searchString(for: combined)
    }

    func upsertFTSEntry(
        id: UUID,
        title: String,
        searchText: String,
        pinyinSearch: String? = nil,
        on db: OpaquePointer
    ) throws {
        let rowidStmt = try prepare("SELECT rowid FROM assets WHERE id = ? LIMIT 1;", on: db)
        defer { sqlite3_finalize(rowidStmt) }
        bindText(id.uuidString, at: 1, in: rowidStmt)
        let rowidRC = sqlite3_step(rowidStmt)
        guard rowidRC == SQLITE_ROW else {
            if rowidRC == SQLITE_DONE { return }
            throw SQLiteRepositoryError.executionFailed(rowidRC, Self.lastErrorMessage(db))
        }
        let assetRowID = sqlite3_column_int64(rowidStmt, 0)

        let del = try prepare("DELETE FROM assets_fts WHERE rowid = ?;", on: db)
        defer { sqlite3_finalize(del) }
        bindInt64(assetRowID, at: 1, in: del)
        try stepDone(del, on: db)

        let ftsBody: String
        if let pinyinSearch, !pinyinSearch.isEmpty {
            ftsBody = "\(searchText)\n\(pinyinSearch)"
        } else {
            ftsBody = searchText
        }

        let ins = try prepare("INSERT INTO assets_fts (rowid, asset_id, title, search_text) VALUES (?, ?, ?, ?);", on: db)
        defer { sqlite3_finalize(ins) }
        bindInt64(assetRowID, at: 1, in: ins)
        bindText(id.uuidString, at: 2, in: ins)
        bindText(title, at: 3, in: ins)
        bindText(ftsBody, at: 4, in: ins)
        try stepDone(ins, on: db)
    }

    func fetchByID(_ id: UUID, on db: OpaquePointer) throws -> WeaveAsset? {
        let sql = """
            SELECT id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, board_ids_json,
                   pinned_scopes_mask
            FROM assets WHERE id = ? LIMIT 1;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(id.uuidString, at: 1, in: stmt)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW {
            return try Self.decodeAsset(from: stmt)
        } else if rc == SQLITE_DONE {
            return nil
        } else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
    }

    func fetchByFingerprint(_ fingerprint: String, on db: OpaquePointer) throws -> WeaveAsset? {
        let sql = """
            SELECT id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, board_ids_json,
                   pinned_scopes_mask
            FROM assets WHERE content_fingerprint = ? LIMIT 1;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(fingerprint, at: 1, in: stmt)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW {
            return try Self.decodeAsset(from: stmt)
        } else if rc == SQLITE_DONE {
            return nil
        } else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
    }

    static func decodeAsset(
        from stmt: OpaquePointer,
        pinnedScopesColumnIndex: Int32? = 21
    ) throws -> WeaveAsset {
        guard let idStr = columnText(at: 0, in: stmt),
              let id = UUID(uuidString: idStr),
              let kindRaw = columnText(at: 1, in: stmt),
              let kind = AssetKind(rawValue: kindRaw),
              let storageKind = columnText(at: 3, in: stmt),
              let fingerprint = columnText(at: 9, in: stmt),
              let availRaw = columnText(at: 12, in: stmt),
              let availability = SourceAvailability(rawValue: availRaw) else {
            throw SQLiteRepositoryError.corruptRecord("Missing required columns")
        }

        let scopesMask = Int(sqlite3_column_int64(stmt, 2))
        let scopes = decodeScopes(scopesMask)

        let payload: PayloadStorageLocation
        var companionPlainText: String? = nil
        switch storageKind {
        case "inline":
            payload = .inlineText(columnText(at: 4, in: stmt) ?? "")
        case "blob":
            guard let blobStr = columnText(at: 5, in: stmt),
                  let blobID = UUID(uuidString: blobStr) else {
                throw SQLiteRepositoryError.corruptRecord("Invalid blob_id")
            }
            companionPlainText = columnText(at: 4, in: stmt)
            payload = .managedBlob(blobID: blobID, fileExtension: columnText(at: 6, in: stmt) ?? "bin")
        case "external":
            let bookmark = columnBlob(at: 7, in: stmt) ?? Data()
            let lastPath = columnText(at: 8, in: stmt) ?? ""
            payload = .externalReference(bookmarkData: bookmark, lastKnownPath: lastPath)
        default:
            throw SQLiteRepositoryError.corruptRecord("Unknown storage_kind \(storageKind)")
        }

        let customAlias = columnText(at: 16, in: stmt)
        let tags = decodeTagsJSON(columnText(at: 17, in: stmt))
        let bundledFilePaths = decodeStringListJSON(columnText(at: 18, in: stmt))
        let detectedQRPayloads = decodeStringListJSON(columnText(at: 19, in: stmt))
        let boardIDs = decodeUUIDListJSON(columnText(at: 20, in: stmt))
        let legacyPinned = sqlite3_column_int64(stmt, 11) != 0
        let pinnedScopes: Set<RetentionScope>
        if let pinnedCol = pinnedScopesColumnIndex {
            let pinnedMask = Int(sqlite3_column_int64(stmt, pinnedCol))
            pinnedScopes = decodeScopes(pinnedMask).intersection(scopes)
        } else {
            pinnedScopes = legacyPinned ? scopes : []
        }

        return WeaveAsset(
            id: id,
            kind: kind,
            scopes: scopes,
            payloadLocation: payload,
            plainText: companionPlainText,
            contentFingerprint: fingerprint,
            sourceBundleID: columnText(at: 10, in: stmt),
            isPinned: legacyPinned,
            pinnedScopes: pinnedScopes,
            sourceAvailability: availability,
            byteCount: sqlite3_column_int64(stmt, 13),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 14)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 15)),
            customAlias: customAlias,
            tags: tags,
            bundledFilePaths: bundledFilePaths,
            detectedQRPayloads: detectedQRPayloads,
            boardIDs: boardIDs
        )
    }

    static func encodeUUIDListJSON(_ values: [UUID]) -> String? {
        let normalized = WeaveAsset.normalizedBoardIDs(values)
        guard !normalized.isEmpty else { return nil }
        return encodeStringListJSON(normalized.map(\.uuidString))
    }

    static func decodeUUIDListJSON(_ raw: String?) -> [UUID] {
        WeaveAsset.normalizedBoardIDs(decodeStringListJSON(raw).compactMap(UUID.init(uuidString:)))
    }

    static func encodeStringListJSON(_ values: [String]) -> String? {
        guard !values.isEmpty,
              let data = WeaveBoundaryDiagnostics.run(
                domain: .sqlite,
                operation: "queries.encodeStringListJSON",
                { try JSONEncoder().encode(values) }
              ),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }

    static func decodeStringListJSON(_ raw: String?) -> [String] {
        guard let raw, let data = raw.data(using: .utf8),
              let decoded = WeaveBoundaryDiagnostics.run(
                domain: .sqlite,
                operation: "queries.decodeStringListJSON",
                { try JSONDecoder().decode([String].self, from: data) }
              ) else {
            return []
        }
        return decoded
    }

    static func encodeTagsJSON(_ tags: [String]) -> String? {
        let cleaned = WeaveAsset.normalizedTags(tags)
        guard !cleaned.isEmpty,
              let data = WeaveBoundaryDiagnostics.run(
                domain: .sqlite,
                operation: "queries.encodeTagsJSON",
                { try JSONEncoder().encode(cleaned) }
              ),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }

    static func decodeTagsJSON(_ raw: String?) -> [String] {
        guard let raw, let data = raw.data(using: .utf8),
              let decoded = WeaveBoundaryDiagnostics.run(
                domain: .sqlite,
                operation: "queries.decodeTagsJSON",
                { try JSONDecoder().decode([String].self, from: data) }
              ) else {
            return []
        }
        return WeaveAsset.normalizedTags(decoded)
    }
}
