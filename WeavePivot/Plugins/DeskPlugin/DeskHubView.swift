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

    @State private var isDropTargeted = false
    @State private var pendingRemovalIDs: Set<UUID>?

    public init(
        store: DeskStore,
        localize: @escaping (String) -> String,
        onToggleMist: @escaping (Bool) -> Void = { _ in }
    ) {
        self.store = store
        self.localize = localize
        self.onToggleMist = onToggleMist
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                headerToolbar
                    .padding(.horizontal, CGFloat(WeaveSpacing.lg.rawValue))
                    .padding(.top, CGFloat(WeaveSpacing.md.rawValue))
                    .padding(.bottom, CGFloat(WeaveSpacing.sm.rawValue))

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
            BatchActionBar(
                selectedCount: count,
                selectedLabel: "\(count) \(localize("desk.selection.count"))",
                actions: [
                    BatchActionItem(
                        id: "desk.batch.export",
                        title: localize("desk.action.export"),
                        systemIcon: .fileExport,
                        variant: .primary
                    ) {
                        presentExportDestinationPanel()
                    },
                    BatchActionItem(
                        id: "desk.batch.clearSelection",
                        title: localize("component.action.cancel"),
                        systemIcon: .flowStop,
                        variant: .quiet
                    ) {
                        store.selection.clear()
                    },
                    BatchActionItem(
                        id: "desk.batch.remove",
                        title: localize("component.asset.removeReference"),
                        systemIcon: .clipboardClear,
                        variant: .destructive
                    ) {
                        pendingRemovalIDs = store.selection.selectedIDs
                    }
                ]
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
                    clearAccessibilityLabel: localize("component.search.clear")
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
                            missingBadgeText: localize("component.asset.missingSource"),
                            relocateTitle: localize("component.asset.relocate"),
                            removeTitle: localize("component.asset.removeReference"),
                            onSelect: { handleSelect(asset) },
                            onTogglePin: { Task { await store.togglePin(asset) } },
                            onRelocateMissing: { store.presentRelocatePanel(for: asset) },
                            onRemove: { pendingRemovalIDs = [asset.id] }
                        )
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
            WeaveIcons.system(model.systemIcon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(WeaveColorToken.jadeDeep.color)
                .frame(width: 24)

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
    }

    private func makeTileModel(for asset: WeaveAsset) -> AssetTileModel {
        AssetTileModel(
            id: asset.id,
            kind: asset.kind,
            title: asset.defaultDisplayTitle,
            summary: asset.defaultSearchableText,
            metadataText: ClipboardStore.formattedByteCount(asset.byteCount),
            isExternalReference: asset.payloadLocation.isExternalUserFile,
            isMissingSource: asset.sourceAvailability == .missingExternalFile,
            isPinned: asset.isPinned,
            isSelected: store.selection.selectedIDs.contains(asset.id),
            isDragSource: true,
            mistEnabled: store.mistEnabled
        )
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
