import SwiftUI
import WeavePluginKit
import WeaveDesignSystem

extension DeskHubView {
    func displayDiscoveryItem(_ asset: WeaveAsset, allowsPagination: Bool = true) {
        store.ensureThumbnail(for: asset)
        if allowsPagination, store.hasMoreItems, store.items.last?.id == asset.id {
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
