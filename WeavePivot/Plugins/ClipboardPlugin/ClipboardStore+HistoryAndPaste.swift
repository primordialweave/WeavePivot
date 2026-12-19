import AppKit
import Foundation
import ImageIO
import Observation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Unified state store coordinating local SQLite FTS5 persistence, memory-only mode switching,

@MainActor
extension ClipboardStore {
    /// Updates the tracked external frontmost application bundle ID for Follow Frontmost App (`CLP-P1-08`).
    public func updateActiveExternalApp(bundleID: String?) {
        let trimmed = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized: String? = (trimmed?.isEmpty == false && trimmed != Bundle.main.bundleIdentifier) ? trimmed : nil
        guard activeExternalBundleID != normalized else { return }
        activeExternalBundleID = normalized
        if followFrontmostApp && !mistEnabled {
            scheduleHistoryReload()
        }
    }

    public func clearFilters() {
        suppressFilterReload = true
        selectedKind = nil
        selectedSourceBundleID = nil
        followFrontmostApp = false
        selectedSmartGroup = nil
        selectedTags = []
        selectedBoardID = nil
        pinnedOnly = false
        searchQuery = ""
        searchMode = .standard
        suppressFilterReload = false
        scheduleHistoryReload()
    }

    func loadMoreHistory() {
        historyLimit += 200
        scheduleHistoryReload(resetLimit: false)
    }

    func scheduleHistoryReload(debounce: Bool = false, resetLimit: Bool = true) {
        guard !suppressFilterReload else { return }
        if resetLimit { historyLimit = 200 }
        historyGeneration &+= 1
        historyReloadTask?.cancel()
        historyReloadTask = Task { [weak self] in
            if debounce {
                try? await Task.sleep(for: .milliseconds(150))
            }
            guard !Task.isCancelled else { return }
            await self?.reloadHistory()
        }
    }

    public func reload() async {
        inventoryGeneration &+= 1
        let generation = inventoryGeneration
        let repository = self.repository
        let deskRepository = self.deskRepository
        do {
            let summary = try await repository.summaryCounts(scope: .clipboardHistory)
            let sources = try await repository.distinctSourceBundleIDs(scope: .clipboardHistory, limit: .max)
            let tagCounts = try await repository.distinctTagCounts(scope: .clipboardHistory, limit: .max)
            let tags = tagCounts.map(\.tag)
            let recentClipboard = try await repository.overlayInventory(in: .clipboardHistory, limit: 60)
            let desk = try await deskRepository.overlayInventory(in: .deskResident, limit: 60)
            let countedAt = Date()
            let smartCounts: [ClipboardSmartGroup: Int]
            let fetchedBoardCounts: [UUID: Int]
            if summary.totalCount > 0 {
                let sqlCounts = try await repository.smartGroupCounts(scope: .clipboardHistory, now: countedAt)
                fetchedBoardCounts = try await repository.boardCounts(scope: .clipboardHistory)
                guard generation == inventoryGeneration, repository === self.repository, !Task.isCancelled else { return }
                smartCounts = [
                    .today: sqlCounts.today,
                    .code: sqlCounts.code,
                    .color: sqlCounts.color,
                    .link: sqlCounts.link,
                    .email: sqlCounts.email
                ]
            } else {
                smartCounts = [:]
                fetchedBoardCounts = [:]
            }
            guard generation == inventoryGeneration, repository === self.repository, !Task.isCancelled else { return }

            totalClipboardCount = summary.totalCount
            pinnedClipboardCount = summary.pinnedCount
            allCountsByKind = summary.countsByKind
            smartGroupCounts = smartCounts
            boardCounts = fetchedBoardCounts
            smartGroupCountsDay = countedAt
            availableSourceApps = sources
            availableTagCounts = tagCounts
            availableTags = tags
            suppressFilterReload = true
            if let activeSource = selectedSourceBundleID, !sources.contains(where: { $0.bundleID == activeSource }) {
                selectedSourceBundleID = nil
            }
            if !selectedTags.isEmpty {
                let availableLower = Set(tags.map { $0.lowercased() })
                let pruned = selectedTags.filter { availableLower.contains($0.lowercased()) }
                if pruned != selectedTags {
                    selectedTags = pruned
                }
            }
            if let activeBoard = selectedBoardID,
               !settings.clipboardPinboards.contains(where: { $0.id == activeBoard }) {
                selectedBoardID = nil
            }
            suppressFilterReload = false

            self.recentClipboard = recentClipboard
            deskItems = desk
            publishSearchCatalog(clipboard: recentClipboard, desk: desk)
            historyReloadTask?.cancel()
            historyReloadTask = nil
            await reloadHistory()
            syncEphemeralBurnTimer()
        } catch {
            guard generation == inventoryGeneration, repository === self.repository, !Task.isCancelled else { return }
            lastErrorSummary = LogRedactor.redact(error.localizedDescription)
        }
    }

