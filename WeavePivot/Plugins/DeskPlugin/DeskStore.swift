import AppKit
import CryptoKit
import Foundation
import Observation
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveMediaUI
import WeaveDesignSystem

/// Pure multi-selection state supporting toggle, range extension, and list-reconcile pruning.
public struct DeskSelectionModel: Equatable, Sendable {
    public private(set) var selectedIDs: Set<UUID> = []
    public private(set) var anchorID: UUID?

    public init(selectedIDs: Set<UUID> = [], anchorID: UUID? = nil) {
        self.selectedIDs = selectedIDs
        self.anchorID = anchorID
    }

    public mutating func selectSingle(_ id: UUID) {
        selectedIDs = [id]
        anchorID = id
    }

    public mutating func toggle(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
            if anchorID == id {
                anchorID = selectedIDs.first
            }
        } else {
            selectedIDs.insert(id)
            anchorID = id
        }
    }

    public mutating func extendRange(to targetID: UUID, in orderedIDs: [UUID]) {
        guard let targetIndex = orderedIDs.firstIndex(of: targetID) else { return }
        guard let anchorID, let anchorIndex = orderedIDs.firstIndex(of: anchorID) else {
            selectSingle(targetID)
            return
        }
        let lower = min(anchorIndex, targetIndex)
        let upper = max(anchorIndex, targetIndex)
        selectedIDs.formUnion(orderedIDs[lower...upper])
    }

    public mutating func selectAll(_ orderedIDs: [UUID]) {
        selectedIDs = Set(orderedIDs)
        anchorID = orderedIDs.first
    }

    public mutating func clear() {
        selectedIDs.removeAll()
        anchorID = nil
    }

    public mutating func prune(keeping validIDs: Set<UUID>) {
        selectedIDs.formIntersection(validIDs)
        if let anchorID, !validIDs.contains(anchorID) {
            self.anchorID = selectedIDs.first
        }
    }
}

/// Pure drag-out `NSItemProvider` builder with explicit UTType conformance (`DESK-02`).
public enum DeskDragProviderFactory {
    public static var defaultStagingDirectory: URL {
        ClipboardDragProviderFactory.deskStagingDirectory
    }

    public static func clearStagedFiles(
        preservingBlobIDs: Set<UUID> = [],
        stagingDirectory: URL? = nil
    ) async throws {
        try await ClipboardDragProviderFactory.clearStagedFiles(
            preservingBlobIDs: preservingBlobIDs,
            stagingDirectory: stagingDirectory ?? defaultStagingDirectory
        )
    }

    public static func clearStagedFiles(
        removingBlobIDs: Set<UUID>,
        stagingDirectory: URL? = nil
    ) async throws {
        try await ClipboardDragProviderFactory.clearStagedFiles(
            removingBlobIDs: removingBlobIDs,
            stagingDirectory: stagingDirectory ?? defaultStagingDirectory
        )
    }

    public static func makeItemProvider(
        for asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        stagingDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("WeavePivot-DeskDrag", isDirectory: true)
    ) -> NSItemProvider {
        switch asset.payloadLocation {
        case .inlineText(let text):
            let provider = NSItemProvider(object: text as NSString)
            provider.suggestedName = asset.defaultDisplayTitle
            return provider

        case .managedBlob(let blobID, let fileExtension):
            let ext = ManagedBlobStore.sanitizeExtension(fileExtension)
            let generation = ClipboardDragProviderFactory.stagingGeneration(for: stagingDirectory)
            let provider = NSItemProvider()
            provider.suggestedName = "\(blobID.uuidString).\(ext)"

            let primaryType = UTType(filenameExtension: ext) ?? (asset.kind == .image ? .png : .data)
            provider.registerDataRepresentation(forTypeIdentifier: primaryType.identifier, visibility: .all) { completion in
                Task {
                    do {
                        let data = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
                        guard generation == ClipboardDragProviderFactory.stagingGeneration(for: stagingDirectory) else {
                            throw CancellationError()
                        }
                        completion(data, nil)
                    } catch {
                        completion(nil, error)
                    }
                }
                return nil
            }
            guard repository.mode != .memoryOnly else { return provider }
            provider.registerFileRepresentation(
                forTypeIdentifier: UTType.fileURL.identifier,
                fileOptions: [],
                visibility: .all
            ) { completion in
                Task {
                    do {
                        let data = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
                        let fileURL = try await ClipboardDragProviderFactory.stageManagedFile(
                            data,
                            id: blobID,
                            fileExtension: ext,
                            directory: stagingDirectory,
                            generation: generation
                        )
                        completion(fileURL, false, nil)
                    } catch {
                        completion(nil, false, error)
                    }
                }
                return nil
            }
            return provider

        case .externalReference(let bookmarkData, let lastKnownPath):
            let resolved = resolveExternalURL(bookmarkData: bookmarkData, lastKnownPath: lastKnownPath)
            let url = resolved ?? URL(fileURLWithPath: lastKnownPath)
            let provider = NSItemProvider(object: url as NSURL)
            provider.suggestedName = url.lastPathComponent
            return provider
        }
    }

