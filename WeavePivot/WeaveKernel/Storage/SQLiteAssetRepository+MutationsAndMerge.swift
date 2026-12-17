import Foundation
import SQLite3
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension SQLiteAssetRepository {
    @discardableResult
    public func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset {
        try await upsert(asset, title: asset.defaultDisplayTitle, searchText: asset.defaultSearchableText)
    }

    @discardableResult
    public func upsert(
        _ asset: WeaveAsset,
        title: String,
        searchText: String
    ) async throws -> WeaveAsset {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stored = try upsertInTransaction(asset, title: title, searchText: searchText, on: db)
                try execute("COMMIT;", on: db)
                return stored
            } catch {
                rollbackTransaction(on: db, operation: "upsert.rollback")
                throw error
            }
        }
    }

    /// Publishes staged assets and their managed payloads in one SQLite transaction.
    /// No existing row or payload is removed if preparing or publishing the batch fails.
    public func publishManagedAssets(_ drafts: [ManagedAssetDraft]) async throws -> [WeaveAsset] {
        guard !drafts.isEmpty else { return [] }
        return try await withTrackedWrite {
            managedPublishesInFlight += 1
            defer { managedPublishesInFlight -= 1 }
            if let blobReconciliation {
                _ = try await blobReconciliation.value
            }
            let ownership = drafts.contains { $0.asset.payloadLocation.ownedBlobID != nil }
                ? try await blobStore.acquireOwnershipLease()
                : nil
            defer { ownership?.release() }

            var stagedBlobs: [UUID: String] = [:]
            let stored: [WeaveAsset]
            do {
                for draft in drafts {
                    try Task.checkCancellation()
                    if case .managedBlob(let id, let ext) = draft.asset.payloadLocation {
                        guard let bytes = draft.blobData else {
                            throw SQLiteRepositoryError.corruptRecord("Missing managed payload")
                        }
                        _ = try await storeManagedBlob(id: id, data: bytes, fileExtension: ext)
                        stagedBlobs[id] = ext
                    }
                }
                try Task.checkCancellation()
                let db = try await openHandle()
                try execute("BEGIN IMMEDIATE;", on: db)
                do {
                    stored = try drafts.map {
                        try upsertInTransaction($0.asset, title: $0.title, searchText: $0.searchText, on: db)
                    }
                    try execute("COMMIT;", on: db)
                } catch {
                    rollbackTransaction(on: db, operation: "publishManagedAssets.rollback")
                    throw error
                }
            } catch {
                await discardStagedBlobs(stagedBlobs)
                throw error
            }
            for asset in stored {
                if case .managedBlob(let id, _) = asset.payloadLocation {
                    stagedBlobs.removeValue(forKey: id)
                }
            }
            await discardStagedBlobs(stagedBlobs)
            return stored
        }
    }

    /// Exports rows matching `scopes` (or all rows if `scopes == nil`) along with owned managed blob payloads.
    /// External file references are preserved purely by bookmark/path metadata and never opened or mutated.
    public func exportMigrationRecords(matchingScopes scopes: Set<RetentionScope>? = nil) async throws -> [MigrationRecord] {
        struct RawRow {
            let asset: WeaveAsset
            let title: String
            let searchText: String
            let captureProjectJSON: String?
            let originalBlobID: UUID?
            let originalBlobExtension: String?
        }

        let db = try await openHandle()
        let sql = """
            SELECT id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, board_ids_json,
                   pinned_scopes_mask,
                   title, search_text, capture_project_json, original_blob_id, original_blob_ext
            FROM assets
            ORDER BY created_at ASC, updated_at ASC, id ASC;
            """
        var rows: [RawRow] = []
        do {
            let stmt = try prepare(sql, on: db)
            defer { sqlite3_finalize(stmt) }
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_ROW {
                    var asset = try Self.decodeAsset(from: stmt)
                    if let scopes {
                        let filtered = asset.scopes.intersection(scopes)
                        guard !filtered.isEmpty else { continue }
                        asset.scopes = filtered
                        asset.pinnedScopes.formIntersection(filtered)
                    }
                    let title = Self.columnText(at: 22, in: stmt) ?? asset.defaultDisplayTitle
                    let searchText = Self.columnText(at: 23, in: stmt) ?? asset.defaultSearchableText
                    let projectJSON = Self.columnText(at: 24, in: stmt)
                    let origBlobID = Self.columnText(at: 25, in: stmt).flatMap(UUID.init(uuidString:))
                    let origBlobExt = Self.columnText(at: 26, in: stmt)
                    rows.append(RawRow(
                        asset: asset,
                        title: title,
                        searchText: searchText,
                        captureProjectJSON: projectJSON,
                        originalBlobID: origBlobID,
                        originalBlobExtension: origBlobExt
                    ))
                } else if rc == SQLITE_DONE {
                    break
                } else {
                    throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
                }
            }
        }

        var records: [MigrationRecord] = []
        records.reserveCapacity(rows.count)
        for row in rows {
            try Task.checkCancellation()
            var blobData: Data? = nil
            var originalBlobData: Data? = nil
            var originalBlobExt = row.originalBlobExtension
            if case .managedBlob(let blobID, let ext) = row.asset.payloadLocation {
                guard let loaded = await WeaveBoundaryDiagnostics.runAsync(
                    domain: .sqlite,
                    operation: "exportMigration.readBlob",
                    { try await blobStore.readBlob(id: blobID, fileExtension: ext) }
                ) else {
                    continue
                }
                blobData = loaded
                if let origID = row.originalBlobID, origID != blobID {
                    let resolvedOrigExt = ManagedBlobStore.sanitizeExtension(row.originalBlobExtension ?? ext)
                    if let origLoaded = await WeaveBoundaryDiagnostics.runAsync(
                        domain: .sqlite,
                        operation: "exportMigration.readOriginalBlob",
                        { try await blobStore.readBlob(id: origID, fileExtension: resolvedOrigExt) }
                    ) {
                        originalBlobData = origLoaded
                        originalBlobExt = resolvedOrigExt
                    }
                }
            }
            records.append(MigrationRecord(
                asset: row.asset,
                title: row.title,
                searchText: row.searchText,
                blobData: blobData,
                originalBlobData: originalBlobData,
                originalBlobExtension: originalBlobExt,
                captureProjectJSON: row.captureProjectJSON
            ))
        }
        return records
    }

    /// Atomically merges early in-memory records into this repository with fingerprint deduplication,
    /// scope unioning, and owned managed blob migration without ever touching external user files.
    @discardableResult
    public func mergeMigrationRecords(
        _ records: [MigrationRecord],
        overrideMutableFieldsForIDs: Set<UUID> = []
    ) async throws -> Int {
        guard !records.isEmpty else { return 0 }
        return try await withTrackedWrite {
            mergeAttemptCount += 1
            if let hook = onMergeMigrationAttempt {
                try await hook(mergeAttemptCount)
            }
            managedPublishesInFlight += 1
            defer { managedPublishesInFlight -= 1 }
            if let blobReconciliation {
                _ = try await blobReconciliation.value
            }
            let hasManagedBlobs = records.contains { record in
                record.asset.payloadLocation.ownedBlobID != nil || record.originalBlobData != nil
            }
            let ownership = hasManagedBlobs ? try await blobStore.acquireOwnershipLease() : nil
            defer { ownership?.release() }

            struct PreparedMerge {
                let asset: WeaveAsset
                let title: String
                let searchText: String
                let newPrimaryBlob: (id: UUID, ext: String)?
                let newOriginalBlob: (id: UUID, ext: String)?
                let captureProjectJSON: String?
            }

            var stagedBlobs: [UUID: String] = [:]
            var postCommitBlobsToDelete: [UUID: String] = [:]
            var prepared: [PreparedMerge] = []
            prepared.reserveCapacity(records.count)
            var mergedCount = 0

            do {
                for record in records {
                    try Task.checkCancellation()
                    var asset = record.asset
                    var primaryBlob: (id: UUID, ext: String)? = nil
                    var originalBlob: (id: UUID, ext: String)? = nil

                    if case .managedBlob(_, let ext) = asset.payloadLocation {
                        guard let bytes = record.blobData else {
                            throw SQLiteRepositoryError.corruptRecord("Missing managed payload during migration")
                        }
                        let sanitizedExt = ManagedBlobStore.sanitizeExtension(ext)
                        let newBlobID = UUID()
                        _ = try await storeManagedBlob(id: newBlobID, data: bytes, fileExtension: sanitizedExt)
                        stagedBlobs[newBlobID] = sanitizedExt
                        asset.payloadLocation = .managedBlob(blobID: newBlobID, fileExtension: sanitizedExt)
                        primaryBlob = (newBlobID, sanitizedExt)
                    }

                    if let origBytes = record.originalBlobData {
                        let fallbackExt: String = {
                            if case .managedBlob(_, let ext) = asset.payloadLocation { return ext }
                            return "png"
                        }()
                        let origExt = ManagedBlobStore.sanitizeExtension(record.originalBlobExtension ?? fallbackExt)
                        let newOrigID = UUID()
                        _ = try await storeManagedBlob(id: newOrigID, data: origBytes, fileExtension: origExt)
                        stagedBlobs[newOrigID] = origExt
                        originalBlob = (newOrigID, origExt)
                    }

                    prepared.append(PreparedMerge(
                        asset: asset,
                        title: record.title,
                        searchText: record.searchText,
                        newPrimaryBlob: primaryBlob,
                        newOriginalBlob: originalBlob,
                        captureProjectJSON: record.captureProjectJSON
                    ))
                }

                try Task.checkCancellation()
                let db = try await openHandle()
                try execute("BEGIN IMMEDIATE;", on: db)
                do {
                    for item in prepared {
                        let existingBeforeUpsert = try fetchByFingerprint(item.asset.contentFingerprint, on: db)
                            ?? (try fetchByID(item.asset.id, on: db))
                        let existingProjectBeforeUpsert = try existingBeforeUpsert.flatMap {
                            try fetchCaptureProjectRow(id: $0.id, on: db)
                        }
                        let previousPrimaryBlob: (UUID, String)? = {
                            if case .managedBlob(let oldID, let oldExt) = existingBeforeUpsert?.payloadLocation {
                                return (oldID, oldExt)
                            }
                            return nil
                        }()

                        let stored = try upsertInTransaction(
                            item.asset,
                            title: item.title,
                            searchText: item.searchText,
                            overrideMutableFields: overrideMutableFieldsForIDs.contains(item.asset.id),
                            on: db
                        )
                        mergedCount += 1

                        if let primary = item.newPrimaryBlob,
                           stored.payloadLocation.ownedBlobID == primary.id {
                            stagedBlobs.removeValue(forKey: primary.id)
                        }
                        if let (prevID, prevExt) = previousPrimaryBlob,
                           stored.payloadLocation.ownedBlobID != prevID,
                           prevID != existingProjectBeforeUpsert?.originalBlobID {
                            postCommitBlobsToDelete[prevID] = prevExt
                        }

                        let cleanedIncomingJSON = item.captureProjectJSON?.trimmingCharacters(in: .whitespacesAndNewlines)
                        let normalizedIncomingJSON = (cleanedIncomingJSON?.isEmpty == false) ? cleanedIncomingJSON : nil
                        let incomingHasEdits = normalizedIncomingJSON != nil
                        let existingHasEdits = existingProjectBeforeUpsert?.hasNonDestructiveEdits ?? false
                        let incomingIsNewer = item.asset.updatedAt > (existingBeforeUpsert?.updatedAt ?? .distantPast)
                        let shouldReplaceWithIncomingEdits = incomingHasEdits && (!existingHasEdits || incomingIsNewer)
                        let shouldRevertExistingEdits = !incomingHasEdits
                            && overrideMutableFieldsForIDs.contains(item.asset.id)
                            && existingHasEdits
                            && incomingIsNewer
                            && existingBeforeUpsert?.id == item.asset.id

                        if shouldRevertExistingEdits, let existingProject = existingProjectBeforeUpsert {
                            let targetBlobID = item.newPrimaryBlob?.id ?? existingProject.originalBlobID
                            let targetBlobExt = item.newPrimaryBlob?.ext ?? existingProject.originalBlobExtension
                            let stmt = try prepare(
                                """
                                UPDATE assets
                                SET blob_id = ?,
                                    blob_ext = ?,
                                    byte_count = ?,
                                    capture_project_json = NULL
                                WHERE id = ?;
                                """,
                                on: db
                            )
                            defer { sqlite3_finalize(stmt) }
                            bindText(targetBlobID.uuidString, at: 1, in: stmt)
                            bindText(targetBlobExt, at: 2, in: stmt)
                            bindInt64(item.asset.byteCount, at: 3, in: stmt)
                            bindText(stored.id.uuidString, at: 4, in: stmt)
                            try stepDone(stmt, on: db)
                            if let primary = item.newPrimaryBlob, targetBlobID == primary.id {
                                stagedBlobs.removeValue(forKey: primary.id)
                            }
                            if existingProject.currentBlobID != existingProject.originalBlobID,
                               existingProject.currentBlobID != targetBlobID {
                                postCommitBlobsToDelete[existingProject.currentBlobID] = existingProject.currentBlobExtension
                            }
                        } else if normalizedIncomingJSON != nil || item.newOriginalBlob != nil {
                            let existingHasOriginalColumn: Bool = try {
                                let checkStmt = try prepare("SELECT original_blob_id FROM assets WHERE id = ? LIMIT 1;", on: db)
                                defer { sqlite3_finalize(checkStmt) }
                                bindText(stored.id.uuidString, at: 1, in: checkStmt)
                                if sqlite3_step(checkStmt) == SQLITE_ROW {
                                    return Self.columnText(at: 0, in: checkStmt) != nil
                                }
                                return false
                            }()

                            if shouldReplaceWithIncomingEdits,
                               let primary = item.newPrimaryBlob,
                               stored.payloadLocation.ownedBlobID != primary.id {
                                let resolvedOrigID: UUID? = existingHasOriginalColumn
                                    ? nil
                                    : (existingHasEdits
                                        ? (item.newOriginalBlob?.id ?? primary.id)
                                        : (existingProjectBeforeUpsert?.currentBlobID ?? item.newOriginalBlob?.id ?? primary.id))
                                let resolvedOrigExt: String? = existingHasOriginalColumn
                                    ? nil
                                    : (existingHasEdits
                                        ? (item.newOriginalBlob?.ext ?? primary.ext)
                                        : (existingProjectBeforeUpsert?.currentBlobExtension ?? item.newOriginalBlob?.ext ?? primary.ext))
                                let stmt = try prepare(
                                    """
                                    UPDATE assets
                                    SET blob_id = ?,
                                        blob_ext = ?,
                                        byte_count = ?,
                                        original_blob_id = COALESCE(original_blob_id, ?),
                                        original_blob_ext = COALESCE(original_blob_ext, ?),
                                        capture_project_json = ?
                                    WHERE id = ?;
                                    """,
                                    on: db
                                )
                                defer { sqlite3_finalize(stmt) }
                                bindText(primary.id.uuidString, at: 1, in: stmt)
                                bindText(primary.ext, at: 2, in: stmt)
                                bindInt64(item.asset.byteCount, at: 3, in: stmt)
                                bindOptionalText(resolvedOrigID?.uuidString, at: 4, in: stmt)
                                bindOptionalText(resolvedOrigExt, at: 5, in: stmt)
                                bindOptionalText(normalizedIncomingJSON, at: 6, in: stmt)
                                bindText(stored.id.uuidString, at: 7, in: stmt)
                                try stepDone(stmt, on: db)
                                stagedBlobs.removeValue(forKey: primary.id)
                                if let newOrig = item.newOriginalBlob, resolvedOrigID == newOrig.id {
                                    stagedBlobs.removeValue(forKey: newOrig.id)
                                }
                                if let prior = existingProjectBeforeUpsert,
                                   prior.currentBlobID != prior.originalBlobID,
                                   prior.currentBlobID != resolvedOrigID {
                                    postCommitBlobsToDelete[prior.currentBlobID] = prior.currentBlobExtension
                                }
                            } else if existingProjectBeforeUpsert == nil || !existingHasEdits || shouldReplaceWithIncomingEdits {
                                let resolvedOrigID: UUID? = existingHasOriginalColumn
                                    ? nil
                                    : (item.newOriginalBlob?.id ?? stored.payloadLocation.ownedBlobID)
                                let resolvedOrigExt: String? = existingHasOriginalColumn
                                    ? nil
                                    : (item.newOriginalBlob?.ext ?? {
                                        if case .managedBlob(_, let ext) = stored.payloadLocation { return ext }
                                        return nil
                                    }())
                                let stmt = try prepare(
                                    """
                                    UPDATE assets
                                    SET original_blob_id = COALESCE(original_blob_id, ?),
                                        original_blob_ext = COALESCE(original_blob_ext, ?),
                                        capture_project_json = ?
                                    WHERE id = ?;
                                    """,
                                    on: db
                                )
                                defer { sqlite3_finalize(stmt) }
                                bindOptionalText(resolvedOrigID?.uuidString, at: 1, in: stmt)
                                bindOptionalText(resolvedOrigExt, at: 2, in: stmt)
                                if shouldReplaceWithIncomingEdits {
                                    bindOptionalText(normalizedIncomingJSON, at: 3, in: stmt)
                                } else {
                                    bindOptionalText(existingProjectBeforeUpsert?.projectJSON ?? normalizedIncomingJSON, at: 3, in: stmt)
                                }
                                bindText(stored.id.uuidString, at: 4, in: stmt)
                                try stepDone(stmt, on: db)
                                if let newOrig = item.newOriginalBlob, resolvedOrigID == newOrig.id {
                                    stagedBlobs.removeValue(forKey: newOrig.id)
                                }
                                if shouldReplaceWithIncomingEdits,
                                   let prior = existingProjectBeforeUpsert,
                                   prior.currentBlobID != prior.originalBlobID,
                                   prior.currentBlobID != stored.payloadLocation.ownedBlobID {
                                    postCommitBlobsToDelete[prior.currentBlobID] = prior.currentBlobExtension
                                }
                            }
                        }
                    }
                    try execute("COMMIT;", on: db)
                } catch {
                    rollbackTransaction(on: db, operation: "mergeMigrationRecords.rollback")
                    throw error
                }
            } catch {
                await discardStagedBlobs(stagedBlobs)
                throw error
            }

            await discardStagedBlobs(stagedBlobs)
            await discardStagedBlobs(postCommitBlobsToDelete)
            return mergedCount
        }
    }

    private func upsertInTransaction(
        _ asset: WeaveAsset,
        title: String,
        searchText: String,
        overrideMutableFields: Bool = false,
        on db: OpaquePointer
    ) throws -> WeaveAsset {
        if let existing = try fetchByFingerprint(asset.contentFingerprint, on: db) {
            let storedTitle = try fetchStoredTitle(id: existing.id, on: db)
            var merged = existing
            merged.scopes.formUnion(asset.scopes)
            merged.updatedAt = max(existing.updatedAt, asset.updatedAt)
            if overrideMutableFields && existing.id == asset.id {
                merged.pinnedScopes = asset.pinnedScopes.intersection(merged.scopes)
                merged.customAlias = asset.customAlias
                merged.tags = WeaveAsset.normalizedTags(asset.tags)
                merged.boardIDs = WeaveAsset.normalizedBoardIDs(asset.boardIDs)
                merged.detectedQRPayloads = WeaveAsset.normalizedQRPayloads(asset.detectedQRPayloads)
                merged.plainText = asset.plainText
            } else {
                merged.pinnedScopes = existing.pinnedScopes.union(asset.pinnedScopes).intersection(merged.scopes)
                if let incomingPlain = asset.plainText, !incomingPlain.isEmpty {
                    merged.plainText = incomingPlain
                }
                if let incomingAlias = asset.customAlias, !incomingAlias.isEmpty {
                    merged.customAlias = incomingAlias
                }
                if !asset.tags.isEmpty {
                    merged.tags = WeaveAsset.normalizedTags(merged.tags + asset.tags)
                }
                if !asset.detectedQRPayloads.isEmpty {
                    merged.detectedQRPayloads = WeaveAsset.normalizedQRPayloads(merged.detectedQRPayloads + asset.detectedQRPayloads)
                }
                if !asset.boardIDs.isEmpty {
                    merged.boardIDs = WeaveAsset.normalizedBoardIDs(merged.boardIDs + asset.boardIDs)
                }
            }
            if asset.sourceBundleID != nil { merged.sourceBundleID = asset.sourceBundleID }
            if !asset.bundledFilePaths.isEmpty {
                merged.bundledFilePaths = asset.bundledFilePaths
            }
            let mergedMask = Self.encodeScopes(merged.scopes)
            let mergedPinnedMask = Self.encodeScopes(merged.pinnedScopes)
            let persistedInlineText: String? = {
                switch merged.payloadLocation {
                case .inlineText(let text): return text
                case .managedBlob: return merged.plainText
                case .externalReference: return nil
                }
            }()
            let preservedTitle = Self.preservedDescriptiveTitle(storedTitle: storedTitle, asset: existing)
                ?? Self.preservedDescriptiveTitle(storedTitle: title, asset: merged)
            let (effectiveTitle, effectiveSearchText) = Self.indexedFields(
                for: merged,
                fallbackTitle: preservedTitle ?? title,
                supplementalSearchText: [preservedTitle, searchText].compactMap { $0 }.joined(separator: "\n")
            )
            let smartGroupMask = AssetSmartGroupMask.compute(for: merged)
            let pinyinSearch = Self.computePinyinSearch(title: effectiveTitle, searchText: effectiveSearchText)

            let updateSQL = """
                UPDATE assets
                SET scopes_mask = ?, source_bundle_id = ?, is_pinned = ?, pinned_scopes_mask = ?, updated_at = ?, title = ?, search_text = ?, inline_text = ?, custom_alias = ?, tags_json = ?, bundled_file_paths_json = ?, qr_payloads_json = ?, smart_group_mask = ?, pinyin_search = ?, board_ids_json = ?
                WHERE id = ?;
                """
            let stmt = try prepare(updateSQL, on: db)
            defer { sqlite3_finalize(stmt) }
            bindInt64(Int64(mergedMask), at: 1, in: stmt)
            bindOptionalText(merged.sourceBundleID, at: 2, in: stmt)
            bindInt64(merged.isPinned ? 1 : 0, at: 3, in: stmt)
            bindInt64(Int64(mergedPinnedMask), at: 4, in: stmt)
            bindDouble(merged.updatedAt.timeIntervalSince1970, at: 5, in: stmt)
            bindText(effectiveTitle, at: 6, in: stmt)
            bindText(effectiveSearchText, at: 7, in: stmt)
            bindOptionalText(persistedInlineText, at: 8, in: stmt)
            bindOptionalText(merged.customAlias, at: 9, in: stmt)
            bindOptionalText(Self.encodeTagsJSON(merged.tags), at: 10, in: stmt)
            bindOptionalText(Self.encodeStringListJSON(merged.bundledFilePaths), at: 11, in: stmt)
            bindOptionalText(Self.encodeStringListJSON(merged.detectedQRPayloads), at: 12, in: stmt)
            bindInt64(Int64(smartGroupMask), at: 13, in: stmt)
            bindOptionalText(pinyinSearch, at: 14, in: stmt)
            bindOptionalText(Self.encodeUUIDListJSON(merged.boardIDs), at: 15, in: stmt)
            bindText(merged.id.uuidString, at: 16, in: stmt)
            try stepDone(stmt, on: db)

            try upsertFTSEntry(id: merged.id, title: effectiveTitle, searchText: effectiveSearchText, pinyinSearch: pinyinSearch, on: db)
            return merged
        }

        if let existingByID = try fetchByID(asset.id, on: db) {
            let incomingIsNewerOrEqual = asset.updatedAt >= existingByID.updatedAt
            var merged = incomingIsNewerOrEqual ? asset : existingByID
            merged.scopes = existingByID.scopes.union(asset.scopes)
            if !incomingIsNewerOrEqual {
                if !overrideMutableFields {
                    merged.pinnedScopes = existingByID.pinnedScopes.union(asset.pinnedScopes).intersection(merged.scopes)
                    merged.tags = WeaveAsset.normalizedTags(existingByID.tags + asset.tags)
                    merged.detectedQRPayloads = WeaveAsset.normalizedQRPayloads(existingByID.detectedQRPayloads + asset.detectedQRPayloads)
                    merged.boardIDs = WeaveAsset.normalizedBoardIDs(existingByID.boardIDs + asset.boardIDs)
                } else {
                    merged.pinnedScopes = merged.pinnedScopes.intersection(merged.scopes)
                }
                let mask = Self.encodeScopes(merged.scopes)
                let pinnedMask = Self.encodeScopes(merged.pinnedScopes)
                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET scopes_mask = ?, is_pinned = ?, pinned_scopes_mask = ?, tags_json = ?, qr_payloads_json = ?, board_ids_json = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindInt64(Int64(mask), at: 1, in: stmt)
                bindInt64(merged.isPinned ? 1 : 0, at: 2, in: stmt)
                bindInt64(Int64(pinnedMask), at: 3, in: stmt)
                bindOptionalText(Self.encodeTagsJSON(merged.tags), at: 4, in: stmt)
                bindOptionalText(Self.encodeStringListJSON(merged.detectedQRPayloads), at: 5, in: stmt)
                bindOptionalText(Self.encodeUUIDListJSON(merged.boardIDs), at: 6, in: stmt)
                bindText(merged.id.uuidString, at: 7, in: stmt)
                try stepDone(stmt, on: db)
                return merged
            }

            if !overrideMutableFields {
                merged.pinnedScopes = existingByID.pinnedScopes.union(asset.pinnedScopes).intersection(merged.scopes)
                merged.tags = WeaveAsset.normalizedTags(existingByID.tags + asset.tags)
                merged.detectedQRPayloads = WeaveAsset.normalizedQRPayloads(existingByID.detectedQRPayloads + asset.detectedQRPayloads)
                merged.boardIDs = WeaveAsset.normalizedBoardIDs(existingByID.boardIDs + asset.boardIDs)
                if merged.customAlias == nil { merged.customAlias = existingByID.customAlias }
            } else {
                merged.pinnedScopes = asset.pinnedScopes.intersection(merged.scopes)
            }
            let (effectiveTitle, effectiveSearchText) = Self.indexedFields(for: merged, fallbackTitle: title, supplementalSearchText: searchText)
            let smartGroupMask = AssetSmartGroupMask.compute(for: merged)
            let pinyinSearch = Self.computePinyinSearch(title: effectiveTitle, searchText: effectiveSearchText)
            let updateSQL = """
                UPDATE assets
                SET kind = ?, scopes_mask = ?, storage_kind = ?, inline_text = ?, blob_id = ?, blob_ext = ?,
                    bookmark_data = ?, last_known_path = ?, title = ?, search_text = ?, content_fingerprint = ?,
                    source_bundle_id = ?, is_pinned = ?, pinned_scopes_mask = ?, source_availability = ?, byte_count = ?, updated_at = ?,
                    custom_alias = ?, tags_json = ?, bundled_file_paths_json = ?, qr_payloads_json = ?,
                    smart_group_mask = ?, pinyin_search = ?, board_ids_json = ?
                WHERE id = ?;
                """
            let stmt = try prepare(updateSQL, on: db)
            defer { sqlite3_finalize(stmt) }
            bindText(merged.kind.rawValue, at: 1, in: stmt)
            bindInt64(Int64(Self.encodeScopes(merged.scopes)), at: 2, in: stmt)
            switch merged.payloadLocation {
            case .inlineText(let text):
                bindText("inline", at: 3, in: stmt)
                bindText(text, at: 4, in: stmt)
                sqlite3_bind_null(stmt, 5)
                sqlite3_bind_null(stmt, 6)
                sqlite3_bind_null(stmt, 7)
                sqlite3_bind_null(stmt, 8)
            case .managedBlob(let blobID, let ext):
                bindText("blob", at: 3, in: stmt)
                bindOptionalText(merged.plainText, at: 4, in: stmt)
                bindText(blobID.uuidString, at: 5, in: stmt)
                bindText(ext, at: 6, in: stmt)
                sqlite3_bind_null(stmt, 7)
                sqlite3_bind_null(stmt, 8)
            case .externalReference(let bookmark, let lastPath):
                bindText("external", at: 3, in: stmt)
                sqlite3_bind_null(stmt, 4)
                sqlite3_bind_null(stmt, 5)
                sqlite3_bind_null(stmt, 6)
                bindBlob(bookmark, at: 7, in: stmt)
                bindText(lastPath, at: 8, in: stmt)
            }
            bindText(effectiveTitle, at: 9, in: stmt)
            bindText(effectiveSearchText, at: 10, in: stmt)
            bindText(merged.contentFingerprint, at: 11, in: stmt)
            bindOptionalText(merged.sourceBundleID, at: 12, in: stmt)
            bindInt64(merged.isPinned ? 1 : 0, at: 13, in: stmt)
            bindInt64(Int64(Self.encodeScopes(merged.pinnedScopes)), at: 14, in: stmt)
            bindText(merged.sourceAvailability.rawValue, at: 15, in: stmt)
            bindInt64(merged.byteCount, at: 16, in: stmt)
            bindDouble(merged.updatedAt.timeIntervalSince1970, at: 17, in: stmt)
            bindOptionalText(merged.customAlias, at: 18, in: stmt)
            bindOptionalText(Self.encodeTagsJSON(merged.tags), at: 19, in: stmt)
            bindOptionalText(Self.encodeStringListJSON(merged.bundledFilePaths), at: 20, in: stmt)
            bindOptionalText(Self.encodeStringListJSON(merged.detectedQRPayloads), at: 21, in: stmt)
            bindInt64(Int64(smartGroupMask), at: 22, in: stmt)
            bindOptionalText(pinyinSearch, at: 23, in: stmt)
            bindOptionalText(Self.encodeUUIDListJSON(merged.boardIDs), at: 24, in: stmt)
            bindText(merged.id.uuidString, at: 25, in: stmt)
            try stepDone(stmt, on: db)
            try upsertFTSEntry(id: merged.id, title: effectiveTitle, searchText: effectiveSearchText, pinyinSearch: pinyinSearch, on: db)
            return merged
        }

        let smartGroupMask = AssetSmartGroupMask.compute(for: asset)
        let pinyinSearch = Self.computePinyinSearch(title: title, searchText: searchText)
        let clampedPinnedScopes = asset.pinnedScopes.intersection(asset.scopes)

        let insertSQL = """
            INSERT INTO assets (
                id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                bookmark_data, last_known_path, title, search_text, content_fingerprint,
                source_bundle_id, is_pinned, pinned_scopes_mask, source_availability, byte_count, created_at, updated_at,
                custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, smart_group_mask, pinyin_search, board_ids_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
        let stmt = try prepare(insertSQL, on: db)
        defer { sqlite3_finalize(stmt) }

        bindText(asset.id.uuidString, at: 1, in: stmt)
        bindText(asset.kind.rawValue, at: 2, in: stmt)
        bindInt64(Int64(Self.encodeScopes(asset.scopes)), at: 3, in: stmt)
        switch asset.payloadLocation {
        case .inlineText(let text):
            bindText("inline", at: 4, in: stmt)
            bindText(text, at: 5, in: stmt)
            sqlite3_bind_null(stmt, 6)
            sqlite3_bind_null(stmt, 7)
            sqlite3_bind_null(stmt, 8)
            sqlite3_bind_null(stmt, 9)
        case .managedBlob(let blobID, let ext):
            bindText("blob", at: 4, in: stmt)
            bindOptionalText(asset.plainText, at: 5, in: stmt)
            bindText(blobID.uuidString, at: 6, in: stmt)
            bindText(ext, at: 7, in: stmt)
            sqlite3_bind_null(stmt, 8)
            sqlite3_bind_null(stmt, 9)
        case .externalReference(let bookmark, let lastPath):
            bindText("external", at: 4, in: stmt)
            sqlite3_bind_null(stmt, 5)
            sqlite3_bind_null(stmt, 6)
            sqlite3_bind_null(stmt, 7)
            bindBlob(bookmark, at: 8, in: stmt)
            bindText(lastPath, at: 9, in: stmt)
        }
        bindText(title, at: 10, in: stmt)
        bindText(searchText, at: 11, in: stmt)
        bindText(asset.contentFingerprint, at: 12, in: stmt)
        bindOptionalText(asset.sourceBundleID, at: 13, in: stmt)
        bindInt64(clampedPinnedScopes.isEmpty ? 0 : 1, at: 14, in: stmt)
        bindInt64(Int64(Self.encodeScopes(clampedPinnedScopes)), at: 15, in: stmt)
        bindText(asset.sourceAvailability.rawValue, at: 16, in: stmt)
        bindInt64(asset.byteCount, at: 17, in: stmt)
        bindDouble(asset.createdAt.timeIntervalSince1970, at: 18, in: stmt)
        bindDouble(asset.updatedAt.timeIntervalSince1970, at: 19, in: stmt)
        bindOptionalText(asset.customAlias, at: 20, in: stmt)
        bindOptionalText(Self.encodeTagsJSON(asset.tags), at: 21, in: stmt)
        bindOptionalText(Self.encodeStringListJSON(asset.bundledFilePaths), at: 22, in: stmt)
        bindOptionalText(Self.encodeStringListJSON(asset.detectedQRPayloads), at: 23, in: stmt)
        bindInt64(Int64(smartGroupMask), at: 24, in: stmt)
        bindOptionalText(pinyinSearch, at: 25, in: stmt)
        bindOptionalText(Self.encodeUUIDListJSON(asset.boardIDs), at: 26, in: stmt)
        try stepDone(stmt, on: db)

        try upsertFTSEntry(id: asset.id, title: title, searchText: searchText, pinyinSearch: pinyinSearch, on: db)
        var persisted = asset
        persisted.pinnedScopes = clampedPinnedScopes
        return persisted
    }
}
