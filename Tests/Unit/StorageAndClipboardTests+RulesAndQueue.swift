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
        XCTAssertEqual(evicted, 2)
        let survivors = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(Set(survivors.map(\.id)), [freshTemp.id, oldPinned.id])
        let deskCopy = try await repo.asset(id: oldDesk.id, in: .deskResident)
        XCTAssertEqual(deskCopy?.scopes, [.deskResident])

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
    func testClipboardStoreMultiSelectTagIntersectionCountsAndPruning() async throws {
        let repo = SQLiteAssetRepository.makeMemoryFallback()
        let board = NSPasteboard(name: NSPasteboard.Name("test.clip.multitag.\(UUID().uuidString)"))
        defer {
            board.releaseGlobally()
            Task { await repo.close() }
        }
        let store = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))

        let both = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Prompt + Review"),
            contentFingerprint: "clip-multitag-both",
            tags: ["提示词", "代码审查"]
        ))
        let onlyPrompt = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Prompt only"),
            contentFingerprint: "clip-multitag-prompt",
            tags: ["提示词"]
        ))
        let onlyReview = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Review only"),
            contentFingerprint: "clip-multitag-review",
            tags: ["代码审查"]
        ))

        await store.reload()
        XCTAssertEqual(Set(store.availableTagCounts), [AssetTagCount(tag: "代码审查", count: 2), AssetTagCount(tag: "提示词", count: 2)])

        // Multi-select toggles accumulate and match via AND intersection.
        store.toggleTagFilter("提示词")
        await store.reload()
        XCTAssertEqual(store.selectedTags, ["提示词"])
        XCTAssertEqual(store.selectedTag, "提示词")
        XCTAssertEqual(Set(store.items.map(\.id)), [both.id, onlyPrompt.id])

        store.toggleTagFilter("代码审查")
        await store.reload()
        XCTAssertEqual(store.selectedTags, ["提示词", "代码审查"])
        XCTAssertEqual(store.items.map(\.id), [both.id])

        // Removing one tag widens back to the remaining tag.
        store.removeSelectedTag("提示词")
        await store.reload()
        XCTAssertEqual(store.selectedTags, ["代码审查"])
        XCTAssertEqual(Set(store.items.map(\.id)), [both.id, onlyReview.id])

        // Clearing tags restores full history while keeping tag cloud counts intact.
        store.clearSelectedTags()
        await store.reload()
        XCTAssertTrue(store.selectedTags.isEmpty)
        XCTAssertEqual(store.items.count, 3)

        // Removing the sole tag from all items prunes it from active selection on reload.
        await store.addTag("临时", to: both)
        store.toggleTagFilter("临时")
        await store.reload()
        XCTAssertEqual(store.items.map(\.id), [both.id])
        await store.removeTag("临时", from: both)
        XCTAssertTrue(store.selectedTags.isEmpty)
        XCTAssertEqual(store.items.count, 3)
    }
}
