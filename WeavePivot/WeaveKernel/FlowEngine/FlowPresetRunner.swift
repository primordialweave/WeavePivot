import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Observation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

public enum FlowPresetID: String, CaseIterable, Codable, Sendable, Identifiable {
    case captureExtractClean = "flow.preset.captureOCR"
    case batchConvertImages = "flow.preset.batchConvert"
    case bundleArchiveZip = "flow.preset.bundleZip"

    public var id: String { rawValue }

    /// Maps legacy V0.2 preset IDs onto unified Flow Recipes (`ADR-023`, `FLOW-P1-02`).
    public var correspondingRecipeID: FlowRecipeID {
        switch self {
        case .captureExtractClean: .ocrCleanCopy
        case .batchConvertImages: .imageResizeHEIC
        case .bundleArchiveZip: .renameSafeZip
        }
    }

    /// Deterministic starter workflow UUID corresponding to this legacy preset.
    public var starterWorkflowUUID: UUID {
        switch self {
        case .captureExtractClean: UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!
        case .batchConvertImages: UUID(uuidString: "A1000000-0000-4000-8000-000000000002")!
        case .bundleArchiveZip: UUID(uuidString: "A1000000-0000-4000-8000-000000000003")!
        }
    }
}

public enum AssetPayloadReadError: Error, Equatable, Sendable {
    case missingPayload
    case unsafePath
}

/// Non-destructive kernel payload reader (`WeaveKernel` never depends on `Plugins/*`).
public enum AssetPayloadReader {
    struct Input: Sendable {
        let asset: WeaveAsset
        let repository: SQLiteAssetRepository
        let scope: RetentionScope
    }

