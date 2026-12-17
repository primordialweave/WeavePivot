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

    func makeTinyPDFData() throws -> Data {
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

    func makeTinyPNGData(width: Int, height: Int) throws -> Data {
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
        XCTAssertEqual(version, SQLiteAssetRepository.currentSchemaVersion)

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

    func testSnapshotPasteboardItemSkipsLowerPriorityAndPolicyDisabledRepresentations() throws {
        final class CountingPasteboardItem: PasteboardItemInspecting {
            let availableTypes: [String]
            let storage: [String: Data]
            private(set) var requestedTypes: [String] = []

            init(availableTypes: [String], storage: [String: Data]) {
                self.availableTypes = availableTypes
                self.storage = storage
            }

            func data(forType typeIdentifier: String) -> Data? {
                requestedTypes.append(typeIdentifier)
                return storage[typeIdentifier]
            }
        }

        // Valid 1x1 PNG bytes.
        let pngData = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="))
        let hugeFakeTIFF = Data(repeating: 0xAA, count: 4 * 1024 * 1024)

        let allEnabledPolicy = ClipboardCapturePolicy()

        // 1. Valid higher-priority PNG must stop immediately without ever materializing lower-priority TIFF or text.
        let multiImage = CountingPasteboardItem(
            availableTypes: ["public.png", "public.tiff", "public.utf8-plain-text"],
            storage: [
                "public.png": pngData,
                "public.tiff": hugeFakeTIFF,
                "public.utf8-plain-text": Data("fallback".utf8)
            ]
        )
        let snap1 = PasteboardBroker.snapshotPasteboardItem(
            multiImage,
            capturePolicy: allEnabledPolicy,
            maxPayloadBytes: 10 * 1024 * 1024,
            preservesBrowserHTML: false
        )
        XCTAssertEqual(multiImage.requestedTypes, ["public.png"], "Must not materialize TIFF or text once PNG succeeds")
        let outcomes1 = PasteboardBroker.parseCapturedSnapshots(
            items: [snap1],
            maxPayloadBytes: 10 * 1024 * 1024,
            preservesBrowserHTML: false,
            capturePolicy: allEnabledPolicy,
            sensitiveFilter: SensitiveContentFilter(isEnabled: false)
        )
        if case .payload(let parsed)? = outcomes1.first {
            XCTAssertEqual(parsed.kind, .image)
            XCTAssertEqual(parsed.contentType, "public.png")
        } else {
            XCTFail("Expected parsed PNG payload")
        }

        // 2. Policy-disabled image kind must materialize ZERO representations and reject as `.filteredByPolicy`.
        let disabledImage = CountingPasteboardItem(
            availableTypes: ["public.png", "public.tiff"],
            storage: ["public.png": pngData, "public.tiff": hugeFakeTIFF]
        )
        var noImagesPolicy = ClipboardCapturePolicy()
        noImagesPolicy.captureImages = false
        let snap2 = PasteboardBroker.snapshotPasteboardItem(
            disabledImage,
            capturePolicy: noImagesPolicy,
            maxPayloadBytes: 10 * 1024 * 1024,
            preservesBrowserHTML: false
        )
        XCTAssertTrue(disabledImage.requestedTypes.isEmpty, "Disabled image policy must make zero data(forType:) calls")
        let outcomes2 = PasteboardBroker.parseCapturedSnapshots(
            items: [snap2],
            maxPayloadBytes: 10 * 1024 * 1024,
            preservesBrowserHTML: false,
            capturePolicy: noImagesPolicy,
            sensitiveFilter: SensitiveContentFilter(isEnabled: false)
        )
        XCTAssertEqual(outcomes2, [.rejected(.filteredByPolicy)])

        // 3. Concealed sensitive pasteboard marker must materialize ZERO representations.
        let concealed = CountingPasteboardItem(
            availableTypes: ["org.nspasteboard.ConcealedType", "public.utf8-plain-text"],
            storage: ["public.utf8-plain-text": Data("secret-password".utf8)]
        )
        let snap3 = PasteboardBroker.snapshotPasteboardItem(
            concealed,
            capturePolicy: allEnabledPolicy,
            maxPayloadBytes: 10 * 1024 * 1024,
            preservesBrowserHTML: false
        )
        XCTAssertTrue(concealed.requestedTypes.isEmpty, "Concealed pasteboard items must never materialize bytes")
        let outcomes3 = PasteboardBroker.parseCapturedSnapshots(
            items: [snap3],
            maxPayloadBytes: 10 * 1024 * 1024,
            preservesBrowserHTML: false,
            capturePolicy: allEnabledPolicy,
            sensitiveFilter: SensitiveContentFilter(isEnabled: false)
        )
        XCTAssertEqual(outcomes3, [.rejected(.sensitiveMarker)])
    }

    @MainActor
    func testClipboardIsInDeskTracksCollectedStateAndDeskRemovalPreservesCaptureThumbnail() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let deskStore = DeskStore(repository: repo, taskEngine: TaskEngine(), thumbnailService: ThumbnailService(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let clipboardStore = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: board),
            settings: .defaults,
            deskRepository: repo
        )

        let pngData = try makeTinyPNGData(width: 24, height: 24)
        let published = try await repo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory, .captureHistory, .deskResident],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "shared-capture-desk-thumb",
                    byteCount: Int64(pngData.count)
                ),
                title: "Shot.png",
                searchText: "Shot.png",
                blobData: pngData
            )
        ])
        let asset = try XCTUnwrap(published.first)
        await clipboardStore.reload()
        await deskStore.reload()

        // 1. Clipboard immediately reports collected state for an asset present in Desk.
        XCTAssertTrue(clipboardStore.isInDesk(asset))

        // 2. Seed thumbnail in DeskStore (shared by Captures sidebar), then remove from Desk ONLY.
        let thumb = NSImage(size: NSSize(width: 24, height: 24))
        deskStore.seedThumbnail(for: asset.id, image: thumb)
        await deskStore.removeAssets(ids: [asset.id])
        await clipboardStore.reload()

        // Asset leaves Desk, remains in Capture history AND Clipboard history, and its sidebar thumbnail stays intact.
        XCTAssertFalse(deskStore.items.contains(where: { $0.id == asset.id }))
        XCTAssertTrue(deskStore.captureItems.contains(where: { $0.id == asset.id }))
        XCTAssertTrue(clipboardStore.items.contains(where: { $0.id == asset.id }))
        XCTAssertNotNil(deskStore.thumbnails[asset.id], "Removing from Desk must not wipe Capture sidebar thumbnail")
        if let updatedClip = clipboardStore.items.first(where: { $0.id == asset.id }) {
            XCTAssertFalse(clipboardStore.isInDesk(updatedClip))
            await clipboardStore.promoteToDesk(updatedClip)
            if let recollected = clipboardStore.items.first(where: { $0.id == asset.id }) {
                XCTAssertTrue(clipboardStore.isInDesk(recollected))
            } else {
                XCTFail("Expected asset to remain in Clipboard after promoteToDesk")
            }
        }
        await repo.close()
    }
}
