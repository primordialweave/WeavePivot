import CoreGraphics
import Foundation
import ImageIO
import Observation

public struct WorkflowStepRunRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let stepIndex: Int
    public var state: TaskState
    public var durationSeconds: Double?
    public var errorSummary: String?

    public init(
        id: UUID,
        stepIndex: Int,
        state: TaskState,
        durationSeconds: Double? = nil,
        errorSummary: String? = nil
    ) {
        self.id = id
        self.stepIndex = stepIndex
        self.state = state
        self.durationSeconds = durationSeconds
        self.errorSummary = errorSummary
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
public final class WorkflowPersistenceStore {
    public enum Mode: Sendable, Equatable {
        case persistent(fileURL: URL)
        case ephemeral
    }

    public static let maxHistoryCount = 50
    public let mode: Mode
    public private(set) var current: PersistedWorkflowState

    public init(mode: Mode) {
        self.mode = mode
        self.current = Self.load(mode: mode)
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
        current = sanitized

        guard case .persistent(let fileURL) = mode else { return }
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(sanitized)
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    private static func load(mode: Mode) -> PersistedWorkflowState {
        guard case .persistent(let fileURL) = mode,
              let data = try? Data(contentsOf: fileURL) else {
            return PersistedWorkflowState()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(PersistedWorkflowState.self, from: data)) ?? PersistedWorkflowState()
    }
}

public enum WorkflowExecutionError: Error, LocalizedError, Equatable, Sendable {
    case workflowInvalid
    case noMatchingInputAssets
    case emptyStepInputs(WorkflowStepTemplate)
    case emptyTextOutput
    case unreadableImageAsset
    case stepTimedOut(seconds: Double)
    case unsafeExportDirectory
    case exportDirectoryMissing

    public var errorDescription: String? {
        switch self {
        case .workflowInvalid: "Workflow configuration contains validation errors."
        case .noMatchingInputAssets: "No matching Desk assets available for workflow input."
        case .emptyStepInputs(let template): "No valid inputs for step \(template.rawValue)."
        case .emptyTextOutput: "OCR produced empty text."
        case .unreadableImageAsset: "Unable to decode input image."
        case .stepTimedOut(let seconds): "Step timed out after \(Int(seconds))s."
        case .unsafeExportDirectory: "Export directory failed symlink or path safety validation."
        case .exportDirectoryMissing: "Export directory does not exist."
        }
    }
}

private struct WorkflowPipelineItem: Sendable {
    var kind: AssetKind
    var data: Data
    var text: String?
    var stem: String
    var fileExtension: String
}

private struct WorkflowCheckpoint: Sendable {
    let workflowSnapshot: SerialWorkflowDefinition
    let nextStepIndex: Int
    let itemsBeforeFailedStep: [WorkflowPipelineItem]
    let priorStepRecords: [WorkflowStepRunRecord]
    let committedAssets: [WeaveAsset]
    let inputAssetIDs: [UUID]
    let inputAssetScopes: [UUID: RetentionScope]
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
}

/// Configurable serial workflow orchestrator (`FLOW-02`, V0.3 Must).
/// Supports step graph validation, per-step timeouts, cooperative cancellation, failure policies,
/// checkpointed single-step retry, and persistent redacted execution history.
@MainActor
@Observable
public final class WorkflowOrchestrator {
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
    public var stagedAssetIDs: Set<UUID> = [] {
        didSet { stagedScope = nil }
    }
    @ObservationIgnored private var stagedScope: RetentionScope?

    @ObservationIgnored var clipboardInputRepository: (@MainActor () -> SQLiteAssetRepository?)?
    @ObservationIgnored public private(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let store: WorkflowPersistenceStore
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let ocrService: any TextRecognizing
    @ObservationIgnored public let imageConverter: ImageConversionService
    @ObservationIgnored public let zipService: SafeZipArchiveService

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

    public func replaceRepository(_ repository: SQLiteAssetRepository) {
        self.repository = repository
    }

    public func stageAssets(_ ids: Set<UUID>) {
        stageAssets(ids, from: nil)
    }

    func stageAssets(_ ids: Set<UUID>, from scope: RetentionScope?) {
        stagedAssetIDs = ids
        stagedScope = scope
    }

    public func clearStagedAssets() {
        stageAssets([])
    }

    @discardableResult
    public func createNewWorkflow(name: String = "Custom Flow") -> SerialWorkflowDefinition {
        let initialStep = WorkflowStepTemplate.cleanText.makeDefaultStep()
        let deliverStep = WorkflowStepTemplate.deliverOutput.makeDefaultStep()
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

    public func deleteWorkflow(id: UUID) {
        guard workflows.count > 1 else { return }
        workflows.removeAll { $0.id == id }
        if selectedWorkflowID == id {
            selectedWorkflowID = workflows.first?.id
            selectedStepID = selectedWorkflow?.steps.first?.id
        }
        syncSelectedStepAndValidation()
        persistState()
        onWorkflowsChanged(workflows)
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
        mutate(&wf)
        wf.updatedAt = Date()
        saveWorkflow(wf)
    }

    public func appendStep(template: WorkflowStepTemplate) {
        let newStep = template.makeDefaultStep()
        mutateSelectedWorkflow { wf in
            wf.appendStep(newStep)
        }
        selectedStepID = newStep.id
    }

    public func cancelActiveRun() async {
        cancelRequestedDuringLoad = true
        guard let activeEngineTaskID else { return }
        await taskEngine.cancel(id: activeEngineTaskID)
    }

    @discardableResult
    public func runSelectedWorkflow(explicitAssetIDs: [UUID]? = nil) async -> [WeaveAsset] {
        guard let selectedWorkflow else { return [] }
        return await runWorkflow(id: selectedWorkflow.id, explicitAssetIDs: explicitAssetIDs)
    }

    @discardableResult
    public func runWorkflow(id: UUID, explicitAssetIDs: [UUID]? = nil) async -> [WeaveAsset] {
        let requested = explicitAssetIDs.map(Set.init) ?? (stagedAssetIDs.isEmpty ? nil : stagedAssetIDs)
        let scopes = explicitAssetIDs == nil ? FlowPresetRunner.scopes(for: stagedAssetIDs, from: stagedScope) : [:]
        return await runWorkflow(id: id, requested: requested, scopes: scopes)
    }

    private func runWorkflow(id: UUID, requested: Set<UUID>?, scopes: [UUID: RetentionScope]) async -> [WeaveAsset] {
        guard !isExecutingRun else { return [] }
        guard let workflow = workflows.first(where: { $0.id == id }) else { return [] }
        let issues = WorkflowValidator.validate(workflow)
        validationIssues = issues
        guard issues.isEmpty else { return [] }
        isExecutingRun = true
        cancelRequestedDuringLoad = false
        defer {
            isExecutingRun = false
            cancelRequestedDuringLoad = false
        }

        let enabledSteps = workflow.steps.filter(\.isEnabled)
        let firstKind = enabledSteps.first?.kind.requiredInputKind
        let inputs = (try? await AssetPayloadReader.workflowInputs(
            selection: requested,
            kind: firstKind,
            limit: 500,
            desk: repository,
            clipboard: clipboardInputRepository?(),
            scopes: scopes
        )) ?? []
        guard !inputs.isEmpty else {
            recordImmediateFailure(
                workflow: workflow,
                inputAssetIDs: requested.map(Array.init) ?? [],
                inputAssetScopes: scopes,
                error: WorkflowExecutionError.noMatchingInputAssets
            )
            return []
        }

        var loadedItems: [WorkflowPipelineItem] = []
        let inputIDs = inputs.map(\.asset.id)
        let inputScopes = Dictionary(uniqueKeysWithValues: inputs.map { ($0.asset.id, $0.scope) })
        loadedItems.reserveCapacity(inputs.count)
        let containsZipStep = enabledSteps.contains {
            if case .bundleZip = $0.kind { return true }
            return false
        }
        var zipBudget = containsZipStep ? ZipInputBudget() : nil
        do {
            try zipBudget?.checkEntryCount(inputs.count)
            for input in inputs {
                if cancelRequestedDuringLoad {
                    return []
                }
                do {
                    let item = try await loadPipelineItem(from: input.asset, repository: input.repository, zipBudget: zipBudget)
                    if cancelRequestedDuringLoad {
                        return []
                    }
                    try zipBudget?.add(UInt64(item.data.count))
                    loadedItems.append(item)
                } catch let error as SafeZipError {
                    throw error
                } catch is CancellationError {
                    return []
                } catch {
                    if requested != nil { break }
                }
            }
        } catch {
            recordImmediateFailure(
                workflow: workflow, inputAssetIDs: inputIDs, inputAssetScopes: inputScopes, error: error
            )
            return []
        }
        guard !loadedItems.isEmpty, requested == nil || loadedItems.count == inputs.count else {
            recordImmediateFailure(
                workflow: workflow,
                inputAssetIDs: inputIDs,
                inputAssetScopes: inputScopes,
                error: WorkflowExecutionError.noMatchingInputAssets
            )
            return []
        }

        let initialStepRecords = enabledSteps.enumerated().map { index, step in
            WorkflowStepRunRecord(id: step.id, stepIndex: index, state: .queued)
        }
        return await executePipeline(
            workflow: workflow,
            enabledSteps: enabledSteps,
            startIndex: 0,
            initialItems: loadedItems,
            priorStepRecords: initialStepRecords,
            priorCommittedAssets: [],
            inputAssetIDs: inputIDs,
            inputAssetScopes: inputScopes,
            retrySourceRunID: nil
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
            return await executePipeline(
                workflow: checkpoint.workflowSnapshot,
                enabledSteps: enabledSteps,
                startIndex: checkpoint.nextStepIndex,
                initialItems: checkpoint.itemsBeforeFailedStep,
                priorStepRecords: checkpoint.priorStepRecords,
                priorCommittedAssets: checkpoint.committedAssets,
                inputAssetIDs: checkpoint.inputAssetIDs,
                inputAssetScopes: checkpoint.inputAssetScopes,
                retrySourceRunID: runID
            )
        }

        guard let priorRecord = runHistory.first(where: { $0.id == runID }) else { return [] }
        return await runWorkflow(
            id: priorRecord.workflowID,
            requested: Set(priorRecord.inputAssetIDs),
            scopes: priorRecord.inputAssetScopes ?? [:]
        )
    }

    // MARK: - Pipeline Execution Engine

    private func executePipeline(
        workflow: SerialWorkflowDefinition,
        enabledSteps: [WorkflowStep],
        startIndex: Int,
        initialItems: [WorkflowPipelineItem],
        priorStepRecords: [WorkflowStepRunRecord],
        priorCommittedAssets: [WeaveAsset],
        inputAssetIDs: [UUID],
        inputAssetScopes: [UUID: RetentionScope],
        retrySourceRunID: UUID?
    ) async -> [WeaveAsset] {
        let runID = UUID()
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

        let repo = repository
        let ocr = ocrService
        let converter = imageConverter
        let zipper = zipService
        let taskSubmission = TaskSubmission(
            kind: "flow.studio.\(workflow.id.uuidString)",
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

                do {
                    let result = try await Self.executeStepWithTimeout(
                        step: step,
                        items: inputItems,
                        deferDeskDelivery: deferDeskDelivery,
                        repository: repo,
                        ocrService: ocr,
                        imageConverter: converter,
                        zipService: zipper
                    )
                    let elapsed = max(0.001, ProcessInfo.processInfo.systemUptime - stepStart)
                    await MainActor.run {
                        accumulator.markStepSucceeded(at: idx, duration: elapsed, result: result)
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
                        accumulator.markStepFailed(at: idx, duration: elapsed, errorSummary: redacted)
                        self.activeRun = accumulator.record
                    }
                    throw error
                }
            }

            let hasAnyDeliverStep = enabledSteps.contains {
                if case .deliverOutput = $0.kind { return true }
                return false
            }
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
                    let finalAssets = try await Self.commitItemsToDesk(finalItems, repository: repo)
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

        if accumulator.terminalState == .failed {
            if workflow.failurePolicy == .stopAndKeepCompleted, let failureIndex = accumulator.failureIndex {
                storeCheckpoint(
                    runID: runID,
                    checkpoint: WorkflowCheckpoint(
                        workflowSnapshot: workflow,
                        nextStepIndex: failureIndex,
                        itemsBeforeFailedStep: accumulator.currentItems,
                        priorStepRecords: accumulator.record.stepRecords,
                        committedAssets: accumulator.committedAssets,
                        inputAssetIDs: inputAssetIDs,
                        inputAssetScopes: inputAssetScopes
                    )
                )
            }
        } else if accumulator.terminalState == .succeeded, let retrySourceRunID {
            checkpointsByRunID.removeValue(forKey: retrySourceRunID)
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
        return accumulator.committedAssets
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

        func markStepSucceeded(at idx: Int, duration: Double, result: WorkflowStepExecutionResult) {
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

        func markStepFailed(at idx: Int, duration: Double, errorSummary: String) {
            terminalState = .failed
            failureIndex = idx
            failureSummary = errorSummary
            if idx < record.stepRecords.count {
                record.stepRecords[idx].state = .failed
                record.stepRecords[idx].durationSeconds = duration
                record.stepRecords[idx].errorSummary = errorSummary
            }
        }
    }

    private func recordImmediateFailure(
        workflow: SerialWorkflowDefinition,
        inputAssetIDs: [UUID],
        inputAssetScopes: [UUID: RetentionScope],
        error: any Error
    ) {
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
            errorSummary: LogRedactor.redact(error.localizedDescription)
        )
        record.inputAssetScopes = inputAssetScopes.isEmpty ? nil : inputAssetScopes
        runHistory.insert(record, at: 0)
        if runHistory.count > WorkflowPersistenceStore.maxHistoryCount {
            runHistory = Array(runHistory.prefix(WorkflowPersistenceStore.maxHistoryCount))
        }
        persistState()
    }

    private func storeCheckpoint(runID: UUID, checkpoint: WorkflowCheckpoint) {
        checkpointsByRunID[runID] = checkpoint
        checkpointOrder.removeAll { $0 == runID }
        checkpointOrder.append(runID)
        while checkpointOrder.count > 10 {
            let evicted = checkpointOrder.removeFirst()
            checkpointsByRunID.removeValue(forKey: evicted)
        }
    }

    // MARK: - Step Runners (Sendable Static Helpers)

    private static func executeStepWithTimeout(
        step: WorkflowStep,
        items: [WorkflowPipelineItem],
        deferDeskDelivery: Bool,
        repository: SQLiteAssetRepository,
        ocrService: any TextRecognizing,
        imageConverter: ImageConversionService,
        zipService: SafeZipArchiveService
    ) async throws -> WorkflowStepExecutionResult {
        let timeoutNanos = UInt64(max(1.0, min(300.0, step.timeoutSeconds)) * 1_000_000_000)
        return try await withThrowingTaskGroup(of: WorkflowStepExecutionResult.self) { group in
            group.addTask {
                try await runSingleStep(
                    step: step,
                    items: items,
                    deferDeskDelivery: deferDeskDelivery,
                    repository: repository,
                    ocrService: ocrService,
                    imageConverter: imageConverter,
                    zipService: zipService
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

    private static func runSingleStep(
        step: WorkflowStep,
        items: [WorkflowPipelineItem],
        deferDeskDelivery: Bool,
        repository: SQLiteAssetRepository,
        ocrService: any TextRecognizing,
        imageConverter: ImageConversionService,
        zipService: SafeZipArchiveService
    ) async throws -> WorkflowStepExecutionResult {
        try Task.checkCancellation()
        switch step.kind {
        case .ocrExtract(let languages, let cleanLineWraps):
            let imageItems = items.filter { $0.kind == .image }
            guard !imageItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.ocrExtract)
            }
            let langCodes = languages.map(\.rawValue)
            var results: [WorkflowPipelineItem] = []
            for item in imageItems {
                try Task.checkCancellation()
                guard let source = CGImageSourceCreateWithData(item.data as CFData, nil),
                      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    throw WorkflowExecutionError.unreadableImageAsset
                }
                let rawText = try await ocrService.recognizeText(in: cgImage, languages: langCodes)
                let cleaned = cleanLineWraps ? OCRTextCleaner.clean(rawText) : rawText
                guard !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw WorkflowExecutionError.emptyTextOutput
                }
                results.append(
                    WorkflowPipelineItem(
                        kind: .text,
                        data: Data(cleaned.utf8),
                        text: cleaned,
                        stem: "\(item.stem)-ocr",
                        fileExtension: "txt"
                    )
                )
            }
            return WorkflowStepExecutionResult(items: results)

        case .cleanText(let mergeLineWraps, let trimWhitespace, let collapseBlankLines):
            let textItems = items.filter { $0.kind == .text }
            guard !textItems.isEmpty else {
                throw WorkflowExecutionError.emptyStepInputs(.cleanText)
            }
            let cleanedItems = textItems.map { item -> WorkflowPipelineItem in
                let sourceText = item.text ?? String(decoding: item.data, as: UTF8.self)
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
                    fileExtension: "txt"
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
            var out: [WorkflowPipelineItem] = []
            for item in imageItems {
                try Task.checkCancellation()
                let converted = try imageConverter.convert(
                    imageData: item.data,
                    sourceName: "\(item.stem).\(item.fileExtension)",
                    options: options
                )
                out.append(
                    WorkflowPipelineItem(
                        kind: .image,
                        data: converted.data,
                        text: nil,
                        stem: item.stem,
                        fileExtension: converted.format.fileExtension
                    )
                )
            }
            return WorkflowStepExecutionResult(items: out)

        case .renamePattern(let template):
            let now = Date()
            let renamed = items.enumerated().map { index, item in
                var copy = item
                copy.stem = WorkflowFilenameFormatter.format(
                    template: template,
                    originalStem: item.stem,
                    fileExtension: item.fileExtension,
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
            let archiveEntries = items.map { item -> ArchiveInputEntry in
                let cleanExt = ManagedBlobStore.sanitizeExtension(item.fileExtension)
                let name = cleanExt.isEmpty ? item.stem : "\(item.stem).\(cleanExt)"
                return ArchiveInputEntry(relativePath: name, data: item.data)
            }
            let zipData = try zipService.createArchive(entries: archiveEntries)
            let stem = archiveBaseName.trimmingCharacters(in: .whitespacesAndNewlines)
            let outItem = WorkflowPipelineItem(
                kind: .file,
                data: zipData,
                text: nil,
                stem: stem.isEmpty ? "WeavePivot-Workflow" : stem,
                fileExtension: "zip"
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
                    return item.text ?? String(decoding: item.data, as: UTF8.self)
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
                let published = try NonOverwritingExport.publish(
                    in: validatedDir,
                    stem: item.stem.isEmpty ? "weave_output" : item.stem,
                    fileExtension: ManagedBlobStore.sanitizeExtension(item.fileExtension),
                    suffixSeparator: "-"
                ) { stagedURL in
                    try item.data.write(to: stagedURL)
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
                let text = item.text ?? String(decoding: item.data, as: UTF8.self)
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
                let ext = ManagedBlobStore.sanitizeExtension(item.fileExtension)
                let finalExt = ext.isEmpty ? "dat" : ext
                let blobID = UUID()
                let digest = ManagedBlobStore.sha256Hex(of: item.data)
                let asset = WeaveAsset(
                    id: UUID(),
                    kind: item.kind,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: blobID, fileExtension: finalExt),
                    contentFingerprint: "flow-studio-\(item.kind.rawValue):\(finalExt):\(digest)",
                    sourceBundleID: Bundle.main.bundleIdentifier,
                    isPinned: false,
                    sourceAvailability: .available,
                    byteCount: Int64(item.data.count),
                    createdAt: now,
                    updatedAt: now
                )
                let displayTitle = "\(item.stem).\(finalExt)"
                drafts.append(.init(
                    asset: asset,
                    title: displayTitle,
                    searchText: "\(displayTitle) workflow output",
                    blobData: item.data
                ))
            }
        }
        return try await repository.publishManagedAssets(drafts)
    }

    private func loadPipelineItem(
        from asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        zipBudget: ZipInputBudget?
    ) async throws -> WorkflowPipelineItem {
        let (data, filename) = try await AssetPayloadReader.readData(for: asset, repository: repository, zipBudget: zipBudget)
        let url = URL(fileURLWithPath: filename)
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        let text: String? = if case .inlineText(let raw) = asset.payloadLocation {
            raw
        } else if asset.kind == .text {
            String(decoding: data, as: UTF8.self)
        } else {
            nil
        }
        return WorkflowPipelineItem(
            kind: asset.kind,
            data: data,
            text: text,
            stem: stem.isEmpty ? "asset" : stem,
            fileExtension: ext.isEmpty ? "dat" : ext
        )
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
        validationIssues = WorkflowValidator.validate(wf)
    }

    private func persistState() {
        try? store.save(PersistedWorkflowState(workflows: workflows, runHistory: runHistory))
    }
}
