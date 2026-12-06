import CoreGraphics
import Foundation
import ImageIO
import Observation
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

public struct WorkflowStepRunRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let stepIndex: Int
    public var state: TaskState
    public var durationSeconds: Double?
    public var errorSummary: String?
    public var inputCount: Int?
    public var outputCount: Int?
    public var inputBytes: Int64?
    public var outputBytes: Int64?
    public var skippedItemCount: Int

    public init(
        id: UUID,
        stepIndex: Int,
        state: TaskState,
        durationSeconds: Double? = nil,
        errorSummary: String? = nil,
        inputCount: Int? = nil,
        outputCount: Int? = nil,
        inputBytes: Int64? = nil,
        outputBytes: Int64? = nil,
        skippedItemCount: Int = 0
    ) {
        self.id = id
        self.stepIndex = stepIndex
        self.state = state
        self.durationSeconds = durationSeconds
        self.errorSummary = errorSummary
        self.inputCount = inputCount
        self.outputCount = outputCount
        self.inputBytes = inputBytes
        self.outputBytes = outputBytes
        self.skippedItemCount = skippedItemCount
    }

    enum CodingKeys: String, CodingKey {
        case id, stepIndex, state, durationSeconds, errorSummary
        case inputCount, outputCount, inputBytes, outputBytes, skippedItemCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.stepIndex = try c.decode(Int.self, forKey: .stepIndex)
        self.state = try c.decode(TaskState.self, forKey: .state)
        self.durationSeconds = try c.decodeIfPresent(Double.self, forKey: .durationSeconds)
        self.errorSummary = try c.decodeIfPresent(String.self, forKey: .errorSummary)
        self.inputCount = try c.decodeIfPresent(Int.self, forKey: .inputCount)
        self.outputCount = try c.decodeIfPresent(Int.self, forKey: .outputCount)
        self.inputBytes = try c.decodeIfPresent(Int64.self, forKey: .inputBytes)
        self.outputBytes = try c.decodeIfPresent(Int64.self, forKey: .outputBytes)
        self.skippedItemCount = try c.decodeIfPresent(Int.self, forKey: .skippedItemCount) ?? 0
    }
}

public struct WorkflowRunRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let workflowID: UUID
    public let workflowName: String
    public let startedAt: Date
    public var finishedAt: Date?
    public var durationSeconds: Double
    public var state: TaskState
    public var stepRecords: [WorkflowStepRunRecord]
    public let inputAssetIDs: [UUID]
    var inputAssetScopes: [UUID: RetentionScope]?
    public var outputAssetIDs: [UUID]
    public var failedStepIndex: Int?
    public var errorSummary: String?

    public init(
        id: UUID = UUID(),
        workflowID: UUID,
        workflowName: String,
        startedAt: Date = Date(),
        finishedAt: Date? = nil,
        durationSeconds: Double = 0,
        state: TaskState = .running,
        stepRecords: [WorkflowStepRunRecord] = [],
        inputAssetIDs: [UUID] = [],
        outputAssetIDs: [UUID] = [],
        failedStepIndex: Int? = nil,
        errorSummary: String? = nil
    ) {
        self.id = id
        self.workflowID = workflowID
        self.workflowName = workflowName
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.durationSeconds = durationSeconds
        self.state = state
        self.stepRecords = stepRecords
        self.inputAssetIDs = inputAssetIDs
        self.outputAssetIDs = outputAssetIDs
        self.failedStepIndex = failedStepIndex
        self.errorSummary = errorSummary
    }
}

/// Session-only preview card representing an input staged inside Flow Studio (`FLOW-P1-05`).
public struct FlowStagedInputPreview: Identifiable, Sendable, Equatable {
    public enum SourceKind: Sendable, Equatable {
        case asset(UUID)
        case file(URL)
        case inlineText
    }

    public let id: String
    public let source: SourceKind
    public let assetKind: AssetKind
    public let title: String
    public let byteCount: Int
    public let thumbnailData: Data?
    public let textSnippet: String?

    public init(
        id: String,
        source: SourceKind,
        assetKind: AssetKind,
        title: String,
        byteCount: Int,
        thumbnailData: Data? = nil,
        textSnippet: String? = nil
    ) {
        self.id = id
        self.source = source
        self.assetKind = assetKind
        self.title = title
        self.byteCount = byteCount
        self.thumbnailData = thumbnailData
        self.textSnippet = textSnippet
    }
}

/// Session-only live output preview card shown immediately in Flow Studio's inspector (`FLOW-P1-06`).
/// Never persisted to disk and cleared immediately when Mist Shield activates (`ADR-006`).
public struct WorkflowOutputPreviewItem: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let assetID: UUID?
    public let kind: AssetKind
    public let title: String
    public let fileExtension: String
    public let byteCount: Int
    public let textSnippet: String?
    public let fullText: String?
    public let thumbnailData: Data?
    public let rawData: Data?
    public let fileURL: URL?

    public init(
        id: UUID = UUID(),
        assetID: UUID? = nil,
        kind: AssetKind,
        title: String,
        fileExtension: String,
        byteCount: Int,
        textSnippet: String? = nil,
        fullText: String? = nil,
        thumbnailData: Data? = nil,
        rawData: Data? = nil,
        fileURL: URL? = nil
    ) {
        self.id = id
        self.assetID = assetID
        self.kind = kind
        self.title = title
        self.fileExtension = fileExtension
        self.byteCount = byteCount
        self.textSnippet = textSnippet
        self.fullText = fullText
        self.thumbnailData = thumbnailData
        self.rawData = rawData
        self.fileURL = fileURL
    }
}

/// Request-local result returned to callers that need to report the exact run they started.
public struct WorkflowRunRequestResult: Sendable {
    public enum Status: Sendable, Equatable {
        case finished
        case alreadyRunning
        case workflowUnavailable
        case cancelled
    }

    public let status: Status
    public let record: WorkflowRunRecord?
    public let outputs: [WorkflowOutputPreviewItem]
    public let committedAssets: [WeaveAsset]

    public init(
        status: Status,
        record: WorkflowRunRecord? = nil,
        outputs: [WorkflowOutputPreviewItem] = [],
        committedAssets: [WeaveAsset] = []
    ) {
        self.status = status
        self.record = record
        self.outputs = outputs
        self.committedAssets = committedAssets
    }
}

public struct PersistedWorkflowState: Codable, Sendable, Equatable {
    public var workflows: [SerialWorkflowDefinition]
    public var runHistory: [WorkflowRunRecord]

    public init(
        workflows: [SerialWorkflowDefinition] = SerialWorkflowDefinition.defaultStarterWorkflows(),
        runHistory: [WorkflowRunRecord] = []
    ) {
        self.workflows = workflows.isEmpty ? SerialWorkflowDefinition.defaultStarterWorkflows() : workflows
        self.runHistory = Array(runHistory.prefix(50))
    }
}

/// Atomic local workflow definitions and redacted execution history store (`FLOW-02`).
public final class WorkflowPersistenceStore: @unchecked Sendable {
    public enum Mode: Sendable, Equatable {
        case persistent(fileURL: URL)
        case ephemeral
    }

    public static let maxHistoryCount = 50
    public let mode: Mode
    private let stateLock = NSRecursiveLock()
    private var _current: PersistedWorkflowState

    public var current: PersistedWorkflowState {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _current
    }

    public init(mode: Mode) {
        self.mode = mode
        self._current = Self.load(mode: mode)
    }

    public static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport
            .appendingPathComponent("WeavePivot", isDirectory: true)
            .appendingPathComponent("Workflows", isDirectory: true)
            .appendingPathComponent("workflows.json")
    }

    public func save(_ state: PersistedWorkflowState) throws {
        stateLock.lock()
        defer { stateLock.unlock() }

        let sanitizedHistory = state.runHistory.prefix(Self.maxHistoryCount).map { record in
            var copy = record
            if let summary = copy.errorSummary {
                copy.errorSummary = LogRedactor.redact(summary)
            }
            copy.stepRecords = copy.stepRecords.map { step in
                var s = step
                if let err = s.errorSummary {
                    s.errorSummary = LogRedactor.redact(err)
                }
                return s
            }
            return copy
        }
        let sanitized = PersistedWorkflowState(
            workflows: state.workflows,
            runHistory: Array(sanitizedHistory)
        )

        if case .persistent(let fileURL) = mode {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(sanitized)
            do {
                try POSIXAtomicFileStore.writeAtomic(data, to: fileURL)
            } catch let error as POSIXAtomicFileStoreError {
                throw error.nsError
            }
        }
        _current = sanitized
    }

    private static func load(mode: Mode) -> PersistedWorkflowState {
        guard case .persistent(let fileURL) = mode,
              let data = try? POSIXAtomicFileStore.readRegularFile(at: fileURL, maxBytes: 4 * 1024 * 1024) else {
            return PersistedWorkflowState()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(PersistedWorkflowState.self, from: data)) ?? PersistedWorkflowState()
    }
}

