import SwiftUI
import WeavePluginKit
import WeaveDesignSystem

extension DeskHubView {
    func displayDiscoveryItem(_ asset: WeaveAsset) {
        store.ensureThumbnail(for: asset)
        if store.hasMoreItems, store.items.last?.id == asset.id {
            Task { await store.loadMoreItems() }
        }
    }

    var discoveryFilterTitles: [String] {
        var titles = filterOptions.map(\.title)
        if !store.mistEnabled { titles.append(localize("desk.discovery.missing")) }
        if store.revealedAssetIDs != nil { titles.append(localize("desk.discovery.revealed")) }
        return titles
    }

    func selectDiscoveryFilter(_ title: String) {
        if title == localize("desk.discovery.missing") {
            Task { await store.showMissingReferences() }
        } else if let option = filterOptions.first(where: { $0.title == title }) {
            Task { await store.setFilter(kind: option.kind) }
        }
    }

    func emptyDiscoveryTitle(filtered: Bool) -> String {
        if store.isCheckingReferences { return localize("desk.discovery.checking") }
        if store.referenceCheckFailed { return localize("desk.discovery.checkFailed") }
        if store.showsMissingReferences, store.searchText.isEmpty { return localize("desk.discovery.noMissing") }
        return localize(filtered ? "component.results.none" : "desk.empty.title")
    }

    @ViewBuilder
    var discoveryPageFooter: some View {
        if store.hasMoreItems {
            JadePill(localize("desk.discovery.loadMore"), height: 32) {
                Task { await store.loadMoreItems() }
            }
            .disabled(store.isLoadingMore)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
        }
    }
}

struct DeskMetadataEditor: View {
    let asset: WeaveAsset
    let store: DeskStore
    let localize: (String) -> String
    let close: @MainActor () -> Void
    @State private var alias: String
    @State private var tags: [String]
    @State private var newTag = ""
    @State private var saving = false
    @State private var saveFailed = false

    init(asset: WeaveAsset, store: DeskStore, localize: @escaping (String) -> String, close: @escaping @MainActor () -> Void) {
        self.asset = asset
        self.store = store
        self.localize = localize
        self.close = close
        _alias = State(initialValue: asset.customAlias ?? "")
        _tags = State(initialValue: asset.tags)
    }

    var body: some View {
        if !store.mistEnabled {
            JadeSheetContainer(title: localize("desk.discovery.editMetadata"), icon: .pencil, idealWidth: 390) {
                JadeTextField(placeholder: localize("clipboard.alias.placeholder"), text: $alias, autoFocusOnAppear: true)
                if !tags.isEmpty {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(tags, id: \.self) { tag in
                                JadeTagPill(title: tag) { tags.removeAll { $0 == tag } }
                            }
                        }
                    }
                }
                HStack {
                    JadeTextField(placeholder: localize("clipboard.tags.addPlaceholder"), text: $newTag, onSubmit: addTag)
                    JadeIconButton(icon: .plus, title: localize("desk.action.add"), size: 30) { addTag() }
                        .disabled(newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if saveFailed { Text(localize("desk.discovery.saveFailed")).foregroundStyle(JadePalette.muted) }
            } footer: {
                Spacer()
                JadeButton(localize("component.action.cancel"), variant: .secondary, action: close)
                JadeButton(localize("capture.action.save"), variant: .primary) {
                    guard !saving else { return }
                    addTag()
                    saving = true
                    Task {
                        let saved = await store.updateAssetMetadata(asset, customAlias: alias, tags: tags)
                        saving = false
                        if saved { close() } else { saveFailed = true }
                    }
                }
                .disabled(saving)
            }
        }
    }

    private func addTag() {
        tags = WeaveAsset.normalizedTags(tags + [newTag])
        newTag = ""
    }
}
