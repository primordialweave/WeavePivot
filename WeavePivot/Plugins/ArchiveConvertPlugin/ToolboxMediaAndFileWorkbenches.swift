import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

// MARK: - TBX-P2-05: Safe Batch File Rename Workbench

struct ToolboxBatchRenameWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    private struct PreviewInput: Equatable, Sendable {
        let urls: [URL]
        let rule: ToolboxBatchRenameRule
    }

    @State private var isDropTargeted = false
    @State private var showingInPlaceConfirm = false
    @State private var renamePreview = ToolboxBatchRenamePreview(
        items: [],
        changedCount: 0,
        conflictCount: 0,
        regexError: nil
    )
    @State private var hasComputedOnce = false

    private var previewInput: PreviewInput {
        PreviewInput(urls: store.renameSourceURLs, rule: store.renameRule)
    }

    var body: some View {
        let currentPreview = renamePreview

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let err = currentPreview.regexError {
                    JadeActionBanner(tone: .error, message: err)
                }

                HStack(alignment: .top, spacing: 14) {
                    rulesColumn
                    previewColumn(preview: currentPreview)
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
        .task(id: previewInput) {
            let input = previewInput
            if hasComputedOnce {
                try? await Task.sleep(for: .milliseconds(90))
            }
            guard !Task.isCancelled else { return }
            let computed = await Task.detached(priority: .userInitiated) {
                ToolboxBatchRenameService.preview(urls: input.urls, rule: input.rule)
            }.value
            guard !Task.isCancelled else { return }
            renamePreview = computed
            hasComputedOnce = true
        }
        .jadeModal(isPresented: $showingInPlaceConfirm) {
            JadeAlertDialog(
                tone: .warning,
                title: localize("toolbox.rename.applyInPlace"),
                message: String(format: localize("toolbox.rename.confirmInPlaceMessage"), currentPreview.changedCount),
                confirmTitle: localize("toolbox.rename.applyInPlace"),
                cancelTitle: localize("component.action.cancel"),
                destructive: true,
                onCancel: {
                    showingInPlaceConfirm = false
                },
                onConfirm: {
                    showingInPlaceConfirm = false
                    Task {
                        if await store.applyInPlaceBatchRename() {
                            bridge.showToast(localize("toolbox.rename.appliedToast"), false)
                        }
                    }
                }
            )
        }
    }

    private var rulesColumn: some View {
        let placementBinding = Binding<String>(
            get: { placementLabel(store.renameRule.sequencePlacement) },
            set: { chosen in
                if let match = ToolboxRenameSequencePlacement.allCases.first(where: { placementLabel($0) == chosen }) {
                    store.renameRule.sequencePlacement = match
                }
            }
        )
        let dateBinding = Binding<String>(
            get: { dateLabel(store.renameRule.dateMode) },
            set: { chosen in
                if let match = ToolboxRenameDateMode.allCases.first(where: { dateLabel($0) == chosen }) {
                    store.renameRule.dateMode = match
                }
            }
        )
        let caseBinding = Binding<String>(
            get: { caseLabel(store.renameRule.caseMode) },
            set: { chosen in
                if let match = ToolboxRenameCaseMode.allCases.first(where: { caseLabel($0) == chosen }) {
                    store.renameRule.caseMode = match
                }
            }
        )

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                JadePill(localize("toolbox.rename.addFiles"), icon: .folderOpen, emphasis: .soft, height: 33, horizontalPadding: 11) {
                    Task { @MainActor in
                        let urls = await ToolboxFileDialogHelpers.chooseFiles(types: [.item], allowsMultiple: true)
                        store.appendRenameFiles(urls)
                    }
                }
                if !store.renameSourceURLs.isEmpty {
                    JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 33, horizontalPadding: 10) {
                        store.renameSourceURLs.removeAll()
                    }
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 8) {
                JadeSectionHeader(localize("toolbox.rename.findReplace"), showsRule: false)
                JadeTextField(
                    placeholder: localize("toolbox.rename.findPlaceholder"),
                    text: $store.renameRule.findText,
                    icon: .search,
                    monospaced: true,
                    height: 32
                )
                JadeTextField(
                    placeholder: localize("toolbox.rename.replacePlaceholder"),
                    text: $store.renameRule.replaceText,
                    icon: .textReplace,
                    monospaced: true,
                    height: 32
                )
                HStack(spacing: 12) {
                    Toggle(localize("toolbox.rename.useRegex"), isOn: $store.renameRule.useRegex)
                        .toggleStyle(.jadeCheckbox)
                        .font(JadeTypography.label)
                    Toggle(localize("toolbox.rename.caseSensitive"), isOn: $store.renameRule.caseSensitive)
                        .toggleStyle(.jadeCheckbox)
                        .font(JadeTypography.label)
                    Spacer(minLength: 0)
                }
            }

            JadeDivider(opacity: 0.2)

            VStack(alignment: .leading, spacing: 8) {
                JadeSectionHeader(localize("toolbox.rename.affixes"), showsRule: false)
                HStack(spacing: 8) {
                    JadeTextField(
                        placeholder: localize("toolbox.rename.prefixPlaceholder"),
                        text: $store.renameRule.prefix,
                        height: 32
                    )
                    JadeTextField(
                        placeholder: localize("toolbox.rename.suffixPlaceholder"),
                        text: $store.renameRule.suffix,
                        height: 32
                    )
                }
            }

            JadeDivider(opacity: 0.2)

            VStack(alignment: .leading, spacing: 8) {
                Toggle(localize("toolbox.rename.sequenceEnable"), isOn: $store.renameRule.sequenceEnabled)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)

                if store.renameRule.sequenceEnabled {
                    HStack(spacing: 8) {
                        JadeDropdown(
                            label: localize("toolbox.rename.sequenceEnable"),
                            value: placementBinding,
                            options: ToolboxRenameSequencePlacement.allCases.map(placementLabel),
                            height: 31,
                            radius: 15.5,
                            fontSize: 13,
                            maxWidth: 132
                        )
                        ForEach([2, 3, 4], id: \.self) { digits in
                            JadePill("\(digits)d", selected: store.renameRule.sequencePadding == digits, height: 28, horizontalPadding: 8) {
                                store.renameRule.sequencePadding = digits
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 8) {
                        Text(localize("toolbox.rename.startAt"))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                        JadeIconButton(icon: .minus, title: "-", size: .small, standAlone: false) {
                            store.renameRule.sequenceStart = max(0, store.renameRule.sequenceStart - 1)
                        }
                        Text("\(store.renameRule.sequenceStart)")
                            .font(JadeTypography.code.monospacedDigit())
                            .frame(minWidth: 28)
                        JadeIconButton(icon: .plus, title: "+", size: .small, standAlone: false) {
                            store.renameRule.sequenceStart += 1
                        }
                        Spacer(minLength: 0)
                    }
                }
            }

            JadeDivider(opacity: 0.2)

            HStack(spacing: 8) {
                JadeDropdown(
                    label: localize("toolbox.rename.date.none"),
                    value: dateBinding,
                    options: ToolboxRenameDateMode.allCases.map(dateLabel),
                    height: 31,
                    radius: 15.5,
                    fontSize: 13,
                    maxWidth: 146
                )
                JadeDropdown(
                    label: localize("toolbox.rename.case.keep"),
                    value: caseBinding,
                    options: ToolboxRenameCaseMode.allCases.map(caseLabel),
                    height: 31,
                    radius: 15.5,
                    fontSize: 13,
                    maxWidth: 146
                )
                Spacer(minLength: 0)
            }

            Toggle(localize("toolbox.rename.preserveExt"), isOn: $store.renameRule.preserveExtension)
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)
        }
        .padding(16)
        .frame(maxWidth: 400, alignment: .topLeading)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                store.appendRenameFiles(urls)
            }
        }
    }

    private func previewColumn(preview: ToolboxBatchRenamePreview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                JadeSectionHeader(localize("toolbox.rename.preview"), showsRule: false)
                JadeTagPill(title: "\(preview.changedCount) / \(preview.items.count)", material: .blueWater)
                if preview.conflictCount > 0 {
                    StatusBadge(kind: .error, text: "\(preview.conflictCount) \(localize("toolbox.rename.conflicts"))")
                }
                Spacer(minLength: 0)
                if store.lastRenameUndoBatch != nil {
                    JadePill(localize("toolbox.rename.undoLast"), icon: .undo, emphasis: .soft, height: 30, horizontalPadding: 10) {
                        Task {
                            let restored = await store.undoLastInPlaceRename()
                            if restored > 0 {
                                bridge.showToast(localize("toolbox.rename.undoneToast"), false)
                            }
                        }
                    }
                }
            }

            if preview.items.isEmpty {
                ToolboxDropWell(
                    title: localize("toolbox.rename.dropHint"),
                    icon: .batchRename,
                    isTargeted: isDropTargeted,
                    minHeight: 240
                )
            } else {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(preview.items) { item in
                        renamePreviewRow(item: item)
                    }
                }
            }

            HStack(spacing: 10) {
                Spacer()
                JadePill(localize("toolbox.rename.applyInPlace"), icon: .checkCircle, emphasis: .soft, height: 35, horizontalPadding: 12) {
                    showingInPlaceConfirm = true
                }
                .disabled(!preview.canApply)

                JadePill(localize("toolbox.rename.exportCopies"), icon: .export, emphasis: .prominent, height: 35, horizontalPadding: 14) {
                    Task { @MainActor in
                        guard let folder = await ToolboxFileDialogHelpers.chooseFolder() else { return }
                        let exported = await store.exportRenamedCopies(to: folder)
                        if !exported.isEmpty {
                            bridge.showToast(localize("toolbox.toast.exported"), false)
                        }
                    }
                }
                .disabled(!preview.canApply)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .jadeSurface(.card, radius: 18)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                store.appendRenameFiles(urls)
            }
        }
    }

    private func renamePreviewRow(item: ToolboxBatchRenameItem) -> some View {
        let liveIndex = store.renameSourceURLs.firstIndex(of: item.sourceURL)
        let liveCount = store.renameSourceURLs.count
        return HStack(spacing: 8) {
            Text(item.originalName)
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            JadeIcon(name: .arrowRight, size: 12, style: .duoJade)
                .foregroundStyle(JadePalette.muted)

            Text(item.proposedName)
                .font(JadeTypography.code)
                .foregroundStyle(item.conflictReason != nil ? JadeMaterial.cinnabarRed.spec.body : (item.changed ? JadePalette.ink : JadePalette.muted))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let conflict = item.conflictReason {
                StatusBadge(kind: .error, text: conflictLabel(conflict))
            }

            JadeIconButton(icon: .arrowUp, title: localize("toolbox.action.moveEarlier"), size: .small, standAlone: false) {
                store.moveRenameFile(url: item.sourceURL, offset: -1)
            }
            .disabled(liveIndex == nil || liveIndex == 0)

            JadeIconButton(icon: .arrowDown, title: localize("toolbox.action.moveLater"), size: .small, standAlone: false) {
                store.moveRenameFile(url: item.sourceURL, offset: 1)
            }
            .disabled(liveIndex == nil || liveIndex == liveCount - 1)

            JadeIconButton(icon: .xmark, title: localize("toolbox.action.remove"), size: .small, standAlone: false) {
                store.removeRenameFile(url: item.sourceURL)
            }
            .disabled(liveIndex == nil)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .jadeSurface(.inset, radius: 9, selected: item.conflictReason != nil)
    }

    private func conflictLabel(_ reason: String) -> String {
        switch reason {
        case "empty": localize("toolbox.rename.conflict.empty")
        case "illegal": localize("toolbox.rename.conflict.illegal")
        default: localize("toolbox.rename.conflict.duplicate")
        }
    }

    private func placementLabel(_ p: ToolboxRenameSequencePlacement) -> String {
        switch p {
        case .suffix: localize("toolbox.rename.seq.suffix")
        case .prefix: localize("toolbox.rename.seq.prefix")
        case .replaceName: localize("toolbox.rename.seq.replace")
        }
    }

    private func dateLabel(_ d: ToolboxRenameDateMode) -> String {
        switch d {
        case .none: localize("toolbox.rename.date.none")
        case .fileModifiedYMD: localize("toolbox.rename.date.modified")
        case .todayYMD: localize("toolbox.rename.date.today")
        }
    }

    private func caseLabel(_ c: ToolboxRenameCaseMode) -> String {
        switch c {
        case .keep: localize("toolbox.rename.case.keep")
        case .lowercase: "lowercase"
        case .uppercase: "UPPERCASE"
        case .titleCase: "Title Case"
        case .snakeCase: "snake_case"
        case .kebabCase: "kebab-case"
        }
    }
}

