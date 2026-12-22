import Foundation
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
    public var branchSummary: String?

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
        skippedItemCount: Int = 0,
        branchSummary: String? = nil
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
        self.branchSummary = branchSummary
    }

    enum CodingKeys: String, CodingKey {
        case id, stepIndex, state, durationSeconds, errorSummary
        case inputCount, outputCount, inputBytes, outputBytes, skippedItemCount
        case branchSummary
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
        self.branchSummary = try c.decodeIfPresent(String.self, forKey: .branchSummary)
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
    public internal(set) var inputAssetScopes: [UUID: RetentionScope]?
    /// Explicit originals that did not match the workflow's input type. Older histories omit this field.
    public internal(set) var skippedInputCount: Int?
    public var outputAssetIDs: [UUID]
    public var failedStepIndex: Int?
    public var errorSummary: String?

    public var skippedItemCount: Int {
        stepRecords.reduce(skippedInputCount ?? 0) { $0 + $1.skippedItemCount }
    }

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

/// Trigger action when a watched folder receives matching new files (`FLOW-P2-04`).
public enum FlowFolderWatchTriggerMode: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Default safe behavior: show a non-focus-stealing confirmation toast with 1-click Run.
    case confirmToast
    /// Opt-in hands-free execution directly on newly arrived matching files (read-only on originals).
    case autoRun

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .confirmToast: "flow.watch.mode.confirm"
        case .autoRun: "flow.watch.mode.auto"
        }
    }
}

/// User-authorized zero-polling FSEvents folder watch rule (`FLOW-P2-04`).
/// Stored locally only; NEVER included in `.weaveflow` exports (`ADR-005`).
public struct FlowFolderWatchRule: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var isEnabled: Bool
    public var directoryPath: String
    public var bookmarkData: Data?
    public var workflowID: UUID
    public var allowedExtensions: [String]
    public var filenameContains: String
    public var triggerMode: FlowFolderWatchTriggerMode

    public init(
        id: UUID = UUID(),
        isEnabled: Bool = true,
        directoryPath: String,
        bookmarkData: Data? = nil,
        workflowID: UUID,
        allowedExtensions: [String] = [],
        filenameContains: String = "",
        triggerMode: FlowFolderWatchTriggerMode = .confirmToast
    ) {
        self.id = id
        self.isEnabled = isEnabled
        self.directoryPath = directoryPath
        self.bookmarkData = bookmarkData
        self.workflowID = workflowID
        self.allowedExtensions = allowedExtensions
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ". \t\n\r")).lowercased() }
            .filter { !$0.isEmpty }
        self.filenameContains = filenameContains
        self.triggerMode = triggerMode
    }

    public var displayFolderName: String {
        let name = URL(fileURLWithPath: directoryPath).lastPathComponent
        return name.isEmpty ? directoryPath : name
    }

    public func matches(fileURL: URL) -> Bool {
        let name = fileURL.lastPathComponent
        if name.isEmpty || name.hasPrefix(".") { return false }
        let ext = fileURL.pathExtension.lowercased()
        let transientExts: Set<String> = ["download", "crdownload", "part", "tmp", "partial", "swp"]
        if transientExts.contains(ext) { return false }
        if !allowedExtensions.isEmpty && !allowedExtensions.contains(ext) {
            return false
        }
        let needle = filenameContains.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !needle.isEmpty && !name.lowercased().contains(needle) {
            return false
        }
        return true
    }
}

/// User-defined Desk auto-rule suggestion binding (`FLOW-P2-04`, `AUTO-01`).
public struct CustomFlowRule: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var isEnabled: Bool
    public var assetKind: AssetKind?
    public var minItemCount: Int
    public var titleContains: String
    public var targetWorkflowID: UUID

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        assetKind: AssetKind? = nil,
        minItemCount: Int = 1,
        titleContains: String = "",
        targetWorkflowID: UUID
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.assetKind = assetKind
        self.minItemCount = max(1, minItemCount)
        self.titleContains = titleContains
        self.targetWorkflowID = targetWorkflowID
    }
}

/// Explicit per-Workspace-Profile Island Drop-to-Flow and Menu Bar workflow binding (`FLOW-P2-05`).
public struct WorkspaceProfileFlowBinding: Codable, Sendable, Equatable {
    public var islandDropWorkflowIDs: [UUID]
    public var menuBarWorkflowIDs: [UUID]

    public init(
        islandDropWorkflowIDs: [UUID] = [],
        menuBarWorkflowIDs: [UUID] = []
    ) {
        self.islandDropWorkflowIDs = Array(islandDropWorkflowIDs.prefix(3))
        self.menuBarWorkflowIDs = Array(menuBarWorkflowIDs.prefix(4))
    }
}

public struct PersistedWorkflowState: Codable, Sendable, Equatable {
    public var workflows: [SerialWorkflowDefinition]
    public var runHistory: [WorkflowRunRecord]
    public var folderWatchRules: [FlowFolderWatchRule]
    public var customAutoRules: [CustomFlowRule]
    public var workspaceProfileBindings: [String: WorkspaceProfileFlowBinding]
    public var externalExtensionPolicy: FlowExternalExtensionPolicy

    public init(
        workflows: [SerialWorkflowDefinition] = SerialWorkflowDefinition.defaultStarterWorkflows(),
        runHistory: [WorkflowRunRecord] = [],
        folderWatchRules: [FlowFolderWatchRule] = [],
        customAutoRules: [CustomFlowRule] = [],
        workspaceProfileBindings: [String: WorkspaceProfileFlowBinding] = [:],
        externalExtensionPolicy: FlowExternalExtensionPolicy = .disabledDefault
    ) {
        self.workflows = workflows.isEmpty ? SerialWorkflowDefinition.defaultStarterWorkflows() : workflows
        self.runHistory = Array(runHistory.prefix(50))
        self.folderWatchRules = folderWatchRules
        self.customAutoRules = customAutoRules
        self.workspaceProfileBindings = workspaceProfileBindings
        self.externalExtensionPolicy = externalExtensionPolicy
    }

