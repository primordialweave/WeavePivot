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
              let data = WeaveBoundaryDiagnostics.run(
                domain: .workflow,
                operation: "persistence.readWorkflowsFile",
                suppressNotFound: true,
                { try POSIXAtomicFileStore.readRegularFile(at: fileURL, maxBytes: 4 * 1024 * 1024) }
              ) else {
            return PersistedWorkflowState()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return WeaveBoundaryDiagnostics.run(domain: .workflow, operation: "persistence.decodeWorkflows") {
            try decoder.decode(PersistedWorkflowState.self, from: data)
        } ?? PersistedWorkflowState()
    }
}

extension WorkflowOrchestrator {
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

    func pushUndoSnapshot(_ snapshot: SerialWorkflowDefinition) {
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
}