// MARK: - TBX-P2-06: Image EXIF / GPS Inspector & Privacy Scrubber

struct ToolboxEXIFScrubberWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var isDropTargeted = false

    private var selectedInspection: ToolboxEXIFInspection? {
        if let id = store.exifSelectedID, let found = store.exifInspections.first(where: { $0.id == id }) {
            return found
        }
        return store.exifInspections.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                intakeCard

                if let active = selectedInspection {
                    inspectionDetailCard(active)
                }

                if !store.exifScrubResults.isEmpty {
                    scrubResultsCard
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }

    private var intakeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                JadePill(localize("toolbox.image.choose"), icon: .image, emphasis: .soft, height: 34, horizontalPadding: 11) {
                    Task { @MainActor in
                        let urls = await ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: true)
                        store.appendEXIFImages(urls: urls)
                    }
                }
                ToolboxDeskImagePickerButton(
                    title: localize("toolbox.action.pickFromDesk"),
                    emptyTitle: localize("toolbox.desk.emptyImages"),
                    assets: bridge.deskImageAssets()
                ) { asset in
                    Task {
                        if let entry = await store.loadImageEntry(from: asset) {
                            store.appendEXIFImageEntry(entry)
                        }
                    }
                }
                if !store.exifInspections.isEmpty {
                    JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 34, horizontalPadding: 10) {
                        store.exifInspections.removeAll()
                        store.exifSelectedID = nil
                    }
                }
                Spacer(minLength: 0)
                if store.isScrubbingEXIF {
                    JadeSpinner(size: 16)
                }
            }

            if store.exifInspections.isEmpty {
                ToolboxDropWell(
                    title: localize("toolbox.exif.dropHint"),
                    icon: .exifScrub,
                    isTargeted: isDropTargeted,
                    minHeight: 120
                )
            } else {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(store.exifInspections) { item in
                        let isSelected = selectedInspection?.id == item.id
                        HStack(spacing: 6) {
                            JadeSelectableRow(
                                item.filename,
                                selected: isSelected,
                                height: 34,
                                radius: 10,
                                fontSize: 13,
                                horizontalPadding: 8,
                                spacing: 8,
                                action: { store.exifSelectedID = item.id },
                                leading: {
                                    JadeIcon(name: .image, size: 15, style: .relief, useSemanticMaterial: true)
                                },
                                trailing: {
                                    HStack(spacing: 6) {
                                        Text("\(item.pixelWidth)×\(item.pixelHeight)")
                                            .font(JadeTypography.micro.monospacedDigit())
                                            .foregroundStyle(JadePalette.muted)
                                        if item.hasGPS {
                                            JadeTagPill(title: localize("toolbox.exif.hasGPS"), icon: .locationPin, material: .cinnabarRed, emphasis: .soft)
                                        } else {
                                            StatusBadge(kind: .succeeded, text: localize("toolbox.exif.noGPS"))
                                        }
                                        JadeTagPill(title: "\(item.sensitiveEntryCount) \(localize("toolbox.exif.tagsUnit"))", material: item.sensitiveEntryCount > 0 ? .amberHoney : .celadonJade)
                                    }
                                }
                            )
                            JadeIconButton(icon: .xmark, title: localize("toolbox.action.remove"), size: .small, standAlone: false) {
                                store.removeEXIFInspection(id: item.id)
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .jadeSurface(.inset, radius: 10, selected: isSelected)
                    }
                }
            }

            HStack(spacing: 10) {
                Spacer()
                JadePill(localize("toolbox.exif.scrubToDesk"), icon: .saveToDesk, emphasis: .soft, height: 35, horizontalPadding: 13) {
                    Task {
                        let res = await store.scrubAllEXIFImages(exportToFolder: nil, saveToDesk: true)
                        if !res.isEmpty {
                            bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                        }
                    }
                }
                .disabled(store.exifInspections.isEmpty || store.isScrubbingEXIF)

                JadePill(localize("toolbox.exif.scrubToFolder"), icon: .export, emphasis: .prominent, height: 35, horizontalPadding: 14) {
                    Task { @MainActor in
                        guard let folder = await ToolboxFileDialogHelpers.chooseFolder() else { return }
                        let res = await store.scrubAllEXIFImages(exportToFolder: folder, saveToDesk: false)
                        if !res.isEmpty {
                            bridge.showToast(localize("toolbox.toast.exported"), false)
                        }
                    }
                }
                .disabled(store.exifInspections.isEmpty || store.isScrubbingEXIF)
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                store.appendEXIFImages(urls: urls)
            }
        }
    }

    private func inspectionDetailCard(_ item: ToolboxEXIFInspection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeSectionHeader(item.filename, showsRule: false)
                if let gps = item.gpsCoordinateText {
                    JadeTagPill(title: "GPS: \(gps)", icon: .locationPin, material: .cinnabarRed)
                }
                if let camera = item.cameraSummary {
                    JadeTagPill(title: camera, icon: .cameraLens, material: .blueWater)
                }
                if let date = item.capturedAt {
                    JadeTagPill(title: date, icon: .clock, material: .celadonJade)
                }
                Spacer(minLength: 0)
            }

            if item.entries.isEmpty {
                Text(localize("toolbox.exif.cleanAlready"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .padding(.vertical, 8)
            } else {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(item.entries.prefix(120)) { entry in
                        HStack(spacing: 8) {
                            JadeTagPill(
                                title: entry.group,
                                material: entry.group == "GPS" ? .cinnabarRed : (entry.isPrivacySensitive ? .amberHoney : .celadonJade)
                            )
                            .frame(width: 64, alignment: .leading)
                            Text(entry.key)
                                .font(JadeTypography.code)
                                .foregroundStyle(JadePalette.secondaryInk)
                                .frame(width: 190, alignment: .leading)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Text(entry.value)
                                .font(JadeTypography.code)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .jadeSurface(.inset, radius: 9)
                    }
                }
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18)
    }

    private var scrubResultsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            JadeSectionHeader(localize("toolbox.exif.resultsTitle"), showsRule: true)
            ForEach(store.exifScrubResults) { item in
                HStack(spacing: 10) {
                    StatusBadge(kind: .succeeded, text: localize("toolbox.exif.cleaned"))
                    Text(item.outputFilename)
                        .font(JadeTypography.label)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if item.gpsRemoved {
                        JadeTagPill(title: localize("toolbox.exif.gpsRemoved"), icon: .shield, material: .imperialEmerald)
                    }
                    JadeTagPill(title: "-\(item.removedEntryCount) \(localize("toolbox.exif.tagsUnit"))", material: .celadonJade)
                    Spacer(minLength: 0)
                    Text("\(ToolboxByteFormatter.format(Int64(item.originalByteCount))) → \(ToolboxByteFormatter.format(Int64(item.outputByteCount)))")
                        .font(JadeTypography.micro.monospacedDigit())
                        .foregroundStyle(JadePalette.muted)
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

// MARK: - TBX-P3-01: Lightweight AV Transcode, Audio Extract & Video-to-GIF

struct ToolboxMediaTranscodeWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var isDropTargeted = false

    private let gifWidthChoices = [320, 480, 640, 800]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                sourceCard

                if let info = store.mediaInfo {
                    controlsCard(info: info)
                }

                resultBanner
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                JadePill(localize("toolbox.media.chooseFile"), icon: .folderOpen, emphasis: .soft, height: 34, horizontalPadding: 11) {
                    Task { @MainActor in
                        let urls = await ToolboxFileDialogHelpers.chooseFiles(types: [.movie, .audio], allowsMultiple: false)
                        if let first = urls.first {
                            await store.loadMediaFile(first)
                        }
                    }
                }
                if store.mediaInfo != nil {
                    JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 34, horizontalPadding: 10) {
                        store.clearMediaFile()
                    }
                }
                Spacer(minLength: 0)
                if store.isProcessingMedia {
                    JadeSpinner(size: 16)
                }
            }

            if let info = store.mediaInfo {
                HStack(spacing: 8) {
                    JadeIcon(name: info.hasVideo ? .fileVideo : .fileAudio, size: 22, style: .relief, useSemanticMaterial: true)
                    Text(info.filename)
                        .font(JadeTypography.cardTitle)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if info.hasVideo {
                        JadeTagPill(title: "\(info.pixelWidth)×\(info.pixelHeight)", material: .blueWater)
                    }
                    JadeTagPill(title: formatSeconds(info.durationSeconds), icon: .clock, material: .imperialEmerald)
                    if info.nominalFPS > 0 {
                        JadeTagPill(title: String(format: "%.0f fps", info.nominalFPS), material: .celadonJade)
                    }
                    Text(ToolboxByteFormatter.format(info.byteCount))
                        .font(JadeTypography.micro.monospacedDigit())
                        .foregroundStyle(JadePalette.muted)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .jadeSurface(.inset, radius: 11)
            } else {
                ToolboxDropWell(
                    title: localize("toolbox.media.dropHint"),
                    icon: .mediaTranscode,
                    isTargeted: isDropTargeted,
                    minHeight: 130
                )
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                if let first = urls.first {
                    Task { await store.loadMediaFile(first) }
                }
            }
        }
    }

    private func controlsCard(info: ToolboxMediaInfo) -> some View {
        let modeBinding = Binding<Int>(
            get: { ToolboxMediaOutputMode.allCases.firstIndex(of: store.mediaMode) ?? 0 },
            set: { idx in
                if ToolboxMediaOutputMode.allCases.indices.contains(idx) {
                    store.mediaMode = ToolboxMediaOutputMode.allCases[idx]
                }
            }
        )
        let presetBinding = Binding<String>(
            get: { store.mediaMP4Preset.displayLabel },
            set: { chosen in
                if let match = ToolboxMP4Preset.allCases.first(where: { $0.displayLabel == chosen }) {
                    store.mediaMP4Preset = match
                }
            }
        )
        let maxDur = max(0.2, info.durationSeconds)

        return VStack(alignment: .leading, spacing: 14) {
            JadeSegmentedControl(
                titles: [
                    localize("toolbox.media.mode.mp4"),
                    localize("toolbox.media.mode.gif"),
                    localize("toolbox.media.mode.m4a")
                ],
                selection: modeBinding,
                style: .gem,
                height: 36,
                fontSize: 13.5,
                maxWidth: 420
            )

            // Trim Sliders
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text(localize("toolbox.media.trimStart"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(width: 48, alignment: .leading)
                    JadeSlider(
                        label: localize("toolbox.media.trimStart"),
                        value: Binding(
                            get: { min(store.mediaTrimStart, max(0, store.mediaTrimEnd - 0.1)) },
                            set: { store.mediaTrimStart = min($0, max(0, store.mediaTrimEnd - 0.1)) }
                        ),
                        range: 0...maxDur,
                        step: 0.1,
                        display: formatSeconds(store.mediaTrimStart),
                        readoutWidth: 56
                    )
                }

                HStack(spacing: 10) {
                    Text(localize("toolbox.media.trimEnd"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(width: 48, alignment: .leading)
                    JadeSlider(
                        label: localize("toolbox.media.trimEnd"),
                        value: Binding(
                            get: { max(store.mediaTrimEnd, min(maxDur, store.mediaTrimStart + 0.1)) },
                            set: { store.mediaTrimEnd = max($0, min(maxDur, store.mediaTrimStart + 0.1)) }
                        ),
                        range: 0...maxDur,
                        step: 0.1,
                        display: formatSeconds(store.mediaTrimEnd),
                        readoutWidth: 56
                    )
                }
            }

            JadeDivider(opacity: 0.2)

            switch store.mediaMode {
            case .mp4:
                HStack(spacing: 12) {
                    JadeDropdown(
                        label: localize("toolbox.media.mode.mp4"),
                        value: presetBinding,
                        options: ToolboxMP4Preset.allCases.map(\.displayLabel),
                        height: 33,
                        radius: 16.5,
                        fontSize: 13,
                        maxWidth: 210
                    )
                    Toggle(localize("toolbox.media.muteAudio"), isOn: $store.mediaMuteAudio)
                        .toggleStyle(.jadeCheckbox)
                        .font(JadeTypography.label)
                    Spacer(minLength: 0)
                    JadePill(localize("toolbox.media.exportMP4"), icon: .export, emphasis: .prominent, height: 36, horizontalPadding: 14) {
                        let base = info.sourceURL.deletingPathExtension().lastPathComponent
                        Task { @MainActor in
                            guard let dst = await ToolboxFileDialogHelpers.chooseSaveFile(defaultName: "\(base)-compressed.mp4", types: [.mpeg4Movie]) else { return }
                            if await store.runMediaMP4Export(to: dst) != nil {
                                bridge.showToast(localize("toolbox.toast.exported"), false)
                            }
                        }
                    }
                    .disabled(!info.hasVideo || store.isProcessingMedia)
                }

            case .gif:
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Text("FPS")
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .frame(width: 48, alignment: .leading)
                        JadeSlider(
                            label: "FPS",
                            value: $store.mediaGIFFPS,
                            range: 4...16,
                            step: 1,
                            display: "\(Int(store.mediaGIFFPS)) fps",
                            readoutWidth: 54
                        )
                        .frame(maxWidth: 280)

                        Text(localize("toolbox.media.gifWidth"))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                        ForEach(gifWidthChoices, id: \.self) { w in
                            JadePill("\(w)px", selected: store.mediaGIFMaxWidth == w, height: 28, horizontalPadding: 9) {
                                store.mediaGIFMaxWidth = w
                            }
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 10) {
                        Spacer()
                        JadePill(localize("toolbox.media.gifToDesk"), icon: .saveToDesk, emphasis: .soft, height: 35, horizontalPadding: 13) {
                            Task {
                                if await store.runMediaGIFExport(saveToURL: nil, saveToDesk: true) != nil {
                                    bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                                }
                            }
                        }
                        .disabled(!info.hasVideo || store.isProcessingMedia)

                        JadePill(localize("toolbox.media.exportGIF"), icon: .export, emphasis: .prominent, height: 35, horizontalPadding: 14) {
                            let base = info.sourceURL.deletingPathExtension().lastPathComponent
                            Task { @MainActor in
                                guard let dst = await ToolboxFileDialogHelpers.chooseSaveFile(defaultName: "\(base).gif", types: [.gif]) else { return }
                                if await store.runMediaGIFExport(saveToURL: dst, saveToDesk: false) != nil {
                                    bridge.showToast(localize("toolbox.toast.exported"), false)
                                }
                            }
                        }
                        .disabled(!info.hasVideo || store.isProcessingMedia)
                    }
                }

            case .m4aAudio:
                HStack(spacing: 10) {
                    if !info.hasAudio {
                        StatusBadge(kind: .error, text: localize("toolbox.media.noAudio"))
                    }
                    Spacer()
                    JadePill(localize("toolbox.media.exportM4A"), icon: .export, emphasis: .prominent, height: 36, horizontalPadding: 14) {
                        let base = info.sourceURL.deletingPathExtension().lastPathComponent
                        Task { @MainActor in
                            guard let dst = await ToolboxFileDialogHelpers.chooseSaveFile(defaultName: "\(base).m4a", types: [.mpeg4Audio]) else { return }
                            if await store.runMediaM4AExport(to: dst) != nil {
                                bridge.showToast(localize("toolbox.toast.exported"), false)
                            }
                        }
                    }
                    .disabled(!info.hasAudio || store.isProcessingMedia)
                }
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18)
    }

    @ViewBuilder
    private var resultBanner: some View {
        if let mediaRes = store.lastMediaExport {
            HStack(spacing: 10) {
                StatusBadge(kind: .succeeded, text: localize("toolbox.toast.exported"))
                Text(mediaRes.outputURL.lastPathComponent)
                    .font(JadeTypography.label)
                Spacer()
                Text("\(ToolboxByteFormatter.format(mediaRes.originalByteCount)) → \(ToolboxByteFormatter.format(mediaRes.outputByteCount))")
                    .font(JadeTypography.micro.monospacedDigit())
                    .foregroundStyle(JadePalette.muted)
            }
            .padding(14)
            .jadeSurface(.card, radius: 15)
        } else if let gifRes = store.lastGIFExport {
            HStack(spacing: 10) {
                StatusBadge(kind: .succeeded, text: "GIF")
                Text(gifRes.suggestedFilename)
                    .font(JadeTypography.label)
                JadeTagPill(title: "\(gifRes.pixelWidth)×\(gifRes.pixelHeight) · \(gifRes.frameCount)f", material: .blueWater)
                Spacer()
                Text(ToolboxByteFormatter.format(Int64(gifRes.data.count)))
                    .font(JadeTypography.micro.monospacedDigit())
                    .foregroundStyle(JadePalette.muted)
            }
            .padding(14)
            .jadeSurface(.card, radius: 15)
        }
    }

    private func formatSeconds(_ sec: Double) -> String {
        let clamped = max(0, sec)
        let mins = Int(clamped) / 60
        let rem = clamped - Double(mins * 60)
        return String(format: "%d:%04.1f", mins, rem)
    }
}

// MARK: - TBX-P3-02: App Icon & Multi-Scale Asset Slicer Workbench

struct ToolboxIconSlicerWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var isDropTargeted = false

    private let basePointChoices = [24, 32, 48, 64, 128]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    configColumn
                    previewAndExportColumn
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }

    private var configColumn: some View {
        let packBinding = Binding<Int>(
            get: { ToolboxIconPackKind.allCases.firstIndex(of: store.iconOptions.packKind) ?? 0 },
            set: { idx in
                if ToolboxIconPackKind.allCases.indices.contains(idx) {
                    store.iconOptions.packKind = ToolboxIconPackKind.allCases[idx]
                    Task { await store.regenerateIconPack() }
                }
            }
        )

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                JadePill(localize("toolbox.image.choose"), icon: .image, emphasis: .soft, height: 33, horizontalPadding: 11) {
                    Task { @MainActor in
                        if let url = await ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: false).first,
                           let entry = await store.loadImageEntriesAsync(from: [url]).first {
                            store.iconSourceEntry = entry
                            store.iconOptions.baseName = url.deletingPathExtension().lastPathComponent
                            await store.regenerateIconPack()
                        }
                    }
                }
                ToolboxDeskImagePickerButton(
                    title: localize("toolbox.action.pickFromDesk"),
                    emptyTitle: localize("toolbox.desk.emptyImages"),
                    assets: bridge.deskImageAssets()
                ) { asset in
                    Task {
                        if let entry = await store.loadImageEntry(from: asset) {
                            store.iconSourceEntry = entry
                            await store.regenerateIconPack()
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            if let src = store.iconSourceEntry {
                HStack(spacing: 8) {
                    JadeIcon(name: .image, size: 18, style: .relief, useSemanticMaterial: true)
                    Text(src.name)
                        .font(JadeTypography.label)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    JadeTagPill(
                        title: "\(src.pixelWidth)×\(src.pixelHeight)",
                        material: min(src.pixelWidth, src.pixelHeight) >= 512 ? .imperialEmerald : .amberHoney
                    )
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .jadeSurface(.inset, radius: 10)
            } else {
                ToolboxDropWell(
                    title: localize("toolbox.icon.dropHint"),
                    icon: .iconSlicer,
                    isTargeted: isDropTargeted,
                    minHeight: 116
                )
            }

            JadeSegmentedControl(
                titles: [
                    "macOS .icns",
                    "@1x/@2x/@3x",
                    "Web Favicon"
                ],
                selection: packBinding,
                style: .gem,
                height: 34,
                fontSize: 13,
                maxWidth: 368
            )

            HStack(spacing: 8) {
                Text(localize("toolbox.icon.assetName"))
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(JadePalette.secondaryInk)
                JadeTextField(
                    placeholder: "AppIcon",
                    text: $store.iconOptions.baseName,
                    monospaced: true,
                    height: 32
                )
                .onSubmit {
                    Task { await store.regenerateIconPack() }
                }
            }

            if store.iconOptions.packKind == .multiScale {
                HStack(spacing: 6) {
                    Text("@1x")
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                    ForEach(basePointChoices, id: \.self) { pt in
                        JadePill("\(pt)pt", selected: store.iconOptions.base1xPointSize == pt, height: 28, horizontalPadding: 9) {
                            store.iconOptions.base1xPointSize = pt
                            Task { await store.regenerateIconPack() }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }

            Toggle(localize("toolbox.icon.cropSquare"), isOn: $store.iconOptions.cropToSquare)
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)
                .onChange(of: store.iconOptions.cropToSquare) { _, _ in
                    Task { await store.regenerateIconPack() }
                }

            Toggle(localize("toolbox.icon.macSquircle"), isOn: $store.iconOptions.applyMacOSSquircle)
                .toggleStyle(.jadeCheckbox)
                .font(JadeTypography.label)
                .onChange(of: store.iconOptions.applyMacOSSquircle) { _, _ in
                    Task { await store.regenerateIconPack() }
                }

            HStack {
                Spacer()
                if store.isGeneratingIcons {
                    JadeSpinner(size: 16)
                }
                JadePill(localize("toolbox.icon.generate"), icon: .refresh, emphasis: .prominent, height: 34, horizontalPadding: 13) {
                    Task { await store.regenerateIconPack() }
                }
                .disabled(store.iconSourceEntry == nil || store.isGeneratingIcons)
            }
        }
        .padding(16)
        .frame(maxWidth: 400, alignment: .topLeading)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                if let url = urls.first {
                    Task {
                        if let entry = await store.loadImageEntriesAsync(from: [url]).first {
                            store.iconSourceEntry = entry
                            store.iconOptions.baseName = url.deletingPathExtension().lastPathComponent
                            await store.regenerateIconPack()
                        }
                    }
                }
            }
        }
    }

    private var previewAndExportColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                JadeSectionHeader(localize("toolbox.icon.outputPack"), showsRule: false)
                Spacer()
                if let pack = store.iconPackResult {
                    JadeTagPill(
                        title: "\(pack.files.count) · \(ToolboxByteFormatter.format(Int64(pack.totalBytes)))",
                        material: .imperialEmerald
                    )
                }
            }

            ZStack {
                ToolboxCheckerboardBackground()
                ToolboxDecodedDataImage(
                    data: store.iconPackResult?.previewPNG,
                    cacheKey: store.iconPackResult?.previewPNG
                ) { nsImage in
                    Image(nsImage: nsImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 148, height: 148)
                } placeholder: {
                    JadeIcon(name: .iconSlicer, size: 32, style: .relief, useSemanticMaterial: true)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 184)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(JadePalette.divider.opacity(0.45), lineWidth: 0.75)
            )

            if let pack = store.iconPackResult {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(pack.files) { file in
                        HStack(spacing: 8) {
                            Text(file.relativePath)
                                .font(JadeTypography.code)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 0)
                            if file.pixelWidth > 0 {
                                Text("\(file.pixelWidth)×\(file.pixelHeight)")
                                    .font(JadeTypography.micro.monospacedDigit())
                                    .foregroundStyle(JadePalette.muted)
                            }
                            Text(ToolboxByteFormatter.format(Int64(file.data.count)))
                                .font(JadeTypography.micro.monospacedDigit())
                                .foregroundStyle(JadePalette.muted)
                                .frame(width: 64, alignment: .trailing)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .jadeSurface(.inset, radius: 9)
                    }
                }

                if let snippet = pack.htmlSnippet {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            JadeSectionHeader("HTML <link>", showsRule: false)
                            Spacer()
                            JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 27, horizontalPadding: 9) {
                                bridge.copyText(snippet)
                            }
                        }
                        JadeTextArea(text: .constant(snippet), monospaced: true, minHeight: 90)
                    }
                }
            }

            HStack(spacing: 8) {
                Spacer()
                JadePill(localize("toolbox.icon.zipToDesk"), icon: .saveToDesk, emphasis: .soft, height: 35, horizontalPadding: 11) {
                    Task {
                        if await store.exportIconPackAsZip(to: nil, saveToDesk: true) {
                            bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                        }
                    }
                }
                .disabled(store.iconSourceEntry == nil || store.isGeneratingIcons)

                JadePill(localize("toolbox.icon.exportZip"), icon: .archive, emphasis: .soft, height: 35, horizontalPadding: 11) {
                    Task { @MainActor in
                        guard let zipURL = await ToolboxFileDialogHelpers.chooseSaveFile(
                            defaultName: "\(store.iconOptions.baseName)-icons.zip",
                            types: [.zip]
                        ) else { return }
                        if await store.exportIconPackAsZip(to: zipURL, saveToDesk: false) {
                            bridge.showToast(localize("toolbox.toast.exported"), false)
                        }
                    }
                }
                .disabled(store.iconSourceEntry == nil || store.isGeneratingIcons)

                JadePill(localize("toolbox.action.exportFolder"), icon: .export, emphasis: .prominent, height: 35, horizontalPadding: 13) {
                    Task { @MainActor in
                        guard let folder = await ToolboxFileDialogHelpers.chooseFolder() else { return }
                        let count = await store.exportIconPack(toFolder: folder)
                        if count > 0 {
                            bridge.showToast(localize("toolbox.toast.exported"), false)
                        }
                    }
                }
                .disabled(store.iconSourceEntry == nil || store.isGeneratingIcons)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .jadeSurface(.card, radius: 18)
    }
}
