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
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.jadeAccentMaterial) var accentMaterial

    @Bindable var store: DeskStore
    let localize: (String) -> String
    let onSendToFlow: (@MainActor ([UUID]) -> Void)?
    let matchingFlowsForAssets: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])?
    let onRunFlowForAssets: (@MainActor (UUID, [UUID]) -> Void)?
    let onRunRuleSuggestion: (@MainActor (FlowRuleSuggestion) -> Void)?
    let onDisableRuleSuggestions: (@MainActor () -> Void)?
    let onStartCapture: (@MainActor () -> Void)?
    let onOpenAssetWindow: (@MainActor (WeaveAsset) -> Void)?
    let openAssetWindowIDs: (@MainActor () -> Set<UUID>)?
    let pluginContextActions: (@MainActor (WeaveAsset) -> [(pluginID: String, descriptor: DeskContextActionDescriptor)])?
    let onExecutePluginContextAction: (@MainActor (String, String, [WeaveAsset]) -> Void)?
    let pluginSuggestions: [PluginContextSuggestion]
    let onExecutePluginSuggestion: (@MainActor (PluginContextSuggestion) -> Void)?

    @State var isDropTargeted = false
    @State var pendingRemovalIDs: Set<UUID>?
    @State var quickPreviewAsset: WeaveAsset?
    @State var quickLookRequestGeneration: UInt64 = 0
    @State var copiedAssetID: UUID?
    @State var isStagePeeking = false
    @State var focusedBundleFilePath: String?
    @State var editingMetadataAsset: WeaveAsset?
    @State var showingBatchMenu = false
    @State var showingBatchFlowMenu = false
    @State var showingWorksets = false
    @State var searchDebouncer = JadeSearchDebouncer()
    @FocusState var isListFocused: Bool

    public init(
        store: DeskStore,
        localize: @escaping (String) -> String,
        onSendToFlow: (@MainActor (Set<UUID>) -> Void)? = nil,
        matchingFlowsForAssets: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])? = nil,
        onRunFlowForAssets: (@MainActor (UUID, Set<UUID>) -> Void)? = nil,
        onSendOrderedAssetsToFlow: (@MainActor ([UUID]) -> Void)? = nil,
        onRunFlowForOrderedAssets: (@MainActor (UUID, [UUID]) -> Void)? = nil,
        onRunRuleSuggestion: (@MainActor (FlowRuleSuggestion) -> Void)? = nil,
        onDisableRuleSuggestions: (@MainActor () -> Void)? = nil,
        onStartCapture: (@MainActor () -> Void)? = nil,
        onOpenAssetWindow: (@MainActor (WeaveAsset) -> Void)? = nil,
        openAssetWindowIDs: (@MainActor () -> Set<UUID>)? = nil,
        pluginContextActions: (@MainActor (WeaveAsset) -> [(pluginID: String, descriptor: DeskContextActionDescriptor)])? = nil,
        onExecutePluginContextAction: (@MainActor (String, String, [WeaveAsset]) -> Void)? = nil,
        pluginSuggestions: [PluginContextSuggestion] = [],
        onExecutePluginSuggestion: (@MainActor (PluginContextSuggestion) -> Void)? = nil
    ) {
        self.store = store
        self.localize = localize
        if let onSendOrderedAssetsToFlow {
            self.onSendToFlow = onSendOrderedAssetsToFlow
        } else if let onSendToFlow {
            self.onSendToFlow = { ids in onSendToFlow(Set(ids)) }
        } else {
            self.onSendToFlow = nil
        }
        self.matchingFlowsForAssets = matchingFlowsForAssets
        if let onRunFlowForOrderedAssets {
            self.onRunFlowForAssets = onRunFlowForOrderedAssets
        } else if let onRunFlowForAssets {
            self.onRunFlowForAssets = { workflow, ids in onRunFlowForAssets(workflow, Set(ids)) }
        } else {
            self.onRunFlowForAssets = nil
        }
        self.onRunRuleSuggestion = onRunRuleSuggestion
        self.onDisableRuleSuggestions = onDisableRuleSuggestions
        self.onStartCapture = onStartCapture
        self.onOpenAssetWindow = onOpenAssetWindow
        self.openAssetWindowIDs = openAssetWindowIDs
        self.pluginContextActions = pluginContextActions
        self.onExecutePluginContextAction = onExecutePluginContextAction
        self.pluginSuggestions = pluginSuggestions
        self.onExecutePluginSuggestion = onExecutePluginSuggestion
    }

    var displayedItems: [WeaveAsset] {
        store.items
    }

    var inspectedAsset: WeaveAsset? {
        if let anchor = store.selection.anchorID,
           let anchored = displayedItems.first(where: { $0.id == anchor }) {
            return anchored
        }
        if let selectedFirst = displayedItems.first(where: { store.selection.selectedIDs.contains($0.id) }) {
            return selectedFirst
        }
        return displayedItems.first
    }

    var selectedVisibleCount: Int {
        displayedItems.filter { store.selection.selectedIDs.contains($0.id) }.count
    }

    var filterOptions: [(kind: AssetKind?, title: String)] {
        [
            (nil, localize("clipboard.filter.all")),
            (.image, localize("clipboard.filter.image")),
            (.text, localize("clipboard.filter.text")),
            (.file, localize("clipboard.filter.file")),
            (.link, localize("clipboard.filter.link"))
        ]
    }

    var activeFilterTitle: String {
        if store.showsMissingReferences { return localize("desk.discovery.missing") }
        if store.revealedAssetIDs != nil { return localize("desk.discovery.revealed") }
        return filterOptions.first(where: { $0.kind == store.selectedKind })?.title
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
        .onJadeWarmTabActiveChange { active in
            if !active {
                searchDebouncer.cancel()
                quickLookRequestGeneration &+= 1
            }
        }
        .onDisappear {
            searchDebouncer.cancel()
            quickLookRequestGeneration &+= 1
        }
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: store.selection.selectedIDs.count)
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: store.activeRuleSuggestion?.id)
        .onDrop(of: DeskTransferInput.acceptedTypes, isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
        .overlay {
            DeskTransferFileDropTarget(enabled: !store.mistEnabled, isTargeted: $isDropTargeted, receive: handleFileDrop)
        }
        .overlay {
            dropTargetOverlay
        }
        .jadeModal(isPresented: removalSheetPresented) {
            removalConfirmationSheet
        }
        .jadeModal(item: $editingMetadataAsset) { asset in
            if !store.mistEnabled {
                DeskMetadataEditor(asset: asset, store: store, localize: localize) { editingMetadataAsset = nil }
            }
        }
        .onChange(of: store.mistEnabled) { _, enabled in
            if enabled { editingMetadataAsset = nil }
        }
        .jadeModal(item: $quickPreviewAsset) { asset in
            quickPreviewSheet(for: asset)
                .onKeyPress(.space) {
                    quickPreviewAsset = nil
                    return .handled
                }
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
            Task { await store.selectAllMatching() }
            return .handled
        }
        .task {
            if !store.hasLoadedOnce {
                await store.reload()
            }
        }
        .jadeModal(isPresented: $showingWorksets) {
            DeskWorksetsDialog(
                store: store,
                selection: displayedItems.filter { store.selection.selectedIDs.contains($0.id) }.map(\.id),
                localize: localize,
                close: { showingWorksets = false }
            )
        }
        .onChange(of: store.mistEnabled) { _, enabled in
            if enabled { showingWorksets = false }
        }
        .deskRunResults(store: store, localize: localize)
    }

    // MARK: - Left Card: Showcase (Unified Desk Canvas)

    var showcaseCard: some View {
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

    var showcaseToolbar: some View {
        HStack(spacing: 8) {
            JadeDropdown(
                label: localize("clipboard.filter.all"),
                value: Binding(
                    get: { activeFilterTitle },
                    set: selectDiscoveryFilter
                ),
                options: discoveryFilterTitles,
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
                JadeIconButton(icon: .workBag, title: localize("desk.worksets.title"), size: 35, standAlone: false) {
                    showingWorksets = true
                }
                .disabled(store.mistEnabled)
                .accessibilityIdentifier("desk.worksets.open")
                if let onStartCapture {
                    JadeIconButton(icon: .capture, title: localize("shortcut.action.captureRegion"), size: 35, standAlone: false) {
                        onStartCapture()
                    }
                }
            }

            Spacer(minLength: 0)

            if store.showsMissingReferences {
                JadeIconButton(icon: .refresh, title: localize("desk.discovery.recheck"), size: 35) {
                    Task { await store.showMissingReferences() }
                }
                .disabled(store.isCheckingReferences)
            }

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
            .disabled(store.revealedAssetIDs != nil)
        }
    }

    var assetList: some View {
        let inspectedID = inspectedAsset?.id
        let portalWindowIDs = openAssetWindowIDs?() ?? []
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(displayedItems) { asset in
                        deskShowcaseRow(asset, isFocused: asset.id == inspectedID)
                            .background { assetPortalAnchor(asset, inspectedID: inspectedID, portalWindowIDs: portalWindowIDs) }
                            .id(asset.id)
                            .onAppear { displayDiscoveryItem(asset) }
                            .modifier(DeskTransferDragSource(asset: asset, store: store))
                    }
                    discoveryPageFooter
                }
                .padding(2)
            }
            .scrollIndicators(.hidden)
            .accessibilityLabel(localize("island.action.desk"))
            .onChange(of: store.selection.anchorID, initial: true) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .focusable()
        .focused($isListFocused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { moveListSelection(by: -1) }
        .onKeyPress(.downArrow) { moveListSelection(by: 1) }
    }

    private func deskShowcaseRow(_ asset: WeaveAsset, isFocused: Bool) -> some View {
        let model = makeTileModel(for: asset)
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

    var galleryGridWorkspace: some View {
        let inspectedID = inspectedAsset?.id
        let portalWindowIDs = openAssetWindowIDs?() ?? []
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3),
                    spacing: 10
                ) {
                    ForEach(displayedItems) { asset in
                        deskGridTile(asset, isFocused: asset.id == inspectedID)
                            .background { assetPortalAnchor(asset, inspectedID: inspectedID, portalWindowIDs: portalWindowIDs) }
                            .id(asset.id)
                            .onAppear { displayDiscoveryItem(asset) }
                            .modifier(DeskTransferDragSource(asset: asset, store: store))
                    }
                }
                .padding(2)
                discoveryPageFooter
            }
            .scrollIndicators(.hidden)
            .accessibilityLabel(localize("island.action.desk"))
            .onChange(of: store.selection.anchorID, initial: true) { _, id in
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

    private func deskGridTile(_ asset: WeaveAsset, isFocused: Bool) -> some View {
        let model = makeTileModel(for: asset)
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
    private func assetPortalAnchor(_ asset: WeaveAsset, inspectedID: UUID?, portalWindowIDs: Set<UUID>) -> some View {
        if onOpenAssetWindow != nil && (asset.id == inspectedID || portalWindowIDs.contains(asset.id)) {
            Color.clear
                .jadeWindowPortalAnchor(id: "desk.asset.\(asset.id.uuidString)", cornerRadius: 16)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    func rowThumbnail(_ asset: WeaveAsset, model: AssetTileModel) -> some View {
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
}
