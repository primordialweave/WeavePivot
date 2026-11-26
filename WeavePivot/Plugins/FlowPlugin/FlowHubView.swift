import AppKit
import SwiftUI

public enum FlowWorkspaceMode: String, CaseIterable, Hashable, Sendable {
    case presets
    case studio
}

/// V0.2–V0.3 Weave Flow Hub (`FLOW-01` Preset Center + `FLOW-02` Configurable Serial Studio).
/// Strictly uses Liquid Glass on top mode pills and crisp solid cards on editor/inspector/history (ADR-015).
public struct FlowHubView: View {
    @Bindable var runner: FlowPresetRunner
    @Bindable var orchestrator: WorkflowOrchestrator
    let localize: (String) -> String
    let onCopyText: @MainActor (String) -> Void

    @State private var workspaceMode: FlowWorkspaceMode = .studio

    public init(
        runner: FlowPresetRunner,
        orchestrator: WorkflowOrchestrator,
        localize: @escaping (String) -> String,
        onCopyText: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self.runner = runner
        self.orchestrator = orchestrator
        self.localize = localize
        self.onCopyText = onCopyText
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.md.rawValue)) {
                headerBar
                if workspaceMode == .presets {
                    presetsContent
                } else {
                    studioContent
                }
            }
            .padding(CGFloat(WeaveSpacing.lg.rawValue))
        }
        .background(WeaveColorToken.surfaceCanvas.color)
        .task {
            runner.observeTasks()
        }
    }

    private var headerBar: some View {
        HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            WeaveIcons.feature(.weaveFlow)
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
                .foregroundStyle(WeaveColorToken.jadeDeep.color)

            Text(localize("flow.sidebar.title"))
                .font(WeaveTypography.sectionTitle.font)
                .foregroundStyle(WeaveColorToken.textPrimary.color)

            FilterChipBar(
                items: [
                    FilterChipItem(id: FlowWorkspaceMode.studio, title: localize("flow.mode.studio")),
                    FilterChipItem(id: FlowWorkspaceMode.presets, title: localize("flow.mode.presets"))
                ],
                selection: $workspaceMode
            )

            let stagedCount = workspaceMode == .studio ? orchestrator.stagedAssetIDs.count : runner.stagedAssetIDs.count
            if stagedCount > 0 {
                StatusBadge(kind: .info, text: "\(stagedCount) \(localize("desk.selection.count"))")
                Button(localize("component.search.clear")) {
                    runner.clearStagedAssets()
                    orchestrator.clearStagedAssets()
                }
                .buttonStyle(.plain)
                .font(WeaveTypography.compactLabel.font)
                .foregroundStyle(WeaveColorToken.jadeDeep.color)
            }

            Spacer()

            if workspaceMode == .presets {
                JadeButton(
                    localize("flow.action.runSelected"),
                    systemIcon: .flowStart,
                    variant: .primary,
                    surfaceStyle: .glass
                ) {
                    Task { @MainActor in
                        _ = await runner.runSelectedPreset()
                    }
                }
                .keyboardShortcut("r", modifiers: .command)
            } else if orchestrator.activeRun != nil {
                JadeButton(
                    localize("component.action.cancel"),
                    systemIcon: .flowStop,
                    variant: .destructive
                ) {
                    Task { @MainActor in
                        await orchestrator.cancelActiveRun()
                    }
                }
            } else {
                JadeButton(
                    localize("flow.studio.action.saveAndRun"),
                    systemIcon: .flowStart,
                    variant: .primary,
                    surfaceStyle: .glass
                ) {
                    Task { @MainActor in
                        _ = await orchestrator.runSelectedWorkflow()
                    }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!orchestrator.validationIssues.isEmpty || orchestrator.selectedWorkflow == nil)
            }
        }
    }

    // MARK: - V0.2 Presets Mode

    @ViewBuilder
    private var presetsContent: some View {
        captureOCRPresetCard

        HStack(alignment: .top, spacing: CGFloat(WeaveSpacing.md.rawValue)) {
            batchImageConvertCard
            bundleArchiveCard
        }

        if let error = runner.lastErrorMessage {
            StatusBadge(kind: .warning, text: error)
        }

        taskQueueSection
    }

    private var captureOCRPresetCard: some View {
        let isSelected = runner.selectedPreset == .captureExtractClean
        return VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            HStack {
                WeaveIcons.system(.captureExtractText)
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                Text(localize("flow.preset.captureOCR.title"))
                    .font(WeaveTypography.body.font.weight(.semibold))
                    .foregroundStyle(WeaveColorToken.textPrimary.color)
                Spacer()
                if let duration = runner.lastRunDurationSeconds[.captureExtractClean] {
                    StatusBadge(kind: .succeeded, text: String(format: "%.2fs", duration))
                }
                JadeButton(localize("flow.action.run"), systemIcon: .flowStart, variant: .secondary) {
                    runner.selectedPreset = .captureExtractClean
                    Task { @MainActor in
                        _ = await runner.runCaptureOCRPreset()
                    }
                }
            }

            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                stepPill(systemIcon: .captureRegion, title: localize("flow.step.image"))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                stepPill(systemIcon: .captureExtractText, title: localize("flow.step.visionOCR"))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                stepPill(featureIcon: .flowResults, title: localize("flow.step.cleanLineBreaks"))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                stepPill(systemIcon: .clipboardPaste, title: localize("flow.step.pasteboard"))
            }

            if !runner.lastCleanedOCRText.isEmpty {
                HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                    Text(runner.lastCleanedOCRText)
                        .font(WeaveTypography.caption.font)
                        .foregroundStyle(WeaveColorToken.textPrimary.color)
                        .lineLimit(2)
                    Spacer()
                    JadeButton(localize("capture.action.copy"), systemIcon: .clipboardCopy, variant: .secondary) {
                        onCopyText(runner.lastCleanedOCRText)
                    }
                }
                .padding(CGFloat(WeaveSpacing.sm.rawValue))
                .background(WeaveColorToken.surfacePanelSubtle.color, in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .weaveSolidCard(radius: .md, selected: isSelected)
        .onTapGesture {
            runner.selectedPreset = .captureExtractClean
        }
    }

    private var batchImageConvertCard: some View {
        let isSelected = runner.selectedPreset == .batchConvertImages
        return VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            HStack {
                WeaveIcons.system(.capturePreview)
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                Text(localize("flow.preset.batchConvert.title"))
                    .font(WeaveTypography.body.font.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                if let duration = runner.lastRunDurationSeconds[.batchConvertImages] {
                    StatusBadge(kind: .succeeded, text: String(format: "%.2fs", duration))
                }
            }

            HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                Picker("", selection: $runner.imageTargetFormat) {
                    ForEach(ImageOutputFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .labelsHidden()
                .frame(width: 96)

                Picker("", selection: Binding(
                    get: { runner.imageMaxDimension ?? 0 },
                    set: { runner.imageMaxDimension = $0 == 0 ? nil : $0 }
                )) {
                    Text(localize("toolbox.image.originalSize")).tag(0)
                    Text("2560 px").tag(2560)
                    Text("1920 px").tag(1920)
                    Text("1280 px").tag(1280)
                }
                .labelsHidden()
                .frame(width: 112)

                Toggle(localize("toolbox.image.stripMetadata"), isOn: $runner.stripImageMetadata)
                    .toggleStyle(.checkbox)
            }

            HStack {
                Spacer()
                JadeButton(localize("flow.action.run"), systemIcon: .flowStart, variant: .secondary) {
                    runner.selectedPreset = .batchConvertImages
                    Task { @MainActor in
                        _ = await runner.runBatchImageConvertPreset()
                    }
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .frame(maxWidth: .infinity, alignment: .leading)
        .weaveSolidCard(radius: .md, selected: isSelected)
        .onTapGesture {
            runner.selectedPreset = .batchConvertImages
        }
    }

    private var bundleArchiveCard: some View {
        let isSelected = runner.selectedPreset == .bundleArchiveZip
        return VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            HStack {
                WeaveIcons.system(.archiveCompress)
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                Text(localize("flow.preset.bundleZip.title"))
                    .font(WeaveTypography.body.font.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                if let duration = runner.lastRunDurationSeconds[.bundleArchiveZip] {
                    StatusBadge(kind: .succeeded, text: String(format: "%.2fs", duration))
                }
            }

            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                stepPill(systemIcon: .fileFolder, title: localize("island.action.desk"))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                stepPill(systemIcon: .archiveCompress, title: "PKZIP")
            }

            HStack {
                Spacer()
                JadeButton(localize("flow.action.run"), systemIcon: .flowStart, variant: .secondary) {
                    runner.selectedPreset = .bundleArchiveZip
                    Task { @MainActor in
                        _ = await runner.runBundleZipPreset()
                    }
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .frame(maxWidth: .infinity, alignment: .leading)
        .weaveSolidCard(radius: .md, selected: isSelected)
        .onTapGesture {
            runner.selectedPreset = .bundleArchiveZip
        }
    }

    @ViewBuilder
    private var taskQueueSection: some View {
        if !runner.visibleTaskRecords.isEmpty {
            VStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                ForEach(runner.visibleTaskRecords) { record in
                    TaskProgressRow(
                        model: TaskProgressDisplayModel(record: record, title: localize(presetTitleKey(for: record.kind))),
                        statusText: localize(taskStatusKey(for: record.state)),
                        cancelTitle: localize("component.action.cancel"),
                        retryTitle: localize("component.action.retry"),
                        onCancel: {
                            Task { @MainActor in
                                await runner.cancelTask(id: record.id)
                            }
                        }
                    )
                }
            }
        }
    }

    // MARK: - V0.3 Configurable Studio (`PROTO-FLOW-02`)

    private var studioContent: some View {
        HStack(alignment: .top, spacing: CGFloat(WeaveSpacing.md.rawValue)) {
            workflowGraphCard
                .frame(maxWidth: .infinity, alignment: .topLeading)

            inspectorAndHistoryCard
                .frame(width: 390, alignment: .topLeading)
        }
    }

    private var workflowGraphCard: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                Picker("", selection: Binding(
                    get: { orchestrator.selectedWorkflowID ?? orchestrator.workflows.first?.id ?? UUID() },
                    set: { orchestrator.selectedWorkflowID = $0 }
                )) {
                    ForEach(orchestrator.workflows) { workflow in
                        Text(workflow.name).tag(workflow.id)
                    }
                }
                .labelsHidden()

                JadeButton(localize("flow.studio.action.newWorkflow"), systemIcon: .flowAddStep, variant: .secondary) {
                    _ = orchestrator.createNewWorkflow(name: localize("flow.studio.defaultName"))
                }

                if orchestrator.workflows.count > 1, let currentID = orchestrator.selectedWorkflow?.id {
                    Button {
                        orchestrator.deleteWorkflow(id: currentID)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(WeaveColorToken.stateError.color)
                    }
                    .buttonStyle(.plain)
                    .frame(width: 28, height: 28)
                    .accessibilityLabel(localize("a11y.workflow.delete"))
                }
            }

            if let workflow = orchestrator.selectedWorkflow {
                workflowEditorBody(for: workflow)
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .weaveSolidCard(radius: .md)
    }

    @ViewBuilder
    private func workflowEditorBody(for workflow: SerialWorkflowDefinition) -> some View {
        let displayedStepRecords: [WorkflowStepRunRecord] = orchestrator.activeRun?.workflowID == workflow.id
            ? (orchestrator.activeRun?.stepRecords ?? [])
            : (orchestrator.runHistory.first(where: { $0.workflowID == workflow.id })?.stepRecords ?? [])

        TextField(
            localize("flow.studio.namePlaceholder"),
            text: Binding(
                get: { orchestrator.selectedWorkflow?.name ?? "" },
                set: { next in
                    orchestrator.mutateSelectedWorkflow { $0.name = next }
                }
            )
        )
        .textFieldStyle(.roundedBorder)

        if let firstIssue = orchestrator.validationIssues.first {
            StatusBadge(kind: .warning, text: localize(firstIssue.localizationKey))
        }

        VStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
            ForEach(Array(workflow.steps.enumerated()), id: \.element.id) { index, step in
                stepRowCard(
                    index: index,
                    totalCount: workflow.steps.count,
                    step: step,
                    stepRun: displayedStepRecords.first(where: { $0.id == step.id })
                )
            }
        }

        addStepMenu
    }

    private var addStepMenu: some View {
        Menu {
            ForEach(WorkflowStepTemplate.allCases) { template in
                Button(localize(template.localizationKey)) {
                    orchestrator.appendStep(template: template)
                }
            }
        } label: {
            HStack {
                WeaveIcons.system(.flowAddStep)
                Text(localize("flow.studio.action.addStep"))
                    .font(WeaveTypography.caption.font.weight(.semibold))
            }
            .foregroundStyle(WeaveColorToken.jadeDeep.color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .overlay(
                RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
                    .strokeBorder(WeaveColorToken.borderJadeFocus.color, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            )
        }
        .menuStyle(.borderlessButton)
    }

    private func stepRowCard(
        index: Int,
        totalCount: Int,
        step: WorkflowStep,
        stepRun: WorkflowStepRunRecord?
    ) -> some View {
        let isSelected = orchestrator.selectedStep?.id == step.id
        return HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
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
            .labelsHidden()
            .toggleStyle(.checkbox)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(index + 1). \(localize(step.kind.template.localizationKey))")
                    .font(WeaveTypography.body.font.weight(.medium))
                    .foregroundStyle(step.isEnabled ? WeaveColorToken.textPrimary.color : WeaveColorToken.textSecondary.color)
                Text(stepSummaryTag(for: step))
                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                    .lineLimit(1)
            }

            Spacer()

            if let stepRun {
                StatusBadge(kind: statusBadgeKind(for: stepRun.state), text: localize(taskStatusKey(for: stepRun.state)))
            }

            HStack(spacing: 2) {
                Button {
                    orchestrator.mutateSelectedWorkflow { _ = $0.moveStepUp(id: step.id) }
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(localize("a11y.step.moveUp"))
                .disabled(index == 0)

                Button {
                    orchestrator.mutateSelectedWorkflow { _ = $0.moveStepDown(id: step.id) }
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(localize("a11y.step.moveDown"))
                .disabled(index + 1 >= totalCount)

                Button {
                    orchestrator.mutateSelectedWorkflow { _ = $0.removeStep(id: step.id) }
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(WeaveColorToken.textSecondary.color)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(localize("a11y.step.remove"))
                .disabled(totalCount <= 1)
            }
            .font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, CGFloat(WeaveSpacing.sm.rawValue))
        .padding(.vertical, CGFloat(WeaveSpacing.xs.rawValue))
        .weaveSolidCard(radius: .sm, selected: isSelected, surface: .surfacePanelSubtle)
        .contentShape(Rectangle())
        .onTapGesture {
            orchestrator.selectedStepID = step.id
        }
    }

    private var inspectorAndHistoryCard: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.md.rawValue)) {
            if let step = orchestrator.selectedStep, let workflow = orchestrator.selectedWorkflow {
                Text(localize("flow.studio.inspector.title"))
                    .font(WeaveTypography.body.font.weight(.semibold))
                    .foregroundStyle(WeaveColorToken.textPrimary.color)

                stepParametersInspector(step: step)

                Divider()

                VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    HStack {
                        Text(localize("flow.studio.inspector.timeout"))
                            .font(WeaveTypography.caption.font)
                        Spacer()
                        Picker("", selection: Binding(
                            get: { Int(step.timeoutSeconds) },
                            set: { next in
                                orchestrator.mutateSelectedWorkflow { wf in
                                    var copy = step
                                    copy.timeoutSeconds = Double(next)
                                    wf.updateStep(copy)
                                }
                            }
                        )) {
                            Text("10 s").tag(10)
                            Text("30 s").tag(30)
                            Text("60 s").tag(60)
                            Text("120 s").tag(120)
                        }
                        .labelsHidden()
                        .frame(width: 96)
                    }

                    HStack {
                        Text(localize("flow.studio.inspector.failurePolicy"))
                            .font(WeaveTypography.caption.font)
                        Spacer()
                        Picker("", selection: Binding(
                            get: { workflow.failurePolicy },
                            set: { policy in
                                orchestrator.mutateSelectedWorkflow { $0.failurePolicy = policy }
                            }
                        )) {
                            ForEach(WorkflowFailurePolicy.allCases) { policy in
                                Text(localize(policy.localizationKey)).tag(policy)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 170)
                    }
                }
            }

            Divider()

            Text(localize("flow.studio.history.title"))
                .font(WeaveTypography.body.font.weight(.semibold))
                .foregroundStyle(WeaveColorToken.textPrimary.color)

            if orchestrator.runHistory.isEmpty {
                Text(localize("flow.studio.history.empty"))
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
            } else {
                VStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    ForEach(Array(orchestrator.runHistory.prefix(5))) { record in
                        historyRow(record)
                    }
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .weaveSolidCard(radius: .md)
    }

    @ViewBuilder
    private func stepParametersInspector(step: WorkflowStep) -> some View {
        switch step.kind {
        case .ocrExtract(let languages, let cleanWraps):
            VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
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
                    .toggleStyle(.checkbox)
                }
                Toggle(localize("flow.step.cleanLineBreaks"), isOn: Binding(
                    get: { cleanWraps },
                    set: { updateStepKind(step, to: .ocrExtract(languages: languages, cleanLineWraps: $0)) }
                ))
                .toggleStyle(.checkbox)
            }

        case .cleanText(let mergeWraps, let trimWS, let collapseBlanks):
            VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                Toggle(localize("flow.step.cleanLineBreaks"), isOn: Binding(
                    get: { mergeWraps },
                    set: { updateStepKind(step, to: .cleanText(mergeLineWraps: $0, trimWhitespace: trimWS, collapseBlankLines: collapseBlanks)) }
                ))
                .toggleStyle(.checkbox)
                Toggle(localize("flow.studio.param.trimWhitespace"), isOn: Binding(
                    get: { trimWS },
                    set: { updateStepKind(step, to: .cleanText(mergeLineWraps: mergeWraps, trimWhitespace: $0, collapseBlankLines: collapseBlanks)) }
                ))
                .toggleStyle(.checkbox)
                Toggle(localize("flow.studio.param.collapseBlanks"), isOn: Binding(
                    get: { collapseBlanks },
                    set: { updateStepKind(step, to: .cleanText(mergeLineWraps: mergeWraps, trimWhitespace: trimWS, collapseBlankLines: $0)) }
                ))
                .toggleStyle(.checkbox)
            }

        case .convertImage(let format, let quality, let maxDim, let stripMeta):
            VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                HStack {
                    Text(localize("toolbox.image.format")).font(WeaveTypography.caption.font)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { format },
                        set: { updateStepKind(step, to: .convertImage(format: $0, compressionQuality: quality, maxPixelDimension: maxDim, stripMetadata: stripMeta)) }
                    )) {
                        ForEach(ImageOutputFormat.allCases) { f in Text(f.displayName).tag(f) }
                    }
                    .labelsHidden()
                    .frame(width: 100)
                }
                HStack {
                    Text(localize("toolbox.image.originalSize")).font(WeaveTypography.caption.font)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { maxDim ?? 0 },
                        set: { updateStepKind(step, to: .convertImage(format: format, compressionQuality: quality, maxPixelDimension: $0 == 0 ? nil : $0, stripMetadata: stripMeta)) }
                    )) {
                        Text(localize("toolbox.image.originalSize")).tag(0)
                        Text("2560 px").tag(2560)
                        Text("1920 px").tag(1920)
                        Text("1280 px").tag(1280)
                    }
                    .labelsHidden()
                    .frame(width: 112)
                }
                if format.supportsLossyQuality {
                    HStack {
                        Text("\(Int((quality * 100).rounded()))%")
                            .font(WeaveTypography.compactLabel.monospacedDigitFont)
                        Slider(
                            value: Binding(
                                get: { quality },
                                set: { updateStepKind(step, to: .convertImage(format: format, compressionQuality: $0, maxPixelDimension: maxDim, stripMetadata: stripMeta)) }
                            ),
                            in: 0.2...1.0,
                            step: 0.05
                        )
                    }
                }
                Toggle(localize("toolbox.image.stripMetadata"), isOn: Binding(
                    get: { stripMeta },
                    set: { updateStepKind(step, to: .convertImage(format: format, compressionQuality: quality, maxPixelDimension: maxDim, stripMetadata: $0)) }
                ))
                .toggleStyle(.checkbox)
            }

        case .renamePattern(let template):
            VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                TextField(
                    "weave_{date}_{index}",
                    text: Binding(
                        get: { template },
                        set: { updateStepKind(step, to: .renamePattern(template: $0)) }
                    )
                )
                .textFieldStyle(.roundedBorder)
                Text(WorkflowFilenameFormatter.format(template: template, originalStem: "asset", fileExtension: "png", oneBasedIndex: 1) + ".png")
                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
            }

        case .bundleZip(let archiveBaseName):
            TextField(
                "WeavePivot-Workflow",
                text: Binding(
                    get: { archiveBaseName },
                    set: { updateStepKind(step, to: .bundleZip(archiveBaseName: $0)) }
                )
            )
            .textFieldStyle(.roundedBorder)

        case .deliverOutput(let copyText, let saveDesk, let exportDir):
            VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                Toggle(localize("flow.step.pasteboard"), isOn: Binding(
                    get: { copyText },
                    set: { updateStepKind(step, to: .deliverOutput(copyTextToPasteboard: $0, saveToDesk: saveDesk, exportDirectoryPath: exportDir)) }
                ))
                .toggleStyle(.checkbox)

                Toggle(localize("island.action.desk"), isOn: Binding(
                    get: { saveDesk },
                    set: { updateStepKind(step, to: .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: $0, exportDirectoryPath: exportDir)) }
                ))
                .toggleStyle(.checkbox)

                HStack {
                    JadeButton(localize("flow.studio.param.chooseFolder"), systemIcon: .archiveDestination, variant: .secondary) {
                        presentDirectoryPicker { selectedPath in
                            updateStepKind(step, to: .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: saveDesk, exportDirectoryPath: selectedPath))
                        }
                    }
                    if let exportDir, !exportDir.isEmpty {
                        Text(URL(fileURLWithPath: exportDir).lastPathComponent)
                            .font(WeaveTypography.compactLabel.font)
                            .foregroundStyle(WeaveColorToken.textSecondary.color)
                            .lineLimit(1)
                        Button {
                            updateStepKind(step, to: .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: saveDesk, exportDirectoryPath: nil))
                        } label: {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(WeaveColorToken.textSecondary.color)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(localize("a11y.folder.clear"))
                    }
                }
            }
        }
    }

    private func historyRow(_ record: WorkflowRunRecord) -> some View {
        let timeString = Self.timeFormatter.string(from: record.startedAt)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                Text("\(timeString) · \(record.workflowName)")
                    .font(WeaveTypography.caption.monospacedDigitFont)
                    .foregroundStyle(WeaveColorToken.textPrimary.color)
                    .lineLimit(1)
                Spacer()
                StatusBadge(
                    kind: statusBadgeKind(for: record.state),
                    text: "\(localize(taskStatusKey(for: record.state))) · \(String(format: "%.2fs", record.durationSeconds))"
                )
            }
            if record.state == .failed {
                HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    if let err = record.errorSummary {
                        Text(err)
                            .font(WeaveTypography.compactLabel.font)
                            .foregroundStyle(WeaveColorToken.stateError.color)
                            .lineLimit(1)
                    }
                    Spacer()
                    JadeButton(localize("flow.studio.action.retry"), systemIcon: .flowRepeat, variant: .secondary) {
                        Task { @MainActor in
                            _ = await orchestrator.retryRun(runID: record.id)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, CGFloat(WeaveSpacing.sm.rawValue))
        .padding(.vertical, CGFloat(WeaveSpacing.xs.rawValue))
        .background(
            WeaveColorToken.surfacePanelSubtle.color,
            in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
        )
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

    private func stepSummaryTag(for step: WorkflowStep) -> String {
        switch step.kind {
        case .ocrExtract(let langs, _):
            langs.map(\.rawValue).joined(separator: ",")
        case .cleanText(let wrap, _, _):
            wrap ? "wrap+trim" : "trim"
        case .convertImage(let format, _, let maxDim, _):
            maxDim.map { "\(format.displayName) · \($0)px" } ?? format.displayName
        case .renamePattern(let template):
            template
        case .bundleZip(let base):
            "\(base).zip"
        case .deliverOutput(_, _, let dir):
            dir.map { URL(fileURLWithPath: $0).lastPathComponent } ?? localize("island.action.desk")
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

    private func stepPill(
        systemIcon: WeaveSystemIcon? = nil,
        featureIcon: WeaveFeatureIcon? = nil,
        title: String
    ) -> some View {
        HStack(spacing: 4) {
            if let featureIcon {
                WeaveIcons.feature(featureIcon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 12, height: 12)
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
            } else if let systemIcon {
                WeaveIcons.system(systemIcon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
            }
            Text(title)
                .font(WeaveTypography.compactLabel.font)
                .foregroundStyle(WeaveColorToken.textPrimary.color)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(WeaveColorToken.surfacePanelSubtle.color, in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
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
