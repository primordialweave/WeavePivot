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
    func makeTempDirectory() throws -> URL {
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

    func testSQLiteRetentionExpiresHistoryWhilePreservingPinnedAndDeskOwnership() async throws {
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
        XCTAssertEqual(evicted, 2)

        let remaining = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(Set(remaining.map(\.id)), [oldPinned.id])
        let retained = try await repo.asset(id: oldDesk.id, in: .deskResident)
        XCTAssertEqual(retained?.scopes, [.deskResident])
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
    final class AccessBehaviorBox {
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
}
