import Foundation
import SQLite3
import XCTest
import WeavePluginKit
@testable import WeaveKernelCore

@MainActor
final class DeskWorksetTests: XCTestCase {
    func testLegacyLibraryReopensWithOrderedMixedWorksetsAndProtectsOriginal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let dbURL = root.appendingPathComponent("desk.sqlite")
        let original = root.appendingPathComponent("fixture.pdf")
        let bytes = Data("desk fixture".utf8)
        try bytes.write(to: original)
        let blobStore = ManagedBlobStore(memoryOnlyWithMaxPayloadBytes: 1_000_000)
        let old = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let note = try await old.upsert(makeText("release"))
        let reference = try await old.upsert(WeaveAsset(
            kind: .file, scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: original.path),
            contentFingerprint: "workset-file"
        ))
        await old.close()
        // Reproduce a v7 database from before worksets existed.
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &handle), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(handle, """
            DROP TRIGGER IF EXISTS desk_prune_workset_member;
            DROP TABLE IF EXISTS desk_workset_members;
            DROP TABLE IF EXISTS desk_worksets;
            """, nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_close(handle), SQLITE_OK)

        let repository = try await SQLiteAssetRepository.openAsync(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let first = try await repository.createDeskWorkset(name: "  发布  ", assetIDs: [reference.id, note.id, reference.id])
        let second = try await repository.createDeskWorkset(name: "Design", assetIDs: [note.id])
        try await repository.editDeskWorkset(first.id, change: .move(note.id, .earlier))
        await repository.close()

        let reopened = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let sets = try await reopened.deskWorksets()
        XCTAssertEqual(Set(sets.map(\.name)), ["发布", "Design"])
        let ordered = try await reopened.deskWorksetMembers(first.id)
        XCTAssertEqual(ordered.map(\.id), [note.id, reference.id])
        try await reopened.editDeskWorkset(first.id, change: .remove(note.id))
        try await reopened.editDeskWorkset(first.id, change: .dissolve)
        let surviving = try await reopened.deskWorksetMembers(second.id)
        let storedFile = try await reopened.asset(id: reference.id, in: .deskResident)
        XCTAssertEqual(surviving.map(\.id), [note.id])
        XCTAssertEqual(storedFile?.id, reference.id)
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        await reopened.close()
    }

    func testConcurrentAppendsWrongScopeRollbackAndScopeRemoval() async throws {
        let repo = SQLiteAssetRepository.makeMemoryFallback()
        let anchor = try await repo.upsert(makeText("anchor", scopes: [.clipboardHistory, .deskResident]))
        let next = try await repo.upsert(makeText("next"))
        let third = try await repo.upsert(makeText("third"))
        let clip = try await repo.upsert(makeText("hidden", scopes: [.clipboardHistory]))
        let group = try await repo.createDeskWorkset(name: "Batch", assetIDs: [anchor.id])
        do {
            try await repo.editDeskWorkset(group.id, change: .append([next.id, clip.id]))
            XCTFail("A nonresident member must roll back the whole append")
        } catch {}
        let before = try await repo.deskWorksetMembers(group.id)
        XCTAssertEqual(before.map(\.id), [anchor.id])
        async let one: Void = repo.editDeskWorkset(group.id, change: .append([next.id, anchor.id]))
        async let two: Void = repo.editDeskWorkset(group.id, change: .append([third.id, next.id]))
        _ = try await (one, two)
        let appended = try await repo.deskWorksetMembers(group.id)
        XCTAssertEqual(appended.first?.id, anchor.id)
        XCTAssertEqual(Set(appended.map(\.id)), [anchor.id, next.id, third.id])
        XCTAssertEqual(appended.count, 3)
        _ = try await repo.remove(ids: [anchor.id], from: .deskResident)
        _ = try await repo.upsert(anchor)
        let final = try await repo.deskWorksetMembers(group.id)
        XCTAssertEqual(Set(final.map(\.id)), [next.id, third.id])
        await repo.close()
    }

    private func makeText(_ value: String, scopes: Set<RetentionScope> = [.deskResident]) -> WeaveAsset {
        WeaveAsset(kind: .text, scopes: scopes, payloadLocation: .inlineText(value), contentFingerprint: "workset-\(value)")
    }

    func testEditedTextMergingIntoAnExistingAssetPreservesWorksetPositionAndUniqueness() async throws {
        let repo = SQLiteAssetRepository.makeMemoryFallback()
        let old = try await repo.upsert(makeText("old"))
        let target = try await repo.upsert(makeText("revised", scopes: [.clipboardHistory, .deskResident]))
        let marker = try await repo.upsert(makeText("marker"))
        let first = try await repo.createDeskWorkset(name: "Drafts", assetIDs: [old.id, marker.id])
        let second = try await repo.createDeskWorkset(name: "Mixed", assetIDs: [old.id, marker.id, target.id])
        _ = try await repo.updateTextContent(id: old.id, newText: "revised", newFingerprint: target.contentFingerprint)
        let moved = try await repo.deskWorksetMembers(first.id)
        let deduplicated = try await repo.deskWorksetMembers(second.id)
        XCTAssertEqual(moved.map(\.id), [target.id, marker.id])
        XCTAssertEqual(deduplicated.map(\.id), [marker.id, target.id])
        await repo.close()
    }
}
