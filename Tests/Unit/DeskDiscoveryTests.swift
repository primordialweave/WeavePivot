import AppKit
import Foundation
import XCTest
import WeaveDesignSystem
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

    func testInlineAddAndRemoveTagPreserveAliasNormalizeAndRespectMistShield() async throws {
        let repo = try makeRepository()
        let store = DeskStore(repository: repo, taskEngine: TaskEngine())
        let stored = try await repo.upsert(
            WeaveAsset(
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText("inline desk metadata"),
                contentFingerprint: "desk-inline-tags"
            ),
            title: "Inline Note",
            searchText: "inline desk metadata"
        )
        let aliased = await store.updateAssetMetadata(stored, customAlias: "Design Brief", tags: [])
        XCTAssertTrue(aliased)

        let first = try await repo.asset(id: stored.id, in: .deskResident)
        var current = try XCTUnwrap(first)
        let addedFirst = await store.addTag(" UI ", to: current)
        XCTAssertTrue(addedFirst)

        let afterAdd = try await repo.asset(id: stored.id, in: .deskResident)
        current = try XCTUnwrap(afterAdd)
        XCTAssertEqual(current.customAlias, "Design Brief")
        XCTAssertEqual(current.tags, ["UI"])

        // Blank and case-insensitive duplicate tags are no-ops and preserve existing metadata.
        let addedBlank = await store.addTag("   ", to: current)
        XCTAssertFalse(addedBlank)
        let addedDup = await store.addTag("ui", to: current)
        XCTAssertFalse(addedDup)

        // Case-insensitive removal preserves customAlias.
        let removed = await store.removeTag("ui", from: current)
        XCTAssertTrue(removed)
        let afterRemove = try await repo.asset(id: stored.id, in: .deskResident)
        current = try XCTUnwrap(afterRemove)
        XCTAssertEqual(current.customAlias, "Design Brief")
        XCTAssertTrue(current.tags.isEmpty)

        // Mist Shield blocks inline tag mutations.
        store.setMistEnabled(true)
        let blocked = await store.addTag("secret", to: current)
        XCTAssertFalse(blocked)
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

    func testScanAndCleanMissingExternalReferencesPreservesLiveFilesPartialBundlesClipboardScopeAndMistShield() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-cleanup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let liveFile = directory.appendingPathComponent("live.txt")
        let deletedSharedFile = directory.appendingPathComponent("deleted-shared.txt")
        let partialA = directory.appendingPathComponent("partial-a.txt")
        let partialB = directory.appendingPathComponent("partial-b.txt")
        let deadA = directory.appendingPathComponent("dead-a.txt")
        let deadB = directory.appendingPathComponent("dead-b.txt")
        for file in [liveFile, deletedSharedFile, partialA, partialB, deadA, deadB] {
            try Data("payload".utf8).write(to: file)
        }

        let repo = try makeRepository()
        let store = DeskStore(repository: repo, taskEngine: TaskEngine())
        let liveAsset = try await repo.upsert(WeaveAsset(
            kind: .file, scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: liveFile.path),
            contentFingerprint: "desk-clean-live"
        ))
        let deletedSharedAsset = try await repo.upsert(WeaveAsset(
            kind: .file, scopes: [.deskResident, .clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: deletedSharedFile.path),
            contentFingerprint: "desk-clean-shared"
        ))
        let partialBundleAsset = try await repo.upsert(WeaveAsset(
            kind: .file, scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: partialA.path),
            contentFingerprint: "desk-clean-partial-bundle",
            bundledFilePaths: [partialA.path, partialB.path]
        ))
        let deadBundleAsset = try await repo.upsert(WeaveAsset(
            kind: .file, scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: deadA.path),
            contentFingerprint: "desk-clean-dead-bundle",
            bundledFilePaths: [deadA.path, deadB.path]
        ))
        let inlineAsset = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.deskResident],
            payloadLocation: .inlineText("keep inline note"),
            contentFingerprint: "desk-clean-inline"
        ))
        await store.reload()

        // Delete the single shared file, one file of the partial bundle, and all files of the dead bundle.
        try FileManager.default.removeItem(at: deletedSharedFile)
        try FileManager.default.removeItem(at: partialA)
        try FileManager.default.removeItem(at: deadA)
        try FileManager.default.removeItem(at: deadB)

        let detected = await store.scanMissingExternalReferences(force: true)
        XCTAssertEqual(detected, Set([deletedSharedAsset.id, deadBundleAsset.id]))
        XCTAssertEqual(store.missingExternalCount, 2)
        XCTAssertEqual(
            store.items.first(where: { $0.id == deletedSharedAsset.id })?.sourceAvailability,
            .missingExternalFile
        )
        XCTAssertEqual(
            store.items.first(where: { $0.id == partialBundleAsset.id })?.sourceAvailability,
            .available,
            "Multi-file bundle with surviving files must remain available"
        )

        // Mist Shield hides missing counts and blocks cleanup.
        store.setMistEnabled(true)
        XCTAssertEqual(store.missingExternalCount, 0)
        let blockedCount = await store.cleanMissingExternalReferences()
        XCTAssertEqual(blockedCount, 0)
        store.setMistEnabled(false)

        // One-click cleanup removes only missing Desk records and preserves live files, partial bundles, and Clipboard scope.
        let cleaned = await store.cleanMissingExternalReferences()
        XCTAssertEqual(cleaned, 2)
        XCTAssertEqual(store.missingExternalCount, 0)
        XCTAssertEqual(
            Set(store.items.map(\.id)),
            Set([liveAsset.id, partialBundleAsset.id, inlineAsset.id])
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: liveFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: partialB.path))
        let clipboardSurviving = try await repo.asset(id: deletedSharedAsset.id, in: .clipboardHistory)
        XCTAssertNotNil(clipboardSurviving, "Cleaning Desk must never remove the Clipboard history scope")

        let secondClean = await store.cleanMissingExternalReferences()
        XCTAssertEqual(secondClean, 0)
        await repo.close()
    }

    func testStaleUnpinnedCleanupReminderScansInspectsAndCleansNonDestructively() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-desk-stale-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let externalFile = dir.appendingPathComponent("old-external.txt")
        try Data("user external file must survive".utf8).write(to: externalFile)

        let repo = try makeRepository()
        let store = DeskStore(repository: repo, taskEngine: TaskEngine())

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let staleDate = now.addingTimeInterval(-35 * 86_400)
        let recentDate = now.addingTimeInterval(-5 * 86_400)

        let staleInline = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("old note"),
            contentFingerprint: "stale-inline-fp",
            isPinned: false,
            createdAt: staleDate,
            updatedAt: staleDate
        ))
        let staleExternalShared = try await repo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident, .clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: externalFile.path),
            contentFingerprint: "stale-ext-fp",
            isPinned: false,
            createdAt: staleDate,
            updatedAt: staleDate
        ))
        let stalePinned = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("pinned note"),
            contentFingerprint: "stale-pinned-fp",
            isPinned: true,
            createdAt: staleDate,
            updatedAt: staleDate
        ))
        let recentUnpinned = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("recent note"),
            contentFingerprint: "recent-fp",
            isPinned: false,
            createdAt: recentDate,
            updatedAt: recentDate
        ))
        await store.reload()

        // Reminder disabled by default -> 0 stale detected.
        let disabledScan = await store.scanStaleUnpinnedAssets(force: true, referenceDate: now)
        XCTAssertTrue(disabledScan.isEmpty)
        XCTAssertEqual(store.staleUnpinnedCount, 0)

        // Enable 30-day reminder -> detects only unpinned items >= 30 days old.
        store.setUnpinnedCleanupReminderDays(30)
        let detected = await store.scanStaleUnpinnedAssets(force: true, referenceDate: now)
        XCTAssertEqual(detected, Set([staleInline.id, staleExternalShared.id]))
        XCTAssertEqual(store.staleUnpinnedCount, 2)

        // Mist Shield hides stale count and blocks cleanup.
        store.setMistEnabled(true)
        XCTAssertEqual(store.staleUnpinnedCount, 0)
        let blocked = await store.cleanStaleUnpinnedAssets(referenceDate: now)
        XCTAssertEqual(blocked, 0)
        store.setMistEnabled(false)

        // Inspect reveals only the stale unpinned assets.
        await store.showStaleUnpinnedAssets(referenceDate: now)
        XCTAssertEqual(Set(store.revealedAssetIDs ?? []), Set([staleInline.id, staleExternalShared.id]))
        XCTAssertEqual(Set(store.items.map(\.id)), Set([staleInline.id, staleExternalShared.id]))

        // Pinning one stale item removes it from stale set immediately.
        await store.togglePin(staleInline)
        XCTAssertEqual(store.staleUnpinnedAssetIDs, Set([staleExternalShared.id]))

        // Clean removes ONLY the remaining stale unpinned Desk record, preserving external file & clipboard scope.
        let cleaned = await store.cleanStaleUnpinnedAssets(referenceDate: now)
        XCTAssertEqual(cleaned, 1)
        XCTAssertEqual(store.staleUnpinnedCount, 0)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: externalFile.path),
            "External user file must never be deleted by Desk stale cleanup"
        )
        let survivingClipboard = try await repo.asset(id: staleExternalShared.id, in: .clipboardHistory)
        XCTAssertNotNil(survivingClipboard, "Desk stale cleanup must preserve Clipboard history scope")
        let survivingPinned = try await repo.asset(id: stalePinned.id, in: .deskResident)
        XCTAssertNotNil(survivingPinned)
        let survivingNewlyPinned = try await repo.asset(id: staleInline.id, in: .deskResident)
        XCTAssertNotNil(survivingNewlyPinned)
        let survivingRecent = try await repo.asset(id: recentUnpinned.id, in: .deskResident)
        XCTAssertNotNil(survivingRecent)

        // Disabling reminder clears state cleanly.
        store.setUnpinnedCleanupReminderDays(nil)
        XCTAssertNil(store.unpinnedCleanupReminderDays)
        XCTAssertEqual(store.staleUnpinnedCount, 0)
        await repo.close()
    }

    @MainActor
    func testDoubleClickActionResolutionAndDragOutAutoRemoval() async throws {
        // Double-click resolution falls back to Quick Look when portal window opening is unavailable.
        XCTAssertEqual(DeskStore.resolvedDoubleClickAction(.quickLook, canOpenWindow: false), .quickLook)
        XCTAssertEqual(DeskStore.resolvedDoubleClickAction(.openWindow, canOpenWindow: true), .openWindow)
        XCTAssertEqual(DeskStore.resolvedDoubleClickAction(.openWindow, canOpenWindow: false), .quickLook)
        XCTAssertEqual(DeskStore.resolvedDoubleClickAction(.copy, canOpenWindow: false), .copy)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("weave-drag-remove-\(UUID().uuidString)", isDirectory: true)
        let stagingDir = tmpDir.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let externalFile = tmpDir.appendingPathComponent("design-spec.txt")
        try Data("external file must never be deleted".utf8).write(to: externalFile)

        let repo = try makeRepository()
        let store = DeskStore(repository: repo, taskEngine: TaskEngine())
        store.dragStagingDirectory = stagingDir

        let blobData = Data("managed-image-bytes".utf8)
        let blobID = UUID()

        let pinnedItem = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("pinned card"),
            contentFingerprint: "drag-pinned-fp",
            isPinned: true
        ))
        let unpinnedExternalShared = try await repo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident, .clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: externalFile.path),
            contentFingerprint: "drag-ext-fp",
            isPinned: false
        ))
        let unpinnedManaged = try await repo.upsert(WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "drag-blob-fp",
            isPinned: false
        ))
        await store.reload()

        let batch = [pinnedItem, unpinnedExternalShared, unpinnedManaged]

        // 1. Disabled by default -> removes nothing.
        let removedWhenOff = await store.handleCompletedDragOut(assets: batch, operation: .copy, droppedInsideSourceWindow: false)
        XCTAssertEqual(removedWhenOff, 0)
        XCTAssertEqual(store.totalDeskCount, 3)

        // 2. Enabled, but cancelled drag (operation == []) -> removes nothing.
        store.removeUnpinnedAfterDragOut = true
        let removedWhenCancelled = await store.handleCompletedDragOut(assets: batch, operation: [], droppedInsideSourceWindow: false)
        XCTAssertEqual(removedWhenCancelled, 0)
        XCTAssertEqual(store.totalDeskCount, 3)

        // 3. Enabled, but dropped back inside Desk's own window -> removes nothing.
        let removedWhenDroppedInside = await store.handleCompletedDragOut(assets: batch, operation: .copy, droppedInsideSourceWindow: true)
        XCTAssertEqual(removedWhenDroppedInside, 0)
        XCTAssertEqual(store.totalDeskCount, 3)

        // 4. Mist Shield blocks drag-out removal.
        store.setMistEnabled(true)
        let removedUnderMist = await store.handleCompletedDragOut(assets: batch, operation: .copy, droppedInsideSourceWindow: false)
        XCTAssertEqual(removedUnderMist, 0)
        store.setMistEnabled(false)
        await store.reload()

        // Stage drag file right before an active non-Mist drag session completes.
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let stagedBlobURL = stagingDir.appendingPathComponent("\(blobID.uuidString).png")
        try blobData.write(to: stagedBlobURL)

        // 5. Successful external drop removes ONLY unpinned Desk records, preserving pinned card,
        //    external file on disk, clipboard scope, and staged drag temp file for async target apps.
        let removed = await store.handleCompletedDragOut(assets: batch, operation: .copy, droppedInsideSourceWindow: false)
        XCTAssertEqual(removed, 2)
        XCTAssertEqual(store.totalDeskCount, 1)
        let survivingPinned = try await repo.asset(id: pinnedItem.id, in: .deskResident)
        XCTAssertNotNil(survivingPinned)
        let removedExternalDesk = try await repo.asset(id: unpinnedExternalShared.id, in: .deskResident)
        XCTAssertNil(removedExternalDesk)
        let survivingClipboard = try await repo.asset(id: unpinnedExternalShared.id, in: .clipboardHistory)
        XCTAssertNotNil(survivingClipboard)
        XCTAssertTrue(FileManager.default.fileExists(atPath: externalFile.path))
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: stagedBlobURL.path),
            "Staged drag file must stay intact briefly so asynchronous drop targets can finish reading it"
        )
        await repo.close()
    }

    func testDeskSelectionClickMistShieldMenuAndLocalizedCopy() async throws {
        // 1. Unified Grid/List selection click supports plain, Shift-range, and Command-toggle.
        let ids = [UUID(), UUID(), UUID(), UUID()]
        var selection = DeskSelectionModel()

        DeskHubView.applySelectionClick(assetID: ids[0], in: ids, selection: &selection, modifiers: [])
        XCTAssertEqual(selection.selectedIDs, [ids[0]])

        DeskHubView.applySelectionClick(assetID: ids[2], in: ids, selection: &selection, modifiers: [.command])
        XCTAssertEqual(selection.selectedIDs, [ids[0], ids[2]])

        DeskHubView.applySelectionClick(assetID: ids[0], in: ids, selection: &selection, modifiers: [.command])
        XCTAssertEqual(selection.selectedIDs, [ids[2]])

        DeskHubView.applySelectionClick(assetID: ids[0], in: ids, selection: &selection, modifiers: [.shift])
        XCTAssertEqual(selection.selectedIDs, Set(ids[0...2]))

        DeskHubView.applySelectionClick(assetID: ids[3], in: ids, selection: &selection, modifiers: [])
        XCTAssertEqual(selection.selectedIDs, [ids[3]])

        // 2. Mist Shield hides Reveal in Finder, Copy, Preview, Flow, plugin actions, and extension badges.
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-desk-mist-menu-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let pdfFile = tmpDir.appendingPathComponent("secret-plan.pdf")
        try Data("%PDF-1.4".utf8).write(to: pdfFile)

        let repo = try makeRepository()
        let store = DeskStore(repository: repo, taskEngine: TaskEngine())
        let asset = try await repo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: pdfFile.path),
            contentFingerprint: "desk-mist-pdf"
        ))
        await store.reload()

        let pluginDescriptor = DeskContextActionDescriptor(
            id: "sample.action",
            titleKey: "desk.plugin.sample",
            supportedTypeIdentifiers: ["public.data"],
            iconSystemName: "sparkles"
        )
        let hub = DeskHubView(
            store: store,
            localize: { $0 },
            onSendToFlow: { _ in },
            pluginContextActions: { _ in [("sample.plugin", pluginDescriptor)] },
            onExecutePluginContextAction: { _, _, _ in }
        )

        func menuTitles(_ entries: [JadeMenuEntry]) -> [String] {
            entries.compactMap { entry in
                switch entry.kind {
                case .action(let title, _, _, _, _, _, _), .submenu(let title, _, _, _):
                    return title
                case .divider, .section:
                    return nil
                }
            }
        }

        store.setMistEnabled(false)
        XCTAssertEqual(hub.resolvedExtensionBadge(for: asset), "PDF")
        XCTAssertEqual(hub.jadeIcon(for: asset, masked: false), JadeIconName.filePDF)
        let normalTitles = menuTitles(hub.assetMenuEntries(asset))
        XCTAssertTrue(normalTitles.contains("capture.action.copy"))
        XCTAssertTrue(normalTitles.contains("desk.action.preview"))
        XCTAssertTrue(normalTitles.contains("desk.preview.revealInFinder"))
        XCTAssertTrue(normalTitles.contains("desk.batch.sendToFlow"))
        XCTAssertTrue(normalTitles.contains("desk.plugin.sample"))

        store.setMistEnabled(true)
        XCTAssertNil(hub.resolvedExtensionBadge(for: asset))
        XCTAssertEqual(hub.jadeIcon(for: asset, masked: true), JadeIconName.document)
        let maskedTitles = menuTitles(hub.assetMenuEntries(asset))
        XCTAssertFalse(maskedTitles.contains("capture.action.copy"))
        XCTAssertFalse(maskedTitles.contains("desk.action.preview"))
        XCTAssertFalse(maskedTitles.contains("desk.preview.revealInFinder"))
        XCTAssertFalse(maskedTitles.contains("desk.batch.sendToFlow"))
        XCTAssertFalse(maskedTitles.contains("desk.plugin.sample"))
        XCTAssertTrue(maskedTitles.contains("component.asset.pin"))
        XCTAssertTrue(maskedTitles.contains("component.asset.removeReference"))
        await repo.close()

        // 3. Verify updated Desk & shared dialog copy in Localizable.xcstrings and Plugins.xcstrings.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        func loadCatalog(_ filename: String) throws -> [String: Any] {
            let url = repoRoot.appendingPathComponent("WeavePivot/Resources/\(filename)")
            let data = try Data(contentsOf: url)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            return try XCTUnwrap(json["strings"] as? [String: Any])
        }
        func localizedValue(_ strings: [String: Any], key: String, lang: String) -> String? {
            guard let entry = strings[key] as? [String: Any],
                  let locs = entry["localizations"] as? [String: Any],
                  let langEntry = locs[lang] as? [String: Any],
                  let unit = langEntry["stringUnit"] as? [String: Any] else { return nil }
            return unit["value"] as? String
        }

        let localizable = try loadCatalog("Localizable.xcstrings")
        XCTAssertEqual(localizedValue(localizable, key: "component.action.close", lang: "zh-Hans"), "关闭")
        XCTAssertEqual(localizedValue(localizable, key: "component.action.close", lang: "en"), "Close")
        XCTAssertEqual(localizedValue(localizable, key: "component.action.dismiss", lang: "zh-Hans"), "暂不提示")
        XCTAssertEqual(localizedValue(localizable, key: "component.action.dismiss", lang: "en"), "Dismiss")

        let plugins = try loadCatalog("Plugins.xcstrings")
        XCTAssertEqual(localizedValue(plugins, key: "desk.action.selectAll", lang: "zh-Hans"), "全选")
        XCTAssertEqual(localizedValue(plugins, key: "desk.action.selectAll", lang: "en"), "Select All")
        XCTAssertEqual(localizedValue(plugins, key: "desk.action.clearSelection", lang: "zh-Hans"), "清除选择")
        XCTAssertEqual(localizedValue(plugins, key: "desk.action.clearSelection", lang: "en"), "Clear Selection")
        XCTAssertEqual(localizedValue(plugins, key: "desk.badge.zeroCopy", lang: "zh-Hans"), "原文件引用")
        XCTAssertEqual(localizedValue(plugins, key: "desk.badge.zeroCopy", lang: "en"), "Linked")
        XCTAssertEqual(localizedValue(plugins, key: "desk.preview.externalRef", lang: "zh-Hans"), "仅引用原文件")
        XCTAssertEqual(localizedValue(plugins, key: "desk.preview.externalRef", lang: "en"), "Linked Original File")
        XCTAssertEqual(localizedValue(plugins, key: "desk.preview.managedCopy", lang: "zh-Hans"), "织枢本地副本")
        XCTAssertEqual(localizedValue(plugins, key: "desk.preview.managedCopy", lang: "en"), "Saved in WeavePivot")
        XCTAssertEqual(localizedValue(plugins, key: "clipboard.tags.clearFilter", lang: "zh-Hans"), "清除标签筛选")
        XCTAssertEqual(localizedValue(plugins, key: "clipboard.tags.clearFilter", lang: "en"), "Clear Tag Filters")
    }

    func testDeskStoreMultiSelectTagCloudIntersectionPruningAndMistShield() async throws {
        let repo = SQLiteAssetRepository.makeMemoryFallback()
        let store = DeskStore(repository: repo, taskEngine: TaskEngine())
        defer { Task { await repo.close() } }

        let now = Date()
        let first = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Swift prompt checklist"),
            contentFingerprint: "desk-tag-1",
            createdAt: now.addingTimeInterval(-30),
            updatedAt: now.addingTimeInterval(-30),
            tags: ["提示词", "代码审查"]
        ))
        let second = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Prompt template"),
            contentFingerprint: "desk-tag-2",
            createdAt: now.addingTimeInterval(-20),
            updatedAt: now.addingTimeInterval(-20),
            tags: ["提示词"]
        ))
        let third = try await repo.upsert(WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "desk-tag-3",
            createdAt: now.addingTimeInterval(-10),
            updatedAt: now.addingTimeInterval(-10),
            tags: ["代码审查", "设计稿"]
        ))

        await store.reload()
        XCTAssertEqual(store.items.count, 3)
        XCTAssertEqual(store.availableTagCounts.count, 3)
        XCTAssertEqual(Set(store.availableTagCounts.prefix(2)), [AssetTagCount(tag: "代码审查", count: 2), AssetTagCount(tag: "提示词", count: 2)])
        XCTAssertEqual(store.availableTagCounts.last, AssetTagCount(tag: "设计稿", count: 1))

        // Multi-select tag filtering narrows by AND intersection.
        await store.toggleTagFilter("提示词")
        XCTAssertEqual(store.selectedTags, ["提示词"])
        XCTAssertEqual(Set(store.items.map(\.id)), [first.id, second.id])

        await store.toggleTagFilter("代码审查")
        XCTAssertEqual(store.selectedTags, ["提示词", "代码审查"])
        XCTAssertEqual(store.items.map(\.id), [first.id])

        // Adding a disjoint third tag yields an empty intersection while keeping the tag cloud populated.
        await store.toggleTagFilter("设计稿")
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(store.availableTagCounts.count, 3)

        // Removing tags restores matching items; kind filter composes with selected tags.
        await store.removeSelectedTag("提示词")
        XCTAssertEqual(store.selectedTags, ["代码审查", "设计稿"])
        XCTAssertEqual(store.items.map(\.id), [third.id])

        await store.setFilter(kind: .text)
        XCTAssertTrue(store.items.isEmpty)
        await store.setFilter(kind: .image)
        XCTAssertEqual(store.items.map(\.id), [third.id])

        // Removing the last asset carrying a selected tag prunes that tag from selection automatically.
        await store.setFilter(kind: nil)
        await store.removeAssets(ids: [third.id])
        XCTAssertEqual(store.selectedTags, ["代码审查"])
        XCTAssertEqual(store.items.map(\.id), [first.id])

        // Mist Shield wipes selected tags immediately and ignores programmatic tag filters (zero oracle).
        store.setMistEnabled(true)
        XCTAssertTrue(store.selectedTags.isEmpty)
        XCTAssertTrue(store.items.isEmpty)
        await store.reload()
        XCTAssertEqual(store.items.count, 2)

        store.selectedTags = ["提示词"]
        await store.reload()
        XCTAssertEqual(store.items.count, 2)
    }
}
