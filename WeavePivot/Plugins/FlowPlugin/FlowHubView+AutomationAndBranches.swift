import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem

extension FlowHubView {
    // MARK: - Indented Control-Flow Branch Lanes (`FLOW-P2-01`, `FLOW-P2-02`)

    @ViewBuilder
    func controlFlowBranchLanes(for step: WorkflowStep) -> some View {
        switch step.kind {
        case .conditionalBranch(_, let thenSteps, let elseSteps, let elsePassthrough):
            VStack(spacing: 6) {
                branchLaneCard(
                    parentID: step.id,
                    lane: .thenBranch,
                    title: localize("flow.branch.then"),
                    badgeMaterial: .imperialEmerald,
                    steps: thenSteps,
                    showsPassthroughTag: false
                )
                branchLaneCard(
                    parentID: step.id,
                    lane: .elseBranch,
                    title: localize("flow.branch.else"),
                    badgeMaterial: .amberHoney,
                    steps: elseSteps,
                    showsPassthroughTag: elseSteps.isEmpty && elsePassthrough
                )
            }
            .padding(.leading, 18)

        case .splitTee(let primarySteps, let secondarySteps):
            VStack(spacing: 6) {
                branchLaneCard(
                    parentID: step.id,
                    lane: .splitPrimary,
                    title: localize("flow.branch.primary"),
                    badgeMaterial: .blueWater,
                    steps: primarySteps,
                    showsPassthroughTag: false
                )
                branchLaneCard(
                    parentID: step.id,
                    lane: .splitSecondary,
                    title: localize("flow.branch.secondary"),
                    badgeMaterial: .lavenderViolet,
                    steps: secondarySteps,
                    showsPassthroughTag: false
                )
            }
            .padding(.leading, 18)

        default:
            EmptyView()
        }
    }

    private func branchLaneCard(
        parentID: UUID,
        lane: WorkflowBranchLane,
        title: String,
        badgeMaterial: JadeMaterial,
        steps: [WorkflowStep],
        showsPassthroughTag: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                JadeTagPill(title: title, material: badgeMaterial, emphasis: .soft)
                if showsPassthroughTag {
                    JadeTagPill(title: localize("flow.branch.passthrough"), material: .celadonJade, emphasis: .soft)
                }
                Spacer(minLength: 4)
                JadePill(
                    localize("flow.branch.addStep"),
                    icon: .plus,
                    emphasis: .soft,
                    height: 24,
                    horizontalPadding: 8
                ) {
                    branchInsertTarget = FlowBranchInsertTarget(parentStepID: parentID, lane: lane)
                    operatorInsertIndex = nil
                    operatorSearch = ""
                    operatorCategoryFilter = nil
                    showingOperatorPicker = true
                }
            }

            if !steps.isEmpty {
                VStack(spacing: 4) {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { subIdx, subStep in
                        branchSubStepRow(
                            parentID: parentID,
                            lane: lane,
                            index: subIdx,
                            totalCount: steps.count,
                            subStep: subStep
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.inset, radius: 13)
    }

    private func branchSubStepRow(
        parentID: UUID,
        lane: WorkflowBranchLane,
        index: Int,
        totalCount: Int,
        subStep: WorkflowStep
    ) -> some View {
        let isSelected = orchestrator.selectedStep?.id == subStep.id
        let title = displayTitle(for: subStep.kind)

        return HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { subStep.isEnabled },
                set: { enabled in
                    orchestrator.mutateSelectedWorkflow { wf in
                        var copy = subStep
                        copy.isEnabled = enabled
                        wf.updateStep(copy)
                    }
                }
            ))
            .toggleStyle(.jadeCheckbox)
            .accessibilityLabel(title)

            JadeSelectableRow(
                title,
                selected: isSelected,
                height: stepSummary(for: subStep) != nil ? 38 : 30,
                radius: 10,
                fontSize: 12.5,
                horizontalPadding: 8,
                spacing: 8,
                subtitle: stepSummary(for: subStep),
                action: {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        orchestrator.selectedStepID = subStep.id
                        inspectorTab = 0
                    }
                },
                leading: {
                    JadeIcon(
                        name: icon(for: subStep.kind),
                        size: 18,
                        style: isSelected ? .relief : .duoJade,
                        useSemanticMaterial: true
                    )
                }
            )
            .opacity(subStep.isEnabled ? 1 : 0.6)