    public static func resolveExternalURL(bookmarkData: Data, lastKnownPath: String) -> URL? {
        ExternalAssetHelpers.resolveExternalURL(bookmarkData: bookmarkData, lastKnownPath: lastKnownPath)
    }
}

/// Complete Weave Desk store backing `DESK-01` & `DESK-02`:
/// non-destructive external file bookmarks, missing-source relocation, multi-select,
/// drag-out providers, and `TaskEngine`-backed async export.
@MainActor
@Observable
public final class DeskStore: CaptureDeskBacking {
    public private(set) var items: [WeaveAsset] = []
    public private(set) var captureItems: [WeaveAsset] = []
    public private(set) var allCountsByKind: [AssetKind: Int] = [:]
    public private(set) var totalDeskCount: Int = 0
    public private(set) var tasks: [TaskRecord] = []
    public var viewMode: DeskViewMode = .list {
        didSet {
            guard viewMode != oldValue, !suppressViewPreferenceCallback else { return }
            onViewPreferencesChanged?(viewMode, isSortReversed)
        }
    }
    public var isSortReversed: Bool = false {
        didSet {
            guard isSortReversed != oldValue, !suppressViewPreferenceCallback else { return }
            onViewPreferencesChanged?(viewMode, isSortReversed)
        }
    }
    public var selectedKind: AssetKind?
    public var searchText: String = ""
    public var selection = DeskSelectionModel()
    public private(set) var mistEnabled = false
    public private(set) var hasLoadedOnce = false
    public private(set) var lastErrorMessage: String?
    public private(set) var thumbnails: [UUID: NSImage] = [:]
    public private(set) var filePathThumbnails: [String: NSImage] = [:]
    public private(set) var activeRuleSuggestion: FlowRuleSuggestion?

