import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

extension WorkflowOrchestrator {
    // MARK: - Step Runners (Sendable Static Helpers with Bounded Concurrency & Per-Item Error Isolation)

    static func executeStepWithTimeout(
        step: WorkflowStep,
        items: [WorkflowPipelineItem],
        expressionContext: WorkflowExpressionContext,
        deferDeskDelivery: Bool,
        itemErrorPolicy: WorkflowItemErrorPolicy,
        pluginStepsSnapshot: [RegisteredPluginFlowStep],
        tempManager: FlowTempArtifactManager,
        repository: SQLiteAssetRepository,
        ocrService: any TextRecognizing,
        imageConverter: ImageConversionService,
        zipService: SafeZipArchiveService,
        captureOperatorProvider: (any CaptureFlowOperatorProviding)?,
        pluginStepExecutor: (@Sendable (String, String, [PluginFlowItem], [String: PluginSettingValue]) async throws -> [PluginFlowItem])?,
        runtimeContext: WorkflowStepRuntimeContext
    ) async throws -> WorkflowStepExecutionResult {
        let timeoutNanos = UInt64(max(1.0, min(300.0, step.timeoutSeconds)) * 1_000_000_000)
        return try await withThrowingTaskGroup(of: WorkflowStepExecutionResult.self) { group in
            group.addTask {
                try await runSingleStep(
                    step: step,
                    items: items,
                    expressionContext: expressionContext,
                    depth: 0,
                    deferDeskDelivery: deferDeskDelivery,
                    itemErrorPolicy: itemErrorPolicy,
                    pluginStepsSnapshot: pluginStepsSnapshot,
                    tempManager: tempManager,
                    repository: repository,
                    ocrService: ocrService,
                    imageConverter: imageConverter,
                    zipService: zipService,
                    captureOperatorProvider: captureOperatorProvider,
                    pluginStepExecutor: pluginStepExecutor,
                    runtimeContext: runtimeContext
                )
            }
            group.addTask {
                try await Task.sleep(nanoseconds: timeoutNanos)
                throw WorkflowExecutionError.stepTimedOut(seconds: step.timeoutSeconds)
            }
            guard let first = try await group.next() else {
                throw CancellationError()
            }
            group.cancelAll()
            return first
        }
    }