            JadeIconGroup {
                JadeIconButton(icon: .arrowUp, title: localize("a11y.step.moveUp"), size: 22, standAlone: false) {
                    orchestrator.moveSubStep(id: subStep.id, inParentID: parentID, lane: lane, offset: -1)
                }
                .disabled(index == 0)

                JadeIconButton(icon: .arrowDown, title: localize("a11y.step.moveDown"), size: 22, standAlone: false) {
                    orchestrator.moveSubStep(id: subStep.id, inParentID: parentID, lane: lane, offset: 1)
                }
                .disabled(index + 1 >= totalCount)

                JadeIconButton(icon: .trash, title: localize("a11y.step.remove"), size: 22, standAlone: false) {
                    orchestrator.removeSubStep(id: subStep.id, fromParentID: parentID, lane: lane)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .jadeSurface(.card, radius: 11, selected: isSelected)
        .jadeHoverTrigger()
    }

    // MARK: - Conditional Branch & Split-Tee Inspectors

    func conditionalBranchInspector(
        step: WorkflowStep,
        condition: WorkflowCondition,
        thenSteps: [WorkflowStep],
        elseSteps: [WorkflowStep],
        elsePassthrough: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(localize("flow.step.kind.conditionalBranch"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                JadeDropdown(
                    label: localize("flow.step.kind.conditionalBranch"),
                    value: Binding(
                        get: { localize(condition.kind.localizationKey) },
                        set: { chosen in
                            if let kind = WorkflowCondition.Kind.allCases.first(where: { localize($0.localizationKey) == chosen }) {
                                updateStepKind(
                                    step,
                                    to: .conditionalBranch(
                                        condition: kind.makeDefault(),
                                        thenSteps: thenSteps,
                                        elseSteps: elseSteps,
                                        elsePassthrough: elsePassthrough
                                    )
                                )
                            }
                        }
                    ),
                    options: WorkflowCondition.Kind.allCases.map { localize($0.localizationKey) },
                    height: 32,
                    radius: 16,
                    fontSize: 12.5
                )
            }

            conditionValueEditor(
                step: step,
                condition: condition,
                thenSteps: thenSteps,
                elseSteps: elseSteps,
                elsePassthrough: elsePassthrough
            )

            Toggle(localize("flow.condition.elsePassthrough"), isOn: Binding(
                get: { elsePassthrough },
                set: { flag in
                    updateStepKind(
                        step,
                        to: .conditionalBranch(
                            condition: condition,
                            thenSteps: thenSteps,
                            elseSteps: elseSteps,
                            elsePassthrough: flag
                        )
                    )
                }
            ))
            .toggleStyle(.jadeCheckbox)
            .font(JadeTypography.label)
        }
    }

    @ViewBuilder
    private func conditionValueEditor(
        step: WorkflowStep,
        condition: WorkflowCondition,
        thenSteps: [WorkflowStep],
        elseSteps: [WorkflowStep],
        elsePassthrough: Bool
    ) -> some View {
        switch condition {
        case .assetKindIs(let kind):
            HStack {
                Text(localize("flow.condition.assetKind"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                Spacer()
                JadeDropdown(
                    label: localize("flow.condition.assetKind"),
                    value: Binding(
                        get: { localize(kindLocalizationKey(for: kind)) },
                        set: { chosen in
                            if let match = AssetKind.allCases.first(where: { localize(kindLocalizationKey(for: $0)) == chosen }) {
                                updateStepKind(
                                    step,
                                    to: .conditionalBranch(
                                        condition: .assetKindIs(match),
                                        thenSteps: thenSteps,
                                        elseSteps: elseSteps,
                                        elsePassthrough: elsePassthrough
                                    )
                                )
                            }
                        }
                    ),
                    options: AssetKind.allCases.map { localize(kindLocalizationKey(for: $0)) },
                    height: 32,
                    radius: 16,
                    fontSize: 13,
                    fixedWidth: 122
                )
            }

        case .byteSizeAtLeastKB(let kb):
            JadeSlider(
                label: localize("flow.condition.sizeAtLeast"),
                value: Binding(
                    get: { Double(min(10_240, max(10, kb))) },
                    set: { val in
                        updateStepKind(
                            step,
                            to: .conditionalBranch(
                                condition: .byteSizeAtLeastKB(Int(val.rounded())),
                                thenSteps: thenSteps,
                                elseSteps: elseSteps,
                                elsePassthrough: elsePassthrough
                            )
                        )
                    }
                ),
                range: 10...10_240,
                step: 50,
                display: "\(kb) KB",
                readoutWidth: 66
            )

        case .byteSizeAtMostKB(let kb):
            JadeSlider(
                label: localize("flow.condition.sizeAtMost"),
                value: Binding(
                    get: { Double(min(10_240, max(10, kb))) },
                    set: { val in
                        updateStepKind(
                            step,
                            to: .conditionalBranch(
                                condition: .byteSizeAtMostKB(Int(val.rounded())),
                                thenSteps: thenSteps,
                                elseSteps: elseSteps,
                                elsePassthrough: elsePassthrough
                            )
                        )
                    }
                ),
                range: 10...10_240,
                step: 50,
                display: "\(kb) KB",
                readoutWidth: 66
            )

        case .imageWidthAtLeast(let px):
            JadeSlider(
                label: localize("flow.condition.imageWidth"),
                value: Binding(
                    get: { Double(min(7680, max(128, px))) },
                    set: { val in
                        updateStepKind(
                            step,
                            to: .conditionalBranch(
                                condition: .imageWidthAtLeast(Int(val.rounded())),
                                thenSteps: thenSteps,
                                elseSteps: elseSteps,
                                elsePassthrough: elsePassthrough
                            )
                        )
                    }
                ),
                range: 128...7680,
                step: 64,
                display: "\(px) px",
                readoutWidth: 66
            )

        case .imageHeightAtLeast(let px):
            JadeSlider(
                label: localize("flow.condition.imageHeight"),
                value: Binding(
                    get: { Double(min(7680, max(128, px))) },
                    set: { val in
                        updateStepKind(
                            step,
                            to: .conditionalBranch(
                                condition: .imageHeightAtLeast(Int(val.rounded())),
                                thenSteps: thenSteps,
                                elseSteps: elseSteps,
                                elsePassthrough: elsePassthrough
                            )
                        )
                    }
                ),
                range: 128...7680,
                step: 64,
                display: "\(px) px",
                readoutWidth: 66
            )

        case .filenameMatchesRegex(let pattern):
            VStack(alignment: .leading, spacing: 6) {
                JadeTextField(
                    placeholder: "^screenshot.*",
                    text: Binding(
                        get: { pattern },
                        set: { next in
                            updateStepKind(
                                step,
                                to: .conditionalBranch(
                                    condition: .filenameMatchesRegex(next),
                                    thenSteps: thenSteps,
                                    elseSteps: elseSteps,
                                    elsePassthrough: elsePassthrough
                                )
                            )
                        }
                    ),
                    monospaced: true,
                    height: 32
                )
                expressionTokenStrip { token in
                    updateStepKind(
                        step,
                        to: .conditionalBranch(
                            condition: .filenameMatchesRegex(pattern + token),
                            thenSteps: thenSteps,
                            elseSteps: elseSteps,
                            elsePassthrough: elsePassthrough
                        )
                    )
                }
            }

        case .textContainsKeyword(let keyword, let caseSensitive):
            VStack(alignment: .leading, spacing: 8) {
                JadeTextField(
                    placeholder: "TODO",
                    text: Binding(
                        get: { keyword },
                        set: { next in
                            updateStepKind(
                                step,
                                to: .conditionalBranch(
                                    condition: .textContainsKeyword(next, caseSensitive: caseSensitive),
                                    thenSteps: thenSteps,
                                    elseSteps: elseSteps,
                                    elsePassthrough: elsePassthrough
                                )
                            )
                        }
                    ),
                    height: 32
                )
                expressionTokenStrip { token in
                    updateStepKind(
                        step,
                        to: .conditionalBranch(
                            condition: .textContainsKeyword(keyword + token, caseSensitive: caseSensitive),
                            thenSteps: thenSteps,
                            elseSteps: elseSteps,
                            elsePassthrough: elsePassthrough
                        )
                    )
                }
                Toggle(localize("flow.condition.caseSensitive"), isOn: Binding(
                    get: { caseSensitive },
                    set: { flag in
                        updateStepKind(
                            step,
                            to: .conditionalBranch(
                                condition: .textContainsKeyword(keyword, caseSensitive: flag),
                                thenSteps: thenSteps,
                                elseSteps: elseSteps,
                                elsePassthrough: elsePassthrough
                            )
                        )
                    }
                ))
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)
            }

        case .itemCountAtLeast(let count):
            JadeSlider(
                label: localize("flow.condition.itemCount"),
                value: Binding(
                    get: { Double(min(50, max(1, count))) },
                    set: { val in
                        updateStepKind(
                            step,
                            to: .conditionalBranch(
                                condition: .itemCountAtLeast(Int(val.rounded())),
                                thenSteps: thenSteps,
                                elseSteps: elseSteps,
                                elsePassthrough: elsePassthrough
                            )
                        )
                    }
                ),
                range: 1...50,
                step: 1,
                display: "\(count)",
                readoutWidth: 44
            )
        }
    }

    func splitTeeInspector(
        step: WorkflowStep,
        primarySteps: [WorkflowStep],
        secondarySteps: [WorkflowStep]
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                JadePill(
                    "\(localize("flow.branch.primary")) (\(primarySteps.count))",
                    icon: .plus,
                    emphasis: .soft,
                    height: 30,
                    horizontalPadding: 10
                ) {
                    branchInsertTarget = FlowBranchInsertTarget(parentStepID: step.id, lane: .splitPrimary)
                    operatorInsertIndex = nil
                    operatorSearch = ""
                    operatorCategoryFilter = nil
                    showingOperatorPicker = true
                }
                JadePill(
                    "\(localize("flow.branch.secondary")) (\(secondarySteps.count))",
                    icon: .plus,
                    emphasis: .soft,
                    height: 30,
                    horizontalPadding: 10
                ) {
                    branchInsertTarget = FlowBranchInsertTarget(parentStepID: step.id, lane: .splitSecondary)
                    operatorInsertIndex = nil
                    operatorSearch = ""
                    operatorCategoryFilter = nil
                    showingOperatorPicker = true
                }
            }
        }
    }

