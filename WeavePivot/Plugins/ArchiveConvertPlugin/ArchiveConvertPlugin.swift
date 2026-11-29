import CryptoKit
import Foundation
import Observation

/// V0.2 Safe ZIP & ImageIO Toolbox Store (`ARCH-01`).
/// Strictly non-destructive toward user source files (`ADR-006`, `ADR-009`).
@MainActor
@Observable
public final class ArchiveConvertStore {
    public private(set) var inspectedReport: ZipInspectionReport?
    public private(set) var inspectedArchiveURL: URL?
    public private(set) var isInspectingArchive = false
    public var selectedEntryIDs: Set<String> = []
    public var selectedImageURLs: [URL] = []
    public var conversionOptions = ImageConversionOptions()
    public private(set) var tasks: [TaskRecord] = []
    public private(set) var lastStatusMessage: String?
    public private(set) var lastErrorMessage: String?

    @ObservationIgnored public private(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let zipService: SafeZipArchiveService
    @ObservationIgnored public let imageConverter: ImageConversionService
    @ObservationIgnored public var onAssetsProduced: @MainActor ([WeaveAsset]) -> Void
    @ObservationIgnored private var taskStreamTask: Task<Void, Never>?
    @ObservationIgnored private var inspectionTask: Task<Void, Never>?

    public init(
        repository: SQLiteAssetRepository,
        taskEngine: TaskEngine,
        zipService: SafeZipArchiveService = SafeZipArchiveService(),
        imageConverter: ImageConversionService = ImageConversionService(),
        onAssetsProduced: @escaping @MainActor ([WeaveAsset]) -> Void = { _ in }
    ) {
        self.repository = repository
        self.taskEngine = taskEngine
        self.zipService = zipService
        self.imageConverter = imageConverter
        self.onAssetsProduced = onAssetsProduced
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
                self.tasks = snapshot.filter { $0.kind.hasPrefix("archive.") }
            }
        }
    }

    public func stopObservingTasks() {
        taskStreamTask?.cancel()
        taskStreamTask = nil
        inspectionTask?.cancel()
        inspectionTask = nil
        isInspectingArchive = false
    }

    public func cancelTask(id: UUID) async {
        await taskEngine.cancel(id: id)
    }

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

    public func setSelectedImages(_ urls: [URL]) {
        selectedImageURLs = urls.compactMap { url -> URL? in
            guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url) else { return nil }
            return safeURL
        }
    }

    @discardableResult
    public func convertSelectedFilesToDesk() async -> [WeaveAsset] {
        lastErrorMessage = nil
        lastStatusMessage = nil
        let inputs = selectedImageURLs
        guard !inputs.isEmpty else { return [] }

        let repo = repository
        let converter = imageConverter
        let options = conversionOptions
        var produced: [WeaveAsset] = []

        let taskID = await taskEngine.run(
            TaskSubmission(kind: "archive.convertImages", inputAssetIDs: [], isCancellable: true)
        ) { _, reportProgress in
            var created: [WeaveAsset] = []
            let total = Double(inputs.count)
            for (index, url) in inputs.enumerated() {
                try Task.checkCancellation()
                let data = try Data(contentsOf: url)
                let output = try converter.convert(imageData: data, sourceName: url.lastPathComponent, options: options)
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
                await reportProgress(Double(index + 1) / total)
            }
            await MainActor.run {
                produced = created
            }
            return created.map(\.id)
        }

        await taskEngine.awaitCompletion(id: taskID)
        if let record = await taskEngine.record(id: taskID), record.state == .failed {
            lastErrorMessage = LogRedactor.redact(record.errorSummary ?? "Conversion failed")
        }
        if !produced.isEmpty {
            onAssetsProduced(produced)
        }
        return produced
    }

    nonisolated private static func inferAssetKind(forExtension ext: String) -> AssetKind {
        let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "webp", "bmp"]
        if imageExtensions.contains(ext.lowercased()) {
            return .image
        }
        return .file
    }
}

/// V0.2 Built-in Archive & Image Conversion Plugin (`ARCH-01`, ADR-016).
public final class ArchiveConvertPlugin: @unchecked Sendable,
    WeavePlugin,
    HubSidebarContributing,
    FlowStepContributing,
    QuickCommandContributing
{
    public static let pluginID = "builtin.archiveConvert"

    public let manifest: PluginManifest
    public let sidebarItem = HubSidebarDescriptor(
        id: "toolbox",
        titleKey: "toolbox.sidebar.title",
        iconName: WeaveSystemIcon.archiveBrowse.preferredSymbolName,
        order: 25
    )
    public let flowSteps: [FlowStepDescriptor] = [
        FlowStepDescriptor(
            id: "archive.safeExtract",
            titleKey: "toolbox.zip.extractFolder",
            inputTypeIdentifiers: ["public.zip-archive"],
            outputTypeIdentifiers: ["public.item"]
        ),
        FlowStepDescriptor(
            id: "archive.imageConvert",
            titleKey: "toolbox.image.convert",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"]
        )
    ]
    public let quickCommands: [QuickCommandDescriptor] = [
        QuickCommandDescriptor(
            id: "toolbox.open",
            titleKey: "toolbox.sidebar.title",
            iconSystemName: WeaveSystemIcon.archiveBrowse.preferredSymbolName
        )
    ]

    public let store: ArchiveConvertStore
    private var activeContext: PluginContext?

    public init(store: ArchiveConvertStore) {
        self.store = store
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "toolbox.sidebar.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.assetStoreReadWrite, .externalFileBookmark],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.assetStoreReadWrite),
              context.hasCapability(.externalFileBookmark) else {
            return
        }
        activeContext = context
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
}
