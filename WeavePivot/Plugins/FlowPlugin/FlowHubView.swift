import SwiftUI

/// V0.2 Weave Flow Preset Center (`FLOW-01`, `PROTO-FLOW-01`):
/// three ready-to-run serial presets backed by `TaskEngine` with crisp cards & zero Glass-on-Glass.
public struct FlowHubView: View {
    @Bindable var runner: FlowPresetRunner
    let localize: (String) -> String
    let onCopyText: @MainActor (String) -> Void

    public init(
        runner: FlowPresetRunner,
        localize: @escaping (String) -> String,
        onCopyText: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self.runner = runner
        self.localize = localize
        self.onCopyText = onCopyText
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.md.rawValue)) {
                headerBar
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
            .padding(CGFloat(WeaveSpacing.lg.rawValue))
        }
        .background(WeaveColorToken.surfaceCanvas.color)
        .task {
            runner.observeTasks()
        }
    }

    private var headerBar: some View {
        HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            WeaveIcons.feature(.flowPresets)
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
                .foregroundStyle(WeaveColorToken.jadeDeep.color)

            Text(localize("flow.sidebar.title"))
                .font(WeaveTypography.sectionTitle.font)
                .foregroundStyle(WeaveColorToken.textPrimary.color)

            if !runner.stagedAssetIDs.isEmpty {
                StatusBadge(kind: .info, text: "\(runner.stagedAssetIDs.count) \(localize("desk.selection.count"))")
                Button(localize("component.search.clear")) {
                    runner.clearStagedAssets()
                }
                .buttonStyle(.plain)
                .font(WeaveTypography.compactLabel.font)
                .foregroundStyle(WeaveColorToken.jadeDeep.color)
            }

            Spacer()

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
        }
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
}