    static func workflowInputs(
        selection: Set<UUID>?,
        kind: AssetKind?,
        limit: Int,
        desk: SQLiteAssetRepository,
        clipboard: SQLiteAssetRepository?,
        scopes: [UUID: RetentionScope] = [:],
        orderedIDs: [UUID]? = nil
    ) async throws -> [Input] {
        guard let selection else {
            return try await desk.query(AssetQuery(scope: .deskResident, kind: kind, limit: limit))
                .map { Input(asset: $0, repository: desk, scope: .deskResident) }
        }

        var inputs: [Input] = []
        for id in selection {
            let requestedScope = scopes[id]
            let deskAsset: WeaveAsset?
            let resolvedDeskScope: RetentionScope
            if requestedScope == .clipboardHistory {
                deskAsset = nil
                resolvedDeskScope = .deskResident
            } else if requestedScope == .captureHistory {
                if let captured = try await desk.asset(id: id, in: .captureHistory) {
                    deskAsset = captured
                    resolvedDeskScope = .captureHistory
                } else if let legacyDesk = try await desk.asset(id: id, in: .deskResident) {
                    deskAsset = legacyDesk
                    resolvedDeskScope = .deskResident
                } else {
                    deskAsset = nil
                    resolvedDeskScope = .captureHistory
                }
            } else if requestedScope == .deskResident {
                deskAsset = try await desk.asset(id: id, in: .deskResident)
                resolvedDeskScope = .deskResident
            } else {
                if let resident = try await desk.asset(id: id, in: .deskResident) {
                    deskAsset = resident
                    resolvedDeskScope = .deskResident
                } else if let captured = try await desk.asset(id: id, in: .captureHistory) {
                    deskAsset = captured
                    resolvedDeskScope = .captureHistory
                } else {
                    deskAsset = nil
                    resolvedDeskScope = .deskResident
                }
            }
            let clipboardAsset = (requestedScope == .deskResident || requestedScope == .captureHistory)
                ? nil
                : try await clipboard?.asset(id: id, in: .clipboardHistory)
            // Legacy callers can omit scope when the ID identifies one record. Do not guess across repositories.
            if deskAsset != nil, clipboardAsset != nil, let clipboard, clipboard !== desk { return [] }
            let input: Input
            if let asset = deskAsset {
                input = Input(asset: asset, repository: desk, scope: resolvedDeskScope)
            } else if let clipboard, let asset = clipboardAsset {
                input = Input(asset: asset, repository: clipboard, scope: .clipboardHistory)
            } else {
                return []
            }
            if kind == nil || kind == input.asset.kind {
                inputs.append(input)
            }
        }
        let ranks = Dictionary((orderedIDs ?? []).enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
        return inputs.sorted {
            let lhs = ranks[$0.asset.id] ?? Int.max
            let rhs = ranks[$1.asset.id] ?? Int.max
            if lhs != rhs { return lhs < rhs }
            if $0.asset.isPinned(in: $0.scope) != $1.asset.isPinned(in: $1.scope) {
                return $0.asset.isPinned(in: $0.scope)
            }
            if $0.asset.updatedAt != $1.asset.updatedAt { return $0.asset.updatedAt > $1.asset.updatedAt }
            return $0.asset.id.uuidString < $1.asset.id.uuidString
        }
    }

    public static func resolveExternalURL(bookmarkData: Data, lastKnownPath: String) -> URL? {
        if !bookmarkData.isEmpty {
            var isStale = false
            if let resolved = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withoutUI, .withoutMounting],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                return resolved
            }
        }
        guard !lastKnownPath.isEmpty else { return nil }
        return URL(fileURLWithPath: lastKnownPath)
    }

    public static func readData(for asset: WeaveAsset, repository: SQLiteAssetRepository) async throws -> (data: Data, filename: String) {
        try await readData(for: asset, repository: repository, zipBudget: nil)
    }

    static func readData(
        for asset: WeaveAsset, repository: SQLiteAssetRepository, zipBudget: ZipInputBudget?
    ) async throws -> (data: Data, filename: String) {
        switch asset.payloadLocation {
        case .inlineText(let text):
            try zipBudget?.checkAdding(UInt64(text.utf8.count))
            let stem = sanitizeFilename(asset.defaultDisplayTitle, fallback: "note")
            return (Data(text.utf8), "\(stem).txt")

        case .managedBlob(let blobID, let fileExtension):
            if asset.byteCount > 0 {
                try zipBudget?.checkAdding(UInt64(asset.byteCount))
            }
            let cleanExt = ManagedBlobStore.sanitizeExtension(fileExtension)
            let data = try await repository.readManagedBlob(id: blobID, fileExtension: cleanExt)
            try zipBudget?.checkAdding(UInt64(data.count))
            return (data, "\(blobID.uuidString).\(cleanExt)")

        case .externalReference(let bookmarkData, let lastKnownPath):
            guard let resolved = resolveExternalURL(bookmarkData: bookmarkData, lastKnownPath: lastKnownPath) else {
                throw AssetPayloadReadError.missingPayload
            }
            guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(resolved) else {
                throw AssetPayloadReadError.unsafePath
            }
            let data = if let zipBudget {
                try SafeZipArchiveService.readArchiveInput(at: safeURL, budget: zipBudget)
            } else {
                try Data(contentsOf: safeURL)
            }
            let name = sanitizeFilename(safeURL.lastPathComponent, fallback: "file")
            return (data, name)
        }
    }

    public static func loadCGImage(for asset: WeaveAsset, repository: SQLiteAssetRepository) async throws -> CGImage? {
        let (data, _) = try await readData(for: asset, repository: repository)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func sanitizeFilename(_ raw: String, fallback: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fallback : String(cleaned.prefix(64))
    }
}

/// Orchestrates V0.2 preset workflows (`FLOW-01`) over `TaskEngine` and `SQLiteAssetRepository`.
@MainActor
@Observable
public final class FlowPresetRunner {
    public var selectedPreset: FlowPresetID = .captureExtractClean
    public var imageTargetFormat: ImageOutputFormat = .png
    public var imageMaxDimension: Int? = nil
    public var imageCompressionQuality: Double = 0.85
    public var stripImageMetadata: Bool = false

    public private(set) var stagedAssetIDs: Set<UUID> = []
    public private(set) var lastCleanedOCRText: String = ""
    public private(set) var lastRunDurationSeconds: [FlowPresetID: Double] = [:]
    public private(set) var tasks: [TaskRecord] = []
    public private(set) var lastErrorMessage: String?

