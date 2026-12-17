import Foundation
import SQLite3
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension SQLiteAssetRepository {
    /// Resolves explicit selections by primary key, preserving their order and current ownership.
    public func assets(ids: [UUID], in scope: RetentionScope) async throws -> [WeaveAsset] {
        guard let ordered = Self.encodeUUIDListJSON(ids) else { return [] }
        let db = try await openHandle()
        // Drive primary-key lookups from the given IDs, including selections larger than
        // SQLite's bound-parameter limit. json_each's array keys preserve user order.
        let stmt = try prepare("""
            SELECT a.id, a.kind, a.scopes_mask, a.storage_kind, a.inline_text, a.blob_id, a.blob_ext,
                   a.bookmark_data, a.last_known_path, a.content_fingerprint, a.source_bundle_id,
                   a.is_pinned, a.source_availability, a.byte_count, a.created_at, a.updated_at,
                   a.custom_alias, a.tags_json, a.bundled_file_paths_json, a.qr_payloads_json, a.board_ids_json,
                   a.pinned_scopes_mask
            FROM json_each(?) selected CROSS JOIN assets a ON a.id = selected.value
            WHERE (a.scopes_mask & ?) != 0 ORDER BY selected.key;
            """, on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(ordered, at: 1, in: stmt)
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 2, in: stmt)
        var result: [WeaveAsset] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { return result }
            guard rc == SQLITE_ROW else { throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db)) }
            result.append(try Self.decodeAsset(from: stmt))
        }
    }

    /// A filesystem check is an observation. It must not change the sort order, reclaim an
    /// item after removal, or overwrite a concurrent relocation to a new bookmark.
    public func recordDeskAvailability(_ changes: [(asset: WeaveAsset, availability: SourceAvailability)]) async throws {
        try await recordSourceAvailability(changes, in: .deskResident)
    }

    /// Records observed external source availability for a given retention scope without altering
    /// `updated_at`, reviving removed rows, or clobbering concurrent relocations.
    public func recordSourceAvailability(
        _ changes: [(asset: WeaveAsset, availability: SourceAvailability)],
        in scope: RetentionScope
    ) async throws {
        guard !changes.isEmpty else { return }
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare("""
                    UPDATE assets SET source_availability = ?
                    WHERE id = ? AND (scopes_mask & ?) != 0 AND storage_kind = 'external'
                    AND last_known_path = ? AND bookmark_data = ? AND source_availability = ?;
                    """, on: db)
                defer { sqlite3_finalize(stmt) }
                let scopeBit = Int64(Self.scopeBit(for: scope))
                for (asset, availability) in changes {
                    guard case let .externalReference(bookmark, path) = asset.payloadLocation else { continue }
                    sqlite3_reset(stmt)
                    bindText(availability.rawValue, at: 1, in: stmt)
                    bindText(asset.id.uuidString, at: 2, in: stmt)
                    bindInt64(scopeBit, at: 3, in: stmt)
                    bindText(path, at: 4, in: stmt)
                    bindBlob(bookmark, at: 5, in: stmt)
                    bindText(asset.sourceAvailability.rawValue, at: 6, in: stmt)
                    try stepDone(stmt, on: db)
                }
                try execute("COMMIT;", on: db)
            } catch {
                rollbackTransaction(on: db, operation: "recordSourceAvailability.rollback")
                throw error
            }
        }
    }
}