/// Dynamic flow step contributed by an active `FlowStepExecuting` plugin (`ADR-016`, `FLOW-02`).
public struct RegisteredPluginFlowStep: Sendable, Equatable, Identifiable {
    public let pluginID: String
    public let descriptor: FlowStepDescriptor

    public var id: String { "\(pluginID)::\(descriptor.id)" }

    public init(pluginID: String, descriptor: FlowStepDescriptor) {
        self.pluginID = pluginID
        self.descriptor = descriptor
    }
}

public enum WorkflowExecutionError: Error, LocalizedError, Equatable, Sendable {
    case workflowInvalid
    case noInputProvided
    case noMatchingInputAssets
    case emptyStepInputs(WorkflowStepTemplate)
    case emptyTextOutput
    case unreadableImageAsset
    case stepTimedOut(seconds: Double)
    case unsafeExportDirectory
    case exportDirectoryMissing
    case pluginStepUnavailable(pluginID: String, stepID: String)

    public var errorDescription: String? {
        switch self {
        case .workflowInvalid: "Workflow configuration contains validation errors."
        case .noInputProvided: "No input selected. Drop files, load clipboard, or choose Desk assets."
        case .noMatchingInputAssets: "No matching assets available for workflow input."
        case .emptyStepInputs(let template): "No valid inputs for step \(template.rawValue)."
        case .emptyTextOutput: "OCR produced empty text."
        case .unreadableImageAsset: "Unable to decode input image."
        case .stepTimedOut(let seconds): "Step timed out after \(Int(seconds))s."
        case .unsafeExportDirectory: "Export directory failed symlink or path safety validation."
        case .exportDirectoryMissing: "Export directory does not exist."
        case .pluginStepUnavailable(let pluginID, let stepID): "Plugin step \(pluginID)/\(stepID) is unavailable."
        }
    }
}

/// Manages per-run temporary spill files for large payloads (> 4 MB) so batch flows stay memory-safe (`FLOW-P1-03`).
/// Uses `0o700` / `0o600` private permissions and cleans up every run directory deterministically.
final class FlowTempArtifactManager: Sendable {
    static let inlineMemoryThresholdBytes = 4 * 1024 * 1024
    let runDirectory: URL

    init(runID: UUID) {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("WeavePivot-FlowRuns", isDirectory: true)
            .appendingPathComponent(runID.uuidString, isDirectory: true)
        self.runDirectory = base
    }

    func spillIfLarge(_ data: Data, fileExtension: String) -> (inlineData: Data, fileURL: URL?) {
        guard data.count > Self.inlineMemoryThresholdBytes else {
            return (data, nil)
        }
        let ext = ManagedBlobStore.sanitizeExtension(fileExtension)
        let name = "\(UUID().uuidString).\(ext.isEmpty ? "dat" : ext)"
        do {
            try FileManager.default.createDirectory(
                at: runDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let url = runDirectory.appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return (Data(), url)
        } catch {
            return (data, nil)
        }
    }

    func containsTrustedSpillFile(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            return false
        }
        let canonicalRoot = runDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        let canonicalFile = url.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"
        return canonicalFile.hasPrefix(prefix) && FileManager.default.fileExists(atPath: canonicalFile)
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: runDirectory)
    }
}

private struct WorkflowPipelineItem: Sendable {
    var kind: AssetKind
    var data: Data
    var text: String?
    var stem: String
    var fileExtension: String
    var fileURL: URL?
    var metadata: [String: String]

    init(
        kind: AssetKind,
        data: Data,
        text: String? = nil,
        stem: String,
        fileExtension: String,
        fileURL: URL? = nil,
        metadata: [String: String] = [:]
    ) {
        self.kind = kind
        self.data = data
        self.text = text
        self.stem = stem
        self.fileExtension = fileExtension
        self.fileURL = fileURL
        self.metadata = metadata
    }

    var byteCount: Int {
        if !data.isEmpty { return data.count }
        if let fileURL,
           let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
            return max(0, size)
        }
        return text?.utf8.count ?? 0
    }

    func readData() throws -> Data {
        if !data.isEmpty { return data }
        if let fileURL { return try Data(contentsOf: fileURL) }
        if let text { return Data(text.utf8) }
        return Data()
    }

    func toPluginItem() -> PluginFlowItem {
        PluginFlowItem(
            kind: kind,
            data: data,
            text: text,
            stem: stem,
            fileExtension: fileExtension,
            fileURL: fileURL,
            metadata: metadata
        )
    }

    static func fromPluginItem(_ item: PluginFlowItem, tempManager: FlowTempArtifactManager?) -> WorkflowPipelineItem {
        // Security boundary (`P0-1`): external plugins may NEVER inject arbitrary host filesystem paths
        // via `PluginFlowItem.fileURL`. Only spill files inside this run's managed `FlowTempArtifactManager`
        // directory (non-symlink, canonical prefix match) are accepted.
        if let existingURL = item.fileURL, item.data.isEmpty,
           tempManager?.containsTrustedSpillFile(existingURL) == true {
            return WorkflowPipelineItem(
                kind: item.kind,
                data: Data(),
                text: item.text,
                stem: item.stem,
                fileExtension: item.fileExtension,
                fileURL: existingURL,
                metadata: item.metadata
            )
        }
        if let tempManager {
            let spilled = tempManager.spillIfLarge(item.data, fileExtension: item.fileExtension)
            return WorkflowPipelineItem(
                kind: item.kind,
                data: spilled.inlineData,
                text: item.text,
                stem: item.stem,
                fileExtension: item.fileExtension,
                fileURL: spilled.fileURL,
                metadata: item.metadata
            )
        }
        return WorkflowPipelineItem(
            kind: item.kind,
            data: item.data,
            text: item.text,
            stem: item.stem,
            fileExtension: item.fileExtension,
            fileURL: nil,
            metadata: item.metadata
        )
    }
}

private struct WorkflowCheckpoint: Sendable {
    let workflowSnapshot: SerialWorkflowDefinition
    let nextStepIndex: Int
    let itemsBeforeFailedStep: [WorkflowPipelineItem]
    let priorStepRecords: [WorkflowStepRunRecord]
    let committedAssets: [WeaveAsset]
    let inputAssetIDs: [UUID]
    let inputAssetScopes: [UUID: RetentionScope]
    let tempManager: FlowTempArtifactManager?
}

private struct PendingExportDelivery: Sendable {
    var directory: URL
    var items: [WorkflowPipelineItem]
}

private struct WorkflowStepExecutionResult: Sendable {
    var items: [WorkflowPipelineItem]
    var committedAssets: [WeaveAsset] = []
    var pendingDeskItems: [WorkflowPipelineItem] = []
    var pendingExports: [PendingExportDelivery] = []
    var copiedText: String?
    var skippedItemCount: Int = 0
}

/// Unified configurable serial workflow orchestrator (`FLOW-02`, `ADR-023`, `FLOW-P1-01..03`).
/// Supports unified plugin & core operators, UTType chain validation, multi-source explicit inputs,
/// bounded per-item concurrency, streaming temp payloads, per-item error isolation, undo/redo editing,
/// live output previews, checkpointed single-step retry, and persistent redacted execution history.
@MainActor
@Observable
public final class WorkflowOrchestrator {
    public static let maxPinnedIslandDropSlots = 3

    public private(set) var workflows: [SerialWorkflowDefinition]
    public var selectedWorkflowID: UUID? {
        didSet {
            syncSelectedStepAndValidation()
        }
    }
    public var selectedStepID: UUID?
    public private(set) var runHistory: [WorkflowRunRecord]
    public private(set) var activeRun: WorkflowRunRecord?
    public private(set) var validationIssues: [WorkflowValidationIssue] = []

    /// Explicit staged inputs (Desk/Clipboard assets, dropped files, or pasted inline text).
    public var stagedAssetIDs: Set<UUID> = [] {
        didSet {
            stagedScope = nil
            scheduleStagedPreviewRefresh()
        }
    }
    public private(set) var stagedFileURLs: [URL] = []
    public private(set) var stagedInlineText: String? = nil
    public private(set) var stagedInputPreviews: [FlowStagedInputPreview] = []

    /// Live session output cards from the most recent completed run (`FLOW-P1-06`).
    public private(set) var lastRunOutputs: [WorkflowOutputPreviewItem] = []
    public private(set) var lastRunNotice: String? = nil
    public private(set) var lastRunCompletionCounter: Int = 0

    /// Dynamic executable flow steps contributed by currently active plugins (`FlowStepExecuting`).
    public var availablePluginSteps: [RegisteredPluginFlowStep] = [] {
        didSet {
            syncSelectedStepAndValidation()
        }
    }
    /// Live default step timeout synced from `FlowPlugin` settings (`FLOW-P1-03`).
    public var defaultStepTimeoutSeconds: Double = 30.0

