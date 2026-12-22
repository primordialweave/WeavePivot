import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

extension FlowHubView {
    // MARK: - Prompt-to-Flow Popover (`FLOW-P3-02`)

    var promptToFlowPopover: some View {
        let availability = orchestrator.onDeviceAIAvailability
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeIcon(name: .promptFlow, size: 18, style: .relief, useSemanticMaterial: true)
                Text(localize("flow.prompt.title"))
                    .font(JadeTypography.sectionHeader)
                Spacer(minLength: 8)
                JadeTagPill(
                    title: localize(availability.usesAppleIntelligence ? "flow.ai.engine.apple" : "flow.ai.engine.local"),
                    icon: .aiSpark,
                    material: availability.usesAppleIntelligence ? .lavenderViolet : .celadonJade,
                    emphasis: .soft
                )
            }

            HStack(spacing: 8) {
                JadeTextField(
                    placeholder: localize("flow.prompt.placeholder"),
                    text: $promptToFlowInput,
                    icon: .promptFlow,
                    height: 34,
                    onSubmit: {
                        triggerPromptCompilation()
                    }
                )
                JadePill(
                    localize("flow.prompt.generate"),
                    icon: .aiSpark,
                    emphasis: .prominent,
                    height: 34,
                    horizontalPadding: 14
                ) {
                    triggerPromptCompilation()
                }
            }

