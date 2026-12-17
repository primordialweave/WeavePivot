import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

// MARK: - TBX-P2-01: Text Diff Workbench

struct ToolboxTextDiffWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var onlyChanges = false
    @State private var diffResult: ToolboxDiffResult?

    private struct DiffTaskKey: Equatable {
        let left: String
        let right: String
        let options: ToolboxDiffOptions
    }

    var body: some View {
        let result = diffResult
        let allRows = result?.rows ?? []
        let visibleRows = onlyChanges ? allRows.filter { $0.kind != .unchanged } : allRows
        let taskKey = DiffTaskKey(
            left: store.diffLeftText,
            right: store.diffRightText,
            options: store.diffOptions
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                controlBar(result: result)

                HStack(alignment: .top, spacing: 12) {
                    inputCard(
                        title: localize("toolbox.diff.left"),
                        text: $store.diffLeftText
                    )
                    inputCard(
                        title: localize("toolbox.diff.right"),
                        text: $store.diffRightText
                    )
                }

                diffOutputCard(result: result, visibleRows: visibleRows)
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
        .task(id: taskKey) {
            if taskKey.left.isEmpty && taskKey.right.isEmpty {
                diffResult = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            let computed = await Task.detached(priority: .userInitiated) {
                ToolboxTextDiffService.diff(
                    left: taskKey.left,
                    right: taskKey.right,
                    options: taskKey.options
                )
            }.value
            guard !Task.isCancelled else { return }
            diffResult = computed
        }
    }

    private func controlBar(result: ToolboxDiffResult?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadePill(localize("toolbox.diff.compareLatestTwo"), icon: .layoutSplit, emphasis: .prominent, height: 32, horizontalPadding: 11) {
                    let recent = bridge.recentClipboardTexts(2)
                    if recent.count >= 2 {
                        store.diffLeftText = recent[1]
                        store.diffRightText = recent[0]
                    } else if recent.count == 1 {
                        store.diffRightText = recent[0]
                        bridge.showToast(localize("toolbox.diff.needTwoClipboard"), true)
                    } else {
                        bridge.showToast(localize("toolbox.diff.needTwoClipboard"), true)
                    }
                }
                .disabled(bridge.isMistEnabled)

                JadePill(localize("toolbox.codec.swap"), icon: .swapHorizontal, emphasis: .soft, height: 32, horizontalPadding: 10) {
                    let prevLeft = store.diffLeftText
                    store.diffLeftText = store.diffRightText
                    store.diffRightText = prevLeft
                }

                JadePill(localize("toolbox.diff.copyPatch"), icon: .copy, emphasis: .soft, height: 32, horizontalPadding: 10) {
                    bridge.copyText(result?.unifiedPatch ?? "")
                }
                .disabled((result?.unifiedPatch ?? "").isEmpty)

                Spacer(minLength: 0)

                JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 32, horizontalPadding: 10) {
                    store.diffLeftText = ""
                    store.diffRightText = ""
                }
            }

            HStack(spacing: 14) {
                Toggle(localize("toolbox.diff.formatJSON"), isOn: $store.diffOptions.formatJSONFirst)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)
                Toggle(localize("toolbox.diff.ignoreWhitespace"), isOn: $store.diffOptions.ignoreWhitespace)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)
                Toggle(localize("toolbox.diff.ignoreCase"), isOn: $store.diffOptions.ignoreCase)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)
                Toggle(localize("toolbox.diff.onlyChanges"), isOn: $onlyChanges)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .jadeSurface(.card, radius: 16)
    }

    private func inputCard(title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                JadeSectionHeader(title, showsRule: false)
                Spacer()
                JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 27, horizontalPadding: 9) {
                    if let pasted = bridge.readClipboardText() {
                        text.wrappedValue = pasted
                    }
                }
            }
            JadeTextArea(text: text, monospaced: true, minHeight: 160)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .jadeSurface(.card, radius: 16)
    }

    private func diffOutputCard(result: ToolboxDiffResult?, visibleRows: [ToolboxDiffRow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeSectionHeader(localize("toolbox.diff.result"), showsRule: false)
                JadeTagPill(title: "+\(result?.addedCount ?? 0)", material: .imperialEmerald)
                JadeTagPill(title: "-\(result?.removedCount ?? 0)", material: .cinnabarRed)
                JadeTagPill(title: "~\(result?.modifiedCount ?? 0)", material: .amberHoney)
                if result?.jsonFormatApplied == true {
                    JadeTagPill(title: "JSON", icon: .jsonBraces, material: .blueWater)
                }
                Spacer(minLength: 0)
            }

            if visibleRows.isEmpty {
                HStack {
                    Spacer()
                    Text(localize((result?.hasChanges ?? false) ? "toolbox.diff.noChangesInFilter" : "toolbox.diff.identical"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .padding(.vertical, 20)
                    Spacer()
                }
                .jadeSurface(.inset, radius: 11)
            } else {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(visibleRows.prefix(400)) { row in
                        diffRowView(row)
                    }
                }
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18)
    }

    @ViewBuilder
    private func diffRowView(_ row: ToolboxDiffRow) -> some View {
        switch row.kind {
        case .unchanged:
            HStack(alignment: .top, spacing: 8) {
                lineNoText(row.leftLineNumber)
                lineNoText(row.rightLineNumber)
                Text(" ")
                    .font(JadeTypography.code)
                    .foregroundStyle(JadePalette.muted)
                Text(row.leftText.isEmpty ? " " : row.leftText)
                    .font(JadeTypography.code)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)

        case .added:
            HStack(alignment: .top, spacing: 8) {
                lineNoText(nil)
                lineNoText(row.rightLineNumber)
                Text("+")
                    .font(JadeTypography.code.weight(.semibold))
                    .foregroundStyle(JadeMaterial.imperialEmerald.spec.body)
                Text(row.rightText.isEmpty ? " " : row.rightText)
                    .font(JadeTypography.code)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(JadeMaterial.imperialEmerald.spec.body.opacity(0.11), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

        case .removed:
            HStack(alignment: .top, spacing: 8) {
                lineNoText(row.leftLineNumber)
                lineNoText(nil)
                Text("-")
                    .font(JadeTypography.code.weight(.semibold))
                    .foregroundStyle(JadeMaterial.cinnabarRed.spec.body)
                Text(row.leftText.isEmpty ? " " : row.leftText)
                    .font(JadeTypography.code)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(JadeMaterial.cinnabarRed.spec.body.opacity(0.11), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

        case .modified:
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top, spacing: 8) {
                    lineNoText(row.leftLineNumber)
                    lineNoText(nil)
                    Text("-")
                        .font(JadeTypography.code.weight(.semibold))
                        .foregroundStyle(JadeMaterial.cinnabarRed.spec.body)
                    inlineAttributedText(row.leftSegments, accent: JadeMaterial.cinnabarRed.spec.body)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(JadeMaterial.cinnabarRed.spec.body.opacity(0.09), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                HStack(alignment: .top, spacing: 8) {
                    lineNoText(nil)
                    lineNoText(row.rightLineNumber)
                    Text("+")
                        .font(JadeTypography.code.weight(.semibold))
                        .foregroundStyle(JadeMaterial.imperialEmerald.spec.body)
                    inlineAttributedText(row.rightSegments, accent: JadeMaterial.imperialEmerald.spec.body)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(JadeMaterial.imperialEmerald.spec.body.opacity(0.09), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
    }

    private func lineNoText(_ number: Int?) -> some View {
        Text(number.map(String.init) ?? "")
            .font(JadeTypography.micro.monospacedDigit())
            .foregroundStyle(JadePalette.muted)
            .frame(width: 30, alignment: .trailing)
    }

    private func inlineAttributedText(_ segments: [ToolboxInlineDiffSegment], accent: Color) -> Text {
        var combined = AttributedString()
        for seg in segments {
            var part = AttributedString(seg.text)
            if seg.isEmphasized {
                part.backgroundColor = accent.opacity(0.24)
                part.foregroundColor = JadePalette.ink
                part.inlinePresentationIntent = .stronglyEmphasized
            }
            combined.append(part)
        }
        return Text(combined).font(JadeTypography.code)
    }
}

// MARK: - TBX-P2-02: Timestamp & Cron Workbench

struct ToolboxTimestampCronWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    private var isChineseLocale: Bool {
        localize("toolbox.sidebar.title") == "工具箱"
    }

    private let cronPresets: [(labelKey: String, expr: String)] = [
        ("toolbox.cron.preset.every5m", "*/5 * * * *"),
        ("toolbox.cron.preset.hourly", "0 * * * *"),
        ("toolbox.cron.preset.daily9", "0 9 * * *"),
        ("toolbox.cron.preset.weekdays930", "30 9 * * 1-5"),
        ("toolbox.cron.preset.weeklyMon", "0 8 * * 1"),
        ("toolbox.cron.preset.monthly1", "0 0 1 * *")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                JadeSegmentedControl(
                    titles: [
                        localize("toolbox.time.tab.timestamp"),
                        localize("toolbox.time.tab.cron")
                    ],
                    selection: $store.timestampSelectedTab,
                    style: .gem,
                    height: 36,
                    fontSize: 13.5,
                    maxWidth: 380
                )

                if store.timestampSelectedTab == 0 {
                    timestampSection
                } else {
                    cronSection
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
        .onAppear {
            if store.timestampInput.isEmpty {
                store.setTimestampNow(isChinese: isChineseLocale)
            }
            if store.cronEvaluation == nil && store.cronError == nil {
                store.evaluateCron(isChinese: isChineseLocale)
            }
        }
    }

    private var timestampSection: some View {
        let snap = store.timestampSnapshot
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    JadeTextField(
                        placeholder: localize("toolbox.time.inputPlaceholder"),
                        text: Binding(
                            get: { store.timestampInput },
                            set: { store.applyTimestampInput($0, isChinese: isChineseLocale) }
                        ),
                        icon: .timestampCron,
                        monospaced: true,
                        height: 34
                    )
                    .frame(maxWidth: 380)

                    JadePill(localize("toolbox.time.now"), icon: .refresh, emphasis: .prominent, height: 34, horizontalPadding: 12) {
                        store.setTimestampNow(isChinese: isChineseLocale)
                    }

                    JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 34, horizontalPadding: 11) {
                        if let text = bridge.readClipboardText() {
                            store.applyTimestampInput(text, isChinese: isChineseLocale)
                        }
                    }

                    Spacer(minLength: 0)

                    if store.timestampParseError {
                        StatusBadge(kind: .error, text: localize("toolbox.time.invalidInput"))
                    } else {
                        JadeTagPill(title: snap.detectedUnit, material: .blueWater)
                        JadeTagPill(title: snap.relativeDescription, icon: .clock, material: .imperialEmerald)
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 8) {
                    copyableMetricRow(label: localize("toolbox.time.unixSec"), value: snap.unixSeconds)
                    copyableMetricRow(label: localize("toolbox.time.unixMs"), value: snap.unixMilliseconds)
                    copyableMetricRow(label: localize("toolbox.time.unixUs"), value: snap.unixMicroseconds)
                    copyableMetricRow(label: "ISO 8601 (UTC)", value: snap.iso8601UTC)
                    copyableMetricRow(label: localize("toolbox.time.isoLocal"), value: snap.iso8601Local)
                    copyableMetricRow(label: "RFC 2822", value: snap.rfc2822)
                }
            }
            .padding(16)
            .jadeSurface(.card, radius: 18)

            VStack(alignment: .leading, spacing: 10) {
                JadeSectionHeader(localize("toolbox.time.worldClocks"), showsRule: true)
                ForEach(snap.timezones) { tz in
                    HStack(spacing: 10) {
                        Text(localize(tz.labelKey))
                            .font(JadeTypography.label)
                            .frame(width: 110, alignment: .leading)
                        JadeTagPill(title: tz.offsetLabel, material: .celadonJade)
                        Text(tz.formattedDateTime)
                            .font(JadeTypography.code.monospacedDigit())
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                        JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: .small, standAlone: false) {
                            bridge.copyText(tz.formattedDateTime)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .jadeSurface(.inset, radius: 10)
                }
            }
            .padding(16)
            .jadeSurface(.card, radius: 18)
        }
    }

    private func copyableMetricRow(label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(JadeTypography.captionMedium)
                .foregroundStyle(JadePalette.secondaryInk)
                .frame(width: 108, alignment: .leading)
            Text(value)
                .font(JadeTypography.code.monospacedDigit())
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: .small, standAlone: false) {
                bridge.copyText(value)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .jadeSurface(.inset, radius: 10)
    }

    private var cronSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    JadeTextField(
                        placeholder: "*/5 * * * *",
                        text: $store.cronExpression,
                        icon: .timestampCron,
                        monospaced: true,
                        height: 34
                    )
                    .frame(maxWidth: 280)
                    .onChange(of: store.cronExpression) { _, _ in
                        store.evaluateCron(isChinese: isChineseLocale)
                    }

                    Toggle("UTC", isOn: $store.cronUseUTC)
                        .toggleStyle(.jadeCheckbox)
                        .font(JadeTypography.label)
                        .onChange(of: store.cronUseUTC) { _, _ in
                            store.evaluateCron(isChinese: isChineseLocale)
                        }

                    JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 34, horizontalPadding: 10) {
                        if let text = bridge.readClipboardText() {
                            store.cronExpression = text
                            store.evaluateCron(isChinese: isChineseLocale)
                        }
                    }

                    Spacer(minLength: 0)
                }

                HStack(spacing: 6) {
                    ForEach(cronPresets, id: \.expr) { preset in
                        JadePill(
                            localize(preset.labelKey),
                            selected: store.cronExpression.trimmingCharacters(in: .whitespaces) == preset.expr,
                            height: 28,
                            horizontalPadding: 9
                        ) {
                            store.cronExpression = preset.expr
                            store.evaluateCron(isChinese: isChineseLocale)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(16)
            .jadeSurface(.card, radius: 18)

            if let err = store.cronError {
                JadeActionBanner(tone: .error, message: err)
            }

            if let eval = store.cronEvaluation {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        JadeIcon(name: .timestampCron, size: 18, style: .relief, useSemanticMaterial: true)
                        Text(isChineseLocale ? eval.descriptionZH : eval.descriptionEN)
                            .font(JadeTypography.cardTitle)
                        Spacer(minLength: 0)
                        JadeTagPill(title: eval.normalizedExpression, material: .blueWater)
                    }

                    JadeSectionHeader(localize("toolbox.cron.nextRuns"), showsRule: true)

                    ForEach(eval.nextRuns) { run in
                        HStack(spacing: 10) {
                            JadeTagPill(title: "#\(run.id)", material: .imperialEmerald)
                            Text(run.formatted)
                                .font(JadeTypography.code.monospacedDigit())
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
                            Text(run.relative)
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.muted)
                            JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: .small, standAlone: false) {
                                bridge.copyText(run.formatted)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .jadeSurface(.inset, radius: 10)
                    }
                }
                .padding(16)
                .jadeSurface(.card, radius: 18)
            }
        }
    }
}

// MARK: - TBX-P2-03: Checksum & Secure Random Generator Workbench

struct ToolboxHashRandomWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var selectedTab = 0
    @State private var isDropTargeted = false

    private let tokenByteChoices = [16, 32, 48, 64]
    private let batchCountChoices = [1, 5, 10]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                JadeSegmentedControl(
                    titles: [
                        localize("toolbox.hash.tab.checksum"),
                        localize("toolbox.hash.tab.random")
                    ],
                    selection: $selectedTab,
                    style: .gem,
                    height: 36,
                    fontSize: 13.5,
                    maxWidth: 340
                )

                if selectedTab == 0 {
                    checksumSection
                } else {
                    randomSection
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
        .onAppear {
            if store.randomGeneratedLines.isEmpty {
                store.regenerateRandomSecrets()
            }
        }
    }

    private var checksumSection: some View {
        let matchedAlgo = store.hashDigestSet.flatMap {
            ToolboxHashAndRandomService.match(expected: store.hashExpectedInput, against: $0)
        }
        let hasExpected = !store.hashExpectedInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    JadePill(localize("toolbox.hash.chooseFile"), icon: .folderOpen, emphasis: .soft, height: 33, horizontalPadding: 11) {
                        Task { @MainActor in
                            if let url = await ToolboxFileDialogHelpers.chooseFiles(types: [.item], allowsMultiple: false).first {
                                await store.computeFileHashes(url: url)
                            }
                        }
                    }
                    JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 33, horizontalPadding: 11) {
                        if let text = bridge.readClipboardText() {
                            store.hashInputText = text
                            store.computeTextHashes()
                        }
                    }
                    if store.isComputingHash {
                        JadeSpinner(size: 16)
                    }
                    Spacer(minLength: 0)
                    if let url = store.hashSourceURL {
                        JadeTagPill(title: url.lastPathComponent, icon: JadeIconName.forFileName(url.lastPathComponent))
                    }
                }

                HStack(alignment: .top, spacing: 12) {
                    ToolboxDropWell(
                        title: localize("toolbox.hash.dropFileHint"),
                        icon: .hashChecksum,
                        isTargeted: isDropTargeted,
                        minHeight: 94
                    )
                    .frame(maxWidth: 340)

                    JadeTextArea(text: $store.hashInputText, monospaced: true, minHeight: 94)
                        .onChange(of: store.hashInputText) { _, _ in
                            store.computeTextHashes()
                        }
                }

                HStack(spacing: 8) {
                    Text(localize("toolbox.hash.verifyLabel"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                    JadeTextField(
                        placeholder: localize("toolbox.hash.verifyPlaceholder"),
                        text: $store.hashExpectedInput,
                        icon: .shield,
                        monospaced: true,
                        height: 33
                    )
                    .frame(maxWidth: 440)

                    JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 33, horizontalPadding: 10) {
                        if let pasted = bridge.readClipboardText() {
                            store.hashExpectedInput = pasted
                        }
                    }

                    if hasExpected && store.hashDigestSet != nil {
                        if let algo = matchedAlgo {
                            StatusBadge(kind: .succeeded, text: "\(algo.rawValue) \(localize("toolbox.hash.matched"))")
                        } else {
                            StatusBadge(kind: .error, text: localize("toolbox.hash.mismatched"))
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(16)
            .jadeSurface(.card, radius: 18, selected: isDropTargeted)
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                    if let first = urls.first {
                        Task { await store.computeFileHashes(url: first) }
                    }
                }
            }

            if let digests = store.hashDigestSet {
                let sourceTitle = digests.sourceLabel.hasPrefix("toolbox.")
                    ? localize(digests.sourceLabel)
                    : digests.sourceLabel
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        JadeSectionHeader(sourceTitle, showsRule: false)
                        Spacer()
                        Text(ToolboxByteFormatter.format(digests.byteCount))
                            .font(JadeTypography.micro.monospacedDigit())
                            .foregroundStyle(JadePalette.muted)
                    }

                    ForEach(ToolboxHashAlgorithm.allCases) { algo in
                        let value = digests.value(for: algo)
                        let isMatched = matchedAlgo == algo
                        HStack(spacing: 10) {
                            JadeTagPill(
                                title: algo.rawValue,
                                material: isMatched ? .imperialEmerald : .celadonJade
                            )
                            .frame(width: 82, alignment: .leading)
                            Text(value)
                                .font(JadeTypography.code.monospacedDigit())
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
                            JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: .small, standAlone: false) {
                                bridge.copyText(value)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .jadeSurface(.inset, radius: 10, selected: isMatched)
                    }
                }
                .padding(16)
                .jadeSurface(.card, radius: 18)
            }
        }
    }

    private var randomSection: some View {
        let modeBinding = Binding<Int>(
            get: { ToolboxRandomMode.allCases.firstIndex(of: store.randomMode) ?? 0 },
            set: { idx in
                if ToolboxRandomMode.allCases.indices.contains(idx) {
                    store.randomMode = ToolboxRandomMode.allCases[idx]
                    store.regenerateRandomSecrets()
                }
            }
        )

        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    JadeSegmentedControl(
                        titles: [
                            "UUID v4",
                            "UUID v7",
                            localize("toolbox.random.password"),
                            "Hex",
                            "Base64URL"
                        ],
                        selection: modeBinding,
                        style: .celadon,
                        height: 34,
                        fontSize: 13,
                        maxWidth: 480
                    )
                    Spacer(minLength: 0)
                    JadeTagPill(
                        title: "\(Int(store.randomEntropyBits.rounded())) bit",
                        icon: .shield,
                        material: store.randomEntropyBits >= 96 ? .imperialEmerald : .amberHoney
                    )
                }

                if store.randomMode == .password {
                    HStack(spacing: 12) {
                        Text(localize("toolbox.random.length"))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                        JadeSlider(
                            label: localize("toolbox.random.length"),
                            value: Binding(
                                get: { Double(store.randomPasswordOptions.length) },
                                set: {
                                    store.randomPasswordOptions.length = Int($0.rounded())
                                    store.regenerateRandomSecrets()
                                }
                            ),
                            range: 8...64,
                            step: 1,
                            display: "\(store.randomPasswordOptions.length)",
                            readoutWidth: 38
                        )
                        .frame(maxWidth: 260)

                        Toggle("A-Z", isOn: $store.randomPasswordOptions.includeUppercase)
                            .toggleStyle(.jadeCheckbox)
                            .font(JadeTypography.label)
                            .onChange(of: store.randomPasswordOptions.includeUppercase) { _, _ in store.regenerateRandomSecrets() }
                        Toggle("a-z", isOn: $store.randomPasswordOptions.includeLowercase)
                            .toggleStyle(.jadeCheckbox)
                            .font(JadeTypography.label)
                            .onChange(of: store.randomPasswordOptions.includeLowercase) { _, _ in store.regenerateRandomSecrets() }
                        Toggle("0-9", isOn: $store.randomPasswordOptions.includeDigits)
                            .toggleStyle(.jadeCheckbox)
                            .font(JadeTypography.label)
                            .onChange(of: store.randomPasswordOptions.includeDigits) { _, _ in store.regenerateRandomSecrets() }
                        Toggle("!@#", isOn: $store.randomPasswordOptions.includeSymbols)
                            .toggleStyle(.jadeCheckbox)
                            .font(JadeTypography.label)
                            .onChange(of: store.randomPasswordOptions.includeSymbols) { _, _ in store.regenerateRandomSecrets() }
                        Toggle(localize("toolbox.random.noAmbiguous"), isOn: $store.randomPasswordOptions.excludeAmbiguous)
                            .toggleStyle(.jadeCheckbox)
                            .font(JadeTypography.label)
                            .onChange(of: store.randomPasswordOptions.excludeAmbiguous) { _, _ in store.regenerateRandomSecrets() }
                        Spacer(minLength: 0)
                    }
                } else if store.randomMode == .hexToken || store.randomMode == .base64URLToken {
                    HStack(spacing: 8) {
                        Text(localize("toolbox.random.bytes"))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                        ForEach(tokenByteChoices, id: \.self) { size in
                            JadePill("\(size) B", selected: store.randomTokenBytes == size, height: 28, horizontalPadding: 10) {
                                store.randomTokenBytes = size
                                store.regenerateRandomSecrets()
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }

                HStack(spacing: 8) {
                    Text(localize("toolbox.random.count"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                    ForEach(batchCountChoices, id: \.self) { count in
                        JadePill("×\(count)", selected: store.randomBatchCount == count, height: 28, horizontalPadding: 10) {
                            store.randomBatchCount = count
                            store.regenerateRandomSecrets()
                        }
                    }

                    Spacer(minLength: 0)

                    JadePill(localize("toolbox.random.regenerate"), icon: .refresh, emphasis: .prominent, height: 33, horizontalPadding: 12) {
                        store.regenerateRandomSecrets()
                    }
                    JadePill(localize("toolbox.action.copyAll"), icon: .copy, emphasis: .soft, height: 33, horizontalPadding: 11) {
                        bridge.copyText(store.randomGeneratedLines.joined(separator: "\n"))
                    }
                    .disabled(store.randomGeneratedLines.isEmpty)
                    JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .soft, height: 33, horizontalPadding: 11) {
                        Task {
                            let all = store.randomGeneratedLines.joined(separator: "\n")
                            if await store.publishTextToDesk(all, title: localize("toolbox.tool.hashRandom.title")) != nil {
                                bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                            }
                        }
                    }
                    .disabled(store.randomGeneratedLines.isEmpty)
                }
            }
            .padding(16)
            .jadeSurface(.card, radius: 18)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(store.randomGeneratedLines.enumerated()), id: \.offset) { _, line in
                    HStack(spacing: 10) {
                        Text(line)
                            .font(JadeTypography.code)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                        JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: .small, standAlone: false) {
                            bridge.copyText(line)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .jadeSurface(.inset, radius: 10)
                }
            }
            .padding(16)
            .jadeSurface(.card, radius: 18)
        }
    }
}

