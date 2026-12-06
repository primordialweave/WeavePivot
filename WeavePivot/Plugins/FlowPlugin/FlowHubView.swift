import AppKit
import SwiftUI
import UniformTypeIdentifiers

public enum FlowWorkspaceMode: String, CaseIterable, Hashable, Sendable {
    case presets
    case studio
}

/// Unified operator item shown inside the searchable categorized Flow Operator Picker (`ADR-023`, `FLOW-P1-05`).
private struct FlowOperatorCatalogEntry: Identifiable {
    enum Source {
        case builtIn(WorkflowStepTemplate)
        case plugin(RegisteredPluginFlowStep)
    }

    let id: String
    let title: String
    let icon: JadeIconName
    let category: FlowOperatorCategory
    let keywords: String
    let acceptedKinds: Set<AssetKind>
    let source: Source
    let badgeText: String?
}

/// Refactored 3-column Weave Flow Studio (`ADR-023`, `FLOW-P1-05`, `FLOW-P1-06`):
/// - Leading (`15.6%`): My Flows (pinned/island-drop indicators, context actions) + collapsible Flow Recipes + `.weaveflow` import
/// - Center (`.infinity`): Explicit Input Node (drop/clipboard/Desk picker + live filmstrip) -> Drag-reorderable Step Chain with flow badges -> Delivery Card
/// - Trailing (`26.4%`): Parameters Inspector (with rich controls & token chips) / Live Outputs (copy/pin/drag-out) & Step Trace
public struct FlowHubView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var workflowListNamespace

    @Bindable var orchestrator: WorkflowOrchestrator
    let runner: FlowPresetRunner?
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

    @State private var inspectorTab: Int = 0
    @State private var recipesExpanded: Bool = true
    @State private var showingOperatorPicker: Bool = false
    @State private var operatorInsertIndex: Int? = nil
    @State private var operatorSearch: String = ""
    @State private var operatorCategoryFilter: FlowOperatorCategory? = nil
    @State private var showingDeskPicker: Bool = false
    @State private var isDropHoveringInput: Bool = false
    @State private var draggingStepID: UUID? = nil
    @State private var copiedOutputID: UUID? = nil

    public init(
        runner: FlowPresetRunner? = nil,
        orchestrator: WorkflowOrchestrator,
        searchQuery: String = "",
        initialWorkspaceMode: FlowWorkspaceMode = .studio,
        onWorkspaceModeChanged: (@MainActor (FlowWorkspaceMode) -> Void)? = nil,
        activePluginIDs: Set<String> = [],
        localize: @escaping (String) -> String,
        onCopyText: @escaping @MainActor (String) -> Void = { _ in },
        onCopyImage: (@MainActor (Data) -> Void)? = nil,
        onPinImage: (@MainActor (Data) -> Void)? = nil,
        onPickDeskAssets: (@MainActor () -> [WeaveAsset])? = nil,
        onOpenShortcutSettings: (@MainActor () -> Void)? = nil,
        shortcutDisplayForWorkflow: (@MainActor (UUID) -> String?)? = nil,
        onShowToast: (@MainActor (String, Bool) -> Void)? = nil
    ) {
        self.runner = runner
        self.orchestrator = orchestrator
        self.searchQuery = searchQuery
        self.activePluginIDs = activePluginIDs
        self.localize = localize
        self.onCopyText = onCopyText
        self.onCopyImage = onCopyImage
        self.onPinImage = onPinImage
        self.onPickDeskAssets = onPickDeskAssets
        self.onOpenShortcutSettings = onOpenShortcutSettings
        self.shortcutDisplayForWorkflow = shortcutDisplayForWorkflow
        self.onShowToast = onShowToast
        _ = initialWorkspaceMode
        _ = onWorkspaceModeChanged
    }

    private var trimmedSearchQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matchesQuery(_ query: String, in text: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        let lowered = q.lowercased()
        if text.lowercased().contains(lowered) { return true }
        return ClipboardPinyinHelper.matchesPinyin(query: lowered, in: text)
    }

    private func workflowDisplayName(_ wf: SerialWorkflowDefinition) -> String {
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

    private var filteredWorkflows: [SerialWorkflowDefinition] {
        let ordered = orchestrator.orderedWorkflows
        guard !trimmedSearchQuery.isEmpty else { return ordered }
        return ordered.filter { workflow in
            if matchesQuery(trimmedSearchQuery, in: workflowDisplayName(workflow)) { return true }
            return workflow.steps.contains { step in
                matchesQuery(trimmedSearchQuery, in: displayTitle(for: step.kind))
            }
        }
    }

    private var filteredRecipes: [FlowRecipeID] {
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

                inspectorColumn
                    .frame(width: trailingWidth)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(JadePalette.ink)
        .onChange(of: orchestrator.lastRunCompletionCounter) { _, _ in
            if !orchestrator.lastRunOutputs.isEmpty {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    inspectorTab = 1
                }
            }
        }
        .task {
            await orchestrator.refreshStagedInputPreviewsNow()
            Task.detached(priority: .utility) {
                Self.purgeStaleDragTempDirectories()
            }
        }
    }

    // MARK: - Leading Column: My Flows & Curated Flow Recipes (`15.6%`)

    private var libraryColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(localize("flow.sidebar.myFlows"))
                    .font(JadeTypography.sectionHeader)
                    .lineLimit(1)
                Spacer(minLength: 4)
                JadeIconGroup {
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
                VStack(alignment: .leading, spacing: 10) {
                    VStack(spacing: 3) {
                        if filteredWorkflows.isEmpty {
                            Text(localize("component.results.none"))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.muted)
                                .frame(maxWidth: .infinity, minHeight: 42)
                        } else {
                            ForEach(filteredWorkflows) { workflow in
                                workflowListRow(workflow)
                            }
                        }
                    }
                    .padding(5)
                    .jadeSurface(.inset, radius: 15)

                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                recipesExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                JadeSectionHeader(localize("flow.recipes.title"), showsRule: true)
                                JadeIcon(
                                    name: recipesExpanded ? .chevronDown : .chevronRight,
                                    size: 11,
                                    style: .engraved,
                                    monochromeColor: JadePalette.muted
                                )
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(localize("flow.recipes.title"))
                        .accessibilityValue(localize(recipesExpanded ? "a11y.disclosure.expanded" : "a11y.disclosure.collapsed"))

                        if recipesExpanded {
                            VStack(spacing: 5) {
                                ForEach(filteredRecipes) { recipe in
                                    recipeCard(recipe)
                                }
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)

            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 21)
    }

    private func workflowListRow(_ workflow: SerialWorkflowDefinition) -> some View {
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

    private func recipeCard(_ recipe: FlowRecipeID) -> some View {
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

    // MARK: - Center Pipeline Canvas (`.infinity`)

    private var canvasColumn: some View {
        VStack(spacing: 10) {
            studioBar
            studioCanvas
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 21)
    }

    private var studioBar: some View {
        let currentWorkflow = orchestrator.selectedWorkflow
        let wfIcon = currentWorkflow.map { JadeIconName.resolve($0.iconName, fallback: .flow) } ?? .flow
        let isIslandPinned = currentWorkflow?.isPinnedToIslandDrop ?? false

        return HStack(spacing: 8) {
            JadeGlyph(wfIcon, size: 36)

            JadeTextField(
                placeholder: localize("flow.studio.namePlaceholder"),
                text: Binding(
                    get: { currentWorkflow.map(workflowDisplayName) ?? "" },
                    set: { next in
                        orchestrator.mutateSelectedWorkflow {
                            $0.name = next
                            $0.recipeID = nil
                        }
                    }
                ),
                height: 32,
                radius: 10
            )
            .frame(maxWidth: 220)

            JadeIconGroup {
                JadeIconButton(icon: .undo, title: localize("flow.action.undo"), size: 30, standAlone: false) {
                    orchestrator.undoSelectedWorkflow()
                }
                .disabled(!orchestrator.canUndoSelectedWorkflow)

                JadeIconButton(icon: .redo, title: localize("flow.action.redo"), size: 30, standAlone: false) {
                    orchestrator.redoSelectedWorkflow()
                }
                .disabled(!orchestrator.canRedoSelectedWorkflow)
            }

            Spacer(minLength: 4)

            if let currentWorkflow {
                JadeIconGroup {
                    JadeIconButton(
                        icon: .islandDrop,
                        title: localize(isIslandPinned ? "flow.islandDrop.unpin" : "flow.islandDrop.pin"),
                        selected: isIslandPinned,
                        size: 30,
                        standAlone: false
                    ) {
                        let pinned = orchestrator.toggleIslandDropPin(id: currentWorkflow.id)
                        onShowToast?(
                            localize(pinned ? "flow.islandDrop.pinnedToast" : "flow.islandDrop.unpinnedToast"),
                            false
                        )
                    }

                    JadeIconButton(icon: .export, title: localize("flow.action.exportRecipe"), size: 30, standAlone: false) {
                        exportWeaveFlowFile(workflow: currentWorkflow)
                    }

                    if orchestrator.workflows.count > 1 {
                        JadeIconButton(icon: .trash, title: localize("a11y.workflow.delete"), size: 30, standAlone: false) {
                            orchestrator.deleteWorkflow(id: currentWorkflow.id)
                        }
                    }
                }
            }

            if orchestrator.activeRun != nil {
                JadePill(localize("component.action.cancel"), icon: .stop, emphasis: .regular, height: 36, horizontalPadding: 14) {
                    Task { await orchestrator.cancelActiveRun() }
                }
            } else {
                JadePill(
                    localize("flow.action.run"),
                    icon: .play,
                    selected: true,
                    height: 36,
                    horizontalPadding: 15
                ) {
                    Task { _ = await orchestrator.runSelectedWorkflow() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!orchestrator.validationIssues.isEmpty || orchestrator.selectedWorkflow == nil)
            }
        }
        .frame(minHeight: 38)
    }

    private var studioCanvas: some View {
        ZStack(alignment: .top) {
            Canvas { context, size in
                for x in stride(from: 8.0, to: Double(size.width), by: 14) {
                    for y in stride(from: 9.0, to: Double(size.height), by: 14) {
                        let dot = CGRect(x: x, y: y, width: 1.2, height: 1.2)
                        context.fill(Path(ellipseIn: dot), with: .color(JadePalette.gemMid.opacity(0.20)))
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            ScrollView {
                VStack(spacing: 0) {
                    if let firstIssue = orchestrator.validationIssues.first {
                        HStack(spacing: 8) {
                            JadeIcon(name: .warning, size: 17, style: .relief, material: .amberHoney)
                            Text(localize(firstIssue.localizationKey))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.ink)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .jadeSurface(.card, radius: 12)
                        .padding(.bottom, 12)
                    } else if let notice = orchestrator.lastRunNotice, !notice.isEmpty {
                        HStack(spacing: 8) {
                            JadeIcon(name: .warning, size: 17, style: .relief, material: .amberHoney)
                            Text(notice)
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.ink)
                                .lineLimit(2)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .jadeSurface(.card, radius: 12)
                        .padding(.bottom, 12)
                    }

                    if let workflow = orchestrator.selectedWorkflow {
                        let displayedStepRecords: [WorkflowStepRunRecord] = orchestrator.activeRun?.workflowID == workflow.id
                            ? (orchestrator.activeRun?.stepRecords ?? [])
                            : (orchestrator.runHistory.first(where: { $0.workflowID == workflow.id })?.stepRecords ?? [])

                        // 1. Explicit Input Node (`FLOW-P1-05`)
                        explicitInputNode(workflow: workflow)

                        stepConnector(insertIndex: 0, stepRun: nil)

                        // 2. Drag-reorderable Step Chain
                        ForEach(Array(workflow.steps.enumerated()), id: \.element.id) { index, step in
                            let stepRun = displayedStepRecords.first(where: { $0.id == step.id })
                            stepNodeCard(
                                index: index,
                                totalCount: workflow.steps.count,
                                step: step,
                                stepRun: stepRun
                            )

                            if index < workflow.steps.count - 1 {
                                stepConnector(insertIndex: index + 1, stepRun: stepRun)
                            }
                        }
                        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: workflow.steps.map(\.id))

                        addStepTriggerButton(insertAt: nil)
                            .padding(.top, 14)
                    }
                }
                .padding(.vertical, 18)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .jadeSurface(.inset, radius: 19)
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
    }

    // MARK: - Explicit Input Node Card

    private func explicitInputNode(workflow: SerialWorkflowDefinition) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeGlyph(.flowInput, size: 32)
                Text(localize("flow.input.title"))
                    .font(JadeTypography.sectionHeader)

                Spacer(minLength: 4)

                JadeSegmentedControl(
                    titles: [
                        localize("flow.input.mode.explicit"),
                        localize("flow.input.mode.clipboard"),
                        localize("flow.input.mode.recentDesk")
                    ],
                    selection: Binding(
                        get: { workflow.inputSourceMode.pickerIndex },
                        set: { idx in
                            orchestrator.mutateSelectedWorkflow {
                                $0.inputSourceMode = WorkflowInputSourceMode.fromPickerIndex(idx)
                            }
                        }
                    ),
                    style: .celadon,
                    height: 28,
                    fontSize: 12,
                    maxWidth: 236
                )
            }

            HStack(spacing: 6) {
                JadePill(localize("flow.input.addFiles"), icon: .folderOpen, emphasis: .soft, height: 28, horizontalPadding: 10) {
                    presentFilePicker { urls in
                        orchestrator.addStagedFiles(urls)
                    }
                }

                JadePill(localize("flow.input.fromClipboard"), icon: .clipboard, emphasis: .soft, height: 28, horizontalPadding: 10) {
                    Task {
                        let loaded = await orchestrator.stageLatestClipboardItem()
                        if !loaded {
                            onShowToast?(localize("flow.input.clipboardEmpty"), true)
                        }
                    }
                }

                if onPickDeskAssets != nil {
                    JadePill(localize("flow.input.fromDesk"), icon: .desk, emphasis: .soft, height: 28, horizontalPadding: 10) {
                        showingDeskPicker.toggle()
                    }
                    .jadePopover(isPresented: $showingDeskPicker, edge: .bottom) {
                        deskAssetPickerPopover
                    }
                }

                Spacer(minLength: 4)

                if orchestrator.totalStagedInputCount > 0 {
                    JadeBadge(count: orchestrator.totalStagedInputCount, style: .selected, compact: true)
                    JadeIconButton(icon: .broom, title: localize("component.search.clear"), size: 26) {
                        orchestrator.clearStagedAssets()
                    }
                }
            }

            if !orchestrator.stagedInputPreviews.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(orchestrator.stagedInputPreviews) { preview in
                            stagedInputChip(preview)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
            } else if workflow.inputSourceMode == .explicitOrSelected {
                HStack(spacing: 6) {
                    JadeIcon(name: .arrowDown, size: 13, style: .engraved, monochromeColor: JadePalette.muted)
                    Text(localize("flow.input.dropHint"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 32)
                .jadeSurface(.inset, radius: 11)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: 520)
        .jadeSurface(.card, radius: 18, selected: isDropHoveringInput)
        .onDrop(of: [.fileURL, .plainText, .utf8PlainText], isTargeted: $isDropHoveringInput) { providers in
            handleInputDrop(providers: providers)
        }
    }

    private func stagedInputChip(_ preview: FlowStagedInputPreview) -> some View {
        HStack(spacing: 6) {
            if let thumbData = preview.thumbnailData, let nsImage = Self.cachedPreviewThumbnail(keyID: preview.id, data: thumbData) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 24, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                JadeIcon(name: icon(for: preview.assetKind), size: 16, style: .duoJade, useSemanticMaterial: true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(preview.title)
                    .font(JadeTypography.captionMedium)
                    .lineLimit(1)
                    .frame(maxWidth: 112, alignment: .leading)
                if preview.byteCount > 0 {
                    Text(ToolboxByteFormatter.format(Int64(preview.byteCount)))
                        .font(JadeTypography.micro.monospacedDigit())
                        .foregroundStyle(JadePalette.muted)
                }
            }
            JadeIconButton(icon: .xmark, title: localize("a11y.step.remove"), size: 20) {
                orchestrator.removeStagedInput(id: preview.id)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .jadeSurface(.inset, radius: 11)
    }

    private var deskAssetPickerPopover: some View {
        let mist = orchestrator.isMistShieldActive()
        let assets = mist ? [] : (onPickDeskAssets?() ?? [])
        return VStack(alignment: .leading, spacing: 8) {
            JadeSectionHeader(localize("flow.input.fromDesk"))
            if assets.isEmpty {
                Text(mist ? MistShieldMask.fixedPlaceholder : localize("component.results.none"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .frame(maxWidth: .infinity, minHeight: 54)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(assets.prefix(24)) { asset in
                            let alreadyAdded = orchestrator.stagedAssetIDs.contains(asset.id)
                            Button {
                                var next = orchestrator.stagedAssetIDs
                                if alreadyAdded { next.remove(asset.id) } else { next.insert(asset.id) }
                                orchestrator.stageAssets(next, from: .deskResident)
                            } label: {
                                HStack(spacing: 8) {
                                    JadeIcon(name: icon(for: asset.kind), size: 16, style: .duoJade, useSemanticMaterial: true)
                                    Text(mist ? MistShieldMask.fixedPlaceholder : asset.defaultDisplayTitle)
                                        .font(JadeTypography.caption)
                                        .foregroundStyle(JadePalette.ink)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if alreadyAdded {
                                        JadeIcon(name: .checkCircle, size: 15, style: .relief, material: .imperialEmerald)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .jadeSurface(.inset, radius: 10)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    // MARK: - Step Node Card & Connector

    private func stepNodeCard(
        index: Int,
        totalCount: Int,
        step: WorkflowStep,
        stepRun: WorkflowStepRunRecord?
    ) -> some View {
        let isSelected = orchestrator.selectedStep?.id == step.id
        let stepTitle = displayTitle(for: step.kind)

        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { step.isEnabled },
                set: { enabled in
                    orchestrator.mutateSelectedWorkflow { wf in
                        var copy = step
                        copy.isEnabled = enabled
                        wf.updateStep(copy)
                    }
                }
            ))
            .toggleStyle(.jadeCheckbox)
            .accessibilityLabel(stepTitle)

            Button {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    orchestrator.selectedStepID = step.id
                    inspectorTab = 0
                }
            } label: {
                HStack(spacing: 12) {
                    JadeGlyph(icon(for: step.kind), size: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("\(index + 1). \(stepTitle)")
                                .font(JadeTypography.sectionHeader)
                                .foregroundStyle(step.isEnabled ? JadePalette.ink : JadePalette.muted)
                                .lineLimit(1)
                            if let stepRun {
                                StatusBadge(kind: statusBadgeKind(for: stepRun.state), text: localize(taskStatusKey(for: stepRun.state)))
                            }
                        }
                        HStack(spacing: 6) {
                            if let summary = stepSummary(for: step) {
                                Text(summary)
                                    .font(JadeTypography.caption.monospacedDigit())
                                    .foregroundStyle(JadePalette.muted)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            if let delta = byteDeltaLabel(for: stepRun) {
                                JadeTagPill(title: delta, material: .celadonJade, emphasis: .soft)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            JadeIconGroup {
                JadeIconButton(icon: .copy, title: localize("flow.action.duplicate"), size: 26, standAlone: false) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        orchestrator.duplicateStep(id: step.id)
                    }
                }

                JadeIconButton(icon: .arrowUp, title: localize("a11y.step.moveUp"), size: 26, standAlone: false) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        orchestrator.mutateSelectedWorkflow { _ = $0.moveStepUp(id: step.id) }
                    }
                }
                .disabled(index == 0)

                JadeIconButton(icon: .arrowDown, title: localize("a11y.step.moveDown"), size: 26, standAlone: false) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        orchestrator.mutateSelectedWorkflow { _ = $0.moveStepDown(id: step.id) }
                    }
                }
                .disabled(index + 1 >= totalCount)

                JadeIconButton(icon: .trash, title: localize("a11y.step.remove"), size: 26, standAlone: false) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        orchestrator.mutateSelectedWorkflow { _ = $0.removeStep(id: step.id) }
                    }
                }
                .disabled(totalCount <= 1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: 520)
        .jadeSurface(.card, radius: 18, selected: isSelected)
        .jadeHoverTrigger()
        .draggable(step.id.uuidString) {
            HStack(spacing: 8) {
                JadeGlyph(icon(for: step.kind), size: 28)
                Text(stepTitle).font(JadeTypography.captionMedium)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .jadeSurface(.card, radius: 12)
        }
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, let draggedID = UUID(uuidString: raw), draggedID != step.id else {
                return false
            }
            withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                orchestrator.moveStep(id: draggedID, toIndex: index)
            }
            return true
        }
    }

    private func stepConnector(insertIndex: Int, stepRun: WorkflowStepRunRecord?) -> some View {
        HStack(spacing: 8) {
            VStack(spacing: 0) {
                Rectangle().fill(JadePalette.gemMid.opacity(0.65)).frame(width: 1.8, height: 10)
                Button {
                    operatorInsertIndex = insertIndex
                    operatorSearch = ""
                    operatorCategoryFilter = nil
                    showingOperatorPicker = true
                } label: {
                    JadeIcon(name: .plus, size: 11, style: .engraved, monochromeColor: JadePalette.deep)
                        .frame(width: 18, height: 18)
                        .jadeSurface(.card, radius: 9)
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .jadeTooltip(localize("flow.studio.action.insertStep"))
                Rectangle().fill(JadePalette.gemMid.opacity(0.65)).frame(width: 1.8, height: 10)
            }
            if let count = stepRun?.outputCount, let bytes = stepRun?.outputBytes {
                Text("\(count) · \(ToolboxByteFormatter.format(bytes))")
                    .font(JadeTypography.micro.monospacedDigit())
                    .foregroundStyle(JadePalette.muted)
            }
        }
        .frame(height: 38)
    }

    // MARK: - Searchable & Categorized Operator Picker (`FLOW-P1-05`)

    private func addStepTriggerButton(insertAt index: Int?) -> some View {
        JadePill(localize("flow.studio.action.addStep"), icon: .plus, emphasis: .soft, height: 36, horizontalPadding: 14) {
            operatorInsertIndex = index
            operatorSearch = ""
            operatorCategoryFilter = nil
            showingOperatorPicker = true
        }
        .jadePopover(isPresented: $showingOperatorPicker, edge: .top) {
            operatorPickerPopover
        }
    }

    private var allCatalogOperators: [FlowOperatorCatalogEntry] {
        var entries: [FlowOperatorCatalogEntry] = WorkflowStepTemplate.builtInTemplates.map { template in
            FlowOperatorCatalogEntry(
                id: "core.\(template.id)",
                title: localize(template.localizationKey),
                icon: JadeIconName.resolve(template.iconName, fallback: .flow),
                category: template.category,
                keywords: template.keywords,
                acceptedKinds: template.acceptedInputKinds,
                source: .builtIn(template),
                badgeText: nil
            )
        }
        for reg in orchestrator.availablePluginSteps {
            let desc = reg.descriptor
            entries.append(FlowOperatorCatalogEntry(
                id: "plugin.\(reg.id)",
                title: localize(desc.titleKey),
                icon: JadeIconName.resolve(desc.iconName, fallback: .plugins),
                category: desc.category,
                keywords: "\(desc.keywords) \(reg.pluginID)",
                acceptedKinds: desc.acceptedInputKinds,
                source: .plugin(reg),
                badgeText: reg.pluginID.hasPrefix("builtin.") ? nil : reg.pluginID
            ))
        }
        return entries
    }

    private var operatorPickerPopover: some View {
        let upstreamKinds: Set<AssetKind> = {
            guard let wf = orchestrator.selectedWorkflow else { return Set(AssetKind.allCases) }
            let idx = operatorInsertIndex ?? max(0, wf.steps.count - (wf.steps.last?.kind.isDeliveryStep == true ? 1 : 0))
            return wf.outputKinds(upToStepIndex: idx, pluginSteps: orchestrator.availablePluginSteps)
        }()

        let filtered = allCatalogOperators.filter { entry in
            if let cat = operatorCategoryFilter, entry.category != cat { return false }
            let q = operatorSearch.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return true }
            return matchesQuery(q, in: entry.title) || matchesQuery(q, in: entry.keywords)
        }.sorted { lhs, rhs in
            let lCompat = !lhs.acceptedKinds.isDisjoint(with: upstreamKinds)
            let rCompat = !rhs.acceptedKinds.isDisjoint(with: upstreamKinds)
            if lCompat != rCompat { return lCompat }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }

        return VStack(alignment: .leading, spacing: 10) {
            JadeTextField(
                placeholder: localize("flow.picker.searchPlaceholder"),
                text: $operatorSearch,
                height: 32,
                radius: 10,
                autoFocusOnAppear: true
            )

            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    JadePill(
                        localize("clipboard.filter.all"),
                        selected: operatorCategoryFilter == nil,
                        height: 26,
                        horizontalPadding: 10
                    ) {
                        operatorCategoryFilter = nil
                    }
                    ForEach(FlowOperatorCategory.allCases) { cat in
                        JadePill(
                            localize(cat.localizationKey),
                            icon: icon(for: cat),
                            selected: operatorCategoryFilter == cat,
                            height: 26,
                            horizontalPadding: 9
                        ) {
                            operatorCategoryFilter = cat
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)

            ScrollView {
                LazyVStack(spacing: 4) {
                    if filtered.isEmpty {
                        Text(localize("component.results.none"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .frame(maxWidth: .infinity, minHeight: 56)
                    } else {
                        ForEach(filtered) { entry in
                            let compatible = !entry.acceptedKinds.isDisjoint(with: upstreamKinds)
                            Button {
                                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                    switch entry.source {
                                    case .builtIn(let template):
                                        orchestrator.appendStep(template: template, at: operatorInsertIndex)
                                    case .plugin(let reg):
                                        orchestrator.appendPluginStep(reg, resolvedTitle: entry.title, at: operatorInsertIndex)
                                    }
                                    showingOperatorPicker = false
                                    inspectorTab = 0
                                }
                            } label: {
                                HStack(spacing: 9) {
                                    JadeGlyph(entry.icon, size: 28)
                                    Text(entry.title)
                                        .font(JadeTypography.label)
                                        .foregroundStyle(compatible ? JadePalette.ink : JadePalette.muted)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if compatible {
                                        JadeTagPill(title: localize("flow.picker.compatible"), material: .imperialEmerald, emphasis: .soft)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .jadeSurface(.inset, radius: 11)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxHeight: 280)
        }
        .padding(12)
        .frame(width: 360)
    }

    // MARK: - Trailing Inspector (`26.4%`): Parameters / Live Outputs & Trace

    private var inspectorColumn: some View {
        VStack(spacing: 12) {
            JadeSegmentedControl(
                titles: [localize("flow.tab.steps"), localize("flow.studio.outputsAndHistory")],
                jadeIcons: [.sliders, .runHistory],
                selection: $inspectorTab,
                style: .gem,
                height: 36,
                fontSize: 13
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if inspectorTab == 0 {
                        parametersInspectorBody
                    } else {
                        outputsAndHistoryBody
                    }
                }
                .padding(14)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .jadeSurface(.card, radius: 18)
            .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: inspectorTab)
            .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: orchestrator.selectedStep?.id)
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 21)
    }

    @ViewBuilder
    private var parametersInspectorBody: some View {
        if let step = orchestrator.selectedStep, let workflow = orchestrator.selectedWorkflow {
            HStack(spacing: 10) {
                JadeGlyph(icon(for: step.kind), size: 38)
                Text(displayTitle(for: step.kind))
                    .font(JadeTypography.sectionHeader)
                    .lineLimit(2)
                Spacer()
            }

            stepParametersInspector(step: step)

            JadeDivider(opacity: 0.14)

            HStack {
                Text(localize("flow.studio.inspector.timeout"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                Spacer()
                JadeDropdown(
                    label: localize("flow.studio.inspector.timeout"),
                    value: Binding(
                        get: { "\(Int(step.timeoutSeconds)) s" },
                        set: { raw in
                            let seconds = Int(raw.replacingOccurrences(of: " s", with: "")) ?? 30
                            orchestrator.mutateSelectedWorkflow { wf in
                                var copy = step
                                copy.timeoutSeconds = Double(seconds)
                                wf.updateStep(copy)
                            }
                        }
                    ),
                    options: ["10 s", "30 s", "60 s", "120 s"],
                    height: 32,
                    radius: 16,
                    fontSize: 13,
                    fixedWidth: 94
                )
            }

            HStack {
                Text(localize("flow.studio.inspector.failurePolicy"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                Spacer()
                JadeDropdown(
                    label: localize("flow.studio.inspector.failurePolicy"),
                    value: Binding(
                        get: { localize(workflow.failurePolicy.localizationKey) },
                        set: { title in
                            if let match = WorkflowFailurePolicy.allCases.first(where: { localize($0.localizationKey) == title }) {
                                orchestrator.mutateSelectedWorkflow { $0.failurePolicy = match }
                            }
                        }
                    ),
                    options: WorkflowFailurePolicy.allCases.map { localize($0.localizationKey) },
                    height: 32,
                    radius: 16,
                    fontSize: 12.5,
                    fixedWidth: 172
                )
            }

            HStack {
                Text(localize("flow.studio.inspector.itemErrorPolicy"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                Spacer()
                JadeDropdown(
                    label: localize("flow.studio.inspector.itemErrorPolicy"),
                    value: Binding(
                        get: { localize(workflow.itemErrorPolicy.localizationKey) },
                        set: { title in
                            if let match = WorkflowItemErrorPolicy.allCases.first(where: { localize($0.localizationKey) == title }) {
                                orchestrator.mutateSelectedWorkflow { $0.itemErrorPolicy = match }
                            }
                        }
                    ),
                    options: WorkflowItemErrorPolicy.allCases.map { localize($0.localizationKey) },
                    height: 32,
                    radius: 16,
                    fontSize: 12.5,
                    fixedWidth: 172
                )
            }

            if let onOpenShortcutSettings {
                JadeDivider(opacity: 0.14)
                HStack(spacing: 8) {
                    JadeIcon(name: .command, size: 15, style: .duoJade, useSemanticMaterial: true)
                    Text(shortcutDisplayForWorkflow?(workflow.id) ?? localize("flow.shortcut.unbound"))
                        .font(JadeTypography.caption.monospaced())
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer()
                    JadePill(localize("flow.shortcut.configure"), icon: .settings, emphasis: .soft, height: 28, horizontalPadding: 10) {
                        onOpenShortcutSettings()
                    }
                }
            }
        } else {
            Text(localize("flow.studio.inspector.title"))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.muted)
        }
    }

    @ViewBuilder
    private var outputsAndHistoryBody: some View {
        if !orchestrator.lastRunOutputs.isEmpty {
            JadeSectionHeader(localize("flow.outputs.latestTitle"), showsRule: true)
            VStack(spacing: 8) {
                ForEach(orchestrator.lastRunOutputs) { item in
                    outputPreviewCard(item)
                }
            }
            JadeDivider(opacity: 0.14)
        }

        JadeSectionHeader(localize("flow.studio.history.title"), showsRule: true)
        if orchestrator.runHistory.isEmpty {
            Text(localize("flow.studio.history.empty"))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.muted)
                .frame(maxWidth: .infinity, minHeight: 72)
        } else {
            VStack(spacing: 8) {
                ForEach(Array(orchestrator.runHistory.prefix(10))) { record in
                    historyRow(record)
                }
            }
        }
    }

    private func outputPreviewCard(_ item: WorkflowOutputPreviewItem) -> some View {
        let isCopied = copiedOutputID == item.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let thumbData = item.thumbnailData, let nsImage = Self.cachedPreviewThumbnail(id: item.id, data: thumbData) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    JadeGlyph(icon(for: item.kind), size: 34)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(JadeTypography.captionMedium)
                        .lineLimit(1)
                    Text(ToolboxByteFormatter.format(Int64(item.byteCount)))
                        .font(JadeTypography.micro.monospacedDigit())
                        .foregroundStyle(JadePalette.muted)
                }
                Spacer(minLength: 4)
            }

            if let snippet = item.textSnippet, !snippet.isEmpty {
                Text(snippet)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .lineLimit(3)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .jadeSurface(.card, radius: 10)
            }

            HStack(spacing: 6) {
                if let text = item.fullText, !text.isEmpty {
                    JadePill(
                        localize(isCopied ? "clipboard.copied" : "capture.action.copy"),
                        icon: isCopied ? .check : .copy,
                        emphasis: .soft,
                        height: 28,
                        horizontalPadding: 10
                    ) {
                        onCopyText(text)
                        copiedOutputID = item.id
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(900))
                            if copiedOutputID == item.id { copiedOutputID = nil }
                        }
                    }
                } else if item.kind == .image, let raw = item.rawData {
                    if let onCopyImage {
                        JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 28, horizontalPadding: 10) {
                            onCopyImage(raw)
                            onShowToast?(localize("clipboard.copied"), false)
                        }
                    }
                    if let onPinImage {
                        JadePill(localize("weft.action.hold"), icon: .pinOnScreen, emphasis: .soft, height: 28, horizontalPadding: 10) {
                            onPinImage(raw)
                        }
                    }
                }

                if let raw = item.rawData {
                    JadePill(localize("capture.action.save"), icon: .save, emphasis: .soft, height: 28, horizontalPadding: 10) {
                        saveOutputData(raw, suggestedName: item.title)
                    }
                }
            }
        }
        .padding(10)
        .jadeSurface(.inset, radius: 13)
        .onDrag {
            makeDragItemProvider(for: item)
        }
    }

    private func makeDragItemProvider(for item: WorkflowOutputPreviewItem) -> NSItemProvider {
        guard !orchestrator.isMistShieldActive() else { return NSItemProvider() }
        if let raw = item.rawData {
            let utType = UTType(filenameExtension: item.fileExtension) ?? .data
            let filename = item.title
            let provider = NSItemProvider()
            provider.suggestedName = filename
            provider.registerFileRepresentation(
                forTypeIdentifier: utType.identifier,
                fileOptions: [],
                visibility: .all
            ) { completion in
                let dir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("weave-flow-drag-\(UUID().uuidString)", isDirectory: true)
                do {
                    try FileManager.default.createDirectory(
                        at: dir,
                        withIntermediateDirectories: true,
                        attributes: [.posixPermissions: 0o700]
                    )
                    let safeName = (filename as NSString).lastPathComponent
                    let fileURL = dir.appendingPathComponent(safeName.isEmpty ? "output.dat" : safeName)
                    try raw.write(to: fileURL, options: .atomic)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
                    completion(fileURL, false, nil)
                    Task.detached(priority: .utility) {
                        try? await Task.sleep(for: .seconds(120))
                        try? FileManager.default.removeItem(at: dir)
                    }
                } catch {
                    try? FileManager.default.removeItem(at: dir)
                    completion(nil, false, error)
                }
                return nil
            }
            if let text = item.fullText {
                provider.registerObject(text as NSString, visibility: .all)
            }
            return provider
        }
        if let text = item.fullText {
            return NSItemProvider(object: text as NSString)
        }
        return NSItemProvider()
    }

    private static let previewThumbnailCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 48
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    private static func cachedPreviewThumbnail(id: UUID, data: Data) -> NSImage? {
        cachedPreviewThumbnail(keyID: id.uuidString, data: data)
    }

    private static func cachedPreviewThumbnail(keyID: String, data: Data) -> NSImage? {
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

    // MARK: - Step Parameters Inspector

    @ViewBuilder
    private func stepParametersInspector(step: WorkflowStep) -> some View {
        switch step.kind {
        case .filterItems(let allowedKinds, let minKB, let maxKB, let nameContains):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(AssetKind.allCases, id: \.self) { kind in
                    let isOn = allowedKinds.contains(kind)
                    Toggle(localize(kindLocalizationKey(for: kind)), isOn: Binding(
                        get: { isOn },
                        set: { checked in
                            var updated = allowedKinds
                            if checked { updated.insert(kind) } else { updated.remove(kind) }
                            updateStepKind(step, to: .filterItems(allowedKinds: updated, minKB: minKB, maxKB: maxKB, nameContains: nameContains))
                        }
                    ))
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)
                }

                JadeTextField(
                    placeholder: localize("flow.filter.nameContainsPlaceholder"),
                    text: Binding(
                        get: { nameContains },
                        set: { updateStepKind(step, to: .filterItems(allowedKinds: allowedKinds, minKB: minKB, maxKB: maxKB, nameContains: $0)) }
                    ),
                    height: 32
                )
            }

        case .ocrExtract(let languages, let cleanWraps):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(OCRLanguageOption.allCases) { lang in
                    let isOn = languages.contains(lang)
                    Toggle(lang.displayName, isOn: Binding(
                        get: { isOn },
                        set: { checked in
                            var updatedLangs = languages
                            if checked, !updatedLangs.contains(lang) {
                                updatedLangs.append(lang)
                            } else if !checked {
                                updatedLangs.removeAll { $0 == lang }
                            }
                            updateStepKind(step, to: .ocrExtract(languages: updatedLangs, cleanLineWraps: cleanWraps))
                        }
                    ))
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)
                }
                Toggle(localize("flow.step.cleanLineBreaks"), isOn: Binding(
                    get: { cleanWraps },
                    set: { updateStepKind(step, to: .ocrExtract(languages: languages, cleanLineWraps: $0)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)
            }

        case .cleanText(let mergeWraps, let trimWS, let collapseBlanks):
            VStack(alignment: .leading, spacing: 8) {
                Toggle(localize("flow.step.cleanLineBreaks"), isOn: Binding(
                    get: { mergeWraps },
                    set: { updateStepKind(step, to: .cleanText(mergeLineWraps: $0, trimWhitespace: trimWS, collapseBlankLines: collapseBlanks)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)

                Toggle(localize("flow.studio.param.trimWhitespace"), isOn: Binding(
                    get: { trimWS },
                    set: { updateStepKind(step, to: .cleanText(mergeLineWraps: mergeWraps, trimWhitespace: $0, collapseBlankLines: collapseBlanks)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)

                Toggle(localize("flow.studio.param.collapseBlanks"), isOn: Binding(
                    get: { collapseBlanks },
                    set: { updateStepKind(step, to: .cleanText(mergeLineWraps: mergeWraps, trimWhitespace: trimWS, collapseBlankLines: $0)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)
            }

        case .convertImage(let format, let quality, let maxDim, let stripMeta):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(localize("toolbox.image.format"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer()
                    JadeDropdown(
                        label: localize("toolbox.image.format"),
                        value: Binding(
                            get: { format.displayName },
                            set: { name in
                                if let f = ImageOutputFormat.allCases.first(where: { $0.displayName == name }) {
                                    updateStepKind(step, to: .convertImage(format: f, compressionQuality: quality, maxPixelDimension: maxDim, stripMetadata: stripMeta))
                                }
                            }
                        ),
                        options: ImageOutputFormat.allCases.map(\.displayName),
                        height: 32,
                        radius: 16,
                        fontSize: 13,
                        fixedWidth: 102
                    )
                }

                HStack {
                    Text(localize("toolbox.image.originalSize"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer()
                    JadeDropdown(
                        label: localize("toolbox.image.originalSize"),
                        value: Binding(
                            get: { dimensionLabel(maxDim) },
                            set: { label in
                                updateStepKind(step, to: .convertImage(format: format, compressionQuality: quality, maxPixelDimension: dimensionValue(from: label), stripMetadata: stripMeta))
                            }
                        ),
                        options: dimensionOptions,
                        height: 32,
                        radius: 16,
                        fontSize: 13,
                        fixedWidth: 118
                    )
                }

                if format.supportsLossyQuality {
                    HStack(spacing: 8) {
                        Text(localize("toolbox.image.quality"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                        JadeSlider(
                            label: localize("toolbox.image.quality"),
                            value: Binding(
                                get: { quality * 100.0 },
                                set: { pct in
                                    updateStepKind(step, to: .convertImage(format: format, compressionQuality: pct / 100.0, maxPixelDimension: maxDim, stripMetadata: stripMeta))
                                }
                            ),
                            range: 20...100,
                            step: 5,
                            display: "\(Int((quality * 100).rounded()))%",
                            readoutWidth: 46
                        )
                    }
                }

                Toggle(localize("toolbox.image.stripMetadata"), isOn: Binding(
                    get: { stripMeta },
                    set: { updateStepKind(step, to: .convertImage(format: format, compressionQuality: quality, maxPixelDimension: maxDim, stripMetadata: $0)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)
            }

        case .captureSmartRedact(let styleRaw, let includeFaces):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(localize("flow.step.kind.captureSmartRedact"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer()
                    JadeDropdown(
                        label: localize("flow.step.kind.captureSmartRedact"),
                        value: Binding(
                            get: { redactStyleLabel(styleRaw) },
                            set: { label in
                                updateStepKind(step, to: .captureSmartRedact(styleRaw: redactStyleRaw(from: label), includeFaces: includeFaces))
                            }
                        ),
                        options: redactStyleOptions,
                        height: 32,
                        radius: 16,
                        fontSize: 13,
                        fixedWidth: 136
                    )
                }

                Toggle(localize("flow.capture.includeFaces"), isOn: Binding(
                    get: { includeFaces },
                    set: { updateStepKind(step, to: .captureSmartRedact(styleRaw: styleRaw, includeFaces: $0)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)
            }

        case .captureGalleryFrame(let backdropRaw, let aspectRaw, let chromeRaw, let autoBalance, let sealEnabled):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(localize("capture.frame.sectionTitle"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer()
                    JadeDropdown(
                        label: localize("capture.frame.sectionTitle"),
                        value: Binding(
                            get: { frameBackdropLabel(backdropRaw) },
                            set: { label in
                                updateStepKind(step, to: .captureGalleryFrame(backdropRaw: frameBackdropRaw(from: label), aspectRaw: aspectRaw, chromeRaw: chromeRaw, autoBalance: autoBalance, sealEnabled: sealEnabled))
                            }
                        ),
                        options: frameBackdropOptions,
                        height: 32,
                        radius: 16,
                        fontSize: 13,
                        fixedWidth: 142
                    )
                }

                Toggle(localize("capture.frame.autoBalance"), isOn: Binding(
                    get: { autoBalance },
                    set: { updateStepKind(step, to: .captureGalleryFrame(backdropRaw: backdropRaw, aspectRaw: aspectRaw, chromeRaw: chromeRaw, autoBalance: $0, sealEnabled: sealEnabled)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)

                Toggle(localize("capture.frame.vermilionSeal"), isOn: Binding(
                    get: { sealEnabled },
                    set: { updateStepKind(step, to: .captureGalleryFrame(backdropRaw: backdropRaw, aspectRaw: aspectRaw, chromeRaw: chromeRaw, autoBalance: autoBalance, sealEnabled: $0)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)
            }

        case .captureStitchImages(let axis, let spacing):
            VStack(alignment: .leading, spacing: 8) {
                JadeSegmentedControl(
                    titles: [localize("flow.capture.stitchVertical"), localize("flow.capture.stitchHorizontal")],
                    selection: Binding(
                        get: { axis == .vertical ? 0 : 1 },
                        set: { updateStepKind(step, to: .captureStitchImages(axis: $0 == 0 ? .vertical : .horizontal, spacing: spacing)) }
                    ),
                    style: .gem,
                    height: 32,
                    fontSize: 13,
                    maxWidth: 176
                )

                HStack(spacing: 8) {
                    Text(localize("flow.capture.stitchSpacing"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    JadeSlider(
                        label: localize("flow.capture.stitchSpacing"),
                        value: Binding(
                            get: { Double(spacing) },
                            set: { updateStepKind(step, to: .captureStitchImages(axis: axis, spacing: Int($0.rounded()))) }
                        ),
                        range: 0...64,
                        step: 4,
                        display: "\(spacing) px",
                        readoutWidth: 50
                    )
                }
            }

        case .captureExportPDF(let documentBaseName):
            JadeTextField(
                placeholder: "WeavePivot-Captures",
                text: Binding(
                    get: { documentBaseName },
                    set: { updateStepKind(step, to: .captureExportPDF(documentBaseName: $0)) }
                ),
                height: 32
            )

        case .renamePattern(let template):
            VStack(alignment: .leading, spacing: 8) {
                JadeTextField(
                    placeholder: "weave_{date}_{index}",
                    text: Binding(
                        get: { template },
                        set: { updateStepKind(step, to: .renamePattern(template: $0)) }
                    ),
                    monospaced: true,
                    height: 32
                )
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach(WorkflowFilenameFormatter.availableTokens, id: \.self) { token in
                            JadePill(token, emphasis: .soft, height: 24, horizontalPadding: 8) {
                                updateStepKind(step, to: .renamePattern(template: template + token))
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                Text(WorkflowFilenameFormatter.format(template: template, originalStem: "asset", fileExtension: "png", sourceApp: "Figma", oneBasedIndex: 1) + ".png")
                    .font(JadeTypography.caption.monospacedDigit())
                    .foregroundStyle(JadePalette.muted)
            }

        case .bundleZip(let archiveBaseName):
            JadeTextField(
                placeholder: "WeavePivot-Workflow",
                text: Binding(
                    get: { archiveBaseName },
                    set: { updateStepKind(step, to: .bundleZip(archiveBaseName: $0)) }
                ),
                height: 32
            )

        case .deliverOutput(let copyText, let saveDesk, let exportDir):
            VStack(alignment: .leading, spacing: 8) {
                Toggle(localize("flow.step.pasteboard"), isOn: Binding(
                    get: { copyText },
                    set: { updateStepKind(step, to: .deliverOutput(copyTextToPasteboard: $0, saveToDesk: saveDesk, exportDirectoryPath: exportDir)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)

                Toggle(localize("island.action.desk"), isOn: Binding(
                    get: { saveDesk },
                    set: { updateStepKind(step, to: .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: $0, exportDirectoryPath: exportDir)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)

                HStack(spacing: 6) {
                    JadePill(localize("flow.studio.param.chooseFolder"), icon: .folderOpen, emphasis: .soft, height: 30, horizontalPadding: 10) {
                        presentDirectoryPicker { selectedPath in
                            updateStepKind(step, to: .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: saveDesk, exportDirectoryPath: selectedPath))
                        }
                    }
                    if let exportDir, !exportDir.isEmpty {
                        Text(URL(fileURLWithPath: exportDir).lastPathComponent)
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .lineLimit(1)
                        JadeIconButton(icon: .xmark, title: localize("a11y.folder.clear"), size: 24) {
                            updateStepKind(step, to: .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: saveDesk, exportDirectoryPath: nil))
                        }
                    }
                }
            }

        case .pluginStep(let pluginID, let stepID, let title, let params):
            let descriptor = orchestrator.pluginStepDescriptor(pluginID: pluginID, stepID: stepID)
            VStack(alignment: .leading, spacing: 9) {
                if !pluginID.hasPrefix("builtin.") {
                    JadeTagPill(title: pluginID, icon: .plugins, material: .blueWater, emphasis: .soft)
                }
                if let fields = descriptor?.parameters, !fields.isEmpty {
                    ForEach(fields) { field in
                        pluginStepParameterField(
                            field: field,
                            step: step,
                            pluginID: pluginID,
                            stepID: stepID,
                            title: title,
                            params: params
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func pluginStepParameterField(
        field: PluginSettingField,
        step: WorkflowStep,
        pluginID: String,
        stepID: String,
        title: String,
        params: [String: PluginSettingValue]
    ) -> some View {
        switch field.control {
        case .toggle(let defaultValue):
            Toggle(localize(field.titleKey), isOn: Binding(
                get: { params[field.id]?.boolValue ?? defaultValue },
                set: { flag in
                    var updated = params
                    updated[field.id] = .bool(flag)
                    updateStepKind(step, to: .pluginStep(pluginID: pluginID, stepID: stepID, title: title, parameters: updated))
                }
            ))
            .toggleStyle(.jadeCheckbox)
            .font(JadeTypography.label)

        case .text(let placeholderKey, let defaultValue, let monospaced):
            VStack(alignment: .leading, spacing: 4) {
                Text(localize(field.titleKey))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                JadeTextField(
                    placeholder: localize(placeholderKey),
                    text: Binding(
                        get: { params[field.id]?.stringValue ?? defaultValue },
                        set: { value in
                            var updated = params
                            updated[field.id] = .string(value)
                            updateStepKind(step, to: .pluginStep(pluginID: pluginID, stepID: stepID, title: title, parameters: updated))
                        }
                    ),
                    monospaced: monospaced,
                    height: 32
                )
            }

        case .segmented(let options, let defaultID):
            let currentID = params[field.id]?.stringValue ?? defaultID
            VStack(alignment: .leading, spacing: 4) {
                Text(localize(field.titleKey))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                JadeSegmentedControl(
                    titles: options.map { localize($0.titleKey) },
                    selection: Binding(
                        get: { options.firstIndex(where: { $0.id == currentID }) ?? 0 },
                        set: { idx in
                            guard options.indices.contains(idx) else { return }
                            var updated = params
                            updated[field.id] = .string(options[idx].id)
                            updateStepKind(step, to: .pluginStep(pluginID: pluginID, stepID: stepID, title: title, parameters: updated))
                        }
                    ),
                    style: .celadon,
                    height: 30,
                    fontSize: 12.5,
                    maxWidth: 224
                )
            }

        case .dropdown(let options, let defaultID):
            let currentID = params[field.id]?.stringValue ?? defaultID
            HStack {
                Text(localize(field.titleKey))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                Spacer()
                JadeDropdown(
                    label: localize(field.titleKey),
                    value: Binding(
                        get: {
                            let match = options.first(where: { $0.id == currentID }) ?? options.first
                            return match.map { localize($0.titleKey) } ?? ""
                        },
                        set: { chosen in
                            guard let match = options.first(where: { localize($0.titleKey) == chosen }) else { return }
                            var updated = params
                            updated[field.id] = .string(match.id)
                            updateStepKind(step, to: .pluginStep(pluginID: pluginID, stepID: stepID, title: title, parameters: updated))
                        }
                    ),
                    options: options.map { localize($0.titleKey) },
                    height: 32,
                    radius: 16,
                    fontSize: 13,
                    fixedWidth: 136
                )
            }

        case .slider(let minVal, let maxVal, let stepSize, let unit, let defaultValue):
            let current = params[field.id]?.doubleValue ?? defaultValue
            VStack(alignment: .leading, spacing: 4) {
                Text(localize(field.titleKey))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                JadeSlider(
                    label: localize(field.titleKey),
                    value: Binding(
                        get: { params[field.id]?.doubleValue ?? defaultValue },
                        set: { newVal in
                            var updated = params
                            updated[field.id] = .double(newVal)
                            updateStepKind(step, to: .pluginStep(pluginID: pluginID, stepID: stepID, title: title, parameters: updated))
                        }
                    ),
                    range: minVal...maxVal,
                    step: stepSize,
                    display: stepSize >= 1 ? "\(Int(current.rounded()))\(unit)" : String(format: "%.2f%@", current, unit),
                    readoutWidth: 58
                )
            }

        case .multiSelect(let options, let defaultIDs):
            let selectedSet = Set(params[field.id]?.stringListValue ?? defaultIDs)
            VStack(alignment: .leading, spacing: 6) {
                Text(localize(field.titleKey))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                HStack(spacing: 6) {
                    ForEach(options) { opt in
                        let active = selectedSet.contains(opt.id)
                        JadePill(localize(opt.titleKey), selected: active, height: 26, horizontalPadding: 9) {
                            var next = selectedSet
                            if active { next.remove(opt.id) } else { next.insert(opt.id) }
                            var updated = params
                            updated[field.id] = .stringList(Array(next).sorted())
                            updateStepKind(step, to: .pluginStep(pluginID: pluginID, stepID: stepID, title: title, parameters: updated))
                        }
                    }
                }
            }

        case .folderPicker(let placeholderKey):
            let folderPath = params[field.id]?.stringValue ?? ""
            HStack(spacing: 6) {
                JadePill(localize(placeholderKey), icon: .folderOpen, emphasis: .soft, height: 30, horizontalPadding: 10) {
                    presentDirectoryPicker { chosen in
                        var updated = params
                        updated[field.id] = .string(chosen)
                        updateStepKind(step, to: .pluginStep(pluginID: pluginID, stepID: stepID, title: title, parameters: updated))
                    }
                }
                if !folderPath.isEmpty {
                    Text(URL(fileURLWithPath: folderPath).lastPathComponent)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .lineLimit(1)
                }
            }

        case .templateText(let placeholderKey, let defaultValue, let tokens):
            let current = params[field.id]?.stringValue ?? defaultValue
            VStack(alignment: .leading, spacing: 6) {
                Text(localize(field.titleKey))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                JadeTextField(
                    placeholder: localize(placeholderKey),
                    text: Binding(
                        get: { params[field.id]?.stringValue ?? defaultValue },
                        set: { value in
                            var updated = params
                            updated[field.id] = .string(value)
                            updateStepKind(step, to: .pluginStep(pluginID: pluginID, stepID: stepID, title: title, parameters: updated))
                        }
                    ),
                    monospaced: true,
                    height: 32
                )
                if !tokens.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 5) {
                            ForEach(tokens, id: \.self) { token in
                                JadePill(token, emphasis: .soft, height: 24, horizontalPadding: 8) {
                                    var updated = params
                                    updated[field.id] = .string(current + token)
                                    updateStepKind(step, to: .pluginStep(pluginID: pluginID, stepID: stepID, title: title, parameters: updated))
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }

        case .permissionLink, .secret:
            EmptyView()
        }
    }

    private func historyRow(_ record: WorkflowRunRecord) -> some View {
        let timeString = Self.timeFormatter.string(from: record.startedAt)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("\(timeString) · \(record.workflowName)")
                    .font(JadeTypography.captionMedium.monospacedDigit())
                    .lineLimit(1)
                Spacer()
                StatusBadge(
                    kind: statusBadgeKind(for: record.state),
                    text: "\(localize(taskStatusKey(for: record.state))) · \(String(format: "%.2fs", record.durationSeconds))"
                )
            }
            if record.state == .failed {
                HStack(spacing: 6) {
                    if let err = record.errorSummary {
                        Text(err)
                            .font(JadeTypography.micro)
                            .foregroundStyle(JadePalette.error)
                            .lineLimit(2)
                    }
                    Spacer()
                    JadePill(localize("flow.studio.action.retry"), icon: .refresh, emphasis: .soft, height: 26, horizontalPadding: 10) {
                        Task { @MainActor in _ = await orchestrator.retryRun(runID: record.id) }
                    }
                }
            }
        }
        .padding(9)
        .jadeSurface(.inset, radius: 12)
    }

    // MARK: - Drag/Drop, Import/Export & File Dialogs

    private func handleInputDrop(providers: [NSItemProvider]) -> Bool {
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

    private func importWeaveFlowFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let jsonType = UTType(filenameExtension: "weaveflow") ?? UTType(filenameExtension: "json") {
            panel.allowedContentTypes = [jsonType, .json]
        }
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else {
            return
        }
        do {
            let result = try orchestrator.importWorkflow(from: data, activePluginIDs: activePluginIDs)
            if result.missingPluginIDs.isEmpty {
                onShowToast?(localize("flow.import.succeeded"), false)
            } else {
                onShowToast?(localize("flow.import.missingPlugins"), true)
            }
        } catch {
            onShowToast?(localize("flow.import.failed"), true)
        }
    }

    private func exportWeaveFlowFile(workflow: SerialWorkflowDefinition) {
        guard let data = try? orchestrator.exportWorkflowData(id: workflow.id) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(workflowDisplayName(workflow)).weaveflow"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                onShowToast?(localize("flow.export.succeeded"), false)
            } catch {
                onShowToast?(localize("flow.export.failed"), true)
            }
        }
    }

    private func saveOutputData(_ data: Data, suggestedName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                onShowToast?(localize("flow.export.succeeded"), false)
            } catch {
                onShowToast?(localize("flow.export.failed"), true)
            }
        }
    }

    private func presentFilePicker(_ onPicked: @escaping @MainActor ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            onPicked(panel.urls)
        }
    }

    private func presentDirectoryPicker(_ onPicked: @escaping @MainActor (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            onPicked(url.path)
        }
    }

    // MARK: - Display & Icon Helpers (100% Unique Icons per JUI-15)

    private func displayTitle(for kind: WorkflowStepKind) -> String {
        if case .pluginStep(let pluginID, let stepID, let title, _) = kind {
            if let desc = orchestrator.pluginStepDescriptor(pluginID: pluginID, stepID: stepID) {
                return localize(desc.titleKey)
            }
            if !title.isEmpty { return title }
        }
        return localize(kind.template.localizationKey)
    }

    private func byteDeltaLabel(for stepRun: WorkflowStepRunRecord?) -> String? {
        guard let stepRun, stepRun.state == .succeeded,
              let inBytes = stepRun.inputBytes, let outBytes = stepRun.outputBytes,
              inBytes > 0, inBytes != outBytes else {
            return nil
        }
        let pct = Int(((Double(outBytes - inBytes) / Double(inBytes)) * 100.0).rounded())
        if pct == 0 { return nil }
        return pct < 0 ? "\(pct)%" : "+\(pct)%"
    }

    private var dimensionOptions: [String] {
        [localize("toolbox.image.originalSize"), "2560 px", "1920 px", "1280 px"]
    }

    private func dimensionLabel(_ value: Int?) -> String {
        guard let value else { return localize("toolbox.image.originalSize") }
        return "\(value) px"
    }

    private func dimensionValue(from label: String) -> Int? {
        if label == localize("toolbox.image.originalSize") { return nil }
        return Int(label.replacingOccurrences(of: " px", with: ""))
    }

    private var redactStyleOptions: [String] {
        [
            localize("capture.redact.style.mosaic"),
            localize("capture.redact.style.solid"),
            localize("capture.redact.style.blur"),
            localize("capture.redact.style.erase")
        ]
    }

    private func redactStyleLabel(_ raw: String) -> String {
        switch raw {
        case "solidObsidian": localize("capture.redact.style.solid")
        case "gaussianBlur": localize("capture.redact.style.blur")
        case "seamlessErase": localize("capture.redact.style.erase")
        default: localize("capture.redact.style.mosaic")
        }
    }

    private func redactStyleRaw(from label: String) -> String {
        if label == localize("capture.redact.style.solid") { return "solidObsidian" }
        if label == localize("capture.redact.style.blur") { return "gaussianBlur" }
        if label == localize("capture.redact.style.erase") { return "seamlessErase" }
        return "secureMosaic"
    }

    private var frameBackdropOptions: [String] {
        [
            localize("capture.frame.backdrop.songCeladon"),
            localize("capture.frame.backdrop.xuanPaperInk"),
            localize("capture.frame.backdrop.bambooShadow"),
            localize("capture.frame.backdrop.obsidianGold")
        ]
    }

    private func frameBackdropLabel(_ raw: String) -> String {
        switch raw {
        case "xuanPaperInk": localize("capture.frame.backdrop.xuanPaperInk")
        case "bambooShadow": localize("capture.frame.backdrop.bambooShadow")
        case "obsidianGold": localize("capture.frame.backdrop.obsidianGold")
        default: localize("capture.frame.backdrop.songCeladon")
        }
    }

    private func frameBackdropRaw(from label: String) -> String {
        if label == localize("capture.frame.backdrop.xuanPaperInk") { return "xuanPaperInk" }
        if label == localize("capture.frame.backdrop.bambooShadow") { return "bambooShadow" }
        if label == localize("capture.frame.backdrop.obsidianGold") { return "obsidianGold" }
        return "songCeladon"
    }

    private func kindLocalizationKey(for kind: AssetKind) -> String {
        switch kind {
        case .image: "clipboard.filter.image"
        case .text: "clipboard.filter.text"
        case .file: "clipboard.filter.file"
        case .link: "clipboard.filter.link"
        }
    }

    private func icon(for kind: AssetKind) -> JadeIconName {
        switch kind {
        case .image: .image
        case .text: .text
        case .file: .files
        case .link: .link
        }
    }

    private func icon(for category: FlowOperatorCategory) -> JadeIconName {
        switch category {
        case .imageMedia: .image
        case .document: .document
        case .textClean: .textClean
        case .devData: .code
        case .automation: .flow
        case .plugin: .plugins
        }
    }

    private func icon(for kind: WorkflowStepKind) -> JadeIconName {
        switch kind {
        case .filterItems: .sortFilter
        case .ocrExtract: .ocr
        case .cleanText: .textClean
        case .convertImage: .convert
        case .captureSmartRedact: .mosaic
        case .captureGalleryFrame: .galleryFrame
        case .captureStitchImages: .imageStitch
        case .captureExportPDF: .filePDF
        case .renamePattern: .batchRename
        case .bundleZip: .archive
        case .deliverOutput: .export
        case .pluginStep(let pluginID, let stepID, _, _):
            orchestrator.pluginStepDescriptor(pluginID: pluginID, stepID: stepID)
                .map { JadeIconName.resolve($0.iconName, fallback: .plugins) } ?? .plugins
        }
    }

    private func updateStepKind(_ step: WorkflowStep, to newKind: WorkflowStepKind) {
        orchestrator.mutateSelectedWorkflow { wf in
            var copy = step
            copy.kind = newKind
            wf.updateStep(copy)
        }
    }

    private func stepSummary(for step: WorkflowStep) -> String? {
        switch step.kind {
        case .filterItems(let kinds, _, _, let contains):
            let base = kinds.map { localize(kindLocalizationKey(for: $0)) }.sorted().joined(separator: " · ")
            return contains.isEmpty ? base : "\(base) · \(contains)"
        case .ocrExtract(let langs, _):
            return langs.isEmpty ? nil : langs.map(\.displayName).joined(separator: " · ")
        case .cleanText:
            return nil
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
        case .pluginStep(_, _, _, let params):
            if let mode = params["mode"]?.stringValue { return mode }
            if let target = params["targetFormat"]?.stringValue { return target.uppercased() }
            if let kb = params["targetKB"]?.doubleValue { return "≤ \(Int(kb.rounded())) KB" }
            return nil
        }
    }

    private func statusBadgeKind(for state: TaskState) -> StatusBadge.Kind {
        switch state {
        case .queued, .running: .running
        case .succeeded: .succeeded
        case .failed: .error
        case .cancelled: .paused
        }
    }

    private func taskStatusKey(for state: TaskState) -> String {
        switch state {
        case .queued, .running: "desk.task.status.running"
        case .succeeded: "desk.task.status.succeeded"
        case .failed: "desk.task.status.failed"
        case .cancelled: "desk.task.status.cancelled"
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}
