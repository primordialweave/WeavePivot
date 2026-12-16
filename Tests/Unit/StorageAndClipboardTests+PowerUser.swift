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
    func testClipboardMergeBackupAndUndoRespectOnlyCurrentOwnership() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))
        let first = UUID(), second = UUID()
        let a = try await repo.upsert(WeaveAsset(kind: .text, scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .inlineText("alpha"), contentFingerprint: "a", boardIDs: [first]))
        let b = try await repo.upsert(WeaveAsset(kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("beta"), contentFingerprint: "b", boardIDs: [second]))
        let merged = try await repo.updateTextContent(id: a.id, newText: "beta", newFingerprint: "b")
        XCTAssertEqual(merged?.boardIDs, [second, first])
        _ = try await repo.upsert(WeaveAsset(kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("newer"), contentFingerprint: "c"))
        let candidates = try await repo.clipboardBackupCandidates(pinnedOrBoardedOnly: true, limit: 1)
        XCTAssertEqual(candidates.map(\.id), [b.id])
        XCTAssertEqual(candidates.first?.boardIDs, [second, first])
        await store.remove(try XCTUnwrap(merged))
        _ = try await repo.remove(ids: [b.id], from: .deskResident)
        let count = await store.undoLastDelete()
        XCTAssertEqual(count, 1)
        let restored = try await repo.asset(contentFingerprint: "b")
        XCTAssertEqual(restored?.scopes, [.clipboardHistory])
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

        // Mist Shield must also block encrypted backup import.
        destStore.setMistEnabled(true)
        do {
            _ = try await destStore.importEncryptedBackup(from: archiveURL, password: "correct-horse-battery")
            XCTFail("Expected Mist Shield to block import")
        } catch let error as ClipboardBackupError {
            XCTAssertEqual(error, .blockedByMistShield)
        }
        destStore.setMistEnabled(false)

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

    @MainActor
    func testClipboardTextPreviewSnippetsMatchDeskAndRespectMistShield() {
        let multilineText = "Header Title\nSecond line of notes\nThird line detail"
        let textAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText(multilineText),
            plainText: multilineText,
            contentFingerprint: "preview-multiline",
            byteCount: Int64(multilineText.utf8.count)
        )
        let longText = String(repeating: "a", count: 500)
        let longAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText(longText),
            plainText: longText,
            contentFingerprint: "preview-long",
            byteCount: Int64(longText.utf8.count)
        )
        let singleLine = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Just one line"),
            plainText: "Just one line",
            contentFingerprint: "preview-single",
            byteCount: 13
        )
        let fileAsset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/demo.pdf"),
            contentFingerprint: "preview-file",
            byteCount: 128
        )

        // Grid text preview matches Desk style, caps length to 360 chars, skips non-text, and hides under Mist Shield.
        XCTAssertEqual(
            ClipboardHubView.gridTextPreviewSnippet(for: textAsset, isMasked: false),
            multilineText
        )
        XCTAssertNil(
            ClipboardHubView.gridTextPreviewSnippet(for: textAsset, isMasked: true),
            "Mist Shield must suppress grid text preview completely"
        )
        XCTAssertEqual(
            ClipboardHubView.gridTextPreviewSnippet(for: longAsset, isMasked: false)?.count,
            360
        )
        XCTAssertNil(ClipboardHubView.gridTextPreviewSnippet(for: fileAsset, isMasked: false))

        // List continuation snippet shows text after the title line and collapses newlines cleanly.
        XCTAssertEqual(
            ClipboardHubView.listTextBodySnippet(for: textAsset, title: textAsset.preferredDisplayTitle),
            "Second line of notes Third line detail"
        )
        XCTAssertNil(
            ClipboardHubView.listTextBodySnippet(for: singleLine, title: singleLine.preferredDisplayTitle)
        )
    }

    @MainActor
    func testClipboardScanAndCleanMissingExternalReferencesPreservesDeskScopeUndoAndMistShield() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("clip-cleanup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let liveFile = directory.appendingPathComponent("live.pdf")
        let deletedSharedFile = directory.appendingPathComponent("deleted-shared.pdf")
        let deletedClipOnlyFile = directory.appendingPathComponent("deleted-clip.pdf")
        for file in [liveFile, deletedSharedFile, deletedClipOnlyFile] {
            try Data("pdf-bytes".utf8).write(to: file)
        }

        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board, frontmostBundleIDProvider: { nil }),
            settings: UserSettings.defaults
        )

        let baseTime = Date(timeIntervalSince1970: 1_780_100_000)
        let liveAsset = try await repo.upsert(WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: liveFile.path),
            contentFingerprint: "clip-clean-live",
            updatedAt: baseTime
        ))
        let sharedDeletedAsset = try await repo.upsert(WeaveAsset(
            kind: .file, scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: deletedSharedFile.path),
            contentFingerprint: "clip-clean-shared",
            updatedAt: baseTime.addingTimeInterval(10)
        ))
        let clipOnlyDeletedAsset = try await repo.upsert(WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: deletedClipOnlyFile.path),
            contentFingerprint: "clip-clean-only",
            updatedAt: baseTime.addingTimeInterval(20)
        ))
        let textAsset = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("keep clipboard note"),
            plainText: "keep clipboard note",
            contentFingerprint: "clip-clean-text",
            updatedAt: baseTime.addingTimeInterval(30)
        ))
        await store.reload()

        try FileManager.default.removeItem(at: deletedSharedFile)
        try FileManager.default.removeItem(at: deletedClipOnlyFile)

        let detected = await store.scanMissingExternalReferences(force: true)
        XCTAssertEqual(detected, Set([sharedDeletedAsset.id, clipOnlyDeletedAsset.id]))
        XCTAssertEqual(store.missingExternalCount, 2)
        let refreshedShared = try XCTUnwrap(store.items.first(where: { $0.id == sharedDeletedAsset.id }))
        XCTAssertEqual(refreshedShared.sourceAvailability, .missingExternalFile)
        XCTAssertEqual(refreshedShared.updatedAt, sharedDeletedAsset.updatedAt, "Probing must not disturb sort order")

        // Mist Shield hides missing counts and blocks cleanup.
        store.setMistEnabled(true)
        XCTAssertEqual(store.missingExternalCount, 0)
        let blocked = await store.cleanMissingExternalReferences()
        XCTAssertEqual(blocked, 0)
        store.setMistEnabled(false)

        // One-click cleanup removes only missing Clipboard records, keeps Desk scope intact, and supports Undo Delete.
        let cleaned = await store.cleanMissingExternalReferences()
        XCTAssertEqual(cleaned, 2)
        XCTAssertEqual(store.missingExternalCount, 0)
        XCTAssertEqual(Set(store.items.map(\.id)), Set([liveAsset.id, textAsset.id]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: liveFile.path))
        let deskSurvivor = try await repo.asset(id: sharedDeletedAsset.id, in: .deskResident)
        XCTAssertNotNil(deskSurvivor, "Cleaning Clipboard must never remove the Desk resident scope")

        XCTAssertTrue(store.canUndoLastDelete)
        let restored = await store.undoLastDelete()
        XCTAssertEqual(restored, 2)
        XCTAssertEqual(store.items.count, 4)
        await repo.close()
    }
}
