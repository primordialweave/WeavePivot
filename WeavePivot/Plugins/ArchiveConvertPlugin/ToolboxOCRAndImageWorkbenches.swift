import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

// MARK: - 3. Batch Offline OCR & Table Extractor (`TBX-P1-03`)

struct ToolboxOCRWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var outputTab = 0
    @State private var isDropTargeted = false
    @State private var showAllInputs = false
    @State private var showingTranslationSheet = false

    private var activeOutputText: String {
        guard let res = store.ocrResult else { return "" }
        switch outputTab {
        case 1: return res.tableMarkdown ?? res.cleanedText
        case 2: return res.tableTSV ?? res.cleanedText
        default: return store.ocrCleanLineWraps ? res.cleanedText : res.rawText
        }
    }

    var body: some View {
        let langBinding = Binding<String>(
            get: { localize(store.ocrLanguagePreset.localizationKey) },
            set: { val in
                if let match = ToolboxOCRLanguagePreset.allCases.first(where: { localize($0.localizationKey) == val }) {
                    store.ocrLanguagePreset = match
                }
            }
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        JadePill(localize("toolbox.ocr.addFiles"), icon: .folderOpen, emphasis: .soft, height: 34, horizontalPadding: 12) {
                            Task { @MainActor in
                                let urls = await ToolboxFileDialogHelpers.chooseFiles(types: [.image, .pdf], allowsMultiple: true)
                                store.ocrSourceURLs.append(contentsOf: urls)
                            }
                        }
                        ToolboxDeskImagePickerButton(
                            title: localize("toolbox.action.pickFromDesk"),
                            emptyTitle: localize("toolbox.desk.emptyImages"),
                            assets: bridge.deskImageAssets()
                        ) { asset in
                            Task {
                                if let entry = await store.loadImageEntry(from: asset) {
                                    store.ocrSourceEntries.append(entry)
                                }
                            }
                        }
                        JadeDropdown(
                            label: localize("toolbox.ocr.language"),
                            value: langBinding,
                            options: ToolboxOCRLanguagePreset.allCases.map { localize($0.localizationKey) },
                            height: 34,
                            radius: 17,
                            fontSize: 13.5,
                            fixedWidth: 148
                        )
                        Toggle(localize("toolbox.ocr.cleanWraps"), isOn: $store.ocrCleanLineWraps)
                            .toggleStyle(.jadeCheckbox)
                            .font(JadeTypography.label)
                        Spacer(minLength: 0)
                        if !store.ocrSourceURLs.isEmpty || !store.ocrSourceEntries.isEmpty {
                            JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 32, horizontalPadding: 10) {
                                store.ocrSourceURLs.removeAll()
                                store.ocrSourceEntries.removeAll()
                            }
                        }
                    }

                    if store.ocrSourceURLs.isEmpty && store.ocrSourceEntries.isEmpty {
                        ToolboxDropWell(
                            title: localize("toolbox.ocr.dropHint"),
                            icon: .ocr,
                            isTargeted: isDropTargeted,
                            minHeight: 120
                        )
                    } else {
                        let maxCollapsed = 6
                        let visibleURLs = showAllInputs ? store.ocrSourceURLs : Array(store.ocrSourceURLs.prefix(maxCollapsed))
                        let remainingSlots = max(0, maxCollapsed - visibleURLs.count)
                        let visibleEntries = showAllInputs ? store.ocrSourceEntries : Array(store.ocrSourceEntries.prefix(remainingSlots))
                        let totalCount = store.ocrSourceURLs.count + store.ocrSourceEntries.count
                        let hiddenCount = max(0, totalCount - (visibleURLs.count + visibleEntries.count))

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 135, maximum: 220), spacing: 8, alignment: .leading)],
                            alignment: .leading,
                            spacing: 8
                        ) {
                            ForEach(visibleURLs, id: \.path) { url in
                                ToolboxRemovableFileChip(
                                    title: url.lastPathComponent,
                                    icon: JadeIconName.forFileName(url.lastPathComponent),
                                    removeTitle: localize("toolbox.action.remove")
                                ) {
                                    store.ocrSourceURLs.removeAll { $0.path == url.path }
                                }
                            }
                            ForEach(visibleEntries) { entry in
                                ToolboxRemovableFileChip(
                                    title: entry.name,
                                    icon: .image,
                                    removeTitle: localize("toolbox.action.remove")
                                ) {
                                    store.ocrSourceEntries.removeAll { $0.id == entry.id }
                                }
                            }
                            if hiddenCount > 0 {
                                JadePill("+\(hiddenCount)", emphasis: .soft, height: 26, horizontalPadding: 10) {
                                    showAllInputs = true
                                }
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        if store.isRunningOCR {
                            JadeSpinner(size: 16)
                        }
                        JadePill(localize("toolbox.ocr.run"), icon: .ocr, emphasis: .prominent, height: 36, horizontalPadding: 15) {
                            Task { await store.runBatchOCR() }
                        }
                        .disabled(store.isRunningOCR || (store.ocrSourceURLs.isEmpty && store.ocrSourceEntries.isEmpty))
                    }
                }
                .padding(16)
                .jadeSurface(.card, radius: 18, selected: isDropTargeted)
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                        store.ocrSourceURLs.append(contentsOf: urls)
                    }
                }

                if let res = store.ocrResult {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            if res.tableMarkdown != nil {
                                JadeSegmentedControl(
                                    titles: [
                                        localize("toolbox.ocr.tab.text"),
                                        localize("toolbox.ocr.tab.markdown"),
                                        "TSV"
                                    ],
                                    selection: $outputTab,
                                    style: .gem,
                                    height: 32,
                                    fontSize: 13,
                                    maxWidth: 270
                                )
                            } else {
                                JadeTagPill(title: "\(res.sourceCount) · \(res.blockCount)", icon: .text)
                            }
                            Spacer()
                            JadePill(localize("toolbox.ocr.translate"), icon: .translateText, emphasis: .soft, height: 32, horizontalPadding: 11) {
                                showingTranslationSheet = true
                            }
                            .disabled(activeOutputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 32, horizontalPadding: 11) {
                                bridge.copyText(activeOutputText)
                            }
                            JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .prominent, height: 32, horizontalPadding: 12) {
                                Task {
                                    if await store.publishTextToDesk(activeOutputText, title: localize("toolbox.tool.ocr.title")) != nil {
                                        bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                                    }
                                }
                            }
                        }

                        JadeTextArea(
                            text: .constant(activeOutputText),
                            monospaced: outputTab != 0,
                            minHeight: 220
                        )
                    }
                    .padding(16)
                    .jadeSurface(.card, radius: 18)
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
        .jadeModal(isPresented: $showingTranslationSheet) {
            JadeOfflineTranslationDialog(
                text: activeOutputText,
                autoTranslateOnAppear: true,
                localize: localize,
                onCopy: { translated in
                    bridge.copyText(translated)
                },
                onSaveToDesk: { translated in
                    await store.publishTextToDesk(translated, title: localize("toolbox.ocr.translate")) != nil
                },
                onClose: { showingTranslationSheet = false }
            )
        }
    }
}

