import CoreGraphics
import Foundation
import ImageIO
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveMediaUI

/// Decoupled host navigation hooks injected by `App/` so `FlowPlugin` never imports AppKit shell views
/// or sibling plugins (`BKD-03`, `ADR-016`).
public struct FlowPluginHostActions: Sendable {
    public var openFlowStudio: @MainActor (UUID?, Set<UUID>) -> Void
    public var openFlowPreset: @MainActor (FlowPresetID, Set<UUID>) -> Void
    public var onAutoRuleSuggestionsChanged: @MainActor (Bool) -> Void
    public var localize: @Sendable (String) -> String

    public init(
        openFlowStudio: @escaping @MainActor (UUID?, Set<UUID>) -> Void = { _, _ in },
        openFlowPreset: @escaping @MainActor (FlowPresetID, Set<UUID>) -> Void = { _, _ in },
        onAutoRuleSuggestionsChanged: @escaping @MainActor (Bool) -> Void = { _ in },
        localize: @escaping @Sendable (String) -> String = { $0 }
    ) {
        self.openFlowStudio = openFlowStudio
        self.openFlowPreset = openFlowPreset
        self.onAutoRuleSuggestionsChanged = onAutoRuleSuggestionsChanged
        self.localize = localize
    }
}

/// V0.2–V1.0 Built-in Weave Flow Plugin (`FLOW-01`, `FLOW-02`, `ADR-016`, `ADR-022`).
/// Depends strictly on `WeavePluginKit` + `WeaveKernel/FlowEngine` + `WeaveServices`; zero dependency on sibling plugins.
/// Upgraded to full microkernel contracts: executable Flow steps, QuickCommands, Desk batch actions,
/// federated workflow search, context suggestions, menu bar quick-run workflows, live `PluginSettingsObserving`,
/// `weavepivot://` deep links, and redacted diagnostics.
public final class FlowPlugin: @unchecked Sendable,
    WeavePlugin,
    HubSidebarContributing,
    FlowStepExecuting,
    QuickCommandExecuting,
    ShortcutExecuting,
    DeskContextExecuting,
    WorkspaceSearchContributing,
    ContextSuggestionContributing,
    MenuBarContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DeepLinkContributing,
    DiagnosticContributing,
    IslandWidgetContributing
{
    public static let pluginID = BuiltInPluginID.flow

    public let manifest: PluginManifest
    public let sidebarItem = HubSidebarDescriptor(
        id: "flow",
        titleKey: "flow.sidebar.title",
        iconName: "flow",
        order: 8
    )
    public let flowSteps: [FlowStepDescriptor] = [
        FlowStepDescriptor(
            id: FlowPresetID.captureExtractClean.rawValue,
            titleKey: "flow.preset.captureOCR.title",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "ocr"
        ),
        FlowStepDescriptor(
            id: FlowPresetID.batchConvertImages.rawValue,
            titleKey: "flow.preset.batchConvert.title",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "convert"
        ),
        FlowStepDescriptor(
            id: FlowPresetID.bundleArchiveZip.rawValue,
            titleKey: "flow.preset.bundleZip.title",
            inputTypeIdentifiers: ["public.item"],
            outputTypeIdentifiers: ["public.zip-archive"],
            iconName: "archive"
        )
    ]
    public let quickCommands: [QuickCommandDescriptor] = [
        QuickCommandDescriptor(
            id: "flow.runCaptureOCR",
            titleKey: "flow.preset.captureOCR.title",
            iconSystemName: "ocr"
        ),
        QuickCommandDescriptor(
            id: "flow.openStudio",
            titleKey: "plugin.flow.cmd.openStudio",
            iconSystemName: "flow"
        )
    ]
    public let deskContextActions: [DeskContextActionDescriptor] = [
        DeskContextActionDescriptor(
            id: "flow.desk.bundleZip",
            titleKey: "plugin.flow.context.bundleZip",
            supportedTypeIdentifiers: ["public.item"],
            iconSystemName: "archive"
        )
    ]
    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: FlowPlugin.pluginID,
        titleKey: "flow.sidebar.title",
        iconName: "flow",
        order: 30,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 2,
                sections: [
                    PluginSettingSection(
                        id: "flow.automation",
                        titleKey: "settings.flow.section",
                        fields: [
                            PluginSettingField(
                                id: "deskAutoRuleSuggestionsEnabled",
                                titleKey: "settings.desk.autoRuleSuggestions",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "flowDefaultStepTimeoutSeconds",
                                titleKey: "plugin.flow.settings.stepTimeout",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "15", titleKey: "plugin.flow.settings.timeout15s"),
                                        PluginSettingOption(id: "30", titleKey: "plugin.flow.settings.timeout30s"),
                                        PluginSettingOption(id: "60", titleKey: "plugin.flow.settings.timeout60s")
                                    ],
                                    defaultOptionID: "30"
                                )
                            )
                        ]
                    ),
                    PluginSettingSection(
                        id: "flow.intelligence",
                        titleKey: "settings.clipboard.ai.section",
                        fields: [
                            PluginSettingField(
                                id: "flowOnDeviceAIEnabled",
                                titleKey: "settings.clipboard.ai.enabled",
                                control: .toggle(defaultValue: true)
                            )
                        ]
                    )
                ]
            )
        )
    )
    public let supportedDeepLinkActions = ["open", "run", "preset"]
    public let mistSafeDeepLinkActions: Set<String> = ["open", "preset"]
    public let islandWidgets: [IslandWidgetDescriptor] = [
        IslandWidgetDescriptor(
            id: "builtin.flow.quickRuns",
            pluginID: FlowPlugin.pluginID,
            displayNameKey: "island.widget.flowQuickRuns.title",
            iconName: "flow",
            supportedSizes: [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            defaultSize: .wide2x1,
            placement: .both,
            supportsDormantLiveWing: false,
            preferredCompartmentWidth: 584,
            preferredCompartmentHeight: 268,
            order: 20
        )
    ]

    public let runner: FlowPresetRunner
    public let orchestrator: WorkflowOrchestrator

    private let stateLock = NSLock()
    private var _hostActions: FlowPluginHostActions
    private var cachedMenuItems: [PluginMenuBarItemDescriptor] = []
    private var cachedShortcuts: [PluginShortcutDescriptor] = []
    private var cachedCustomAutoRules: [CustomFlowRule] = []
    private var cachedWorkflowSnapshots: [SerialWorkflowDefinition] = []
    private var cachedAutoRuleSuggestionsEnabled: Bool = true
    private var cachedStepTimeoutSeconds: Int = 30
    private var cachedMistEnabled: Bool = false
    private var _activeContext: PluginContext?
    private var _eventStreamTask: Task<Void, Never>?

    public var hostActions: FlowPluginHostActions {
        get { stateLock.withLock { _hostActions } }
        set { stateLock.withLock { _hostActions = newValue } }
    }

    public var supportsMenuBarPin: Bool { true }

    public var pinnedMenuBarItems: [PluginMenuBarItemDescriptor] {
        [PluginMenuBarItemDescriptor(id: "flow.openStudio", pluginID: Self.pluginID, titleKey: "plugin.flow.cmd.openStudio", order: 0)]
    }

    public var menuBarItems: [PluginMenuBarItemDescriptor] {
        stateLock.withLock {
            cachedMistEnabled ? [] : cachedMenuItems
        }
    }

    public var shortcutDescriptors: [PluginShortcutDescriptor] {
        stateLock.withLock { cachedShortcuts }
    }

    public init(
        runner: FlowPresetRunner,
        orchestrator: WorkflowOrchestrator,
        hostActions: FlowPluginHostActions = FlowPluginHostActions()
    ) {
        self.runner = runner
        self.orchestrator = orchestrator
        self._hostActions = hostActions
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "flow.sidebar.title",
            summaryKey: "plugin.summary.flow",
            iconName: "flow",
            category: .automation,
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.assetStoreReadWrite, .localVision, .pasteboardWrite],
            activationEvents: [.onCommand("flow.runCaptureOCR"), .onAssetType("public.item")],
            canDisable: true
        )
    }

    deinit {
        let task = stateLock.withLock { () -> Task<Void, Never>? in
            let current = _eventStreamTask
            _eventStreamTask = nil
            return current
        }
        task?.cancel()
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.assetStoreReadWrite),
              context.hasCapability(.localVision) else {
            return
        }
        stateLock.withLock { _activeContext = context }
        let initialMist = await MainActor.run {
            let active = orchestrator.isMistShieldActive()
            orchestrator.setMistShieldEnabled(active)
            return active
        }
        stateLock.withLock { cachedMistEnabled = initialMist }
        await applyStoredSettings(from: context.services?.settings)
        await MainActor.run {
            runner.observeTasks()
        }
        await refreshMenuBarSnapshot()
        startEventObservation(from: context.services?.eventBus)
    }

    public func deactivate() async {
        let previousTask = stateLock.withLock { () -> Task<Void, Never>? in
            let task = _eventStreamTask
            _eventStreamTask = nil
            _activeContext = nil
            cachedMenuItems = []
            cachedShortcuts = []
            return task
        }
        previousTask?.cancel()
        await MainActor.run {
            runner.stopObservingTasks()
        }
    }

    public var isActivated: Bool { stateLock.withLock { _activeContext != nil } }

    /// Refreshes lock-protected menu bar workflows & per-workflow dynamic shortcut descriptors (`ADR-022`, `ADR-023`, `FLOW-P2-05`).
    public func refreshMenuBarSnapshot() async {
        let (items, shortcuts, customRules, allWorkflows): (
            [PluginMenuBarItemDescriptor],
            [PluginShortcutDescriptor],
            [CustomFlowRule],
            [SerialWorkflowDefinition]
        ) = await MainActor.run {
            let ordered = orchestrator.orderedWorkflows
            let menuWorkflows = orchestrator.menuBarQuickWorkflows
            let menu = menuWorkflows.enumerated().map { idx, wf in
                PluginMenuBarItemDescriptor(
                    id: "flow.run.\(wf.id.uuidString)",
                    pluginID: Self.pluginID,
                    titleKey: wf.name,
                    order: 10 + idx
                )
            }
            let sc = ordered.map { wf in
                PluginShortcutDescriptor(
                    id: wf.shortcutActionID,
                    ownerPluginID: Self.pluginID,
                    titleKey: wf.name,
                    scope: .global,
                    defaultKeyCode: nil,
                    defaultModifiersRawValue: nil
                )
            }
            return (menu, sc, orchestrator.customAutoRules, orchestrator.workflows)
        }
        stateLock.withLock {
            cachedMenuItems = items
            cachedShortcuts = shortcuts
            cachedCustomAutoRules = customRules
            cachedWorkflowSnapshots = allWorkflows
        }
    }

    // MARK: - Live Settings Observer

    private static let defaultStepTimeoutSeconds: Int = 30
    private static let managedSettingKeys: [String] = [
        "deskAutoRuleSuggestionsEnabled",
        "flowOnDeviceAIEnabled",
        "flowDefaultStepTimeoutSeconds"
    ]

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        await applySetting(key: key, value: value)
    }

    private func applyStoredSettings(from broker: (any PluginSettingsBroker)?) async {
        guard let broker else { return }
        let all = await broker.allValues()
        for key in Self.managedSettingKeys {
            await applySetting(key: key, value: all[key])
        }
    }

    private func applySetting(key: String, value: PluginSettingValue?) async {
        switch key {
        case "deskAutoRuleSuggestionsEnabled":
            let enabled = value?.boolValue ?? true
            stateLock.withLock { cachedAutoRuleSuggestionsEnabled = enabled }
            await hostActions.onAutoRuleSuggestionsChanged(enabled)
        case "flowOnDeviceAIEnabled":
            let enabled = value?.boolValue ?? true
            await MainActor.run {
                orchestrator.onDeviceAIEnabled = enabled
            }
        case "flowDefaultStepTimeoutSeconds":
            let secs: Int
            if let raw = value?.stringValue, let parsed = Int(raw), parsed >= 5 {
                secs = parsed
            } else {
                secs = Self.defaultStepTimeoutSeconds
            }
            stateLock.withLock { cachedStepTimeoutSeconds = secs }
            await MainActor.run {
                orchestrator.defaultStepTimeoutSeconds = Double(secs)
            }
        default:
            break
        }
    }

    // MARK: - Executable Flow Steps

    public func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        guard !inputs.isEmpty else { return [] }
        switch stepID {
        case FlowPresetID.captureExtractClean.rawValue:
            var outputs: [PluginFlowItem] = []
            for item in inputs {
                let payloadData = (try? item.readPayloadData()) ?? item.data
                if item.kind == .image,
                   let source = CGImageSourceCreateWithData(payloadData as CFData, nil),
                   let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                    let recognized = try await runner.ocrService.recognizeText(
                        in: cgImage,
                        languages: ["zh-Hans", "en-US"]
                    )
                    let cleaned = OCRTextCleaner.clean(recognized)
                    let finalText = cleaned.isEmpty ? recognized : cleaned
                    outputs.append(
                        PluginFlowItem(
                            kind: .text,
                            data: Data(finalText.utf8),
                            text: finalText,
                            stem: "\(item.stem)-ocr",
                            fileExtension: "txt"
                        )
                    )
                } else if let text = item.text ?? (item.kind == .text ? String(data: payloadData, encoding: .utf8) : nil), !text.isEmpty {
                    let cleaned = OCRTextCleaner.clean(text)
                    outputs.append(
                        PluginFlowItem(
                            kind: .text,
                            data: Data(cleaned.utf8),
                            text: cleaned,
                            stem: "\(item.stem)-cleaned",
                            fileExtension: "txt"
                        )
                    )
                }
            }
            return outputs

        case FlowPresetID.batchConvertImages.rawValue:
            let fmt = ImageOutputFormat(rawValue: parameters["format"]?.stringValue ?? "jpeg") ?? .jpeg
            let quality = Double(parameters["quality"]?.stringValue ?? "0.85") ?? 0.85
            let options = ImageConversionOptions(format: fmt, compressionQuality: quality)
            var outputs: [PluginFlowItem] = []
            for item in inputs where item.kind == .image {
                let imageData = try item.readPayloadData()
                let converted = try runner.imageConverter.convert(
                    imageData: imageData,
                    sourceName: item.stem,
                    options: options
                )
                outputs.append(
                    PluginFlowItem(
                        kind: .image,
                        data: converted.data,
                        stem: item.stem,
                        fileExtension: converted.format.fileExtension
                    )
                )
            }
            return outputs

        case FlowPresetID.bundleArchiveZip.rawValue:
            var entries: [ArchiveInputEntry] = []
            entries.reserveCapacity(inputs.count)
            for (idx, item) in inputs.enumerated() {
                let ext = item.fileExtension.isEmpty ? "dat" : item.fileExtension
                let name = "\(item.stem.isEmpty ? "item-\(idx + 1)" : item.stem).\(ext)"
                let payloadData = try item.readPayloadData()
                entries.append(ArchiveInputEntry(relativePath: name, data: payloadData))
            }
            let zipData = try runner.zipService.createArchive(entries: entries)
            let base = parameters["archiveName"]?.stringValue ?? "WeavePivot-Bundle"
            return [PluginFlowItem(kind: .file, data: zipData, stem: base, fileExtension: "zip")]

        default:
            return inputs
        }
    }

    private func isMistShieldCurrentlyActive() async -> Bool {
        if stateLock.withLock({ cachedMistEnabled }) {
            return true
        }
        return await MainActor.run {
            orchestrator.isMistShieldEnabled || orchestrator.isMistShieldActive()
        }
    }

    // MARK: - Quick Commands & Dynamic Per-Workflow Global Shortcuts (`FLOW-P1-10`)

    public func executeQuickCommand(commandID: String) async throws {
        guard !(await isMistShieldCurrentlyActive()) else { return }
        switch commandID {
        case "flow.runCaptureOCR":
            _ = await runner.runCaptureOCRPreset()
        case "flow.openStudio":
            await hostActions.openFlowStudio(nil, [])
        default:
            break
        }
    }

    public func executeShortcut(actionID: String) async throws {
        guard !(await isMistShieldCurrentlyActive()), actionID.hasPrefix("builtin.flow.run."),
              let wfID = UUID(uuidString: String(actionID.dropFirst("builtin.flow.run.".count))) else {
            return
        }
        _ = await orchestrator.runWorkflow(id: wfID, allowClipboardFallback: true)
    }

    // MARK: - Desk Context Actions

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        guard !(await isMistShieldCurrentlyActive()) else { return }
        let ids = Set(assets.map(\.id))
        guard !ids.isEmpty else { return }
        switch actionID {
        case "flow.desk.bundleZip":
            await MainActor.run { runner.stageAssets(ids) }
            _ = await runner.runBundleZipPreset(explicitAssetIDs: Array(ids))
        default:
            break
        }
    }

    // MARK: - Federated Workspace Search

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        // Respect Mist Shield (`ADR-009`): do not leak custom user workflow names when masked.
        guard !mistEnabled else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lower = trimmed.lowercased()
        let workflows = await MainActor.run { orchestrator.workflows }
        return workflows.compactMap { wf -> PluginSearchResult? in
            guard wf.name.lowercased().contains(lower) || "flow workflow 织流".contains(lower) else {
                return nil
            }
            return PluginSearchResult(
                id: "flow.wf.\(wf.id.uuidString)",
                pluginID: Self.pluginID,
                title: wf.name,
                subtitle: "\(wf.steps.count)",
                iconName: wf.iconName,
                categoryLabel: hostActions.localize("flow.sidebar.title"),
                score: wf.name.lowercased().contains(lower) ? 0.90 : 0.72
            )
        }
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        let wfID = UUID(uuidString: String(result.id.dropFirst("flow.wf.".count)))
        await hostActions.openFlowStudio(wfID, [])
    }

    // MARK: - Context Suggestions (Toolbox -> Flow handoff)

    public func evaluateContextSuggestions(for context: PluginSuggestionContext) -> [PluginContextSuggestion] {
        guard context.surface == .toolbox, !context.mistEnabled else { return [] }
        let (enabled, customRules, workflows) = stateLock.withLock {
            (cachedAutoRuleSuggestionsEnabled, cachedCustomAutoRules, cachedWorkflowSnapshots)
        }
        guard let rule = FlowRuleSuggestor.evaluate(
            newlyIngestedAssets: context.assets,
            enabled: enabled,
            customRules: customRules,
            workflows: workflows
        ) else {
            return []
        }
        let localize = hostActions.localize
        if let targetWorkflowID = rule.targetWorkflowID {
            let wfIcon = workflows.first(where: { $0.id == targetWorkflowID })?.iconName ?? "flow"
            return [
                PluginContextSuggestion(
                    id: "flow.customRule.\(targetWorkflowID.uuidString)",
                    pluginID: Self.pluginID,
                    title: rule.customTitle ?? localize(rule.titleKey),
                    actionTitle: localize(rule.actionTitleKey),
                    iconName: wfIcon,
                    confidence: 0.78,
                    assetIDs: rule.assetIDs
                )
            ]
        }
        return [
            PluginContextSuggestion(
                id: "flow.rule.\(rule.targetPreset.rawValue)",
                pluginID: Self.pluginID,
                title: localize(rule.titleKey),
                actionTitle: localize(rule.actionTitleKey),
                iconName: rule.targetRecipe.iconName,
                confidence: 0.65,
                assetIDs: rule.assetIDs
            )
        ]
    }

    public func executeContextSuggestion(_ suggestion: PluginContextSuggestion) async throws {
        if suggestion.id.hasPrefix("flow.customRule."),
           let wfID = UUID(uuidString: String(suggestion.id.dropFirst("flow.customRule.".count))) {
            await hostActions.openFlowStudio(wfID, Set(suggestion.assetIDs))
            return
        }
        let rawPreset = String(suggestion.id.dropFirst("flow.rule.".count))
        let preset = FlowPresetID(rawValue: rawPreset) ?? .captureExtractClean
        await hostActions.openFlowPreset(preset, Set(suggestion.assetIDs))
    }

    // MARK: - Menu Bar Execution

    public func executeMenuBarItem(itemID: String) async throws {
        guard !(await isMistShieldCurrentlyActive()) else { return }
        if itemID == "flow.openStudio" {
            await hostActions.openFlowStudio(nil, [])
            return
        }
        guard itemID.hasPrefix("flow.run."),
              let wfID = UUID(uuidString: String(itemID.dropFirst("flow.run.".count))) else {
            return
        }
        _ = await orchestrator.runWorkflow(id: wfID, allowClipboardFallback: true)
    }

    // MARK: - Deep Links

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        switch request.action {
        case "open":
            let wfID = request.parameters["workflow"].flatMap(UUID.init(uuidString:))
            await hostActions.openFlowStudio(wfID, [])
            return PluginDeepLinkResponse(succeeded: true, message: nil)

        case "run":
            let targetParam = request.parameters["workflow"] ?? ""
            let matchedID: UUID? = await MainActor.run {
                if let uuid = UUID(uuidString: targetParam) {
                    return orchestrator.workflows.first(where: { $0.id == uuid })?.id
                }
                return orchestrator.workflows.first(where: {
                    $0.name.caseInsensitiveCompare(targetParam) == .orderedSame
                })?.id ?? orchestrator.selectedWorkflowID
            }
            guard let matchedID else {
                return PluginDeepLinkResponse(succeeded: false, message: "workflow_not_found")
            }
            let inlineText = request.parameters["text"] ?? request.parameters["payload"]
            let outputs = await orchestrator.runWorkflow(
                id: matchedID,
                inlineText: (inlineText?.isEmpty == false) ? inlineText : nil,
                allowClipboardFallback: true
            )
            return PluginDeepLinkResponse(succeeded: true, message: "outputs:\(outputs.count)")

        case "preset":
            guard let raw = request.parameters["id"], let preset = FlowPresetID(rawValue: raw) else {
                return PluginDeepLinkResponse(succeeded: false, message: "invalid_preset")
            }
            await hostActions.openFlowPreset(preset, [])
            return PluginDeepLinkResponse(succeeded: true, message: preset.rawValue)

        default:
            throw PluginDeepLinkError.unsupportedAction(pluginID: Self.pluginID, action: request.action)
        }
    }

    // MARK: - Redacted Diagnostics

    public func diagnosticMetrics() async -> [String: String] {
        let autoEnabled = stateLock.withLock { cachedAutoRuleSuggestionsEnabled }
        let timeout = stateLock.withLock { cachedStepTimeoutSeconds }
        return await MainActor.run {
            [
                "workflowCount": "\(orchestrator.workflows.count)",
                "runHistoryCount": "\(orchestrator.runHistory.count)",
                "activePluginStepCount": "\(orchestrator.availablePluginSteps.count)",
                "folderWatchRuleCount": "\(orchestrator.folderWatchRules.count)",
                "customAutoRuleCount": "\(orchestrator.customAutoRules.count)",
                "onDeviceAIEnabled": orchestrator.onDeviceAIEnabled ? "true" : "false",
                "autoRuleSuggestionsEnabled": autoEnabled ? "true" : "false",
                "defaultStepTimeoutSeconds": "\(timeout)"
            ]
        }
    }

    // MARK: - Weave Island Modular Plugin Widget (`ADR-025`)

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: .live,
            isCompartment: isCompartment,
            fieldValues: fieldValues
        )
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let deckLayout: JadeFlowDeckLayout = if isCompartment {
            .compartment
        } else {
            switch size {
            case .small1x1: .compact1x1
            case .wide2x1: .wide2x1
            case .tall1x2: .tall1x2
            case .canvas2x2: .canvas2x2
            }
        }

        // In `.preview` mode, always render static sample preview items so user workflows never leak (`ADR-009`).
        if mode == .preview {
            let previewItems = Self.previewDeckItems()
            let previewLastRun = JadeFlowDeckLastRun(
                workflowName: "island.widget.flowQuickRuns.preview.ocr",
                state: .succeeded,
                durationLabel: "0.6s"
            )
            let model = JadeFlowDeckModel(
                layout: deckLayout,
                status: .active,
                title: "island.widget.flowQuickRuns.title",
                items: previewItems,
                totalCount: previewItems.count,
                runningWorkflowName: nil,
                lastRunSummary: previewLastRun,
                openStudioActionID: "openStudio",
                isPreviewMode: true
            )
            let revision = UInt64(previewItems.count * 31 + (isCompartment ? 100 : 1))
            return JadeDeclarativeViewSnapshot(
                title: "island.widget.flowQuickRuns.title",
                subtitle: "\(previewItems.count)",
                iconName: "flow",
                nodes: [.flowDeck(id: "flow.deck.\(deckLayout.rawValue)", model: model)],
                revision: revision
            )
        }

        // Respect Mist Shield (`ADR-009`, `P1-10`): never leak custom user workflow names when masked;
        // emit `.flowDeck(status: .mistRedacted)` so the horological Jacquard Mist Shutter locks cleanly.
        if await isMistShieldCurrentlyActive() {
            let redactedModel = JadeFlowDeckModel(
                layout: deckLayout,
                status: .mistRedacted,
                title: "island.widget.flowQuickRuns.title",
                items: [],
                totalCount: 0,
                openStudioActionID: "openStudio",
                isPreviewMode: false
            )
            return JadeDeclarativeViewSnapshot(
                title: "island.widget.flowQuickRuns.title",
                subtitle: nil,
                iconName: "mistVeil",
                nodes: [.flowDeck(id: "flow.deck.\(deckLayout.rawValue).mist", model: redactedModel)],
                revision: isCompartment ? 1000 : 1001
            )
        }

        let livePayload: (
            items: [JadeFlowDeckItem],
            totalCount: Int,
            runningName: String?,
            activeWorkflowID: String?,
            activeStepIndex: Int?,
            activeStepTotal: Int?,
            activeStepIcons: [String]?,
            lastRunSummary: JadeFlowDeckLastRun?,
            completionCounter: Int
        ) = await MainActor.run {
            let sortedWorkflows = orchestrator.workflows.sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                if lhs.isPinnedToIslandDrop != rhs.isPinnedToIslandDrop { return lhs.isPinnedToIslandDrop }
                return lhs.updatedAt > rhs.updatedAt
            }
            let activeRun = orchestrator.activeRun
            let latestRunByWorkflowID: [UUID: WorkflowRunRecord] = {
                var map: [UUID: WorkflowRunRecord] = [:]
                for record in orchestrator.runHistory {
                    if map[record.workflowID] == nil {
                        map[record.workflowID] = record
                    }
                }
                return map
            }()

            let items: [JadeFlowDeckItem] = sortedWorkflows.map { wf in
                let enabledSteps = wf.steps.filter(\.isEnabled)
                let stepIcons = enabledSteps.prefix(4).map { $0.kind.template.iconName }
                let isThisRunning = activeRun?.workflowID == wf.id && activeRun?.state == .running
                let latestRecord = latestRunByWorkflowID[wf.id]
                let state: JadeFlowRunState? = if isThisRunning {
                    .running
                } else if let latestRecord {
                    Self.flowRunState(from: latestRecord.state)
                } else {
                    nil
                }
                let durationLabel: String? = if isThisRunning {
                    nil
                } else if let latestRecord, latestRecord.durationSeconds > 0 {
                    Self.formatRunDuration(latestRecord.durationSeconds)
                } else {
                    nil
                }
                return JadeFlowDeckItem(
                    id: wf.id.uuidString,
                    name: wf.name,
                    iconName: wf.iconName,
                    stepCount: enabledSteps.count,
                    stepIconNames: stepIcons,
                    isPinned: wf.isPinned,
                    isPinnedToIslandDrop: wf.isPinnedToIslandDrop,
                    lastRunState: state,
                    lastRunDurationLabel: durationLabel,
                    actionID: "run:\(wf.id.uuidString)"
                )
            }

            let isRunning = activeRun?.state == .running
            let runningName = isRunning ? activeRun?.workflowName : nil
            let activeWorkflowID = isRunning ? activeRun?.workflowID.uuidString : nil
            let activeWorkflowDef = isRunning
                ? sortedWorkflows.first(where: { $0.id == activeRun?.workflowID })
                : nil
            let activeEnabledSteps = activeWorkflowDef?.steps.filter(\.isEnabled) ?? []
            let activeStepTotal: Int? = isRunning
                ? max(1, max(activeEnabledSteps.count, activeRun?.stepRecords.count ?? 0))
                : nil
            let activeStepIndex: Int? = {
                guard isRunning, let activeRun, let total = activeStepTotal else { return nil }
                if let runningStep = activeRun.stepRecords.last(where: { $0.state == .running }) {
                    return min(max(0, runningStep.stepIndex), total - 1)
                }
                let completedCount = activeRun.stepRecords.filter { $0.state == .succeeded }.count
                return min(completedCount, total - 1)
            }()
            let activeStepIcons: [String]? = isRunning
                ? activeEnabledSteps.prefix(5).map { $0.kind.template.iconName }
                : nil
            let lastRunSummary: JadeFlowDeckLastRun? = orchestrator.runHistory.first.map { latest in
                JadeFlowDeckLastRun(
                    workflowName: latest.workflowName,
                    state: Self.flowRunState(from: latest.state),
                    durationLabel: latest.durationSeconds > 0 ? Self.formatRunDuration(latest.durationSeconds) : nil
                )
            }
            return (
                items,
                sortedWorkflows.count,
                runningName,
                activeWorkflowID,
                activeStepIndex,
                activeStepTotal,
                activeStepIcons,
                lastRunSummary,
                orchestrator.lastRunCompletionCounter
            )
        }

        let items = livePayload.items
        let totalCount = livePayload.totalCount
        let runningName = livePayload.runningName
        let lastRunSummary = livePayload.lastRunSummary

        let model = JadeFlowDeckModel(
            layout: deckLayout,
            status: items.isEmpty ? .empty : .active,
            title: "island.widget.flowQuickRuns.title",
            items: items,
            totalCount: totalCount,
            runningWorkflowName: runningName,
            lastRunSummary: lastRunSummary,
            openStudioActionID: "openStudio",
            isPreviewMode: false,
            activeWorkflowID: livePayload.activeWorkflowID,
            activeStepIndex: livePayload.activeStepIndex,
            activeStepTotal: livePayload.activeStepTotal,
            activeStepIcons: livePayload.activeStepIcons,
            cancelRunActionID: runningName != nil ? "cancelRun" : nil
        )

        let revision = UInt64(
            totalCount * 31
                + livePayload.completionCounter * 7
                + (runningName != nil ? 3 : 0)
                + (livePayload.activeStepIndex ?? 0) * 13
                + (isCompartment ? 100 : 1)
        )
        return JadeDeclarativeViewSnapshot(
            title: "island.widget.flowQuickRuns.title",
            subtitle: "\(totalCount)",
            iconName: "flow",
            nodes: [.flowDeck(id: "flow.deck.\(deckLayout.rawValue)", model: model)],
            revision: revision
        )
    }

    private static func flowRunState(from state: TaskState) -> JadeFlowRunState {
        switch state {
        case .queued, .running: .running
        case .succeeded: .succeeded
        case .failed: .failed
        case .cancelled: .cancelled
        }
    }

    private static func formatRunDuration(_ seconds: Double) -> String {
        let clamped = max(0.1, seconds)
        if clamped < 60 {
            return String(format: "%.1fs", clamped)
        }
        let mins = Int(clamped) / 60
        let rem = Int(clamped) % 60
        return "\(mins)m\(rem)s"
    }

    private static func previewDeckItems() -> [JadeFlowDeckItem] {
        [
            JadeFlowDeckItem(
                id: "preview-1",
                name: "island.widget.flowQuickRuns.preview.ocr",
                iconName: "ocr",
                stepCount: 3,
                stepIconNames: ["ocr", "textClean", "export"],
                isPinned: true,
                lastRunState: .succeeded,
                lastRunDurationLabel: "0.6s",
                actionID: "run:preview-1"
            ),
            JadeFlowDeckItem(
                id: "preview-2",
                name: "island.widget.flowQuickRuns.preview.image",
                iconName: "convert",
                stepCount: 2,
                stepIconNames: ["convert", "export"],
                isPinned: false,
                lastRunState: .succeeded,
                lastRunDurationLabel: "1.1s",
                actionID: "run:preview-2"
            ),
            JadeFlowDeckItem(
                id: "preview-3",
                name: "island.widget.flowQuickRuns.preview.archive",
                iconName: "archive",
                stepCount: 3,
                stepIconNames: ["batchRename", "archive", "export"],
                isPinned: false,
                actionID: "run:preview-3"
            ),
            JadeFlowDeckItem(
                id: "preview-4",
                name: "island.widget.flowQuickRuns.preview.cleanText",
                iconName: "textClean",
                stepCount: 3,
                stepIconNames: ["textClean", "aiSpark", "export"],
                isPinned: false,
                actionID: "run:preview-4"
            )
        ]
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        guard !(await isMistShieldCurrentlyActive()) else {
            return nil
        }
        if event.actionID == "openStudio" {
            await hostActions.openFlowStudio(nil, [])
            return nil
        }
        if event.actionID == "cancelRun" {
            await orchestrator.cancelActiveRun()
            await refreshMenuBarSnapshot()
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                mode: .live,
                isCompartment: isCompartment,
                fieldValues: [:]
            )
        }
        if event.actionID.hasPrefix("run:"),
           let id = UUID(uuidString: String(event.actionID.dropFirst(4))) {
            _ = await orchestrator.runWorkflow(id: id, allowClipboardFallback: true)
            await refreshMenuBarSnapshot()
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                mode: .live,
                isCompartment: isCompartment,
                fieldValues: [:]
            )
        }
        return nil
    }

    // MARK: - Kernel Event Observation

    private func startEventObservation(from bus: (any PluginEventSubscribing)?) {
        let nextTask: Task<Void, Never>? = bus.map { bus in
            let stream = bus.events()
            return Task { [weak self] in
                for await event in stream {
                    guard !Task.isCancelled, let self else { break }
                    switch event {
                    case .mistShieldChanged(let enabled):
                        self.stateLock.withLock { self.cachedMistEnabled = enabled }
                        await MainActor.run {
                            self.orchestrator.setMistShieldEnabled(enabled)
                        }
                    case .workspaceProfileChanged(let profileID):
                        await MainActor.run {
                            self.orchestrator.setActiveWorkspaceProfile(profileID)
                        }
                        await self.refreshMenuBarSnapshot()
                    default:
                        break
                    }
                }
            }
        }
        let previousTask = stateLock.withLock { () -> Task<Void, Never>? in
            let previous = _eventStreamTask
            _eventStreamTask = nextTask
            return previous
        }
        previousTask?.cancel()
    }
}