    @ObservationIgnored private var stagedScope: RetentionScope?
    @ObservationIgnored private var stagedPreviewTask: Task<Void, Never>?
    @ObservationIgnored private var undoStack: [UUID: [SerialWorkflowDefinition]] = [:]
    @ObservationIgnored private var redoStack: [UUID: [SerialWorkflowDefinition]] = [:]
    private var undoRevision: Int = 0

    @ObservationIgnored var clipboardInputRepository: (@MainActor () -> SQLiteAssetRepository?)?
    @ObservationIgnored public private(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let store: WorkflowPersistenceStore
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let ocrService: any TextRecognizing
    @ObservationIgnored public let imageConverter: ImageConversionService
    @ObservationIgnored public let zipService: SafeZipArchiveService
    @ObservationIgnored public var captureOperatorProvider: (any CaptureFlowOperatorProviding)?
    @ObservationIgnored public var pluginStepExecutor: (
        @Sendable (String, String, [PluginFlowItem], [String: PluginSettingValue]) async throws -> [PluginFlowItem]
    )?
    @ObservationIgnored public var isMistShieldActive: @MainActor () -> Bool = { false }

    @ObservationIgnored public var onWritePasteboardText: @MainActor (String) -> Void
    @ObservationIgnored public var onAssetsProduced: @MainActor ([WeaveAsset]) -> Void
    @ObservationIgnored public var onWorkflowsChanged: @MainActor ([SerialWorkflowDefinition]) -> Void

    @ObservationIgnored private var checkpointsByRunID: [UUID: WorkflowCheckpoint] = [:]
    @ObservationIgnored private var checkpointOrder: [UUID] = []
    @ObservationIgnored private var activeEngineTaskID: UUID?
    @ObservationIgnored private var isExecutingRun = false
    @ObservationIgnored private var cancelRequestedDuringLoad = false

    public init(
        repository: SQLiteAssetRepository,
        store: WorkflowPersistenceStore,
        taskEngine: TaskEngine,
        ocrService: any TextRecognizing = AppleVisionOCRService(),
        imageConverter: ImageConversionService = ImageConversionService(),
        zipService: SafeZipArchiveService = SafeZipArchiveService(),
        onWritePasteboardText: @escaping @MainActor (String) -> Void = { _ in },
        onAssetsProduced: @escaping @MainActor ([WeaveAsset]) -> Void = { _ in },
        onWorkflowsChanged: @escaping @MainActor ([SerialWorkflowDefinition]) -> Void = { _ in }
    ) {
        self.repository = repository
        self.store = store
        self.taskEngine = taskEngine
        self.ocrService = ocrService
        self.imageConverter = imageConverter
        self.zipService = zipService
        self.onWritePasteboardText = onWritePasteboardText
        self.onAssetsProduced = onAssetsProduced
        self.onWorkflowsChanged = onWorkflowsChanged

        self.workflows = store.current.workflows
        self.runHistory = store.current.runHistory
        self.selectedWorkflowID = store.current.workflows.first?.id
        self.selectedStepID = store.current.workflows.first?.steps.first?.id
        syncSelectedStepAndValidation()
    }

    public var selectedWorkflow: SerialWorkflowDefinition? {
        guard let selectedWorkflowID else { return workflows.first }
        return workflows.first(where: { $0.id == selectedWorkflowID }) ?? workflows.first
    }

    public var selectedStep: WorkflowStep? {
        guard let wf = selectedWorkflow else { return nil }
        if let selectedStepID, let found = wf.steps.first(where: { $0.id == selectedStepID }) {
            return found
        }
        return wf.steps.first
    }

    public var hasExplicitStagedInputs: Bool {
        !stagedAssetIDs.isEmpty || !stagedFileURLs.isEmpty || (stagedInlineText?.isEmpty == false)
    }

    public var totalStagedInputCount: Int {
        stagedAssetIDs.count + stagedFileURLs.count + ((stagedInlineText?.isEmpty == false) ? 1 : 0)
    }

    public var canUndoSelectedWorkflow: Bool {
        _ = undoRevision
        guard let id = selectedWorkflow?.id else { return false }
        return !(undoStack[id]?.isEmpty ?? true)
    }

    public var canRedoSelectedWorkflow: Bool {
        _ = undoRevision
        guard let id = selectedWorkflow?.id else { return false }
        return !(redoStack[id]?.isEmpty ?? true)
    }

    /// Workflows sorted with pinned items first while preserving user order.
    public var orderedWorkflows: [SerialWorkflowDefinition] {
        let pinned = workflows.filter(\.isPinned)
        let regular = workflows.filter { !$0.isPinned }
        return pinned + regular
    }

    /// Up to 3 workflows pinned as top-edge Island Drop-to-Flow slots (`FLOW-P1-08`).
    public var pinnedIslandDropWorkflows: [SerialWorkflowDefinition] {
        Array(workflows.filter(\.isPinnedToIslandDrop).prefix(Self.maxPinnedIslandDropSlots))
    }

    /// Returns workflows compatible with the provided asset kinds (`FLOW-P1-07`).
    public func matchingWorkflows(for kinds: Set<AssetKind>) -> [SerialWorkflowDefinition] {
        guard !kinds.isEmpty else { return orderedWorkflows }
        return orderedWorkflows.filter { wf in
            let accepted = wf.acceptedInputKinds(pluginSteps: availablePluginSteps)
            return !accepted.isDisjoint(with: kinds)
        }
    }

    public func replaceRepository(_ repository: SQLiteAssetRepository) {
        self.repository = repository
        scheduleStagedPreviewRefresh()
    }

    // MARK: - Explicit Input Staging (`FLOW-P1-05`)

    public func stageAssets(_ ids: Set<UUID>) {
        stageAssets(ids, from: nil)
    }

    func stageAssets(_ ids: Set<UUID>, from scope: RetentionScope?) {
        stagedAssetIDs = ids
        stagedScope = scope
        scheduleStagedPreviewRefresh()
    }

    public func addStagedFiles(_ urls: [URL]) {
        var added = false
        for url in urls {
            guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url) else { continue }
            if !stagedFileURLs.contains(safeURL) {
                stagedFileURLs.append(safeURL)
                added = true
            }
        }
        if added {
            scheduleStagedPreviewRefresh()
        }
    }

    public func stageFileURLs(_ urls: [URL]) {
        stagedAssetIDs = []
        stagedScope = nil
        stagedInlineText = nil
        stagedFileURLs = []
        addStagedFiles(urls)
    }

    public func clearStagedInputs() {
        clearStagedAssets()
    }