    // MARK: - Expression Variable Token Strip (`FLOW-P2-03`)

    func expressionTokenStrip(onInsert: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 5) {
                ForEach(WorkflowExpressionEvaluator.availableTokens, id: \.self) { token in
                    JadePill(token, emphasis: .soft, height: 24, horizontalPadding: 8) {
                        onInsert(token)
                    }
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Workspace Profiles Linkage (`FLOW-P2-05`)

    func workspaceProfileBindingSection(workflow: SerialWorkflowDefinition) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                JadeIcon(name: .workspaceProfiles, size: 15, style: .duoJade, useSemanticMaterial: true)
                Text(localize("flow.profiles.title"))
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(JadePalette.secondaryInk)
            }
            FlowLayoutChips(spacing: 6) {
                ForEach(workspaceProfileOptions) { option in
                    let linked = workflow.workspaceProfileIDs.contains(option.id)
                    JadePill(
                        option.title,
                        icon: linked ? .check : nil,
                        selected: linked,
                        emphasis: .regular,
                        height: 28,
                        horizontalPadding: 10,
                        fontSize: 12
                    ) {
                        orchestrator.toggleWorkspaceProfile(option.id, forWorkflowID: workflow.id)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jadeSurface(.inset, radius: 12)
        }
    }

    // MARK: - Bottom-Right Collapsible Automation & Extensions Dock (`FLOW-P2-04`, `FLOW-P3-04`)

    @ViewBuilder
    func automationDockPanel(availableHeight: CGFloat) -> some View {
        if automationDockExpanded {
            let dockHeight = min(268, max(196, availableHeight * 0.34))
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    JadeSegmentedControl(
                        titles: [
                            localize("flow.automation.tab.watch"),
                            localize("flow.automation.tab.rules"),
                            localize("flow.automation.tab.external")
                        ],
                        selection: $automationDockTab,
                        style: .celadon,
                        height: 30,
                        fontSize: 12
                    )

                    JadeIconButton(
                        icon: .chevronDown,
                        title: localize("flow.automation.collapse"),
                        size: 28
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                            automationDockExpanded = false
                        }
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if automationDockTab == 0 {
                            folderWatchDockBody
                        } else if automationDockTab == 1 {
                            customAutoRulesDockBody
                        } else {
                            externalToolsDockBody
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled(false)
                .clipped()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(10)
            .frame(height: dockHeight, alignment: .top)
            .jadeSurface(.card, radius: 18)
        } else {
            HStack(spacing: 5) {
                automationDockLauncherChip(
                    tabIndex: 0,
                    icon: .folderWatch,
                    shortTitle: localize("flow.automation.short.watch"),
                    fullTitle: localize("flow.watch.title"),
                    count: orchestrator.folderWatchRules.count,
                    isActive: orchestrator.folderWatchRules.contains(where: \.isEnabled)
                )
                automationDockLauncherChip(
                    tabIndex: 1,
                    icon: .lightbulbHint,
                    shortTitle: localize("flow.automation.short.rules"),
                    fullTitle: localize("flow.rules.title"),
                    count: orchestrator.customAutoRules.count,
                    isActive: orchestrator.customAutoRules.contains(where: \.isEnabled)
                )
                automationDockLauncherChip(
                    tabIndex: 2,
                    icon: .terminalBridge,
                    shortTitle: localize("flow.automation.short.external"),
                    fullTitle: localize("flow.external.sectionTitle"),
                    count: orchestrator.externalExtensionPolicy.approvedCommands.count,
                    isActive: orchestrator.externalExtensionPolicy.isEnabled
                )
            }
            .padding(6)
            .jadeSurface(.card, radius: 16)
        }
    }

    private func automationDockLauncherChip(
        tabIndex: Int,
        icon: JadeIconName,
        shortTitle: String,
        fullTitle: String,
        count: Int,
        isActive: Bool
    ) -> some View {
        Button {
            withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                automationDockTab = tabIndex
                automationDockExpanded = true
            }
        } label: {
            HStack(spacing: 4) {
                JadeIcon(
                    name: icon,
                    size: 13.5,
                    style: isActive ? .relief : .duoJade,
                    useSemanticMaterial: true
                )
                Text(shortTitle)
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(isActive ? JadePalette.ink : JadePalette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if count > 0 {
                    Text("\(count)")
                        .font(JadeTypography.micro.monospacedDigit())
                        .foregroundStyle(isActive ? JadePalette.deep : JadePalette.muted)
                } else if tabIndex == 2 && isActive {
                    Circle()
                        .fill(JadePalette.deep)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .jadeSurface(.inset, radius: 11)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(fullTitle)
        .accessibilityLabel(fullTitle)
        .accessibilityValue(count > 0 ? "\(count)" : localize("a11y.disclosure.collapsed"))
    }

    var folderWatchDockBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if !orchestrator.folderWatchRules.isEmpty {
                    JadeBadge(count: orchestrator.folderWatchRules.count, style: .subtle, compact: true)
                }
                Spacer(minLength: 4)
                JadePill(
                    localize("flow.watch.add"),
                    icon: .plus,
                    emphasis: .soft,
                    height: 26,
                    horizontalPadding: 10
                ) {
                    guard let targetWF = orchestrator.selectedWorkflow else { return }
                    presentDirectoryPicker { path in
                        let url = URL(fileURLWithPath: path, isDirectory: true)
                        _ = orchestrator.addFolderWatchRule(directoryURL: url, workflowID: targetWF.id)
                    }
                }
            }

            if orchestrator.folderWatchRules.isEmpty {
                Text(localize("flow.watch.empty"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .jadeSurface(.inset, radius: 12)
            } else {
                VStack(spacing: 6) {
                    ForEach(orchestrator.folderWatchRules) { rule in
                        folderWatchRuleRow(rule)
                    }
                }
            }
        }
    }

    private func folderWatchRuleRow(_ rule: FlowFolderWatchRule) -> some View {
        let wfName = orchestrator.workflows.first(where: { $0.id == rule.workflowID }).map(workflowDisplayName) ?? ""
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Toggle("", isOn: Binding(
                    get: { rule.isEnabled },
                    set: { enabled in
                        var copy = rule
                        copy.isEnabled = enabled
                        orchestrator.updateFolderWatchRule(copy)
                    }
                ))
                .toggleStyle(.jadeCheckbox)
                .accessibilityLabel(rule.displayFolderName)

                VStack(alignment: .leading, spacing: 1) {
                    Text(rule.displayFolderName)
                        .font(JadeTypography.captionMedium)
                        .lineLimit(1)
                    if !wfName.isEmpty {
                        Text(wfName)
                            .font(JadeTypography.micro)
                            .foregroundStyle(JadePalette.muted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                JadeIconButton(icon: .trash, title: localize("a11y.step.remove"), size: 22) {
                    orchestrator.removeFolderWatchRule(id: rule.id)
                }
            }

            HStack(spacing: 6) {
                JadePill(
                    localize(rule.triggerMode.localizationKey),
                    selected: rule.triggerMode == .autoRun,
                    height: 24,
                    horizontalPadding: 8
                ) {
                    var copy = rule
                    copy.triggerMode = rule.triggerMode == .confirmToast ? .autoRun : .confirmToast
                    orchestrator.updateFolderWatchRule(copy)
                }

                FlowFolderWatchExtensionsField(
                    placeholder: localize("flow.watch.extensionsPlaceholder"),
                    extensions: rule.allowedExtensions
                ) { parsed in
                    var copy = rule
                    copy.allowedExtensions = parsed
                    orchestrator.updateFolderWatchRule(copy)
                }
            }
        }
        .padding(9)
        .jadeSurface(.inset, radius: 12)
        .jadeHoverTrigger()
    }

    var customAutoRulesDockBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if !orchestrator.customAutoRules.isEmpty {
                    JadeBadge(count: orchestrator.customAutoRules.count, style: .subtle, compact: true)
                }
                Spacer(minLength: 4)
                JadePill(
                    localize("flow.rules.add"),
                    icon: .plus,
                    emphasis: .soft,
                    height: 26,
                    horizontalPadding: 10
                ) {
                    guard let targetWF = orchestrator.selectedWorkflow else { return }
                    _ = orchestrator.addCustomAutoRule(
                        name: "\(localize("flow.rules.defaultName")) · \(workflowDisplayName(targetWF))",
                        assetKind: .image,
                        minItemCount: 1,
                        titleContains: "",
                        targetWorkflowID: targetWF.id
                    )
                }
            }

            if orchestrator.customAutoRules.isEmpty {
                Text(localize("flow.rules.empty"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .jadeSurface(.inset, radius: 12)
            } else {
                VStack(spacing: 6) {
                    ForEach(orchestrator.customAutoRules) { rule in
                        customAutoRuleRow(rule)
                    }
                }
            }
        }
    }

    private func customAutoRuleRow(_ rule: CustomFlowRule) -> some View {
        let kindLabel = rule.assetKind.map { localize(kindLocalizationKey(for: $0)) } ?? localize("flow.rules.anyKind")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Toggle("", isOn: Binding(
                    get: { rule.isEnabled },
                    set: { enabled in
                        var copy = rule
                        copy.isEnabled = enabled
                        orchestrator.updateCustomAutoRule(copy)
                    }
                ))
                .toggleStyle(.jadeCheckbox)
                .accessibilityLabel(rule.name)

                Text(rule.name)
                    .font(JadeTypography.captionMedium)
                    .lineLimit(1)
                Spacer(minLength: 4)
                JadeIconButton(icon: .trash, title: localize("a11y.step.remove"), size: 22) {
                    orchestrator.removeCustomAutoRule(id: rule.id)
                }
            }

            HStack(spacing: 6) {
                JadePill(kindLabel, emphasis: .soft, height: 24, horizontalPadding: 8) {
                    let cycle: [AssetKind?] = [nil, .image, .text, .file, .link]
                    let currentIdx = cycle.firstIndex(of: rule.assetKind) ?? 0
                    var copy = rule
                    copy.assetKind = cycle[(currentIdx + 1) % cycle.count]
                    orchestrator.updateCustomAutoRule(copy)
                }
                JadeTextField(
                    placeholder: localize("flow.filter.nameContainsPlaceholder"),
                    text: Binding(
                        get: { rule.titleContains },
                        set: { next in
                            var copy = rule
                            copy.titleContains = next
                            orchestrator.updateCustomAutoRule(copy)
                        }
                    ),
                    height: 26,
                    radius: 9
                )
            }
        }
        .padding(9)
        .jadeSurface(.inset, radius: 12)
        .jadeHoverTrigger()
    }

    // MARK: - Condition Short Summary

    func conditionShortSummary(_ condition: WorkflowCondition) -> String {
        switch condition {
        case .assetKindIs(let kind):
            return localize(kindLocalizationKey(for: kind))
        case .byteSizeAtLeastKB(let kb):
            return "≥ \(kb) KB"
        case .byteSizeAtMostKB(let kb):
            return "≤ \(kb) KB"
        case .imageWidthAtLeast(let px):
            return "W ≥ \(px)px"
        case .imageHeightAtLeast(let px):
            return "H ≥ \(px)px"
        case .filenameMatchesRegex(let pattern):
            return "/\(pattern)/"
        case .textContainsKeyword(let keyword, _):
            return "\"\(keyword)\""
        case .itemCountAtLeast(let count):
            return "≥ \(count)"
        }
    }
}

private struct FlowFolderWatchExtensionsField: View {
    let placeholder: String
    let extensions: [String]
    let onCommit: ([String]) -> Void

    @State private var draft: String
    @FocusState private var isFocused: Bool

    init(
        placeholder: String,
        extensions: [String],
        onCommit: @escaping ([String]) -> Void
    ) {
        self.placeholder = placeholder
        self.extensions = extensions
        self.onCommit = onCommit
        self._draft = State(initialValue: extensions.joined(separator: ", "))
    }

    var body: some View {
        JadeTextField(
            placeholder: placeholder,
            text: $draft,
            height: 26,
            radius: 9,
            focus: $isFocused,
            onSubmit: { commitDraft(reformat: true) }
        )
        .onChange(of: draft) { _, newValue in
            let parsed = Self.parseExtensions(newValue)
            if parsed != extensions {
                onCommit(parsed)
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused {
                commitDraft(reformat: true)
            }
        }
        .onChange(of: extensions) { _, updated in
            if !isFocused {
                let normalized = updated.joined(separator: ", ")
                if draft != normalized {
                    draft = normalized
                }
            }
        }
    }

    private func commitDraft(reformat: Bool) {
        let parsed = Self.parseExtensions(draft)
        if parsed != extensions {
            onCommit(parsed)
        }
        if reformat {
            let normalized = parsed.joined(separator: ", ")
            if draft != normalized {
                draft = normalized
            }
        }
    }

    private static func parseExtensions(_ raw: String) -> [String] {
        raw
            .split(whereSeparator: { $0 == "," || $0 == " " })
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }
            .filter { !$0.isEmpty }
    }
}
