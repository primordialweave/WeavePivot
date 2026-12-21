import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine

private final class MockOfflineTranslationService: OfflineTranslationProviding, @unchecked Sendable {
    private let lock = NSLock()
    var recordedInputs: [(text: String, source: String?, target: String?, mode: OfflineTranslationOutputMode)] = []
    var simulatedOutcome: ((String, String?, String?, OfflineTranslationOutputMode) -> OfflineTranslationOutcome)?

    func supportedLanguageCodes() async -> [String] {
        ["en", "zh-Hans", "zh-Hant", "ja", "ko", "fr", "de", "es"]
    }

    func inferLanguagePair(
        for text: String,
        preferredTargetCode: String?,
        systemPreferredLanguages: [String]
    ) -> (sourceCode: String, targetCode: String) {
        LiveOfflineTranslationService().inferLanguagePair(
            for: text,
            preferredTargetCode: preferredTargetCode,
            systemPreferredLanguages: systemPreferredLanguages
        )
    }

    func translateStrictlyOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome {
        lock.withLock {
            recordedInputs.append((text, sourceCode, targetCode, outputMode))
        }
        if let simulatedOutcome {
            return simulatedOutcome(text, sourceCode, targetCode, outputMode)
        }
        let pair = inferLanguagePair(for: text, preferredTargetCode: targetCode)
        let resolvedSource = sourceCode ?? pair.sourceCode
        let resolvedTarget = targetCode ?? pair.targetCode
        let rawTranslated = "[\(resolvedSource)->\(resolvedTarget)] \(text)"
        let formatted = OfflineTranslationFormatter.format(
            source: text,
            translated: rawTranslated,
            mode: outputMode
        )
        return .translated(text: formatted, sourceCode: resolvedSource, targetCode: resolvedTarget)
    }

    func translateBatchStrictlyOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome] {
        var results: [OfflineTranslationOutcome] = []
        for item in texts {
            results.append(await translateStrictlyOffline(item, sourceCode: sourceCode, targetCode: targetCode, outputMode: .translatedOnly))
        }
        return results
    }
}

private final class StaticTextOCRService: TextRecognizing, @unchecked Sendable {
    let text: String
    init(text: String) { self.text = text }
    func recognizeText(in image: CGImage, languages: [String]) async throws -> String { text }
}

final class OfflineTranslationAndFlowTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-translate-p0-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return dir
    }

    private func makeTinyPNGData() throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 16,
            height: 16,
            bitsPerComponent: 8,
            bytesPerRow: 16 * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "OfflineTranslationAndFlowTests", code: 1)
        }
        ctx.setFillColor(CGColor(red: 0.25, green: 0.65, blue: 0.55, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        guard let cg = ctx.makeImage() else {
            throw NSError(domain: "OfflineTranslationAndFlowTests", code: 2)
        }
        let mutable = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutable as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "OfflineTranslationAndFlowTests", code: 3)
        }
        CGImageDestinationAddImage(dest, cg, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "OfflineTranslationAndFlowTests", code: 4)
        }
        return mutable as Data
    }

    // MARK: - Shared OfflineTranslationService Inference & Formatting

    func testMultiLanguageInferenceRespectsScriptsAndPreferredTargets() {
        let service = LiveOfflineTranslationService()

        let zhPair = service.inferLanguagePair(for: "青玉织枢离线截图工作台", preferredTargetCode: nil, systemPreferredLanguages: ["zh-Hans-CN"])
        XCTAssertEqual(zhPair.sourceCode, "zh-Hans")
        XCTAssertEqual(zhPair.targetCode, "en")

        let enPair = service.inferLanguagePair(for: "WeavePivot offline capture studio", preferredTargetCode: nil, systemPreferredLanguages: ["en-US"])
        XCTAssertEqual(enPair.sourceCode, "en")
        XCTAssertEqual(enPair.targetCode, "zh-Hans")

        let jaPair = service.inferLanguagePair(for: "こんにちは、オフライン翻訳テストです。", preferredTargetCode: nil, systemPreferredLanguages: ["zh-Hans-CN"])
        XCTAssertEqual(jaPair.sourceCode, "ja")
        XCTAssertEqual(jaPair.targetCode, "zh-Hans")

        let jaToEn = service.inferLanguagePair(for: "こんにちは、オフライン翻訳テストです。", preferredTargetCode: nil, systemPreferredLanguages: ["en-US"])
        XCTAssertEqual(jaToEn.sourceCode, "ja")
        XCTAssertEqual(jaToEn.targetCode, "en")

        let koPair = service.inferLanguagePair(for: "안녕하세요, 오프라인 번역 테스트입니다.", preferredTargetCode: "en", systemPreferredLanguages: ["zh-Hans-CN"])
        XCTAssertEqual(koPair.sourceCode, "ko")
        XCTAssertEqual(koPair.targetCode, "en")

        let frPair = service.inferLanguagePair(
            for: "Bonjour tout le monde, ceci est un test de traduction hors ligne.",
            preferredTargetCode: "zh-Hans",
            systemPreferredLanguages: ["en-US"]
        )
        XCTAssertEqual(frPair.sourceCode, "fr")
        XCTAssertEqual(frPair.targetCode, "zh-Hans")

        // Explicit preferred target equal to detected source must flip rather than producing same-language pair.
        let flipped = service.inferLanguagePair(for: "WeavePivot offline capture studio", preferredTargetCode: "en", systemPreferredLanguages: ["en-US"])
        XCTAssertEqual(flipped.sourceCode, "en")
        XCTAssertEqual(flipped.targetCode, "zh-Hans")
    }

    func testFormatterNormalizationAndEmptyGuards() async {
        XCTAssertEqual(OfflineTranslationFormatter.normalizedCode("zh-CN"), "zh-Hans")
        XCTAssertEqual(OfflineTranslationFormatter.normalizedCode("zh-TW"), "zh-Hant")
        XCTAssertEqual(OfflineTranslationFormatter.normalizedCode("en-US"), "en")
        XCTAssertNil(OfflineTranslationFormatter.normalizedCode("auto"))
        XCTAssertNil(OfflineTranslationFormatter.normalizedCode("   "))

        XCTAssertEqual(
            OfflineTranslationFormatter.format(source: "Hello", translated: "你好", mode: .translatedOnly),
            "你好"
        )
        XCTAssertEqual(
            OfflineTranslationFormatter.format(source: "Hello", translated: "你好", mode: .bilingual),
            "Hello\n\n你好"
        )

        let live = LiveOfflineTranslationService()
        let empty = await live.translateStrictlyOffline("  \n ", sourceCode: nil, targetCode: nil, outputMode: .translatedOnly)
        if case .failed = empty {
            // expected
        } else {
            XCTFail("Expected .failed for blank input, got \(empty)")
        }

        let same = await live.translateStrictlyOffline("Hello world", sourceCode: "en", targetCode: "en", outputMode: .translatedOnly)
        XCTAssertEqual(same, .unsupportedLanguagePair(sourceCode: "en", targetCode: "en"))
    }

    // MARK: - Flow `.translateText` Operator, Recipe, Validation & Prompt Synthesis

    @MainActor
    func testFlowTranslateTextStepSupportsBilingualMistShieldAndSkipPolicy() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let blobs = try ManagedBlobStore(mode: .persistent(rootURL: dir.appendingPathComponent("blobs", isDirectory: true)))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dir.appendingPathComponent("desk.sqlite")), blobStore: blobs)
        let store = WorkflowPersistenceStore(mode: .persistent(fileURL: dir.appendingPathComponent("workflows.json")))
        let engine = TaskEngine()
        var copiedTexts: [String] = []

        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: store,
            taskEngine: engine,
            ocrService: StaticTextOCRService(text: "Hello from screenshot"),
            onWritePasteboardText: { copiedTexts.append($0) }
        )
        let mock = MockOfflineTranslationService()
        orchestrator.translationService = mock

        // 1. Built-in `ocrTranslateCopy` recipe validates cleanly and executes Image -> OCR -> Clean -> Translate -> Deliver.
        let recipe = FlowRecipeID.ocrTranslateCopy.instantiateWorkflow(name: "OCR Translate")
        XCTAssertTrue(WorkflowValidator.validate(recipe).isEmpty)
        orchestrator.saveWorkflow(recipe)

        let png = try makeTinyPNGData()
        let blobID = UUID()
        let imgAsset = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "img-fp-1",
            byteCount: Int64(png.count)
        )
        _ = try await repo.publishManagedAssets([
            SQLiteAssetRepository.ManagedAssetDraft(asset: imgAsset, title: "shot", searchText: "shot", blobData: png)
        ])

        let recipeResult = await orchestrator.runWorkflowRequest(
            id: recipe.id,
            assetScopes: [imgAsset.id: .deskResident],
            orderedAssetIDs: [imgAsset.id]
        )
        XCTAssertEqual(recipeResult.record?.state, .succeeded)
        XCTAssertEqual(copiedTexts.last, "[en->zh-Hans] Hello from screenshot")
        XCTAssertEqual(recipeResult.committedAssets.count, 1)

        // 2. Bilingual mode produces paired source + translation text and `-bilingual` stem.
        let bilingualFlow = SerialWorkflowDefinition(
            name: "Bilingual Text Flow",
            steps: [
                WorkflowStep(kind: .translateText(sourceLanguage: "en", targetLanguage: "zh-Hans", outputMode: .bilingual)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
            ]
        )
        orchestrator.saveWorkflow(bilingualFlow)
        let bilingualResult = await orchestrator.runWorkflowRequest(id: bilingualFlow.id, inlineText: "Local first privacy")
        XCTAssertEqual(bilingualResult.record?.state, .succeeded)
        XCTAssertEqual(copiedTexts.last, "Local first privacy\n\n[en->zh-Hans] Local first privacy")

        // 3. Mist Shield hard-blocks `.translateText`.
        orchestrator.isMistShieldActive = { true }
        let blocked = await orchestrator.runWorkflowRequest(id: bilingualFlow.id, inlineText: "Secret phrase")
        XCTAssertEqual(blocked.record?.state, .failed)
        orchestrator.isMistShieldActive = { false }

        // 4. Missing language pack respects `.skipFailedItems` isolation.
        mock.simulatedOutcome = { text, _, _, _ in
            if text.contains("MISSING") {
                return .languagePackNotInstalled(sourceCode: "ja", targetCode: "zh-Hans")
            }
            return .translated(text: "OK:\(text)", sourceCode: "en", targetCode: "zh-Hans")
        }
        let skipFlow = SerialWorkflowDefinition(
            name: "Skip Missing Pack",
            steps: [
                WorkflowStep(kind: .translateText(sourceLanguage: "auto", targetLanguage: "zh-Hans", outputMode: .translatedOnly)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: false, exportDirectoryPath: nil))
            ],
            itemErrorPolicy: .skipFailedItems
        )
        orchestrator.saveWorkflow(skipFlow)
        let okAsset = WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("Good line"), plainText: "Good line", contentFingerprint: "fp-ok", byteCount: 9)
        let failAsset = WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("MISSING pack"), plainText: "MISSING pack", contentFingerprint: "fp-miss", byteCount: 12)
        _ = try await repo.publishManagedAssets([
            SQLiteAssetRepository.ManagedAssetDraft(asset: okAsset, title: "ok", searchText: "Good line", blobData: nil),
            SQLiteAssetRepository.ManagedAssetDraft(asset: failAsset, title: "miss", searchText: "MISSING pack", blobData: nil)
        ])
        let skipResult = await orchestrator.runWorkflowRequest(
            id: skipFlow.id,
            assetScopes: [okAsset.id: .deskResident, failAsset.id: .deskResident],
            orderedAssetIDs: [okAsset.id, failAsset.id]
        )
        XCTAssertEqual(skipResult.record?.state, .succeeded)
        XCTAssertEqual(skipResult.record?.skippedItemCount, 1)
        XCTAssertEqual(copiedTexts.last, "OK:Good line")
    }

    func testWorkflowValidationExportCapabilityAndPromptSynthesisForTranslateText() async throws {
        // Same explicit source & target fails validation cleanly.
        let invalidWF = SerialWorkflowDefinition(
            name: "Invalid Translate",
            steps: [
                WorkflowStep(kind: .translateText(sourceLanguage: "en", targetLanguage: "en", outputMode: .translatedOnly)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: false, exportDirectoryPath: nil))
            ]
        )
        let issues = WorkflowValidator.validate(invalidWF)
        XCTAssertTrue(issues.contains { issue in
            if case .invalidTranslationLanguages = issue { return true }
            return false
        })

        // `.weaveflow` export summary declares `localTranslation` capability.
        let validWF = FlowRecipeID.ocrTranslateCopy.instantiateWorkflow(name: "Export Translate")
        let exportDoc = WeaveFlowExportDocument(workflow: validWF)
        XCTAssertTrue(exportDoc.declaredCapabilities.contains(PluginCapability.localTranslation.rawValue))
        XCTAssertTrue(exportDoc.declaredCapabilities.contains(PluginCapability.localVision.rawValue))

        // Prompt-to-Flow deterministic compilation recognizes Chinese & English translation prompts.
        let compiledZH = await FlowPromptToWorkflowCompiler.compile(
            prompt: "截图识字并双语翻译成英文",
            aiService: FlowOnDeviceAIService(),
            onDeviceAIEnabled: false
        )
        XCTAssertTrue(compiledZH.isValid)
        XCTAssertTrue(compiledZH.workflow.steps.contains { $0.kind.template == .ocrExtract })
        let translateStep = compiledZH.workflow.steps.first { $0.kind.template == .translateText }
        XCTAssertNotNil(translateStep)
        if case .translateText(_, let target, let mode, _) = translateStep?.kind {
            XCTAssertEqual(target, "en")
            XCTAssertEqual(mode, .bilingual)
        } else {
            XCTFail("Expected .translateText step")
        }
    }

    // MARK: - P1 In-Place Image Block Translation, Paragraph Merging & Backdrop Sampling

    func testImageBackdropSamplerDistinguishesDarkAndLightRegions() throws {
        func makeSolidCGImage(r: CGFloat, g: CGFloat, b: CGFloat) throws -> CGImage {
            let cs = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: 64,
                height: 64,
                bitsPerComponent: 8,
                bytesPerRow: 64 * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ) else {
                throw NSError(domain: "OfflineTranslationAndFlowTests", code: 10)
            }
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            return try XCTUnwrap(ctx.makeImage())
        }

        let darkImg = try makeSolidCGImage(r: 0.08, g: 0.11, b: 0.14)
        let darkSampler = try XCTUnwrap(ImageBackdropSampler(image: darkImg))
        let darkRGBA = try XCTUnwrap(darkSampler.sampleBackdrop(around: CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.1)))
        XCTAssertLessThan(darkRGBA.relativeLuminance, 0.2)
        XCTAssertTrue(ImageOCRTextBlock(text: "Dark", normalizedRect: CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.1), backgroundRGBA: darkRGBA).isDarkBackground)

        let lightImg = try makeSolidCGImage(r: 0.94, g: 0.96, b: 0.95)
        let lightSampler = try XCTUnwrap(ImageBackdropSampler(image: lightImg))
        let lightRGBA = try XCTUnwrap(lightSampler.sampleBackdrop(around: CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.1)))
        XCTAssertGreaterThan(lightRGBA.relativeLuminance, 0.75)
        XCTAssertFalse(ImageOCRTextBlock(text: "Light", normalizedRect: CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.1), backgroundRGBA: lightRGBA).isDarkBackground)
    }

    func testImageBlockParagraphMergingAndBatchedInPlaceTranslation() async throws {
        let darkBG = WeaveRGBA(hex: 0x151B1E)
        let rawBlocks: [ImageOCRTextBlock] = [
            // Two tightly stacked left-aligned paragraph lines -> should merge into 1 coherent block.
            ImageOCRTextBlock(text: "Local first privacy keeps", normalizedRect: CGRect(x: 0.10, y: 0.10, width: 0.42, height: 0.04), backgroundRGBA: darkBG),
            ImageOCRTextBlock(text: "all screenshots on device.", normalizedRect: CGRect(x: 0.10, y: 0.15, width: 0.40, height: 0.04), backgroundRGBA: darkBG),
            // Separate right-hand column -> must NOT merge with left column.
            ImageOCRTextBlock(text: "Settings", normalizedRect: CGRect(x: 0.70, y: 0.10, width: 0.16, height: 0.04), backgroundRGBA: darkBG),
            // Distant footer line -> must NOT merge with top paragraph.
            ImageOCRTextBlock(text: "Version 0.3", normalizedRect: CGRect(x: 0.10, y: 0.85, width: 0.22, height: 0.04), backgroundRGBA: darkBG)
        ]

        let merged = ImageBlockTranslationEngine.mergeAdjacentParagraphLines(rawBlocks)
        XCTAssertEqual(merged.count, 3)
        XCTAssertTrue(merged[0].text.contains("Local first privacy keeps"))
        XCTAssertTrue(merged[0].text.contains("all screenshots on device."))
        XCTAssertEqual(merged[0].normalizedRect.minY, 0.10, accuracy: 0.001)
        XCTAssertEqual(merged[0].normalizedRect.maxY, 0.19, accuracy: 0.001)

        // End-to-end batched in-place translation preserves rects & dark-background polarity.
        let mock = MockOfflineTranslationService()
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let cg = try XCTUnwrap(ctx.makeImage())
        let outcome = await ImageBlockTranslationEngine.translateImage(
            cg,
            sourceCode: "en",
            targetCode: "zh-Hans",
            blockDetector: { _ in merged },
            service: mock
        )
        guard case .translated(let translatedBlocks, let src, let dst) = outcome else {
            return XCTFail("Expected .translated outcome, got \(outcome)")
        }
        XCTAssertEqual(src, "en")
        XCTAssertEqual(dst, "zh-Hans")
        XCTAssertEqual(translatedBlocks.count, 3)
        XCTAssertTrue(translatedBlocks[0].isDarkBackground)
        XCTAssertEqual(translatedBlocks[0].normalizedRect, merged[0].normalizedRect)
        XCTAssertTrue(translatedBlocks[0].translatedText.hasPrefix("[en->zh-Hans]"))

        // Missing pack propagates cleanly without crashing.
        mock.simulatedOutcome = { _, _, _, _ in .languagePackNotInstalled(sourceCode: "en", targetCode: "zh-Hans") }
        let missing = await ImageBlockTranslationEngine.translateBlocks(merged, sourceCode: "en", targetCode: "zh-Hans", service: mock)
        XCTAssertEqual(missing, .languagePackNotInstalled(sourceCode: "en", targetCode: "zh-Hans"))

        // Empty block list returns `.noTextDetected`.
        let empty = await ImageBlockTranslationEngine.translateBlocks([], service: mock)
        XCTAssertEqual(empty, .noTextDetected)
    }

    func testLocalizedLanguagePairDisplayUsesChineseAndEnglishNames() {
        let zhLabel = OfflineTranslationFormatter.pairDisplayLabel(
            source: "en",
            target: "zh-Hans",
            localize: { $0 == "capture.action.copy" ? "复制" : $0 }
        )
        XCTAssertEqual(zhLabel, "英语 → 简体中文")

        let enLabel = OfflineTranslationFormatter.pairDisplayLabel(
            source: "en",
            target: "zh-Hans",
            localize: { $0 == "capture.action.copy" ? "Copy" : $0 }
        )
        XCTAssertEqual(enLabel, "English → Simplified Chinese")

        let jaZhLabel = OfflineTranslationFormatter.pairDisplayLabel(
            source: "ja",
            target: "zh-Hant",
            localize: { $0 == "capture.action.copy" ? "复制" : $0 }
        )
        XCTAssertEqual(jaZhLabel, "日语 → 繁体中文")
    }
}