    public func stageInlineText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        stagedInlineText = text
        scheduleStagedPreviewRefresh()
    }

    public func removeStagedInput(id: String) {
        if id == "inline-text" {
            stagedInlineText = nil
        } else if id.hasPrefix("asset:"), let uuid = UUID(uuidString: String(id.dropFirst("asset:".count))) {
            stagedAssetIDs.remove(uuid)
        } else if id.hasPrefix("file:") {
            let path = String(id.dropFirst("file:".count))
            stagedFileURLs.removeAll { $0.path == path }
        }
        scheduleStagedPreviewRefresh()
    }

    public func clearStagedAssets() {
        stagedAssetIDs = []
        stagedScope = nil
        stagedFileURLs = []
        stagedInlineText = nil
        stagedInputPreviews = []
    }

    /// Clears transient session text/output previews when Mist Shield activates (`ADR-006`).
    public func clearSensitiveSessionPreviews() {
        stagedInlineText = nil
        lastRunOutputs = []
        lastRunNotice = nil
        scheduleStagedPreviewRefresh()
    }

    /// Pulls the latest clipboard item into Flow Studio's explicit input strip (respects Mist Shield).
    @discardableResult
    public func stageLatestClipboardItem() async -> Bool {
        guard !isMistShieldActive(), let clipRepo = clipboardInputRepository?() else { return false }
        guard let latest = (try? await clipRepo.query(AssetQuery(scope: .clipboardHistory, limit: 1)))?.first else {
            return false
        }
        var next = stagedAssetIDs
        next.insert(latest.id)
        stageAssets(next, from: .clipboardHistory)
        return true
    }

    public func refreshStagedInputPreviewsNow() async {
        let assetIDs = stagedAssetIDs
        let scopes = FlowPresetRunner.scopes(for: assetIDs, from: stagedScope)
        let files = stagedFileURLs
        let inlineText = stagedInlineText
        let deskRepo = repository
        let clipRepo = clipboardInputRepository?()
        let mist = isMistShieldActive()

        let previews = await Task.detached(priority: .utility) { () -> [FlowStagedInputPreview] in
            var built: [FlowStagedInputPreview] = []

            if let inlineText, !inlineText.isEmpty, !mist {
                let firstLine = inlineText
                    .split(whereSeparator: \.isNewline)
                    .first
                    .map(String.init)?
                    .trimmingCharacters(in: .whitespaces) ?? ""
                built.append(FlowStagedInputPreview(
                    id: "inline-text",
                    source: .inlineText,
                    assetKind: .text,
                    title: firstLine.isEmpty ? "Text" : String(firstLine.prefix(40)),
                    byteCount: inlineText.utf8.count,
                    textSnippet: String(inlineText.prefix(120))
                ))
            }

            if !assetIDs.isEmpty {
                let resolved = (try? await AssetPayloadReader.workflowInputs(
                    selection: assetIDs,
                    kind: nil,
                    limit: 100,
                    desk: deskRepo,
                    clipboard: clipRepo,
                    scopes: scopes
                )) ?? []
                for input in resolved {
                    if Task.isCancelled { return built }
                    let asset = input.asset
                    var thumbData: Data? = nil
                    if asset.kind == .image, !mist,
                       let (raw, _) = try? await AssetPayloadReader.readData(for: asset, repository: input.repository) {
                        thumbData = Self.makeCompactThumbnailPNG(from: raw, maxEdge: 96)
                    }
                    let snippet: String? = mist ? nil : asset.readableText.map { String($0.prefix(80)) }
                    built.append(FlowStagedInputPreview(
                        id: "asset:\(asset.id.uuidString)",
                        source: .asset(asset.id),
                        assetKind: asset.kind,
                        title: mist ? MistShieldMask.fixedPlaceholder : asset.defaultDisplayTitle,
                        byteCount: Int(max(0, asset.byteCount)),
                        thumbnailData: thumbData,
                        textSnippet: snippet
                    ))
                }
            }

            for url in files {
                if Task.isCancelled { return built }
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
                let size = values?.fileSize ?? 0
                let ut = values?.contentType ?? UTType(filenameExtension: url.pathExtension)
                let kind: AssetKind = (ut?.conforms(to: .image) == true) ? .image : .file
                var thumbData: Data? = nil
                if kind == .image, !mist, size > 0, size <= 64 * 1024 * 1024,
                   let cg = ThumbnailService.downsample(url: url, maxPixelSize: 96) {
                    thumbData = ThumbnailService.encodePNG(from: cg)
                }
                built.append(FlowStagedInputPreview(
                    id: "file:\(url.path)",
                    source: .file(url),
                    assetKind: kind,
                    title: mist ? MistShieldMask.fixedPlaceholder : url.lastPathComponent,
                    byteCount: size,
                    thumbnailData: thumbData
                ))
            }

            return built
        }.value

        guard !Task.isCancelled else { return }
        stagedInputPreviews = previews
    }

    private func scheduleStagedPreviewRefresh() {
        stagedPreviewTask?.cancel()
        stagedPreviewTask = Task { @MainActor [weak self] in
            await self?.refreshStagedInputPreviewsNow()
        }
    }

    // MARK: - Workflow CRUD, Recipes, `.weaveflow` Import/Export & Undo/Redo

    @discardableResult
    public func createNewWorkflow(name: String = "Custom Flow") -> SerialWorkflowDefinition {
        let initialStep = WorkflowStepTemplate.cleanText.makeDefaultStep(timeoutSeconds: defaultStepTimeoutSeconds)
        let deliverStep = WorkflowStepTemplate.deliverOutput.makeDefaultStep(timeoutSeconds: min(defaultStepTimeoutSeconds, 15))
        let created = SerialWorkflowDefinition(
            name: name,
            steps: [initialStep, deliverStep],
            failurePolicy: .stopAndKeepCompleted
        )
        workflows.insert(created, at: 0)
        selectedWorkflowID = created.id
        selectedStepID = initialStep.id
        persistState()
        onWorkflowsChanged(workflows)
        return created
    }

    @discardableResult
    public func cloneRecipe(_ recipeID: FlowRecipeID, localizedTitle: String) -> SerialWorkflowDefinition {
        let created = recipeID.instantiateWorkflow(name: localizedTitle, defaultTimeout: defaultStepTimeoutSeconds)
        workflows.insert(created, at: 0)
        selectedWorkflowID = created.id
        selectedStepID = created.steps.first?.id
        persistState()
        onWorkflowsChanged(workflows)
        return created
    }

    @discardableResult
    public func duplicateWorkflow(id: UUID, copySuffix: String = "Copy") -> SerialWorkflowDefinition? {
        guard let existing = workflows.first(where: { $0.id == id }) else { return nil }
        let clonedSteps = existing.steps.map {
            WorkflowStep(id: UUID(), isEnabled: $0.isEnabled, timeoutSeconds: $0.timeoutSeconds, kind: $0.kind)
        }
        let cloned = SerialWorkflowDefinition(
            id: UUID(),
            name: String("\(existing.name) \(copySuffix)".prefix(80)),
            steps: clonedSteps,
            failurePolicy: existing.failurePolicy,
            updatedAt: Date(),
            isPinned: false,
            isPinnedToIslandDrop: false,
            iconName: existing.iconName,
            inputSourceMode: existing.inputSourceMode,
            itemErrorPolicy: existing.itemErrorPolicy,
            recipeID: nil
        )
        workflows.insert(cloned, at: 0)
        selectedWorkflowID = cloned.id
        selectedStepID = cloned.steps.first?.id
        persistState()
        onWorkflowsChanged(workflows)
        return cloned
    }

    public func deleteWorkflow(id: UUID) {
        guard workflows.count > 1 else { return }
        workflows.removeAll { $0.id == id }
        undoStack.removeValue(forKey: id)
        redoStack.removeValue(forKey: id)
        if selectedWorkflowID == id {
            selectedWorkflowID = workflows.first?.id
            selectedStepID = selectedWorkflow?.steps.first?.id
        }
        syncSelectedStepAndValidation()
        persistState()
        onWorkflowsChanged(workflows)
    }

    public func togglePinWorkflow(id: UUID) {
        guard let idx = workflows.firstIndex(where: { $0.id == id }) else { return }
        workflows[idx].isPinned.toggle()
        workflows[idx].updatedAt = Date()
        persistState()
        onWorkflowsChanged(workflows)
    }

    /// Toggles pinning a workflow onto the top-edge Island Drop-to-Flow dock (max 3 slots, `FLOW-P1-08`).
    @discardableResult
    public func toggleIslandDropPin(id: UUID) -> Bool {
        guard let idx = workflows.firstIndex(where: { $0.id == id }) else { return false }
        if workflows[idx].isPinnedToIslandDrop {
            workflows[idx].isPinnedToIslandDrop = false
        } else {
            let currentPinned = workflows.filter(\.isPinnedToIslandDrop)
            if currentPinned.count >= Self.maxPinnedIslandDropSlots,
               let oldest = currentPinned.last,
               let oldIdx = workflows.firstIndex(where: { $0.id == oldest.id }) {
                workflows[oldIdx].isPinnedToIslandDrop = false
            }
            workflows[idx].isPinnedToIslandDrop = true
        }
        workflows[idx].updatedAt = Date()
        persistState()
        onWorkflowsChanged(workflows)
        return workflows[idx].isPinnedToIslandDrop
    }

    public func exportWorkflowData(id: UUID) throws -> Data {
        guard let wf = workflows.first(where: { $0.id == id }) else {
            throw WorkflowExecutionError.workflowInvalid
        }
        return try WeaveFlowExportDocument(workflow: wf).encodedJSON()
    }

    @discardableResult
    public func importWorkflow(
        from data: Data,
        activePluginIDs: Set<String> = []
    ) throws -> (workflow: SerialWorkflowDefinition, missingPluginIDs: [String]) {
        let (imported, requiredPlugins) = try WeaveFlowExportDocument.decodeSanitized(from: data)
        workflows.insert(imported, at: 0)
        selectedWorkflowID = imported.id
        selectedStepID = imported.steps.first?.id
        syncSelectedStepAndValidation()
        persistState()
        onWorkflowsChanged(workflows)
        let missing = activePluginIDs.isEmpty ? [] : requiredPlugins.filter { !activePluginIDs.contains($0) }
        return (imported, missing)
    }

    public func saveWorkflow(_ updated: SerialWorkflowDefinition) {
        if let idx = workflows.firstIndex(where: { $0.id == updated.id }) {
            workflows[idx] = updated
        } else {
            workflows.insert(updated, at: 0)
        }
        syncSelectedStepAndValidation()
        persistState()
        onWorkflowsChanged(workflows)
    }

    public func mutateSelectedWorkflow(_ mutate: (inout SerialWorkflowDefinition) -> Void) {
        guard var wf = selectedWorkflow else { return }
        let before = wf
        mutate(&wf)
        guard wf != before else { return }
        pushUndoSnapshot(before)
        wf.updatedAt = Date()
        saveWorkflow(wf)
    }

    public func undoSelectedWorkflow() {
        guard let current = selectedWorkflow,
              var stack = undoStack[current.id],
              let previous = stack.popLast() else { return }
        undoStack[current.id] = stack
        redoStack[current.id, default: []].append(current)
        undoRevision &+= 1
        saveWorkflow(previous)
    }

    public func redoSelectedWorkflow() {
        guard let current = selectedWorkflow,
              var stack = redoStack[current.id],
              let next = stack.popLast() else { return }
        redoStack[current.id] = stack
        undoStack[current.id, default: []].append(current)
        undoRevision &+= 1
        saveWorkflow(next)
    }

    private func pushUndoSnapshot(_ snapshot: SerialWorkflowDefinition) {
        var stack = undoStack[snapshot.id, default: []]
        stack.append(snapshot)
        if stack.count > 40 {
            stack.removeFirst(stack.count - 40)
        }
        undoStack[snapshot.id] = stack
        redoStack[snapshot.id] = []
        undoRevision &+= 1
    }

    public func appendStep(template: WorkflowStepTemplate, at index: Int? = nil) {
        let newStep = template.makeDefaultStep(timeoutSeconds: defaultStepTimeoutSeconds)
        mutateSelectedWorkflow { wf in
            wf.insertStep(newStep, at: index)
        }
        selectedStepID = newStep.id
    }

    public func appendPluginStep(_ registered: RegisteredPluginFlowStep, resolvedTitle: String, at index: Int? = nil) {
        var defaults: [String: PluginSettingValue] = [:]
        for field in registered.descriptor.parameters {
            switch field.control {
            case .toggle(let flag): defaults[field.id] = .bool(flag)
            case .segmented(_, let def), .dropdown(_, let def): defaults[field.id] = .string(def)
            case .text(_, let def, _): defaults[field.id] = .string(def)
            case .slider(_, _, _, _, let def): defaults[field.id] = .double(def)
            case .multiSelect(_, let defs): defaults[field.id] = .stringList(defs)
            case .folderPicker: defaults[field.id] = .string("")
            case .templateText(_, let def, _): defaults[field.id] = .string(def)
            case .permissionLink, .secret: break
            }
        }
        let newStep = WorkflowStep(
            isEnabled: true,
            timeoutSeconds: defaultStepTimeoutSeconds,
            kind: .pluginStep(
                pluginID: registered.pluginID,
                stepID: registered.descriptor.id,
                title: resolvedTitle,
                parameters: defaults
            )
        )
        mutateSelectedWorkflow { wf in
            wf.insertStep(newStep, at: index)
        }
        selectedStepID = newStep.id
    }

    public func duplicateStep(id: UUID) {
        var createdID: UUID?
        mutateSelectedWorkflow { wf in
            createdID = wf.duplicateStep(id: id)?.id
        }
        if let createdID {
            selectedStepID = createdID
        }
    }

    public func moveStep(id: UUID, toIndex: Int) {
        mutateSelectedWorkflow { wf in
            _ = wf.moveStep(id: id, toIndex: toIndex)
        }
    }

    public func pluginStepDescriptor(pluginID: String, stepID: String) -> FlowStepDescriptor? {
        availablePluginSteps.first { $0.pluginID == pluginID && $0.descriptor.id == stepID }?.descriptor
    }

    public func cancelActiveRun() async {
        cancelRequestedDuringLoad = true
        guard let activeEngineTaskID else { return }
        await taskEngine.cancel(id: activeEngineTaskID)
    }

    // MARK: - Execution Entry Points

    @discardableResult
    public func runSelectedWorkflow(explicitAssetIDs: [UUID]? = nil) async -> [WeaveAsset] {
        guard let selectedWorkflow else { return [] }
        return await runWorkflow(id: selectedWorkflow.id, explicitAssetIDs: explicitAssetIDs)
    }

    @discardableResult
    public func runWorkflow(
        id: UUID,
        explicitAssetIDs: [UUID]? = nil,
        explicitScope: RetentionScope? = nil,
        fileURLs: [URL]? = nil,
        inlineText: String? = nil,
        allowClipboardFallback: Bool = false
    ) async -> [WeaveAsset] {
        let requested: Set<UUID>? = explicitAssetIDs.map(Set.init) ?? (stagedAssetIDs.isEmpty ? nil : stagedAssetIDs)
        let scopes: [UUID: RetentionScope]
        if let explicitAssetIDs, let explicitScope {
            scopes = Dictionary(uniqueKeysWithValues: explicitAssetIDs.map { ($0, explicitScope) })
        } else if explicitAssetIDs == nil {
            scopes = FlowPresetRunner.scopes(for: stagedAssetIDs, from: stagedScope)
        } else {
            scopes = [:]
        }
        let effectiveFiles = fileURLs ?? (explicitAssetIDs == nil && inlineText == nil ? stagedFileURLs : [])
        let effectiveText = inlineText ?? (explicitAssetIDs == nil && fileURLs == nil ? stagedInlineText : nil)
        let result = await runWorkflowInternal(
            id: id,
            requested: requested,
            scopes: scopes,
            fileURLs: effectiveFiles,
            inlineText: effectiveText,
            allowClipboardFallback: allowClipboardFallback
        )
        return result.committedAssets
    }

    /// Runs a workflow with call-local files/text, without reading or mutating Flow Studio's staged inputs.
    public func runWorkflowRequest(
        id: UUID,
        fileURLs: [URL] = [],
        inlineText: String? = nil,
        allowClipboardFallback: Bool = false
    ) async -> WorkflowRunRequestResult {
        await runWorkflowInternal(
            id: id,
            requested: nil,
            scopes: [:],
            fileURLs: fileURLs,
            inlineText: inlineText,
            allowClipboardFallback: allowClipboardFallback
        )
    }

    /// Runs an ad-hoc workflow definition (e.g. a built-in recipe or `FlowPresetRunner` compatibility call)
    /// without mutating the user's saved workflow list.
    @discardableResult
    public func runAdHocWorkflow(
        _ workflow: SerialWorkflowDefinition,
        explicitAssetIDs: [UUID]? = nil,
        explicitScope: RetentionScope? = nil,
        fileURLs: [URL] = [],
        inlineText: String? = nil,
        customTaskKind: String? = nil
    ) async -> [WeaveAsset] {
        let requested = explicitAssetIDs.map(Set.init)
        let scopes: [UUID: RetentionScope] = if let explicitAssetIDs, let explicitScope {
            Dictionary(uniqueKeysWithValues: explicitAssetIDs.map { ($0, explicitScope) })
        } else {
            [:]
        }
        let result = await executeResolvedWorkflow(
            workflow,
            requested: requested,
            scopes: scopes,
            fileURLs: fileURLs,
            inlineText: inlineText,
            allowClipboardFallback: false,
            customTaskKind: customTaskKind
        )
        return result.committedAssets
    }

    private func runWorkflowInternal(
        id: UUID,
        requested: Set<UUID>?,
        scopes: [UUID: RetentionScope],
        fileURLs: [URL],
        inlineText: String?,
        allowClipboardFallback: Bool
    ) async -> WorkflowRunRequestResult {
        guard let workflow = workflows.first(where: { $0.id == id }) else {
            return WorkflowRunRequestResult(status: .workflowUnavailable)
        }
        return await executeResolvedWorkflow(
            workflow,
            requested: requested,
            scopes: scopes,
            fileURLs: fileURLs,
            inlineText: inlineText,
            allowClipboardFallback: allowClipboardFallback,
            customTaskKind: nil
        )
    }

    private func executeResolvedWorkflow(
        _ workflow: SerialWorkflowDefinition,
        requested: Set<UUID>?,
        scopes: [UUID: RetentionScope],
        fileURLs: [URL],
        inlineText: String?,
        allowClipboardFallback: Bool,
        customTaskKind: String?
    ) async -> WorkflowRunRequestResult {
        guard !isExecutingRun else {
            return WorkflowRunRequestResult(status: .alreadyRunning)
        }
        let issues = WorkflowValidator.validate(workflow, pluginSteps: availablePluginSteps)
        if workflow.id == selectedWorkflow?.id {
            validationIssues = issues
        }
        guard issues.isEmpty else {
            return WorkflowRunRequestResult(status: .workflowUnavailable)
        }

        isExecutingRun = true
        cancelRequestedDuringLoad = false
        lastRunNotice = nil
        defer {
            isExecutingRun = false
            cancelRequestedDuringLoad = false
        }

        let enabledSteps = workflow.steps.filter(\.isEnabled)
        let firstAcceptedKinds = workflow.acceptedInputKinds(pluginSteps: availablePluginSteps)
        let singleRequiredKind: AssetKind? = firstAcceptedKinds.count == 1 ? firstAcceptedKinds.first : nil

        let runID = UUID()
        let tempManager = FlowTempArtifactManager(runID: runID)
        let containsZipStep = enabledSteps.contains {
            if case .bundleZip = $0.kind { return true }
            return false
        }

        var loadedItems: [WorkflowPipelineItem] = []
        var inputIDs: [UUID] = []
        var inputScopes: [UUID: RetentionScope] = [:]

        do {
            var zipBudget = containsZipStep ? ZipInputBudget() : nil

            // 1. Direct inline text input
            if let inlineText, !inlineText.isEmpty {
                let textData = Data(inlineText.utf8)
                try zipBudget?.add(UInt64(textData.count))
                loadedItems.append(WorkflowPipelineItem(
                    kind: .text,
                    data: textData,
                    text: inlineText,
                    stem: "input",
                    fileExtension: "txt",
                    metadata: ["source": "inline"]
                ))
            }

            // 2. Direct dropped/picked external files (read-only, non-destructive!)
            for url in fileURLs {
                if cancelRequestedDuringLoad {
                    tempManager.cleanup()
                    return WorkflowRunRequestResult(status: .cancelled)
                }
                guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url) else {
                    continue
                }
                let data: Data
                if let budget = zipBudget {
                    data = try SafeZipArchiveService.readArchiveInput(at: safeURL, budget: budget)
                    try zipBudget?.add(UInt64(data.count))
                } else {
                    data = try Data(contentsOf: safeURL)
                }
                let ut = UTType(filenameExtension: safeURL.pathExtension)
                let kind: AssetKind
                var textVal: String? = nil
                if ut?.conforms(to: .image) == true {
                    kind = .image
                } else if ut?.conforms(to: .text) == true || ut?.conforms(to: .json) == true || ut?.conforms(to: .sourceCode) == true {
                    kind = .text
                    textVal = String(decoding: data, as: UTF8.self)
                } else {
                    kind = .file
                }
                let stem = safeURL.deletingPathExtension().lastPathComponent
                let ext = safeURL.pathExtension.isEmpty ? "dat" : safeURL.pathExtension
                let spilled = tempManager.spillIfLarge(data, fileExtension: ext)
                loadedItems.append(WorkflowPipelineItem(
                    kind: kind,
                    data: spilled.inlineData,
                    text: textVal,
                    stem: stem.isEmpty ? "file" : stem,
                    fileExtension: ext,
                    fileURL: spilled.fileURL,
                    metadata: ["originalName": safeURL.lastPathComponent]
                ))
            }

            // 3. Explicit asset IDs OR configured InputSourceMode (NEVER silent 500-item full Desk sweep!)
            let resolvedInputs: [AssetPayloadReader.Input]
            if let requested {
                resolvedInputs = (try? await AssetPayloadReader.workflowInputs(
                    selection: requested,
                    kind: singleRequiredKind,
                    limit: 500,
                    desk: repository,
                    clipboard: clipboardInputRepository?(),
                    scopes: scopes
                )) ?? []
            } else if loadedItems.isEmpty {
                switch workflow.inputSourceMode {
                case .explicitOrSelected:
                    if allowClipboardFallback, !isMistShieldActive(), let clipRepo = clipboardInputRepository?() {
                        let clips = (try? await clipRepo.query(AssetQuery(scope: .clipboardHistory, kind: singleRequiredKind, limit: 1))) ?? []
                        resolvedInputs = clips.map { AssetPayloadReader.Input(asset: $0, repository: clipRepo, scope: .clipboardHistory) }
                    } else {
                        resolvedInputs = []
                    }
                case .latestClipboard:
                    if !isMistShieldActive(), let clipRepo = clipboardInputRepository?() {
                        let clips = (try? await clipRepo.query(AssetQuery(scope: .clipboardHistory, kind: singleRequiredKind, limit: 1))) ?? []
                        resolvedInputs = clips.map { AssetPayloadReader.Input(asset: $0, repository: clipRepo, scope: .clipboardHistory) }
                    } else {
                        resolvedInputs = []
                    }
                case .recentDesk(let limit):
                    let clamped = max(1, min(100, limit))
                    let deskItems = (try? await repository.query(AssetQuery(scope: .deskResident, kind: singleRequiredKind, limit: clamped))) ?? []
                    resolvedInputs = deskItems.map { AssetPayloadReader.Input(asset: $0, repository: repository, scope: .deskResident) }
                }
            } else {
                resolvedInputs = []
            }

            if resolvedInputs.isEmpty && loadedItems.isEmpty {
                let err: WorkflowExecutionError = (requested == nil && fileURLs.isEmpty && inlineText == nil && workflow.inputSourceMode == .explicitOrSelected)
                    ? .noInputProvided
                    : .noMatchingInputAssets
                tempManager.cleanup()
                let record = recordImmediateFailure(
                    workflow: workflow,
                    inputAssetIDs: requested.map(Array.init) ?? [],
                    inputAssetScopes: scopes,
                    error: err,
                    customTaskKind: customTaskKind
                )
                return WorkflowRunRequestResult(status: .finished, record: record)
            }

            inputIDs = resolvedInputs.map(\.asset.id)
            inputScopes = Dictionary(uniqueKeysWithValues: resolvedInputs.map { ($0.asset.id, $0.scope) })
            try zipBudget?.checkEntryCount(loadedItems.count + resolvedInputs.count)

            for input in resolvedInputs {
                if cancelRequestedDuringLoad {
                    tempManager.cleanup()
                    return WorkflowRunRequestResult(status: .cancelled)
                }
                do {
                    let item = try await loadPipelineItem(
                        from: input.asset,
                        repository: input.repository,
                        zipBudget: zipBudget,
                        tempManager: tempManager
                    )
                    if cancelRequestedDuringLoad {
                        tempManager.cleanup()
                        return WorkflowRunRequestResult(status: .cancelled)
                    }
                    try zipBudget?.add(UInt64(item.byteCount))
                    loadedItems.append(item)
                } catch let error as SafeZipError {
                    throw error
                } catch is CancellationError {
                    tempManager.cleanup()
                    return WorkflowRunRequestResult(status: .cancelled)
                } catch {
                    if requested != nil { break }
                }
            }

            guard !loadedItems.isEmpty, requested == nil || resolvedInputs.count <= loadedItems.count else {
                tempManager.cleanup()
                let record = recordImmediateFailure(
                    workflow: workflow,
                    inputAssetIDs: inputIDs,
                    inputAssetScopes: inputScopes,
                    error: WorkflowExecutionError.noMatchingInputAssets,
                    customTaskKind: customTaskKind
                )
                return WorkflowRunRequestResult(status: .finished, record: record)
            }
        } catch {
            tempManager.cleanup()
            let record = recordImmediateFailure(
                workflow: workflow,
                inputAssetIDs: inputIDs,
                inputAssetScopes: inputScopes,
                error: error,
                customTaskKind: customTaskKind
            )
            return WorkflowRunRequestResult(status: .finished, record: record)
        }

        let initialStepRecords = enabledSteps.enumerated().map { index, step in
            WorkflowStepRunRecord(id: step.id, stepIndex: index, state: .queued)
        }
        return await executePipeline(
            runID: runID,
            tempManager: tempManager,
            workflow: workflow,
            enabledSteps: enabledSteps,
            startIndex: 0,
            initialItems: loadedItems,
            priorStepRecords: initialStepRecords,
            priorCommittedAssets: [],
            inputAssetIDs: inputIDs,
            inputAssetScopes: inputScopes,
            retrySourceRunID: nil,
            customTaskKind: customTaskKind
        )
    }

    /// Retries a failed workflow run (`FLOW-02`).
    /// When an in-memory checkpoint exists for `runID`, execution resumes directly at `failedStepIndex`
    /// without re-running upstream `.succeeded` steps.
    @discardableResult
    public func retryRun(runID: UUID) async -> [WeaveAsset] {
        guard !isExecutingRun else { return [] }
        if let checkpoint = checkpointsByRunID[runID] {
            let enabledSteps = checkpoint.workflowSnapshot.steps.filter(\.isEnabled)
            guard checkpoint.nextStepIndex < enabledSteps.count else { return [] }
            isExecutingRun = true
            defer { isExecutingRun = false }
            let nextRunID = UUID()
            // Isolate retry temp directory from prior checkpoint so subsequent failures or cleanup never alias/delete live artifacts (`P2-17`).
            let isolatedTempManager = FlowTempArtifactManager(runID: nextRunID)
            let clonedItems = await Task.detached(priority: .userInitiated) {
                checkpoint.itemsBeforeFailedStep.map { item -> WorkflowPipelineItem in
                    guard let srcURL = item.fileURL, FileManager.default.fileExists(atPath: srcURL.path),
                          let data = try? Data(contentsOf: srcURL, options: .mappedIfSafe) else {
                        return item
                    }
                    let spilled = isolatedTempManager.spillIfLarge(data, fileExtension: item.fileExtension)
                    return WorkflowPipelineItem(
                        kind: item.kind,
                        data: spilled.inlineData,
                        text: item.text,
                        stem: item.stem,
                        fileExtension: item.fileExtension,
                        fileURL: spilled.fileURL,
                        metadata: item.metadata
                    )
                }
            }.value
            let result = await executePipeline(
                runID: nextRunID,
                tempManager: isolatedTempManager,
                workflow: checkpoint.workflowSnapshot,
                enabledSteps: enabledSteps,
                startIndex: checkpoint.nextStepIndex,
                initialItems: clonedItems,
                priorStepRecords: checkpoint.priorStepRecords,
                priorCommittedAssets: checkpoint.committedAssets,
                inputAssetIDs: checkpoint.inputAssetIDs,
                inputAssetScopes: checkpoint.inputAssetScopes,
                retrySourceRunID: runID,
                customTaskKind: nil
            )
            return result.committedAssets
        }

        guard let priorRecord = runHistory.first(where: { $0.id == runID }) else { return [] }
        let result = await runWorkflowInternal(
            id: priorRecord.workflowID,
            requested: Set(priorRecord.inputAssetIDs),
            scopes: priorRecord.inputAssetScopes ?? [:],
            fileURLs: [],
            inlineText: nil,
            allowClipboardFallback: false
        )
        return result.committedAssets
    }

    // MARK: - Pipeline Execution Engine

    private func executePipeline(
        runID: UUID,
        tempManager: FlowTempArtifactManager,
        workflow: SerialWorkflowDefinition,
        enabledSteps: [WorkflowStep],
        startIndex: Int,
        initialItems: [WorkflowPipelineItem],
        priorStepRecords: [WorkflowStepRunRecord],
        priorCommittedAssets: [WeaveAsset],
        inputAssetIDs: [UUID],
        inputAssetScopes: [UUID: RetentionScope],
        retrySourceRunID: UUID?,
        customTaskKind: String?
    ) async -> WorkflowRunRequestResult {
        let startedAt = Date()
        let runStartUptime = ProcessInfo.processInfo.systemUptime

        var runRecord = WorkflowRunRecord(
            id: runID,
            workflowID: workflow.id,
            workflowName: workflow.name,
            startedAt: startedAt,
            durationSeconds: 0,
            state: .running,
            stepRecords: priorStepRecords,
            inputAssetIDs: inputAssetIDs
        )
        runRecord.inputAssetScopes = inputAssetScopes.isEmpty ? nil : inputAssetScopes
        let accumulator = RunAccumulator(
            record: runRecord,
            currentItems: initialItems,
            committedAssets: priorCommittedAssets
        )
        activeRun = runRecord

        let ocr = ocrService
        let converter = imageConverter
        let zipper = zipService
        let captureOps = captureOperatorProvider
        let pluginExec = pluginStepExecutor
        let pluginStepsSnapshot = availablePluginSteps
        let itemErrorPolicy = workflow.itemErrorPolicy
        let taskSubmission = TaskSubmission(
            kind: customTaskKind ?? "flow.studio.\(workflow.id.uuidString)",
            pluginID: "builtin.flow",
            titleFallback: workflow.name,
            inputAssetIDs: inputAssetIDs,
            isCancellable: true
        )

        let deferDeskDelivery = workflow.failurePolicy == .abortAndDiscardIntermediate
        let engineRunID = await taskEngine.run(taskSubmission) { _, reportProgress in
            for idx in startIndex..<enabledSteps.count {
                try Task.checkCancellation()
                let step = enabledSteps[idx]
                let stepStart = ProcessInfo.processInfo.systemUptime
                let inputItems = await MainActor.run { () -> [WorkflowPipelineItem] in
                    accumulator.markStepRunning(at: idx)
                    self.activeRun = accumulator.record
                    return accumulator.currentItems
                }
                let inCount = inputItems.count
                let inBytes = inputItems.reduce(Int64(0)) { $0 + Int64($1.byteCount) }

                do {
                    let currentRepo = await MainActor.run { self.repository }
                    let result = try await Self.executeStepWithTimeout(
                        step: step,
                        items: inputItems,
                        deferDeskDelivery: deferDeskDelivery,
                        itemErrorPolicy: itemErrorPolicy,
                        pluginStepsSnapshot: pluginStepsSnapshot,
                        tempManager: tempManager,
                        repository: currentRepo,
                        ocrService: ocr,
                        imageConverter: converter,
                        zipService: zipper,
                        captureOperatorProvider: captureOps,
                        pluginStepExecutor: pluginExec
                    )
                    let elapsed = max(0.001, ProcessInfo.processInfo.systemUptime - stepStart)
                    let outCount = result.items.count
                    let outBytes = result.items.reduce(Int64(0)) { $0 + Int64($1.byteCount) }
                    await MainActor.run {
                        accumulator.markStepSucceeded(
                            at: idx,
                            duration: elapsed,
                            inputCount: inCount,
                            outputCount: outCount,
                            inputBytes: inBytes,
                            outputBytes: outBytes,
                            result: result
                        )
                        self.activeRun = accumulator.record
                    }
                    await reportProgress(Double(idx + 1) / Double(enabledSteps.count))
                } catch is CancellationError {
                    let elapsed = max(0.001, ProcessInfo.processInfo.systemUptime - stepStart)
                    await MainActor.run {
                        accumulator.markStepCancelled(at: idx, duration: elapsed)
                        self.activeRun = accumulator.record
                    }
                    throw CancellationError()
                } catch {
                    let elapsed = max(0.001, ProcessInfo.processInfo.systemUptime - stepStart)
                    let redacted = LogRedactor.redact(error.localizedDescription)
                    await MainActor.run {
                        accumulator.markStepFailed(
                            at: idx,
                            duration: elapsed,
                            inputCount: inCount,
                            inputBytes: inBytes,
                            errorSummary: redacted
                        )
                        self.activeRun = accumulator.record
                    }
                    throw error
                }
            }

            let hasAnyDeliverStep = enabledSteps.contains { $0.kind.isDeliveryStep }
            let (finalItems, pendingExports) = await MainActor.run {
                (
                    hasAnyDeliverStep ? accumulator.pendingDeskItems : accumulator.currentItems,
                    accumulator.pendingExports
                )
            }
            var publishedExportURLs: [URL] = []
            do {
                for delivery in pendingExports {
                    let urls = try Self.publishExportItems(delivery.items, to: delivery.directory)
                    publishedExportURLs.append(contentsOf: urls)
                }
                if !finalItems.isEmpty {
                    let currentRepo = await MainActor.run { self.repository }
                    let finalAssets = try await Self.commitItemsToDesk(finalItems, repository: currentRepo)
                    await MainActor.run {
                        accumulator.committedAssets.append(contentsOf: finalAssets)
                    }
                }
            } catch {
                if workflow.failurePolicy == .abortAndDiscardIntermediate {
                    for url in publishedExportURLs {
                        try? FileManager.default.removeItem(at: url)
                    }
                }
                throw error
            }
            return await MainActor.run {
                accumulator.terminalState = .succeeded
                return accumulator.committedAssets.map(\.id)
            }
        }
        activeEngineTaskID = engineRunID
        await taskEngine.awaitCompletion(id: engineRunID)
        activeEngineTaskID = nil

        if let record = await taskEngine.record(id: engineRunID) {
            if record.state == .cancelled {
                accumulator.terminalState = .cancelled
            } else if record.state == .failed && accumulator.terminalState != .failed {
                accumulator.terminalState = .failed
                accumulator.failureSummary = LogRedactor.redact(record.errorSummary ?? "Workflow failed")
            }
        }

        var retainedTempInCheckpoint = false
        if accumulator.terminalState == .failed {
            if workflow.failurePolicy == .stopAndKeepCompleted, let failureIndex = accumulator.failureIndex {
                retainedTempInCheckpoint = true
                storeCheckpoint(
                    runID: runID,
                    checkpoint: WorkflowCheckpoint(
                        workflowSnapshot: workflow,
                        nextStepIndex: failureIndex,
                        itemsBeforeFailedStep: accumulator.currentItems,
                        priorStepRecords: accumulator.record.stepRecords,
                        committedAssets: accumulator.committedAssets,
                        inputAssetIDs: inputAssetIDs,
                        inputAssetScopes: inputAssetScopes,
                        tempManager: tempManager
                    )
                )
            }
        } else if accumulator.terminalState == .succeeded, let retrySourceRunID {
            if let priorCheckpoint = checkpointsByRunID.removeValue(forKey: retrySourceRunID) {
                if priorCheckpoint.tempManager?.runDirectory != tempManager.runDirectory {
                    priorCheckpoint.tempManager?.cleanup()
                }
            }
        }

        // Build live session output preview cards before cleaning up temp run directory (`FLOW-P1-06`).
        let mist = isMistShieldActive()
        let outputPreviews: [WorkflowOutputPreviewItem]
        if accumulator.terminalState == .succeeded, !mist {
            outputPreviews = Self.buildOutputPreviews(
                items: accumulator.currentItems,
                committedAssets: accumulator.committedAssets
            )
            lastRunOutputs = outputPreviews
            lastRunCompletionCounter &+= 1
        } else {
            outputPreviews = []
            if accumulator.terminalState == .failed {
                lastRunNotice = accumulator.failureSummary
            }
        }

        if !retainedTempInCheckpoint {
            tempManager.cleanup()
        }

        var finalized = accumulator.record
        finalized.state = accumulator.terminalState
        finalized.finishedAt = Date()
        finalized.durationSeconds = max(0.001, ProcessInfo.processInfo.systemUptime - runStartUptime)
        finalized.outputAssetIDs = accumulator.committedAssets.map(\.id)
        finalized.failedStepIndex = accumulator.failureIndex
        finalized.errorSummary = accumulator.failureSummary

        activeRun = nil
        runHistory.insert(finalized, at: 0)
        if runHistory.count > WorkflowPersistenceStore.maxHistoryCount {
            runHistory = Array(runHistory.prefix(WorkflowPersistenceStore.maxHistoryCount))
        }
        persistState()

        if !deferDeskDelivery || accumulator.terminalState == .succeeded {
            for text in accumulator.copiedTexts where !text.isEmpty {
                onWritePasteboardText(text)
            }
        }
        if !accumulator.committedAssets.isEmpty {
            onAssetsProduced(accumulator.committedAssets)
        }
        return WorkflowRunRequestResult(
            status: .finished,
            record: finalized,
            outputs: outputPreviews,
            committedAssets: accumulator.committedAssets
        )
    }

    @MainActor
    private final class RunAccumulator {
        var record: WorkflowRunRecord
        var currentItems: [WorkflowPipelineItem]
        var committedAssets: [WeaveAsset]
        var pendingDeskItems: [WorkflowPipelineItem] = []
        var pendingExports: [PendingExportDelivery] = []
        var copiedTexts: [String] = []
        var failureIndex: Int?
        var failureSummary: String?
        var terminalState: TaskState = .running

        init(record: WorkflowRunRecord, currentItems: [WorkflowPipelineItem], committedAssets: [WeaveAsset]) {
            self.record = record
            self.currentItems = currentItems
            self.committedAssets = committedAssets
        }

        func markStepRunning(at idx: Int) {
            if idx < record.stepRecords.count {
                record.stepRecords[idx].state = .running
                record.stepRecords[idx].errorSummary = nil
            }
        }

        func markStepSucceeded(
            at idx: Int,
            duration: Double,
            inputCount: Int,
            outputCount: Int,
            inputBytes: Int64,
            outputBytes: Int64,
            result: WorkflowStepExecutionResult
        ) {
            currentItems = result.items
            pendingDeskItems.append(contentsOf: result.pendingDeskItems)
            pendingExports.append(contentsOf: result.pendingExports)
            if !result.committedAssets.isEmpty {
                committedAssets.append(contentsOf: result.committedAssets)
            }
            if let copied = result.copiedText, !copied.isEmpty {
                copiedTexts.append(copied)
            }
            if idx < record.stepRecords.count {
                record.stepRecords[idx].state = .succeeded
                record.stepRecords[idx].durationSeconds = duration
                record.stepRecords[idx].inputCount = inputCount
                record.stepRecords[idx].outputCount = outputCount
                record.stepRecords[idx].inputBytes = inputBytes
                record.stepRecords[idx].outputBytes = outputBytes
                record.stepRecords[idx].skippedItemCount = result.skippedItemCount
                record.stepRecords[idx].errorSummary = nil
            }
        }

        func markStepCancelled(at idx: Int, duration: Double) {
            terminalState = .cancelled
            failureIndex = idx
            if idx < record.stepRecords.count {
                record.stepRecords[idx].state = .cancelled
                record.stepRecords[idx].durationSeconds = duration
            }
        }

        func markStepFailed(
            at idx: Int,
            duration: Double,
            inputCount: Int,
            inputBytes: Int64,
            errorSummary: String
        ) {
            terminalState = .failed
            failureIndex = idx
            failureSummary = errorSummary
            if idx < record.stepRecords.count {
                record.stepRecords[idx].state = .failed
                record.stepRecords[idx].durationSeconds = duration
                record.stepRecords[idx].inputCount = inputCount
                record.stepRecords[idx].inputBytes = inputBytes
                record.stepRecords[idx].errorSummary = errorSummary
            }
        }
    }

    private func recordImmediateFailure(
        workflow: SerialWorkflowDefinition,
        inputAssetIDs: [UUID],
        inputAssetScopes: [UUID: RetentionScope],
        error: any Error,
        customTaskKind: String? = nil
    ) -> WorkflowRunRecord {
        let summary = LogRedactor.redact(error.localizedDescription)
        lastRunNotice = summary
        if let customTaskKind {
            let engine = taskEngine
            Task {
                let id = await engine.run(TaskSubmission(kind: customTaskKind, inputAssetIDs: inputAssetIDs, isCancellable: false)) { _, _ in
                    throw error
                }
                await engine.awaitCompletion(id: id)
            }
        }
        var record = WorkflowRunRecord(
            workflowID: workflow.id,
            workflowName: workflow.name,
            startedAt: Date(),
            finishedAt: Date(),
            durationSeconds: 0.001,
            state: .failed,
            stepRecords: [],
            inputAssetIDs: inputAssetIDs,
            outputAssetIDs: [],
            failedStepIndex: nil,
            errorSummary: summary
        )
        record.inputAssetScopes = inputAssetScopes.isEmpty ? nil : inputAssetScopes
        runHistory.insert(record, at: 0)
        if runHistory.count > WorkflowPersistenceStore.maxHistoryCount {
            runHistory = Array(runHistory.prefix(WorkflowPersistenceStore.maxHistoryCount))
        }
        persistState()
        return record
    }

    private func storeCheckpoint(runID: UUID, checkpoint: WorkflowCheckpoint) {
        checkpointsByRunID[runID] = checkpoint
        checkpointOrder.removeAll { $0 == runID }
        checkpointOrder.append(runID)
        while checkpointOrder.count > 10 {
            let evicted = checkpointOrder.removeFirst()
            if let removed = checkpointsByRunID.removeValue(forKey: evicted) {
                removed.tempManager?.cleanup()
            }
        }
    }

    // MARK: - Step Runners (Sendable Static Helpers with Bounded Concurrency & Per-Item Error Isolation)

    private static func executeStepWithTimeout(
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
                    return item.text ?? (try? String(decoding: item.readData(), as: UTF8.self))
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
    private nonisolated static func publishExportItems(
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
                try? FileManager.default.removeItem(at: url)
            }
            throw error
        }
    }

    private static func commitItemsToDesk(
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

    private func loadPipelineItem(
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

    /// Maximum per-item and total inline raw bytes retained in `lastRunOutputs` (`P1-15`).
    public static let maxOutputPreviewItemRawBytes = 2 * 1024 * 1024
    public static let maxOutputPreviewTotalRawBytes = 12 * 1024 * 1024

    private static func buildOutputPreviews(
        items: [WorkflowPipelineItem],
        committedAssets: [WeaveAsset]
    ) -> [WorkflowOutputPreviewItem] {
        var remainingRawBudget = maxOutputPreviewTotalRawBytes
        return Array(items.prefix(12)).enumerated().map { idx, item in
            let assetID = idx < committedAssets.count ? committedAssets[idx].id : nil
            let bytes = item.byteCount
            let inlineRawData: Data?
            if bytes <= maxOutputPreviewItemRawBytes && bytes <= remainingRawBudget,
               let loaded = try? item.readData() {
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
                } else if bytes <= 32 * 1024 * 1024, let transient = try? item.readData() {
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

    nonisolated private static func makeCompactThumbnailPNG(from data: Data, maxEdge: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else { return nil }
        return ThumbnailService.encodePNG(from: cg)
    }

    private func syncSelectedStepAndValidation() {
        guard let wf = selectedWorkflow else {
            validationIssues = []
            selectedStepID = nil
            return
        }
        if let stepID = selectedStepID, wf.steps.contains(where: { $0.id == stepID }) {
            // keep current selection
        } else {
            selectedStepID = wf.steps.first?.id
        }
        validationIssues = WorkflowValidator.validate(wf, pluginSteps: availablePluginSteps)
    }

    private func persistState() {
        try? store.save(PersistedWorkflowState(workflows: workflows, runHistory: runHistory))
    }
}
