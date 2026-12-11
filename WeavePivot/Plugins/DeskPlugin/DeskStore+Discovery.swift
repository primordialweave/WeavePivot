import Foundation
import WeavePluginKit
import WeaveKernelCore

extension DeskStore {
    func resetDiscoveryPaging() {
        reloadGeneration &+= 1
        discoveryLimit = Self.discoveryPageSize
        discoveryCursor = nil
        hasMoreItems = false
        isLoadingMore = false
        isReloading = false
    }

    func clearDiscoveryScope() {
        availabilityScanGeneration &+= 1
        isCheckingReferences = false
        referenceCheckFailed = false
        showsMissingReferences = false
        revealedAssetIDs = nil
    }

    func fetchDiscoveryPage(
        from repository: SQLiteAssetRepository, after cursor: WeaveAsset? = nil, limit: Int?
    ) async throws -> [WeaveAsset] {
        try await repository.queryPage(
            AssetQuery(scope: .deskResident, kind: selectedKind, searchText: searchText, limit: limit),
            after: cursor, reversed: isSortReversed, externalReferencesOnly: showsMissingReferences,
            sourceAvailability: showsMissingReferences ? .missingExternalFile : nil
        )
    }

    public func loadMoreItems() async {
        guard hasMoreItems, !isReloading, !isLoadingMore, let cursor = discoveryCursor,
              !(mistEnabled && !searchText.isEmpty) else { return }
        let generation = reloadGeneration
        let activeRepository = repository
        isLoadingMore = true
        defer { if generation == reloadGeneration { isLoadingMore = false } }
        do {
            let rows = try await fetchDiscoveryPage(from: activeRepository, after: cursor, limit: Self.discoveryPageSize + 1)
            guard generation == reloadGeneration, activeRepository === repository else { return }
            let page = rows.prefix(Self.discoveryPageSize)
            var seen = Set(items.map(\.id))
            items.append(contentsOf: page.filter { seen.insert($0.id).inserted })
            discoveryCursor = page.last
            discoveryLimit = max(discoveryLimit, items.count)
            hasMoreItems = rows.count > Self.discoveryPageSize
        } catch {
            if generation == reloadGeneration { lastErrorMessage = LogRedactor.redact(error.localizedDescription) }
        }
    }

    /// Explicit Select All includes offscreen matches in the current filtered library.
    /// Loading metadata in bulk is reserved for this user action; ordinary scrolling stays paged.
    public func selectAllMatching() async {
        guard revealedAssetIDs == nil, hasMoreItems else {
            selection.selectAll(items.map(\.id))
            return
        }
        await reload(refreshingCaptures: false, selectingAllMatches: true)
    }