// MARK: - TBX-P2-04: Regular Expression Laboratory

struct ToolboxRegexLabWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    private struct EvalInput: Equatable, Sendable {
        let pattern: String
        let text: String
        let replacement: String
        let options: ToolboxRegexOptions
    }

    @State private var evaluationResult = ToolboxRegexResult(
        isValid: true,
        errorMessage: nil,
        totalMatchCount: 0,
        matches: [],
        replacedText: ""
    )
    @State private var hasEvaluatedOnce = false

    private var evalInput: EvalInput {
        EvalInput(
            pattern: store.regexPattern,
            text: store.regexTestText,
            replacement: store.regexReplacement,
            options: store.regexOptions
        )
    }

    var body: some View {
        let res = evaluationResult

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                patternCard(result: res)

                if let err = res.errorMessage {
                    JadeActionBanner(tone: .error, message: err)
                }

                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            JadeSectionHeader(localize("toolbox.regex.sampleInput"), showsRule: false)
                            Spacer()
                            JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 27, horizontalPadding: 9) {
                                if let pasted = bridge.readClipboardText() {
                                    store.regexTestText = pasted
                                }
                            }
                        }
                        JadeTextArea(text: $store.regexTestText, monospaced: true, minHeight: 190)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .jadeSurface(.card, radius: 16)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            JadeSectionHeader(localize("toolbox.regex.replacePreview"), showsRule: false)
                            Spacer()
                            JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 27, horizontalPadding: 9) {
                                bridge.copyText(res.replacedText)
                            }
                            .disabled(res.replacedText.isEmpty)
                        }
                        JadeTextField(
                            placeholder: localize("toolbox.regex.replacePlaceholder"),
                            text: $store.regexReplacement,
                            icon: .textReplace,
                            monospaced: true,
                            height: 31
                        )
                        JadeTextArea(text: .constant(res.replacedText), monospaced: true, minHeight: 151)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .jadeSurface(.card, radius: 16)
                }

                matchesCard(result: res)
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
        .task(id: evalInput) {
            let input = evalInput
            if hasEvaluatedOnce {
                try? await Task.sleep(for: .milliseconds(90))
            }
            guard !Task.isCancelled else { return }
            let computed = await Task.detached(priority: .userInitiated) {
                ToolboxRegexLabService.evaluate(
                    pattern: input.pattern,
                    text: input.text,
                    replacement: input.replacement,
                    options: input.options
                )
            }.value
            guard !Task.isCancelled else { return }
            evaluationResult = computed
            hasEvaluatedOnce = true
        }
    }

    private func patternCard(result: ToolboxRegexResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeTextField(
                    placeholder: localize("toolbox.regex.patternPlaceholder"),
                    text: $store.regexPattern,
                    icon: .regexSparkles,
                    monospaced: true,
                    height: 34
                )

                JadeTagPill(
                    title: "\(result.totalMatchCount) \(localize("toolbox.regex.matchesUnit"))",
                    icon: .checkCircle,
                    material: result.totalMatchCount > 0 ? .imperialEmerald : .celadonJade
                )

                JadePill(localize("toolbox.regex.saveSensitive"), icon: .textRedact, emphasis: .prominent, height: 34, horizontalPadding: 11) {
                    if bridge.appendCustomSensitivePattern(store.regexPattern) {
                        bridge.showToast(localize("toolbox.regex.savedSensitive"), false)
                    } else {
                        bridge.showToast(localize("toolbox.regex.invalidPattern"), true)
                    }
                }
                .disabled(!result.isValid || store.regexPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack(spacing: 12) {
                Toggle(localize("toolbox.regex.flag.i"), isOn: $store.regexOptions.caseInsensitive)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)
                Toggle(localize("toolbox.regex.flag.m"), isOn: $store.regexOptions.anchorsMatchLines)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)
                Toggle(localize("toolbox.regex.flag.s"), isOn: $store.regexOptions.dotMatchesLineSeparators)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)

                Spacer(minLength: 0)

                ForEach(ToolboxRegexLabService.presets) { preset in
                    JadePill(
                        localize(preset.labelKey),
                        selected: store.regexPattern == preset.pattern,
                        height: 27,
                        horizontalPadding: 9
                    ) {
                        store.regexPattern = preset.pattern
                        if store.regexTestText.isEmpty {
                            store.regexTestText = preset.sampleText
                        }
                        store.regexReplacement = preset.replacementTemplate
                    }
                }
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18)
    }

    private func matchesCard(result: ToolboxRegexResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            JadeSectionHeader(localize("toolbox.regex.captureTable"), showsRule: true)
            if result.matches.isEmpty {
                Text(localize("toolbox.regex.noMatches"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .padding(.vertical, 8)
            } else {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(result.matches.prefix(100)) { item in
                        HStack(spacing: 8) {
                            JadeTagPill(title: "#\(item.id)", material: .blueWater)
                            Text("[\(item.location)..<\(item.location + item.length)]")
                                .font(JadeTypography.micro.monospacedDigit())
                                .foregroundStyle(JadePalette.muted)
                            Text(item.fullMatch)
                                .font(JadeTypography.code)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(JadeMaterial.imperialEmerald.spec.body.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .textSelection(.enabled)

                            ForEach(item.groups) { group in
                                if let val = group.value {
                                    JadeTagPill(title: "$\(group.index): \(val)", material: .lavenderViolet)
                                }
                            }
                            Spacer(minLength: 0)
                            JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: .small, standAlone: false) {
                                bridge.copyText(item.fullMatch)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .jadeSurface(.inset, radius: 10)
                    }
                }
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18)
    }
}
