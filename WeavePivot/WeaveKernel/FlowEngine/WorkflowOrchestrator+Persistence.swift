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
    public let didRecoverFromCorruptFile: Bool
    private let stateLock = NSRecursiveLock()
    private var _current: PersistedWorkflowState

    public var current: PersistedWorkflowState {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _current
    }

    public init(mode: Mode) {
        self.mode = mode
        let loaded = Self.load(mode: mode)
        self._current = loaded.state
        self.didRecoverFromCorruptFile = loaded.recoveredFromCorrupt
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
            runHistory: Array(sanitizedHistory),
            folderWatchRules: state.folderWatchRules,
            customAutoRules: state.customAutoRules,
            workspaceProfileBindings: state.workspaceProfileBindings,
            externalExtensionPolicy: state.externalExtensionPolicy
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

    private static func load(mode: Mode) -> (state: PersistedWorkflowState, recoveredFromCorrupt: Bool) {
        guard case .persistent(let fileURL) = mode,
              let data = WeaveBoundaryDiagnostics.run(
                domain: .workflow,
                operation: "persistence.readWorkflowsFile",
                suppressNotFound: true,
                { try POSIXAtomicFileStore.readRegularFile(at: fileURL, maxBytes: 4 * 1024 * 1024) }
              ) else {
            return (PersistedWorkflowState(), false)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = WeaveBoundaryDiagnostics.run(domain: .workflow, operation: "persistence.decodeWorkflows", {
            try decoder.decode(PersistedWorkflowState.self, from: data)
        }) {
            return (decoded, false)
        }
        // Preserve corrupt bytes beside `workflows.json` before falling back so future saves cannot erase user data (`P2-8`).
        // Avoid clobbering an existing `.corrupt` backup and only unlink the corrupt `workflows.json` after quarantine succeeds.
        var quarantineSucceeded = false
        if !data.isEmpty {
            let primaryCorruptURL = fileURL.appendingPathExtension("corrupt")
            let corruptURL: URL
            if FileManager.default.fileExists(atPath: primaryCorruptURL.path) {
                let stamp = Int64(Date().timeIntervalSince1970 * 1000)
                corruptURL = fileURL.appendingPathExtension("corrupt.\(stamp)")
            } else {
                corruptURL = primaryCorruptURL
            }
            if WeaveBoundaryDiagnostics.run(domain: .workflow, operation: "persistence.quarantineCorruptWorkflows", {
                try POSIXAtomicFileStore.writeAtomic(data, to: corruptURL)
                return true
            }) == true {
                quarantineSucceeded = true
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
        return (PersistedWorkflowState(), quarantineSucceeded)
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
        // Clean up dangling references in folder watch, custom auto rules, and profile bindings.
        let rulesBefore = folderWatchRules
        folderWatchRules.removeAll { $0.workflowID == id }
        let autoBefore = customAutoRules
        customAutoRules.removeAll { $0.targetWorkflowID == id }
        for key in workspaceProfileBindings.keys {
            workspaceProfileBindings[key]?.islandDropWorkflowIDs.removeAll { $0 == id }
            workspaceProfileBindings[key]?.menuBarWorkflowIDs.removeAll { $0 == id }
        }
        syncSelectedStepAndValidation()
        persistState()
        onWorkflowsChanged(workflows)
        if folderWatchRules != rulesBefore {
            onFolderWatchRulesChanged(folderWatchRules)
        }
        if customAutoRules != autoBefore {
            onCustomAutoRulesChanged(customAutoRules)
        }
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

    public func exportWorkflowData(
        id: UUID,
        pluginCapabilitiesByID: [String: [PluginCapability]] = [:]
    ) throws -> Data {
        guard let wf = workflows.first(where: { $0.id == id }) else {
            throw WorkflowExecutionError.workflowInvalid
        }
        return try WeaveFlowExportDocument(
            workflow: wf,
            pluginCapabilitiesByID: pluginCapabilitiesByID
        ).encodedJSON()
    }

    /// Safely validates and reads an incoming `.weaveflow` file URL without following symlinks or exceeding 4 MB.
    public nonisolated static func loadWeaveFlowFileData(at url: URL) throws -> Data {
        guard url.isFileURL, url.pathExtension.lowercased() == "weaveflow" else {
            throw WorkflowExecutionError.workflowInvalid
        }
        guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url, rejectSymlinks: true) else {
            throw WorkflowExecutionError.unsafeExportDirectory
        }
        do {
            return try POSIXAtomicFileStore.readRegularFile(at: safeURL, maxBytes: 4 * 1024 * 1024)
        } catch let error as POSIXAtomicFileStoreError {
            throw error.nsError
        }
    }

    public func presentImportReview(_ review: WeaveFlowImportReview) {
        pendingImportReview = review
    }

    public func dismissImportReview() {
        pendingImportReview = nil
    }

    public func reviewImportWorkflow(
        atFileURL url: URL,
        activePluginIDs: Set<String> = [],
        disabledPluginIDs: Set<String> = [],
        pluginCapabilitiesByID: [String: [PluginCapability]] = [:]
    ) throws -> WeaveFlowImportReview {
        let data = try Self.loadWeaveFlowFileData(at: url)
        return try reviewImportWorkflow(
            from: data,
            activePluginIDs: activePluginIDs,
            disabledPluginIDs: disabledPluginIDs,
            pluginCapabilitiesByID: pluginCapabilitiesByID
        )
    }

    public func reviewImportWorkflow(
        from data: Data,
        activePluginIDs: Set<String> = [],
        disabledPluginIDs: Set<String> = [],
        pluginCapabilitiesByID: [String: [PluginCapability]] = [:]
    ) throws -> WeaveFlowImportReview {
        try WeaveFlowExportDocument.reviewForImport(
            from: data,
            activePluginIDs: activePluginIDs,
            disabledPluginIDs: disabledPluginIDs,
            pluginCapabilitiesByID: pluginCapabilitiesByID
        )
    }

    @discardableResult
    public func commitReviewedImport(_ review: WeaveFlowImportReview) -> SerialWorkflowDefinition {
        if pendingImportReview?.id == review.id {
            pendingImportReview = nil
        }
        let imported = review.sanitizedWorkflow
        workflows.insert(imported, at: 0)
        selectedWorkflowID = imported.id
        selectedStepID = imported.steps.first?.id
        syncSelectedStepAndValidation()
        persistState()
        onWorkflowsChanged(workflows)
        return imported
    }

    @discardableResult
    public func importWorkflow(
        from data: Data,
        activePluginIDs: Set<String> = []
    ) throws -> (workflow: SerialWorkflowDefinition, missingPluginIDs: [String]) {
        let review = try reviewImportWorkflow(from: data, activePluginIDs: activePluginIDs)
        let imported = commitReviewedImport(review)
        return (imported, review.missingPluginIDs)
    }

    public func compileWorkflowFromPrompt(_ prompt: String) async -> FlowPromptCompilationResult {
        await FlowPromptToWorkflowCompiler.compile(
            prompt: prompt,
            availablePluginSteps: availablePluginSteps,
            aiService: onDeviceAIService,
            onDeviceAIEnabled: onDeviceAIEnabled,
            defaultTimeout: defaultStepTimeoutSeconds
        )
    }

    @discardableResult
    public func adoptCompiledWorkflow(_ compiled: SerialWorkflowDefinition) -> SerialWorkflowDefinition {
        var copy = compiled
        copy.updatedAt = Date()
        copy.isPinned = false
        copy.isPinnedToIslandDrop = false
        copy.workspaceProfileIDs = []
        workflows.insert(copy, at: 0)
        selectedWorkflowID = copy.id
        selectedStepID = copy.steps.first?.id
        syncSelectedStepAndValidation()
        persistState()
        onWorkflowsChanged(workflows)
        return copy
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

    // MARK: - Nested Branch Sub-Step Operations (`FLOW-P2-01`, `FLOW-P2-02`)

    public func appendSubStep(
        template: WorkflowStepTemplate,
        intoParentID parentID: UUID,
        lane: WorkflowBranchLane,
        at index: Int? = nil
    ) {
        guard !template.isControlFlow else { return }
        let newStep = template.makeDefaultStep(timeoutSeconds: defaultStepTimeoutSeconds)
        mutateSelectedWorkflow { wf in
            wf.insertSubStep(newStep, intoParentID: parentID, lane: lane, at: index)
        }
        selectedStepID = newStep.id
    }

    public func appendPluginSubStep(
        _ registered: RegisteredPluginFlowStep,
        resolvedTitle: String,
        intoParentID parentID: UUID,
        lane: WorkflowBranchLane,
        at index: Int? = nil
    ) {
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
            wf.insertSubStep(newStep, intoParentID: parentID, lane: lane, at: index)
        }
        selectedStepID = newStep.id
    }

    public func removeSubStep(id: UUID, fromParentID parentID: UUID, lane: WorkflowBranchLane) {
        mutateSelectedWorkflow { wf in
            _ = wf.removeSubStep(id: id, fromParentID: parentID, lane: lane)
        }
        if selectedStepID == id {
            selectedStepID = parentID
        }
    }

    public func moveSubStep(id: UUID, inParentID parentID: UUID, lane: WorkflowBranchLane, offset: Int) {
        mutateSelectedWorkflow { wf in
            _ = wf.moveSubStep(id: id, inParentID: parentID, lane: lane, offset: offset)
        }
    }

    // MARK: - Folder Watch Rules (`FLOW-P2-04`)

    @discardableResult
    public func addFolderWatchRule(
        directoryURL: URL,
        workflowID: UUID,
        allowedExtensions: [String] = [],
        filenameContains: String = "",
        triggerMode: FlowFolderWatchTriggerMode = .confirmToast
    ) -> FlowFolderWatchRule? {
        guard workflows.contains(where: { $0.id == workflowID }),
              case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(directoryURL, rejectSymlinks: true) else {
            return nil
        }
        let standardized = safeURL.standardizedFileURL
        let bookmark = try? standardized.bookmarkData(
            options: [.minimalBookmark],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        let rule = FlowFolderWatchRule(
            isEnabled: true,
            directoryPath: standardized.path,
            bookmarkData: bookmark,
            workflowID: workflowID,
            allowedExtensions: allowedExtensions,
            filenameContains: filenameContains,
            triggerMode: triggerMode
        )
        folderWatchRules.insert(rule, at: 0)
        persistState()
        onFolderWatchRulesChanged(folderWatchRules)
        return rule
    }

    public func updateFolderWatchRule(_ updated: FlowFolderWatchRule) {
        guard let idx = folderWatchRules.firstIndex(where: { $0.id == updated.id }) else { return }
        folderWatchRules[idx] = updated
        persistState()
        onFolderWatchRulesChanged(folderWatchRules)
    }

    public func removeFolderWatchRule(id: UUID) {
        folderWatchRules.removeAll { $0.id == id }
        persistState()
        onFolderWatchRulesChanged(folderWatchRules)
    }

    // MARK: - Custom Desk Auto-Rules (`FLOW-P2-04`)

    @discardableResult
    public func addCustomAutoRule(
        name: String,
        assetKind: AssetKind?,
        minItemCount: Int = 1,
        titleContains: String = "",
        targetWorkflowID: UUID
    ) -> CustomFlowRule? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, workflows.contains(where: { $0.id == targetWorkflowID }) else { return nil }
        let rule = CustomFlowRule(
            name: String(trimmed.prefix(60)),
            isEnabled: true,
            assetKind: assetKind,
            minItemCount: max(1, minItemCount),
            titleContains: titleContains.trimmingCharacters(in: .whitespacesAndNewlines),
            targetWorkflowID: targetWorkflowID
        )
        customAutoRules.insert(rule, at: 0)
        persistState()
        onCustomAutoRulesChanged(customAutoRules)
        return rule
    }

    public func updateCustomAutoRule(_ updated: CustomFlowRule) {
        guard let idx = customAutoRules.firstIndex(where: { $0.id == updated.id }) else { return }
        customAutoRules[idx] = updated
        persistState()
        onCustomAutoRulesChanged(customAutoRules)
    }

    public func removeCustomAutoRule(id: UUID) {
        customAutoRules.removeAll { $0.id == id }
        persistState()
        onCustomAutoRulesChanged(customAutoRules)
    }

    // MARK: - Workspace Profiles Linkage (`FLOW-P2-05`)

    public func setActiveWorkspaceProfile(_ profileID: String?) {
        let normalized = profileID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = (normalized?.isEmpty == false) ? normalized : nil
        guard activeWorkspaceProfileID != effective else { return }
        activeWorkspaceProfileID = effective
        onWorkflowsChanged(workflows)
    }

    public func toggleWorkspaceProfile(_ profileID: String, forWorkflowID workflowID: UUID) {
        guard !profileID.isEmpty,
              let idx = workflows.firstIndex(where: { $0.id == workflowID }) else { return }
        if workflows[idx].workspaceProfileIDs.contains(profileID) {
            workflows[idx].workspaceProfileIDs.remove(profileID)
        } else {
            workflows[idx].workspaceProfileIDs.insert(profileID)
        }
        workflows[idx].updatedAt = Date()
        persistState()
        onWorkflowsChanged(workflows)
    }

    public func setWorkspaceProfileBinding(
        _ binding: WorkspaceProfileFlowBinding?,
        forProfileID profileID: String
    ) {
        guard !profileID.isEmpty else { return }
        if let binding {
            workspaceProfileBindings[profileID] = binding
        } else {
            workspaceProfileBindings.removeValue(forKey: profileID)
        }
        persistState()
        onWorkflowsChanged(workflows)
    }

    public func pluginStepDescriptor(pluginID: String, stepID: String) -> FlowStepDescriptor? {
        availablePluginSteps.first { $0.pluginID == pluginID && $0.descriptor.id == stepID }?.descriptor
    }

    public func cancelActiveRun() async {
        cancelRequestedDuringLoad = true
        guard let activeEngineTaskID else { return }
        await taskEngine.cancel(id: activeEngineTaskID)
    }

    // MARK: - Default-OFF Controlled CLI / MCP Extension Policy (`FLOW-P3-04`)

    public func setExternalExtensionsEnabled(_ enabled: Bool) {
        guard externalExtensionPolicy.isEnabled != enabled else { return }
        externalExtensionPolicy.isEnabled = enabled
        syncSelectedStepAndValidation()
        persistState()
    }

    @discardableResult
    public func addApprovedExternalCommand(_ command: FlowApprovedExternalCommand) -> Bool {
        guard case .success(let canonicalURL) = FlowExternalToolRunner.validateExecutablePath(command.executablePath) else {
            return false
        }
        var validated = command
        validated.executablePath = canonicalURL.path
        if validated.label.isEmpty {
            validated.label = canonicalURL.lastPathComponent
        }
        externalExtensionPolicy.approvedCommands.removeAll { $0.id == validated.id }
        externalExtensionPolicy.approvedCommands.insert(validated, at: 0)
        syncSelectedStepAndValidation()
        persistState()
        return true
    }

    public func removeApprovedExternalCommand(id: UUID) {
        externalExtensionPolicy.approvedCommands.removeAll { $0.id == id }
        syncSelectedStepAndValidation()
        persistState()
    }
}
