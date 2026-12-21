import Foundation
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

extension WorkflowOrchestrator {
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
        let scopes = FlowPresetRunner.scopes(for: requested ?? [], from: explicitAssetIDs == nil ? stagedScope : explicitScope)
        let effectiveFiles = fileURLs ?? (explicitAssetIDs == nil && inlineText == nil ? stagedFileURLs : [])
        let effectiveText = inlineText ?? (explicitAssetIDs == nil && fileURLs == nil ? stagedInlineText : nil)
        let result = await runWorkflowInternal(
            id: id,
            requested: requested,
            orderedIDs: explicitAssetIDs ?? stagedAssetOrder,
            scopes: scopes,
            fileURLs: effectiveFiles,
            inlineText: effectiveText,
            allowClipboardFallback: allowClipboardFallback
        )
        return result.committedAssets
    }

    /// Runs with call-local inputs, preserving the source repository of each selected asset.
    public func runWorkflowRequest(
        id: UUID,
        assetScopes: [UUID: RetentionScope] = [:],
        orderedAssetIDs: [UUID]? = nil,
        fileURLs: [URL] = [],
        inlineText: String? = nil,
        allowClipboardFallback: Bool = false
    ) async -> WorkflowRunRequestResult {
        await runWorkflowInternal(
            id: id,
            requested: assetScopes.isEmpty ? nil : Set(assetScopes.keys),
            orderedIDs: orderedAssetIDs,
            scopes: assetScopes,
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
        let scopes = FlowPresetRunner.scopes(for: requested ?? [], from: explicitScope)
        let result = await executeResolvedWorkflow(
            workflow,
            requested: requested,
            orderedIDs: explicitAssetIDs,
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
        orderedIDs: [UUID]? = nil,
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
            orderedIDs: orderedIDs,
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
        orderedIDs: [UUID]?,
        scopes: [UUID: RetentionScope],
        fileURLs: [URL],
        inlineText: String?,
        allowClipboardFallback: Bool,
        customTaskKind: String?
    ) async -> WorkflowRunRequestResult {
        guard !isExecutingRun else {
            return WorkflowRunRequestResult(status: .alreadyRunning)
        }
        let issues = WorkflowValidator.validate(
            workflow,
            pluginSteps: availablePluginSteps,
            externalExtensionPolicy: externalExtensionPolicy
        )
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
        let requestedOrder = orderedIDs.map { order in
            var remaining = requested ?? []
            let ordered = order.filter { remaining.remove($0) != nil }
            return ordered + remaining.sorted { $0.uuidString < $1.uuidString }
        }
        let firstAcceptedKinds = workflow.acceptedInputKinds(pluginSteps: availablePluginSteps)
        let singleRequiredKind: AssetKind? = firstAcceptedKinds.count == 1 ? firstAcceptedKinds.first : nil

        let runID = UUID()
        let tempManager = FlowTempArtifactManager(runID: runID)
        let containsZipStep = enabledSteps.contains { $0.kind.containsZipStepRecursively }
        let needsClipboardExpression = enabledSteps.contains { $0.kind.referencesClipboardExpression }
        let clipboardTextSnapshot = await resolveClipboardExpressionText(needed: needsClipboardExpression)

        var loadedItems: [WorkflowPipelineItem] = []
        var inputIDs: [UUID] = []
        var inputScopes: [UUID: RetentionScope] = [:]
        var skippedInputCount = 0
        func cancelledWhileLoading() -> WorkflowRunRequestResult {
            tempManager.cleanup()
            let record = recordLoadFailure(
                runID: runID,
                workflow: workflow,
                inputAssetIDs: inputIDs.isEmpty ? (requestedOrder ?? requested.map(Array.init) ?? []) : inputIDs,
                inputAssetScopes: inputScopes.isEmpty ? scopes : inputScopes,
                skippedInputCount: skippedInputCount,
                error: CancellationError(),
                state: .cancelled
            )
            return WorkflowRunRequestResult(status: .cancelled, record: record)
        }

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
                    return cancelledWhileLoading()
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
                let selectedInputs = await WeaveBoundaryDiagnostics.runAsync(
                    domain: .workflow,
                    operation: "execution.resolveRequestedAssets",
                    {
                        try await AssetPayloadReader.workflowInputs(
                            selection: requested,
                            kind: nil,
                            limit: 500,
                            desk: repository,
                            clipboard: clipboardInputRepository?(),
                            scopes: scopes,
                            orderedIDs: requestedOrder
                        )
                    }
                ) ?? []
                inputIDs = selectedInputs.map(\.asset.id)
                inputScopes = Dictionary(uniqueKeysWithValues: selectedInputs.map { ($0.asset.id, $0.scope) })
                resolvedInputs = selectedInputs.filter { singleRequiredKind == nil || $0.asset.kind == singleRequiredKind }
                skippedInputCount = selectedInputs.count - resolvedInputs.count
            } else if loadedItems.isEmpty {
                switch workflow.inputSourceMode {
                case .explicitOrSelected:
                    if allowClipboardFallback, !isMistShieldActive(), let clipRepo = clipboardInputRepository?() {
                        let clips = await WeaveBoundaryDiagnostics.runAsync(
                            domain: .workflow,
                            operation: "execution.queryFallbackClipboard",
                            { try await clipRepo.query(AssetQuery(scope: .clipboardHistory, kind: singleRequiredKind, limit: 1)) }
                        ) ?? []
                        resolvedInputs = clips.map { AssetPayloadReader.Input(asset: $0, repository: clipRepo, scope: .clipboardHistory) }
                    } else {
                        resolvedInputs = []
                    }
                case .latestClipboard:
                    if !isMistShieldActive(), let clipRepo = clipboardInputRepository?() {
                        let clips = await WeaveBoundaryDiagnostics.runAsync(
                            domain: .workflow,
                            operation: "execution.queryLatestClipboard",
                            { try await clipRepo.query(AssetQuery(scope: .clipboardHistory, kind: singleRequiredKind, limit: 1)) }
                        ) ?? []
                        resolvedInputs = clips.map { AssetPayloadReader.Input(asset: $0, repository: clipRepo, scope: .clipboardHistory) }
                    } else {
                        resolvedInputs = []
                    }
                case .recentDesk(let limit):
                    let clamped = max(1, min(100, limit))
                    let deskItems = await WeaveBoundaryDiagnostics.runAsync(
                        domain: .workflow,
                        operation: "execution.queryRecentDesk",
                        { try await repository.query(AssetQuery(scope: .deskResident, kind: singleRequiredKind, limit: clamped)) }
                    ) ?? []
                    resolvedInputs = deskItems.map { AssetPayloadReader.Input(asset: $0, repository: repository, scope: .deskResident) }
                }
            } else {
                resolvedInputs = []
            }

            if cancelRequestedDuringLoad { return cancelledWhileLoading() }
            if resolvedInputs.isEmpty && loadedItems.isEmpty {
                let err: WorkflowExecutionError = (requested == nil && fileURLs.isEmpty && inlineText == nil && workflow.inputSourceMode == .explicitOrSelected)
                    ? .noInputProvided
                    : .noMatchingInputAssets
                tempManager.cleanup()
                let record = recordLoadFailure(
                    runID: runID,
                    workflow: workflow,
                    inputAssetIDs: inputIDs.isEmpty ? (requestedOrder ?? requested.map(Array.init) ?? []) : inputIDs,
                    inputAssetScopes: inputScopes.isEmpty ? scopes : inputScopes,
                    skippedInputCount: skippedInputCount,
                    error: err,
                    customTaskKind: customTaskKind
                )
                return WorkflowRunRequestResult(status: .finished, record: record)
            }

            if requested == nil {
                inputIDs = resolvedInputs.map(\.asset.id)
                inputScopes = Dictionary(uniqueKeysWithValues: resolvedInputs.map { ($0.asset.id, $0.scope) })
            }
            try zipBudget?.checkEntryCount(loadedItems.count + resolvedInputs.count)

            for input in resolvedInputs {
                if cancelRequestedDuringLoad {
                    return cancelledWhileLoading()
                }
                do {
                    let item = try await loadPipelineItem(
                        from: input.asset,
                        repository: input.repository,
                        zipBudget: zipBudget,
                        tempManager: tempManager
                    )
                    if cancelRequestedDuringLoad {
                        return cancelledWhileLoading()
                    }
                    try zipBudget?.add(UInt64(item.byteCount))
                    loadedItems.append(item)
                } catch let error as SafeZipError {
                    throw error
                } catch is CancellationError {
                    return cancelledWhileLoading()
                } catch {
                    if requested != nil { break }
                }
            }

            guard !loadedItems.isEmpty, requested == nil || resolvedInputs.count <= loadedItems.count else {
                tempManager.cleanup()
                let record = recordLoadFailure(
                    runID: runID,
                    workflow: workflow,
                    inputAssetIDs: inputIDs,
                    inputAssetScopes: inputScopes,
                    skippedInputCount: skippedInputCount,
                    error: WorkflowExecutionError.noMatchingInputAssets,
                    customTaskKind: customTaskKind
                )
                return WorkflowRunRequestResult(status: .finished, record: record)
            }
        } catch {
            tempManager.cleanup()
            let record = recordLoadFailure(
                runID: runID,
                workflow: workflow,
                inputAssetIDs: inputIDs,
                inputAssetScopes: inputScopes,
                skippedInputCount: skippedInputCount,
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
            priorStepOutputs: [:],
            clipboardTextSnapshot: clipboardTextSnapshot,
            inputAssetIDs: inputIDs,
            inputAssetScopes: inputScopes,
            skippedInputCount: skippedInputCount,
            retrySourceRunID: nil,
            customTaskKind: customTaskKind
        )
    }

    private func resolveClipboardExpressionText(needed: Bool) async -> String? {
        guard needed, !isMistShieldActive() else { return nil }
        if let direct = currentClipboardTextProvider?(), !direct.isEmpty {
            return direct
        }
        guard let clipRepo = clipboardInputRepository?() else { return nil }
        let latest = await WeaveBoundaryDiagnostics.runAsync(
            domain: .workflow,
            operation: "expression.queryLatestClipboardText",
            { try await clipRepo.query(AssetQuery(scope: .clipboardHistory, kind: .text, limit: 1)) }
        )?.first
        return latest?.readableText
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
            cancelRequestedDuringLoad = false
            defer {
                isExecutingRun = false
                cancelRequestedDuringLoad = false
            }
            let nextRunID = UUID()
            // Isolate retry temp directory from prior checkpoint so subsequent failures or cleanup never alias/delete live artifacts (`P2-17`).
            let isolatedTempManager = FlowTempArtifactManager(runID: nextRunID)
            let clonedItems = await Task.detached(priority: .userInitiated) {
                checkpoint.itemsBeforeFailedStep.map { item -> WorkflowPipelineItem in
                    guard let srcURL = item.fileURL, FileManager.default.fileExists(atPath: srcURL.path),
                          let data = WeaveBoundaryDiagnostics.run(
                            domain: .workflow,
                            operation: "retry.readCheckpointSpillFile",
                            { try Data(contentsOf: srcURL, options: .mappedIfSafe) }
                          ) else {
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
            if cancelRequestedDuringLoad {
                isolatedTempManager.cleanup()
                return []
            }
            let result = await executePipeline(
                runID: nextRunID,
                tempManager: isolatedTempManager,
                workflow: checkpoint.workflowSnapshot,
                enabledSteps: enabledSteps,
                startIndex: checkpoint.nextStepIndex,
                initialItems: clonedItems,
                priorStepRecords: checkpoint.priorStepRecords,
                priorCommittedAssets: checkpoint.committedAssets,
                priorStepOutputs: checkpoint.stepOutputs,
                clipboardTextSnapshot: isMistShieldActive() ? nil : checkpoint.clipboardTextSnapshot,
                inputAssetIDs: checkpoint.inputAssetIDs,
                inputAssetScopes: checkpoint.inputAssetScopes,
                skippedInputCount: checkpoint.skippedInputCount,
                retrySourceRunID: runID,
                customTaskKind: nil
            )
            return result.committedAssets
        }

        guard let priorRecord = runHistory.first(where: { $0.id == runID }) else { return [] }
        let result = await runWorkflowInternal(
            id: priorRecord.workflowID,
            requested: Set(priorRecord.inputAssetIDs),
            orderedIDs: priorRecord.inputAssetIDs,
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
        priorStepOutputs: [Int: WorkflowStepOutputSnapshot],
        clipboardTextSnapshot: String?,
        inputAssetIDs: [UUID],
        inputAssetScopes: [UUID: RetentionScope],
        skippedInputCount: Int,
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
        runRecord.skippedInputCount = skippedInputCount == 0 ? nil : skippedInputCount
        let accumulator = RunAccumulator(
            record: runRecord,
            currentItems: initialItems,
            committedAssets: priorCommittedAssets,
            stepOutputs: priorStepOutputs
        )
        activeRun = runRecord

        let ocr = ocrService
        let converter = imageConverter
        let zipper = zipService
        let captureOps = captureOperatorProvider
        let pluginExec = pluginStepExecutor
        let pluginStepsSnapshot = availablePluginSteps
        let itemErrorPolicy = workflow.itemErrorPolicy
        let runtimeContext = WorkflowStepRuntimeContext(
            mistShieldActive: isMistShieldActive(),
            safeModeActive: isSafeModeActive(),
            onDeviceAIEnabled: onDeviceAIEnabled,
            onDeviceAIService: onDeviceAIService,
            translationService: translationService,
            externalExtensionPolicy: externalExtensionPolicy
        )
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
                let (inputItems, stepOutputsSnapshot) = await MainActor.run { () -> ([WorkflowPipelineItem], [Int: WorkflowStepOutputSnapshot]) in
                    accumulator.markStepRunning(at: idx)
                    self.activeRun = accumulator.record
                    return (accumulator.currentItems, accumulator.stepOutputs)
                }
                let inCount = inputItems.count
                let inBytes = inputItems.reduce(Int64(0)) { $0 + Int64($1.byteCount) }
                let primaryInput = inputItems.first
                let expressionContext = WorkflowExpressionContext(
                    stepOutputs: stepOutputsSnapshot,
                    sourceApp: primaryInput?.metadata["sourceApp"],
                    clipboardText: clipboardTextSnapshot,
                    date: startedAt,
                    itemIndex: 1,
                    originalStem: primaryInput?.stem ?? "item",
                    fileExtension: primaryInput?.fileExtension ?? ""
                )

                do {
                    let currentRepo = await MainActor.run { self.repository }
                    let result = try await Self.executeStepWithTimeout(
                        step: step,
                        items: inputItems,
                        expressionContext: expressionContext,
                        deferDeskDelivery: deferDeskDelivery,
                        itemErrorPolicy: itemErrorPolicy,
                        pluginStepsSnapshot: pluginStepsSnapshot,
                        tempManager: tempManager,
                        repository: currentRepo,
                        ocrService: ocr,
                        imageConverter: converter,
                        zipService: zipper,
                        captureOperatorProvider: captureOps,
                        pluginStepExecutor: pluginExec,
                        runtimeContext: runtimeContext
                    )
                    let elapsed = max(0.001, ProcessInfo.processInfo.systemUptime - stepStart)
                    let outCount = result.items.count
                    let outBytes = result.items.reduce(Int64(0)) { $0 + Int64($1.byteCount) }
                    let stepOutputSnapshot = Self.makeStepOutputSnapshot(
                        stepNumber: idx + 1,
                        stepID: step.id,
                        items: result.items,
                        copiedText: result.copiedText
                    )
                    await MainActor.run {
                        accumulator.markStepSucceeded(
                            at: idx,
                            duration: elapsed,
                            inputCount: inCount,
                            outputCount: outCount,
                            inputBytes: inBytes,
                            outputBytes: outBytes,
                            result: result,
                            outputSnapshot: stepOutputSnapshot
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

            let hasAnyDeliverStep = enabledSteps.contains { $0.kind.containsDeliveryStepRecursively }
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
                if !publishedExportURLs.isEmpty {
                    let exportsCopy = publishedExportURLs
                    await MainActor.run {
                        accumulator.publishedExportURLs.append(contentsOf: exportsCopy)
                    }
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
                        WeaveBoundaryDiagnostics.run(
                            domain: .workflow,
                            operation: "execution.rollbackPublishedExport",
                            suppressNotFound: true
                        ) {
                            try FileManager.default.removeItem(at: url)
                        }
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
        if cancelRequestedDuringLoad {
            await taskEngine.cancel(id: engineRunID)
        }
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
                        skippedInputCount: skippedInputCount,
                        stepOutputs: accumulator.stepOutputs,
                        clipboardTextSnapshot: clipboardTextSnapshot,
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

        if !accumulator.publishedExportURLs.isEmpty {
            onExportedFilesPublished(accumulator.publishedExportURLs)
        }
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

    private nonisolated static func makeStepOutputSnapshot(
        stepNumber: Int,
        stepID: UUID,
        items: [WorkflowPipelineItem],
        copiedText: String?
    ) -> WorkflowStepOutputSnapshot {
        var resolvedText = copiedText
        if resolvedText == nil {
            let texts = items.compactMap { item -> String? in
                if let text = item.text, !text.isEmpty { return text }
                if item.kind == .text, let raw = try? item.readData() {
                    let decoded = String(decoding: raw, as: UTF8.self)
                    return decoded.isEmpty ? nil : decoded
                }
                return nil
            }
            if !texts.isEmpty {
                resolvedText = texts.joined(separator: "\n")
            }
        }
        return WorkflowStepOutputSnapshot(
            stepNumber: stepNumber,
            stepID: stepID,
            text: resolvedText,
            itemCount: items.count,
            primaryStem: items.first?.stem
        )
    }

    @MainActor
    private final class RunAccumulator {
        var record: WorkflowRunRecord
        var currentItems: [WorkflowPipelineItem]
        var committedAssets: [WeaveAsset]
        var stepOutputs: [Int: WorkflowStepOutputSnapshot]
        var pendingDeskItems: [WorkflowPipelineItem] = []
        var pendingExports: [PendingExportDelivery] = []
        var publishedExportURLs: [URL] = []
        var copiedTexts: [String] = []
        var failureIndex: Int?
        var failureSummary: String?
        var terminalState: TaskState = .running

        init(
            record: WorkflowRunRecord,
            currentItems: [WorkflowPipelineItem],
            committedAssets: [WeaveAsset],
            stepOutputs: [Int: WorkflowStepOutputSnapshot] = [:]
        ) {
            self.record = record
            self.currentItems = currentItems
            self.committedAssets = committedAssets
            self.stepOutputs = stepOutputs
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
            result: WorkflowStepExecutionResult,
            outputSnapshot: WorkflowStepOutputSnapshot
        ) {
            currentItems = result.items
            stepOutputs[idx + 1] = outputSnapshot
            pendingDeskItems.append(contentsOf: result.pendingDeskItems)
            pendingExports.append(contentsOf: result.pendingExports)
            publishedExportURLs.append(contentsOf: result.publishedExportURLs)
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
                record.stepRecords[idx].branchSummary = result.branchSummary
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

    private func recordLoadFailure(
        runID: UUID,
        workflow: SerialWorkflowDefinition,
        inputAssetIDs: [UUID],
        inputAssetScopes: [UUID: RetentionScope],
        skippedInputCount: Int,
        error: any Error,
        state: TaskState = .failed,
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
            id: runID,
            workflowID: workflow.id,
            workflowName: workflow.name,
            startedAt: Date(),
            finishedAt: Date(),
            durationSeconds: 0.001,
            state: state,
            stepRecords: [],
            inputAssetIDs: inputAssetIDs,
            outputAssetIDs: [],
            failedStepIndex: nil,
            errorSummary: summary
        )
        record.inputAssetScopes = inputAssetScopes.isEmpty ? nil : inputAssetScopes
        record.skippedInputCount = skippedInputCount == 0 ? nil : skippedInputCount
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
}
