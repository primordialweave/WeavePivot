import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem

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

extension FlowHubView {
    // MARK: - Center Pipeline Canvas (`.infinity`)

    var canvasColumn: some View {
        VStack(spacing: 10) {
            studioBar
            studioCanvas
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            Color.clear.jadeSurface(.shell, radius: 21)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    var studioBar: some View {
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
                    emphasis: .prominent,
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

    /// Single cached `14×14 pt @2x` tiled dot-grid bitmap replacing a ~3,000-iteration SwiftUI `Canvas` loop.
    private static let studioDotGridTileImage: NSImage = {
        let tilePoints: CGFloat = 14.0
        let scale: CGFloat = 2.0
        let pixelSide = Int(tilePoints * scale)
        let image = NSImage(size: NSSize(width: tilePoints, height: tilePoints))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSide,
            pixelsHigh: pixelSide,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return image
        }
        rep.size = NSSize(width: tilePoints, height: tilePoints)
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.shouldAntialias = true
            let dotColor = NSColor(srgbRed: 0.090, green: 0.615, blue: 0.388, alpha: 0.20)
            dotColor.setFill()
            // Match prior Canvas coordinates (x = 8, y = 9 from top in a 14×14 pt cell).
            let dotRect = NSRect(x: 8.0, y: tilePoints - 9.0 - 1.2, width: 1.2, height: 1.2)
            NSBezierPath(ovalIn: dotRect).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        image.addRepresentation(rep)
        return image
    }()

    var studioCanvas: some View {
        ZStack(alignment: .top) {
            Image(nsImage: Self.studioDotGridTileImage)
                .resizable(resizingMode: .tile)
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

                        VStack(spacing: 0) {
                            // 1. Explicit Input Node (`FLOW-P1-05`)
                            explicitInputNode(workflow: workflow)

                            let leadStatus: FlowWeftMotion.ConnectorStatus = displayedStepRecords.isEmpty ? .pending : .succeeded
                            stepConnector(insertIndex: 0, stepEnabled: true, stepRun: nil, overrideStatus: leadStatus)

                            // 2. Drag-reorderable Step Chain
                            ForEach(Array(workflow.steps.enumerated()), id: \.element.id) { index, step in
                                let stepRun = displayedStepRecords.first(where: { $0.id == step.id })
                                VStack(spacing: 0) {
                                    stepNodeCard(
                                        index: index,
                                        totalCount: workflow.steps.count,
                                        step: step,
                                        stepRun: stepRun
                                    )

                                    if index < workflow.steps.count - 1 {
                                        stepConnector(insertIndex: index + 1, stepEnabled: step.isEnabled, stepRun: stepRun)
                                    }
                                }
                                .transition(JadeStageChoreography.stepCardTransition(reduceMotion: reduceMotion))
                            }
                            .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: workflow.steps.map(\.id))

                            addStepTriggerButton(insertAt: nil)
                                .padding(.top, 14)
                        }
                        .id(workflow.id)
                        .transition(JadeStageChoreography.inspectorSwapTransition(reduceMotion: reduceMotion))
                    }
                }
                .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: orchestrator.selectedWorkflow?.id)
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

    func explicitInputNode(workflow: SerialWorkflowDefinition) -> some View {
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
        .jadeDropTargetAura(isTargeted: isDropHoveringInput, cornerRadius: 18)
        .onDrop(of: [.fileURL, .plainText, .utf8PlainText], isTargeted: $isDropHoveringInput) { providers in
            let handled = handleInputDrop(providers: providers)
            if handled {
                JadeDragFeedback.performDropSettleHaptic(reduceMotion: reduceMotion)
            }
            return handled
        }
    }

