import Foundation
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

/// Unified configurable serial workflow orchestrator (`FLOW-02`, `ADR-023`, `FLOW-P1-01..03`).
/// Supports unified plugin & core operators, UTType chain validation, multi-source explicit inputs,
/// bounded per-item concurrency, streaming temp payloads, per-item error isolation, undo/redo editing,
/// live output previews, checkpointed single-step retry, and persistent redacted execution history.
@MainActor
@Observable
public final class WorkflowOrchestrator {
    public static let maxPinnedIslandDropSlots = 3

    /// Maximum per-item and total inline raw bytes retained in `lastRunOutputs` (`P1-15`).
    public static let maxOutputPreviewItemRawBytes = 2 * 1024 * 1024
    public static let maxOutputPreviewTotalRawBytes = 12 * 1024 * 1024

    public internal(set) var workflows: [SerialWorkflowDefinition]
    public internal(set) var folderWatchRules: [FlowFolderWatchRule]
    public internal(set) var customAutoRules: [CustomFlowRule]
    public internal(set) var workspaceProfileBindings: [String: WorkspaceProfileFlowBinding]
    public internal(set) var activeWorkspaceProfileID: String?
    public internal(set) var externalExtensionPolicy: FlowExternalExtensionPolicy = .disabledDefault
    public var selectedWorkflowID: UUID? {
        didSet {
            syncSelectedStepAndValidation()
        }
    }
    public var selectedStepID: UUID?
    public internal(set) var runHistory: [WorkflowRunRecord]
    public internal(set) var activeRun: WorkflowRunRecord?
    public internal(set) var validationIssues: [WorkflowValidationIssue] = []

    /// Explicit staged inputs (Desk/Clipboard assets, dropped files, or pasted inline text).
    public var stagedAssetIDs: Set<UUID> = [] {
        didSet {
            stagedScope = nil
            stagedAssetOrder = nil
            scheduleStagedPreviewRefresh()
        }
    }
    public internal(set) var stagedFileURLs: [URL] = []
    public internal(set) var stagedInlineText: String? = nil
    public internal(set) var stagedInputPreviews: [FlowStagedInputPreview] = []

    /// Live session output cards from the most recent completed run (`FLOW-P1-06`).
    public internal(set) var lastRunOutputs: [WorkflowOutputPreviewItem] = []
    public internal(set) var lastRunNotice: String? = nil
    public internal(set) var lastRunCompletionCounter: Int = 0
    /// Active `.weaveflow` import security review awaiting explicit user confirmation (`FLOW-P3-03`).
    public var pendingImportReview: WeaveFlowImportReview? = nil

    /// Dynamic executable flow steps contributed by currently active plugins (`FlowStepExecuting`).
    public var availablePluginSteps: [RegisteredPluginFlowStep] = [] {
        didSet {
            syncSelectedStepAndValidation()
        }
    }
    /// Live default step timeout synced from `FlowPlugin` settings (`FLOW-P1-03`).
    public var defaultStepTimeoutSeconds: Double = 30.0
    /// Live opt-in toggle for on-device `FoundationModels` AI operator (`FLOW-P3-01`, `FLOW-P3-02`).
    public var onDeviceAIEnabled: Bool = true
    /// Reactive Mist Shield mirror so SwiftUI Flow views re-render immediately on toggle (`ADR-009`).
    public private(set) var isMistShieldEnabled: Bool = false
    public var onDeviceAIAvailability: ClipboardIntelligenceAvailability {
        onDeviceAIService.availability(enabledByUser: onDeviceAIEnabled)
    }

    @ObservationIgnored var stagedScope: RetentionScope?
    @ObservationIgnored var stagedAssetOrder: [UUID]?
    @ObservationIgnored var stagedPreviewTask: Task<Void, Never>?
    @ObservationIgnored var undoStack: [UUID: [SerialWorkflowDefinition]] = [:]
    @ObservationIgnored var redoStack: [UUID: [SerialWorkflowDefinition]] = [:]
    var undoRevision: Int = 0

