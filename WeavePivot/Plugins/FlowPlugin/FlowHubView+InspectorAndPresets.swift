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
    // MARK: - Trailing Inspector (`26.4%`): Parameters / Live Outputs & Trace

    func inspectorColumn(availableHeight: CGFloat) -> some View {
        VStack(spacing: 10) {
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
                    if isSecondaryContentReady {
                        if inspectorTab == 0 {
                            parametersInspectorBody
                        } else {
                            outputsAndHistoryBody
                        }
                    }
                }
                .padding(14)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(false)
            .clipped()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .jadeSurface(.card, radius: 18)
            .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: inspectorTab)
            .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: orchestrator.selectedStep?.id)

            if isSecondaryContentReady {
                automationDockPanel(availableHeight: availableHeight)
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            Color.clear.jadeSurface(.shell, radius: 21)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    var parametersInspectorBody: some View {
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

            VStack(alignment: .leading, spacing: 5) {
                Text(localize("flow.studio.inspector.failurePolicy"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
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
                    fontSize: 12.5
                )
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(localize("flow.studio.inspector.itemErrorPolicy"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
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
                    fontSize: 12.5
                )
            }

            if !workspaceProfileOptions.isEmpty {
                JadeDivider(opacity: 0.14)
                workspaceProfileBindingSection(workflow: workflow)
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
    var outputsAndHistoryBody: some View {
        if orchestrator.isMistShieldEnabled || orchestrator.isMistShieldActive() {
            Text(MistShieldMask.fixedPlaceholder)
        } else {
            visibleOutputsAndHistory
        }
    }

    @ViewBuilder
    private var visibleOutputsAndHistory: some View {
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
                ForEach(orchestrator.runHistory) { record in
                    historyRow(record)
                }
            }
        }
    }

    func outputPreviewCard(_ item: WorkflowOutputPreviewItem) -> some View {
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

    func makeDragItemProvider(for item: WorkflowOutputPreviewItem) -> NSItemProvider {
        guard !(orchestrator.isMistShieldEnabled || orchestrator.isMistShieldActive()) else { return NSItemProvider() }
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

    // MARK: - Step Parameters Inspector

    @ViewBuilder
    func stepParametersInspector(step: WorkflowStep) -> some View {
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
                expressionTokenStrip { token in
                    updateStepKind(step, to: .filterItems(allowedKinds: allowedKinds, minKB: minKB, maxKB: maxKB, nameContains: nameContains + token))
                }
            }

        case .conditionalBranch(let condition, let thenSteps, let elseSteps, let elsePassthrough):
            conditionalBranchInspector(
                step: step,
                condition: condition,
                thenSteps: thenSteps,
                elseSteps: elseSteps,
                elsePassthrough: elsePassthrough
            )

        case .splitTee(let primarySteps, let secondarySteps):
            splitTeeInspector(
                step: step,
                primarySteps: primarySteps,
                secondarySteps: secondarySteps
            )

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

        case .translateText(let sourceLanguage, let targetLanguage, let outputMode, let engineID):
            translateTextInspector(
                step: step,
                sourceLanguage: sourceLanguage,
                targetLanguage: targetLanguage,
                outputMode: outputMode,
                engineID: engineID
            )

        case .onDeviceAI(let task, let instruction, let outputFormat):
            onDeviceAIInspector(step: step, task: task, instruction: instruction, outputFormat: outputFormat)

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
                    Text(localize("flow.image.maxDimension"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer()
                    JadeDropdown(
                        label: localize("flow.image.maxDimension"),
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
            VStack(alignment: .leading, spacing: 6) {
                JadeTextField(
                    placeholder: "WeavePivot-Captures",
                    text: Binding(
                        get: { documentBaseName },
                        set: { updateStepKind(step, to: .captureExportPDF(documentBaseName: $0)) }
                    ),
                    height: 32
                )
                expressionTokenStrip { token in
                    updateStepKind(step, to: .captureExportPDF(documentBaseName: documentBaseName + token))
                }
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
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach(WorkflowFilenameFormatter.availableTokens, id: \.self) { token in
                            JadePill(token, emphasis: .soft, height: 24, horizontalPadding: 8) {
                                updateStepKind(step, to: .renamePattern(template: template + token))
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }
                .scrollIndicators(.hidden)
                Text(WorkflowFilenameFormatter.format(template: template, originalStem: "asset", fileExtension: "png", sourceApp: "Figma", oneBasedIndex: 1) + ".png")
                    .font(JadeTypography.caption.monospacedDigit())
                    .foregroundStyle(JadePalette.muted)
            }

        case .bundleZip(let archiveBaseName):
            VStack(alignment: .leading, spacing: 6) {
                JadeTextField(
                    placeholder: "WeavePivot-Workflow",
                    text: Binding(
                        get: { archiveBaseName },
                        set: { updateStepKind(step, to: .bundleZip(archiveBaseName: $0)) }
                    ),
                    height: 32
                )
                expressionTokenStrip { token in
                    updateStepKind(step, to: .bundleZip(archiveBaseName: archiveBaseName + token))
                }
            }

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

        case .externalTool(let commandID, let toolName, let arguments):
            externalToolInspector(step: step, commandID: commandID, toolName: toolName, arguments: arguments)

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
    func pluginStepParameterField(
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
                FlowLayoutChips(spacing: 6) {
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
                        .padding(.vertical, 4)
                        .padding(.horizontal, 2)
                    }
                    .scrollIndicators(.hidden)
                }
            }

        case .permissionLink, .secret:
            EmptyView()
        }
    }

    func historyRow(_ record: WorkflowRunRecord) -> some View {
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
            if let onOpenDeskRun {
                JadePill(localize("desk.run.open"), icon: .runHistory, emphasis: .soft, height: 26, horizontalPadding: 10) {
                    guard !(orchestrator.isMistShieldEnabled || orchestrator.isMistShieldActive()) else { return }
                    onOpenDeskRun(record.id)
                }
            }
        }
        .padding(9)
        .jadeSurface(.inset, radius: 12)
    }
}
