import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

public enum FlowWorkspaceMode: String, CaseIterable, Hashable, Sendable {
    case presets
    case studio
}

/// Lightweight profile option passed from host `App/` into `FlowHubView` (`FLOW-P2-05`).
public struct FlowWorkspaceProfileOption: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// Identifies a nested branch insertion target for the Operator Picker (`FLOW-P2-01`, `FLOW-P2-02`).
struct FlowBranchInsertTarget: Equatable {
    let parentStepID: UUID
    let lane: WorkflowBranchLane
}

/// Refactored 3-column Weave Flow Studio (`ADR-023`, `FLOW-P1-05`, `FLOW-P1-06`):
/// - Leading (`15.6%`): My Flows (pinned/island-drop indicators, context actions) + collapsible Flow Recipes + `.weaveflow` import
/// - Center (`.infinity`): Explicit Input Node (drop/clipboard/Desk picker + live filmstrip) -> Drag-reorderable Step Chain with flow badges -> Delivery Card
/// - Trailing (`26.4%`): Parameters Inspector (with rich controls & token chips) / Live Outputs (copy/pin/drag-out) & Step Trace
public struct FlowHubView: View {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.jadeWarmTabActivity) var warmTabActivity
    @Namespace var workflowListNamespace

    @Bindable var orchestrator: WorkflowOrchestrator
    let searchQuery: String
    let activePluginIDs: Set<String>
    let localize: (String) -> String
    let onCopyText: @MainActor (String) -> Void
    let onCopyImage: (@MainActor (Data) -> Void)?
    let onPinImage: (@MainActor (Data) -> Void)?
    let onPickDeskAssets: (@MainActor () -> [WeaveAsset])?
    let onOpenShortcutSettings: (@MainActor () -> Void)?
    let shortcutDisplayForWorkflow: (@MainActor (UUID) -> String?)?
    let onShowToast: (@MainActor (String, Bool) -> Void)?
    let onOpenDeskRun: (@MainActor (UUID) -> Void)?
    let onPlayAcousticCue: (@MainActor (JadeAcousticCue) -> Void)?
    let workspaceProfileOptions: [FlowWorkspaceProfileOption]
    let disabledPluginIDs: Set<String>
    let pluginCapabilitiesByID: [String: [PluginCapability]]
    let onOpenPluginSettings: (@MainActor () -> Void)?

    @State var inspectorTab: Int = 0
    @State var recipesExpanded: Bool = true
    @State var automationDockExpanded: Bool = false
    @State var automationDockTab: Int = 0
    @State var showingOperatorPicker: Bool = false
    @State var operatorInsertIndex: Int? = nil
    @State var branchInsertTarget: FlowBranchInsertTarget? = nil
    @State var operatorSearch: String = ""
    @State var operatorCategoryFilter: FlowOperatorCategory? = nil
    @State var showingDeskPicker: Bool = false
    @State var showingPromptToFlow: Bool = false
    @State var promptToFlowInput: String = ""
    @State var promptCompilationResult: FlowPromptCompilationResult? = nil
    @State var isCompilingPrompt: Bool = false
    @State var showingAddExternalCommand: Bool = false
    @State var draftExternalLabel: String = ""
    @State var draftExternalPath: String = ""
    @State var draftExternalArgs: String = ""
    @State var draftExternalToolName: String = ""
    @State var draftExternalModeIndex: Int = 0
    @State var isDropHoveringInput: Bool = false
    @State var dropTargetedStepID: UUID? = nil
    @State var copiedOutputID: UUID? = nil
    @State var stepFailureShakeTokens: [UUID: CGFloat] = [:]
    @State var lastObservedStepStates: [UUID: TaskState] = [:]
    @State var cascadeWave = JadeSimpleCascadeWave()
    @State var operatorPickerWave = JadeSimpleCascadeWave()
    @State var secondaryContentMounted: Bool = false

    /// Defers heavy secondary panes (recipes list + inspector body + automation dock) by a single
    /// RunLoop turn when hosted inside `JadeWarmTabDeck`, splitting cold mount across Frame 0 and
    /// Frame 1 with zero layout shift while keeping standalone/test hosts 100% synchronous.
    var isSecondaryContentReady: Bool {
        secondaryContentMounted || warmTabActivity == nil
    }

    public init(
        orchestrator: WorkflowOrchestrator,
        searchQuery: String = "",
        activePluginIDs: Set<String> = [],
        disabledPluginIDs: Set<String> = [],
        pluginCapabilitiesByID: [String: [PluginCapability]] = [:],
        localize: @escaping (String) -> String,
        onCopyText: @escaping @MainActor (String) -> Void = { _ in },
        onCopyImage: (@MainActor (Data) -> Void)? = nil,
        onPinImage: (@MainActor (Data) -> Void)? = nil,
        onPickDeskAssets: (@MainActor () -> [WeaveAsset])? = nil,
        onOpenShortcutSettings: (@MainActor () -> Void)? = nil,
        onOpenPluginSettings: (@MainActor () -> Void)? = nil,
        shortcutDisplayForWorkflow: (@MainActor (UUID) -> String?)? = nil,
        onShowToast: (@MainActor (String, Bool) -> Void)? = nil,
        onOpenDeskRun: (@MainActor (UUID) -> Void)? = nil,
        onPlayAcousticCue: (@MainActor (JadeAcousticCue) -> Void)? = nil,
        workspaceProfileOptions: [FlowWorkspaceProfileOption] = []
    ) {
        self.orchestrator = orchestrator
        self.searchQuery = searchQuery
        self.activePluginIDs = activePluginIDs
        self.disabledPluginIDs = disabledPluginIDs
        self.pluginCapabilitiesByID = pluginCapabilitiesByID
        self.localize = localize
        self.onCopyText = onCopyText
        self.onCopyImage = onCopyImage
        self.onPinImage = onPinImage
        self.onPickDeskAssets = onPickDeskAssets
        self.onOpenShortcutSettings = onOpenShortcutSettings
        self.onOpenPluginSettings = onOpenPluginSettings
        self.shortcutDisplayForWorkflow = shortcutDisplayForWorkflow
        self.onShowToast = onShowToast
        self.onOpenDeskRun = onOpenDeskRun
        self.onPlayAcousticCue = onPlayAcousticCue
        self.workspaceProfileOptions = workspaceProfileOptions
    }

    public init(
        runner _: FlowPresetRunner?,
        orchestrator: WorkflowOrchestrator,
        searchQuery: String = "",
        initialWorkspaceMode _: FlowWorkspaceMode = .studio,
        onWorkspaceModeChanged _: (@MainActor (FlowWorkspaceMode) -> Void)? = nil,
        activePluginIDs: Set<String> = [],
        disabledPluginIDs: Set<String> = [],
        pluginCapabilitiesByID: [String: [PluginCapability]] = [:],
        localize: @escaping (String) -> String,
        onCopyText: @escaping @MainActor (String) -> Void = { _ in },
        onCopyImage: (@MainActor (Data) -> Void)? = nil,
        onPinImage: (@MainActor (Data) -> Void)? = nil,
        onPickDeskAssets: (@MainActor () -> [WeaveAsset])? = nil,
        onOpenShortcutSettings: (@MainActor () -> Void)? = nil,
        onOpenPluginSettings: (@MainActor () -> Void)? = nil,
        shortcutDisplayForWorkflow: (@MainActor (UUID) -> String?)? = nil,
        onShowToast: (@MainActor (String, Bool) -> Void)? = nil,
        onOpenDeskRun: (@MainActor (UUID) -> Void)? = nil,
        onPlayAcousticCue: (@MainActor (JadeAcousticCue) -> Void)? = nil,
        workspaceProfileOptions: [FlowWorkspaceProfileOption] = []
    ) {
        self.init(
            orchestrator: orchestrator,
            searchQuery: searchQuery,
            activePluginIDs: activePluginIDs,
            disabledPluginIDs: disabledPluginIDs,
            pluginCapabilitiesByID: pluginCapabilitiesByID,
            localize: localize,
            onCopyText: onCopyText,
            onCopyImage: onCopyImage,
            onPinImage: onPinImage,
            onPickDeskAssets: onPickDeskAssets,
            onOpenShortcutSettings: onOpenShortcutSettings,
            onOpenPluginSettings: onOpenPluginSettings,
            shortcutDisplayForWorkflow: shortcutDisplayForWorkflow,
            onShowToast: onShowToast,
            onOpenDeskRun: onOpenDeskRun,
            onPlayAcousticCue: onPlayAcousticCue,
            workspaceProfileOptions: workspaceProfileOptions
        )
    }

    var trimmedSearchQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func matchesQuery(_ query: String, in text: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        let lowered = q.lowercased()
        if text.lowercased().contains(lowered) { return true }
        return ClipboardPinyinHelper.matchesPinyin(query: lowered, in: text)
    }

    func workflowDisplayName(_ wf: SerialWorkflowDefinition) -> String {
        if let recipeID = wf.recipeID, let recipe = FlowRecipeID(rawValue: recipeID) {
            let legacyEnglishNames: Set<String> = [
                "OCR Clean & Copy",
                "Image Resize & HEIC Export",
                "Rename & Safe ZIP Bundle"
            ]
            if legacyEnglishNames.contains(wf.name) {
                return localize(recipe.titleKey)
            }
        }
        return wf.name
    }

    var filteredWorkflows: [SerialWorkflowDefinition] {
        let ordered = orchestrator.orderedWorkflows
        guard !trimmedSearchQuery.isEmpty else { return ordered }
        return ordered.filter { workflow in
            if matchesQuery(trimmedSearchQuery, in: workflowDisplayName(workflow)) { return true }
            return workflow.steps.contains { step in
                matchesQuery(trimmedSearchQuery, in: displayTitle(for: step.kind))
            }
        }
    }

    var filteredRecipes: [FlowRecipeID] {
        guard !trimmedSearchQuery.isEmpty else { return FlowRecipeID.allCases }
        return FlowRecipeID.allCases.filter { recipe in
            matchesQuery(trimmedSearchQuery, in: localize(recipe.titleKey))
        }
    }

    public var body: some View {
        GeometryReader { geometry in
            let leadingWidth = max(210, min(244, geometry.size.width * 0.188))
            let trailingWidth = max(284, min(340, geometry.size.width * JadeLayout.trailingColumnRatio))
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                libraryColumn
                    .frame(width: leadingWidth)
                    .frame(maxHeight: .infinity)

                canvasColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .jadeStageReveal(wave: cascadeWave, layer: .primary)

                inspectorColumn(availableHeight: geometry.size.height)
                    .frame(width: trailingWidth)
                    .frame(maxHeight: .infinity)
                    .jadeStageReveal(wave: cascadeWave, layer: .inspector)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(JadePalette.ink)
        .jadeModal(isPresented: $showingOperatorPicker, onDismiss: {
            branchInsertTarget = nil
            operatorInsertIndex = nil
        }) {
            operatorPickerModal
        }
        .overlay {
            if let pendingImportReview = orchestrator.pendingImportReview {
                importReviewOverlay(pendingImportReview)
            }
        }
        .onChange(of: orchestrator.lastRunCompletionCounter) { _, _ in
            if !orchestrator.lastRunOutputs.isEmpty {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    inspectorTab = 1
                }
            }
            if let latest = orchestrator.runHistory.first,
               latest.workflowID == orchestrator.selectedWorkflow?.id {
                if latest.state == .succeeded {
                    onPlayAcousticCue?(.flowChime)
                } else if latest.state == .failed {
                    triggerFailureFeedbackIfNeeded(records: latest.stepRecords)
                }
            }
        }
        .onChange(of: orchestrator.activeRun?.stepRecords) { _, records in
            guard let records else { return }
            triggerFailureFeedbackIfNeeded(records: records)
        }
        .onChange(of: orchestrator.selectedWorkflow?.id) { _, _ in
            lastObservedStepStates = [:]
            stepFailureShakeTokens = [:]
        }
        .onChange(of: orchestrator.isMistShieldEnabled) { _, enabled in
            if enabled {
                showingOperatorPicker = false
                branchInsertTarget = nil
                operatorInsertIndex = nil
                showingDeskPicker = false
                showingPromptToFlow = false
                promptCompilationResult = nil
                orchestrator.pendingImportReview = nil
            }
        }
        .onJadeWarmTabActivation { active, kind in
            if active {
                if kind != .initialMount && !orchestrator.isMistShieldEnabled && !orchestrator.isMistShieldActive() && isEnabled {
                    cascadeWave.trigger(isTabEntry: true, reduceMotion: reduceMotion)
                }
            } else {
                cascadeWave.snapSettled()
            }
        }
        .task {
            if !secondaryContentMounted {
                await Task.yield()
                guard !Task.isCancelled else { return }
                secondaryContentMounted = true
            }
            await JadeTransitionActivity.shared.waitUntilTransitionsSettle(pollIntervalMs: 60, maxWaitMs: 600)
            guard !Task.isCancelled else { return }
            await orchestrator.refreshStagedInputPreviewsNow()
            Task.detached(priority: .utility) {
                Self.purgeStaleDragTempDirectories()
            }
        }
    }

    // MARK: - Leading Column: My Flows & Curated Flow Recipes (`15.6%`)

    var libraryColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(localize("flow.sidebar.myFlows"))
                    .font(JadeTypography.sectionHeader)
                    .lineLimit(1)
                Spacer(minLength: 4)
                JadeIconGroup {
                    JadeIconButton(icon: .promptFlow, title: localize("flow.prompt.title"), size: 28, standAlone: false) {
                        promptCompilationResult = nil
                        showingPromptToFlow = true
                    }
                    .jadePopover(isPresented: $showingPromptToFlow) {
                        promptToFlowPopover
                    }
                    JadeIconButton(icon: .importFile, title: localize("flow.action.importRecipe"), size: 28, standAlone: false) {
                        importWeaveFlowFile()
                    }
                    JadeIconButton(icon: .plus, title: localize("flow.studio.action.newWorkflow"), size: 28, standAlone: false) {
                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                            _ = orchestrator.createNewWorkflow(name: localize("flow.studio.defaultName"))
                            inspectorTab = 0
                        }
                    }
                }
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    VStack(spacing: 3) {
                        if filteredWorkflows.isEmpty {
                            Text(localize("component.results.none"))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.muted)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .transition(JadeCardChoreography.filterTransition(reduceMotion: reduceMotion))
                        } else {
                            ForEach(Array(filteredWorkflows.enumerated()), id: \.element.id) { index, workflow in
                                workflowListRow(workflow)
                                    .jadeGlidingSelectionItem(workflow.id, in: "flow-workflow-rail")
                                    .jadeCardCascade(
                                        wave: cascadeWave,
                                        index: index,
                                        columns: 1,
                                        maxItems: 8
                                    )
                                    .transition(JadeCardChoreography.filterTransition(reduceMotion: reduceMotion))
                            }
                        }
                    }
                    .jadeGlidingSelectionRail(
                        selection: orchestrator.selectedWorkflow?.id,
                        in: "flow-workflow-rail"
                    ) { _ in
                        JadeSelectionLozenge(radius: 11)
                    }
                    .padding(5)
                    .jadeSurface(.inset, radius: 15)
                    .animation(
                        JadeMotion.resolve(JadeCardChoreography.filterReflowAnimation, reduceMotion: reduceMotion),
                        value: filteredWorkflows.map(\.id)
                    )

                    JadeCompactDisclosure(
                        title: localize("flow.recipes.title"),
                        expanded: $recipesExpanded,
                        expandedLabel: localize("a11y.disclosure.expanded"),
                        collapsedLabel: localize("a11y.disclosure.collapsed")
                    ) {
                        if isSecondaryContentReady {
                            LazyVStack(spacing: 5) {
                                ForEach(Array(filteredRecipes.enumerated()), id: \.element.id) { index, recipe in
                                    recipeCard(recipe)
                                        .jadeCardCascade(
                                            wave: cascadeWave,
                                            index: filteredWorkflows.count + index,
                                            columns: 1,
                                            maxItems: 10
                                        )
                                        .transition(JadeCardChoreography.filterTransition(reduceMotion: reduceMotion))
                                }
                            }
                            .animation(
                                JadeMotion.resolve(JadeCardChoreography.filterReflowAnimation, reduceMotion: reduceMotion),
                                value: filteredRecipes.map(\.rawValue)
                            )
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(false)
            .clipped()

            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            Color.clear.jadeSurface(.shell, radius: 21)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    func workflowListRow(_ workflow: SerialWorkflowDefinition) -> some View {
        let selected = orchestrator.selectedWorkflow?.id == workflow.id
        let rowIcon = JadeIconName.resolve(workflow.iconName, fallback: .flow)
        let shortcutLabel = shortcutDisplayForWorkflow?(workflow.id)

        return JadeSelectableRow(
            workflowDisplayName(workflow),
            selected: selected,
            height: 42,
            radius: 11,
            fontSize: 13.5,
            horizontalPadding: 8,
            spacing: 7,
            rendersSelectionBackground: false,
            selectionNamespace: workflowListNamespace,
            selectionMatchID: "flow-workflow-selection"
        ) {
            withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                orchestrator.selectedWorkflowID = workflow.id
            }
        } leading: {
            JadeIcon(
                name: rowIcon,
                size: 19,
                style: selected ? .relief : .duoJade,
                useSemanticMaterial: true
            )
            .frame(width: 20)
        } trailing: {
            HStack(spacing: 4) {
                if !workflow.workspaceProfileIDs.isEmpty {
                    JadeIcon(name: .workspaceProfiles, size: 12, style: .engraved, monochromeColor: JadePalette.deep)
                        .jadeTooltip(localize("flow.profiles.title"))
                }
                if workflow.isPinnedToIslandDrop {
                    JadeIcon(name: .islandDrop, size: 12, style: .engraved, monochromeColor: JadePalette.deep)
                        .jadeTooltip(localize("flow.islandDrop.pinnedBadge"))
                }
                if let shortcutLabel, !shortcutLabel.isEmpty {
                    Text(shortcutLabel)
                        .font(JadeTypography.micro.monospaced())
                        .foregroundStyle(JadePalette.secondaryInk)
                }
                JadeBadge(
                    count: workflow.steps.count,
                    style: selected ? .selected : .subtle,
                    compact: true
                )
            }
        }
        .jadeContextMenu {
            JadeMenuEntry.item(localize("flow.action.run"), icon: .play) {
                orchestrator.selectedWorkflowID = workflow.id
                Task { _ = await orchestrator.runWorkflow(id: workflow.id) }
            }
            JadeMenuEntry.item(
                localize(workflow.isPinned ? "component.asset.unpin" : "component.asset.pin"),
                icon: workflow.isPinned ? .pinFilled : .pin
            ) {
                orchestrator.togglePinWorkflow(id: workflow.id)
            }
            JadeMenuEntry.item(
                localize(workflow.isPinnedToIslandDrop ? "flow.islandDrop.unpin" : "flow.islandDrop.pin"),
                icon: .islandDrop
            ) {
                _ = orchestrator.toggleIslandDropPin(id: workflow.id)
            }
            JadeMenuEntry.item(localize("flow.action.duplicate"), icon: .copy) {
                _ = orchestrator.duplicateWorkflow(id: workflow.id, copySuffix: localize("flow.copySuffix"))
            }
            JadeMenuEntry.item(localize("flow.action.exportRecipe"), icon: .export) {
                exportWeaveFlowFile(workflow: workflow)
            }
            if orchestrator.workflows.count > 1 {
                JadeMenuEntry.divider(id: "wf-del-\(workflow.id)")
                JadeMenuEntry.item(localize("a11y.workflow.delete"), icon: .trash, role: .destructive) {
                    orchestrator.deleteWorkflow(id: workflow.id)
                }
            }
        }
    }

    func recipeCard(_ recipe: FlowRecipeID) -> some View {
        let icon = JadeIconName.resolve(recipe.iconName, fallback: .presets)
        let title = localize(recipe.titleKey)
        return Button {
            withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                _ = orchestrator.cloneRecipe(recipe, localizedTitle: title)
                inspectorTab = 0
            }
            onShowToast?(localize("flow.recipes.clonedToast"), false)
        } label: {
            HStack(spacing: 8) {
                JadeGlyph(icon, size: 30)
                Text(title)
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 2)
                JadeIcon(name: .plus, size: 13, style: .engraved, monochromeColor: JadePalette.muted)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jadeSurface(.card, radius: 12)
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .jadeHoverTrigger()
    }

    static let previewThumbnailCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 48
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    static func cachedPreviewThumbnail(id: UUID, data: Data) -> NSImage? {
        cachedPreviewThumbnail(keyID: id.uuidString, data: data)
    }

    static func cachedPreviewThumbnail(keyID: String, data: Data) -> NSImage? {
        let key = "\(keyID)-\(data.count)" as NSString
        if let existing = previewThumbnailCache.object(forKey: key) {
            return existing
        }
        guard let decoded = NSImage(data: data) else { return nil }
        previewThumbnailCache.setObject(decoded, forKey: key, cost: data.count)
        return decoded
    }

    nonisolated static func purgeStaleDragTempDirectories(olderThan maxAge: TimeInterval = 900) {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory
        guard let entries = try? fm.contentsOfDirectory(
            at: tempRoot,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsSubdirectoryDescendants]
        ) else {
            return
        }
        let cutoff = Date().addingTimeInterval(-maxAge)
        for url in entries where url.lastPathComponent.hasPrefix("weave-flow-drag-") {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            if (values?.contentModificationDate ?? .distantPast) < cutoff {
                try? fm.removeItem(at: url)
            }
        }
    }

    // MARK: - Drag/Drop, Import/Export & File Dialogs

    func handleInputDrop(providers: [NSItemProvider]) -> Bool {
        final class FlowDropBox: @unchecked Sendable {
            private let lock = NSLock()
            private var urls: [URL] = []
            private var texts: [String] = []
            func appendURL(_ url: URL) { lock.withLock { urls.append(url) } }
            func appendText(_ text: String) { lock.withLock { texts.append(text) } }
            func snapshot() -> ([URL], [String]) { lock.withLock { (urls, texts) } }
        }
        var accepted = false
        let group = DispatchGroup()
        let dropBox = FlowDropBox()

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    let url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let direct = item as? URL {
                        url = direct
                    } else if let str = item as? String {
                        url = URL(string: str)
                    } else {
                        url = nil
                    }
                    if let url {
                        dropBox.appendURL(url)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier) {
                accepted = true
                group.enter()
                provider.loadObject(ofClass: NSString.self) { item, _ in
                    defer { group.leave() }
                    if let text = item as? String {
                        dropBox.appendText(text)
                    }
                }
            }
        }

        if accepted {
            group.notify(queue: .main) {
                let (urls, texts) = dropBox.snapshot()
                Task { @MainActor in
                    if !urls.isEmpty {
                        orchestrator.addStagedFiles(urls)
                    }
                    for text in texts {
                        orchestrator.stageInlineText(text)
                    }
                }
            }
        }
        return accepted
    }

    func importWeaveFlowFile() {
        let flowType = UTType("com.willxue.pw.weavepivot.weaveflow")
            ?? UTType(filenameExtension: "weaveflow")
            ?? .json
        let activeIDs = activePluginIDs
        let disabledIDs = disabledPluginIDs
        let capabilities = pluginCapabilitiesByID
        Task { @MainActor in
            guard let url = await JadeFileDialog.open(types: [flowType, .json]).first else {
                return
            }
            let data = await Task.detached(priority: .userInitiated) {
                try? Data(contentsOf: url)
            }.value
            guard let data else {
                onShowToast?(localize("flow.import.failed"), true)
                return
            }
            do {
                let review = try orchestrator.reviewImportWorkflow(
                    from: data,
                    activePluginIDs: activeIDs,
                    disabledPluginIDs: disabledIDs,
                    pluginCapabilitiesByID: capabilities
                )
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    orchestrator.presentImportReview(review)
                }
            } catch {
                onShowToast?(localize("flow.import.failed"), true)
            }
        }
    }

    func exportWeaveFlowFile(workflow: SerialWorkflowDefinition) {
        guard let data = try? orchestrator.exportWorkflowData(
            id: workflow.id,
            pluginCapabilitiesByID: pluginCapabilitiesByID
        ) else { return }
        let suggestedName = "\(workflowDisplayName(workflow)).weaveflow"
        Task { @MainActor in
            guard let url = await JadeFileDialog.save(suggestedName: suggestedName) else { return }
            let succeeded = await Task.detached(priority: .userInitiated) {
                (try? data.write(to: url, options: .atomic)) != nil
            }.value
            onShowToast?(localize(succeeded ? "flow.export.succeeded" : "flow.export.failed"), !succeeded)
        }
    }

    func saveOutputData(_ data: Data, suggestedName: String) {
        Task { @MainActor in
            guard let url = await JadeFileDialog.save(suggestedName: suggestedName) else { return }
            let succeeded = await Task.detached(priority: .userInitiated) {
                (try? data.write(to: url, options: .atomic)) != nil
            }.value
            onShowToast?(localize(succeeded ? "flow.export.succeeded" : "flow.export.failed"), !succeeded)
        }
    }

    func presentFilePicker(_ onPicked: @escaping @MainActor ([URL]) -> Void) {
        Task { @MainActor in
            let urls = await JadeFileDialog.open(allowsMultiple: true)
            if !urls.isEmpty { onPicked(urls) }
        }
    }

    func presentDirectoryPicker(_ onPicked: @escaping @MainActor (String) -> Void) {
        Task { @MainActor in
            if let url = await JadeFileDialog.open(selection: .folders, canCreateFolders: true).first {
                onPicked(url.path)
            }
        }
    }

    // MARK: - Display & Icon Helpers (100% Unique Icons per JUI-15)

    func displayTitle(for kind: WorkflowStepKind) -> String {
        if case .pluginStep(let pluginID, let stepID, let title, _) = kind {
            if let desc = orchestrator.pluginStepDescriptor(pluginID: pluginID, stepID: stepID) {
                return localize(desc.titleKey)
            }
            if !title.isEmpty { return title }
        }
        return localize(kind.template.localizationKey)
    }

    func byteDeltaLabel(for stepRun: WorkflowStepRunRecord?) -> String? {
        guard let stepRun, stepRun.state == .succeeded,
              let inBytes = stepRun.inputBytes, let outBytes = stepRun.outputBytes,
              inBytes > 0, inBytes != outBytes else {
            return nil
        }
        let pct = Int(((Double(outBytes - inBytes) / Double(inBytes)) * 100.0).rounded())
        if pct == 0 { return nil }
        return pct < 0 ? "\(pct)%" : "+\(pct)%"
    }

    var dimensionOptions: [String] {
        [localize("toolbox.image.originalSize"), "2560 px", "1920 px", "1280 px"]
    }

    func dimensionLabel(_ value: Int?) -> String {
        guard let value else { return localize("toolbox.image.originalSize") }
        return "\(value) px"
    }

    func dimensionValue(from label: String) -> Int? {
        if label == localize("toolbox.image.originalSize") { return nil }
        return Int(label.replacingOccurrences(of: " px", with: ""))
    }

    var redactStyleOptions: [String] {
        [
            localize("capture.redact.style.mosaic"),
            localize("capture.redact.style.solid"),
            localize("capture.redact.style.blur"),
            localize("capture.redact.style.erase")
        ]
    }

    func redactStyleLabel(_ raw: String) -> String {
        switch raw {
        case "solidObsidian": localize("capture.redact.style.solid")
        case "gaussianBlur": localize("capture.redact.style.blur")
        case "seamlessErase": localize("capture.redact.style.erase")
        default: localize("capture.redact.style.mosaic")
        }
    }

    func redactStyleRaw(from label: String) -> String {
        if label == localize("capture.redact.style.solid") { return "solidObsidian" }
        if label == localize("capture.redact.style.blur") { return "gaussianBlur" }
        if label == localize("capture.redact.style.erase") { return "seamlessErase" }
        return "secureMosaic"
    }

    var frameBackdropOptions: [String] {
        [
            localize("capture.frame.backdrop.songCeladon"),
            localize("capture.frame.backdrop.xuanPaperInk"),
            localize("capture.frame.backdrop.bambooShadow"),
            localize("capture.frame.backdrop.obsidianGold")
        ]
    }

    func frameBackdropLabel(_ raw: String) -> String {
        switch raw {
        case "xuanPaperInk": localize("capture.frame.backdrop.xuanPaperInk")
        case "bambooShadow": localize("capture.frame.backdrop.bambooShadow")
        case "obsidianGold": localize("capture.frame.backdrop.obsidianGold")
        default: localize("capture.frame.backdrop.songCeladon")
        }
    }

    func frameBackdropRaw(from label: String) -> String {
        if label == localize("capture.frame.backdrop.xuanPaperInk") { return "xuanPaperInk" }
        if label == localize("capture.frame.backdrop.bambooShadow") { return "bambooShadow" }
        if label == localize("capture.frame.backdrop.obsidianGold") { return "obsidianGold" }
        return "songCeladon"
    }

    func kindLocalizationKey(for kind: AssetKind) -> String {
        switch kind {
        case .image: "clipboard.filter.image"
        case .text: "clipboard.filter.text"
        case .file: "clipboard.filter.file"
        case .link: "clipboard.filter.link"
        }
    }

    func icon(for kind: AssetKind) -> JadeIconName {
        switch kind {
        case .image: .image
        case .text: .text
        case .file: .files
        case .link: .link
        }
    }

    func icon(for category: FlowOperatorCategory) -> JadeIconName {
        switch category {
        case .imageMedia: .image
        case .document: .document
        case .textClean: .textClean
        case .devData: .code
        case .automation: .flow
        case .plugin: .plugins
        }
    }

    func icon(for kind: WorkflowStepKind) -> JadeIconName {
        switch kind {
        case .filterItems: .sortFilter
        case .conditionalBranch: .flowBranch
        case .splitTee: .flowFork
        case .ocrExtract: .ocr
        case .cleanText: .textClean
        case .translateText: .translateText
        case .onDeviceAI: .aiSpark
        case .convertImage: .convert
        case .captureSmartRedact: .mosaic
        case .captureGalleryFrame: .galleryFrame
        case .captureStitchImages: .imageStitch
        case .captureExportPDF: .filePDF
        case .renamePattern: .batchRename
        case .bundleZip: .archive
        case .deliverOutput: .export
        case .externalTool: .terminalBridge
        case .pluginStep(let pluginID, let stepID, _, _):
            orchestrator.pluginStepDescriptor(pluginID: pluginID, stepID: stepID)
                .map { JadeIconName.resolve($0.iconName, fallback: .plugins) } ?? .plugins
        }
    }

    func updateStepKind(_ step: WorkflowStep, to newKind: WorkflowStepKind) {
        orchestrator.mutateSelectedWorkflow { wf in
            var copy = step
            copy.kind = newKind
            wf.updateStep(copy)
        }
    }

    func stepSummary(for step: WorkflowStep) -> String? {
        switch step.kind {
        case .filterItems(let kinds, _, _, let contains):
            let base = kinds.map { localize(kindLocalizationKey(for: $0)) }.sorted().joined(separator: " · ")
            return contains.isEmpty ? base : "\(base) · \(contains)"
        case .conditionalBranch(let condition, let thenSteps, let elseSteps, _):
            return "\(conditionShortSummary(condition)) · \(thenSteps.count)/\(elseSteps.count)"
        case .splitTee(let primarySteps, let secondarySteps):
            return "A:\(primarySteps.count) · B:\(secondarySteps.count)"
        case .ocrExtract(let langs, _):
            return langs.isEmpty ? nil : langs.map(\.displayName).joined(separator: " · ")
        case .cleanText:
            return nil
        case .translateText(let sourceLanguage, let targetLanguage, let outputMode, let engineID):
            let autoLabel = localize("flow.translate.auto")
            let preferZH = OfflineTranslationFormatter.prefersChineseUI(localize: localize)
            let src = OfflineTranslationFormatter.localizedLanguageName(for: sourceLanguage, preferChinese: preferZH, autoLabel: autoLabel)
            let dst = OfflineTranslationFormatter.localizedLanguageName(for: targetLanguage, preferChinese: preferZH, autoLabel: autoLabel)
            var parts = ["\(src) → \(dst)"]
            if let engineID {
                parts.append(localize(engineID.displayNameKey))
            }
            if outputMode == .bilingual {
                parts.append(localize(outputMode.localizationKey))
            }
            return parts.joined(separator: " · ")
        case .onDeviceAI(let task, _, let format):
            let title = localize(task.localizationKey)
            return task == .extractStructured ? "\(title) · \(format.displayTitle)" : title
        case .convertImage(let format, _, let maxDim, _):
            return maxDim.map { "\(format.displayName) · \($0)px" } ?? format.displayName
        case .captureSmartRedact(let styleRaw, _):
            return redactStyleLabel(styleRaw)
        case .captureGalleryFrame(let backdropRaw, _, _, _, _):
            return frameBackdropLabel(backdropRaw)
        case .captureStitchImages(let axis, let spacing):
            return "\(localize(axis == .vertical ? "flow.capture.stitchVertical" : "flow.capture.stitchHorizontal")) · \(spacing)px"
        case .captureExportPDF(let base):
            return "\(base).pdf"
        case .renamePattern(let template):
            return template
        case .bundleZip(let base):
            return "\(base).zip"
        case .deliverOutput(_, let saveToDesk, let dir):
            return dir.map { URL(fileURLWithPath: $0).lastPathComponent }
                ?? (saveToDesk ? localize("island.action.desk") : nil)
        case .externalTool(let commandID, let toolName, _):
            if let cmd = orchestrator.externalExtensionPolicy.command(id: commandID) {
                return toolName.isEmpty ? cmd.label : "\(cmd.label) · \(toolName)"
            }
            return nil
        case .pluginStep(_, _, _, let params):
            if let mode = params["mode"]?.stringValue { return mode }
            if let target = params["targetFormat"]?.stringValue { return target.uppercased() }
            if let kb = params["targetKB"]?.doubleValue { return "≤ \(Int(kb.rounded())) KB" }
            return nil
        }
    }

    func statusBadgeKind(for state: TaskState) -> StatusBadge.Kind {
        switch state {
        case .queued, .running: .running
        case .succeeded: .succeeded
        case .failed: .error
        case .cancelled: .paused
        }
    }

    func taskStatusKey(for state: TaskState) -> String {
        switch state {
        case .queued, .running: "desk.task.status.running"
        case .succeeded: "desk.task.status.succeeded"
        case .failed: "desk.task.status.failed"
        case .cancelled: "desk.task.status.cancelled"
        }
    }

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}
