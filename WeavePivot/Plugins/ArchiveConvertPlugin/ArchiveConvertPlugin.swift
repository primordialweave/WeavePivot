import CoreGraphics
import CryptoKit
import Foundation
import Observation

// MARK: - Host Bridge & Workbench Models (`TBX-P1-00`, ADR-016)

/// Decoupled callbacks injected by `App/` composition root so `ArchiveConvertPlugin` never imports
/// sibling plugins (`ClipboardPlugin`, `DeskPlugin`, `CapturePlugin`) directly (`BKD-03`).
public struct ToolboxHostBridge: Sendable {
    public var isMistEnabled: Bool
    public var copyText: @MainActor (String) -> Void
    public var copyImage: @MainActor (Data, CGImage) -> Void
    public var pinImage: @MainActor (CGImage) -> Void
    public var readClipboardText: @MainActor () -> String?
    public var recentClipboardTexts: @MainActor (Int) -> [String]
    public var clipboardSuggestion: @MainActor () -> ToolboxClipboardSuggestion?
    public var deskImageAssets: @MainActor () -> [WeaveAsset]
    public var deskFileAssets: @MainActor () -> [WeaveAsset]
    public var customSensitivePatterns: @MainActor () -> [String]
    public var appendCustomSensitivePattern: @MainActor (String) -> Bool
    public var showToast: @MainActor (String, Bool) -> Void

    public init(
        isMistEnabled: Bool = false,
        copyText: @escaping @MainActor (String) -> Void = { _ in },
        copyImage: @escaping @MainActor (Data, CGImage) -> Void = { _, _ in },
        pinImage: @escaping @MainActor (CGImage) -> Void = { _ in },
        readClipboardText: @escaping @MainActor () -> String? = { nil },
        recentClipboardTexts: @escaping @MainActor (Int) -> [String] = { _ in [] },
        clipboardSuggestion: @escaping @MainActor () -> ToolboxClipboardSuggestion? = { nil },
        deskImageAssets: @escaping @MainActor () -> [WeaveAsset] = { [] },
        deskFileAssets: @escaping @MainActor () -> [WeaveAsset] = { [] },
        customSensitivePatterns: @escaping @MainActor () -> [String] = { [] },
        appendCustomSensitivePattern: @escaping @MainActor (String) -> Bool = { _ in false },
        showToast: @escaping @MainActor (String, Bool) -> Void = { _, _ in }
    ) {
        self.isMistEnabled = isMistEnabled
        self.copyText = copyText
        self.copyImage = copyImage
        self.pinImage = pinImage
        self.readClipboardText = readClipboardText
        self.recentClipboardTexts = recentClipboardTexts
        self.clipboardSuggestion = clipboardSuggestion
        self.deskImageAssets = deskImageAssets
        self.deskFileAssets = deskFileAssets
        self.customSensitivePatterns = customSensitivePatterns
        self.appendCustomSensitivePattern = appendCustomSensitivePattern
        self.showToast = showToast
    }
}

