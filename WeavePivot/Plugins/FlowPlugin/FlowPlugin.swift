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
            supportedSizes: [.wide2x1, .small1x1, .tall1x2, .canvas2x2],
            defaultSize: .wide2x1,
            placement: .both,
            supportsDormantLiveWing: false,
            preferredCompartmentWidth: 468,
            preferredCompartmentHeight: 204,
            order: 20
        )
    ]

    public let runner: FlowPresetRunner
    public let orchestrator: WorkflowOrchestrator

    private let stateLock = NSLock()
    private var _hostActions: FlowPluginHostActions
    private var cachedMenuItems: [PluginMenuBarItemDescriptor] = []
    private var cachedShortcuts: [PluginShortcutDescriptor] = []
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

    /// Refreshes lock-protected menu bar workflows & per-workflow dynamic shortcut descriptors (`ADR-022`, `ADR-023`).
    public func refreshMenuBarSnapshot() async {
        let (items, shortcuts): ([PluginMenuBarItemDescriptor], [PluginShortcutDescriptor]) = await MainActor.run {
            let ordered = orchestrator.orderedWorkflows
            let menu = Array(ordered.prefix(4)).enumerated().map { idx, wf in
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
            return (menu, sc)
        }
        stateLock.withLock {
            cachedMenuItems = items
            cachedShortcuts = shortcuts
        }
    }

    // MARK: - Live Settings Observer

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        await applySetting(key: key, value: value)
    }

    private func applyStoredSettings(from broker: (any PluginSettingsBroker)?) async {
        guard let broker else { return }
        let all = await broker.allValues()
        for (key, value) in all {
            await applySetting(key: key, value: value)
        }
    }

    private func applySetting(key: String, value: PluginSettingValue?) async {
        switch key {
        case "deskAutoRuleSuggestionsEnabled":
            let enabled = value?.boolValue ?? true
            stateLock.withLock { cachedAutoRuleSuggestionsEnabled = enabled }
            await hostActions.onAutoRuleSuggestionsChanged(enabled)
        case "flowDefaultStepTimeoutSeconds":
            if let raw = value?.stringValue, let secs = Int(raw), secs >= 5 {
                stateLock.withLock { cachedStepTimeoutSeconds = secs }
                await MainActor.run {
                    orchestrator.defaultStepTimeoutSeconds = Double(secs)
                }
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

    // MARK: - Quick Commands & Dynamic Per-Workflow Global Shortcuts (`FLOW-P1-10`)

    public func executeQuickCommand(commandID: String) async throws {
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
        let mist = stateLock.withLock { cachedMistEnabled }
        guard !mist, actionID.hasPrefix("builtin.flow.run."),
              let wfID = UUID(uuidString: String(actionID.dropFirst("builtin.flow.run.".count))) else {
            return
        }
        _ = await orchestrator.runWorkflow(id: wfID, allowClipboardFallback: true)
    }

    // MARK: - Desk Context Actions

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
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
        let enabled = stateLock.withLock { cachedAutoRuleSuggestionsEnabled }
        guard let rule = FlowRuleSuggestor.evaluate(newlyIngestedAssets: context.assets, enabled: enabled) else {
            return []
        }
        let localize = hostActions.localize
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
        let rawPreset = String(suggestion.id.dropFirst("flow.rule.".count))
        let preset = FlowPresetID(rawValue: rawPreset) ?? .captureExtractClean
        await hostActions.openFlowPreset(preset, Set(suggestion.assetIDs))
    }

    // MARK: - Menu Bar Execution

    public func executeMenuBarItem(itemID: String) async throws {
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
        // Respect Mist Shield (`ADR-009`, `P1-10`): never leak custom user workflow names when masked.
        if stateLock.withLock({ cachedMistEnabled }) {
            return JadeDeclarativeViewSnapshot(
                title: "island.widget.flowQuickRuns.title",
                subtitle: nil,
                iconName: "mistVeil",
                nodes: [
                    .emptyState(
                        id: "flow.widget.mistMasked",
                        iconName: "mistVeil",
                        title: "island.mist.title",
                        subtitle: nil
                    )
                ],
                revision: isCompartment ? 1000 : 1001
            )
        }
        let workflows = await MainActor.run { orchestrator.workflows }
        let limit: Int = if isCompartment {
            4
        } else {
            switch size {
            case .small1x1: 1
            case .wide2x1: 2
            case .tall1x2: 3
            case .canvas2x2: 4
            }
        }
        var nodes: [JadeDeclarativeNode] = []
        let slice = Array(workflows.prefix(limit))
        if slice.isEmpty {
            nodes.append(
                .emptyState(
                    id: "flow.widget.empty",
                    iconName: "flow",
                    title: "island.widget.flowQuickRuns.empty",
                    subtitle: nil
                )
            )
        } else {
            for wf in slice {
                nodes.append(
                    .actionButton(
                        id: "flow.run.\(wf.id.uuidString)",
                        title: wf.name,
                        iconName: wf.iconName,
                        actionID: "run:\(wf.id.uuidString)",
                        emphasis: .soft
                    )
                )
            }
        }
        if isCompartment {
            nodes.append(
                .actionButton(
                    id: "flow.openStudio",
                    title: "plugin.flow.cmd.openStudio",
                    iconName: "flow",
                    actionID: "openStudio",
                    emphasis: .primary
                )
            )
        }
        return JadeDeclarativeViewSnapshot(
            title: "island.widget.flowQuickRuns.title",
            subtitle: "\(workflows.count)",
            iconName: "flow",
            nodes: nodes,
            revision: UInt64(workflows.count + (isCompartment ? 100 : 1))
        )
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        guard !stateLock.withLock({ cachedMistEnabled }) else {
            return nil
        }
        if event.actionID == "openStudio" {
            await hostActions.openFlowStudio(nil, [])
            return nil
        }
        if event.actionID.hasPrefix("run:"),
           let id = UUID(uuidString: String(event.actionID.dropFirst(4))) {
            await hostActions.openFlowStudio(id, [])
            return nil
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
                    if case .mistShieldChanged(let enabled) = event {
                        self.stateLock.withLock { self.cachedMistEnabled = enabled }
                        if enabled {
                            await MainActor.run {
                                self.orchestrator.clearSensitiveSessionPreviews()
                            }
                        }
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
