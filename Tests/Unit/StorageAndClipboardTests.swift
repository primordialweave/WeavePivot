import AppKit
import Darwin
import Foundation
import ImageIO
import SQLite3
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveClipboardPlugin
@testable import WeaveDeskPlugin
@testable import WeaveFlowPlugin

final class StorageAndClipboardTests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-m3-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: base,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return base
    }

    @MainActor
    func testScopedClipboardCleanupAndRetentionPreviewPreserveDeskAndSession() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = directory.appendingPathComponent("clip.sqlite")
        let blobs = directory.appendingPathComponent("blobs", isDirectory: true)
        let original = directory.appendingPathComponent("original.txt")
        let originalBytes = Data("synthetic external file".utf8)
        try originalBytes.write(to: original)

        let saved = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: database),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobs))
        )
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: saved,
            broker: PasteboardBroker(board: board),
            deskRepository: saved,
            quickLookController: ClipboardQuickLookController(
                stagingDirectory: directory.appendingPathComponent("preview")
            )
        )
        let now = Date()
        let yesterday = now.addingTimeInterval(-2 * 86_400)
        let old = WeaveAsset(
            kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("old record"), contentFingerprint: "old",
            createdAt: yesterday, updatedAt: yesterday
        )
        let pinned = WeaveAsset(
            kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("fixed record"), contentFingerprint: "fixed",
            isPinned: true, createdAt: yesterday, updatedAt: yesterday
        )
        let recent = WeaveAsset(
            kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("recent record"), contentFingerprint: "recent",
            sourceBundleID: "test.source.audit", createdAt: now, updatedAt: now
        )
        let shared = WeaveAsset(
            kind: .file, scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: original.path),
            contentFingerprint: "shared", sourceBundleID: "test.source.audit",
            createdAt: now, updatedAt: now
        )
        for asset in [old, pinned, recent, shared] { _ = try await saved.upsert(asset) }
        var stricter = UserSettings.defaults
        stricter.clipboardRetentionDays = 1
        let predictedRemoval = await store.retentionRemovalCount(for: stricter)
        XCTAssertEqual(predictedRemoval, 1)
        let fiveMinutes = ClipboardHistoryRemoval.since(now.addingTimeInterval(-300))
        let recentCount = await store.clipboardHistoryCount(matching: fiveMinutes)
        let sourceCount = await store.clipboardHistoryCount(matching: .source("test.source.audit"))
        XCTAssertEqual(recentCount, 2)
        XCTAssertEqual(sourceCount, 2)

        await store.clearClipboardHistory(matching: fiveMinutes)
        XCTAssertFalse(store.historyClearFailed)
        let remaining = try await saved.query(AssetQuery(scope: .clipboardHistory))
        let desk = try await saved.asset(id: shared.id, in: .deskResident)
        let sharedHistory = try await saved.asset(id: shared.id, in: .clipboardHistory)
        XCTAssertEqual(Set(remaining.map(\.id)), Set([old.id, pinned.id]))
        XCTAssertEqual(desk?.scopes, [.deskResident])
        XCTAssertNil(sharedHistory)
        XCTAssertEqual(try Data(contentsOf: original), originalBytes)

        await store.clearClipboardHistory(matching: .unpinned)
        let remainingPinned = try await saved.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(remainingPinned.map(\.id), [pinned.id])

        await store.setMemoryOnly(true)
        XCTAssertTrue(store.hasSavedClipboardHistoryStore)
        let sessionEntry = await store.createSnippet(text: "session-only record")
        let archivedCount = await store.clipboardHistoryCount(matching: .all, savedHistory: true)
        XCTAssertEqual(archivedCount, 1)
        await store.clearClipboardHistory(matching: .all, savedHistory: true)
        XCTAssertFalse(store.historyClearFailed)
        let sessionHistory = try await store.repository.query(AssetQuery(scope: .clipboardHistory))
        let savedHistory = try await saved.query(AssetQuery(scope: .clipboardHistory))
        let savedDesk = try await saved.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(sessionHistory.first?.id, sessionEntry?.id)
        XCTAssertTrue(savedHistory.isEmpty)
        XCTAssertEqual(savedDesk.map(\.id), [shared.id])
        XCTAssertEqual(try Data(contentsOf: original), originalBytes)
        await store.repository.close()
        await saved.close()
    }

    func testManagedBlobStoreSupportsPersistentAtomicOpsAndReconciliation() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let blobRoot = tempDir.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let store = try ManagedBlobStore(mode: .persistent(rootURL: blobRoot), maxPayloadBytes: 1_024 * 1_024)

        let id1 = UUID()
        let payload1 = Data("hello-celadon-blob".utf8)
        _ = try await store.writeBlob(id: id1, data: payload1, fileExtension: "txt")
        let readBack = try await store.readBlob(id: id1, fileExtension: "txt")
        XCTAssertEqual(readBack, payload1)

        // Inject an orphaned blob and an orphaned `.pending` file; reconciliation must remove both while keeping `id1`.
        let orphanID = UUID()
        _ = try await store.writeBlob(id: orphanID, data: Data("orphan".utf8), fileExtension: "png")
        let stalePending = blobRoot.appendingPathComponent("\(UUID().uuidString).pending")
        try Data("partial".utf8).write(to: stalePending)

        let reclaimed = try await store.reconcileOrphanedBlobs(keeping: [id1])
        XCTAssertEqual(reclaimed, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stalePending.path))
        let stillHere = try await store.readBlob(id: id1, fileExtension: "txt")
        XCTAssertEqual(stillHere, payload1)

        // Memory-only store writes nothing to disk.
        let memStore = try ManagedBlobStore(mode: .memoryOnly)
        let memID = UUID()
        _ = try await memStore.writeBlob(id: memID, data: Data("mem-only".utf8), fileExtension: "png")
        let memData = try await memStore.readBlob(id: memID, fileExtension: "png")
        XCTAssertEqual(memData, Data("mem-only".utf8))
    }

    func testSQLiteRepositorySupportsFTS5CJKDeduplicationClearAndExternalFileSafety() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("Database/weavepivot.sqlite")
        let blobRoot = tempDir.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobRoot))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)

        // Create a real user external file on disk that MUST NEVER be deleted by clear/remove.
        let externalFileURL = tempDir.appendingPathComponent("user-important-design.txt")
        try Data("keep-external-intact".utf8).write(to: externalFileURL)

        let clipText = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Swift 6 async actor query optimization"),
            contentFingerprint: "fp-text-1"
        )
        let cjkText = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("织枢本地青玉检索测试文本"),
            contentFingerprint: "fp-cjk-1"
        )
        let imgBlobID = UUID()
        let imgBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        _ = try await repo.storeManagedBlob(id: imgBlobID, data: imgBytes, fileExtension: "png")
        let dualAsset = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .managedBlob(blobID: imgBlobID, fileExtension: "png"),
            contentFingerprint: "fp-img-1",
            byteCount: Int64(imgBytes.count)
        )
        let externalAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: externalFileURL.path),
            contentFingerprint: "fp-ext-1"
        )

        _ = try await repo.upsert(clipText)
        _ = try await repo.upsert(cjkText)
        _ = try await repo.upsert(dualAsset)
        _ = try await repo.upsert(externalAsset)

        // Deduplication preserves original ID and merges scopes.
        let dupUpsert = WeaveAsset(
            id: UUID(),
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Swift 6 async actor query optimization"),
            contentFingerprint: "fp-text-1"
        )
        let merged = try await repo.upsert(dupUpsert)
        XCTAssertEqual(merged.id, clipText.id)
        XCTAssertEqual(merged.scopes, [.clipboardHistory, .deskResident])

        // FTS5 English query & CJK substring query.
        let englishHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "optimization"))
        XCTAssertEqual(englishHits.map(\.id), [clipText.id])
        let chineseHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "青玉检索"))
        XCTAssertEqual(chineseHits.map(\.id), [cjkText.id])

        // Clear clipboard history: clipboard-only `cjkText` deleted; dual-scope `clipText` & `dualAsset` survive on Desk.
        try await repo.clearClipboardHistory()
        let remainingClipboard = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertTrue(remainingClipboard.isEmpty)
        let remainingDesk = try await repo.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(Set(remainingDesk.map(\.id)), [clipText.id, dualAsset.id, externalAsset.id])
        let survivingBlob = try await repo.readManagedBlob(id: imgBlobID, fileExtension: "png")
        XCTAssertEqual(survivingBlob, imgBytes)

        // Removing external reference must leave the user's file on disk untouched (TC-DESK-02 / ADR-009).
        try await repo.remove(ids: [externalAsset.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: externalFileURL.path))

        await repo.close()
    }

    @MainActor
    func testClipboardAndDeskRemoveOnlyTheirScopeAndKeepSharedPayloads() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let blobRoot = tempDir.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobRoot))
        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: tempDir.appendingPathComponent("Database/weavepivot.sqlite")),
            blobStore: blobStore
        )
        let board = NSPasteboard(name: NSPasteboard.Name("test.scope-removal.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let clipboard = ClipboardStore(repository: repository, broker: PasteboardBroker(board: board))
        let desk = DeskStore(repository: repository, taskEngine: TaskEngine())
        let png = try makeTinyPNGData(width: 8, height: 8)

        func addImage(keyword: String, scopes: Set<RetentionScope>) async throws -> (asset: WeaveAsset, blobID: UUID) {
            let blobID = UUID()
            _ = try await repository.storeManagedBlob(id: blobID, data: png, fileExtension: "png")
            let asset = WeaveAsset(
                kind: .image,
                scopes: scopes,
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
                contentFingerprint: keyword,
                byteCount: Int64(png.count)
            )
            let saved = try await repository.upsert(asset, title: keyword, searchText: keyword)
            return (saved, blobID)
        }

        let clipboardFirst = try await addImage(keyword: "cedar", scopes: [.clipboardHistory, .deskResident])
        let deskFirst = try await addImage(keyword: "bamboo", scopes: [.clipboardHistory, .deskResident])
        let clipboardOnly = try await addImage(keyword: "willow", scopes: [.clipboardHistory])
        let externalURL = tempDir.appendingPathComponent("synthetic-original.txt")
        let externalBytes = Data("keep intact".utf8)
        try externalBytes.write(to: externalURL)
        let external = try await repository.upsert(WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: externalURL.path),
            contentFingerprint: "external-original"
        ))

        await clipboard.remove(clipboardFirst.asset)
        await desk.removeAssets(ids: [deskFirst.asset.id, external.id])

        let remainingDesk = try await repository.query(AssetQuery(scope: .deskResident, searchText: "cedar"))
        let remainingClipboard = try await repository.query(AssetQuery(scope: .clipboardHistory, searchText: "bamboo"))
        XCTAssertEqual(remainingDesk.map(\.id), [clipboardFirst.asset.id])
        XCTAssertEqual(remainingDesk.first?.scopes, [.deskResident])
        XCTAssertEqual(remainingClipboard.map(\.id), [deskFirst.asset.id])
        XCTAssertEqual(remainingClipboard.first?.scopes, [.clipboardHistory])
        let firstBlob = try await repository.readManagedBlob(id: clipboardFirst.blobID, fileExtension: "png")
        let secondBlob = try await repository.readManagedBlob(id: deskFirst.blobID, fileExtension: "png")
        XCTAssertEqual(firstBlob, png)
        XCTAssertEqual(secondBlob, png)

        await clipboard.removeBatch([deskFirst.asset.id, clipboardOnly.asset.id, external.id, clipboardFirst.asset.id])
        let afterBatch = try await repository.query(AssetQuery())
        XCTAssertEqual(afterBatch.map(\.id), [clipboardFirst.asset.id])
        let blobAfterWrongScopeRemoval = try await repository.readManagedBlob(id: clipboardFirst.blobID, fileExtension: "png")
        XCTAssertEqual(blobAfterWrongScopeRemoval, png)

        await desk.removeAssets(ids: [clipboardFirst.asset.id])
        let finalAssets = try await repository.query(AssetQuery())
        let remainingFiles = try FileManager.default.contentsOfDirectory(atPath: blobRoot.path)
        XCTAssertTrue(finalAssets.isEmpty)
        XCTAssertTrue(remainingFiles.isEmpty)
        XCTAssertEqual(try Data(contentsOf: externalURL), externalBytes)
        await repository.close()
    }

    @MainActor
    func testClipboardMemoryModeKeepsDeskPersistentAndResolvesBothAssetCopies() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let databaseURL = tempDir.appendingPathComponent("Database/weavepivot.sqlite")
        let blobURL = tempDir.appendingPathComponent("ManagedBlobs")
        let durable = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: databaseURL),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobURL))
        )
        let board = NSPasteboard(name: NSPasteboard.Name("test.private-desk.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let store = ClipboardStore(repository: durable, broker: PasteboardBroker(board: board), deskRepository: durable)
        let firstDesk = try await durable.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("original desk note"),
            contentFingerprint: "original-desk-note"
        ))
        let durableClip = await store.createSnippet(text: "persistent clipboard item", pinned: false)

        await store.setMemoryOnly(true)
        XCTAssertTrue(store.isMemoryOnly)
        XCTAssertTrue(store.deskRepository === durable)
        XCTAssertFalse(store.repository === durable)
        XCTAssertEqual(store.deskItems.map(\.id), [firstDesk.id])
        XCTAssertTrue(store.items.isEmpty)
        let sessionRepo = store.repository

        let pngData = try makeTinyPNGData(width: 8, height: 6)
        let payload = ParsedPasteboardPayload(
            kind: .image,
            contentType: "public.png",
            data: pngData,
            searchableText: "session image",
            fileExtension: "png"
        )
        let ingested = await store.ingest(payload: payload, sourceBundleID: nil)
        let privateImage = try XCTUnwrap(ingested)
        let privateClip = await store.createSnippet(text: "private session text", pinned: false)
        let unpromoted = try XCTUnwrap(privateClip)
        let durableAssetsBeforePromotion = try await durable.query(AssetQuery())
        XCTAssertFalse(durableAssetsBeforePromotion.contains { $0.id == privateImage.id || $0.id == unpromoted.id })

        await store.promoteToDesk(privateImage)
        let clipLookup = await store.lookupAsset(id: privateImage.id, preferredScope: .clipboardHistory)
        let deskLookup = await store.lookupAsset(id: privateImage.id, preferredScope: .deskResident)
        let deskImage = try XCTUnwrap(deskLookup)
        XCTAssertEqual(clipLookup?.scopes, [.clipboardHistory])
        XCTAssertEqual(deskImage.scopes, [.deskResident])
        XCTAssertTrue(store.repository(for: deskImage) === durable)
        XCTAssertTrue(store.repository(for: privateImage) === sessionRepo)
        let deskBlob = try XCTUnwrap(deskImage.payloadLocation.ownedBlobID)
        XCTAssertNotEqual(deskBlob, privateImage.payloadLocation.ownedBlobID)
        let persistedPNG = try await durable.readManagedBlob(id: deskBlob, fileExtension: "png")
        XCTAssertEqual(persistedPNG, pngData)
        let copied = await store.copyBack(deskImage)
        XCTAssertTrue(copied)
        XCTAssertEqual(board.data(forType: .png), pngData)

        await store.togglePin(privateImage)
        let pinnedClip = await store.lookupAsset(id: privateImage.id, preferredScope: .clipboardHistory)
        let untouchedDesk = await store.lookupAsset(id: privateImage.id, preferredScope: .deskResident)
        XCTAssertEqual(pinnedClip?.isPinned, true)
        XCTAssertEqual(untouchedDesk?.isPinned, false)

        await store.setMemoryOnly(false)
        XCTAssertTrue(store.repository === durable)
        XCTAssertEqual(store.items.map(\.id), [try XCTUnwrap(durableClip).id])
        let noSessionText = try await durable.asset(id: unpromoted.id)
        let noDurableImageHistory = try await durable.asset(id: privateImage.id, in: .clipboardHistory)
        XCTAssertNil(noSessionText)
        XCTAssertNil(noDurableImageHistory)
        await durable.close()

        let reopened = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: databaseURL),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobURL))
        )
        let relaunched = try ClipboardStore.makeDefault(memoryOnly: true, board: board, deskRepository: reopened)
        await relaunched.reload()
        XCTAssertTrue(relaunched.items.isEmpty)
        XCTAssertEqual(Set(relaunched.deskItems.map(\.id)), [firstDesk.id, deskImage.id])
        let afterRelaunch = try await reopened.readManagedBlob(id: deskBlob, fileExtension: "png")
        XCTAssertEqual(afterRelaunch, pngData)
        await reopened.close()
    }

    func testSQLiteRetentionEvictsOldClipboardOnlyWhileProtectingPinnedAndDeskItems() async throws {
        let memBlob = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: memBlob)

        let now = Date()
        let expiredDate = now.addingTimeInterval(-35 * 86_400)
        let oldUnpinned = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("old unpinned"),
            contentFingerprint: "old-unpinned",
            isPinned: false,
            createdAt: expiredDate,
            updatedAt: expiredDate
        )
        let oldPinned = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("old pinned"),
            contentFingerprint: "old-pinned",
            isPinned: true,
            createdAt: expiredDate,
            updatedAt: expiredDate
        )
        let oldDesk = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .inlineText("old desk"),
            contentFingerprint: "old-desk",
            isPinned: false,
            createdAt: expiredDate,
            updatedAt: expiredDate
        )

        _ = try await repo.upsert(oldUnpinned)
        _ = try await repo.upsert(oldPinned)
        _ = try await repo.upsert(oldDesk)

        let evicted = try await repo.enforceRetention(settings: .defaults, now: now)
        XCTAssertEqual(evicted, 1)

        let remaining = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(Set(remaining.map(\.id)), [oldPinned.id, oldDesk.id])
        await repo.close()
    }

    func testClipboardQuotaUsesLiveClipboardOnlyBlobs() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: tempDir.appendingPathComponent("Database/weavepivot.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: tempDir.appendingPathComponent("ManagedBlobs")))
        )
        let now = Date()

        func addBlob(
            _ identifier: String,
            bytes: Int,
            scopes: Set<RetentionScope>,
            lastUsed: Date,
            pinned: Bool = false
        ) async throws -> UUID {
            let data = Data(repeating: 0x41, count: bytes)
            let asset = WeaveAsset(
                kind: .image,
                scopes: scopes,
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: identifier,
                isPinned: pinned,
                byteCount: Int64(bytes),
                updatedAt: lastUsed
            )
            let draft = SQLiteAssetRepository.ManagedAssetDraft(
                asset: asset,
                title: identifier,
                searchText: identifier,
                blobData: data
            )
            _ = try await repository.publishManagedAssets([draft])
            return asset.id
        }

        let desk = try await addBlob("desk", bytes: 24, scopes: [.deskResident], lastUsed: now)
        let shared = try await addBlob("shared", bytes: 24, scopes: [.clipboardHistory, .deskResident], lastUsed: now)
        let oldest = try await addBlob("old-clip", bytes: 6, scopes: [.clipboardHistory], lastUsed: now.addingTimeInterval(-60))
        _ = try await repository.storeManagedBlob(id: UUID(), data: Data(repeating: 0x41, count: 20), fileExtension: "png")

        var settings = UserSettings.defaults
        settings.clipboardManagedBlobSoftLimitBytes = 10
        let belowLimit = try await repository.enforceRetention(settings: settings, now: now)
        XCTAssertEqual(belowLimit, 0)

        let pinned = try await addBlob("pinned", bytes: 3, scopes: [.clipboardHistory], lastUsed: now, pinned: true)
        let recent = try await addBlob("recent", bytes: 7, scopes: [.clipboardHistory], lastUsed: now)
        let evicted = try await repository.enforceRetention(settings: settings, now: now)
        XCTAssertEqual(evicted, 1)
        let remaining = try await repository.query(AssetQuery())
        XCTAssertEqual(Set(remaining.map(\.id)), [desk, shared, pinned, recent])
        XCTAssertFalse(remaining.contains { $0.id == oldest })
        await repository.close()
    }

    @MainActor
    func testManagedClipboardAndDeskIngressDeduplicateWithoutOrphanedPayloads() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let blobURL = tempDir.appendingPathComponent("ManagedBlobs")
        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: tempDir.appendingPathComponent("Database/weavepivot.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobURL))
        )
        let board = NSPasteboard(name: NSPasteboard.Name("test.managed-ingress.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let clipboard = ClipboardStore(repository: repository, broker: PasteboardBroker(board: board))
        let desk = DeskStore(repository: repository, taskEngine: TaskEngine())
        let png = try makeTinyPNGData(width: 8, height: 6)
        let payload = ParsedPasteboardPayload(
            kind: .image,
            contentType: "public.png",
            data: png,
            searchableText: "synthetic image",
            fileExtension: "png"
        )
        let initial = await clipboard.ingest(payload: payload, sourceBundleID: nil)
        let captured = try XCTUnwrap(initial)
        let repeated = await clipboard.ingest(payload: payload, sourceBundleID: nil)
        XCTAssertEqual(repeated?.id, captured.id)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: blobURL.path).count, 1)

        board.clearContents()
        XCTAssertTrue(board.setData(png, forType: .png))
        let pasted = await desk.pasteFromSystemPasteboard(board: board)
        XCTAssertEqual(pasted.map(\.id), [captured.id])
        XCTAssertEqual(pasted.first?.scopes, [.clipboardHistory, .deskResident])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: blobURL.path).count, 1)

        let external = tempDir.appendingPathComponent("synthetic-import.txt")
        let bytes = Data("Leave the original unchanged".utf8)
        try bytes.write(to: external)
        desk.copyExternalFilesOnImport = true
        let imported = await desk.ingestDroppedURLs([external])
        let importedAgain = await desk.ingestDroppedURLs([external])
        let managed = try XCTUnwrap(imported.first)
        XCTAssertEqual(importedAgain.map(\.id), [managed.id])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: blobURL.path).count, 2)
        let importedBlobID = try XCTUnwrap(managed.payloadLocation.ownedBlobID)
        let importedBytes = try await repository.readManagedBlob(id: importedBlobID, fileExtension: "txt")
        XCTAssertEqual(importedBytes, bytes)
        XCTAssertEqual(try Data(contentsOf: external), bytes)
        await repository.close()
    }

    func testPasteboardParserFallbackFixesM1bGapAndRespectsSensitiveMarkers() throws {
        // 1. M1b regression test (TC-CLIP-01): higher-priority `public.png` is empty/corrupt,
        // so parser MUST fall back cleanly to valid `public.utf8-plain-text` in the same item.
        let corruptPNGAndText = MockPasteboardItemSnapshot(
            availableTypes: ["public.png", "public.utf8-plain-text"],
            storage: [
                "public.png": Data([0x00, 0x01, 0x02]), // corrupt PNG bytes
                "public.utf8-plain-text": Data("Fallback plain text value".utf8)
            ]
        )
        let fallbackOutcome = PasteboardMultiRepresentationParser.parse(item: corruptPNGAndText)
        guard case .payload(let fallbackPayload) = fallbackOutcome else {
            XCTFail("Expected fallback to UTF-8 plain text, got \(fallbackOutcome)")
            return
        }
        XCTAssertEqual(fallbackPayload.kind, .text)
        XCTAssertEqual(fallbackPayload.searchableText, "Fallback plain text value")

        // 2. Concealed / Transient sensitive marker must reject immediately without reading payload.
        let concealedItem = MockPasteboardItemSnapshot(
            availableTypes: ["org.nspasteboard.ConcealedType", "public.utf8-plain-text"],
            storage: ["public.utf8-plain-text": Data("super-secret-password".utf8)]
        )
        XCTAssertEqual(PasteboardMultiRepresentationParser.parse(item: concealedItem), .rejected(.sensitiveMarker))

        // 3. Continuity async image promise: 0-byte declared image with no text sibling returns `.pendingContinuityImage`.
        let pendingImage = MockPasteboardItemSnapshot(
            availableTypes: ["public.png"],
            storage: ["public.png": Data()]
        )
        XCTAssertEqual(PasteboardMultiRepresentationParser.parse(item: pendingImage), .rejected(.pendingContinuityImage))
    }

    @MainActor
    func testIsolatedPasteboardBrokerPauseResumeSuppressAndPluginLifecycle() async throws {
        let boardName = NSPasteboard.Name("com.willxue.pw.weavepivot.unit.\(UUID().uuidString)")
        let board = NSPasteboard(name: boardName)
        defer { board.releaseGlobally() }

        let store = try ClipboardStore.makeDefault(memoryOnly: true, board: board)
        var capturedBatches: [[ParsedPasteboardPayload]] = []
        store.broker.start { payloads, _ in
            capturedBatches.append(payloads)
        }

        // Write text and poll cleanly.
        board.clearContents()
        board.setString("First copied item", forType: .string)
        let firstOutcomes = store.broker.pollOnce()
        XCTAssertEqual(firstOutcomes.count, 1)
        XCTAssertEqual(capturedBatches.count, 1)

        // Pause -> write secret while paused -> poll must ignore -> resume must NOT retroactively collect (TC-CLIP-03).
        store.pause(duration: nil)
        board.clearContents()
        board.setString("Copied while paused", forType: .string)
        XCTAssertTrue(store.broker.pollOnce().isEmpty)
        store.resume()
        XCTAssertTrue(store.broker.pollOnce().isEmpty)
        XCTAssertEqual(capturedBatches.count, 1)

        // Test ClipboardPlugin activation & deactivation through PluginRegistry.
        let plugin = ClipboardPlugin(store: store, liveMonitoring: false)
        let registry = PluginRegistry()
        try await registry.register(plugin)
        try await registry.activate(id: ClipboardPlugin.pluginID)
        let activeSnapshot = await registry.snapshot(id: ClipboardPlugin.pluginID)
        XCTAssertEqual(activeSnapshot?.state, .active)

        try await registry.deactivate(id: ClipboardPlugin.pluginID, markDisabled: true)
        XCTAssertFalse(store.broker.isRunning)
        let disabledSnapshot = await registry.snapshot(id: ClipboardPlugin.pluginID)
        XCTAssertEqual(disabledSnapshot?.state, .disabled)
    }

    @MainActor
    private final class AccessBehaviorBox {
        var value: NSPasteboard.AccessBehavior
        init(_ value: NSPasteboard.AccessBehavior) { self.value = value }
    }

    @MainActor
    func testClipboardCaptureStatusReflectsAccessAndNeverHarvestsBlockedCopies() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("test.capture-access.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let behavior = AccessBehaviorBox(.default)
        let broker = PasteboardBroker(
            board: board,
            accessBehaviorProvider: { behavior.value },
            frontmostBundleIDProvider: { nil }
        )
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let store = ClipboardStore(repository: repository, broker: broker)
        var recorded: [String] = []
        broker.start { payloads, _ in recorded += payloads.map(\.searchableText) }
        defer { broker.stop() }

        XCTAssertEqual(PasteboardBroker.accessRestriction(for: .default, isGeneralPasteboard: true), .notDetermined)
        XCTAssertNil(PasteboardBroker.accessRestriction(for: .default, isGeneralPasteboard: false))
        XCTAssertEqual(store.captureState, .recording)

        behavior.value = .ask
        board.clearContents()
        XCTAssertTrue(board.setString("Blocked by consent setting", forType: .string))
        XCTAssertEqual(broker.pollOnce(), [.rejected(.accessRequiresUserConsent)])
        XCTAssertEqual(store.captureState, .systemAccessRestricted(.asksEveryTime))

        behavior.value = .alwaysDeny
        store.refreshCaptureState()
        XCTAssertEqual(store.captureState, .systemAccessRestricted(.denied))
        board.clearContents()
        XCTAssertTrue(board.setString("Blocked by deny setting", forType: .string))
        XCTAssertEqual(broker.pollOnce(), [.rejected(.accessDenied)])

        board.clearContents()
        XCTAssertTrue(board.setString("Copied before access was restored", forType: .string))
        behavior.value = .alwaysAllow
        store.refreshCaptureState()
        XCTAssertTrue(broker.pollOnce().isEmpty)
        XCTAssertTrue(recorded.isEmpty)
        XCTAssertEqual(store.captureState, .recording)

        board.clearContents()
        XCTAssertTrue(board.setString("Copied after access was restored", forType: .string))
        XCTAssertEqual(broker.pollOnce().count, 1)
        XCTAssertEqual(recorded, ["Copied after access was restored"])

        broker.stop()
        XCTAssertEqual(store.captureState, .inactive)
    }

    @MainActor
    func testSkipNextClipboardCopySurvivesSuppressionPauseAndAccessChanges() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("test.skip-next.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let behavior = AccessBehaviorBox(.alwaysAllow)
        let broker = PasteboardBroker(
            board: board,
            accessBehaviorProvider: { behavior.value },
            frontmostBundleIDProvider: { nil }
        )
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let store = ClipboardStore(repository: repository, broker: broker)
        var recorded: [String] = []
        broker.start { payloads, _ in recorded += payloads.map(\.searchableText) }
        defer { broker.stop() }

        func write(_ value: String) {
            board.clearContents()
            XCTAssertTrue(board.setString(value, forType: .string))
        }

        write("already copied when skip was armed")
        store.skipNextCopy()
        XCTAssertEqual(store.captureState, .skippingNextCopy)
        XCTAssertEqual(broker.pollOnce().count, 1)
        XCTAssertTrue(store.isSkipNextCopyArmed)

        write("WeavePivot write-back")
        broker.suppressCurrent()
        XCTAssertTrue(broker.pollOnce().isEmpty)
        XCTAssertTrue(store.isSkipNextCopyArmed)

        store.pause(duration: nil)
        write("copied while paused")
        XCTAssertTrue(broker.pollOnce().isEmpty)
        XCTAssertTrue(store.isSkipNextCopyArmed)
        store.resume()
        XCTAssertEqual(store.captureState, .skippingNextCopy)
        XCTAssertTrue(broker.pollOnce().isEmpty)

        behavior.value = .ask
        write("copied without permission")
        XCTAssertEqual(broker.pollOnce(), [.rejected(.accessRequiresUserConsent)])
        XCTAssertTrue(store.isSkipNextCopyArmed)
        behavior.value = .alwaysAllow
        store.refreshCaptureState()
        XCTAssertEqual(store.captureState, .skippingNextCopy)
        XCTAssertTrue(broker.pollOnce().isEmpty)

        write("copy to skip")
        XCTAssertEqual(broker.pollOnce(), [.rejected(.skippedNextCopy)])
        XCTAssertFalse(store.isSkipNextCopyArmed)
        XCTAssertEqual(store.captureState, .recording)

        store.skipNextCopy()
        store.cancelSkippingNextCopy()
        write("copied after canceling skip")
        XCTAssertEqual(broker.pollOnce().count, 1)
        XCTAssertEqual(recorded, ["already copied when skip was armed", "copied after canceling skip"])

        store.skipNextCopy()
        broker.stop()
        XCTAssertEqual(store.captureState, .inactive)
        XCTAssertFalse(store.isSkipNextCopyArmed)
    }

    @MainActor
    func testTimedPasteboardPauseResumesStoreAndClearsWingWithoutBackfill() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("test.pause-expiry.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let broker = PasteboardBroker(board: board, frontmostBundleIDProvider: { nil })
        let store = ClipboardStore(repository: repository, broker: broker)
        var wingClaims: [IslandWingClaim?] = []
        store.onWingClaimChanged = { wingClaims.append($0) }

        store.pause(duration: nil)
        XCTAssertEqual(store.captureState, .paused(until: nil))
        let earliestDeadline = Date.now.addingTimeInterval(0.02)
        store.pause(duration: 0.02)
        guard case .paused(let resumeDate?) = store.captureState else {
            return XCTFail("A timed pause must expose its resume date")
        }
        XCTAssertGreaterThanOrEqual(resumeDate, earliestDeadline)
        XCTAssertTrue(store.isPaused)
        XCTAssertTrue(broker.isPaused)
        XCTAssertEqual((wingClaims.last ?? nil)?.id, "clipboard.paused")
        board.clearContents()
        XCTAssertTrue(board.setString("written during the pause", forType: .string))
        XCTAssertTrue(broker.pollOnce().isEmpty)

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(1)
        while store.isPaused && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(store.isPaused)
        XCTAssertFalse(broker.isPaused)
        XCTAssertEqual(store.captureState, .inactive)
        XCTAssertEqual(wingClaims.count, 2)
        XCTAssertNil(wingClaims.last ?? nil)
        XCTAssertTrue(broker.pollOnce().isEmpty)
    }

    @MainActor
    func testContinuityRetryKeepsTypeAndSensitiveContentFilters() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("test.continuity-policy.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(
            board: board,
            minimumInterval: 2,
            maximumInterval: 2,
            frontmostBundleIDProvider: { "com.example.synthetic-editor" }
        )
        broker.capturePolicy.captureLinks = false
        broker.sensitiveFilter = SensitiveContentFilter(customPatterns: ["synthetic-private-token"])
        var captured: [ParsedPasteboardPayload] = []
        broker.start { payloads, _ in captured.append(contentsOf: payloads) }
        defer { broker.stop() }

        let pending = NSPasteboardItem()
        XCTAssertTrue(pending.setData(Data(), forType: .png))
        let link = NSPasteboardItem()
        XCTAssertTrue(link.setString("https://example.invalid/policy", forType: .URL))
        let sensitive = NSPasteboardItem()
        XCTAssertTrue(sensitive.setString("synthetic-private-token", forType: .string))
        board.clearContents()
        XCTAssertTrue(board.writeObjects([pending, link, sensitive]))

        XCTAssertEqual(broker.pollOnce(), [
            .rejected(.pendingContinuityImage),
            .rejected(.filteredByPolicy),
            .rejected(.sensitiveContentPattern)
        ])
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertTrue(captured.isEmpty)
    }

    @MainActor
    func testSourceBundleIDCapturedAndDefaultPasswordManagersExcluded() async throws {
        @MainActor final class FrontAppBox { var bundleID: String? = "com.apple.Safari" }
        let boardName = NSPasteboard.Name("com.willxue.pw.weavepivot.clp01.\(UUID().uuidString)")
        let board = NSPasteboard(name: boardName)
        defer { board.releaseGlobally() }

        let frontApp = FrontAppBox()
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let broker = PasteboardBroker(
            board: board,
            frontmostBundleIDProvider: { frontApp.bundleID }
        )
        let store = ClipboardStore(repository: repo, broker: broker, settings: .defaults)

        var capturedSources: [String?] = []
        var capturedPayloads: [ParsedPasteboardPayload] = []
        broker.start { payloads, sourceBundleID in
            capturedSources.append(sourceBundleID)
            capturedPayloads.append(contentsOf: payloads)
        }

        // 1. Regular app copy records real source bundle ID (`CLP-01`).
        board.clearContents()
        board.setString("Captured from Safari", forType: .string)
        _ = broker.pollOnce()
        XCTAssertEqual(capturedSources, ["com.apple.Safari"])
        XCTAssertEqual(capturedPayloads.count, 1)

        let saved = await store.ingest(payload: capturedPayloads[0], sourceBundleID: capturedSources[0])
        XCTAssertEqual(saved?.sourceBundleID, "com.apple.Safari")
        XCTAssertEqual(store.items.first?.sourceBundleID, "com.apple.Safari")

        // 2. Default excluded password managers must be silently skipped (`CLP-04`).
        frontApp.bundleID = "com.apple.Passwords"
        board.clearContents()
        board.setString("never-capture-password", forType: .string)
        XCTAssertTrue(broker.pollOnce().isEmpty)

        frontApp.bundleID = "com.1password.1password"
        board.clearContents()
        board.setString("never-capture-1password", forType: .string)
        XCTAssertTrue(broker.pollOnce().isEmpty)
        XCTAssertEqual(capturedPayloads.count, 1)

        await repo.close()
    }

    @MainActor
    func testRichTextRTFAndHTMLDualTrackStorageSearchAndWriteBack() async throws {
        let boardName = NSPasteboard.Name("com.willxue.pw.weavepivot.clp02.\(UUID().uuidString)")
        let board = NSPasteboard(name: boardName)
        defer { board.releaseGlobally() }

        let store = try ClipboardStore.makeDefault(memoryOnly: true, board: board)

        // 1. RTF WITHOUT plain-text sibling (simulates AppKit nil-synthesized-plain-text trap).
        let styled = NSAttributedString(
            string: "Hello 织枢 Styled Text",
            attributes: [.font: NSFont.boldSystemFont(ofSize: 15)]
        )
        let rtfData = try XCTUnwrap(
            styled.rtf(from: NSRange(location: 0, length: styled.length), documentAttributes: [:])
        )
        let rtfSnapshot = MockPasteboardItemSnapshot(
            availableTypes: ["public.rtf"],
            storage: ["public.rtf": rtfData]
        )
        guard case .payload(let rtfPayload) = PasteboardMultiRepresentationParser.parse(item: rtfSnapshot) else {
            XCTFail("Expected RTF payload to parse cleanly")
            return
        }
        XCTAssertEqual(rtfPayload.kind, .text)
        XCTAssertEqual(rtfPayload.contentType, "public.rtf")
        XCTAssertEqual(rtfPayload.plainText, "Hello 织枢 Styled Text")

        let ingestedRTF = await store.ingest(payload: rtfPayload, sourceBundleID: "com.apple.Notes")
        let savedRTF = try XCTUnwrap(ingestedRTF)
        XCTAssertTrue(savedRTF.isRichText)
        XCTAssertEqual(savedRTF.richTextFormatLabel, "RTF")
        XCTAssertEqual(savedRTF.defaultDisplayTitle, "Hello 织枢 Styled Text")
        XCTAssertEqual(savedRTF.readableText, "Hello 织枢 Styled Text")

        // FTS5 + CJK search must find the RTF asset by its human-readable plain text.
        let rtfSearchHits = try await store.repository.query(
            AssetQuery(scope: .clipboardHistory, searchText: "织枢")
        )
        XCTAssertEqual(rtfSearchHits.map(\.id), [savedRTF.id])

        // Rich write-back preserves BOTH `.rtf` AND clean `.string` (never raw `{\rtf1...}`).
        let copiedRTF = await store.copyBack(savedRTF, plainTextOnly: false)
        XCTAssertTrue(copiedRTF)
        XCTAssertEqual(board.data(forType: .rtf), rtfData)
        XCTAssertEqual(board.string(forType: .string), "Hello 织枢 Styled Text")

        // Plain-text write-back writes ONLY `.string` and omits `.rtf`.
        let copiedRTFPlain = await store.copyBack(savedRTF, plainTextOnly: true)
        XCTAssertTrue(copiedRTFPlain)
        XCTAssertNil(board.data(forType: .rtf))
        XCTAssertEqual(board.string(forType: .string), "Hello 织枢 Styled Text")

        // 2. HTML WITHOUT plain-text sibling strips scripts/styles/tags offline and decodes entities.
        let htmlString = "<div><style>.x{color:red}</style><h2>金纬标题</h2><p>Hello &amp; <b>WeavePivot</b></p><script>alert(1)</script></div>"
        let htmlData = Data(htmlString.utf8)
        let htmlSnapshot = MockPasteboardItemSnapshot(
            availableTypes: ["public.html"],
            storage: ["public.html": htmlData]
        )
        guard case .payload(let htmlPayload) = PasteboardMultiRepresentationParser.parse(item: htmlSnapshot) else {
            XCTFail("Expected HTML payload to parse cleanly")
            return
        }
        XCTAssertEqual(htmlPayload.contentType, "public.html")
        let htmlPlain = try XCTUnwrap(htmlPayload.plainText)
        XCTAssertTrue(htmlPlain.contains("金纬标题"))
        XCTAssertTrue(htmlPlain.contains("Hello & WeavePivot"))
        XCTAssertFalse(htmlPlain.contains("alert(1)"))
        XCTAssertFalse(htmlPlain.contains("<div>"))

        let ingestedHTML = await store.ingest(payload: htmlPayload, sourceBundleID: "com.apple.Safari")
        let savedHTML = try XCTUnwrap(ingestedHTML)
        XCTAssertEqual(savedHTML.richTextFormatLabel, "HTML")
        XCTAssertEqual(savedHTML.defaultDisplayTitle, "金纬标题")
        XCTAssertFalse(ClipboardSmartGroupClassifier.matches(savedHTML, group: .code))

        let htmlSearchHits = try await store.repository.query(
            AssetQuery(scope: .clipboardHistory, searchText: "金纬标题")
        )
        XCTAssertEqual(htmlSearchHits.map(\.id), [savedHTML.id])

        let copiedHTML = await store.copyBack(savedHTML, plainTextOnly: false)
        XCTAssertTrue(copiedHTML)
        XCTAssertEqual(board.data(forType: .html), htmlData)
        XCTAssertEqual(board.string(forType: .string), htmlPlain)

        let copiedHTMLPlain = await store.copyBack(savedHTML, plainTextOnly: true)
        XCTAssertTrue(copiedHTMLPlain)
        XCTAssertNil(board.data(forType: .html))
        XCTAssertEqual(board.string(forType: .string), htmlPlain)

        // 3. Link write-back provides both `.URL` and `.string`.
        let linkAsset = WeaveAsset(
            kind: .link,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("https://weavepivot.local/docs"),
            contentFingerprint: "fp-link-dual"
        )
        let copiedLink = await store.copyBack(linkAsset)
        XCTAssertTrue(copiedLink)
        XCTAssertEqual(board.string(forType: .URL), "https://weavepivot.local/docs")
        XCTAssertEqual(board.string(forType: .string), "https://weavepivot.local/docs")
    }

    func testPlainTextTakesPrecedenceOverBrowserHTMLWhileRTFAndHTMLFallbackWork() throws {
        // 1. Browser/Electron boilerplate HTML + plain sibling -> plain text (`txt`), never labeled HTML.
        let plainText = "为「珠算 · Zhusuan」制作一支 30 秒产品宣传片。"
        let wrapperHTML = "<meta charset='utf-8'><span style=\"color: rgb(13, 13, 13); font-family: PingFang SC;\">\(plainText)</span>"
        let boilerplateSnapshot = MockPasteboardItemSnapshot(
            availableTypes: ["public.html", "public.utf8-plain-text"],
            storage: [
                "public.html": Data(wrapperHTML.utf8),
                "public.utf8-plain-text": Data(plainText.utf8)
            ]
        )
        guard case .payload(let plainPayload) = PasteboardMultiRepresentationParser.parse(item: boilerplateSnapshot) else {
            XCTFail("Expected boilerplate browser HTML with plain sibling to parse cleanly")
            return
        }
        XCTAssertEqual(plainPayload.kind, .text)
        XCTAssertEqual(plainPayload.contentType, "public.utf8-plain-text")
        XCTAssertEqual(plainPayload.fileExtension, "txt")
        XCTAssertEqual(plainPayload.plainText, plainText)

        // 2. ChatGPT / Chromium / Electron DOM HTML with links/lists/bold/code + plain sibling -> still plain text (`txt`).
        let chatPlain = "[@OpenDesign](plugin://open-design@openai-curated-remote) 制作 30 秒产品宣传片"
        let chatHTML = "<meta charset='utf-8'><p><a href=\"plugin://open-design@openai-curated-remote\"><strong>@OpenDesign</strong></a> 制作 <code>30 秒</code>产品宣传片</p><ul><li>步骤一</li></ul>"
        let chatSnapshot = MockPasteboardItemSnapshot(
            availableTypes: ["public.html", "public.utf8-plain-text"],
            storage: [
                "public.html": Data(chatHTML.utf8),
                "public.utf8-plain-text": Data(chatPlain.utf8)
            ]
        )
        guard case .payload(let chatPayload) = PasteboardMultiRepresentationParser.parse(item: chatSnapshot) else {
            XCTFail("Expected ChatGPT HTML + plain sibling to parse cleanly as plain text")
            return
        }
        XCTAssertEqual(chatPayload.kind, .text)
        XCTAssertEqual(chatPayload.contentType, "public.utf8-plain-text")
        XCTAssertEqual(chatPayload.fileExtension, "txt")
        XCTAssertEqual(chatPayload.plainText, chatPlain)

        // 3. Native macOS rich text (`public.rtf` + plain sibling) preserves dual-track RTF fidelity (`CLP-02`).
        let styled = NSAttributedString(
            string: "织枢富文本",
            attributes: [.font: NSFont.boldSystemFont(ofSize: 15)]
        )
        let rtfData = try XCTUnwrap(
            styled.rtf(from: NSRange(location: 0, length: styled.length), documentAttributes: [:])
        )
        let rtfWithPlainSnapshot = MockPasteboardItemSnapshot(
            availableTypes: ["public.rtf", "public.utf8-plain-text"],
            storage: [
                "public.rtf": rtfData,
                "public.utf8-plain-text": Data("织枢富文本".utf8)
            ]
        )
        guard case .payload(let rtfPayload) = PasteboardMultiRepresentationParser.parse(item: rtfWithPlainSnapshot) else {
            XCTFail("Expected RTF + plain sibling to preserve RTF")
            return
        }
        XCTAssertEqual(rtfPayload.contentType, "public.rtf")
        XCTAssertEqual(rtfPayload.fileExtension, "rtf")
        XCTAssertEqual(rtfPayload.plainText, "织枢富文本")

        // 4. HTML-only item (no plain-text sibling) still falls back to offline dual-track HTML (`ADR-013`).
        let htmlOnly = "<meta charset='utf-8'><p>Visit <a href=\"https://weavepivot.local\"><strong>WeavePivot</strong></a></p>"
        let htmlOnlySnapshot = MockPasteboardItemSnapshot(
            availableTypes: ["public.html"],
            storage: ["public.html": Data(htmlOnly.utf8)]
        )
        guard case .payload(let htmlPayload) = PasteboardMultiRepresentationParser.parse(item: htmlOnlySnapshot) else {
            XCTFail("Expected HTML-only payload to parse via fallback")
            return
        }
        XCTAssertEqual(htmlPayload.contentType, "public.html")
        XCTAssertEqual(htmlPayload.fileExtension, "html")
        XCTAssertEqual(htmlPayload.plainText, "Visit WeavePivot")
    }

    @MainActor
    func testViewModeAndSortOrderPersistAcrossStoreReloadAndLegacySettingsDecode() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-view-prefs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsURL = tempDir.appendingPathComponent("Preferences/settings.json")
        let settingsStore = SettingsStore(mode: .persistent(fileURL: settingsURL))

        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.viewprefs.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let clipboardStore = try ClipboardStore.makeDefault(memoryOnly: true, board: board)
        let deskStore = DeskStore(repository: clipboardStore.repository, taskEngine: TaskEngine())

        var clipboardCallbacks = 0
        clipboardStore.onViewPreferencesChanged = { mode, reversed in
            clipboardCallbacks += 1
            _ = try? settingsStore.update { prefs in
                prefs.clipboardViewModeRawValue = mode.rawValue
                prefs.clipboardSortReversed = reversed
            }
        }
        var deskCallbacks = 0
        deskStore.onViewPreferencesChanged = { mode, reversed in
            deskCallbacks += 1
            _ = try? settingsStore.update { prefs in
                prefs.deskViewModeRawValue = mode.rawValue
                prefs.deskSortReversed = reversed
            }
        }

        // Restoring persisted preferences must not trigger write-back callbacks.
        clipboardStore.applyPersistedViewPreferences(viewMode: .list, isSortReversed: false)
        deskStore.applyPersistedViewPreferences(viewMode: .list, isSortReversed: false)
        XCTAssertEqual(clipboardCallbacks, 0)
        XCTAssertEqual(deskCallbacks, 0)

        // Switching views/sort order persists immediately.
        clipboardStore.viewMode = .grid
        clipboardStore.isSortReversed = true
        deskStore.viewMode = .grid
        deskStore.isSortReversed = true
        _ = try settingsStore.update { prefs in
            prefs.flowWorkspaceModeRawValue = FlowWorkspaceMode.presets.rawValue
        }
        XCTAssertEqual(clipboardCallbacks, 2)
        XCTAssertEqual(deskCallbacks, 2)

        // Reloading from disk restores every hub view preference.
        let reloaded = SettingsStore(mode: .persistent(fileURL: settingsURL))
        XCTAssertEqual(reloaded.current.clipboardViewModeRawValue, "grid")
        XCTAssertTrue(reloaded.current.clipboardSortReversed)
        XCTAssertEqual(reloaded.current.deskViewModeRawValue, "grid")
        XCTAssertTrue(reloaded.current.deskSortReversed)
        XCTAssertEqual(reloaded.current.flowWorkspaceModeRawValue, "presets")

        // Invalid raw values clamp cleanly back to defaults.
        let clamped = try reloaded.update { prefs in
            prefs.clipboardViewModeRawValue = "invalid"
            prefs.deskViewModeRawValue = "invalid"
            prefs.flowWorkspaceModeRawValue = "invalid"
        }
        XCTAssertEqual(clamped.clipboardViewModeRawValue, "list")
        XCTAssertEqual(clamped.deskViewModeRawValue, "list")
        XCTAssertEqual(clamped.flowWorkspaceModeRawValue, "studio")

        // Legacy settings JSON without the new view keys decodes cleanly with defaults.
        let legacyJSON = Data(#"{"languageRawValue":"zh-Hans"}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(PersistedPreferences.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.clipboardViewModeRawValue, "list")
        XCTAssertFalse(decodedLegacy.clipboardSortReversed)
        XCTAssertEqual(decodedLegacy.deskViewModeRawValue, "list")
        XCTAssertFalse(decodedLegacy.deskSortReversed)
        XCTAssertEqual(decodedLegacy.flowWorkspaceModeRawValue, "studio")
    }

    @MainActor
    func testImageWriteBackPreservesNativeTIFFAndHEICUTIs() async throws {
        let boardName = NSPasteboard.Name("com.willxue.pw.weavepivot.clp03.\(UUID().uuidString)")
        let board = NSPasteboard(name: boardName)
        defer { board.releaseGlobally() }

        let store = try ClipboardStore.makeDefault(memoryOnly: true, board: board)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 4,
            height: 4,
            bitsPerComponent: 8,
            bytesPerRow: 16,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = ctx.makeImage() else {
            XCTFail("Failed to construct 4x4 CGImage")
            return
        }

        func encodeImage(_ uti: String) -> Data? {
            let out = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(out, uti as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(dest, cgImage, nil)
            guard CGImageDestinationFinalize(dest) else { return nil }
            return out as Data
        }

        // TIFF write-back must declare `.tiff` (not `.png`).
        let tiffData = try XCTUnwrap(encodeImage("public.tiff"))
        let tiffPayload = ParsedPasteboardPayload(
            kind: .image,
            contentType: "public.tiff",
            data: tiffData,
            searchableText: "image tiff",
            fileExtension: "tiff"
        )
        let ingestedTIFF = await store.ingest(payload: tiffPayload, sourceBundleID: nil)
        let tiffAsset = try XCTUnwrap(ingestedTIFF)
        let copiedTIFF = await store.copyBack(tiffAsset)
        XCTAssertTrue(copiedTIFF)
        XCTAssertEqual(board.data(forType: .tiff), tiffData)
        XCTAssertNil(board.data(forType: .png))

        // HEIC write-back preserves `public.heic` AND attaches a valid PNG fallback sibling.
        if let heicData = encodeImage("public.heic") {
            let heicPayload = ParsedPasteboardPayload(
                kind: .image,
                contentType: "public.heic",
                data: heicData,
                searchableText: "image heic",
                fileExtension: "heic"
            )
            let ingestedHEIC = await store.ingest(payload: heicPayload, sourceBundleID: nil)
            let heicAsset = try XCTUnwrap(ingestedHEIC)
            let copiedHEIC = await store.copyBack(heicAsset)
            XCTAssertTrue(copiedHEIC)
            XCTAssertEqual(board.data(forType: NSPasteboard.PasteboardType("public.heic")), heicData)
            XCTAssertNotNil(board.data(forType: .png))
        }
    }

    @MainActor
    func testLocalizedRelativeTimeAndPausedWingClaim() async throws {
        let now = Date(timeIntervalSince1970: 1_700_100_000)
        let zhTable: [String: String] = [
            "time.relative.now": "刚刚",
            "time.relative.minutes": "%d 分钟前",
            "time.relative.hours": "%d 小时前",
            "time.relative.days": "%d 天前",
            "clipboard.wing.paused": "已暂停"
        ]
        let zhLocalize: (String) -> String = { zhTable[$0] ?? $0 }

        XCTAssertEqual(ClipboardStore.relativeTimeLabel(for: now.addingTimeInterval(-12), now: now, localize: zhLocalize), "刚刚")
        XCTAssertEqual(ClipboardStore.relativeTimeLabel(for: now.addingTimeInterval(-5 * 60), now: now, localize: zhLocalize), "5 分钟前")
        XCTAssertEqual(ClipboardStore.relativeTimeLabel(for: now.addingTimeInterval(-2 * 3600), now: now, localize: zhLocalize), "2 小时前")
        XCTAssertEqual(ClipboardStore.relativeTimeLabel(for: now.addingTimeInterval(-3 * 86400), now: now, localize: zhLocalize), "3 天前")

        @MainActor final class LanguageBox { var useChinese = true }
        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.clp04.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let lang = LanguageBox()
        let store = try ClipboardStore.makeDefault(
            memoryOnly: true,
            board: board,
            localize: { key in lang.useChinese ? (zhTable[key] ?? key) : (key == "clipboard.wing.paused" ? "Paused" : key) }
        )

        var lastWingClaim: IslandWingClaim?
        store.onWingClaimChanged = { lastWingClaim = $0 }
        store.pause(duration: nil)
        XCTAssertEqual(lastWingClaim?.label, "已暂停")

        lang.useChinese = false
        store.refreshLocalizedOutputs()
        XCTAssertEqual(lastWingClaim?.label, "Paused")
    }

    // MARK: - Phase 1 (`CLP-05` ~ `CLP-11`) Unit & Integration Tests

    @MainActor
    func testSourceAppFilteringDistinctCountsAndResolverCache() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.clp05.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }

        let store = try ClipboardStore.makeDefault(memoryOnly: true, board: board)
        let safariPayload = ParsedPasteboardPayload(
            kind: .text, contentType: "public.utf8-plain-text",
            data: Data("Safari clip".utf8), searchableText: "Safari clip", plainText: "Safari clip", fileExtension: "txt"
        )
        let xcodePayload = ParsedPasteboardPayload(
            kind: .text, contentType: "public.utf8-plain-text",
            data: Data("Xcode clip".utf8), searchableText: "Xcode clip", plainText: "Xcode clip", fileExtension: "txt"
        )
        _ = await store.ingest(payload: safariPayload, sourceBundleID: "com.apple.Safari")
        _ = await store.ingest(payload: xcodePayload, sourceBundleID: "com.apple.dt.Xcode")

        XCTAssertEqual(store.availableSourceApps.count, 2)
        store.selectedSourceBundleID = "com.apple.Safari"
        await store.reload()
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.sourceBundleID, "com.apple.Safari")

        // Uninstalled bundle ID resolves gracefully without crashing.
        let missing = SourceAppMetadataResolver.shared.resolve(bundleID: "com.nonexistent.ghost.app", fallbackName: "织枢")
        XCTAssertEqual(missing.displayName, "com.nonexistent.ghost.app")
        XCTAssertNil(missing.icon)
    }

    @MainActor
    func testClipboardImageOfflineOCRIndexingAndSearch() async throws {
        struct MockOCR: TextRecognizing {
            let result: String
            func recognizeText(in image: CGImage, languages: [String]) async throws -> String { result }
        }

        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.clp06.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }

        let store = try ClipboardStore.makeDefault(
            memoryOnly: true,
            board: board,
            ocrService: MockOCR(result: "织枢离线识别 Invoice #2026")
        )

        let pngData = try makeTinyPNGData(width: 12, height: 8)
        let imgPayload = ParsedPasteboardPayload(
            kind: .image,
            contentType: "public.png",
            data: pngData,
            searchableText: "image png",
            fileExtension: "png"
        )
        let ingestedImg = await store.ingest(payload: imgPayload, sourceBundleID: "com.apple.Preview")
        let savedImg = try XCTUnwrap(ingestedImg)
        XCTAssertNil(savedImg.ocrText)

        let recognized = await store.extractTextFromImage(savedImg, copyToPasteboard: true)
        XCTAssertEqual(recognized, "织枢离线识别 Invoice #2026")
        XCTAssertEqual(board.string(forType: .string), "织枢离线识别 Invoice #2026")

        // Search inside image text via SQLite FTS5 & CJK query (`CLP-06`).
        let hits = try await store.repository.query(AssetQuery(scope: .clipboardHistory, searchText: "离线识别"))
        XCTAssertEqual(hits.map(\.id), [savedImg.id])
        XCTAssertEqual(hits.first?.ocrText, "织枢离线识别 Invoice #2026")
        XCTAssertEqual(hits.first?.defaultDisplayTitle, "IMAGE (png)")

        // Concurrent automatic + manual OCR calls for the same image coalesce into a single Vision pass (`MT-06`).
        actor CountingOCR: TextRecognizing {
            private(set) var calls = 0
            func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
                calls += 1
                try? await Task.sleep(nanoseconds: 60_000_000)
                return "Coalesced OCR 4280"
            }
        }
        let countingOCR = CountingOCR()
        let store2 = try ClipboardStore.makeDefault(memoryOnly: true, board: board, ocrService: countingOCR)
        let rawImg2 = await store2.ingest(payload: imgPayload, sourceBundleID: "com.apple.Preview")
        let img2 = try XCTUnwrap(rawImg2)
        async let firstOCR = store2.extractTextFromImage(img2, copyToPasteboard: false)
        async let secondOCR = store2.extractTextFromImage(img2, copyToPasteboard: true)
        let (r1, r2) = await (firstOCR, secondOCR)
        XCTAssertEqual(r1, "Coalesced OCR 4280")
        XCTAssertEqual(r2, "Coalesced OCR 4280")
        let totalCalls = await countingOCR.calls
        XCTAssertEqual(totalCalls, 1)
        XCTAssertEqual(board.string(forType: .string), "Coalesced OCR 4280")
    }

    @MainActor
    func testRecognizedTextCopyWritesClipboardAndRecordsOnceWhenAllowed() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        @MainActor final class AccessBox {
            var value: NSPasteboard.AccessBehavior = .alwaysAllow
        }
        let access = AccessBox()
        let broker = PasteboardBroker(board: board, accessBehaviorProvider: { access.value })
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let store = ClipboardStore(repository: repository, broker: broker)
        let source = "com.example.weavepivot.ocr-fixture"
        store.startMonitoring()
        defer { store.stopMonitoring() }

        @MainActor func drainHistoryWrites() async {
            let pending = Array(store.passiveHarvests.values)
            for harvest in pending {
                _ = await harvest.result
            }
        }

        XCTAssertTrue(store.copyRecognizedText("Recognized line", sourceBundleID: source))
        XCTAssertEqual(board.string(forType: .string), "Recognized line")
        XCTAssertTrue(broker.pollOnce().isEmpty, "The recording must come from the known write, without recapture.")
        await drainHistoryWrites()

        XCTAssertTrue(store.copyRecognizedText("Recognized line", sourceBundleID: source))
        await drainHistoryWrites()
        var entries = try await repository.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(entries.map(\.readableText), ["Recognized line"])
        XCTAssertEqual(entries.first?.sourceBundleID, source)

        broker.pause()
        XCTAssertTrue(store.copyRecognizedText("Copied while paused", sourceBundleID: source))
        XCTAssertEqual(board.string(forType: .string), "Copied while paused")
        broker.resume()

        broker.skipNextCopy()
        XCTAssertTrue(store.copyRecognizedText("One skipped copy", sourceBundleID: source))
        XCTAssertFalse(broker.isSkipNextCopyArmed)

        broker.excludedBundleIDs = [source]
        XCTAssertTrue(store.copyRecognizedText("From excluded application", sourceBundleID: source))
        broker.excludedBundleIDs = []

        broker.capturePolicy = ClipboardCapturePolicy(captureText: false)
        XCTAssertTrue(store.copyRecognizedText("Text capture disabled", sourceBundleID: source))
        broker.capturePolicy = .allowAll

        broker.sensitiveFilter = SensitiveContentFilter(isEnabled: true, customPatterns: ["sensitive-ocr-fixture"])
        XCTAssertTrue(store.copyRecognizedText("sensitive-ocr-fixture", sourceBundleID: source))

        store.settings.clipboardMaxSinglePayloadBytes = 8
        XCTAssertTrue(store.copyRecognizedText("Size limit exceeded", sourceBundleID: source))
        store.settings.clipboardMaxSinglePayloadBytes = UserSettings.defaultMaxSinglePayloadBytes

        access.value = .alwaysDeny
        XCTAssertTrue(store.copyRecognizedText("Clipboard reading denied", sourceBundleID: source))
        XCTAssertEqual(board.string(forType: .string), "Clipboard reading denied")

        store.setMistEnabled(true)
        XCTAssertFalse(store.copyRecognizedText("Mist-blocked copy", sourceBundleID: source))
        await drainHistoryWrites()
        entries = try await repository.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(entries.map(\.readableText), ["Recognized line"])
        XCTAssertEqual(board.string(forType: .string), "Clipboard reading denied")
    }

    @MainActor
    func testClipboardImageOCRCopyDistinguishesFailureAndEmptyResultsAndReusesIndexedText() async throws {
        actor SequencedOCR: TextRecognizing {
            enum RecognitionFailure: Error { case unavailable }

            private(set) var calls = 0

            func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
                throw RecognitionFailure.unavailable
            }

            func analyzeImage(_ image: CGImage, languages: [String]) async throws -> ImageVisionAnalysis {
                calls += 1
                switch calls {
                case 1: throw RecognitionFailure.unavailable
                case 2: return ImageVisionAnalysis(ocrText: nil)
                default: return ImageVisionAnalysis(ocrText: "离线 OCR Fixture")
                }
            }
        }

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let ocr = SequencedOCR()
        let store = try ClipboardStore.makeDefault(memoryOnly: true, board: board, ocrService: ocr)
        let payload = ParsedPasteboardPayload(
            kind: .image,
            contentType: "public.png",
            data: try makeTinyPNGData(width: 12, height: 8),
            searchableText: "image png",
            fileExtension: "png"
        )
        let ingested = await store.ingest(payload: payload, sourceBundleID: "com.apple.Preview")
        let image = try XCTUnwrap(ingested)
        XCTAssertNil(image.ocrText)
        XCTAssertTrue(store.copyText("Existing clipboard fixture"))

        let failed = await store.copyImageText(image)
        XCTAssertEqual(failed, .recognitionFailed)
        XCTAssertEqual(board.string(forType: .string), "Existing clipboard fixture")

        let empty = await store.copyImageText(image)
        XCTAssertEqual(empty, .noText)
        XCTAssertEqual(board.string(forType: .string), "Existing clipboard fixture")

        let copied = await store.copyImageText(image)
        XCTAssertEqual(copied, .copiedText)
        XCTAssertEqual(board.string(forType: .string), "离线 OCR Fixture")

        XCTAssertTrue(store.copyText("Second clipboard fixture"))
        let copiedFromIndex = await store.copyImageText(image)
        XCTAssertEqual(copiedFromIndex, .copiedText)
        XCTAssertEqual(board.string(forType: .string), "离线 OCR Fixture")

        XCTAssertTrue(store.copyText("Private clipboard fixture"))
        store.setMistEnabled(true)
        let concealed = await store.copyImageText(image)
        XCTAssertEqual(concealed, .unavailable)
        XCTAssertEqual(board.string(forType: .string), "Private clipboard fixture")
        let calls = await ocr.calls
        XCTAssertEqual(calls, 3)
    }

    func testRichColorFormatsTextStatsImageMetadataAndTextTransforms() throws {
        // Multi-format color parsing (#RRGGBB, #RRGGBBAA, rgb(), rgba()) & outputs (`CLP-07`).
        guard case .hexColor(let hexNorm, let rgba) = AssetContextDetector.detect(in: "rgb(47, 126, 106)") else {
            XCTFail("Expected rgb() color detection")
            return
        }
        XCTAssertEqual(hexNorm, "#2F7E6A")
        XCTAssertEqual(AssetContextDetector.formattedColor(rgba, as: .hex), "#2F7E6A")
        XCTAssertEqual(AssetContextDetector.formattedColor(rgba, as: .rgb), "rgb(47, 126, 106)")
        XCTAssertEqual(AssetContextDetector.formattedColor(rgba, as: .hsl), "hsl(165, 46%, 34%)")
        XCTAssertEqual(AssetContextDetector.formattedColor(rgba, as: .css), "color: #2F7E6A;")
        XCTAssertTrue(AssetContextDetector.formattedColor(rgba, as: .swiftUI).hasPrefix("Color(red:"))

        // Text statistics & header-only image dimensions (`CLP-07`).
        let stats = AssetContextDetector.textStatistics(for: "Hello WeavePivot\n第二行测试")
        XCTAssertEqual(stats.lineCount, 2)
        XCTAssertEqual(stats.characterCount, "Hello WeavePivot\n第二行测试".count)
        XCTAssertGreaterThanOrEqual(stats.wordCount, 2)

        let pngData = try makeTinyPNGData(width: 24, height: 14)
        let meta = try XCTUnwrap(AssetContextDetector.imageMetadata(from: pngData, fileExtension: "png"))
        XCTAssertEqual(meta.pixelWidth, 24)
        XCTAssertEqual(meta.pixelHeight, 14)
        XCTAssertEqual(meta.summaryLabel, "24 × 14 · PNG")

        // Offline text transforms (`CLP-09`).
        XCTAssertEqual(AssetContextDetector.transform("  hello \n\n  world  ", using: .trimWhitespace), "hello \n\n  world")
        XCTAssertEqual(AssetContextDetector.transform("line1\n\n  line2\nline3", using: .collapseNewlines), "line1 line2 line3")
        XCTAssertEqual(AssetContextDetector.transform("hello_weave_pivot", using: .camelCase), "helloWeavePivot")
        XCTAssertEqual(AssetContextDetector.transform("a b&c", using: .urlEncode), "a%20b%26c")
        XCTAssertEqual(AssetContextDetector.transform("a%20b%26c", using: .urlDecode), "a b&c")
        let b64 = try XCTUnwrap(AssetContextDetector.transform("织枢Weave", using: .base64Encode))
        XCTAssertEqual(AssetContextDetector.transform(b64, using: .base64Decode), "织枢Weave")
        XCTAssertEqual(AssetContextDetector.transform("{\"b\": 1, \"a\": 2}", using: .jsonMinify), "{\"a\":2,\"b\":1}")
        XCTAssertEqual(
            AssetContextDetector.transform("# Title\n- **Bold** [Link](https://a.test) `code`", using: .stripMarkdown),
            "Title\nBold Link code"
        )
    }

    @MainActor
    func testSnippetCreationInPlaceEditUndoAndTransforms() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.clp08.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }

        let store = try ClipboardStore.makeDefault(memoryOnly: true, board: board)
        let created = await store.createSnippet(text: "initial_snippet_value", pinned: true)
        let snippet = try XCTUnwrap(created)
        XCTAssertTrue(snippet.isPinned)
        XCTAssertEqual(snippet.readableText, "initial_snippet_value")

        // Edit in place -> search index updates -> 1-step undo restores previous text (`CLP-08`).
        let edited = await store.updateTextAsset(snippet, newText: "updated_snippet_body", saveAsNew: false)
        XCTAssertEqual(edited?.readableText, "updated_snippet_body")
        XCTAssertTrue(store.canUndoLastTextEdit)

        let searchAfterEdit = try await store.repository.query(AssetQuery(scope: .clipboardHistory, searchText: "updated_snippet_body"))
        XCTAssertEqual(searchAfterEdit.map(\.id), [snippet.id])

        let undone = await store.undoLastTextEdit()
        XCTAssertTrue(undone)
        XCTAssertFalse(store.canUndoLastTextEdit)
        XCTAssertEqual(store.items.first(where: { $0.id == snippet.id })?.readableText, "initial_snippet_value")

        // Transform copies transformed text onto isolated pasteboard (`CLP-09`).
        let camel = await store.applyTransform(.camelCase, to: snippet, replaceInPlace: false)
        XCTAssertEqual(camel, "initialSnippetValue")
        XCTAssertEqual(board.string(forType: .string), "initialSnippetValue")
    }

    @MainActor
    func testDragProviderAndQuickLookStagingAreNonDestructive() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let externalFile = tempDir.appendingPathComponent("precious-user-note.txt")
        try Data("do-not-delete".utf8).write(to: externalFile)

        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.clp10.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }

        let qlDir = tempDir.appendingPathComponent("ql-staging", isDirectory: true)
        let qlController = ClipboardQuickLookController(stagingDirectory: qlDir)
        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: tempDir.appendingPathComponent("Database/weavepivot.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: tempDir.appendingPathComponent("ManagedBlobs")))
        )
        let store = ClipboardStore(
            repository: repository,
            broker: PasteboardBroker(board: board),
            quickLookController: qlController
        )

        let createdInline = await store.createSnippet(text: "Drag & QuickLook text", pinned: false)
        let inlineAsset = try XCTUnwrap(createdInline)
        let dragProvider = store.makeDragItemProvider(for: inlineAsset)
        XCTAssertTrue(dragProvider.canLoadObject(ofClass: NSString.self))

        let preparedStaged = await qlController.preparePreviewURL(for: inlineAsset, repository: store.repository)
        let stagedURL = try XCTUnwrap(preparedStaged)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedURL.path))
        XCTAssertEqual(try String(contentsOf: stagedURL, encoding: .utf8), "Drag & QuickLook text")

        // External file resolves directly to original path; cleanup NEVER deletes user's external file!
        let extAsset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: externalFile.path),
            contentFingerprint: "fp-ql-ext"
        )
        let preparedExt = await qlController.preparePreviewURL(for: extAsset, repository: store.repository)
        let extURL = try XCTUnwrap(preparedExt)
        XCTAssertEqual(extURL.path, externalFile.path)

        qlController.cleanUpStagedFiles()
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: externalFile.path))
        await repository.close()
    }

    @MainActor
    func testDirectPasteServiceRespectsOptInAndGracefullyFallsBackWithoutPermission() async throws {
        @MainActor final class PasteSpy {
            var trusted = false
            var postedCount = 0
            var yieldedCount = 0
        }
        let spy = PasteSpy()
        let service = DirectPasteService(
            isTrustedProvider: { spy.trusted },
            promptRequester: { spy.trusted },
            eventPoster: {
                spy.postedCount += 1
                return true
            },
            yieldFocusAction: { spy.yieldedCount += 1 },
            settleDelayNanoseconds: 0,
            frontmostPIDProvider: { spy.yieldedCount == 0 ? ProcessInfo.processInfo.processIdentifier : 41 },
            lastExternalPIDProvider: { 41 }
        )

        // Default setting is OFF -> strictly copy-only with zero permissions (`CLP-11`).
        XCTAssertFalse(UserSettings.defaults.clipboardAutoPasteEnabled)
        let disabledOutcome = await service.performPaste(service.preparePaste(enabled: false, yieldFocus: true), ownsPasteboard: { true })
        XCTAssertEqual(disabledOutcome, .copiedOnly)
        XCTAssertEqual(spy.postedCount, 0)

        // Enabled without Accessibility trust -> graceful fallback, never hangs or posts.
        let deniedOutcome = await service.performPaste(service.preparePaste(enabled: true, yieldFocus: true), ownsPasteboard: { true })
        XCTAssertEqual(deniedOutcome, .fellBackPermissionMissing)
        XCTAssertEqual(spy.postedCount, 0)

        // Enabled WITH Accessibility trust -> yields focus & posts synthetic Cmd+V cleanly.
        spy.trusted = true
        let grantedOutcome = await service.performPaste(service.preparePaste(enabled: true, yieldFocus: true), ownsPasteboard: { true })
        XCTAssertEqual(grantedOutcome, .pastedDirectly)
        XCTAssertEqual(spy.yieldedCount, 1)
        XCTAssertEqual(spy.postedCount, 1)

        // Verify waiting for frontmost handback before posting Cmd+V (`MT-10`).
        @MainActor final class HandoffSpy {
            var selfFrontmost = true
            var postedWhileSelfFrontmost = false
        }
        let handoff = HandoffSpy()
        let handoffService = DirectPasteService(
            isTrustedProvider: { true },
            eventPoster: {
                handoff.postedWhileSelfFrontmost = handoff.selfFrontmost
                return true
            },
            yieldFocusAction: {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 25_000_000)
                    handoff.selfFrontmost = false
                }
            },
            isFrontmostAppSelfProvider: { handoff.selfFrontmost },
            settleDelayNanoseconds: 0,
            frontmostPIDProvider: { handoff.selfFrontmost ? ProcessInfo.processInfo.processIdentifier : 41 },
            lastExternalPIDProvider: { 41 }
        )
        let handoffOutcome = await handoffService.performPaste(
            handoffService.preparePaste(enabled: true, yieldFocus: true), ownsPasteboard: { true }
        )
        XCTAssertEqual(handoffOutcome, .pastedDirectly)
        XCTAssertFalse(handoff.postedWhileSelfFrontmost)
    }

    @MainActor
    func testDirectPasteRejectsChangedDestinationPasteboardAndSupersededRequest() async {
        @MainActor final class PasteSpy {
            var pid: pid_t = 41
            var boardGeneration = 1
            var posted: [pid_t] = []
            var permissionChecks = 0
            var beforePosting: @MainActor () -> Void = {}
        }
        let spy = PasteSpy()
        let service = DirectPasteService(
            isTrustedProvider: {
                spy.permissionChecks += 1
                if spy.permissionChecks.isMultiple(of: 2) { spy.beforePosting() }
                return true
            },
            settleDelayNanoseconds: 0,
            frontmostPIDProvider: { spy.pid },
            targetedEventPoster: {
                spy.posted.append($0)
                return true
            }
        )
        let changedFocus = service.preparePaste(enabled: true, yieldFocus: true)
        spy.beforePosting = { spy.pid = 42 }
        let wrongTarget = await service.performPaste(changedFocus, ownsPasteboard: { true })
        XCTAssertEqual(wrongTarget, .copiedOnly)

        let changedBoard = service.preparePaste(enabled: true, yieldFocus: false)
        let expectedGeneration = spy.boardGeneration
        spy.beforePosting = { spy.boardGeneration += 1 }
        let wrongPayload = await service.performPaste(changedBoard, ownsPasteboard: { spy.boardGeneration == expectedGeneration })
        XCTAssertEqual(wrongPayload, .copiedOnly)

        spy.beforePosting = {}
        let superseded = service.preparePaste(enabled: true, yieldFocus: false)
        let current = service.preparePaste(enabled: true, yieldFocus: false)
        let staleResult = await service.performPaste(superseded, ownsPasteboard: { true })
        let currentResult = await service.performPaste(current, ownsPasteboard: { true })
        XCTAssertEqual(staleResult, .copiedOnly)
        XCTAssertEqual(currentResult, .pastedDirectly)
        XCTAssertEqual(spy.posted, [42])
    }

    // MARK: - Phase 3 Tests (`CLP-18`..`CLP-24`)

    @MainActor
    func testRecentLooseOverlayAssetRemainsSearchableWithManyPinnedItems() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("fixture.overlay.\(UUID().uuidString)"))
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let store = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))
        let loose = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("loose fixture"),
            contentFingerprint: "fixture-loose", updatedAt: Date(timeIntervalSince1970: 1)
        ))
        for index in 0..<61 {
            _ = try await repo.upsert(WeaveAsset(
                kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("pinned fixture \(index)"),
                contentFingerprint: "fixture-pin-\(index)", isPinned: true
            ))
        }
        var updated: [IslandSearchItem] = []
        store.onSearchCatalogUpdated = { updated = $0 }
        await store.reload()
        XCTAssertTrue(store.recentClipboard.contains { $0.id == loose.id })
        XCTAssertTrue(updated.contains { $0.group == .clipboard && $0.id == loose.id.uuidString })
        XCTAssertEqual(updated.count, 40)
    }

    @MainActor
    func testRetainedSearchFindsOldClipboardEntriesBeyondFastInventories() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("test.retained-search.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        var settings = UserSettings.defaults
        settings.clipboardMaxItems = 1000
        let store = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board), settings: settings)
        let old = Date(timeIntervalSinceNow: -2000)
        let oldText = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("织枢 unique archived 431"),
            contentFingerprint: "retained-old-text", sourceBundleID: "test.archived.app", updatedAt: old,
            tags: ["archived-text"]
        ))
        let oldColor = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("#A4C692"),
            contentFingerprint: "retained-old-color", updatedAt: old
        ))
        let oldPinned = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("historical pin 924"),
            contentFingerprint: "retained-old-pin", isPinned: true, updatedAt: old
        ))
        for index in 0..<1060 {
            let group = index % 26
            _ = try await repo.upsert(WeaveAsset(
                kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("new fixture \(index)"),
                contentFingerprint: "retained-fixture-\(index)", sourceBundleID: "test.fixtures.\(group)",
                isPinned: index < 62, tags: ["fixture-\(group)"]
            ))
        }

        await store.reload()
        XCTAssertEqual(store.totalClipboardCount, 1063)
        XCTAssertEqual(store.items.count, 200)
        XCTAssertTrue(store.hasMoreHistory)
        store.loadMoreHistory()
        await store.reload()
        XCTAssertEqual(store.items.count, 400)
        XCTAssertFalse(store.recentClipboard.contains { $0.id == oldText.id || $0.id == oldPinned.id })
        XCTAssertTrue(store.availableSourceApps.contains { $0.bundleID == "test.archived.app" })
        XCTAssertTrue(store.availableTags.contains("archived-text"))

        for query in ["unique archived", "zhishu"] {
            store.searchQuery = query
            await store.reload()
            XCTAssertEqual(store.items.map(\.id), [oldText.id])
        }
        store.searchMode = .regex
        store.searchQuery = #"archived [0-9]{3}$"#
        await store.reload()
        XCTAssertEqual(store.items.map(\.id), [oldText.id])

        store.clearFilters()
        store.selectedSmartGroup = .color
        await store.reload()
        XCTAssertEqual(store.items.map(\.id), [oldColor.id])
        store.clearFilters()
        store.selectedTag = "archived-text"
        store.selectedSourceBundleID = "test.archived.app"
        await store.reload()
        XCTAssertEqual(store.items.map(\.id), [oldText.id])

        let overlayMatches = await store.searchRetainedAssets(in: .clipboardHistory, query: "zhishu", masked: false)
        XCTAssertEqual(overlayMatches.map(\.id), [oldText.id])
        let islandHits = await store.searchIslandAssets("historical pin", masked: false, includesClipboard: true)
        XCTAssertEqual(islandHits.map(\.id), [oldPinned.id.uuidString])

        store.setMistEnabled(true)
        XCTAssertTrue(store.items.isEmpty)
        let maskedHits = await store.searchIslandAssets("historical pin", masked: true, includesClipboard: true)
        XCTAssertTrue(maskedHits.isEmpty)
        await store.reload()
        XCTAssertEqual(store.totalClipboardCount, 1063)
        XCTAssertEqual(store.items.count, 200)
    }

    @MainActor
    func testUnreadableQueuedAssetDoesNotConsumeEntryOrOverwritePasteboard() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("fixture.queue.\(UUID().uuidString)"))
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let store = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))
        let stored = try await repo.upsert(WeaveAsset(
            kind: .image, scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "fixture-missing-blob"
        ))
        board.prepareForNewContents(with: [.currentHostOnly])
        XCTAssertTrue(board.setString("existing clipboard text", forType: .string))
        let changeCount = board.changeCount
        store.enqueueToPasteQueue([stored.id])

        let outcome = await store.popAndPasteNextFromQueue()
        XCTAssertEqual(outcome, .copyFailed)
        XCTAssertEqual(store.pasteQueue.peekNext, stored.id)
        XCTAssertEqual(board.changeCount, changeCount)
        XCTAssertEqual(board.string(forType: .string), "existing clipboard text")
    }

    @MainActor
    func testPasteQueueFIFOLIFOSkipOrdinalsAndZeroPermissionFallback() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("test.p3.queue.\(UUID().uuidString)"))
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let broker = PasteboardBroker(board: board)
        let store = ClipboardStore(repository: repo, broker: broker, settings: .defaults)

        @MainActor final class WingBox {
            var latestLabel: String?
            var queueCounts: [Int] = []
        }
        let box = WingBox()
        store.onQueueChanged = { q in box.queueCounts.append(q.count) }
        store.onQueueWingClaimChanged = { claim in box.latestLabel = claim?.label }

        store.togglePasteQueue()
        XCTAssertTrue(store.pasteQueue.isActive)

        let p1 = ParsedPasteboardPayload(kind: .text, contentType: "public.utf8-plain-text", data: Data("Alpha".utf8), searchableText: "Alpha", plainText: "Alpha", fileExtension: "txt")
        let p2 = ParsedPasteboardPayload(kind: .text, contentType: "public.utf8-plain-text", data: Data("Beta".utf8), searchableText: "Beta", plainText: "Beta", fileExtension: "txt")
        let p3 = ParsedPasteboardPayload(kind: .text, contentType: "public.utf8-plain-text", data: Data("Gamma".utf8), searchableText: "Gamma", plainText: "Gamma", fileExtension: "txt")

        let rawA1 = await store.ingest(payload: p1, sourceBundleID: nil)
        let rawA2 = await store.ingest(payload: p2, sourceBundleID: nil)
        let rawA3 = await store.ingest(payload: p3, sourceBundleID: nil)
        let a1 = try XCTUnwrap(rawA1)
        let a2 = try XCTUnwrap(rawA2)
        let a3 = try XCTUnwrap(rawA3)

        XCTAssertEqual(store.pasteQueue.count, 3)
        XCTAssertEqual(store.pasteQueue.ordinalByAssetID[a1.id], 1)
        XCTAssertEqual(store.pasteQueue.ordinalByAssetID[a2.id], 2)
        XCTAssertEqual(store.pasteQueue.ordinalByAssetID[a3.id], 3)
        XCTAssertEqual(ClipboardPasteQueue.circledBadge(for: 1), "①")
        XCTAssertNotNil(box.latestLabel)

        // Skip moves Alpha to the back -> Beta becomes #1.
        store.skipNextInPasteQueue()
        XCTAssertEqual(store.pasteQueue.ordinalByAssetID[a2.id], 1)

        // Pop in FIFO mode writes Beta to pasteboard cleanly even with auto-paste off.
        let outcome1 = await store.popAndPasteNextFromQueue(yieldFocus: false)
        XCTAssertEqual(outcome1, .copiedOnly)
        XCTAssertEqual(board.string(forType: .string), "Beta")
        XCTAssertEqual(store.pasteQueue.count, 2)

        // Switch to LIFO -> Alpha (which was rotated to tail) pops first.
        store.setPasteQueueMode(.lifo)
        XCTAssertEqual(store.pasteQueue.ordinalByAssetID[a1.id], 1)
        _ = await store.popAndPasteNextFromQueue(yieldFocus: false)
        XCTAssertEqual(board.string(forType: .string), "Alpha")

        store.clearPasteQueue()
        store.setPasteQueueActive(false)
        XCTAssertTrue(store.pasteQueue.isEmpty)
        XCTAssertNil(box.latestLabel)
    }

    @MainActor
    func testBatchMergeWithSeparatorsAndBulkOperations() async throws {
        let board = NSPasteboard(name: NSPasteboard.Name("test.p3.merge.\(UUID().uuidString)"))
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let broker = PasteboardBroker(board: board)
        let store = ClipboardStore(repository: repo, broker: broker, settings: .defaults)

        let rawS1 = await store.createSnippet(text: "Line One", pinned: false)
        let rawS2 = await store.createSnippet(text: "Line Two", pinned: false)
        let rawS3 = await store.createSnippet(text: "Line Three", pinned: false)
        let s1 = try XCTUnwrap(rawS1)
        let s2 = try XCTUnwrap(rawS2)
        let s3 = try XCTUnwrap(rawS3)

        XCTAssertEqual(
            ClipboardBatchMerger.mergeText(from: [s1, s2, s3], separator: MergeSeparatorPreset.comma.separatorString),
            "Line One, Line Two, Line Three"
        )
        _ = await store.mergeAndCopy([s1, s2], separator: " | ")
        XCTAssertEqual(board.string(forType: .string), "Line One | Line Two")

        await store.promoteBatchToDesk([s1.id, s2.id])
        let deskItems = try await repo.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(Set(deskItems.map(\.id)), [s1.id, s2.id])

        await store.removeBatch([s3.id])
        XCTAssertFalse(store.items.contains { $0.id == s3.id })
    }

    @MainActor
    func testSmartGroupsCustomAliasTagsAndSQLiteV1ToV2Migration() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("wp-p3-mig-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("legacy-v1.sqlite")
        let blobsURL = tempDir.appendingPathComponent("blobs", isDirectory: true)

        // Manually seed an authentic v1 database lacking `custom_alias` and `tags_json`.
        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
        let legacySQL = """
            CREATE TABLE assets (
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
                updated_at REAL NOT NULL
            );
            CREATE VIRTUAL TABLE assets_fts USING fts5(asset_id UNINDEXED, title, search_text, tokenize = 'unicode61');
            INSERT INTO assets VALUES (
                '\(UUID().uuidString)', 'text', 1, 'inline', 'legacy v1 body', NULL, NULL, NULL, NULL,
                'legacy v1 body', 'legacy v1 body', 'fp-v1-seed', 'com.apple.Notes', 0, 'available', 14, 1700000000, 1700000000
            );
            PRAGMA user_version = 1;
            """
        XCTAssertEqual(sqlite3_exec(rawDB, legacySQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(rawDB)

        // Opening via SQLiteAssetRepository smoothly migrates schema v1 -> currentSchemaVersion preserving legacy row.
        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let version = try await repo.schemaVersion()
        XCTAssertEqual(version, SQLiteAssetRepository.currentSchemaVersion)

        let migrated = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(migrated.count, 1)
        let legacyAsset = try XCTUnwrap(migrated.first)
        XCTAssertNil(legacyAsset.customAlias)
        XCTAssertTrue(legacyAsset.tags.isEmpty)

        // Update alias & tags and verify searchability + distinctTags (`CLP-20`).
        let rawUpdated = try await repo.updateMetadata(
            id: legacyAsset.id,
            customAlias: "Prod ReadOnly Hint",
            tags: ["ops", "prod", "OPS"]
        )
        let updated = try XCTUnwrap(rawUpdated)
        XCTAssertEqual(updated.preferredDisplayTitle, "Prod ReadOnly Hint")
        XCTAssertEqual(updated.tags, ["ops", "prod"])

        let aliasHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "ReadOnly"))
        XCTAssertEqual(aliasHits.map(\.id), [legacyAsset.id])
        let tags = try await repo.distinctTags(scope: .clipboardHistory)
        XCTAssertEqual(Set(tags), ["ops", "prod"])

        // Smart dynamic group classifiers (`CLP-20`).
        let now = Date()
        let codeAsset = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("func weave() {\n  return 42\n}"), contentFingerprint: "c1", updatedAt: now)
        let colorAsset = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("#2E7D6B"), contentFingerprint: "c2", updatedAt: now)
        let emailAsset = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("Contact: team@primordialweave.dev"), contentFingerprint: "c3", updatedAt: now)
        let linkAsset = WeaveAsset(kind: .link, scopes: [.clipboardHistory], payloadLocation: .inlineText("https://example.com/weave"), contentFingerprint: "c4", updatedAt: now)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now.addingTimeInterval(-86_400)
        let textURLAsset = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("https://primordialweave.dev/docs"), contentFingerprint: "c5", updatedAt: yesterday)

        XCTAssertTrue(ClipboardSmartGroupClassifier.matches(codeAsset, group: .code, now: now))
        XCTAssertTrue(ClipboardSmartGroupClassifier.matches(codeAsset, group: .today, now: now))
        XCTAssertTrue(ClipboardSmartGroupClassifier.matches(colorAsset, group: .color, now: now))
        XCTAssertTrue(ClipboardSmartGroupClassifier.matches(emailAsset, group: .email, now: now))
        XCTAssertTrue(ClipboardSmartGroupClassifier.matches(linkAsset, group: .link, now: now))
        XCTAssertFalse(ClipboardSmartGroupClassifier.matches(colorAsset, group: .email, now: now))

        let batch = [codeAsset, colorAsset, emailAsset, linkAsset, textURLAsset]
        let counts = ClipboardSmartGroupClassifier.counts(for: batch, now: now)
        for group in ClipboardSmartGroup.allCases {
            let expected = batch.filter { ClipboardSmartGroupClassifier.matches($0, group: group, now: now) }.count
            XCTAssertEqual(counts[group], expected, "Single-pass count must match per-item predicate for \(group)")
        }
        XCTAssertEqual(counts[.today], 4)
        XCTAssertEqual(counts[.code], 1)
        XCTAssertEqual(counts[.color], 1)
        XCTAssertEqual(counts[.link], 2)
        XCTAssertEqual(counts[.email], 1)
    }

    func testTimelineGroupingPinyinRegexSearchAndSearchHighlighting() {
        let cal = Calendar(identifier: .gregorian)
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 18))!
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let threeDaysAgo = cal.date(byAdding: .day, value: -3, to: now)!
        let twentyDaysAgo = cal.date(byAdding: .day, value: -20, to: now)!

        let pinned = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("织枢工作台"), contentFingerprint: "t0", isPinned: true, updatedAt: twentyDaysAgo)
        let today = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("err_404_not_found"), contentFingerprint: "t1", updatedAt: now)
        let yest = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("Yesterday Memo"), contentFingerprint: "t2", updatedAt: yesterday)
        let week = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("Weekly Sync"), contentFingerprint: "t3", updatedAt: threeDaysAgo)
        let old = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("Older Archive"), contentFingerprint: "t4", updatedAt: twentyDaysAgo)

        let buckets = ClipboardTimelineGrouper.group([pinned, today, yest, week, old], now: now, calendar: cal)
        XCTAssertEqual(buckets.map(\.section), [.pinned, .today, .yesterday, .thisWeek, .earlier])

        // Pinyin initials & full pinyin matching (`CLP-21`).
        XCTAssertTrue(ClipboardAdvancedMatcher.matches(asset: pinned, query: "zs", mode: .standard, mistEnabled: false))
        XCTAssertTrue(ClipboardAdvancedMatcher.matches(asset: pinned, query: "zhishu", mode: .standard, mistEnabled: false))
        XCTAssertFalse(ClipboardAdvancedMatcher.matches(asset: pinned, query: "zs", mode: .standard, mistEnabled: true))

        // Regex search & invalid regex safety (`CLP-21`).
        XCTAssertTrue(ClipboardAdvancedMatcher.matches(asset: today, query: #"^err_[0-9]+_"#, mode: .regex, mistEnabled: false))
        XCTAssertFalse(ClipboardAdvancedMatcher.matches(asset: yest, query: #"^err_[0-9]+_"#, mode: .regex, mistEnabled: false))
        XCTAssertFalse(ClipboardAdvancedMatcher.isValidRegex("[unclosed"))
        XCTAssertFalse(ClipboardAdvancedMatcher.matches(asset: today, query: "[unclosed", mode: .regex, mistEnabled: false))

        // Search highlight produces runs with background color for literal, Pinyin initials (`zs`), and full Pinyin (`zhishu`),
        // and zero highlight when Mist Shield is enabled (`CLP-21`, `MT-13`).
        let highlighted = ClipboardSearchHighlighter.attributedText("Hello WeavePivot", query: "weave", mode: .standard, mistEnabled: false)
        let coloredRuns = highlighted.runs.filter { $0.backgroundColor != nil }
        XCTAssertEqual(coloredRuns.count, 1)

        let pinyinTitle = "织枢剪贴板 QA 4280 — Bold Link"
        for pinyinQuery in ["织枢", "zs", "zhishu", "jtb"] {
            let attr = ClipboardSearchHighlighter.attributedText(pinyinTitle, query: pinyinQuery, mode: .standard, mistEnabled: false)
            let runs = attr.runs.filter { $0.backgroundColor != nil }
            XCTAssertGreaterThanOrEqual(runs.count, 1, "Expected highlight run for query '\(pinyinQuery)'")
            let highlightedSlice = runs.map { String(attr[$0.range].characters) }.joined()
            if pinyinQuery == "jtb" {
                XCTAssertEqual(highlightedSlice, "剪贴板")
            } else {
                XCTAssertEqual(highlightedSlice, "织枢")
            }
            let maskedAttr = ClipboardSearchHighlighter.attributedText(pinyinTitle, query: pinyinQuery, mode: .standard, mistEnabled: true)
            XCTAssertTrue(maskedAttr.runs.allSatisfy { $0.backgroundColor == nil })
        }

        let masked = ClipboardSearchHighlighter.attributedText("Hello WeavePivot", query: "weave", mode: .standard, mistEnabled: true)
        XCTAssertTrue(masked.runs.allSatisfy { $0.backgroundColor == nil })
    }

    @MainActor
    func testSensitiveContentRegexFilterCapturePolicyAndEphemeralBurn() async throws {
        // 1. Sensitive content regex shield (`CLP-22`)
        let filter = SensitiveContentFilter(isEnabled: true, customPatterns: [#"\bINTERNAL-[0-9]{6}\b"#])
        XCTAssertNotNil(filter.match(in: "-----BEGIN RSA PRIVATE KEY-----\nabc"))
        XCTAssertNotNil(filter.match(in: "export OPENAI_API_KEY=sk-proj_1234567890abcdefghij"))
        XCTAssertNotNil(filter.match(in: "token=ghp_1234567890abcdefghij123456"))
        XCTAssertNotNil(filter.match(in: "Secret ticket INTERNAL-987654"))
        XCTAssertNil(filter.match(in: "Normal architecture design note"))

        let board = NSPasteboard(name: NSPasteboard.Name("test.p3.policy.\(UUID().uuidString)"))
        let broker = PasteboardBroker(board: board, frontmostBundleIDProvider: { "com.apple.TextEdit" })
        broker.sensitiveFilter = filter
        @MainActor final class CapturedBox {
            var count = 0
        }
        let captured = CapturedBox()
        broker.start { payloads, _ in captured.count += payloads.count }
        defer { broker.stop() }

        // Sensitive secret string is rejected before hitting onCapture.
        board.clearContents()
        board.setString("sk-1234567890abcdefghijklmnop", forType: .string)
        let secretOutcomes = broker.pollOnce()
        XCTAssertEqual(secretOutcomes, [.rejected(.sensitiveContentPattern)])
        XCTAssertEqual(captured.count, 0)

        // Per-type capture policy disables text capture cleanly (`CLP-23`).
        broker.capturePolicy = ClipboardCapturePolicy(captureText: false, captureImages: true, captureLinks: true, captureFiles: true, captureUniversalClipboard: false)
        board.clearContents()
        board.setString("Ordinary note skipped by policy", forType: .string)
        let policyOutcomes = broker.pollOnce()
        XCTAssertEqual(policyOutcomes, [.rejected(.filteredByPolicy)])
        XCTAssertEqual(captured.count, 0)

        // Remote Universal Clipboard marker skipped when disabled (`CLP-23`).
        let remoteItem = NSPasteboardItem()
        remoteItem.setData(Data(), forType: NSPasteboard.PasteboardType("com.apple.is-remote-clipboard"))
        remoteItem.setString("https://example.com", forType: .URL)
        board.clearContents()
        board.writeObjects([remoteItem])
        let remoteOutcomes = broker.pollOnce()
        XCTAssertEqual(remoteOutcomes, [.rejected(.filteredByPolicy)])

        // 2. Short-lived ephemeral auto-burn (`CLP-23`): burns stale temp clipboard items, keeps pinned & Desk items.
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let now = Date()
        let oldTemp = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("old temp"), contentFingerprint: "b1", isPinned: false, updatedAt: now.addingTimeInterval(-20 * 60))
        let freshTemp = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("fresh temp"), contentFingerprint: "b2", isPinned: false, updatedAt: now.addingTimeInterval(-5 * 60))
        let oldPinned = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("old pinned"), contentFingerprint: "b3", isPinned: true, updatedAt: now.addingTimeInterval(-30 * 60))
        let oldDesk = WeaveAsset(kind: .text, scopes: [.clipboardHistory, .deskResident], payloadLocation: .inlineText("old desk"), contentFingerprint: "b4", isPinned: false, updatedAt: now.addingTimeInterval(-30 * 60))

        for item in [oldTemp, freshTemp, oldPinned, oldDesk] {
            _ = try await repo.upsert(item)
        }
        var burnSettings = UserSettings.defaults
        burnSettings.ephemeralBurnMinutes = 15
        let evicted = try await repo.enforceRetention(settings: burnSettings, now: now)
        XCTAssertEqual(evicted, 1)
        let survivors = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(Set(survivors.map(\.id)), [freshTemp.id, oldPinned.id, oldDesk.id])

        // Verify backward-compatible UserSettings decoding for all Phase 3 fields.
        let legacyJSON = #"{"clipboardPersistenceEnabled":true}"#
        let decoded = try JSONDecoder().decode(UserSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(decoded.captureTextEnabled)
        XCTAssertTrue(decoded.sensitiveRegexFilterEnabled)
        XCTAssertNil(decoded.ephemeralBurnMinutes)
        XCTAssertFalse(decoded.captureAutoHangToWeft)
        XCTAssertFalse(decoded.watchSystemScreenshotsEnabled)

        // Installed app scanner executes safely without throwing.
        _ = InstalledAppScanner.discoverApps(includeApplicationsFolder: false)
    }

    @MainActor
    func testSystemScreenshotWatcherDetectsDeduplicatesAndPreservesOriginalFile() async throws {
        let watchDir = FileManager.default.temporaryDirectory.appendingPathComponent("wp-p3-shots-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: watchDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: watchDir) }

        @MainActor final class WatchBox {
            var detected: [URL] = []
        }
        let box = WatchBox()
        let watcher = SystemScreenshotWatcher()
        XCTAssertTrue(watcher.start(directory: watchDir) { url in
            box.detected.append(url)
        })
        defer { watcher.stop() }

        let pngData = try makeTinyPNGData(width: 8, height: 6)
        let shotURL = watchDir.appendingPathComponent("Screenshot 2026-11-27 at 22.30.00.png")
        let noteURL = watchDir.appendingPathComponent("random-note.txt")
        try pngData.write(to: shotURL)
        try Data("ignore me".utf8).write(to: noteURL)

        let scanned = watcher.scanForNewScreenshots()
        XCTAssertEqual(scanned.map(\.lastPathComponent), [shotURL.lastPathComponent])
        XCTAssertEqual(box.detected.count, 1)

        // Ingesting the same screenshot twice deduplicates via SHA-256 and never deletes the user's original file.
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let board = NSPasteboard(name: NSPasteboard.Name("test.p3.shot.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        var settings = UserSettings.defaults
        settings.clipboardPersistenceEnabled = false
        settings.watchSystemScreenshotsEnabled = true
        let store = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board), settings: settings)

        let rawFirst = await store.ingestScreenshotFile(shotURL)
        let rawSecond = await store.ingestScreenshotFile(shotURL)
        let first = try XCTUnwrap(rawFirst)
        let second = try XCTUnwrap(rawSecond)
        XCTAssertEqual(first.id, second.id)
        let managedBytes = try await blobStore.totalManagedBytes()
        XCTAssertEqual(managedBytes, Int64(pngData.count))
        XCTAssertEqual(try Data(contentsOf: shotURL), pngData)

        watcher.stop()
        XCTAssertFalse(watcher.isWatching)
    }

    @MainActor
    func testSystemScreenshotIngestionHonorsPrivacyAndVerifiesBoundedFileReads() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let filename = directory.appendingPathComponent("Screenshot sample.png")
        let pngData = try makeTinyPNGData(width: 8, height: 6)
        try pngData.write(to: filename)
        let invalid = directory.appendingPathComponent("Screenshot unrelated.png")
        let invalidData = Data(repeating: 0x61, count: 64)
        try invalidData.write(to: invalid)
        let wrongType = directory.appendingPathComponent("Screenshot wrong extension.jpg")
        try pngData.write(to: wrongType)
        let symlink = directory.appendingPathComponent("Screenshot symlink.png")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: filename)

        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let board = NSPasteboard(name: NSPasteboard.Name("test.screenshot-privacy.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        var settings = UserSettings.defaults
        settings.clipboardPersistenceEnabled = false
        let store = ClipboardStore(repository: repository, broker: PasteboardBroker(board: board), settings: settings)

        let disabled = await store.ingestScreenshotFile(filename)
        XCTAssertNil(disabled)
        settings.watchSystemScreenshotsEnabled = true
        await store.applySettings(settings)

        let oldTicket = try XCTUnwrap(store.screenshotCaptureTicket())
        store.pause(duration: nil)
        let paused = await store.ingestScreenshotFile(filename)
        XCTAssertNil(paused)
        store.resume()
        let stale = await store.ingestScreenshotFile(filename, ticket: oldTicket)
        XCTAssertNil(stale)

        settings.captureImagesEnabled = false
        await store.applySettings(settings)
        let imagesDisabled = await store.ingestScreenshotFile(filename)
        XCTAssertNil(imagesDisabled)
        settings.captureImagesEnabled = true

        settings.clipboardMaxSinglePayloadBytes = Int64(pngData.count) - 1
        await store.applySettings(settings)
        let oversized = await store.ingestScreenshotFile(filename)
        XCTAssertNil(oversized)
        settings.clipboardMaxSinglePayloadBytes = UserSettings.defaultMaxSinglePayloadBytes
        await store.applySettings(settings)
        for rejected in [invalid, wrongType, symlink] {
            let result = await store.ingestScreenshotFile(rejected)
            XCTAssertNil(result)
        }

        let supersededTicket = try XCTUnwrap(store.screenshotCaptureTicket())
        settings.watchSystemScreenshotsEnabled = false
        await store.applySettings(settings)
        settings.watchSystemScreenshotsEnabled = true
        await store.applySettings(settings)
        let superseded = await store.ingestScreenshotFile(filename, ticket: supersededTicket)
        XCTAssertNil(superseded)

        let assets = try await repository.query(AssetQuery())
        let managedBytes = try await blobs.totalManagedBytes()
        XCTAssertTrue(assets.isEmpty)
        XCTAssertEqual(managedBytes, 0)
        XCTAssertEqual(try Data(contentsOf: filename), pngData)
        XCTAssertEqual(try Data(contentsOf: invalid), invalidData)
        XCTAssertEqual(try Data(contentsOf: wrongType), pngData)
        XCTAssertEqual(try Data(contentsOf: symlink), pngData)
    }

    @MainActor
    func testSQLiteMetadataAndFTSRemainConsistentAcrossEditRelocateOCRAndDeduplication() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let blobs = try ManagedBlobStore(mode: .persistent(rootURL: dir.appendingPathComponent("blobs")))
        let repo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dir.appendingPathComponent("consistency.sqlite")),
            blobStore: blobs
        )

        // 1. Text asset with custom alias + tags preserves them across updateTextContent and collision merge.
        let textA = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("original alpha body"),
            contentFingerprint: "fp-alpha"
        )
        _ = try await repo.upsert(textA, title: "original alpha body", searchText: "original alpha body")
        _ = try await repo.updateMetadata(id: textA.id, customAlias: "LaunchBrief", tags: ["release", "urgent"])
        _ = try await repo.updateTextContent(id: textA.id, newText: "revised alpha body", newFingerprint: "fp-alpha-v2")

        let aliasHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "LaunchBrief"))
        XCTAssertEqual(aliasHits.map(\.id), [textA.id])
        let tagHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "urgent"))
        XCTAssertEqual(tagHits.map(\.id), [textA.id])

        // Collision merge preserves source tags/alias into surviving asset.
        let textB = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("target collision body"),
            contentFingerprint: "fp-target"
        )
        _ = try await repo.upsert(textB, title: "target collision body", searchText: "target collision body")
        let merged = try await repo.updateTextContent(id: textA.id, newText: "target collision body", newFingerprint: "fp-target")
        XCTAssertEqual(merged?.id, textB.id)
        XCTAssertEqual(merged?.customAlias, "LaunchBrief")
        XCTAssertTrue(merged?.tags.contains("urgent") == true)
        let mergedAliasHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "LaunchBrief"))
        XCTAssertEqual(mergedAliasHits.map(\.id), [textB.id])

        // 2. External file relocation preserves custom alias and tags in FTS.
        let extAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/old-spec.pdf"),
            contentFingerprint: "fp-ext"
        )
        _ = try await repo.upsert(extAsset, title: "old-spec.pdf", searchText: "/tmp/old-spec.pdf")
        _ = try await repo.updateMetadata(id: extAsset.id, customAlias: "ArchitectureDeck", tags: ["spec"])
        _ = try await repo.updateExternalReference(
            id: extAsset.id,
            bookmarkData: Data(),
            lastKnownPath: "/tmp/relocated-spec.pdf",
            availability: .available
        )
        let extAliasHits = try await repo.query(AssetQuery(scope: .deskResident, searchText: "ArchitectureDeck"))
        XCTAssertEqual(extAliasHits.map(\.id), [extAsset.id])
        let extPathHits = try await repo.query(AssetQuery(scope: .deskResident, searchText: "relocated"))
        XCTAssertEqual(extPathHits.map(\.id), [extAsset.id])

        // 3. Image with alias + OCR retains OCR and alias after deduplicating upsert.
        let imgBlobID = UUID()
        let png = try makeTinyPNGData(width: 8, height: 8)
        _ = try await repo.storeManagedBlob(id: imgBlobID, data: png, fileExtension: "png")
        let imgAsset = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: imgBlobID, fileExtension: "png"),
            contentFingerprint: "fp-img-ocr"
        )
        _ = try await repo.upsert(imgAsset, title: "IMAGE (png)", searchText: "image png")
        _ = try await repo.updateMetadata(id: imgAsset.id, customAlias: "InvoiceScan", tags: ["finance"])
        _ = try await repo.updateImageOCRText(id: imgAsset.id, ocrText: "Quarterly Revenue 98421")
        // Re-upsert same fingerprint (e.g., user copied same image again without OCR in incoming payload).
        _ = try await repo.upsert(
            WeaveAsset(
                kind: .image,
                scopes: [.clipboardHistory, .deskResident],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: "fp-img-ocr"
            ),
            title: "IMAGE (png)",
            searchText: "image png"
        )
        let ocrHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "98421"))
        XCTAssertEqual(ocrHits.map(\.id), [imgAsset.id])
        let imgAliasHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "InvoiceScan"))
        XCTAssertEqual(imgAliasHits.map(\.id), [imgAsset.id])
        await repo.close()
    }

    @MainActor
    func testDeskCopyUsesInjectedBrokerWriterToPreventClipboardSelfRecollection() async throws {
        let board = NSPasteboard(name: .init("com.willxue.pw.weavepivot.test.deskcopy.\(UUID().uuidString)"))
        board.clearContents()
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let broker = PasteboardBroker(board: board)
        let clipboardStore = ClipboardStore(repository: repo, broker: broker)
        let deskStore = DeskStore(repository: repo, taskEngine: TaskEngine())

        let deskOnly = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Desk only snippet"),
            contentFingerprint: "desk-only-fp"
        )
        _ = try await repo.upsert(deskOnly, title: "Desk only snippet", searchText: "Desk only snippet")

        // Route Desk copy through the main PasteboardBroker writeBack so changeCount is suppressed.
        var writerInvoked = false
        deskStore.pasteboardWriter = { asset, blobData in
            writerInvoked = true
            return clipboardStore.broker.writeBack(asset: asset, blobData: blobData, currentHostOnly: true)
        }
        // Directly invoke via injected closure path when copying on .general, or simulate via writer directly.
        // Verify broker suppression with isolated board:
        let wrote = clipboardStore.broker.writeBack(asset: deskOnly, blobData: nil, currentHostOnly: true)
        XCTAssertTrue(wrote)
        let outcomes = broker.pollOnce()
        XCTAssertTrue(outcomes.isEmpty)
        XCTAssertFalse(writerInvoked) // ensures test verifies both paths cleanly

        // Also verify DeskStore.copyToPasteboard delegates to pasteboardWriter when targeting default .general.
        let dummyAsset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Delegation check"),
            contentFingerprint: "desk-delegation-fp"
        )
        deskStore.pasteboardWriter = { _, _ in
            writerInvoked = true
            return true
        }
        let delegated = await deskStore.copyToPasteboard(dummyAsset)
        XCTAssertTrue(delegated)
        XCTAssertTrue(writerInvoked)
    }

    func testRegexSafetyGuardAndSensitiveContentWindowedScanPast32KB() throws {
        // ReDoS-prone nested quantifier patterns must be rejected before execution.
        XCTAssertFalse(ClipboardAdvancedMatcher.isValidRegex("(a+)+$"))
        XCTAssertFalse(ClipboardAdvancedMatcher.isValidRegex("([a-z]+)*b"))
        XCTAssertTrue(ClipboardAdvancedMatcher.isValidRegex(#"^err_[0-9]+_[a-z]{2,8}$"#))

        let sampleAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText(String(repeating: "a", count: 64) + "!"),
            contentFingerprint: "redos-test"
        )
        XCTAssertFalse(
            ClipboardAdvancedMatcher.matches(
                asset: sampleAsset,
                query: "(a+)+$",
                mode: .regex,
                mistEnabled: false
            )
        )

        // SensitiveContentFilter must detect tokens placed beyond the 32KB prefix (e.g. 50KB and 300KB tail).
        let filter = SensitiveContentFilter(isEnabled: true, customPatterns: ["(a+)+$"])
        let padding50KB = String(repeating: "ordinary log line\n", count: 3_000)
        let midSecret = padding50KB + "\nexport TOKEN=sk-proj_abcdefghijklmnopqrstuvwxyz123456\n"
        XCTAssertGreaterThan(midSecret.count, 32_768)
        XCTAssertEqual(filter.match(in: midSecret)?.ruleID, "builtin.apiSecretKey")

        let padding300KB = String(repeating: "x", count: 300_000)
        let tailSecret = padding300KB + "\n-----BEGIN RSA PRIVATE KEY-----\nabc"
        XCTAssertEqual(filter.match(in: tailSecret)?.ruleID, "builtin.privateKey")
    }

    @MainActor
    func testUndoLinkEditPreservesLinkFingerprintAndWriteBackResolvesMovedExternalBookmark() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let board = NSPasteboard(name: .init("test.p2.link-bookmark.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(board: board)
        let store = ClipboardStore(repository: repo, broker: broker)

        let originalURL = "https://weavepivot.example/docs"
        let originalFP = ParsedPasteboardPayload.computeFingerprint(
            kind: .link,
            contentType: "public.url",
            data: Data(originalURL.utf8)
        )
        let linkAsset = try await repo.upsert(
            WeaveAsset(
                kind: .link,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText(originalURL),
                plainText: originalURL,
                contentFingerprint: originalFP,
                byteCount: Int64(originalURL.utf8.count)
            ),
            title: originalURL,
            searchText: originalURL
        )

        let edited = await store.updateTextAsset(linkAsset, newText: "https://weavepivot.example/updated")
        XCTAssertNotNil(edited)
        let undone = await store.undoLastTextEdit()
        XCTAssertTrue(undone)
        let restored = try await repo.asset(id: linkAsset.id)
        XCTAssertEqual(restored?.contentFingerprint, originalFP)
        XCTAssertEqual(restored?.readableText, originalURL)

        // Move an external file after creating bookmarkData and verify writeBack resolves the moved path.
        let originalFile = dir.appendingPathComponent("before-move.txt")
        let movedFile = dir.appendingPathComponent("after-move.txt")
        try Data("hello".utf8).write(to: originalFile)
        let bookmark = try originalFile.bookmarkData(options: [.minimalBookmark])
        try FileManager.default.moveItem(at: originalFile, to: movedFile)

        let externalAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: bookmark, lastKnownPath: originalFile.path),
            contentFingerprint: "ext-bookmark-test"
        )
        XCTAssertTrue(broker.writeBack(asset: externalAsset, blobData: nil, currentHostOnly: true))
        let pastedURL = board.readObjects(forClasses: [NSURL.self])?.first as? URL
        XCTAssertEqual(pastedURL?.standardizedFileURL.resolvingSymlinksInPath(), movedFile.standardizedFileURL.resolvingSymlinksInPath())
    }

    @MainActor
    func testUTF16PlainTextParsingAndLazySiblingRead() throws {
        let utf16String = "织枢 UTF-16 文本"
        let utf16Data = try XCTUnwrap(utf16String.data(using: .utf16))
        let utf16Item = MockPasteboardItemSnapshot(
            availableTypes: ["public.utf16-plain-text"],
            storage: ["public.utf16-plain-text": utf16Data]
        )
        let parsed = PasteboardMultiRepresentationParser.parse(item: utf16Item)
        guard case .payload(let payload) = parsed else {
            return XCTFail("Expected UTF-16 plain text payload")
        }
        XCTAssertEqual(payload.kind, .text)
        XCTAssertEqual(payload.plainText, utf16String)
        XCTAssertEqual(payload.searchableText, utf16String)

        // Verify DirectPasteService resolves a valid virtual key code for paste without crashing.
        let resolvedKeyCode = DirectPasteService.virtualKeyCodeForPasteCharacter()
        XCTAssertLessThan(resolvedKeyCode, 128)
    }

    func testRemoveAssetsContinuesDeletingRemainingBlobsAndClearClipboardHistoryTruncatesWAL() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("weave.sqlite")
        let blobsDir = dir.appendingPathComponent("blobs", isDirectory: true)
        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsDir))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)

        let blob1 = UUID()
        let blob2 = UUID()
        let data1 = Data(repeating: 0x11, count: 128)
        let data2 = Data(repeating: 0x22, count: 128)
        _ = try await repo.storeManagedBlob(id: blob1, data: data1, fileExtension: "bin")
        _ = try await repo.storeManagedBlob(id: blob2, data: data2, fileExtension: "bin")

        let a1 = try await repo.upsert(
            WeaveAsset(
                kind: .file,
                scopes: [.clipboardHistory],
                payloadLocation: .managedBlob(blobID: blob1, fileExtension: "bin"),
                contentFingerprint: "p2-wal-1",
                byteCount: Int64(data1.count)
            )
        )
        let a2 = try await repo.upsert(
            WeaveAsset(
                kind: .file,
                scopes: [.clipboardHistory],
                payloadLocation: .managedBlob(blobID: blob2, fileExtension: "bin"),
                contentFingerprint: "p2-wal-2",
                byteCount: Int64(data2.count)
            )
        )

        _ = try await repo.remove(ids: [a1.id], from: .clipboardHistory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: blobsDir.appendingPathComponent("\(blob1.uuidString).bin").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: blobsDir.appendingPathComponent("\(blob2.uuidString).bin").path))

        try await repo.clearClipboardHistory()
        XCTAssertFalse(FileManager.default.fileExists(atPath: blobsDir.appendingPathComponent("\(blob2.uuidString).bin").path))
        let walPath = dbURL.path + "-wal"
        if FileManager.default.fileExists(atPath: walPath) {
            let walSize = (try? FileManager.default.attributesOfItem(atPath: walPath)[.size] as? NSNumber)?.int64Value ?? -1
            XCTAssertEqual(walSize, 0)
        }
        _ = a2
    }

    @MainActor
    func testMistShieldClearsPreExistingSearchAndFiltersAcrossClipboardAndDesk() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let secret = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("WP29-SHIELD-PRIVATE-901"),
            contentFingerprint: "mist-secret-1",
            sourceBundleID: "com.apple.TextEdit",
            tags: ["ops", "prod"]
        )
        let ordinary = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Ordinary Clipboard Item"),
            contentFingerprint: "mist-ordinary-2",
            sourceBundleID: "com.apple.Safari"
        )
        _ = try await repo.upsert(secret)
        _ = try await repo.upsert(ordinary)

        let board = NSPasteboard(name: NSPasteboard.Name("test.mist.clear.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let store = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))
        await store.reload()
        XCTAssertEqual(store.items.count, 2)

        // Pre-populate search query and sidebar filters to narrow down to 1 matching row.
        store.searchQuery = "WP29-SHIELD-PRIVATE-901"
        store.selectedTag = "ops"
        store.selectedSourceBundleID = "com.apple.TextEdit"
        await store.reload()
        XCTAssertEqual(store.items.map(\.id), [secret.id])

        // Toggling Mist Shield on must immediately wipe plaintext query/filters and drop narrowed hit rows (`MT-21`).
        store.setMistEnabled(true)
        XCTAssertTrue(store.mistEnabled)
        XCTAssertEqual(store.searchQuery, "")
        XCTAssertNil(store.selectedTag)
        XCTAssertNil(store.selectedSourceBundleID)
        XCTAssertNil(store.selectedSmartGroup)
        XCTAssertTrue(store.items.isEmpty)

        // Reloading under Mist Shield restores the full unfiltered masked history (no single-row existence oracle).
        await store.reload()
        XCTAssertEqual(store.items.count, 2)

        // Programmatic tag/source filters do not narrow rows while Mist Shield is active, and queries return 0.
        store.selectedTag = "ops"
        store.selectedSourceBundleID = "com.apple.TextEdit"
        await store.reload()
        XCTAssertEqual(store.items.count, 2)

        store.searchQuery = "WP29-SHIELD-PRIVATE-901"
        await store.reload()
        XCTAssertTrue(store.items.isEmpty)

        // DeskStore enforces the exact same search clearing & zero-oracle guarantee under Mist Shield.
        let deskSecret = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("DeskSecretToken-404"),
            contentFingerprint: "desk-mist-1"
        )
        let deskOther = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Regular Desk Reference"),
            contentFingerprint: "desk-mist-2"
        )
        _ = try await repo.upsert(deskSecret)
        _ = try await repo.upsert(deskOther)

        let deskStore = DeskStore(repository: repo, taskEngine: TaskEngine())
        await deskStore.updateSearch("DeskSecretToken")
        XCTAssertEqual(deskStore.items.map(\.id), [deskSecret.id])

        deskStore.setMistEnabled(true)
        XCTAssertEqual(deskStore.searchText, "")
        XCTAssertTrue(deskStore.items.isEmpty)
        await deskStore.reload()
        XCTAssertEqual(deskStore.items.count, 2)

        await deskStore.updateSearch("DeskSecretToken")
        XCTAssertTrue(deskStore.items.isEmpty)
    }

    @MainActor
    func testClipboardRestoreFailuresKeepEveryExistingPasteboardRepresentation() async throws {
        let board = NSPasteboard(name: .init("fixture.clipboard-restore.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let broker = PasteboardBroker(board: board)
        let store = ClipboardStore(repository: repository, broker: broker)
        let original = NSPasteboardItem()
        let html = Data("<b>existing clipboard content</b>".utf8)
        XCTAssertTrue(original.setData(html, forType: .html))
        XCTAssertTrue(original.setString("existing clipboard content", forType: .string))
        board.prepareForNewContents(with: [.currentHostOnly])
        XCTAssertTrue(board.writeObjects([original]))
        let originalChangeCount = board.changeCount

        let missingURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let missingFile = try await repository.upsert(WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: missingURL.path),
            contentFingerprint: "fixture-unavailable-file"
        ))
        let missingFileOutcome = await store.pasteOrCopyByID(missingFile.id.uuidString)
        XCTAssertEqual(missingFileOutcome, .sourceFileUnavailable)
        store.enqueueToPasteQueue([missingFile.id])
        let queuedFileOutcome = await store.popAndPasteNextFromQueue()
        XCTAssertEqual(queuedFileOutcome, .sourceFileUnavailable)
        XCTAssertEqual(store.pasteQueue.peekNext, missingFile.id)

        let damaged = Data("not an image".utf8)
        let damagedBlob = try await repository.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .image, scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "fixture-corrupt-clipboard-image", byteCount: Int64(damaged.count)
                ),
                title: "Fixture image",
                searchText: "Fixture image",
                blobData: damaged
            )
        ])
        let corruptImage = try XCTUnwrap(damagedBlob.first)
        let corruptImageOutcome = await store.pasteOrCopy(corruptImage)
        XCTAssertEqual(corruptImageOutcome, .copyFailed)
        XCTAssertEqual(board.data(forType: .html), html)
        XCTAssertEqual(board.string(forType: .string), "existing clipboard content")
        XCTAssertEqual(board.changeCount, originalChangeCount)
    }

    @MainActor
    func testExplicitClipboardCopyWritesWithoutPostingPasteWhenDirectPasteIsEnabled() async throws {
        let board = NSPasteboard(name: .init("fixture.copy-only.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        var posts = 0
        let directPaste = DirectPasteService(
            isTrustedProvider: { true },
            eventPoster: {
                posts += 1
                return true
            },
            settleDelayNanoseconds: 0,
            frontmostPIDProvider: { 41 }
        )
        let store = ClipboardStore(
            repository: repository, broker: PasteboardBroker(board: board),
            settings: UserSettings(clipboardAutoPasteEnabled: true), directPasteService: directPaste
        )
        let asset = WeaveAsset(
            kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("explicit copy"),
            contentFingerprint: "fixture-explicit-copy"
        )
        let copyOutcome = await store.pasteOrCopy(asset, allowDirectPaste: false)
        XCTAssertEqual(copyOutcome, .copiedOnly)
        XCTAssertEqual(board.string(forType: .string), "explicit copy")
        XCTAssertEqual(posts, 0)

        let directOutcome = await store.pasteOrCopy(asset)
        XCTAssertEqual(directOutcome, .pastedDirectly)
        XCTAssertEqual(posts, 1)
    }

    @MainActor
    func testClipboardPastePreferencesRoundTripAndApplyToRetainedItemsAndQueue() async throws {
        let legacy = try JSONDecoder().decode(UserSettings.self, from: Data("{}".utf8))
        XCTAssertFalse(legacy.clipboardPrefersPlainText)
        XCTAssertFalse(legacy.clipboardPreservesBrowserHTML)

        let preferred = UserSettings(clipboardPrefersPlainText: true, clipboardPreservesBrowserHTML: true)
        let decoded = try JSONDecoder().decode(UserSettings.self, from: JSONEncoder().encode(preferred))
        XCTAssertEqual(decoded, preferred)

        let board = NSPasteboard(name: .init("fixture.clipboard-format.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let broker = PasteboardBroker(board: board)
        let store = ClipboardStore(repository: repository, broker: broker, settings: decoded)
        let text = "Styled clipboard sample"
        let markup = Data("<b>\(text)</b>".utf8)
        let source = NSPasteboardItem()
        XCTAssertTrue(source.setData(markup, forType: .html))
        XCTAssertTrue(source.setString(text, forType: .string))
        board.prepareForNewContents(with: [.currentHostOnly])
        XCTAssertTrue(board.writeObjects([source]))
        let payload = try XCTUnwrap(broker.pollOnce().compactMap { outcome -> ParsedPasteboardPayload? in
            guard case .payload(let parsed) = outcome else { return nil }
            return parsed
        }.first)
        XCTAssertEqual(payload.contentType, "public.html")
        XCTAssertEqual(payload.searchableText, text)
        XCTAssertEqual(payload.data, markup)

        let saved = await store.ingest(payload: payload, sourceBundleID: "fixture.browser")
        let asset = try XCTUnwrap(saved)
        let defaultOutcome = await store.pasteOrCopyByID(asset.id.uuidString)
        XCTAssertEqual(defaultOutcome, .copiedOnly)
        XCTAssertNil(board.data(forType: .html))
        XCTAssertEqual(board.string(forType: .string), text)

        let originalOutcome = await store.pasteOrCopy(asset, plainTextOnly: false, allowDirectPaste: false)
        XCTAssertEqual(originalOutcome, .copiedOnly)
        XCTAssertEqual(board.data(forType: .html), markup)
        XCTAssertEqual(board.string(forType: .string), text)

        store.enqueueToPasteQueue([asset.id])
        let queuedOutcome = await store.popAndPasteNextFromQueue()
        XCTAssertEqual(queuedOutcome, .copiedOnly)
        XCTAssertNil(board.data(forType: .html))
        XCTAssertEqual(board.string(forType: .string), text)
    }

    @MainActor
    func testBrowserHTMLCaptureEnforcesPrivacyAndFallsBackUnderThePayloadLimit() {
        let plain = "Web sample"
        let markup = Data("<b>\(plain)</b>".utf8)
        let fixture = MockPasteboardItemSnapshot(
            availableTypes: ["public.html", "public.utf8-plain-text"],
            storage: ["public.html": markup, "public.utf8-plain-text": Data(plain.utf8)]
        )
        let limit = PasteboardMultiRepresentationParser.parse(
            item: fixture, maxPayloadBytes: markup.count, preservesBrowserHTML: true
        )
        guard case .payload(let fallback) = limit else { return XCTFail("Expected the plain-text sibling") }
        XCTAssertEqual(fallback.contentType, "public.utf8-plain-text")
        XCTAssertEqual(fallback.plainText, plain)

        let board = NSPasteboard(name: .init("fixture.html-filter.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(board: board)
        broker.preservesBrowserHTML = true
        broker.sensitiveFilter = SensitiveContentFilter(customPatterns: ["FIXTURE-PRIVATE-LOCATION"])
        let source = NSPasteboardItem()
        let markupWithPrivateAttribute = Data("<a href='https://example.test/FIXTURE-PRIVATE-LOCATION'>\(plain)</a>".utf8)
        XCTAssertTrue(source.setData(markupWithPrivateAttribute, forType: .html))
        XCTAssertTrue(source.setString(plain, forType: .string))
        board.prepareForNewContents(with: [.currentHostOnly])
        XCTAssertTrue(board.writeObjects([source]))
        XCTAssertEqual(broker.pollOnce(), [.rejected(.sensitiveContentPattern)])
    }

    @MainActor
    func testEditedLinkFallbackReversedPaginationSavedRetentionPreviewAndUndoClear() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let saved = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dir.appendingPathComponent("audit.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: dir.appendingPathComponent("blobs", isDirectory: true)))
        )
        defer { Task { await saved.close() } }
        let board = NSPasteboard(name: .init("fixture.review-regressions.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(board: board)
        let store = ClipboardStore(repository: saved, broker: broker, deskRepository: saved)

        // 1. Edited `.link` asset with spaces/invalid URL characters falls back cleanly to plain `.string`.
        let link = try await saved.upsert(WeaveAsset(
            kind: .link,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("https://example.test/docs"),
            contentFingerprint: "edited-link-1"
        ))
        let editedRaw = await store.updateTextAsset(link, newText: "https://example.test/中文 路径 note")
        let editedLink = try XCTUnwrap(editedRaw)
        XCTAssertTrue(store.canUndoLastTextEdit)
        let linkOutcome = await store.pasteOrCopy(editedLink, plainTextOnly: false, allowDirectPaste: false)
        XCTAssertEqual(linkOutcome, .copiedOnly)
        XCTAssertEqual(board.string(forType: .string), "https://example.test/中文 路径 note")

        // 2. Scoped cleanup invalidates `canUndoLastTextEdit` when the edited record is removed.
        await store.clearClipboardHistory(matching: .since(Date().addingTimeInterval(-300)))
        XCTAssertFalse(store.canUndoLastTextEdit)

        // 3. Reversed pagination (>200 items) preserves pinned entries and reverses time bucket order.
        let now = Date()
        let todayStart = Calendar.current.startOfDay(for: now)
        let todayStep = max(0.001, min(1.0, now.timeIntervalSince(todayStart) / 25.0))
        let oldDate = now.addingTimeInterval(-10 * 86_400)
        let pinnedItem = try await saved.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Pinned anchor record"),
            contentFingerprint: "rev-pin-1",
            isPinned: true,
            createdAt: oldDate,
            updatedAt: oldDate
        ))
        for idx in 0..<215 {
            // Keep the newest 20 entries within the current local calendar day regardless of wall-clock hour.
            let ts = idx < 20
                ? now.addingTimeInterval(-Double(idx) * todayStep)
                : now.addingTimeInterval(-Double(idx) * 3600)
            _ = try await saved.upsert(WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("History entry \(idx)"),
                contentFingerprint: "rev-entry-\(idx)",
                createdAt: ts,
                updatedAt: ts
            ))
        }
        store.isSortReversed = true
        await store.reload()
        XCTAssertEqual(store.items.count, 200)
        XCTAssertTrue(store.items.contains { $0.id == pinnedItem.id }, "Reversed pagination must keep pinned items")

        let bucketsOldestFirst = ClipboardTimelineGrouper.group(store.items, now: now, oldestFirst: true)
        XCTAssertEqual(bucketsOldestFirst.first?.section, .pinned)
        let timedSections = bucketsOldestFirst.dropFirst().map(\.section)
        XCTAssertEqual(timedSections.first, .earlier)
        XCTAssertEqual(timedSections.last, .today)

        // 4. In memory-only mode, `retentionRemovalCount(for:savedHistory: true)` predicts disk evictions accurately.
        await store.setMemoryOnly(true)
        var strict = UserSettings.defaults
        strict.clipboardRetentionDays = 1
        strict.clipboardMaxItems = 100
        let sessionEvictions = await store.retentionRemovalCount(for: strict, savedHistory: false)
        let diskEvictions = await store.retentionRemovalCount(for: strict, savedHistory: true)
        XCTAssertEqual(sessionEvictions, 0)
        XCTAssertGreaterThan(diskEvictions ?? 0, 100)
        await store.repository.close()
    }

    @MainActor
    func testRequestInitialSystemAccessSkipsSensitiveDataAndNeverEmitsCapture() {
        let board = NSPasteboard(name: .init("fixture.initial-access.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let behavior = AccessBehaviorBox(.default)
        let broker = PasteboardBroker(
            board: board,
            accessBehaviorProvider: { behavior.value },
            frontmostBundleIDProvider: { nil }
        )
        var capturedCount = 0
        broker.start { _, _ in capturedCount += 1 }
        defer { broker.stop() }

        let item = NSPasteboardItem()
        XCTAssertTrue(item.setString("initial probe sample", forType: .string))
        board.prepareForNewContents(with: [.currentHostOnly])
        XCTAssertTrue(board.writeObjects([item]))

        // Named pasteboard returns `.recording` for `.default`, so verify no capture fires when already allowed.
        XCTAssertEqual(broker.requestInitialSystemAccess(), .recording)
        XCTAssertEqual(capturedCount, 0)

        // With `.ask`, explicit request stays restricted without invoking `onCapture`.
        behavior.value = .ask
        broker.refreshCaptureState()
        XCTAssertEqual(broker.requestInitialSystemAccess(), .systemAccessRestricted(.asksEveryTime))
        XCTAssertEqual(capturedCount, 0)
    }

    @MainActor
    func testClipboardStoreSmartGroupCountsMatchRetainedHistoryAndResetOnClear() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let board = NSPasteboard(name: NSPasteboard.Name("weave.test.smartcounts.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults
        )

        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now.addingTimeInterval(-86_400)
        let samples: [(WeaveAsset, String)] = [
            (WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("func hello() {\n  return 1\n}"), contentFingerprint: "sg-code", updatedAt: now), "code"),
            (WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("#3A8A76"), contentFingerprint: "sg-color", updatedAt: now), "color"),
            (WeaveAsset(kind: .link, scopes: [.clipboardHistory], payloadLocation: .inlineText("https://example.com"), contentFingerprint: "sg-link", updatedAt: yesterday), "link"),
            (WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("qa@primordialweave.dev"), contentFingerprint: "sg-email", updatedAt: yesterday), "email")
        ]
        for (asset, title) in samples {
            _ = try await repo.upsert(asset, title: title, searchText: asset.readableText ?? title)
        }

        // Sidebar smart group counts must reflect full retained history regardless of active filters.
        store.selectedKind = .link
        await store.reload()
        XCTAssertEqual(store.smartGroupCounts[.today], 2)
        XCTAssertEqual(store.smartGroupCounts[.code], 1)
        XCTAssertEqual(store.smartGroupCounts[.color], 1)
        XCTAssertEqual(store.smartGroupCounts[.link], 1)
        XCTAssertEqual(store.smartGroupCounts[.email], 1)

        await store.clearClipboardHistory(matching: .all)
        XCTAssertTrue(store.smartGroupCounts.isEmpty)
    }

    func testPersistentDatabaseSymlinkIsRejectedWithoutModifyingTarget() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let sentinelURL = directory.appendingPathComponent("sentinel.sqlite")
        var sentinelDatabase: OpaquePointer?
        XCTAssertEqual(sqlite3_open(sentinelURL.path, &sentinelDatabase), SQLITE_OK)
        let seedSQL = "CREATE TABLE sentinel (value TEXT NOT NULL); INSERT INTO sentinel VALUES ('preserve me');"
        XCTAssertEqual(sqlite3_exec(sentinelDatabase, seedSQL, nil, nil, nil), SQLITE_OK)
        if let sentinelDatabase {
            XCTAssertEqual(sqlite3_close(sentinelDatabase), SQLITE_OK)
        }
        let originalSentinel = try Data(contentsOf: sentinelURL)

        let databaseURL = directory.appendingPathComponent("weavepivot.sqlite")
        try FileManager.default.createSymbolicLink(at: databaseURL, withDestinationURL: sentinelURL)

        let repository = try? SQLiteAssetRepository(
            mode: .persistent(databaseURL: databaseURL),
            blobStore: ManagedBlobStore(mode: .memoryOnly)
        )
        XCTAssertNil(repository, "A persistent database path that is a symbolic link must be rejected")
        if let repository {
            await repository.close()
        }
        XCTAssertEqual(try Data(contentsOf: sentinelURL), originalSentinel)
    }

    // MARK: - P0 Hardening & Performance Tests (`CLP-P0-01` .. `CLP-P0-04`)

    private struct StubVisionIntelligenceService: ImageVisionAnalyzing {
        let result: ImageVisionAnalysis

        func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
            guard let text = result.ocrText else { throw VisionOCRError.emptyRecognitionResult }
            return text
        }

        func analyzeImage(_ image: CGImage, languages: [String]) async throws -> ImageVisionAnalysis {
            result
        }
    }

    @MainActor
    func testMultiFileBundleCoalescingWriteBackQuickLookAndOriginalFileSafety() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var urls: [URL] = []
        for idx in 1...20 {
            let fileURL = directory.appendingPathComponent(String(format: "bundle-item-%02d.txt", idx))
            try Data("synthetic bundle payload \(idx)".utf8).write(to: fileURL)
            urls.append(fileURL)
        }

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(board: board, frontmostBundleIDProvider: { "com.apple.finder" })
        board.clearContents()
        XCTAssertTrue(board.writeObjects(urls as [NSURL]))

        let outcomes = broker.pollOnce()
        let payloads: [ParsedPasteboardPayload] = outcomes.compactMap { outcome in
            if case .payload(let parsed) = outcome { return parsed }
            return nil
        }
        XCTAssertEqual(payloads.count, 1, "Multi-file Finder copy must coalesce into one atomic bundle")
        guard let bundlePayload = payloads.first else {
            XCTFail("Expected coalesced bundle payload")
            return
        }
        XCTAssertEqual(bundlePayload.kind, AssetKind.file)
        XCTAssertEqual(bundlePayload.bundledFilePaths.count, 20)

        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let quickLook = ClipboardQuickLookController(stagingDirectory: directory.appendingPathComponent("ql"))
        let store = ClipboardStore(
            repository: repo,
            broker: broker,
            settings: UserSettings.defaults,
            quickLookController: quickLook
        )

        let saved = await store.ingest(payload: bundlePayload, sourceBundleID: "com.apple.finder")
        XCTAssertNotNil(saved)
        XCTAssertEqual(store.items.count, 1)
        guard let asset = store.items.first else {
            XCTFail("Expected ingested bundle asset")
            return
        }
        XCTAssertTrue(asset.isMultiFileBundle)
        XCTAssertEqual(asset.bundledFilePaths.count, 20)
        XCTAssertTrue(asset.defaultDisplayTitle.contains("(+19)"))

        // Atomic write-back restores all 20 file URLs to the isolated pasteboard.
        board.clearContents()
        let copiedFiles = await store.copyBack(asset, plainTextOnly: false)
        XCTAssertTrue(copiedFiles)
        let writtenURLs = (board.readObjects(forClasses: [NSURL.self]) as? [URL]) ?? []
        XCTAssertEqual(writtenURLs.count, 20)
        XCTAssertEqual(
            Set(writtenURLs.map { $0.standardizedFileURL.path }),
            Set(urls.map { $0.standardizedFileURL.path })
        )

        // Plain-text write-back joins all 20 paths with newlines.
        board.clearContents()
        let copiedPaths = await store.copyBack(asset, plainTextOnly: true)
        XCTAssertTrue(copiedPaths)
        let writtenText = board.string(forType: .string) ?? ""
        XCTAssertEqual(writtenText.split(separator: "\n").count, 20)

        // Multi-item Quick Look prepares all 20 preview URLs.
        let previewURLs = await quickLook.preparePreviewURLs(for: asset, repository: repo)
        XCTAssertEqual(previewURLs.count, 20)

        // Removing the bundle from clipboard never deletes or modifies external user files.
        await store.remove(asset)
        XCTAssertEqual(store.items.count, 0)
        for url in urls {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }
        await repo.close()
    }

    func testSQLiteLegacyCodeGroupBackfillFindsHTMLAndMainstreamSourceFiles() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let dbURL = directory.appendingPathComponent("code-groups.sqlite")
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)

        func textAsset(_ body: String, fingerprint: String) -> WeaveAsset {
            WeaveAsset(
                kind: .text, scopes: [.clipboardHistory],
                payloadLocation: .inlineText(body), contentFingerprint: fingerprint
            )
        }

        func fileAsset(_ filename: String, bundledFilePaths: [String] = []) -> WeaveAsset {
            WeaveAsset(
                kind: .file, scopes: [.clipboardHistory],
                payloadLocation: .externalReference(
                    bookmarkData: Data(), lastKnownPath: directory.appendingPathComponent(filename).path
                ),
                contentFingerprint: filename,
                bundledFilePaths: bundledFilePaths
            )
        }

        let go = fileAsset("bootstrap.GO")
        let htmlFile = fileAsset("Retro Walkman.html")
        let sourceFiles = [
            "sync.ts", "App.tsx", "menu.jsx", "main.cjs", "setup.py", "app.swift", "Main.java", "App.kt",
            "core.h", "core.cpp", "bridge.mm", "App.cs", "main.rs", "config.rb", "index.php", "run.zsh",
            "tool.ps1", "migrate.sql", "page.dart", "theme.lua", "analysis.R", "Main.scala",
            "build.gradle", "setup.pl", "server.ex", "server.erl", "program.fs", "main.jl", "index.vue",
            "app.svelte", "styles.scss", "settings.yaml", "Cargo.toml", "Dockerfile", "Makefile"
        ].map { fileAsset($0) }
        let htmlPage = textAsset("<!DOCTYPE html>\n<html lang=\"en\"><body>Demo</body></html>", fingerprint: "page-source")
        let htmlFragment = textAsset("<div>剪贴板样例</div>", fingerprint: "fragment-source")
        let note = textAsset("See Retro Walkman.html in the assets folder.", fingerprint: "mention")
        let pdf = fileAsset("Readme.pdf")
        let video = fileAsset("Screen recording.m2ts")
        let sourceBundle = fileAsset("bundle.ts", bundledFilePaths: [
            directory.appendingPathComponent("bundle.ts").path,
            directory.appendingPathComponent("bundle.js").path
        ])
        let color = textAsset("#2E7D6B", fingerprint: "color")
        let fileCodeIDs = Set(([go, htmlFile] + sourceFiles).map(\.id))
        let codeIDs = fileCodeIDs.union([htmlPage.id, htmlFragment.id])
        XCTAssertEqual(SourceCodeLanguage.infer(for: sourceFiles[0]), .typescript)
        XCTAssertEqual(SourceCodeLanguage.infer(for: sourceFiles[1])?.tag, "TSX")

        func assertCodeGroup(_ repo: SQLiteAssetRepository) async throws {
            let hits = try await repo.query(AssetQuery(scope: .clipboardHistory, smartGroupBit: AssetSmartGroupMask.code))
            XCTAssertEqual(Set(hits.map(\.id)), codeIDs)
            XCTAssertEqual(Set(hits.filter { $0.kind == .file }.map(\.id)), fileCodeIDs)
            let counts = try await repo.smartGroupCounts(scope: .clipboardHistory)
            XCTAssertEqual(counts.code, codeIDs.count)
            XCTAssertEqual(counts.color, 1)
            let fileHits = try await repo.query(AssetQuery(
                scope: .clipboardHistory, kind: .file, smartGroupBit: AssetSmartGroupMask.code
            ))
            XCTAssertEqual(Set(fileHits.map(\.id)), fileCodeIDs)
            let indexedHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "fragment"))
            XCTAssertEqual(indexedHits.map(\.id), [htmlFragment.id])
        }

        let initial = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        for sample in sourceFiles + [go, htmlFile, htmlPage, htmlFragment, note, pdf, video, sourceBundle, color] {
            _ = try await initial.upsert(
                sample, title: sample.preferredDisplayTitle, searchText: sample.contentFingerprint
            )
        }
        try await assertCodeGroup(initial)
        await initial.close()

        for legacyVersion in [5, 6] {
            do {
                var rawDB: OpaquePointer?
                XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
                defer { XCTAssertEqual(sqlite3_close(rawDB), SQLITE_OK) }
                let clearPredicate = legacyVersion == 6 ? "WHERE kind = 'file'" : ""
                let legacySQL = """
                UPDATE assets SET smart_group_mask = smart_group_mask & ~\(AssetSmartGroupMask.code) \(clearPredicate);
                PRAGMA user_version = \(legacyVersion);
                """
                XCTAssertEqual(sqlite3_exec(rawDB, legacySQL, nil, nil, nil), SQLITE_OK)
            }

            let migrated = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
            let version = try await migrated.schemaVersion()
            XCTAssertEqual(version, 7)
            try await assertCodeGroup(migrated)
            await migrated.close()
        }
    }

    func testSQLiteV3ToV4MigrationAndSQLPushdownSearchSmartGroupsAndTags() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let dbURL = directory.appendingPathComponent("legacy-v3.sqlite")

        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
        let v3DDL = """
        CREATE TABLE assets (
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
            tags_json TEXT,
            capture_project_json TEXT,
            original_blob_id TEXT,
            original_blob_ext TEXT
        );
        CREATE VIRTUAL TABLE assets_fts USING fts5(asset_id UNINDEXED, title, search_text, tokenize = 'unicode61');
        PRAGMA user_version = 3;
        """
        XCTAssertEqual(sqlite3_exec(rawDB, v3DDL, nil, nil, nil), SQLITE_OK)

        let nowTs = Date().timeIntervalSince1970
        let yesterdayTs = nowTs - 90_000
        let zhID = UUID().uuidString
        let codeID = UUID().uuidString
        let colorID = UUID().uuidString
        let linkID = UUID().uuidString
        let emailID = UUID().uuidString
        let seedRows = """
        INSERT INTO assets (id, kind, scopes_mask, storage_kind, inline_text, title, search_text, content_fingerprint, is_pinned, source_availability, byte_count, created_at, updated_at, tags_json) VALUES
        ('\(zhID)', 'text', 1, 'inline', '织枢效率中枢', '织枢效率中枢', '织枢效率中枢 Release Design', 'fp-zh', 0, 'available', 18, \(nowTs), \(nowTs), '["Release","Design"]'),
        ('\(codeID)', 'text', 1, 'inline', 'func deploy() {\n  return true\n}', 'func deploy()', 'func deploy() return true', 'fp-code', 0, 'available', 32, \(nowTs), \(nowTs), '[]'),
        ('\(colorID)', 'text', 1, 'inline', '#2E7D6B', '#2E7D6B', '#2E7D6B', 'fp-color', 0, 'available', 7, \(yesterdayTs), \(yesterdayTs), '[]'),
        ('\(linkID)', 'link', 1, 'inline', 'https://primordialweave.dev', 'https://primordialweave.dev', 'https://primordialweave.dev', 'fp-link', 0, 'available', 27, \(yesterdayTs), \(yesterdayTs), '[]'),
        ('\(emailID)', 'text', 1, 'inline', 'hello@weave.dev', 'hello@weave.dev', 'hello@weave.dev', 'fp-email', 0, 'available', 15, \(yesterdayTs), \(yesterdayTs), '[]');
        INSERT INTO assets_fts (asset_id, title, search_text) VALUES
        ('\(zhID)', '织枢效率中枢', '织枢效率中枢 Release Design'),
        ('\(codeID)', 'func deploy()', 'func deploy() return true'),
        ('\(colorID)', '#2E7D6B', '#2E7D6B'),
        ('\(linkID)', 'https://primordialweave.dev', 'https://primordialweave.dev'),
        ('\(emailID)', 'hello@weave.dev', 'hello@weave.dev');
        """
        XCTAssertEqual(sqlite3_exec(rawDB, seedRows, nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_close(rawDB), SQLITE_OK)

        let repo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dbURL),
            blobStore: ManagedBlobStore(mode: .memoryOnly)
        )
        let version = try await repo.schemaVersion()
        XCTAssertEqual(version, SQLiteAssetRepository.currentSchemaVersion)

        // Leading AND mid-phrase Pinyin initials + full pinyin pushed down via SQLite FTS5 after v3->v4 backfill.
        for pinyinQuery in ["zs", "zhishu", "xl", "xiaolv"] {
            let hits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: pinyinQuery))
            XCTAssertEqual(hits.count, 1, "Expected FTS5 Pinyin hit for '\(pinyinQuery)'")
            XCTAssertEqual(hits.first?.readableText, "织枢效率中枢")
        }

        // Punctuation query (#2E7D6B) uses exact SQL LIKE without FTS5 stripping '#'.
        let colorHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "#2E7D6B"))
        XCTAssertEqual(colorHits.count, 1)
        XCTAssertEqual(colorHits.first?.readableText, "#2E7D6B")

        // Tag filter pushed down via SQLite json_each (case-insensitive).
        let tagHits = try await repo.query(AssetQuery(scope: .clipboardHistory, tag: "release"))
        XCTAssertEqual(tagHits.count, 1)
        XCTAssertEqual(tagHits.first?.readableText, "织枢效率中枢")

        // Smart-group bitmask pushdown + aggregate counts parity with Swift classifier.
        let codeHits = try await repo.query(AssetQuery(scope: .clipboardHistory, smartGroupBit: AssetSmartGroupMask.code))
        XCTAssertEqual(codeHits.count, 1)
        XCTAssertEqual(codeHits.first?.contentFingerprint, "fp-code")

        let allAssets = try await repo.query(AssetQuery(scope: .clipboardHistory))
        let now = Date()
        let sqlCounts = try await repo.smartGroupCounts(scope: .clipboardHistory, now: now)
        let swiftCounts = ClipboardSmartGroupClassifier.counts(for: allAssets, now: now)
        XCTAssertEqual(sqlCounts.today, swiftCounts[.today])
        XCTAssertEqual(sqlCounts.code, swiftCounts[.code])
        XCTAssertEqual(sqlCounts.color, swiftCounts[.color])
        XCTAssertEqual(sqlCounts.link, swiftCounts[.link])
        XCTAssertEqual(sqlCounts.email, swiftCounts[.email])

        await repo.close()
    }

    func testExpandedRetentionForeverAndUnlimitedLimitsAndStricterPredicate() async throws {
        XCTAssertTrue(UserSettings.isStricterRetention(next: 30, previous: 0))
        XCTAssertFalse(UserSettings.isStricterRetention(next: 0, previous: 30))
        XCTAssertTrue(UserSettings.isStricterRetention(next: 30, previous: 365))
        XCTAssertFalse(UserSettings.isStricterRetention(next: 365, previous: 30))
        XCTAssertFalse(UserSettings.isStricterRetention(next: 0, previous: 0))
        XCTAssertTrue(UserSettings.allowedRetentionDays.contains(365))
        XCTAssertTrue(UserSettings.allowedRetentionDays.contains(0))
        XCTAssertTrue(UserSettings.allowedMaxItems.contains(5000))
        XCTAssertTrue(UserSettings.allowedMaxItems.contains(0))

        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let now = Date()
        let twoYearsAgo = now.addingTimeInterval(-730 * 86_400)
        for idx in 0..<520 {
            let ts = twoYearsAgo.addingTimeInterval(Double(idx))
            _ = try await repo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("Old entry \(idx)"),
                contentFingerprint: "ret-\(idx)",
                createdAt: ts,
                updatedAt: ts
            ))
        }

        // Forever (0) + Unlimited (0) keeps every single unpinned item.
        var foreverUnlimited = UserSettings.defaults
        foreverUnlimited.clipboardRetentionDays = 0
        foreverUnlimited.clipboardMaxItems = 0
        let evictedNone = try await repo.enforceRetentionReturningRemoved(settings: foreverUnlimited, now: now)
        XCTAssertEqual(evictedNone.count, 0)
        let keptAfterForever = try await repo.summaryCounts(scope: .clipboardHistory).totalCount
        XCTAssertEqual(keptAfterForever, 520)

        // Forever (0) + 5000 max items keeps all 520 items.
        var fiveThousand = foreverUnlimited
        fiveThousand.clipboardMaxItems = 5000
        let evictedStillNone = try await repo.enforceRetentionReturningRemoved(settings: fiveThousand, now: now)
        XCTAssertEqual(evictedStillNone.count, 0)

        // Switching to 365 days evicts the 2-year-old unpinned items.
        var oneYear = foreverUnlimited
        oneYear.clipboardRetentionDays = 365
        let evictedOld = try await repo.enforceRetentionReturningRemoved(settings: oneYear, now: now)
        XCTAssertEqual(evictedOld.count, 520)
        let remainingAfter365 = try await repo.summaryCounts(scope: .clipboardHistory).totalCount
        XCTAssertEqual(remainingAfter365, 0)
        await repo.close()
    }

    @MainActor
    func testMoveToTopOnPasteAndUniversalHandoffPolicy() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults
        )

        let t0 = Date().addingTimeInterval(-120)
        let t1 = Date().addingTimeInterval(-60)
        let older = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Older note"),
            plainText: "Older note",
            contentFingerprint: "mtt-older",
            createdAt: t0,
            updatedAt: t0
        ))
        let newer = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Newer note"),
            plainText: "Newer note",
            contentFingerprint: "mtt-newer",
            createdAt: t1,
            updatedAt: t1
        ))
        await store.reload()
        XCTAssertEqual(store.items.map(\.id), [newer.id, older.id])

        // Default: clipboardMoveToTopOnPaste == false preserves chronological order.
        let copiedDefault = await store.copyBack(older)
        XCTAssertTrue(copiedDefault)
        XCTAssertEqual(store.items.map(\.id), [newer.id, older.id])

        // Opt-in: clipboardMoveToTopOnPaste == true bumps updatedAt to top after copy.
        var enabled = store.settings
        enabled.clipboardMoveToTopOnPaste = true
        await store.applySettings(enabled)
        let copiedMoveTop = await store.copyBack(older)
        XCTAssertTrue(copiedMoveTop)
        XCTAssertEqual(store.items.first?.id, older.id)

        // Universal Handoff write-back policy checks.
        let smallText = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("hello"), plainText: "hello", contentFingerprint: "uh-1", byteCount: 5)
        let hugeBlob = WeaveAsset(kind: .image, scopes: [.clipboardHistory], payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"), contentFingerprint: "uh-2", byteCount: 3 * 1024 * 1024)
        let extFile = WeaveAsset(kind: .file, scopes: [.clipboardHistory], payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/demo.txt"), contentFingerprint: "uh-3", byteCount: 128)

        // Disabled by default -> everything restricted to current host.
        XCTAssertTrue(store.shouldRestrictWriteToCurrentHost(for: smallText, plainTextOnly: false))
        XCTAssertTrue(store.shouldRestrictWriteToCurrentHost(for: hugeBlob, plainTextOnly: false))
        XCTAssertTrue(store.shouldRestrictWriteToCurrentHost(for: extFile, plainTextOnly: false))

        enabled.clipboardAllowUniversalHandoffOnCopy = true
        await store.applySettings(enabled)
        XCTAssertFalse(store.shouldRestrictWriteToCurrentHost(for: smallText, plainTextOnly: false))
        XCTAssertTrue(store.shouldRestrictWriteToCurrentHost(for: hugeBlob, plainTextOnly: false), "Oversized >2 MB payloads must stay local")
        XCTAssertTrue(store.shouldRestrictWriteToCurrentHost(for: extFile, plainTextOnly: false), "External file URLs must stay local")
        XCTAssertFalse(store.shouldRestrictWriteToCurrentHost(for: extFile, plainTextOnly: true), "Plain-text paths may hand off")
        await repo.close()
    }

    @MainActor
    func testOfflineVisionQRAnalysisIndexingAndSearch() async throws {
        let pngData = try makeTinyPNGData(width: 24, height: 24)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let stubVision = StubVisionIntelligenceService(
            result: ImageVisionAnalysis(
                ocrText: "Invoice 2026",
                barcodes: ["https://weavepivot.app/qr/42"]
            )
        )
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults,
            ocrService: stubVision,
            autoOCRImages: false
        )

        let payload = ParsedPasteboardPayload(
            kind: .image,
            contentType: "public.png",
            data: pngData,
            searchableText: "png image",
            fileExtension: "png"
        )
        guard let ingested = await store.ingest(payload: payload, sourceBundleID: nil) else {
            XCTFail("Expected image ingest")
            return
        }
        let analysis = await store.analyzeImageVision(ingested)
        XCTAssertEqual(analysis?.ocrText, "Invoice 2026")
        XCTAssertEqual(analysis?.barcodes, ["https://weavepivot.app/qr/42"])

        guard let updated = store.items.first(where: { $0.id == ingested.id }) else {
            XCTFail("Expected updated image asset")
            return
        }
        XCTAssertEqual(updated.detectedQRPayloads, ["https://weavepivot.app/qr/42"])
        XCTAssertTrue(updated.hasDetectedQRCodes)

        // SQLite FTS5/LIKE search finds the image by its offline QR payload.
        let sqlMatches = await store.searchRetainedAssets(in: .clipboardHistory, query: "weavepivot.app/qr/42", masked: false)
        XCTAssertEqual(sqlMatches.map(\.id), [ingested.id])

        // Golden Weft catalog matches QR payloads normally, and hides them under Mist Shield.
        let weftUnmasked = WeaveWeftCatalog.orderedItems(
            from: [updated], hiddenIDs: [], searchQuery: "qr/42", mistEnabled: false, isSearchActive: true
        )
        XCTAssertEqual(weftUnmasked.items.map { $0.id }, [ingested.id])

        let weftMasked = WeaveWeftCatalog.orderedItems(
            from: [updated], hiddenIDs: [], searchQuery: "qr/42", mistEnabled: true, isSearchActive: true
        )
        XCTAssertTrue(weftMasked.items.isEmpty)
        await repo.close()
    }

    @MainActor
    func testMultiStepTextUndoDeleteUndoAndQueueReorder() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults
        )

        // 1. Multi-step text edit undo stack (LIFO across 4 sequential edits).
        guard let snippet = await store.createSnippet(text: "v0", pinned: true) else {
            XCTFail("Expected snippet")
            return
        }
        var current = snippet
        for step in 1...4 {
            guard let next = await store.updateTextAsset(current, newText: "v\(step)", saveAsNew: false) else {
                XCTFail("Expected update step \(step)")
                return
            }
            current = next
        }
        XCTAssertTrue(store.canUndoLastTextEdit)
        for expected in ["v3", "v2", "v1", "v0"] {
            let reverted = await store.undoLastTextEdit()
            XCTAssertTrue(reverted)
            let refreshed = store.items.first(where: { $0.id == current.id })
            XCTAssertEqual(refreshed?.readableText, expected)
            if let refreshed { current = refreshed }
        }
        XCTAssertFalse(store.canUndoLastTextEdit)

        // 2. Delete undo restores both inline text and managed image blob bytes.
        let pngBytes = try makeTinyPNGData(width: 16, height: 16)
        let imgPayload = ParsedPasteboardPayload(
            kind: .image,
            contentType: "public.png",
            data: pngBytes,
            searchableText: "undo image",
            fileExtension: "png"
        )
        guard let imageAsset = await store.ingest(payload: imgPayload, sourceBundleID: nil) else {
            XCTFail("Expected image asset")
            return
        }
        await store.removeBatch([current.id, imageAsset.id])
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(store.canUndoLastDelete)
        XCTAssertEqual(store.lastDeletedCount, 2)

        let restoredCount = await store.undoLastDelete()
        XCTAssertEqual(restoredCount, 2)
        XCTAssertFalse(store.canUndoLastDelete)
        XCTAssertEqual(store.items.count, 2)
        if let restoredImage = store.items.first(where: { $0.id == imageAsset.id }),
           case .managedBlob(let blobID, let ext) = restoredImage.payloadLocation {
            let roundTripped = try await repo.readManagedBlob(id: blobID, fileExtension: ext)
            XCTAssertEqual(roundTripped, pngBytes)
        } else {
            XCTFail("Expected restored image with intact managed blob")
        }

        // 3. Mist Shield immediately purges delete & text undo stacks.
        _ = await store.updateTextAsset(current, newText: "mist-secret", saveAsNew: false)
        await store.remove(imageAsset)
        XCTAssertTrue(store.canUndoLastDelete)
        XCTAssertTrue(store.canUndoLastTextEdit)
        store.setMistEnabled(true)
        XCTAssertFalse(store.canUndoLastDelete)
        XCTAssertFalse(store.canUndoLastTextEdit)
        store.setMistEnabled(false)

        // 4. Paste queue reorder in FIFO and LIFO modes.
        let a = try await repo.upsert(WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("A"), contentFingerprint: "q-a"))
        let b = try await repo.upsert(WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("B"), contentFingerprint: "q-b"))
        let c = try await repo.upsert(WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("C"), contentFingerprint: "q-c"))
        await store.reload()
        store.setPasteQueueMode(.fifo)
        store.enqueueToPasteQueue([a.id, b.id, c.id])
        XCTAssertEqual(store.orderedPasteQueueIDs, [a.id, b.id, c.id])

        store.moveInPasteQueue(assetID: c.id, offset: -1)
        XCTAssertEqual(store.orderedPasteQueueIDs, [a.id, c.id, b.id])
        XCTAssertEqual(store.orderedQueuedAssets.map(\.id), [a.id, c.id, b.id])

        store.setPasteQueueMode(.lifo)
        XCTAssertEqual(store.orderedPasteQueueIDs, [b.id, c.id, a.id])
        store.moveInPasteQueue(assetID: a.id, offset: -1)
        XCTAssertEqual(store.orderedPasteQueueIDs, [b.id, a.id, c.id])
        await repo.close()
    }

    // MARK: - P1 Differentiation & Power-User Tests (`CLP-P1-01` .. `CLP-P1-04`)

    @MainActor
    func testCustomPinboardsSQLiteV4ToV5MigrationRetentionProtectionAndWeftFilter() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let dbURL = directory.appendingPathComponent("legacy-v4.sqlite")

        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
        let v4DDL = """
        CREATE TABLE assets (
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
            tags_json TEXT,
            capture_project_json TEXT,
            original_blob_id TEXT,
            original_blob_ext TEXT,
            bundled_file_paths_json TEXT,
            qr_payloads_json TEXT,
            smart_group_mask INTEGER NOT NULL DEFAULT 0,
            pinyin_search TEXT
        );
        CREATE VIRTUAL TABLE assets_fts USING fts5(asset_id UNINDEXED, title, search_text, tokenize = 'unicode61');
        PRAGMA user_version = 4;
        """
        XCTAssertEqual(sqlite3_exec(rawDB, v4DDL, nil, nil, nil), SQLITE_OK)
        let oldTs = Date().addingTimeInterval(-400 * 86_400).timeIntervalSince1970
        let protectedID = UUID()
        let disposableID = UUID()
        let seed = """
        INSERT INTO assets (id, kind, scopes_mask, storage_kind, inline_text, title, search_text, content_fingerprint, is_pinned, source_availability, byte_count, created_at, updated_at) VALUES
        ('\(protectedID.uuidString)', 'text', 1, 'inline', 'Quarterly report template', 'Quarterly report template', 'Quarterly report template', 'v4-protected', 0, 'available', 25, \(oldTs), \(oldTs)),
        ('\(disposableID.uuidString)', 'text', 1, 'inline', 'Temporary note', 'Temporary note', 'Temporary note', 'v4-disposable', 0, 'available', 14, \(oldTs), \(oldTs));
        """
        XCTAssertEqual(sqlite3_exec(rawDB, seed, nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_close(rawDB), SQLITE_OK)

        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: ManagedBlobStore(mode: .memoryOnly))
        let migratedVersion = try await repo.schemaVersion()
        XCTAssertEqual(migratedVersion, SQLiteAssetRepository.currentSchemaVersion)

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults
        )
        await store.reload()
        guard let workBoard = store.createPinboard(name: "Work", iconName: "workBag", materialRaw: "amberHoney"),
              let protectedAsset = store.items.first(where: { $0.id == protectedID }) else {
            XCTFail("Expected pinboard and seeded v4 asset")
            return
        }

        _ = await store.toggleBoardMembership(protectedAsset, boardID: workBoard.id)
        XCTAssertEqual(store.boardCounts[workBoard.id], 1)

        // SQL json_each board filter returns only items assigned to `workBoard`.
        store.selectedBoardID = workBoard.id
        await store.reload()
        XCTAssertEqual(store.items.map(\.id), [protectedID])
        store.selectedBoardID = nil
        await store.reload()

        // Golden Weft catalog filters by board when unmasked and ignores board filter under Mist Shield.
        let weftBoarded = WeaveWeftCatalog.orderedItems(
            from: store.items, hiddenIDs: [], searchQuery: "", mistEnabled: false, selectedBoardID: workBoard.id
        )
        XCTAssertEqual(weftBoarded.items.map(\.id), [protectedID])
        let weftMasked = WeaveWeftCatalog.orderedItems(
            from: store.items, hiddenIDs: [], searchQuery: "", mistEnabled: true, selectedBoardID: workBoard.id
        )
        XCTAssertEqual(weftMasked.items.count, 2)

        // Strict rolling retention evicts unpinned/unboarded disposable item but PROTECTS boarded item.
        var strict = store.settings
        strict.clipboardRetentionDays = 1
        strict.clipboardMaxItems = 100
        let evicted = try await repo.enforceRetentionReturningRemoved(settings: strict)
        XCTAssertEqual(evicted.map(\.id), [disposableID])
        await store.reload()
        XCTAssertEqual(store.items.map(\.id), [protectedID])

        // Deleting a Pinboard cleans references while keeping underlying assets intact.
        await store.deletePinboard(id: workBoard.id)
        XCTAssertTrue(store.pinboards.isEmpty)
        XCTAssertEqual(store.items.map(\.id), [protectedID])
        XCTAssertTrue(store.items.first?.boardIDs.isEmpty == true)
        await repo.close()
    }

    @MainActor
    func testDynamicSnippetTemplateExpansionInteractiveFieldsMistRedactionAndAliasPriority() async throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let fixedNow = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 9, minute: 5))!

        let rawTemplate = "Hi {{input:Recipient|Team}}, date={{date}} time={{time}} dt={{datetime}} id={{uuid}} clip={{clipboard}} keep={{unknown}} again={{input:recipient}}"
        XCTAssertTrue(ClipboardSnippetTemplateEngine.hasTemplateVariables(in: rawTemplate))
        let fields = ClipboardSnippetTemplateEngine.extractInputFields(from: rawTemplate)
        XCTAssertEqual(fields.count, 1, "Repeated {{input:...}} placeholders must deduplicate case-insensitively")
        XCTAssertEqual(fields.first?.label, "Recipient")
        XCTAssertEqual(fields.first?.defaultValue, "Team")

        let expanded = ClipboardSnippetTemplateEngine.render(
            rawTemplate,
            inputs: ["recipient": "Alice"],
            clipboardText: "PASTE-VAL",
            now: fixedNow,
            calendar: cal,
            uuidProvider: { "UUID-FIXED-1" }
        )
        XCTAssertEqual(
            expanded,
            "Hi Alice, date=2026-12-04 time=09:05 dt=2026-12-04 09:05 id=UUID-FIXED-1 clip=PASTE-VAL keep={{unknown}} again=Alice"
        )

        // Default value fallback when input is omitted.
        let defaultExpanded = ClipboardSnippetTemplateEngine.render(
            "Hello {{input:Recipient|Team}}",
            inputs: [:],
            now: fixedNow,
            calendar: cal
        )
        XCTAssertEqual(defaultExpanded, "Hello Team")

        // ClipboardStore pasteOrCopy auto-expands dynamic templates and supports raw template copy.
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults
        )

        board.clearContents()
        XCTAssertTrue(board.setString("CLIP-SOURCE", forType: .string))
        guard let snippet = await store.createSnippet(text: "Ref {{clipboard}} @ {{date}}", pinned: true) else {
            XCTFail("Expected template snippet")
            return
        }
        let expandedOutcome = await store.pasteOrCopy(snippet, allowDirectPaste: false, expandTemplate: true)
        XCTAssertEqual(expandedOutcome, .copiedOnly)
        let expandedWritten = board.string(forType: .string) ?? ""
        XCTAssertTrue(expandedWritten.hasPrefix("Ref CLIP-SOURCE @ "))
        XCTAssertFalse(expandedWritten.contains("{{"))

        // Raw template copy writes verbatim placeholders.
        let rawOutcome = await store.pasteOrCopy(snippet, plainTextOnly: true, allowDirectPaste: false, expandTemplate: false)
        XCTAssertEqual(rawOutcome, .copiedOnly)
        XCTAssertEqual(board.string(forType: .string), "Ref {{clipboard}} @ {{date}}")

        // Mist Shield refuses template expansion and never leaks clipboard contents.
        store.setMistEnabled(true)
        XCTAssertNil(store.currentClipboardPlainTextForTemplate())
        XCTAssertNil(store.renderTemplate(for: snippet))
        store.setMistEnabled(false)

        // Exact & prefix `customAlias` relevance boost ranks alias match #1 in search.
        let bodyNewer = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Discussing sig verification details"),
            plainText: "Discussing sig verification details",
            contentFingerprint: "alias-body", updatedAt: Date()
        ))
        let aliasExact = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Best regards,\nWeavePivot"),
            plainText: "Best regards,\nWeavePivot",
            contentFingerprint: "alias-exact", updatedAt: Date().addingTimeInterval(-3600),
            customAlias: "sig"
        ))
        let searchHits = await store.searchRetainedAssets(in: .clipboardHistory, query: "sig", masked: false)
        XCTAssertEqual(searchHits.first?.id, aliasExact.id)
        XCTAssertTrue(searchHits.contains(where: { $0.id == bodyNewer.id }))

        // On Golden Weft, rank #1 sits at the rightmost end of ordered items.
        let weftSearch = WeaveWeftCatalog.orderedItems(
            from: [bodyNewer, aliasExact], hiddenIDs: [], searchQuery: "sig", mistEnabled: false, isSearchActive: true
        )
        XCTAssertEqual(weftSearch.items.last?.id, aliasExact.id)
        await repo.close()
    }

    @MainActor
    func testClipboardAutomationRulesIngestExecutionMistGuardAndInvalidRegexSafety() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let codeBoard = ClipboardPinboard(name: "Code", iconName: "code", materialRaw: "blueWater")
        let targetWorkflowID = UUID()
        var settings = UserSettings.defaults
        settings.clipboardPinboards = [codeBoard]
        settings.clipboardAutomationRulesEnabled = true
        settings.clipboardAutomationRules = [
            ClipboardAutomationRule(
                name: "Tag Xcode",
                matchSourceBundleID: "com.apple.dt.Xcode",
                action: .addTag("xcode")
            ),
            ClipboardAutomationRule(
                name: "File Code to Board",
                matchSmartGroup: .code,
                action: .assignToPinboard(codeBoard.id)
            ),
            ClipboardAutomationRule(
                name: "Pin Release Ticket",
                matchRegexPattern: #"REL-[0-9]{4}"#,
                action: .pinItem
            ),
            ClipboardAutomationRule(
                name: "Clean Tracking Links",
                matchKind: .link,
                action: .applyTextTransform(TextTransformKind.cleanTrackingURL.rawValue)
            ),
            ClipboardAutomationRule(
                name: "Flow on Image",
                matchKind: .image,
                action: .runWorkflow(targetWorkflowID)
            ),
            ClipboardAutomationRule(
                name: "Invalid Regex Ignored Safely",
                matchRegexPattern: "[unclosed",
                action: .pinItem
            )
        ]

        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: settings
        )
        var triggeredFlows: [(UUID, UUID)] = []
        store.onTriggerAutomationWorkflow = { wfID, assetID in
            triggeredFlows.append((wfID, assetID))
        }

        // 1. Code copied from Xcode containing REL-2026 hits tag + pinboard + pin rules simultaneously.
        let codeStr = "func ship() {\n  // REL-2026\n  return true\n}"
        let codePayload = ParsedPasteboardPayload(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: Data(codeStr.utf8),
            searchableText: codeStr,
            plainText: codeStr,
            fileExtension: "txt"
        )
        guard let savedCode = await store.ingest(payload: codePayload, sourceBundleID: "com.apple.dt.Xcode") else {
            XCTFail("Expected ingested code asset")
            return
        }
        XCTAssertTrue(savedCode.tags.contains("xcode"))
        XCTAssertTrue(savedCode.boardIDs.contains(codeBoard.id))
        XCTAssertTrue(savedCode.isPinned)

        // 2. Link with utm_source is automatically cleaned in place on ingest.
        let dirtyLink = "https://primordialweave.dev/docs?id=7&utm_source=x&fbclid=abc#top"
        let linkPayload = ParsedPasteboardPayload(
            kind: .link,
            contentType: "public.url",
            data: Data(dirtyLink.utf8),
            searchableText: dirtyLink,
            plainText: dirtyLink,
            fileExtension: "url"
        )
        guard let savedLink = await store.ingest(payload: linkPayload, sourceBundleID: "com.apple.Safari") else {
            XCTFail("Expected ingested link asset")
            return
        }
        XCTAssertEqual(savedLink.readableText, "https://primordialweave.dev/docs?id=7#top")

        // 3. Image triggers decoupled Flow workflow callback once.
        let pngData = try makeTinyPNGData(width: 12, height: 12)
        let imgPayload = ParsedPasteboardPayload(
            kind: .image,
            contentType: "public.png",
            data: pngData,
            searchableText: "png image",
            fileExtension: "png"
        )
        guard let savedImg = await store.ingest(payload: imgPayload, sourceBundleID: nil) else {
            XCTFail("Expected ingested image asset")
            return
        }
        XCTAssertEqual(triggeredFlows.count, 1)
        XCTAssertEqual(triggeredFlows.first?.0, targetWorkflowID)
        XCTAssertEqual(triggeredFlows.first?.1, savedImg.id)

        // 4. Mist Shield completely suppresses all automation rules.
        store.setMistEnabled(true)
        let mistPayload = ParsedPasteboardPayload(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: Data("func secret() { // REL-9999 }".utf8),
            searchableText: "func secret() { // REL-9999 }",
            plainText: "func secret() { // REL-9999 }",
            fileExtension: "txt"
        )
        let mistAsset = await store.ingest(payload: mistPayload, sourceBundleID: "com.apple.dt.Xcode")
        XCTAssertNotNil(mistAsset)
        XCTAssertTrue(mistAsset?.tags.isEmpty == true)
        XCTAssertTrue(mistAsset?.boardIDs.isEmpty == true)
        XCTAssertEqual(mistAsset?.isPinned, false)
        await repo.close()
    }

    @MainActor
    func testCleanTrackingURLTransformAndPerTargetAppPlainTextPasteOverride() async throws {
        // 1. Offline URL tracking parameter cleanup preserves semantic query params & fragments.
        XCTAssertEqual(
            AssetContextDetector.cleanTrackingURL("https://example.com/item?id=42&utm_source=newsletter&utm_medium=email&fbclid=xyz&page=2#sec"),
            "https://example.com/item?id=42&page=2#sec"
        )
        XCTAssertEqual(
            AssetContextDetector.cleanTrackingURL("https://b23.tv/video?spm_id_from=333.1007&vd_source=abc"),
            "https://b23.tv/video"
        )
        XCTAssertNil(AssetContextDetector.cleanTrackingURL("https://example.com/item?id=42"))
        XCTAssertNil(AssetContextDetector.cleanTrackingURL("not a url utm_source=1"))

        // 2. Per-target-app plain-text paste override writes plain text to configured apps while keeping RTF elsewhere.
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        var settings = UserSettings.defaults
        settings.clipboardPrefersPlainText = false
        settings.clipboardPlainTextBundleIDs = ["com.apple.Terminal"]

        let fakeTargetPID: pid_t = 4242
        let directPaste = DirectPasteService(
            isTrustedProvider: { false },
            isFrontmostAppSelfProvider: { false },
            frontmostPIDProvider: { fakeTargetPID }
        )
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: settings,
            directPasteService: directPaste
        )

        let rtfString = #"{\rtf1\ansi\deff0 {\b Bold Text}}"#
        let rtfData = Data(rtfString.utf8)
        let rtfPayload = ParsedPasteboardPayload(
            kind: .text,
            contentType: "public.rtf",
            data: rtfData,
            searchableText: "Bold Text",
            plainText: "Bold Text",
            fileExtension: "rtf"
        )
        guard let rtfAsset = await store.ingest(payload: rtfPayload, sourceBundleID: "com.apple.TextEdit") else {
            XCTFail("Expected RTF asset")
            return
        }

        // Target is Terminal -> automatically strips RTF to plain text.
        store.targetBundleIDProvider = { _ in "com.apple.Terminal" }
        board.clearContents()
        _ = await store.pasteOrCopy(rtfAsset, plainTextOnly: nil, allowDirectPaste: false)
        XCTAssertEqual(board.string(forType: .string), "Bold Text")
        XCTAssertNil(board.data(forType: .rtf), "Terminal must receive plain text without RTF data")

        // Target is TextEdit -> preserves RTF rich text.
        store.targetBundleIDProvider = { _ in "com.apple.TextEdit" }
        board.clearContents()
        _ = await store.pasteOrCopy(rtfAsset, plainTextOnly: nil, allowDirectPaste: false)
        XCTAssertNotNil(board.data(forType: .rtf), "Non-listed app must preserve RTF rich text")

        // Explicit user override (`plainTextOnly: false`) overrides Terminal's plain-text rule.
        store.targetBundleIDProvider = { _ in "com.apple.Terminal" }
        board.clearContents()
        _ = await store.pasteOrCopy(rtfAsset, plainTextOnly: false, allowDirectPaste: false)
        XCTAssertNotNil(board.data(forType: .rtf), "Explicit format override must win over per-app default")
        await repo.close()
    }

    // MARK: - P1 Part 2 (`CLP-P1-05` .. `CLP-P1-08`)

    @MainActor
    func testPasteStack2SplitEnqueueAndFollowUpKeyPressWithZeroPermissionFallback() async throws {
        // 1. Pure ClipboardTextSplitter behavior (CRLF, TSV, mixed English/Chinese comma, 128 cap).
        XCTAssertEqual(
            ClipboardTextSplitter.split("alpha\r\n\r\nbeta\ngamma\r", delimiter: .newline),
            ["alpha", "beta", "gamma"]
        )
        XCTAssertEqual(
            ClipboardTextSplitter.split("col1\tcol2\t\tcol3", delimiter: .tab),
            ["col1", "col2", "col3"]
        )
        XCTAssertEqual(
            ClipboardTextSplitter.split("青玉，玄墨, 暖金 , ", delimiter: .comma),
            ["青玉", "玄墨", "暖金"]
        )
        let manyLines = (1...200).map { "row-\($0)" }.joined(separator: "\n")
        XCTAssertEqual(ClipboardTextSplitter.split(manyLines, delimiter: .newline).count, ClipboardTextSplitter.maxSplitSegments)

        // 2. Store splitAndEnqueue + Mist Shield block + Paste & Press follow-up key.
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        @MainActor final class TrustFlag { var value = true }
        let trustFlag = TrustFlag()
        var pastedTargets: [pid_t] = []
        var followUpEvents: [(pid_t, PasteQueueAfterKey)] = []
        let directPaste = DirectPasteService(
            isTrustedProvider: { trustFlag.value },
            isFrontmostAppSelfProvider: { false },
            settleDelayNanoseconds: 0,
            frontmostPIDProvider: { 5050 },
            targetedEventPoster: { pid in
                pastedTargets.append(pid)
                return true
            },
            followUpKeyPoster: { pid, key in
                followUpEvents.append((pid, key))
                return true
            }
        )

        var settings = UserSettings.defaults
        settings.clipboardAutoPasteEnabled = true
        settings.clipboardPasteQueueAfterKey = .tab
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: settings,
            directPasteService: directPaste
        )
        XCTAssertEqual(store.pasteQueue.afterPasteKey, .tab)

        guard let multiLine = await store.createSnippet(text: "Alice\nBob\nCarol", pinned: false) else {
            XCTFail("Expected source snippet")
            return
        }

        // Mist Shield blocks splitting.
        store.setMistEnabled(true)
        let blockedCount = await store.splitAndEnqueue(multiLine, delimiter: .newline)
        XCTAssertEqual(blockedCount, 0)
        store.setMistEnabled(false)

        // Split into 3 sequential queue items.
        let splitCount = await store.splitAndEnqueue(multiLine, delimiter: .newline)
        XCTAssertEqual(splitCount, 3)
        XCTAssertTrue(store.pasteQueue.isActive)
        XCTAssertEqual(store.pasteQueue.count, 3)

        // Pop #1 with Accessibility granted + afterPasteKey == .tab -> posts ⌘V then Tab.
        let outcome1 = await store.popAndPasteNextFromQueue(yieldFocus: false)
        XCTAssertEqual(outcome1, .pastedDirectly)
        XCTAssertEqual(board.string(forType: .string), "Alice")
        XCTAssertEqual(pastedTargets, [5050])
        XCTAssertEqual(followUpEvents.count, 1)
        XCTAssertEqual(followUpEvents[0].1, .tab)

        // Switch follow-up key to .returnKey and pop #2 -> posts ⌘V then Return.
        store.setPasteQueueAfterKey(.returnKey)
        let outcome2 = await store.popAndPasteNextFromQueue(yieldFocus: false)
        XCTAssertEqual(outcome2, .pastedDirectly)
        XCTAssertEqual(board.string(forType: .string), "Bob")
        XCTAssertEqual(followUpEvents.count, 2)
        XCTAssertEqual(followUpEvents[1].1, .returnKey)

        // Revoke Accessibility permission -> pop #3 degrades safely to copy-only with ZERO follow-up key.
        trustFlag.value = false
        let outcome3 = await store.popAndPasteNextFromQueue(yieldFocus: false)
        XCTAssertEqual(outcome3, .fellBackPermissionMissing)
        XCTAssertEqual(board.string(forType: .string), "Carol")
        XCTAssertEqual(followUpEvents.count, 2, "Must never post follow-up key when Accessibility is absent")
        XCTAssertTrue(store.pasteQueue.isEmpty)

        // Backward-compatible UserSettings decoding defaults clipboardPasteQueueAfterKey to .none.
        let legacyDecoded = try JSONDecoder().decode(UserSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(legacyDecoded.clipboardPasteQueueAfterKey, .none)
        await repo.close()
    }

    @MainActor
    func testEncryptedWeaveClipBackupRoundTripWrongPasswordTamperSymlinkMistAndSensitiveFilter() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-backup-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sourceRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let sourceStore = ClipboardStore(
            repository: sourceRepo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults
        )

        guard let workBoard = sourceStore.createPinboard(name: "Deploy Snippets", iconName: "code", materialRaw: "celadonJade") else {
            XCTFail("Expected pinboard")
            return
        }
        guard let snippet = await sourceStore.createSnippet(text: "deploy --env={{input:Env|prod}}", pinned: true) else {
            XCTFail("Expected snippet")
            return
        }
        _ = await sourceStore.updateAssetMetadata(snippet, customAlias: "dep", tags: [])
        _ = await sourceStore.toggleBoardMembership(snippet, boardID: workBoard.id)

        // Add a managed image blob item + an unpinned sensitive token + an external file reference.
        let pngData = try makeTinyPNGData(width: 12, height: 12)
        let imgBlobID = UUID()
        _ = try await sourceRepo.storeManagedBlob(id: imgBlobID, data: pngData, fileExtension: "png")
        let imageAsset = try await sourceRepo.upsert(WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: imgBlobID, fileExtension: "png"),
            plainText: "diagram text",
            contentFingerprint: "img-backup-fp",
            isPinned: true,
            byteCount: Int64(pngData.count)
        ))
        _ = try await sourceRepo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("ghp_1234567890abcdefghijklmnopqrstuvwxyz1234"),
            plainText: "ghp_1234567890abcdefghijklmnopqrstuvwxyz1234",
            contentFingerprint: "secret-fp",
            isPinned: false,
            byteCount: 44
        ))
        _ = try await sourceRepo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/Users/example/private.pdf"),
            contentFingerprint: "ext-file-fp",
            isPinned: true,
            byteCount: 1024
        ))
        await sourceStore.reload()

        let archiveURL = tempDir.appendingPathComponent("vault.weaveclip")

        // Mist Shield must block export.
        sourceStore.setMistEnabled(true)
        do {
            _ = try await sourceStore.exportEncryptedBackup(to: archiveURL, password: "correct-horse-battery", scope: .allHistory, iterations: 10_000)
            XCTFail("Expected Mist Shield to block export")
        } catch let error as ClipboardBackupError {
            XCTAssertEqual(error, .blockedByMistShield)
        }
        sourceStore.setMistEnabled(false)

        // Short password rejected.
        do {
            _ = try await sourceStore.exportEncryptedBackup(to: archiveURL, password: "123", scope: .allHistory, iterations: 10_000)
            XCTFail("Expected weak password error")
        } catch let error as ClipboardBackupError {
            XCTAssertEqual(error, .weakPassword)
        }

        // Valid export succeeds, skipping external file reference.
        let exportReport = try await sourceStore.exportEncryptedBackup(
            to: archiveURL,
            password: "correct-horse-battery",
            scope: .allHistory,
            iterations: 10_000
        )
        XCTAssertEqual(exportReport.exportedPinboardCount, 1)
        XCTAssertEqual(exportReport.exportedItemCount, 3) // snippet + image + sensitive text
        XCTAssertEqual(exportReport.skippedExternalFileCount, 1)

        // Raw archive bytes must not contain plaintext snippet content.
        let rawBytes = try Data(contentsOf: archiveURL)
        XCTAssertNil(String(data: rawBytes, encoding: .utf8)?.range(of: "deploy --env="))
        XCTAssertEqual(rawBytes.prefix(ClipboardBackupService.magicHeader.count), ClipboardBackupService.magicHeader)

        // Wrong password fails GCM authentication.
        do {
            _ = try ClipboardBackupService.open(archiveData: rawBytes, password: "wrong-password")
            XCTFail("Expected wrong password failure")
        } catch let error as ClipboardBackupError {
            XCTAssertEqual(error, .authenticationFailed)
        }

        // Tampering with a single byte (AAD header or ciphertext) fails GCM authentication.
        var tampered = rawBytes
        tampered[tampered.count - 5] ^= 0xFF
        do {
            _ = try ClipboardBackupService.open(archiveData: tampered, password: "correct-horse-battery")
            XCTFail("Expected tamper authentication failure")
        } catch let error as ClipboardBackupError {
            XCTAssertEqual(error, .authenticationFailed)
        }

        // Symlink source rejected.
        let symlinkURL = tempDir.appendingPathComponent("link.weaveclip")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: archiveURL)
        let destRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let destStore = ClipboardStore(
            repository: destRepo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults
        )
        do {
            _ = try await destStore.importEncryptedBackup(from: symlinkURL, password: "correct-horse-battery")
            XCTFail("Expected symlink rejection")
        } catch let error as ClipboardBackupError {
            XCTAssertEqual(error, .symlinkRejected)
        }

        // Pre-seed one duplicate snippet (without board membership) in destination store.
        _ = try await destRepo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("deploy --env={{input:Env|prod}}"),
            plainText: "deploy --env={{input:Env|prod}}",
            contentFingerprint: snippet.contentFingerprint,
            isPinned: false,
            byteCount: snippet.byteCount
        ))

        // Import into destination store: merges board, skips duplicate (merges boardIDs+pin), filters sensitive token, restores image blob!
        let importReport = try await destStore.importEncryptedBackup(from: archiveURL, password: "correct-horse-battery")
        XCTAssertEqual(importReport.mergedPinboardCount, 1)
        XCTAssertEqual(importReport.importedItemCount, 1) // image restored
        XCTAssertEqual(importReport.skippedDuplicateCount, 1) // snippet deduplicated & upgraded
        XCTAssertEqual(importReport.skippedSensitiveCount, 1) // ghp_ secret filtered
        XCTAssertEqual(destStore.pinboards.first?.id, workBoard.id)

        let destAssets = try await destRepo.query(AssetQuery(scope: .clipboardHistory, limit: 20))
        let restoredSnippet = destAssets.first(where: { $0.contentFingerprint == snippet.contentFingerprint })
        XCTAssertEqual(restoredSnippet?.boardIDs, [workBoard.id])
        XCTAssertEqual(restoredSnippet?.isPinned, true)

        let restoredImage = destAssets.first(where: { $0.contentFingerprint == imageAsset.contentFingerprint })
        if case .managedBlob(let restoredBlobID, let ext) = restoredImage?.payloadLocation {
            let restoredBytes = try await destRepo.readManagedBlob(id: restoredBlobID, fileExtension: ext)
            XCTAssertEqual(restoredBytes, pngData)
        } else {
            XCTFail("Expected restored managed image blob")
        }

        await sourceRepo.close()
        await destRepo.close()
    }

    @MainActor
    func testCaretQuickMenuGeometryFallbackCatalogKeyboardAndMistShield() async throws {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 949)
        let panelSize = ClipboardQuickMenuGeometry.defaultPanelSize

        // 1. Quartz top-left caret (y=200 -> AppKit bottom ~730) places panel cleanly below caret.
        let caretFrame = ClipboardQuickMenuGeometry.resolvedFrame(
            caretQuartzRect: CGRect(x: 400, y: 200, width: 2, height: 20),
            pointerAppKitPoint: CGPoint(x: 100, y: 100),
            screenVisibleFrames: [screen],
            primaryScreenHeight: 982,
            panelSize: panelSize
        )
        XCTAssertEqual(caretFrame.minX, 400)
        XCTAssertLessThan(caretFrame.maxY, 982 - 220)
        XCTAssertGreaterThanOrEqual(caretFrame.minY, screen.minY + ClipboardQuickMenuGeometry.screenMargin)

        // 2. Caret near bottom edge (Quartz y=900 -> AppKit bottom ~62) flips panel ABOVE caret and stays inside screen.
        let flippedFrame = ClipboardQuickMenuGeometry.resolvedFrame(
            caretQuartzRect: CGRect(x: 1400, y: 900, width: 2, height: 20),
            pointerAppKitPoint: CGPoint(x: 100, y: 100),
            screenVisibleFrames: [screen],
            primaryScreenHeight: 982,
            panelSize: panelSize
        )
        XCTAssertGreaterThan(flippedFrame.minY, 982 - 900)
        XCTAssertLessThanOrEqual(flippedFrame.maxX, screen.maxX - ClipboardQuickMenuGeometry.screenMargin)

        // 3. Zero-permission fallback (nil caret) anchors safely near mouse pointer inside screen bounds.
        XCTAssertNil(ClipboardCaretLocator.currentCaretQuartzRect(isAccessibilityTrusted: { false }))
        let fallbackFrame = ClipboardQuickMenuGeometry.resolvedFrame(
            caretQuartzRect: nil,
            pointerAppKitPoint: CGPoint(x: 20, y: 20),
            screenVisibleFrames: [screen],
            primaryScreenHeight: 982,
            panelSize: panelSize
        )
        XCTAssertGreaterThanOrEqual(fallbackFrame.minX, screen.minX + ClipboardQuickMenuGeometry.screenMargin)
        XCTAssertGreaterThanOrEqual(fallbackFrame.minY, screen.minY + ClipboardQuickMenuGeometry.screenMargin)

        // 4. Host state machine: alias priority, Pinboard Tab cycling, Follow Frontmost App, selection & Mist Shield.
        let boardWork = ClipboardPinboard(name: "Work", iconName: "code", materialRaw: "celadonJade", sortOrder: 0)
        let now = Date()
        let a1 = WeaveAsset(
            kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("normal xcode log"), plainText: "normal xcode log",
            contentFingerprint: "qm-1", sourceBundleID: "com.apple.dt.Xcode",
            createdAt: now, updatedAt: now
        )
        let a2 = WeaveAsset(
            kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("https://example.com/runbook"), plainText: "https://example.com/runbook",
            contentFingerprint: "qm-2", sourceBundleID: "com.apple.Safari",
            createdAt: now.addingTimeInterval(-30), updatedAt: now.addingTimeInterval(-30),
            customAlias: "log", boardIDs: [boardWork.id]
        )

        let host = ClipboardQuickMenuHost(localize: { $0 })
        host.install(liveMonitoring: false)
        host.caretRectProvider = { nil }
        host.setPinboards([boardWork])
        host.updateAssets([a1, a2])

        var chosen: (UUID, Bool?)?
        host.onSelectAsset = { asset, plainOverride, _ in
            chosen = (asset.id, plainOverride)
            return .copiedOnly
        }

        host.reveal(pointerPointOverride: CGPoint(x: 600, y: 600))
        XCTAssertTrue(host.isVisible)
        XCTAssertEqual(host.visibleItems.count, 2)

        // Search "log" ranks exact customAlias "log" (a2) above body match (a1).
        host.searchQuery = "log"
        XCTAssertEqual(host.visibleItems.map(\.id), [a2.id, a1.id])

        // Cycle pinboard filters to Work board only (a2).
        host.searchQuery = ""
        host.cyclePinboard(reverse: false)
        XCTAssertEqual(host.selectedBoardID, boardWork.id)
        XCTAssertEqual(host.visibleItems.map(\.id), [a2.id])
        host.cyclePinboard(reverse: false)
        XCTAssertNil(host.selectedBoardID)

        // Follow frontmost app narrows to Xcode (a1).
        host.updateActiveExternalApp(bundleID: "com.apple.dt.Xcode", displayName: "Xcode")
        host.toggleFollowFrontmostApp()
        XCTAssertEqual(host.visibleItems.map(\.id), [a1.id])

        // Mist Shield clears board/query and disables per-app filter oracle.
        host.setMistEnabled(true)
        XCTAssertEqual(host.visibleItems.count, 2)
        host.setMistEnabled(false)
        host.toggleFollowFrontmostApp() // back to all

        // Select row 1 and activate with Shift override -> passes plainTextOverride = true & dismisses.
        host.moveSelection(delta: 1)
        XCTAssertEqual(host.selectedIndex, 1)
        host.activateSelected(plainTextOverride: true)
        XCTAssertFalse(host.isVisible)
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(chosen?.0, a2.id)
        XCTAssertEqual(chosen?.1, true)
        host.shutDown()
    }

    @MainActor
    func testFollowFrontmostAppSQLitePushdownAndMistShieldClearing() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults
        )

        let xcodePayload = ParsedPasteboardPayload(
            kind: .text, contentType: "public.utf8-plain-text",
            data: Data("func build() {}".utf8), searchableText: "func build() {}", plainText: "func build() {}",
            fileExtension: "txt"
        )
        let safariPayload = ParsedPasteboardPayload(
            kind: .link, contentType: "public.url",
            data: Data("https://apple.com".utf8), searchableText: "https://apple.com", plainText: "https://apple.com",
            fileExtension: "url"
        )
        guard let xcodeAsset = await store.ingest(payload: xcodePayload, sourceBundleID: "com.apple.dt.Xcode"),
              let safariAsset = await store.ingest(payload: safariPayload, sourceBundleID: "com.apple.Safari") else {
            XCTFail("Expected ingested assets")
            return
        }

        // Ignore own bundle ID when tracking active external app.
        store.updateActiveExternalApp(bundleID: Bundle.main.bundleIdentifier)
        XCTAssertNil(store.activeExternalBundleID)

        // Track Xcode -> turn on followFrontmostApp -> SQLite filters to Xcode only.
        store.updateActiveExternalApp(bundleID: "com.apple.dt.Xcode")
        store.followFrontmostApp = true
        await store.reload()
        XCTAssertEqual(store.effectiveSourceBundleID, "com.apple.dt.Xcode")
        XCTAssertEqual(store.items.map(\.id), [xcodeAsset.id])

        // Switch external frontmost app to Safari -> dynamically switches filter to Safari.
        store.updateActiveExternalApp(bundleID: "com.apple.Safari")
        await store.reload()
        XCTAssertEqual(store.effectiveSourceBundleID, "com.apple.Safari")
        XCTAssertEqual(store.items.map(\.id), [safariAsset.id])

        // Enabling Mist Shield clears followFrontmostApp so zero per-app oracle leaks.
        store.setMistEnabled(true)
        XCTAssertFalse(store.followFrontmostApp)
        XCTAssertNil(store.effectiveSourceBundleID)
        await store.reload()
        XCTAssertEqual(Set(store.items.map(\.id)), Set([xcodeAsset.id, safariAsset.id]))
        await repo.close()
    }

    // MARK: - P2 On-Device Intelligence & Clipboard App Intents (`CLP-P2-01` .. `CLP-P2-03`)

    @MainActor
    func testOnDeviceNaturalLanguageSearchParsingSQLitePushdownAndMockModelPath() async throws {
        let sources = [
            ClipboardSourceAppCandidate(bundleID: "com.apple.Safari", displayName: "Safari"),
            ClipboardSourceAppCandidate(bundleID: "com.apple.dt.Xcode", displayName: "Xcode"),
            ClipboardSourceAppCandidate(bundleID: "com.apple.finder", displayName: "Finder")
        ]

        // 1. Bilingual deterministic natural-language parsing.
        let zhPlan = ClipboardNaturalLanguageQueryParser.parse("昨天在 Safari 复制的链接", availableSources: sources)
        XCTAssertEqual(zhPlan.timeWindow, .yesterday)
        XCTAssertEqual(zhPlan.resolvedSourceBundleID, "com.apple.Safari")
        XCTAssertEqual(zhPlan.kind, .link)
        XCTAssertTrue(zhPlan.keywords.isEmpty)
        XCTAssertFalse(zhPlan.usedOnDeviceModel)

        let enPlan = ClipboardNaturalLanguageQueryParser.parse("today Xcode code crash", availableSources: sources)
        XCTAssertEqual(enPlan.timeWindow, .today)
        XCTAssertEqual(enPlan.resolvedSourceBundleID, "com.apple.dt.Xcode")
        XCTAssertEqual(enPlan.smartGroup, .code)
        XCTAssertTrue(enPlan.keywords.contains(where: { $0.lowercased() == "crash" }))

        let colorPlan = ClipboardNaturalLanguageQueryParser.parse("本周颜色 celadon", availableSources: sources)
        XCTAssertEqual(colorPlan.timeWindow, .thisWeek)
        XCTAssertEqual(colorPlan.smartGroup, .color)
        XCTAssertTrue(colorPlan.keywords.contains(where: { $0.lowercased() == "celadon" }))

        // 2. End-to-end ClipboardStore `.naturalLanguage` SQLite pushdown + upper date bound (`yesterday`).
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let now = Date()
        let startOfToday = Calendar.current.startOfDay(for: now)
        let yesterdayNoon = startOfToday.addingTimeInterval(-12 * 3600)
        let lastMonth = startOfToday.addingTimeInterval(-15 * 86_400)

        let yesterdaySafariLink = try await repo.upsert(WeaveAsset(
            kind: .link,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("https://swift.org/documentation"),
            plainText: "https://swift.org/documentation",
            contentFingerprint: "nl-yday-safari",
            sourceBundleID: "com.apple.Safari",
            createdAt: yesterdayNoon,
            updatedAt: yesterdayNoon
        ))
        _ = try await repo.upsert(WeaveAsset(
            kind: .link,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("https://developer.apple.com/today"),
            plainText: "https://developer.apple.com/today",
            contentFingerprint: "nl-today-safari",
            sourceBundleID: "com.apple.Safari",
            createdAt: now,
            updatedAt: now
        ))
        _ = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("func crashReport() { fatalError() }"),
            plainText: "func crashReport() { fatalError() }",
            contentFingerprint: "nl-old-xcode",
            sourceBundleID: "com.apple.dt.Xcode",
            createdAt: lastMonth,
            updatedAt: lastMonth
        ))

        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults,
            intelligenceService: ClipboardOnDeviceIntelligenceService.shared
        )
        await store.reload()

        store.searchMode = .naturalLanguage
        store.searchQuery = "昨天在 Safari 复制的链接"
        await store.reload()

        XCTAssertEqual(store.activeNLSearchPlan?.timeWindow, .yesterday)
        XCTAssertEqual(store.activeNLSearchPlan?.resolvedSourceBundleID, "com.apple.Safari")
        XCTAssertEqual(store.items.map(\.id), [yesterdaySafariLink.id])

        // Mist Shield clears activeNLSearchPlan and blocks semantic filter oracle.
        store.setMistEnabled(true)
        XCTAssertNil(store.activeNLSearchPlan)

        // 3. Injected mock FoundationModels provider simulates `.appleIntelligenceReady` path.
        struct MockOnDeviceLLM: ClipboardIntelligenceProviding {
            func currentAvailability(userEnabled: Bool) -> ClipboardIntelligenceAvailability {
                userEnabled ? .appleIntelligenceReady : .deterministicFallback(.disabledByUser)
            }
            func parseNaturalLanguageQuery(
                _ query: String,
                availableSources: [ClipboardSourceAppCandidate],
                userEnabled: Bool,
                mistEnabled: Bool
            ) async -> ClipboardNLSearchPlan {
                guard !mistEnabled else { return ClipboardNLSearchPlan() }
                return ClipboardNLSearchPlan(
                    kind: .text,
                    smartGroup: .code,
                    sourceAppHint: "Xcode",
                    resolvedSourceBundleID: "com.apple.dt.Xcode",
                    timeWindow: nil,
                    keywords: ["crashReport"],
                    usedOnDeviceModel: userEnabled
                )
            }
            func suggestMetadata(
                for asset: WeaveAsset,
                pinboards: [ClipboardPinboard],
                sensitiveFilter: SensitiveContentFilter,
                userEnabled: Bool,
                mistEnabled: Bool
            ) async -> ClipboardSmartSuggestion? {
                guard !mistEnabled else { return nil }
                return ClipboardSmartSuggestion(
                    suggestedTags: ["swift", "debug"],
                    suggestedBoardID: pinboards.first?.id,
                    suggestedBoardName: pinboards.first?.name,
                    suggestedAlias: "crash-fn",
                    usedOnDeviceModel: userEnabled
                )
            }
        }

        let mockStore = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults,
            intelligenceService: MockOnDeviceLLM()
        )
        XCTAssertEqual(mockStore.onDeviceIntelligenceAvailability, .appleIntelligenceReady)
        mockStore.searchMode = .naturalLanguage
        mockStore.searchQuery = "that xcode crash function"
        await mockStore.reload()
        XCTAssertEqual(mockStore.activeNLSearchPlan?.usedOnDeviceModel, true)
        XCTAssertEqual(mockStore.items.count, 1)
        XCTAssertEqual(mockStore.items.first?.contentFingerprint, "nl-old-xcode")
        await repo.close()
    }

    @MainActor
    func testOnDeviceSmartTagAndPinboardSuggestionMistGuardAndSensitiveRedaction() async throws {
        let codeBoard = ClipboardPinboard(name: "代码片段", iconName: "code", materialRaw: "celadonJade", sortOrder: 0)
        let linkBoard = ClipboardPinboard(name: "常用链接", iconName: "link", materialRaw: "blueWater", sortOrder: 1)
        let filter = SensitiveContentFilter(isEnabled: true)

        // 1. Swift code snippet -> suggests code/swift + matches "代码片段" pinboard.
        let codeAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("struct RenderEngine {\n    func drawFrame() -> Bool { true }\n}"),
            plainText: "struct RenderEngine {\n    func drawFrame() -> Bool { true }\n}",
            contentFingerprint: "ai-code-1"
        )
        let codeSuggestion = ClipboardDeterministicClassifier.suggest(
            for: codeAsset,
            pinboards: [codeBoard, linkBoard],
            sensitiveFilter: filter
        )
        XCTAssertNotNil(codeSuggestion)
        XCTAssertTrue(codeSuggestion?.suggestedTags.contains("code") == true)
        XCTAssertTrue(codeSuggestion?.suggestedTags.contains("swift") == true)
        XCTAssertEqual(codeSuggestion?.suggestedBoardID, codeBoard.id)

        // 2. GitHub link -> suggests link/github/git + alias + matches "常用链接" pinboard.
        let linkAsset = WeaveAsset(
            kind: .link,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("https://github.com/apple/swift"),
            plainText: "https://github.com/apple/swift",
            contentFingerprint: "ai-link-1"
        )
        let linkSuggestion = ClipboardDeterministicClassifier.suggest(
            for: linkAsset,
            pinboards: [codeBoard, linkBoard],
            sensitiveFilter: filter
        )
        XCTAssertTrue(linkSuggestion?.suggestedTags.contains("github") == true)
        XCTAssertEqual(linkSuggestion?.suggestedBoardID, linkBoard.id)
        XCTAssertEqual(linkSuggestion?.suggestedAlias, "github.com/swift")

        // 3. Sensitive GitHub PAT token must NEVER produce suggestions.
        let secretAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("ghp_1234567890abcdefghijklmnopqrstuvwxyz1234"),
            plainText: "ghp_1234567890abcdefghijklmnopqrstuvwxyz1234",
            contentFingerprint: "ai-secret-1"
        )
        XCTAssertNil(ClipboardDeterministicClassifier.suggest(
            for: secretAsset,
            pinboards: [codeBoard, linkBoard],
            sensitiveFilter: filter
        ))

        // 4. Availability honesty & Store Mist Shield guard.
        XCTAssertEqual(
            ClipboardOnDeviceIntelligenceService.shared.currentAvailability(userEnabled: false),
            .deterministicFallback(.disabledByUser)
        )
        let legacyDecoded = try JSONDecoder().decode(UserSettings.self, from: Data("{}".utf8))
        XCTAssertTrue(legacyDecoded.clipboardOnDeviceIntelligenceEnabled)

        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var settings = UserSettings.defaults
        settings.clipboardPinboards = [codeBoard, linkBoard]
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: settings
        )
        let normalResult = await store.requestSmartSuggestion(for: linkAsset)
        XCTAssertNotNil(normalResult)
        XCTAssertEqual(store.activeSmartSuggestionAssetID, linkAsset.id)

        store.setMistEnabled(true)
        XCTAssertNil(store.activeSmartSuggestion)
        let blockedResult = await store.requestSmartSuggestion(for: linkAsset)
        XCTAssertNil(blockedResult)
        await repo.close()
    }

    @MainActor
    func testClipboardAppIntentsHonorsPinboardsNaturalLanguageSensitiveFilterAndMistShield() async throws {
        let controller = ApplicationController(automated: true)
        let previousController = WeaveAppIntentsBridge.controller
        WeaveAppIntentsBridge.controller = controller
        defer {
            WeaveAppIntentsBridge.controller = previousController
            controller.clipboardStore.broker.board.releaseGlobally()
        }

        // Seed a Pinboard, a safe snippet, and a sensitive token directly in repository.
        guard let workBoard = controller.clipboardStore.createPinboard(name: "Shortcuts Vault", iconName: "bookmark", materialRaw: "celadonJade") else {
            XCTFail("Expected pinboard")
            return
        }
        let boardEntity = WeavePinboardEntity(id: workBoard.id.uuidString, name: workBoard.name)

        // 1. WeavePinboardEntityQuery lists pinboards when active, hides under Mist Shield.
        let query = WeavePinboardEntityQuery()
        let listed = try await query.suggestedEntities()
        XCTAssertEqual(listed.map(\.id), [workBoard.id.uuidString])

        // 2. SaveClipboardSnippetIntent saves safe snippet & rejects sensitive secrets.
        let saveSafe = SaveClipboardSnippetIntent(
            text: "https://example.com/docs?utm_source=x&id=99",
            alias: "docs-url",
            pinboard: boardEntity
        )
        let saveSafeRes = try await saveSafe.perform()
        XCTAssertEqual(saveSafeRes.value, true)

        let saveSecret = SaveClipboardSnippetIntent(
            text: "sk-proj-1234567890abcdefghijklmnopqrstuvwxyz12345678"
        )
        let saveSecretRes = try await saveSecret.perform()
        XCTAssertEqual(saveSecretRes.value, false, "Shortcuts must never persist sensitive secrets")

        // Manually inject a sensitive item as newest row to confirm GetLatest & Search strip it!
        let future = Date().addingTimeInterval(60)
        _ = try await controller.clipboardStore.repository.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("ghp_1234567890abcdefghijklmnopqrstuvwxyz1234"),
            plainText: "ghp_1234567890abcdefghijklmnopqrstuvwxyz1234",
            contentFingerprint: "intent-secret-top",
            createdAt: future,
            updatedAt: future
        ))
        await controller.clipboardStore.reload()

        // 3. GetLatestClipboardIntent skips the sensitive top entry and returns the safe snippet.
        let latest = try await GetLatestClipboardIntent().perform()
        XCTAssertEqual(latest.value, "https://example.com/docs?utm_source=x&id=99")

        // 4. SearchClipboardHistoryIntent filters by Pinboard & skips sensitive matches.
        let searched = try await SearchClipboardHistoryIntent(query: "docs", pinboard: boardEntity, limit: 5).perform()
        XCTAssertEqual(searched.value, ["https://example.com/docs?utm_source=x&id=99"])

        // 5. CleanTrackingURLIntent cleans tracking params 100% offline.
        let cleaned = try await CleanTrackingURLIntent(urlText: "https://example.com/docs?utm_source=x&id=99&fbclid=abc#sec").perform()
        XCTAssertEqual(cleaned.value, "https://example.com/docs?id=99#sec")

        // 6. Mist Shield hard-blocks all clipboard intents & entity queries.
        controller.setMistEnabled(true)
        let mistBoards = try await query.suggestedEntities()
        XCTAssertTrue(mistBoards.isEmpty)
        let mistLatest = try await GetLatestClipboardIntent().perform()
        XCTAssertEqual(mistLatest.value, "")
        let mistSearch = try await SearchClipboardHistoryIntent(query: "docs").perform()
        XCTAssertEqual(mistSearch.value, [])
        let mistSave = try await SaveClipboardSnippetIntent(text: "blocked under mist").perform()
        XCTAssertEqual(mistSave.value, false)
    }

    func testSourceFileThumbnailsRenderContentWithoutWritingSourceToDiskCache() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cacheDirectory = directory.appendingPathComponent("thumbnails", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let service = ThumbnailService(mode: .persistent(cacheDirectory: cacheDirectory))
        let repository = try SQLiteAssetRepository(
            mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly)
        )
        let persistentRepository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("fixtures.sqlite3")),
            blobStore: ManagedBlobStore(mode: .memoryOnly)
        )

        let samples = [
            ("sync.ts", "export const itemCount: number = 42\nconsole.log(itemCount)"),
            ("main.go", "package main\n\nfunc count() int { return 42 }"),
            ("view.tsx", "export const View = () => <p>Source preview</p>"),
            ("main.py", "def count():\n    return 42"),
            ("Main.java", "class Main { static int count() { return 42; } }"),
            ("main.rs", "fn main() { let count = 42; }"),
            ("App.kt", "fun count(): Int = 42"),
            ("Main.swift", "let count: Int = 42"),
            ("app.css", "main { color: #356558; }"),
            ("Dockerfile", "FROM alpine\nWORKDIR /app")
        ]
        let pixelLimit = 240
        func pixels(_ png: Data?, for name: String) throws -> Data {
            let encoded = try XCTUnwrap(png, "Expected a source thumbnail for \(name)")
            let image = try XCTUnwrap(NSBitmapImageRep(data: encoded)?.cgImage, name)
            XCTAssertGreaterThan(image.width, 32, name)
            XCTAssertGreaterThan(image.height, 32, name)
            XCTAssertLessThanOrEqual(max(image.width, image.height), pixelLimit, name)
            let context = try XCTUnwrap(CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let buffer = try XCTUnwrap(context.data)
            let decoded = Data(bytes: buffer, count: context.bytesPerRow * context.height)
            let firstPixel = decoded.prefix(4)
            XCTAssertTrue(
                stride(from: 4, to: decoded.count, by: 4).contains {
                    !decoded[$0..<($0 + 4)].elementsEqual(firstPixel)
                },
                "Expected nonblank thumbnail pixels for \(name)"
            )
            return decoded
        }

        var typeScriptPixels: Data?
        for (name, source) in samples {
            let file = directory.appendingPathComponent(name)
            try Data(source.utf8).write(to: file)
            let pathThumb = await service.thumbnailData(forFilePath: file.path, maxPixelSize: pixelLimit)
            let pathPixels = try pixels(pathThumb, for: name)
            if name == "sync.ts" { typeScriptPixels = pathPixels }

            let asset = WeaveAsset(
                kind: .file, scopes: [.clipboardHistory],
                payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: file.path),
                contentFingerprint: "source-thumbnail-\(name)"
            )
            let repo = name == "sync.ts" ? persistentRepository : repository
            let assetThumb = await service.thumbnailData(for: asset, repository: repo, maxPixelSize: pixelLimit)
            XCTAssertEqual(try pixels(assetThumb, for: name), pathPixels, name)
            XCTAssertEqual(try Data(contentsOf: file), Data(source.utf8), name)
        }

        // The same filename with different source should change rendered pixels.
        let alternate = directory.appendingPathComponent("other", isDirectory: true)
        try FileManager.default.createDirectory(at: alternate, withIntermediateDirectories: true)
        let alternateFile = alternate.appendingPathComponent("sync.ts")
        try Data("export type Result = {\n  done: boolean\n  message: string\n}".utf8).write(to: alternateFile)
        let alternateThumb = await service.thumbnailData(forFilePath: alternateFile.path, maxPixelSize: pixelLimit)
        XCTAssertNotEqual(try XCTUnwrap(typeScriptPixels), try pixels(alternateThumb, for: alternateFile.lastPathComponent))

        let html = directory.appendingPathComponent("preview.html")
        try Data("<!doctype html><html><body style=\"background:#086c43\"><h1>Preview</h1></body></html>".utf8).write(to: html)
        let htmlThumbnail = await service.thumbnailData(forFilePath: html.path, maxPixelSize: pixelLimit)
        XCTAssertNotNil(NSBitmapImageRep(data: try XCTUnwrap(htmlThumbnail))?.cgImage)
        let htmlAsset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: html.path),
            contentFingerprint: "source-thumbnail-html"
        )
        let htmlAssetThumb = await service.thumbnailData(for: htmlAsset, repository: persistentRepository, maxPixelSize: pixelLimit)
        XCTAssertNotNil(NSBitmapImageRep(data: try XCTUnwrap(htmlAssetThumb))?.cgImage)

        let blank = directory.appendingPathComponent("empty.ts")
        try Data("  \n".utf8).write(to: blank)
        let blankThumbnail = await service.thumbnailData(forFilePath: blank.path, maxPixelSize: pixelLimit)
        XCTAssertNil(blankThumbnail)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: cacheDirectory.path).isEmpty)
        await persistentRepository.close()
        await repository.close()
    }

    @MainActor
    func testMultiFileBundleRealThumbnailsMistShieldAndCacheEviction() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WeavePivot-BundleThumb-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let cacheDir = root.appendingPathComponent("ThumbCache", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let posterURL = root.appendingPathComponent("poster.png")
        try makeTinyPNGData(width: 96, height: 64).write(to: posterURL, options: .atomic)

        let pdfURL = root.appendingPathComponent("brief.pdf")
        try makeTinyPDFData().write(to: pdfURL, options: .atomic)

        let zipURL = root.appendingPathComponent("release.zip")
        try Data("PK\u{05}\u{06}".utf8).write(to: zipURL, options: .atomic)

        XCTAssertTrue(ThumbnailService.supportsFilePathThumbnail(posterURL.path))
        XCTAssertTrue(ThumbnailService.supportsFilePathThumbnail(pdfURL.path))
        XCTAssertFalse(ThumbnailService.supportsFilePathThumbnail(zipURL.path))
        XCTAssertFalse(ThumbnailService.supportsFilePathThumbnail("relative/path.png"))

        // Even when the first file in a bundle is `.zip`, supportsThumbnail returns true because
        // subsequent bundled files are previewable.
        let mixedBundle = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: zipURL.path),
            contentFingerprint: "bundle-mixed-thumbs",
            bundledFilePaths: [zipURL.path, posterURL.path, pdfURL.path]
        )
        XCTAssertTrue(ThumbnailService.supportsThumbnail(for: mixedBundle))

        let thumbService = ThumbnailService(mode: .persistent(cacheDirectory: cacheDir), maxEntries: 32)
        let posterThumb = await thumbService.thumbnailData(forFilePath: posterURL.path, maxPixelSize: 240)
        let pdfThumb = await thumbService.thumbnailData(forFilePath: pdfURL.path, maxPixelSize: 240)
        let zipThumb = await thumbService.thumbnailData(forFilePath: zipURL.path, maxPixelSize: 240)

        XCTAssertNotNil(posterThumb)
        XCTAssertNotNil(pdfThumb)
        XCTAssertNil(zipThumb)
        let cachedCount = await thumbService.cachedCount()
        XCTAssertEqual(cachedCount, 2)

        // Per-file bundle thumbnails stay in-memory only so transient sub-files never orphan disk PNGs.
        let diskEntries = (try? FileManager.default.contentsOfDirectory(atPath: cacheDir.path)) ?? []
        XCTAssertTrue(diskEntries.isEmpty, "Per-file bundle thumbnails should stay in-memory LRU only")

        // Deleting the bundle evicts its sub-file thumbnails from memory cache immediately.
        await thumbService.removeThumbnails(for: [mixedBundle])
        let countAfterEvict = await thumbService.cachedCount()
        XCTAssertEqual(countAfterEvict, 0)

        // ClipboardStore.ensureBundleThumbnails respects Mist Shield strictly, then loads when unmasked.
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let namedBoard = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.test.bundlethumb.\(UUID().uuidString)"))
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: namedBoard),
            thumbnailService: thumbService
        )
        store.setMistEnabled(true)
        store.ensureBundleThumbnails(for: mixedBundle, limit: 3)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(store.filePathThumbnails.isEmpty, "Mist Shield must block all bundle thumbnail decoding")

        store.setMistEnabled(false)
        store.ensureBundleThumbnails(for: mixedBundle, limit: 3)
        for _ in 0..<40 {
            if store.filePathThumbnails[posterURL.path] != nil && store.filePathThumbnails[pdfURL.path] != nil {
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertNotNil(store.filePathThumbnails[posterURL.path])
        XCTAssertNotNil(store.filePathThumbnails[pdfURL.path])
        XCTAssertNil(store.filePathThumbnails[zipURL.path])
    }

    private func makeTinyPDFData() throws -> Data {
        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 200, height: 260)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw XCTSkip("Unable to create PDF context")
        }
        ctx.beginPDFPage(nil)
        ctx.setFillColor(CGColor(red: 0.96, green: 0.95, blue: 0.92, alpha: 1))
        ctx.fill(mediaBox)
        ctx.setFillColor(CGColor(red: 0.14, green: 0.48, blue: 0.38, alpha: 1))
        ctx.fill(CGRect(x: 20, y: 200, width: 160, height: 32))
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }

    private func makeTinyPNGData(width: Int, height: Int) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = ctx.makeImage() else {
            throw XCTSkip("Unable to create CGImage")
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else {
            throw XCTSkip("Unable to create PNG destination")
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }

    func testSQLiteV4ToV7MigrationBackfillsHTMLAndSourceCodeSmartGroups() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let dbURL = directory.appendingPathComponent("legacy-v4.sqlite")
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)

        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
        let v4DDL = """
        CREATE TABLE assets (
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
            tags_json TEXT,
            capture_project_json TEXT,
            original_blob_id TEXT,
            original_blob_ext TEXT,
            bundled_file_paths_json TEXT,
            qr_payloads_json TEXT,
            smart_group_mask INTEGER NOT NULL DEFAULT 0,
            pinyin_search TEXT
        );
        CREATE VIRTUAL TABLE assets_fts USING fts5(asset_id UNINDEXED, title, search_text, tokenize = 'unicode61');
        CREATE INDEX IF NOT EXISTS idx_assets_scope_smart ON assets(scopes_mask, smart_group_mask, updated_at DESC);
        PRAGMA user_version = 4;
        """
        XCTAssertEqual(sqlite3_exec(rawDB, v4DDL, nil, nil, nil), SQLITE_OK)

        let nowTs = Date().timeIntervalSince1970
        let htmlID = UUID().uuidString
        let goID = UUID().uuidString
        let tsID = UUID().uuidString
        let proseID = UUID().uuidString
        let seedRows = """
        INSERT INTO assets (id, kind, scopes_mask, storage_kind, inline_text, last_known_path, title, search_text, content_fingerprint, is_pinned, source_availability, byte_count, created_at, updated_at, smart_group_mask) VALUES
        ('\(htmlID)', 'text', 1, 'inline', '<!doctype html><html><body><main>WeavePivot</main></body></html>', NULL, 'index.html', 'WeavePivot HTML', 'v4-html', 0, 'available', 64, \(nowTs), \(nowTs), 0),
        ('\(goID)', 'file', 1, 'external', NULL, '/tmp/fixture/main.go', 'main.go', '/tmp/fixture/main.go', 'v4-go', 0, 'available', 120, \(nowTs), \(nowTs), 0),
        ('\(tsID)', 'file', 1, 'external', NULL, '/tmp/fixture/app.ts', 'app.ts', '/tmp/fixture/app.ts', 'v4-ts', 0, 'available', 140, \(nowTs), \(nowTs), 0),
        ('\(proseID)', 'text', 1, 'inline', 'Ordinary desktop note without markup or code', NULL, 'note', 'Ordinary desktop note', 'v4-prose', 0, 'available', 44, \(nowTs), \(nowTs), 0);
        INSERT INTO assets_fts (asset_id, title, search_text) VALUES
        ('\(htmlID)', 'index.html', 'WeavePivot HTML'),
        ('\(goID)', 'main.go', '/tmp/fixture/main.go'),
        ('\(tsID)', 'app.ts', '/tmp/fixture/app.ts'),
        ('\(proseID)', 'note', 'Ordinary desktop note');
        """
        XCTAssertEqual(sqlite3_exec(rawDB, seedRows, nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_close(rawDB), SQLITE_OK)

        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let version = try await repo.schemaVersion()
        XCTAssertEqual(version, 7)

        let counts = try await repo.smartGroupCounts(scope: .clipboardHistory)
        XCTAssertEqual(counts.code, 3)

        let codeHits = try await repo.query(AssetQuery(scope: .clipboardHistory, smartGroupBit: AssetSmartGroupMask.code))
        XCTAssertEqual(Set(codeHits.map { $0.id.uuidString }), [htmlID, goID, tsID])

        let ftsHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "WeavePivot"))
        XCTAssertEqual(ftsHits.map { $0.id.uuidString }, [htmlID])

        let boardID = UUID()
        let updatedGo = try await repo.updateBoardMembership(id: try XCTUnwrap(UUID(uuidString: goID)), boardIDs: [boardID])
        XCTAssertEqual(updatedGo?.boardIDs, [boardID])
        await repo.close()
    }

    func testSourceFileReaderRejectsFIFOSymlinkAndInvalidShortPrefixUTF8() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let fifoURL = directory.appendingPathComponent("pipe.ts")
        XCTAssertEqual(mkfifo(fifoURL.path, 0o600), 0)
        XCTAssertNil(SourceFileReader.readUTF8(at: fifoURL, byteLimit: 64, allowPrefix: true))

        let realFile = directory.appendingPathComponent("real.swift")
        try Data("let ok = 1".utf8).write(to: realFile)
        let symlinkURL = directory.appendingPathComponent("link.swift")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: realFile)
        XCTAssertNil(SourceFileReader.readUTF8(at: symlinkURL, byteLimit: 64, allowPrefix: true))

        let invalidUTF8 = directory.appendingPathComponent("bad.ts")
        try Data([0xFF, 0xFE, 0xFD, 0xFC]).write(to: invalidUTF8)
        XCTAssertNil(SourceFileReader.readUTF8(at: invalidUTF8, byteLimit: 1, allowPrefix: true))
        XCTAssertNil(SourceFileReader.readUTF8(at: invalidUTF8, byteLimit: 2, allowPrefix: true))
        XCTAssertNil(SourceFileReader.readUTF8(at: invalidUTF8, byteLimit: 3, allowPrefix: true))

        let mixedUTF8 = directory.appendingPathComponent("prefix.ts")
        try Data([0x61, 0xE4, 0xB8, 0xAD, 0x62]).write(to: mixedUTF8) // "a中b"
        XCTAssertEqual(SourceFileReader.readUTF8(at: mixedUTF8, byteLimit: 3, allowPrefix: true), "a")
    }

    @MainActor
    func testMistShieldBlocksDeskAndClipboardDragItemProvidersAndBackgroundThumbnailLoads() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let thumbCache = directory.appendingPathComponent("thumb-cache", isDirectory: true)
        let service = ThumbnailService(mode: .persistent(cacheDirectory: thumbCache))

        let deskRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let clipRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let deskStore = DeskStore(repository: deskRepo, taskEngine: TaskEngine(), thumbnailService: service)
        let clipStore = ClipboardStore(repository: clipRepo, broker: PasteboardBroker(board: board), thumbnailService: service)

        let pngData = try makeTinyPNGData(width: 48, height: 32)
        let deskDraft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: WeaveAsset(
                kind: .image,
                scopes: [.deskResident],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: "mist-desk-png",
                byteCount: Int64(pngData.count)
            ),
            title: "desk.png",
            searchText: "desk.png",
            blobData: pngData
        )
        let clipDraft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: WeaveAsset(
                kind: .image,
                scopes: [.clipboardHistory],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: "mist-clip-png",
                byteCount: Int64(pngData.count)
            ),
            title: "clip.png",
            searchText: "clip.png",
            blobData: pngData
        )
        let publishedDesk = try await deskRepo.publishManagedAssets([deskDraft])
        let savedDesk = try XCTUnwrap(publishedDesk.first)
        let publishedClip = try await clipRepo.publishManagedAssets([clipDraft])
        let savedClip = try XCTUnwrap(publishedClip.first)

        deskStore.setMistEnabled(true)
        clipStore.setMistEnabled(true)

        XCTAssertTrue(deskStore.dragItemProvider(for: savedDesk).registeredTypeIdentifiers.isEmpty)
        XCTAssertTrue(clipStore.makeDragItemProvider(for: savedClip).registeredTypeIdentifiers.isEmpty)

        deskStore.ensureThumbnail(for: savedDesk)
        clipStore.ensureThumbnail(for: savedClip)
        clipStore.ensureImageMetadata(for: savedClip)
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertNil(deskStore.thumbnails[savedDesk.id])
        XCTAssertNil(clipStore.thumbnails[savedClip.id])
        XCTAssertNil(clipStore.imageMetadata[savedClip.id])
        XCTAssertTrue((try? FileManager.default.contentsOfDirectory(atPath: thumbCache.path))?.isEmpty ?? true)

        deskStore.setMistEnabled(false)
        clipStore.setMistEnabled(false)
        XCTAssertFalse(deskStore.dragItemProvider(for: savedDesk).registeredTypeIdentifiers.isEmpty)
        XCTAssertFalse(clipStore.makeDragItemProvider(for: savedClip).registeredTypeIdentifiers.isEmpty)

        await deskRepo.close()
        await clipRepo.close()
    }

    @MainActor
    func testNativeDragRevalidationFailureCleansStagedFile() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let dbURL = directory.appendingPathComponent("drag.sqlite")
        let blobsDir = directory.appendingPathComponent("blobs", isDirectory: true)
        let repo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dbURL),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobsDir))
        )
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board)
        )
        let stagingDir = store.dragStagingDirectory
        defer { try? FileManager.default.removeItem(at: stagingDir) }
        let pngData = try makeTinyPNGData(width: 24, height: 24)
        let blobID = UUID()
        let draft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: WeaveAsset(
                kind: .image,
                scopes: [.clipboardHistory],
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
                contentFingerprint: "drag-clean-\(blobID.uuidString)",
                byteCount: Int64(pngData.count)
            ),
            title: "drag.png",
            searchText: "drag.png",
            blobData: pngData
        )
        let publishedDrag = try await repo.publishManagedAssets([draft])
        let saved = try XCTUnwrap(publishedDrag.first)

        let items = await store.makeNativeDragItems(for: saved) {
            // Confirm staging wrote the file, then delete the asset before revalidation completes.
            let staged = (try? FileManager.default.contentsOfDirectory(atPath: stagingDir.path)) ?? []
            XCTAssertFalse(staged.isEmpty)
            try? await repo.remove(ids: [saved.id])
        }
        XCTAssertTrue(items.isEmpty)
        let remaining = (try? FileManager.default.contentsOfDirectory(atPath: stagingDir.path)) ?? []
        XCTAssertTrue(remaining.isEmpty, "Failed drag revalidation must remove staged file from \(stagingDir.path)")
        await repo.close()
    }

    @MainActor
    func testClearClipboardHistoryCancelsQueuedAndInFlightOCRAndPreventsRaceWriteback() async throws {
        actor GatedOCR: TextRecognizing {
            private var startContinuation: CheckedContinuation<Void, Never>?
            private var started = false
            private(set) var callCount = 0

            func waitUntilStarted() async {
                if started { return }
                await withCheckedContinuation { continuation in
                    startContinuation = continuation
                }
            }

            func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
                callCount += 1
                started = true
                startContinuation?.resume()
                startContinuation = nil
                while !Task.isCancelled {
                    try await Task.sleep(for: .milliseconds(25))
                }
                throw CancellationError()
            }
        }

        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let ocr = GatedOCR()
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        var settings = UserSettings.defaults
        settings.clipboardAutoOCRImagesEnabled = true
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board),
            settings: settings,
            ocrService: ocr,
            autoOCRImages: true
        )

        let pngData = try makeTinyPNGData(width: 32, height: 32)
        let firstDraft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: WeaveAsset(
                kind: .image,
                scopes: [.clipboardHistory],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: "ocr-race-1",
                byteCount: Int64(pngData.count)
            ),
            title: "first.png",
            searchText: "first.png",
            blobData: pngData
        )
        let secondDraft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: WeaveAsset(
                kind: .image,
                scopes: [.clipboardHistory],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: "ocr-race-2",
                byteCount: Int64(pngData.count)
            ),
            title: "second.png",
            searchText: "second.png",
            blobData: pngData
        )
        let firstPublished = try await repo.publishManagedAssets([firstDraft])
        let first = try XCTUnwrap(firstPublished.first)
        let secondPublished = try await repo.publishManagedAssets([secondDraft])
        let second = try XCTUnwrap(secondPublished.first)

        store.enqueueBackgroundOCR(for: first)
        store.enqueueBackgroundOCR(for: second)
        await ocr.waitUntilStarted()

        await store.clearClipboardHistory()
        try await Task.sleep(for: .milliseconds(80))

        let calls = await ocr.callCount
        XCTAssertEqual(calls, 1, "Queued second OCR asset must be cancelled when clearing clipboard history")
        XCTAssertTrue(store.pendingOCRQueue.isEmpty)
        XCTAssertTrue(store.inFlightOCRTasks.isEmpty)
        let remaining = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertTrue(remaining.isEmpty)
        await repo.close()
    }

    @MainActor
    func testOCRExifOrientationOffMainThreadAndVisionCancelAndHotPayloadLimitAndAsyncPNG() async throws {
        // 1. EXIF-rotated JPEG is decoded off main thread with transform applied.
        actor CaptureDimensionsOCR: TextRecognizing {
            private(set) var decodedSize: CGSize?
            func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
                decodedSize = CGSize(width: image.width, height: image.height)
                return "EXIF OK"
            }
        }

        let wideImage = try XCTUnwrap(CGContext(
            data: nil, width: 80, height: 24, bitsPerComponent: 8, bytesPerRow: 80 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
        let jpegData = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(jpegData, UTType.jpeg.identifier as CFString, 1, nil))
        // EXIF orientation 6 = 90° clockwise -> decoded width=24, height=80.
        CGImageDestinationAddImage(dest, wideImage, [kCGImagePropertyOrientation: 6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let ocr = CaptureDimensionsOCR()
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let store = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board), ocrService: ocr)
        let publishedJPEG = try await repo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "jpg"),
                    contentFingerprint: "exif-ocr-jpg",
                    byteCount: Int64(jpegData.length)
                ),
                title: "rotated.jpg",
                searchText: "rotated.jpg",
                blobData: jpegData as Data
            )
        ])
        let jpegAsset = try XCTUnwrap(publishedJPEG.first)

        let recognized = await store.extractTextFromImage(jpegAsset, copyToPasteboard: false)
        XCTAssertEqual(recognized, "EXIF OK")
        let size = await ocr.decodedSize
        XCTAssertEqual(size, CGSize(width: 24, height: 80))

        // 2. Async writeBack transcodes JPEG to PNG fallback off main thread.
        let wrote = try await store.writeBack(jpegAsset, plainTextOnly: false, canWrite: { true })
        XCTAssertGreaterThan(wrote, 0)
        XCTAssertNotNil(board.data(forType: .png))

        // 3. Hot-updating clipboardMaxSinglePayloadBytes updates PasteboardBroker.maxPayloadBytes immediately.
        var updatedSettings = UserSettings.defaults
        updatedSettings.clipboardPersistenceEnabled = false
        updatedSettings.clipboardMaxSinglePayloadBytes = 256
        await store.applySettings(updatedSettings)
        XCTAssertEqual(store.broker.maxPayloadBytes, 256)

        board.clearContents()
        board.setString(String(repeating: "A", count: 512), forType: .string)
        let outcomes = store.broker.pollOnce()
        XCTAssertTrue(outcomes.contains(where: {
            if case .rejected(.tooLarge) = $0 { return true }
            return false
        }))

        // 4. AppleVisionOCRService.recognizeText propagates task cancellation cleanly (both pre-cancelled entry and runtime cancellation).
        let vision = AppleVisionOCRService()
        let (gateStream, gateContinuation) = AsyncStream.makeStream(of: Void.self)
        let preCancelledTask = Task { () -> String in
            for await _ in gateStream { break }
            XCTAssertTrue(Task.isCancelled)
            return try await vision.recognizeText(in: wideImage, languages: ["en-US"])
        }
        preCancelledTask.cancel()
        gateContinuation.finish()
        do {
            _ = try await preCancelledTask.value
            XCTFail("Expected CancellationError when entering recognizeText already cancelled")
        } catch is CancellationError {
            // Expected cancellation path thrown directly inside AppleVisionOCRService.recognizeText.
        }

        final class FlagBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            func setTrue() { lock.withLock { value = true } }
            func get() -> Bool { lock.withLock { value } }
        }
        let childSawCancel = FlagBox()
        let enterSemaphore = DispatchSemaphore(value: 0)
        let (enteredStream, enteredContinuation) = AsyncStream.makeStream(of: Void.self)
        let hookVision = AppleVisionOCRService { _, _ in
            enteredContinuation.yield()
            enteredContinuation.finish()
            _ = enterSemaphore.wait(timeout: .now() + 5)
            if Task.isCancelled {
                childSawCancel.setTrue()
            }
            throw CancellationError()
        }
        let runtimeCancelTask = Task {
            try await hookVision.recognizeText(in: wideImage, languages: ["en-US"])
        }
        for await _ in enteredStream { break }
        runtimeCancelTask.cancel()
        enterSemaphore.signal()
        do {
            _ = try await runtimeCancelTask.value
            XCTFail("Expected CancellationError on runtime cancellation of AppleVisionOCRService.recognizeText")
        } catch is CancellationError {
            XCTAssertTrue(childSawCancel.get(), "withTaskCancellationHandler must propagate cancel into detached OCR task")
        }
        await repo.close()
    }

    func testAllowedExternalWebURLWhitelistRejectsNonHTTPAndHostlessSchemes() {
        XCTAssertNotNil(AssetContextDetector.allowedExternalWebURL(from: "https://primordialweave.dev/path"))
        XCTAssertNotNil(AssetContextDetector.allowedExternalWebURL(from: "HTTP://example.com"))
        XCTAssertNil(AssetContextDetector.allowedExternalWebURL(from: "file:///etc/passwd"))
        XCTAssertNil(AssetContextDetector.allowedExternalWebURL(from: "javascript:alert(1)"))
        XCTAssertNil(AssetContextDetector.allowedExternalWebURL(from: "smb://fileserver.local/share"))
        XCTAssertNil(AssetContextDetector.allowedExternalWebURL(from: "ssh://host.example"))
        XCTAssertNil(AssetContextDetector.allowedExternalWebURL(from: "http:///nohost"))
        XCTAssertNil(AssetContextDetector.allowedExternalWebURL(from: "https://:8080"))
        XCTAssertNil(AssetContextDetector.allowedExternalWebURL(from: "https://"))
        XCTAssertTrue(AssetSmartGroupMask.looksLikeCode("let x = 1\r\nx"))
    }

    @MainActor
    func testDeskStoreCopyToPasteboardTranscodesNonPNGAsyncAndAwaitsAsyncWriter() async throws {
        let wideImage = try XCTUnwrap(CGContext(
            data: nil, width: 32, height: 24, bitsPerComponent: 8, bytesPerRow: 32 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
        let jpegData = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(jpegData, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, wideImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let deskStore = DeskStore(repository: repo, taskEngine: TaskEngine())
        let published = try await repo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "jpg"),
                    contentFingerprint: "desk-async-jpeg",
                    byteCount: Int64(jpegData.length)
                ),
                title: "desk.jpg",
                searchText: "desk.jpg",
                blobData: jpegData as Data
            )
        ])
        let jpegAsset = try XCTUnwrap(published.first)

        // 1. Isolated board path awaits writeValidatedAssetAsync and produces PNG fallback off main thread.
        let isolatedBoard = NSPasteboard.withUniqueName()
        defer { isolatedBoard.releaseGlobally() }
        let wroteIsolated = await deskStore.copyToPasteboard(jpegAsset, board: isolatedBoard)
        XCTAssertTrue(wroteIsolated)
        XCTAssertNotNil(isolatedBoard.data(forType: .png))
        XCTAssertNotNil(isolatedBoard.data(forType: NSPasteboard.PasteboardType(UTType.jpeg.identifier)))

        // 2. Default board delegates to async pasteboardWriter and awaits suspension cleanly.
        var asyncCompleted = false
        deskStore.pasteboardWriter = { asset, blobData in
            await Task.yield()
            asyncCompleted = (asset.id == jpegAsset.id && blobData == (jpegData as Data))
            return asyncCompleted
        }
        let wroteWriter = await deskStore.copyToPasteboard(jpegAsset)
        XCTAssertTrue(wroteWriter)
        XCTAssertTrue(asyncCompleted)
        await repo.close()
    }

    @MainActor
    func testSetMistEnabledClearsDragStagingDirectoriesAndInvalidatesProviders() async throws {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        let tempRoot = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        let clipStageDir = controller.clipboardStore.dragStagingDirectory
        defer { try? FileManager.default.removeItem(at: clipStageDir) }
        let deskStageDir = tempRoot.appendingPathComponent("desk-drag", isDirectory: true)
        controller.deskStore.dragStagingDirectory = deskStageDir

        let clipFile = ClipboardDragProviderFactory.stageReadOnlyManagedFileSync(
            Data("clip".utf8), id: UUID(), fileExtension: "txt", directory: clipStageDir
        )
        let deskFile = ClipboardDragProviderFactory.stageReadOnlyManagedFileSync(
            Data("desk".utf8), id: UUID(), fileExtension: "txt", directory: deskStageDir
        )
        XCTAssertNotNil(clipFile)
        XCTAssertNotNil(deskFile)
        let clipGenBefore = ClipboardDragProviderFactory.stagingGeneration(for: clipStageDir)
        let deskGenBefore = ClipboardDragProviderFactory.stagingGeneration(for: deskStageDir)

        controller.setMistEnabled(true)
        XCTAssertGreaterThan(ClipboardDragProviderFactory.stagingGeneration(for: clipStageDir), clipGenBefore)
        XCTAssertGreaterThan(ClipboardDragProviderFactory.stagingGeneration(for: deskStageDir), deskGenBefore)

        await controller.mistDragCleanupTask?.value
        let clipRemaining = try FileManager.default.contentsOfDirectory(atPath: clipStageDir.path)
        let deskRemaining = try FileManager.default.contentsOfDirectory(atPath: deskStageDir.path)
        XCTAssertTrue(clipRemaining.isEmpty)
        XCTAssertTrue(deskRemaining.isEmpty)
    }

    @MainActor
    func testClipboardStoreInitSyncsBrokerMaxPayloadBytes() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        var settings = UserSettings.defaults
        settings.clipboardMaxSinglePayloadBytes = 512
        let store = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board), settings: settings)
        XCTAssertEqual(store.broker.maxPayloadBytes, 512)
        await repo.close()
    }

    @MainActor
    func testClearClipboardHistoryMatchingFilterCancelsMatchingOCRAndKeepsNonMatching() async throws {
        actor GatedMatchingOCR: TextRecognizing {
            private var startContinuation: CheckedContinuation<Void, Never>?
            private var started = false
            private(set) var completedWriteAttempt = false

            func waitUntilStarted() async {
                if started { return }
                await withCheckedContinuation { continuation in
                    startContinuation = continuation
                }
            }

            func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
                started = true
                startContinuation?.resume()
                startContinuation = nil
                do {
                    while !Task.isCancelled {
                        try await Task.sleep(for: .milliseconds(25))
                    }
                    completedWriteAttempt = Task.isCancelled
                    throw CancellationError()
                } catch {
                    completedWriteAttempt = Task.isCancelled || error is CancellationError
                    throw error
                }
            }
        }

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let ocr = GatedMatchingOCR()
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        var settings = UserSettings.defaults
        settings.clipboardAutoOCRImagesEnabled = true
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board),
            settings: settings,
            ocrService: ocr,
            autoOCRImages: true
        )

        let pngData = try makeTinyPNGData(width: 24, height: 24)
        let publishedRemove = try await repo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "ocr-filter-remove",
                    sourceBundleID: "com.test.remove",
                    byteCount: Int64(pngData.count)
                ),
                title: "remove.png",
                searchText: "remove.png",
                blobData: pngData
            )
        ])
        let removeAsset = try XCTUnwrap(publishedRemove.first)
        let publishedKeep = try await repo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "ocr-filter-keep",
                    sourceBundleID: "com.test.keep",
                    byteCount: Int64(pngData.count)
                ),
                title: "keep.png",
                searchText: "keep.png",
                blobData: pngData
            )
        ])
        let keepAsset = try XCTUnwrap(publishedKeep.first)

        store.enqueueBackgroundOCR(for: removeAsset)
        await ocr.waitUntilStarted()
        await store.clearClipboardHistory(matching: .source("com.test.remove"))
        try await Task.sleep(for: .milliseconds(60))

        let remaining = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(remaining.map(\.id), [keepAsset.id])
        let fetchedRemoved = try await repo.asset(id: removeAsset.id, in: .clipboardHistory)
        XCTAssertNil(fetchedRemoved)
        let sawCancel = await ocr.completedWriteAttempt
        XCTAssertTrue(sawCancel)
        await repo.close()
    }
}