    @ObservationIgnored public private(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let thumbnailService: ThumbnailService?
    @ObservationIgnored public let quickLookController: ClipboardQuickLookController
    @ObservationIgnored public var copyExternalFilesOnImport: Bool = false
    @ObservationIgnored public var autoRuleSuggestionsEnabled: Bool = true
    @ObservationIgnored public var dragStagingDirectory: URL = DeskDragProviderFactory.defaultStagingDirectory
    @ObservationIgnored public var pasteboardWriter: (@MainActor (WeaveAsset, Data?) async -> Bool)?
    @ObservationIgnored public var onItemsChanged: (@MainActor () -> Void)?
    @ObservationIgnored public var onThumbnailLoaded: (@MainActor (UUID) -> Void)?
    @ObservationIgnored public var onInventoryChanged: (@MainActor () -> Void)?
    @ObservationIgnored public var onViewPreferencesChanged: (@MainActor (DeskViewMode, Bool) -> Void)?
    @ObservationIgnored private var suppressViewPreferenceCallback = false

    public func applyPersistedViewPreferences(viewMode: DeskViewMode, isSortReversed: Bool) {
        suppressViewPreferenceCallback = true
        self.viewMode = viewMode
        self.isSortReversed = isSortReversed
        suppressViewPreferenceCallback = false
    }
    @ObservationIgnored private let localize: (String) -> String
    @ObservationIgnored private var taskStreamTask: Task<Void, Never>?
    @ObservationIgnored private var thumbnailLoadsInFlight: Set<UUID> = []
    @ObservationIgnored private var reloadGeneration: UInt64 = 0
    @ObservationIgnored private var mistReloadTask: Task<Void, Never>?
    @ObservationIgnored private var pendingInventorySync = false
    @ObservationIgnored private var activeRepositoryWrites: [ObjectIdentifier: Int] = [:]
    @ObservationIgnored private var repositoryWriteDrainWaiters: [ObjectIdentifier: [CheckedContinuation<Void, Never>]] = [:]

    @discardableResult
    func beginRepositoryWrite(on repository: SQLiteAssetRepository) -> ObjectIdentifier {
        let key = ObjectIdentifier(repository)
        activeRepositoryWrites[key, default: 0] += 1
        return key
    }

    func endRepositoryWrite(_ key: ObjectIdentifier) {
        let remaining = (activeRepositoryWrites[key] ?? 1) - 1
        if remaining <= 0 {
            activeRepositoryWrites.removeValue(forKey: key)
            if let waiters = repositoryWriteDrainWaiters.removeValue(forKey: key) {
                for waiter in waiters {
                    waiter.resume()
                }
            }
        } else {
            activeRepositoryWrites[key] = remaining
        }
    }

    public func awaitInFlightWrites(on repository: SQLiteAssetRepository) async {
        let key = ObjectIdentifier(repository)
        while (activeRepositoryWrites[key] ?? 0) > 0 {
            await withCheckedContinuation { continuation in
                repositoryWriteDrainWaiters[key, default: []].append(continuation)
            }
        }
    }

    private struct ExternalURLCacheEntry {
        let fingerprint: String
        let lastKnownPath: String
        let resolvedURL: URL?
        let cachedAt: Date
    }

    @ObservationIgnored private var externalURLCache: [UUID: ExternalURLCacheEntry] = [:]
    private static let externalURLCacheTTL: TimeInterval = 5.0
    private static let maxExternalURLCacheEntries = 256

    public init(
        repository: SQLiteAssetRepository,
        taskEngine: TaskEngine,
        thumbnailService: ThumbnailService? = nil,
        quickLookController: ClipboardQuickLookController = .shared,
        localize: @escaping (String) -> String = { $0 }
    ) {
        self.repository = repository
        self.taskEngine = taskEngine
        self.thumbnailService = thumbnailService
        self.quickLookController = quickLookController
        self.localize = localize
    }

    isolated deinit {
        taskStreamTask?.cancel()
        taskStreamTask = nil
        mistReloadTask?.cancel()
        mistReloadTask = nil
    }

    private static let maxCachedThumbnails = 200
    private static let maxCachedFilePathThumbnails = 180
    @ObservationIgnored private var filePathThumbnailLoadsInFlight: Set<String> = []

    private func pruneThumbnailCache() {
        if !thumbnails.isEmpty {
            let liveIDs = Set(items.map(\.id)).union(captureItems.map(\.id))
            thumbnails = thumbnails.filter { liveIDs.contains($0.key) }
            if thumbnails.count > Self.maxCachedThumbnails {
                var keep: Set<UUID> = []
                for asset in items + captureItems {
                    if thumbnails[asset.id] != nil {
                        keep.insert(asset.id)
                        if keep.count >= Self.maxCachedThumbnails { break }
                    }
                }
                thumbnails = thumbnails.filter { keep.contains($0.key) }
            }
        }
        if !filePathThumbnails.isEmpty {
            let livePaths = Set((items + captureItems).filter(\.isMultiFileBundle).flatMap(\.allExternalFilePaths))
            filePathThumbnails = filePathThumbnails.filter { livePaths.contains($0.key) }
            if filePathThumbnails.count > Self.maxCachedFilePathThumbnails {
                var keepPaths: Set<String> = []
                outer: for asset in (items + captureItems) where asset.isMultiFileBundle {
                    for path in asset.allExternalFilePaths where filePathThumbnails[path] != nil {
                        keepPaths.insert(path)
                        if keepPaths.count >= Self.maxCachedFilePathThumbnails { break outer }
                    }
                }
                filePathThumbnails = filePathThumbnails.filter { keepPaths.contains($0.key) }
            }
        }
    }

    /// Invalidates cached thumbnail for an updated capture asset so Desk & filmstrip re-render fresh edits (`CAP-P0-04`).
    public func invalidateThumbnail(for assetID: UUID) {
        thumbnails.removeValue(forKey: assetID)
        thumbnailLoadsInFlight.remove(assetID)
    }

    /// Pre-seeds an already downsampled thumbnail so freshly captured screenshots render immediately with zero placeholder flash.
    public func seedThumbnail(for assetID: UUID, image: NSImage) {
        thumbnails[assetID] = image
        thumbnailLoadsInFlight.remove(assetID)
        if thumbnails.count > Self.maxCachedThumbnails {
            pruneThumbnailCache()
        }
    }

    public func ensureThumbnail(for asset: WeaveAsset) {
        guard !mistEnabled else { return }
        if asset.isMultiFileBundle {
            ensureBundleThumbnails(for: asset, limit: 3)
        }
        guard ThumbnailService.supportsThumbnail(for: asset),
              let thumbnailService,
              thumbnails[asset.id] == nil,
              !thumbnailLoadsInFlight.contains(asset.id) else {
            return
        }
        thumbnailLoadsInFlight.insert(asset.id)
        let repo = repository
        Task { @MainActor [weak self] in
            let data = await thumbnailService.thumbnailData(for: asset, repository: repo)
            guard let self else { return }
            self.thumbnailLoadsInFlight.remove(asset.id)
            guard !self.mistEnabled, self.repository === repo else { return }
            if let data, let image = NSImage(data: data) {
                self.thumbnails[asset.id] = image
                if self.thumbnails.count > Self.maxCachedThumbnails {
                    self.pruneThumbnailCache()
                }
                self.onThumbnailLoaded?(asset.id)
            }
        }
    }

    /// Asynchronously populates downsampled real content previews for individual files inside a Desk multi-file bundle.
    public func ensureBundleThumbnails(for asset: WeaveAsset, limit: Int = 3) {
        guard !mistEnabled,
              asset.isMultiFileBundle,
              let thumbnailService else {
            return
        }
        let paths = Array(asset.allExternalFilePaths.prefix(max(1, limit)))
        let repo = repository
        for path in paths {
            guard ThumbnailService.supportsFilePathThumbnail(path),
                  filePathThumbnails[path] == nil,
                  filePathThumbnailLoadsInFlight.insert(path).inserted else {
                continue
            }
            Task { @MainActor [weak self] in
                let data = await thumbnailService.thumbnailData(forFilePath: path, maxPixelSize: 240)
                guard let self else { return }
                self.filePathThumbnailLoadsInFlight.remove(path)
                guard !self.mistEnabled, self.repository === repo else { return }
                if let data, let image = NSImage(data: data) {
                    self.filePathThumbnails[path] = image
                    if self.filePathThumbnails.count > Self.maxCachedFilePathThumbnails {
                        self.pruneThumbnailCache()
                    }
                    self.onThumbnailLoaded?(asset.id)
                }
            }
        }
    }

    /// Opens macOS native `QLPreviewPanel` for a Desk multi-file bundle starting at `fileIndex`.
    @discardableResult
    public func previewBundleFileWithQuickLook(_ asset: WeaveAsset, fileIndex: Int) -> Bool {
        guard !mistEnabled, asset.isMultiFileBundle else { return false }
        return quickLookController.present(
            filePaths: asset.allExternalFilePaths,
            initialIndex: fileIndex,
            assetID: asset.id
        )
    }

    public var visibleTaskRecords: [TaskRecord] {
        Array(tasks.prefix(3))
    }

    public func observeTasks() {
        guard taskStreamTask == nil else { return }
        let stream = taskEngine.snapshots()
        taskStreamTask = Task { [weak self] in
            for await snapshot in stream {
                guard !Task.isCancelled, let self else { break }
                self.tasks = snapshot
            }
        }
    }

    public func stopObservingTasks() {
        taskStreamTask?.cancel()
        taskStreamTask = nil
    }

    public func reload() async {
        mistReloadTask?.cancel()
        mistReloadTask = nil
        await reload(refreshingCaptures: true)
    }

    private func reload(refreshingCaptures: Bool) async {
        reloadGeneration &+= 1
        let generation = reloadGeneration
        let activeRepository = repository
        if refreshingCaptures {
            pendingInventorySync = true
        }
        let shouldRefreshCaptures = refreshingCaptures || pendingInventorySync
        do {
            let summary = try await activeRepository.summaryCounts(scope: .deskResident)
            guard reloadGeneration == generation, activeRepository === repository else { return }
            totalDeskCount = summary.totalCount
            allCountsByKind = summary.countsByKind
            if shouldRefreshCaptures {
                let historyCaptures = try await activeRepository.query(
                    AssetQuery(
                        scope: .captureHistory,
                        limit: 500
                    )
                )
                let legacyDeskCaptures = try await activeRepository.query(
                    AssetQuery(
                        scope: .deskResident,
                        kind: .image,
                        limit: 500,
                        contentFingerprintPrefix: "capture-png:"
                    )
                )
                guard reloadGeneration == generation, activeRepository === repository else { return }
                var seenCaptureIDs = Set<UUID>()
                seenCaptureIDs.reserveCapacity(historyCaptures.count + legacyDeskCaptures.count)
                var mergedCaptures: [WeaveAsset] = []
                mergedCaptures.reserveCapacity(historyCaptures.count + legacyDeskCaptures.count)
                for asset in historyCaptures + legacyDeskCaptures where seenCaptureIDs.insert(asset.id).inserted {
                    mergedCaptures.append(asset)
                }
                mergedCaptures.sort {
                    if $0.isPinned != $1.isPinned { return $0.isPinned }
                    if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
                    return $0.id.uuidString < $1.id.uuidString
                }
                captureItems = Array(mergedCaptures.prefix(500))
            }

            let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let fetched: [WeaveAsset]
            if mistEnabled && !trimmedSearch.isEmpty {
                fetched = []
            } else {
                fetched = try await activeRepository.query(
                    AssetQuery(
                        scope: .deskResident,
                        kind: selectedKind,
                        searchText: trimmedSearch.isEmpty ? nil : trimmedSearch,
                        pinnedOnly: false,
                        limit: 500
                    )
                )
            }
            guard reloadGeneration == generation, activeRepository === repository else { return }

            let externalChecks: [(id: UUID, fingerprint: String, bookmarkData: Data, lastPath: String, current: SourceAvailability)] = fetched.compactMap { asset in
                guard case .externalReference(let bookmarkData, let lastPath) = asset.payloadLocation else { return nil }
                return (asset.id, asset.contentFingerprint, bookmarkData, lastPath, asset.sourceAvailability)
            }
            let availabilityChanges: [UUID: SourceAvailability]
            let resolvedExternalURLs: [UUID: (fingerprint: String, lastPath: String, url: URL?)]
            if externalChecks.isEmpty {
                availabilityChanges = [:]
                resolvedExternalURLs = [:]
            } else {
                let probeResult = await Task.detached(priority: .utility) {
                    var changes: [UUID: SourceAvailability] = [:]
                    var resolvedMap: [UUID: (fingerprint: String, lastPath: String, url: URL?)] = [:]
                    resolvedMap.reserveCapacity(externalChecks.count)
                    for entry in externalChecks {
                        let target = DeskDragProviderFactory.resolveExternalURL(
                            bookmarkData: entry.bookmarkData,
                            lastKnownPath: entry.lastPath
                        )
                        let exists = target.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
                        resolvedMap[entry.id] = (entry.fingerprint, entry.lastPath, exists ? target : nil)
                        let expected: SourceAvailability = exists ? .available : .missingExternalFile
                        if entry.current != expected {
                            changes[entry.id] = expected
                        }
                    }
                    return (changes, resolvedMap)
                }.value
                availabilityChanges = probeResult.0
                resolvedExternalURLs = probeResult.1
            }
            guard reloadGeneration == generation, activeRepository === repository else { return }
            let cacheTimestamp = Date()
            if resolvedExternalURLs.count <= Self.maxExternalURLCacheEntries {
                externalURLCache.removeAll(keepingCapacity: true)
            }
            for (id, entry) in resolvedExternalURLs.prefix(Self.maxExternalURLCacheEntries) {
                externalURLCache[id] = ExternalURLCacheEntry(
                    fingerprint: entry.fingerprint,
                    lastKnownPath: entry.lastPath,
                    resolvedURL: entry.url,
                    cachedAt: cacheTimestamp
                )
            }

            var validated: [WeaveAsset] = []
            validated.reserveCapacity(fetched.count)
            for asset in fetched {
                guard reloadGeneration == generation, activeRepository === repository else { return }
                if let expectedAvailability = availabilityChanges[asset.id],
                   let updated = try await activeRepository.updateSourceAvailability(
                       id: asset.id,
                       availability: expectedAvailability
                   ) {
                    guard reloadGeneration == generation, activeRepository === repository else { return }
                    validated.append(updated)
                    continue
                }
                validated.append(asset)
            }
            guard reloadGeneration == generation, activeRepository === repository else { return }
            items = validated
            hasLoadedOnce = true
            selection.prune(keeping: Set(validated.map(\.id)))
            pruneThumbnailCache()
            lastErrorMessage = nil
            onItemsChanged?()
            if refreshingCaptures || pendingInventorySync {
                pendingInventorySync = false
                onInventoryChanged?()
            }
        } catch {
            guard reloadGeneration == generation else { return }
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
        }
    }

    @discardableResult
    public func copyToPasteboard(_ asset: WeaveAsset, board: NSPasteboard = .general) async -> Bool {
        var blobData: Data?
        if case .managedBlob(let blobID, let ext) = asset.payloadLocation {
            blobData = try? await repository.readManagedBlob(id: blobID, fileExtension: ext)
        }
        if let pasteboardWriter, board === NSPasteboard.general {
            return await pasteboardWriter(asset, blobData)
        }
        let tempBroker = PasteboardBroker(board: board)
        return (try? await tempBroker.writeValidatedAssetAsync(
            asset,
            blobData: blobData,
            plainTextOnly: false,
            currentHostOnly: true,
            canWrite: { !Task.isCancelled }
        )) != nil
    }

    /// Reads the current system pasteboard on explicit user click (`⌘V`) and collects into Weave Desk.
    @discardableResult
    public func pasteFromSystemPasteboard(board: NSPasteboard = .general) async -> [WeaveAsset] {
        guard let pasteboardItems = board.pasteboardItems, !pasteboardItems.isEmpty else {
            return []
        }
        var added: [WeaveAsset] = []
        let now = Date()
        for item in pasteboardItems.prefix(8) {
            guard case .payload(let parsed) = PasteboardMultiRepresentationParser.parse(pasteboardItem: item) else {
                continue
            }
            if parsed.kind == .file {
                let url = URL(fileURLWithPath: parsed.searchableText)
                added.append(contentsOf: await ingestDroppedURLs([url]))
                continue
            }
            let location: PayloadStorageLocation
            let blobData: Data?
            if parsed.kind == .image || parsed.contentType == "public.rtf" || parsed.contentType == "public.html" {
                location = .managedBlob(blobID: UUID(), fileExtension: parsed.fileExtension)
                blobData = parsed.data
            } else {
                location = .inlineText(parsed.searchableText)
                blobData = nil
            }
            let asset = WeaveAsset(
                kind: parsed.kind,
                scopes: [.deskResident],
                payloadLocation: location,
                plainText: parsed.plainText,
                contentFingerprint: parsed.fingerprint,
                byteCount: Int64(parsed.data.count),
                createdAt: now,
                updatedAt: now
            )
            let draft = SQLiteAssetRepository.ManagedAssetDraft(
                asset: asset,
                title: asset.defaultDisplayTitle,
                searchText: parsed.searchableText,
                blobData: blobData
            )
            let targetRepo = self.repository
            let writeToken = beginRepositoryWrite(on: targetRepo)
            let saved = try? await targetRepo.publishManagedAssets([draft]).first
            endRepositoryWrite(writeToken)
            if let saved {
                added.append(saved)
            }
        }
        if !added.isEmpty {
            await reload()
            activeRuleSuggestion = FlowRuleSuggestor.evaluate(
                newlyIngestedAssets: added,
                enabled: autoRuleSuggestionsEnabled
            )
        }
        return added
    }

    public func setFilter(kind: AssetKind?) async {
        mistReloadTask?.cancel()
        mistReloadTask = nil
        selectedKind = kind
        await reload(refreshingCaptures: false)
    }

    public func updateSearch(_ query: String) async {
        mistReloadTask?.cancel()
        mistReloadTask = nil
        searchText = query
        await reload(refreshingCaptures: false)
    }

    public func replaceRepository(_ repository: SQLiteAssetRepository) async {
        hasLoadedOnce = false
        captureItems = []
        self.repository = repository
        externalURLCache.removeAll(keepingCapacity: false)
        await reload()
    }

    public func swapRepositoryWithoutReload(_ repository: SQLiteAssetRepository) {
        hasLoadedOnce = false
        captureItems = []
        self.repository = repository
        externalURLCache.removeAll(keepingCapacity: false)
    }

    public func setMistEnabled(_ enabled: Bool) {
        mistEnabled = enabled
        quickLookController.setMistEnabled(enabled)
        guard enabled else { return }
        let stagingDir = dragStagingDirectory
        ClipboardDragProviderFactory.invalidateStaging(for: stagingDir)
        Task {
            try? await DeskDragProviderFactory.clearStagedFiles(stagingDirectory: stagingDir)
        }
        let hadSearch = !searchText.isEmpty
        if hadSearch {
            searchText = ""
            items = []
            mistReloadTask?.cancel()
            mistReloadTask = Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                await self.reload(refreshingCaptures: false)
            }
        }
    }

