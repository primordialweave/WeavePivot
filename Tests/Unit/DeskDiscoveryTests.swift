import Foundation
import XCTest
import WeavePluginKit
import WeaveKernelCore
import WeaveFlowEngine
@testable import WeaveDeskPlugin

@MainActor
final class DeskDiscoveryTests: XCTestCase {
    private func makeRepository() throws -> SQLiteAssetRepository {
        try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
    }

    func testPagingReachesAll1200AssetsAndFederatedSearchRevealsTheOldest() async throws {
        let repo = try makeRepository()
        let store = DeskStore(repository: repo, taskEngine: TaskEngine())
        let base = Date(timeIntervalSince1970: 1_780_000_000)
        let fixtures = (0..<1_200).map { index in
            let text = index == 0 ? "Ledger oldest needle" : "Ledger entry \(index)"
            return WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText(text),
                              contentFingerprint: "desk-page-\(index)", isPinned: index % 57 == 1,
                              updatedAt: base.addingTimeInterval(Double(index / 3)))
        }
        _ = try await repo.publishManagedAssets(fixtures.map {
            SQLiteAssetRepository.ManagedAssetDraft(asset: $0, title: $0.defaultDisplayTitle,
                                                   searchText: $0.defaultSearchableText, blobData: nil)
        })
        let excluded = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("oldest needle"),
            contentFingerprint: "outside-desk-page"
        ))
        await store.updateSearch("Ledger")
        XCTAssertEqual(store.totalDeskCount, 1_200)
        XCTAssertEqual(store.items.count, 100)
        XCTAssertTrue(store.hasMoreItems)
        // Inserting before the current page must not shift the next page or duplicate the last row.
        _ = try await repo.upsert(WeaveAsset(kind: .text, scopes: [.deskResident],
                                            payloadLocation: .inlineText("Ledger newer"), contentFingerprint: "desk-newer",
                                            isPinned: true, updatedAt: base.addingTimeInterval(9_999)))
        for _ in 1..<12 { await store.loadMoreItems() }
        let ordered = fixtures.sorted {
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.id.uuidString < $1.id.uuidString
        }.map(\.id)
        XCTAssertEqual(store.items.map(\.id), ordered)
        XCTAssertFalse(store.hasMoreItems)
        let reversed = try await repo.queryPage(AssetQuery(scope: .deskResident, limit: 3), reversed: true)
        XCTAssertEqual(reversed.map(\.id), Array(ordered.reversed().prefix(3)))

        await store.setFilter(kind: .image)
        XCTAssertTrue(store.items.isEmpty)
        var opened: UUID?
        let plugin = DeskPlugin(store: store, hostActions: DeskPluginHostActions(openDeskHub: { opened = $0 }))
        let hits = await plugin.searchWorkspace(query: "oldest needle", mistEnabled: false)
        let hit = try XCTUnwrap(hits.first)
        XCTAssertEqual(hits.count, 1)
        await plugin.openSearchResult(hit)
        XCTAssertEqual(opened, fixtures[0].id)
        XCTAssertEqual(store.selection.selectedIDs, [fixtures[0].id])
        XCTAssertEqual(store.items.map(\.id), [fixtures[0].id])

        let ids = [fixtures[170].id, fixtures[0].id, fixtures[820].id]
        await store.revealAssets(ids: [ids[0], excluded.id, ids[1], ids[0], UUID(), ids[2]])
        XCTAssertEqual(store.items.map(\.id), ids)
        XCTAssertEqual(store.selection.selectedIDs, Set(ids))
        XCTAssertEqual(store.selection.anchorID, ids.first)
        let largeSelection = fixtures[100..<1_120].reversed().map(\.id)
        await store.revealAssets(ids: largeSelection)
        XCTAssertEqual(store.items.map(\.id), largeSelection)
        XCTAssertEqual(store.selection.selectedIDs.count, 1_020)
        await store.setFilter(kind: nil)
        XCTAssertNil(store.revealedAssetIDs)
        XCTAssertTrue(store.hasMoreItems)
        await store.selectAllMatching()
        XCTAssertEqual(store.selection.selectedIDs.count, 1_201)
        store.setMistEnabled(true)
        let masked = await plugin.searchWorkspace(query: "oldest", mistEnabled: false)
        XCTAssertTrue(masked.isEmpty)
        await store.revealAssets(ids: ids)
        XCTAssertNil(store.revealedAssetIDs)
    }

    func testMetadataUpdatesSearchWithoutOverwritingConcurrentEditsOrLosingImportText() async throws {
        let repo = try makeRepository()
        let store = DeskStore(repository: repo, taskEngine: TaskEngine())
        let stored = try await repo.upsert(
            WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("original body"),
                       contentFingerprint: "desk-metadata-index"), title: "Importer title", searchText: "supplemental OCR"
        )
        let saved = await store.updateAssetMetadata(stored, customAlias: "Delivery manifest", tags: ["Project", "project", "交付"])
        XCTAssertTrue(saved)
        let first = try await repo.asset(id: stored.id, in: .deskResident)
        let updated = try XCTUnwrap(first)
        XCTAssertEqual(updated.tags, ["Project", "交付"])
        for text in ["Delivery", "livery", "交付", "supplemental", "original"] {
            let found = await store.searchLibrary(text, limit: 8)
            XCTAssertEqual(found.map(\.id), [stored.id], text)
        }
        let stale = await store.updateAssetMetadata(stored, customAlias: "Conflicting edit", tags: [])
        XCTAssertFalse(stale)
        let cleared = await store.updateAssetMetadata(updated, customAlias: " ", tags: [])
        XCTAssertTrue(cleared)
        let removed = await store.searchLibrary("Delivery", limit: 8)
        XCTAssertTrue(removed.isEmpty)
        let kept = await store.searchLibrary("supplemental", limit: 8)
        XCTAssertEqual(kept.map(\.id), [stored.id])
        _ = try await repo.remove(ids: [stored.id], from: .deskResident)
        let absent = await store.updateAssetMetadata(updated, customAlias: "Revive", tags: [])
        XCTAssertFalse(absent)
    }

    func testMissingFilterChecksExternalFilesOnDemandAndRelocationSurvivesOldObservations() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("desk-probe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = directory.appendingPathComponent("fixture.dat")
        let replacement = directory.appendingPathComponent("replacement.dat")
        try Data("fixture".utf8).write(to: original)
        let repo = try makeRepository()
        let store = DeskStore(repository: repo, taskEngine: TaskEngine())
        let reference = try await repo.upsert(WeaveAsset(
            kind: .file, scopes: [.deskResident], payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: original.path),
            contentFingerprint: "desk-external-test"
        ))
        await store.reload()
        let originalTimestamp = try XCTUnwrap(store.items.first?.updatedAt)
        try FileManager.default.moveItem(at: original, to: replacement)
        await store.updateSearch("fixture")
        XCTAssertEqual(store.items.first?.sourceAvailability, .available, "Typing only queries the index")
        await store.showMissingReferences()
        XCTAssertEqual(store.items.map(\.id), [reference.id])
        XCTAssertEqual(store.items.first?.sourceAvailability, .missingExternalFile)
        XCTAssertEqual(store.items.first?.updatedAt, originalTimestamp)
        let relocated = await store.relocateMissingAsset(reference, to: replacement)
        XCTAssertEqual(relocated?.sourceAvailability, .available)
        XCTAssertTrue(store.items.isEmpty)
        try await repo.recordDeskAvailability([(reference, .missingExternalFile)])
        let staleRelocation = await store.relocateMissingAsset(reference, to: original)
        XCTAssertNil(staleRelocation)
        let fresh = try await repo.asset(id: reference.id, in: .deskResident)
        XCTAssertEqual(fresh?.sourceAvailability, .available)
        XCTAssertEqual(try Data(contentsOf: replacement), Data("fixture".utf8))
    }
}
