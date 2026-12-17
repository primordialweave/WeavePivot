import Foundation
import SQLite3
import WeavePluginKit

public struct DeskWorkset: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
}

public enum DeskWorksetDirection: Sendable { case earlier, later }

public enum DeskWorksetChange: Sendable {
    case append([UUID])
    case move(UUID, DeskWorksetDirection)
    case remove(UUID)
    case dissolve
}

public enum DeskWorksetError: Error { case emptyName }

extension SQLiteAssetRepository {
    // Auxiliary tables leave the v7 asset row and its retention rules intact. Old clients
    // can still remove assets: foreign keys and the scope trigger maintain these references.
    static let deskWorksetSchema = """
        CREATE TABLE IF NOT EXISTS desk_worksets (
            id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS desk_workset_members (
            workset_id TEXT NOT NULL REFERENCES desk_worksets(id) ON DELETE CASCADE,
            asset_id TEXT NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
            position INTEGER NOT NULL,
            PRIMARY KEY(workset_id, asset_id)
        ) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS desk_member_position ON desk_workset_members(workset_id, position);
        CREATE INDEX IF NOT EXISTS desk_member_asset ON desk_workset_members(asset_id);
        CREATE TRIGGER IF NOT EXISTS desk_prune_workset_member AFTER UPDATE OF scopes_mask ON assets
        WHEN (OLD.scopes_mask & \(scopeBit(for: .deskResident))) != 0
            AND (NEW.scopes_mask & \(scopeBit(for: .deskResident))) = 0
        BEGIN
            DELETE FROM desk_workset_members WHERE asset_id = NEW.id;
        END;
        """

    public func deskWorksets() async throws -> [DeskWorkset] {
        let db = try await openHandle()
        let stmt = try prepare("SELECT id, name FROM desk_worksets ORDER BY name COLLATE NOCASE, id;", on: db)
        defer { sqlite3_finalize(stmt) }
        var result: [DeskWorkset] = []
        var status = sqlite3_step(stmt)
        while status == SQLITE_ROW {
            guard let id = Self.columnText(at: 0, in: stmt).flatMap(UUID.init(uuidString:)),
                  let name = Self.columnText(at: 1, in: stmt) else {
                throw SQLiteRepositoryError.corruptRecord("Invalid workset")
            }
            result.append(DeskWorkset(id: id, name: name))
            status = sqlite3_step(stmt)
        }
        guard status == SQLITE_DONE else { throw SQLiteRepositoryError.executionFailed(status, Self.lastErrorMessage(db)) }
        return result
    }

