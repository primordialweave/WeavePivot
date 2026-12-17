import Foundation
import SQLite3
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension SQLiteAssetRepository {
    public func remove(ids: Set<UUID>) async throws {
        _ = try await removeAssets(ids: ids, from: nil)
    }

    /// Removes one ownership scope and returns the assets that had no other scope left.
    public func remove(ids: Set<UUID>, from scope: RetentionScope) async throws -> [WeaveAsset] {
        try await removeAssets(ids: ids, from: scope)
    }

    private func removeAssets(
        ids: Set<UUID>,
        from scope: RetentionScope?,
        reportScopeRemovals: Bool = false,
        matching shouldRemove: (WeaveAsset) -> Bool = { _ in true }
    ) async throws -> [WeaveAsset] {
        guard !ids.isEmpty else { return [] }
        return try await withTrackedWrite {
            let db = try await openHandle()
            var deleted: [WeaveAsset] = []
            var deletedOriginalBlobs: [(UUID, String)] = []

            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                for id in ids {
                    guard let asset = try fetchByID(id, on: db), shouldRemove(asset) else { continue }
                    if let scope {
                        guard asset.scopes.contains(scope) else { continue }
                        let remainingScopes = asset.scopes.subtracting([scope])
                        if !remainingScopes.isEmpty {
                            let remainingPinned = asset.pinnedScopes.intersection(remainingScopes)
                            let update = try prepare(
                                "UPDATE assets SET scopes_mask = ?, pinned_scopes_mask = ?, is_pinned = ? WHERE id = ?;",
                                on: db
                            )
                            defer { sqlite3_finalize(update) }
                            bindInt64(Int64(Self.encodeScopes(remainingScopes)), at: 1, in: update)
                            bindInt64(Int64(Self.encodeScopes(remainingPinned)), at: 2, in: update)
                            bindInt64(remainingPinned.isEmpty ? 0 : 1, at: 3, in: update)
                            bindText(id.uuidString, at: 4, in: update)
                            try stepDone(update, on: db)
                            if reportScopeRemovals { deleted.append(asset) }
                            continue
                        }
                    }

                    if let project = try fetchCaptureProjectRow(id: id, on: db),
                       project.originalBlobID != project.currentBlobID {
                        deletedOriginalBlobs.append((project.originalBlobID, project.originalBlobExtension))
                    }

                    let delFTS = try prepare(
                        "DELETE FROM assets_fts WHERE rowid = (SELECT rowid FROM assets WHERE id = ?);",
                        on: db
                    )
                    defer { sqlite3_finalize(delFTS) }
                    bindText(id.uuidString, at: 1, in: delFTS)
                    try stepDone(delFTS, on: db)

                    let delAsset = try prepare("DELETE FROM assets WHERE id = ?;", on: db)
                    defer { sqlite3_finalize(delAsset) }
                    bindText(id.uuidString, at: 1, in: delAsset)
                    try stepDone(delAsset, on: db)
                    deleted.append(asset)
                }
                try execute("COMMIT;", on: db)
            } catch {
                rollbackTransaction(on: db, operation: "deleteAssets.rollback")
                throw error
            }

            // Delete ONLY owned managed blobs (rendered + distinct original capture blob); external user files are never touched (ADR-009).
            for asset in deleted where scope == nil || asset.scopes.count == 1 {
                if case .managedBlob(let blobID, let ext) = asset.payloadLocation {
                    clipboardBlobsPendingRemoval[blobID] = ext
                }
            }
            for (origBlobID, origExt) in deletedOriginalBlobs {
                clipboardBlobsPendingRemoval[origBlobID] = origExt
            }
            var firstBlobError: (any Error)?
            for (blobID, ext) in clipboardBlobsPendingRemoval {
                do {
                    try await blobStore.deleteBlob(id: blobID, fileExtension: ext)
                    clipboardBlobsPendingRemoval.removeValue(forKey: blobID)
                } catch {
                    if firstBlobError == nil { firstBlobError = error }
                }
            }
            if let firstBlobError {
                throw firstBlobError
            }
            return deleted
        }
    }

    public func clipboardHistoryCount(matching filter: ClipboardHistoryRemoval) async throws -> Int {
        if filter == .all { return try await summaryCounts(scope: .clipboardHistory).totalCount }
        return try await clipboardHistoryAssets(matching: filter).count
    }

    public func removeClipboardHistory(
        matching filter: ClipboardHistoryRemoval
    ) async throws -> (affectedIDs: Set<UUID>, deletedAssets: [WeaveAsset]) {
        precondition(filter != .all, "Use full-history clearing for the all-records scope.")
        return try await withTrackedWrite {
            let assets = try await clipboardHistoryAssets(matching: filter)
            let ids = Set(assets.map(\.id))
            let deleted = try await removeAssets(ids: ids, from: .clipboardHistory, matching: filter.includes)
            return (ids, deleted)
        }
    }

    public func compactClipboardHistoryAfterRemoval() async throws {
        guard case .persistent = mode else { return }
        try await withTrackedWrite {
            try await compactClipboardHistoryAsync()
        }
    }

    private func clipboardHistoryAssets(matching filter: ClipboardHistoryRemoval) async throws -> [WeaveAsset] {
        let sourceID: String? = if case .source(let id) = filter { id } else { nil }
        let assets = try await query(AssetQuery(scope: .clipboardHistory, sourceBundleID: sourceID), excludingPinned: false)
        return assets.filter(filter.includes)
    }

    public func clearClipboardHistory() async throws {
        try await withTrackedWrite {
            let db = try await openHandle()
            let clipboardBit = Self.scopeBit(for: .clipboardHistory)
            let preservedMask = Self.scopeBit(for: .deskResident) | Self.scopeBit(for: .captureHistory)
            var blobsToDelete: [(UUID, String)] = []

            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let collectSQL = """
                    SELECT id, blob_id, blob_ext, original_blob_id, original_blob_ext
                    FROM assets
                    WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) = 0 AND storage_kind = 'blob';
                    """
                let collectStmt = try prepare(collectSQL, on: db)
                defer { sqlite3_finalize(collectStmt) }
                bindInt64(Int64(clipboardBit), at: 1, in: collectStmt)
                bindInt64(Int64(preservedMask), at: 2, in: collectStmt)
                while true {
                    let rc = sqlite3_step(collectStmt)
                    if rc == SQLITE_ROW {
                        let primaryUUID = Self.columnText(at: 1, in: collectStmt).flatMap(UUID.init(uuidString:))
                        if let blobUUID = primaryUUID {
                            let ext = Self.columnText(at: 2, in: collectStmt) ?? "bin"
                            blobsToDelete.append((blobUUID, ext))
                        }
                        if let origStr = Self.columnText(at: 3, in: collectStmt),
                           let origUUID = UUID(uuidString: origStr),
                           origUUID != primaryUUID {
                            let origExt = Self.columnText(at: 4, in: collectStmt) ?? "png"
                            blobsToDelete.append((origUUID, origExt))
                        }
                    } else if rc == SQLITE_DONE {
                        break
                    } else {
                        throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
                    }
                }

                // Preserve items also retained in Weave Desk or Recent Captures by removing only the clipboard bit.
                let stripStmt = try prepare(
                    """
                    UPDATE assets
                    SET scopes_mask = (scopes_mask & ?1),
                        pinned_scopes_mask = (pinned_scopes_mask & ?1),
                        is_pinned = CASE WHEN (pinned_scopes_mask & ?1) != 0 THEN 1 ELSE 0 END
                    WHERE (scopes_mask & ?2) != 0 AND (scopes_mask & ?3) != 0;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stripStmt) }
                bindInt64(Int64(~clipboardBit), at: 1, in: stripStmt)
                bindInt64(Int64(clipboardBit), at: 2, in: stripStmt)
                bindInt64(Int64(preservedMask), at: 3, in: stripStmt)
                try stepDone(stripStmt, on: db)

                // Delete FTS + asset rows belonging exclusively to clipboardHistory using O(log N) rowid lookup.
                let deleteFTSStmt = try prepare(
                    "DELETE FROM assets_fts WHERE rowid IN (SELECT rowid FROM assets WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) = 0);",
                    on: db
                )
                defer { sqlite3_finalize(deleteFTSStmt) }
                bindInt64(Int64(clipboardBit), at: 1, in: deleteFTSStmt)
                bindInt64(Int64(preservedMask), at: 2, in: deleteFTSStmt)
                try stepDone(deleteFTSStmt, on: db)

                let deleteStmt = try prepare(
                    "DELETE FROM assets WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) = 0;",
                    on: db
                )
                defer { sqlite3_finalize(deleteStmt) }
                bindInt64(Int64(clipboardBit), at: 1, in: deleteStmt)
                bindInt64(Int64(preservedMask), at: 2, in: deleteStmt)
                try stepDone(deleteStmt, on: db)

                try execute("INSERT INTO assets_fts(assets_fts) VALUES('optimize');", on: db)
                try execute("COMMIT;", on: db)
            } catch {
                rollbackTransaction(on: db, operation: "clearClipboardHistory.rollback")
                throw error
            }

            for (blobID, ext) in blobsToDelete {
                clipboardBlobsPendingRemoval[blobID] = ext
            }
            var failure: (any Error)?
            if case .persistent = mode {
                do {
                    try await compactClipboardHistoryAsync()
                } catch {
                    failure = error
                }
            }
            for (id, ext) in clipboardBlobsPendingRemoval {
                do {
                    try await blobStore.deleteBlob(id: id, fileExtension: ext)
                    clipboardBlobsPendingRemoval.removeValue(forKey: id)
                } catch {
                    if failure == nil { failure = error }
                }
            }
            if let failure { throw failure }
        }
    }

    /// Runs `VACUUM` + WAL truncation off Swift's cooperative thread pool on a dedicated `.utility`
    /// serial GCD queue while serializing concurrent compaction attempts and holding `ConnectionBox`'s
    /// lock so `close()` can never race the C handle (`P2-10`).
    private func compactClipboardHistoryAsync() async throws {
        while isCompacting {
            await withCheckedContinuation { continuation in
                compactionWaiters.append(continuation)
            }
        }
        isCompacting = true
        defer {
            isCompacting = false
            let waiters = compactionWaiters
            compactionWaiters.removeAll()
            for waiter in waiters {
                waiter.resume()
            }
        }

        let box = connection
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            Self.compactionQueue.async {
                do {
                    try box.withPointer { db in
                        guard let db else { throw SQLiteRepositoryError.closed }
                        try Self.compactClipboardHistoryRaw(on: db)
                    }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private nonisolated static func compactClipboardHistoryRaw(on db: OpaquePointer) throws {
        // Rebuild live pages after FTS compaction, realign FTS rowids (since VACUUM renumbers
        // implicit rowids on tables without INTEGER PRIMARY KEY), then truncate older WAL frames.
        try executeStatic("VACUUM;", on: db)
        try realignFTSRowidsStatic(on: db, insideTransaction: false)
        var logFrames: Int32 = -1
        var checkpointedFrames: Int32 = -1
        let status = sqlite3_wal_checkpoint_v2(
            db,
            nil,
            SQLITE_CHECKPOINT_TRUNCATE,
            &logFrames,
            &checkpointedFrames
        )
        guard status == SQLITE_OK else {
            throw SQLiteRepositoryError.executionFailed(status, Self.lastErrorMessage(db))
        }
        guard logFrames == checkpointedFrames && (logFrames == 0 || logFrames == -1) else {
            throw SQLiteRepositoryError.executionFailed(
                SQLITE_BUSY,
                "Incomplete WAL truncation (\(checkpointedFrames)/\(logFrames))"
            )
        }
    }

    private nonisolated static func executeStatic(_ sql: String, on db: OpaquePointer) throws {
        var errmsg: UnsafeMutablePointer<CChar>?
        let status = sqlite3_exec(db, sql, nil, nil, &errmsg)
        if status != SQLITE_OK {
            let msg = errmsg.map { String(cString: $0) } ?? Self.lastErrorMessage(db)
            sqlite3_free(errmsg)
            throw SQLiteRepositoryError.executionFailed(status, msg)
        }
    }

    /// Enforces ADR-009 rolling retention caps (age days, optional short-lived ephemeral burn, max item count,
    /// soft blob limit) exclusively on unpinned clipboard-only items (`CLP-23`).
    @discardableResult
    public func enforceRetention(settings: UserSettings, now: Date = Date()) async throws -> Int {
        try await enforceRetentionReturningRemoved(settings: settings, now: now).count
    }

    /// Enforces ADR-009 rolling retention caps and returns removed assets so callers can purge temporary staging files.
    public func enforceRetentionReturningRemoved(settings: UserSettings, now: Date = Date()) async throws -> [WeaveAsset] {
        try await withTrackedWrite {
            let candidates = try await clipboardRetentionCandidates(settings: settings, now: now)
            return try await removeAssets(ids: Set(candidates.keys), from: .clipboardHistory, reportScopeRemovals: true) { asset in
                !asset.isPinned(in: .clipboardHistory) && asset.boardIDs.isEmpty && asset.scopes.contains(.clipboardHistory) && candidates[asset.id] == asset.updatedAt
            }
        }
    }

    /// Returns the earliest `updatedAt` among unpinned, unboarded clipboard-history items, including shared assets, or `nil` when none exist.
    public func earliestUnpinnedClipboardDate() async throws -> Date? {
        let db = try await openHandle()
        let statement = try prepare(
            """
            SELECT MIN(updated_at)
            FROM assets
            WHERE (scopes_mask & ?1) != 0 AND (pinned_scopes_mask & ?1) = 0 AND (board_ids_json IS NULL OR board_ids_json = '[]');
            """,
            on: db
        )
        defer { sqlite3_finalize(statement) }
        bindInt64(Int64(Self.scopeBit(for: .clipboardHistory)), at: 1, in: statement)
        let result = sqlite3_step(statement)
        guard result == SQLITE_ROW else {
            if result == SQLITE_DONE { return nil }
            throw SQLiteRepositoryError.executionFailed(result, Self.lastErrorMessage(db))
        }
        guard sqlite3_column_type(statement, 0) != SQLITE_NULL else {
            return nil
        }
        return Date(timeIntervalSince1970: sqlite3_column_double(statement, 0))
    }

    public func clipboardRetentionRemovalCount(settings: UserSettings, now: Date = Date()) async throws -> Int {
        try await clipboardRetentionCandidates(settings: settings, now: now).count
    }

    private func clipboardRetentionCandidates(settings: UserSettings, now: Date) async throws -> [UUID: Date] {
        var cutoff: TimeInterval? = settings.clipboardRetentionDays > 0
            ? now.addingTimeInterval(-Double(settings.clipboardRetentionDays) * 86_400).timeIntervalSince1970
            : nil
        if let burnMinutes = settings.ephemeralBurnMinutes, burnMinutes > 0 {
            let burnCutoff = now.addingTimeInterval(-Double(burnMinutes) * 60.0).timeIntervalSince1970
            cutoff = cutoff.map { max($0, burnCutoff) } ?? burnCutoff
        }
        let entries = try await clipboardRetentionEntries()
        let unpinned = entries.filter { !$0.isPinned }
        var candidatesToEvict: [UUID: Date] = [:]
        if let cutoff {
            for item in unpinned where item.updatedAt.timeIntervalSince1970 < cutoff {
                candidatesToEvict[item.id] = item.updatedAt
            }
        }

        let remainingByRecency = unpinned.filter { candidatesToEvict[$0.id] == nil }
        if settings.clipboardMaxItems > 0 {
            for overflow in remainingByRecency.dropFirst(settings.clipboardMaxItems) {
                candidatesToEvict[overflow.id] = overflow.updatedAt
            }
        }

        // A shared Desk payload remains on disk after history removal, so it belongs to Desk capacity.
        var runningBlobBytes: Int64 = 0
        for entry in entries where candidatesToEvict[entry.id] == nil {
            runningBlobBytes += min(Int64.max - runningBlobBytes, entry.blobBytes)
        }
        for candidate in remainingByRecency.reversed()
            where candidatesToEvict[candidate.id] == nil && candidate.blobBytes > 0 {
            guard runningBlobBytes > settings.clipboardManagedBlobSoftLimitBytes else { break }
            candidatesToEvict[candidate.id] = candidate.updatedAt
            runningBlobBytes = max(0, runningBlobBytes - candidate.blobBytes)
        }

        return candidatesToEvict
    }

    private struct ClipboardRetentionEntry {
        let id: UUID
        let updatedAt: Date
        let isPinned: Bool
        let blobBytes: Int64
    }

    private func clipboardRetentionEntries() async throws -> [ClipboardRetentionEntry] {
        let db = try await openHandle()
        let statement = try prepare(
            """
            SELECT id, updated_at,
                   CASE WHEN (pinned_scopes_mask & ?1) != 0 OR (board_ids_json IS NOT NULL AND board_ids_json != '[]') THEN 1 ELSE 0 END,
                   CASE WHEN scopes_mask = ?1 AND storage_kind = 'blob' THEN byte_count ELSE 0 END
            FROM assets
            WHERE (scopes_mask & ?1) != 0
            ORDER BY updated_at DESC, id;
            """,
            on: db
        )
        defer { sqlite3_finalize(statement) }
        bindInt64(Int64(Self.scopeBit(for: .clipboardHistory)), at: 1, in: statement)

        var entries: [ClipboardRetentionEntry] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { return entries }
            guard result == SQLITE_ROW else {
                throw SQLiteRepositoryError.executionFailed(result, Self.lastErrorMessage(db))
            }
            guard let id = Self.columnText(at: 0, in: statement).flatMap(UUID.init(uuidString:)) else {
                throw SQLiteRepositoryError.corruptRecord("Invalid asset ID in clipboard retention")
            }
            entries.append(ClipboardRetentionEntry(
                id: id,
                updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                isPinned: sqlite3_column_int(statement, 2) != 0,
                blobBytes: max(0, sqlite3_column_int64(statement, 3))
            ))
        }
    }

    /// Runs `PRAGMA quick_check(1)` + FTS5 drift check and transactionally rebuilds `assets_fts` if out of sync.
    /// Returns `true` if FTS5 index healing was performed.
    @discardableResult
    public func verifyAndHealIndex() async throws -> Bool {
        try await withTrackedWrite {
            let db = try await openHandle()
            let checkStmt = try prepare("PRAGMA quick_check(1);", on: db)
            defer { sqlite3_finalize(checkStmt) }
            if sqlite3_step(checkStmt) == SQLITE_ROW {
                let status = Self.columnText(at: 0, in: checkStmt) ?? ""
                guard status.lowercased() == "ok" else {
                    throw SQLiteRepositoryError.corruptRecord("quick_check failed: \(status)")
                }
            }

            let assetCount = try scalarCount("SELECT COUNT(*) FROM assets;", on: db)
            let ftsCount = try scalarCount("SELECT COUNT(*) FROM assets_fts;", on: db)
            let alignedCount = try scalarCount(
                "SELECT COUNT(*) FROM assets a INNER JOIN assets_fts f ON a.rowid = f.rowid AND a.id = f.asset_id;",
                on: db
            )
            var integrityOK = (assetCount == ftsCount && assetCount == alignedCount)
            if integrityOK {
                do {
                    try execute("INSERT INTO assets_fts(assets_fts) VALUES('integrity-check');", on: db)
                } catch {
                    integrityOK = false
                }
            }
            guard !integrityOK else { return false }

            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                try execute("DELETE FROM assets_fts;", on: db)
                try execute(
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
                try execute("COMMIT;", on: db)
                return true
            } catch {
                rollbackTransaction(on: db, operation: "rebuildFTS.rollback")
                throw error
            }
        }
    }

    private func scalarCount(_ sql: String, on db: OpaquePointer) throws -> Int64 {
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), Self.lastErrorMessage(db))
        }
        return sqlite3_column_int64(stmt, 0)
    }

    public func reconcileOrphanedBlobs() async throws -> Int {
        try await withTrackedWrite {
            if let blobReconciliation { return try await blobReconciliation.value }
            if blobStore.mode == .memoryOnly && managedPublishesInFlight > 0 { return 0 }
            let reconciliation = Task {
                let ownership = try await blobStore.acquireOwnershipLease()
                defer { ownership?.release() }
                let validBlobIDs = try await referencedBlobIDs()
                return try await blobStore.reconcileOrphanedBlobs(keeping: validBlobIDs)
            }
            blobReconciliation = reconciliation
            defer { blobReconciliation = nil }
            return try await reconciliation.value
        }
    }

    /// Take the snapshot while holding the same directory lease as the staged publisher.
    private func referencedBlobIDs() async throws -> Set<UUID> {
        let db = try await openHandle()
        var validBlobIDs = Set<UUID>()
        let stmt = try prepare(
            "SELECT blob_id, original_blob_id FROM assets WHERE blob_id IS NOT NULL OR original_blob_id IS NOT NULL;",
            on: db
        )
        defer { sqlite3_finalize(stmt) }
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                if let raw = Self.columnText(at: 0, in: stmt), let uuid = UUID(uuidString: raw) {
                    validBlobIDs.insert(uuid)
                }
                if let rawOrig = Self.columnText(at: 1, in: stmt), let uuid = UUID(uuidString: rawOrig) {
                    validBlobIDs.insert(uuid)
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return validBlobIDs
    }
}