    func reloadHistory() async {
        historyGeneration &+= 1
        let generation = historyGeneration
        let repository = self.repository
        let masked = mistEnabled
        let group = masked ? nil : selectedSmartGroup
        let activeTags = masked ? [] : selectedTags
        let boardID = masked ? nil : selectedBoardID
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = searchMode
        let reversed = isSortReversed
        let limit = historyLimit

        var nlPlan: ClipboardNLSearchPlan? = nil
        if !masked && mode == .naturalLanguage && !query.isEmpty {
            let sourceCandidates = availableSourceApps.map { source in
                let info = SourceAppMetadataResolver.shared.resolve(
                    bundleID: source.bundleID,
                    fallbackName: source.bundleID
                )
                return ClipboardSourceAppCandidate(bundleID: source.bundleID, displayName: info.displayName)
            }
            let parsed = await intelligenceService.parseNaturalLanguageQuery(
                query,
                availableSources: sourceCandidates,
                userEnabled: settings.clipboardOnDeviceIntelligenceEnabled,
                mistEnabled: masked
            )
            guard generation == historyGeneration, repository === self.repository, !Task.isCancelled else { return }
            nlPlan = parsed
            activeNLSearchPlan = parsed
        } else {
            activeNLSearchPlan = nil
        }

        let effectiveKind = selectedKind ?? nlPlan?.kind
        let effectiveSource = effectiveSourceBundleID ?? nlPlan?.resolvedSourceBundleID
        let sqlSmartBit: Int? = group?.sqlBit ?? nlPlan?.smartGroup?.sqlBit
        let nlTimeBounds = nlPlan?.timeWindow?.dateBounds(now: Date())
        let sqlUpdatedSince: Date? = (group == .today)
            ? Calendar.current.startOfDay(for: Date())
            : nlTimeBounds?.since
        let nlKeywords = nlPlan?.keywords ?? []
        let sqlSearchText: String?
        if !masked && !query.isEmpty {
            switch mode {
            case .standard:
                sqlSearchText = query
            case .naturalLanguage:
                sqlSearchText = nlKeywords.first
            case .regex:
                sqlSearchText = nil
            }
        } else {
            sqlSearchText = nil
        }
        let needsNLPostFilter = nlTimeBounds?.before != nil || nlKeywords.count > 1
        let needsSwiftPostFilter = (mode == .regex && !query.isEmpty) || (masked && !query.isEmpty) || needsNLPostFilter
        let sqlLimit: Int? = (!reversed && !needsSwiftPostFilter) ? limit + 1 : nil
        do {
            let assets = try await repository.query(AssetQuery(
                scope: .clipboardHistory,
                kind: effectiveKind,
                searchText: sqlSearchText,
                sourceBundleID: effectiveSource,
                pinnedOnly: pinnedOnly,
                limit: sqlLimit,
                smartGroupBit: sqlSmartBit,
                updatedSince: sqlUpdatedSince,
                tags: activeTags,
                boardID: boardID
            ))
            guard generation == historyGeneration, repository === self.repository, !Task.isCancelled else { return }
            let filteredMatches: [WeaveAsset]
            if mode == .naturalLanguage, needsNLPostFilter {
                filteredMatches = assets.filter { asset in
                    if let before = nlTimeBounds?.before, asset.updatedAt >= before {
                        return false
                    }
                    for kw in nlKeywords {
                        if !ClipboardAdvancedMatcher.matches(asset: asset, query: kw, mode: .standard, mistEnabled: false) {
                            return false
                        }
                    }
                    return true
                }
            } else if needsSwiftPostFilter {
                filteredMatches = await Self.filterSearchAssets(assets, query: query, mode: mode, masked: masked, group: nil, tag: nil)
                guard generation == historyGeneration, repository === self.repository, !Task.isCancelled else { return }
            } else {
                filteredMatches = assets
            }
            let rankQuery = (mode == .naturalLanguage) ? (nlKeywords.first ?? "") : query
            let matches = (!masked && !rankQuery.isEmpty)
                ? Self.prioritizeAliasMatches(filteredMatches, query: rankQuery)
                : filteredMatches
            hasMoreHistory = matches.count > limit
            if reversed {
                // Keep pinned items anchored even when slicing oldest-first pagination windows.
                let pinned = matches.filter(\.isPinnedInClipboard)
                let unpinned = matches.filter { !$0.isPinnedInClipboard }
                let keptPinned = Array(pinned.prefix(limit))
                let remainingSlots = max(0, limit - keptPinned.count)
                let keptUnpinned = remainingSlots > 0 ? Array(unpinned.suffix(remainingSlots)) : []
                items = keptPinned + keptUnpinned
            } else {
                items = Array(matches.prefix(limit))
            }
            pruneInMemoryCaches()
        } catch {
            guard generation == historyGeneration, repository === self.repository, !Task.isCancelled else { return }
            lastErrorSummary = LogRedactor.redact(error.localizedDescription)
        }
    }

