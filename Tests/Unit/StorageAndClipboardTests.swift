import AppKit
import Foundation
import SQLite3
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
        let store = try ClipboardStore.makeDefault(memoryOnly: true, board: board, quickLookController: qlController)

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
            settleDelayNanoseconds: 0
        )

        // Default setting is OFF -> strictly copy-only with zero permissions (`CLP-11`).
        XCTAssertFalse(UserSettings.defaults.clipboardAutoPasteEnabled)
        let disabledOutcome = await service.performPasteIfEnabled(enabled: false, yieldFocus: true)
        XCTAssertEqual(disabledOutcome, .copiedOnly)
        XCTAssertEqual(spy.postedCount, 0)

        // Enabled without Accessibility trust -> graceful fallback, never hangs or posts.
        let deniedOutcome = await service.performPasteIfEnabled(enabled: true, yieldFocus: true)
        XCTAssertEqual(deniedOutcome, .fellBackPermissionMissing)
        XCTAssertEqual(spy.postedCount, 0)

        // Enabled WITH Accessibility trust -> yields focus & posts synthetic Cmd+V cleanly.
        spy.trusted = true
        let grantedOutcome = await service.performPasteIfEnabled(enabled: true, yieldFocus: true)
        XCTAssertEqual(grantedOutcome, .pastedDirectly)
        XCTAssertEqual(spy.yieldedCount, 1)
        XCTAssertEqual(spy.postedCount, 1)
    }

    // MARK: - Phase 3 Tests (`CLP-18`..`CLP-24`)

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

        // Opening via SQLiteAssetRepository smoothly migrates schema v1 -> v2 preserving legacy row.
        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let version = try await repo.schemaVersion()
        XCTAssertEqual(version, 2)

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

        XCTAssertTrue(ClipboardSmartGroupClassifier.matches(codeAsset, group: .code, now: now))
        XCTAssertTrue(ClipboardSmartGroupClassifier.matches(codeAsset, group: .today, now: now))
        XCTAssertTrue(ClipboardSmartGroupClassifier.matches(colorAsset, group: .color, now: now))
        XCTAssertTrue(ClipboardSmartGroupClassifier.matches(emailAsset, group: .email, now: now))
        XCTAssertTrue(ClipboardSmartGroupClassifier.matches(linkAsset, group: .link, now: now))
        XCTAssertFalse(ClipboardSmartGroupClassifier.matches(colorAsset, group: .email, now: now))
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

        // Search highlight produces runs with background color when Mist is off and zero highlight when Mist is on.
        let highlighted = ClipboardSearchHighlighter.attributedText("Hello WeavePivot", query: "weave", mode: .standard, mistEnabled: false)
        let coloredRuns = highlighted.runs.filter { $0.backgroundColor != nil }
        XCTAssertEqual(coloredRuns.count, 1)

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
        let store = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))

        let rawFirst = await store.ingestScreenshotFile(shotURL)
        let rawSecond = await store.ingestScreenshotFile(shotURL)
        let first = try XCTUnwrap(rawFirst)
        let second = try XCTUnwrap(rawSecond)
        XCTAssertEqual(first.id, second.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: shotURL.path))

        watcher.stop()
        XCTAssertFalse(watcher.isWatching)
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
}