    public func dismissRuleSuggestion() {
        activeRuleSuggestion = nil
    }

    public func setAutoRuleSuggestionsEnabled(_ enabled: Bool) {
        autoRuleSuggestionsEnabled = enabled
        if !enabled {
            activeRuleSuggestion = nil
        }
    }

    public func resolveExternalFileURL(for asset: WeaveAsset) -> URL? {
        guard case .externalReference(let bookmarkData, let lastKnownPath) = asset.payloadLocation else {
            return nil
        }
        let now = Date()
        if let cached = externalURLCache[asset.id],
           cached.fingerprint == asset.contentFingerprint,
           cached.lastKnownPath == lastKnownPath,
           now.timeIntervalSince(cached.cachedAt) < Self.externalURLCacheTTL {
            return cached.resolvedURL
        }
        let resolved: URL?
        if let candidate = DeskDragProviderFactory.resolveExternalURL(
            bookmarkData: bookmarkData,
            lastKnownPath: lastKnownPath
        ), FileManager.default.fileExists(atPath: candidate.path) {
            resolved = candidate
        } else {
            resolved = nil
        }
        if externalURLCache.count >= Self.maxExternalURLCacheEntries {
            externalURLCache.removeAll(keepingCapacity: true)
        }
        externalURLCache[asset.id] = ExternalURLCacheEntry(
            fingerprint: asset.contentFingerprint,
            lastKnownPath: lastKnownPath,
            resolvedURL: resolved,
            cachedAt: now
        )
        return resolved
    }

