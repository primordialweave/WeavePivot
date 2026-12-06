import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

public struct DeskHubView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    @Bindable var store: DeskStore
    let localize: (String) -> String
    let onSendToFlow: (@MainActor (Set<UUID>) -> Void)?
    let matchingFlowsForAssets: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])?
    let onRunFlowForAssets: (@MainActor (UUID, Set<UUID>) -> Void)?
    let onRunRuleSuggestion: (@MainActor (FlowRuleSuggestion) -> Void)?
    let onDisableRuleSuggestions: (@MainActor () -> Void)?
    let onStartCapture: (@MainActor () -> Void)?
    private let onOpenAssetWindow: (@MainActor (WeaveAsset) -> Void)?
    let pluginContextActions: (@MainActor (WeaveAsset) -> [(pluginID: String, descriptor: DeskContextActionDescriptor)])?
    let onExecutePluginContextAction: (@MainActor (String, String, [WeaveAsset]) -> Void)?
    let pluginSuggestions: [PluginContextSuggestion]
    let onExecutePluginSuggestion: (@MainActor (PluginContextSuggestion) -> Void)?

    @State private var isDropTargeted = false
    @State private var pendingRemovalIDs: Set<UUID>?
    @State private var quickPreviewAsset: WeaveAsset?
    @State private var quickLookRequestGeneration: UInt64 = 0
    @State private var copiedAssetID: UUID?
    @State private var isStagePeeking = false
    @State private var focusedBundleFilePath: String?
    @State private var showingBatchMenu = false
    @State private var showingBatchFlowMenu = false
    @State private var searchDebouncer = JadeSearchDebouncer()
    @FocusState private var isListFocused: Bool

    public init(
        store: DeskStore,
        localize: @escaping (String) -> String,
        onSendToFlow: (@MainActor (Set<UUID>) -> Void)? = nil,
        matchingFlowsForAssets: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])? = nil,
        onRunFlowForAssets: (@MainActor (UUID, Set<UUID>) -> Void)? = nil,
        onRunRuleSuggestion: (@MainActor (FlowRuleSuggestion) -> Void)? = nil,
        onDisableRuleSuggestions: (@MainActor () -> Void)? = nil,
        onStartCapture: (@MainActor () -> Void)? = nil,
        onOpenAssetWindow: (@MainActor (WeaveAsset) -> Void)? = nil,
        pluginContextActions: (@MainActor (WeaveAsset) -> [(pluginID: String, descriptor: DeskContextActionDescriptor)])? = nil,
        onExecutePluginContextAction: (@MainActor (String, String, [WeaveAsset]) -> Void)? = nil,
        pluginSuggestions: [PluginContextSuggestion] = [],
        onExecutePluginSuggestion: (@MainActor (PluginContextSuggestion) -> Void)? = nil
    ) {
        self.store = store
        self.localize = localize
        self.onSendToFlow = onSendToFlow
        self.matchingFlowsForAssets = matchingFlowsForAssets
        self.onRunFlowForAssets = onRunFlowForAssets
        self.onRunRuleSuggestion = onRunRuleSuggestion
        self.onDisableRuleSuggestions = onDisableRuleSuggestions
        self.onStartCapture = onStartCapture
        self.onOpenAssetWindow = onOpenAssetWindow
        self.pluginContextActions = pluginContextActions
        self.onExecutePluginContextAction = onExecutePluginContextAction
        self.pluginSuggestions = pluginSuggestions
        self.onExecutePluginSuggestion = onExecutePluginSuggestion
    }

    private var displayedItems: [WeaveAsset] {
        store.isSortReversed ? Array(store.items.reversed()) : store.items
    }

    private var inspectedAsset: WeaveAsset? {
        if let anchor = store.selection.anchorID,
           let anchored = displayedItems.first(where: { $0.id == anchor }) {
            return anchored
        }
        if let selectedFirst = displayedItems.first(where: { store.selection.selectedIDs.contains($0.id) }) {
            return selectedFirst
        }
        return displayedItems.first
    }

    private var selectedVisibleCount: Int {
        displayedItems.filter { store.selection.selectedIDs.contains($0.id) }.count
    }

    private var filterOptions: [(kind: AssetKind?, title: String)] {
        [
            (nil, localize("clipboard.filter.all")),
            (.image, localize("clipboard.filter.image")),
            (.text, localize("clipboard.filter.text")),
            (.file, localize("clipboard.filter.file")),
            (.link, localize("clipboard.filter.link"))
        ]
    }

    private var activeFilterTitle: String {
        filterOptions.first(where: { $0.kind == store.selectedKind })?.title
            ?? localize("clipboard.filter.all")
    }

    public var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 10) {
                ruleSuggestionBanner
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -6))
                taskListSection

                HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                    showcaseCard
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    detailCard
                        .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                        .frame(maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                batchBar
            }
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 2)
        .foregroundStyle(JadePalette.ink)
        .onChange(of: store.searchText) { _, query in
            if query.isEmpty {
                searchDebouncer.flushImmediately(query, onCommit: updateSearch)
            } else {
                searchDebouncer.submit(query, onCommit: updateSearch)
            }
        }
        .onDisappear {
            searchDebouncer.cancel()
            quickLookRequestGeneration &+= 1
        }
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: store.selection.selectedIDs.count)
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: store.activeRuleSuggestion?.id)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
        .overlay {
            dropTargetOverlay
        }
        .sheet(isPresented: removalSheetPresented) {
            removalConfirmationSheet
        }
        .sheet(item: $quickPreviewAsset) { asset in
            quickPreviewSheet(for: asset)
        }
        .onKeyPress(.escape) {
            if quickPreviewAsset != nil {
                quickPreviewAsset = nil
                return .handled
            }
            quickLookRequestGeneration &+= 1
            guard !store.selection.selectedIDs.isEmpty else { return .ignored }
            store.selection.clear()
            return .handled
        }
        .onKeyPress(.space) {
            if quickPreviewAsset != nil {
                quickPreviewAsset = nil
                return .handled
            }
            guard let target = inspectedAsset else { return .ignored }
            openQuickLook(for: target)
            return .handled
        }
        .jadeSpacebarQuickLook(isEnabled: canTriggerSpacebarQuickLook) {
            guard let target = inspectedAsset else { return }
            openQuickLook(for: target)
        }
        .onChange(of: inspectedAsset?.id, initial: true) { _, _ in
            if let asset = inspectedAsset {
                store.ensureThumbnail(for: asset)
            }
        }
        .onKeyPress(.delete) {
            guard !store.selection.selectedIDs.isEmpty else { return .ignored }
            pendingRemovalIDs = store.selection.selectedIDs
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "aA")) { press in
            guard press.modifiers.contains(.command), !displayedItems.isEmpty else { return .ignored }
            store.selection.selectAll(displayedItems.map(\.id))
            return .handled
        }
        .task {
            await store.reload()
        }
    }

    // MARK: - Left Card: Showcase (Unified Desk Canvas)

    private var showcaseCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            showcaseToolbar

            ZStack {
                if displayedItems.isEmpty {
                    emptyWorkspace
                        .transition(reduceMotion ? .identity : .opacity)
                } else if store.viewMode == .grid {
                    galleryGridWorkspace
                        .transition(reduceMotion ? .identity : .opacity)
                } else {
                    assetList
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: store.viewMode)
            .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: store.isSortReversed)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    private var showcaseToolbar: some View {
        HStack(spacing: 8) {
            JadeDropdown(
                label: localize("clipboard.filter.all"),
                value: Binding(
                    get: { activeFilterTitle },
                    set: { selectedTitle in
                        let nextKind = filterOptions.first(where: { $0.title == selectedTitle })?.kind
                        Task { await store.setFilter(kind: nextKind) }
                    }
                ),
                options: filterOptions.map(\.title),
                height: 38,
                radius: 19,
                fontSize: 15,
                fixedWidth: 132
            )

            JadeIconGroup {
                JadeIconButton(icon: .plus, title: localize("desk.action.import"), size: 35, standAlone: false) {
                    presentImportPanel()
                }
                JadeIconButton(icon: .clipboard, title: localize("desk.action.pasteToDesk"), size: 35, standAlone: false) {
                    pasteIntoDesk()
                }
                if let onStartCapture {
                    JadeIconButton(icon: .capture, title: localize("shortcut.action.captureRegion"), size: 35, standAlone: false) {
                        onStartCapture()
                    }
                }
            }

            Spacer(minLength: 0)

            JadeIconGroup {
                JadeIconButton(
                    icon: .list,
                    title: localize("desk.view.list"),
                    selected: store.viewMode == .list,
                    size: 35,
                    standAlone: false
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                        store.viewMode = .list
                    }
                }
                JadeIconButton(
                    icon: .grid,
                    title: localize("desk.view.grid"),
                    selected: store.viewMode == .grid,
                    size: 35,
                    standAlone: false
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                        store.viewMode = .grid
                    }
                }
            }

            JadeIconButton(
                icon: .sortOrder,
                title: localize("desk.action.sortReverse"),
                selected: store.isSortReversed,
                size: 38
            ) {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    store.isSortReversed.toggle()
                }
            }
        }
    }

    private var assetList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(displayedItems) { asset in
                        deskShowcaseRow(asset)
                            .id(asset.id)
                            .onAppear { store.ensureThumbnail(for: asset) }
                            .onDrag { store.dragItemProvider(for: asset) }
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.hidden)
            .accessibilityLabel(localize("island.action.desk"))
            .onChange(of: store.selection.anchorID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .focusable()
        .focused($isListFocused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { moveListSelection(by: -1) }
        .onKeyPress(.downArrow) { moveListSelection(by: 1) }
    }

    private func deskShowcaseRow(_ asset: WeaveAsset) -> some View {
        let model = makeTileModel(for: asset)
        let isFocused = inspectedAsset?.id == asset.id
        let isChecked = store.selection.selectedIDs.contains(asset.id)

        return HStack(spacing: 8) {
            Button {
                store.selection.toggle(asset.id)
                isListFocused = true
            } label: {
                JadeCheckBadge(selected: isChecked, size: 24, unselectedShape: .roundedSquare)
                    .frame(width: 30, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .accessibilityLabel(model.visibleTitle(isPeeking: false))
            .accessibilityAddTraits(isChecked ? .isSelected : [])

            Button {
                handleStreamRowClick(asset)
                isListFocused = true
            } label: {
                HStack(spacing: 12) {
                    rowThumbnail(asset, model: model)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.visibleTitle(isPeeking: false))
                            .font(JadeTypography.cardTitle)
                            .foregroundStyle(JadePalette.ink)
                            .lineLimit(1)
                        Text(rowDetail(asset, model: model))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isFocused ? .isSelected : [])
            .simultaneousGesture(TapGesture(count: 2).onEnded { openQuickLook(for: asset) })

            Button {
                Task { await store.togglePin(asset) }
            } label: {
                JadeIcon(
                    name: asset.isPinned ? .pinFilled : .pin,
                    size: 22,
                    style: asset.isPinned ? .relief : .duoJade,
                    material: asset.isPinned ? .cinnabarRed : nil
                )
                .frame(width: 32, height: 34)
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .jadeTooltip(
                localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"),
                icon: asset.isPinned ? .pinFilled : .pin
            )
            .accessibilityLabel(localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"))
        }
        .padding(.horizontal, 12)
        .frame(height: 78)
        .jadeSurface(.card, radius: 16, selected: isFocused)
        .jadeHoverTrigger()
        .jadeContextMenu { assetMenuEntries(asset) }
    }

    private var galleryGridWorkspace: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3),
                    spacing: 10
                ) {
                    ForEach(displayedItems) { asset in
                        deskGridTile(asset)
                            .id(asset.id)
                            .onAppear { store.ensureThumbnail(for: asset) }
                            .onDrag { store.dragItemProvider(for: asset) }
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.hidden)
            .accessibilityLabel(localize("island.action.desk"))
            .onChange(of: store.selection.anchorID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .focusable()
        .focused($isListFocused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { moveListSelection(by: -1) }
        .onKeyPress(.rightArrow) { moveListSelection(by: 1) }
        .onKeyPress(.upArrow) { moveListSelection(by: -3) }
        .onKeyPress(.downArrow) { moveListSelection(by: 3) }
    }

    private func deskGridTile(_ asset: WeaveAsset) -> some View {
        let model = makeTileModel(for: asset)
        let isFocused = inspectedAsset?.id == asset.id
        let isChecked = store.selection.selectedIDs.contains(asset.id)

        return Button {
            handleGridSelect(asset)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    previewSurface(for: asset, model: model, height: 118, interactive: false)
                    Button {
                        store.selection.toggle(asset.id)
                        isListFocused = true
                    } label: {
                        JadeCheckBadge(selected: isChecked, size: 22, unselectedShape: .roundedSquare)
                            .padding(7)
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.90))
                    .accessibilityLabel(model.visibleTitle(isPeeking: false))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(model.visibleTitle(isPeeking: false))
                        .font(JadeTypography.control)
                        .foregroundStyle(JadePalette.ink)
                        .lineLimit(1)
                    Text(model.visibleMetadata(isPeeking: false))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .padding(.horizontal, 3)
            }
            .padding(10)
            .jadeSurface(.card, radius: 16, selected: isFocused)
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .jadeHoverTrigger()
        .accessibilityAddTraits(isFocused ? .isSelected : [])
        .simultaneousGesture(TapGesture(count: 2).onEnded { openQuickLook(for: asset) })
        .jadeContextMenu { assetMenuEntries(asset) }
    }

    @ViewBuilder
    private func rowThumbnail(_ asset: WeaveAsset, model: AssetTileModel) -> some View {
        if let thumb = store.thumbnails[asset.id] {
            if store.mistEnabled {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(JadePalette.recessedWell)
                    JadeIcon(name: .mistVeil, size: 24, style: .relief)
                }
                .frame(width: 78, height: 54)
            } else {
                let isVideo = jadeIcon(for: asset) == .video
                let isDocumentCrop = asset.kind == .file && !isVideo && jadeIcon(for: asset) != .image
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 78, height: 54, alignment: isDocumentCrop ? .top : .center)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay {
                        if isVideo {
                            JadeVideoPlayBadge(diameter: 22)
                        }
                    }
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.65), lineWidth: 0.8) }
                    .accessibilityHidden(true)
            }
        } else if asset.kind == .file {
            if let ext = resolvedExtensionBadge(for: asset), ext == "ZIP" {
                JadeArchiveBadge(width: 50, height: 54)
            } else {
                let resolved = jadeIcon(for: asset)
                if resolved != .document {
                    JadeGlyph(resolved, size: 52)
                } else if let icon = resolvedFileIcon(for: asset) {
                    Image(nsImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 48, height: 48)
                } else {
                    JadeGlyph(resolved, size: 52)
                }
            }
        } else {
            JadeGlyph(jadeIcon(for: asset), size: 52)
        }
    }

    // MARK: - Right Card: Detail Inspector (`26.4%` Unified Width)

    private var detailCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let asset = inspectedAsset {
                let model = makeTileModel(for: asset)
                let copied = copiedAssetID == asset.id
                let revealURL = store.resolveExternalFileURL(for: asset)

                HStack(spacing: 6) {
                    JadeGlyph(jadeIcon(for: asset), size: 38)
                    Text(kindTitle(for: asset.kind))
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    Spacer(minLength: 4)
                    JadePill(
                        localize("detail.action.openWindow"),
                        icon: .openExternal,
                        height: 34,
                        horizontalPadding: 9
                    ) {
                        guard !store.mistEnabled else { return }
                        if let onOpenAssetWindow {
                            onOpenAssetWindow(asset)
                        } else {
                            quickLookRequestGeneration &+= 1
                            store.ensureThumbnail(for: asset)
                            quickPreviewAsset = asset
                        }
                    }
                    .disabled(store.mistEnabled)
                }

                let isInspectorMasked = store.mistEnabled && !isStagePeeking

                inspectorArtifactPreview(for: asset, model: model, height: 158, isPeeking: isStagePeeking)
                    .onHover { isStagePeeking = $0 }
                    .task(id: "\(asset.id.uuidString)|\(isInspectorMasked)") {
                        guard !isInspectorMasked else { return }
                        if asset.isMultiFileBundle {
                            store.ensureBundleThumbnails(for: asset, limit: 12)
                        } else {
                            store.ensureThumbnail(for: asset)
                        }
                    }

                if !isInspectorMasked && asset.isMultiFileBundle {
                    JadeBundleFileListView(
                        paths: asset.allExternalFilePaths,
                        thumbnails: store.filePathThumbnails,
                        focusedPath: focusedBundleFilePath,
                        moreOverflowText: { remaining in
                            String(format: localize("clipboard.fileBundle.more"), remaining)
                        },
                        quickLookTitle: localize("desk.action.preview"),
                        onToggleFocus: { path in
                            focusedBundleFilePath = (focusedBundleFilePath == path) ? nil : path
                        },
                        onQuickLookIndex: { index in
                            _ = store.previewBundleFileWithQuickLook(asset, fileIndex: index)
                        }
                    )
                }

                JadeSectionHeader(localize("detail.section.info"), showsRule: true)
                    .padding(.top, 2)

                let sourceInfo = SourceAppMetadataResolver.shared.resolve(
                    bundleID: asset.sourceBundleID,
                    fallbackName: localize("desk.preview.managedCopy")
                )
                VStack(spacing: 0) {
                    JadeDetailRow(
                        title: localize("detail.field.name"),
                        value: model.visibleTitle(isPeeking: isStagePeeking),
                        jadeIcon: .document
                    )
                    JadeDetailRow(title: localize("detail.field.type"), value: kindTitle(for: asset.kind), jadeIcon: .tag)
                    JadeDetailRow(
                        title: localize("detail.field.size"),
                        value: isInspectorMasked ? MistShieldMask.fixedPlaceholder : WeaveAssetFormatting.formattedByteCount(asset.byteCount),
                        jadeIcon: .fileSize
                    )
                    JadeDetailRow(title: localize("detail.field.time"), value: WeaveAssetFormatting.relativeTimeLabel(for: asset.updatedAt, localize: localize), jadeIcon: .clock)
                    JadeDetailRow(
                        title: localize("detail.field.source"),
                        value: isInspectorMasked
                            ? MistShieldMask.fixedPlaceholder
                            : (model.isExternalReference ? localize("desk.preview.externalRef") : sourceInfo.displayName),
                        jadeIcon: .sourceApp,
                        valueImage: (isInspectorMasked || model.isExternalReference) ? nil : sourceInfo.icon
                    )
                }

                Spacer(minLength: 4)

                // Unified 5-tile icon-only carved jade inspector action dock (hover shows JadeTooltip)
                HStack(spacing: 4) {
                    JadeCaptionAction(
                        icon: copied ? .check : .copy,
                        title: localize(copied ? "clipboard.copied" : "capture.action.copy"),
                        height: 42,
                        selected: copied,
                        showsTitle: false
                    ) {
                        copyAsset(asset)
                    }

                    JadeCaptionAction(
                        icon: asset.isPinned ? .pinFilled : .pin,
                        title: localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"),
                        height: 42,
                        selected: asset.isPinned,
                        showsTitle: false
                    ) {
                        Task { await store.togglePin(asset) }
                    }

                    if let onSendToFlow {
                        JadeCaptionAction(
                            icon: .flow,
                            title: localize("flow.sidebar.title"),
                            height: 42,
                            showsTitle: false
                        ) {
                            onSendToFlow([asset.id])
                        }
                    } else if let revealURL {
                        JadeCaptionAction(
                            icon: .folderOpen,
                            title: localize("desk.preview.revealInFinder"),
                            height: 42,
                            showsTitle: false
                        ) {
                            NSWorkspace.shared.activateFileViewerSelecting([revealURL])
                        }
                    } else {
                        JadeCaptionAction(
                            icon: .export,
                            title: localize("desk.action.export"),
                            height: 42,
                            showsTitle: false
                        ) {
                            store.selection.selectSingle(asset.id)
                            presentExportDestinationPanel()
                        }
                    }

                    JadeCaptionAction(
                        icon: .trash,
                        title: localize("component.asset.removeReference"),
                        height: 42,
                        showsTitle: false
                    ) {
                        pendingRemovalIDs = [asset.id]
                    }

                    JadeCaptionAction(
                        icon: .eye,
                        title: localize("desk.action.preview"),
                        height: 42,
                        showsTitle: false
                    ) {
                        openQuickLook(for: asset)
                    }
                }
                .padding(4)
                .jadeSurface(.inset, radius: 13)
            } else {
                VStack(spacing: 10) {
                    JadeIcon(name: .desk, size: 36, style: .relief)
                    Text(localize("desk.preview.noSelection"))
                        .font(JadeTypography.sectionHeader)
                        .foregroundStyle(JadePalette.muted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: inspectedAsset?.id)
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isStagePeeking)
        .onChange(of: inspectedAsset?.id) { _, _ in
            focusedBundleFilePath = nil
        }
        .onChange(of: store.mistEnabled) { _, enabled in
            if enabled {
                focusedBundleFilePath = nil
            }
        }
    }

    @ViewBuilder
    private func inspectorArtifactPreview(for asset: WeaveAsset, model: AssetTileModel, height: CGFloat, isPeeking: Bool) -> some View {
        let isMasked = store.mistEnabled && !isPeeking
        let rawBody = asset.defaultSearchableText.isEmpty ? model.title : asset.defaultSearchableText
        let paths = asset.allExternalFilePaths
        let activeFocusedPath = (!isMasked && asset.isMultiFileBundle) ? focusedBundleFilePath : nil
        JadeInspectorArtifactPreviewCard(
            asset: asset,
            height: height,
            thumbnail: isMasked ? nil : store.thumbnails[asset.id],
            bundleThumbnails: isMasked ? [:] : store.filePathThumbnails,
            focusedBundlePath: activeFocusedPath,
            isMasked: isMasked,
            displayTitle: model.visibleTitle(isPeeking: isPeeking),
            displayBody: isMasked ? MistShieldMask.fixedPlaceholder : rawBody,
            fileFallbackIcon: jadeIcon(for: asset),
            missingSourceBadgeText: localize("component.asset.missingSource"),
            relocateActionTitle: localize("component.asset.relocate"),
            onRelocate: { store.presentRelocatePanel(for: asset) },
            onOpenURL: { url in
                guard AssetContextDetector.isAllowedExternalWebURL(url) else { return }
                NSWorkspace.shared.open(url)
            },
            onClearFocusedBundlePath: { focusedBundleFilePath = nil },
            onQuickLookBundlePath: { path in
                let idx = paths.firstIndex(of: path) ?? 0
                _ = store.previewBundleFileWithQuickLook(asset, fileIndex: idx)
            }
        )
    }

    @ViewBuilder
    private func previewSurface(for asset: WeaveAsset, model: AssetTileModel, height: CGFloat, interactive: Bool) -> some View {
        let isMasked = store.mistEnabled && !(interactive && isStagePeeking)
        if asset.sourceAvailability == .missingExternalFile {
            VStack(spacing: 10) {
                StatusBadge(kind: .missingSource, text: localize("component.asset.missingSource"))
                if interactive {
                    JadePill(localize("component.asset.relocate"), icon: .locateFile, selected: true, height: 34) {
                        store.presentRelocatePanel(for: asset)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)
        } else if let thumb = store.thumbnails[asset.id] {
            if isMasked {
                ZStack {
                    JadeIcon(name: .mistVeil, size: 34, style: .relief)
                }
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .jadeSurface(.inset, radius: 13)
            } else {
                let isVideo = jadeIcon(for: asset) == .video
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay {
                        if isVideo {
                            JadeVideoPlayBadge(diameter: 30)
                        }
                    }
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.68), lineWidth: 0.9) }
                    .accessibilityLabel(model.visibleTitle(isPeeking: interactive && isStagePeeking))
            }
        } else if asset.kind == .file {
            VStack(spacing: 7) {
                if let ext = resolvedExtensionBadge(for: asset), ext == "ZIP" {
                    JadeArchiveBadge(width: 48, height: 52)
                } else {
                    let resolved = jadeIcon(for: asset)
                    if resolved != .document {
                        JadeGlyph(resolved, size: 48)
                    } else if let icon = resolvedFileIcon(for: asset) {
                        Image(nsImage: icon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 48, height: 48)
                    } else {
                        JadeGlyph(resolved, size: 48)
                    }
                }
                Text(model.visibleTitle(isPeeking: interactive && isStagePeeking))
                    .font(JadeTypography.control)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if interactive,
                       case .inlineText(let rawText) = asset.payloadLocation,
                       !isMasked,
                       let hint = AssetContextDetector.detect(in: rawText) {
                        switch hint {
                        case .hexColor(let hex, let rgba):
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(rgba.swiftUIColor)
                                    .frame(width: 26, height: 26)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.75), lineWidth: 1)
                                    }
                                Text(hex)
                                    .font(JadeTypography.code.weight(.semibold))
                                    .foregroundStyle(JadePalette.ink)
                            }
                        case .webURL(let url):
                            JadePill(url.host ?? url.absoluteString, icon: .openExternal, emphasis: .soft, height: 30, horizontalPadding: 10) {
                                NSWorkspace.shared.open(url)
                            }
                        case .prettyJSON:
                            EmptyView()
                        }
                    }

                    Text(model.visibleSummary(isPeeking: interactive && isStagePeeking))
                        .font(asset.kind == .text ? JadeTypography.code : JadeTypography.body)
                        .foregroundStyle(JadePalette.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(11)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)
        }
    }

    // MARK: - Retained Bottom Floating Liquid-Glass Batch Toolbar

    private var batchBar: some View {
        let count = selectedVisibleCount
        let hasSelection = count > 0
        return JadeFloatingBar(radius: 23, height: 60, horizontalPadding: 18) {
            HStack(spacing: 14) {
                HStack(spacing: 10) {
                    JadeCheckBadge(selected: hasSelection, size: 28)
                    HStack(spacing: 4) {
                        Text("\(count)")
                            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(count)))
                        Text(localize("desk.selection.count"))
                    }
                    .font(.system(size: 16.5, weight: .medium))
                    .foregroundStyle(JadePalette.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                }
                .frame(minWidth: 144, alignment: .leading)

                JadeDivider(orientation: .vertical)
                    .frame(height: 30)

                DeskBatchActionButton(
                    title: localize("capture.action.copy"),
                    icon: .copy,
                    disabled: inspectedAsset == nil
                ) {
                    if let target = inspectedAsset { copyAsset(target) }
                }

                DeskBatchActionButton(
                    title: localize("desk.action.export"),
                    icon: .export,
                    disabled: !hasSelection
                ) {
                    presentExportDestinationPanel()
                }

                if let onSendToFlow {
                    let selectedAssets = displayedItems.filter { store.selection.selectedIDs.contains($0.id) }
                    let matchingFlows = store.mistEnabled ? [] : (matchingFlowsForAssets?(selectedAssets) ?? [])
                    DeskBatchActionButton(
                        title: localize("desk.batch.sendToFlow"),
                        icon: .flow,
                        disabled: !hasSelection
                    ) {
                        if !matchingFlows.isEmpty, onRunFlowForAssets != nil {
                            showingBatchFlowMenu.toggle()
                        } else {
                            onSendToFlow(store.selection.selectedIDs)
                        }
                    }
                    .jadePopover(isPresented: $showingBatchFlowMenu, edge: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(matchingFlows.prefix(6)) { flow in
                                JadeSelectableRow(
                                    flow.name,
                                    selected: false,
                                    height: 30,
                                    radius: 9,
                                    action: {
                                        showingBatchFlowMenu = false
                                        onRunFlowForAssets?(flow.id, store.selection.selectedIDs)
                                    },
                                    leading: {
                                        JadeIcon(
                                            name: JadeIconName.resolve(flow.iconName, fallback: .flow),
                                            size: 15,
                                            style: .duoJade
                                        )
                                    }
                                )
                            }
                            JadeDivider(opacity: 0.2)
                                .padding(.vertical, 3)
                            JadeSelectableRow(
                                localize("flow.action.openInStudio"),
                                selected: false,
                                height: 30,
                                radius: 9,
                                action: {
                                    showingBatchFlowMenu = false
                                    onSendToFlow(store.selection.selectedIDs)
                                },
                                leading: { JadeIcon(name: .openExternal, size: 14, style: .engraved, monochromeColor: JadePalette.secondaryInk) }
                            )
                        }
                        .padding(6)
                        .frame(minWidth: 180, alignment: .leading)
                    }
                }

                DeskBatchActionButton(
                    title: localize("component.asset.removeReference"),
                    icon: .trash,
                    disabled: !hasSelection
                ) {
                    pendingRemovalIDs = store.selection.selectedIDs
                }

                Button {
                    showingBatchMenu.toggle()
                } label: {
                    JadeIcon(name: .more, size: 22, style: .relief, active: showingBatchMenu)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(JadePressableStyle(scale: 0.92))
                .jadeTooltip(localize("component.action.more"), icon: .more)
                .accessibilityLabel(localize("component.action.more"))
                .jadePopover(isPresented: $showingBatchMenu, edge: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        JadeSelectableRow(
                            localize("clipboard.filter.all"),
                            selected: false,
                            height: 30,
                            radius: 9,
                            action: {
                                store.selection.selectAll(displayedItems.map(\.id))
                                showingBatchMenu = false
                            },
                            leading: { JadeIcon(name: .checkCircle, size: 15, style: .duoJade) }
                        )
                        .disabled(displayedItems.isEmpty)

                        JadeSelectableRow(
                            localize("component.action.cancel"),
                            selected: false,
                            height: 30,
                            radius: 9,
                            action: {
                                store.selection.clear()
                                showingBatchMenu = false
                            },
                            leading: { JadeIcon(name: .xmark, size: 14, style: .engraved, monochromeColor: JadePalette.secondaryInk) }
                        )
                        .disabled(store.selection.selectedIDs.isEmpty)

                        if let anchor = inspectedAsset,
                           let actions = pluginContextActions?(anchor),
                           !actions.isEmpty {
                            JadeDivider(opacity: 0.2)
                                .padding(.vertical, 3)
                            let selectedAssets = displayedItems.filter { store.selection.selectedIDs.contains($0.id) }
                            let targetAssets = selectedAssets.isEmpty ? [anchor] : selectedAssets
                            ForEach(actions, id: \.descriptor.id) { entry in
                                JadeSelectableRow(
                                    localize(entry.descriptor.titleKey),
                                    selected: false,
                                    height: 30,
                                    radius: 9,
                                    action: {
                                        showingBatchMenu = false
                                        onExecutePluginContextAction?(entry.pluginID, entry.descriptor.id, targetAssets)
                                    },
                                    leading: {
                                        JadeIcon(
                                            name: JadeIconName.resolve(entry.descriptor.iconSystemName, fallback: .plugins),
                                            size: 15,
                                            style: .duoJade
                                        )
                                    }
                                )
                            }
                        }
                    }
                    .padding(6)
                    .frame(minWidth: 146, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Empty State, Banners, Sheets & Helpers

    @ViewBuilder
    private var emptyWorkspace: some View {
        let isFiltered = store.selectedKind != nil || !store.searchText.isEmpty
        VStack(spacing: 10) {
            JadeIcon(name: isFiltered ? .search : .desk, size: 38, style: .relief)
            Text(localize(isFiltered ? "component.results.none" : "desk.empty.title"))
                .font(JadeTypography.sectionHeader)
                .foregroundStyle(JadePalette.secondaryInk)
            if isFiltered {
                Text(localize("component.results.tryAnotherSearch"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
            }
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var ruleSuggestionBanner: some View {
        if let suggestion = store.activeRuleSuggestion {
            HStack(spacing: 10) {
                StatusBadge(kind: .info, text: localize(suggestion.titleKey))
                Spacer()
                JadePill(localize(suggestion.actionTitleKey), icon: .play, selected: true, height: 32, horizontalPadding: 12) {
                    onRunRuleSuggestion?(suggestion)
                }
                JadePill(localize("auto.rule.action.mute"), emphasis: .regular, height: 32, horizontalPadding: 11) {
                    onDisableRuleSuggestions?()
                }
                JadeIconButton(icon: .xmark, title: localize("component.action.cancel"), size: 28) {
                    store.dismissRuleSuggestion()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .jadeSurface(.card, radius: 14)
            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        } else if !store.mistEnabled, let pluginSuggestion = pluginSuggestions.first {
            HStack(spacing: 10) {
                JadeIcon(
                    name: JadeIconName.resolve(pluginSuggestion.iconName, fallback: .lightbulbHint),
                    size: 18,
                    style: .relief,
                    useSemanticMaterial: true
                )
                Text(localize(pluginSuggestion.title))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Spacer()
                JadePill(localize(pluginSuggestion.actionTitle), icon: .play, selected: true, height: 30, horizontalPadding: 11) {
                    onExecutePluginSuggestion?(pluginSuggestion)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .jadeSurface(.card, radius: 14)
            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var taskListSection: some View {
        if !store.visibleTaskRecords.isEmpty {
            VStack(spacing: 6) {
                ForEach(store.visibleTaskRecords) { record in
                    TaskProgressRow(
                        model: TaskProgressDisplayModel(record: record, title: localize("desk.task.export")),
                        statusText: localize(taskStatusKey(for: record.state)),
                        cancelTitle: localize("component.action.cancel"),
                        retryTitle: localize("component.action.retry"),
                        onCancel: { Task { await store.cancelTask(id: record.id) } }
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var dropTargetOverlay: some View {
        if isDropTargeted {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            shape
                .fill(accentMaterial.spec.body.opacity(0.08))
                .overlay(
                    shape.strokeBorder(
                        accentMaterial.spec.body,
                        style: StrokeStyle(lineWidth: 2, dash: [8, 6])
                    )
                )
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    private var removalSheetPresented: Binding<Bool> {
        Binding(
            get: { pendingRemovalIDs != nil },
            set: { if !$0 { pendingRemovalIDs = nil } }
        )
    }

    private var removalConfirmationSheet: some View {
        ConfirmSheet(
            model: ConfirmSheetModel(
                title: localize("desk.remove.confirmTitle"),
                scopeSummary: localize("desk.remove.confirmScope"),
                externalFilesNotice: localize("component.confirm.externalSafe"),
                confirmTitle: localize("component.asset.removeReference"),
                cancelTitle: localize("component.action.cancel")
            ),
            onCancel: { pendingRemovalIDs = nil },
            onConfirm: {
                let ids = pendingRemovalIDs ?? []
                pendingRemovalIDs = nil
                Task { await store.removeAssets(ids: ids) }
            }
        )
    }

    private func quickPreviewSheet(for asset: WeaveAsset) -> some View {
        let model = makeTileModel(for: asset)
        let revealURL = store.resolveExternalFileURL(for: asset)
        return JadeSheetContainer(
            title: model.visibleTitle(isPeeking: false),
            icon: jadeIcon(for: asset),
            minWidth: 500,
            headerTrailing: {
                JadeTagPill(title: localize(model.isExternalReference ? "desk.preview.externalRef" : "desk.preview.managedCopy"))
            }
        ) {
            inspectorArtifactPreview(for: asset, model: model, height: 240, isPeeking: false)
        } footer: {
            Text(model.visibleMetadata(isPeeking: false))
                .font(JadeTypography.caption.monospacedDigit())
                .foregroundStyle(JadePalette.muted)
            Spacer()
            if let revealURL {
                JadePill(localize("desk.preview.revealInFinder"), icon: .folderOpen, emphasis: .soft, height: 34) {
                    NSWorkspace.shared.activateFileViewerSelecting([revealURL])
                }
            }
            JadePill(localize("component.action.confirm"), selected: true, height: 34) {
                quickPreviewAsset = nil
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    @JadeMenuBuilder
    private func assetMenuEntries(_ asset: WeaveAsset) -> [JadeMenuEntry] {
        JadeMenuEntry.item(localize("capture.action.copy"), icon: .copy) {
            copyAsset(asset)
        }
        JadeMenuEntry.item(localize("desk.action.preview"), icon: .eye) {
            openQuickLook(for: asset)
        }
        if let url = store.resolveExternalFileURL(for: asset) {
            JadeMenuEntry.item(localize("desk.preview.revealInFinder"), icon: .folderOpen) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
        if let onSendToFlow {
            let matchingFlows = store.mistEnabled ? [] : (matchingFlowsForAssets?([asset]) ?? [])
            if !matchingFlows.isEmpty, let onRunFlowForAssets {
                JadeMenuEntry.submenu(
                    localize("desk.batch.sendToFlow"),
                    icon: .flow,
                    items: matchingFlows.prefix(6).map { flow in
                        JadeMenuEntry.item(
                            flow.name,
                            id: "desk.flow.run.\(flow.id.uuidString)",
                            icon: JadeIconName.resolve(flow.iconName, fallback: .flow)
                        ) {
                            onRunFlowForAssets(flow.id, [asset.id])
                        }
                    } + [
                        JadeMenuEntry.divider(id: "desk.flow.div.\(asset.id)"),
                        JadeMenuEntry.item(
                            localize("flow.action.openInStudio"),
                            id: "desk.flow.open.\(asset.id)",
                            icon: .openExternal
                        ) {
                            onSendToFlow([asset.id])
                        }
                    ]
                )
            } else {
                JadeMenuEntry.item(localize("desk.batch.sendToFlow"), icon: .flow) {
                    onSendToFlow([asset.id])
                }
            }
        }
        if let dynamicActions = pluginContextActions?(asset), !dynamicActions.isEmpty {
            JadeMenuEntry.divider(id: "desk.ctx.plugin.\(asset.id)")
            for entry in dynamicActions {
                let icon = JadeIconName.resolve(entry.descriptor.iconSystemName, fallback: .plugins)
                JadeMenuEntry.item(
                    localize(entry.descriptor.titleKey),
                    id: "desk.plugin.\(entry.pluginID).\(entry.descriptor.id)",
                    icon: icon
                ) {
                    onExecutePluginContextAction?(entry.pluginID, entry.descriptor.id, [asset])
                }
            }
        }
        JadeMenuEntry.divider(id: "desk.ctx.1.\(asset.id)")
        JadeMenuEntry.item(
            localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"),
            icon: asset.isPinned ? .pinFilled : .pin
        ) {
            Task { await store.togglePin(asset) }
        }
        JadeMenuEntry.divider(id: "desk.ctx.2.\(asset.id)")
        JadeMenuEntry.item(localize("component.asset.removeReference"), icon: .trash, role: .destructive) {
            pendingRemovalIDs = [asset.id]
        }
    }

    private func updateSearch(_ query: String) {
        Task { await store.updateSearch(query) }
    }

    private func moveListSelection(by offset: Int) -> KeyPress.Result {
        guard let asset = inspectedAsset,
              let index = displayedItems.firstIndex(where: { $0.id == asset.id }) else {
            return .ignored
        }
        let next = min(max(index + offset, 0), displayedItems.count - 1)
        store.selection.selectSingle(displayedItems[next].id)
        return .handled
    }

    private func pasteIntoDesk() {
        Task { await store.pasteFromSystemPasteboard() }
    }

    private func copyAsset(_ asset: WeaveAsset) {
        Task {
            guard await store.copyToPasteboard(asset) else { return }
            copiedAssetID = asset.id
            try? await Task.sleep(for: .seconds(0.9))
            if copiedAssetID == asset.id { copiedAssetID = nil }
        }
    }

    private func jadeIcon(for asset: WeaveAsset) -> JadeIconName {
        if asset.kind == .file, let badge = resolvedExtensionBadge(for: asset) {
            let fromBadge = JadeIconName.forFileExtension(badge)
            if fromBadge != .document { return fromBadge }
        }
        return JadeIconName.forAsset(asset)
    }

    private func kindTitle(for kind: AssetKind) -> String {
        switch kind {
        case .image: localize("clipboard.filter.image")
        case .text: localize("clipboard.filter.text")
        case .file: localize("clipboard.filter.file")
        case .link: localize("clipboard.filter.link")
        }
    }

    private func rowDetail(_ asset: WeaveAsset, model: AssetTileModel) -> String {
        let relativeTime = WeaveAssetFormatting.relativeTimeLabel(for: asset.updatedAt, localize: localize)
        if store.mistEnabled {
            return "\(kindTitle(for: asset.kind)) · \(relativeTime)"
        }
        let summary = model.visibleSummary(isPeeking: false)
        let detail = summary.hasPrefix(model.title) ? String(summary.dropFirst(model.title.count)) : summary
        let snippet = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if asset.kind == .text && !snippet.isEmpty { return "\(model.metadataText) · \(snippet)" }
        return "\(kindTitle(for: asset.kind)) · \(model.metadataText) · \(relativeTime)"
    }

    private func resolvedFileIcon(for asset: WeaveAsset) -> NSImage? {
        guard asset.kind == .file, let url = store.resolveExternalFileURL(for: asset) else {
            return nil
        }
        return JadeFileIconCache.shared.icon(forFilePath: url.path)
    }

    private func resolvedExtensionBadge(for asset: WeaveAsset) -> String? {
        guard asset.kind == .file else { return nil }
        let ext = (asset.defaultDisplayTitle as NSString).pathExtension
        return ext.isEmpty ? nil : ext.uppercased()
    }

    private func openQuickLook(for asset: WeaveAsset) {
        guard !store.mistEnabled else { return }
        quickLookRequestGeneration &+= 1
        let requestGeneration = quickLookRequestGeneration
        quickPreviewAsset = nil
        Task {
            let opened = await store.previewWithQuickLook(asset)
            guard requestGeneration == quickLookRequestGeneration,
                  !opened,
                  !store.mistEnabled else {
                return
            }
            store.ensureThumbnail(for: asset)
            quickPreviewAsset = asset
        }
    }

    private func makeTileModel(for asset: WeaveAsset) -> AssetTileModel {
        let formattedSize = WeaveAssetFormatting.formattedByteCount(asset.byteCount)
        let isExternal = asset.payloadLocation.isExternalUserFile
        return AssetTileModel(
            id: asset.id,
            kind: asset.kind,
            title: asset.defaultDisplayTitle,
            summary: asset.defaultSearchableText,
            metadataText: isExternal ? "\(localize("desk.badge.zeroCopy")) · \(formattedSize)" : formattedSize,
            isExternalReference: isExternal,
            isMissingSource: asset.sourceAvailability == .missingExternalFile,
            isPinned: asset.isPinned,
            isSelected: store.selection.selectedIDs.contains(asset.id),
            isDragSource: false,
            mistEnabled: store.mistEnabled
        )
    }

    private func handleStreamRowClick(_ asset: WeaveAsset) {
        let flags = NSApp?.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift) {
            store.selection.extendRange(to: asset.id, in: displayedItems.map(\.id))
        } else if flags.contains(.command) {
            store.selection.toggle(asset.id)
        } else {
            store.selection.selectSingle(asset.id)
        }
    }

    private var canTriggerSpacebarQuickLook: Bool {
        pendingRemovalIDs == nil
            && quickPreviewAsset == nil
            && !showingBatchMenu
            && !showingBatchFlowMenu
            && !store.mistEnabled
            && inspectedAsset != nil
    }

    private func handleGridSelect(_ asset: WeaveAsset) {
        let flags = NSApp?.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift) {
            store.selection.extendRange(to: asset.id, in: displayedItems.map(\.id))
        } else {
            store.selection.selectSingle(asset.id)
        }
        isListFocused = true
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        // Coalesce all dropped file providers into a single batched `ingestDroppedURLs` call
        // so dropping N files triggers 1 repository write + UI refresh instead of N (`P2-19`).
        final class URLBatchBox: @unchecked Sendable {
            private let lock = NSLock()
            private var urls: [URL] = []
            func append(_ url: URL) { lock.withLock { urls.append(url) } }
            func snapshot() -> [URL] { lock.withLock { urls } }
        }
        let group = DispatchGroup()
        let batchBox = URLBatchBox()

        for provider in fileProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let resolvedURL: URL?
                if let data = item as? Data {
                    resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolvedURL = url
                } else {
                    resolvedURL = nil
                }
                if let resolvedURL {
                    batchBox.append(resolvedURL)
                }
            }
        }

        group.notify(queue: .main) {
            let batch = batchBox.snapshot()
            guard !batch.isEmpty else { return }
            Task { @MainActor in
                _ = await store.ingestDroppedURLs(batch)
            }
        }
        return true
    }

    private func presentImportPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            Task {
                _ = await store.ingestDroppedURLs(panel.urls)
            }
        }
    }

    private func presentExportDestinationPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = localize("desk.action.export")
        if panel.runModal() == .OK, let destination = panel.url {
            Task {
                _ = await store.exportSelected(to: destination)
            }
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

private struct DeskBatchActionButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    let icon: JadeIconName
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        let isDark = colorScheme == .dark
        Button(action: action) {
            HStack(spacing: 8) {
                JadeIcon(
                    name: icon,
                    size: 23,
                    style: isHovered && !disabled ? .relief : .duoJade,
                    active: isHovered && !disabled
                )
                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(
                        disabled
                            ? JadePalette.muted.opacity(0.65)
                            : (isHovered ? JadePalette.deep : JadePalette.ink)
                    )
                    .lineLimit(1)
            }
            .fixedSize()
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background {
                if isHovered && !disabled {
                    Capsule()
                        .fill(.white.opacity(isDark ? 0.10 : 0.38))
                        .overlay {
                            Capsule().strokeBorder(.white.opacity(isDark ? 0.18 : 0.58), lineWidth: 0.8)
                        }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .onHover { isHovered = $0 }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .disabled(disabled)
    }
}
