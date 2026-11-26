import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum DeskFilterChip: Hashable, Sendable {
    case all
    case kind(AssetKind)
}

/// Full Weave Desk staging workspace (`DESK-01`, `DESK-02`, ADR-009, ADR-015):
/// Grid/List layout, Finder drop-in & drag-out, missing-source relocation, batch actions,
/// non-destructive confirmation, and TaskEngine progress tracking.
public struct DeskHubView: View {
    @Bindable var store: DeskStore
    let localize: (String) -> String
    let onToggleMist: (Bool) -> Void
    let onSendToFlow: (@MainActor (Set<UUID>) -> Void)?
    let onRunRuleSuggestion: (@MainActor (FlowRuleSuggestion) -> Void)?
    let onDisableRuleSuggestions: (@MainActor () -> Void)?

    @State private var isDropTargeted = false
    @State private var pendingRemovalIDs: Set<UUID>?
    @State private var quickPreviewAsset: WeaveAsset?
    @FocusState private var isSearchFocused: Bool

    public init(
        store: DeskStore,
        localize: @escaping (String) -> String,
        onToggleMist: @escaping (Bool) -> Void = { _ in },
        onSendToFlow: (@MainActor (Set<UUID>) -> Void)? = nil,
        onRunRuleSuggestion: (@MainActor (FlowRuleSuggestion) -> Void)? = nil,
        onDisableRuleSuggestions: (@MainActor () -> Void)? = nil
    ) {
        self.store = store
        self.localize = localize
        self.onToggleMist = onToggleMist
        self.onSendToFlow = onSendToFlow
        self.onRunRuleSuggestion = onRunRuleSuggestion
        self.onDisableRuleSuggestions = onDisableRuleSuggestions
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                headerToolbar
                    .padding(.horizontal, CGFloat(WeaveSpacing.lg.rawValue))
                    .padding(.top, CGFloat(WeaveSpacing.md.rawValue))
                    .padding(.bottom, CGFloat(WeaveSpacing.sm.rawValue))

                ruleSuggestionBanner
                taskListSection
                contentArea
            }
            .background(WeaveColorToken.surfaceCanvas.color)

