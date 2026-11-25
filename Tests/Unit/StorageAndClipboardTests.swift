import AppKit
import Foundation
import XCTest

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
}