    func stagedInputChip(_ preview: FlowStagedInputPreview) -> some View {
        let mist = orchestrator.isMistShieldEnabled || orchestrator.isMistShieldActive()
        return HStack(spacing: 6) {
            if !mist, let thumbData = preview.thumbnailData, let nsImage = Self.cachedPreviewThumbnail(keyID: preview.id, data: thumbData) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 24, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                JadeIcon(name: mist ? .mistVeil : icon(for: preview.assetKind), size: 16, style: .duoJade, useSemanticMaterial: true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(mist ? MistShieldMask.fixedPlaceholder : preview.title)
                    .font(JadeTypography.captionMedium)
                    .lineLimit(1)
                    .frame(maxWidth: 112, alignment: .leading)
                if !mist, preview.byteCount > 0 {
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

    var deskAssetPickerPopover: some View {
        let mist = orchestrator.isMistShieldEnabled || orchestrator.isMistShieldActive()
        let assets = mist ? [] : (onPickDeskAssets?() ?? [])
        return VStack(alignment: .leading, spacing: 8) {
            JadeSectionHeader(localize("flow.input.fromDesk"))
            if assets.isEmpty {
                Text(mist ? MistShieldMask.fixedPlaceholder : localize("component.results.none"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .frame(maxWidth: .infinity, minHeight: 54)
            } else {
                JadeScrollViewport {
                    VStack(spacing: 4) {
                        ForEach(assets.prefix(24)) { asset in
                            let alreadyAdded = orchestrator.stagedAssetIDs.contains(asset.id)
                            JadeSelectableRow(
                                mist ? MistShieldMask.fixedPlaceholder : asset.defaultDisplayTitle,
                                selected: alreadyAdded,
                                height: 30,
                                radius: 10,
                                fontSize: 12.5,
                                horizontalPadding: 8,
                                spacing: 8,
                                action: {
                                    var next = orchestrator.stagedAssetIDs
                                    if alreadyAdded { next.remove(asset.id) } else { next.insert(asset.id) }
                                    orchestrator.stageAssets(next, from: .deskResident)
                                },
                                leading: {
                                    JadeIcon(name: icon(for: asset.kind), size: 16, style: .duoJade, useSemanticMaterial: true)
                                },
                                trailing: {
                                    if alreadyAdded {
                                        JadeIcon(name: .checkCircle, size: 15, style: .relief, material: .imperialEmerald)
                                    }
                                }
                            )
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

    func stepNodeCard(
        index: Int,
        totalCount: Int,
        step: WorkflowStep,
        stepRun: WorkflowStepRunRecord?
    ) -> some View {
        let isSelected = orchestrator.selectedStep?.id == step.id
        let stepTitle = displayTitle(for: step.kind)
        let mist = orchestrator.isMistShieldEnabled || orchestrator.isMistShieldActive()
        let isFailedStep = stepRun?.state == .failed
        let failureShakeToken = stepFailureShakeTokens[step.id] ?? 0

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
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
                                if !mist, let branchSummary = stepRun?.branchSummary, !branchSummary.isEmpty {
                                    JadeTagPill(title: branchSummary, material: .blueWater, emphasis: .soft)
                                }
                                if !mist, let delta = byteDeltaLabel(for: stepRun) {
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

            if step.kind.isControlFlow {
                controlFlowBranchLanes(for: step)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: 520)
        .jadeSurface(.card, radius: 18, selected: isSelected)
        .overlay {
            if isFailedStep {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(JadePalette.error.opacity(0.68), lineWidth: 1.4)
                    .allowsHitTesting(false)
            }
        }
        .modifier(FlowStepFailureShakeEffect(shakeToken: failureShakeToken, reduceMotion: reduceMotion))
        .jadeHoverTrigger()
        .overlay(alignment: .top) {
            if dropTargetedStepID == step.id {
                JadeReorderInsertionBar(width: 492)
                    .offset(y: -5)
                    .transition(.opacity)
            }
        }
        .animation(
            JadeMotion.resolve(JadeMotion.micro, reduceMotion: reduceMotion),
            value: dropTargetedStepID == step.id
        )
        .animation(
            JadeMotion.resolve(JadeMotion.micro, reduceMotion: reduceMotion),
            value: isFailedStep
        )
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
            if dropTargetedStepID == step.id {
                dropTargetedStepID = nil
            }
            guard let raw = items.first, let draggedID = UUID(uuidString: raw), draggedID != step.id else {
                return false
            }
            withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                orchestrator.moveStep(id: draggedID, toIndex: index)
            }
            JadeDragFeedback.performDropSettleHaptic(reduceMotion: reduceMotion)
            onPlayAcousticCue?(.jadeSettle)
            return true
        } isTargeted: { targeted in
            if targeted {
                if dropTargetedStepID != step.id {
                    dropTargetedStepID = step.id
                    JadeDragFeedback.performTargetChangeHaptic(reduceMotion: reduceMotion)
                }
            } else if dropTargetedStepID == step.id {
                dropTargetedStepID = nil
            }
        }
    }

    func triggerFailureFeedbackIfNeeded(records: [WorkflowStepRunRecord]) {
        var newlyFailedIDs: [UUID] = []
        for record in records {
            let previous = lastObservedStepStates[record.id]
            if record.state == .failed && previous != .failed {
                newlyFailedIDs.append(record.id)
            }
            lastObservedStepStates[record.id] = record.state
        }
        guard !newlyFailedIDs.isEmpty else { return }
        if !reduceMotion {
            let shakeAnimation = JadeMotion.resolve(.easeOut(duration: 0.18), reduceMotion: reduceMotion)
            withAnimation(shakeAnimation) {
                for stepID in newlyFailedIDs {
                    stepFailureShakeTokens[stepID, default: 0] += 1.0
                }
            }
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
        onPlayAcousticCue?(.softFault)
    }

    func stepConnector(
        insertIndex: Int,
        stepEnabled: Bool,
        stepRun: WorkflowStepRunRecord?,
        overrideStatus: FlowWeftMotion.ConnectorStatus? = nil
    ) -> some View {
        let mist = orchestrator.isMistShieldEnabled || orchestrator.isMistShieldActive()
        let status = overrideStatus ?? FlowWeftMotion.connectorStatus(
            stepEnabled: stepEnabled,
            stepRunState: stepRun?.state
        )
        let summary: String? = if !mist, let count = stepRun?.outputCount, let bytes = stepRun?.outputBytes {
            "\(count) · \(ToolboxByteFormatter.format(bytes))"
        } else {
            nil
        }
        return FlowWeftConnectorView(
            status: status,
            outputSummary: summary,
            insertTooltip: localize("flow.studio.action.insertStep"),
            reduceMotion: reduceMotion
        ) {
            branchInsertTarget = nil
            operatorInsertIndex = insertIndex
            operatorSearch = ""
            operatorCategoryFilter = nil
            showingOperatorPicker = true
        }
    }

    // MARK: - Searchable & Categorized Operator Picker (`FLOW-P1-05`)

    func addStepTriggerButton(insertAt index: Int?) -> some View {
        JadePill(localize("flow.studio.action.addStep"), icon: .plus, emphasis: .soft, height: 36, horizontalPadding: 14) {
            branchInsertTarget = nil
            operatorInsertIndex = index
            operatorSearch = ""
            operatorCategoryFilter = nil
            showingOperatorPicker = true
        }
    }

    private var allCatalogOperators: [FlowOperatorCatalogEntry] {
        let templates = branchInsertTarget != nil
            ? WorkflowStepTemplate.nestedEligibleTemplates
            : WorkflowStepTemplate.builtInTemplates
        var entries: [FlowOperatorCatalogEntry] = templates.map { template in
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

    var operatorPickerModal: some View {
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

        let modalTitle = (branchInsertTarget != nil || operatorInsertIndex != nil)
            ? localize("flow.studio.action.insertStep")
            : localize("flow.studio.action.addStep")

        return JadeSheetContainer(
            title: modalTitle,
            icon: .plus,
            minWidth: 400,
            idealWidth: 440
        ) {
            VStack(alignment: .leading, spacing: 10) {
                JadeTextField(
                    placeholder: localize("flow.picker.searchPlaceholder"),
                    text: $operatorSearch,
                    height: 32,
                    radius: 10,
                    clearLabel: localize("component.search.clear"),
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
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }
                .scrollIndicators(.hidden)

                JadeScrollViewport {
                    VStack(spacing: 4) {
                        if filtered.isEmpty {
                            Text(localize("component.results.none"))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.muted)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .transition(JadeCardChoreography.filterTransition(reduceMotion: reduceMotion))
                        } else {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { index, entry in
                                let compatible = !entry.acceptedKinds.isDisjoint(with: upstreamKinds)
                                Button {
                                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                        if let branchTarget = branchInsertTarget {
                                            switch entry.source {
                                            case .builtIn(let template):
                                                orchestrator.appendSubStep(
                                                    template: template,
                                                    intoParentID: branchTarget.parentStepID,
                                                    lane: branchTarget.lane
                                                )
                                            case .plugin(let reg):
                                                orchestrator.appendPluginSubStep(
                                                    reg,
                                                    resolvedTitle: entry.title,
                                                    intoParentID: branchTarget.parentStepID,
                                                    lane: branchTarget.lane
                                                )
                                            }
                                        } else {
                                            switch entry.source {
                                            case .builtIn(let template):
                                                orchestrator.appendStep(template: template, at: operatorInsertIndex)
                                            case .plugin(let reg):
                                                orchestrator.appendPluginStep(reg, resolvedTitle: entry.title, at: operatorInsertIndex)
                                            }
                                        }
                                        branchInsertTarget = nil
                                        operatorInsertIndex = nil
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
                                .jadeCardCascade(
                                    wave: operatorPickerWave,
                                    index: index,
                                    columns: 1,
                                    maxItems: 10
                                )
                                .transition(JadeCardChoreography.filterTransition(reduceMotion: reduceMotion))
                            }
                        }
                    }
                    .animation(
                        JadeMotion.resolve(JadeCardChoreography.filterReflowAnimation, reduceMotion: reduceMotion),
                        value: filtered.map(\.id)
                    )
                }
                .frame(maxHeight: 320)
                .onChange(of: operatorCategoryFilter) { _, _ in
                    operatorPickerWave.trigger(isTabEntry: false, reduceMotion: reduceMotion)
                }
                .onAppear {
                    operatorPickerWave.trigger(isTabEntry: true, reduceMotion: reduceMotion)
                }
            }
        } footer: {
            Spacer()
            JadePill(localize("component.action.close"), height: 32) {
                showingOperatorPicker = false
            }
            .keyboardShortcut(.cancelAction)
        }
    }
}