    public func invalidateExternalURLCache() {
        externalURLCache.removeAll(keepingCapacity: false)
    }

    /// Collects local file URLs into Weave Desk as non-destructive external references (`DESK-01`).
    @discardableResult
    public func ingestDroppedURLs(_ urls: [URL]) async -> [WeaveAsset] {
        var added: [WeaveAsset] = []
        let fm = FileManager.default
        let now = Date()
        let repository = self.repository
        let maxManagedBytes = repository.blobStore.maxPayloadBytes

        for url in urls {
            guard case .success(let validatedURL) = PathSafetyGuard.validateIncomingFileURL(url) else {
                continue
            }
            let standardized = validatedURL.standardizedFileURL
            let bookmark = (try? standardized.bookmarkData(
                options: [.minimalBookmark],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )) ?? Data()
            let attrs = try? fm.attributesOfItem(atPath: standardized.path)
            let exists = fm.fileExists(atPath: standardized.path)
            let kind = Self.inferKind(for: standardized)
            let byteCount = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

            if copyExternalFilesOnImport,
               exists,
               attrs?[.type] as? FileAttributeType == .typeRegular,
               byteCount <= maxManagedBytes {
                let copy = await Task.detached(priority: .userInitiated) { () -> (Data, String)? in
                    guard let data = try? Data(contentsOf: standardized), data.count <= maxManagedBytes else { return nil }
                    return (data, ManagedBlobStore.sha256Hex(of: data))
                }.value
                if let (data, digest) = copy {
                    let ext = ManagedBlobStore.sanitizeExtension(standardized.pathExtension)
                    let managed = WeaveAsset(
                        kind: kind,
                        scopes: [.deskResident],
                        payloadLocation: .managedBlob(blobID: UUID(), fileExtension: ext),
                        contentFingerprint: "desk-copy:\(digest)",
                        byteCount: Int64(data.count),
                        createdAt: now,
                        updatedAt: now
                    )
                    let draft = SQLiteAssetRepository.ManagedAssetDraft(
                        asset: managed,
                        title: standardized.lastPathComponent,
                        searchText: standardized.path,
                        blobData: data
                    )
                    let targetRepo = self.repository
                    let writeToken = beginRepositoryWrite(on: targetRepo)
                    let saved = try? await targetRepo.publishManagedAssets([draft]).first
                    endRepositoryWrite(writeToken)
                    if let saved {
                        added.append(saved)
                        continue
                    }
                }
            }

            let asset = WeaveAsset(
                id: UUID(),
                kind: kind,
                scopes: [.deskResident],
                payloadLocation: .externalReference(bookmarkData: bookmark, lastKnownPath: standardized.path),
                contentFingerprint: Self.pathFingerprint(standardized.path),
                sourceBundleID: nil,
                isPinned: false,
                sourceAvailability: exists ? .available : .missingExternalFile,
                byteCount: byteCount,
                createdAt: now,
                updatedAt: now
            )

            do {
                let targetRepo = self.repository
                let writeToken = beginRepositoryWrite(on: targetRepo)
                defer { endRepositoryWrite(writeToken) }
                let stored = try await targetRepo.upsert(
                    asset,
                    title: standardized.lastPathComponent,
                    searchText: standardized.path
                )
                added.append(stored)
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            }
        }

        if !added.isEmpty {
            await reload()
            activeRuleSuggestion = FlowRuleSuggestor.evaluate(
                newlyIngestedAssets: added,
                enabled: autoRuleSuggestionsEnabled
            )
        }
        return added
    }

