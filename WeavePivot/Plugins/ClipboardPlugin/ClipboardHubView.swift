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

private struct ClipboardSourceExclusion: Identifiable {
    let id: String
    let name: String
}

/// Searches and previews clipboard records with unified 3-column Jade layout (`15.6% / .infinity / 26.4%`).
public struct ClipboardHubView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var kindNamespace
    @Namespace private var smartGroupNamespace
    @Namespace private var sourceAppNamespace

    @Bindable var store: ClipboardStore
    let localize: (String) -> String
    private let onToggleMist: @MainActor (Bool) -> Void
    private let onSendToFlow: (@MainActor (Set<UUID>) -> Void)?
    private let matchingFlowsForAssets: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])?
    private let onRunFlowForAssets: (@MainActor (UUID, Set<UUID>) -> Void)?
    private let onExcludeSource: (@MainActor (String) -> Bool)?

    @State private var pendingClear: PendingClear?
    @State private var errorNotice: ClipboardErrorNotice?

    private struct PendingClear: Identifiable {
        let id = UUID()
        let filter: ClipboardHistoryRemoval
        let scopeTitle: String
        let count: Int
    }

    private struct ClipboardErrorNotice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    @State private var sourceExclusion: ClipboardSourceExclusion?
    @State private var confirmSourceHistoryRemoval = false
    @State private var sourceHistoryCount: Int?
    @State private var showsAllTags = false
    @State private var showsAllSources = false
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
        matchingFlowsForAssets: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])? = nil,
        onRunFlowForAssets: (@MainActor (UUID, Set<UUID>) -> Void)? = nil,
        onExcludeSource: (@MainActor (String) -> Bool)? = nil,
        localize: @escaping (String) -> String
    ) {
        self.store = store
        self.onToggleMist = onToggleMist ?? { store.setMistEnabled($0) }
        self.onSendToFlow = onSendToFlow
        self.matchingFlowsForAssets = matchingFlowsForAssets
        self.onRunFlowForAssets = onRunFlowForAssets
        self.onExcludeSource = onExcludeSource
        self.localize = localize
    }

    private var displayedItems: [WeaveAsset] {
        guard store.isSortReversed else { return store.items }
        let pinned = store.items.filter(\.isPinned)
        let unpinned = store.items.filter { !$0.isPinned }
        return Array(pinned.reversed()) + Array(unpinned.reversed())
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
        .jadeSpacebarQuickLook(isEnabled: canTriggerSpacebarQuickLook) {
            guard let selectedAsset else { return }
            openQuickLook(for: selectedAsset)
        }
        .onAppear { store.refreshCaptureState() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.refreshCaptureState()
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "123456789")) { press in
            guard press.modifiers.contains(.command),
                  let firstChar = press.characters.first,
                  let num = Int(String(firstChar)),
                  (1...9).contains(num) else {
                return .ignored
            }
            let idx = num - 1
            guard idx < displayedItems.count else { return .ignored }
            let formatOverride: Bool? = press.modifiers.contains(.shift) ? !store.settings.clipboardPrefersPlainText : nil
            copy(displayedItems[idx], plainTextOnly: formatOverride)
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
        .sheet(item: $pendingClear) { request in
            let scopeKey = request.filter == .unpinned ? "clipboard.clear.scopeCount" : "clipboard.clear.scopeCountWithPinned"
            ConfirmSheet(
                model: ConfirmSheetModel(
                    title: request.scopeTitle,
                    scopeSummary: String(format: localize(scopeKey), request.count),
                    externalFilesNotice: localize("clipboard.clear.preserveDesk"),
                    confirmTitle: localize("clipboard.clear.confirmAction"),
                    cancelTitle: localize("component.action.cancel")
                ),
                safeCancelFocus: true,
                onCancel: { pendingClear = nil },
                onConfirm: {
                    pendingClear = nil
                    Task {
                        await store.clearClipboardHistory(matching: request.filter)
                        if store.historyClearFailed {
                            errorNotice = ClipboardErrorNotice(
                                title: localize("clipboard.clear"),
                                message: localize("clipboard.clear.incomplete")
                            )
                        }
                    }
                }
            )
            .padding(16)
        }
        .sheet(item: $errorNotice) { notice in
            JadeAlertDialog(
                tone: .warning,
                title: notice.title,
                message: notice.message,
                confirmTitle: localize("component.action.confirm"),
                onConfirm: { errorNotice = nil }
            )
        }
        .sheet(item: $sourceExclusion) { source in
            sourceExclusionSheet(source)
        }
        .onChange(of: store.mistEnabled) { _, enabled in
            if enabled { sourceExclusion = nil }
        }
        .sheet(item: $previewSheetAsset) { asset in
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    JadeGlyph(JadeIconName.forAsset(asset), size: 32)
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
                LazyVStack(alignment: .leading, spacing: 10) {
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

                    // Smart groups match content, so their controls are hidden under Mist Shield.
                    if !store.mistEnabled {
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
                                } trailing: {
                                    JadeBadge(
                                        count: store.smartGroupCounts[group] ?? 0,
                                        style: isSelected ? .selected : .subtle,
                                        compact: true
                                    )
                                }
                            }
                        }
                        .padding(4)
                        .jadeSurface(.inset, radius: 14)
                    }

                    // Custom tags (`CLP-20`) — hidden under Mist Shield to avoid leaking user labels (`MT-21`)
                    if !store.mistEnabled && !store.availableTags.isEmpty {
                        JadeSectionHeader(localize("clipboard.tags.section"), showsRule: true)
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(store.availableTags.prefix(showsAllTags ? store.availableTags.count : 8), id: \.self) { tag in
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
                            if !showsAllTags && store.availableTags.count > 8 {
                                JadePill(localize("clipboard.filter.showAllTags"), height: 28) { showsAllTags = true }
                            }
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .jadeSurface(.inset, radius: 14)
                    }

                    // Source applications (`CLP-05`) — hidden under Mist Shield to avoid leaking source apps & counts (`MT-21`)
                    if !store.mistEnabled && !store.availableSourceApps.isEmpty {
                        JadeSectionHeader(localize("clipboard.filter.sources"), showsRule: true)
                        LazyVStack(spacing: 3) {
                            ForEach(store.availableSourceApps.prefix(showsAllSources ? store.availableSourceApps.count : 5)) { source in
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
                                        JadeIcon(name: .sourceApp, size: 16, style: .duoJade)
                                    }
                                } trailing: {
                                    JadeBadge(
                                        count: source.count,
                                        style: isSelected ? .selected : .subtle,
                                        compact: true
                                    )
                                }
                            }
                            if !showsAllSources && store.availableSourceApps.count > 5 {
                                JadeIconButton(
                                    icon: .more,
                                    title: localize("clipboard.filter.showAllSources"),
                                    size: .small
                                ) {
                                    withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                                        showsAllSources = true
                                    }
                                }
                                .controlSize(.small)
                                .padding(.vertical, 2)
                                .frame(maxWidth: .infinity, alignment: .center)
                            }
                        }
                        .padding(4)
                        .jadeSurface(.inset, radius: 14)
                    }
                }
            }
            .scrollIndicators(.hidden)

            VStack(spacing: 8) {
                if hasActiveFilter || store.searchMode == .regex {
                    JadePill(localize("clipboard.filter.clearAll"), icon: .xmark, height: 36, fullWidth: true) {
                        store.clearFilters()
                    }
                }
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
                } else if store.captureState == .recording || store.captureState == .skippingNextCopy {
                    JadeCommandMenu(
                        title: localize("clipboard.pause"),
                        icon: .pause,
                        height: 36,
                        fullWidth: true
                    ) {
                        JadeMenuEntry.item(localize("clipboard.pause.15m"), icon: .clock) {
                            store.pause(duration: 15 * 60)
                        }
                        JadeMenuEntry.item(localize("clipboard.pause.1h"), icon: .hourglass) {
                            store.pause(duration: 60 * 60)
                        }
                        JadeMenuEntry.divider(id: "clipboard.pause.divider")
                        JadeMenuEntry.item(localize("clipboard.pause.untilResume"), icon: .pause) {
                            store.pause(duration: nil)
                        }
                        if !store.isSkipNextCopyArmed {
                            JadeMenuEntry.divider(id: "clipboard.skipNext.divider")
                            JadeMenuEntry.item(localize("clipboard.action.skipNextCopy"), icon: .skipNext) {
                                store.skipNextCopy()
                            }
                        }
                    }
                }

                JadeCommandMenu(
                    title: localize("clipboard.clear"),
                    icon: .trash,
                    height: 36,
                    fullWidth: true
                ) {
                    JadeMenuEntry.item(localize("clipboard.clear.lastFive"), icon: .clock) {
                        prepareClear(.since(Date().addingTimeInterval(-5 * 60)), titleKey: "clipboard.clear.lastFive")
                    }
                    JadeMenuEntry.item(localize("clipboard.clear.lastFifteen"), icon: .clearRecent) {
                        prepareClear(.since(Date().addingTimeInterval(-15 * 60)), titleKey: "clipboard.clear.lastFifteen")
                    }
                    JadeMenuEntry.item(localize("clipboard.clear.onlyUnpinned"), icon: .clearUnpinned) {
                        prepareClear(.unpinned, titleKey: "clipboard.clear.onlyUnpinned")
                    }
                    JadeMenuEntry.divider(id: "clipboard.clear.divider")
                    JadeMenuEntry.item(localize("clipboard.clear.confirmTitle"), icon: .trash) {
                        prepareClear(.all, titleKey: "clipboard.clear.confirmTitle")
                    }
                }
                .disabled(store.totalClipboardCount == 0)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    private func prepareClear(_ filter: ClipboardHistoryRemoval, titleKey: String) {
        Task {
            guard let count = await store.clipboardHistoryCount(matching: filter) else {
                errorNotice = ClipboardErrorNotice(
                    title: localize("clipboard.clear"),
                    message: localize("clipboard.clear.incomplete")
                )
                return
            }
            guard count > 0 else {
                JadeToastPresenter.shared.show(localize("clipboard.clear.noMatches"), tone: .info)
                return
            }
            pendingClear = PendingClear(filter: filter, scopeTitle: localize(titleKey), count: count)
        }
    }

    // MARK: - Center Column (`.infinity`)

    private var historyColumn: some View {
        VStack(alignment: .leading, spacing: 9) {
            historyToolbar

            if store.isPaused || store.captureState.isAccessRestricted || store.isSkipNextCopyArmed {
                captureStateBanner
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
                        if hasActiveFilter || (!store.isPaused && !store.captureState.isAccessRestricted) {
                        Text(localize(!store.searchQuery.isEmpty && !store.isSearchRegexValid
                            ? "clipboard.search.invalidRegex"
                            : hasActiveFilter ? "component.results.tryAnotherSearch" : "clipboard.empty.subtitle"))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.muted)
                                .multilineTextAlignment(.center)
                        }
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
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.captureState)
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

            if !store.mistEnabled, let activeBundle = store.selectedSourceBundleID {
                let info = SourceAppMetadataResolver.shared.resolve(bundleID: activeBundle, fallbackName: activeBundle)
                JadeTagPill(title: info.displayName, emphasis: .soft) {
                    store.selectedSourceBundleID = nil
                }
            }

            if !store.mistEnabled, let group = store.selectedSmartGroup {
                JadeTagPill(title: localize(group.localizationKey), icon: group.jadeIcon, emphasis: .soft) {
                    store.selectedSmartGroup = nil
                }
            }

            if !store.mistEnabled, let tag = store.selectedTag {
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

    private var captureStateBanner: some View {
        HStack(spacing: 10) {
            JadeIcon(
                name: store.isPaused ? .pause : (store.captureState.isAccessRestricted ? .permissionKey : .skipNext),
                size: 20,
                style: .relief,
                material: .amberHoney
            )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(store.captureState.localizedTitle(using: localize))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                if store.captureState.isAccessRestricted {
                    let hint = store.captureState == .systemAccessRestricted(.notDetermined)
                        ? "clipboard.access.startHint" : "clipboard.access.systemLocation"
                    Text(localize(hint))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if store.isSkipNextCopyArmed && store.captureState != .skippingNextCopy {
                    Text(localize("clipboard.status.skippingNext"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
            }
            Spacer()
            if store.isPaused {
                JadePill(localize("clipboard.resume"), icon: .play, emphasis: .soft, height: 30, horizontalPadding: 11) {
                    store.resume()
                }
            } else if store.captureState == .systemAccessRestricted(.notDetermined) {
                JadePill(localize("clipboard.access.start"), icon: .play, emphasis: .soft, height: 30, horizontalPadding: 11) {
                    if store.requestInitialSystemAccess() == .systemAccessRestricted(.notDetermined) {
                        JadeToastPresenter.shared.show(localize("clipboard.access.copyFirstHint"), tone: .info, duration: 3.2)
                    }
                }
            } else if store.captureState.isAccessRestricted {
                JadePill(localize("clipboard.access.openSettings"), emphasis: .soft, height: 30, horizontalPadding: 11) {
                    store.openSystemSettingsForClipboardAccess()
                }
            }
            if store.isSkipNextCopyArmed {
                JadePill(localize("clipboard.action.cancelSkipNextCopy"), emphasis: .soft, height: 30, horizontalPadding: 11) {
                    store.cancelSkippingNextCopy()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 13)
        .accessibilityIdentifier("clipboard-capture-state")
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
                Task {
                    if let outcome = await store.popAndPasteNextFromQueue(yieldFocus: false) {
                        showCopyFeedback(outcome)
                    }
                }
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
                    mergeAndCopy(targets, separator: "\n")
                }
                JadeMenuEntry.item(localize("clipboard.merge.comma"), icon: .mergeComma) {
                    mergeAndCopy(targets, separator: ", ")
                }
                JadeMenuEntry.item(localize("clipboard.merge.space"), icon: .mergeSpace) {
                    mergeAndCopy(targets, separator: " ")
                }
                JadeMenuEntry.divider(id: "clipboard.merge.divider")
                JadeMenuEntry.item(localize("clipboard.merge.custom"), icon: .sliders) {
                    showingCustomMergeSheet = true
                }
            }

            JadePill(localize("clipboard.queue.enqueue"), icon: .queue, emphasis: .soft, height: 30, horizontalPadding: 10) {
                store.enqueueToPasteQueue(targets.map(\.id))
            }

            JadePill(localize("capture.action.collect"), icon: .saveToDesk, emphasis: .soft, height: 30, horizontalPadding: 10) {
                let ids = selectedAssetIDs
                selectedAssetIDs.removeAll()
                Task { await store.promoteBatchToDesk(ids) }
            }

            if let onSendToFlow {
                let matchingFlows = store.mistEnabled ? [] : (matchingFlowsForAssets?(targets) ?? [])
                if !matchingFlows.isEmpty, let onRunFlowForAssets {
                    JadeCommandMenu(
                        title: localize("desk.batch.sendToFlow"),
                        icon: .flow,
                        material: .celadonJade,
                        height: 30
                    ) {
                        for flow in matchingFlows.prefix(6) {
                            JadeMenuEntry.item(
                                flow.name,
                                id: "clip.batch.flow.\(flow.id.uuidString)",
                                icon: JadeIconName.resolve(flow.iconName, fallback: .flow)
                            ) {
                                let ids = selectedAssetIDs
                                selectedAssetIDs.removeAll()
                                onRunFlowForAssets(flow.id, ids)
                            }
                        }
                        JadeMenuEntry.divider(id: "clip.batch.flow.div")
                        JadeMenuEntry.item(localize("flow.action.openInStudio"), icon: .openExternal) {
                            let ids = selectedAssetIDs
                            selectedAssetIDs.removeAll()
                            onSendToFlow(ids)
                        }
                    }
                } else {
                    JadePill(localize("desk.batch.sendToFlow"), icon: .flow, emphasis: .soft, height: 30, horizontalPadding: 10) {
                        let ids = selectedAssetIDs
                        selectedAssetIDs.removeAll()
                        onSendToFlow(ids)
                    }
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
        let buckets = ClipboardTimelineGrouper.group(displayedItems, oldestFirst: store.isSortReversed)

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
                if store.hasMoreHistory {
                    JadePill(localize("component.action.more"), icon: .chevronDown, height: 34) {
                        store.loadMoreHistory()
                    }
                    .padding(.vertical, 6)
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
        .onKeyPress(characters: CharacterSet(charactersIn: "c")) { press in
            guard isHistoryFocused, press.modifiers == .command, let selectedAsset else { return .ignored }
            if selectedAssetIDs.count > 1 {
                mergeAndCopy(multiSelectedAssets, separator: "\n")
            } else {
                copy(selectedAsset, allowDirectPaste: false)
            }
            return .handled
        }
        .onKeyPress(keys: [.return]) { press in
            guard let selectedAsset else { return .ignored }
            if selectedAssetIDs.count > 1 {
                mergeAndCopy(multiSelectedAssets, separator: "\n", allowDirectPaste: true)
            } else {
                let formatOverride: Bool? = press.modifiers.contains(.shift) ? !store.settings.clipboardPrefersPlainText : nil
                copy(selectedAsset, plainTextOnly: formatOverride)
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
                                    .foregroundStyle(JadeMaterial.amberHoney.resolvedSoftSelectionSpec(for: colorScheme).foreground)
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
                copy(asset, allowDirectPaste: false)
            }
            if !store.mistEnabled, store.settings.clipboardPrefersPlainText, asset.isRichText || asset.kind == .link {
                JadeMenuEntry.item(localize("clipboard.action.copyOriginalFormat"), icon: .copyRichFormat) {
                    copy(asset, plainTextOnly: false, allowDirectPaste: false)
                }
            }
            if let text = asset.readableText, !store.mistEnabled {
                JadeMenuEntry.item(localize("clipboard.action.copyPlainText"), icon: .text) {
                    copy(asset, plainTextOnly: true, allowDirectPaste: false)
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
                            JadeMenuEntry.item(localize(kind.localizationKey), id: "transform.\(kind.id)", icon: JadeIconName.resolve(kind.iconName, fallback: .textClean)) {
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
            JadeMenuEntry.item(localize("capture.action.collect"), icon: .saveToDesk) {
                Task { await store.promoteToDesk(asset) }
            }
            JadeMenuEntry.item(localize("clipboard.queue.enqueue"), icon: .queue) {
                store.enqueueToPasteQueue([asset.id])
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
                                id: "clip.ctx.flow.\(flow.id.uuidString)",
                                icon: JadeIconName.resolve(flow.iconName, fallback: .flow)
                            ) {
                                onRunFlowForAssets(flow.id, [asset.id])
                            }
                        } + [
                            JadeMenuEntry.divider(id: "clip.ctx.flow.div.\(asset.id)"),
                            JadeMenuEntry.item(
                                localize("flow.action.openInStudio"),
                                id: "clip.ctx.flow.open.\(asset.id)",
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
            if !store.mistEnabled, onExcludeSource != nil,
               let bundleID = asset.sourceBundleID, !bundleID.isEmpty,
               bundleID != Bundle.main.bundleIdentifier,
               !store.settings.excludedClipboardBundleIDs.contains(bundleID) {
                JadeMenuEntry.item(localize("clipboard.exclude.action"), icon: .shield) {
                    let info = SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: bundleID)
                    confirmSourceHistoryRemoval = false
                    sourceHistoryCount = nil
                    sourceExclusion = ClipboardSourceExclusion(id: bundleID, name: info.displayName)
                }
            }
            JadeMenuEntry.divider(id: "clip.ctx.2.\(asset.id)")
            JadeMenuEntry.item(localize("clipboard.action.delete"), icon: .trash, role: .destructive) {
                Task { await store.remove(asset) }
            }
        }
    }

    @ViewBuilder
    private func sourceExclusionSheet(_ source: ClipboardSourceExclusion) -> some View {
        if confirmSourceHistoryRemoval {
            let scope: String = if let sourceHistoryCount {
                String(format: localize("clipboard.exclude.clearScopeCount"), sourceHistoryCount, source.name)
            } else {
                String(format: localize("clipboard.exclude.clearScope"), source.name)
            }
            ConfirmSheet(
                model: ConfirmSheetModel(
                    title: localize("clipboard.exclude.clearTitle"),
                    scopeSummary: scope,
                    externalFilesNotice: localize("component.confirm.externalSafe"),
                    confirmTitle: localize("clipboard.exclude.stopAndClear"),
                    cancelTitle: localize("component.action.cancel")
                ),
                safeCancelFocus: true,
                onCancel: { sourceExclusion = nil },
                onConfirm: { finishSourceExclusion(source, clearHistory: true) }
            )
            .padding(16)
        } else {
            JadeSheetContainer(
                title: String(format: localize("clipboard.exclude.title"), source.name),
                icon: .shield,
                iconMaterial: .amberHoney,
                minWidth: 460,
                idealWidth: 520
            ) {
                Text(localize("clipboard.exclude.scope"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            } footer: {
                Spacer()
                JadeButton(localize("component.action.cancel"), variant: .secondary) {
                    sourceExclusion = nil
                }
                .keyboardShortcut(.cancelAction)
                JadeButton(localize("clipboard.exclude.stopAndClearMenu"), variant: .destructive) {
                    confirmSourceHistoryRemoval = true
                }
                JadeButton(localize("clipboard.exclude.stopOnly"), variant: .primary) {
                    finishSourceExclusion(source, clearHistory: false)
                }
                .keyboardShortcut(.defaultAction)
            }
            .task(id: source.id) {
                let count = await store.clipboardHistoryCount(matching: .source(source.id))
                guard !Task.isCancelled, sourceExclusion?.id == source.id else { return }
                sourceHistoryCount = count
            }
        }
    }

    private func finishSourceExclusion(_ source: ClipboardSourceExclusion, clearHistory: Bool) {
        sourceExclusion = nil
        guard !store.mistEnabled else { return }
        guard onExcludeSource?(source.id) == true else {
            errorNotice = ClipboardErrorNotice(
                title: localize("clipboard.exclude.action"),
                message: localize("clipboard.exclude.saveFailed")
            )
            return
        }
        if clearHistory {
            Task {
                await store.clearClipboardHistory(matching: .source(source.id))
                if store.historyClearFailed {
                    errorNotice = ClipboardErrorNotice(
                        title: localize("clipboard.exclude.clearTitle"),
                        message: localize("clipboard.clear.incomplete")
                    )
                }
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
                let icon = JadeIconName.forAsset(asset)
                let isVideo = icon == .video
                let isDocumentCrop = asset.kind == .file && !isVideo && icon != .image
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 74, height: 52, alignment: isDocumentCrop ? .top : .center)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay {
                        if isVideo {
                            JadeVideoPlayBadge(diameter: 22)
                        }
                    }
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

                inspectorPreview(for: asset, height: 152, isMasked: isMasked)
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
                        jadeIcon: .fileSize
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
                        copy(asset, allowDirectPaste: false)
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
                        icon: .saveToDesk,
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
                            JadeMenuEntry.item(localize(kind.localizationKey), id: "inspector.transform.\(kind.id)", icon: JadeIconName.resolve(kind.iconName, fallback: .textClean)) {
                                runTransform(kind, on: asset, replaceInPlace: false)
                            }
                        }
                    }
                }

                if store.settings.clipboardPrefersPlainText, asset.isRichText || asset.kind == .link {
                    JadePill(
                        localize("clipboard.action.copyOriginalFormat"),
                        icon: .copyRichFormat,
                        emphasis: .soft,
                        height: 30,
                        fullWidth: true
                    ) {
                        copy(asset, plainTextOnly: false, allowDirectPaste: false)
                    }
                } else if asset.isRichText {
                    JadePill(
                        localize("clipboard.action.copyPlainText"),
                        icon: .text,
                        emphasis: .soft,
                        height: 30,
                        fullWidth: true
                    ) {
                        copy(asset, plainTextOnly: true, allowDirectPaste: false)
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
                mergeAndCopy(targets, separator: sep)
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    private var canTriggerSpacebarQuickLook: Bool {
        selectedAsset != nil
            && !store.mistEnabled
            && pendingClear == nil
            && errorNotice == nil
            && sourceExclusion == nil
            && previewSheetAsset == nil
            && editorMode == nil
            && !showingCustomMergeSheet
    }

    @ViewBuilder
    private func inspectorPreview(for asset: WeaveAsset, height: CGFloat, isMasked: Bool) -> some View {
        JadeInspectorArtifactPreviewCard(
            asset: asset,
            height: height,
            thumbnail: isMasked ? nil : store.thumbnails[asset.id],
            isMasked: isMasked,
            displayTitle: asset.preferredDisplayTitle,
            displayBody: asset.defaultSearchableText.isEmpty ? asset.defaultDisplayTitle : asset.defaultSearchableText,
            fileFallbackIcon: JadeIconName.forAsset(asset),
            onOpenURL: { NSWorkspace.shared.open($0) }
        )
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
        guard !store.mistEnabled else { return }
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

    private func copy(_ asset: WeaveAsset, plainTextOnly: Bool? = nil, allowDirectPaste: Bool = true) {
        selectedAssetID = asset.id
        let asPlainText = asset.usesPlainTextForClipboardCopy(
            defaultPreference: store.settings.clipboardPrefersPlainText,
            override: plainTextOnly
        )
        Task {
            let outcome = await store.pasteOrCopy(
                asset, plainTextOnly: asPlainText, yieldFocus: allowDirectPaste, allowDirectPaste: allowDirectPaste
            )
            guard let feedbackKey = outcome.successMessageKey(plainTextOnly: asPlainText) else {
                if outcome.failureMessageKey != nil {
                    copiedAssetID = nil
                    showCopyFeedback(outcome)
                }
                return
            }
            copiedAsPlainText = asPlainText
            transientFeedbackKey = feedbackKey
            copiedAssetID = asset.id
        }
    }

    private func mergeAndCopy(_ assets: [WeaveAsset], separator: String, allowDirectPaste: Bool = false) {
        Task {
            if let outcome = await store.mergeAndCopy(
                assets, separator: separator, yieldFocus: allowDirectPaste, allowDirectPaste: allowDirectPaste
            ) {
                showCopyFeedback(outcome)
            }
        }
    }

    private func showCopyFeedback(_ outcome: DirectPasteOutcome) {
        if let failureKey = outcome.failureMessageKey {
            JadeToastPresenter.shared.show(localize(failureKey), tone: .error)
        } else if let successKey = outcome.successMessageKey() {
            JadeToastPresenter.shared.show(localize(successKey), duration: 1.2)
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

    private func filterTitle(for kind: AssetKind) -> String {
        switch kind {
        case .text: localize("clipboard.filter.text")
        case .image: localize("clipboard.filter.image")
        case .file: localize("clipboard.filter.file")
        case .link: localize("clipboard.filter.link")
        }
    }
}