    nonisolated private static func filterSearchAssets(
        _ assets: [WeaveAsset],
        query: String,
        mode: ClipboardSearchMode = .standard,
        masked: Bool,
        group: ClipboardSmartGroup? = nil,
        tag: String? = nil
    ) async -> [WeaveAsset] {
        guard !query.isEmpty || group != nil || tag != nil else { return assets }
        let worker = Task.detached(priority: .userInitiated) {
            let regex = !query.isEmpty && mode == .regex ? ClipboardAdvancedMatcher.compiledRegex(for: query) : nil
            if !query.isEmpty && mode == .regex && regex == nil { return [WeaveAsset]() }
            let now = Date()
            var matches: [WeaveAsset] = []
            for asset in assets {
                guard !Task.isCancelled else { return [] }
                if let group, !ClipboardSmartGroupClassifier.matches(asset, group: group, now: now) { continue }
                if let tag, !asset.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) { continue }
                if ClipboardAdvancedMatcher.matches(asset: asset, query: query, mode: mode, mistEnabled: masked, precompiledRegex: regex) {
                    matches.append(asset)
                }
            }
            return matches
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    public func searchRetainedAssets(
        in scope: RetentionScope,
        query: String,
        masked: Bool
    ) async -> [WeaveAsset] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, mistEnabled == masked else { return [] }
        let repository = scope == .deskResident ? deskRepository : self.repository
        if masked {
            guard let assets = try? await repository.query(AssetQuery(scope: scope)), !Task.isCancelled else { return [] }
            let matches = await Self.filterSearchAssets(assets, query: trimmed, masked: true)
            guard !Task.isCancelled, mistEnabled == masked,
                  repository === (scope == .deskResident ? deskRepository : self.repository) else { return [] }
            return matches
        }
        guard let matches = try? await repository.query(AssetQuery(scope: scope, searchText: trimmed, limit: 60)),
              !Task.isCancelled,
              mistEnabled == masked,
              repository === (scope == .deskResident ? deskRepository : self.repository) else {
            return []
        }
        return Self.prioritizeAliasMatches(matches, query: trimmed)
    }