    enum CodingKeys: String, CodingKey {
        case workflows, runHistory, folderWatchRules, customAutoRules, workspaceProfileBindings, externalExtensionPolicy
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedWorkflows = try c.decodeIfPresent([SerialWorkflowDefinition].self, forKey: .workflows) ?? []
        self.workflows = decodedWorkflows.isEmpty ? SerialWorkflowDefinition.defaultStarterWorkflows() : decodedWorkflows
        let decodedHistory = try c.decodeIfPresent([WorkflowRunRecord].self, forKey: .runHistory) ?? []
        self.runHistory = Array(decodedHistory.prefix(50))
        self.folderWatchRules = try c.decodeIfPresent([FlowFolderWatchRule].self, forKey: .folderWatchRules) ?? []
        self.customAutoRules = try c.decodeIfPresent([CustomFlowRule].self, forKey: .customAutoRules) ?? []
        self.workspaceProfileBindings = try c.decodeIfPresent([String: WorkspaceProfileFlowBinding].self, forKey: .workspaceProfileBindings) ?? [:]
        self.externalExtensionPolicy = try c.decodeIfPresent(FlowExternalExtensionPolicy.self, forKey: .externalExtensionPolicy) ?? .disabledDefault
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
    case mistShieldBlocked(WorkflowStepTemplate)
    case externalExtensionBlocked(String)
    case translationLanguagePackMissing(sourceCode: String, targetCode: String)
    case translationFailed(String)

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
        case .mistShieldBlocked(let template): "Step \(template.rawValue) blocked while Mist Shield is active."
        case .externalExtensionBlocked(let reason): "External extension blocked: \(reason)."
        case .translationLanguagePackMissing(let src, let dst): "Offline translation language pack not installed (\(src) -> \(dst))."
        case .translationFailed(let reason): "Offline translation failed: \(reason)."
        }
    }
}

/// Snapshot of runtime Phase 3 toggles & providers captured at step start (`FLOW-P3-01`, `FLOW-P3-04`).
struct WorkflowStepRuntimeContext: Sendable {
    var mistShieldActive: Bool
    var safeModeActive: Bool
    var onDeviceAIEnabled: Bool
    var onDeviceAIService: any FlowOnDeviceAIProviding
    var translationService: any OfflineTranslationProviding
    var externalExtensionPolicy: FlowExternalExtensionPolicy
}

/// Manages per-run temporary spill files for large payloads (> 4 MB) so batch flows stay memory-safe (`FLOW-P1-03`).
/// Uses `0o700` / `0o600` private permissions and cleans up every run directory deterministically.
final class FlowTempArtifactManager: Sendable {
    static let inlineMemoryThresholdBytes = 4 * 1024 * 1024
    let runDirectory: URL

    init(runID: UUID) {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent(WeaveRuntimeEnvironment.temporarySubdirectoryName("FlowRuns"), isDirectory: true)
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
            WeaveBoundaryDiagnostics.record(error, domain: .workflow, operation: "tempArtifacts.spillLargePayload")
            return (data, nil)
        }
    }

    func containsTrustedSpillFile(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        if WeaveBoundaryDiagnostics.runOptional(
            domain: .workflow,
            operation: "tempArtifacts.checkSymlink",
            suppressNotFound: true,
            { try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink }
        ) == true {
            return false
        }
        let canonicalRoot = runDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        let canonicalFile = url.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"
        return canonicalFile.hasPrefix(prefix) && FileManager.default.fileExists(atPath: canonicalFile)
    }

    func cleanup() {
        WeaveBoundaryDiagnostics.run(domain: .workflow, operation: "tempArtifacts.cleanupRunDirectory", suppressNotFound: true) {
            try FileManager.default.removeItem(at: runDirectory)
        }
    }
}

struct WorkflowPipelineItem: Sendable {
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
           let size = WeaveBoundaryDiagnostics.runOptional(
            domain: .workflow,
            operation: "pipelineItem.statFileSize",
            suppressNotFound: true,
            { try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize }
           ) {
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

struct WorkflowCheckpoint: Sendable {
    let workflowSnapshot: SerialWorkflowDefinition
    let nextStepIndex: Int
    let itemsBeforeFailedStep: [WorkflowPipelineItem]
    let priorStepRecords: [WorkflowStepRunRecord]
    let committedAssets: [WeaveAsset]
    let inputAssetIDs: [UUID]
    let inputAssetScopes: [UUID: RetentionScope]
    let skippedInputCount: Int
    let stepOutputs: [Int: WorkflowStepOutputSnapshot]
    let clipboardTextSnapshot: String?
    let tempManager: FlowTempArtifactManager?
}

struct PendingExportDelivery: Sendable {
    var directory: URL
    var items: [WorkflowPipelineItem]
}

struct WorkflowStepExecutionResult: Sendable {
    var items: [WorkflowPipelineItem]
    var committedAssets: [WeaveAsset] = []
    var pendingDeskItems: [WorkflowPipelineItem] = []
    var pendingExports: [PendingExportDelivery] = []
    var publishedExportURLs: [URL] = []
    var copiedText: String?
    var skippedItemCount: Int = 0
    var branchSummary: String? = nil
}