    public func deskWorksetMembers(_ id: UUID) async throws -> [WeaveAsset] {
        let db = try await openHandle()
        let stmt = try prepare("""
            SELECT a.id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, board_ids_json,
                   pinned_scopes_mask
            FROM desk_workset_members m JOIN assets a ON a.id = m.asset_id
            WHERE m.workset_id = ? AND (scopes_mask & \(Self.scopeBit(for: .deskResident))) != 0
            ORDER BY m.position;
            """, on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(id.uuidString, at: 1, in: stmt)
        var members: [WeaveAsset] = []
        var status = sqlite3_step(stmt)
        while status == SQLITE_ROW {
            members.append(try Self.decodeAsset(from: stmt))
            status = sqlite3_step(stmt)
        }
        guard status == SQLITE_DONE else { throw SQLiteRepositoryError.executionFailed(status, Self.lastErrorMessage(db)) }
        return members
    }

    public func createDeskWorkset(name: String, assetIDs: [UUID]) async throws -> DeskWorkset {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DeskWorksetError.emptyName }
        let workset = DeskWorkset(id: UUID(), name: trimmed)
        return try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare("INSERT INTO desk_worksets(id,name) VALUES (?,?);", on: db)
                defer { sqlite3_finalize(stmt) }
                bindText(workset.id.uuidString, at: 1, in: stmt)
                bindText(workset.name, at: 2, in: stmt)
                try stepDone(stmt, on: db)
                try appendWorksetMembers(assetIDs, to: workset.id, on: db)
                try execute("COMMIT;", on: db)
                return workset
            } catch {
                rollbackTransaction(on: db, operation: "workset.create")
                throw error
            }
        }
    }

    public func editDeskWorkset(_ id: UUID, change: DeskWorksetChange) async throws {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                switch change {
                case .append(let ids):
                    try appendWorksetMembers(ids, to: id, on: db)
                case .move(let assetID, let direction):
                    try moveWorksetMember(assetID, in: id, direction: direction, on: db)
                case .remove(let assetID):
                    let stmt = try prepare("DELETE FROM desk_workset_members WHERE workset_id = ? AND asset_id = ?;", on: db)
                    defer { sqlite3_finalize(stmt) }
                    bindText(id.uuidString, at: 1, in: stmt)
                    bindText(assetID.uuidString, at: 2, in: stmt)
                    try stepDone(stmt, on: db)
                case .dissolve:
                    let stmt = try prepare("DELETE FROM desk_worksets WHERE id = ?;", on: db)
                    defer { sqlite3_finalize(stmt) }
                    bindText(id.uuidString, at: 1, in: stmt)
                    try stepDone(stmt, on: db)
                }
                try execute("COMMIT;", on: db)
            } catch {
                rollbackTransaction(on: db, operation: "workset.edit")
                throw error
            }
        }
    }

    private func appendWorksetMembers(_ ids: [UUID], to worksetID: UUID, on db: OpaquePointer) throws {
        // A missing/nonresident asset yields NULL and fails the entire batch. Only duplicate
        // membership is a no-op. The write transaction serializes appends across processes.
        let stmt = try prepare("""
            INSERT INTO desk_workset_members(workset_id,asset_id,position)
            VALUES (?1, (SELECT id FROM assets WHERE id = ?2 AND (scopes_mask & \(Self.scopeBit(for: .deskResident))) != 0),
                    (SELECT COALESCE(MAX(position),-1)+1 FROM desk_workset_members WHERE workset_id = ?1))
            ON CONFLICT(workset_id,asset_id) DO NOTHING;
            """, on: db)
        defer { sqlite3_finalize(stmt) }
        for assetID in ids {
            try Task.checkCancellation()
            sqlite3_reset(stmt)
            bindText(worksetID.uuidString, at: 1, in: stmt)
            bindText(assetID.uuidString, at: 2, in: stmt)
            try stepDone(stmt, on: db)
        }
    }

    private func moveWorksetMember(_ assetID: UUID, in worksetID: UUID, direction: DeskWorksetDirection, on db: OpaquePointer) throws {
        let order = direction == .earlier ? "m.position < current.position ORDER BY m.position DESC" :
            "m.position > current.position ORDER BY m.position ASC"
        let pair = try prepare("""
            SELECT current.position, m.asset_id, m.position FROM desk_workset_members current
            JOIN desk_workset_members m ON m.workset_id = current.workset_id
            WHERE current.workset_id = ? AND current.asset_id = ? AND \(order) LIMIT 1;
            """, on: db)
        defer { sqlite3_finalize(pair) }
        bindText(worksetID.uuidString, at: 1, in: pair)
        bindText(assetID.uuidString, at: 2, in: pair)
        let status = sqlite3_step(pair)
        if status == SQLITE_DONE { return }
        guard status == SQLITE_ROW, let neighbour = Self.columnText(at: 1, in: pair) else {
            throw SQLiteRepositoryError.executionFailed(status, Self.lastErrorMessage(db))
        }
        let stmt = try prepare("""
            UPDATE desk_workset_members SET position = CASE WHEN asset_id = ?2 THEN ?4 ELSE ?5 END
            WHERE workset_id = ?1 AND asset_id IN (?2, ?3);
            """, on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(worksetID.uuidString, at: 1, in: stmt)
        bindText(assetID.uuidString, at: 2, in: stmt)
        bindText(neighbour, at: 3, in: stmt)
        bindInt64(sqlite3_column_int64(pair, 2), at: 4, in: stmt)
        bindInt64(sqlite3_column_int64(pair, 0), at: 5, in: stmt)
        try stepDone(stmt, on: db)
    }
}
