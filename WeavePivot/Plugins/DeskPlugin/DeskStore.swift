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
        stagingDirectory: URL = defaultStagingDirectory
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
    public internal(set) var items: [WeaveAsset] = []
    public private(set) var captureItems: [WeaveAsset] = []
    public private(set) var allCountsByKind: [AssetKind: Int] = [:]
    public internal(set) var availableTagCounts: [AssetTagCount] = []
    public var availableTags: [String] { availableTagCounts.map(\.tag) }
    public private(set) var totalDeskCount: Int = 0
    public private(set) var pinnedDeskCount: Int = 0
    public private(set) var tasks: [TaskRecord] = []
    private var dismissedTaskIDs: Set<UUID> = []
    public static let deskExportTaskKind = "desk.export"
    @ObservationIgnored public var completedTaskAutoDismissDuration: TimeInterval = 3.5
    public var viewMode: DeskViewMode = .list {
        didSet {
            guard viewMode != oldValue, !suppressViewPreferenceCallback else { return }
            onViewPreferencesChanged?(viewMode, isSortReversed)
        }
    }
    public var isSortReversed: Bool = false {
        didSet {
            guard isSortReversed != oldValue else { return }
            if !suppressViewPreferenceCallback { onViewPreferencesChanged?(viewMode, isSortReversed) }
            if hasLoadedOnce, revealedAssetIDs == nil {
                resetDiscoveryPaging()
                Task { await reload(refreshingCaptures: false) }
            }
        }
    }
    public internal(set) var showsMissingReferences = false
    public internal(set) var isCheckingReferences = false
    public internal(set) var referenceCheckFailed = false
    public internal(set) var missingExternalAssetIDs: Set<UUID> = []
    public var missingExternalCount: Int { missingExternalAssetIDs.count }
    public internal(set) var isCleaningMissingReferences = false
    public private(set) var unpinnedCleanupReminderDays: Int?
    public internal(set) var staleUnpinnedAssetIDs: Set<UUID> = []
    public var staleUnpinnedCount: Int { staleUnpinnedAssetIDs.count }
    public internal(set) var isCleaningStaleUnpinned = false
    public internal(set) var revealedAssetIDs: [UUID]?
    public internal(set) var hasMoreItems = false
    public internal(set) var isLoadingMore = false
    static let discoveryPageSize = 100
    @ObservationIgnored var discoveryLimit = DeskStore.discoveryPageSize
    @ObservationIgnored var discoveryCursor: WeaveAsset?
    @ObservationIgnored var availabilityScanGeneration: UInt64 = 0
    @ObservationIgnored var backgroundMissingScanGeneration: UInt64 = 0
    @ObservationIgnored var lastMissingScanAt: Date = .distantPast
    @ObservationIgnored var staleUnpinnedScanGeneration: UInt64 = 0
    @ObservationIgnored var lastStaleUnpinnedScanAt: Date = .distantPast
    @ObservationIgnored var privacyGeneration: UInt64 = 0
    @ObservationIgnored var committedSearch = ""
    @ObservationIgnored var requestedSearch = ""
    @ObservationIgnored var isReloading = false
    public var selectedKind: AssetKind?
    /// Ordered multi-select tag filters evaluated with case-insensitive AND semantics.
    public var selectedTags: [String] = []
    public var searchText: String = ""
    public var selection = DeskSelectionModel()
    public private(set) var mistEnabled = false
    public private(set) var hasLoadedOnce = false
    public internal(set) var lastErrorMessage: String?
    public private(set) var thumbnails: [UUID: NSImage] = [:]
    public private(set) var filePathThumbnails: [String: NSImage] = [:]
    public private(set) var activeRuleSuggestion: FlowRuleSuggestion?

    @ObservationIgnored public private(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let thumbnailService: ThumbnailService?
    @ObservationIgnored public let quickLookController: ClipboardQuickLookController
    @ObservationIgnored public var copyExternalFilesOnImport: Bool = false
    @ObservationIgnored public var doubleClickAction: DeskDoubleClickAction = .quickLook
    @ObservationIgnored public var removeUnpinnedAfterDragOut: Bool = false
    @ObservationIgnored public var autoRuleSuggestionsEnabled: Bool = true
    @ObservationIgnored public var customFlowRulesProvider: (@MainActor () -> ([CustomFlowRule], [SerialWorkflowDefinition]))?
    @ObservationIgnored public var dragStagingDirectory: URL = DeskDragProviderFactory.defaultStagingDirectory
    @ObservationIgnored public var pasteboardWriter: (@MainActor (WeaveAsset, Data?) async -> Bool)?
    @ObservationIgnored public var transferBroker: PasteboardBroker?
    @ObservationIgnored public var onItemsChanged: (@MainActor () -> Void)?
    @ObservationIgnored public var onThumbnailLoaded: (@MainActor (UUID) -> Void)?
    @ObservationIgnored public var onInventoryChanged: (@MainActor () -> Void)?
    @ObservationIgnored public var onViewPreferencesChanged: (@MainActor (DeskViewMode, Bool) -> Void)?
    /// Waits for the app's cold-start repository handover before accepting a named collection.
    @ObservationIgnored public var prepareWorksetStorage: (@MainActor () async -> Bool)?
    @ObservationIgnored private var suppressViewPreferenceCallback = false

    public func applyPersistedViewPreferences(viewMode: DeskViewMode, isSortReversed: Bool) {
        suppressViewPreferenceCallback = true
        self.viewMode = viewMode
        self.isSortReversed = isSortReversed
        suppressViewPreferenceCallback = false
    }
    @ObservationIgnored private let localize: (String) -> String
    @ObservationIgnored private var taskStreamTask: Task<Void, Never>?
    @ObservationIgnored private var taskAutoDismissTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var thumbnailLoadsInFlight: Set<UUID> = []
    @ObservationIgnored var reloadGeneration: UInt64 = 0
    @ObservationIgnored var mistReloadTask: Task<Void, Never>?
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

    struct ExternalURLCacheEntry {
        let fingerprint: String
        let lastKnownPath: String
        let resolvedURL: URL?
        let cachedAt: Date
    }

    @ObservationIgnored var externalURLCache: [UUID: ExternalURLCacheEntry] = [:]
    private static let externalURLCacheTTL: TimeInterval = 5.0
    static let maxExternalURLCacheEntries = 256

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
        for dismissTask in taskAutoDismissTasks.values {
            dismissTask.cancel()
        }
        taskAutoDismissTasks.removeAll()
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
            let decoded = await thumbnailService.decodedThumbnailCGImage(for: asset, repository: repo)
            guard let self else { return }
            self.thumbnailLoadsInFlight.remove(asset.id)
            guard !self.mistEnabled, self.repository === repo else { return }
            if let decoded {
                self.thumbnails[asset.id] = Self.makeDecodedThumbnailImage(decoded)
                if self.thumbnails.count > Self.maxCachedThumbnails {
                    self.pruneThumbnailCache()
                }
                self.onThumbnailLoaded?(asset.id)
            }
        }
    }

    private static func makeDecodedThumbnailImage(_ cgImage: CGImage) -> NSImage {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let image = NSImage(size: NSSize(width: cgImage.width, height: cgImage.height))
        image.addRepresentation(rep)
        return image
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
                let decoded = await thumbnailService.decodedThumbnailCGImage(forFilePath: path, maxPixelSize: 240)
                guard let self else { return }
                self.filePathThumbnailLoadsInFlight.remove(path)
                guard !self.mistEnabled, self.repository === repo else { return }
                if let decoded {
                    self.filePathThumbnails[path] = Self.makeDecodedThumbnailImage(decoded)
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
        Array(tasks.filter { !dismissedTaskIDs.contains($0.id) }.prefix(3))
    }

    public func dismissTask(id: UUID) {
        taskAutoDismissTasks.removeValue(forKey: id)?.cancel()
        dismissedTaskIDs.insert(id)
    }

    public func observeTasks() {
        guard taskStreamTask == nil else { return }
        let stream = taskEngine.snapshots()
        taskStreamTask = Task { [weak self] in
            for await snapshot in stream {
                guard !Task.isCancelled, let self else { break }
                self.applyTaskSnapshot(snapshot)
            }
        }
    }

    public func stopObservingTasks() {
        taskStreamTask?.cancel()
        taskStreamTask = nil
        for dismissTask in taskAutoDismissTasks.values {
            dismissTask.cancel()
        }
        taskAutoDismissTasks.removeAll()
    }

    private func applyTaskSnapshot(_ snapshot: [TaskRecord]) {
        let deskTasks = snapshot.filter { $0.kind == Self.deskExportTaskKind }
        tasks = deskTasks

        let liveIDs = Set(deskTasks.map(\.id))
        dismissedTaskIDs = dismissedTaskIDs.intersection(liveIDs)

        let now = Date()
        for record in deskTasks {
            switch record.state {
            case .queued, .running, .failed:
                taskAutoDismissTasks.removeValue(forKey: record.id)?.cancel()
            case .succeeded, .cancelled:
                guard !dismissedTaskIDs.contains(record.id) else {
                    taskAutoDismissTasks.removeValue(forKey: record.id)?.cancel()
                    continue
                }
                let elapsed = max(0, now.timeIntervalSince(record.updatedAt))
                let remaining = completedTaskAutoDismissDuration - elapsed
                if remaining <= 0 {
                    dismissTask(id: record.id)
                } else if taskAutoDismissTasks[record.id] == nil {
                    let taskID = record.id
                    let tolerance = Duration.seconds(min(0.2, max(0.005, remaining * 0.1)))
                    taskAutoDismissTasks[taskID] = Task { @MainActor [weak self] in
                        do {
                            try await Task.sleep(for: .seconds(remaining), tolerance: tolerance)
                        } catch {
                            return
                        }
                        guard !Task.isCancelled, let self else { return }
                        self.dismissTask(id: taskID)
                    }
                }
            }
        }

        let staleTimerIDs = taskAutoDismissTasks.keys.filter { !liveIDs.contains($0) || dismissedTaskIDs.contains($0) }
        for id in staleTimerIDs {
            taskAutoDismissTasks.removeValue(forKey: id)?.cancel()
        }
    }

    public func reload() async {
        mistReloadTask?.cancel()
        mistReloadTask = nil
        await reload(refreshingCaptures: true)
    }

    func reload(refreshingCaptures: Bool, selectingAllMatches: Bool = false) async {
        reloadGeneration &+= 1
        isLoadingMore = false
        let generation = reloadGeneration
        isReloading = true
        requestedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { if reloadGeneration == generation { isReloading = false } }
        let activeRepository = repository
        if refreshingCaptures {
            pendingInventorySync = true
        }
        let shouldRefreshCaptures = refreshingCaptures || pendingInventorySync
        do {
            if shouldRefreshCaptures || !hasLoadedOnce {
                let summary = try await activeRepository.summaryCounts(scope: .deskResident)
                let tagCounts = try await activeRepository.distinctTagCounts(scope: .deskResident, limit: .max)
                guard reloadGeneration == generation, activeRepository === repository else { return }
                totalDeskCount = summary.totalCount
                pinnedDeskCount = summary.pinnedCount
                allCountsByKind = summary.countsByKind
                availableTagCounts = tagCounts
                if !selectedTags.isEmpty {
                    let availableLower = Set(tagCounts.map(\.id))
                    let pruned = selectedTags.filter { availableLower.contains($0.lowercased()) }
                    if pruned != selectedTags {
                        selectedTags = pruned
                    }
                }
            }
            if shouldRefreshCaptures {
                let historyCaptures = try await activeRepository.query(
                    AssetQuery(
                        scope: .captureHistory,
                        limit: 500
                    )
                )
                guard reloadGeneration == generation, activeRepository === repository else { return }
                // A fingerprint identifies content, not ownership. Removed captures may still live on Desk.
                captureItems = historyCaptures
            }

            let queryText = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let fetched: [WeaveAsset]
            if let revealedAssetIDs, !mistEnabled {
                fetched = try await activeRepository.assets(ids: revealedAssetIDs, in: .deskResident)
            } else if mistEnabled && (!queryText.isEmpty || showsMissingReferences) {
                fetched = []
            } else {
                fetched = try await fetchDiscoveryPage(from: activeRepository, limit: selectingAllMatches ? nil : discoveryLimit + 1)
            }
            guard reloadGeneration == generation, activeRepository === repository else { return }
            let isExplicitSelection = selectingAllMatches || revealedAssetIDs != nil
            let page = isExplicitSelection ? fetched : Array(fetched.prefix(discoveryLimit))
            if refreshingCaptures && !mistEnabled && !showsMissingReferences {
                // Only probe the first visible rows during an inventory refresh. Typing a
                // query and advancing to the next page never trigger filesystem traversal.
                let changed = try await verifyReferences(Array(page.prefix(24)), in: activeRepository)
                guard reloadGeneration == generation, activeRepository === repository else { return }
                items = page.map { changed[$0.id] ?? $0 }
            } else {
                items = page
            }
            committedSearch = queryText
            hasMoreItems = !isExplicitSelection && fetched.count > discoveryLimit
            discoveryCursor = isExplicitSelection ? nil : page.last
            hasLoadedOnce = true
            if selectingAllMatches {
                discoveryLimit = max(Self.discoveryPageSize, items.count)
                selection.selectAll(items.map(\.id))
            } else {
                selection.prune(keeping: Set(items.map(\.id)))
            }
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
        guard !mistEnabled else { return false }
        var blobData: Data?
        if case .managedBlob(let blobID, let ext) = asset.payloadLocation {
            blobData = try? await repository.readManagedBlob(id: blobID, fileExtension: ext)
        }
        guard !mistEnabled, !Task.isCancelled else { return false }
        if let pasteboardWriter, board === NSPasteboard.general {
            return await pasteboardWriter(asset, blobData)
        }
        let tempBroker = PasteboardBroker(board: board)
        return (try? await tempBroker.writeValidatedAssetAsync(
            asset,
            blobData: blobData,
            plainTextOnly: false,
            currentHostOnly: true,
            canWrite: { !self.mistEnabled && !Task.isCancelled }
        )) != nil
    }

    @discardableResult
    public func copyTextToPasteboard(_ text: String, board: NSPasteboard = .general) async -> Bool {
        guard !mistEnabled else { return false }
        let data = Data(text.utf8)
        let fingerprint = ParsedPasteboardPayload.computeFingerprint(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: data
        )
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText(text),
            plainText: text,
            contentFingerprint: fingerprint,
            byteCount: Int64(data.count)
        )
        return await copyToPasteboard(asset, board: board)
    }

    /// Reads the current system pasteboard on explicit user click (`⌘V`) and collects into Weave Desk.
    @discardableResult
    public func pasteFromSystemPasteboard(board: NSPasteboard = .general) async -> [WeaveAsset] {
        guard !mistEnabled else { return [] }
        let payloads = DeskTransferInput.snapshot(board)
        return await ingestTransferPayloads(payloads)
    }

    public func ingestDroppedProviders(_ providers: [NSItemProvider]) async -> [WeaveAsset] {
        let target = repository
        let generation = ClipboardDragProviderFactory.stagingGeneration(for: dragStagingDirectory)
        let payloads = await DeskTransferInput.read(providers, limit: Int(UserSettings.defaultMaxSinglePayloadBytes)) {
            !self.mistEnabled && self.repository === target &&
                generation == ClipboardDragProviderFactory.stagingGeneration(for: self.dragStagingDirectory)
        }
        return await ingestTransferPayloads(payloads)
    }

    func ingestTransferPayloads(_ payloads: [ParsedPasteboardPayload]) async -> [WeaveAsset] {
        if payloads.allSatisfy({ $0.kind == .file }) {
            return await ingestDroppedURLs(payloads.map { URL(fileURLWithPath: $0.searchableText) })
        }
        var added: [WeaveAsset] = []
        var timestamp = Date().timeIntervalSince1970
        for parsed in payloads {
            guard !mistEnabled, !Task.isCancelled else { break }
            let now = Date(timeIntervalSince1970: timestamp)
            timestamp = timestamp.nextDown
            if parsed.kind == .file {
                let url = URL(fileURLWithPath: parsed.searchableText)
                added.append(contentsOf: await importFileURLs([url], collectedAt: now))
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
        await finishImport(added)
        return added
    }

    public func setFilter(kind: AssetKind?) async {
        mistReloadTask?.cancel()
        mistReloadTask = nil
        clearDiscoveryScope()
        resetDiscoveryPaging()
        selectedKind = kind
        await reload(refreshingCaptures: false)
    }

    public func updateSearch(_ query: String) async {
        mistReloadTask?.cancel()
        mistReloadTask = nil
        searchText = query
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if revealedAssetIDs != nil, trimmed.isEmpty { return }
        if hasLoadedOnce, trimmed == committedSearch, trimmed == requestedSearch { return }
        if !trimmed.isEmpty { revealedAssetIDs = nil }
        resetDiscoveryPaging()
        await reload(refreshingCaptures: false)
    }

    public func replaceRepository(_ repository: SQLiteAssetRepository) async {
        swapRepositoryWithoutReload(repository)
        await reload()
    }

    public func swapRepositoryWithoutReload(_ repository: SQLiteAssetRepository) {
        reloadGeneration &+= 1
        backgroundMissingScanGeneration &+= 1
        lastMissingScanAt = .distantPast
        missingExternalAssetIDs.removeAll()
        staleUnpinnedScanGeneration &+= 1
        lastStaleUnpinnedScanAt = .distantPast
        staleUnpinnedAssetIDs.removeAll()
        clearDiscoveryScope()
        resetDiscoveryPaging()
        availableTagCounts = []
        selectedTags = []
        items = []
        selection.clear()
        hasLoadedOnce = false
        captureItems = []
        self.repository = repository
        externalURLCache.removeAll(keepingCapacity: false)
    }

    public func setUnpinnedCleanupReminderDays(_ days: Int?) {
        let normalized = days.flatMap { $0 > 0 ? $0 : nil }
        guard normalized != unpinnedCleanupReminderDays else { return }
        unpinnedCleanupReminderDays = normalized
        staleUnpinnedScanGeneration &+= 1
        lastStaleUnpinnedScanAt = .distantPast
        if normalized == nil {
            staleUnpinnedAssetIDs.removeAll()
        }
    }

    public func setMistEnabled(_ enabled: Bool) {
        if enabled != mistEnabled { privacyGeneration &+= 1 }
        mistEnabled = enabled
        quickLookController.setMistEnabled(enabled)
        guard enabled else { return }
        backgroundMissingScanGeneration &+= 1
        lastMissingScanAt = .distantPast
        missingExternalAssetIDs.removeAll()
        staleUnpinnedScanGeneration &+= 1
        lastStaleUnpinnedScanAt = .distantPast
        staleUnpinnedAssetIDs.removeAll()
        let stagingDir = dragStagingDirectory
        ClipboardDragProviderFactory.invalidateStaging(for: stagingDir)
        Task {
            try? await DeskDragProviderFactory.clearStagedFiles(stagingDirectory: stagingDir)
        }
        if !searchText.isEmpty || revealedAssetIDs != nil || showsMissingReferences || !selectedTags.isEmpty {
            clearDiscoveryScope()
            resetDiscoveryPaging()
            selectedTags = []
            searchText = ""
            committedSearch = ""
            selection.clear()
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
        let added = await importFileURLs(urls)
        await finishImport(added)
        return added
    }

    private func importFileURLs(_ urls: [URL], collectedAt: Date = Date()) async -> [WeaveAsset] {
        var added: [WeaveAsset] = []
        let fm = FileManager.default
        // The Desk sorts newest first. Keep a single collection gesture in source order,
        // including assets whose default tie-break would otherwise be a random UUID.
        var timestamp = collectedAt.timeIntervalSince1970
        let repository = self.repository
        let maxManagedBytes = repository.blobStore.maxPayloadBytes

        for url in urls {
            guard !mistEnabled, !Task.isCancelled else { break }
            let now = Date(timeIntervalSince1970: timestamp)
            timestamp = timestamp.nextDown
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
                    guard let data = DeskTransferInput.readLimitedFile(standardized, limit: maxManagedBytes) else { return nil }
                    return (data, ManagedBlobStore.sha256Hex(of: data))
                }.value
                guard !mistEnabled, !Task.isCancelled else { break }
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

        return added
    }

    private func finishImport(_ added: [WeaveAsset]) async {
        guard !added.isEmpty else { return }
        await reload()
        if !mistEnabled {
            let (customRules, workflows) = customFlowRulesProvider?() ?? ([], [])
            activeRuleSuggestion = FlowRuleSuggestor.evaluate(
                newlyIngestedAssets: added,
                enabled: autoRuleSuggestionsEnabled,
                customRules: customRules,
                workflows: workflows
            )
        }
    }

    public func togglePin(_ asset: WeaveAsset) async {
        let nextPinned = !asset.isPinnedInDesk
        do {
            let updated = try await repository.setPinned(id: asset.id, pinned: nextPinned, in: .deskResident)
            if nextPinned {
                staleUnpinnedAssetIDs.remove(asset.id)
            } else if let days = unpinnedCleanupReminderDays,
                      let current = updated,
                      Self.isStaleUnpinned(current, olderThanDays: days) {
                staleUnpinnedAssetIDs.insert(asset.id)
            }
            await reload()
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
        }
    }

    /// Rebinds a missing external file reference cleanly after user relocation.
    @discardableResult
    public func relocateMissingAsset(_ asset: WeaveAsset, to url: URL) async -> WeaveAsset? {
        guard !mistEnabled, asset.scopes.contains(.deskResident), asset.payloadLocation.isExternalUserFile,
              case .success(let validatedURL) = PathSafetyGuard.validateIncomingFileURL(url) else {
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
        let targetRepo = repository
        let writeToken = beginRepositoryWrite(on: targetRepo)
        defer { endRepositoryWrite(writeToken) }
        do {
            let updated = try await targetRepo.updateExternalReference(
                id: asset.id,
                bookmarkData: bookmark,
                lastKnownPath: standardized.path,
                availability: exists ? .available : .missingExternalFile,
                replacing: asset.payloadLocation,
                in: .deskResident
            )
            guard targetRepo === repository else { return nil }
            if let updated {
                if updated.sourceAvailability == .missingExternalFile {
                    missingExternalAssetIDs.insert(updated.id)
                } else {
                    missingExternalAssetIDs.remove(updated.id)
                }
            }
            await reload()
            return updated
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    public func presentRelocatePanel(for asset: WeaveAsset) {
        Task { @MainActor in
            if let url = await JadeFileDialog.open(selection: .filesAndFolders, message: localize("desk.relocate.prompt")).first {
                _ = await relocateMissingAsset(asset, to: url)
            }
        }
    }

    /// Resolves the effective double-click action, gracefully falling back to Quick Look
    /// if standalone floating windows are unavailable in the current host surface.
    public static func resolvedDoubleClickAction(
        _ configured: DeskDoubleClickAction,
        canOpenWindow: Bool
    ) -> DeskDoubleClickAction {
        if configured == .openWindow && !canOpenWindow {
            return .quickLook
        }
        return configured
    }

    /// Non-destructively removes unpinned `.deskResident` records after a successful drag-out
    /// to an external destination, keeping pinned assets, external user files, clipboard history,
    /// and in-flight staged drag files intact.
    @discardableResult
    public func handleCompletedDragOut(
        assets: [WeaveAsset],
        operation: NSDragOperation,
        droppedInsideSourceWindow: Bool
    ) async -> Int {
        guard removeUnpinnedAfterDragOut,
              !mistEnabled,
              !operation.isEmpty,
              !droppedInsideSourceWindow,
              !assets.isEmpty else {
            return 0
        }
        let liveByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let unpinnedIDs = Set(assets.compactMap { dragged -> UUID? in
            let isPinned = liveByID[dragged.id]?.isPinnedInDesk ?? dragged.isPinnedInDesk
            return isPinned ? nil : dragged.id
        })
        guard !unpinnedIDs.isEmpty else { return 0 }
        await removeAssets(ids: unpinnedIDs, purgeDragStagedFiles: false)
        return unpinnedIDs.count
    }

    /// Removes Desk ownership, preserving any clipboard history and external user files.
    public func removeAssets(ids: Set<UUID>, purgeDragStagedFiles: Bool = true) async {
        guard !ids.isEmpty else { return }
        var deskOnlyBlobIDs: Set<UUID> = []
        var deletedAssets: [WeaveAsset] = []
        for item in items where ids.contains(item.id) {
            if let blobID = item.payloadLocation.ownedBlobID {
                deskOnlyBlobIDs.insert(blobID)
            }
        }
        do {
            deletedAssets = try await repository.remove(ids: ids, from: .deskResident)
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
        }
        let deletedIDs = Set(deletedAssets.map(\.id))
        let deletedBlobIDs = Set(deletedAssets.compactMap { $0.payloadLocation.ownedBlobID })
        for id in deletedIDs {
            thumbnails.removeValue(forKey: id)
        }
        missingExternalAssetIDs.subtract(ids)
        staleUnpinnedAssetIDs.subtract(ids)
        if !deletedIDs.isEmpty || !deletedBlobIDs.isEmpty {
            quickLookController.purgeStagedFiles(matchingIDs: deletedIDs.union(deletedBlobIDs))
        }
        if purgeDragStagedFiles {
            let deskStagedBlobs = deskOnlyBlobIDs.union(deletedBlobIDs)
            if !deskStagedBlobs.isEmpty {
                try? await DeskDragProviderFactory.clearStagedFiles(removingBlobIDs: deskStagedBlobs, stagingDirectory: dragStagingDirectory)
            }
            if !deletedBlobIDs.isEmpty {
                try? await ClipboardDragProviderFactory.clearStagedFiles(removingBlobIDs: deletedBlobIDs)
            }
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

    /// Saves a new managed plain-text artifact directly to Weave Desk (used by offline translation & Capture/Desk dialogs).
    @discardableResult
    public func saveTextToDesk(_ text: String, title: String? = nil) async -> WeaveAsset? {
        guard !mistEnabled else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let data = Data(text.utf8)
        let fingerprint = ParsedPasteboardPayload.computeFingerprint(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: data
        )
        let now = Date()
        let cleanedAlias = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText(text),
            plainText: text,
            contentFingerprint: fingerprint,
            sourceBundleID: Bundle.main.bundleIdentifier,
            isPinned: false,
            sourceAvailability: .available,
            byteCount: Int64(data.count),
            createdAt: now,
            updatedAt: now,
            customAlias: (cleanedAlias?.isEmpty == false) ? cleanedAlias : nil
        )
        let draft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: asset,
            title: asset.preferredDisplayTitle,
            searchText: asset.defaultSearchableText,
            blobData: nil
        )
        let targetRepo = self.repository
        let writeToken = beginRepositoryWrite(on: targetRepo)
        let saved = try? await targetRepo.publishManagedAssets([draft]).first
        endRepositoryWrite(writeToken)
        if let saved {
            await finishImport([saved])
        }
        return saved
    }

    /// Remove only the capture membership. Keep Desk and Clipboard references intact.
    public func removeCaptures(ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        let targetRepo = repository
        let writeToken = beginRepositoryWrite(on: targetRepo)
        defer { endRepositoryWrite(writeToken) }
        var deletedAssets: [WeaveAsset] = []
        do {
            deletedAssets = try await targetRepo.remove(ids: ids, from: .captureHistory)
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
        }
        let deletedIDs = Set(deletedAssets.map(\.id))
        let deletedBlobIDs = Set(deletedAssets.compactMap { $0.payloadLocation.ownedBlobID })
        for id in deletedIDs {
            thumbnails.removeValue(forKey: id)
        }
        if !deletedIDs.isEmpty || !deletedBlobIDs.isEmpty {
            quickLookController.purgeStagedFiles(matchingIDs: deletedIDs.union(deletedBlobIDs))
        }
        if !deletedBlobIDs.isEmpty {
            try? await DeskDragProviderFactory.clearStagedFiles(removingBlobIDs: deletedBlobIDs, stagingDirectory: dragStagingDirectory)
            try? await ClipboardDragProviderFactory.clearStagedFiles(removingBlobIDs: deletedBlobIDs)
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
        let selectedAssets = transferSelection()
        guard !selectedAssets.isEmpty else { return nil }
        return await exportAssets(selectedAssets, to: destinationDirectory)
    }

    @discardableResult
    public func exportAssets(_ assets: [WeaveAsset], to destinationDirectory: URL) async -> UUID? {
        guard !assets.isEmpty, !mistEnabled else { return nil }
        let repository = self.repository
        let inputIDs = assets.map(\.id)
        let submission = TaskSubmission(
            kind: Self.deskExportTaskKind,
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
            let urls: [URL]
            if asset.isMultiFileBundle {
                urls = try asset.allExternalFilePaths.map { path in
                    guard path.hasPrefix("/") else { throw CocoaError(.fileNoSuchFile) }
                    return URL(fileURLWithPath: path)
                }
            } else if let resolved = DeskDragProviderFactory.resolveExternalURL(bookmarkData: bookmarkData, lastKnownPath: lastKnownPath) {
                urls = [resolved]
            } else {
                throw CocoaError(.fileNoSuchFile)
            }
            guard urls.allSatisfy({ fm.fileExists(atPath: $0.path) }) else { throw CocoaError(.fileNoSuchFile) }
            for sourceURL in urls {
                try Task.checkCancellation()
                let base = sourceURL.deletingPathExtension().lastPathComponent
                try NonOverwritingExport.publish(
                    in: directory,
                    stem: base.isEmpty ? "item" : base,
                    fileExtension: sourceURL.pathExtension,
                    suffixSeparator: " "
                ) { stagedURL in
                    try fm.copyItem(at: sourceURL, to: stagedURL)
                }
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