    public func togglePin(_ asset: WeaveAsset) async {
        do {
            _ = try await repository.setPinned(id: asset.id, pinned: !asset.isPinned)
            await reload()
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
        }
    }

    /// Rebinds a missing external file reference cleanly after user relocation.
    @discardableResult
    public func relocateMissingAsset(_ asset: WeaveAsset, to url: URL) async -> WeaveAsset? {
        guard case .success(let validatedURL) = PathSafetyGuard.validateIncomingFileURL(url) else {
            return nil
        }
        let standardized = validatedURL.standardizedFileURL
        let bookmark = (try? standardized.bookmarkData(
            options: [.minimalBookmark],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )) ?? Data()
        let exists = FileManager.default.fileExists(atPath: standardized.path)
        // Invalidate any in-flight `reload()` availability pass BEFORE mutating the external reference.
        reloadGeneration &+= 1
        do {
            let updated = try await repository.updateExternalReference(
                id: asset.id,
                bookmarkData: bookmark,
                lastKnownPath: standardized.path,
                availability: exists ? .available : .missingExternalFile
            )
            await reload()
            return updated
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    public func presentRelocatePanel(for asset: WeaveAsset) {
        if let url = JadeFileDialog.open(selection: .filesAndFolders, message: localize("desk.relocate.prompt")).first {
            Task {
                _ = await relocateMissingAsset(asset, to: url)
            }
        }
    }

    /// Removes Desk ownership, preserving any clipboard history and external user files.
    public func removeAssets(ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        var removedBlobIDs: Set<UUID> = []
        var deletedAssets: [WeaveAsset] = []
        var stagedIDs = ids
        for item in items where ids.contains(item.id) {
            if let blobID = item.payloadLocation.ownedBlobID {
                removedBlobIDs.insert(blobID)
                stagedIDs.insert(blobID)
            }
        }
        for item in captureItems where ids.contains(item.id) {
            if let blobID = item.payloadLocation.ownedBlobID {
                removedBlobIDs.insert(blobID)
                stagedIDs.insert(blobID)
            }
        }
        do {
            deletedAssets = try await repository.remove(ids: ids, from: .deskResident)
            removedBlobIDs.formUnion(deletedAssets.compactMap { $0.payloadLocation.ownedBlobID })
            stagedIDs.formUnion(removedBlobIDs)
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
        }
        for id in ids {
            thumbnails.removeValue(forKey: id)
        }
        quickLookController.purgeStagedFiles(matchingIDs: stagedIDs)
        if !removedBlobIDs.isEmpty {
            try? await DeskDragProviderFactory.clearStagedFiles(removingBlobIDs: removedBlobIDs, stagingDirectory: dragStagingDirectory)
            try? await ClipboardDragProviderFactory.clearStagedFiles(removingBlobIDs: removedBlobIDs)
        }
        if !deletedAssets.isEmpty {
            await thumbnailService?.removeThumbnails(for: deletedAssets)
        }
        selection.clear()
        await reload()
    }

    /// Promotes a capture-history screenshot into Weave Desk (`.deskResident`) without duplicating blobs or losing edits.
    @discardableResult
    public func promoteCaptureToDesk(_ asset: WeaveAsset) async -> WeaveAsset? {
        do {
            let promoted = try await repository.promoteToDesk(id: asset.id)
            if promoted != nil {
                await reload()
            }
            return promoted
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    /// Removes screenshots from Recent Captures and Weave Desk, preserving any clipboard history and external user files.
    public func removeCaptures(ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        let targetRepo = repository
        let writeToken = beginRepositoryWrite(on: targetRepo)
        defer { endRepositoryWrite(writeToken) }
        var removedBlobIDs: Set<UUID> = []
        var deletedAssets: [WeaveAsset] = []
        var stagedIDs = ids
        for item in items where ids.contains(item.id) {
            if let blobID = item.payloadLocation.ownedBlobID {
                removedBlobIDs.insert(blobID)
                stagedIDs.insert(blobID)
            }
        }
        for item in captureItems where ids.contains(item.id) {
            if let blobID = item.payloadLocation.ownedBlobID {
                removedBlobIDs.insert(blobID)
                stagedIDs.insert(blobID)
            }
        }
        do {
            deletedAssets.append(contentsOf: try await targetRepo.remove(ids: ids, from: .captureHistory))
            deletedAssets.append(contentsOf: try await targetRepo.remove(ids: ids, from: .deskResident))
            removedBlobIDs.formUnion(deletedAssets.compactMap { $0.payloadLocation.ownedBlobID })
            stagedIDs.formUnion(removedBlobIDs)
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
        }
        for id in ids {
            thumbnails.removeValue(forKey: id)
        }
        quickLookController.purgeStagedFiles(matchingIDs: stagedIDs)
        if !removedBlobIDs.isEmpty {
            try? await DeskDragProviderFactory.clearStagedFiles(removingBlobIDs: removedBlobIDs, stagingDirectory: dragStagingDirectory)
            try? await ClipboardDragProviderFactory.clearStagedFiles(removingBlobIDs: removedBlobIDs)
        }
        if !deletedAssets.isEmpty {
            await thumbnailService?.removeThumbnails(for: deletedAssets)
        }
        selection.clear()
        await reload()
    }

    public func dragItemProvider(for asset: WeaveAsset) -> NSItemProvider {
        guard !mistEnabled else { return NSItemProvider() }
        return DeskDragProviderFactory.makeItemProvider(
            for: asset,
            repository: repository,
            stagingDirectory: dragStagingDirectory
        )
    }

    @discardableResult
    public func previewWithQuickLook(_ asset: WeaveAsset) async -> Bool {
        await previewWithQuickLook(asset, origin: .workspace)
    }

    @discardableResult
    public func previewWithQuickLook(_ asset: WeaveAsset, origin: ClipboardPreviewOrigin) async -> Bool {
        guard !mistEnabled else { return false }
        return await quickLookController.toggle(asset: asset, repository: repository, origin: origin)
    }

    /// Submits an async cancellable batch export job to `TaskEngine` (`TASK-01`, `DESK-02`).
    @discardableResult
    public func exportSelected(to destinationDirectory: URL) async -> UUID? {
        let selectedAssets = items.filter { selection.selectedIDs.contains($0.id) }
        guard !selectedAssets.isEmpty else { return nil }
        return await exportAssets(selectedAssets, to: destinationDirectory)
    }

    @discardableResult
    public func exportAssets(_ assets: [WeaveAsset], to destinationDirectory: URL) async -> UUID? {
        guard !assets.isEmpty else { return nil }
        let repository = self.repository
        let inputIDs = assets.map(\.id)
        let submission = TaskSubmission(
            kind: "desk.export",
            inputAssetIDs: inputIDs,
            isCancellable: true
        )

        return await taskEngine.run(submission) { _, reportProgress in
            try FileManager.default.createDirectory(
                at: destinationDirectory,
                withIntermediateDirectories: true
            )
            let total = max(1, assets.count)
            for (index, asset) in assets.enumerated() {
                try Task.checkCancellation()
                try await Self.writeExportCopy(
                    for: asset,
                    into: destinationDirectory,
                    repository: repository
                )
                await reportProgress(Double(index + 1) / Double(total))
            }
            return []
        }
    }

    public func cancelTask(id: UUID) async {
        await taskEngine.cancel(id: id)
    }

    private static func writeExportCopy(
        for asset: WeaveAsset,
        into directory: URL,
        repository: SQLiteAssetRepository
    ) async throws {
        let fm = FileManager.default
        switch asset.payloadLocation {
        case .inlineText(let text):
            try NonOverwritingExport.publish(
                in: directory,
                stem: "note-\(asset.id.uuidString.prefix(8))",
                fileExtension: "txt",
                suffixSeparator: " "
            ) { stagedURL in
                try Data(text.utf8).write(to: stagedURL)
            }

        case .managedBlob(let blobID, let ext):
            let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            let data = try await repository.readManagedBlob(id: blobID, fileExtension: cleanExt)
            try NonOverwritingExport.publish(
                in: directory,
                stem: "weave-\(asset.id.uuidString.prefix(8))",
                fileExtension: cleanExt.isEmpty ? "dat" : cleanExt,
                suffixSeparator: " "
            ) { stagedURL in
                try data.write(to: stagedURL)
            }

        case .externalReference(let bookmarkData, let lastKnownPath):
            guard let sourceURL = DeskDragProviderFactory.resolveExternalURL(
                bookmarkData: bookmarkData,
                lastKnownPath: lastKnownPath
            ), fm.fileExists(atPath: sourceURL.path) else {
                throw NSError(
                    domain: "WeavePivot.DeskExport",
                    code: 404,
                    userInfo: [NSLocalizedDescriptionKey: "Missing source file: \(lastKnownPath)"]
                )
            }
            let base = sourceURL.deletingPathExtension().lastPathComponent
            let ext = sourceURL.pathExtension
            try NonOverwritingExport.publish(
                in: directory,
                stem: base.isEmpty ? "item" : base,
                fileExtension: ext,
                suffixSeparator: " "
            ) { stagedURL in
                try fm.copyItem(at: sourceURL, to: stagedURL)
            }
        }
    }

    static func inferKind(for url: URL) -> AssetKind {
        ExternalAssetHelpers.inferKind(for: url)
    }

    static func pathFingerprint(_ path: String) -> String {
        ExternalAssetHelpers.pathFingerprint(path)
    }
}
