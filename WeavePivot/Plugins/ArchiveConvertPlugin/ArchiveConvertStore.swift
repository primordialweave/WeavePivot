import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Observation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine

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
    static let favoritesDefaultsKey = "WeavePivot.Toolbox.FavoriteToolIDs"
    static let favoritesSettingKey = "toolboxFavoriteToolIDs"
    static let favoritesPluginID = BuiltInPluginID.archiveConvert

    // MARK: - Style B Navigation & Favorites (`TBX-P1-00`)
    public var activeTool: ToolboxToolID? = nil
    public internal(set) var favoriteTools: Set<ToolboxToolID> = []
    public internal(set) var tasks: [TaskRecord] = []
    public internal(set) var lastStatusMessage: String?
    public internal(set) var lastErrorMessage: String?

    // MARK: - Workshop 1: Safe ZIP Bidirectional (`TBX-P1-02`)
    public internal(set) var inspectedReport: ZipInspectionReport?
    public internal(set) var inspectedArchiveURL: URL?
    public internal(set) var isInspectingArchive = false
    public var selectedEntryIDs: Set<String> = []
    public var packSourceURLs: [URL] = []
    public var packArchiveBaseName: String = "WeavePivot-Archive"
    public var packExcludeMacJunk: Bool = true
    public internal(set) var lastPackResult: ToolboxArchivePackResult?

    // MARK: - Workshop 1: PDF Toolbox (`TBX-P1-01`)
    public var pdfPages: [ToolboxPDFPageItem] = []
    public internal(set) var isLoadingPDF = false
    public var pdfCompressEnabled = false
    public var pdfCompressDPI: Double = 144
    public var pdfSplitSourceURL: URL?
    public internal(set) var pdfSplitPageCount: Int = 0
    public var pdfSplitRangeSpec: String = "1-2"
    public var pdfRenderFormat: ImageOutputFormat = .png
    public var pdfRenderDPI: Double = 144
    public var pdfImageEntries: [ToolboxImageEntry] = []

    // MARK: - Workshop 1: Batch OCR (`TBX-P1-03`)
    public var ocrSourceURLs: [URL] = []
    public var ocrSourceEntries: [ToolboxImageEntry] = []
    public var ocrLanguagePreset: ToolboxOCRLanguagePreset = .zhEn
    public var ocrCleanLineWraps: Bool = true
    public internal(set) var isRunningOCR = false
    public internal(set) var ocrResult: ToolboxOCRBatchResult?

    // MARK: - Workshop 2: Image Convert & Target-Size Compression (`TBX-P1-04`)
    public var selectedImageURLs: [URL] = []
    public var selectedImageDeskEntries: [ToolboxImageEntry] = []
    public var conversionOptions = ImageConversionOptions(compressionQuality: 0.88)
    /// Optional target maximum size in KB (e.g. `500` for `<= 500 KB`).
    public var imageTargetMaxKB: Int? = nil
    public internal(set) var lastImageSummaries: [ToolboxImageConvertSummary] = []

    // MARK: - Workshop 2: AI Foreground Cutout (`TBX-P1-05`)
    public var cutoutInputs: [ToolboxImageEntry] = []
    /// `nil` means transparent RGBA PNG; non-nil composites over solid sRGB color.
    public var cutoutBackgroundHex: UInt32? = nil
    public internal(set) var cutoutResults: [ToolboxCutoutResultItem] = []
    public internal(set) var isRunningCutout = false

    // MARK: - Workshop 2: Multi-Image Stitch (`TBX-P1-06`)
    public var stitchEntries: [ToolboxImageEntry] = []
    public var stitchLayout: ToolboxStitchLayout = .vertical
    public var stitchSpacing: Double = 16
    public var stitchCornerRadius: Double = 0
    public var stitchBackgroundHex: UInt32? = 0xF4F7F6
    public internal(set) var stitchedPreviewPNG: Data?
    public internal(set) var stitchedPixelWidth: Int = 0
    public internal(set) var stitchedPixelHeight: Int = 0

    // MARK: - Workshop 3: Dev & Data Workbenches (`TBX-P1-07..10`)
    public var structuredSourceFormat: ToolboxStructuredFormat = .json
    public var structuredTargetFormat: ToolboxStructuredFormat = .yaml
    public var structuredSortedKeys: Bool = true
    public var structuredInput: String = ""
    public var structuredOutput: String = ""
    public var structuredError: String?

    public var codecSelectedTab: Int = 0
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
    public internal(set) var qrDecodedResults: [ToolboxDecodedBarcode] = []
    public internal(set) var isDecodingBarcode = false

    public var colorInput: String = "#4FB08E"
    public var colorRGBA: WeaveRGBA = WeaveRGBA(hex: 0x4FB08E)
    public var colorContrastBGInput: String = "#FFFFFF"
    public var colorContrastBG: WeaveRGBA = WeaveRGBA(hex: 0xFFFFFF)

    // MARK: - Phase 2: Diff / Timestamp & Cron / Hash & Random / Regex / Batch Rename / EXIF (`TBX-P2-01..06`)
    public var diffLeftText: String = ""
    public var diffRightText: String = ""
    public var diffOptions = ToolboxDiffOptions()

    public var timestampSelectedTab: Int = 0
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
    public internal(set) var hashDigestSet: ToolboxHashDigestSet?
    public internal(set) var isComputingHash = false
    public var randomMode: ToolboxRandomMode = .uuidV7
    public var randomBatchCount: Int = 5
    public var randomPasswordOptions = ToolboxPasswordOptions()
    public var randomTokenBytes: Int = 32
    public internal(set) var randomGeneratedLines: [String] = []
    public internal(set) var randomEntropyBits: Double = 74.0

    public var regexPattern: String = #"([A-Za-z0-9._%+\-]+)@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})"#
    public var regexTestText: String = ""
    public var regexReplacement: String = "$1@[REDACTED]"
    public var regexOptions = ToolboxRegexOptions()

    public var renameSourceURLs: [URL] = []
    public var renameRule = ToolboxBatchRenameRule()
    public internal(set) var lastRenameUndoBatch: ToolboxRenameUndoBatch?

    public var exifInspections: [ToolboxEXIFInspection] = []
    public var exifSelectedID: UUID?
    public internal(set) var exifScrubResults: [ToolboxEXIFScrubResult] = []
    public internal(set) var isScrubbingEXIF = false

    // MARK: - Phase 3: Lightweight AV Transcode & App Icon Slicer (`TBX-P3-01..02`)
    public internal(set) var mediaInfo: ToolboxMediaInfo?
    public var mediaMode: ToolboxMediaOutputMode = .mp4
    public var mediaMP4Preset: ToolboxMP4Preset = .h264_1080p
    public var mediaMuteAudio: Bool = false
    public var mediaTrimStart: Double = 0
    public var mediaTrimEnd: Double = 0
    public var mediaGIFFPS: Double = 10
    public var mediaGIFMaxWidth: Int = 480
    public internal(set) var isProcessingMedia = false
    public internal(set) var lastMediaExport: ToolboxMediaExportResult?
    public internal(set) var lastGIFExport: ToolboxGIFExportResult?

    public var iconSourceEntry: ToolboxImageEntry?
    public var iconOptions = ToolboxIconSliceOptions()
    public internal(set) var iconPackResult: ToolboxIconPackResult?
    public internal(set) var isGeneratingIcons = false
    public internal(set) var lastFolderExportURLs: [URL] = []

    // MARK: - Services & Internals
    @ObservationIgnored var lastGeneratedIconOptions: ToolboxIconSliceOptions?
    @ObservationIgnored var lastGeneratedIconSourceID: UUID?
    @ObservationIgnored public internal(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let zipService: SafeZipArchiveService
    @ObservationIgnored public let imageConverter: ImageConversionService
    @ObservationIgnored public var onAssetsProduced: @MainActor ([WeaveAsset]) -> Void
    @ObservationIgnored let persistsFavorites: Bool
    @ObservationIgnored let pluginSettingsStore: PluginSettingsStore?
    @ObservationIgnored var taskStreamTask: Task<Void, Never>?
    @ObservationIgnored var inspectionTask: Task<Void, Never>?
    @ObservationIgnored var pdfLoadTask: Task<Void, Never>?
    @ObservationIgnored var pdfSplitLoadTask: Task<Void, Never>?
    @ObservationIgnored var exifLoadTask: Task<Void, Never>?
    @ObservationIgnored var stitchPreviewTask: Task<Void, Never>?
    @ObservationIgnored var stitchGeneration: UInt64 = 0

    public init(
        repository: SQLiteAssetRepository,
        taskEngine: TaskEngine,
        zipService: SafeZipArchiveService = SafeZipArchiveService(),
        imageConverter: ImageConversionService = ImageConversionService(),
        persistsFavorites: Bool = false,
        pluginSettingsStore: PluginSettingsStore? = nil,
        onAssetsProduced: @escaping @MainActor ([WeaveAsset]) -> Void = { _ in }
    ) {
        self.repository = repository
        self.taskEngine = taskEngine
        self.zipService = zipService
        self.imageConverter = imageConverter
        self.persistsFavorites = persistsFavorites
        self.pluginSettingsStore = pluginSettingsStore
        self.onAssetsProduced = onAssetsProduced
        if persistsFavorites,
           let saved = pluginSettingsStore?.stringList(
               forKey: Self.favoritesSettingKey,
               pluginID: Self.favoritesPluginID,
               legacyDefaultsKey: Self.favoritesDefaultsKey
           ) {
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

    isolated deinit {
        stopObservingTasks()
    }

    public func stopObservingTasks() {
        taskStreamTask?.cancel()
        taskStreamTask = nil
        inspectionTask?.cancel()
        inspectionTask = nil
        pdfLoadTask?.cancel()
        pdfLoadTask = nil
        pdfSplitLoadTask?.cancel()
        pdfSplitLoadTask = nil
        exifLoadTask?.cancel()
        exifLoadTask = nil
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
        if persistsFavorites, let pluginSettingsStore {
            WeaveBoundaryDiagnostics.run(domain: .settings, operation: "toolbox.persistFavorites") {
                try pluginSettingsStore.setStringList(
                    favoriteTools.map(\.rawValue).sorted(),
                    forKey: Self.favoritesSettingKey,
                    pluginID: Self.favoritesPluginID
                )
            }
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
                codecSelectedTab = 1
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
                    timestampSelectedTab = 1
                    cronExpression = text
                    evaluateCron()
                } else {
                    timestampSelectedTab = 0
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
            data = await Task.detached(priority: .userInitiated) {
                guard let url = ClipboardDragProviderFactory.resolveExternalURL(
                    bookmarkData: bookmark,
                    lastKnownPath: lastPath
                ) else {
                    return nil
                }
                return try? Data(contentsOf: url)
            }.value
        case .inlineText:
            data = nil
        }
        guard let data else { return nil }
        let title = asset.defaultDisplayTitle
        return await Task.detached(priority: .userInitiated) {
            guard let dims = Self.readImagePixelDimensions(from: data) else { return nil }
            return ToolboxImageEntry(
                name: title,
                data: data,
                pixelWidth: dims.width,
                pixelHeight: dims.height
            )
        }.value
    }

    nonisolated private static func readImagePixelDimensions(from data: Data) -> (width: Int, height: Int)? {
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
           let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
           width > 0, height > 0 {
            return (width, height)
        }
        if let cg = ToolboxImageStudioService.decodeCGImage(from: data) {
            return (cg.width, cg.height)
        }
        return nil
    }

    nonisolated private static func buildImageEntries(from urls: [URL]) -> [ToolboxImageEntry] {
        urls.compactMap { rawURL -> ToolboxImageEntry? in
            guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(rawURL),
                  let data = try? Data(contentsOf: safeURL),
                  let dims = readImagePixelDimensions(from: data) else {
                return nil
            }
            return ToolboxImageEntry(
                name: safeURL.lastPathComponent,
                data: data,
                pixelWidth: dims.width,
                pixelHeight: dims.height
            )
        }
    }

    public func loadImageEntries(from urls: [URL]) -> [ToolboxImageEntry] {
        Self.buildImageEntries(from: urls)
    }

    /// Off-MainActor image entry loader reading file bytes and header dimensions without stalling UI frames.
    public func loadImageEntriesAsync(from urls: [URL]) async -> [ToolboxImageEntry] {
        guard !urls.isEmpty else { return [] }
        return await Task.detached(priority: .userInitiated) {
            Self.buildImageEntries(from: urls)
        }.value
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

}