    /// A federated search never borrows the Desk's active filter or paginated display buffer.
    public func searchLibrary(_ query: String, limit: Int) async -> [WeaveAsset] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mistEnabled, !trimmed.isEmpty, limit > 0 else { return [] }
        let activeRepository = repository
        let privacy = privacyGeneration
        let rows = try? await activeRepository.queryPage(
            AssetQuery(scope: .deskResident, searchText: trimmed, limit: limit), includingSubstrings: true
        )
        guard !mistEnabled, privacy == privacyGeneration, !Task.isCancelled, activeRepository === repository else { return [] }
        return rows ?? []
    }

    /// Reveals an explicitly ordered selection independently of its position in the library.
    public func revealAssets(ids: [UUID]) async {
        guard !mistEnabled else { return }
        clearDiscoveryScope()
        resetDiscoveryPaging()
        selectedKind = nil
        searchText = ""
        revealedAssetIDs = ids
        items = []
        selection.selectAll(ids)
        await reload(refreshingCaptures: false)
    }

    /// Explicitly rechecks the Desk's external references in bounded batches. Ordinary searches
    /// only consult SQLite; an unplugged device is never mounted to satisfy a probe.
    public func showMissingReferences() async {
        guard !mistEnabled else { return }
        clearDiscoveryScope()
        resetDiscoveryPaging()
        selectedKind = nil
        searchText = ""
        items = []
        showsMissingReferences = true
        isCheckingReferences = true
        selection.clear()
        let scan = availabilityScanGeneration
        let activeRepository = repository
        defer { if scan == availabilityScanGeneration { isCheckingReferences = false } }
        await reload(refreshingCaptures: false)
        do {
            var cursor: WeaveAsset?
            repeat {
                let page = try await activeRepository.queryPage(
                    AssetQuery(scope: .deskResident, limit: Self.discoveryPageSize),
                    after: cursor, externalReferencesOnly: true
                )
                guard !mistEnabled, scan == availabilityScanGeneration, !Task.isCancelled else { return }
                _ = try await verifyReferences(page, in: activeRepository)
                cursor = page.count == Self.discoveryPageSize ? page.last : nil
            } while cursor != nil && scan == availabilityScanGeneration
            guard scan == availabilityScanGeneration else { return }
            await reload(refreshingCaptures: false)
        } catch {
            if scan == availabilityScanGeneration {
                referenceCheckFailed = true
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            }
        }
    }

    func verifyReferences(_ assets: [WeaveAsset], in activeRepository: SQLiteAssetRepository) async throws -> [UUID: WeaveAsset] {
        let external = assets.filter { $0.payloadLocation.isExternalUserFile }
        guard !external.isEmpty, !mistEnabled else { return [:] }
        let checks = await Task.detached(priority: .utility) {
            external.compactMap { asset -> (WeaveAsset, String, URL?)? in
                guard case let .externalReference(bookmark, path) = asset.payloadLocation else { return nil }
                let target = ExternalAssetHelpers.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: path)
                let available = target.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
                return (asset, path, available)
            }
        }.value
        guard activeRepository === repository, !mistEnabled, !Task.isCancelled else { return [:] }
        var changes: [(asset: WeaveAsset, availability: SourceAvailability)] = []
        let now = Date()
        for (asset, path, url) in checks {
            if externalURLCache.count >= Self.maxExternalURLCacheEntries { externalURLCache.removeAll(keepingCapacity: true) }
            externalURLCache[asset.id] = ExternalURLCacheEntry(
                fingerprint: asset.contentFingerprint, lastKnownPath: path, resolvedURL: url, cachedAt: now
            )
            let availability: SourceAvailability = url == nil ? .missingExternalFile : .available
            if availability != asset.sourceAvailability { changes.append((asset, availability)) }
        }
        guard !changes.isEmpty else { return [:] }
        let write = beginRepositoryWrite(on: activeRepository)
        defer { endRepositoryWrite(write) }
        try await activeRepository.recordDeskAvailability(changes)
        let updated = try await activeRepository.assets(ids: changes.map { $0.asset.id }, in: .deskResident)
        return Dictionary(uniqueKeysWithValues: updated.map { ($0.id, $0) })
    }

    public func inspectReference(_ asset: WeaveAsset) async {
        let activeRepository = repository
        let generation = reloadGeneration
        guard !mistEnabled, asset.payloadLocation.isExternalUserFile else { return }
        do {
            let changes = try await verifyReferences([asset], in: activeRepository)
            guard generation == reloadGeneration, activeRepository === repository, !mistEnabled,
                  let updated = changes[asset.id],
                  let index = items.firstIndex(where: { $0.id == asset.id }) else { return }
            if showsMissingReferences && updated.sourceAvailability != .missingExternalFile {
                items.remove(at: index)
                selection.prune(keeping: Set(items.map(\.id)))
            } else {
                items[index] = updated
            }
        } catch {
            if activeRepository === repository { lastErrorMessage = LogRedactor.redact(error.localizedDescription) }
        }
    }

    @discardableResult
    public func updateAssetMetadata(_ asset: WeaveAsset, customAlias: String, tags: [String]) async -> Bool {
        guard !mistEnabled, asset.scopes.contains(.deskResident) else { return false }
        let activeRepository = repository
        let write = beginRepositoryWrite(on: activeRepository)
        defer { endRepositoryWrite(write) }
        do {
            guard try await activeRepository.updateMetadata(
                id: asset.id, customAlias: customAlias, tags: tags, in: .deskResident, ifUnchangedSince: asset
            ) != nil, activeRepository === repository else { return false }
            await reload()
            return true
        } catch {
            if activeRepository === repository { lastErrorMessage = LogRedactor.redact(error.localizedDescription) }
            return false
        }
    }
}
