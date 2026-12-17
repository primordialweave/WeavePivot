import CoreGraphics
import CryptoKit
import Foundation
import Observation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveMediaUI


@MainActor
extension ArchiveConvertStore {
    // MARK: - Workshop 1: Safe ZIP Inspect / Extract / Pack (`TBX-P1-02`)

    public func inspectArchive(url: URL) {
        inspectionTask?.cancel()
        lastErrorMessage = nil
        lastStatusMessage = nil
        inspectedReport = nil
        inspectedArchiveURL = nil
        selectedEntryIDs.removeAll()
        isInspectingArchive = true
        let zipService = self.zipService
        let worker = Task.detached(priority: .userInitiated) {
            guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url) else {
                throw SafeZipError.invalidArchive("unsafe_archive_path")
            }
            let report = try zipService.inspect(fileURL: safeURL)
            return (safeURL, report)
        }
        inspectionTask = Task { [weak self] in
            let result = await withTaskCancellationHandler {
                await worker.result
            } onCancel: {
                worker.cancel()
            }
            guard let self, !Task.isCancelled else { return }
            self.inspectionTask = nil
            self.isInspectingArchive = false
            switch result {
            case .success(let (safeURL, report)):
                self.inspectedArchiveURL = safeURL
                self.inspectedReport = report
                self.selectedEntryIDs = Set(report.entries.filter { !$0.isDirectory }.map(\.id))
            case .failure(let error):
                self.lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            }
        }
    }

    func awaitInspection() async {
        await inspectionTask?.value
    }

    @discardableResult
    public func extractSelectedEntriesToDesk() async -> [WeaveAsset] {
        lastErrorMessage = nil
        lastStatusMessage = nil
        guard let url = inspectedArchiveURL, let report = inspectedReport, report.isSafe else {
            lastErrorMessage = "toolbox.error.archivePreflightFailed"
            return []
        }
        let targets = report.entries.filter { !$0.isDirectory && selectedEntryIDs.contains($0.id) }
        guard !targets.isEmpty else { return [] }

        let repo = repository
        let zip = zipService
        var produced: [WeaveAsset] = []

        let taskID = await taskEngine.run(
            TaskSubmission(kind: "archive.extractToDesk", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            let (file, _) = try zip.openCheckedArchive(fileURL: url, expected: report)
            var created: [WeaveAsset] = []
            let total = Double(targets.count)
            for (index, entry) in targets.enumerated() {
                try Task.checkCancellation()
                let entryData = try zip.extractEntryData(from: file, entry: entry)
                let entryURL = URL(fileURLWithPath: entry.path)
                let cleanExt = ManagedBlobStore.sanitizeExtension(entryURL.pathExtension)
                let blobID = UUID()
                let digest = SHA256.hash(data: entryData).map { String(format: "%02x", $0) }.joined()
                let kind = Self.inferAssetKind(forExtension: cleanExt)
                let now = Date()
                let asset = WeaveAsset(
                    id: UUID(),
                    kind: kind,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: blobID, fileExtension: cleanExt),
                    contentFingerprint: "zip-entry:\(digest)",
                    sourceBundleID: Bundle.main.bundleIdentifier,
                    isPinned: false,
                    sourceAvailability: .available,
                    byteCount: Int64(entryData.count),
                    createdAt: now,
                    updatedAt: now
                )
                let title = entryURL.lastPathComponent
                let stored = try await repo.publishManagedAssets([
                    .init(asset: asset, title: title, searchText: "\(entry.path) \(url.lastPathComponent)", blobData: entryData)
                ])
                created.append(contentsOf: stored)
                let committed = created
                await MainActor.run {
                    produced = committed
                }
                await reportProgress(Double(index + 1) / total)
            }
            return created.map(\.id)
        }

        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Extraction failed")
        }
        if !produced.isEmpty {
            onAssetsProduced(produced)
        }
        return produced
    }

    @discardableResult
    public func extractArchiveToFolder(destinationRoot: URL) async -> [URL] {
        lastErrorMessage = nil
        lastStatusMessage = nil
        guard let url = inspectedArchiveURL, let report = inspectedReport, report.isSafe else {
            lastErrorMessage = "toolbox.error.archivePreflightFailed"
            return []
        }
        let chosenIDs = selectedEntryIDs
        guard !chosenIDs.isEmpty else { return [] }
        let zip = zipService
        var written: [URL] = []

        let taskID = await taskEngine.run(
            TaskSubmission(kind: "archive.extractToFolder", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            await reportProgress(0.2)
            let urls = try zip.extractSafeArchive(
                fileURL: url, destinationRoot: destinationRoot, selectedEntryIDs: chosenIDs, expected: report
            )
            await MainActor.run {
                written = urls
            }
            await reportProgress(1.0)
            return []
        }

        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Extraction failed")
        }
        return written
    }

    public func addPackURLs(_ urls: [URL]) {
        let existing = Set(packSourceURLs.map(\.path))
        for raw in urls {
            guard case .success(let safe) = PathSafetyGuard.validateIncomingFileURL(raw),
                  !existing.contains(safe.path) else { continue }
            packSourceURLs.append(safe)
        }
    }

    @discardableResult
    public func packSelectedURLsToDesk() async -> WeaveAsset? {
        lastErrorMessage = nil
        lastPackResult = nil
        let inputs = packSourceURLs
        guard !inputs.isEmpty else { return nil }
        let baseName = packArchiveBaseName
        let stripJunk = packExcludeMacJunk
        var resultBox: ToolboxArchivePackResult?

        let taskID = await taskEngine.run(
            TaskSubmission(kind: "archive.packToDesk", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            await reportProgress(0.25)
            let packed = try ToolboxArchivePacker.pack(
                urls: inputs,
                archiveBaseName: baseName,
                excludeMacJunk: stripJunk
            )
            await MainActor.run { resultBox = packed }
            await reportProgress(0.85)
            return []
        }
        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Archive packing failed")
            return nil
        }
        guard !Task.isCancelled, await taskEngine.record(id: taskID)?.state == .succeeded, let packed = resultBox else { return nil }
        lastPackResult = packed
        return await publishBinaryAssetToDesk(
            data: packed.data,
            filename: packed.suggestedFilename,
            fileExtension: "zip",
            kind: .file,
            fingerprintPrefix: "toolbox-zip",
            searchHint: "\(packed.includedCount) files"
        )
    }

    @discardableResult
    public func packSelectedURLsToFolder(destinationRoot: URL) async -> URL? {
        lastErrorMessage = nil
        lastPackResult = nil
        let inputs = packSourceURLs
        guard !inputs.isEmpty else { return nil }
        let baseName = packArchiveBaseName
        let stripJunk = packExcludeMacJunk
        var writtenURL: URL?
        var resultBox: ToolboxArchivePackResult?

        let taskID = await taskEngine.run(
            TaskSubmission(kind: "archive.packToFolder", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            await reportProgress(0.25)
            let packed = try ToolboxArchivePacker.pack(
                urls: inputs,
                archiveBaseName: baseName,
                excludeMacJunk: stripJunk
            )
            try Task.checkCancellation()
            let stem = URL(fileURLWithPath: packed.suggestedFilename).deletingPathExtension().lastPathComponent
            let exported = try NonOverwritingExport.publish(
                in: destinationRoot, stem: stem, fileExtension: "zip", suffixSeparator: "-"
            ) { staged in
                try packed.data.write(to: staged, options: .atomic)
            }
            await MainActor.run {
                resultBox = packed
                writtenURL = exported
            }
            await reportProgress(1.0)
            return []
        }
        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Archive export failed")
            return nil
        }
        guard await taskEngine.record(id: taskID)?.state == .succeeded else { return nil }
        if let resultBox { lastPackResult = resultBox }
        return writtenURL
    }

    // MARK: - Workshop 1: PDF Toolbox Actions (`TBX-P1-01`)

    public func appendPDFs(_ urls: [URL]) {
        pdfLoadTask?.cancel()
        lastErrorMessage = nil
        isLoadingPDF = true
        let worker = Task.detached(priority: .userInitiated) {
            var loaded: [ToolboxPDFPageItem] = []
            for url in urls {
                try Task.checkCancellation()
                let pages = try ToolboxPDFService.inspectPages(from: url)
                loaded.append(contentsOf: pages)
            }
            return loaded
        }
        pdfLoadTask = Task { [weak self] in
            let res = await withTaskCancellationHandler {
                await worker.result
            } onCancel: {
                worker.cancel()
            }
            guard let self, !Task.isCancelled else { return }
            self.isLoadingPDF = false
            switch res {
            case .success(let items):
                self.pdfPages.append(contentsOf: items)
                if self.pdfSplitSourceURL == nil, let first = urls.first {
                    self.setPDFSplitSource(first)
                }
            case .failure(let err):
                self.lastErrorMessage = LogRedactor.redact(err.localizedDescription)
            }
        }
    }

    public func setPDFSplitSource(_ url: URL) {
        lastErrorMessage = nil
        guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url) else { return }
        pdfSplitLoadTask?.cancel()
        pdfSplitLoadTask = Task { @MainActor [weak self] in
            let count = await Task.detached(priority: .userInitiated) {
                ToolboxPDFService.pageCount(of: safeURL)
            }.value
            guard !Task.isCancelled, let self, let count else { return }
            self.pdfSplitSourceURL = safeURL
            self.pdfSplitPageCount = count
            self.pdfSplitRangeSpec = count > 1 ? "1-\(min(2, count))" : "1"
        }
    }

    public func rotatePDFPage(id: UUID) {
        guard let idx = pdfPages.firstIndex(where: { $0.id == id }) else { return }
        pdfPages[idx].rotateClockwise()
    }

    public func removePDFPage(id: UUID) {
        pdfPages.removeAll { $0.id == id }
    }

    public func movePDFPage(id: UUID, offset: Int) {
        guard let idx = pdfPages.firstIndex(where: { $0.id == id }) else { return }
        let target = idx + offset
        guard pdfPages.indices.contains(target) else { return }
        pdfPages.swapAt(idx, target)
    }

    @discardableResult
    public func exportOrganizedPDF(toFolder directory: URL? = nil) async -> (asset: WeaveAsset?, exportedURL: URL?) {
        lastErrorMessage = nil
        let snapshot = pdfPages
        guard !snapshot.isEmpty else { return (nil, nil) }
        let compressDPI: CGFloat? = pdfCompressEnabled ? CGFloat(pdfCompressDPI) : nil
        var pdfBytes: Data?

        let taskID = await taskEngine.run(
            TaskSubmission(kind: "toolbox.pdfMerge", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            await reportProgress(0.2)
            let data = try ToolboxPDFService.mergeAndOrganize(pages: snapshot, compressDPI: compressDPI)
            await MainActor.run { pdfBytes = data }
            await reportProgress(1.0)
            return []
        }
        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "PDF merge failed")
            return (nil, nil)
        }
        guard let pdfBytes else { return (nil, nil) }

        if let directory {
            do {
                let url = try NonOverwritingExport.publish(
                    in: directory, stem: "WeavePivot-Merged", fileExtension: "pdf", suffixSeparator: "-"
                ) { staged in
                    try pdfBytes.write(to: staged, options: .atomic)
                }
                return (nil, url)
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
                return (nil, nil)
            }
        }
        let asset = await publishBinaryAssetToDesk(
            data: pdfBytes,
            filename: "WeavePivot-Merged.pdf",
            fileExtension: "pdf",
            kind: .file,
            fingerprintPrefix: "toolbox-pdf",
            searchHint: "\(snapshot.count) pages"
        )
        return (asset, nil)
    }

    @discardableResult
    public func splitPDF(everyPage: Bool, toFolder directory: URL? = nil) async -> [WeaveAsset] {
        lastErrorMessage = nil
        lastFolderExportURLs = []
        guard let url = pdfSplitSourceURL, pdfSplitPageCount > 0 else { return [] }
        let ranges: [ClosedRange<Int>] = everyPage
            ? (1...pdfSplitPageCount).map { $0...$0 }
            : ToolboxPDFService.parsePageRanges(pdfSplitRangeSpec, pageCount: pdfSplitPageCount)
        guard !ranges.isEmpty else {
            lastErrorMessage = "toolbox.error.invalidPageRange"
            return []
        }

        var parts: [ToolboxPDFSplitOutput] = []
        let taskID = await taskEngine.run(
            TaskSubmission(kind: "toolbox.pdfSplit", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            await reportProgress(0.3)
            let out = try ToolboxPDFService.split(url: url, ranges: ranges)
            await MainActor.run { parts = out }
            await reportProgress(1.0)
            return []
        }
        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "PDF split failed")
            return []
        }

        if let directory {
            lastFolderExportURLs = []
            var exported: [URL] = []
            do {
                for part in parts {
                    let stem = URL(fileURLWithPath: part.suggestedFilename).deletingPathExtension().lastPathComponent
                    let published = try NonOverwritingExport.publish(
                        in: directory, stem: stem, fileExtension: "pdf", suffixSeparator: "-"
                    ) { staged in
                        try part.data.write(to: staged, options: .atomic)
                    }
                    exported.append(published)
                }
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            }
            lastFolderExportURLs = exported
            return []
        }

        var created: [WeaveAsset] = []
        for part in parts {
            if let asset = await publishBinaryAssetToDesk(
                data: part.data,
                filename: part.suggestedFilename,
                fileExtension: "pdf",
                kind: .file,
                fingerprintPrefix: "toolbox-pdf-split",
                searchHint: part.pageRangeLabel
            ) {
                created.append(asset)
            }
        }
        return created
    }

    @discardableResult
    public func exportPDFImagesToPDF(toFolder directory: URL? = nil) async -> WeaveAsset? {
        lastErrorMessage = nil
        lastFolderExportURLs = []
        let entries = pdfImageEntries
        guard !entries.isEmpty else { return nil }
        let buildResult: (data: Data, count: Int)? = await Task.detached(priority: .userInitiated) {
            let images = entries.compactMap { ToolboxImageStudioService.decodeCGImage(from: $0.data) }
            guard let pdfData = ToolboxPDFService.imagesToPDF(images: images, title: "WeavePivot-Images") else {
                return nil
            }
            return (pdfData, images.count)
        }.value
        guard let buildResult else {
            lastErrorMessage = "toolbox.error.pdfFromImagesFailed"
            return nil
        }
        if let directory {
            lastFolderExportURLs = []
            do {
                let published = try await Task.detached(priority: .userInitiated) {
                    try NonOverwritingExport.publish(
                        in: directory, stem: "WeavePivot-Images", fileExtension: "pdf", suffixSeparator: "-"
                    ) { staged in
                        try buildResult.data.write(to: staged, options: .atomic)
                    }
                }.value
                lastFolderExportURLs = [published]
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            }
            return nil
        }
        return await publishBinaryAssetToDesk(
            data: buildResult.data,
            filename: "WeavePivot-Images.pdf",
            fileExtension: "pdf",
            kind: .file,
            fingerprintPrefix: "toolbox-img2pdf",
            searchHint: "\(buildResult.count) images"
        )
    }

    @discardableResult
    public func renderPDFToImages(toFolder directory: URL? = nil) async -> [WeaveAsset] {
        lastErrorMessage = nil
        lastFolderExportURLs = []
        guard let url = pdfSplitSourceURL else { return [] }
        let format = pdfRenderFormat
        let dpi = CGFloat(pdfRenderDPI)
        var rendered: [ToolboxPDFRenderedPage] = []

        let taskID = await taskEngine.run(
            TaskSubmission(kind: "toolbox.pdfToImages", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            await reportProgress(0.25)
            let pages = try ToolboxPDFService.renderPagesAsImages(url: url, format: format, dpi: dpi)
            await MainActor.run { rendered = pages }
            await reportProgress(1.0)
            return []
        }
        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "PDF render failed")
            return []
        }

        if let directory {
            lastFolderExportURLs = []
            var exported: [URL] = []
            do {
                for page in rendered {
                    let stem = URL(fileURLWithPath: page.suggestedFilename).deletingPathExtension().lastPathComponent
                    let published = try NonOverwritingExport.publish(
                        in: directory, stem: stem, fileExtension: page.format.fileExtension, suffixSeparator: "-"
                    ) { staged in
                        try page.data.write(to: staged, options: .atomic)
                    }
                    exported.append(published)
                }
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            }
            lastFolderExportURLs = exported
            return []
        }

        var created: [WeaveAsset] = []
        for page in rendered {
            if let asset = await publishBinaryAssetToDesk(
                data: page.data,
                filename: page.suggestedFilename,
                fileExtension: page.format.fileExtension,
                kind: .image,
                fingerprintPrefix: "toolbox-pdf2img",
                searchHint: "\(page.pixelWidth)x\(page.pixelHeight)"
            ) {
                created.append(asset)
            }
        }
        return created
    }

    // MARK: - Workshop 1: Batch Offline OCR (`TBX-P1-03`)

    public func runBatchOCR() async {
        lastErrorMessage = nil
        let urls = ocrSourceURLs
        let entries = ocrSourceEntries
        guard !urls.isEmpty || !entries.isEmpty else { return }

        isRunningOCR = true
        let languages = ocrLanguagePreset.languages
        let cleanWraps = ocrCleanLineWraps
        var resultBox: ToolboxOCRBatchResult?

        let taskID = await taskEngine.run(
            TaskSubmission(kind: "toolbox.batchOCR", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            await reportProgress(0.2)
            let images: [CGImage] = entries.compactMap { ToolboxImageStudioService.decodeCGImage(from: $0.data) }
            if !urls.isEmpty {
                let fileRes = try await ToolboxOCRService.recognizeFiles(
                    urls: urls,
                    languages: languages,
                    cleanLineWraps: cleanWraps
                )
                if images.isEmpty {
                    await MainActor.run { resultBox = fileRes }
                    await reportProgress(1.0)
                    return []
                }
                let entryRes = try await ToolboxOCRService.recognize(
                    images: images,
                    languages: languages,
                    cleanLineWraps: cleanWraps
                )
                let mergedClean = [fileRes.cleanedText, entryRes.cleanedText].filter { !$0.isEmpty }.joined(separator: "\n\n---\n\n")
                let mergedRaw = [fileRes.rawText, entryRes.rawText].filter { !$0.isEmpty }.joined(separator: "\n\n---\n\n")
                let mergedTSV = [fileRes.tableTSV, entryRes.tableTSV].compactMap { $0 }.joined(separator: "\n\n")
                let mergedMD = [fileRes.tableMarkdown, entryRes.tableMarkdown].compactMap { $0 }.joined(separator: "\n\n")
                await MainActor.run {
                    resultBox = ToolboxOCRBatchResult(
                        cleanedText: mergedClean,
                        rawText: mergedRaw,
                        tableTSV: mergedTSV.isEmpty ? nil : mergedTSV,
                        tableMarkdown: mergedMD.isEmpty ? nil : mergedMD,
                        sourceCount: fileRes.sourceCount + entryRes.sourceCount,
                        blockCount: fileRes.blockCount + entryRes.blockCount
                    )
                }
            } else {
                let entryRes = try await ToolboxOCRService.recognize(
                    images: images,
                    languages: languages,
                    cleanLineWraps: cleanWraps
                )
                await MainActor.run { resultBox = entryRes }
            }
            await reportProgress(1.0)
            return []
        }

        await taskEngine.awaitCompletion(id: taskID)
        isRunningOCR = false
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "OCR failed")
            return
        }
        ocrResult = resultBox
    }

    // MARK: - Workshop 2: Image Convert & Target-Size Compression (`TBX-P1-04`)

    public func setSelectedImages(_ urls: [URL]) {
        selectedImageURLs = urls.compactMap { url -> URL? in
            guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url) else { return nil }
            return safeURL
        }
    }

    public func addDeskImageForConversion(_ asset: WeaveAsset) async {
        guard let entry = await loadImageEntry(from: asset) else { return }
        selectedImageDeskEntries.append(entry)
    }

    @discardableResult
    public func convertSelectedFilesToDesk() async -> [WeaveAsset] {
        await convertAllSelectedImages(exportFolder: nil)
    }

    @discardableResult
    public func convertAllSelectedImages(exportFolder: URL?) async -> [WeaveAsset] {
        lastErrorMessage = nil
        lastStatusMessage = nil
        lastFolderExportURLs = []
        let fileInputs = selectedImageURLs
        let deskInputs = selectedImageDeskEntries
        guard !fileInputs.isEmpty || !deskInputs.isEmpty else { return [] }

        let repo = repository
        let converter = imageConverter
        let options = conversionOptions
        let targetBytes = imageTargetMaxKB.map { $0 * 1024 }
        var produced: [WeaveAsset] = []
        var summaries: [ToolboxImageConvertSummary] = []
        var exportedURLs: [URL] = []

        let taskID = await taskEngine.run(
            TaskSubmission(kind: "archive.convertImages", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            var payloads: [(name: String, data: Data)] = []
            for url in fileInputs {
                try Task.checkCancellation()
                let data = try Data(contentsOf: url)
                payloads.append((url.lastPathComponent, data))
            }
            for entry in deskInputs {
                payloads.append((entry.name, entry.data))
            }

            var created: [WeaveAsset] = []
            var builtSummaries: [ToolboxImageConvertSummary] = []
            var writtenFiles: [URL] = []
            let total = Double(max(1, payloads.count))

            for (index, item) in payloads.enumerated() {
                try Task.checkCancellation()
                let output = try ToolboxImageStudioService.convert(
                    imageData: item.data,
                    sourceName: item.name,
                    options: options,
                    targetMaxBytes: targetBytes,
                    converter: converter
                )
                builtSummaries.append(
                    ToolboxImageConvertSummary(
                        sourceName: item.name,
                        outputFilename: output.suggestedFilename,
                        originalBytes: Int64(item.data.count),
                        outputBytes: Int64(output.data.count),
                        pixelWidth: output.pixelWidth,
                        pixelHeight: output.pixelHeight,
                        format: output.format
                    )
                )

                if let exportFolder {
                    let stem = URL(fileURLWithPath: output.suggestedFilename).deletingPathExtension().lastPathComponent
                    let published = try NonOverwritingExport.publish(
                        in: exportFolder,
                        stem: stem,
                        fileExtension: output.format.fileExtension,
                        suffixSeparator: "-"
                    ) { staged in
                        try output.data.write(to: staged, options: .atomic)
                    }
                    writtenFiles.append(published)
                } else {
                    let blobID = UUID()
                    let ext = output.format.fileExtension
                    let digest = ManagedBlobStore.sha256Hex(of: output.data)
                    let now = Date()
                    let asset = WeaveAsset(
                        id: UUID(),
                        kind: .image,
                        scopes: [.deskResident],
                        payloadLocation: .managedBlob(blobID: blobID, fileExtension: ext),
                        contentFingerprint: "toolbox-img:\(ext):\(digest)",
                        sourceBundleID: Bundle.main.bundleIdentifier,
                        isPinned: false,
                        sourceAvailability: .available,
                        byteCount: Int64(output.data.count),
                        createdAt: now,
                        updatedAt: now
                    )
                    let stored = try await repo.publishManagedAssets([
                        .init(
                            asset: asset,
                            title: output.suggestedFilename,
                            searchText: "\(output.suggestedFilename) \(output.pixelWidth)x\(output.pixelHeight)",
                            blobData: output.data
                        )
                    ])
                    created.append(contentsOf: stored)
                }
                await reportProgress(Double(index + 1) / total)
            }
            let finalCreated = created
            let finalSummaries = builtSummaries
            let finalWrittenFiles = writtenFiles
            await MainActor.run {
                produced = finalCreated
                summaries = finalSummaries
                exportedURLs = finalWrittenFiles
            }
            return created.map(\.id)
        }

        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Conversion failed")
        }
        lastImageSummaries = summaries
        lastFolderExportURLs = exportedURLs
        if !produced.isEmpty {
            onAssetsProduced(produced)
        }
        return produced
    }

    // MARK: - Workshop 2: AI Foreground Cutout (`TBX-P1-05`)

    public func runAICutout(saveToDesk: Bool) async -> [WeaveAsset] {
        lastErrorMessage = nil
        let inputs = cutoutInputs
        guard !inputs.isEmpty else { return [] }
        isRunningCutout = true
        let bgHex = cutoutBackgroundHex
        var results: [ToolboxCutoutResultItem] = []

        let taskID = await taskEngine.run(
            TaskSubmission(kind: "toolbox.aiCutout", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            var built: [ToolboxCutoutResultItem] = []
            let total = Double(inputs.count)
            for (idx, item) in inputs.enumerated() {
                try Task.checkCancellation()
                guard let srcCG = ToolboxImageStudioService.decodeCGImage(from: item.data) else { continue }
                let cutCG = try await ToolboxImageStudioService.extractForegroundCutout(
                    from: srcCG,
                    backgroundHex: bgHex
                )
                guard let png = CaptureFlowImageService.encodePNG(cutCG) else { continue }
                let stem = URL(fileURLWithPath: item.name).deletingPathExtension().lastPathComponent
                built.append(
                    ToolboxCutoutResultItem(
                        sourceName: item.name,
                        outputFilename: "\(stem.isEmpty ? "Cutout" : stem)-cutout.png",
                        pngData: png,
                        pixelWidth: cutCG.width,
                        pixelHeight: cutCG.height
                    )
                )
                await reportProgress(Double(idx + 1) / total)
            }
            let committed = built
            await MainActor.run { results = committed }
            return []
        }

        await taskEngine.awaitCompletion(id: taskID)
        isRunningCutout = false
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Cutout failed")
            return []
        }
        cutoutResults = results

        guard saveToDesk else { return [] }
        var published: [WeaveAsset] = []
        for item in results {
            if let asset = await publishBinaryAssetToDesk(
                data: item.pngData,
                filename: item.outputFilename,
                fileExtension: "png",
                kind: .image,
                fingerprintPrefix: "toolbox-cutout",
                searchHint: "\(item.pixelWidth)x\(item.pixelHeight)"
            ) {
                published.append(asset)
            }
        }
        return published
    }

}
