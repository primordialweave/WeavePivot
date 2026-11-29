import AppKit
import SwiftUI

public enum ClipboardFilterChip: Hashable, Sendable {
    case all
    case kind(AssetKind)
    case pinned
}

private enum ClipboardTextEditorMode: Identifiable {
    case createSnippet
    case editAsset(WeaveAsset)

    var id: String {
        switch self {
        case .createSnippet: "create-snippet"
        case .editAsset(let asset): "edit-\(asset.id.uuidString)"
        }
    }
}

/// Searches and previews clipboard records with unified 3-column Jade layout (`15.6% / .infinity / 26.4%`).
public struct ClipboardHubView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var kindNamespace
    @Namespace private var smartGroupNamespace
    @Namespace private var sourceAppNamespace

    @Bindable var store: ClipboardStore
    let localize: (String) -> String
    private let onToggleMist: @MainActor (Bool) -> Void
    private let onSendToFlow: (@MainActor (Set<UUID>) -> Void)?

    @State private var showingClearConfirm = false
    @State private var showingClearFailure = false
    @State private var selectedAssetID: UUID?
    @State private var selectedAssetIDs: Set<UUID> = []
    @State private var hoveredRowID: UUID?
    @State private var isInspectorPeeking = false
    @State private var copiedAssetID: UUID?
    @State private var copiedAsPlainText = false
    @State private var transientFeedbackKey: String?
    @State private var previewSheetAsset: WeaveAsset?
    @State private var editorMode: ClipboardTextEditorMode?
    @State private var editorDraftText: String = ""
    @State private var editorPinSnippet: Bool = true
    @State private var showingCustomMergeSheet = false
    @State private var customMergeSeparator: String = " | "
    @State private var aliasDraft: String = ""
    @State private var newTagDraft: String = ""
    @FocusState private var isHistoryFocused: Bool

    public init(
        store: ClipboardStore,
        onToggleMist: (@MainActor (Bool) -> Void)? = nil,
        onSendToFlow: (@MainActor (Set<UUID>) -> Void)? = nil,
        localize: @escaping (String) -> String
    ) {
        self.store = store
        self.onToggleMist = onToggleMist ?? { store.setMistEnabled($0) }
        self.onSendToFlow = onSendToFlow
        self.localize = localize
    }

    private var displayedItems: [WeaveAsset] {
        store.isSortReversed ? Array(store.items.reversed()) : store.items
    }

    private var selectedAsset: WeaveAsset? {
        displayedItems.first { $0.id == selectedAssetID } ?? displayedItems.first
    }

    private var multiSelectedAssets: [WeaveAsset] {
        displayedItems.filter { selectedAssetIDs.contains($0.id) }
    }

    private var hasActiveFilter: Bool {
        store.pinnedOnly || store.selectedKind != nil || store.selectedSourceBundleID != nil ||
            store.selectedSmartGroup != nil || store.selectedTag != nil ||
            !store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var kindRows: [(kind: AssetKind, icon: JadeIconName, title: String)] {
        [
            (.text, .text, localize("clipboard.filter.text")),
            (.image, .image, localize("clipboard.filter.image")),
            (.file, .files, localize("clipboard.filter.file")),
            (.link, .link, localize("clipboard.filter.link"))
        ]
    }

    private var dropdownFilterTitle: String {
        if store.pinnedOnly { return localize("clipboard.filter.pinned") }
        if let kind = store.selectedKind { return filterTitle(for: kind) }
        return localize("clipboard.filter.all")
    }

    public var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                libraryColumn
                    .frame(width: geometry.size.width * JadeLayout.leadingColumnRatio)
                    .frame(maxHeight: .infinity)
                historyColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                inspectorColumn
                    .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(JadePalette.ink)
        .onKeyPress(characters: CharacterSet(charactersIn: "123456789")) { press in
            guard press.modifiers.contains(.command),
                  let firstChar = press.characters.first,
                  let num = Int(String(firstChar)),
                  (1...9).contains(num) else {
                return .ignored
            }
            let idx = num - 1
            guard idx < displayedItems.count else { return .ignored }
            copy(displayedItems[idx], plainTextOnly: press.modifiers.contains(.shift))
            return .handled
        }
        .onChange(of: selectedAsset?.id, initial: true) { _, id in
            selectedAssetID = id
            isInspectorPeeking = false
            aliasDraft = selectedAsset?.customAlias ?? ""
            newTagDraft = ""
            if let selectedAsset {
                store.ensureThumbnail(for: selectedAsset)
                store.ensureImageMetadata(for: selectedAsset)
            }
        }
        .onChange(of: store.items.map(\.id)) { _, validIDs in
            let validSet = Set(validIDs)
            selectedAssetIDs = selectedAssetIDs.intersection(validSet)
        }
        .task(id: copiedAssetID) {
            guard copiedAssetID != nil else { return }
            try? await Task.sleep(for: .seconds(0.95))
            guard !Task.isCancelled else { return }
            copiedAssetID = nil
            transientFeedbackKey = nil
        }
        .sheet(isPresented: $showingClearConfirm) {
            ConfirmSheet(
                model: ConfirmSheetModel(
                    title: localize("clipboard.clear.confirmTitle"),
                    scopeSummary: localize("clipboard.clear.confirmScope"),
                    externalFilesNotice: localize("component.confirm.externalSafe"),
                    confirmTitle: localize("clipboard.clear"),
                    cancelTitle: localize("component.action.cancel")
                ),
                onCancel: { showingClearConfirm = false },
                onConfirm: {
                    showingClearConfirm = false
                    Task {
                        await store.clearClipboardHistory()
                        showingClearFailure = store.historyClearFailed
                    }
                }
            )
            .padding(16)
        }
        .alert(localize("clipboard.clear.incomplete"), isPresented: $showingClearFailure) {
            Button(localize("component.action.confirm"), role: .cancel) {}
        }
        .sheet(item: $previewSheetAsset) { asset in
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    JadeGlyph(icon(for: asset.kind), size: 32)
                    Text(filterTitle(for: asset.kind))
                        .font(JadeTypography.panelTitle)
                    Spacer()
                    JadePill(localize("component.action.confirm"), selected: true, height: 34) {
                        previewSheetAsset = nil
                    }
                    .keyboardShortcut(.defaultAction)
                }
                inspectorPreview(for: asset, height: 240, isMasked: store.mistEnabled)
            }
            .padding(22)
            .frame(width: 530)
            .foregroundStyle(JadePalette.ink)
        }
        .sheet(item: $editorMode) { mode in
            snippetEditorSheet(for: mode)
        }
        .sheet(isPresented: $showingCustomMergeSheet) {
            customMergeSeparatorSheet
        }
    }

    // MARK: - Leading Column (`15.6%`)

    private var libraryColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSegmentedControl(
                titles: [
                    "\(localize("clipboard.filter.all")) (\(store.totalClipboardCount))",
                    "\(localize("clipboard.filter.pinned")) (\(store.pinnedClipboardCount))"
                ],
                selection: Binding(
                    get: { store.pinnedOnly ? 1 : 0 },
                    set: { tab in
                        store.selectedKind = nil
                        store.pinnedOnly = (tab == 1)
                    }
                ),
                style: .gem,
                height: 36,
                fontSize: 13
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(spacing: 3) {
                        ForEach(kindRows, id: \.kind) { row in
                            let isSelected = !store.pinnedOnly && store.selectedKind == row.kind
                            JadeSelectableRow(
                                row.title,
                                selected: isSelected,
                                height: 38,
                                radius: 12,
                                fontSize: 14.5,
                                horizontalPadding: 8,
                                spacing: 8,
                                selectionNamespace: kindNamespace,
                                selectionMatchID: "clipboard-kind-selection"
                            ) {
                                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                    store.pinnedOnly = false
                                    store.selectedKind = isSelected ? nil : row.kind
                                }
                            } leading: {
                                JadeIcon(
                                    name: row.icon,
                                    size: 21,
                                    style: isSelected ? .relief : .duoJade,
                                    useSemanticMaterial: true
                                )
                                .frame(width: 23)
                            } trailing: {
                                JadeBadge(
                                    count: store.allCountsByKind[row.kind] ?? 0,
                                    style: isSelected ? .selected : .subtle,
                                    compact: true
                                )
                            }
                        }
                    }
                    .padding(5)
                    .jadeSurface(.inset, radius: 16)

                    // Smart dynamic groups (`CLP-20`)
                    JadeSectionHeader(localize("clipboard.smart.section"), showsRule: true)
                    VStack(spacing: 2) {
                        ForEach(ClipboardSmartGroup.allCases) { group in
                            let isSelected = store.selectedSmartGroup == group
                            JadeSelectableRow(
                                localize(group.localizationKey),
                                selected: isSelected,
                                height: 33,
                                radius: 10,
                                fontSize: 13.5,
                                horizontalPadding: 7,
                                spacing: 7,
                                selectionNamespace: smartGroupNamespace,
                                selectionMatchID: "clipboard-smart-selection"
                            ) {
                                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                    store.selectedSmartGroup = isSelected ? nil : group
                                }
                            } leading: {
                                JadeIcon(
                                    name: group.jadeIcon,
                                    size: 16,
                                    style: isSelected ? .relief : .duoJade,
                                    useSemanticMaterial: true
                                )
                                .frame(width: 18)
                            }
                        }
                    }
                    .padding(4)
                    .jadeSurface(.inset, radius: 14)

                    // Custom tags (`CLP-20`)
                    if !store.availableTags.isEmpty {
                        JadeSectionHeader(localize("clipboard.tags.section"), showsRule: true)
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(store.availableTags.prefix(8), id: \.self) { tag in
                                let isSelected = store.selectedTag?.caseInsensitiveCompare(tag) == .orderedSame
                                Button {
                                    store.selectedTag = isSelected ? nil : tag
                                } label: {
                                    JadeTagPill(
                                        title: "#\(tag)",
                                        emphasis: isSelected ? .prominent : .soft
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .jadeSurface(.inset, radius: 14)
                    }

                    // Source applications (`CLP-05`)
                    if !store.availableSourceApps.isEmpty {
                        JadeSectionHeader(localize("clipboard.filter.sources"), showsRule: true)
                        VStack(spacing: 3) {
                            ForEach(store.availableSourceApps.prefix(5)) { source in
                                let info = SourceAppMetadataResolver.shared.resolve(
                                    bundleID: source.bundleID,
                                    fallbackName: localize("app.name")
                                )
                                let isSelected = store.selectedSourceBundleID == source.bundleID
                                JadeSelectableRow(
                                    info.displayName,
                                    selected: isSelected,
                                    height: 33,
                                    radius: 10,
                                    fontSize: 13.5,
                                    horizontalPadding: 7,
                                    spacing: 7,
                                    selectionNamespace: sourceAppNamespace,
                                    selectionMatchID: "clipboard-source-selection"
                                ) {
                                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                        store.selectedSourceBundleID = isSelected ? nil : source.bundleID
                                    }
                                } leading: {
                                    if let appIcon = info.icon {
                                        Image(nsImage: appIcon)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 16, height: 16)
                                            .accessibilityHidden(true)
                                    } else {
                                        JadeIcon(name: .desktop, size: 16, style: .duoJade)
                                    }
                                } trailing: {
                                    JadeBadge(
                                        count: source.count,
                                        style: isSelected ? .selected : .subtle,
                                        compact: true
                                    )
                                }
                            }
                        }
                        .padding(4)
                        .jadeSurface(.inset, radius: 14)
                    }
                }
            }
            .scrollIndicators(.hidden)

            VStack(spacing: 8) {
                if store.isPaused {
                    JadePill(
                        localize("clipboard.resume"),
                        icon: .play,
                        selected: true,
                        height: 36,
                        fullWidth: true
                    ) {
                        store.resume()
                    }
                } else {
                    JadeCommandMenu(
                        title: localize("clipboard.pause"),
                        icon: .pause,
                        height: 36,
                        fullWidth: true
                    ) {
                        JadeMenuEntry.item(localize("clipboard.pause.15m"), icon: .clock) {
                            store.pause(duration: 15 * 60)
                        }
                        JadeMenuEntry.item(localize("clipboard.pause.1h"), icon: .clock) {
                            store.pause(duration: 60 * 60)
                        }
                        JadeMenuEntry.divider(id: "clipboard.pause.divider")
                        JadeMenuEntry.item(localize("clipboard.pause.untilResume"), icon: .pause) {
                            store.pause(duration: nil)
                        }
                    }
                }

                JadePill(
                    localize("clipboard.clear"),
                    icon: .trash,
                    emphasis: .regular,
                    height: 36,
                    fullWidth: true
                ) {
                    showingClearConfirm = true
                }
                .disabled(store.totalClipboardCount == 0)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    // MARK: - Center Column (`.infinity`)

    private var historyColumn: some View {
        VStack(alignment: .leading, spacing: 9) {
            historyToolbar

            if store.isPaused {
                pausedBanner
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -8))
            }

            if store.pasteQueue.isActive || !store.pasteQueue.isEmpty {
                pasteQueueBanner
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -8))
            }

            ZStack {
                if displayedItems.isEmpty {
                    VStack(spacing: 10) {
                        JadeIcon(name: hasActiveFilter ? .search : .clipboard, size: 36, style: .relief)
                        Text(localize(hasActiveFilter ? "component.results.none" : "clipboard.empty.title"))
                            .font(JadeTypography.sectionHeader)
                            .foregroundStyle(JadePalette.secondaryInk)
                        Text(localize(hasActiveFilter ? "component.results.tryAnotherSearch" : "clipboard.empty.subtitle"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(reduceMotion ? .identity : .opacity)
                } else {
                    historyList
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: store.viewMode)
            .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: store.isSortReversed)

            if selectedAssetIDs.count > 1 {
                multiSelectBatchBar
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: 10))
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.isPaused)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.pasteQueue.isActive || !store.pasteQueue.isEmpty)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: selectedAssetIDs.count > 1)
    }

    private var historyToolbar: some View {
        HStack(spacing: 8) {
            JadeDropdown(
                label: localize("clipboard.filter.all"),
                value: Binding(
                    get: { dropdownFilterTitle },
                    set: { choice in
                        if choice == localize("clipboard.filter.all") {
                            store.pinnedOnly = false
                            store.selectedKind = nil
                            store.selectedSourceBundleID = nil
                        } else if choice == localize("clipboard.filter.pinned") {
                            store.selectedKind = nil
                            store.pinnedOnly = true
                        } else if let match = kindRows.first(where: { $0.title == choice }) {
                            store.pinnedOnly = false
                            store.selectedKind = match.kind
                        }
                    }
                ),
                options: [localize("clipboard.filter.all")] + kindRows.map(\.title) + [localize("clipboard.filter.pinned")],
                height: 38,
                radius: 19,
                fontSize: 15,
                fixedWidth: 132
            )

            if let activeBundle = store.selectedSourceBundleID {
                let info = SourceAppMetadataResolver.shared.resolve(bundleID: activeBundle, fallbackName: activeBundle)
                JadeTagPill(title: info.displayName, emphasis: .soft) {
                    store.selectedSourceBundleID = nil
                }
            }

            if let group = store.selectedSmartGroup {
                JadeTagPill(title: localize(group.localizationKey), icon: group.jadeIcon, emphasis: .soft) {
                    store.selectedSmartGroup = nil
                }
            }

            if let tag = store.selectedTag {
                JadeTagPill(title: "#\(tag)", emphasis: .soft) {
                    store.selectedTag = nil
                }
            }

            Spacer(minLength: 0)

            if store.canUndoLastTextEdit {
                JadeIconButton(icon: .undo, title: localize("clipboard.action.undoEdit"), size: 38) {
                    Task { _ = await store.undoLastTextEdit() }
                }
            }

            JadeIconButton(
                icon: .regexSparkles,
                title: localize("clipboard.search.regex"),
                selected: store.searchMode == .regex,
                size: 38
            ) {
                store.searchMode = (store.searchMode == .regex) ? .standard : .regex
            }

            JadeIconButton(
                icon: .queue,
                title: localize("clipboard.queue.toggle"),
                selected: store.pasteQueue.isActive,
                size: 38
            ) {
                store.togglePasteQueue()
            }

            JadeIconButton(icon: .plus, title: localize("clipboard.snippet.new"), size: 38) {
                editorDraftText = ""
                editorPinSnippet = true
                editorMode = .createSnippet
            }

            JadeIconGroup {
                JadeIconButton(icon: .list, title: localize("desk.view.list"), selected: store.viewMode == .list, size: 35, standAlone: false) {
                    withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                        store.viewMode = .list
                    }
                }
                JadeIconButton(icon: .grid, title: localize("desk.view.grid"), selected: store.viewMode == .grid, size: 35, standAlone: false) {
                    withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                        store.viewMode = .grid
                    }
                }
            }

            JadeIconButton(icon: .sortOrder, title: localize("desk.action.sortReverse"), selected: store.isSortReversed, size: 38) {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    store.isSortReversed.toggle()
                }
            }

            JadeIconButton(
                icon: .mistVeil,
                title: localize("island.action.mist"),
                selected: store.mistEnabled,
                size: 38
            ) {
                onToggleMist(!store.mistEnabled)
            }
        }
    }

    private var pausedBanner: some View {
        HStack(spacing: 10) {
            JadeIcon(name: .pause, size: 20, style: .relief, material: .amberHoney)
            Text(localize("clipboard.status.paused"))
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
            Spacer()
            JadePill(localize("clipboard.resume"), icon: .play, emphasis: .soft, height: 30, horizontalPadding: 11) {
                store.resume()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 13)
    }

    private var pasteQueueBanner: some View {
        HStack(spacing: 8) {
            JadeIcon(name: .queue, size: 19, style: .relief, material: .amberHoney)
            Text(localize("clipboard.queue.title"))
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
            JadeBadge(count: store.pasteQueue.count, style: .accent, compact: true)
            JadePill(
                localize(store.pasteQueue.mode.localizationKey),
                emphasis: .soft,
                height: 28,
                horizontalPadding: 9
            ) {
                store.setPasteQueueMode(store.pasteQueue.mode == .fifo ? .lifo : .fifo)
            }
            Spacer(minLength: 0)
            JadePill(
                localize("clipboard.queue.popNext"),
                icon: .play,
                selected: true,
                height: 28,
                horizontalPadding: 10
            ) {
                Task { _ = await store.popAndPasteNextFromQueue(yieldFocus: false) }
            }
            .disabled(store.pasteQueue.isEmpty)
            JadePill(localize("clipboard.queue.skip"), emphasis: .regular, height: 28, horizontalPadding: 9) {
                store.skipNextInPasteQueue()
            }
            .disabled(store.pasteQueue.count < 2)
            JadeIconButton(icon: .broom, title: localize("clipboard.queue.clear"), size: 28) {
                store.clearPasteQueue()
            }
            .disabled(store.pasteQueue.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .jadeSurface(.card, radius: 13)
    }

    private var multiSelectBatchBar: some View {
        let targets = multiSelectedAssets
        return HStack(spacing: 8) {
            JadeBadge(count: targets.count, style: .accent, compact: true)
            JadeCommandMenu(
                title: localize("clipboard.merge.menu"),
                icon: .merge,
                material: .celadonJade,
                height: 30
            ) {
                JadeMenuEntry.item(localize("clipboard.merge.newline"), icon: .merge) {
                    Task { _ = await store.mergeAndCopy(targets, separator: "\n") }
                }
                JadeMenuEntry.item(localize("clipboard.merge.comma"), icon: .text) {
                    Task { _ = await store.mergeAndCopy(targets, separator: ", ") }
                }
                JadeMenuEntry.item(localize("clipboard.merge.space"), icon: .text) {
                    Task { _ = await store.mergeAndCopy(targets, separator: " ") }
                }
                JadeMenuEntry.divider(id: "clipboard.merge.divider")
                JadeMenuEntry.item(localize("clipboard.merge.custom"), icon: .sliders) {
                    showingCustomMergeSheet = true
                }
            }

            JadePill(localize("clipboard.queue.enqueue"), icon: .queue, emphasis: .soft, height: 30, horizontalPadding: 10) {
                store.enqueueToPasteQueue(targets.map(\.id))
            }

            JadePill(localize("capture.action.collect"), icon: .download, emphasis: .soft, height: 30, horizontalPadding: 10) {
                let ids = selectedAssetIDs
                selectedAssetIDs.removeAll()
                Task { await store.promoteBatchToDesk(ids) }
            }

            if let onSendToFlow {
                JadePill(localize("desk.batch.sendToFlow"), icon: .flow, emphasis: .soft, height: 30, horizontalPadding: 10) {
                    let ids = selectedAssetIDs
                    selectedAssetIDs.removeAll()
                    onSendToFlow(ids)
                }
            }

            Spacer(minLength: 0)

            JadeIconButton(icon: .trash, title: localize("clipboard.action.delete"), size: 30) {
                let ids = selectedAssetIDs
                selectedAssetIDs.removeAll()
                Task { await store.removeBatch(ids) }
            }

            JadePill(localize("component.action.cancel"), height: 28, horizontalPadding: 9) {
                selectedAssetIDs.removeAll()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 14)
    }

    private var historyList: some View {
        let currentSelectedID = selectedAsset?.id
        let indexByID = Dictionary(uniqueKeysWithValues: displayedItems.enumerated().map { ($0.element.id, $0.offset) })
        let buckets = ClipboardTimelineGrouper.group(displayedItems)

        return ScrollViewReader { proxy in
            ScrollView {
                if store.viewMode == .grid {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10)
                        ],
                        spacing: 10
                    ) {
                        ForEach(Array(displayedItems.enumerated()), id: \.element.id) { index, asset in
                            let highlighted = selectedAssetIDs.contains(asset.id) || asset.id == currentSelectedID
                            entryRow(for: asset, index: index, isSelected: highlighted)
                                .id(asset.id)
                                .onAppear {
                                    store.ensureThumbnail(for: asset)
                                    store.ensureImageMetadata(for: asset)
                                }
                        }
                    }
                    .padding(2)
                } else {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(buckets) { bucket in
                            JadeSectionHeader(localize(bucket.section.localizationKey), showsRule: true)
                                .padding(.top, bucket.section == buckets.first?.section ? 0 : 6)
                                .padding(.horizontal, 4)

                            ForEach(bucket.items) { asset in
                                let idx = indexByID[asset.id] ?? 0
                                let highlighted = selectedAssetIDs.contains(asset.id) || asset.id == currentSelectedID
                                entryRow(for: asset, index: idx, isSelected: highlighted)
                                    .id(asset.id)
                                    .onAppear {
                                        store.ensureThumbnail(for: asset)
                                        store.ensureImageMetadata(for: asset)
                                    }
                            }
                        }
                    }
                    .padding(2)
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: selectedAssetID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .focusable()
        .focused($isHistoryFocused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { moveSelection(by: -1) }
        .onKeyPress(.downArrow) { moveSelection(by: 1) }
        .onKeyPress(.space) {
            guard let selectedAsset else { return .ignored }
            openQuickLook(for: selectedAsset)
            return .handled
        }
        .onKeyPress(keys: [.return]) { press in
            guard let selectedAsset else { return .ignored }
            if selectedAssetIDs.count > 1 {
                Task { _ = await store.mergeAndCopy(multiSelectedAssets, separator: "\n", yieldFocus: true) }
            } else {
                copy(selectedAsset, plainTextOnly: press.modifiers.contains(.shift))
            }
            return .handled
        }
    }

    private func handleRowSelection(_ asset: WeaveAsset) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selectedAssetIDs.isEmpty, let current = selectedAssetID {
                selectedAssetIDs.insert(current)
            }
            if selectedAssetIDs.contains(asset.id) {
                selectedAssetIDs.remove(asset.id)
            } else {
                selectedAssetIDs.insert(asset.id)
            }
            selectedAssetID = asset.id
        } else if flags.contains(.shift),
                  let anchorID = selectedAssetID,
                  let startIdx = displayedItems.firstIndex(where: { $0.id == anchorID }),
                  let endIdx = displayedItems.firstIndex(where: { $0.id == asset.id }) {
            let range = min(startIdx, endIdx)...max(startIdx, endIdx)
            selectedAssetIDs = Set(displayedItems[range].map(\.id))
            selectedAssetID = asset.id
        } else {
            selectedAssetIDs = [asset.id]
            selectedAssetID = asset.id
        }
        isHistoryFocused = true
    }

    private func entryRow(for asset: WeaveAsset, index: Int, isSelected: Bool) -> some View {
        let hint = detectedHint(for: asset)
        let isRowMasked = store.mistEnabled && hoveredRowID != asset.id
        let titleRaw = isRowMasked ? MistShieldMask.fixedPlaceholder : asset.preferredDisplayTitle
        let titleAttributed = ClipboardSearchHighlighter.attributedText(
            titleRaw,
            query: store.searchQuery,
            mode: store.searchMode,
            mistEnabled: store.mistEnabled
        )
        let relativeTime = ClipboardStore.relativeTimeLabel(for: asset.updatedAt, localize: localize)
        // TC-SIG-06: Never expose per-item byte counts or source app icons while Mist Shield masks the row.
        let detailText = isRowMasked
            ? "\(filterTitle(for: asset.kind)) · \(relativeTime)"
            : "\(filterTitle(for: asset.kind)) · \(ClipboardStore.formattedByteCount(asset.byteCount)) · \(relativeTime)"
        let sourceIcon = isRowMasked ? nil : asset.sourceBundleID.flatMap { ClipboardStore.sourceAppIcon(forBundleID: $0) }
        let queueOrdinal = store.pasteQueue.ordinalByAssetID[asset.id]

        return HStack(spacing: 6) {
            Button {
                handleRowSelection(asset)
            } label: {
                HStack(spacing: 10) {
                    entryThumbnail(for: asset, isMasked: isRowMasked)
                    VStack(alignment: .leading, spacing: 3.5) {
                        HStack(spacing: 6) {
                            if let queueOrdinal {
                                Text(ClipboardPasteQueue.circledBadge(for: queueOrdinal))
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Color(red: 0.45, green: 0.30, blue: 0.05))
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            Text(titleAttributed)
                                .font(JadeTypography.cardTitle)
                                .foregroundStyle(JadePalette.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)
                            if !isRowMasked, let formatLabel = asset.richTextFormatLabel {
                                Text(formatLabel)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(JadePalette.deep)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(WeaveColorToken.jadePrimary.color.opacity(0.16), in: Capsule())
                            }
                            if index < 9 {
                                WeaveKeycapBadge("⌘\(index + 1)")
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        HStack(spacing: 5) {
                            if let sourceIcon {
                                Image(nsImage: sourceIcon)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 13, height: 13)
                                    .accessibilityHidden(true)
                            }
                            Text(detailText)
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.muted)
                                .monospacedDigit()
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)
                            if !isRowMasked && !asset.tags.isEmpty {
                                ForEach(asset.tags.prefix(2), id: \.self) { tag in
                                    Text("#\(tag)")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(JadePalette.deep)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(WeaveColorToken.jadePrimary.color.opacity(0.14), in: Capsule())
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .simultaneousGesture(TapGesture(count: 2).onEnded { copy(asset) })

            Button {
                Task { await store.togglePin(asset) }
            } label: {
                JadeIcon(
                    name: asset.isPinned ? .pinFilled : .pin,
                    size: 21,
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
        .frame(height: 76)
        .jadeSurface(.card, radius: 16, selected: isSelected)
        .jadeHoverTrigger()
        .onHover { hovering in
            if hovering {
                hoveredRowID = asset.id
            } else if hoveredRowID == asset.id {
                hoveredRowID = nil
            }
        }
        .onDrag { store.makeDragItemProvider(for: asset) }
        .jadeContextMenu {
            JadeMenuEntry.item(localize("capture.action.copy"), icon: .copy) {
                copy(asset)
            }
            if let text = asset.readableText, !store.mistEnabled {
                JadeMenuEntry.item(localize("clipboard.action.copyPlainText"), icon: .text) {
                    copy(asset, plainTextOnly: true)
                }
                JadeMenuEntry.item(localize("clipboard.action.edit"), icon: .pencil) {
                    beginEditing(asset, initialText: text)
                }
                let transforms = AssetContextDetector.applicableTransforms(for: text)
                if !transforms.isEmpty {
                    JadeMenuEntry.submenu(
                        localize("clipboard.action.transform"),
                        icon: .textClean,
                        items: transforms.map { kind in
                            JadeMenuEntry.item(localize(kind.localizationKey), id: "transform.\(kind.id)", icon: .textClean) {
                                runTransform(kind, on: asset, replaceInPlace: false)
                            }
                        }
                    )
                }
            }
            if asset.kind == .image, !store.mistEnabled {
                JadeMenuEntry.item(localize("clipboard.action.extractOCR"), icon: .ocr) {
                    runOCR(for: asset)
                }
            }
            JadeMenuEntry.divider(id: "clip.ctx.1.\(asset.id)")
            JadeMenuEntry.item(localize("desk.action.preview"), icon: .eye) {
                openQuickLook(for: asset)
            }
            JadeMenuEntry.item(localize("capture.action.collect"), icon: .download) {
                Task { await store.promoteToDesk(asset) }
            }
            JadeMenuEntry.item(localize("clipboard.queue.enqueue"), icon: .queue) {
                store.enqueueToPasteQueue([asset.id])
            }
            if let hint, !store.mistEnabled {
                JadeMenuEntry.item(localize(hint.localizationKey), icon: contextHintIcon(for: hint)) {
                    performContextAction(hint)
                }
            }
            JadeMenuEntry.item(
                localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"),
                icon: asset.isPinned ? .pinFilled : .pin
            ) {
                Task { await store.togglePin(asset) }
            }
            JadeMenuEntry.divider(id: "clip.ctx.2.\(asset.id)")
            JadeMenuEntry.item(localize("clipboard.action.delete"), icon: .trash, role: .destructive) {
                Task { await store.remove(asset) }
            }
        }
    }

    @ViewBuilder
    private func entryThumbnail(for asset: WeaveAsset, isMasked: Bool) -> some View {
        if let thumb = store.thumbnails[asset.id] {
            if isMasked {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(JadePalette.recessedWell)
                    JadeIcon(name: .mistVeil, size: 22, style: .relief)
                }
                .frame(width: 74, height: 52)
            } else {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 74, height: 52)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.65), lineWidth: 0.8) }
                    .accessibilityHidden(true)
            }
        } else {
            JadeGlyph(JadeIconName.forAsset(asset), size: 52)
        }
    }

    // MARK: - Right Inspector Column (`26.4%`)

    private var inspectorColumn: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let asset = selectedAsset {
                let contextHint = detectedHint(for: asset)
                let isMasked = store.mistEnabled && !isInspectorPeeking
                let copied = copiedAssetID == asset.id
                let sourceInfo = SourceAppMetadataResolver.shared.resolve(
                    bundleID: asset.sourceBundleID,
                    fallbackName: localize("app.name")
                )

                HStack(spacing: 6) {
                    JadeGlyph(JadeIconName.forAsset(asset), size: 38)
                    Text(filterTitle(for: asset.kind))
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    if !isMasked, let formatLabel = asset.richTextFormatLabel {
                        JadeTagPill(title: formatLabel, emphasis: .soft)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    Spacer(minLength: 4)
                    JadePill(
                        localize("detail.action.openWindow"),
                        icon: .openExternal,
                        height: 34,
                        horizontalPadding: 9
                    ) {
                        previewSheetAsset = asset
                    }
                }

                inspectorPreview(for: asset, height: 146, isMasked: isMasked)
                    .onHover { isInspectorPeeking = $0 }

                if !isMasked {
                    inspectorContextualBar(for: asset, contextHint: contextHint)
                    inspectorAliasAndTags(for: asset)
                }

                JadeSectionHeader(localize("detail.section.info"), showsRule: true)
                    .padding(.top, 2)

                VStack(spacing: 0) {
                    JadeDetailRow(title: localize("detail.field.type"), value: filterTitle(for: asset.kind), jadeIcon: .tag)
                    JadeDetailRow(
                        title: localize("detail.field.size"),
                        value: isMasked ? MistShieldMask.fixedPlaceholder : enrichedSizeSummary(for: asset),
                        jadeIcon: .actualSize
                    )
                    JadeDetailRow(title: localize("detail.field.time"), value: ClipboardStore.relativeTimeLabel(for: asset.updatedAt, localize: localize), jadeIcon: .clock)
                    JadeDetailRow(
                        title: localize("detail.field.source"),
                        value: isMasked ? MistShieldMask.fixedPlaceholder : sourceInfo.displayName,
                        jadeIcon: .sourceApp,
                        valueImage: isMasked ? nil : sourceInfo.icon
                    )
                }

                Spacer(minLength: 4)

                // Unified 5-tile icon-only carved jade inspector action dock (hover shows JadeTooltip)
                HStack(spacing: 4) {
                    JadeCaptionAction(
                        icon: copied ? .check : .copy,
                        title: localize(
                            copied
                                ? (transientFeedbackKey ?? (copiedAsPlainText ? "clipboard.copiedPlainText" : "clipboard.copied"))
                                : "capture.action.copy"
                        ),
                        height: 42,
                        selected: copied,
                        showsTitle: false
                    ) {
                        copy(asset)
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

                    JadeCaptionAction(
                        icon: .download,
                        title: localize("capture.action.collect"),
                        height: 42,
                        showsTitle: false
                    ) {
                        Task { await store.promoteToDesk(asset) }
                    }

                    JadeCaptionAction(
                        icon: .trash,
                        title: localize("clipboard.action.delete"),
                        height: 42,
                        showsTitle: false
                    ) {
                        Task { await store.remove(asset) }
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
                    JadeIcon(name: .clipboard, size: 36, style: .relief)
                    Text(localize("clipboard.empty.title"))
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
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: selectedAsset?.id)
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isInspectorPeeking)
    }

    @ViewBuilder
    private func inspectorContextualBar(for asset: WeaveAsset, contextHint: AssetContextHint?) -> some View {
        VStack(spacing: 6) {
            if let text = asset.readableText {
                HStack(spacing: 6) {
                    JadePill(
                        localize("clipboard.action.edit"),
                        icon: .pencil,
                        emphasis: .soft,
                        height: 30,
                        fullWidth: true
                    ) {
                        beginEditing(asset, initialText: text)
                    }

                    JadeCommandMenu(
                        title: localize("clipboard.action.transform"),
                        icon: .textClean,
                        material: .celadonJade,
                        height: 30,
                        fullWidth: true
                    ) {
                        AssetContextDetector.applicableTransforms(for: text).map { kind in
                            JadeMenuEntry.item(localize(kind.localizationKey), id: "inspector.transform.\(kind.id)", icon: .textClean) {
                                runTransform(kind, on: asset, replaceInPlace: false)
                            }
                        }
                    }
                }

                if asset.isRichText {
                    JadePill(
                        localize("clipboard.action.copyPlainText"),
                        icon: .text,
                        emphasis: .soft,
                        height: 30,
                        fullWidth: true
                    ) {
                        copy(asset, plainTextOnly: true)
                    }
                }
            } else if asset.kind == .image {
                let busy = store.ocrInFlightIDs.contains(asset.id)
                let hasOCR = asset.ocrText != nil
                JadePill(
                    localize(
                        busy
                            ? "clipboard.ocr.running"
                            : (hasOCR ? "clipboard.ocr.copyRecognized" : "clipboard.action.extractOCR")
                    ),
                    icon: .ocr,
                    emphasis: .soft,
                    height: 32,
                    fullWidth: true
                ) {
                    runOCR(for: asset)
                }
                .disabled(busy)
            }

            if let contextHint {
                if case .hexColor(_, let rgba) = contextHint {
                    ScrollView(.horizontal) {
                        HStack(spacing: 5) {
                            ForEach(ColorFormatOption.allCases) { format in
                                JadePill(format.shortLabel, emphasis: .soft, height: 26, horizontalPadding: 9) {
                                    let snippet = AssetContextDetector.formattedColor(rgba, as: format)
                                    if store.copyText(snippet) {
                                        transientFeedbackKey = "clipboard.copied"
                                        copiedAssetID = asset.id
                                    }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                } else {
                    JadePill(
                        localize(contextHint.localizationKey),
                        icon: contextHintIcon(for: contextHint),
                        emphasis: .soft,
                        height: 30,
                        fullWidth: true
                    ) {
                        performContextAction(contextHint)
                    }
                }
            }
        }
    }

    private func contextHintIcon(for hint: AssetContextHint) -> JadeIconName {
        switch hint {
        case .webURL: .openExternal
        case .prettyJSON: .jsonBraces
        case .hexColor: .eyedropper
        }
    }

    private func inspectorAliasAndTags(for asset: WeaveAsset) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                JadeTextField(
                    placeholder: localize("clipboard.alias.placeholder"),
                    text: $aliasDraft,
                    height: 28,
                    radius: 8,
                    onSubmit: {
                        let draft = aliasDraft
                        Task { _ = await store.updateAssetMetadata(asset, customAlias: draft, tags: asset.tags) }
                    }
                )
                if aliasDraft != (asset.customAlias ?? "") {
                    JadePill(localize("component.action.confirm"), emphasis: .soft, height: 24, horizontalPadding: 8) {
                        let draft = aliasDraft
                        Task { _ = await store.updateAssetMetadata(asset, customAlias: draft, tags: asset.tags) }
                    }
                }
            }

            HStack(spacing: 5) {
                if !asset.tags.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            ForEach(asset.tags, id: \.self) { tag in
                                JadeTagPill(title: "#\(tag)", emphasis: .soft) {
                                    Task { await store.removeTag(tag, from: asset) }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                JadeTextField(
                    placeholder: localize("clipboard.tags.addPlaceholder"),
                    text: $newTagDraft,
                    height: 28,
                    radius: 8,
                    onSubmit: {
                        let draft = newTagDraft
                        newTagDraft = ""
                        Task { await store.addTag(draft, to: asset) }
                    }
                )
                .frame(width: asset.tags.isEmpty ? nil : 94)
            }
        }
    }

    private var customMergeSeparatorSheet: some View {
        JadeSheetContainer(
            title: localize("clipboard.merge.custom"),
            icon: .merge,
            minWidth: 340,
            idealWidth: 360
        ) {
            JadeTextField(
                placeholder: localize("clipboard.merge.customPlaceholder"),
                text: $customMergeSeparator,
                monospaced: true,
                clearLabel: localize("component.search.clear")
            )
        } footer: {
            Spacer()
            JadePill(localize("component.action.cancel"), height: 32) {
                showingCustomMergeSheet = false
            }
            .keyboardShortcut(.cancelAction)
            JadePill(localize("component.action.confirm"), selected: true, height: 32) {
                let sep = customMergeSeparator
                let targets = multiSelectedAssets
                showingCustomMergeSheet = false
                Task { _ = await store.mergeAndCopy(targets, separator: sep) }
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder
    private func inspectorPreview(for asset: WeaveAsset, height: CGFloat, isMasked: Bool) -> some View {
        let contextHint = detectedHint(for: asset)
        if let thumb = store.thumbnails[asset.id] {
            if isMasked {
                ZStack {
                    JadeIcon(name: .mistVeil, size: 34, style: .relief)
                }
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .jadeSurface(.inset, radius: 13)
            } else {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.65), lineWidth: 0.9) }
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if case .hexColor(let rawHex, let rgba) = contextHint, !isMasked {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(rgba.swiftUIColor)
                                .frame(width: 26, height: 26)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.7), lineWidth: 1)
                                }
                            Text(rawHex)
                                .font(JadeTypography.code.weight(.semibold))
                                .foregroundStyle(JadePalette.ink)
                        }
                    }

                    Text(
                        isMasked
                            ? MistShieldMask.fixedPlaceholder
                            : (asset.defaultSearchableText.isEmpty ? asset.defaultDisplayTitle : asset.defaultSearchableText)
                    )
                    .font(asset.kind == .text ? JadeTypography.code : JadeTypography.body)
                    .foregroundStyle(JadePalette.ink)
                    .textSelection(.enabled)
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)
        }
    }

    private func snippetEditorSheet(for mode: ClipboardTextEditorMode) -> some View {
        let isCreating: Bool = {
            if case .createSnippet = mode { return true }
            return false
        }()
        return JadeSheetContainer(
            title: localize(isCreating ? "clipboard.snippet.new" : "clipboard.action.edit"),
            icon: isCreating ? .plus : .pencil,
            minWidth: 520,
            idealWidth: 520,
            headerTrailing: {
                if isCreating {
                    Toggle(localize("component.asset.pin"), isOn: $editorPinSnippet)
                        .toggleStyle(.jadeCheckbox)
                }
            }
        ) {
            JadeTextArea(text: $editorDraftText, monospaced: true, minHeight: 180)
        } footer: {
            let stats = AssetContextDetector.textStatistics(for: editorDraftText)
            Text(
                String(
                    format: localize("clipboard.stats.text"),
                    stats.characterCount,
                    stats.lineCount
                )
            )
            .font(JadeTypography.caption)
            .foregroundStyle(JadePalette.muted)
            .monospacedDigit()

            Spacer()

            JadePill(localize("component.action.cancel"), height: 34) {
                editorMode = nil
            }
            .keyboardShortcut(.cancelAction)

            if case .editAsset(let asset) = mode {
                JadePill(localize("clipboard.edit.saveAsNew"), emphasis: .soft, height: 34) {
                    let draft = editorDraftText
                    editorMode = nil
                    Task {
                        if let created = await store.updateTextAsset(asset, newText: draft, saveAsNew: true) {
                            selectedAssetID = created.id
                        }
                    }
                }
                .disabled(editorDraftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            JadePill(localize("component.action.confirm"), selected: true, height: 34) {
                let draft = editorDraftText
                let pin = editorPinSnippet
                editorMode = nil
                Task {
                    switch mode {
                    case .createSnippet:
                        if let created = await store.createSnippet(text: draft, pinned: pin) {
                            selectedAssetID = created.id
                        }
                    case .editAsset(let asset):
                        if let updated = await store.updateTextAsset(asset, newText: draft, saveAsNew: false) {
                            selectedAssetID = updated.id
                        }
                    }
                }
            }
            .disabled(editorDraftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    // MARK: - Helpers

    private func enrichedSizeSummary(for asset: WeaveAsset) -> String {
        let baseSize = ClipboardStore.formattedByteCount(asset.byteCount)
        if let text = asset.readableText {
            let stats = AssetContextDetector.textStatistics(for: text)
            let statsLabel = String(format: localize("clipboard.stats.text"), stats.characterCount, stats.lineCount)
            return "\(baseSize) · \(statsLabel)"
        }
        if asset.kind == .image, let meta = store.imageMetadata[asset.id] {
            return "\(meta.summaryLabel) · \(baseSize)"
        }
        return baseSize
    }

    private func beginEditing(_ asset: WeaveAsset, initialText: String) {
        editorDraftText = initialText
        editorMode = .editAsset(asset)
    }

    private func runTransform(_ kind: TextTransformKind, on asset: WeaveAsset, replaceInPlace: Bool) {
        Task {
            if await store.applyTransform(kind, to: asset, replaceInPlace: replaceInPlace) != nil {
                transientFeedbackKey = "clipboard.copied"
                copiedAssetID = asset.id
            }
        }
    }

    private func runOCR(for asset: WeaveAsset) {
        Task {
            if await store.extractTextFromImage(asset, copyToPasteboard: true) != nil {
                transientFeedbackKey = "capture.ocr.copied"
                copiedAssetID = asset.id
            }
        }
    }

    private func openQuickLook(for asset: WeaveAsset) {
        Task {
            let opened = await store.previewWithQuickLook(asset)
            if !opened {
                previewSheetAsset = asset
            }
        }
    }

    private func moveSelection(by offset: Int) -> KeyPress.Result {
        guard let selectedAsset, let index = displayedItems.firstIndex(where: { $0.id == selectedAsset.id }) else {
            return .ignored
        }
        let nextIndex = min(max(index + offset, 0), displayedItems.count - 1)
        selectedAssetID = displayedItems[nextIndex].id
        return .handled
    }

    private func copy(_ asset: WeaveAsset, plainTextOnly: Bool = false) {
        selectedAssetID = asset.id
        Task {
            // `yieldFocus: true` only hides/yields when Auto-Paste is enabled AND Accessibility is trusted (`CLP-11`, `MT-10`).
            let outcome = await store.pasteOrCopy(asset, plainTextOnly: plainTextOnly, yieldFocus: true)
            copiedAsPlainText = plainTextOnly
            transientFeedbackKey = outcome == .pastedDirectly ? "clipboard.pasted" : nil
            copiedAssetID = asset.id
        }
    }

    private func performContextAction(_ hint: AssetContextHint) {
        switch hint {
        case .hexColor(_, let rgba):
            _ = store.copyText(AssetContextDetector.swiftUIColorSnippet(for: rgba))
        case .prettyJSON(let formatted):
            _ = store.copyText(formatted)
        case .webURL(let url):
            NSWorkspace.shared.open(url)
        }
    }

    private func detectedHint(for asset: WeaveAsset) -> AssetContextHint? {
        guard asset.kind == .text || asset.kind == .link,
              let text = asset.readableText else {
            return nil
        }
        return AssetContextDetector.detect(in: text)
    }

    private func icon(for kind: AssetKind) -> JadeIconName {
        switch kind {
        case .text: .text
        case .image: .image
        case .file: .document
        case .link: .link
        }
    }

    private func filterTitle(for kind: AssetKind) -> String {
        switch kind {
        case .text: localize("clipboard.filter.text")
        case .image: localize("clipboard.filter.image")
        case .file: localize("clipboard.filter.file")
        case .link: localize("clipboard.filter.link")
        }
    }
}
