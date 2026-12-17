import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

// MARK: - 1. PDF Toolbox Workbench (`TBX-P1-01`)

struct ToolboxPDFWorkbenchView: View {
    private enum PDFMode: Int, CaseIterable {
        case organize = 0
        case split = 1
        case imagesToPDF = 2
        case pdfToImages = 3
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var modeIndex = 0
    @State private var isDropTargeted = false

    private var mode: PDFMode { PDFMode(rawValue: modeIndex) ?? .organize }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    JadeSegmentedControl(
                        titles: [
                            localize("toolbox.pdf.mode.organize"),
                            localize("toolbox.pdf.mode.split"),
                            localize("toolbox.pdf.mode.img2pdf"),
                            localize("toolbox.pdf.mode.pdf2img")
                        ],
                        selection: $modeIndex,
                        style: .gem,
                        height: 35,
                        fontSize: 13.5,
                        maxWidth: 480
                    )
                    Spacer(minLength: 0)
                }

                switch mode {
                case .organize: organizeSection
                case .split: splitSection
                case .imagesToPDF: imagesToPDFSection
                case .pdfToImages: pdfToImagesSection
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }

    private var organizeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                JadePill(localize("toolbox.pdf.addFiles"), icon: .folderOpen, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    Task { @MainActor in
                        let urls = await ToolboxFileDialogHelpers.chooseFiles(types: [.pdf], allowsMultiple: true)
                        if !urls.isEmpty { store.appendPDFs(urls) }
                    }
                }
                if !store.pdfPages.isEmpty {
                    JadeTagPill(
                        title: "\(store.pdfPages.count) \(localize("toolbox.pdf.pagesUnit"))",
                        icon: .filePDF,
                        material: .cinnabarRed
                    )
                    JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 32, horizontalPadding: 10) {
                        store.pdfPages.removeAll()
                    }
                }
                Spacer(minLength: 0)
                Toggle(localize("toolbox.pdf.compressToggle"), isOn: $store.pdfCompressEnabled)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)
            }

            if store.pdfCompressEnabled {
                HStack(spacing: 10) {
                    Text(localize("toolbox.pdf.dpi"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                    JadeSlider(
                        label: localize("toolbox.pdf.dpi"),
                        value: $store.pdfCompressDPI,
                        range: 72...216,
                        step: 36,
                        display: "\(Int(store.pdfCompressDPI)) DPI",
                        readoutWidth: 64
                    )
                }
            }

            if store.isLoadingPDF {
                HStack {
                    Spacer()
                    JadeSpinner(size: 18)
                    Spacer()
                }
                .frame(minHeight: 120)
            } else if store.pdfPages.isEmpty {
                ToolboxDropWell(
                    title: localize("toolbox.pdf.dropHint"),
                    icon: .filePDF,
                    isTargeted: isDropTargeted,
                    minHeight: 150
                )
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 152, maximum: 196), spacing: 10)], spacing: 10) {
                    ForEach(Array(store.pdfPages.enumerated()), id: \.element.id) { idx, page in
                        pdfPageTile(index: idx, page: page)
                    }
                }
            }

            HStack(spacing: 10) {
                Spacer()
                JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .soft, height: 36, horizontalPadding: 13) {
                    Task {
                        let out = await store.exportOrganizedPDF(toFolder: nil)
                        if out.asset != nil {
                            bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                        }
                    }
                }
                .disabled(store.pdfPages.isEmpty)

                JadePill(localize("toolbox.action.exportFolder"), icon: .export, emphasis: .prominent, height: 36, horizontalPadding: 14) {
                    Task { @MainActor in
                        if let dir = await ToolboxFileDialogHelpers.chooseFolder() {
                            let out = await store.exportOrganizedPDF(toFolder: dir)
                            if out.exportedURL != nil {
                                bridge.showToast(localize("toolbox.toast.exported"), false)
                            }
                        }
                    }
                }
                .disabled(store.pdfPages.isEmpty)
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
                if !pdfs.isEmpty { store.appendPDFs(pdfs) }
            }
        }
    }

    private func pdfPageTile(index idx: Int, page: ToolboxPDFPageItem) -> some View {
        let isFirst = idx == 0
        let isLast = idx == store.pdfPages.count - 1
        return VStack(spacing: 6) {
            ZStack {
                ToolboxDecodedDataImage(data: page.thumbnailPNG, cacheKey: page.id) { nsImg in
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFit()
                        .rotationEffect(.degrees(Double(page.rotationDegrees)))
                        .frame(height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } placeholder: {
                    JadeIcon(name: .filePDF, size: 32, style: .relief, useSemanticMaterial: true)
                        .frame(height: 112)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(6)
            .background(JadePalette.recessedWell.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Text("\(idx + 1). \(page.sourceName) · p\(page.pageIndex + 1)")
                .font(JadeTypography.micro.monospacedDigit())
                .foregroundStyle(JadePalette.secondaryInk)
                .lineLimit(1)
                .truncationMode(.middle)

            HStack(spacing: 4) {
                JadeIconButton(icon: .arrowLeft, title: localize("toolbox.action.moveEarlier"), size: .small, standAlone: false) {
                    store.movePDFPage(id: page.id, offset: -1)
                }
                .disabled(isFirst)
                JadeIconButton(icon: .arrowRight, title: localize("toolbox.action.moveLater"), size: .small, standAlone: false) {
                    store.movePDFPage(id: page.id, offset: 1)
                }
                .disabled(isLast)
                JadeIconButton(icon: .rotateClockwise, title: localize("toolbox.pdf.rotate90"), size: .small, standAlone: false) {
                    store.rotatePDFPage(id: page.id)
                }
                Spacer(minLength: 0)
                JadeIconButton(icon: .trash, title: localize("toolbox.action.remove"), size: .small, standAlone: false) {
                    store.removePDFPage(id: page.id)
                }
            }
        }
        .padding(10)
        .jadeSurface(.inset, radius: 13)
    }

    private var splitSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                JadePill(localize("toolbox.pdf.chooseOne"), icon: .folderOpen, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    Task { @MainActor in
                        if let url = await ToolboxFileDialogHelpers.chooseFiles(types: [.pdf], allowsMultiple: false).first {
                            store.setPDFSplitSource(url)
                        }
                    }
                }
                if let url = store.pdfSplitSourceURL {
                    JadeTagPill(
                        title: "\(url.lastPathComponent) · \(store.pdfSplitPageCount) \(localize("toolbox.pdf.pagesUnit"))",
                        icon: .filePDF,
                        material: .cinnabarRed
                    )
                }
                Spacer(minLength: 0)
            }

            if store.pdfSplitSourceURL == nil {
                ToolboxDropWell(
                    title: localize("toolbox.pdf.dropHint"),
                    icon: .split,
                    isTargeted: isDropTargeted,
                    minHeight: 124
                )
            } else {
                HStack(spacing: 10) {
                    Text(localize("toolbox.pdf.rangeLabel"))
                        .font(JadeTypography.label)
                    JadeTextField(
                        placeholder: "1-3, 5, 7-9",
                        text: $store.pdfSplitRangeSpec,
                        monospaced: true,
                        height: 34
                    )
                    .frame(maxWidth: 260)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 10) {
                    JadePill(localize("toolbox.pdf.splitEveryPage"), icon: .split, emphasis: .soft, height: 35, horizontalPadding: 12) {
                        Task { @MainActor in
                            if let dir = await ToolboxFileDialogHelpers.chooseFolder() {
                                _ = await store.splitPDF(everyPage: true, toFolder: dir)
                                if !store.lastFolderExportURLs.isEmpty && store.lastErrorMessage == nil {
                                    bridge.showToast(localize("toolbox.toast.exported"), false)
                                } else if let err = store.lastErrorMessage {
                                    bridge.showToast(err.hasPrefix("toolbox.") ? localize(err) : err, true)
                                }
                            }
                        }
                    }
                    Spacer()
                    JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .soft, height: 35, horizontalPadding: 12) {
                        Task {
                            let res = await store.splitPDF(everyPage: false, toFolder: nil)
                            if !res.isEmpty { bridge.showToast(localize("toolbox.toast.savedToDesk"), false) }
                        }
                    }
                    JadePill(localize("toolbox.action.exportFolder"), icon: .export, emphasis: .prominent, height: 35, horizontalPadding: 14) {
                        Task { @MainActor in
                            if let dir = await ToolboxFileDialogHelpers.chooseFolder() {
                                _ = await store.splitPDF(everyPage: false, toFolder: dir)
                                if !store.lastFolderExportURLs.isEmpty && store.lastErrorMessage == nil {
                                    bridge.showToast(localize("toolbox.toast.exported"), false)
                                } else if let err = store.lastErrorMessage {
                                    bridge.showToast(err.hasPrefix("toolbox.") ? localize(err) : err, true)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                if let first = urls.first(where: { $0.pathExtension.lowercased() == "pdf" }) {
                    store.setPDFSplitSource(first)
                }
            }
        }
    }

    private var imagesToPDFSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                JadePill(localize("toolbox.image.choose"), icon: .image, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    Task { @MainActor in
                        let urls = await ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: true)
                        let loaded = await store.loadImageEntriesAsync(from: urls)
                        store.pdfImageEntries.append(contentsOf: loaded)
                    }
                }
                ToolboxDeskImagePickerButton(
                    title: localize("toolbox.action.pickFromDesk"),
                    emptyTitle: localize("toolbox.desk.emptyImages"),
                    assets: bridge.deskImageAssets()
                ) { asset in
                    Task {
                        if let entry = await store.loadImageEntry(from: asset) {
                            store.pdfImageEntries.append(entry)
                        }
                    }
                }
                if !store.pdfImageEntries.isEmpty {
                    JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 32, horizontalPadding: 10) {
                        store.pdfImageEntries.removeAll()
                    }
                }
                Spacer(minLength: 0)
            }

            if store.pdfImageEntries.isEmpty {
                ToolboxDropWell(
                    title: localize("toolbox.drop.imageHint"),
                    icon: .image,
                    isTargeted: isDropTargeted,
                    minHeight: 130
                )
            } else {
                VStack(spacing: 6) {
                    ForEach(Array(store.pdfImageEntries.enumerated()), id: \.element.id) { idx, entry in
                        HStack(spacing: 8) {
                            Text("\(idx + 1).")
                                .font(JadeTypography.caption.monospacedDigit())
                                .foregroundStyle(JadePalette.muted)
                            JadeIcon(name: .image, size: 16, style: .duoJade, useSemanticMaterial: true)
                            Text(entry.name)
                                .font(JadeTypography.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text("\(entry.pixelWidth)×\(entry.pixelHeight)")
                                .font(JadeTypography.micro.monospacedDigit())
                                .foregroundStyle(JadePalette.muted)
                            JadeIconButton(icon: .trash, title: localize("toolbox.action.remove"), size: .small, standAlone: false) {
                                store.pdfImageEntries.removeAll { $0.id == entry.id }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .jadeSurface(.inset, radius: 10)
                    }
                }
            }

            HStack(spacing: 10) {
                Spacer()
                JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .soft, height: 36, horizontalPadding: 13) {
                    Task {
                        if await store.exportPDFImagesToPDF(toFolder: nil) != nil {
                            bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                        }
                    }
                }
                .disabled(store.pdfImageEntries.isEmpty)

                JadePill(localize("toolbox.action.exportFolder"), icon: .export, emphasis: .prominent, height: 36, horizontalPadding: 14) {
                    Task { @MainActor in
                        if let dir = await ToolboxFileDialogHelpers.chooseFolder() {
                            _ = await store.exportPDFImagesToPDF(toFolder: dir)
                            if !store.lastFolderExportURLs.isEmpty && store.lastErrorMessage == nil {
                                bridge.showToast(localize("toolbox.toast.exported"), false)
                            } else if let err = store.lastErrorMessage {
                                bridge.showToast(err, true)
                            }
                        }
                    }
                }
                .disabled(store.pdfImageEntries.isEmpty)
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                Task {
                    let loaded = await store.loadImageEntriesAsync(from: urls)
                    store.pdfImageEntries.append(contentsOf: loaded)
                }
            }
        }
    }

    private var pdfToImagesSection: some View {
        let formatBinding = Binding<Int>(
            get: { ImageOutputFormat.allCases.firstIndex(of: store.pdfRenderFormat) ?? 0 },
            set: { idx in
                if ImageOutputFormat.allCases.indices.contains(idx) {
                    store.pdfRenderFormat = ImageOutputFormat.allCases[idx]
                }
            }
        )

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                JadePill(localize("toolbox.pdf.chooseOne"), icon: .folderOpen, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    Task { @MainActor in
                        if let url = await ToolboxFileDialogHelpers.chooseFiles(types: [.pdf], allowsMultiple: false).first {
                            store.setPDFSplitSource(url)
                        }
                    }
                }
                if let url = store.pdfSplitSourceURL {
                    JadeTagPill(
                        title: "\(url.lastPathComponent) · \(store.pdfSplitPageCount) \(localize("toolbox.pdf.pagesUnit"))",
                        icon: .filePDF,
                        material: .cinnabarRed
                    )
                }
                Spacer(minLength: 0)
            }

            if store.pdfSplitSourceURL == nil {
                ToolboxDropWell(
                    title: localize("toolbox.pdf.dropHint"),
                    icon: .pdfToImage,
                    isTargeted: isDropTargeted,
                    minHeight: 124
                )
            } else {
                HStack(spacing: 14) {
                    JadeSegmentedControl(
                        titles: ImageOutputFormat.allCases.map(\.displayName),
                        selection: formatBinding,
                        style: .gem,
                        height: 34,
                        fontSize: 13.5,
                        maxWidth: 260
                    )
                    Spacer(minLength: 0)
                }

                HStack(spacing: 10) {
                    Text(localize("toolbox.pdf.dpi"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                    JadeSlider(
                        label: localize("toolbox.pdf.dpi"),
                        value: $store.pdfRenderDPI,
                        range: 72...288,
                        step: 72,
                        display: "\(Int(store.pdfRenderDPI)) DPI",
                        readoutWidth: 64
                    )
                }

                HStack(spacing: 10) {
                    Spacer()
                    JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .soft, height: 36, horizontalPadding: 13) {
                        Task {
                            let res = await store.renderPDFToImages(toFolder: nil)
                            if !res.isEmpty { bridge.showToast(localize("toolbox.toast.savedToDesk"), false) }
                        }
                    }
                    JadePill(localize("toolbox.action.exportFolder"), icon: .export, emphasis: .prominent, height: 36, horizontalPadding: 14) {
                        Task { @MainActor in
                            if let dir = await ToolboxFileDialogHelpers.chooseFolder() {
                                _ = await store.renderPDFToImages(toFolder: dir)
                                if !store.lastFolderExportURLs.isEmpty && store.lastErrorMessage == nil {
                                    bridge.showToast(localize("toolbox.toast.exported"), false)
                                } else if let err = store.lastErrorMessage {
                                    bridge.showToast(err.hasPrefix("toolbox.") ? localize(err) : err, true)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                if let first = urls.first(where: { $0.pathExtension.lowercased() == "pdf" }) {
                    store.setPDFSplitSource(first)
                }
            }
        }
    }
}

// MARK: - 2. Safe ZIP Bidirectional Workbench (`TBX-P1-02`)

struct ToolboxZIPWorkbenchView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var store: ArchiveConvertStore
    let searchQuery: String
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var modeIndex = 0
    @State private var isDropTargeted = false

    private var filteredEntries: [ZipEntryDescriptor] {
        guard let report = store.inspectedReport else { return [] }
        guard !searchQuery.isEmpty else { return report.entries }
        let lowered = searchQuery.lowercased()
        return report.entries.filter {
            $0.path.lowercased().contains(lowered) || ClipboardPinyinHelper.matchesPinyin(query: lowered, in: $0.path)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                JadeSegmentedControl(
                    titles: [localize("toolbox.zip.mode.inspect"), localize("toolbox.zip.mode.pack")],
                    selection: $modeIndex,
                    style: .gem,
                    height: 35,
                    fontSize: 13.5,
                    maxWidth: 250
                )

                if modeIndex == 0 {
                    inspectExtractCard
                } else {
                    packArchiveCard
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }

    private var inspectExtractCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                JadeArchiveBadge(width: 40, height: 44)
                Text(store.inspectedArchiveURL?.lastPathComponent ?? localize("toolbox.zip.title"))
                    .font(JadeTypography.sectionHeader)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                JadePill(localize("toolbox.zip.choose"), icon: .folderOpen, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    Task { @MainActor in
                        if let url = await ToolboxFileDialogHelpers.chooseFiles(types: [.zip], allowsMultiple: false).first {
                            store.inspectArchive(url: url)
                        }
                    }
                }
            }

            if store.isInspectingArchive {
                HStack { Spacer(); JadeSpinner(size: 18); Spacer() }.frame(minHeight: 110)
            } else if let report = store.inspectedReport {
                if report.isSafe {
                    let sizeSummary = "\(ToolboxByteFormatter.format(Int64(report.totalCompressedBytes))) → \(ToolboxByteFormatter.format(Int64(report.totalUncompressedBytes)))"
                    HStack(spacing: 10) {
                        StatusBadge(kind: .succeeded, text: localize("toolbox.zip.safePass"))
                        Text(sizeSummary)
                            .font(JadeTypography.caption.monospacedDigit())
                            .foregroundStyle(JadePalette.muted)
                    }
                } else {
                    HStack(spacing: 8) {
                        JadeIcon(name: .errorCircle, size: 18, style: .relief, material: .cinnabarRed)
                        Text(violationSummary(report.violations))
                            .font(JadeTypography.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                JadeScrollViewport {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(filteredEntries) { entry in
                            HStack(spacing: 8) {
                                if !entry.isDirectory {
                                    Toggle(entry.path, isOn: Binding(
                                        get: { store.selectedEntryIDs.contains(entry.id) },
                                        set: { selected in
                                            if selected { store.selectedEntryIDs.insert(entry.id) }
                                            else { store.selectedEntryIDs.remove(entry.id) }
                                        }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.jadeCheckbox)
                                }
                                Text(entry.path)
                                    .font(JadeTypography.caption.monospacedDigit())
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .jadeTooltip(entry.path, icon: entry.isDirectory ? .folderOpen : JadeIconName.forFileName(entry.path))
                                Spacer()
                                if !entry.isDirectory {
                                    Text(ToolboxByteFormatter.format(Int64(entry.uncompressedBytes)))
                                        .font(JadeTypography.micro.monospacedDigit())
                                        .foregroundStyle(JadePalette.muted)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(10)
                }
                .frame(minHeight: 180, maxHeight: 340)
                .jadeSurface(.inset, radius: 14)

                HStack(spacing: 10) {
                    JadePill(localize("toolbox.zip.extractDesk"), icon: .saveToDesk, emphasis: .soft, height: 36, horizontalPadding: 13) {
                        Task {
                            let res = await store.extractSelectedEntriesToDesk()
                            if !res.isEmpty { bridge.showToast(localize("toolbox.toast.savedToDesk"), false) }
                        }
                    }
                    .disabled(!report.isSafe || store.selectedEntryIDs.isEmpty)

                    Spacer()

                    JadePill(localize("toolbox.zip.extractFolder"), icon: .unarchive, emphasis: .prominent, height: 36, horizontalPadding: 14) {
                        Task { @MainActor in
                            if let dir = await ToolboxFileDialogHelpers.chooseFolder() {
                                let res = await store.extractArchiveToFolder(destinationRoot: dir)
                                if !res.isEmpty { bridge.showToast(localize("toolbox.toast.exported"), false) }
                            }
                        }
                    }
                    .disabled(!report.isSafe || store.selectedEntryIDs.isEmpty)
                }
            } else {
                ToolboxDropWell(
                    title: localize("toolbox.drop.zipHint"),
                    icon: .archive,
                    isTargeted: isDropTargeted,
                    minHeight: 150
                )
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                if let first = urls.first { store.inspectArchive(url: first) }
            }
        }
    }

    private var packArchiveCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                JadePill(localize("toolbox.zip.pack.addFiles"), icon: .folderOpen, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    Task { @MainActor in
                        let urls = await ToolboxFileDialogHelpers.chooseFiles(types: [], allowsMultiple: true, canChooseDirectories: true)
                        if !urls.isEmpty { store.addPackURLs(urls) }
                    }
                }
                if !store.packSourceURLs.isEmpty {
                    JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 32, horizontalPadding: 10) {
                        store.packSourceURLs.removeAll()
                    }
                }
                Spacer(minLength: 0)
                Toggle(localize("toolbox.zip.pack.stripMacJunk"), isOn: $store.packExcludeMacJunk)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)
            }

            HStack(spacing: 10) {
                Text(localize("toolbox.zip.pack.archiveName"))
                    .font(JadeTypography.label)
                JadeTextField(
                    placeholder: "WeavePivot-Archive",
                    text: $store.packArchiveBaseName,
                    monospaced: true,
                    height: 34
                )
                .frame(maxWidth: 260)
                Spacer(minLength: 0)
            }

            if store.packSourceURLs.isEmpty {
                ToolboxDropWell(
                    title: localize("toolbox.zip.pack.dropHint"),
                    icon: .archive,
                    isTargeted: isDropTargeted,
                    minHeight: 140
                )
            } else {
                JadeScrollViewport {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(store.packSourceURLs, id: \.path) { url in
                            HStack(spacing: 8) {
                                JadeIcon(name: JadeIconName.forFileName(url.lastPathComponent), size: 17, style: .duoJade, useSemanticMaterial: true)
                                Text(url.lastPathComponent)
                                    .font(JadeTypography.caption)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                JadeIconButton(icon: .xmark, title: localize("toolbox.action.remove"), size: .small, standAlone: false) {
                                    store.packSourceURLs.removeAll { $0.path == url.path }
                                }
                            }
                        }
                    }
                    .padding(10)
                }
                .frame(minHeight: 110, maxHeight: 220)
                .jadeSurface(.inset, radius: 14)
            }

            if let packed = store.lastPackResult {
                HStack(spacing: 10) {
                    StatusBadge(kind: .succeeded, text: packed.suggestedFilename)
                    Text("\(ToolboxByteFormatter.format(packed.totalSourceBytes)) → \(ToolboxByteFormatter.format(Int64(packed.data.count))) · \(packed.includedCount)")
                        .font(JadeTypography.caption.monospacedDigit())
                        .foregroundStyle(JadePalette.muted)
                }
            }

            HStack(spacing: 10) {
                Spacer()
                JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .soft, height: 36, horizontalPadding: 13) {
                    Task {
                        if await store.packSelectedURLsToDesk() != nil {
                            bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                        }
                    }
                }
                .disabled(store.packSourceURLs.isEmpty)

                JadePill(localize("toolbox.action.exportFolder"), icon: .export, emphasis: .prominent, height: 36, horizontalPadding: 14) {
                    Task { @MainActor in
                        if let dir = await ToolboxFileDialogHelpers.chooseFolder() {
                            if await store.packSelectedURLsToFolder(destinationRoot: dir) != nil {
                                bridge.showToast(localize("toolbox.toast.exported"), false)
                            }
                        }
                    }
                }
                .disabled(store.packSourceURLs.isEmpty)
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                store.addPackURLs(urls)
            }
        }
    }

    private func violationSummary(_ violations: [ZipSecurityViolation]) -> String {
        guard let first = violations.first else { return localize("toolbox.zip.unsafe") }
        switch first {
        case .pathTraversal: return localize("toolbox.zip.violation.traversal")
        case .symbolicLink: return localize("toolbox.zip.violation.symlink")
        case .suspiciousCompressionRatio, .uncompressedBudgetExceeded, .entryCountExceeded:
            return localize("toolbox.zip.violation.bomb")
        case .encryptedArchiveUnsupported: return localize("toolbox.zip.violation.encrypted")
        case .unsupportedCompressionMethod, .corruptArchive, .crcMismatch:
            return localize("toolbox.zip.unsafe")
        }
    }
}

