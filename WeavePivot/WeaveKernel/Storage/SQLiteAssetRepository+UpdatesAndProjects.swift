import Foundation
import SQLite3
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension SQLiteAssetRepository {
    /// Updates `updated_at` on an existing asset to bump it to the top of recency (`CLP-P0-03`).
    @discardableResult
    public func touchUpdatedAt(id: UUID, now: Date = Date()) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare("UPDATE assets SET updated_at = ? WHERE id = ?;", on: db)
                defer { sqlite3_finalize(stmt) }
                bindDouble(now.timeIntervalSince1970, at: 1, in: stmt)
                bindText(id.uuidString, at: 2, in: stmt)
                try stepDone(stmt, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                rollbackTransaction(on: db, operation: "touchUpdatedAt.rollback")
                throw error
            }
        }
    }

    public func setPinned(
        id: UUID,
        pinned: Bool,
        in scope: RetentionScope? = nil
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                if let scope {
                    let bit = Int64(Self.scopeBit(for: scope))
                    let sql: String
                    if pinned {
                        sql = """
                            UPDATE assets
                            SET pinned_scopes_mask = ((pinned_scopes_mask | ?1) & scopes_mask),
                                is_pinned = CASE WHEN ((pinned_scopes_mask | ?1) & scopes_mask) != 0 THEN 1 ELSE 0 END
                            WHERE id = ?2;
                            """
                    } else {
                        sql = """
                            UPDATE assets
                            SET pinned_scopes_mask = (pinned_scopes_mask & ?1),
                                is_pinned = CASE WHEN (pinned_scopes_mask & ?1) != 0 THEN 1 ELSE 0 END
                            WHERE id = ?2;
                            """
                    }
                    let stmt = try prepare(sql, on: db)
                    defer { sqlite3_finalize(stmt) }
                    bindInt64(pinned ? bit : ~bit, at: 1, in: stmt)
                    bindText(id.uuidString, at: 2, in: stmt)
                    try stepDone(stmt, on: db)
                } else {
                    let sql = pinned
                        ? "UPDATE assets SET pinned_scopes_mask = scopes_mask, is_pinned = CASE WHEN scopes_mask != 0 THEN 1 ELSE 0 END WHERE id = ?;"
                        : "UPDATE assets SET pinned_scopes_mask = 0, is_pinned = 0 WHERE id = ?;"
                    let stmt = try prepare(sql, on: db)
                    defer { sqlite3_finalize(stmt) }
                    bindText(id.uuidString, at: 1, in: stmt)
                    try stepDone(stmt, on: db)
                }
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                rollbackTransaction(on: db, operation: "setPinned.rollback")
                throw error
            }
        }
    }

    public func promoteToDesk(id: UUID) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let deskBit = Int64(Self.scopeBit(for: .deskResident))
                let stmt = try prepare(
                    "UPDATE assets SET scopes_mask = (scopes_mask | ?), updated_at = ? WHERE id = ?;",
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindInt64(deskBit, at: 1, in: stmt)
                bindDouble(Date().timeIntervalSince1970, at: 2, in: stmt)
                bindText(id.uuidString, at: 3, in: stmt)
                try stepDone(stmt, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                rollbackTransaction(on: db, operation: "promoteToDesk.rollback")
                throw error
            }
        }
    }

    /// Updates only `source_availability` on an existing asset (e.g. marking missing external files cleanly).
    @discardableResult
    public func updateSourceAvailability(id: UUID, availability: SourceAvailability) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare(
                    "UPDATE assets SET source_availability = ?, updated_at = ? WHERE id = ?;",
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindText(availability.rawValue, at: 1, in: stmt)
                bindDouble(Date().timeIntervalSince1970, at: 2, in: stmt)
                bindText(id.uuidString, at: 3, in: stmt)
                try stepDone(stmt, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                rollbackTransaction(on: db, operation: "updateSourceAvailability.rollback")
                throw error
            }
        }
    }

    /// Rebinds a relocated external file bookmark and last-known path while preserving the asset ID and Desk scopes.
    @discardableResult
    public func updateExternalReference(
        id: UUID,
        bookmarkData: Data,
        lastKnownPath: String,
        availability: SourceAvailability = .available,
        replacing reference: PayloadStorageLocation? = nil,
        in scope: RetentionScope? = nil
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                guard var existing = try fetchByID(id, on: db),
                      scope.map(existing.scopes.contains) ?? true,
                      reference.map({ $0 == existing.payloadLocation }) ?? true else {
                    try execute("COMMIT;", on: db)
                    return nil
                }
                existing.payloadLocation = .externalReference(bookmarkData: bookmarkData, lastKnownPath: lastKnownPath)
                existing.plainText = nil
                existing.sourceAvailability = availability
                let (title, searchText) = Self.indexedFields(for: existing)
                let smartGroupMask = AssetSmartGroupMask.compute(for: existing)
                let pinyinSearch = Self.computePinyinSearch(title: title, searchText: searchText)
                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET storage_kind = 'external',
                        inline_text = NULL,
                        blob_id = NULL,
                        blob_ext = NULL,
                        bookmark_data = ?,
                        last_known_path = ?,
                        title = ?,
                        search_text = ?,
                        smart_group_mask = ?,
                        pinyin_search = ?,
                        source_availability = ?,
                        updated_at = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindBlob(bookmarkData, at: 1, in: stmt)
                bindText(lastKnownPath, at: 2, in: stmt)
                bindText(title, at: 3, in: stmt)
                bindText(searchText, at: 4, in: stmt)
                bindInt64(Int64(smartGroupMask), at: 5, in: stmt)
                bindOptionalText(pinyinSearch, at: 6, in: stmt)
                bindText(availability.rawValue, at: 7, in: stmt)
                bindDouble(Date().timeIntervalSince1970, at: 8, in: stmt)
                bindText(id.uuidString, at: 9, in: stmt)
                try stepDone(stmt, on: db)
                try upsertFTSEntry(id: id, title: title, searchText: searchText, pinyinSearch: pinyinSearch, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                rollbackTransaction(on: db, operation: "updateExternalReference.rollback")
                throw error
            }
        }
    }

    /// Indexes locally recognized Vision OCR text on an image asset for full-text search & quick copy (`CLP-06`).
    @discardableResult
    public func updateImageOCRText(id: UUID, ocrText: String) async throws -> WeaveAsset? {
        try await updateImageVisionIntelligence(id: id, ocrText: ocrText, qrPayloads: nil)
    }

    /// Atomically persists Vision OCR text and decoded QR/barcode payloads on an image asset and refreshes `assets_fts` (`CLP-06`, `CLP-P0-04`).
    @discardableResult
    public func updateImageVisionIntelligence(
        id: UUID,
        ocrText: String?,
        qrPayloads: [String]?
    ) async throws -> WeaveAsset? {
        let cleanedOCR = ocrText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedQR = qrPayloads.map(WeaveAsset.normalizedQRPayloads)
        let hasOCR = cleanedOCR?.isEmpty == false
        let hasQR = normalizedQR?.isEmpty == false
        guard hasOCR || hasQR else { return nil }

        return try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                guard var existing = try fetchByID(id, on: db), existing.kind == .image else {
                    try execute("COMMIT;", on: db)
                    return nil
                }
                let storedTitle = try fetchStoredTitle(id: id, on: db)
                let preservedTitle = Self.preservedDescriptiveTitle(storedTitle: storedTitle, asset: existing)
                if let cleanedOCR, !cleanedOCR.isEmpty {
                    existing.plainText = cleanedOCR
                }
                if let normalizedQR, !normalizedQR.isEmpty {
                    existing.detectedQRPayloads = WeaveAsset.normalizedQRPayloads(existing.detectedQRPayloads + normalizedQR)
                }
                let (title, searchText) = Self.indexedFields(
                    for: existing,
                    fallbackTitle: preservedTitle,
                    supplementalSearchText: preservedTitle
                )
                let smartGroupMask = AssetSmartGroupMask.compute(for: existing)
                let pinyinSearch = Self.computePinyinSearch(title: title, searchText: searchText)

                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET inline_text = ?, qr_payloads_json = ?, title = ?, search_text = ?, smart_group_mask = ?, pinyin_search = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindOptionalText(existing.plainText, at: 1, in: stmt)
                bindOptionalText(Self.encodeStringListJSON(existing.detectedQRPayloads), at: 2, in: stmt)
                bindText(title, at: 3, in: stmt)
                bindText(searchText, at: 4, in: stmt)
                bindInt64(Int64(smartGroupMask), at: 5, in: stmt)
                bindOptionalText(pinyinSearch, at: 6, in: stmt)
                bindText(id.uuidString, at: 7, in: stmt)
                try stepDone(stmt, on: db)

                try upsertFTSEntry(id: id, title: title, searchText: searchText, pinyinSearch: pinyinSearch, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                rollbackTransaction(on: db, operation: "updateImageVisionIntelligence.rollback")
                throw error
            }
        }
    }

    /// Updates a text asset in place to edited inline text while synchronizing FTS5 index & fingerprint (`CLP-08`).
    @discardableResult
    public func updateTextContent(
        id: UUID,
        newText: String,
        newFingerprint: String,
        now: Date = Date()
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            var oldBlobToDelete: (UUID, String)?

            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                guard let existing = try fetchByID(id, on: db) else {
                    try execute("COMMIT;", on: db)
                    return nil
                }
                // If another record already holds the exact target fingerprint, bump & merge into it cleanly.
                if var collision = try fetchByFingerprint(newFingerprint, on: db), collision.id != id {
                    collision.scopes = collision.scopes.union(existing.scopes)
                    collision.pinnedScopes = collision.pinnedScopes.union(existing.pinnedScopes).intersection(collision.scopes)
                    if (collision.customAlias?.isEmpty ?? true), let alias = existing.customAlias, !alias.isEmpty {
                        collision.customAlias = alias
                    }
                    collision.tags = WeaveAsset.normalizedTags(collision.tags + existing.tags)
                    collision.boardIDs = WeaveAsset.normalizedBoardIDs(collision.boardIDs + existing.boardIDs)
                    collision.updatedAt = now
                    let (mergedTitle, mergedSearchText) = Self.indexedFields(for: collision)
                    let mergedSmartMask = AssetSmartGroupMask.compute(for: collision)
                    let mergedPinyin = Self.computePinyinSearch(title: mergedTitle, searchText: mergedSearchText)

                    do {
                        let stmt = try prepare(
                            """
                            UPDATE assets
                            SET scopes_mask = ?, is_pinned = ?, pinned_scopes_mask = ?, updated_at = ?,
                                custom_alias = ?, tags_json = ?, title = ?, search_text = ?,
                                smart_group_mask = ?, pinyin_search = ?, board_ids_json = ?
                            WHERE id = ?;
                            """,
                            on: db
                        )
                        defer { sqlite3_finalize(stmt) }
                        bindInt64(Int64(Self.encodeScopes(collision.scopes)), at: 1, in: stmt)
                        bindInt64(collision.isPinned ? 1 : 0, at: 2, in: stmt)
                        bindInt64(Int64(Self.encodeScopes(collision.pinnedScopes)), at: 3, in: stmt)
                        bindDouble(now.timeIntervalSince1970, at: 4, in: stmt)
                        bindOptionalText(collision.customAlias, at: 5, in: stmt)
                        bindOptionalText(Self.encodeTagsJSON(collision.tags), at: 6, in: stmt)
                        bindText(mergedTitle, at: 7, in: stmt)
                        bindText(mergedSearchText, at: 8, in: stmt)
                        bindInt64(Int64(mergedSmartMask), at: 9, in: stmt)
                        bindOptionalText(mergedPinyin, at: 10, in: stmt)
                        bindOptionalText(Self.encodeUUIDListJSON(collision.boardIDs), at: 11, in: stmt)
                        bindText(collision.id.uuidString, at: 12, in: stmt)
                        try stepDone(stmt, on: db)
                    }
                    try upsertFTSEntry(id: collision.id, title: mergedTitle, searchText: mergedSearchText, pinyinSearch: mergedPinyin, on: db)

                    // Editing a shared text into a duplicate merges its identity. Preserve membership
                    // in every workset, retaining the existing position when both copies were members.
                    let memberships = try prepare(
                        "UPDATE OR IGNORE desk_workset_members SET asset_id = ? WHERE asset_id = ?;", on: db
                    )
                    defer { sqlite3_finalize(memberships) }
                    bindText(collision.id.uuidString, at: 1, in: memberships)
                    bindText(id.uuidString, at: 2, in: memberships)
                    try stepDone(memberships, on: db)

                    if case .managedBlob(let blobID, let ext) = existing.payloadLocation {
                        oldBlobToDelete = (blobID, ext)
                    }
                    do {
                        let delFTS = try prepare(
                            "DELETE FROM assets_fts WHERE rowid = (SELECT rowid FROM assets WHERE id = ?);",
                            on: db
                        )
                        defer { sqlite3_finalize(delFTS) }
                        bindText(id.uuidString, at: 1, in: delFTS)
                        try stepDone(delFTS, on: db)
                    }
                    do {
                        let delRow = try prepare("DELETE FROM assets WHERE id = ?;", on: db)
                        defer { sqlite3_finalize(delRow) }
                        bindText(id.uuidString, at: 1, in: delRow)
                        try stepDone(delRow, on: db)
                    }

                    let resolved = try fetchByID(collision.id, on: db)
                    try execute("COMMIT;", on: db)
                    if let (blobID, ext) = oldBlobToDelete {
                        clipboardBlobsPendingRemoval[blobID] = ext
                        do {
                            try await blobStore.deleteBlob(id: blobID, fileExtension: ext)
                            clipboardBlobsPendingRemoval.removeValue(forKey: blobID)
                        } catch {
                            // Retained in `clipboardBlobsPendingRemoval` for retry on next delete/reconcile pass.
                        }
                    }
                    return resolved
                }

                if case .managedBlob(let blobID, let ext) = existing.payloadLocation {
                    oldBlobToDelete = (blobID, ext)
                }
                let updatedAsset = WeaveAsset(
                    id: existing.id,
                    kind: existing.kind == .link ? .link : .text,
                    scopes: existing.scopes,
                    payloadLocation: .inlineText(newText),
                    plainText: nil,
                    contentFingerprint: newFingerprint,
                    sourceBundleID: existing.sourceBundleID,
                    pinnedScopes: existing.pinnedScopes,
                    sourceAvailability: .available,
                    byteCount: Int64(newText.utf8.count),
                    createdAt: existing.createdAt,
                    updatedAt: now,
                    customAlias: existing.customAlias,
                    tags: existing.tags
                )
                let (title, searchText) = Self.indexedFields(for: updatedAsset)
                let smartGroupMask = AssetSmartGroupMask.compute(for: updatedAsset)
                let pinyinSearch = Self.computePinyinSearch(title: title, searchText: searchText)

                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET storage_kind = 'inline',
                        inline_text = ?,
                        blob_id = NULL,
                        blob_ext = NULL,
                        title = ?,
                        search_text = ?,
                        smart_group_mask = ?,
                        pinyin_search = ?,
                        content_fingerprint = ?,
                        byte_count = ?,
                        updated_at = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindText(newText, at: 1, in: stmt)
                bindText(title, at: 2, in: stmt)
                bindText(searchText, at: 3, in: stmt)
                bindInt64(Int64(smartGroupMask), at: 4, in: stmt)
                bindOptionalText(pinyinSearch, at: 5, in: stmt)
                bindText(newFingerprint, at: 6, in: stmt)
                bindInt64(updatedAsset.byteCount, at: 7, in: stmt)
                bindDouble(now.timeIntervalSince1970, at: 8, in: stmt)
                bindText(id.uuidString, at: 9, in: stmt)
                try stepDone(stmt, on: db)

                try upsertFTSEntry(id: id, title: title, searchText: searchText, pinyinSearch: pinyinSearch, on: db)
                let reloaded = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                if let (blobID, ext) = oldBlobToDelete {
                    clipboardBlobsPendingRemoval[blobID] = ext
                    do {
                        try await blobStore.deleteBlob(id: blobID, fileExtension: ext)
                        clipboardBlobsPendingRemoval.removeValue(forKey: blobID)
                    } catch {
                        // Retained in `clipboardBlobsPendingRemoval` for retry on next delete/reconcile pass.
                    }
                }
                return reloaded
            } catch {
                rollbackTransaction(on: db, operation: "updateTextContent.rollback")
                throw error
            }
        }
    }

    /// Updates user-assigned alias and custom tags on an existing asset and synchronizes `assets_fts` (`CLP-20`).
    @discardableResult
    public func updateMetadata(
        id: UUID,
        customAlias: String?,
        tags: [String],
        in scope: RetentionScope? = nil,
        ifUnchangedSince snapshot: WeaveAsset? = nil
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                guard var existing = try fetchByID(id, on: db),
                      scope.map(existing.scopes.contains) ?? true else {
                    try execute("ROLLBACK;", on: db)
                    return nil
                }
                if let snapshot, snapshot.customAlias != existing.customAlias || snapshot.tags != existing.tags {
                    try execute("ROLLBACK;", on: db)
                    return nil
                }
                let indexed = try fetchIndexedFields(id: id, on: db)
                let preservedTitle = Self.preservedDescriptiveTitle(storedTitle: indexed?.title, asset: existing)
                // Keep any importer-provided filename/OCR after the generated search fields.
                // Discard the old generated fields so cleared aliases and tags stop matching.
                let oldBase = existing.defaultSearchableText
                let previous = indexed?.search ?? ""
                let supplemental = previous.hasPrefix(oldBase)
                    ? String(previous.dropFirst(oldBase.count)) : previous
                let trimmedAlias = customAlias?.trimmingCharacters(in: .whitespacesAndNewlines)
                existing.customAlias = (trimmedAlias?.isEmpty == false) ? trimmedAlias : nil
                existing.tags = WeaveAsset.normalizedTags(tags)

                let (title, searchText) = Self.indexedFields(
                    for: existing,
                    fallbackTitle: preservedTitle,
                    supplementalSearchText: [preservedTitle, supplemental].compactMap { $0 }.joined(separator: "\n")
                )
                let pinyinSearch = Self.computePinyinSearch(title: title, searchText: searchText)
                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET custom_alias = ?, tags_json = ?, title = ?, search_text = ?, pinyin_search = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindOptionalText(existing.customAlias, at: 1, in: stmt)
                bindOptionalText(Self.encodeTagsJSON(existing.tags), at: 2, in: stmt)
                bindText(title, at: 3, in: stmt)
                bindText(searchText, at: 4, in: stmt)
                bindOptionalText(pinyinSearch, at: 5, in: stmt)
                bindText(id.uuidString, at: 6, in: stmt)
                try stepDone(stmt, on: db)

                try upsertFTSEntry(id: id, title: title, searchText: searchText, pinyinSearch: pinyinSearch, on: db)
                let reloaded = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return reloaded
            } catch {
                rollbackTransaction(on: db, operation: "updateMetadata.rollback")
                throw error
            }
        }
    }

    /// Updates Pinboard memberships for an existing asset (`CLP-P1-01`).
    @discardableResult
    public func updateBoardMembership(id: UUID, boardIDs: [UUID]) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            let normalized = WeaveAsset.normalizedBoardIDs(boardIDs)
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare("UPDATE assets SET board_ids_json = ? WHERE id = ?;", on: db)
                defer { sqlite3_finalize(stmt) }
                bindOptionalText(Self.encodeUUIDListJSON(normalized), at: 1, in: stmt)
                bindText(id.uuidString, at: 2, in: stmt)
                try stepDone(stmt, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                rollbackTransaction(on: db, operation: "updateBoardMembership.rollback")
                throw error
            }
        }
    }

    /// Removes references to a deleted Pinboard from all assets without deleting the assets themselves (`CLP-P1-01`).
    public func removeBoardReferences(boardID: UUID) async throws {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let selectStmt = try prepare(
                    """
                    SELECT id, board_ids_json FROM assets
                    WHERE board_ids_json IS NOT NULL
                      AND EXISTS (SELECT 1 FROM json_each(board_ids_json) WHERE LOWER(value) = LOWER(?));
                    """,
                    on: db
                )
                defer { sqlite3_finalize(selectStmt) }
                bindText(boardID.uuidString, at: 1, in: selectStmt)
                var updates: [(String, [UUID])] = []
                while true {
                    let rc = sqlite3_step(selectStmt)
                    if rc == SQLITE_ROW {
                        if let assetID = Self.columnText(at: 0, in: selectStmt) {
                            let remaining = Self.decodeUUIDListJSON(Self.columnText(at: 1, in: selectStmt)).filter { $0 != boardID }
                            updates.append((assetID, remaining))
                        }
                    } else if rc == SQLITE_DONE {
                        break
                    } else {
                        throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
                    }
                }
                if !updates.isEmpty {
                    let updateStmt = try prepare("UPDATE assets SET board_ids_json = ? WHERE id = ?;", on: db)
                    defer { sqlite3_finalize(updateStmt) }
                    for (assetID, remaining) in updates {
                        sqlite3_reset(updateStmt)
                        sqlite3_clear_bindings(updateStmt)
                        bindOptionalText(Self.encodeUUIDListJSON(remaining), at: 1, in: updateStmt)
                        bindText(assetID, at: 2, in: updateStmt)
                        try stepDone(updateStmt, on: db)
                    }
                }
                try execute("COMMIT;", on: db)
            } catch {
                rollbackTransaction(on: db, operation: "removeBoardReferences.rollback")
                throw error
            }
        }
    }

    /// Saves a non-destructive capture edit: preserves the original pristine capture blob, stages and commits
    /// a newly rendered output blob for downstream consumers (Desk / Weft / Copy / Drag), persists `projectJSON`,
    /// and reclaims any superseded intermediate rendered blob (`CAP-P0-03`).
    @discardableResult
    public func saveCaptureProjectEdit(
        id: UUID,
        renderedBlobData: Data,
        renderedExtension: String,
        projectJSON: String?,
        now: Date = Date()
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            managedPublishesInFlight += 1
            defer { managedPublishesInFlight -= 1 }
            if let blobReconciliation {
                _ = try await blobReconciliation.value
            }
            let ownership = try await blobStore.acquireOwnershipLease()
            defer { ownership?.release() }

            let sanitizedExt = ManagedBlobStore.sanitizeExtension(renderedExtension)
            let newBlobID = UUID()
            _ = try await storeManagedBlob(id: newBlobID, data: renderedBlobData, fileExtension: sanitizedExt)

            var supersededIntermediateBlob: (UUID, String)?
            let db = try await openHandle()
            do {
                try execute("BEGIN IMMEDIATE;", on: db)
                do {
                    guard let project = try fetchCaptureProjectRow(id: id, on: db) else {
                        try execute("ROLLBACK;", on: db)
                        await discardStagedBlobs([newBlobID: sanitizedExt])
                        return nil
                    }

                    let preservedOriginalID = project.originalBlobID
                    let preservedOriginalExt = project.originalBlobExtension
                    if project.currentBlobID != preservedOriginalID {
                        supersededIntermediateBlob = (project.currentBlobID, project.currentBlobExtension)
                    }

                    let stmt = try prepare(
                        """
                        UPDATE assets
                        SET blob_id = ?,
                            blob_ext = ?,
                            original_blob_id = ?,
                            original_blob_ext = ?,
                            capture_project_json = ?,
                            byte_count = ?,
                            updated_at = ?
                        WHERE id = ?;
                        """,
                        on: db
                    )
                    defer { sqlite3_finalize(stmt) }
                    bindText(newBlobID.uuidString, at: 1, in: stmt)
                    bindText(sanitizedExt, at: 2, in: stmt)
                    bindText(preservedOriginalID.uuidString, at: 3, in: stmt)
                    bindText(preservedOriginalExt, at: 4, in: stmt)
                    let cleanedJSON = projectJSON?.trimmingCharacters(in: .whitespacesAndNewlines)
                    bindOptionalText((cleanedJSON?.isEmpty == false) ? cleanedJSON : nil, at: 5, in: stmt)
                    bindInt64(Int64(renderedBlobData.count), at: 6, in: stmt)
                    bindDouble(now.timeIntervalSince1970, at: 7, in: stmt)
                    bindText(id.uuidString, at: 8, in: stmt)
                    try stepDone(stmt, on: db)

                    let updated = try fetchByID(id, on: db)
                    try execute("COMMIT;", on: db)
                    if let (oldID, oldExt) = supersededIntermediateBlob {
                        await WeaveBoundaryDiagnostics.runAsync(
                            domain: .sqlite,
                            operation: "saveCaptureProjectEdit.deleteSupersededBlob",
                            suppressNotFound: true
                        ) {
                            try await blobStore.deleteBlob(id: oldID, fileExtension: oldExt)
                        }
                    }
                    return updated
                } catch {
                    rollbackTransaction(on: db, operation: "saveCaptureProjectEdit.rollback")
                    throw error
                }
            } catch {
                await discardStagedBlobs([newBlobID: sanitizedExt])
                throw error
            }
        }
    }

    /// Reverts a non-destructively edited capture back to its pristine original blob and clears `capture_project_json` (`CAP-P0-03`).
    @discardableResult
    public func revertCaptureProjectToOriginal(
        id: UUID,
        now: Date = Date()
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            managedPublishesInFlight += 1
            defer { managedPublishesInFlight -= 1 }
            if let blobReconciliation {
                _ = try await blobReconciliation.value
            }
            let ownership = try await blobStore.acquireOwnershipLease()
            defer { ownership?.release() }

            let readDB = try await openHandle()
            guard let project = try fetchCaptureProjectRow(id: id, on: readDB) else {
                return nil
            }
            let originalData = try await readManagedBlob(
                id: project.originalBlobID,
                fileExtension: project.originalBlobExtension
            )
            let intermediateToDelete: (UUID, String)? =
                (project.currentBlobID != project.originalBlobID)
                    ? (project.currentBlobID, project.currentBlobExtension)
                    : nil

            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET blob_id = ?,
                        blob_ext = ?,
                        capture_project_json = NULL,
                        byte_count = ?,
                        updated_at = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindText(project.originalBlobID.uuidString, at: 1, in: stmt)
                bindText(project.originalBlobExtension, at: 2, in: stmt)
                bindInt64(Int64(originalData.count), at: 3, in: stmt)
                bindDouble(now.timeIntervalSince1970, at: 4, in: stmt)
                bindText(id.uuidString, at: 5, in: stmt)
                try stepDone(stmt, on: db)

                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                if let (oldID, oldExt) = intermediateToDelete {
                    await WeaveBoundaryDiagnostics.runAsync(
                        domain: .sqlite,
                        operation: "revertCaptureProject.deleteIntermediateBlob",
                        suppressNotFound: true
                    ) {
                        try await blobStore.deleteBlob(id: oldID, fileExtension: oldExt)
                    }
                }
                return updated
            } catch {
                rollbackTransaction(on: db, operation: "revertCaptureProject.rollback")
                throw error
            }
        }
    }
}