    @ObservationIgnored public var clipboardInputRepository: (@MainActor () -> SQLiteAssetRepository?)?
    @ObservationIgnored public internal(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let store: WorkflowPersistenceStore
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let ocrService: any TextRecognizing
    @ObservationIgnored public let imageConverter: ImageConversionService
    @ObservationIgnored public let zipService: SafeZipArchiveService
    @ObservationIgnored public var onDeviceAIService: any FlowOnDeviceAIProviding = FlowOnDeviceAIService()
    @ObservationIgnored public var translationService: any OfflineTranslationProviding = RoutedTranslationService()
    @ObservationIgnored public var captureOperatorProvider: (any CaptureFlowOperatorProviding)?
    @ObservationIgnored public var pluginStepExecutor: (
        @Sendable (String, String, [PluginFlowItem], [String: PluginSettingValue]) async throws -> [PluginFlowItem]
    )?
    @ObservationIgnored public var isMistShieldActive: @MainActor () -> Bool = { false } {
        didSet {
            isMistShieldEnabled = isMistShieldActive()
        }
    }
    @ObservationIgnored public var isSafeModeActive: @MainActor () -> Bool = { false }
    @ObservationIgnored public var currentClipboardTextProvider: (@MainActor () -> String?)?

    @ObservationIgnored public var onWritePasteboardText: @MainActor (String) -> Void
    @ObservationIgnored public var onAssetsProduced: @MainActor ([WeaveAsset]) -> Void
    @ObservationIgnored public var onWorkflowsChanged: @MainActor ([SerialWorkflowDefinition]) -> Void
    @ObservationIgnored public var onFolderWatchRulesChanged: @MainActor ([FlowFolderWatchRule]) -> Void = { _ in }
    @ObservationIgnored public var onCustomAutoRulesChanged: @MainActor ([CustomFlowRule]) -> Void = { _ in }
    @ObservationIgnored public var onExportedFilesPublished: @MainActor ([URL]) -> Void = { _ in }

    @ObservationIgnored var checkpointsByRunID: [UUID: WorkflowCheckpoint] = [:]
    @ObservationIgnored var checkpointOrder: [UUID] = []
    @ObservationIgnored var activeEngineTaskID: UUID?
    @ObservationIgnored var isExecutingRun = false
    @ObservationIgnored var cancelRequestedDuringLoad = false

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
        self.folderWatchRules = store.current.folderWatchRules
        self.customAutoRules = store.current.customAutoRules
        self.workspaceProfileBindings = store.current.workspaceProfileBindings
        self.externalExtensionPolicy = store.current.externalExtensionPolicy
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
        if let selectedStepID, let found = wf.findStep(id: selectedStepID) {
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

    /// Up to 3 workflows pinned as top-edge Island Drop-to-Flow slots (`FLOW-P1-08`, `FLOW-P2-05`).
    /// Honors active Workspace Profile overrides or per-workflow profile tags before falling back to global pins.
    public var pinnedIslandDropWorkflows: [SerialWorkflowDefinition] {
        if let profileID = activeWorkspaceProfileID, !profileID.isEmpty, profileID != "allRound" {
            if let explicit = workspaceProfileBindings[profileID], !explicit.islandDropWorkflowIDs.isEmpty {
                let resolved = explicit.islandDropWorkflowIDs.compactMap { id in
                    workflows.first(where: { $0.id == id })
                }
                if !resolved.isEmpty {
                    return Array(resolved.prefix(Self.maxPinnedIslandDropSlots))
                }
            }
            let tagged = orderedWorkflows.filter { $0.workspaceProfileIDs.contains(profileID) }
            if !tagged.isEmpty {
                let taggedPinned = tagged.filter(\.isPinnedToIslandDrop)
                let taggedRest = tagged.filter { !$0.isPinnedToIslandDrop }
                return Array((taggedPinned + taggedRest).prefix(Self.maxPinnedIslandDropSlots))
            }
        }
        return Array(workflows.filter(\.isPinnedToIslandDrop).prefix(Self.maxPinnedIslandDropSlots))
    }

    /// Up to 4 workflows exposed in the Menu Bar quick-run menu, adapting to active Workspace Profile (`FLOW-P2-05`).
    public var menuBarQuickWorkflows: [SerialWorkflowDefinition] {
        if let profileID = activeWorkspaceProfileID, !profileID.isEmpty, profileID != "allRound" {
            if let explicit = workspaceProfileBindings[profileID], !explicit.menuBarWorkflowIDs.isEmpty {
                let resolved = explicit.menuBarWorkflowIDs.compactMap { id in
                    workflows.first(where: { $0.id == id })
                }
                if !resolved.isEmpty {
                    return Array(resolved.prefix(4))
                }
            }
            let tagged = orderedWorkflows.filter { $0.workspaceProfileIDs.contains(profileID) }
            if !tagged.isEmpty {
                return Array(tagged.prefix(4))
            }
        }
        return Array(orderedWorkflows.prefix(4))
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

    public func stageAssets(_ ids: Set<UUID>, from scope: RetentionScope?) {
        stagedAssetIDs = ids
        stagedScope = scope
        scheduleStagedPreviewRefresh()
    }

    public func stageOrderedAssets(_ ids: [UUID], from scope: RetentionScope) {
        // Opening a selection from Desk starts a new input batch in Studio.
        stagedFileURLs = []
        stagedInlineText = nil
        stagedAssetIDs = Set(ids)
        stagedAssetOrder = ids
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
            let order = stagedAssetOrder?.filter { $0 != uuid }
            let scope = stagedScope
            stagedAssetIDs.remove(uuid)
            stagedAssetOrder = order
            stagedScope = scope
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

    /// Updates the observed Mist Shield mirror and clears or refreshes staged previews accordingly (`ADR-009`).
    public func setMistShieldEnabled(_ enabled: Bool) {
        let changed = isMistShieldEnabled != enabled
        isMistShieldEnabled = enabled
        if enabled {
            clearSensitiveSessionPreviews()
        } else if changed {
            scheduleStagedPreviewRefresh()
        }
    }

    /// Clears transient session text/output previews when Mist Shield activates (`ADR-006`).
    public func clearSensitiveSessionPreviews() {
        if isMistShieldActive() {
            isMistShieldEnabled = true
        }
        stagedInlineText = nil
        lastRunOutputs = []
        lastRunNotice = nil
        scheduleStagedPreviewRefresh()
    }

    /// Pulls the latest clipboard item into Flow Studio's explicit input strip (respects Mist Shield).
    @discardableResult
    public func stageLatestClipboardItem() async -> Bool {
        guard !(isMistShieldEnabled || isMistShieldActive()), let clipRepo = clipboardInputRepository?() else { return false }
        guard let latest = await WeaveBoundaryDiagnostics.runAsync(
            domain: .workflow,
            operation: "stage.queryLatestClipboard",
            { try await clipRepo.query(AssetQuery(scope: .clipboardHistory, limit: 1)) }
        )?.first else {
            return false
        }
        var next = stagedAssetIDs
        next.insert(latest.id)
        stageAssets(next, from: .clipboardHistory)
        return true
    }

    public func refreshStagedInputPreviewsNow() async {
        let assetIDs = stagedAssetIDs
        let orderedIDs = stagedAssetOrder
        let scopes = FlowPresetRunner.scopes(for: assetIDs, from: stagedScope)
        let files = stagedFileURLs
        let inlineText = stagedInlineText
        let deskRepo = repository
        let clipRepo = clipboardInputRepository?()
        let mist = isMistShieldEnabled || isMistShieldActive()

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
                let resolved = await WeaveBoundaryDiagnostics.runAsync(
                    domain: .workflow,
                    operation: "preview.resolveAssetInputs",
                    {
                        try await AssetPayloadReader.workflowInputs(
                            selection: assetIDs,
                            kind: nil,
                            limit: 100,
                            desk: deskRepo,
                            clipboard: clipRepo,
                            scopes: scopes,
                            orderedIDs: orderedIDs
                        )
                    }
                ) ?? []
                for input in resolved {
                    if Task.isCancelled { return built }
                    let asset = input.asset
                    var thumbData: Data? = nil
                    if asset.kind == .image, !mist,
                       let (raw, _) = await WeaveBoundaryDiagnostics.runAsync(
                        domain: .workflow,
                        operation: "preview.readAssetImageData",
                        { try await AssetPayloadReader.readData(for: asset, repository: input.repository) }
                       ) {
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
                let values = WeaveBoundaryDiagnostics.run(
                    domain: .workflow,
                    operation: "preview.statStagedFile",
                    suppressNotFound: true,
                    { try url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey]) }
                )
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

    func scheduleStagedPreviewRefresh() {
        stagedPreviewTask?.cancel()
        stagedPreviewTask = Task { @MainActor [weak self] in
            await self?.refreshStagedInputPreviewsNow()
        }
    }

    func syncSelectedStepAndValidation() {
        guard let wf = selectedWorkflow else {
            validationIssues = []
            selectedStepID = nil
            return
        }
        if let stepID = selectedStepID, wf.findStep(id: stepID) != nil {
            // keep current selection
        } else {
            selectedStepID = wf.steps.first?.id
        }
        validationIssues = WorkflowValidator.validate(
            wf,
            pluginSteps: availablePluginSteps,
            externalExtensionPolicy: externalExtensionPolicy
        )
    }

    func persistState() {
        WeaveBoundaryDiagnostics.run(domain: .workflow, operation: "persistence.saveWorkflows") {
            try store.save(
                PersistedWorkflowState(
                    workflows: workflows,
                    runHistory: runHistory,
                    folderWatchRules: folderWatchRules,
                    customAutoRules: customAutoRules,
                    workspaceProfileBindings: workspaceProfileBindings,
                    externalExtensionPolicy: externalExtensionPolicy
                )
            )
        }
    }
}