// MARK: - 4. Image Format Converter & Target-Size Compressor (`TBX-P1-04`)

struct ToolboxImageConvertWorkbenchView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var store: ArchiveConvertStore
    let searchQuery: String
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var isDropTargeted = false

    private var filteredImageURLs: [URL] {
        guard !searchQuery.isEmpty else { return store.selectedImageURLs }
        let lowered = searchQuery.lowercased()
        return store.selectedImageURLs.filter {
            $0.lastPathComponent.lowercased().contains(lowered) || ClipboardPinyinHelper.matchesPinyin(query: lowered, in: $0.lastPathComponent)
        }
    }

    private var totalInputs: Int {
        store.selectedImageURLs.count + store.selectedImageDeskEntries.count
    }

    var body: some View {
        let formatBinding = Binding<Int>(
            get: { ImageOutputFormat.allCases.firstIndex(of: store.conversionOptions.format) ?? 0 },
            set: { idx in
                if ImageOutputFormat.allCases.indices.contains(idx) {
                    store.conversionOptions.format = ImageOutputFormat.allCases[idx]
                }
            }
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        JadePill(localize("toolbox.image.choose"), icon: .image, emphasis: .soft, height: 34, horizontalPadding: 12) {
                            Task { @MainActor in
                                let urls = await ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: true)
                                if !urls.isEmpty { store.setSelectedImages(urls) }
                            }
                        }
                        ToolboxDeskImagePickerButton(
                            title: localize("toolbox.action.pickFromDesk"),
                            emptyTitle: localize("toolbox.desk.emptyImages"),
                            assets: bridge.deskImageAssets()
                        ) { asset in
                            Task { await store.addDeskImageForConversion(asset) }
                        }
                        if totalInputs > 0 {
                            JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 32, horizontalPadding: 10) {
                                store.selectedImageURLs.removeAll()
                                store.selectedImageDeskEntries.removeAll()
                            }
                        }
                        Spacer(minLength: 0)
                    }

                    if totalInputs > 0 {
                        JadeScrollViewport {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(filteredImageURLs, id: \.path) { url in
                                    HStack(spacing: 8) {
                                        JadeIcon(name: .image, size: 17, style: .duoJade, useSemanticMaterial: true)
                                        Text(url.lastPathComponent)
                                            .font(JadeTypography.caption)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                    }
                                }
                                ForEach(store.selectedImageDeskEntries) { entry in
                                    HStack(spacing: 8) {
                                        JadeIcon(name: .desk, size: 17, style: .duoJade, useSemanticMaterial: true)
                                        Text(entry.name)
                                            .font(JadeTypography.caption)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                        Text(ToolboxByteFormatter.format(Int64(entry.data.count)))
                                            .font(JadeTypography.micro.monospacedDigit())
                                            .foregroundStyle(JadePalette.muted)
                                    }
                                }
                            }
                            .padding(10)
                        }
                        .frame(minHeight: 84, maxHeight: 160)
                        .jadeSurface(.inset, radius: 14)
                    } else {
                        ToolboxDropWell(
                            title: localize("toolbox.drop.imageHint"),
                            icon: .image,
                            isTargeted: isDropTargeted,
                            minHeight: 130
                        )
                    }

                    HStack(spacing: 12) {
                        JadeSegmentedControl(
                            titles: ImageOutputFormat.allCases.map(\.displayName),
                            selection: formatBinding,
                            style: .gem,
                            height: 35,
                            fontSize: 13.5,
                            maxWidth: 260
                        )

                        JadeDropdown(
                            label: localize("toolbox.image.originalSize"),
                            value: Binding(
                                get: { dimensionLabel(store.conversionOptions.maxPixelDimension) },
                                set: { store.conversionOptions.maxPixelDimension = dimensionValue(from: $0) }
                            ),
                            options: [localize("toolbox.image.originalSize"), "2560 px", "1920 px", "1280 px", "800 px"],
                            height: 35,
                            radius: 17.5,
                            fontSize: 13.5,
                            fixedWidth: 130
                        )

                        JadeDropdown(
                            label: localize("toolbox.image.targetSize"),
                            value: Binding(
                                get: { targetSizeLabel(store.imageTargetMaxKB) },
                                set: { store.imageTargetMaxKB = targetSizeValue(from: $0) }
                            ),
                            options: [localize("toolbox.image.targetSize.unlimited"), "≤ 200 KB", "≤ 500 KB", "≤ 1 MB", "≤ 2 MB"],
                            height: 35,
                            radius: 17.5,
                            fontSize: 13.5,
                            fixedWidth: 132
                        )

                        Toggle(localize("toolbox.image.stripMetadata"), isOn: $store.conversionOptions.stripMetadata)
                            .toggleStyle(.jadeCheckbox)
                            .font(JadeTypography.label)

                        Spacer(minLength: 0)
                    }

                    if store.conversionOptions.format.supportsLossyQuality {
                        HStack(spacing: 10) {
                            Text(localize("toolbox.image.quality"))
                                .font(JadeTypography.captionMedium)
                                .foregroundStyle(JadePalette.secondaryInk)
                            JadeSlider(
                                label: localize("toolbox.image.quality"),
                                value: Binding(
                                    get: { store.conversionOptions.compressionQuality * 100.0 },
                                    set: { store.conversionOptions.compressionQuality = $0 / 100.0 }
                                ),
                                range: 20...100,
                                step: 5,
                                display: "\(Int((store.conversionOptions.compressionQuality * 100).rounded()))%",
                                readoutWidth: 48
                            )
                        }
                    }

                    HStack(spacing: 10) {
                        Spacer()
                        JadePill(localize("toolbox.image.convert"), icon: .saveToDesk, emphasis: .soft, height: 36, horizontalPadding: 14) {
                            Task {
                                let res = await store.convertAllSelectedImages(exportFolder: nil)
                                if !res.isEmpty { bridge.showToast(localize("toolbox.toast.savedToDesk"), false) }
                            }
                        }
                        .disabled(totalInputs == 0)

                        JadePill(localize("toolbox.action.exportFolder"), icon: .export, emphasis: .prominent, height: 36, horizontalPadding: 14) {
                            Task { @MainActor in
                                if let dir = await ToolboxFileDialogHelpers.chooseFolder() {
                                    _ = await store.convertAllSelectedImages(exportFolder: dir)
                                    if !store.lastFolderExportURLs.isEmpty && store.lastErrorMessage == nil {
                                        bridge.showToast(localize("toolbox.toast.exported"), false)
                                    } else if let err = store.lastErrorMessage {
                                        bridge.showToast(err.hasPrefix("toolbox.") ? localize(err) : err, true)
                                    }
                                }
                            }
                        }
                        .disabled(totalInputs == 0)
                    }
                }
                .padding(16)
                .jadeSurface(.card, radius: 18, selected: isDropTargeted)
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                        store.setSelectedImages(urls)
                    }
                }

                if !store.lastImageSummaries.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        JadeSectionHeader(localize("toolbox.image.resultsTitle"), showsRule: true)
                        ForEach(store.lastImageSummaries) { item in
                            let pct = Int((item.deltaRatio * 100).rounded())
                            let deltaStr = pct <= 0 ? "\(pct)%" : "+\(pct)%"
                            HStack(spacing: 10) {
                                JadeIcon(name: .checkCircle, size: 16, style: .relief, material: .imperialEmerald)
                                Text(item.outputFilename)
                                    .font(JadeTypography.captionMedium)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text("\(item.pixelWidth)×\(item.pixelHeight)")
                                    .font(JadeTypography.micro.monospacedDigit())
                                    .foregroundStyle(JadePalette.muted)
                                Text("\(ToolboxByteFormatter.format(item.originalBytes)) → \(ToolboxByteFormatter.format(item.outputBytes)) (\(deltaStr))")
                                    .font(JadeTypography.caption.monospacedDigit())
                                    .foregroundStyle(JadePalette.secondaryInk)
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
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }

    private func dimensionLabel(_ value: Int?) -> String {
        guard let value else { return localize("toolbox.image.originalSize") }
        return "\(value) px"
    }

    private func dimensionValue(from label: String) -> Int? {
        if label == localize("toolbox.image.originalSize") { return nil }
        return Int(label.replacingOccurrences(of: " px", with: ""))
    }

    private func targetSizeLabel(_ kb: Int?) -> String {
        switch kb {
        case nil: localize("toolbox.image.targetSize.unlimited")
        case 200: "≤ 200 KB"
        case 500: "≤ 500 KB"
        case 1024: "≤ 1 MB"
        case 2048: "≤ 2 MB"
        default: "≤ \(kb ?? 0) KB"
        }
    }

    private func targetSizeValue(from label: String) -> Int? {
        switch label {
        case "≤ 200 KB": 200
        case "≤ 500 KB": 500
        case "≤ 1 MB": 1024
        case "≤ 2 MB": 2048
        default: nil
        }
    }
}

