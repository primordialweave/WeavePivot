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
        let activeTags = mistEnabled ? [] : selectedTags
        return try await repository.queryPage(
            AssetQuery(scope: .deskResident, kind: selectedKind, searchText: searchText, limit: limit, tags: activeTags),
            after: cursor, reversed: isSortReversed, externalReferencesOnly: showsMissingReferences,
            sourceAvailability: showsMissingReferences ? .missingExternalFile : nil
        )
    }

    public func isTagSelected(_ tag: String) -> Bool {
        selectedTags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    public func setSelectedTags(_ tags: [String]) async {
        mistReloadTask?.cancel()
        mistReloadTask = nil
        let normalized = WeaveAsset.normalizedTags(tags)
        guard normalized != selectedTags || revealedAssetIDs != nil else { return }
        revealedAssetIDs = nil
        resetDiscoveryPaging()
        selectedTags = normalized
        await reload(refreshingCaptures: false)
    }

    public func toggleTagFilter(_ tag: String) async {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isTagSelected(trimmed) {
            let next = selectedTags.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
            await setSelectedTags(next)
        } else {
            await setSelectedTags(selectedTags + [trimmed])
        }
    }

    public func removeSelectedTag(_ tag: String) async {
        let next = selectedTags.filter { $0.caseInsensitiveCompare(tag) != .orderedSame }
        await setSelectedTags(next)
    }

    public func clearSelectedTags() async {
        guard !selectedTags.isEmpty else { return }
        await setSelectedTags([])
    }

    /// Lightweight refresh of Desk's tag-cloud inventory (e.g. when returning to the Desk tab after
    /// tagging a shared asset in Clipboard).
    public func refreshAvailableTags() async {
        let activeRepository = repository
        let privacy = privacyGeneration
        guard let tagCounts = try? await activeRepository.distinctTagCounts(scope: .deskResident, limit: .max),
              activeRepository === repository,
              privacy == privacyGeneration,
              !Task.isCancelled else {
            return
        }
        availableTagCounts = tagCounts
        if !selectedTags.isEmpty {
            let availableLower = Set(tagCounts.map(\.id))
            let pruned = selectedTags.filter { availableLower.contains($0.lowercased()) }
            if pruned != selectedTags {
                selectedTags = pruned
                resetDiscoveryPaging()
                await reload(refreshingCaptures: false)
            }
        }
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
        selectedTags = []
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
        selectedTags = []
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
            var detectedMissing: Set<UUID> = []
            var cursor: WeaveAsset?
            repeat {
                let page = try await activeRepository.queryPage(
                    AssetQuery(scope: .deskResident, limit: Self.discoveryPageSize),
                    after: cursor, externalReferencesOnly: true
                )
                guard !mistEnabled, scan == availabilityScanGeneration, !Task.isCancelled else { return }
                let ( _, pageMissing) = try await verifyReferencesWithMissingIDs(page, in: activeRepository)
                detectedMissing.formUnion(pageMissing)
                cursor = page.count == Self.discoveryPageSize ? page.last : nil
            } while cursor != nil && scan == availabilityScanGeneration
            guard scan == availabilityScanGeneration, !mistEnabled else { return }
            missingExternalAssetIDs = detectedMissing
            lastMissingScanAt = Date()
            await reload(refreshingCaptures: false)
        } catch {
            if scan == availabilityScanGeneration {
                referenceCheckFailed = true
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            }
        }
    }

    /// Lightweight off-main-thread probe across Desk external references to detect deleted source files
    /// and surface a non-intrusive cleanup prompt without altering the current filter or scroll position.
    @discardableResult
    public func scanMissingExternalReferences(force: Bool = false) async -> Set<UUID> {
        guard !mistEnabled else {
            missingExternalAssetIDs.removeAll()
            return []
        }
        if !force, Date().timeIntervalSince(lastMissingScanAt) < 2.0 {
            return missingExternalAssetIDs
        }
        backgroundMissingScanGeneration &+= 1
        let scan = backgroundMissingScanGeneration
        let activeRepository = repository
        let privacy = privacyGeneration
        var detectedMissing: Set<UUID> = []
        var updatedByID: [UUID: WeaveAsset] = [:]
        do {
            var cursor: WeaveAsset?
            repeat {
                let page = try await activeRepository.queryPage(
                    AssetQuery(scope: .deskResident, limit: Self.discoveryPageSize),
                    after: cursor, externalReferencesOnly: true
                )
                guard !mistEnabled, privacy == privacyGeneration,
                      scan == backgroundMissingScanGeneration,
                      activeRepository === repository, !Task.isCancelled else {
                    return missingExternalAssetIDs
                }
                let (changed, pageMissing) = try await verifyReferencesWithMissingIDs(page, in: activeRepository)
                detectedMissing.formUnion(pageMissing)
                for (id, asset) in changed {
                    updatedByID[id] = asset
                }
                cursor = page.count == Self.discoveryPageSize ? page.last : nil
            } while cursor != nil
            guard !mistEnabled, privacy == privacyGeneration,
                  scan == backgroundMissingScanGeneration,
                  activeRepository === repository, !Task.isCancelled else {
                return missingExternalAssetIDs
            }
            missingExternalAssetIDs = detectedMissing
            lastMissingScanAt = Date()
            if !updatedByID.isEmpty {
                for index in items.indices {
                    if let updated = updatedByID[items[index].id] {
                        items[index] = updated
                    }
                }
                if showsMissingReferences {
                    items.removeAll { $0.sourceAvailability != .missingExternalFile }
                    selection.prune(keeping: Set(items.map(\.id)))
                }
            }
            return detectedMissing
        } catch {
            return missingExternalAssetIDs
        }
    }

    /// Re-verifies Desk external references on disk and non-destructively removes only the broken
    /// `.deskResident` records whose source files no longer exist. External files and clipboard history
    /// are never touched.
    @discardableResult
    public func cleanMissingExternalReferences() async -> Int {
        guard !mistEnabled, !isCleaningMissingReferences else { return 0 }
        isCleaningMissingReferences = true
        defer { isCleaningMissingReferences = false }
        let missingIDs = await scanMissingExternalReferences(force: true)
        guard !missingIDs.isEmpty, !mistEnabled else { return 0 }
        await removeAssets(ids: missingIDs)
        missingExternalAssetIDs.subtract(missingIDs)
        lastMissingScanAt = Date()
        return missingIDs.count
    }

    public static func isStaleUnpinned(
        _ asset: WeaveAsset,
        olderThanDays days: Int,
        referenceDate: Date = Date()
    ) -> Bool {
        guard days > 0, !asset.isPinnedInDesk else { return false }
        let threshold = TimeInterval(days) * 86_400
        return referenceDate.timeIntervalSince(asset.updatedAt) >= threshold
    }

    /// Scans `.deskResident` assets for unpinned items older than `unpinnedCleanupReminderDays`.
    /// Runs on demand (tab activation, app foreground, or setting change) with zero background timers.
    @discardableResult
    public func scanStaleUnpinnedAssets(
        force: Bool = false,
        referenceDate: Date = Date()
    ) async -> Set<UUID> {
        guard !mistEnabled, let days = unpinnedCleanupReminderDays, days > 0 else {
            staleUnpinnedAssetIDs.removeAll()
            return []
        }
        if !force, referenceDate.timeIntervalSince(lastStaleUnpinnedScanAt) < 2.0 {
            return staleUnpinnedAssetIDs
        }
        staleUnpinnedScanGeneration &+= 1
        let generation = staleUnpinnedScanGeneration
        let activeRepository = repository
        let privacy = privacyGeneration
        lastStaleUnpinnedScanAt = referenceDate
        do {
            var detected: Set<UUID> = []
            var cursor: WeaveAsset?
            repeat {
                let page = try await activeRepository.queryPage(
                    AssetQuery(scope: .deskResident, limit: Self.discoveryPageSize),
                    after: cursor
                )
                guard !mistEnabled,
                      privacy == privacyGeneration,
                      generation == staleUnpinnedScanGeneration,
                      activeRepository === repository,
                      !Task.isCancelled else {
                    return staleUnpinnedAssetIDs
                }
                for asset in page where Self.isStaleUnpinned(asset, olderThanDays: days, referenceDate: referenceDate) {
                    detected.insert(asset.id)
                }
                cursor = page.count == Self.discoveryPageSize ? page.last : nil
            } while cursor != nil
            guard !mistEnabled,
                  privacy == privacyGeneration,
                  generation == staleUnpinnedScanGeneration,
                  activeRepository === repository else {
                return staleUnpinnedAssetIDs
            }
            staleUnpinnedAssetIDs = detected
            return detected
        } catch {
            return staleUnpinnedAssetIDs
        }
    }

    /// Reveals all stale unpinned `.deskResident` items so the user can inspect them before cleaning.
    public func showStaleUnpinnedAssets(referenceDate: Date = Date()) async {
        guard !mistEnabled, let days = unpinnedCleanupReminderDays, days > 0 else { return }
        let activeRepository = repository
        var staleAssets: [WeaveAsset] = []
        var cursor: WeaveAsset?
        do {
            repeat {
                let page = try await activeRepository.queryPage(
                    AssetQuery(scope: .deskResident, limit: Self.discoveryPageSize),
                    after: cursor
                )
                guard !mistEnabled, activeRepository === repository, !Task.isCancelled else { return }
                staleAssets.append(contentsOf: page.filter {
                    Self.isStaleUnpinned($0, olderThanDays: days, referenceDate: referenceDate)
                })
                cursor = page.count == Self.discoveryPageSize ? page.last : nil
            } while cursor != nil
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return
        }
        let orderedIDs = staleAssets
            .sorted { $0.updatedAt < $1.updatedAt }
            .map(\.id)
        staleUnpinnedAssetIDs = Set(orderedIDs)
        lastStaleUnpinnedScanAt = referenceDate
        guard !orderedIDs.isEmpty else { return }
        await revealAssets(ids: orderedIDs)
    }

    /// Re-verifies stale unpinned items and non-destructively removes ONLY those `.deskResident` records.
    /// Pinned items, external user files on disk, and clipboard history are never deleted.
    @discardableResult
    public func cleanStaleUnpinnedAssets(referenceDate: Date = Date()) async -> Int {
        guard !mistEnabled, !isCleaningStaleUnpinned else { return 0 }
        isCleaningStaleUnpinned = true
        defer { isCleaningStaleUnpinned = false }
        let staleIDs = await scanStaleUnpinnedAssets(force: true, referenceDate: referenceDate)
        guard !staleIDs.isEmpty, !mistEnabled else { return 0 }
        await removeAssets(ids: staleIDs)
        staleUnpinnedAssetIDs.subtract(staleIDs)
        lastStaleUnpinnedScanAt = referenceDate
        return staleIDs.count
    }

    func verifyReferences(_ assets: [WeaveAsset], in activeRepository: SQLiteAssetRepository) async throws -> [UUID: WeaveAsset] {
        try await verifyReferencesWithMissingIDs(assets, in: activeRepository).changed
    }

    func verifyReferencesWithMissingIDs(
        _ assets: [WeaveAsset],
        in activeRepository: SQLiteAssetRepository
    ) async throws -> (changed: [UUID: WeaveAsset], missingIDs: Set<UUID>) {
        let external = assets.filter { $0.payloadLocation.isExternalUserFile }
        guard !external.isEmpty, !mistEnabled else { return ([:], []) }
        let checks = await Task.detached(priority: .utility) {
            external.compactMap { asset -> (WeaveAsset, String, URL?)? in
                guard case let .externalReference(_, path) = asset.payloadLocation else { return nil }
                let available = ExternalAssetHelpers.resolveAvailableExternalURL(for: asset)
                return (asset, path, available)
            }
        }.value
        guard activeRepository === repository, !mistEnabled, !Task.isCancelled else { return ([:], []) }
        var changes: [(asset: WeaveAsset, availability: SourceAvailability)] = []
        var missingIDs: Set<UUID> = []
        let now = Date()
        for (asset, path, url) in checks {
            if externalURLCache.count >= Self.maxExternalURLCacheEntries { externalURLCache.removeAll(keepingCapacity: true) }
            externalURLCache[asset.id] = ExternalURLCacheEntry(
                fingerprint: asset.contentFingerprint, lastKnownPath: path, resolvedURL: url, cachedAt: now
            )
            let availability: SourceAvailability = url == nil ? .missingExternalFile : .available
            if availability == .missingExternalFile {
                missingIDs.insert(asset.id)
                missingExternalAssetIDs.insert(asset.id)
            } else {
                missingExternalAssetIDs.remove(asset.id)
            }
            if availability != asset.sourceAvailability { changes.append((asset, availability)) }
        }
        guard !changes.isEmpty else { return ([:], missingIDs) }
        let write = beginRepositoryWrite(on: activeRepository)
        defer { endRepositoryWrite(write) }
        try await activeRepository.recordDeskAvailability(changes)
        let updated = try await activeRepository.assets(ids: changes.map { $0.asset.id }, in: .deskResident)
        return (Dictionary(uniqueKeysWithValues: updated.map { ($0.id, $0) }), missingIDs)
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

    @discardableResult
    public func addTag(_ tag: String, to asset: WeaveAsset) async -> Bool {
        let next = WeaveAsset.normalizedTags(asset.tags + [tag])
        guard next != asset.tags else { return false }
        return await updateAssetMetadata(asset, customAlias: asset.customAlias ?? "", tags: next)
    }

    @discardableResult
    public func removeTag(_ tag: String, from asset: WeaveAsset) async -> Bool {
        let next = asset.tags.filter { $0.caseInsensitiveCompare(tag) != .orderedSame }
        guard next != asset.tags else { return false }
        return await updateAssetMetadata(asset, customAlias: asset.customAlias ?? "", tags: next)
    }
}
