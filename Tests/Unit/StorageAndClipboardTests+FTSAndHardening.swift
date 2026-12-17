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

extension StorageAndClipboardTests {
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

    struct StubVisionIntelligenceService: ImageVisionAnalyzing {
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
            XCTAssertEqual(version, SQLiteAssetRepository.currentSchemaVersion)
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

    func testSQLiteV8FTSRowidAlignmentAcrossMigrationVacuumAndHeal() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let dbURL = directory.appendingPathComponent("v8-fts-rowid.sqlite")
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)

        func alignedFTSCount(at url: URL) -> (assets: Int, fts: Int, aligned: Int) {
            var db: OpaquePointer?
            XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
            defer { _ = sqlite3_close(db) }
            func scalar(_ sql: String) -> Int {
                var stmt: OpaquePointer?
                XCTAssertEqual(sqlite3_prepare_v2(db, sql, -1, &stmt, nil), SQLITE_OK)
                defer { sqlite3_finalize(stmt) }
                return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : -1
            }
            return (
                scalar("SELECT COUNT(*) FROM assets;"),
                scalar("SELECT COUNT(*) FROM assets_fts;"),
                scalar("SELECT COUNT(*) FROM assets a INNER JOIN assets_fts f ON f.rowid = a.rowid AND f.asset_id = a.id;")
            )
        }

        // 1. Create fresh v8 DB, insert & update rows, verify rowid alignment.
        let now = Date()
        let oldTs = now.addingTimeInterval(-3600)
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let initialVersion = try await repo.schemaVersion()
        XCTAssertEqual(initialVersion, SQLiteAssetRepository.currentSchemaVersion)

