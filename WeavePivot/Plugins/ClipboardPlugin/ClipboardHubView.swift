import AppKit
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
    @State private var selectedIndex: Int = 0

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
                        ForEach(Array(store.items.enumerated()), id: \.element.id) { index, asset in
                            clipRow(for: asset, index: index)
                        }
                    }
                    .padding(.vertical, CGFloat(WeaveSpacing.xxs.rawValue))
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.lg.rawValue))
        .background(WeaveColorToken.surfaceCanvas.color)
        .onKeyPress(.upArrow) {
            guard !store.items.isEmpty else { return .ignored }
            selectedIndex = max(0, selectedIndex - 1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard !store.items.isEmpty else { return .ignored }
            selectedIndex = min(store.items.count - 1, selectedIndex + 1)
            return .handled
        }
        .onKeyPress(.return) {
            guard !store.items.isEmpty else { return .ignored }
            let safeIndex = min(max(0, selectedIndex), store.items.count - 1)
            let chosen = store.items[safeIndex]
            Task { await store.copyBack(chosen) }
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "123456789")) { press in
            guard press.modifiers.contains(.command),
                  let firstChar = press.characters.first,
                  let num = Int(String(firstChar)),
                  (1...9).contains(num) else {
                return .ignored
            }
            let idx = num - 1
            guard idx < store.items.count else { return .ignored }
            selectedIndex = idx
            let chosen = store.items[idx]
            Task { await store.copyBack(chosen) }
            return .handled
        }
        .onChange(of: store.items.count) { _, newCount in
            if newCount == 0 {
                selectedIndex = 0
            } else if selectedIndex >= newCount {
                selectedIndex = newCount - 1
            }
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
                    Task { await store.clearClipboardHistory() }
                }
            )
            .padding(CGFloat(WeaveSpacing.md.rawValue))
        }
    }

    @ViewBuilder
    private func clipRow(for asset: WeaveAsset, index: Int) -> some View {
        let hint: AssetContextHint? = {
            guard asset.kind == .text || asset.kind == .link,
                  case .inlineText(let text) = asset.payloadLocation else {
                return nil
            }
            return AssetContextDetector.detect(in: text)
        }()

        let contextAction: (@MainActor () -> Void)? = hint.map { resolvedHint in
            { @MainActor in
                switch resolvedHint {
                case .hexColor(_, let rgba):
                    _ = store.copyText(AssetContextDetector.swiftUIColorSnippet(for: rgba))
                case .prettyJSON(let formatted):
                    _ = store.copyText(formatted)
                case .webURL(let url):
                    NSWorkspace.shared.open(url)
                }
            }
        }

        let shortcutHint = index < 9 ? "⌘\(index + 1)" : nil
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
            thumbnailImage: store.thumbnails[asset.id],
            isSelected: index == selectedIndex,
            shortcutHint: shortcutHint,
            contextActionTitle: hint.map { localize($0.localizationKey) },
            contextColorHex: hint?.colorHexValue,
            onContextAction: contextAction,
            onCopy: {
                selectedIndex = index
                Task { await store.copyBack(asset) }
            },
            onTogglePin: { Task { await store.togglePin(asset) } },
            onSendToDesk: { Task { await store.promoteToDesk(asset) } },
            onDelete: { Task { await store.remove(asset) } }
        )
        .onAppear {
            store.ensureThumbnail(for: asset)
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
