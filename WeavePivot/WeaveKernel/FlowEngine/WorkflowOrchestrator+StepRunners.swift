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
        deferDeskDelivery: Bool,
        itemErrorPolicy: WorkflowItemErrorPolicy,
        pluginStepsSnapshot: [RegisteredPluginFlowStep],
        tempManager: FlowTempArtifactManager,
        repository: SQLiteAssetRepository,
        ocrService: any TextRecognizing,
        imageConverter: ImageConversionService,
        zipService: SafeZipArchiveService,
        captureOperatorProvider: (any CaptureFlowOperatorProviding)?,
        pluginStepExecutor: (@Sendable (String, String, [PluginFlowItem], [String: PluginSettingValue]) async throws -> [PluginFlowItem])?
    ) async throws -> WorkflowStepExecutionResult {
        let timeoutNanos = UInt64(max(1.0, min(300.0, step.timeoutSeconds)) * 1_000_000_000)
        return try await withThrowingTaskGroup(of: WorkflowStepExecutionResult.self) { group in
            group.addTask {
                try await runSingleStep(
                    step: step,
                    items: items,
                    deferDeskDelivery: deferDeskDelivery,
                    itemErrorPolicy: itemErrorPolicy,
                    pluginStepsSnapshot: pluginStepsSnapshot,
                    tempManager: tempManager,
                    repository: repository,
                    ocrService: ocrService,
                    imageConverter: imageConverter,
                    zipService: zipService,
                    captureOperatorProvider: captureOperatorProvider,
                    pluginStepExecutor: pluginStepExecutor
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

    private static func runSingleStep(
        step: WorkflowStep,
        items: [WorkflowPipelineItem],
        deferDeskDelivery: Bool,
        itemErrorPolicy: WorkflowItemErrorPolicy,
        pluginStepsSnapshot: [RegisteredPluginFlowStep],
        tempManager: FlowTempArtifactManager,
        repository: SQLiteAssetRepository,
        ocrService: any TextRecognizing,
        imageConverter: ImageConversionService,
        zipService: SafeZipArchiveService,
        captureOperatorProvider: (any CaptureFlowOperatorProviding)?,
        pluginStepExecutor: (@Sendable (String, String, [PluginFlowItem], [String: PluginSettingValue]) async throws -> [PluginFlowItem])?
    ) async throws -> WorkflowStepExecutionResult {
        try Task.checkCancellation()
        switch step.kind {
        case .filterItems(let allowedKinds, let minKB, let maxKB, let nameContains):
            let needle = nameContains.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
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
            let stem = documentBaseName.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedStem = stem.isEmpty ? "WeavePivot-Captures" : stem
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
            let now = Date()
            let renamed = items.enumerated().map { index, item in
                var copy = item
                copy.stem = WorkflowFilenameFormatter.format(
                    template: template,
                    originalStem: item.stem,
                    fileExtension: item.fileExtension,
                    sourceApp: item.metadata["sourceApp"],
                    date: now,
                    oneBasedIndex: index + 1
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
            let stem = archiveBaseName.trimmingCharacters(in: .whitespacesAndNewlines)
            let spilled = tempManager.spillIfLarge(zipData, fileExtension: "zip")
            let outItem = WorkflowPipelineItem(
                kind: .file,
                data: spilled.inlineData,
                text: nil,
                stem: stem.isEmpty ? "WeavePivot-Workflow" : stem,
                fileExtension: "zip",
                fileURL: spilled.fileURL
            )
            return WorkflowStepExecutionResult(items: [outItem])

        case .deliverOutput(let copyTextToPasteboard, let saveToDesk, let exportDirectoryPath):
            var committed: [WeaveAsset] = []
            var pendingExports: [PendingExportDelivery] = []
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
                    try publishExportItems(items, to: safeDir)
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
                copiedText: copiedText
            )

        case .pluginStep(let pluginID, let stepID, _, let parameters):
            guard let pluginStepExecutor else {
                throw WorkflowExecutionError.pluginStepUnavailable(pluginID: pluginID, stepID: stepID)
            }
            let descriptor = pluginStepsSnapshot.first { $0.pluginID == pluginID && $0.descriptor.id == stepID }?.descriptor
            if descriptor?.supportsPerItemConcurrency == true && items.count > 1 {
                let (mapped, skipped) = try await mapPerItemConcurrently(items, itemErrorPolicy: itemErrorPolicy) { item in
                    let outputs = try await pluginStepExecutor(pluginID, stepID, [item.toPluginItem()], parameters)
                    return outputs.map { WorkflowPipelineItem.fromPluginItem($0, tempManager: tempManager) }
                }
                return WorkflowStepExecutionResult(items: mapped, skippedItemCount: skipped)
            }
            let flowInputs = items.map { $0.toPluginItem() }
            let outputs = try await pluginStepExecutor(pluginID, stepID, flowInputs, parameters)
            let mapped = outputs.map { WorkflowPipelineItem.fromPluginItem($0, tempManager: tempManager) }
            return WorkflowStepExecutionResult(items: mapped)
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
