import CoreGraphics
import CryptoKit
import Foundation
import Observation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI


@MainActor
extension ArchiveConvertStore {
    // MARK: - Workshop 2: Multi-Image Stitch (`TBX-P1-06`)

    public func moveStitchEntry(id: UUID, offset: Int) {
        guard let idx = stitchEntries.firstIndex(where: { $0.id == id }) else { return }
        let dst = idx + offset
        guard stitchEntries.indices.contains(dst) else { return }
        stitchEntries.swapAt(idx, dst)
        regenerateStitchPreview()
    }

    public func removeStitchEntry(id: UUID) {
        stitchEntries.removeAll { $0.id == id }
        regenerateStitchPreview()
    }

    public func regenerateStitchPreview() {
        stitchPreviewTask?.cancel()
        stitchGeneration &+= 1
        let gen = stitchGeneration
        let entries = stitchEntries
        guard !entries.isEmpty else {
            stitchedPreviewPNG = nil
            stitchedPixelWidth = 0
            stitchedPixelHeight = 0
            return
        }
        let layout = stitchLayout
        let spacing = Int(stitchSpacing.rounded())
        let corner = CGFloat(stitchCornerRadius)
        let bg = stitchBackgroundHex

        stitchPreviewTask = Task.detached(priority: .userInitiated) { [weak self] in
            let images = entries.compactMap { ToolboxImageStudioService.decodeCGImage(from: $0.data) }
            guard !Task.isCancelled,
                  let stitched = ToolboxImageStudioService.stitch(
                      images: images,
                      layout: layout,
                      spacing: spacing,
                      cornerRadius: corner,
                      backgroundHex: bg
                  ),
                  let png = CaptureFlowImageService.encodePNG(stitched) else {
                return
            }
            let w = stitched.width
            let h = stitched.height
            await MainActor.run {
                guard let self, self.stitchGeneration == gen else { return }
                self.stitchedPreviewPNG = png
                self.stitchedPixelWidth = w
                self.stitchedPixelHeight = h
            }
        }
    }

    // MARK: - Workshop 3 & 4 Synchronous Workbench Helpers (`TBX-P1-07..12`)

    public func runFormatJSON() {
        structuredError = nil
        do {
            structuredOutput = try ToolboxStructuredDataService.formatJSON(
                structuredInput,
                sortedKeys: structuredSortedKeys
            )
        } catch {
            structuredError = error.localizedDescription
        }
    }

    public func runMinifyJSON() {
        structuredError = nil
        do {
            structuredOutput = try ToolboxStructuredDataService.minifyJSON(
                structuredInput,
                sortedKeys: structuredSortedKeys
            )
        } catch {
            structuredError = error.localizedDescription
        }
    }

    public func runConvertStructuredData() {
        structuredError = nil
        do {
            structuredOutput = try ToolboxStructuredDataService.convert(
                structuredInput,
                from: structuredSourceFormat,
                to: structuredTargetFormat,
                sortedKeys: structuredSortedKeys
            )
        } catch {
            structuredError = error.localizedDescription
        }
    }

    public func runEncodeCodec() {
        codecError = nil
        codecOutput = ToolboxCodecService.encode(codecInput, kind: codecKind)
    }

    public func runDecodeCodec() {
        codecError = nil
        do {
            codecOutput = try ToolboxCodecService.decode(codecInput, kind: codecKind)
        } catch {
            codecError = error.localizedDescription
        }
    }

    public func decodeCodecDataURI() {
        codecError = nil
        do {
            codecDecodedImage = try ToolboxCodecService.decodeImageDataURIOrBase64(codecImageDataURI)
        } catch {
            codecDecodedImage = nil
            codecError = error.localizedDescription
        }
    }