    /// Boosts exact and prefix `customAlias` matches ahead of body hits so keyword snippet aliases rank #1 (`CLP-P1-02`).
    nonisolated static func prioritizeAliasMatches(_ assets: [WeaveAsset], query: String) -> [WeaveAsset] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty, assets.count > 1 else { return assets }
        var exact: [WeaveAsset] = []
        var prefix: [WeaveAsset] = []
        var rest: [WeaveAsset] = []
        for asset in assets {
            if let alias = asset.customAlias?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !alias.isEmpty {
                if alias == needle {
                    exact.append(asset)
                    continue
                }
                if alias.hasPrefix(needle) {
                    prefix.append(asset)
                    continue
                }
            }
            rest.append(asset)
        }
        return exact + prefix + rest
    }

    public func searchIslandAssets(_ query: String, masked: Bool, includesClipboard: Bool) async -> [IslandSearchHit] {
        async let clipboard = includesClipboard ? searchRetainedAssets(in: .clipboardHistory, query: query, masked: masked) : []
        async let desk = searchRetainedAssets(in: .deskResident, query: query, masked: masked)
        let (clipboardMatches, deskMatches) = await (clipboard, desk)
        guard !Task.isCancelled, mistEnabled == masked else { return [] }
        let now = Date()
        return [(IslandSearchGroup.clipboard, clipboardMatches), (.desk, deskMatches)].flatMap { group, assets in
            assets.prefix(IslandSearchEngine.maxHitsPerGroup).map { asset in
                IslandSearchHit(
                    id: asset.id.uuidString,
                    group: group,
                    displayTitle: masked ? asset.kind.rawValue : asset.preferredDisplayTitle,
                    detailLabel: masked ? Self.relativeTimeLabel(for: asset.updatedAt, now: now, localize: localize) : asset.kind.rawValue,
                    isRedacted: masked
                )
            }
        }
    }

    @discardableResult
    public func copyBack(_ asset: WeaveAsset, plainTextOnly: Bool = false) async -> Bool {
        await pasteOrCopy(asset, plainTextOnly: plainTextOnly, allowDirectPaste: false) == .copiedOnly
    }

    /// Determines whether writing `asset` back to the system pasteboard should stay local (`currentHostOnly`)
    /// or be eligible for Apple Universal Clipboard Handoff (`CLP-P0-03`, `SWIFT_BACKEND_STANDARD §5.2`).
    public func shouldRestrictWriteToCurrentHost(for asset: WeaveAsset, plainTextOnly: Bool) -> Bool {
        guard settings.clipboardAllowUniversalHandoffOnCopy else { return true }
        if asset.payloadLocation.isExternalUserFile && !plainTextOnly {
            return true
        }
        let estimatedBytes: Int64 = if plainTextOnly, let text = asset.readableText {
            Int64(text.utf8.count)
        } else {
            asset.byteCount
        }
        if estimatedBytes > Self.maxUniversalHandoffBytes {
            return true
        }
        return false
    }

    func writeBack(
        _ asset: WeaveAsset,
        plainTextOnly: Bool,
        canWrite: @MainActor () -> Bool,
        onWritten: @MainActor () -> Void = {}
    ) async throws(PasteboardBroker.WriteFailure) -> Int {
        let source = repository(for: asset)
        var blobData: Data?
        var managedFileURL: URL?
        if case .managedBlob(let blobID, let ext) = asset.payloadLocation,
           !(plainTextOnly && asset.readableText != nil) {
            blobData = try? await source.readManagedBlob(id: blobID, fileExtension: ext)
            if !plainTextOnly, !isMemoryOnly, !mistEnabled, asset.kind == .file,
               let blobData, !blobData.isEmpty,
               case .persistent = source.mode {
                let directory = asset.scopes.contains(.clipboardHistory)
                    ? ClipboardDragProviderFactory.clipboardStagingDirectory
                    : ClipboardDragProviderFactory.deskStagingDirectory
                let generation = ClipboardDragProviderFactory.stagingGeneration(for: directory)
                managedFileURL = await ClipboardDragProviderFactory.stageReadOnlyManagedFile(
                    blobData,
                    id: blobID,
                    fileExtension: ext,
                    directory: directory,
                    generation: generation
                )
            }
        }
        let restrictLocal = shouldRestrictWriteToCurrentHost(for: asset, plainTextOnly: plainTextOnly)
        let written = try await broker.writeValidatedAssetAsync(
            asset,
            blobData: blobData,
            plainTextOnly: plainTextOnly,
            currentHostOnly: restrictLocal,
            managedFileURL: managedFileURL,
            canWrite: { !self.isClearingHistory && self.repository(for: asset) === source && canWrite() }
        )
        onWritten()
        return written
    }

    @discardableResult
    public func copyBackByID(_ rawID: String, plainTextOnly: Bool = false) async -> Bool {
        guard let uuid = UUID(uuidString: rawID),
              let target = await lookupAsset(id: uuid) else {
            return false
        }
        return await copyBack(target, plainTextOnly: plainTextOnly)
    }

    struct PasteRequest {
        let direct: DirectPasteService.Request
        let boardVersion: Int
    }

    func preparePasteRequest(
        yieldFocus: Bool,
        allowDirectPaste: Bool = true,
        afterPasteKey: PasteQueueAfterKey = .none
    ) -> PasteRequest {
        PasteRequest(
            direct: directPasteService.preparePaste(
                enabled: allowDirectPaste && settings.clipboardAutoPasteEnabled,
                yieldFocus: yieldFocus,
                afterPasteKey: afterPasteKey
            ),
            boardVersion: broker.board.changeCount
        )
    }

    func ownsUnchangedPasteboard(_ request: PasteRequest) -> Bool {
        directPasteService.isCurrent(request.direct) && broker.board.changeCount == request.boardVersion
    }

    /// Resolves whether copying/pasting `asset` should use plain text, honoring explicit override first,
    /// then per-target-application plain-text rules (`CLP-P1-04`), then the global preference.
    public func effectivePlainTextForClipboardCopy(
        asset: WeaveAsset,
        override: Bool?,
        targetBundleID: String?
    ) -> Bool {
        if override != nil {
            return asset.usesPlainTextForClipboardCopy(
                defaultPreference: settings.clipboardPrefersPlainText,
                override: override
            )
        }
        if let targetBundleID,
           settings.clipboardPlainTextBundleIDs.contains(where: { $0.caseInsensitiveCompare(targetBundleID) == .orderedSame }) {
            return asset.usesPlainTextForClipboardCopy(defaultPreference: true, override: nil)
        }
        return asset.usesPlainTextForClipboardCopy(
            defaultPreference: settings.clipboardPrefersPlainText,
            override: nil
        )
    }

    /// Current clipboard plain text available for `{{clipboard}}` template variable expansion (always `nil` under Mist Shield).
    public func currentClipboardPlainTextForTemplate() -> String? {
        guard !mistEnabled else { return nil }
        if let boardText = broker.board.string(forType: .string), !boardText.isEmpty {
            return boardText
        }
        return items.first?.readableText
    }

    /// Expands dynamic variables (`{{date}}`, `{{time}}`, `{{uuid}}`, `{{clipboard}}`, `{{input:...}}`) for a snippet asset (`CLP-P1-02`).
    public func renderTemplate(
        for asset: WeaveAsset,
        inputs: [String: String] = [:],
        now: Date = Date()
    ) -> String? {
        guard !mistEnabled,
              let raw = asset.readableText,
              ClipboardSnippetTemplateEngine.hasTemplateVariables(in: raw) else {
            return nil
        }
        return ClipboardSnippetTemplateEngine.render(
            raw,
            inputs: inputs,
            clipboardText: currentClipboardPlainTextForTemplate(),
            now: now
        )
    }

    /// Copies the selected asset and optionally pastes it to the application captured at invocation.
    @discardableResult
    public func pasteOrCopy(
        _ asset: WeaveAsset,
        plainTextOnly: Bool? = nil,
        yieldFocus: Bool = false,
        allowDirectPaste: Bool = true,
        expandTemplate: Bool = true,
        templateInputs: [String: String] = [:]
    ) async -> DirectPasteOutcome {
        let request = preparePasteRequest(yieldFocus: yieldFocus, allowDirectPaste: allowDirectPaste)
        return await pasteOrCopy(
            asset,
            plainTextOnly: plainTextOnly,
            request: request,
            expandTemplate: expandTemplate,
            templateInputs: templateInputs
        )
    }

    func pasteOrCopy(
        _ asset: WeaveAsset,
        plainTextOnly: Bool?,
        request: PasteRequest,
        queuedID: UUID? = nil,
        expandTemplate: Bool = true,
        templateInputs: [String: String] = [:]
    ) async -> DirectPasteOutcome {
        let written: Int
        let targetBundle = targetBundleIDProvider(request.direct.targetPID)
        let asPlainText = effectivePlainTextForClipboardCopy(
            asset: asset,
            override: plainTextOnly,
            targetBundleID: targetBundle
        )
        let expandedTemplateText = expandTemplate
            ? renderTemplate(for: asset, inputs: templateInputs)
            : nil
        do {
            if let expandedTemplateText {
                let ephemeral = WeaveAsset(
                    kind: .text,
                    scopes: [.clipboardHistory],
                    payloadLocation: .inlineText(expandedTemplateText),
                    plainText: expandedTemplateText,
                    contentFingerprint: "template-expand-\(asset.id.uuidString)",
                    byteCount: Int64(expandedTemplateText.utf8.count)
                )
                let restrictLocal = shouldRestrictWriteToCurrentHost(for: ephemeral, plainTextOnly: true)
                written = try broker.writeValidatedAsset(
                    ephemeral,
                    blobData: nil,
                    plainTextOnly: true,
                    currentHostOnly: restrictLocal,
                    canWrite: {
                        !self.isClearingHistory
                            && self.ownsUnchangedPasteboard(request)
                            && (queuedID == nil || self.pasteQueue.peekNext == queuedID)
                    }
                )
                if queuedID != nil {
                    pasteQueue.popNext()
                    publishQueueState()
                }
            } else {
                written = try await writeBack(asset, plainTextOnly: asPlainText, canWrite: {
                    self.ownsUnchangedPasteboard(request) && (queuedID == nil || self.pasteQueue.peekNext == queuedID)
                }, onWritten: {
                    if queuedID != nil {
                        self.pasteQueue.popNext()
                        self.publishQueueState()
                    }
                })
            }
        } catch {
            let outcome: DirectPasteOutcome = switch error {
            case .unavailableFile: .sourceFileUnavailable
            case .unusablePayload: .copyFailed
            case .cancelled: .superseded
            }
            if outcome != .superseded { lastDirectPasteOutcome = outcome }
            return outcome
        }
        let outcome = await performDirectPaste(request.direct, writtenChangeCount: written)
        lastDirectPasteOutcome = outcome
        if settings.clipboardMoveToTopOnPaste,
           (outcome == .copiedOnly || outcome == .pastedDirectly || outcome == .fellBackPermissionMissing) {
            _ = try? await repository(for: asset).touchUpdatedAt(id: asset.id)
            await reload()
        }
        return outcome
    }

    func performDirectPaste(
        _ request: DirectPasteService.Request,
        writtenChangeCount: Int
    ) async -> DirectPasteOutcome {
        await directPasteService.performPaste(request) {
            self.settings.clipboardAutoPasteEnabled && self.broker.board.changeCount == writtenChangeCount
        }
    }

    @discardableResult
    public func pasteOrCopyByID(
        _ rawID: String,
        plainTextOnly: Bool? = nil,
        yieldFocus: Bool = false
    ) async -> DirectPasteOutcome {
        await pasteOrCopyByID(rawID, preferredScope: nil, plainTextOnly: plainTextOnly, yieldFocus: yieldFocus)
    }

    @discardableResult
    public func pasteOrCopyByID(
        _ rawID: String,
        preferredScope: RetentionScope?,
        plainTextOnly: Bool? = nil,
        yieldFocus: Bool = false
    ) async -> DirectPasteOutcome {
        let request = preparePasteRequest(yieldFocus: yieldFocus)
        guard let uuid = UUID(uuidString: rawID),
              let target = await lookupAsset(id: uuid, preferredScope: preferredScope) else {
            return ownsUnchangedPasteboard(request) ? .copyFailed : .superseded
        }
        return await pasteOrCopy(target, plainTextOnly: plainTextOnly, request: request)
    }

}
