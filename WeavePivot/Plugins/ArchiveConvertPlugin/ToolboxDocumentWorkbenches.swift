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
                        maxWidth: 420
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
                    let urls = ToolboxFileDialogHelpers.chooseFiles(types: [.pdf], allowsMultiple: true)
                    if !urls.isEmpty { store.appendPDFs(urls) }
                }
                if !store.pdfPages.isEmpty {
                    JadeTagPill(
                        title: "\(store.pdfPages.count) \(localize("toolbox.pdf.pagesUnit"))",
                        icon: .filePDF,
                        material: .cinnabarRed
                    )
                    JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .soft, height: 32, horizontalPadding: 10) {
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

                JadePill(localize("toolbox.action.exportFolder"), icon: .export, selected: true, height: 36, horizontalPadding: 14) {
                    if let dir = ToolboxFileDialogHelpers.chooseFolder() {
                        Task {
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
                if let png = page.thumbnailPNG, let nsImg = NSImage(data: png) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFit()
                        .rotationEffect(.degrees(Double(page.rotationDegrees)))
                        .frame(height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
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
                    if let url = ToolboxFileDialogHelpers.chooseFiles(types: [.pdf], allowsMultiple: false).first {
                        store.setPDFSplitSource(url)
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
                        if let dir = ToolboxFileDialogHelpers.chooseFolder() {
                            Task {
                                _ = await store.splitPDF(everyPage: true, toFolder: dir)
                                bridge.showToast(localize("toolbox.toast.exported"), false)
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
                    JadePill(localize("toolbox.action.exportFolder"), icon: .export, selected: true, height: 35, horizontalPadding: 14) {
                        if let dir = ToolboxFileDialogHelpers.chooseFolder() {
                            Task {
                                _ = await store.splitPDF(everyPage: false, toFolder: dir)
                                bridge.showToast(localize("toolbox.toast.exported"), false)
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
                    let urls = ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: true)
                    store.pdfImageEntries.append(contentsOf: store.loadImageEntries(from: urls))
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
                    JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .soft, height: 32, horizontalPadding: 10) {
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

                JadePill(localize("toolbox.action.exportFolder"), icon: .export, selected: true, height: 36, horizontalPadding: 14) {
                    if let dir = ToolboxFileDialogHelpers.chooseFolder() {
                        Task {
                            _ = await store.exportPDFImagesToPDF(toFolder: dir)
                            bridge.showToast(localize("toolbox.toast.exported"), false)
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
                store.pdfImageEntries.append(contentsOf: store.loadImageEntries(from: urls))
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
                    if let url = ToolboxFileDialogHelpers.chooseFiles(types: [.pdf], allowsMultiple: false).first {
                        store.setPDFSplitSource(url)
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
                    JadePill(localize("toolbox.action.exportFolder"), icon: .export, selected: true, height: 36, horizontalPadding: 14) {
                        if let dir = ToolboxFileDialogHelpers.chooseFolder() {
                            Task {
                                _ = await store.renderPDFToImages(toFolder: dir)
                                bridge.showToast(localize("toolbox.toast.exported"), false)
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
                    if let url = ToolboxFileDialogHelpers.chooseFiles(types: [.zip], allowsMultiple: false).first {
                        store.inspectArchive(url: url)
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

                ScrollView {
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

                    JadePill(localize("toolbox.zip.extractFolder"), icon: .unarchive, selected: true, height: 36, horizontalPadding: 14) {
                        if let dir = ToolboxFileDialogHelpers.chooseFolder() {
                            Task {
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
                    let urls = ToolboxFileDialogHelpers.chooseFiles(types: [], allowsMultiple: true, canChooseDirectories: true)
                    if !urls.isEmpty { store.addPackURLs(urls) }
                }
                if !store.packSourceURLs.isEmpty {
                    JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .soft, height: 32, horizontalPadding: 10) {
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
                ScrollView {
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

                JadePill(localize("toolbox.action.exportFolder"), icon: .export, selected: true, height: 36, horizontalPadding: 14) {
                    if let dir = ToolboxFileDialogHelpers.chooseFolder() {
                        Task {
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

// MARK: - 3. Batch Offline OCR & Table Extractor (`TBX-P1-03`)

struct ToolboxOCRWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var outputTab = 0
    @State private var isDropTargeted = false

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
                            let urls = ToolboxFileDialogHelpers.chooseFiles(types: [.image, .pdf], allowsMultiple: true)
                            store.ocrSourceURLs.append(contentsOf: urls)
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
                            JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .soft, height: 32, horizontalPadding: 10) {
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
                        HStack(spacing: 8) {
                            ForEach(store.ocrSourceURLs.prefix(6), id: \.path) { url in
                                JadeTagPill(title: url.lastPathComponent, icon: JadeIconName.forFileName(url.lastPathComponent))
                            }
                            ForEach(store.ocrSourceEntries.prefix(6)) { entry in
                                JadeTagPill(title: entry.name, icon: .image)
                            }
                            Spacer(minLength: 0)
                        }
                    }

                    HStack {
                        Spacer()
                        if store.isRunningOCR {
                            JadeSpinner(size: 16)
                        }
                        JadePill(localize("toolbox.ocr.run"), icon: .ocr, selected: true, height: 36, horizontalPadding: 15) {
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
                            JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 32, horizontalPadding: 11) {
                                bridge.copyText(activeOutputText)
                            }
                            JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, selected: true, height: 32, horizontalPadding: 12) {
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
                            let urls = ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: true)
                            if !urls.isEmpty { store.setSelectedImages(urls) }
                        }
                        ToolboxDeskImagePickerButton(
                            title: localize("toolbox.action.pickFromDesk"),
                            emptyTitle: localize("toolbox.desk.emptyImages"),
                            assets: bridge.deskImageAssets()
                        ) { asset in
                            Task { await store.addDeskImageForConversion(asset) }
                        }
                        if totalInputs > 0 {
                            JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .soft, height: 32, horizontalPadding: 10) {
                                store.selectedImageURLs.removeAll()
                                store.selectedImageDeskEntries.removeAll()
                            }
                        }
                        Spacer(minLength: 0)
                    }

                    if totalInputs > 0 {
                        ScrollView {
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

                        JadePill(localize("toolbox.action.exportFolder"), icon: .export, selected: true, height: 36, horizontalPadding: 14) {
                            if let dir = ToolboxFileDialogHelpers.chooseFolder() {
                                Task {
                                    _ = await store.convertAllSelectedImages(exportFolder: dir)
                                    bridge.showToast(localize("toolbox.toast.exported"), false)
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

// MARK: - 5. AI Batch Foreground Cutout (`TBX-P1-05`)

struct ToolboxCutoutWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var isDropTargeted = false

    private let backdropChoices: [(labelKey: String, hex: UInt32?)] = [
        ("toolbox.backdrop.transparent", nil),
        ("toolbox.backdrop.white", 0xFFFFFF),
        ("toolbox.backdrop.xuan", 0xF7F5EF),
        ("toolbox.backdrop.celadon", 0xE2F0EB),
        ("toolbox.backdrop.obsidian", 0x101C1A)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        JadePill(localize("toolbox.image.choose"), icon: .image, emphasis: .soft, height: 34, horizontalPadding: 12) {
                            let urls = ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: true)
                            store.cutoutInputs.append(contentsOf: store.loadImageEntries(from: urls))
                        }
                        ToolboxDeskImagePickerButton(
                            title: localize("toolbox.action.pickFromDesk"),
                            emptyTitle: localize("toolbox.desk.emptyImages"),
                            assets: bridge.deskImageAssets()
                        ) { asset in
                            Task {
                                if let entry = await store.loadImageEntry(from: asset) {
                                    store.cutoutInputs.append(entry)
                                }
                            }
                        }
                        if !store.cutoutInputs.isEmpty {
                            JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .soft, height: 32, horizontalPadding: 10) {
                                store.cutoutInputs.removeAll()
                            }
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 8) {
                        Text(localize("toolbox.cutout.backdrop"))
                            .font(JadeTypography.label)
                        ForEach(backdropChoices, id: \.labelKey) { choice in
                            let selected = store.cutoutBackgroundHex == choice.hex
                            JadePill(localize(choice.labelKey), selected: selected, height: 30, horizontalPadding: 10) {
                                store.cutoutBackgroundHex = choice.hex
                            }
                        }
                        Spacer(minLength: 0)
                    }

                    if store.cutoutInputs.isEmpty {
                        ToolboxDropWell(
                            title: localize("toolbox.cutout.dropHint"),
                            icon: .subjectCutout,
                            isTargeted: isDropTargeted,
                            minHeight: 130
                        )
                    } else {
                        HStack(spacing: 8) {
                            ForEach(store.cutoutInputs.prefix(6)) { entry in
                                JadeTagPill(title: entry.name, icon: .image)
                            }
                            Spacer(minLength: 0)
                        }
                    }

                    HStack(spacing: 10) {
                        Spacer()
                        if store.isRunningCutout { JadeSpinner(size: 16) }
                        JadePill(localize("toolbox.cutout.run"), icon: .subjectCutout, emphasis: .soft, height: 36, horizontalPadding: 14) {
                            Task { _ = await store.runAICutout(saveToDesk: false) }
                        }
                        .disabled(store.isRunningCutout || store.cutoutInputs.isEmpty)

                        JadePill(localize("toolbox.cutout.runAndSave"), icon: .saveToDesk, selected: true, height: 36, horizontalPadding: 14) {
                            Task {
                                let saved = await store.runAICutout(saveToDesk: true)
                                if !saved.isEmpty { bridge.showToast(localize("toolbox.toast.savedToDesk"), false) }
                            }
                        }
                        .disabled(store.isRunningCutout || store.cutoutInputs.isEmpty)
                    }
                }
                .padding(16)
                .jadeSurface(.card, radius: 18, selected: isDropTargeted)
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                        store.cutoutInputs.append(contentsOf: store.loadImageEntries(from: urls))
                    }
                }

                if !store.cutoutResults.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 12)], spacing: 12) {
                        ForEach(store.cutoutResults) { item in
                            VStack(alignment: .leading, spacing: 10) {
                                ZStack {
                                    ToolboxCheckerboardBackground()
                                    if let nsImg = NSImage(data: item.pngData) {
                                        Image(nsImage: nsImg)
                                            .resizable()
                                            .scaledToFit()
                                            .padding(8)
                                    }
                                }
                                .frame(height: 170)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .jadeSurface(.inset, radius: 12)

                                HStack(spacing: 6) {
                                    Text(item.outputFilename)
                                        .font(JadeTypography.captionMedium)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: .small, standAlone: false) {
                                        if let cg = ToolboxImageStudioService.decodeCGImage(from: item.pngData) {
                                            bridge.copyImage(item.pngData, cg)
                                        }
                                    }
                                    JadeIconButton(icon: .pinOnScreen, title: localize("toolbox.action.pinScreen"), size: .small, standAlone: false) {
                                        if let cg = ToolboxImageStudioService.decodeCGImage(from: item.pngData) {
                                            bridge.pinImage(cg)
                                        }
                                    }
                                    JadeIconButton(icon: .export, title: localize("toolbox.action.exportFile"), size: .small, standAlone: false) {
                                        if ToolboxFileDialogHelpers.saveData(item.pngData, defaultFilename: item.outputFilename, allowedType: .png) != nil {
                                            bridge.showToast(localize("toolbox.toast.exported"), false)
                                        }
                                    }
                                }
                            }
                            .padding(12)
                            .jadeSurface(.card, radius: 16)
                        }
                    }
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }
}

// MARK: - 6. Multi-Image Stitcher (Vertical / Horizontal / 2x2 / 3x3 Grid, `TBX-P1-06`)

struct ToolboxStitchWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var isDropTargeted = false

    private let backdropChoices: [(labelKey: String, hex: UInt32?)] = [
        ("toolbox.backdrop.celadon", 0xF4F7F6),
        ("toolbox.backdrop.white", 0xFFFFFF),
        ("toolbox.backdrop.obsidian", 0x101C1A),
        ("toolbox.backdrop.transparent", nil)
    ]

    var body: some View {
        let layoutBinding = Binding<Int>(
            get: { ToolboxStitchLayout.allCases.firstIndex(of: store.stitchLayout) ?? 0 },
            set: { idx in
                if ToolboxStitchLayout.allCases.indices.contains(idx) {
                    store.stitchLayout = ToolboxStitchLayout.allCases[idx]
                    store.regenerateStitchPreview()
                }
            }
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    // Controls & Image Order Column
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            JadePill(localize("toolbox.image.choose"), icon: .image, emphasis: .soft, height: 33, horizontalPadding: 11) {
                                let urls = ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: true)
                                store.stitchEntries.append(contentsOf: store.loadImageEntries(from: urls))
                                store.regenerateStitchPreview()
                            }
                            ToolboxDeskImagePickerButton(
                                title: localize("toolbox.action.pickFromDesk"),
                                emptyTitle: localize("toolbox.desk.emptyImages"),
                                assets: bridge.deskImageAssets()
                            ) { asset in
                                Task {
                                    if let entry = await store.loadImageEntry(from: asset) {
                                        store.stitchEntries.append(entry)
                                        store.regenerateStitchPreview()
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                        }

                        JadeSegmentedControl(
                            titles: ToolboxStitchLayout.allCases.map { localize($0.localizationKey) },
                            selection: layoutBinding,
                            style: .gem,
                            height: 34,
                            fontSize: 13,
                            maxWidth: 340
                        )

                        HStack(spacing: 10) {
                            Text(localize("toolbox.stitch.spacing"))
                                .font(JadeTypography.captionMedium)
                                .foregroundStyle(JadePalette.secondaryInk)
                                .frame(minWidth: 36, alignment: .leading)
                            JadeSlider(
                                label: localize("toolbox.stitch.spacing"),
                                value: $store.stitchSpacing,
                                range: 0...64,
                                step: 4,
                                display: "\(Int(store.stitchSpacing)) px",
                                readoutWidth: 48
                            )
                            .onChange(of: store.stitchSpacing) { _, _ in store.regenerateStitchPreview() }
                        }

                        HStack(spacing: 10) {
                            Text(localize("toolbox.stitch.cornerRadius"))
                                .font(JadeTypography.captionMedium)
                                .foregroundStyle(JadePalette.secondaryInk)
                                .frame(minWidth: 36, alignment: .leading)
                            JadeSlider(
                                label: localize("toolbox.stitch.cornerRadius"),
                                value: $store.stitchCornerRadius,
                                range: 0...40,
                                step: 4,
                                display: "\(Int(store.stitchCornerRadius)) px",
                                readoutWidth: 48
                            )
                            .onChange(of: store.stitchCornerRadius) { _, _ in store.regenerateStitchPreview() }
                        }

                        HStack(spacing: 6) {
                            ForEach(backdropChoices, id: \.labelKey) { choice in
                                JadePill(
                                    localize(choice.labelKey),
                                    selected: store.stitchBackgroundHex == choice.hex,
                                    height: 28,
                                    horizontalPadding: 9
                                ) {
                                    store.stitchBackgroundHex = choice.hex
                                    store.regenerateStitchPreview()
                                }
                            }
                        }

                        if store.stitchEntries.isEmpty {
                            ToolboxDropWell(
                                title: localize("toolbox.stitch.dropHint"),
                                icon: .imageStitch,
                                isTargeted: isDropTargeted,
                                minHeight: 110
                            )
                        } else {
                            VStack(spacing: 6) {
                                ForEach(Array(store.stitchEntries.enumerated()), id: \.element.id) { idx, entry in
                                    HStack(spacing: 6) {
                                        Text("\(idx + 1).")
                                            .font(JadeTypography.micro.monospacedDigit())
                                            .foregroundStyle(JadePalette.muted)
                                        Text(entry.name)
                                            .font(JadeTypography.caption)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                        JadeIconButton(icon: .arrowUp, title: localize("toolbox.action.moveEarlier"), size: .small, standAlone: false) {
                                            store.moveStitchEntry(id: entry.id, offset: -1)
                                        }
                                        .disabled(idx == 0)
                                        JadeIconButton(icon: .arrowDown, title: localize("toolbox.action.moveLater"), size: .small, standAlone: false) {
                                            store.moveStitchEntry(id: entry.id, offset: 1)
                                        }
                                        .disabled(idx == store.stitchEntries.count - 1)
                                        JadeIconButton(icon: .xmark, title: localize("toolbox.action.remove"), size: .small, standAlone: false) {
                                            store.removeStitchEntry(id: entry.id)
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .jadeSurface(.inset, radius: 9)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: 420, alignment: .topLeading)
                    .jadeSurface(.card, radius: 18, selected: isDropTargeted)
                    .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                        ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                            store.stitchEntries.append(contentsOf: store.loadImageEntries(from: urls))
                            store.regenerateStitchPreview()
                        }
                    }

                    // Live Stitched Preview Column
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            JadeSectionHeader(localize("toolbox.stitch.preview"), showsRule: false)
                            Spacer()
                            if store.stitchedPixelWidth > 0 {
                                Text("\(store.stitchedPixelWidth) × \(store.stitchedPixelHeight) px")
                                    .font(JadeTypography.micro.monospacedDigit())
                                    .foregroundStyle(JadePalette.muted)
                            }
                        }

                        ZStack {
                            ToolboxCheckerboardBackground()
                            if let png = store.stitchedPreviewPNG, let nsImg = NSImage(data: png) {
                                Image(nsImage: nsImg)
                                    .resizable()
                                    .scaledToFit()
                                    .padding(12)
                            } else {
                                JadeIcon(name: .imageStitch, size: 36, style: .relief, useSemanticMaterial: true)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 280, maxHeight: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .jadeSurface(.inset, radius: 14)

                        HStack(spacing: 8) {
                            JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 34, horizontalPadding: 11) {
                                if let png = store.stitchedPreviewPNG, let cg = ToolboxImageStudioService.decodeCGImage(from: png) {
                                    bridge.copyImage(png, cg)
                                }
                            }
                            .disabled(store.stitchedPreviewPNG == nil)

                            JadePill(localize("toolbox.action.pinScreen"), icon: .pinOnScreen, emphasis: .soft, height: 34, horizontalPadding: 11) {
                                if let png = store.stitchedPreviewPNG, let cg = ToolboxImageStudioService.decodeCGImage(from: png) {
                                    bridge.pinImage(cg)
                                }
                            }
                            .disabled(store.stitchedPreviewPNG == nil)

                            Spacer()

                            JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .soft, height: 34, horizontalPadding: 12) {
                                guard let png = store.stitchedPreviewPNG else { return }
                                Task {
                                    if await store.publishBinaryAssetToDesk(
                                        data: png,
                                        filename: "WeavePivot-Stitch.png",
                                        fileExtension: "png",
                                        kind: .image,
                                        fingerprintPrefix: "toolbox-stitch",
                                        searchHint: "\(store.stitchedPixelWidth)x\(store.stitchedPixelHeight)"
                                    ) != nil {
                                        bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                                    }
                                }
                            }
                            .disabled(store.stitchedPreviewPNG == nil)

                            JadePill(localize("toolbox.action.exportFile"), icon: .export, selected: true, height: 34, horizontalPadding: 13) {
                                guard let png = store.stitchedPreviewPNG else { return }
                                if ToolboxFileDialogHelpers.saveData(png, defaultFilename: "WeavePivot-Stitch.png", allowedType: .png) != nil {
                                    bridge.showToast(localize("toolbox.toast.exported"), false)
                                }
                            }
                            .disabled(store.stitchedPreviewPNG == nil)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .jadeSurface(.card, radius: 18)
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }
}

struct ToolboxCheckerboardBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { ctx, size in
            let tile: CGFloat = 12
            let light = colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.04)
            let dark = colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.09)
            let cols = Int(ceil(size.width / tile))
            let rows = Int(ceil(size.height / tile))
            for r in 0..<rows {
                for c in 0..<cols {
                    let rect = CGRect(x: CGFloat(c) * tile, y: CGFloat(r) * tile, width: tile, height: tile)
                    ctx.fill(Path(rect), with: .color((r + c).isMultiple(of: 2) ? light : dark))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
