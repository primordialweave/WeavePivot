import AppKit
import SwiftUI

public enum FlowWorkspaceMode: String, CaseIterable, Hashable, Sendable {
    case presets
    case studio
}

/// V0.2–V0.3 Weave Flow Hub (`FLOW-01` Preset Center + `FLOW-02` Configurable Serial Studio)
/// rendered in the unified 3-column Jade layout (`15.6% / .infinity / 26.4%`).
public struct FlowHubView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var workflowListNamespace
    @Bindable var runner: FlowPresetRunner
    @Bindable var orchestrator: WorkflowOrchestrator
    let localize: (String) -> String
    let onCopyText: @MainActor (String) -> Void
    let onWorkspaceModeChanged: (@MainActor (FlowWorkspaceMode) -> Void)?

    @State private var workspaceMode: FlowWorkspaceMode
    @State private var inspectorTab: Int = 0
    @State private var copiedOCRText = false

    public init(
        runner: FlowPresetRunner,
        orchestrator: WorkflowOrchestrator,
        initialWorkspaceMode: FlowWorkspaceMode = .studio,
        onWorkspaceModeChanged: (@MainActor (FlowWorkspaceMode) -> Void)? = nil,
        localize: @escaping (String) -> String,
        onCopyText: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self.runner = runner
        self.orchestrator = orchestrator
        self.localize = localize
        self.onCopyText = onCopyText
        self.onWorkspaceModeChanged = onWorkspaceModeChanged
        self._workspaceMode = State(initialValue: initialWorkspaceMode)
    }

    public var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                libraryColumn
                    .frame(width: geometry.size.width * JadeLayout.leadingColumnRatio)
                    .frame(maxHeight: .infinity)

                canvasColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                inspectorColumn
                    .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(JadePalette.ink)
        .onChange(of: workspaceMode) { _, mode in
            onWorkspaceModeChanged?(mode)
        }
        .task {
            runner.observeTasks()
        }
    }

    // MARK: - Leading Column (`15.6%`)

    private var libraryColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSegmentedControl(
                titles: [localize("flow.mode.studio"), localize("flow.mode.presets")],
                selection: Binding(
                    get: { workspaceMode == .studio ? 0 : 1 },
                    set: { next in
                        withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                            workspaceMode = next == 0 ? .studio : .presets
                        }
                    }
                ),
                style: .gem,
                height: 36,
                fontSize: 13.5
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(spacing: 3) {
                        ForEach(orchestrator.workflows) { workflow in
                            let selected = workspaceMode == .studio && orchestrator.selectedWorkflowID == workflow.id
                            JadeSelectableRow(
                                workflow.name,
                                selected: selected,
                                height: 42,
                                radius: 11,
                                fontSize: 14.5,
                                horizontalPadding: 8,
                                spacing: 7,
                                selectionNamespace: workflowListNamespace,
                                selectionMatchID: "flow-workflow-selection"
                            ) {
                                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                    orchestrator.selectedWorkflowID = workflow.id
                                    workspaceMode = .studio
                                }
                            } leading: {
                                JadeIcon(
                                    name: .flow,
                                    size: 21,
                                    style: selected ? .relief : .duoJade,
                                    useSemanticMaterial: true
                                )
                                .frame(width: 22)
                            } trailing: {
                                JadeBadge(
                                    count: workflow.steps.count,
                                    style: selected ? .selected : .subtle,
                                    compact: true
                                )
                            }
                        }
                    }
                    .padding(5)
                    .jadeSurface(.inset, radius: 15)

                    HStack(spacing: 6) {
                        JadeSectionHeader(localize("flow.mode.presets"), showsRule: true)
                        JadeIconButton(icon: .plus, title: localize("flow.studio.action.newWorkflow"), size: 28) {
                            _ = orchestrator.createNewWorkflow(name: localize("flow.studio.defaultName"))
                            workspaceMode = .studio
                        }
                    }

                    VStack(spacing: 8) {
                        presetQuickCard(
                            id: .captureExtractClean,
                            icon: .ocr,
                            title: localize("flow.preset.captureOCR.title")
                        )
                        presetQuickCard(
                            id: .batchConvertImages,
                            icon: .convert,
                            title: localize("flow.preset.batchConvert.title")
                        )
                        presetQuickCard(
                            id: .bundleArchiveZip,
                            icon: .archive,
                            title: localize("flow.preset.bundleZip.title")
                        )
                    }
                }
            }
            .scrollIndicators(.hidden)

            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 20)
    }

    private func presetQuickCard(id: FlowPresetID, icon: JadeIconName, title: String) -> some View {
        let isSelected = workspaceMode == .presets && runner.selectedPreset == id
        return Button {
            withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                runner.selectedPreset = id
                workspaceMode = .presets
            }
        } label: {
            HStack(spacing: 8) {
                JadeGlyph(icon, size: 34)
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jadeSurface(.card, radius: 14, selected: isSelected)
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .jadeHoverTrigger()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Center Canvas Column (`.infinity`)

    private var canvasColumn: some View {
        ZStack {
            if workspaceMode == .studio {
                VStack(spacing: 10) {
                    studioBar
                    studioCanvas
                }
                .transition(reduceMotion ? .identity : .opacity)
            } else {
                VStack(spacing: 10) {
                    presetsBar
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            presetsContent
                        }
                        .padding(4)
                    }
                    .scrollIndicators(.hidden)
                }
                .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 22)
        .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: workspaceMode)
    }

    private var studioBar: some View {
        let stagedCount = orchestrator.stagedAssetIDs.count
        return HStack(spacing: 8) {
            JadeGlyph(.flow, size: 38)

            JadeTextField(
                placeholder: localize("flow.studio.namePlaceholder"),
                text: Binding(
                    get: { orchestrator.selectedWorkflow?.name ?? "" },
                    set: { next in
                        orchestrator.mutateSelectedWorkflow { $0.name = next }
                    }
                ),
                height: 32,
                radius: 10
            )
            .frame(maxWidth: 210)

            if stagedCount > 0 {
                JadeStatusPill(text: "\(stagedCount) \(localize("desk.selection.count"))", active: true)
                JadeIconButton(icon: .broom, title: localize("component.search.clear"), size: 30) {
                    runner.clearStagedAssets()
                    orchestrator.clearStagedAssets()
                }
            }

            Spacer(minLength: 4)

            if orchestrator.workflows.count > 1, let currentID = orchestrator.selectedWorkflow?.id {
                JadeIconButton(icon: .trash, title: localize("a11y.workflow.delete"), size: 34) {
                    orchestrator.deleteWorkflow(id: currentID)
                }
            }

            if orchestrator.activeRun != nil {
                JadePill(localize("component.action.cancel"), icon: .stop, emphasis: .regular, height: 38, horizontalPadding: 14) {
                    Task { await orchestrator.cancelActiveRun() }
                }
            } else {
                JadePill(
                    localize("flow.studio.action.saveAndRun"),
                    icon: .play,
                    selected: true,
                    height: 38,
                    horizontalPadding: 14
                ) {
                    Task { _ = await orchestrator.runSelectedWorkflow() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!orchestrator.validationIssues.isEmpty || orchestrator.selectedWorkflow == nil)
            }
        }
        .frame(minHeight: 40)
    }

    private var studioCanvas: some View {
        ZStack(alignment: .top) {
            Canvas { context, size in
                for x in stride(from: 8.0, to: Double(size.width), by: 13) {
                    for y in stride(from: 9.0, to: Double(size.height), by: 13) {
                        let dot = CGRect(x: x, y: y, width: 1.2, height: 1.2)
                        context.fill(Path(ellipseIn: dot), with: .color(JadePalette.gemMid.opacity(0.22)))
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            ScrollView {
                VStack(spacing: 0) {
                    if let firstIssue = orchestrator.validationIssues.first {
                        HStack(spacing: 8) {
                            JadeIcon(name: .warning, size: 18, style: .relief, material: .amberHoney)
                            Text(localize(firstIssue.localizationKey))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.ink)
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

                        ForEach(Array(workflow.steps.enumerated()), id: \.element.id) { index, step in
                            stepNodeCard(
                                index: index,
                                totalCount: workflow.steps.count,
                                step: step,
                                stepRun: displayedStepRecords.first(where: { $0.id == step.id })
                            )

                            if index < workflow.steps.count - 1 {
                                stepConnector
                            }
                        }
                        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: workflow.steps.map(\.id))

                        addStepMenu
                            .padding(.top, 14)
                    }
                }
                .padding(.vertical, 20)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .jadeSurface(.inset, radius: 19)
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
    }

    private func stepNodeCard(
        index: Int,
        totalCount: Int,
        step: WorkflowStep,
        stepRun: WorkflowStepRunRecord?
    ) -> some View {
        let isSelected = orchestrator.selectedStep?.id == step.id
        let stepTitle = localize(step.kind.template.localizationKey)

        return HStack(spacing: 10) {
            Toggle(stepTitle, isOn: Binding(
                get: { step.isEnabled },
                set: { enabled in
                    orchestrator.mutateSelectedWorkflow { wf in
                        var copy = step
                        copy.isEnabled = enabled
                        wf.updateStep(copy)
                    }
                }
            ))
            .labelsHidden()
            .toggleStyle(.jadeCheckbox)

            Button {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    orchestrator.selectedStepID = step.id
                    inspectorTab = 0
                }
            } label: {
                HStack(spacing: 12) {
                    JadeGlyph(icon(for: step.kind), size: 46)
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
                        if let summary = stepSummary(for: step) {
                            Text(summary)
                                .font(JadeTypography.caption.monospacedDigit())
                                .foregroundStyle(JadePalette.muted)
                                .lineLimit(1)
                                .truncationMode(.middle)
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
                JadeIconButton(icon: .arrowUp, title: localize("a11y.step.moveUp"), size: 28, standAlone: false) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        orchestrator.mutateSelectedWorkflow { _ = $0.moveStepUp(id: step.id) }
                    }
                }
                .disabled(index == 0)

                JadeIconButton(icon: .arrowDown, title: localize("a11y.step.moveDown"), size: 28, standAlone: false) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        orchestrator.mutateSelectedWorkflow { _ = $0.moveStepDown(id: step.id) }
                    }
                }
                .disabled(index + 1 >= totalCount)

                JadeIconButton(icon: .trash, title: localize("a11y.step.remove"), size: 28, standAlone: false) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        orchestrator.mutateSelectedWorkflow { _ = $0.removeStep(id: step.id) }
                    }
                }
                .disabled(totalCount <= 1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: 480)
        .jadeSurface(.card, radius: 18, selected: isSelected)
        .jadeHoverTrigger()
    }

    private var stepConnector: some View {
        VStack(spacing: 0) {
            Rectangle().fill(JadePalette.gemMid.opacity(0.75)).frame(width: 1.8, height: 18)
            JadeIcon(name: .chevronDown, size: 12, style: .engraved, monochromeColor: JadePalette.gemMid)
        }
        .frame(height: 32)
        .accessibilityHidden(true)
    }

    private var addStepMenu: some View {
        JadeCommandMenu(
            title: localize("flow.studio.action.addStep"),
            icon: .plus,
            height: 36
        ) {
            WorkflowStepTemplate.allCases.map { template in
                JadeMenuEntry.item(
                    localize(template.localizationKey),
                    id: "flow.step.\(template.id)",
                    icon: .flow
                ) {
                    if reduceMotion {
                        orchestrator.appendStep(template: template)
                    } else {
                        withAnimation(JadeMotion.selection) {
                            orchestrator.appendStep(template: template)
                        }
                    }
                }
            }
        }
        .fixedSize()
    }

    // MARK: - V0.2 Presets Mode Content

    private var presetsBar: some View {
        let stagedCount = runner.stagedAssetIDs.count
        return HStack(spacing: 10) {
            JadeGlyph(.presets, size: 38)
            Text(localize("flow.mode.presets"))
                .font(JadeTypography.panelTitle)
                .accessibilityAddTraits(.isHeader)

            if stagedCount > 0 {
                JadeStatusPill(text: "\(stagedCount) \(localize("desk.selection.count"))", active: true)
                JadeIconButton(icon: .broom, title: localize("component.search.clear"), size: 30) {
                    runner.clearStagedAssets()
                    orchestrator.clearStagedAssets()
                }
            }

            Spacer(minLength: 4)

            JadePill(localize("flow.action.runSelected"), icon: .play, selected: true, height: 38, horizontalPadding: 14) {
                Task { _ = await runner.runSelectedPreset() }
            }
            .keyboardShortcut("r", modifiers: .command)
        }
        .frame(minHeight: 40)
    }

    @ViewBuilder
    private var presetsContent: some View {
        captureOCRPresetCard
        batchImageConvertCard
        bundleArchiveCard

        if let error = runner.lastErrorMessage {
            StatusBadge(kind: .warning, text: error)
        }

        if !runner.visibleTaskRecords.isEmpty {
            VStack(spacing: 6) {
                ForEach(runner.visibleTaskRecords) { record in
                    TaskProgressRow(
                        model: TaskProgressDisplayModel(record: record, title: localize(presetTitleKey(for: record.kind))),
                        statusText: localize(taskStatusKey(for: record.state)),
                        cancelTitle: localize("component.action.cancel"),
                        retryTitle: localize("component.action.retry"),
                        onCancel: { Task { @MainActor in await runner.cancelTask(id: record.id) } }
                    )
                }
            }
        }
    }

    private var captureOCRPresetCard: some View {
        let isSelected = runner.selectedPreset == .captureExtractClean
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                JadeGlyph(.ocr, size: 40)
                Text(localize("flow.preset.captureOCR.title"))
                    .font(JadeTypography.sectionHeader)
                Spacer()
                if let duration = runner.lastRunDurationSeconds[.captureExtractClean] {
                    StatusBadge(kind: .succeeded, text: String(format: "%.2fs", duration))
                }
                JadePill(localize("flow.action.run"), icon: .play, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    runner.selectedPreset = .captureExtractClean
                    Task { @MainActor in _ = await runner.runCaptureOCRPreset() }
                }
            }

            HStack(spacing: 6) {
                JadeTagPill(title: localize("flow.step.image"))
                JadeTagPill(title: localize("flow.step.visionOCR"))
                JadeTagPill(title: localize("flow.step.cleanLineBreaks"))
                JadeTagPill(title: localize("flow.step.pasteboard"))
            }

            if !runner.lastCleanedOCRText.isEmpty {
                HStack(spacing: 10) {
                    Text(runner.lastCleanedOCRText)
                        .font(JadeTypography.caption)
                        .lineLimit(2)
                    Spacer()
                    JadePill(
                        localize(copiedOCRText ? "clipboard.copied" : "capture.action.copy"),
                        icon: copiedOCRText ? .check : .copy,
                        emphasis: .soft,
                        height: 30,
                        horizontalPadding: 10
                    ) {
                        onCopyText(runner.lastCleanedOCRText)
                        copiedOCRText = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(0.9))
                            copiedOCRText = false
                        }
                    }
                }
                .padding(10)
                .jadeSurface(.inset, radius: 12)
            }
        }
        .padding(14)
        .jadeSurface(.card, radius: 17, selected: isSelected)
        .onTapGesture { runner.selectedPreset = .captureExtractClean }
    }

    private var batchImageConvertCard: some View {
        let isSelected = runner.selectedPreset == .batchConvertImages
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                JadeGlyph(.convert, size: 40)
                Text(localize("flow.preset.batchConvert.title"))
                    .font(JadeTypography.sectionHeader)
                Spacer()
                if let duration = runner.lastRunDurationSeconds[.batchConvertImages] {
                    StatusBadge(kind: .succeeded, text: String(format: "%.2fs", duration))
                }
                JadePill(localize("flow.action.run"), icon: .play, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    runner.selectedPreset = .batchConvertImages
                    Task { @MainActor in _ = await runner.runBatchImageConvertPreset() }
                }
            }

            HStack(spacing: 10) {
                JadeDropdown(
                    label: localize("toolbox.image.format"),
                    value: Binding(
                        get: { runner.imageTargetFormat.displayName },
                        set: { name in
                            if let fmt = ImageOutputFormat.allCases.first(where: { $0.displayName == name }) {
                                runner.imageTargetFormat = fmt
                            }
                        }
                    ),
                    options: ImageOutputFormat.allCases.map(\.displayName),
                    height: 34,
                    radius: 17,
                    fontSize: 14,
                    fixedWidth: 108
                )

                JadeDropdown(
                    label: localize("toolbox.image.originalSize"),
                    value: Binding(
                        get: { dimensionLabel(runner.imageMaxDimension) },
                        set: { runner.imageMaxDimension = dimensionValue(from: $0) }
                    ),
                    options: dimensionOptions,
                    height: 34,
                    radius: 17,
                    fontSize: 14,
                    fixedWidth: 128
                )

                Toggle(localize("toolbox.image.stripMetadata"), isOn: $runner.stripImageMetadata)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.caption)
            }
        }
        .padding(14)
        .jadeSurface(.card, radius: 17, selected: isSelected)
        .onTapGesture { runner.selectedPreset = .batchConvertImages }
    }

    private var bundleArchiveCard: some View {
        let isSelected = runner.selectedPreset == .bundleArchiveZip
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                JadeGlyph(.archive, size: 40)
                Text(localize("flow.preset.bundleZip.title"))
                    .font(JadeTypography.sectionHeader)
                Spacer()
                if let duration = runner.lastRunDurationSeconds[.bundleArchiveZip] {
                    StatusBadge(kind: .succeeded, text: String(format: "%.2fs", duration))
                }
                JadePill(localize("flow.action.run"), icon: .play, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    runner.selectedPreset = .bundleArchiveZip
                    Task { @MainActor in _ = await runner.runBundleZipPreset() }
                }
            }

            HStack(spacing: 6) {
                JadeTagPill(title: localize("island.action.desk"))
                JadeTagPill(title: "ZIP", material: .amberHoney)
            }
        }
        .padding(14)
        .jadeSurface(.card, radius: 17, selected: isSelected)
        .onTapGesture { runner.selectedPreset = .bundleArchiveZip }
    }

    // MARK: - Trailing Inspector (`26.4%`)

    private var inspectorColumn: some View {
        VStack(spacing: 12) {
            JadeSegmentedControl(
                titles: [localize("flow.studio.inspector.title"), localize("flow.studio.history.title")],
                jadeIcons: [.sliders, .clock],
                selection: $inspectorTab,
                style: .gem,
                height: 37,
                fontSize: 13.5
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if inspectorTab == 0 {
                        if let step = orchestrator.selectedStep, let workflow = orchestrator.selectedWorkflow {
                            HStack(spacing: 10) {
                                JadeGlyph(icon(for: step.kind), size: 40)
                                Text(localize(step.kind.template.localizationKey))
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
                                    height: 33,
                                    radius: 16.5,
                                    fontSize: 13.5,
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
                                    height: 33,
                                    radius: 16.5,
                                    fontSize: 13.5,
                                    fixedWidth: 150
                                )
                            }
                        } else {
                            Text(localize("flow.studio.inspector.title"))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.muted)
                        }
                    } else {
                        if orchestrator.runHistory.isEmpty {
                            Text(localize("flow.studio.history.empty"))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.muted)
                                .frame(maxWidth: .infinity, minHeight: 80)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(Array(orchestrator.runHistory.prefix(8))) { record in
                                    historyRow(record)
                                }
                            }
                        }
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
        .jadeSurface(.shell, radius: 22)
    }

    @ViewBuilder
    private func stepParametersInspector(step: WorkflowStep) -> some View {
        switch step.kind {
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
                        height: 33,
                        radius: 16.5,
                        fontSize: 13.5,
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
                        height: 33,
                        radius: 16.5,
                        fontSize: 13.5,
                        fixedWidth: 118
                    )
                }

                if format.supportsLossyQuality {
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

                Toggle(localize("toolbox.image.stripMetadata"), isOn: Binding(
                    get: { stripMeta },
                    set: { updateStepKind(step, to: .convertImage(format: format, compressionQuality: quality, maxPixelDimension: maxDim, stripMetadata: $0)) }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)
            }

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
                Text(WorkflowFilenameFormatter.format(template: template, originalStem: "asset", fileExtension: "png", oneBasedIndex: 1) + ".png")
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
                    JadePill(localize("flow.studio.param.chooseFolder"), icon: .folderOpen, emphasis: .soft, height: 32, horizontalPadding: 10) {
                        presentDirectoryPicker { selectedPath in
                            updateStepKind(step, to: .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: saveDesk, exportDirectoryPath: selectedPath))
                        }
                    }
                    if let exportDir, !exportDir.isEmpty {
                        Text(URL(fileURLWithPath: exportDir).lastPathComponent)
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .lineLimit(1)
                        JadeIconButton(icon: .xmark, title: localize("a11y.folder.clear"), size: 26) {
                            updateStepKind(step, to: .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: saveDesk, exportDirectoryPath: nil))
                        }
                    }
                }
            }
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
                            .foregroundStyle(WeaveColorToken.stateError.color)
                            .lineLimit(1)
                    }
                    Spacer()
                    JadePill(localize("flow.studio.action.retry"), icon: .refresh, emphasis: .soft, height: 28, horizontalPadding: 10) {
                        Task { @MainActor in _ = await orchestrator.retryRun(runID: record.id) }
                    }
                }
            }
        }
        .padding(9)
        .jadeSurface(.inset, radius: 12)
    }

    // MARK: - Helpers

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

    private func icon(for kind: WorkflowStepKind) -> JadeIconName {
        switch kind {
        case .ocrExtract: .ocr
        case .cleanText: .textClean
        case .convertImage: .convert
        case .renamePattern: .tag
        case .bundleZip: .archive
        case .deliverOutput: .export
        }
    }

    private func updateStepKind(_ step: WorkflowStep, to newKind: WorkflowStepKind) {
        orchestrator.mutateSelectedWorkflow { wf in
            var copy = step
            copy.kind = newKind
            wf.updateStep(copy)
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

    private func stepSummary(for step: WorkflowStep) -> String? {
        switch step.kind {
        case .ocrExtract(let langs, _):
            langs.isEmpty ? nil : langs.map(\.displayName).joined(separator: " · ")
        case .cleanText:
            nil
        case .convertImage(let format, _, let maxDim, _):
            maxDim.map { "\(format.displayName) · \($0)px" } ?? format.displayName
        case .renamePattern(let template):
            template
        case .bundleZip(let base):
            "\(base).zip"
        case .deliverOutput(_, let saveToDesk, let dir):
            dir.map { URL(fileURLWithPath: $0).lastPathComponent }
                ?? (saveToDesk ? localize("island.action.desk") : nil)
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

    private func presetTitleKey(for kind: String) -> String {
        switch kind {
        case FlowPresetID.captureExtractClean.rawValue: "flow.preset.captureOCR.title"
        case FlowPresetID.batchConvertImages.rawValue: "flow.preset.batchConvert.title"
        case FlowPresetID.bundleArchiveZip.rawValue: "flow.preset.bundleZip.title"
        default: "flow.sidebar.title"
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