    public func decodeJWT() {
        jwtError = nil
        let trimmed = jwtInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            jwtDecoded = nil
            return
        }
        do {
            jwtDecoded = try ToolboxJWTService.decode(
                trimmed,
                hmacSecret: jwtSecret.isEmpty ? nil : jwtSecret
            )
        } catch {
            jwtDecoded = nil
            jwtError = error.localizedDescription
        }
    }

    public func decodeBarcodes(from imageData: Data) async {
        guard let cg = ToolboxImageStudioService.decodeCGImage(from: imageData) else { return }
        isDecodingBarcode = true
        let found = await ToolboxBarcodeService.decode(in: cg)
        isDecodingBarcode = false
        qrDecodedResults = found
    }

    public func applyColorInput(_ raw: String) {
        colorInput = raw
        if let parsed = ToolboxColorWorkbenchService.parseColor(raw) {
            colorRGBA = parsed
        }
    }

    public func applyContrastBackgroundInput(_ raw: String) {
        colorContrastBGInput = raw
        if let parsed = ToolboxColorWorkbenchService.parseColor(raw) {
            colorContrastBG = parsed
        }
    }

    // MARK: - Phase 2 Actions: Timestamp & Cron (`TBX-P2-02`)

    public func setTimestampNow(isChinese: Bool = true) {
        let now = Date()
        let snap = ToolboxTimestampCronService.snapshot(for: now, referenceNow: now, isChinese: isChinese)
        timestampSnapshot = snap
        timestampInput = snap.unixSeconds
        timestampParseError = false
    }

    public func applyTimestampInput(_ raw: String, isChinese: Bool = true) {
        timestampInput = raw
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            timestampParseError = false
            return
        }
        if let parsed = ToolboxTimestampCronService.parseTimestamp(trimmed, isChinese: isChinese) {
            timestampSnapshot = parsed
            timestampParseError = false
        } else {
            timestampParseError = true
        }
    }

    public func evaluateCron(isChinese: Bool = true) {
        let tz: TimeZone = cronUseUTC ? (TimeZone(secondsFromGMT: 0) ?? .current) : .current
        switch ToolboxTimestampCronService.evaluateCron(cronExpression, count: 5, timeZone: tz, isChinese: isChinese) {
        case .success(let eval):
            cronEvaluation = eval
            cronError = nil
        case .failure(let err):
            cronEvaluation = nil
            cronError = err.localizedDescription
        }
    }

    // MARK: - Phase 2 Actions: Hash & Secure Random (`TBX-P2-03`)

    public func computeTextHashes() {
        hashSourceURL = nil
        guard !hashInputText.isEmpty else {
            hashDigestSet = nil
            return
        }
        hashDigestSet = ToolboxHashAndRandomService.hash(
            data: Data(hashInputText.utf8),
            sourceLabel: "toolbox.hash.sourceText"
        )
    }

    func runToolboxTask<T: Sendable>(
        kind: String,
        operation: @escaping @Sendable () async throws -> T
    ) async -> T? {
        var box: T?
        let taskID = await taskEngine.run(
            TaskSubmission(kind: kind, inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            let result = try await operation()
            await reportProgress(1.0)
            await MainActor.run { box = result }
            return []
        }
        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Operation failed")
            return nil
        }
        return box
    }

    public func computeFileHashes(url: URL) async {
        lastErrorMessage = nil
        hashSourceURL = url
        isComputingHash = true
        if let digests = await runToolboxTask(kind: "toolbox.hashFile", operation: {
            try ToolboxHashAndRandomService.hash(fileURL: url)
        }) {
            hashDigestSet = digests
        }
        isComputingHash = false
    }

    public func regenerateRandomSecrets() {
        let res = ToolboxHashAndRandomService.generateBatch(
            mode: randomMode,
            count: randomBatchCount,
            passwordOptions: randomPasswordOptions,
            tokenByteCount: randomTokenBytes
        )
        randomGeneratedLines = res.lines
        randomEntropyBits = res.entropyBits
    }

    // MARK: - Phase 2 Actions: Batch File Rename (`TBX-P2-05`)

    public func appendRenameFiles(_ urls: [URL]) {
        let existing = Set(renameSourceURLs.map(\.path))
        let fresh = urls.filter { !existing.contains($0.path) }
        renameSourceURLs.append(contentsOf: fresh)
    }

    public func moveRenameFile(at index: Int, offset: Int) {
        let dst = index + offset
        guard renameSourceURLs.indices.contains(index), renameSourceURLs.indices.contains(dst) else { return }
        let moved = renameSourceURLs.remove(at: index)
        renameSourceURLs.insert(moved, at: dst)
    }

    public func moveRenameFile(url: URL, offset: Int) {
        guard let index = renameSourceURLs.firstIndex(of: url) else { return }
        moveRenameFile(at: index, offset: offset)
    }

    public func removeRenameFile(at index: Int) {
        guard renameSourceURLs.indices.contains(index) else { return }
        renameSourceURLs.remove(at: index)
    }

    public func removeRenameFile(url: URL) {
        renameSourceURLs.removeAll { $0 == url }
    }

    @discardableResult
    public func exportRenamedCopies(to destinationFolder: URL) async -> [URL] {
        let preview = ToolboxBatchRenameService.preview(urls: renameSourceURLs, rule: renameRule)
        guard preview.canApply else { return [] }
        lastErrorMessage = nil
        let items = preview.items
        guard let exported = await runToolboxTask(kind: "toolbox.batchRename.export", operation: {
            try ToolboxBatchRenameService.exportRenamedCopies(items: items, to: destinationFolder)
        }) else {
            return []
        }
        lastStatusMessage = "\(exported.count)"
        return exported
    }

    @discardableResult
    public func applyInPlaceBatchRename() async -> Bool {
        let preview = ToolboxBatchRenameService.preview(urls: renameSourceURLs, rule: renameRule)
        guard preview.canApply else { return false }
        lastErrorMessage = nil
        let items = preview.items
        guard let undoBatch = await runToolboxTask(kind: "toolbox.batchRename.inPlace", operation: {
            try ToolboxBatchRenameService.applyInPlaceRename(items: items)
        }) else {
            return false
        }
        lastRenameUndoBatch = undoBatch
        let mapped = Dictionary(uniqueKeysWithValues: undoBatch.entries.map { ($0.originalURL.path, $0.currentURL) })
        renameSourceURLs = renameSourceURLs.map { mapped[$0.path] ?? $0 }
        lastStatusMessage = "\(undoBatch.entries.count)"
        return true
    }

    @discardableResult
    public func undoLastInPlaceRename() async -> Int {
        guard let batch = lastRenameUndoBatch else { return 0 }
        lastErrorMessage = nil
        guard let restored = await runToolboxTask(kind: "toolbox.batchRename.undo", operation: {
            try ToolboxBatchRenameService.undoInPlaceRename(batch)
        }) else {
            return 0
        }
        let mapped = Dictionary(uniqueKeysWithValues: batch.entries.map { ($0.currentURL.path, $0.originalURL) })
        renameSourceURLs = renameSourceURLs.map { mapped[$0.path] ?? $0 }
        lastRenameUndoBatch = nil
        lastStatusMessage = "\(restored)"
        return restored
    }

    // MARK: - Phase 2 Actions: EXIF Inspector & Scrubber (`TBX-P2-06`)

    public func appendEXIFImages(urls: [URL]) {
        guard !urls.isEmpty else { return }
        let priorTask = exifLoadTask
        exifLoadTask = Task { @MainActor [weak self] in
            await priorTask?.value
            let inspections: [ToolboxEXIFInspection] = await Task.detached(priority: .userInitiated) {
                urls.compactMap { url in
                    guard !Task.isCancelled else { return nil }
                    return try? ToolboxEXIFService.inspect(fileURL: url)
                }
            }.value
            guard !Task.isCancelled, let self else { return }
            for inspection in inspections {
                self.exifInspections.append(inspection)
                if self.exifSelectedID == nil { self.exifSelectedID = inspection.id }
            }
        }
    }

    public func appendEXIFImageEntry(_ entry: ToolboxImageEntry) {
        let inspection = ToolboxEXIFService.inspect(data: entry.data, filename: entry.name)
        exifInspections.append(inspection)
        if exifSelectedID == nil { exifSelectedID = inspection.id }
    }

    public func removeEXIFInspection(id: UUID) {
        exifInspections.removeAll { $0.id == id }
        if exifSelectedID == id {
            exifSelectedID = exifInspections.first?.id
        }
    }

    @discardableResult
    public func scrubAllEXIFImages(exportToFolder: URL?, saveToDesk: Bool) async -> [ToolboxEXIFScrubResult] {
        guard !exifInspections.isEmpty else { return [] }
        lastErrorMessage = nil
        isScrubbingEXIF = true
        let snapshot = exifInspections
        guard let scrubbed = await runToolboxTask(kind: "toolbox.exifScrub", operation: {
            let results = try snapshot.map { try ToolboxEXIFService.scrub(inspection: $0) }
            if let folder = exportToFolder {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for item in results {
                    let filenameURL = URL(fileURLWithPath: item.outputFilename)
                    let ext = filenameURL.pathExtension
                    let stem = ext.isEmpty
                        ? filenameURL.lastPathComponent
                        : filenameURL.deletingPathExtension().lastPathComponent
                    _ = try NonOverwritingExport.publish(
                        in: folder,
                        stem: stem.isEmpty ? "Scrubbed" : stem,
                        fileExtension: ext.isEmpty ? "png" : ext,
                        suffixSeparator: "-"
                    ) { staged in
                        try item.outputData.write(to: staged, options: .atomic)
                    }
                }
            }
            return results
        }) else {
            isScrubbingEXIF = false
            return []
        }

        exifScrubResults = scrubbed
        if saveToDesk {
            for item in scrubbed {
                let ext = (item.outputFilename as NSString).pathExtension
                _ = await publishBinaryAssetToDesk(
                    data: item.outputData,
                    filename: item.outputFilename,
                    fileExtension: ext.isEmpty ? "png" : ext,
                    kind: .image,
                    fingerprintPrefix: "toolbox-exif-clean",
                    searchHint: "\(item.pixelWidth)x\(item.pixelHeight)"
                )
            }
        }
        isScrubbingEXIF = false
        return scrubbed
    }

    // MARK: - Phase 3 Actions: Lightweight AV Transcode & GIF (`TBX-P3-01`)

    public func clearMediaFile() {
        mediaInfo = nil
        mediaTrimStart = 0
        mediaTrimEnd = 0
        lastMediaExport = nil
        lastGIFExport = nil
    }

    public func loadMediaFile(_ url: URL) async {
        lastErrorMessage = nil
        lastMediaExport = nil
        lastGIFExport = nil
        do {
            let info = try await ToolboxMediaTranscodeService.inspect(url: url)
            mediaInfo = info
            mediaTrimStart = 0
            mediaTrimEnd = info.durationSeconds
            if !info.hasVideo && info.hasAudio {
                mediaMode = .m4aAudio
            }
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
        }
    }

    @discardableResult
    public func runMediaMP4Export(to outputURL: URL) async -> ToolboxMediaExportResult? {
        guard let info = mediaInfo else { return nil }
        lastErrorMessage = nil
        isProcessingMedia = true
        let preset = mediaMP4Preset
        let start = mediaTrimStart
        let end = mediaTrimEnd
        let mute = mediaMuteAudio
        let res = await runToolboxTask(kind: "toolbox.media.mp4", operation: {
            try await ToolboxMediaTranscodeService.transcodeToMP4(
                sourceURL: info.sourceURL,
                outputURL: outputURL,
                preset: preset,
                trimStartSeconds: start,
                trimEndSeconds: end,
                muteAudio: mute
            )
        })
        lastMediaExport = res
        isProcessingMedia = false
        return res
    }

    @discardableResult
    public func runMediaM4AExport(to outputURL: URL) async -> ToolboxMediaExportResult? {
        guard let info = mediaInfo else { return nil }
        lastErrorMessage = nil
        isProcessingMedia = true
        let start = mediaTrimStart
        let end = mediaTrimEnd
        let res = await runToolboxTask(kind: "toolbox.media.m4a", operation: {
            try await ToolboxMediaTranscodeService.extractM4AAudio(
                sourceURL: info.sourceURL,
                outputURL: outputURL,
                trimStartSeconds: start,
                trimEndSeconds: end
            )
        })
        lastMediaExport = res
        isProcessingMedia = false
        return res
    }

    @discardableResult
    public func runMediaGIFExport(saveToURL: URL?, saveToDesk: Bool) async -> ToolboxGIFExportResult? {
        guard let info = mediaInfo else { return nil }
        lastErrorMessage = nil
        isProcessingMedia = true
        let start = mediaTrimStart
        let end = mediaTrimEnd
        let fps = Int(mediaGIFFPS.rounded())
        let maxW = mediaGIFMaxWidth
        guard let res = await runToolboxTask(kind: "toolbox.media.gif", operation: {
            let gif = try await ToolboxMediaTranscodeService.exportGIF(
                sourceURL: info.sourceURL,
                trimStartSeconds: start,
                trimEndSeconds: end,
                fps: fps,
                maxWidth: maxW
            )
            if let saveToURL {
                try gif.data.write(to: saveToURL, options: .atomic)
            }
            return gif
        }) else {
            isProcessingMedia = false
            return nil
        }

        lastGIFExport = res
        if saveToDesk {
            _ = await publishBinaryAssetToDesk(
                data: res.data,
                filename: res.suggestedFilename,
                fileExtension: "gif",
                kind: .image,
                fingerprintPrefix: "toolbox-media-gif",
                searchHint: "\(res.pixelWidth)x\(res.pixelHeight) \(res.frameCount)f"
            )
        }
        isProcessingMedia = false
        return res
    }

    // MARK: - Phase 3 Actions: App Icon & Multi-Scale Slicer (`TBX-P3-02`)

    public func regenerateIconPack() async {
        guard let source = iconSourceEntry else {
            iconPackResult = nil
            lastGeneratedIconOptions = nil
            lastGeneratedIconSourceID = nil
            return
        }
        lastErrorMessage = nil
        isGeneratingIcons = true
        let opts = iconOptions
        let sourceID = source.id
        let data = source.data
        if let pack = await runToolboxTask(kind: "toolbox.iconSlice", operation: {
            try ToolboxIconSlicerService.generatePack(from: data, options: opts)
        }) {
            iconPackResult = pack
            lastGeneratedIconOptions = opts
            lastGeneratedIconSourceID = sourceID
        } else {
            iconPackResult = nil
            lastGeneratedIconOptions = nil
            lastGeneratedIconSourceID = nil
        }
        isGeneratingIcons = false
    }

    private func ensureFreshIconPack() async -> ToolboxIconPackResult? {
        if iconPackResult == nil
            || lastGeneratedIconOptions != iconOptions
            || lastGeneratedIconSourceID != iconSourceEntry?.id {
            await regenerateIconPack()
        }
        return iconPackResult
    }

    @discardableResult
    public func exportIconPack(toFolder folderURL: URL) async -> Int {
        guard let pack = await ensureFreshIconPack() else { return 0 }
        lastErrorMessage = nil
        let written = await runToolboxTask(kind: "toolbox.iconSlice.export", operation: {
            try ToolboxIconSlicerService.writePack(pack, toFolder: folderURL)
        })
        return written?.count ?? 0
    }

    @discardableResult
    public func exportIconPackAsZip(to zipURL: URL?, saveToDesk: Bool) async -> Bool {
        guard let pack = await ensureFreshIconPack() else { return false }
        lastErrorMessage = nil
        let targetURL = zipURL ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("\(pack.baseName)-\(UUID().uuidString.prefix(6)).zip")
        defer {
            if zipURL == nil {
                try? FileManager.default.removeItem(at: targetURL)
            }
        }
        guard let zipData = await runToolboxTask(kind: "toolbox.iconSlice.zip", operation: {
            try ToolboxIconSlicerService.exportPackAsZip(pack, to: targetURL)
            return try Data(contentsOf: targetURL)
        }) else {
            return false
        }

        if saveToDesk {
            let name = "\(pack.baseName)-icons.zip"
            let published = await publishBinaryAssetToDesk(
                data: zipData,
                filename: name,
                fileExtension: "zip",
                kind: .file,
                fingerprintPrefix: "toolbox-icon-pack",
                searchHint: "\(pack.files.count) files \(ToolboxByteFormatter.format(Int64(zipData.count)))"
            )
            return published != nil
        }
        return true
    }

    nonisolated static func inferAssetKind(forExtension ext: String) -> AssetKind {
        let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "webp", "bmp"]
        if imageExtensions.contains(ext.lowercased()) {
            return .image
        }
        return .file
    }
}