public struct ToolboxImageEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let data: Data
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(id: UUID = UUID(), name: String, data: Data, pixelWidth: Int, pixelHeight: Int) {
        self.id = id
        self.name = name
        self.data = data
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

public struct ToolboxCutoutResultItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sourceName: String
    public let outputFilename: String
    public let pngData: Data
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(
        id: UUID = UUID(),
        sourceName: String,
        outputFilename: String,
        pngData: Data,
        pixelWidth: Int,
        pixelHeight: Int
    ) {
        self.id = id
        self.sourceName = sourceName
        self.outputFilename = outputFilename
        self.pngData = pngData
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

public enum ToolboxOCRLanguagePreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case zhEn
    case zhHantEn
    case enOnly
    case jaEn

    public var id: String { rawValue }

    public var languages: [String] {
        switch self {
        case .zhEn: ["zh-Hans", "en-US"]
        case .zhHantEn: ["zh-Hant", "en-US"]
        case .enOnly: ["en-US"]
        case .jaEn: ["ja-JP", "en-US"]
        }
    }

    public var localizationKey: String {
        switch self {
        case .zhEn: "toolbox.ocr.lang.zhEn"
        case .zhHantEn: "toolbox.ocr.lang.zhHantEn"
        case .enOnly: "toolbox.ocr.lang.enOnly"
        case .jaEn: "toolbox.ocr.lang.jaEn"
        }
    }
}

/// Phase 1 Refactored Toolbox Store (`ARCH-01`, `TBX-P1-00..12`).
/// Strictly offline & non-destructive toward user source files (`ADR-006`, `ADR-009`).
@MainActor
@Observable
public final class ArchiveConvertStore {
    private static let favoritesDefaultsKey = "WeavePivot.Toolbox.FavoriteToolIDs"

    // MARK: - Style B Navigation & Favorites (`TBX-P1-00`)
    public var activeTool: ToolboxToolID? = nil
    public private(set) var favoriteTools: Set<ToolboxToolID> = []
    public private(set) var tasks: [TaskRecord] = []
    public private(set) var lastStatusMessage: String?
    public private(set) var lastErrorMessage: String?

    // MARK: - Workshop 1: Safe ZIP Bidirectional (`TBX-P1-02`)
    public private(set) var inspectedReport: ZipInspectionReport?
    public private(set) var inspectedArchiveURL: URL?
    public private(set) var isInspectingArchive = false
    public var selectedEntryIDs: Set<String> = []
    public var packSourceURLs: [URL] = []
    public var packArchiveBaseName: String = "WeavePivot-Archive"
    public var packExcludeMacJunk: Bool = true
    public private(set) var lastPackResult: ToolboxArchivePackResult?

    // MARK: - Workshop 1: PDF Toolbox (`TBX-P1-01`)
    public var pdfPages: [ToolboxPDFPageItem] = []
    public private(set) var isLoadingPDF = false
    public var pdfCompressEnabled = false
    public var pdfCompressDPI: Double = 144
    public var pdfSplitSourceURL: URL?
    public private(set) var pdfSplitPageCount: Int = 0
    public var pdfSplitRangeSpec: String = "1-2"
    public var pdfRenderFormat: ImageOutputFormat = .png
    public var pdfRenderDPI: Double = 144
    public var pdfImageEntries: [ToolboxImageEntry] = []

    // MARK: - Workshop 1: Batch OCR (`TBX-P1-03`)
    public var ocrSourceURLs: [URL] = []
    public var ocrSourceEntries: [ToolboxImageEntry] = []
    public var ocrLanguagePreset: ToolboxOCRLanguagePreset = .zhEn
    public var ocrCleanLineWraps: Bool = true
    public private(set) var isRunningOCR = false
    public private(set) var ocrResult: ToolboxOCRBatchResult?

    // MARK: - Workshop 2: Image Convert & Target-Size Compression (`TBX-P1-04`)
    public var selectedImageURLs: [URL] = []
    public var selectedImageDeskEntries: [ToolboxImageEntry] = []
    public var conversionOptions = ImageConversionOptions()
    /// Optional target maximum size in KB (e.g. `500` for `<= 500 KB`).
    public var imageTargetMaxKB: Int? = nil
    public private(set) var lastImageSummaries: [ToolboxImageConvertSummary] = []

    // MARK: - Workshop 2: AI Foreground Cutout (`TBX-P1-05`)
    public var cutoutInputs: [ToolboxImageEntry] = []
    /// `nil` means transparent RGBA PNG; non-nil composites over solid sRGB color.
    public var cutoutBackgroundHex: UInt32? = nil
    public private(set) var cutoutResults: [ToolboxCutoutResultItem] = []
    public private(set) var isRunningCutout = false

    // MARK: - Workshop 2: Multi-Image Stitch (`TBX-P1-06`)
    public var stitchEntries: [ToolboxImageEntry] = []
    public var stitchLayout: ToolboxStitchLayout = .vertical
    public var stitchSpacing: Double = 16
    public var stitchCornerRadius: Double = 0
    public var stitchBackgroundHex: UInt32? = 0xF4F7F6
    public private(set) var stitchedPreviewPNG: Data?
    public private(set) var stitchedPixelWidth: Int = 0
    public private(set) var stitchedPixelHeight: Int = 0

    // MARK: - Workshop 3: Dev & Data Workbenches (`TBX-P1-07..10`)
    public var structuredSourceFormat: ToolboxStructuredFormat = .json
    public var structuredTargetFormat: ToolboxStructuredFormat = .yaml
    public var structuredSortedKeys: Bool = true
    public var structuredInput: String = ""
    public var structuredOutput: String = ""
    public var structuredError: String?

    public var codecKind: ToolboxCodecKind = .base64
    public var codecInput: String = ""
    public var codecOutput: String = ""
    public var codecError: String?
    public var codecImageDataURI: String = ""
    public var codecDecodedImage: ToolboxDecodedImagePayload?

    public var jwtInput: String = ""
    public var jwtSecret: String = ""
    public var jwtDecoded: ToolboxJWTDecoded?
    public var jwtError: String?

    public var redactInput: String = ""
    public var redactStyle: ToolboxRedactStyle = .taggedPlaceholder
    public var redactCategories: Set<ToolboxRedactCategory> = Set(ToolboxRedactCategory.allCases)

    // MARK: - Workshop 4: QR / Barcode & Color Workbench (`TBX-P1-11..12`)
    public var qrPayload: String = ""
    public var qrSymbology: ToolboxBarcodeSymbology = .qrCode
    public var qrCorrectionLevel: ToolboxQRCorrectionLevel = .medium
    public var qrForegroundHex: UInt32 = 0x102924
    public var qrWiFiSSID: String = ""
    public var qrWiFiPassword: String = ""
    public var qrWiFiSecurity: String = "WPA"
    public var qrWiFiHidden: Bool = false
    public private(set) var qrDecodedResults: [ToolboxDecodedBarcode] = []
    public private(set) var isDecodingBarcode = false

    public var colorInput: String = "#4FB08E"
    public var colorRGBA: WeaveRGBA = WeaveRGBA(hex: 0x4FB08E)
    public var colorContrastBGInput: String = "#FFFFFF"
    public var colorContrastBG: WeaveRGBA = WeaveRGBA(hex: 0xFFFFFF)

    // MARK: - Phase 2: Diff / Timestamp & Cron / Hash & Random / Regex / Batch Rename / EXIF (`TBX-P2-01..06`)
    public var diffLeftText: String = ""
    public var diffRightText: String = ""
    public var diffOptions = ToolboxDiffOptions()

    public var timestampInput: String = ""
    public var timestampSnapshot: ToolboxTimestampSnapshot = ToolboxTimestampCronService.snapshot(for: Date())
    public var timestampParseError: Bool = false
    public var cronExpression: String = "0 9 * * 1-5"
    public var cronUseUTC: Bool = false
    public var cronEvaluation: ToolboxCronEvaluation?
    public var cronError: String?

    public var hashInputText: String = ""
    public var hashSourceURL: URL?
    public var hashExpectedInput: String = ""
    public private(set) var hashDigestSet: ToolboxHashDigestSet?
    public private(set) var isComputingHash = false
    public var randomMode: ToolboxRandomMode = .uuidV7
    public var randomBatchCount: Int = 5
    public var randomPasswordOptions = ToolboxPasswordOptions()
    public var randomTokenBytes: Int = 32
    public private(set) var randomGeneratedLines: [String] = []
    public private(set) var randomEntropyBits: Double = 74.0

    public var regexPattern: String = #"([A-Za-z0-9._%+\-]+)@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})"#
    public var regexTestText: String = ""
    public var regexReplacement: String = "$1@[REDACTED]"
    public var regexOptions = ToolboxRegexOptions()

    public var renameSourceURLs: [URL] = []
    public var renameRule = ToolboxBatchRenameRule()
    public private(set) var lastRenameUndoBatch: ToolboxRenameUndoBatch?

    public var exifInspections: [ToolboxEXIFInspection] = []
    public var exifSelectedID: UUID?
    public private(set) var exifScrubResults: [ToolboxEXIFScrubResult] = []
    public private(set) var isScrubbingEXIF = false

    // MARK: - Phase 3: Lightweight AV Transcode & App Icon Slicer (`TBX-P3-01..02`)
    public private(set) var mediaInfo: ToolboxMediaInfo?
    public var mediaMode: ToolboxMediaOutputMode = .mp4
    public var mediaMP4Preset: ToolboxMP4Preset = .h264_1080p
    public var mediaMuteAudio: Bool = false
    public var mediaTrimStart: Double = 0
    public var mediaTrimEnd: Double = 0
    public var mediaGIFFPS: Double = 10
    public var mediaGIFMaxWidth: Int = 480
    public private(set) var isProcessingMedia = false
    public private(set) var lastMediaExport: ToolboxMediaExportResult?
    public private(set) var lastGIFExport: ToolboxGIFExportResult?

    public var iconSourceEntry: ToolboxImageEntry?
    public var iconOptions = ToolboxIconSliceOptions()
    public private(set) var iconPackResult: ToolboxIconPackResult?
    public private(set) var isGeneratingIcons = false

    // MARK: - Services & Internals
    @ObservationIgnored public private(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let zipService: SafeZipArchiveService
    @ObservationIgnored public let imageConverter: ImageConversionService
    @ObservationIgnored public var onAssetsProduced: @MainActor ([WeaveAsset]) -> Void
    @ObservationIgnored private let persistsFavorites: Bool
    @ObservationIgnored private var taskStreamTask: Task<Void, Never>?
    @ObservationIgnored private var inspectionTask: Task<Void, Never>?
    @ObservationIgnored private var pdfLoadTask: Task<Void, Never>?
    @ObservationIgnored private var stitchPreviewTask: Task<Void, Never>?
    @ObservationIgnored private var stitchGeneration: UInt64 = 0

    public init(
        repository: SQLiteAssetRepository,
        taskEngine: TaskEngine,
        zipService: SafeZipArchiveService = SafeZipArchiveService(),
        imageConverter: ImageConversionService = ImageConversionService(),
        persistsFavorites: Bool = false,
        onAssetsProduced: @escaping @MainActor ([WeaveAsset]) -> Void = { _ in }
    ) {
        self.repository = repository
        self.taskEngine = taskEngine
        self.zipService = zipService
        self.imageConverter = imageConverter
        self.persistsFavorites = persistsFavorites
        self.onAssetsProduced = onAssetsProduced
        if persistsFavorites,
           let saved = UserDefaults.standard.stringArray(forKey: Self.favoritesDefaultsKey) {
            self.favoriteTools = Set(saved.compactMap(ToolboxToolID.init(rawValue:)))
        }
    }

    public func replaceRepository(_ repository: SQLiteAssetRepository) {
        self.repository = repository
    }

    public func observeTasks() {
        guard taskStreamTask == nil else { return }
        let stream = taskEngine.snapshots()
        taskStreamTask = Task { @MainActor [weak self] in
            for await snapshot in stream {
                guard !Task.isCancelled, let self else { break }
                self.tasks = snapshot.filter {
                    $0.kind.hasPrefix("archive.") || $0.kind.hasPrefix("toolbox.")
                }
            }
        }
    }

    public func stopObservingTasks() {
        taskStreamTask?.cancel()
        taskStreamTask = nil
        inspectionTask?.cancel()
        inspectionTask = nil
        pdfLoadTask?.cancel()
        pdfLoadTask = nil
        stitchPreviewTask?.cancel()
        stitchPreviewTask = nil
        isInspectingArchive = false
        isLoadingPDF = false
    }

    public func cancelTask(id: UUID) async {
        await taskEngine.cancel(id: id)
    }

    // MARK: - Navigation & Smart Clipboard Intake

    public func openTool(_ tool: ToolboxToolID) {
        lastErrorMessage = nil
        lastStatusMessage = nil
        activeTool = tool
    }

    public func returnToOverview() {
        lastErrorMessage = nil
        lastStatusMessage = nil
        activeTool = nil
    }

    public func toggleFavorite(_ tool: ToolboxToolID) {
        if favoriteTools.contains(tool) {
            favoriteTools.remove(tool)
        } else {
            favoriteTools.insert(tool)
        }
        if persistsFavorites {
            UserDefaults.standard.set(favoriteTools.map(\.rawValue).sorted(), forKey: Self.favoritesDefaultsKey)
        }
    }

    public func applyClipboardSuggestion(_ suggestion: ToolboxClipboardSuggestion) {
        openTool(suggestion.toolID)
        switch suggestion.toolID {
        case .zipTool:
            if let url = suggestion.fileURL { inspectArchive(url: url) }
        case .pdfToolbox:
            if let url = suggestion.fileURL { appendPDFs([url]) }
        case .imageConvert:
            if let url = suggestion.fileURL { setSelectedImages([url]) }
        case .structuredData:
            if let text = suggestion.textPayload {
                structuredSourceFormat = .json
                structuredInput = text
                runFormatJSON()
            }
        case .universalCodec:
            if let text = suggestion.textPayload {
                codecImageDataURI = text
                decodeCodecDataURI()
            }
        case .jwtInspector:
            if let text = suggestion.textPayload {
                jwtInput = text
                decodeJWT()
            }
        case .textRedactor:
            if let text = suggestion.textPayload {
                redactInput = text
            }
        case .qrBarcode:
            if let text = suggestion.textPayload {
                qrPayload = text
            }
        case .colorWorkbench:
            if let text = suggestion.textPayload {
                applyColorInput(text)
            }
        case .timestampCron:
            if let text = suggestion.textPayload {
                if ToolboxTimestampCronService.looksLikeCronExpression(text) {
                    cronExpression = text
                    evaluateCron()
                } else {
                    applyTimestampInput(text)
                }
            }
        case .hashRandom:
            if let text = suggestion.textPayload {
                hashExpectedInput = text
            }
        case .mediaTranscode:
            if let url = suggestion.fileURL {
                Task { await loadMediaFile(url) }
            }
        case .batchOCR, .aiCutout, .imageStitch, .textDiff, .regexLab, .batchRename, .exifScrubber, .iconSlicer:
            break
        }
    }

    // MARK: - Shared Asset Loading & Publishing Helpers

    public func loadImageEntry(from asset: WeaveAsset) async -> ToolboxImageEntry? {
        let data: Data?
        switch asset.payloadLocation {
        case .managedBlob(let blobID, let ext):
            data = try? await repository.readManagedBlob(id: blobID, fileExtension: ext)
        case .externalReference(let bookmark, let lastPath):
            if let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath) {
                data = try? Data(contentsOf: url)
            } else {
                data = nil
            }
        case .inlineText:
            data = nil
        }
        guard let data, let cg = ToolboxImageStudioService.decodeCGImage(from: data) else { return nil }
        return ToolboxImageEntry(
            name: asset.defaultDisplayTitle,
            data: data,
            pixelWidth: cg.width,
            pixelHeight: cg.height
        )
    }

    public func loadImageEntries(from urls: [URL]) -> [ToolboxImageEntry] {
        urls.compactMap { rawURL -> ToolboxImageEntry? in
            guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(rawURL),
                  let data = try? Data(contentsOf: safeURL),
                  let cg = ToolboxImageStudioService.decodeCGImage(from: data) else {
                return nil
            }
            return ToolboxImageEntry(
                name: safeURL.lastPathComponent,
                data: data,
                pixelWidth: cg.width,
                pixelHeight: cg.height
            )
        }
    }

    @discardableResult
    public func publishTextToDesk(_ text: String, title: String) async -> WeaveAsset? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let digest = ManagedBlobStore.sha256Hex(of: Data(trimmed.utf8))
        let now = Date()
        let asset = WeaveAsset(
            id: UUID(),
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText(text),
            contentFingerprint: "toolbox-text:\(digest)",
            sourceBundleID: Bundle.main.bundleIdentifier,
            isPinned: false,
            sourceAvailability: .available,
            byteCount: Int64(text.utf8.count),
            createdAt: now,
            updatedAt: now
        )
        do {
            let stored = try await repository.upsert(asset, title: title, searchText: "\(title)\n\(trimmed.prefix(500))")
            onAssetsProduced([stored])
            return stored
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func publishBinaryAssetToDesk(
        data: Data,
        filename: String,
        fileExtension: String,
        kind: AssetKind,
        fingerprintPrefix: String,
        searchHint: String = ""
    ) async -> WeaveAsset? {
        guard !data.isEmpty else { return nil }
        let cleanExt = ManagedBlobStore.sanitizeExtension(fileExtension)
        let digest = ManagedBlobStore.sha256Hex(of: data)
        let now = Date()
        let asset = WeaveAsset(
            id: UUID(),
            kind: kind,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: cleanExt),
            contentFingerprint: "\(fingerprintPrefix):\(digest)",
            sourceBundleID: Bundle.main.bundleIdentifier,
            isPinned: false,
            sourceAvailability: .available,
            byteCount: Int64(data.count),
            createdAt: now,
            updatedAt: now
        )
        do {
            let stored = try await repository.publishManagedAssets([
                .init(
                    asset: asset,
                    title: filename,
                    searchText: searchHint.isEmpty ? filename : "\(filename) \(searchHint)",
                    blobData: data
                )
            ])
            if !stored.isEmpty { onAssetsProduced(stored) }
            return stored.first
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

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
            lastErrorMessage = "Archive failed security preflight"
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
            lastErrorMessage = "Archive failed security preflight"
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
        guard let packed = resultBox else { return nil }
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
        if let pages = try? ToolboxPDFService.inspectPages(from: safeURL, thumbnailMaxDimension: 48) {
            pdfSplitSourceURL = safeURL
            pdfSplitPageCount = pages.count
            pdfSplitRangeSpec = pages.count > 1 ? "1-\(min(2, pages.count))" : "1"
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
        guard let url = pdfSplitSourceURL, pdfSplitPageCount > 0 else { return [] }
        let ranges: [ClosedRange<Int>] = everyPage
            ? (1...pdfSplitPageCount).map { $0...$0 }
            : ToolboxPDFService.parsePageRanges(pdfSplitRangeSpec, pageCount: pdfSplitPageCount)
        guard !ranges.isEmpty else {
            lastErrorMessage = "Invalid page range"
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
            for part in parts {
                let stem = URL(fileURLWithPath: part.suggestedFilename).deletingPathExtension().lastPathComponent
                _ = try? NonOverwritingExport.publish(
                    in: directory, stem: stem, fileExtension: "pdf", suffixSeparator: "-"
                ) { staged in
                    try part.data.write(to: staged, options: .atomic)
                }
            }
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
        let entries = pdfImageEntries
        guard !entries.isEmpty else { return nil }
        let images = entries.compactMap { ToolboxImageStudioService.decodeCGImage(from: $0.data) }
        guard let pdfData = ToolboxPDFService.imagesToPDF(images: images, title: "WeavePivot-Images") else {
            lastErrorMessage = "Failed to generate PDF from images"
            return nil
        }
        if let directory {
            _ = try? NonOverwritingExport.publish(
                in: directory, stem: "WeavePivot-Images", fileExtension: "pdf", suffixSeparator: "-"
            ) { staged in
                try pdfData.write(to: staged, options: .atomic)
            }
            return nil
        }
        return await publishBinaryAssetToDesk(
            data: pdfData,
            filename: "WeavePivot-Images.pdf",
            fileExtension: "pdf",
            kind: .file,
            fingerprintPrefix: "toolbox-img2pdf",
            searchHint: "\(images.count) images"
        )
    }

    @discardableResult
    public func renderPDFToImages(toFolder directory: URL? = nil) async -> [WeaveAsset] {
        lastErrorMessage = nil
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
            for page in rendered {
                let stem = URL(fileURLWithPath: page.suggestedFilename).deletingPathExtension().lastPathComponent
                _ = try? NonOverwritingExport.publish(
                    in: directory, stem: stem, fileExtension: page.format.fileExtension, suffixSeparator: "-"
                ) { staged in
                    try page.data.write(to: staged, options: .atomic)
                }
            }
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
        let fileInputs = selectedImageURLs
        let deskInputs = selectedImageDeskEntries
        guard !fileInputs.isEmpty || !deskInputs.isEmpty else { return [] }

        let repo = repository
        let converter = imageConverter
        let options = conversionOptions
        let targetBytes = imageTargetMaxKB.map { $0 * 1024 }
        var produced: [WeaveAsset] = []
        var summaries: [ToolboxImageConvertSummary] = []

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
                    _ = try NonOverwritingExport.publish(
                        in: exportFolder,
                        stem: stem,
                        fileExtension: output.format.fileExtension,
                        suffixSeparator: "-"
                    ) { staged in
                        try output.data.write(to: staged, options: .atomic)
                    }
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
            await MainActor.run {
                produced = finalCreated
                summaries = finalSummaries
            }
            return created.map(\.id)
        }

        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Conversion failed")
        }
        lastImageSummaries = summaries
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
        hashDigestSet = ToolboxHashAndRandomService.hash(data: Data(hashInputText.utf8), sourceLabel: "Text")
    }

    private func runToolboxTask<T: Sendable>(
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

    public func removeRenameFile(at index: Int) {
        guard renameSourceURLs.indices.contains(index) else { return }
        renameSourceURLs.remove(at: index)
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
        for url in urls {
            if let inspection = try? ToolboxEXIFService.inspect(fileURL: url) {
                exifInspections.append(inspection)
                if exifSelectedID == nil { exifSelectedID = inspection.id }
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
                    try item.outputData.write(to: folder.appendingPathComponent(item.outputFilename), options: .atomic)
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
            return
        }
        lastErrorMessage = nil
        isGeneratingIcons = true
        let opts = iconOptions
        let data = source.data
        if let pack = await runToolboxTask(kind: "toolbox.iconSlice", operation: {
            try ToolboxIconSlicerService.generatePack(from: data, options: opts)
        }) {
            iconPackResult = pack
        }
        isGeneratingIcons = false
    }

    @discardableResult
    public func exportIconPack(toFolder folderURL: URL) async -> Int {
        if iconPackResult == nil { await regenerateIconPack() }
        guard let pack = iconPackResult else { return 0 }
        lastErrorMessage = nil
        let written = await runToolboxTask(kind: "toolbox.iconSlice.export", operation: {
            try ToolboxIconSlicerService.writePack(pack, toFolder: folderURL)
        })
        return written?.count ?? 0
    }

    @discardableResult
    public func exportIconPackAsZip(to zipURL: URL?, saveToDesk: Bool) async -> Bool {
        if iconPackResult == nil { await regenerateIconPack() }
        guard let pack = iconPackResult else { return false }
        lastErrorMessage = nil
        let targetURL = zipURL ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("\(pack.baseName)-\(UUID().uuidString.prefix(6)).zip")
        guard let zipData = await runToolboxTask(kind: "toolbox.iconSlice.zip", operation: {
            try ToolboxIconSlicerService.exportPackAsZip(pack, to: targetURL)
            return try Data(contentsOf: targetURL)
        }) else {
            return false
        }

        if saveToDesk {
            let name = "\(pack.baseName)-icons.zip"
            _ = await publishBinaryAssetToDesk(
                data: zipData,
                filename: name,
                fileExtension: "zip",
                kind: .file,
                fingerprintPrefix: "toolbox-icon-pack",
                searchHint: "\(pack.files.count) files \(ToolboxByteFormatter.format(Int64(zipData.count)))"
            )
            if zipURL == nil {
                try? FileManager.default.removeItem(at: targetURL)
            }
        }
        return true
    }

    nonisolated private static func inferAssetKind(forExtension ext: String) -> AssetKind {
        let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "webp", "bmp"]
        if imageExtensions.contains(ext.lowercased()) {
            return .image
        }
        return .file
    }
}

/// Decoupled host navigation & localization hooks injected by `App/` so `ArchiveConvertPlugin`
/// never imports AppKit shell views or sibling plugins (`BKD-03`, `ADR-016`).
public struct ArchiveConvertPluginHostActions: Sendable {
    public var openToolboxHub: @MainActor (ToolboxToolID?) -> Void
    public var localize: @Sendable (String) -> String

    public init(
        openToolboxHub: @escaping @MainActor (ToolboxToolID?) -> Void = { _ in },
        localize: @escaping @Sendable (String) -> String = { $0 }
    ) {
        self.openToolboxHub = openToolboxHub
        self.localize = localize
    }
}

/// Built-in Offline Toolbox Plugin (`ARCH-01`, `TBX-P1-00..12`, `TBX-P2-01..06`, `TBX-P3-01..02`, `ADR-016`, `ADR-022`).
/// Upgraded to full microkernel contracts: 6 composable executable Flow steps, 7 instant Weft asset transforms,
/// Desk right-click & batch actions, 20-tool federated search with Pinyin matching, Desk context suggestions,
/// declarative Settings + live `PluginSettingsObserving`, `weavepivot://` deep links, and redacted diagnostics.
public final class ArchiveConvertPlugin: @unchecked Sendable,
    WeavePlugin,
    HubSidebarContributing,
    FlowStepExecuting,
    QuickCommandExecuting,
    DeskContextExecuting,
    AssetTransformContributing,
    WorkspaceSearchContributing,
    ContextSuggestionContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DeepLinkContributing,
    DiagnosticContributing
{
    public static let pluginID = "builtin.archiveConvert"

    public let manifest: PluginManifest
    public let sidebarItem = HubSidebarDescriptor(
        id: "toolbox",
        titleKey: "toolbox.sidebar.title",
        iconName: "toolbox",
        order: 25
    )
    public let flowSteps: [FlowStepDescriptor] = [
        FlowStepDescriptor(
            id: "toolbox.jsonFormat",
            titleKey: "plugin.toolbox.flow.jsonFormat",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "jsonBraces",
            parameters: [
                PluginSettingField(
                    id: "compact",
                    titleKey: "plugin.toolbox.param.compact",
                    control: .toggle(defaultValue: false)
                ),
                PluginSettingField(
                    id: "sortedKeys",
                    titleKey: "plugin.toolbox.param.sortedKeys",
                    control: .toggle(defaultValue: true)
                )
            ],
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "json format minify pretty geshihua 格式化"
        ),
        FlowStepDescriptor(
            id: "toolbox.structuredConvert",
            titleKey: "plugin.toolbox.flow.structuredConvert",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "dataConvert",
            parameters: [
                PluginSettingField(
                    id: "sourceFormat",
                    titleKey: "plugin.toolbox.param.sourceFormat",
                    control: .dropdown(
                        options: [
                            PluginSettingOption(id: "json", titleKey: "toolbox.format.json"),
                            PluginSettingOption(id: "yaml", titleKey: "toolbox.format.yaml"),
                            PluginSettingOption(id: "plistXML", titleKey: "toolbox.format.plist"),
                            PluginSettingOption(id: "csv", titleKey: "toolbox.format.csv")
                        ],
                        defaultOptionID: "json"
                    )
                ),
                PluginSettingField(
                    id: "targetFormat",
                    titleKey: "plugin.toolbox.param.targetFormat",
                    control: .dropdown(
                        options: [
                            PluginSettingOption(id: "yaml", titleKey: "toolbox.format.yaml"),
                            PluginSettingOption(id: "json", titleKey: "toolbox.format.json"),
                            PluginSettingOption(id: "plistXML", titleKey: "toolbox.format.plist"),
                            PluginSettingOption(id: "csv", titleKey: "toolbox.format.csv")
                        ],
                        defaultOptionID: "yaml"
                    )
                )
            ],
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "json yaml plist csv convert zhuanhuan 结构化 互转"
        ),
        FlowStepDescriptor(
            id: "toolbox.base64Codec",
            titleKey: "plugin.toolbox.flow.base64Codec",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "base64",
            parameters: [
                PluginSettingField(
                    id: "mode",
                    titleKey: "plugin.toolbox.param.codecMode",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: "encode", titleKey: "plugin.toolbox.param.encode"),
                            PluginSettingOption(id: "decode", titleKey: "plugin.toolbox.param.decode")
                        ],
                        defaultOptionID: "encode"
                    )
                )
            ],
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "base64 encode decode bianma jiema 编解码"
        ),
        FlowStepDescriptor(
            id: "toolbox.regexReplace",
            titleKey: "plugin.toolbox.flow.regexReplace",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "regexSparkles",
            parameters: [
                PluginSettingField(
                    id: "pattern",
                    titleKey: "plugin.toolbox.param.regexPattern",
                    control: .text(placeholderKey: "plugin.toolbox.param.regexPattern", defaultValue: "", monospaced: true)
                ),
                PluginSettingField(
                    id: "replacement",
                    titleKey: "plugin.toolbox.param.regexReplacement",
                    control: .text(placeholderKey: "plugin.toolbox.param.regexReplacement", defaultValue: "", monospaced: true)
                )
            ],
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "regex replace pattern zhengze tihuan 正则 替换"
        ),
        FlowStepDescriptor(
            id: "toolbox.textRedact",
            titleKey: "plugin.toolbox.flow.textRedact",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "textRedact",
            parameters: [
                PluginSettingField(
                    id: "style",
                    titleKey: "plugin.toolbox.param.redactStyle",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: ToolboxRedactStyle.taggedPlaceholder.rawValue, titleKey: ToolboxRedactStyle.taggedPlaceholder.localizationKey),
                            PluginSettingOption(id: ToolboxRedactStyle.maskedKeepEnds.rawValue, titleKey: ToolboxRedactStyle.maskedKeepEnds.localizationKey),
                            PluginSettingOption(id: ToolboxRedactStyle.solidBlocks.rawValue, titleKey: ToolboxRedactStyle.solidBlocks.localizationKey)
                        ],
                        defaultOptionID: ToolboxRedactStyle.taggedPlaceholder.rawValue
                    )
                )
            ],
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "redact privacy log mask secret tuomin xigao 脱敏 洗稿"
        ),
        FlowStepDescriptor(
            id: "toolbox.sha256Hash",
            titleKey: "plugin.toolbox.flow.sha256Hash",
            inputTypeIdentifiers: ["public.item"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "hashChecksum",
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "sha256 hash checksum digest jiaoyan 哈希 校验和"
        ),
        FlowStepDescriptor(
            id: "toolbox.exifScrub",
            titleKey: "plugin.toolbox.flow.exifScrub",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "exifScrub",
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "exif gps metadata scrub clean xibai 洗白 元数据"
        ),
        FlowStepDescriptor(
            id: "toolbox.aiCutout",
            titleKey: "plugin.toolbox.flow.aiCutout",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "subjectCutout",
            parameters: [
                PluginSettingField(
                    id: "background",
                    titleKey: "plugin.toolbox.param.cutoutBg",
                    control: .dropdown(
                        options: [
                            PluginSettingOption(id: "transparent", titleKey: "toolbox.cutout.bg.transparent"),
                            PluginSettingOption(id: "white", titleKey: "toolbox.cutout.bg.white"),
                            PluginSettingOption(id: "xuan", titleKey: "toolbox.cutout.bg.xuan"),
                            PluginSettingOption(id: "celadon", titleKey: "toolbox.cutout.bg.celadon"),
                            PluginSettingOption(id: "obsidian", titleKey: "toolbox.cutout.bg.obsidian")
                        ],
                        defaultOptionID: "transparent"
                    )
                )
            ],
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "ai cutout foreground background remove koutu 抠图 去背景"
        ),
        FlowStepDescriptor(
            id: "toolbox.imageTargetCompress",
            titleKey: "plugin.toolbox.flow.imageTargetCompress",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "compressImage",
            parameters: [
                PluginSettingField(
                    id: "format",
                    titleKey: "toolbox.image.format",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: "jpeg", titleKey: "capture.format.jpeg"),
                            PluginSettingOption(id: "heic", titleKey: "capture.format.heic"),
                            PluginSettingOption(id: "png", titleKey: "capture.format.png")
                        ],
                        defaultOptionID: "jpeg"
                    )
                ),
                PluginSettingField(
                    id: "targetKB",
                    titleKey: "plugin.toolbox.param.targetKB",
                    control: .slider(min: 100, max: 2048, step: 100, unit: " KB", defaultValue: 500)
                )
            ],
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "compress image target size kb yasuo 压缩 体积上限"
        ),
        FlowStepDescriptor(
            id: "toolbox.pdfMerge",
            titleKey: "plugin.toolbox.flow.pdfMerge",
            inputTypeIdentifiers: ["com.adobe.pdf"],
            outputTypeIdentifiers: ["com.adobe.pdf"],
            iconName: "document",
            parameters: [
                PluginSettingField(
                    id: "documentName",
                    titleKey: "plugin.toolbox.param.documentName",
                    control: .text(placeholderKey: "WeavePivot-Merged", defaultValue: "WeavePivot-Merged", monospaced: false)
                )
            ],
            category: .document,
            supportsPerItemConcurrency: false,
            keywords: "pdf merge combine hebing 合并PDF"
        ),
        FlowStepDescriptor(
            id: "toolbox.pdfRenderImages",
            titleKey: "plugin.toolbox.flow.pdfRenderImages",
            inputTypeIdentifiers: ["com.adobe.pdf"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "pdfToImage",
            parameters: [
                PluginSettingField(
                    id: "format",
                    titleKey: "toolbox.image.format",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: "png", titleKey: "capture.format.png"),
                            PluginSettingOption(id: "jpeg", titleKey: "capture.format.jpeg")
                        ],
                        defaultOptionID: "png"
                    )
                ),
                PluginSettingField(
                    id: "dpi",
                    titleKey: "plugin.toolbox.param.renderDPI",
                    control: .slider(min: 72, max: 288, step: 36, unit: " DPI", defaultValue: 144)
                )
            ],
            category: .document,
            supportsPerItemConcurrency: false,
            keywords: "pdf render image png jpeg zhuan 渲染 转图片"
        ),
        FlowStepDescriptor(
            id: "toolbox.videoToGIF",
            titleKey: "plugin.toolbox.flow.videoToGIF",
            inputTypeIdentifiers: ["public.movie"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "videoToGif",
            parameters: [
                PluginSettingField(
                    id: "fps",
                    titleKey: "plugin.toolbox.param.gifFPS",
                    control: .slider(min: 6, max: 20, step: 2, unit: " fps", defaultValue: 10)
                ),
                PluginSettingField(
                    id: "maxWidth",
                    titleKey: "plugin.toolbox.param.gifMaxWidth",
                    control: .slider(min: 320, max: 960, step: 80, unit: " px", defaultValue: 480)
                )
            ],
            category: .imageMedia,
            supportsPerItemConcurrency: false,
            keywords: "video mp4 mov gif convert shipin 动图 转GIF"
        ),
        FlowStepDescriptor(
            id: "archive.imageConvert",
            titleKey: "toolbox.image.convert",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "convert",
            parameters: [
                PluginSettingField(
                    id: "format",
                    titleKey: "toolbox.image.convert",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: "png", titleKey: "capture.format.png"),
                            PluginSettingOption(id: "jpeg", titleKey: "capture.format.jpeg"),
                            PluginSettingOption(id: "heic", titleKey: "capture.format.heic")
                        ],
                        defaultOptionID: "jpeg"
                    )
                )
            ],
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "image convert png jpeg heic"
        )
    ]
    public let quickCommands: [QuickCommandDescriptor] = [
        QuickCommandDescriptor(
            id: "toolbox.open",
            titleKey: "toolbox.sidebar.title",
            iconSystemName: "toolbox"
        ),
        QuickCommandDescriptor(
            id: "toolbox.open.structuredData",
            titleKey: "toolbox.tool.structuredData.title",
            iconSystemName: "jsonBraces"
        ),
        QuickCommandDescriptor(
            id: "toolbox.open.exifScrubber",
            titleKey: "toolbox.tool.exifScrubber.title",
            iconSystemName: "exifScrub"
        ),
        QuickCommandDescriptor(
            id: "toolbox.open.jwtInspector",
            titleKey: "toolbox.tool.jwtInspector.title",
            iconSystemName: "jwtToken"
        )
    ]
    public let deskContextActions: [DeskContextActionDescriptor] = [
        DeskContextActionDescriptor(
            id: "toolbox.desk.inspectZip",
            titleKey: "plugin.toolbox.context.inspectZip",
            supportedTypeIdentifiers: ["public.zip-archive"],
            iconSystemName: "unarchive"
        ),
        DeskContextActionDescriptor(
            id: "toolbox.desk.scrubExif",
            titleKey: "plugin.toolbox.context.scrubExif",
            supportedTypeIdentifiers: ["public.image"],
            iconSystemName: "exifScrub"
        ),
        DeskContextActionDescriptor(
            id: "toolbox.desk.openInStructured",
            titleKey: "plugin.toolbox.context.openInStructured",
            supportedTypeIdentifiers: ["public.utf8-plain-text"],
            iconSystemName: "jsonBraces"
        ),
        DeskContextActionDescriptor(
            id: "toolbox.desk.computeHash",
            titleKey: "plugin.toolbox.context.computeHash",
            supportedTypeIdentifiers: ["public.item"],
            iconSystemName: "hashChecksum"
        )
    ]
    public let assetTransforms: [PluginAssetTransformDescriptor] = [
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.formatJSON",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.formatJSON",
            iconName: "jsonBraces",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.minifyJSON",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.minifyJSON",
            iconName: "minifyCode",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.redactSensitive",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.redactSensitive",
            iconName: "textRedact",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.base64Encode",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.base64Encode",
            iconName: "base64",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.base64Decode",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.base64Decode",
            iconName: "base64Decode",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.sha256",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.sha256",
            iconName: "hashChecksum",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.scrubEXIF",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.scrubEXIF",
            iconName: "exifScrub",
            supportedKinds: [.image]
        )
    ]
    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: ArchiveConvertPlugin.pluginID,
        titleKey: "toolbox.sidebar.title",
        iconName: "toolbox",
        order: 25,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 1,
                sections: [
                    PluginSettingSection(
                        id: "toolbox.preferences",
                        titleKey: "plugin.toolbox.settings.section",
                        fields: [
                            PluginSettingField(
                                id: "toolboxPackExcludeMacJunk",
                                titleKey: "plugin.toolbox.settings.excludeMacJunk",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "toolboxOCRLanguagePreset",
                                titleKey: "plugin.toolbox.settings.ocrLanguage",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: ToolboxOCRLanguagePreset.zhEn.rawValue, titleKey: ToolboxOCRLanguagePreset.zhEn.localizationKey),
                                        PluginSettingOption(id: ToolboxOCRLanguagePreset.enOnly.rawValue, titleKey: ToolboxOCRLanguagePreset.enOnly.localizationKey),
                                        PluginSettingOption(id: ToolboxOCRLanguagePreset.jaEn.rawValue, titleKey: ToolboxOCRLanguagePreset.jaEn.localizationKey)
                                    ],
                                    defaultOptionID: ToolboxOCRLanguagePreset.zhEn.rawValue
                                )
                            ),
                            PluginSettingField(
                                id: "toolboxRedactStyle",
                                titleKey: "plugin.toolbox.settings.redactStyle",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: ToolboxRedactStyle.taggedPlaceholder.rawValue, titleKey: ToolboxRedactStyle.taggedPlaceholder.localizationKey),
                                        PluginSettingOption(id: ToolboxRedactStyle.maskedKeepEnds.rawValue, titleKey: ToolboxRedactStyle.maskedKeepEnds.localizationKey),
                                        PluginSettingOption(id: ToolboxRedactStyle.solidBlocks.rawValue, titleKey: ToolboxRedactStyle.solidBlocks.localizationKey)
                                    ],
                                    defaultOptionID: ToolboxRedactStyle.taggedPlaceholder.rawValue
                                )
                            ),
                            PluginSettingField(
                                id: "toolboxDefaultImageQuality",
                                titleKey: "plugin.toolbox.settings.imageQuality",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "0.72", titleKey: "settings.capture.quality.compact"),
                                        PluginSettingOption(id: "0.88", titleKey: "settings.capture.quality.balanced"),
                                        PluginSettingOption(id: "0.96", titleKey: "settings.capture.quality.high")
                                    ],
                                    defaultOptionID: "0.88"
                                )
                            )
                        ]
                    )
                ]
            )
        )
    )
    public let supportedDeepLinkActions = ["open"]
    public let mistSafeDeepLinkActions: Set<String> = ["open"]

    public let store: ArchiveConvertStore
    public var hostActions: ArchiveConvertPluginHostActions
    private var activeContext: PluginContext?
    private let stateLock = NSLock()
    private var cachedRedactStyle: ToolboxRedactStyle = .taggedPlaceholder
    private var cachedSuggestions: [String: ToolboxClipboardSuggestion] = [:]

    public init(
        store: ArchiveConvertStore,
        hostActions: ArchiveConvertPluginHostActions = ArchiveConvertPluginHostActions()
    ) {
        self.store = store
        self.hostActions = hostActions
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "toolbox.sidebar.title",
            summaryKey: "plugin.summary.toolbox",
            iconName: "toolbox",
            category: .utilities,
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.assetStoreReadWrite, .externalFileBookmark],
            activationEvents: [.onCommand("toolbox.open"), .onAssetType("public.zip-archive")],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.assetStoreReadWrite),
              context.hasCapability(.externalFileBookmark) else {
            return
        }
        activeContext = context
        await applyStoredSettings(from: context.services?.settings)
        await MainActor.run {
            store.observeTasks()
        }
    }

    public func deactivate() async {
        activeContext = nil
        await MainActor.run {
            store.stopObservingTasks()
        }
    }

    public var isActivated: Bool { activeContext != nil }

    // MARK: - Live Settings Observer

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        await applySetting(key: key, value: value)
    }

    private func applyStoredSettings(from broker: (any PluginSettingsBroker)?) async {
        guard let broker else { return }
        let all = await broker.allValues()
        for (key, value) in all {
            await applySetting(key: key, value: value)
        }
    }

    private func applySetting(key: String, value: PluginSettingValue?) async {
        switch key {
        case "toolboxPackExcludeMacJunk":
            let exclude = value?.boolValue ?? true
            await MainActor.run { store.packExcludeMacJunk = exclude }
        case "toolboxOCRLanguagePreset":
            if let raw = value?.stringValue, let preset = ToolboxOCRLanguagePreset(rawValue: raw) {
                await MainActor.run { store.ocrLanguagePreset = preset }
            }
        case "toolboxRedactStyle":
            if let raw = value?.stringValue, let style = ToolboxRedactStyle(rawValue: raw) {
                stateLock.withLock { cachedRedactStyle = style }
                await MainActor.run { store.redactStyle = style }
            }
        case "toolboxDefaultImageQuality":
            if let raw = value?.stringValue, let q = Double(raw) {
                await MainActor.run { store.conversionOptions.compressionQuality = q }
            }
        default:
            break
        }
    }

    // MARK: - Executable Flow Steps

    public func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        guard !inputs.isEmpty else { return [] }

        switch stepID {
        case "toolbox.jsonFormat":
            let compact = parameters["compact"]?.boolValue ?? false
            let sorted = parameters["sortedKeys"]?.boolValue ?? true
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let formatted = compact
                    ? try ToolboxStructuredDataService.minifyJSON(raw, sortedKeys: sorted)
                    : try ToolboxStructuredDataService.formatJSON(raw, sortedKeys: sorted)
                return PluginFlowItem(kind: .text, data: Data(formatted.utf8), text: formatted, stem: item.stem, fileExtension: "json", metadata: item.metadata)
            }

        case "toolbox.structuredConvert":
            let srcRaw = parameters["sourceFormat"]?.stringValue ?? "json"
            let dstRaw = parameters["targetFormat"]?.stringValue ?? "yaml"
            let src: ToolboxStructuredFormat = (srcRaw == "plist") ? .plistXML : (ToolboxStructuredFormat(rawValue: srcRaw) ?? .json)
            let dst: ToolboxStructuredFormat = (dstRaw == "plist") ? .plistXML : (ToolboxStructuredFormat(rawValue: dstRaw) ?? .yaml)
            let outExt: String = switch dst {
            case .json: "json"
            case .yaml: "yaml"
            case .plistXML: "plist"
            case .csv: "csv"
            }
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let converted = try ToolboxStructuredDataService.convert(raw, from: src, to: dst, sortedKeys: true)
                return PluginFlowItem(kind: .text, data: Data(converted.utf8), text: converted, stem: item.stem, fileExtension: outExt, metadata: item.metadata)
            }

        case "toolbox.base64Codec":
            let mode = parameters["mode"]?.stringValue ?? "encode"
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let out = (mode == "decode")
                    ? try ToolboxCodecService.decode(raw, kind: .base64)
                    : ToolboxCodecService.encode(raw, kind: .base64)
                return PluginFlowItem(kind: .text, data: Data(out.utf8), text: out, stem: item.stem, fileExtension: "txt", metadata: item.metadata)
            }

        case "toolbox.regexReplace":
            let pattern = parameters["pattern"]?.stringValue ?? ""
            let replacement = parameters["replacement"]?.stringValue ?? ""
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let res = ToolboxRegexLabService.evaluate(pattern: pattern, text: raw, replacement: replacement)
                let out = res.isValid ? res.replacedText : raw
                return PluginFlowItem(kind: .text, data: Data(out.utf8), text: out, stem: item.stem, fileExtension: item.fileExtension, metadata: item.metadata)
            }

        case "toolbox.textRedact":
            let fallbackStyle = stateLock.withLock { cachedRedactStyle }
            let style = parameters["style"]?.stringValue.flatMap(ToolboxRedactStyle.init(rawValue:)) ?? fallbackStyle
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let out = ToolboxTextRedactorService.redact(raw, style: style, customPatterns: []).sanitizedText
                return PluginFlowItem(kind: .text, data: Data(out.utf8), text: out, stem: "\(item.stem)-redacted", fileExtension: "txt", metadata: item.metadata)
            }

        case "toolbox.sha256Hash":
            return try inputs.map { item in
                let payload = try item.readPayloadData()
                let digest = ToolboxHashAndRandomService.hash(data: payload, sourceLabel: item.stem)
                return PluginFlowItem(kind: .text, data: Data(digest.sha256.utf8), text: digest.sha256, stem: "\(item.stem)-sha256", fileExtension: "txt", metadata: item.metadata)
            }

        case "toolbox.exifScrub":
            var outputs: [PluginFlowItem] = []
            for item in inputs where item.kind == .image {
                let ext = item.fileExtension.isEmpty ? "png" : item.fileExtension
                let payload = try item.readPayloadData()
                let inspection = ToolboxEXIFService.inspect(data: payload, filename: "\(item.stem).\(ext)")
                let scrubbed = try ToolboxEXIFService.scrub(inspection: inspection)
                let outExt = (scrubbed.outputFilename as NSString).pathExtension
                outputs.append(
                    PluginFlowItem(
                        kind: .image,
                        data: scrubbed.outputData,
                        stem: "\(item.stem)-clean",
                        fileExtension: outExt.isEmpty ? ext : outExt,
                        metadata: item.metadata
                    )
                )
            }
            return outputs

        case "toolbox.aiCutout":
            let bgKey = parameters["background"]?.stringValue ?? "transparent"
            let bgHex: UInt32? = switch bgKey {
            case "white": 0xFFFFFF
            case "xuan": 0xF7F5EF
            case "celadon": 0xDDF0E9
            case "obsidian": 0x111E1B
            default: nil
            }
            var outputs: [PluginFlowItem] = []
            for item in inputs where item.kind == .image {
                let payload = try item.readPayloadData()
                guard let cg = ToolboxImageStudioService.decodeCGImage(from: payload) else { continue }
                let cutout = try await ToolboxImageStudioService.extractForegroundCutout(from: cg, backgroundHex: bgHex)
                guard let png = ToolboxImageStudioService.encodeImage(cutout, format: .png, quality: 1.0) else { continue }
                outputs.append(
                    PluginFlowItem(kind: .image, data: png, stem: "\(item.stem)-cutout", fileExtension: "png", metadata: item.metadata)
                )
            }
            return outputs

        case "toolbox.imageTargetCompress":
            let fmt = ImageOutputFormat(rawValue: parameters["format"]?.stringValue ?? "jpeg") ?? .jpeg
            let targetKB = max(64, Int((parameters["targetKB"]?.doubleValue ?? 500).rounded()))
            let options = ImageConversionOptions(format: fmt, compressionQuality: 0.88, maxPixelDimension: nil, stripMetadata: true)
            let converter = store.imageConverter
            return try inputs.filter { $0.kind == .image }.map { item in
                let payload = try item.readPayloadData()
                let converted = try ToolboxImageStudioService.convert(
                    imageData: payload,
                    sourceName: "\(item.stem).\(item.fileExtension)",
                    options: options,
                    targetMaxBytes: targetKB * 1024,
                    converter: converter
                )
                return PluginFlowItem(kind: .image, data: converted.data, stem: item.stem, fileExtension: converted.format.fileExtension, metadata: item.metadata)
            }

        case "toolbox.pdfMerge":
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("weave-flow-pdf-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: tempDir) }
            var allPages: [ToolboxPDFPageItem] = []
            for (idx, item) in inputs.enumerated() where item.fileExtension.lowercased() == "pdf" || item.kind == .file {
                let payload = try item.readPayloadData()
                guard payload.starts(with: Data("%PDF".utf8)) else { continue }
                let safeStem = Self.sanitizedTempFilenameComponent(item.stem, fallback: "doc")
                let pdfURL = tempDir.appendingPathComponent("\(idx)-\(safeStem).pdf")
                try payload.write(to: pdfURL, options: .atomic)
                let pages = try ToolboxPDFService.inspectPages(from: pdfURL, thumbnailMaxDimension: 48)
                allPages.append(contentsOf: pages)
            }
            let docName = (parameters["documentName"]?.stringValue ?? "WeavePivot-Merged").trimmingCharacters(in: .whitespacesAndNewlines)
            let safeName = Self.sanitizedTempFilenameComponent(docName, fallback: "WeavePivot-Merged")
            let mergedData = try ToolboxPDFService.mergeAndOrganize(pages: allPages, title: safeName)
            return [PluginFlowItem(kind: .file, data: mergedData, stem: safeName, fileExtension: "pdf")]

        case "toolbox.pdfRenderImages":
            let fmt = ImageOutputFormat(rawValue: parameters["format"]?.stringValue ?? "png") ?? .png
            let dpi = CGFloat(parameters["dpi"]?.doubleValue ?? 144)
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("weave-flow-pdfr-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: tempDir) }
            var outputs: [PluginFlowItem] = []
            for (idx, item) in inputs.enumerated() where item.fileExtension.lowercased() == "pdf" || item.kind == .file {
                let payload = try item.readPayloadData()
                guard payload.starts(with: Data("%PDF".utf8)) else { continue }
                let safeStem = Self.sanitizedTempFilenameComponent(item.stem, fallback: "doc")
                let pdfURL = tempDir.appendingPathComponent("\(idx)-\(safeStem).pdf")
                try payload.write(to: pdfURL, options: .atomic)
                let rendered = try ToolboxPDFService.renderPagesAsImages(url: pdfURL, format: fmt, dpi: dpi)
                for page in rendered {
                    outputs.append(PluginFlowItem(
                        kind: .image,
                        data: page.data,
                        stem: "\(safeStem)-p\(page.pageNumber)",
                        fileExtension: fmt.fileExtension,
                        metadata: item.metadata
                    ))
                }
            }
            return outputs

        case "toolbox.videoToGIF":
            let fps = max(4, min(20, Int((parameters["fps"]?.doubleValue ?? 10).rounded())))
            let maxWidth = max(160, min(960, Int((parameters["maxWidth"]?.doubleValue ?? 480).rounded())))
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("weave-flow-gif-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: tempDir) }
            var outputs: [PluginFlowItem] = []
            for (idx, item) in inputs.enumerated() where item.kind == .file {
                let safeExt = ManagedBlobStore.sanitizeExtension(item.fileExtension.isEmpty ? "mp4" : item.fileExtension)
                let safeStem = Self.sanitizedTempFilenameComponent(item.stem, fallback: "video")
                let sourceURL: URL
                if let existing = item.fileURL, FileManager.default.fileExists(atPath: existing.path) {
                    sourceURL = existing
                } else {
                    let tempURL = tempDir.appendingPathComponent("\(idx)-\(safeStem).\(safeExt.isEmpty ? "mp4" : safeExt)")
                    try item.readPayloadData().write(to: tempURL, options: .atomic)
                    sourceURL = tempURL
                }
                let gif = try await ToolboxMediaTranscodeService.exportGIF(sourceURL: sourceURL, fps: fps, maxWidth: maxWidth)
                outputs.append(PluginFlowItem(
                    kind: .image,
                    data: gif.data,
                    stem: "\(safeStem)-clip",
                    fileExtension: "gif",
                    metadata: item.metadata
                ))
            }
            return outputs

        case "archive.imageConvert":
            let fmt = ImageOutputFormat(rawValue: parameters["format"]?.stringValue ?? "jpeg") ?? .jpeg
            let options = ImageConversionOptions(format: fmt, compressionQuality: 0.85)
            let converter = store.imageConverter
            return try inputs.filter { $0.kind == .image }.map { item in
                let converted = try converter.convert(imageData: try item.readPayloadData(), sourceName: item.stem, options: options)
                return PluginFlowItem(kind: .image, data: converted.data, stem: item.stem, fileExtension: converted.format.fileExtension, metadata: item.metadata)
            }

        default:
            return inputs
        }
    }

    /// Sanitizes untrusted stems/names before constructing temporary file paths (`P2-17`).
    static func sanitizedTempFilenameComponent(_ raw: String, fallback: String) -> String {
        let trimmed = raw
            .replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "..", with: "_")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let bounded = String(trimmed.prefix(80))
        return bounded.isEmpty ? fallback : bounded
    }

    // MARK: - Quick Commands

    public func executeQuickCommand(commandID: String) async throws {
        switch commandID {
        case "toolbox.open":
            await MainActor.run { store.returnToOverview() }
            await hostActions.openToolboxHub(nil)
        case "toolbox.open.structuredData":
            await MainActor.run { store.openTool(.structuredData) }
            await hostActions.openToolboxHub(.structuredData)
        case "toolbox.open.exifScrubber":
            await MainActor.run { store.openTool(.exifScrubber) }
            await hostActions.openToolboxHub(.exifScrubber)
        case "toolbox.open.jwtInspector":
            await MainActor.run { store.openTool(.jwtInspector) }
            await hostActions.openToolboxHub(.jwtInspector)
        default:
            break
        }
    }

    // MARK: - Desk Context & Batch Actions

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        guard let first = assets.first else { return }
        switch actionID {
        case "toolbox.desk.inspectZip":
            if case .externalReference(let bookmark, let lastPath) = first.payloadLocation,
               let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath) {
                await MainActor.run {
                    store.openTool(.zipTool)
                    store.inspectArchive(url: url)
                }
                await hostActions.openToolboxHub(.zipTool)
            }

        case "toolbox.desk.scrubExif":
            let images = assets.filter { $0.kind == .image }
            var publishedCount = 0
            guard let broker = activeContext?.services?.assets else { return }
            for asset in images {
                guard let data = await loadAssetBytes(asset) else { continue }
                let inspection = ToolboxEXIFService.inspect(data: data, filename: "\(asset.defaultDisplayTitle).png")
                guard let scrubbed = try? ToolboxEXIFService.scrub(inspection: inspection) else { continue }
                let outExt = (scrubbed.outputFilename as NSString).pathExtension
                let finalExt = outExt.isEmpty ? "png" : outExt
                _ = try? await broker.saveManagedBlobToDesk(
                    data: scrubbed.outputData,
                    fileExtension: finalExt,
                    kind: .image,
                    plainText: nil,
                    alias: scrubbed.outputFilename,
                    tags: ["toolbox", "exif-clean"],
                    triggerReturnFlight: false
                )
                publishedCount += 1
            }
            if publishedCount > 0 {
                await activeContext?.services?.feedback?.performHaptic(.confirmation)
            }

        case "toolbox.desk.openInStructured":
            if let text = first.readableText {
                await MainActor.run {
                    store.openTool(.structuredData)
                    store.structuredSourceFormat = .json
                    store.structuredInput = text
                    store.runFormatJSON()
                }
                await hostActions.openToolboxHub(.structuredData)
            }

        case "toolbox.desk.computeHash":
            if let data = await loadAssetBytes(first) {
                let digest = ToolboxHashAndRandomService.hash(data: data, sourceLabel: first.defaultDisplayTitle)
                await MainActor.run {
                    store.openTool(.hashRandom)
                    store.hashInputText = first.readableText ?? ""
                    store.hashExpectedInput = ""
                }
                if let pb = activeContext?.services?.pasteboard {
                    _ = await pb.writeText(digest.sha256, currentHostOnly: true)
                }
                await hostActions.openToolboxHub(.hashRandom)
            }

        default:
            break
        }
    }

    // MARK: - Weft Asset Transforms

    public func applyAssetTransform(transformID: String, asset: WeaveAsset) async throws -> PluginAssetTransformOutput {
        switch transformID {
        case "toolbox.transform.formatJSON":
            let text = asset.readableText ?? ""
            let formatted = (try? ToolboxStructuredDataService.formatJSON(text, sortedKeys: true)) ?? text
            return .text(formatted)

        case "toolbox.transform.minifyJSON":
            let text = asset.readableText ?? ""
            let minified = (try? ToolboxStructuredDataService.minifyJSON(text)) ?? text
            return .text(minified)

        case "toolbox.transform.redactSensitive":
            let text = asset.readableText ?? ""
            let style = stateLock.withLock { cachedRedactStyle }
            return .text(ToolboxTextRedactorService.redact(text, style: style).sanitizedText)

        case "toolbox.transform.base64Encode":
            let text = asset.readableText ?? ""
            return .text(ToolboxCodecService.encode(text, kind: .base64))

        case "toolbox.transform.base64Decode":
            let text = asset.readableText ?? ""
            let decoded = (try? ToolboxCodecService.decode(text, kind: .base64)) ?? text
            return .text(decoded)

        case "toolbox.transform.sha256":
            let text = asset.readableText ?? ""
            let digest = ToolboxHashAndRandomService.hash(data: Data(text.utf8), sourceLabel: asset.defaultDisplayTitle)
            return .text(digest.sha256)

        case "toolbox.transform.scrubEXIF":
            guard asset.kind == .image,
                  let data = await loadAssetBytes(asset),
                  let broker = activeContext?.services?.assets else {
                return .asset(asset)
            }
            let inspection = ToolboxEXIFService.inspect(data: data, filename: "\(asset.defaultDisplayTitle).png")
            let scrubbed = try ToolboxEXIFService.scrub(inspection: inspection)
            let outExt = (scrubbed.outputFilename as NSString).pathExtension
            let saved = try await broker.saveManagedBlobToDesk(
                data: scrubbed.outputData,
                fileExtension: outExt.isEmpty ? "png" : outExt,
                kind: .image,
                plainText: nil,
                alias: scrubbed.outputFilename,
                tags: ["toolbox", "exif-clean"],
                triggerReturnFlight: false
            )
            return .asset(saved)

        default:
            return .text(asset.readableText ?? "")
        }
    }

    // MARK: - 20-Tool Federated Workspace Search (Pinyin + Bilingual)

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        // Tool catalog is static metadata (zero user data), safe to search under Mist Shield too.
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lower = trimmed.lowercased()
        let localize = hostActions.localize

        var hits: [PluginSearchResult] = []
        for tool in ToolboxToolID.allCases {
            let title = localize(tool.titleKey)
            let badge = localize(tool.badgeKey)
            let haystack = "\(title) \(badge) \(tool.searchKeywords) \(tool.rawValue)"
            let direct = haystack.lowercased().contains(lower)
            let pinyin = !direct && ClipboardPinyinHelper.matchesPinyin(query: trimmed, in: haystack)
            guard direct || pinyin else { continue }
            hits.append(
                PluginSearchResult(
                    id: "toolbox.tool.\(tool.rawValue)",
                    pluginID: Self.pluginID,
                    title: title,
                    subtitle: badge,
                    iconName: Self.iconName(for: tool),
                    categoryLabel: localize("toolbox.sidebar.title"),
                    score: title.lowercased().contains(lower) ? 0.95 : 0.80
                )
            )
            if hits.count >= 8 { break }
        }
        return hits
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        let tool = ToolboxToolID(rawValue: String(result.id.dropFirst("toolbox.tool.".count)))
        await MainActor.run {
            if let tool {
                store.openTool(tool)
            } else {
                store.returnToOverview()
            }
        }
        await hostActions.openToolboxHub(tool)
    }

    // MARK: - Context Suggestions (Desk -> Toolbox handoff)

    public func evaluateContextSuggestions(for context: PluginSuggestionContext) -> [PluginContextSuggestion] {
        // Toolbox already renders its own banner; surface unified suggestions on Desk only (`ADR-009` Mist-safe).
        guard context.surface == .desk, !context.mistEnabled else { return [] }
        guard let rec = ToolboxContextRecommender.recommend(
            clipboardText: context.latestClipboardText,
            fileURL: nil,
            isImage: false,
            mistEnabled: context.mistEnabled
        ) else {
            return []
        }
        let suggestionID = "toolbox.suggest.\(rec.toolID.rawValue)"
        let capped = ToolboxClipboardSuggestion(
            toolID: rec.toolID,
            reasonKey: rec.reasonKey,
            textPayload: rec.textPayload.map { String($0.prefix(8_192)) },
            fileURL: rec.fileURL
        )
        stateLock.withLock { cachedSuggestions[suggestionID] = capped }
        let localize = hostActions.localize
        return [
            PluginContextSuggestion(
                id: suggestionID,
                pluginID: Self.pluginID,
                title: localize(rec.reasonKey),
                actionTitle: localize(rec.toolID.titleKey),
                iconName: Self.iconName(for: rec.toolID),
                confidence: 0.75
            )
        ]
    }

    public func executeContextSuggestion(_ suggestion: PluginContextSuggestion) async throws {
        guard let rec = stateLock.withLock({ cachedSuggestions[suggestion.id] }) else {
            return
        }
        await MainActor.run {
            store.applyClipboardSuggestion(rec)
        }
        await hostActions.openToolboxHub(rec.toolID)
    }

    // MARK: - Deep Links

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        switch request.action {
        case "open":
            let tool = request.parameters["tool"].flatMap(Self.resolveToolAlias)
            await MainActor.run {
                if let tool {
                    store.openTool(tool)
                } else {
                    store.returnToOverview()
                }
            }
            await hostActions.openToolboxHub(tool)
            return PluginDeepLinkResponse(succeeded: true, message: tool?.rawValue ?? "overview")
        default:
            throw PluginDeepLinkError.unsupportedAction(pluginID: Self.pluginID, action: request.action)
        }
    }

    // MARK: - Redacted Diagnostics

    public func diagnosticMetrics() async -> [String: String] {
        await MainActor.run {
            [
                "activeTool": store.activeTool?.rawValue ?? "overview",
                "favoritesCount": "\(store.favoriteTools.count)",
                "taskCount": "\(store.tasks.count)",
                "ocrLanguagePreset": store.ocrLanguagePreset.rawValue,
                "redactStyle": store.redactStyle.rawValue,
                "packExcludeMacJunk": store.packExcludeMacJunk ? "true" : "false"
            ]
        }
    }

    // MARK: - Helpers

    private func loadAssetBytes(_ asset: WeaveAsset) async -> Data? {
        let repo = await MainActor.run { store.repository }
        switch asset.payloadLocation {
        case .inlineText(let text):
            return Data(text.utf8)
        case .managedBlob(let blobID, let ext):
            return try? await repo.readManagedBlob(id: blobID, fileExtension: ext)
        case .externalReference(let bookmark, let lastPath):
            guard let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath) else {
                return nil
            }
            return try? Data(contentsOf: url)
        }
    }

    private static func resolveToolAlias(_ raw: String) -> ToolboxToolID? {
        if let exact = ToolboxToolID(rawValue: raw) { return exact }
        switch raw.lowercased() {
        case "pdf": return .pdfToolbox
        case "zip", "archive": return .zipTool
        case "ocr": return .batchOCR
        case "rename": return .batchRename
        case "image", "convert": return .imageConvert
        case "cutout": return .aiCutout
        case "stitch": return .imageStitch
        case "exif": return .exifScrubber
        case "media", "video", "gif": return .mediaTranscode
        case "json", "yaml", "csv", "plist": return .structuredData
        case "codec", "base64": return .universalCodec
        case "jwt": return .jwtInspector
        case "redact": return .textRedactor
        case "diff": return .textDiff
        case "timestamp", "cron", "time": return .timestampCron
        case "hash", "sha256", "uuid": return .hashRandom
        case "regex": return .regexLab
        case "qr", "barcode": return .qrBarcode
        case "color": return .colorWorkbench
        case "icon", "icns": return .iconSlicer
        default: return nil
        }
    }

    private static func iconName(for tool: ToolboxToolID) -> String {
        switch tool {
        case .pdfToolbox: "filePDF"
        case .zipTool: "archive"
        case .batchOCR: "ocr"
        case .batchRename: "batchRename"
        case .imageConvert: "convert"
        case .aiCutout: "subjectCutout"
        case .imageStitch: "imageStitch"
        case .exifScrubber: "exifScrub"
        case .mediaTranscode: "mediaTranscode"
        case .structuredData: "jsonBraces"
        case .universalCodec: "base64"
        case .jwtInspector: "jwtToken"
        case .textRedactor: "textRedact"
        case .textDiff: "layoutSplit"
        case .timestampCron: "timestampCron"
        case .hashRandom: "hashChecksum"
        case .regexLab: "regexSparkles"
        case .qrBarcode: "qrCode"
        case .colorWorkbench: "eyedropper"
        case .iconSlicer: "iconSlicer"
        }
    }
}
