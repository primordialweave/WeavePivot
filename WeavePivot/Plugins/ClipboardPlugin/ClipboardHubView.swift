import SwiftUI

public enum ClipboardFilterChip: Hashable, Sendable {
    case all
    case kind(AssetKind)
    case pinned
}

/// V0.1 Clipboard Hub workspace view composed strictly from `DesignSystem/Components/` (ADR-014 / User Rule #5).
public struct ClipboardHubView: View {
    @Bindable var store: ClipboardStore
    let localize: (String) -> String

    @State private var showingClearConfirm = false

    public init(store: ClipboardStore, localize: @escaping (String) -> String) {
        self.store = store
        self.localize = localize
    }

    private var chipSelection: Binding<ClipboardFilterChip> {
        Binding(
            get: {
                if store.pinnedOnly { return .pinned }
                if let kind = store.selectedKind { return .kind(kind) }
                return .all
            },
            set: { next in
                switch next {
                case .all:
                    store.pinnedOnly = false
                    store.selectedKind = nil
                case .kind(let kind):
                    store.pinnedOnly = false
                    store.selectedKind = kind
                case .pinned:
                    store.selectedKind = nil
                    store.pinnedOnly = true
                }
            }
        )
    }

    private var chipItems: [FilterChipItem<ClipboardFilterChip>] {
        [
            FilterChipItem(id: .all, title: localize("clipboard.filter.all"), count: store.totalClipboardCount),
            FilterChipItem(id: .kind(.text), title: localize("clipboard.filter.text"), count: store.allCountsByKind[.text] ?? 0),
            FilterChipItem(id: .kind(.image), title: localize("clipboard.filter.image"), count: store.allCountsByKind[.image] ?? 0),
            FilterChipItem(id: .kind(.file), title: localize("clipboard.filter.file"), count: store.allCountsByKind[.file] ?? 0),
            FilterChipItem(id: .kind(.link), title: localize("clipboard.filter.link"), count: store.allCountsByKind[.link] ?? 0),
            FilterChipItem(id: .pinned, title: localize("clipboard.filter.pinned"), count: store.pinnedClipboardCount)
        ]
    }

    public var body: some View {
        VStack(spacing: CGFloat(WeaveSpacing.md.rawValue)) {
            toolbarBar

            FilterChipBar(items: chipItems, selection: chipSelection)
                .frame(maxWidth: .infinity, alignment: .leading)

            if store.items.isEmpty {
                EmptyStateView(
                    title: localize("clipboard.empty.title"),
                    subtitle: localize("clipboard.empty.subtitle"),
                    systemIcon: .clipboardHistory
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                        ForEach(store.items) { asset in
                            ClipRow(
                                model: ClipRowModel(
                                    id: asset.id,
                                    kind: asset.kind,
                                    summary: asset.defaultDisplayTitle,
                                    relativeTimeText: ClipboardStore.relativeTimeLabel(for: asset.updatedAt),
                                    sizeText: ClipboardStore.formattedByteCount(asset.byteCount),
                                    isPinned: asset.isPinned,
                                    mistEnabled: store.mistEnabled
                                ),
                                onCopy: { Task { await store.copyBack(asset) } },
                                onTogglePin: { Task { await store.togglePin(asset) } },
                                onSendToDesk: { Task { await store.promoteToDesk(asset) } },
                                onDelete: { Task { await store.remove(asset) } }
                            )
                        }
                    }
                    .padding(.vertical, CGFloat(WeaveSpacing.xxs.rawValue))
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.lg.rawValue))
        .background(WeaveColorToken.surfaceCanvas.color)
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
                    Task { await store.clearClipboardHistory() }
                }
            )
            .padding(CGFloat(WeaveSpacing.md.rawValue))
        }
    }

    private var toolbarBar: some View {
        WeaveGlassGroup(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                WeaveSearchField(
                    query: $store.searchQuery,
                    placeholder: localize("clipboard.search.placeholder"),
                    clearAccessibilityLabel: localize("component.search.clear")
                )

                StatusBadge(
                    kind: store.isPaused ? .paused : .running,
                    text: localize(store.isPaused ? "clipboard.status.paused" : "clipboard.status.live")
                )

                if store.isPaused {
                    JadeButton(localize("clipboard.resume"), systemIcon: .flowStart, variant: .primary, surfaceStyle: .glass) {
                        store.resume()
                    }
                } else {
                    Menu {
                        Button(localize("clipboard.pause.15m")) { store.pause(duration: 15 * 60) }
                        Button(localize("clipboard.pause.1h")) { store.pause(duration: 60 * 60) }
                        Button(localize("clipboard.pause.untilResume")) { store.pause(duration: nil) }
                    } label: {
                        HStack(spacing: 6) {
                            WeaveIcons.system(.flowPause)
                            Text(localize("clipboard.pause"))
                        }
                        .font(WeaveTypography.caption.font.weight(.medium))
                        .foregroundStyle(WeaveColorToken.textPrimary.color)
                        .padding(.horizontal, CGFloat(WeaveSpacing.sm.rawValue))
                        .frame(minHeight: 28)
                        .weaveGlassSurface(in: Capsule(), tinted: false, interactive: true)
                    }
                    .menuStyle(.borderlessButton)
                }

                JadeButton(
                    localize("island.action.mist"),
                    systemIcon: store.mistEnabled ? .archiveEncrypted : .capturePreview,
                    variant: store.mistEnabled ? .primary : .secondary,
                    surfaceStyle: .glass
                ) {
                    store.setMistEnabled(!store.mistEnabled)
                }

                JadeButton(
                    localize("clipboard.clear"),
                    systemIcon: .clipboardClear,
                    variant: .destructive,
                    surfaceStyle: .solid
                ) {
                    showingClearConfirm = true
                }
                .disabled(store.totalClipboardCount == 0)
            }
        }
    }
}
