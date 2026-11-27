import Foundation
import SQLite3

public struct SourceAppCount: Sendable, Equatable, Identifiable {
    public let bundleID: String
    public let count: Int
    public var id: String { bundleID }

    public init(bundleID: String, count: Int) {
        self.bundleID = bundleID
        self.count = count
    }
}

public struct AssetScopeSummary: Sendable, Equatable {
    public let totalCount: Int
    public let pinnedCount: Int
    public let countsByKind: [AssetKind: Int]

    public init(totalCount: Int, pinnedCount: Int, countsByKind: [AssetKind: Int]) {
        self.totalCount = totalCount
        self.pinnedCount = pinnedCount
        self.countsByKind = countsByKind
    }
}

public enum SQLiteRepositoryError: Error, Equatable, Sendable {
    case openFailed(Int32, String)
    case prepareFailed(Int32, String)
    case executionFailed(Int32, String)
    case closed
    case corruptRecord(String)
}

private let sqliteTransientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

extension WeaveAsset {
    /// Returns the user-assigned alias when present, falling back to `defaultDisplayTitle` (`CLP-20`).
    public var preferredDisplayTitle: String {
        if let customAlias, !customAlias.isEmpty {
            return customAlias
        }
        return defaultDisplayTitle
    }

    /// Concise single-line display summary derived from `payloadLocation` and companion `plainText`.
    public var defaultDisplayTitle: String {
        switch payloadLocation {
        case .inlineText(let text):
            return Self.conciseDisplayTitle(from: text, fallback: kind.rawValue)
        case .managedBlob(_, let fileExtension):
            if kind == .text, let plainText, !plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return Self.conciseDisplayTitle(from: plainText, fallback: "\(kind.rawValue.uppercased()) (\(fileExtension))")
            }
            return "\(kind.rawValue.uppercased()) (\(fileExtension))"
        case .externalReference(_, let lastKnownPath):
            let name = URL(fileURLWithPath: lastKnownPath).lastPathComponent
            return name.isEmpty ? lastKnownPath : name
        }
    }

    public var defaultSearchableText: String {
        let base: String = {
            switch payloadLocation {
            case .inlineText(let text):
                return String(text.prefix(65_536))
            case .managedBlob(let blobID, let fileExtension):
                if let plainText, !plainText.isEmpty {
                    if kind == .image {
                        return "\(kind.rawValue) \(fileExtension) \(String(plainText.prefix(65_536)))"
                    }
                    return String(plainText.prefix(65_536))
                }
                return "\(kind.rawValue) \(fileExtension) \(blobID.uuidString)"
            case .externalReference(_, let lastKnownPath):
                return lastKnownPath
            }
        }()
        let meta = ([customAlias].compactMap { $0 } + tags).joined(separator: " ")
        return meta.isEmpty ? base : "\(meta)\n\(base)"
    }

    private static func conciseDisplayTitle(from text: String, fallback: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return fallback }
        let firstLine = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? trimmed
        if firstLine.count <= 96 { return firstLine }
        return String(firstLine.prefix(96))
    }
}

