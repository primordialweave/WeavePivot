import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

// MARK: - 5. AI Batch Foreground Cutout (`TBX-P1-05`)

struct ToolboxCutoutWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var isDropTargeted = false
    @State private var showAllInputs = false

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
                            Task { @MainActor in
                                let urls = await ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: true)
                                let loaded = await store.loadImageEntriesAsync(from: urls)
                                store.cutoutInputs.append(contentsOf: loaded)
                            }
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
                            JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 32, horizontalPadding: 10) {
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
                        let maxCollapsed = 6
                        let visibleInputs = showAllInputs ? store.cutoutInputs : Array(store.cutoutInputs.prefix(maxCollapsed))
                        let hiddenCount = max(0, store.cutoutInputs.count - visibleInputs.count)

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 135, maximum: 220), spacing: 8, alignment: .leading)],
                            alignment: .leading,
                            spacing: 8
                        ) {
                            ForEach(visibleInputs) { entry in
                                ToolboxRemovableFileChip(
                                    title: entry.name,
                                    icon: .image,
                                    removeTitle: localize("toolbox.action.remove")
                                ) {
                                    store.cutoutInputs.removeAll { $0.id == entry.id }
                                }
                            }
                            if hiddenCount > 0 {
                                JadePill("+\(hiddenCount)", emphasis: .soft, height: 26, horizontalPadding: 10) {
                                    showAllInputs = true
                                }
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        Spacer()
                        if store.isRunningCutout { JadeSpinner(size: 16) }
                        JadePill(localize("toolbox.cutout.run"), icon: .subjectCutout, emphasis: .soft, height: 36, horizontalPadding: 14) {
                            Task { _ = await store.runAICutout(saveToDesk: false) }
                        }
                        .disabled(store.isRunningCutout || store.cutoutInputs.isEmpty)

                        JadePill(localize("toolbox.cutout.runAndSave"), icon: .saveToDesk, emphasis: .prominent, height: 36, horizontalPadding: 14) {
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
                        Task {
                            let loaded = await store.loadImageEntriesAsync(from: urls)
                            store.cutoutInputs.append(contentsOf: loaded)
                        }
                    }
                }

                if !store.cutoutResults.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 12)], spacing: 12) {
                        ForEach(store.cutoutResults) { item in
                            VStack(alignment: .leading, spacing: 10) {
                                ZStack {
                                    ToolboxCheckerboardBackground()
                                    ToolboxDecodedDataImage(data: item.pngData, cacheKey: item.id) { nsImg in
                                        Image(nsImage: nsImg)
                                            .resizable()
                                            .scaledToFit()
                                            .padding(8)
                                    } placeholder: {
                                        JadeSpinner(size: 16)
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
                                        Task { @MainActor in
                                            switch await ToolboxFileDialogHelpers.saveData(item.pngData, defaultFilename: item.outputFilename, allowedType: .png) {
                                            case .saved:
                                                bridge.showToast(localize("toolbox.toast.exported"), false)
                                            case .cancelled:
                                                break
                                            case .failed(let message):
                                                bridge.showToast(message, true)
                                            }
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
                                Task { @MainActor in
                                    let urls = await ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: true)
                                    let loaded = await store.loadImageEntriesAsync(from: urls)
                                    store.stitchEntries.append(contentsOf: loaded)
                                    store.regenerateStitchPreview()
                                }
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
                            Task {
                                let loaded = await store.loadImageEntriesAsync(from: urls)
                                store.stitchEntries.append(contentsOf: loaded)
                                store.regenerateStitchPreview()
                            }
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
                            ToolboxDecodedDataImage(
                                data: store.stitchedPreviewPNG,
                                cacheKey: store.stitchedPreviewPNG
                            ) { nsImg in
                                Image(nsImage: nsImg)
                                    .resizable()
                                    .scaledToFit()
                                    .padding(12)
                            } placeholder: {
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

                            JadePill(localize("toolbox.action.exportFile"), icon: .export, emphasis: .prominent, height: 34, horizontalPadding: 13) {
                                guard let png = store.stitchedPreviewPNG else { return }
                                Task { @MainActor in
                                    switch await ToolboxFileDialogHelpers.saveData(png, defaultFilename: "WeavePivot-Stitch.png", allowedType: .png) {
                                    case .saved:
                                        bridge.showToast(localize("toolbox.toast.exported"), false)
                                    case .cancelled:
                                        break
                                    case .failed(let message):
                                        bridge.showToast(message, true)
                                    }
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