            batchBarOverlay
        }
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
            guard !store.selection.selectedIDs.isEmpty else { return .ignored }
            store.selection.clear()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "fF")) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            isSearchFocused = true
            return .handled
        }
        .onKeyPress(.space) {
            guard !isSearchFocused else { return .ignored }
            if quickPreviewAsset != nil {
                quickPreviewAsset = nil
                return .handled
            }
            let target = store.items.first(where: { store.selection.selectedIDs.contains($0.id) }) ?? store.items.first
            guard let target else { return .ignored }
            store.ensureThumbnail(for: target)
            quickPreviewAsset = target
            return .handled
        }
        .onKeyPress(.delete) {
            guard !store.selection.selectedIDs.isEmpty else { return .ignored }
            pendingRemovalIDs = store.selection.selectedIDs
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "aA")) { press in
            guard press.modifiers.contains(.command), !store.items.isEmpty else { return .ignored }
            store.selection.selectAll(store.items.map(\.id))
            return .handled
        }
        .task {
            await store.reload()
        }
    }

    private var removalSheetPresented: Binding<Bool> {
        Binding(
            get: { pendingRemovalIDs != nil },
            set: { if !$0 { pendingRemovalIDs = nil } }
        )
    }

    @ViewBuilder
    private var ruleSuggestionBanner: some View {
        if let suggestion = store.activeRuleSuggestion {
            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                StatusBadge(kind: .info, text: localize(suggestion.titleKey))
                Spacer()
                JadeButton(localize(suggestion.actionTitleKey), systemIcon: .flowStart, variant: .primary) {
                    onRunRuleSuggestion?(suggestion)
                }
                JadeButton(localize("auto.rule.action.mute"), variant: .quiet) {
                    onDisableRuleSuggestions?()
                }
                Button {
                    store.dismissRuleSuggestion()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WeaveColorToken.textSecondary.color)
                }
                .buttonStyle(.plain)
                .frame(width: 24, height: 24)
                .accessibilityLabel(localize("component.action.cancel"))
            }
            .padding(.horizontal, CGFloat(WeaveSpacing.sm.rawValue))
            .padding(.vertical, CGFloat(WeaveSpacing.xs.rawValue))
            .weaveSolidCard(radius: .sm, surface: .surfacePanelSubtle)
            .padding(.horizontal, CGFloat(WeaveSpacing.lg.rawValue))
            .padding(.bottom, CGFloat(WeaveSpacing.sm.rawValue))
        }
    }

    @ViewBuilder
    private var taskListSection: some View {
        if !store.visibleTaskRecords.isEmpty {
            VStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                ForEach(store.visibleTaskRecords) { record in
                    TaskProgressRow(
                        model: TaskProgressDisplayModel(
                            record: record,
                            title: localize("desk.task.export")
                        ),
                        statusText: localize(taskStatusKey(for: record.state)),
                        cancelTitle: localize("component.action.cancel"),
                        retryTitle: localize("component.action.retry"),
                        onCancel: {
                            Task { await store.cancelTask(id: record.id) }
                        }
                    )
                }
            }
            .padding(.horizontal, CGFloat(WeaveSpacing.lg.rawValue))
            .padding(.bottom, CGFloat(WeaveSpacing.sm.rawValue))
        }
    }

    @ViewBuilder
    private var batchBarOverlay: some View {
        if !store.selection.selectedIDs.isEmpty {
            let count = store.selection.selectedIDs.count
            let batchItems: [BatchActionItem] = {
                var list: [BatchActionItem] = [
                    BatchActionItem(
                        id: "desk.batch.export",
                        title: localize("desk.action.export"),
                        systemIcon: .fileExport,
                        variant: .primary
                    ) {
                        presentExportDestinationPanel()
                    }
                ]
                if let onSendToFlow {
                    list.append(
                        BatchActionItem(
                            id: "desk.batch.sendToFlow",
                            title: localize("desk.batch.sendToFlow"),
                            systemIcon: .flowStart,
                            variant: .secondary
                        ) {
                            onSendToFlow(store.selection.selectedIDs)
                        }
                    )
                }
                list.append(
                    BatchActionItem(
                        id: "desk.batch.clearSelection",
                        title: localize("component.action.cancel"),
                        systemIcon: .flowStop,
                        variant: .quiet
                    ) {
                        store.selection.clear()
                    }
                )
                list.append(
                    BatchActionItem(
                        id: "desk.batch.remove",
                        title: localize("desk.batch.removeKeepOriginal"),
                        systemIcon: .clipboardClear,
                        variant: .destructive
                    ) {
                        pendingRemovalIDs = store.selection.selectedIDs
                    }
                )
                return list
            }()
            BatchActionBar(
                selectedCount: count,
                selectedLabel: "\(count) \(localize("desk.selection.count"))",
                actions: batchItems
            )
            .padding(.bottom, CGFloat(WeaveSpacing.lg.rawValue))
        }
    }

    @ViewBuilder
    private var dropTargetOverlay: some View {
        if isDropTargeted {
            let shape = RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.lg.value), style: .continuous)
            shape
                .fill(WeaveColorToken.jadePrimary.color.opacity(0.08))
                .overlay(shape.strokeBorder(WeaveColorToken.borderJadeFocus.color, lineWidth: 2))
                .padding(CGFloat(WeaveSpacing.xs.rawValue))
                .allowsHitTesting(false)
        }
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

    private var headerToolbar: some View {
        VStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                WeaveSearchField(
                    query: Binding(
                        get: { store.searchText },
                        set: { store.searchText = $0 }
                    ),
                    placeholder: localize("desk.search.placeholder"),
                    clearAccessibilityLabel: localize("component.search.clear"),
                    focus: $isSearchFocused
                ) { committed in
                    Task { await store.updateSearch(committed) }
                }

                Picker("", selection: $store.viewMode) {
                    Image(systemName: "square.grid.2x2")
                        .tag(DeskViewMode.grid)
                        .accessibilityLabel(localize("desk.view.grid"))
                    Image(systemName: "list.bullet")
                        .tag(DeskViewMode.list)
                        .accessibilityLabel(localize("desk.view.list"))
                }
                .pickerStyle(.segmented)
                .frame(width: 84)

                JadeButton(
                    localize("island.action.mist"),
                    systemIcon: store.mistEnabled ? .archiveEncrypted : .capturePreview,
                    variant: store.mistEnabled ? .primary : .secondary,
                    surfaceStyle: .glass
                ) {
                    onToggleMist(!store.mistEnabled)
                }

                JadeButton(
                    localize("desk.action.import"),
                    systemIcon: .fileImport,
                    variant: .secondary,
                    surfaceStyle: .glass
                ) {
                    presentImportPanel()
                }
            }

            FilterChipBar(
                items: [
                    FilterChipItem(id: .all, title: localize("clipboard.filter.all")),
                    FilterChipItem(id: .kind(.file), title: localize("clipboard.filter.file")),
                    FilterChipItem(id: .kind(.image), title: localize("clipboard.filter.image")),
                    FilterChipItem(id: .kind(.text), title: localize("clipboard.filter.text")),
                    FilterChipItem(id: .kind(.link), title: localize("clipboard.filter.link"))
                ],
                selection: Binding<DeskFilterChip>(
                    get: { store.selectedKind.map(DeskFilterChip.kind) ?? .all },
                    set: { next in
                        let kind: AssetKind? = switch next {
                        case .all: nil
                        case .kind(let k): k
                        }
                        Task { await store.setFilter(kind: kind) }
                    }
                )
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var contentArea: some View {
        if store.items.isEmpty {
            EmptyStateView(
                title: localize("desk.empty.title"),
                subtitle: localize("desk.empty.subtitle"),
                featureIcon: .weaveDesk,
                actionTitle: localize("desk.action.import"),
                onAction: { presentImportPanel() }
            )
        } else if store.viewMode == .grid {
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: CGFloat(WeaveSpacing.md.rawValue))],
                    spacing: CGFloat(WeaveSpacing.md.rawValue)
                ) {
                    ForEach(store.items) { asset in
                        AssetTile(
                            model: makeTileModel(for: asset),
                            thumbnailImage: store.thumbnails[asset.id],
                            missingBadgeText: localize("component.asset.missingSource"),
                            relocateTitle: localize("component.asset.relocate"),
                            removeTitle: localize("component.asset.removeReference"),
                            onSelect: { handleSelect(asset) },
                            onTogglePin: { Task { await store.togglePin(asset) } },
                            onRelocateMissing: { store.presentRelocatePanel(for: asset) },
                            onRemove: { pendingRemovalIDs = [asset.id] }
                        )
                        .onAppear {
                            store.ensureThumbnail(for: asset)
                        }
                        .onDrag {
                            store.dragItemProvider(for: asset)
                        }
                    }
                }
                .padding(CGFloat(WeaveSpacing.lg.rawValue))
                .padding(.bottom, store.selection.selectedIDs.isEmpty ? 0 : 72)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    ForEach(store.items) { asset in
                        deskListRow(asset)
                            .onDrag {
                                store.dragItemProvider(for: asset)
                            }
                    }
                }
                .padding(CGFloat(WeaveSpacing.lg.rawValue))
                .padding(.bottom, store.selection.selectedIDs.isEmpty ? 0 : 72)
            }
        }
    }

    private func deskListRow(_ asset: WeaveAsset) -> some View {
        let model = makeTileModel(for: asset)
        return HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            if let thumb = store.thumbnails[asset.id], !(store.mistEnabled) {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                WeaveIcons.system(model.systemIcon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    .frame(width: 24)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                    .font(WeaveTypography.body.font.weight(.medium))
                    .foregroundStyle(WeaveColorToken.textPrimary.color)
                    .lineLimit(1)
                Text(model.visibleSummary(isPeeking: false))
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                    .lineLimit(1)
            }

            Spacer()

            if asset.sourceAvailability == .missingExternalFile {
                StatusBadge(kind: .warning, text: localize("component.asset.missingSource"))
                JadeButton(localize("component.asset.relocate"), variant: .secondary) {
                    store.presentRelocatePanel(for: asset)
                }
            }

            Text(model.metadataText)
                .font(WeaveTypography.compactLabel.monospacedDigitFont)
                .foregroundStyle(WeaveColorToken.textSecondary.color)

            Button {
                Task { await store.togglePin(asset) }
            } label: {
                WeaveIcons.system(.clipboardPin)
                    .font(.system(size: 12))
                    .foregroundStyle(asset.isPinned ? WeaveColorToken.jadePrimary.color : WeaveColorToken.textSecondary.color)
            }
            .buttonStyle(.plain)

            Button {
                pendingRemovalIDs = [asset.id]
            } label: {
                WeaveIcons.system(.clipboardClear)
                    .font(.system(size: 12))
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, CGFloat(WeaveSpacing.md.rawValue))
        .padding(.vertical, CGFloat(WeaveSpacing.sm.rawValue))
        .weaveSolidCard(radius: .sm, selected: model.isSelected)
        .contentShape(Rectangle())
        .onTapGesture {
            handleSelect(asset)
        }
        .onAppear {
            store.ensureThumbnail(for: asset)
        }
    }

    private func makeTileModel(for asset: WeaveAsset) -> AssetTileModel {
        let formattedSize = ClipboardStore.formattedByteCount(asset.byteCount)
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

    private func quickPreviewSheet(for asset: WeaveAsset) -> some View {
        let model = makeTileModel(for: asset)
        let revealURL = store.resolveExternalFileURL(for: asset)
        return VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.md.rawValue)) {
            HStack {
                WeaveIcons.system(model.systemIcon)
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                Text(model.title)
                    .font(WeaveTypography.body.font.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                StatusBadge(
                    kind: asset.sourceAvailability == .missingExternalFile ? .warning : .info,
                    text: localize(model.isExternalReference ? "desk.preview.externalRef" : "desk.preview.managedCopy")
                )
            }

            if let thumb = store.thumbnails[asset.id], !store.mistEnabled {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 460, maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
                    .frame(maxWidth: .infinity)
            } else {
                Text(model.visibleSummary(isPeeking: false))
                    .font(WeaveTypography.body.font)
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                    .lineLimit(6)
                    .padding(CGFloat(WeaveSpacing.sm.rawValue))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(WeaveColorToken.surfacePanelSubtle.color, in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
            }

            HStack {
                Text(model.metadataText)
                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                Spacer()
                if let revealURL {
                    JadeButton(localize("desk.preview.revealInFinder"), systemIcon: .fileFolder, variant: .secondary) {
                        NSWorkspace.shared.activateFileViewerSelecting([revealURL])
                    }
                }
                JadeButton(localize("component.action.confirm"), variant: .primary) {
                    quickPreviewAsset = nil
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.lg.rawValue))
        .frame(minWidth: 460)
        .background(WeaveColorToken.surfaceCanvas.color)
    }

    private func handleSelect(_ asset: WeaveAsset) {
        let flags = NSApp?.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift) {
            store.selection.extendRange(to: asset.id, in: store.items.map(\.id))
        } else if flags.contains(.command) {
            store.selection.toggle(asset.id)
        } else {
            store.selection.toggle(asset.id)
        }
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        for provider in fileProviders {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let resolvedURL: URL?
                if let data = item as? Data {
                    resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolvedURL = url
                } else {
                    resolvedURL = nil
                }
                guard let resolvedURL else { return }
                Task { @MainActor in
                    _ = await store.ingestDroppedURLs([resolvedURL])
                }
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