    @ObservationIgnored private var stagedScope: RetentionScope?
    @ObservationIgnored public var clipboardInputRepository: (@MainActor () -> SQLiteAssetRepository?)?
    @ObservationIgnored public private(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let ocrService: any TextRecognizing
    @ObservationIgnored nonisolated public let imageConverter: ImageConversionService
    @ObservationIgnored nonisolated public let zipService: SafeZipArchiveService

    @ObservationIgnored public var onWritePasteboardText: @MainActor (String) -> Void
    @ObservationIgnored public var onAssetsProduced: @MainActor ([WeaveAsset]) -> Void
    @ObservationIgnored public var onRequestImageForOCR: (@MainActor () async -> CGImage?)?

    @ObservationIgnored private var taskStreamTask: Task<Void, Never>?

    public init(
        repository: SQLiteAssetRepository,
        taskEngine: TaskEngine,
        ocrService: any TextRecognizing = AppleVisionOCRService(),
        imageConverter: ImageConversionService = ImageConversionService(),
        zipService: SafeZipArchiveService = SafeZipArchiveService(),
        onWritePasteboardText: @escaping @MainActor (String) -> Void = { _ in },
        onAssetsProduced: @escaping @MainActor ([WeaveAsset]) -> Void = { _ in },
        onRequestImageForOCR: (@MainActor () async -> CGImage?)? = nil
    ) {
        self.repository = repository
        self.taskEngine = taskEngine
        self.ocrService = ocrService
        self.imageConverter = imageConverter
        self.zipService = zipService
        self.onWritePasteboardText = onWritePasteboardText
        self.onAssetsProduced = onAssetsProduced
        self.onRequestImageForOCR = onRequestImageForOCR
    }

    public var visibleTaskRecords: [TaskRecord] {
        Array(tasks.prefix(4))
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
                self.tasks = snapshot.filter { $0.kind.hasPrefix("flow.preset.") || $0.kind.hasPrefix("archive.") }
            }
        }
    }

    public func stopObservingTasks() {
        taskStreamTask?.cancel()
        taskStreamTask = nil
    }

    public func cancelTask(id: UUID) async {
        await taskEngine.cancel(id: id)
    }

    public func stageAssets(_ ids: Set<UUID>) {
        stageAssets(ids, from: nil)
    }

    public func stageAssets(_ ids: Set<UUID>, from scope: RetentionScope?) {
        stagedAssetIDs = ids
        stagedScope = scope
    }

    public func clearStagedAssets() {
        stageAssets([])
    }

    @discardableResult
    public func runSelectedPreset() async -> [WeaveAsset] {
        switch selectedPreset {
        case .captureExtractClean:
            if let asset = await runCaptureOCRPreset() { return [asset] }
            return []
        case .batchConvertImages:
            return await runBatchImageConvertPreset()
        case .bundleArchiveZip:
            if let asset = await runBundleZipPreset() { return [asset] }
            return []
        }
    }

    /// Preset 1: Capture / Desk Image -> Vision OCR -> Line-Wrap Cleanup -> Pasteboard & Desk Text Asset.
    @discardableResult
    public func runCaptureOCRPreset(explicitImage: CGImage? = nil) async -> WeaveAsset? {
        lastErrorMessage = nil
        let start = ProcessInfo.processInfo.systemUptime
        let repo = repository
        let ocr = ocrService

        let hasSelection = !stagedAssetIDs.isEmpty
        var sourceImage = explicitImage
        var sourceIDs: [UUID] = []
        if sourceImage == nil,
           let input = await resolveTargetAssets(kind: .image, explicitIDs: nil, in: repo, limit: 200).first {
            sourceIDs = [input.asset.id]
            sourceImage = try? await AssetPayloadReader.loadCGImage(for: input.asset, repository: input.repository)
        }
        if sourceImage == nil && !hasSelection {
            sourceImage = await onRequestImageForOCR?()
        }
        guard let image = sourceImage else {
            lastErrorMessage = "No image available for OCR"
            return nil
        }

        let box = UnsafeImageBox(image: image)
        var createdAsset: WeaveAsset?
        var producedText = ""

        let taskID = await taskEngine.run(
            TaskSubmission(kind: FlowPresetID.captureExtractClean.rawValue, inputAssetIDs: sourceIDs, isCancellable: true)
        ) { _, reportProgress in
            await reportProgress(0.20)
            let rawText = try await ocr.recognizeText(in: box.image, languages: ["zh-Hans", "zh-Hant", "en-US"])
            try Task.checkCancellation()
            await reportProgress(0.65)
            let cleaned = OCRTextCleaner.clean(rawText)
            guard !cleaned.isEmpty else {
                throw VisionOCRError.emptyRecognitionResult
            }

            let digest = ManagedBlobStore.sha256Hex(of: Data(cleaned.utf8))
            let now = Date()
            let asset = WeaveAsset(
                id: UUID(),
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText(cleaned),
                contentFingerprint: "flow-ocr:\(digest)",
                sourceBundleID: Bundle.main.bundleIdentifier,
                isPinned: false,
                sourceAvailability: .available,
                byteCount: Int64(cleaned.utf8.count),
                createdAt: now,
                updatedAt: now
            )
            let writeRepo = await MainActor.run { self.repository }
            let stored = try await writeRepo.upsert(asset, title: asset.defaultDisplayTitle, searchText: cleaned)
            await MainActor.run {
                createdAsset = stored
                producedText = cleaned
            }
            await reportProgress(1.0)
            return [stored.id]
        }

        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "OCR failed")
        }
        guard let stored = createdAsset else { return nil }

        lastCleanedOCRText = producedText
        lastRunDurationSeconds[.captureExtractClean] = max(0.001, ProcessInfo.processInfo.systemUptime - start)
        onWritePasteboardText(producedText)
        onAssetsProduced([stored])
        return stored
    }

    /// Preset 2: Batch non-destructive ImageIO conversion of Desk / staged images into managed blobs.
    @discardableResult
    public func runBatchImageConvertPreset(explicitAssetIDs: [UUID]? = nil) async -> [WeaveAsset] {
        lastErrorMessage = nil
        let start = ProcessInfo.processInfo.systemUptime
        let repo = repository
        let converter = imageConverter
        let options = ImageConversionOptions(
            format: imageTargetFormat,
            compressionQuality: imageCompressionQuality,
            maxPixelDimension: imageMaxDimension,
            stripMetadata: stripImageMetadata
        )

        let targets = await resolveTargetAssets(kind: .image, explicitIDs: explicitAssetIDs, in: repo)
        guard !targets.isEmpty else {
            lastErrorMessage = "No image assets to convert"
            return []
        }

        var produced: [WeaveAsset] = []
        let taskID = await taskEngine.run(
            TaskSubmission(kind: FlowPresetID.batchConvertImages.rawValue, inputAssetIDs: targets.map(\.asset.id), isCancellable: true)
        ) { _, reportProgress in
            var localAssets: [WeaveAsset] = []
            let total = Double(targets.count)
            for (index, input) in targets.enumerated() {
                let sourceAsset = input.asset
                try Task.checkCancellation()
                let (rawData, filename) = try await AssetPayloadReader.readData(for: sourceAsset, repository: input.repository)
                let converted = try converter.convert(imageData: rawData, sourceName: filename, options: options)
                let blobID = UUID()
                let ext = converted.format.fileExtension
                let digest = ManagedBlobStore.sha256Hex(of: converted.data)
                let now = Date()
                let outAsset = WeaveAsset(
                    id: UUID(),
                    kind: .image,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: blobID, fileExtension: ext),
                    contentFingerprint: "flow-img:\(ext):\(digest)",
                    sourceBundleID: Bundle.main.bundleIdentifier,
                    isPinned: false,
                    sourceAvailability: .available,
                    byteCount: Int64(converted.data.count),
                    createdAt: now,
                    updatedAt: now
                )
                let title = "\(converted.pixelWidth) × \(converted.pixelHeight) \(converted.format.displayName)"
                let writeRepo = await MainActor.run { self.repository }
                let stored = try await writeRepo.publishManagedAssets([
                    .init(asset: outAsset, title: title, searchText: "\(converted.suggestedFilename) \(title)", blobData: converted.data)
                ])
                localAssets.append(contentsOf: stored)
                await reportProgress(Double(index + 1) / total)
            }
            await MainActor.run {
                produced = localAssets
            }
            return localAssets.map(\.id)
        }

        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Conversion failed")
        }
        guard !produced.isEmpty else { return [] }

        lastRunDurationSeconds[.batchConvertImages] = max(0.001, ProcessInfo.processInfo.systemUptime - start)
        onAssetsProduced(produced)
        return produced
    }

    /// Preset 3: Bundles selected/Desk assets read-only into a safe PKZIP `.zip` asset on Desk.
    @discardableResult
    public func runBundleZipPreset(
        explicitAssetIDs: [UUID]? = nil,
        archiveBaseName: String = "WeavePivot-Bundle"
    ) async -> WeaveAsset? {
        lastErrorMessage = nil
        let start = ProcessInfo.processInfo.systemUptime
        let repo = repository
        let zipper = zipService

        let targets = await resolveTargetAssets(kind: nil, explicitIDs: explicitAssetIDs, in: repo)
        guard !targets.isEmpty else {
            lastErrorMessage = "No assets to archive"
            return nil
        }

        var producedAsset: WeaveAsset?
        let taskID = await taskEngine.run(
            TaskSubmission(kind: FlowPresetID.bundleArchiveZip.rawValue, inputAssetIDs: targets.map(\.asset.id), isCancellable: true)
        ) { _, reportProgress in
            var entries: [ArchiveInputEntry] = []
            var budget = ZipInputBudget()
            try budget.checkEntryCount(targets.count)
            let total = Double(targets.count)
            for (index, input) in targets.enumerated() {
                let asset = input.asset
                try Task.checkCancellation()
                let (data, filename) = try await AssetPayloadReader.readData(
                    for: asset, repository: input.repository, zipBudget: budget
                )
                try budget.add(UInt64(data.count))
                entries.append(ArchiveInputEntry(relativePath: filename, data: data))
                await reportProgress(0.75 * Double(index + 1) / total)
            }

            let zipData = try zipper.createArchive(entries: entries)
            let blobID = UUID()
            let digest = ManagedBlobStore.sha256Hex(of: zipData)
            let now = Date()
            let cleanStem = archiveBaseName.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = (cleanStem.isEmpty ? "WeavePivot-Bundle" : cleanStem) + ".zip"
            let zipAsset = WeaveAsset(
                id: UUID(),
                kind: .file,
                scopes: [.deskResident],
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: "zip"),
                contentFingerprint: "flow-zip:\(digest)",
                sourceBundleID: Bundle.main.bundleIdentifier,
                isPinned: false,
                sourceAvailability: .available,
                byteCount: Int64(zipData.count),
                createdAt: now,
                updatedAt: now
            )
            let writeRepo = await MainActor.run { self.repository }
            let stored = try await writeRepo.publishManagedAssets([
                .init(asset: zipAsset, title: title, searchText: "\(title) zip archive bundle", blobData: zipData)
            ])
            await MainActor.run {
                producedAsset = stored.first
            }
            await reportProgress(1.0)
            return stored.map(\.id)
        }

        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Archive failed")
        }
        guard let stored = producedAsset else { return nil }

        lastRunDurationSeconds[.bundleArchiveZip] = max(0.001, ProcessInfo.processInfo.systemUptime - start)
        onAssetsProduced([stored])
        return stored
    }

    // MARK: - Candidate Resolution

    private func resolveTargetAssets(
        kind: AssetKind?,
        explicitIDs: [UUID]?,
        in repo: SQLiteAssetRepository,
        limit: Int = 500
    ) async -> [AssetPayloadReader.Input] {
        let selection = explicitIDs.map(Set.init) ?? (stagedAssetIDs.isEmpty ? nil : stagedAssetIDs)
        let scopes = explicitIDs == nil ? Self.scopes(for: stagedAssetIDs, from: stagedScope) : [:]
        return (try? await AssetPayloadReader.workflowInputs(
            selection: selection,
            kind: kind,
            limit: limit,
            desk: repo,
            clipboard: clipboardInputRepository?(),
            scopes: scopes
        )) ?? []
    }

    static func scopes(for ids: Set<UUID>, from scope: RetentionScope?) -> [UUID: RetentionScope] {
        guard let scope else { return [:] }
        return Dictionary(uniqueKeysWithValues: ids.map { ($0, scope) })
    }
}

private struct UnsafeImageBox: @unchecked Sendable {
    let image: CGImage
}