        let alpha = try await repo.upsert(
            WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("alpha token one"), contentFingerprint: "v8-alpha", createdAt: oldTs, updatedAt: oldTs),
            title: "alpha",
            searchText: "alpha token one"
        )
        let beta = try await repo.upsert(
            WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("beta token two"), contentFingerprint: "v8-beta", createdAt: now, updatedAt: now),
            title: "beta",
            searchText: "beta token two"
        )
        let gamma = try await repo.upsert(
            WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("gamma token three"), contentFingerprint: "v8-gamma", createdAt: now, updatedAt: now),
            title: "gamma",
            searchText: "gamma token three"
        )
        // Update beta text to exercise rowid-aligned upsert overwrite.
        _ = try await repo.updateTextContent(id: beta.id, newText: "beta updated phoenix", newFingerprint: "v8-beta-phoenix")
        await repo.close()

        let afterWrite = alignedFTSCount(at: dbURL)
        XCTAssertEqual(afterWrite.assets, 3)
        XCTAssertEqual(afterWrite.fts, 3)
        XCTAssertEqual(afterWrite.aligned, 3)

        // 2. Simulate a legacy v7 DB whose FTS rowids drifted away from assets.rowid -> v8 migration realigns them.
        do {
            var rawDB: OpaquePointer?
            XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
            defer { XCTAssertEqual(sqlite3_close(rawDB), SQLITE_OK) }
            let driftSQL = """
            DELETE FROM assets_fts;
            INSERT INTO assets_fts (rowid, asset_id, title, search_text)
            SELECT rowid + 100, id, title, search_text FROM assets;
            PRAGMA user_version = 7;
            """
            XCTAssertEqual(sqlite3_exec(rawDB, driftSQL, nil, nil, nil), SQLITE_OK)
        }
        XCTAssertEqual(alignedFTSCount(at: dbURL).aligned, 0)

        let migrated = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let migratedVersion = try await migrated.schemaVersion()
        XCTAssertEqual(migratedVersion, SQLiteAssetRepository.currentSchemaVersion)
        let phoenixHits = try await migrated.query(AssetQuery(scope: .clipboardHistory, searchText: "phoenix"))
        XCTAssertEqual(phoenixHits.map(\.id), [beta.id])

        // 3. Delete alpha & trigger VACUUM via compaction -> remaining rowids must stay realigned.
        try await migrated.remove(ids: [alpha.id])
        try await migrated.compactClipboardHistoryAfterRemoval()
        let gammaHitsAfterVacuum = try await migrated.query(AssetQuery(scope: .clipboardHistory, searchText: "gamma"))
        XCTAssertEqual(gammaHitsAfterVacuum.map(\.id), [gamma.id])
        let phoenixHitsAfterVacuum = try await migrated.query(AssetQuery(scope: .clipboardHistory, searchText: "phoenix"))
        XCTAssertEqual(phoenixHitsAfterVacuum.map(\.id), [beta.id])
        await migrated.close()

        let afterVacuum = alignedFTSCount(at: dbURL)
        XCTAssertEqual(afterVacuum.assets, 2)
        XCTAssertEqual(afterVacuum.fts, 2)
        XCTAssertEqual(afterVacuum.aligned, 2, "VACUUM must realign FTS5 rowids with renumbered assets.rowid")

        // 4. Corrupt FTS rowids on v8 and verify `verifyAndHealIndex()` detects and rebuilds alignment.
        do {
            var rawDB: OpaquePointer?
            XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
            defer { XCTAssertEqual(sqlite3_close(rawDB), SQLITE_OK) }
            let corruptSQL = """
            DELETE FROM assets_fts;
            INSERT INTO assets_fts (rowid, asset_id, title, search_text)
            SELECT rowid + 50, id, title, search_text FROM assets;
            """
            XCTAssertEqual(sqlite3_exec(rawDB, corruptSQL, nil, nil, nil), SQLITE_OK)
        }
        let healedRepo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let didHeal = try await healedRepo.verifyAndHealIndex()
        XCTAssertTrue(didHeal, "verifyAndHealIndex must detect rowid drift and rebuild FTS5")
        let postHealHits = try await healedRepo.query(AssetQuery(scope: .clipboardHistory, searchText: "phoenix"))
        XCTAssertEqual(postHealHits.map(\.id), [beta.id])
        await healedRepo.close()

        let afterHeal = alignedFTSCount(at: dbURL)
        XCTAssertEqual(afterHeal.aligned, 2)
    }

    @MainActor
    func testPasteboardBrokerAsyncPollParsesHTMLOffMainActorAndDiscardsPausedCapture() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let broker = PasteboardBroker(board: board, frontmostBundleIDProvider: { "com.apple.Safari" })
        broker.preservesBrowserHTML = true

        let html = """
        <html><head><style>body { color: red; }</style><script>alert('xss')</script></head>
        <body><!-- hidden comment --><p>Hello&nbsp;<b>WeavePivot</b>&#33;</p><div>Line&amp;Two</div></body></html>
        """
        let item = NSPasteboardItem()
        XCTAssertTrue(item.setData(Data(html.utf8), forType: .html))
        board.prepareForNewContents(with: [.currentHostOnly])
        XCTAssertTrue(board.writeObjects([item]))

        let outcomes = await broker.pollOnceAsync()
        let parsed = try XCTUnwrap(outcomes.compactMap { outcome -> ParsedPasteboardPayload? in
            guard case .payload(let payload) = outcome else { return nil }
            return payload
        }.first)
        XCTAssertEqual(parsed.contentType, "public.html")
        XCTAssertFalse(parsed.searchableText.contains("alert"))
        XCTAssertFalse(parsed.searchableText.contains("color: red"))
        XCTAssertFalse(parsed.searchableText.contains("hidden comment"))
        XCTAssertTrue(parsed.searchableText.contains("Hello WeavePivot!"))
        XCTAssertTrue(parsed.searchableText.contains("Line&Two"))

        // While paused, pollOnceAsync must return empty and not emit captures.
        broker.pause()
        let item2 = NSPasteboardItem()
        XCTAssertTrue(item2.setString("Should not be captured while paused", forType: .string))
        board.prepareForNewContents(with: [.currentHostOnly])
        XCTAssertTrue(board.writeObjects([item2]))
        let pausedOutcomes = await broker.pollOnceAsync()
        XCTAssertTrue(pausedOutcomes.isEmpty)
    }

    func testPersistentSQLiteHardensDirectoryAndDatabaseSidecarPermissions() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let dbDir = root.appendingPathComponent("Database", isDirectory: true)
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        XCTAssertEqual(chmod(dbDir.path, 0o755), 0)

        let dbURL = dbDir.appendingPathComponent("weavepivot.sqlite")
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        _ = try await repo.upsert(
            WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("private clipboard entry"),
                contentFingerprint: "perm-hardening-1"
            ),
            title: "private",
            searchText: "private clipboard entry"
        )

        func posixMode(at path: String) -> mode_t? {
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            return info.st_mode & 0o777
        }

        XCTAssertEqual(posixMode(at: dbDir.path), 0o700, "Database directory must be tightened to 0700")
        XCTAssertEqual(posixMode(at: dbURL.path), 0o600, "SQLite database file must be restricted to 0600")
        XCTAssertEqual(posixMode(at: dbURL.path + "-wal"), 0o600, "SQLite WAL sidecar must exist and be restricted to 0600")
        XCTAssertEqual(posixMode(at: dbURL.path + "-shm"), 0o600, "SQLite SHM sidecar must exist and be restricted to 0600")
        await repo.close()

        // Loosen permissions back to 0755/0644 and verify `openAsync` re-hardens them on reopen.
        XCTAssertEqual(chmod(dbDir.path, 0o755), 0)
        XCTAssertEqual(chmod(dbURL.path, 0o644), 0)
        let reopened = try await SQLiteAssetRepository.openAsync(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        XCTAssertEqual(posixMode(at: dbDir.path), 0o700)
        XCTAssertEqual(posixMode(at: dbURL.path), 0o600)
        await reopened.close()
    }

    func testScopedPinningIsolatesClipboardAndDeskAcrossQueriesRetentionAndRemoval() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let now = Date()

        // Shared item present in both Clipboard and Desk, plus a newer unpinned item in both scopes.
        let shared = try await repo.upsert(
            WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory, .deskResident],
                payloadLocation: .inlineText("shared-scoped-pin"),
                contentFingerprint: "scoped-pin-shared",
                createdAt: now.addingTimeInterval(-120),
                updatedAt: now.addingTimeInterval(-120)
            ),
            title: "shared-scoped-pin",
            searchText: "shared-scoped-pin"
        )
        let newer = try await repo.upsert(
            WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory, .deskResident],
                payloadLocation: .inlineText("newer-unpinned"),
                contentFingerprint: "scoped-pin-newer",
                createdAt: now.addingTimeInterval(-10),
                updatedAt: now.addingTimeInterval(-10)
            ),
            title: "newer-unpinned",
            searchText: "newer-unpinned"
        )

        // 1. Pinning in Clipboard only affects Clipboard ordering, pinnedOnly filter, and summaryCounts.
        let pinnedClipboardRaw = try await repo.setPinned(id: shared.id, pinned: true, in: .clipboardHistory)
        let pinnedClipboard = try XCTUnwrap(pinnedClipboardRaw)
        XCTAssertTrue(pinnedClipboard.isPinnedInClipboard)
        XCTAssertFalse(pinnedClipboard.isPinnedInDesk)
        XCTAssertEqual(pinnedClipboard.pinnedScopes, [.clipboardHistory])

        let clipOrder = try await repo.query(AssetQuery(scope: .clipboardHistory))
        let deskOrder = try await repo.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(clipOrder.map(\.id), [shared.id, newer.id], "Clipboard must sort clipboard-pinned item first")
        XCTAssertEqual(deskOrder.map(\.id), [newer.id, shared.id], "Desk must NOT promote clipboard-only pinned item")

        let clipPinnedOnly = try await repo.query(AssetQuery(scope: .clipboardHistory, pinnedOnly: true))
        let deskPinnedOnly = try await repo.query(AssetQuery(scope: .deskResident, pinnedOnly: true))
        XCTAssertEqual(clipPinnedOnly.map(\.id), [shared.id])
        XCTAssertTrue(deskPinnedOnly.isEmpty)

        let clipCounts = try await repo.summaryCounts(scope: .clipboardHistory)
        let deskCounts = try await repo.summaryCounts(scope: .deskResident)
        XCTAssertEqual(clipCounts.pinnedCount, 1)
        XCTAssertEqual(deskCounts.pinnedCount, 0)

        // 2. Pinning in Desk and unpinning in Clipboard leaves Desk pin intact, and Desk-only pin must NOT block Clipboard retention eviction.
        _ = try await repo.setPinned(id: shared.id, pinned: true, in: .deskResident)
        let deskOnlyPinnedRaw = try await repo.setPinned(id: shared.id, pinned: false, in: .clipboardHistory)
        let deskOnlyPinned = try XCTUnwrap(deskOnlyPinnedRaw)
        XCTAssertFalse(deskOnlyPinned.isPinnedInClipboard)
        XCTAssertTrue(deskOnlyPinned.isPinnedInDesk)

        let deskOrderAfterPin = try await repo.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(deskOrderAfterPin.map(\.id), [shared.id, newer.id])

        // Retention maxItems = 1 for Clipboard evicts `shared` from `.clipboardHistory` (even though pinned in Desk) while preserving Desk copy & Desk pin.
        var retentionSettings = UserSettings()
        retentionSettings.clipboardRetentionDays = 30
        retentionSettings.clipboardMaxItems = 1
        let evicted = try await repo.enforceRetentionReturningRemoved(settings: retentionSettings, now: now)
        XCTAssertEqual(evicted.map(\.id), [shared.id])
        let remainingClipboard = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(remainingClipboard.map(\.id), [newer.id])
        let survivingDeskRaw = try await repo.asset(id: shared.id, in: .deskResident)
        let survivingDesk = try XCTUnwrap(survivingDeskRaw)
        XCTAssertEqual(survivingDesk.scopes, [.deskResident])
        XCTAssertEqual(survivingDesk.pinnedScopes, [.deskResident])
        XCTAssertTrue(survivingDesk.isPinnedInDesk)
        XCTAssertFalse(survivingDesk.isPinnedInClipboard)

        // 3. Promoting a clipboard-pinned item to Desk preserves Clipboard pin without leaking into Desk, and clearing Clipboard clears Clipboard pin only.
        let clipOnly = try await repo.upsert(
            WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("promote-without-pin-leak"),
                contentFingerprint: "scoped-pin-promote",
                pinnedScopes: [.clipboardHistory],
                createdAt: now,
                updatedAt: now
            ),
            title: "promote-without-pin-leak",
            searchText: "promote-without-pin-leak"
        )
        let promotedRaw = try await repo.promoteToDesk(id: clipOnly.id)
        let promoted = try XCTUnwrap(promotedRaw)
        XCTAssertEqual(promoted.scopes, [.clipboardHistory, .deskResident])
        XCTAssertTrue(promoted.isPinnedInClipboard)
        XCTAssertFalse(promoted.isPinnedInDesk, "Promoting a clipboard-pinned item to Desk must NOT copy its pin into Desk")

        // Pin in both scopes, then clear clipboard history -> Clipboard pin cleared, Desk pin preserved.
        _ = try await repo.setPinned(id: promoted.id, pinned: true, in: .deskResident)
        try await repo.clearClipboardHistory()
        let deskAfterClearRaw = try await repo.asset(id: promoted.id, in: .deskResident)
        let deskAfterClear = try XCTUnwrap(deskAfterClearRaw)
        XCTAssertEqual(deskAfterClear.scopes, [.deskResident])
        XCTAssertEqual(deskAfterClear.pinnedScopes, [.deskResident])
        XCTAssertTrue(deskAfterClear.isPinnedInDesk)
        XCTAssertFalse(deskAfterClear.isPinnedInClipboard)

        await repo.close()
    }

    @MainActor
    func testClipboardAndDeskStoresTogglePinIndependently() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let clipboardStore = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board),
            settings: UserSettings(),
            deskRepository: repo
        )
        let deskStore = DeskStore(repository: repo, taskEngine: TaskEngine())

        let saved = try await repo.upsert(
            WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory, .deskResident],
                payloadLocation: .inlineText("store-pin-isolation"),
                contentFingerprint: "store-pin-isolation-fp"
            ),
            title: "store-pin-isolation",
            searchText: "store-pin-isolation"
        )
        await clipboardStore.reload()
        await deskStore.reload()

        // Toggle pin via ClipboardStore -> pinned in Clipboard, unpinned in Desk.
        await clipboardStore.togglePin(saved)
        await deskStore.reload()
        XCTAssertEqual(clipboardStore.items.first(where: { $0.id == saved.id })?.isPinnedInClipboard, true)
        XCTAssertEqual(deskStore.items.first(where: { $0.id == saved.id })?.isPinnedInDesk, false)

        // Toggle pin via DeskStore -> pinned in both; unpin via ClipboardStore -> still pinned in Desk.
        let deskSnapshot = try XCTUnwrap(deskStore.items.first(where: { $0.id == saved.id }))
        await deskStore.togglePin(deskSnapshot)
        await clipboardStore.reload()
        XCTAssertEqual(deskStore.items.first(where: { $0.id == saved.id })?.isPinnedInDesk, true)
        XCTAssertEqual(clipboardStore.items.first(where: { $0.id == saved.id })?.isPinnedInClipboard, true)

        let clipSnapshot = try XCTUnwrap(clipboardStore.items.first(where: { $0.id == saved.id }))
        await clipboardStore.togglePin(clipSnapshot)
        await deskStore.reload()
        XCTAssertEqual(clipboardStore.items.first(where: { $0.id == saved.id })?.isPinnedInClipboard, false)
        XCTAssertEqual(deskStore.items.first(where: { $0.id == saved.id })?.isPinnedInDesk, true)

        await repo.close()
    }
}