            if let result = promptCompilationResult {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text(result.workflow.name)
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.ink)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        JadeBadge(count: result.workflow.steps.count, style: .selected, compact: true)
                    }

                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(result.workflow.steps) { step in
                                JadeTagPill(
                                    title: displayTitle(for: step.kind),
                                    icon: icon(for: step.kind),
                                    material: step.kind.template == .onDeviceAI ? .lavenderViolet : .celadonJade,
                                    emphasis: .soft
                                )
                            }
                        }
                    }
                    .scrollIndicators(.hidden)

                    HStack {
                        Spacer(minLength: 0)
                        JadePill(
                            localize("flow.prompt.createFlow"),
                            icon: .check,
                            emphasis: .prominent,
                            height: 30,
                            horizontalPadding: 14
                        ) {
                            withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                _ = orchestrator.adoptCompiledWorkflow(result.workflow)
                                showingPromptToFlow = false
                                inspectorTab = 0
                            }
                        }
                    }
                }
                .padding(10)
                .jadeSurface(.inset, radius: 13)
            }
        }
        .padding(14)
        .frame(width: 440)
    }

    func triggerPromptCompilation() {
        let query = promptToFlowInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isCompilingPrompt else { return }
        isCompilingPrompt = true
        Task { @MainActor in
            let compiled = await orchestrator.compileWorkflowFromPrompt(query)
            promptCompilationResult = compiled
            isCompilingPrompt = false
        }
    }

    // MARK: - `.weaveflow` Permission Diff Security Review Card (`FLOW-P3-03`)

    func importReviewOverlay(_ review: WeaveFlowImportReview) -> some View {
        let riskMaterial: JadeMaterial
        let riskKey: String
        switch review.riskLevel {
        case .standard:
            riskMaterial = .celadonJade
            riskKey = "flow.import.risk.standard"
        case .elevated:
            riskMaterial = .amberHoney
            riskKey = "flow.import.risk.elevated"
        case .high:
            riskMaterial = .cinnabarRed
            riskKey = "flow.import.risk.high"
        }

        return ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    orchestrator.dismissImportReview()
                }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    JadeGlyph(.recipeAudit, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(localize("flow.import.reviewTitle"))
                            .font(JadeTypography.sectionHeader)
                        Text("\(review.sanitizedWorkflow.name) · v\(review.sourceSchemaVersion)")
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    JadeTagPill(
                        title: localize(riskKey),
                        icon: .recipeAudit,
                        material: riskMaterial,
                        emphasis: .prominent
                    )
                }

                VStack(alignment: .leading, spacing: 8) {
                    FlowLayoutChips(spacing: 6) {
                        JadeBadge(count: review.stepCount, style: .subtle, compact: true)
                        ForEach(review.declaredCapabilities, id: \.self) { cap in
                            JadeTagPill(
                                title: localizedCapabilityLabel(cap),
                                material: cap == "externalTool" ? .cinnabarRed : (cap == "onDeviceAI" ? .lavenderViolet : .celadonJade),
                                emphasis: .soft
                            )
                        }
                    }

                    if review.strippedExportPathCount > 0 {
                        JadeTagPill(
                            title: String(format: localize("flow.import.strippedPaths"), review.strippedExportPathCount),
                            icon: .folderOpen,
                            material: .amberHoney,
                            emphasis: .soft
                        )
                    }

                    if review.clearedExternalCommandCount > 0 {
                        JadeTagPill(
                            title: String(format: localize("flow.import.clearedCommands"), review.clearedExternalCommandCount),
                            icon: .terminalBridge,
                            material: .cinnabarRed,
                            emphasis: .soft
                        )
                    }

                    if !review.disabledPluginIDs.isEmpty || !review.missingPluginIDs.isEmpty {
                        FlowLayoutChips(spacing: 6) {
                            ForEach(review.disabledPluginIDs, id: \.self) { pid in
                                JadeTagPill(
                                    title: "\(pid) · \(localize("flow.import.disabledPluginBadge"))",
                                    icon: .plugins,
                                    material: .amberHoney,
                                    emphasis: .soft
                                )
                            }
                            ForEach(review.missingPluginIDs, id: \.self) { pid in
                                JadeTagPill(
                                    title: "\(pid) · \(localize("flow.import.missingPluginBadge"))",
                                    icon: .plugins,
                                    material: .cinnabarRed,
                                    emphasis: .soft
                                )
                            }
                            if let onOpenPluginSettings {
                                JadePill(localize("flow.import.openPlugins"), icon: .plugins, emphasis: .soft, height: 26, horizontalPadding: 10) {
                                    orchestrator.dismissImportReview()
                                    onOpenPluginSettings()
                                }
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .jadeSurface(.inset, radius: 14)

                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    JadePill(localize("flow.import.cancel"), emphasis: .regular, height: 32, horizontalPadding: 14) {
                        orchestrator.dismissImportReview()
                    }
                    .keyboardShortcut(.cancelAction)
                    JadePill(localize("flow.import.approve"), icon: .check, emphasis: .prominent, height: 32, horizontalPadding: 16) {
                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                            _ = orchestrator.commitReviewedImport(review)
                            inspectorTab = 0
                        }
                        onShowToast?(localize("flow.import.succeeded"), false)
                    }
                }
            }
            .padding(16)
            .frame(width: 440)
            .jadeSurface(.floatingGlass, radius: 20)
        }
        .onExitCommand {
            orchestrator.dismissImportReview()
        }
    }

    private func localizedCapabilityLabel(_ raw: String) -> String {
        if raw == "onDeviceAI" { return localize("flow.import.capability.onDeviceAI") }
        if raw == "externalTool" { return localize("flow.import.capability.externalTool") }
        if let cap = PluginCapability(rawValue: raw) {
            return localize(cap.localizationKey)
        }
        return raw
    }

    // MARK: - Default-OFF External CLI / Local MCP Stdio Dock Tab (`FLOW-P3-04`)

    var externalToolsDockBody: some View {
        let isEnabled = orchestrator.externalExtensionPolicy.isEnabled
        let commands = orchestrator.externalExtensionPolicy.approvedCommands

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Toggle(
                    localize("flow.external.enableLabel"),
                    isOn: Binding(
                        get: { isEnabled },
                        set: { orchestrator.setExternalExtensionsEnabled($0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.jadeSwitch)
                .fixedSize()

                Text(localize("flow.external.enableLabel"))
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if isEnabled {
                    JadePill(
                        localize("flow.external.addShort"),
                        icon: .plus,
                        emphasis: .soft,
                        height: 26,
                        horizontalPadding: 10
                    ) {
                        draftExternalLabel = ""
                        draftExternalPath = ""
                        draftExternalArgs = ""
                        draftExternalToolName = ""
                        draftExternalModeIndex = 0
                        showingAddExternalCommand = true
                    }
                    .jadePopover(isPresented: $showingAddExternalCommand) {
                        addExternalCommandPopover
                    }
                }
            }

            if !isEnabled {
                HStack(spacing: 6) {
                    JadeIcon(name: .terminalBridge, size: 15, style: .engraved, monochromeColor: JadePalette.muted)
                    Text(localize("flow.validation.externalDisabled"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .lineLimit(2)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 64)
                .jadeSurface(.inset, radius: 12)
            } else if commands.isEmpty {
                Text(localize("flow.external.empty"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .jadeSurface(.inset, radius: 12)
            } else {
                VStack(spacing: 6) {
                    ForEach(commands) { command in
                        HStack(spacing: 8) {
                            JadeTagPill(
                                title: command.mode == .mcpStdio ? "MCP" : "CLI",
                                material: command.mode == .mcpStdio ? .lavenderViolet : .blueWater,
                                emphasis: .soft
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(command.label)
                                    .font(JadeTypography.captionMedium)
                                    .lineLimit(1)
                                Text(URL(fileURLWithPath: command.executablePath).lastPathComponent)
                                    .font(JadeTypography.micro.monospaced())
                                    .foregroundStyle(JadePalette.muted)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            JadeIconButton(icon: .trash, title: localize("flow.external.delete"), size: 22) {
                                orchestrator.removeApprovedExternalCommand(id: command.id)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .jadeSurface(.inset, radius: 12)
                    }
                }
            }
        }
    }

    var addExternalCommandPopover: some View {
        let isValidPath: Bool = {
            guard !draftExternalPath.isEmpty else { return false }
            if case .success = FlowExternalToolRunner.validateExecutablePath(draftExternalPath) {
                return true
            }
            return false
        }()

        return VStack(alignment: .leading, spacing: 10) {
            Text(localize("flow.external.addCommand"))
                .font(JadeTypography.sectionHeader)

            JadeSegmentedControl(
                titles: [localize("flow.external.mode.cliPipe"), localize("flow.external.mode.mcpStdio")],
                jadeIcons: [.terminalBridge, .code],
                selection: $draftExternalModeIndex,
                style: .gem,
                height: 32,
                fontSize: 12.5
            )
            .frame(width: 220)

            HStack(spacing: 8) {
                JadePill(localize("flow.external.pickBinary"), icon: .folderOpen, emphasis: .soft, height: 30, horizontalPadding: 10) {
                    Task { @MainActor in
                        if let url = await JadeFileDialog.open().first {
                            draftExternalPath = url.path
                            if draftExternalLabel.isEmpty {
                                draftExternalLabel = url.lastPathComponent
                            }
                        }
                    }
                }
                if !draftExternalPath.isEmpty {
                    JadeTagPill(
                        title: URL(fileURLWithPath: draftExternalPath).lastPathComponent,
                        icon: isValidPath ? .checkCircle : .warning,
                        material: isValidPath ? .celadonJade : .cinnabarRed,
                        emphasis: .soft
                    )
                }
            }

            JadeTextField(
                placeholder: localize("flow.external.labelPlaceholder"),
                text: $draftExternalLabel,
                height: 32
            )

            JadeTextField(
                placeholder: localize("flow.external.argsPlaceholder"),
                text: $draftExternalArgs,
                monospaced: true,
                height: 32
            )

            if draftExternalModeIndex == 1 {
                JadeTextField(
                    placeholder: localize("flow.external.toolNamePlaceholder"),
                    text: $draftExternalToolName,
                    monospaced: true,
                    height: 32
                )
            }

            HStack {
                Spacer(minLength: 0)
                JadePill(localize("flow.external.saveCommand"), icon: .check, emphasis: .prominent, height: 30, horizontalPadding: 14) {
                    let args = draftExternalArgs
                        .components(separatedBy: .whitespacesAndNewlines)
                        .filter { !$0.isEmpty }
                    let cmd = FlowApprovedExternalCommand(
                        label: draftExternalLabel,
                        executablePath: draftExternalPath,
                        defaultArguments: args,
                        mode: draftExternalModeIndex == 1 ? .mcpStdio : .cliPipe,
                        defaultToolName: draftExternalModeIndex == 1 ? draftExternalToolName : nil
                    )
                    if orchestrator.addApprovedExternalCommand(cmd) {
                        automationDockTab = 2
                        automationDockExpanded = true
                        showingAddExternalCommand = false
                    } else {
                        onShowToast?(localize("flow.external.invalidBinary"), true)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 330)
    }

    // MARK: - Step Parameters Inspector Extensions (`FLOW-P3-01`, `FLOW-P3-04`)

    func translateTextInspector(
        step: WorkflowStep,
        sourceLanguage: String,
        targetLanguage: String,
        outputMode: OfflineTranslationOutputMode,
        engineID: TranslationEngineID?
    ) -> some View {
        let autoLabel = localize("flow.translate.auto")
        let preferZH = OfflineTranslationFormatter.prefersChineseUI(localize: localize)
        let presets = OfflineTranslationLanguagePreset.allCases
        let optionLabels = presets.map {
            OfflineTranslationFormatter.localizedLanguageName(for: $0.rawValue, preferChinese: preferZH, autoLabel: autoLabel)
        }
        let followDefaultLabel = localize("flow.translate.engineFollowDefault")
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(localize("flow.translate.engine"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                Spacer()
                JadeTranslationEngineMenu(
                    optionalSelection: engineID,
                    followDefaultTitle: followDefaultLabel,
                    height: 30,
                    localize: localize
                ) { chosen in
                    updateStepKind(
                        step,
                        to: .translateText(
                            sourceLanguage: sourceLanguage,
                            targetLanguage: targetLanguage,
                            outputMode: outputMode,
                            engineID: chosen
                        )
                    )
                }
            }

            HStack {
                Text(localize("capture.vision.translation.source"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                Spacer()
                JadeDropdown(
                    label: localize("capture.vision.translation.source"),
                    value: Binding(
                        get: {
                            OfflineTranslationFormatter.localizedLanguageName(
                                for: sourceLanguage,
                                preferChinese: preferZH,
                                autoLabel: autoLabel
                            )
                        },
                        set: { picked in
                            if let match = presets.first(where: {
                                OfflineTranslationFormatter.localizedLanguageName(
                                    for: $0.rawValue,
                                    preferChinese: preferZH,
                                    autoLabel: autoLabel
                                ) == picked
                            }) {
                                updateStepKind(
                                    step,
                                    to: .translateText(
                                        sourceLanguage: match.rawValue,
                                        targetLanguage: targetLanguage,
                                        outputMode: outputMode,
                                        engineID: engineID
                                    )
                                )
                            }
                        }
                    ),
                    options: optionLabels,
                    height: 32,
                    radius: 16,
                    fontSize: 12.5,
                    fixedWidth: 156
                )
            }

            HStack {
                Text(localize("capture.vision.translation.target"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                Spacer()
                JadeDropdown(
                    label: localize("capture.vision.translation.target"),
                    value: Binding(
                        get: {
                            OfflineTranslationFormatter.localizedLanguageName(
                                for: targetLanguage,
                                preferChinese: preferZH,
                                autoLabel: autoLabel
                            )
                        },
                        set: { picked in
                            if let match = presets.first(where: {
                                OfflineTranslationFormatter.localizedLanguageName(
                                    for: $0.rawValue,
                                    preferChinese: preferZH,
                                    autoLabel: autoLabel
                                ) == picked
                            }) {
                                updateStepKind(
                                    step,
                                    to: .translateText(
                                        sourceLanguage: sourceLanguage,
                                        targetLanguage: match.rawValue,
                                        outputMode: outputMode,
                                        engineID: engineID
                                    )
                                )
                            }
                        }
                    ),
                    options: optionLabels,
                    height: 32,
                    radius: 16,
                    fontSize: 12.5,
                    fixedWidth: 156
                )
            }

            JadeSegmentedControl(
                titles: [
                    localize(OfflineTranslationOutputMode.translatedOnly.localizationKey),
                    localize(OfflineTranslationOutputMode.bilingual.localizationKey)
                ],
                selection: Binding(
                    get: { outputMode == .bilingual ? 1 : 0 },
                    set: { idx in
                        let nextMode: OfflineTranslationOutputMode = idx == 1 ? .bilingual : .translatedOnly
                        updateStepKind(
                            step,
                            to: .translateText(
                                sourceLanguage: sourceLanguage,
                                targetLanguage: targetLanguage,
                                outputMode: nextMode,
                                engineID: engineID
                            )
                        )
                    }
                ),
                style: .gem,
                height: 30,
                fontSize: 12,
                maxWidth: 224
            )
        }
    }

    func onDeviceAIInspector(
        step: WorkflowStep,
        task: FlowAITaskKind,
        instruction: String,
        outputFormat: FlowAIStructuredFormat
    ) -> some View {
        let availability = orchestrator.onDeviceAIAvailability
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                JadeTagPill(
                    title: localize(availability.usesAppleIntelligence ? "flow.ai.engine.apple" : "flow.ai.engine.local"),
                    icon: .aiSpark,
                    material: availability.usesAppleIntelligence ? .lavenderViolet : .celadonJade,
                    emphasis: .soft
                )
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(localize("flow.step.kind.onDeviceAI"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                JadeDropdown(
                    label: localize("flow.step.kind.onDeviceAI"),
                    value: Binding(
                        get: { localize(task.localizationKey) },
                        set: { picked in
                            if let match = FlowAITaskKind.allCases.first(where: { localize($0.localizationKey) == picked }) {
                                updateStepKind(step, to: .onDeviceAI(task: match, instruction: instruction, outputFormat: outputFormat))
                            }
                        }
                    ),
                    options: FlowAITaskKind.allCases.map { localize($0.localizationKey) },
                    height: 32,
                    radius: 16,
                    fontSize: 12.5
                )
            }

            if task == .extractStructured {
                HStack {
                    Text(localize("flow.ai.format.label"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer()
                    JadeDropdown(
                        label: localize("flow.ai.format.label"),
                        value: Binding(
                            get: { outputFormat.displayTitle },
                            set: { picked in
                                if let match = FlowAIStructuredFormat.allCases.first(where: { $0.displayTitle == picked }) {
                                    updateStepKind(step, to: .onDeviceAI(task: task, instruction: instruction, outputFormat: match))
                                }
                            }
                        ),
                        options: FlowAIStructuredFormat.allCases.map(\.displayTitle),
                        height: 32,
                        radius: 16,
                        fontSize: 13,
                        fixedWidth: 96
                    )
                }
            }

            JadeTextField(
                placeholder: localize("flow.ai.instruction.placeholder"),
                text: Binding(
                    get: { instruction },
                    set: { updateStepKind(step, to: .onDeviceAI(task: task, instruction: $0, outputFormat: outputFormat)) }
                ),
                height: 32
            )
        }
    }

    func externalToolInspector(
        step: WorkflowStep,
        commandID: UUID?,
        toolName: String,
        arguments: [String]
    ) -> some View {
        let policy = orchestrator.externalExtensionPolicy
        let selectedCmd = policy.command(id: commandID)
        let unselectedLabel = localize("flow.external.selectCommand")
        let labelCounts = Dictionary(grouping: policy.approvedCommands, by: \.label).mapValues(\.count)
        var usedOptions: Set<String> = [unselectedLabel]
        var optionEntries: [(label: String, commandID: UUID)] = []
        for cmd in policy.approvedCommands {
            let base: String
            if (labelCounts[cmd.label] ?? 0) > 1 {
                let exe = URL(fileURLWithPath: cmd.executablePath).lastPathComponent
                base = "\(cmd.label) (\(exe))"
            } else {
                base = cmd.label
            }
            var candidate = base
            var suffix = 2
            while usedOptions.contains(candidate) {
                candidate = "\(base) #\(suffix)"
                suffix += 1
            }
            usedOptions.insert(candidate)
            optionEntries.append((label: candidate, commandID: cmd.id))
        }
        let optionLabels = [unselectedLabel] + optionEntries.map(\.label)
        let idByOption = Dictionary(uniqueKeysWithValues: optionEntries.map { ($0.label, $0.commandID) })
        let optionByID = Dictionary(uniqueKeysWithValues: optionEntries.map { ($0.commandID, $0.label) })

        return VStack(alignment: .leading, spacing: 10) {
            if !policy.isEnabled {
                HStack(spacing: 8) {
                    JadeTagPill(
                        title: localize("flow.validation.externalDisabled"),
                        icon: .terminalBridge,
                        material: .amberHoney,
                        emphasis: .soft
                    )
                    Spacer(minLength: 4)
                    JadePill(localize("flow.external.openDrawer"), icon: .terminalBridge, emphasis: .soft, height: 28, horizontalPadding: 10) {
                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                            automationDockTab = 2
                            automationDockExpanded = true
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text(localize("flow.step.kind.externalTool"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    JadeDropdown(
                        label: localize("flow.step.kind.externalTool"),
                        value: Binding(
                            get: { selectedCmd.flatMap { optionByID[$0.id] } ?? unselectedLabel },
                            set: { picked in
                                let matchedID = idByOption[picked]
                                updateStepKind(step, to: .externalTool(commandID: matchedID, toolName: toolName, arguments: arguments))
                            }
                        ),
                        options: optionLabels,
                        height: 32,
                        radius: 16,
                        fontSize: 12.5
                    )
                }

                if selectedCmd?.mode == .mcpStdio {
                    JadeTextField(
                        placeholder: localize("flow.external.toolNamePlaceholder"),
                        text: Binding(
                            get: { toolName },
                            set: { updateStepKind(step, to: .externalTool(commandID: commandID, toolName: $0, arguments: arguments)) }
                        ),
                        monospaced: true,
                        height: 32
                    )
                }

                FlowExternalArgsField(
                    stepID: step.id,
                    placeholder: localize("flow.external.argsPlaceholder"),
                    arguments: arguments
                ) { split in
                    updateStepKind(step, to: .externalTool(commandID: commandID, toolName: toolName, arguments: split))
                }
                .id(step.id)
            }
        }
    }
}

private struct FlowExternalArgsField: View {
    let stepID: UUID
    let placeholder: String
    let arguments: [String]
    let onCommit: ([String]) -> Void

    @State private var draft: String
    @FocusState private var isFocused: Bool

    init(
        stepID: UUID,
        placeholder: String,
        arguments: [String],
        onCommit: @escaping ([String]) -> Void
    ) {
        self.stepID = stepID
        self.placeholder = placeholder
        self.arguments = arguments
        self.onCommit = onCommit
        self._draft = State(initialValue: arguments.joined(separator: " "))
    }

    var body: some View {
        JadeTextField(
            placeholder: placeholder,
            text: $draft,
            monospaced: true,
            height: 32,
            focus: $isFocused,
            onSubmit: { commitDraft(reformat: true) }
        )
        .onChange(of: stepID) { _, _ in
            draft = arguments.joined(separator: " ")
        }
        .onChange(of: draft) { _, newValue in
            let parsed = Self.parseArguments(newValue)
            if parsed != arguments {
                onCommit(parsed)
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused {
                commitDraft(reformat: true)
            }
        }
        .onChange(of: arguments) { _, updated in
            if !isFocused {
                let normalized = updated.joined(separator: " ")
                if draft != normalized {
                    draft = normalized
                }
            }
        }
    }

    private func commitDraft(reformat: Bool) {
        let parsed = Self.parseArguments(draft)
        if parsed != arguments {
            onCommit(parsed)
        }
        if reformat {
            let normalized = parsed.joined(separator: " ")
            if draft != normalized {
                draft = normalized
            }
        }
    }

    private static func parseArguments(_ raw: String) -> [String] {
        raw.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
    }
}

struct FlowLayoutChips: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 400
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