/// Native macOS `libsqlite3` + FTS5 local storage repository (ADR-020).
/// Supports `.persistent` (WAL + Foreign Keys) and zero-disk `.memoryOnly` (`:memory:`),
/// while coordinating with `ManagedBlobStore` and never touching external user files.
public actor SQLiteAssetRepository: AssetRepository {
    public enum Mode: Sendable, Equatable {
        case persistent(databaseURL: URL)
        case memoryOnly
    }

    private final class ConnectionBox: @unchecked Sendable {
        var pointer: OpaquePointer?

        init(pointer: OpaquePointer) {
            self.pointer = pointer
        }

        func close() {
            if let pointer {
                sqlite3_close_v2(pointer)
                self.pointer = nil
            }
        }

        deinit {
            close()
        }
    }

    public static let currentSchemaVersion: Int32 = 2

    public let mode: Mode
    public let blobStore: ManagedBlobStore
    private let connection: ConnectionBox

    public init(mode: Mode, blobStore: ManagedBlobStore) throws {
        self.mode = mode
        self.blobStore = blobStore

        var handle: OpaquePointer?
        let path: String
        switch mode {
        case .memoryOnly:
            path = ":memory:"
        case .persistent(let databaseURL):
            guard databaseURL.isFileURL else {
                throw SQLiteRepositoryError.openFailed(SQLITE_MISUSE, "Database URL must be a file URL")
            }
            let dir = databaseURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            path = databaseURL.path
        }

        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let status = sqlite3_open_v2(path, &handle, flags, nil)
        guard status == SQLITE_OK, let handle else {
            let msg = handle.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "sqlite3_open_v2 failed"
            if let handle { sqlite3_close_v2(handle) }
            throw SQLiteRepositoryError.openFailed(status, msg)
        }

        do {
            try Self.configurePragmas(on: handle, persistent: mode != .memoryOnly)
            try Self.createSchema(on: handle)
            try Self.migrateSchemaIfNeeded(on: handle)
        } catch {
            sqlite3_close_v2(handle)
            throw error
        }
        self.connection = ConnectionBox(pointer: handle)
    }

    public func close() {
        connection.close()
    }

    public func storeManagedBlob(id: UUID, data: Data, fileExtension: String) async throws -> String {
        try await blobStore.writeBlob(id: id, data: data, fileExtension: fileExtension)
    }

    public func readManagedBlob(id: UUID, fileExtension: String) async throws -> Data {
        try await blobStore.readBlob(id: id, fileExtension: fileExtension)
    }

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
        let db = try openHandle()
        try execute("BEGIN IMMEDIATE;", on: db)
        do {
            if let existing = try fetchByFingerprint(asset.contentFingerprint, on: db) {
                var merged = existing
                merged.scopes.formUnion(asset.scopes)
                merged.updatedAt = asset.updatedAt
                if asset.sourceBundleID != nil { merged.sourceBundleID = asset.sourceBundleID }
                if let incomingPlain = asset.plainText, !incomingPlain.isEmpty {
                    merged.plainText = incomingPlain
                }
                if let incomingAlias = asset.customAlias, !incomingAlias.isEmpty {
                    merged.customAlias = incomingAlias
                }
                if !asset.tags.isEmpty {
                    merged.tags = WeaveAsset.normalizedTags(merged.tags + asset.tags)
                }
                let mergedMask = Self.encodeScopes(merged.scopes)
                let persistedInlineText: String? = {
                    switch merged.payloadLocation {
                    case .inlineText(let text): return text
                    case .managedBlob: return merged.plainText
                    case .externalReference: return nil
                    }
                }()
                let effectiveTitle = merged.customAlias ?? title
                let metaTokens = ([merged.customAlias].compactMap { $0 } + merged.tags).joined(separator: " ")
                let effectiveSearchText = metaTokens.isEmpty ? searchText : "\(metaTokens)\n\(searchText)"

                let updateSQL = """
                    UPDATE assets
                    SET scopes_mask = ?, source_bundle_id = ?, updated_at = ?, title = ?, search_text = ?, inline_text = ?, custom_alias = ?, tags_json = ?
                    WHERE id = ?;
                    """
                let stmt = try prepare(updateSQL, on: db)
                defer { sqlite3_finalize(stmt) }
                bindInt64(Int64(mergedMask), at: 1, in: stmt)
                bindOptionalText(merged.sourceBundleID, at: 2, in: stmt)
                bindDouble(merged.updatedAt.timeIntervalSince1970, at: 3, in: stmt)
                bindText(effectiveTitle, at: 4, in: stmt)
                bindText(effectiveSearchText, at: 5, in: stmt)
                bindOptionalText(persistedInlineText, at: 6, in: stmt)
                bindOptionalText(merged.customAlias, at: 7, in: stmt)
                bindOptionalText(Self.encodeTagsJSON(merged.tags), at: 8, in: stmt)
                bindText(merged.id.uuidString, at: 9, in: stmt)
                try stepDone(stmt, on: db)

                try upsertFTSEntry(id: merged.id, title: effectiveTitle, searchText: effectiveSearchText, on: db)
                try execute("COMMIT;", on: db)
                return merged
            }

            let insertSQL = """
                INSERT INTO assets (
                    id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                    bookmark_data, last_known_path, title, search_text, content_fingerprint,
                    source_bundle_id, is_pinned, source_availability, byte_count, created_at, updated_at,
                    custom_alias, tags_json
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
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
            bindInt64(asset.isPinned ? 1 : 0, at: 14, in: stmt)
            bindText(asset.sourceAvailability.rawValue, at: 15, in: stmt)
            bindInt64(asset.byteCount, at: 16, in: stmt)
            bindDouble(asset.createdAt.timeIntervalSince1970, at: 17, in: stmt)
            bindDouble(asset.updatedAt.timeIntervalSince1970, at: 18, in: stmt)
            bindOptionalText(asset.customAlias, at: 19, in: stmt)
            bindOptionalText(Self.encodeTagsJSON(asset.tags), at: 20, in: stmt)
            try stepDone(stmt, on: db)

            try upsertFTSEntry(id: asset.id, title: title, searchText: searchText, on: db)
            try execute("COMMIT;", on: db)
            return asset
        } catch {
            try? execute("ROLLBACK;", on: db)
            throw error
        }
    }

    public func query(_ filter: AssetQuery) async throws -> [WeaveAsset] {
        let db = try openHandle()
        var clauses: [String] = []
        enum BindValue {
            case text(String)
            case int(Int64)
        }
        var bindings: [BindValue] = []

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
        if filter.pinnedOnly {
            clauses.append("a.is_pinned = 1")
        }
        if let prefix = filter.contentFingerprintPrefix {
            clauses.append("instr(a.content_fingerprint, ?) = 1")
            bindings.append(.text(prefix))
        }

        let trimmedQuery = filter.searchText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedQuery.isEmpty {
            let escapedLike = "%" + Self.escapeLike(trimmedQuery) + "%"
            if let ftsQuery = Self.buildFTSMatchExpression(for: trimmedQuery) {
                if Self.isPureASCIITokenQuery(trimmedQuery) {
                    clauses.append("a.id IN (SELECT asset_id FROM assets_fts WHERE assets_fts MATCH ?)")
                    bindings.append(.text(ftsQuery))
                } else {
                    clauses.append("(a.id IN (SELECT asset_id FROM assets_fts WHERE assets_fts MATCH ?) OR LOWER(a.title) LIKE LOWER(?) ESCAPE '\\' OR LOWER(a.search_text) LIKE LOWER(?) ESCAPE '\\')")
                    bindings.append(.text(ftsQuery))
                    bindings.append(.text(escapedLike))
                    bindings.append(.text(escapedLike))
                }
            } else {
                clauses.append("(LOWER(a.title) LIKE LOWER(?) ESCAPE '\\' OR LOWER(a.search_text) LIKE LOWER(?) ESCAPE '\\')")
                bindings.append(.text(escapedLike))
                bindings.append(.text(escapedLike))
            }
        }

        let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        let limitClause = filter.limit.map { _ in "LIMIT ?" } ?? ""
        let sql = """
            SELECT a.id, a.kind, a.scopes_mask, a.storage_kind, a.inline_text, a.blob_id, a.blob_ext,
                   a.bookmark_data, a.last_known_path, a.content_fingerprint, a.source_bundle_id,
                   a.is_pinned, a.source_availability, a.byte_count, a.created_at, a.updated_at,
                   a.custom_alias, a.tags_json
            FROM assets a
            \(whereClause)
            ORDER BY a.is_pinned DESC, a.updated_at DESC
            \(limitClause);
            """

        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }

        var paramIndex: Int32 = 1
        for value in bindings {
            switch value {
            case .text(let s): bindText(s, at: paramIndex, in: stmt)
            case .int(let n): bindInt64(n, at: paramIndex, in: stmt)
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

    public func setPinned(id: UUID, pinned: Bool) async throws -> WeaveAsset? {
        let db = try openHandle()
        try execute("BEGIN IMMEDIATE;", on: db)
        do {
            let stmt = try prepare("UPDATE assets SET is_pinned = ? WHERE id = ?;", on: db)
            defer { sqlite3_finalize(stmt) }
            bindInt64(pinned ? 1 : 0, at: 1, in: stmt)
            bindText(id.uuidString, at: 2, in: stmt)
            try stepDone(stmt, on: db)
            let updated = try fetchByID(id, on: db)
            try execute("COMMIT;", on: db)
            return updated
        } catch {
            try? execute("ROLLBACK;", on: db)
            throw error
        }
    }

    public func promoteToDesk(id: UUID) async throws -> WeaveAsset? {
        let db = try openHandle()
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
            try? execute("ROLLBACK;", on: db)
            throw error
        }
    }

    /// Updates only `source_availability` on an existing asset (e.g. marking missing external files cleanly).
    @discardableResult
    public func updateSourceAvailability(id: UUID, availability: SourceAvailability) async throws -> WeaveAsset? {
        let db = try openHandle()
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
            try? execute("ROLLBACK;", on: db)
            throw error
        }
    }

    /// Rebinds a relocated external file bookmark and last-known path while preserving the asset ID and Desk scopes.
    @discardableResult
    public func updateExternalReference(
        id: UUID,
        bookmarkData: Data,
        lastKnownPath: String,
        availability: SourceAvailability = .available
    ) async throws -> WeaveAsset? {
        let db = try openHandle()
        try execute("BEGIN IMMEDIATE;", on: db)
        do {
            let fileName = URL(fileURLWithPath: lastKnownPath).lastPathComponent
            let title = fileName.isEmpty ? lastKnownPath : fileName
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
            bindText(lastKnownPath, at: 4, in: stmt)
            bindText(availability.rawValue, at: 5, in: stmt)
            bindDouble(Date().timeIntervalSince1970, at: 6, in: stmt)
            bindText(id.uuidString, at: 7, in: stmt)
            try stepDone(stmt, on: db)
            try upsertFTSEntry(id: id, title: title, searchText: lastKnownPath, on: db)
            let updated = try fetchByID(id, on: db)
            try execute("COMMIT;", on: db)
            return updated
        } catch {
            try? execute("ROLLBACK;", on: db)
            throw error
        }
    }

    public func remove(ids: Set<UUID>) async throws {
        guard !ids.isEmpty else { return }
        let db = try openHandle()
        var blobsToDelete: [(UUID, String)] = []

        try execute("BEGIN IMMEDIATE;", on: db)
        do {
            for id in ids {
                if let existing = try fetchByID(id, on: db),
                   case .managedBlob(let blobID, let ext) = existing.payloadLocation {
                    blobsToDelete.append((blobID, ext))
                }
                let delFTS = try prepare("DELETE FROM assets_fts WHERE asset_id = ?;", on: db)
                bindText(id.uuidString, at: 1, in: delFTS)
                try stepDone(delFTS, on: db)
                sqlite3_finalize(delFTS)

                let delAsset = try prepare("DELETE FROM assets WHERE id = ?;", on: db)
                bindText(id.uuidString, at: 1, in: delAsset)
                try stepDone(delAsset, on: db)
                sqlite3_finalize(delAsset)
            }
            try execute("COMMIT;", on: db)
        } catch {
            try? execute("ROLLBACK;", on: db)
            throw error
        }

        // Delete ONLY owned managed blobs; external user files are never touched (ADR-009).
        for (blobID, ext) in blobsToDelete {
            try await blobStore.deleteBlob(id: blobID, fileExtension: ext)
        }
    }

    public func clearClipboardHistory() async throws {
        let db = try openHandle()
        let clipboardBit = Self.scopeBit(for: .clipboardHistory)
        let deskBit = Self.scopeBit(for: .deskResident)
        var blobsToDelete: [(UUID, String)] = []

        try execute("BEGIN IMMEDIATE;", on: db)
        do {
            let collectSQL = """
                SELECT id, blob_id, blob_ext
                FROM assets
                WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) = 0 AND storage_kind = 'blob';
                """
            let collectStmt = try prepare(collectSQL, on: db)
            defer { sqlite3_finalize(collectStmt) }
            bindInt64(Int64(clipboardBit), at: 1, in: collectStmt)
            bindInt64(Int64(deskBit), at: 2, in: collectStmt)
            while true {
                let rc = sqlite3_step(collectStmt)
                if rc == SQLITE_ROW {
                    if let blobStr = Self.columnText(at: 1, in: collectStmt),
                       let blobUUID = UUID(uuidString: blobStr) {
                        let ext = Self.columnText(at: 2, in: collectStmt) ?? "bin"
                        blobsToDelete.append((blobUUID, ext))
                    }
                } else if rc == SQLITE_DONE {
                    break
                } else {
                    throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
                }
            }

            // Preserve items also saved to Weave Desk by removing only the clipboard bit.
            let stripStmt = try prepare(
                "UPDATE assets SET scopes_mask = (scopes_mask & ?) WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) != 0;",
                on: db
            )
            defer { sqlite3_finalize(stripStmt) }
            bindInt64(Int64(~clipboardBit), at: 1, in: stripStmt)
            bindInt64(Int64(clipboardBit), at: 2, in: stripStmt)
            bindInt64(Int64(deskBit), at: 3, in: stripStmt)
            try stepDone(stripStmt, on: db)

            // Delete FTS + asset rows belonging exclusively to clipboardHistory.
            let deleteFTSStmt = try prepare(
                "DELETE FROM assets_fts WHERE asset_id IN (SELECT id FROM assets WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) = 0);",
                on: db
            )
            defer { sqlite3_finalize(deleteFTSStmt) }
            bindInt64(Int64(clipboardBit), at: 1, in: deleteFTSStmt)
            bindInt64(Int64(deskBit), at: 2, in: deleteFTSStmt)
            try stepDone(deleteFTSStmt, on: db)

            let deleteStmt = try prepare(
                "DELETE FROM assets WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) = 0;",
                on: db
            )
            defer { sqlite3_finalize(deleteStmt) }
            bindInt64(Int64(clipboardBit), at: 1, in: deleteStmt)
            bindInt64(Int64(deskBit), at: 2, in: deleteStmt)
            try stepDone(deleteStmt, on: db)

            try execute("COMMIT;", on: db)
        } catch {
            try? execute("ROLLBACK;", on: db)
            throw error
        }

        for (blobID, ext) in blobsToDelete {
            try await blobStore.deleteBlob(id: blobID, fileExtension: ext)
        }
    }

    /// Enforces ADR-009 rolling retention caps (age days, optional short-lived ephemeral burn, max item count,
    /// soft blob limit) exclusively on unpinned clipboard-only items (`CLP-23`).
    @discardableResult
    public func enforceRetention(settings: UserSettings, now: Date = Date()) async throws -> Int {
        var cutoff = now.addingTimeInterval(-Double(max(1, settings.clipboardRetentionDays)) * 86_400).timeIntervalSince1970
        if let burnMinutes = settings.ephemeralBurnMinutes, burnMinutes > 0 {
            let burnCutoff = now.addingTimeInterval(-Double(burnMinutes) * 60.0).timeIntervalSince1970
            cutoff = max(cutoff, burnCutoff)
        }
        let clipboardItems = try await query(AssetQuery(scope: .clipboardHistory))
        let unpinnedClipboardOnly = clipboardItems.filter { item in
            !item.isPinned && !item.scopes.contains(.deskResident)
        }

        var idsToEvict = Set<UUID>()
        for item in unpinnedClipboardOnly where item.updatedAt.timeIntervalSince1970 < cutoff {
            idsToEvict.insert(item.id)
        }

        let remainingByRecency = unpinnedClipboardOnly.filter { !idsToEvict.contains($0.id) }
        if remainingByRecency.count > settings.clipboardMaxItems {
            for overflow in remainingByRecency.dropFirst(max(0, settings.clipboardMaxItems)) {
                idsToEvict.insert(overflow.id)
            }
        }

        var runningBlobBytes = try await blobStore.totalManagedBytes()
        if runningBlobBytes > settings.clipboardManagedBlobSoftLimitBytes {
            for candidate in remainingByRecency.reversed() where !idsToEvict.contains(candidate.id) {
                guard runningBlobBytes > settings.clipboardManagedBlobSoftLimitBytes else { break }
                if candidate.payloadLocation.ownedBlobID != nil {
                    idsToEvict.insert(candidate.id)
                    runningBlobBytes = max(0, runningBlobBytes - candidate.byteCount)
                }
            }
        }

        if !idsToEvict.isEmpty {
            try await remove(ids: idsToEvict)
        }
        return idsToEvict.count
    }

    /// Reads `PRAGMA user_version` for schema migration & diagnostic inspection (`DATA-01`).
    public func schemaVersion() throws -> Int32 {
        let db = try openHandle()
        let stmt = try prepare("PRAGMA user_version;", on: db)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), Self.lastErrorMessage(db))
        }
        return Int32(sqlite3_column_int(stmt, 0))
    }

    /// Aggregates top recorded source application bundle IDs for filtering (`CLP-05`).
    public func distinctSourceBundleIDs(scope: RetentionScope, limit: Int = 12) async throws -> [SourceAppCount] {
        let db = try openHandle()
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

    /// Indexes locally recognized Vision OCR text on an image asset for full-text search & quick copy (`CLP-06`).
    @discardableResult
    public func updateImageOCRText(id: UUID, ocrText: String) async throws -> WeaveAsset? {
        let cleaned = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let db = try openHandle()
        try execute("BEGIN IMMEDIATE;", on: db)
        do {
            guard var existing = try fetchByID(id, on: db), existing.kind == .image else {
                try execute("COMMIT;", on: db)
                return nil
            }
            existing.plainText = cleaned
            let title = existing.defaultDisplayTitle
            let searchText = existing.defaultSearchableText

            let stmt = try prepare(
                "UPDATE assets SET inline_text = ?, search_text = ? WHERE id = ?;",
                on: db
            )
            defer { sqlite3_finalize(stmt) }
            bindText(cleaned, at: 1, in: stmt)
            bindText(searchText, at: 2, in: stmt)
            bindText(id.uuidString, at: 3, in: stmt)
            try stepDone(stmt, on: db)

            try upsertFTSEntry(id: id, title: title, searchText: searchText, on: db)
            let updated = try fetchByID(id, on: db)
            try execute("COMMIT;", on: db)
            return updated
        } catch {
            try? execute("ROLLBACK;", on: db)
            throw error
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
        let db = try openHandle()
        var oldBlobToDelete: (UUID, String)?

        try execute("BEGIN IMMEDIATE;", on: db)
        do {
            guard let existing = try fetchByID(id, on: db) else {
                try execute("COMMIT;", on: db)
                return nil
            }
            // If another record already holds the exact target fingerprint, bump & merge into it cleanly.
            if let collision = try fetchByFingerprint(newFingerprint, on: db), collision.id != id {
                let mergedScopes = collision.scopes.union(existing.scopes)
                let mergedPinned = collision.isPinned || existing.isPinned
                let stmt = try prepare(
                    "UPDATE assets SET scopes_mask = ?, is_pinned = ?, updated_at = ? WHERE id = ?;",
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindInt64(Int64(Self.encodeScopes(mergedScopes)), at: 1, in: stmt)
                bindInt64(mergedPinned ? 1 : 0, at: 2, in: stmt)
                bindDouble(now.timeIntervalSince1970, at: 3, in: stmt)
                bindText(collision.id.uuidString, at: 4, in: stmt)
                try stepDone(stmt, on: db)

                if case .managedBlob(let blobID, let ext) = existing.payloadLocation {
                    oldBlobToDelete = (blobID, ext)
                }
                let delFTS = try prepare("DELETE FROM assets_fts WHERE asset_id = ?;", on: db)
                bindText(id.uuidString, at: 1, in: delFTS)
                try stepDone(delFTS, on: db)
                sqlite3_finalize(delFTS)

                let delRow = try prepare("DELETE FROM assets WHERE id = ?;", on: db)
                bindText(id.uuidString, at: 1, in: delRow)
                try stepDone(delRow, on: db)
                sqlite3_finalize(delRow)

                let resolved = try fetchByID(collision.id, on: db)
                try execute("COMMIT;", on: db)
                if let (blobID, ext) = oldBlobToDelete {
                    try? await blobStore.deleteBlob(id: blobID, fileExtension: ext)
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
                isPinned: existing.isPinned,
                sourceAvailability: .available,
                byteCount: Int64(newText.utf8.count),
                createdAt: existing.createdAt,
                updatedAt: now
            )
            let title = updatedAsset.defaultDisplayTitle
            let searchText = updatedAsset.defaultSearchableText

            let stmt = try prepare(
                """
                UPDATE assets
                SET storage_kind = 'inline',
                    inline_text = ?,
                    blob_id = NULL,
                    blob_ext = NULL,
                    title = ?,
                    search_text = ?,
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
            bindText(newFingerprint, at: 4, in: stmt)
            bindInt64(updatedAsset.byteCount, at: 5, in: stmt)
            bindDouble(now.timeIntervalSince1970, at: 6, in: stmt)
            bindText(id.uuidString, at: 7, in: stmt)
            try stepDone(stmt, on: db)

            try upsertFTSEntry(id: id, title: title, searchText: searchText, on: db)
            let reloaded = try fetchByID(id, on: db)
            try execute("COMMIT;", on: db)
            if let (blobID, ext) = oldBlobToDelete {
                try? await blobStore.deleteBlob(id: blobID, fileExtension: ext)
            }
            return reloaded
        } catch {
            try? execute("ROLLBACK;", on: db)
            throw error
        }
    }

    /// Updates user-assigned alias and custom tags on an existing asset and synchronizes `assets_fts` (`CLP-20`).
    @discardableResult
    public func updateMetadata(
        id: UUID,
        customAlias: String?,
        tags: [String]
    ) async throws -> WeaveAsset? {
        let db = try openHandle()
        try execute("BEGIN IMMEDIATE;", on: db)
        do {
            guard var existing = try fetchByID(id, on: db) else {
                try execute("ROLLBACK;", on: db)
                return nil
            }
            let trimmedAlias = customAlias?.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.customAlias = (trimmedAlias?.isEmpty == false) ? trimmedAlias : nil
            existing.tags = WeaveAsset.normalizedTags(tags)

            let title = existing.preferredDisplayTitle
            let searchText = existing.defaultSearchableText
            let stmt = try prepare(
                """
                UPDATE assets
                SET custom_alias = ?, tags_json = ?, title = ?, search_text = ?
                WHERE id = ?;
                """,
                on: db
            )
            defer { sqlite3_finalize(stmt) }
            bindOptionalText(existing.customAlias, at: 1, in: stmt)
            bindOptionalText(Self.encodeTagsJSON(existing.tags), at: 2, in: stmt)
            bindText(title, at: 3, in: stmt)
            bindText(searchText, at: 4, in: stmt)
            bindText(id.uuidString, at: 5, in: stmt)
            try stepDone(stmt, on: db)

            try upsertFTSEntry(id: id, title: title, searchText: searchText, on: db)
            let reloaded = try fetchByID(id, on: db)
            try execute("COMMIT;", on: db)
            return reloaded
        } catch {
            try? execute("ROLLBACK;", on: db)
            throw error
        }
    }

    /// Returns distinct custom tags currently attached to assets in `scope`, sorted by frequency (`CLP-20`).
    public func distinctTags(scope: RetentionScope, limit: Int = 24) async throws -> [String] {
        let db = try openHandle()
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
            .map(\.label)
    }

    /// Aggregates per-kind and pinned counts via SQL `GROUP BY` without decoding payloads.
    public func summaryCounts(scope: RetentionScope) async throws -> AssetScopeSummary {
        let db = try openHandle()
        let sql = "SELECT kind, is_pinned, COUNT(*) FROM assets WHERE (scopes_mask & ?) != 0 GROUP BY kind, is_pinned;"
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

    /// Runs `PRAGMA quick_check(1)` + FTS5 drift check and transactionally rebuilds `assets_fts` if out of sync.
    /// Returns `true` if FTS5 index healing was performed.
    @discardableResult
    public func verifyAndHealIndex() async throws -> Bool {
        let db = try openHandle()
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
        var integrityOK = (assetCount == ftsCount)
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
            try execute("INSERT INTO assets_fts(asset_id, title, search_text) SELECT id, title, search_text FROM assets;", on: db)
            try execute("COMMIT;", on: db)
            return true
        } catch {
            try? execute("ROLLBACK;", on: db)
            throw error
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
        let db = try openHandle()
        var validBlobIDs = Set<UUID>()
        let stmt = try prepare("SELECT blob_id FROM assets WHERE blob_id IS NOT NULL;", on: db)
        defer { sqlite3_finalize(stmt) }
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                if let raw = Self.columnText(at: 0, in: stmt), let uuid = UUID(uuidString: raw) {
                    validBlobIDs.insert(uuid)
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return try await blobStore.reconcileOrphanedBlobs(keeping: validBlobIDs)
    }

    // MARK: - Private SQLite Helpers

    private func openHandle() throws -> OpaquePointer {
        guard let db = connection.pointer else { throw SQLiteRepositoryError.closed }
        return db
    }

    private static func configurePragmas(on db: OpaquePointer, persistent: Bool) throws {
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

    private static func createSchema(on db: OpaquePointer) throws {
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
                tags_json TEXT
            );
            CREATE INDEX IF NOT EXISTS idx_assets_order ON assets(is_pinned DESC, updated_at DESC);
            CREATE INDEX IF NOT EXISTS idx_assets_kind_order ON assets(kind, is_pinned DESC, updated_at DESC);
            CREATE VIRTUAL TABLE IF NOT EXISTS assets_fts USING fts5(
                asset_id UNINDEXED,
                title,
                search_text,
                tokenize = 'unicode61'
            );
            """
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        let msg = errMsg.map { String(cString: $0) } ?? ""
        sqlite3_free(errMsg)
        if rc != SQLITE_OK {
            throw SQLiteRepositoryError.executionFailed(rc, msg)
        }
    }

    private static func migrateSchemaIfNeeded(on db: OpaquePointer) throws {
        let stmt = try {
            var s: OpaquePointer?
            let rc = sqlite3_prepare_v2(db, "PRAGMA user_version;", -1, &s, nil)
            guard rc == SQLITE_OK, let s else {
                throw SQLiteRepositoryError.prepareFailed(rc, lastErrorMessage(db))
            }
            return s
        }()
        defer { sqlite3_finalize(stmt) }
        let version: Int32 = sqlite3_step(stmt) == SQLITE_ROW ? Int32(sqlite3_column_int(stmt, 0)) : 0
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
        if version < currentSchemaVersion {
            try execStatic("PRAGMA user_version = \(currentSchemaVersion);", on: db)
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

    private func upsertFTSEntry(id: UUID, title: String, searchText: String, on db: OpaquePointer) throws {
        let del = try prepare("DELETE FROM assets_fts WHERE asset_id = ?;", on: db)
        defer { sqlite3_finalize(del) }
        bindText(id.uuidString, at: 1, in: del)
        try stepDone(del, on: db)

        let ins = try prepare("INSERT INTO assets_fts (asset_id, title, search_text) VALUES (?, ?, ?);", on: db)
        defer { sqlite3_finalize(ins) }
        bindText(id.uuidString, at: 1, in: ins)
        bindText(title, at: 2, in: ins)
        bindText(searchText, at: 3, in: ins)
        try stepDone(ins, on: db)
    }

    private func fetchByID(_ id: UUID, on db: OpaquePointer) throws -> WeaveAsset? {
        let sql = """
            SELECT id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json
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

    private func fetchByFingerprint(_ fingerprint: String, on db: OpaquePointer) throws -> WeaveAsset? {
        let sql = """
            SELECT id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json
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

    private static func decodeAsset(from stmt: OpaquePointer) throws -> WeaveAsset {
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

        return WeaveAsset(
            id: id,
            kind: kind,
            scopes: scopes,
            payloadLocation: payload,
            plainText: companionPlainText,
            contentFingerprint: fingerprint,
            sourceBundleID: columnText(at: 10, in: stmt),
            isPinned: sqlite3_column_int64(stmt, 11) != 0,
            sourceAvailability: availability,
            byteCount: sqlite3_column_int64(stmt, 13),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 14)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 15)),
            customAlias: customAlias,
            tags: tags
        )
    }

    private static func encodeTagsJSON(_ tags: [String]) -> String? {
        let cleaned = WeaveAsset.normalizedTags(tags)
        guard !cleaned.isEmpty,
              let data = try? JSONEncoder().encode(cleaned),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }

    private static func decodeTagsJSON(_ raw: String?) -> [String] {
        guard let raw, let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return WeaveAsset.normalizedTags(decoded)
    }

    private func execute(_ sql: String, on db: OpaquePointer) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        let msg = errMsg.map { String(cString: $0) } ?? ""
        sqlite3_free(errMsg)
        if rc != SQLITE_OK {
            throw SQLiteRepositoryError.executionFailed(rc, msg)
        }
    }

    private func prepare(_ sql: String, on db: OpaquePointer) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else {
            throw SQLiteRepositoryError.prepareFailed(rc, Self.lastErrorMessage(db))
        }
        return stmt
    }

    private func stepDone(_ stmt: OpaquePointer, on db: OpaquePointer) throws {
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
    }

    private func bindText(_ value: String, at index: Int32, in stmt: OpaquePointer) {
        _ = value.withCString { ptr in
            sqlite3_bind_text(stmt, index, ptr, -1, sqliteTransientDestructor)
        }
    }

    private func bindOptionalText(_ value: String?, at index: Int32, in stmt: OpaquePointer) {
        if let value {
            bindText(value, at: index, in: stmt)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindBlob(_ data: Data, at index: Int32, in stmt: OpaquePointer) {
        if data.isEmpty {
            sqlite3_bind_zeroblob(stmt, index, 0)
        } else {
            _ = data.withUnsafeBytes { raw in
                sqlite3_bind_blob(stmt, index, raw.baseAddress, Int32(raw.count), sqliteTransientDestructor)
            }
        }
    }

    private func bindInt64(_ value: Int64, at index: Int32, in stmt: OpaquePointer) {
        sqlite3_bind_int64(stmt, index, value)
    }

    private func bindDouble(_ value: Double, at index: Int32, in stmt: OpaquePointer) {
        sqlite3_bind_double(stmt, index, value)
    }

    private static func columnText(at index: Int32, in stmt: OpaquePointer) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        return String(cString: ptr)
    }

    private static func columnBlob(at index: Int32, in stmt: OpaquePointer) -> Data? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, index))
        guard count > 0, let bytes = sqlite3_column_blob(stmt, index) else { return Data() }
        return Data(bytes: bytes, count: count)
    }

    private static func lastErrorMessage(_ db: OpaquePointer) -> String {
        sqlite3_errmsg(db).map { String(cString: $0) } ?? "SQLite error"
    }

    private static func scopeBit(for scope: RetentionScope) -> Int {
        switch scope {
        case .clipboardHistory: 1 << 0
        case .deskResident: 1 << 1
        }
    }

    private static func encodeScopes(_ scopes: Set<RetentionScope>) -> Int {
        scopes.reduce(0) { $0 | scopeBit(for: $1) }
    }

    private static func decodeScopes(_ mask: Int) -> Set<RetentionScope> {
        var result = Set<RetentionScope>()
        if (mask & scopeBit(for: .clipboardHistory)) != 0 { result.insert(.clipboardHistory) }
        if (mask & scopeBit(for: .deskResident)) != 0 { result.insert(.deskResident) }
        return result
    }

    private static func escapeLike(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private static func isPureASCIITokenQuery(_ query: String) -> Bool {
        var sawAlnum = false
        for scalar in query.unicodeScalars {
            guard scalar.isASCII else { return false }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            guard CharacterSet.alphanumerics.contains(scalar) else { return false }
            sawAlnum = true
        }
        return sawAlnum
    }

    private static func buildFTSMatchExpression(for query: String) -> String? {
        let tokens = query
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        return tokens.map { "\"\($0)\"*" }.joined(separator: " AND ")
    }
}