    /// Bounded concurrent per-item execution preserving input order and honoring `itemErrorPolicy` (`FLOW-P1-03`).
    private static func mapPerItemConcurrently(
        _ items: [WorkflowPipelineItem],
        itemErrorPolicy: WorkflowItemErrorPolicy,
        transform: @escaping @Sendable (WorkflowPipelineItem) async throws -> [WorkflowPipelineItem]
    ) async throws -> (outputs: [WorkflowPipelineItem], skippedCount: Int) {
        if items.count <= 1 {
            guard let single = items.first else { return ([], 0) }
            let out = try await transform(single)
            return (out, 0)
        }
        let maxConcurrency = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount))
        var orderedResults: [Int: [WorkflowPipelineItem]] = [:]
        var skipped = 0
        var firstError: (any Error)?

        try await withThrowingTaskGroup(of: (Int, Result<[WorkflowPipelineItem], any Error>).self) { group in
            var nextIndex = 0
            func enqueueNext() {
                guard nextIndex < items.count else { return }
                let idx = nextIndex
                let item = items[idx]
                nextIndex += 1
                group.addTask {
                    try Task.checkCancellation()
                    do {
                        let out = try await transform(item)
                        return (idx, .success(out))
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        return (idx, .failure(error))
                    }
                }
            }

            for _ in 0..<min(maxConcurrency, items.count) {
                enqueueNext()
            }

            while let (idx, res) = try await group.next() {
                switch res {
                case .success(let produced):
                    orderedResults[idx] = produced
                case .failure(let err):
                    if itemErrorPolicy == .skipFailedItems {
                        skipped += 1
                        if firstError == nil { firstError = err }
                    } else {
                        group.cancelAll()
                        throw err
                    }
                }
                enqueueNext()
            }
        }

        let flattened = (0..<items.count).flatMap { orderedResults[$0] ?? [] }
        if flattened.isEmpty, let firstError {
            throw firstError
        }
        return (flattened, skipped)
    }

    private static func runSubChain(
        steps: [WorkflowStep],
        items: [WorkflowPipelineItem],
        expressionContext: WorkflowExpressionContext,
        depth: Int,
        deferDeskDelivery: Bool,
        itemErrorPolicy: WorkflowItemErrorPolicy,
        pluginStepsSnapshot: [RegisteredPluginFlowStep],
        tempManager: FlowTempArtifactManager,
        repository: SQLiteAssetRepository,
        ocrService: any TextRecognizing,
        imageConverter: ImageConversionService,
        zipService: SafeZipArchiveService,
        captureOperatorProvider: (any CaptureFlowOperatorProviding)?,
        pluginStepExecutor: (@Sendable (String, String, [PluginFlowItem], [String: PluginSettingValue]) async throws -> [PluginFlowItem])?,
        runtimeContext: WorkflowStepRuntimeContext
    ) async throws -> WorkflowStepExecutionResult {
        let enabled = steps.filter(\.isEnabled)
        guard !enabled.isEmpty else {
            return WorkflowStepExecutionResult(items: items)
        }
        var currentItems = items
        var committedAssets: [WeaveAsset] = []
        var pendingDeskItems: [WorkflowPipelineItem] = []
        var pendingExports: [PendingExportDelivery] = []
        var publishedExportURLs: [URL] = []
        var copiedTexts: [String] = []
        var skipped = 0
        var localContext = expressionContext

        for subStep in enabled {
            try Task.checkCancellation()
            let res = try await runSingleStep(
                step: subStep,
                items: currentItems,
                expressionContext: localContext,
                depth: depth,
                deferDeskDelivery: deferDeskDelivery,
                itemErrorPolicy: itemErrorPolicy,
                pluginStepsSnapshot: pluginStepsSnapshot,
                tempManager: tempManager,
                repository: repository,
                ocrService: ocrService,
                imageConverter: imageConverter,
                zipService: zipService,
                captureOperatorProvider: captureOperatorProvider,
                pluginStepExecutor: pluginStepExecutor,
                runtimeContext: runtimeContext
            )
            currentItems = res.items
            committedAssets.append(contentsOf: res.committedAssets)
            pendingDeskItems.append(contentsOf: res.pendingDeskItems)
            pendingExports.append(contentsOf: res.pendingExports)
            publishedExportURLs.append(contentsOf: res.publishedExportURLs)
            if let text = res.copiedText, !text.isEmpty {
                copiedTexts.append(text)
            }
            skipped += res.skippedItemCount
            if let first = currentItems.first {
                localContext.originalStem = first.stem
                localContext.fileExtension = first.fileExtension
                if let app = first.metadata["sourceApp"] {
                    localContext.sourceApp = app
                }
            }
        }

        return WorkflowStepExecutionResult(
            items: currentItems,
            committedAssets: committedAssets,
            pendingDeskItems: pendingDeskItems,
            pendingExports: pendingExports,
            publishedExportURLs: publishedExportURLs,
            copiedText: copiedTexts.isEmpty ? nil : copiedTexts.joined(separator: "\n\n"),
            skippedItemCount: skipped
        )
    }

    private static func evaluateCondition(
        _ condition: WorkflowCondition,
        item: WorkflowPipelineItem,
        batchCount: Int,
        expressionContext: WorkflowExpressionContext
    ) -> Bool {
        switch condition {
        case .assetKindIs(let kind):
            return item.kind == kind
        case .byteSizeAtLeastKB(let kb):
            return item.byteCount >= kb * 1024
        case .byteSizeAtMostKB(let kb):
            return item.byteCount <= kb * 1024
        case .imageWidthAtLeast(let minWidth):
            guard item.kind == .image, let dims = imagePixelDimensions(for: item) else { return false }
            return dims.width >= minWidth
        case .imageHeightAtLeast(let minHeight):
            guard item.kind == .image, let dims = imagePixelDimensions(for: item) else { return false }
            return dims.height >= minHeight
        case .filenameMatchesRegex(let rawPattern):
            let resolved = WorkflowExpressionEvaluator.evaluate(rawPattern, context: expressionContext)
            let trimmed = resolved.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 120,
                  let regex = try? NSRegularExpression(pattern: trimmed) else {
                return false
            }
            let fullName = item.fileExtension.isEmpty ? item.stem : "\(item.stem).\(item.fileExtension)"
            let range = NSRange(fullName.startIndex..., in: fullName)
            return regex.firstMatch(in: fullName, range: range) != nil
        case .textContainsKeyword(let rawKeyword, let caseSensitive):
            let resolved = WorkflowExpressionEvaluator.evaluate(rawKeyword, context: expressionContext)
            let needle = resolved.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !needle.isEmpty else { return false }
            let haystack: String
            if let text = item.text {
                haystack = text
            } else if item.kind == .text, let raw = try? item.readData() {
                haystack = String(decoding: raw, as: UTF8.self)
            } else {
                return false
            }
            return caseSensitive
                ? haystack.contains(needle)
                : haystack.localizedCaseInsensitiveContains(needle)
        case .itemCountAtLeast(let count):
            return batchCount >= count
        }
    }

    private static func imagePixelDimensions(for item: WorkflowPipelineItem) -> (width: Int, height: Int)? {
        if let wStr = item.metadata["pixelWidth"], let hStr = item.metadata["pixelHeight"],
           let w = Int(wStr), let h = Int(hStr), w > 0, h > 0 {
            return (w, h)
        }
        let source: CGImageSource?
        if let fileURL = item.fileURL {
            source = CGImageSourceCreateWithURL(fileURL as CFURL, nil)
        } else if !item.data.isEmpty {
            source = CGImageSourceCreateWithData(item.data as CFData, nil)
        } else {
            source = nil
        }
        guard let source,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? NSNumber,
              let h = props[kCGImagePropertyPixelHeight] as? NSNumber else {
            return nil
        }
        return (w.intValue, h.intValue)
    }

    private static func runSingleStep(
        step: WorkflowStep,
        items: [WorkflowPipelineItem],
        expressionContext: WorkflowExpressionContext,
        depth: Int,
        deferDeskDelivery: Bool,
        itemErrorPolicy: WorkflowItemErrorPolicy,
        pluginStepsSnapshot: [RegisteredPluginFlowStep],
        tempManager: FlowTempArtifactManager,
        repository: SQLiteAssetRepository,
        ocrService: any TextRecognizing,
        imageConverter: ImageConversionService,
        zipService: SafeZipArchiveService,
        captureOperatorProvider: (any CaptureFlowOperatorProviding)?,
        pluginStepExecutor: (@Sendable (String, String, [PluginFlowItem], [String: PluginSettingValue]) async throws -> [PluginFlowItem])?,
        runtimeContext: WorkflowStepRuntimeContext
    ) async throws -> WorkflowStepExecutionResult {
        try Task.checkCancellation()
        if depth > 0 && step.kind.isControlFlow {
            throw WorkflowExecutionError.workflowInvalid
        }
        switch step.kind {
        case .filterItems(let allowedKinds, let minKB, let maxKB, let nameContains):
            let resolvedContains = WorkflowExpressionEvaluator.evaluate(nameContains, context: expressionContext)
            let needle = resolvedContains.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let filtered = items.filter { item in
                if !allowedKinds.isEmpty && !allowedKinds.contains(item.kind) {
                    return false
                }
                let bytes = item.byteCount
                if let minKB, bytes < minKB * 1024 { return false }
                if let maxKB, bytes > maxKB * 1024 { return false }
                if !needle.isEmpty {
                    let fullName = "\(item.stem).\(item.fileExtension)".lowercased()
                    if !fullName.contains(needle) { return false }
                }
                return true
            }
            guard !filtered.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.filterItems)
            }
            return WorkflowStepExecutionResult(items: filtered, skippedItemCount: items.count - filtered.count)

        case .conditionalBranch(let condition, let thenSteps, let elseSteps, let elsePassthrough):
            guard !items.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.conditionalBranch)
            }
            var matched: [WorkflowPipelineItem] = []
            var unmatched: [WorkflowPipelineItem] = []
            if condition.isBatchLevel {
                if let probe = items.first,
                   evaluateCondition(condition, item: probe, batchCount: items.count, expressionContext: expressionContext) {
                    matched = items
                } else {
                    unmatched = items
                }
            } else {
                for (offset, item) in items.enumerated() {
                    var itemCtx = expressionContext
                    itemCtx.itemIndex = offset + 1
                    itemCtx.originalStem = item.stem
                    itemCtx.fileExtension = item.fileExtension
                    if let app = item.metadata["sourceApp"] { itemCtx.sourceApp = app }
                    if evaluateCondition(condition, item: item, batchCount: items.count, expressionContext: itemCtx) {
                        matched.append(item)
                    } else {
                        unmatched.append(item)
                    }
                }
            }

            let thenResult: WorkflowStepExecutionResult
            if !matched.isEmpty {
                thenResult = try await runSubChain(
                    steps: thenSteps,
                    items: matched,
                    expressionContext: expressionContext,
                    depth: depth + 1,
                    deferDeskDelivery: deferDeskDelivery,
                    itemErrorPolicy: itemErrorPolicy,
                    pluginStepsSnapshot: pluginStepsSnapshot,
                    tempManager: tempManager,
                    repository: repository,
                    ocrService: ocrService,
                    imageConverter: imageConverter,
                    zipService: zipService,
                    captureOperatorProvider: captureOperatorProvider,
                    pluginStepExecutor: pluginStepExecutor,
                    runtimeContext: runtimeContext
                )
            } else {
                thenResult = WorkflowStepExecutionResult(items: [])
            }

            let elseResult: WorkflowStepExecutionResult
            let elseHasEnabled = elseSteps.contains(where: \.isEnabled)
            if !unmatched.isEmpty {
                if elseHasEnabled {
                    elseResult = try await runSubChain(
                        steps: elseSteps,
                        items: unmatched,
                        expressionContext: expressionContext,
                        depth: depth + 1,
                        deferDeskDelivery: deferDeskDelivery,
                        itemErrorPolicy: itemErrorPolicy,
                        pluginStepsSnapshot: pluginStepsSnapshot,
                        tempManager: tempManager,
                        repository: repository,
                        ocrService: ocrService,
                        imageConverter: imageConverter,
                        zipService: zipService,
                        captureOperatorProvider: captureOperatorProvider,
                        pluginStepExecutor: pluginStepExecutor,
                        runtimeContext: runtimeContext
                    )
                } else if elsePassthrough {
                    elseResult = WorkflowStepExecutionResult(items: unmatched)
                } else {
                    elseResult = WorkflowStepExecutionResult(items: [], skippedItemCount: unmatched.count)
                }
            } else {
                elseResult = WorkflowStepExecutionResult(items: [])
            }

            let mergedCopied = [thenResult.copiedText, elseResult.copiedText]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            return WorkflowStepExecutionResult(
                items: thenResult.items + elseResult.items,
                committedAssets: thenResult.committedAssets + elseResult.committedAssets,
                pendingDeskItems: thenResult.pendingDeskItems + elseResult.pendingDeskItems,
                pendingExports: thenResult.pendingExports + elseResult.pendingExports,
                publishedExportURLs: thenResult.publishedExportURLs + elseResult.publishedExportURLs,
                copiedText: mergedCopied.isEmpty ? nil : mergedCopied.joined(separator: "\n\n"),
                skippedItemCount: thenResult.skippedItemCount + elseResult.skippedItemCount,
                branchSummary: "A:\(matched.count) · B:\(unmatched.count)"
            )

        case .splitTee(let primarySteps, let secondarySteps):
            guard !items.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.splitTee)
            }
            let primaryEnabled = primarySteps.contains(where: \.isEnabled)
            let secondaryEnabled = secondarySteps.contains(where: \.isEnabled)
            async let primaryRun: WorkflowStepExecutionResult = primaryEnabled
                ? try runSubChain(
                    steps: primarySteps,
                    items: items,
                    expressionContext: expressionContext,
                    depth: depth + 1,
                    deferDeskDelivery: deferDeskDelivery,
                    itemErrorPolicy: itemErrorPolicy,
                    pluginStepsSnapshot: pluginStepsSnapshot,
                    tempManager: tempManager,
                    repository: repository,
                    ocrService: ocrService,
                    imageConverter: imageConverter,
                    zipService: zipService,
                    captureOperatorProvider: captureOperatorProvider,
                    pluginStepExecutor: pluginStepExecutor,
                    runtimeContext: runtimeContext
                )
                : WorkflowStepExecutionResult(items: [])

            async let secondaryRun: WorkflowStepExecutionResult = secondaryEnabled
                ? try runSubChain(
                    steps: secondarySteps,
                    items: items,
                    expressionContext: expressionContext,
                    depth: depth + 1,
                    deferDeskDelivery: deferDeskDelivery,
                    itemErrorPolicy: itemErrorPolicy,
                    pluginStepsSnapshot: pluginStepsSnapshot,
                    tempManager: tempManager,
                    repository: repository,
                    ocrService: ocrService,
                    imageConverter: imageConverter,
                    zipService: zipService,
                    captureOperatorProvider: captureOperatorProvider,
                    pluginStepExecutor: pluginStepExecutor,
                    runtimeContext: runtimeContext
                )
                : WorkflowStepExecutionResult(items: [])

            let (pRes, sRes) = try await (primaryRun, secondaryRun)
            let mergedCopied = [pRes.copiedText, sRes.copiedText]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            return WorkflowStepExecutionResult(
                items: pRes.items + sRes.items,
                committedAssets: pRes.committedAssets + sRes.committedAssets,
                pendingDeskItems: pRes.pendingDeskItems + sRes.pendingDeskItems,
                pendingExports: pRes.pendingExports + sRes.pendingExports,
                publishedExportURLs: pRes.publishedExportURLs + sRes.publishedExportURLs,
                copiedText: mergedCopied.isEmpty ? nil : mergedCopied.joined(separator: "\n\n"),
                skippedItemCount: pRes.skippedItemCount + sRes.skippedItemCount,
                branchSummary: "A:\(pRes.items.count) · B:\(sRes.items.count)"
            )

        case .ocrExtract(let languages, let cleanLineWraps):
            let imageItems = items.filter { $0.kind == .image }
            guard !imageItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.ocrExtract)
            }
            let langCodes = languages.map(\.rawValue)
            let (results, skipped) = try await mapPerItemConcurrently(imageItems, itemErrorPolicy: itemErrorPolicy) { item in
                let rawBytes = try item.readData()
                guard let source = CGImageSourceCreateWithData(rawBytes as CFData, nil),
                      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    throw WorkflowExecutionError.unreadableImageAsset
                }
                let rawText = try await ocrService.recognizeText(in: cgImage, languages: langCodes)
                let cleaned = cleanLineWraps ? OCRTextCleaner.clean(rawText) : rawText
                guard !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw WorkflowExecutionError.emptyTextOutput
                }
                return [WorkflowPipelineItem(
                    kind: .text,
                    data: Data(cleaned.utf8),
                    text: cleaned,
                    stem: "\(item.stem)-ocr",
                    fileExtension: "txt",
                    metadata: item.metadata
                )]
            }
            return WorkflowStepExecutionResult(items: results, skippedItemCount: skipped)

        case .cleanText(let mergeLineWraps, let trimWhitespace, let collapseBlankLines):
            let textItems = items.filter { $0.kind == .text }
            guard !textItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.cleanText)
            }
            let cleanedItems = try textItems.map { item -> WorkflowPipelineItem in
                let sourceText = try item.text ?? String(decoding: item.readData(), as: UTF8.self)
                let cleaned = OCRTextCleaner.clean(
                    sourceText,
                    mergeLineWraps: mergeLineWraps,
                    trimWhitespace: trimWhitespace,
                    collapseBlankLines: collapseBlankLines
                )
                return WorkflowPipelineItem(
                    kind: .text,
                    data: Data(cleaned.utf8),
                    text: cleaned,
                    stem: item.stem,
                    fileExtension: "txt",
                    metadata: item.metadata
                )
            }
            return WorkflowStepExecutionResult(items: cleanedItems)

        case .translateText(let sourceLanguage, let targetLanguage, let outputMode, let engineID):
            if runtimeContext.mistShieldActive {
                throw WorkflowExecutionError.mistShieldBlocked(.translateText)
            }
            let textItems = items.filter { $0.kind == .text }
            guard !textItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.translateText)
            }
            let service = runtimeContext.translationService
            let srcArg: String? = (sourceLanguage.lowercased() == "auto" || sourceLanguage.isEmpty) ? nil : sourceLanguage
            let dstArg: String? = (targetLanguage.lowercased() == "auto" || targetLanguage.isEmpty) ? nil : targetLanguage
            let (out, skipped) = try await mapPerItemConcurrently(textItems, itemErrorPolicy: itemErrorPolicy) { item in
                let sourceText = try item.text ?? String(decoding: item.readData(), as: UTF8.self)
                let outcome: OfflineTranslationOutcome
                if let router = service as? TranslationRouter {
                    outcome = await router.translate(
                        sourceText,
                        sourceCode: srcArg,
                        targetCode: dstArg,
                        outputMode: outputMode,
                        engineOverride: engineID
                    )
                } else if let routed = service as? RoutedTranslationService {
                    outcome = await routed.translate(
                        sourceText,
                        sourceCode: srcArg,
                        targetCode: dstArg,
                        outputMode: outputMode,
                        engineOverride: engineID
                    )
                } else {
                    outcome = await service.translateStrictlyOffline(
                        sourceText,
                        sourceCode: srcArg,
                        targetCode: dstArg,
                        outputMode: outputMode
                    )
                }
                switch outcome {
                case .translated(let translated, let resolvedSource, let resolvedTarget):
                    var meta = item.metadata
                    meta["translationSource"] = resolvedSource
                    meta["translationTarget"] = resolvedTarget
                    meta["translationMode"] = outputMode.rawValue
                    let suffix = outputMode == .bilingual ? "-bilingual" : "-translated"
                    let utf8 = Data(translated.utf8)
                    let spilled = tempManager.spillIfLarge(utf8, fileExtension: "txt")
                    return [WorkflowPipelineItem(
                        kind: .text,
                        data: spilled.inlineData,
                        text: translated,
                        stem: "\(item.stem)\(suffix)",
                        fileExtension: "txt",
                        fileURL: spilled.fileURL,
                        metadata: meta
                    )]
                case .languagePackNotInstalled(let src, let dst):
                    throw WorkflowExecutionError.translationLanguagePackMissing(sourceCode: src, targetCode: dst)
                case .unsupportedLanguagePair(let src, let dst):
                    throw WorkflowExecutionError.translationFailed("Unsupported language pair (\(src) -> \(dst))")
                case .failed(let reason):
                    throw WorkflowExecutionError.translationFailed(reason)
                }
            }
            return WorkflowStepExecutionResult(items: out, skippedItemCount: skipped)

        case .onDeviceAI(let task, let instruction, let outputFormat):
            if runtimeContext.mistShieldActive {
                throw WorkflowExecutionError.mistShieldBlocked(.onDeviceAI)
            }
            let textItems = items.filter { $0.kind == .text }
            guard !textItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.onDeviceAI)
            }
            let resolvedInstruction = WorkflowExpressionEvaluator.evaluate(instruction, context: expressionContext)
            let filter = SensitiveContentFilter(isEnabled: true)
            let aiEnabled = runtimeContext.onDeviceAIEnabled
            let aiService = runtimeContext.onDeviceAIService
            let (out, skipped) = try await mapPerItemConcurrently(textItems, itemErrorPolicy: itemErrorPolicy) { item in
                let sourceText = try item.text ?? String(decoding: item.readData(), as: UTF8.self)
                let output = await aiService.transform(
                    text: sourceText,
                    task: task,
                    instruction: resolvedInstruction,
                    outputFormat: outputFormat,
                    enabledByUser: aiEnabled,
                    sensitiveFilter: filter
                )
                let finalStem: String
                if task == .semanticNameAndTag, let suggested = output.suggestedStem, !suggested.isEmpty {
                    finalStem = WorkflowFilenameFormatter.format(
                        template: suggested,
                        originalStem: item.stem,
                        fileExtension: item.fileExtension,
                        oneBasedIndex: 1
                    )
                } else {
                    finalStem = item.stem
                }
                let ext = task == .extractStructured ? outputFormat.rawValue : "txt"
                var meta = item.metadata
                meta["aiEngine"] = output.usedAppleIntelligence ? "appleIntelligence" : "localFallback"
                if output.redactedSecretCount > 0 {
                    meta["redactedSecretCount"] = "\(output.redactedSecretCount)"
                }
                if !output.tags.isEmpty {
                    meta["aiTags"] = output.tags.joined(separator: ",")
                }
                let utf8 = Data(output.text.utf8)
                let spilled = tempManager.spillIfLarge(utf8, fileExtension: ext)
                return [WorkflowPipelineItem(
                    kind: .text,
                    data: spilled.inlineData,
                    text: output.text,
                    stem: finalStem,
                    fileExtension: ext,
                    fileURL: spilled.fileURL,
                    metadata: meta
                )]
            }
            return WorkflowStepExecutionResult(items: out, skippedItemCount: skipped)

        case .convertImage(let format, let quality, let maxPixelDimension, let stripMetadata):
            let imageItems = items.filter { $0.kind == .image }
            guard !imageItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.convertImage)
            }
            let options = ImageConversionOptions(
                format: format,
                compressionQuality: quality,
                maxPixelDimension: maxPixelDimension,
                stripMetadata: stripMetadata
            )
            let (out, skipped) = try await mapPerItemConcurrently(imageItems, itemErrorPolicy: itemErrorPolicy) { item in
                let rawBytes = try item.readData()
                let converted = try imageConverter.convert(
                    imageData: rawBytes,
                    sourceName: "\(item.stem).\(item.fileExtension)",
                    options: options
                )
                let ext = converted.format.fileExtension
                let spilled = tempManager.spillIfLarge(converted.data, fileExtension: ext)
                var meta = item.metadata
                meta["pixelWidth"] = "\(converted.pixelWidth)"
                meta["pixelHeight"] = "\(converted.pixelHeight)"
                return [WorkflowPipelineItem(
                    kind: .image,
                    data: spilled.inlineData,
                    text: nil,
                    stem: item.stem,
                    fileExtension: ext,
                    fileURL: spilled.fileURL,
                    metadata: meta
                )]
            }
            return WorkflowStepExecutionResult(items: out, skippedItemCount: skipped)

        case .captureSmartRedact(let styleRaw, let includeFaces):
            let imageItems = items.filter { $0.kind == .image }
            guard !imageItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.captureSmartRedact)
            }
            let (out, skipped) = try await mapPerItemConcurrently(imageItems, itemErrorPolicy: itemErrorPolicy) { item in
                let rawBytes = try item.readData()
                guard let source = CGImageSourceCreateWithData(rawBytes as CFData, nil),
                      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    throw WorkflowExecutionError.unreadableImageAsset
                }
                let redacted = await captureOperatorProvider?.applySmartRedact(
                    to: cgImage,
                    styleRaw: styleRaw,
                    includeFaces: includeFaces
                ) ?? cgImage
                guard let pngData = CaptureFlowImageService.encodePNG(redacted) else {
                    throw WorkflowExecutionError.unreadableImageAsset
                }
                let spilled = tempManager.spillIfLarge(pngData, fileExtension: "png")
                return [WorkflowPipelineItem(
                    kind: .image,
                    data: spilled.inlineData,
                    text: nil,
                    stem: "\(item.stem)-redacted",
                    fileExtension: "png",
                    fileURL: spilled.fileURL,
                    metadata: item.metadata
                )]
            }
            return WorkflowStepExecutionResult(items: out, skippedItemCount: skipped)

        case .captureGalleryFrame(let backdropRaw, let aspectRaw, let chromeRaw, let autoBalance, let sealEnabled):
            let imageItems = items.filter { $0.kind == .image }
            guard !imageItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.captureGalleryFrame)
            }
            let (out, skipped) = try await mapPerItemConcurrently(imageItems, itemErrorPolicy: itemErrorPolicy) { item in
                let rawBytes = try item.readData()
                guard let source = CGImageSourceCreateWithData(rawBytes as CFData, nil),
                      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    throw WorkflowExecutionError.unreadableImageAsset
                }
                let framed = captureOperatorProvider?.applyGalleryFrame(
                    to: cgImage,
                    backdropRaw: backdropRaw,
                    aspectRaw: aspectRaw,
                    chromeRaw: chromeRaw,
                    autoBalance: autoBalance,
                    sealEnabled: sealEnabled
                ) ?? CaptureFlowImageService.fallbackApplyGalleryFrame(to: cgImage) ?? cgImage
                guard let pngData = CaptureFlowImageService.encodePNG(framed) else {
                    throw WorkflowExecutionError.unreadableImageAsset
                }
                let spilled = tempManager.spillIfLarge(pngData, fileExtension: "png")
                return [WorkflowPipelineItem(
                    kind: .image,
                    data: spilled.inlineData,
                    text: nil,
                    stem: "\(item.stem)-framed",
                    fileExtension: "png",
                    fileURL: spilled.fileURL,
                    metadata: item.metadata
                )]
            }
            return WorkflowStepExecutionResult(items: out, skippedItemCount: skipped)

        case .captureStitchImages(let axis, let spacing):
            let imageItems = items.filter { $0.kind == .image }
            guard !imageItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.captureStitchImages)
            }
            var decodedImages: [CGImage] = []
            for item in imageItems {
                try Task.checkCancellation()
                let rawBytes = try item.readData()
                guard let source = CGImageSourceCreateWithData(rawBytes as CFData, nil),
                      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    if itemErrorPolicy == .skipFailedItems { continue }
                    throw WorkflowExecutionError.unreadableImageAsset
                }
                decodedImages.append(cgImage)
            }
            guard !decodedImages.isEmpty,
                  let stitched = CaptureFlowImageService.stitchImages(decodedImages, axis: axis, spacing: spacing),
                  let pngData = CaptureFlowImageService.encodePNG(stitched) else {
                throw WorkflowExecutionError.unreadableImageAsset
            }
            let spilled = tempManager.spillIfLarge(pngData, fileExtension: "png")
            let outItem = WorkflowPipelineItem(
                kind: .image,
                data: spilled.inlineData,
                text: nil,
                stem: "WeavePivot-Stitched",
                fileExtension: "png",
                fileURL: spilled.fileURL
            )
            return WorkflowStepExecutionResult(items: [outItem], skippedItemCount: imageItems.count - decodedImages.count)

        case .captureExportPDF(let documentBaseName):
            let imageItems = items.filter { $0.kind == .image }
            guard !imageItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.captureExportPDF)
            }
            var decodedImages: [CGImage] = []
            for item in imageItems {
                try Task.checkCancellation()
                let rawBytes = try item.readData()
                guard let source = CGImageSourceCreateWithData(rawBytes as CFData, nil),
                      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    if itemErrorPolicy == .skipFailedItems { continue }
                    throw WorkflowExecutionError.unreadableImageAsset
                }
                decodedImages.append(cgImage)
            }
            let resolvedStem = WorkflowExpressionEvaluator.evaluate(
                documentBaseName,
                context: expressionContext,
                sanitizeForFilename: true,
                filenameFallback: "WeavePivot-Captures"
            )
            guard !decodedImages.isEmpty,
                  let pdfData = CaptureFlowImageService.exportMultiPagePDF(images: decodedImages, title: resolvedStem) else {
                throw WorkflowExecutionError.unreadableImageAsset
            }
            let spilled = tempManager.spillIfLarge(pdfData, fileExtension: "pdf")
            let outItem = WorkflowPipelineItem(
                kind: .file,
                data: spilled.inlineData,
                text: nil,
                stem: resolvedStem,
                fileExtension: "pdf",
                fileURL: spilled.fileURL
            )
            return WorkflowStepExecutionResult(items: [outItem], skippedItemCount: imageItems.count - decodedImages.count)

        case .renamePattern(let template):
            let renamed = items.enumerated().map { index, item in
                var copy = item
                var itemContext = expressionContext
                itemContext.itemIndex = index + 1
                itemContext.originalStem = item.stem
                itemContext.fileExtension = item.fileExtension
                if let app = item.metadata["sourceApp"] {
                    itemContext.sourceApp = app
                }
                let idxTag = String(format: "%02d", index + 1)
                copy.stem = WorkflowExpressionEvaluator.evaluate(
                    template,
                    context: itemContext,
                    sanitizeForFilename: true,
                    filenameFallback: "weave_\(idxTag)"
                )
                return copy
            }
            return WorkflowStepExecutionResult(items: renamed)

        case .bundleZip(let archiveBaseName):
            guard !items.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.bundleZip)
            }
            let archiveEntries = try items.map { item -> ArchiveInputEntry in
                let cleanExt = ManagedBlobStore.sanitizeExtension(item.fileExtension)
                let name = cleanExt.isEmpty ? item.stem : "\(item.stem).\(cleanExt)"
                return ArchiveInputEntry(relativePath: name, data: try item.readData())
            }
            let zipData = try zipService.createArchive(entries: archiveEntries)
            let resolvedStem = WorkflowExpressionEvaluator.evaluate(
                archiveBaseName,
                context: expressionContext,
                sanitizeForFilename: true,
                filenameFallback: "WeavePivot-Workflow"
            )
            let spilled = tempManager.spillIfLarge(zipData, fileExtension: "zip")
            let outItem = WorkflowPipelineItem(
                kind: .file,
                data: spilled.inlineData,
                text: nil,
                stem: resolvedStem,
                fileExtension: "zip",
                fileURL: spilled.fileURL
            )
            return WorkflowStepExecutionResult(items: [outItem])

        case .deliverOutput(let copyTextToPasteboard, let saveToDesk, let exportDirectoryPath):
            var committed: [WeaveAsset] = []
            var pendingExports: [PendingExportDelivery] = []
            var publishedExports: [URL] = []
            var copiedText: String?

            if let trimmedDir = exportDirectoryPath?.trimmingCharacters(in: .whitespacesAndNewlines),
               !trimmedDir.isEmpty {
                let rawURL = URL(fileURLWithPath: trimmedDir, isDirectory: true)
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: rawURL.path, isDirectory: &isDir), isDir.boolValue else {
                    throw WorkflowExecutionError.exportDirectoryMissing
                }
                guard case .success(let safeDir) = PathSafetyGuard.validateIncomingFileURL(rawURL, rejectSymlinks: true) else {
                    throw WorkflowExecutionError.unsafeExportDirectory
                }
                if deferDeskDelivery {
                    pendingExports.append(PendingExportDelivery(directory: safeDir, items: items))
                } else {
                    publishedExports = try publishExportItems(items, to: safeDir)
                }
            }

            if saveToDesk && !deferDeskDelivery {
                committed = try await commitItemsToDesk(items, repository: repository)
            }

            if copyTextToPasteboard {
                let texts = items.compactMap { item -> String? in
                    guard item.kind == .text else { return nil }
                    if let inline = item.text { return inline }
                    return WeaveBoundaryDiagnostics.run(domain: .workflow, operation: "step.readTextOutput") {
                        try String(decoding: item.readData(), as: UTF8.self)
                    }
                }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                if !texts.isEmpty {
                    copiedText = texts.joined(separator: "\n\n")
                }
            }

            return WorkflowStepExecutionResult(
                items: items,
                committedAssets: committed,
                pendingDeskItems: saveToDesk && deferDeskDelivery ? items : [],
                pendingExports: pendingExports,
                publishedExportURLs: publishedExports,
                copiedText: copiedText
            )

        case .pluginStep(let pluginID, let stepID, _, let parameters):
            guard let pluginStepExecutor else {
                throw WorkflowExecutionError.pluginStepUnavailable(pluginID: pluginID, stepID: stepID)
            }
            let descriptor = pluginStepsSnapshot.first { $0.pluginID == pluginID && $0.descriptor.id == stepID }?.descriptor
            if descriptor?.supportsPerItemConcurrency == true && items.count > 1 {
                let (mapped, skipped) = try await mapPerItemConcurrently(items, itemErrorPolicy: itemErrorPolicy) { item in
                    var itemContext = expressionContext
                    itemContext.originalStem = item.stem
                    itemContext.fileExtension = item.fileExtension
                    if let app = item.metadata["sourceApp"] { itemContext.sourceApp = app }
                    let resolvedParams = WorkflowExpressionEvaluator.resolvePluginParameters(parameters, context: itemContext)
                    let outputs = try await pluginStepExecutor(pluginID, stepID, [item.toPluginItem()], resolvedParams)
                    return outputs.map { WorkflowPipelineItem.fromPluginItem($0, tempManager: tempManager) }
                }
                return WorkflowStepExecutionResult(items: mapped, skippedItemCount: skipped)
            }
            let resolvedParams = WorkflowExpressionEvaluator.resolvePluginParameters(parameters, context: expressionContext)
            let flowInputs = items.map { $0.toPluginItem() }
            let outputs = try await pluginStepExecutor(pluginID, stepID, flowInputs, resolvedParams)
            let mapped = outputs.map { WorkflowPipelineItem.fromPluginItem($0, tempManager: tempManager) }
            return WorkflowStepExecutionResult(items: mapped)

        case .externalTool(let commandID, let toolName, let arguments):
            let policy = runtimeContext.externalExtensionPolicy
            guard policy.isEnabled else {
                throw WorkflowExecutionError.externalExtensionBlocked("disabled")
            }
            if runtimeContext.mistShieldActive {
                throw WorkflowExecutionError.mistShieldBlocked(.externalTool)
            }
            if runtimeContext.safeModeActive {
                throw WorkflowExecutionError.externalExtensionBlocked("safeMode")
            }
            guard let command = policy.command(id: commandID) else {
                throw WorkflowExecutionError.externalExtensionBlocked("unapprovedCommand")
            }
            guard !items.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.externalTool)
            }
            let mistShieldActive = runtimeContext.mistShieldActive
            let safeModeActive = runtimeContext.safeModeActive
            let resolvedToolName = WorkflowExpressionEvaluator.evaluate(toolName, context: expressionContext)
            let resolvedArgs = arguments.map { WorkflowExpressionEvaluator.evaluate($0, context: expressionContext) }
            let timeoutCap = max(2.0, min(step.timeoutSeconds, command.maxTimeoutSeconds))

            let (out, skipped) = try await mapPerItemConcurrently(items, itemErrorPolicy: itemErrorPolicy) { item in
                let sourceText: String
                if let inlineText = item.text {
                    sourceText = inlineText
                } else if item.kind == .text {
                    sourceText = try String(decoding: item.readData(), as: UTF8.self)
                } else {
                    sourceText = item.fileURL?.path ?? "\(item.stem).\(item.fileExtension)"
                }
                do {
                    let stdout = try await FlowExternalToolRunner.execute(
                        command: command,
                        policy: policy,
                        mistShieldActive: mistShieldActive,
                        safeModeActive: safeModeActive,
                        inputText: sourceText,
                        inputStem: item.stem,
                        toolNameOverride: resolvedToolName.isEmpty ? nil : resolvedToolName,
                        extraArguments: resolvedArgs,
                        timeoutSeconds: timeoutCap
                    )
                    var meta = item.metadata
                    meta["externalMode"] = command.mode.rawValue
                    let utf8 = Data(stdout.utf8)
                    let spilled = tempManager.spillIfLarge(utf8, fileExtension: "txt")
                    return [WorkflowPipelineItem(
                        kind: .text,
                        data: spilled.inlineData,
                        text: stdout,
                        stem: item.stem,
                        fileExtension: "txt",
                        fileURL: spilled.fileURL,
                        metadata: meta
                    )]
                } catch let toolErr as FlowExternalToolError {
                    throw WorkflowExecutionError.externalExtensionBlocked(toolErr.localizedDescription)
                }
            }
            return WorkflowStepExecutionResult(items: out, skippedItemCount: skipped)
        }
    }

    @discardableResult
    nonisolated static func publishExportItems(
        _ items: [WorkflowPipelineItem],
        to safeDir: URL
    ) throws -> [URL] {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: safeDir.path, isDirectory: &isDir), isDir.boolValue else {
            throw WorkflowExecutionError.exportDirectoryMissing
        }
        guard case .success(let validatedDir) = PathSafetyGuard.validateIncomingFileURL(safeDir, rejectSymlinks: true) else {
            throw WorkflowExecutionError.unsafeExportDirectory
        }
        var publishedURLs: [URL] = []
        publishedURLs.reserveCapacity(items.count)
        do {
            for item in items {
                try Task.checkCancellation()
                let bytes = try item.readData()
                let published = try NonOverwritingExport.publish(
                    in: validatedDir,
                    stem: item.stem.isEmpty ? "weave_output" : item.stem,
                    fileExtension: ManagedBlobStore.sanitizeExtension(item.fileExtension),
                    suffixSeparator: "-"
                ) { stagedURL in
                    try bytes.write(to: stagedURL)
                }
                publishedURLs.append(published)
            }
            return publishedURLs
        } catch {
            for url in publishedURLs {
                WeaveBoundaryDiagnostics.run(
                    domain: .workflow,
                    operation: "export.rollbackPublishedFile",
                    suppressNotFound: true
                ) {
                    try FileManager.default.removeItem(at: url)
                }
            }
            throw error
        }
    }

    static func commitItemsToDesk(
        _ items: [WorkflowPipelineItem],
        repository: SQLiteAssetRepository
    ) async throws -> [WeaveAsset] {
        var drafts: [SQLiteAssetRepository.ManagedAssetDraft] = []
        drafts.reserveCapacity(items.count)
        let now = Date()
        for item in items {
            try Task.checkCancellation()
            switch item.kind {
            case .text:
                let text = try item.text ?? String(decoding: item.readData(), as: UTF8.self)
                let digest = ManagedBlobStore.sha256Hex(of: Data(text.utf8))
                let asset = WeaveAsset(
                    id: UUID(),
                    kind: .text,
                    scopes: [.deskResident],
                    payloadLocation: .inlineText(text),
                    contentFingerprint: "flow-studio-text:\(digest)",
                    sourceBundleID: Bundle.main.bundleIdentifier,
                    isPinned: false,
                    sourceAvailability: .available,
                    byteCount: Int64(text.utf8.count),
                    createdAt: now,
                    updatedAt: now
                )
                drafts.append(.init(asset: asset, title: asset.defaultDisplayTitle, searchText: text, blobData: nil))

            case .image, .file, .link:
                let bytes = try item.readData()
                let ext = ManagedBlobStore.sanitizeExtension(item.fileExtension)
                let finalExt = ext.isEmpty ? "dat" : ext
                let blobID = UUID()
                let digest = ManagedBlobStore.sha256Hex(of: bytes)
                let asset = WeaveAsset(
                    id: UUID(),
                    kind: item.kind,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: blobID, fileExtension: finalExt),
                    contentFingerprint: "flow-studio-\(item.kind.rawValue):\(finalExt):\(digest)",
                    sourceBundleID: Bundle.main.bundleIdentifier,
                    isPinned: false,
                    sourceAvailability: .available,
                    byteCount: Int64(bytes.count),
                    createdAt: now,
                    updatedAt: now
                )
                let displayTitle = "\(item.stem).\(finalExt)"
                drafts.append(.init(
                    asset: asset,
                    title: displayTitle,
                    searchText: "\(displayTitle) workflow output",
                    blobData: bytes
                ))
            }
        }
        return try await repository.publishManagedAssets(drafts)
    }

    func loadPipelineItem(
        from asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        zipBudget: ZipInputBudget?,
        tempManager: FlowTempArtifactManager
    ) async throws -> WorkflowPipelineItem {
        let (data, filename) = try await AssetPayloadReader.readData(for: asset, repository: repository, zipBudget: zipBudget)
        let url = URL(fileURLWithPath: filename)
        let aliasStem = asset.customAlias?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawStem = aliasStem.isEmpty ? url.deletingPathExtension().lastPathComponent : aliasStem
        let stem = rawStem
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let ext = url.pathExtension
        let text: String? = if case .inlineText(let raw) = asset.payloadLocation {
            raw
        } else if asset.kind == .text {
            String(decoding: data, as: UTF8.self)
        } else {
            nil
        }
        let cleanExt = ext.isEmpty ? "dat" : ext
        let spilled = tempManager.spillIfLarge(data, fileExtension: cleanExt)
        var meta: [String: String] = ["sourceAssetID": asset.id.uuidString]
        if let bundleID = asset.sourceBundleID {
            meta["sourceBundleID"] = bundleID
            meta["sourceApp"] = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        }
        return WorkflowPipelineItem(
            kind: asset.kind,
            data: spilled.inlineData,
            text: text,
            stem: stem.isEmpty ? "asset" : stem,
            fileExtension: cleanExt,
            fileURL: spilled.fileURL,
            metadata: meta
        )
    }

    static func buildOutputPreviews(
        items: [WorkflowPipelineItem],
        committedAssets: [WeaveAsset]
    ) -> [WorkflowOutputPreviewItem] {
        var remainingRawBudget = maxOutputPreviewTotalRawBytes
        return Array(items.prefix(12)).enumerated().map { idx, item in
            let assetID = idx < committedAssets.count ? committedAssets[idx].id : nil
            let bytes = item.byteCount
            let inlineRawData: Data?
            if bytes <= maxOutputPreviewItemRawBytes && bytes <= remainingRawBudget,
               let loaded = WeaveBoundaryDiagnostics.run(
                domain: .workflow,
                operation: "preview.readOutputInlineData",
                { try item.readData() }
               ) {
                inlineRawData = loaded
                remainingRawBudget = max(0, remainingRawBudget - loaded.count)
            } else {
                inlineRawData = nil
            }
            var thumb: Data? = nil
            if item.kind == .image {
                if let fileURL = item.fileURL, let cg = ThumbnailService.downsample(url: fileURL, maxPixelSize: 180) {
                    thumb = ThumbnailService.encodePNG(from: cg)
                } else if let inlineRawData {
                    thumb = makeCompactThumbnailPNG(from: inlineRawData, maxEdge: 180)
                } else if bytes <= 32 * 1024 * 1024,
                          let transient = WeaveBoundaryDiagnostics.run(
                            domain: .workflow,
                            operation: "preview.readOutputImageData",
                            { try item.readData() }
                          ) {
                    thumb = makeCompactThumbnailPNG(from: transient, maxEdge: 180)
                }
            }
            let fullText: String? = item.kind == .text
                ? (item.text ?? inlineRawData.map { String(decoding: $0, as: UTF8.self) })
                : nil
            let snippet = fullText.map { String($0.prefix(240)) }
            let ext = ManagedBlobStore.sanitizeExtension(item.fileExtension)
            let title = ext.isEmpty ? item.stem : "\(item.stem).\(ext)"
            return WorkflowOutputPreviewItem(
                assetID: assetID,
                kind: item.kind,
                title: title,
                fileExtension: ext.isEmpty ? "dat" : ext,
                byteCount: bytes,
                textSnippet: snippet,
                fullText: fullText,
                thumbnailData: thumb,
                rawData: inlineRawData,
                fileURL: nil
            )
        }
    }

    nonisolated static func makeCompactThumbnailPNG(from data: Data, maxEdge: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else { return nil }
        return ThumbnailService.encodePNG(from: cg)
    }
}
