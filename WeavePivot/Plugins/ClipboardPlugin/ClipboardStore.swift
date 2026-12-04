import AppKit
import Foundation
import ImageIO
import Observation

/// Unified state store coordinating local SQLite FTS5 persistence, memory-only mode switching,
/// pasteboard capture, Mist Shield redaction, offline Vision OCR, snippet editing, text transforms,
/// drag/QuickLook handoff, optional Accessibility direct paste, and Desk promotion for `ClipboardPlugin`.
@MainActor
@Observable
public final class ClipboardStore {
    private struct StoredAssetKey: Hashable {
        let repositoryID: ObjectIdentifier
        let assetID: UUID

        init(repository: SQLiteAssetRepository, assetID: UUID) {
            self.repositoryID = ObjectIdentifier(repository)
            self.assetID = assetID
        }
    }

    public private(set) var repository: SQLiteAssetRepository
    public var deskRepository: SQLiteAssetRepository { stableDeskRepository ?? repository }
    public private(set) var broker: PasteboardBroker
    public private(set) var settings: UserSettings
    public private(set) var items: [WeaveAsset] = []
    private(set) var hasMoreHistory = false
    public private(set) var recentClipboard: [WeaveAsset] = []
    public private(set) var deskItems: [WeaveAsset] = []
    public private(set) var allCountsByKind: [AssetKind: Int] = [:]
    public private(set) var smartGroupCounts: [ClipboardSmartGroup: Int] = [:]
    public private(set) var availableSourceApps: [SourceAppCount] = []
    public private(set) var availableTags: [String] = []
    public private(set) var totalClipboardCount: Int = 0
    public private(set) var pinnedClipboardCount: Int = 0
    public private(set) var pasteQueue = ClipboardPasteQueue()

    public var selectedKind: AssetKind? = nil {
        didSet {
            if selectedKind != oldValue { scheduleHistoryReload() }
        }
    }
    public var selectedSourceBundleID: String? = nil {
        didSet {
            if selectedSourceBundleID != oldValue { scheduleHistoryReload() }
        }
    }
    public var selectedSmartGroup: ClipboardSmartGroup? = nil {
        didSet {
            if selectedSmartGroup != oldValue { scheduleHistoryReload() }
        }
    }
    public var selectedTag: String? = nil {
        didSet {
            if selectedTag != oldValue { scheduleHistoryReload() }
        }
    }
    public var pinnedOnly: Bool = false {
        didSet {
            if pinnedOnly != oldValue { scheduleHistoryReload() }
        }
    }
    public var searchQuery: String = "" {
        didSet {
            if searchQuery != oldValue { scheduleHistoryReload(debounce: !searchQuery.isEmpty) }
        }
    }
    public var searchMode: ClipboardSearchMode = .standard {
        didSet {
            if searchMode != oldValue { scheduleHistoryReload() }
        }
    }
    public var viewMode: DeskViewMode = .list {
        didSet {
            guard viewMode != oldValue, !suppressViewPreferenceCallback else { return }
            onViewPreferencesChanged?(viewMode, isSortReversed)
        }
    }
    public var isSortReversed: Bool = false {
        didSet {
            guard isSortReversed != oldValue else { return }
            scheduleHistoryReload()
            if !suppressViewPreferenceCallback { onViewPreferencesChanged?(viewMode, isSortReversed) }
        }
    }

    public var isSearchRegexValid: Bool {
        searchMode != .regex || ClipboardAdvancedMatcher.isValidRegex(searchQuery)
    }

    public private(set) var captureState: ClipboardCaptureState = .inactive
    public private(set) var isSkipNextCopyArmed = false
    public var isPaused: Bool {
        if case .paused = captureState { return true }
        return false
    }
    public private(set) var isMemoryOnly: Bool
    public private(set) var mistEnabled = false
    public private(set) var lastErrorSummary: String?
    private(set) var historyClearFailed = false
    @ObservationIgnored private var isClearingHistory = false
    @ObservationIgnored private var smartGroupCountsDay: Date?
    @ObservationIgnored private var passiveHarvests: [UUID: Task<Void, Never>] = [:]
    public private(set) var lastDirectPasteOutcome: DirectPasteOutcome?
    public private(set) var thumbnails: [UUID: NSImage] = [:]
    public private(set) var imageMetadata: [UUID: ImageMetadata] = [:]
    public private(set) var ocrInFlightIDs: Set<UUID> = []
    public private(set) var canUndoLastTextEdit = false

    @ObservationIgnored public let persistentDatabaseURL: URL?
    @ObservationIgnored public let persistentBlobsURL: URL?
    @ObservationIgnored public let thumbnailService: ThumbnailService?
    @ObservationIgnored public let directPasteService: DirectPasteService
    @ObservationIgnored public let quickLookController: ClipboardQuickLookController
    @ObservationIgnored public let ocrService: (any TextRecognizing)?
    @ObservationIgnored public let autoOCRImages: Bool
    @ObservationIgnored private let stableDeskRepository: SQLiteAssetRepository?
    @ObservationIgnored private let dragStagingDirectory: URL
    @ObservationIgnored private let localize: @MainActor (String) -> String
    @ObservationIgnored private var thumbnailLoadsInFlight: Set<StoredAssetKey> = []
    @ObservationIgnored private var metadataLoadsInFlight: Set<StoredAssetKey> = []
    @ObservationIgnored private var pendingOCRQueue: [WeaveAsset] = []
    @ObservationIgnored private var ocrWorkerTask: Task<Void, Never>?
    @ObservationIgnored private var inFlightOCRTasks: [StoredAssetKey: Task<String?, Never>] = [:]
    @ObservationIgnored private var automaticOCRKeys: Set<StoredAssetKey> = []
    @ObservationIgnored private var lastTextEditBackup: (assetID: UUID, kind: AssetKind, previousText: String, repository: SQLiteAssetRepository)?
    @ObservationIgnored private var ephemeralBurnTimer: Timer?
    @ObservationIgnored private var screenshotGeneration: UInt64 = 0
    @ObservationIgnored private var screenshotTasks: [UUID: Task<WeaveAsset?, Never>] = [:]
    @ObservationIgnored public var onSearchCatalogUpdated: (@MainActor ([IslandSearchItem]) -> Void)?
    @ObservationIgnored public var onWingClaimChanged: (@MainActor (IslandWingClaim?) -> Void)?
    @ObservationIgnored public var onQueueWingClaimChanged: (@MainActor (IslandWingClaim?) -> Void)?
    @ObservationIgnored public var onQueueChanged: (@MainActor (ClipboardPasteQueue) -> Void)?
    @ObservationIgnored public var onDeliberateCollect: (@MainActor (String) -> Void)?
    @ObservationIgnored var onPassiveCaptureChanged: (@MainActor () -> Void)?
    @ObservationIgnored public var onRepositoryChanged: (@MainActor (SQLiteAssetRepository) -> Void)?
    @ObservationIgnored public var onViewPreferencesChanged: (@MainActor (DeskViewMode, Bool) -> Void)?
    @ObservationIgnored private var suppressViewPreferenceCallback = false
    @ObservationIgnored private var suppressFilterReload = false
    @ObservationIgnored private var inventoryGeneration: UInt64 = 0
    @ObservationIgnored private var historyGeneration: UInt64 = 0
    @ObservationIgnored private var historyReloadTask: Task<Void, Never>?
    @ObservationIgnored private var historyLimit = 200

    public func applyPersistedViewPreferences(viewMode: DeskViewMode, isSortReversed: Bool) {
        suppressViewPreferenceCallback = true
        self.viewMode = viewMode
        self.isSortReversed = isSortReversed
        suppressViewPreferenceCallback = false
    }

    public init(
        repository: SQLiteAssetRepository,
        broker: PasteboardBroker,
        settings: UserSettings = .defaults,
        deskRepository: SQLiteAssetRepository? = nil,
        persistentDatabaseURL: URL? = nil,
        persistentBlobsURL: URL? = nil,
        thumbnailService: ThumbnailService? = nil,
        ocrService: (any TextRecognizing)? = AppleVisionOCRService(),
        autoOCRImages: Bool = false,
        directPasteService: DirectPasteService = DirectPasteService(),
        quickLookController: ClipboardQuickLookController = .shared,
        localize: @escaping @MainActor (String) -> String = { $0 }
    ) {
        self.repository = repository
        self.broker = broker
        self.dragStagingDirectory = broker.board.name == .general
            ? ClipboardDragProviderFactory.clipboardStagingDirectory
            : FileManager.default.temporaryDirectory.appendingPathComponent("WeavePivot-ClipboardDrag-\(UUID().uuidString)", isDirectory: true)
        self.settings = settings
        self.stableDeskRepository = deskRepository
        self.persistentDatabaseURL = persistentDatabaseURL
        self.persistentBlobsURL = persistentBlobsURL
        self.thumbnailService = thumbnailService
        self.ocrService = ocrService
        self.autoOCRImages = autoOCRImages
        self.directPasteService = directPasteService
        self.quickLookController = quickLookController
        self.localize = localize
        self.isMemoryOnly = (repository.mode == .memoryOnly)
        self.broker.excludedBundleIDs = settings.excludedClipboardBundleIDs
        self.broker.capturePolicy = settings.capturePolicy
        self.broker.preservesBrowserHTML = settings.clipboardPreservesBrowserHTML
        self.broker.sensitiveFilter = SensitiveContentFilter(
            isEnabled: settings.sensitiveRegexFilterEnabled,
            customPatterns: settings.customSensitiveRegexPatterns
        )
        self.captureState = broker.captureState
        self.isSkipNextCopyArmed = broker.isSkipNextCopyArmed
        self.broker.onCaptureStateChanged = { [weak self] state in
            self?.syncCaptureState(state)
        }
        self.broker.onSkipNextCopyChanged = { [weak self] isArmed in
            self?.isSkipNextCopyArmed = isArmed
        }
        self.broker.onCaptureInvalidated = { [weak self] in
            guard let self else { return }
            for harvest in self.passiveHarvests.values { harvest.cancel() }
            self.invalidateScreenshotCapture()
            self.onPassiveCaptureChanged?()
        }
    }

    public static func makeDefault(
        memoryOnly: Bool,
        allowPersistentUpgrade: Bool = true,
        board: NSPasteboard = .general,
        settings: UserSettings = .defaults,
        deskRepository: SQLiteAssetRepository? = nil,
        thumbnailService: ThumbnailService? = nil,
        ocrService: (any TextRecognizing)? = AppleVisionOCRService(),
        autoOCRImages: Bool = false,
        directPasteService: DirectPasteService = DirectPasteService(),
        quickLookController: ClipboardQuickLookController = .shared,
        localize: @escaping @MainActor (String) -> String = { $0 }
    ) throws -> ClipboardStore {
        let (dbURL, blobsURL) = defaultStorageURLs()
        let effectiveMemoryOnly = memoryOnly || !allowPersistentUpgrade || !settings.clipboardPersistenceEnabled
        let repo: SQLiteAssetRepository
        if effectiveMemoryOnly {
            repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        } else {
            repo = try deskRepository ?? makePersistentDeskRepository()
        }
        let broker = PasteboardBroker(
            board: board,
            maxPayloadBytes: Int(settings.clipboardMaxSinglePayloadBytes)
        )
        broker.excludedBundleIDs = settings.excludedClipboardBundleIDs

        var effectiveSettings = settings
        effectiveSettings.clipboardPersistenceEnabled = !effectiveMemoryOnly
        return ClipboardStore(
            repository: repo,
            broker: broker,
            settings: effectiveSettings,
            deskRepository: deskRepository ?? (effectiveMemoryOnly ? nil : repo),
            persistentDatabaseURL: allowPersistentUpgrade ? dbURL : nil,
            persistentBlobsURL: allowPersistentUpgrade ? blobsURL : nil,
            thumbnailService: thumbnailService,
            ocrService: ocrService,
            autoOCRImages: autoOCRImages,
            directPasteService: directPasteService,
            quickLookController: quickLookController,
            localize: localize
        )
    }

    /// Builds a crash-free memory-only fallback store when persistent storage initialization fails.
    public static func makeMemoryFallback(
        board: NSPasteboard,
        settings: UserSettings = .defaults,
        thumbnailService: ThumbnailService? = nil,
        ocrService: (any TextRecognizing)? = AppleVisionOCRService(),
        autoOCRImages: Bool = false,
        directPasteService: DirectPasteService = DirectPasteService(),
        quickLookController: ClipboardQuickLookController = .shared,
        degradedReason: String? = nil,
        localize: @escaping @MainActor (String) -> String = { $0 }
    ) -> ClipboardStore {
        let blobStore = ManagedBlobStore(
            memoryOnlyWithMaxPayloadBytes: max(1, Int(UserSettings.defaultManagedBlobSoftLimitBytes))
        )
        let repo = SQLiteAssetRepository.makeMemoryFallback(blobStore: blobStore)
        let broker = PasteboardBroker(
            board: board,
            maxPayloadBytes: max(1, Int(settings.clipboardMaxSinglePayloadBytes))
        )
        broker.excludedBundleIDs = settings.excludedClipboardBundleIDs
        var effectiveSettings = settings
        effectiveSettings.clipboardPersistenceEnabled = false
        let store = ClipboardStore(
            repository: repo,
            broker: broker,
            settings: effectiveSettings,
            deskRepository: repo,
            thumbnailService: thumbnailService,
            ocrService: ocrService,
            autoOCRImages: autoOCRImages,
            directPasteService: directPasteService,
            quickLookController: quickLookController,
            localize: localize
        )
        if let degradedReason, !degradedReason.isEmpty {
            store.lastErrorSummary = LogRedactor.redact(degradedReason)
        }
        return store
    }

    static func makePersistentDeskRepository() throws -> SQLiteAssetRepository {
        let (dbURL, blobsURL) = defaultStorageURLs()
        return try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dbURL),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
        )
    }

    private static func defaultStorageURLs() -> (database: URL, blobs: URL) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let baseDir = appSupport.appendingPathComponent("WeavePivot", isDirectory: true)
        let dbURL = baseDir.appendingPathComponent("Database", isDirectory: true)
            .appendingPathComponent("weavepivot.sqlite")
        let blobsURL = baseDir.appendingPathComponent("ManagedBlobs", isDirectory: true)
        return (dbURL, blobsURL)
    }

    func repository(for asset: WeaveAsset) -> SQLiteAssetRepository {
        (asset.scopes.contains(.deskResident) || asset.scopes.contains(.captureHistory)) ? deskRepository : repository
    }

    func lookupAsset(id: UUID, preferredScope: RetentionScope? = nil) async -> WeaveAsset? {
        let repository = self.repository
        if preferredScope != .deskResident && preferredScope != .captureHistory,
           let asset = try? await repository.asset(id: id, in: .clipboardHistory),
           repository === self.repository {
            return asset
        }
        if preferredScope == .captureHistory {
            return try? await deskRepository.asset(id: id, in: .captureHistory)
        }
        if preferredScope != .clipboardHistory {
            if let deskAsset = try? await deskRepository.asset(id: id, in: .deskResident) {
                return deskAsset
            }
            return try? await deskRepository.asset(id: id, in: .captureHistory)
        }
        return nil
    }

    private static let maxCachedThumbnails = 200
    private static let maxCachedImageMetadata = 200

    private func pruneInMemoryCaches() {
        let liveIDs = Set(items.map(\.id))
            .union(recentClipboard.map(\.id))
            .union(deskItems.map(\.id))
        if !thumbnails.isEmpty {
            thumbnails = thumbnails.filter { liveIDs.contains($0.key) }
            if thumbnails.count > Self.maxCachedThumbnails {
                var keep: Set<UUID> = []
                for asset in recentClipboard + deskItems + items {
                    if thumbnails[asset.id] != nil {
                        keep.insert(asset.id)
                        if keep.count >= Self.maxCachedThumbnails { break }
                    }
                }
                thumbnails = thumbnails.filter { keep.contains($0.key) }
            }
        }
        if !imageMetadata.isEmpty {
            imageMetadata = imageMetadata.filter { liveIDs.contains($0.key) }
            if imageMetadata.count > Self.maxCachedImageMetadata {
                var keep: Set<UUID> = []
                for asset in recentClipboard + deskItems + items {
                    if imageMetadata[asset.id] != nil {
                        keep.insert(asset.id)
                        if keep.count >= Self.maxCachedImageMetadata { break }
                    }
                }
                imageMetadata = imageMetadata.filter { keep.contains($0.key) }
            }
        }
    }

    /// Invalidates cached thumbnail & image metadata so edited capture assets refresh cleanly in Clipboard.
    public func invalidateThumbnail(for assetID: UUID) {
        thumbnails.removeValue(forKey: assetID)
        imageMetadata.removeValue(forKey: assetID)
        thumbnailLoadsInFlight = thumbnailLoadsInFlight.filter { $0.assetID != assetID }
    }

    /// Pre-seeds an already downsampled thumbnail so freshly copied screenshots render immediately on Golden Weft and Clipboard.
    public func seedThumbnail(for assetID: UUID, image: NSImage) {
        thumbnails[assetID] = image
        thumbnailLoadsInFlight = thumbnailLoadsInFlight.filter { $0.assetID != assetID }
        if thumbnails.count > Self.maxCachedThumbnails {
            pruneInMemoryCaches()
        }
    }

    /// Records a newly copied screenshot directly into the active clipboard history repository
    /// (used when memory-only clipboard mode separates `repository` from `deskRepository`).
    @discardableResult
    public func recordCapturedImageInClipboardHistory(
        imageData: Data,
        fileExtension: String,
        pixelWidth: Int,
        pixelHeight: Int,
        sourceBundleID: String?
    ) async -> WeaveAsset? {
        guard !imageData.isEmpty else { return nil }
        let ext = ManagedBlobStore.sanitizeExtension(fileExtension)
        let digest = ManagedBlobStore.sha256Hex(of: imageData)
        let now = Date()
        let title = "\(pixelWidth) × \(pixelHeight) \(ext.uppercased())"
        let asset = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: ext),
            contentFingerprint: "capture-png:\(digest)",
            sourceBundleID: sourceBundleID,
            isPinned: false,
            sourceAvailability: .available,
            byteCount: Int64(imageData.count),
            createdAt: now,
            updatedAt: now
        )
        let draft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: asset,
            title: title,
            searchText: "\(title) screenshot capture \(ext)",
            blobData: imageData
        )
        guard let saved = try? await repository.publishManagedAssets([draft]).first else { return nil }
        await reload()
        return saved
    }

    public func ensureThumbnail(for asset: WeaveAsset) {
        let repo = repository(for: asset)
        let key = StoredAssetKey(repository: repo, assetID: asset.id)
        guard ThumbnailService.supportsThumbnail(for: asset),
              let thumbnailService,
              thumbnails[asset.id] == nil,
              thumbnailLoadsInFlight.insert(key).inserted else {
            return
        }
        Task { @MainActor [weak self] in
            let data = await thumbnailService.thumbnailData(for: asset, repository: repo)
            guard let self else { return }
            self.thumbnailLoadsInFlight.remove(key)
            guard self.repository(for: asset) === repo else { return }
            if let data, let image = NSImage(data: data) {
                self.thumbnails[asset.id] = image
                if self.thumbnails.count > Self.maxCachedThumbnails {
                    self.pruneInMemoryCaches()
                }
            }
        }
    }

    public func startMonitoring() {
        broker.start { [weak self] payloads, sourceBundleID in
            guard let self, !self.isClearingHistory else { return }
            let id = UUID()
            let generation = self.broker.captureGeneration
            let repository = self.repository
            self.passiveHarvests[id] = Task { [weak self] in
                guard let self else { return }
                defer { self.passiveHarvests.removeValue(forKey: id) }
                for payload in payloads {
                    guard !Task.isCancelled, !self.isClearingHistory, self.broker.captureGeneration == generation, self.broker.allowsPassiveCapture,
                          self.repository === repository else { return }
                    await self.ingest(payload: payload, sourceBundleID: sourceBundleID)
                }
            }
        }
        if isPaused { publishPausedWingClaim() }
        syncEphemeralBurnTimer()
    }

    public func ensureImageMetadata(for asset: WeaveAsset) {
        let repo = repository(for: asset)
        let key = StoredAssetKey(repository: repo, assetID: asset.id)
        guard asset.kind == .image,
              imageMetadata[asset.id] == nil,
              case .managedBlob(let blobID, let ext) = asset.payloadLocation,
              metadataLoadsInFlight.insert(key).inserted else {
            return
        }
        Task { @MainActor [weak self] in
            let data = try? await repo.readManagedBlob(id: blobID, fileExtension: ext)
            guard let self else { return }
            self.metadataLoadsInFlight.remove(key)
            guard self.repository(for: asset) === repo else { return }
            if let data, let meta = AssetContextDetector.imageMetadata(from: data, fileExtension: ext) {
                self.imageMetadata[asset.id] = meta
                if self.imageMetadata.count > Self.maxCachedImageMetadata {
                    self.pruneInMemoryCaches()
                }
            }
        }
    }

    public func stopMonitoring() {
        broker.stop()
        for harvest in passiveHarvests.values { harvest.cancel() }
        ephemeralBurnTimer?.invalidate()
        ephemeralBurnTimer = nil
        cancelAutomaticOCR()
        for task in inFlightOCRTasks.values {
            task.cancel()
        }
        inFlightOCRTasks.removeAll()
        ocrInFlightIDs.removeAll()
        quickLookController.cleanUpStagedFiles()
    }

    @discardableResult
    public func ingest(payload: ParsedPasteboardPayload, sourceBundleID: String?) async -> WeaveAsset? {
        let repository = self.repository
        do {
            let location: PayloadStorageLocation
            let blobData: Data?
            if payload.kind == .image || payload.contentType == "public.rtf" || payload.contentType == "public.html" {
                location = .managedBlob(blobID: UUID(), fileExtension: payload.fileExtension)
                blobData = payload.data
            } else if payload.kind == .file {
                location = .externalReference(bookmarkData: Data(), lastKnownPath: payload.searchableText)
                blobData = nil
            } else {
                location = .inlineText(payload.searchableText)
                blobData = nil
            }

            let now = Date()
            let asset = WeaveAsset(
                kind: payload.kind,
                scopes: [.clipboardHistory],
                payloadLocation: location,
                plainText: payload.plainText,
                contentFingerprint: payload.fingerprint,
                sourceBundleID: sourceBundleID,
                isPinned: false,
                sourceAvailability: .available,
                byteCount: Int64(payload.data.count),
                createdAt: now,
                updatedAt: now
            )
            let draft = SQLiteAssetRepository.ManagedAssetDraft(
                asset: asset,
                title: asset.defaultDisplayTitle,
                searchText: payload.searchableText,
                blobData: blobData
            )
            guard let saved = try await repository.publishManagedAssets([draft]).first,
                  self.repository === repository else { return nil }
            let evicted = try await repository.enforceRetentionReturningRemoved(settings: settings, now: now)
            if !evicted.isEmpty {
                await purgeStagedAndThumbnails(for: evicted)
            }
            guard self.repository === repository else { return nil }
            if pasteQueue.isActive {
                pasteQueue.recordCapturedIfActive(saved.id)
                publishQueueState()
            }
            await reload()
            if autoOCRImages && saved.kind == .image && saved.ocrText == nil {
                enqueueBackgroundOCR(for: saved)
            }
            return saved
        } catch {
            lastErrorSummary = String(describing: error)
            return nil
        }
    }

    public func collectDroppedFiles(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        let fm = FileManager.default
        for url in urls where url.isFileURL {
            guard case .success(let validatedURL) = PathSafetyGuard.validateIncomingFileURL(url) else {
                continue
            }
            let standardized = validatedURL.standardizedFileURL
            let path = standardized.path
            let exists = fm.fileExists(atPath: path)
            let bookmark = (try? standardized.bookmarkData(
                options: [.minimalBookmark],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )) ?? Data()
            let kind = DeskStore.inferKind(for: standardized)
            let fingerprint = DeskStore.pathFingerprint(path)
            let now = Date()
            let fileSize = (try? standardized.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            let asset = WeaveAsset(
                kind: kind,
                scopes: [.deskResident],
                payloadLocation: .externalReference(bookmarkData: bookmark, lastKnownPath: path),
                contentFingerprint: fingerprint,
                isPinned: false,
                sourceAvailability: exists ? .available : .missingExternalFile,
                byteCount: max(0, fileSize),
                createdAt: now,
                updatedAt: now
            )
            _ = try? await deskRepository.upsert(
                asset,
                title: standardized.lastPathComponent,
                searchText: path
            )
        }
        await reload()
    }

    public func clearFilters() {
        suppressFilterReload = true
        selectedKind = nil
        selectedSourceBundleID = nil
        selectedSmartGroup = nil
        selectedTag = nil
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

    private func scheduleHistoryReload(debounce: Bool = false, resetLimit: Bool = true) {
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
            let tags = try await repository.distinctTags(scope: .clipboardHistory, limit: .max)
            let recentClipboard = try await repository.overlayInventory(in: .clipboardHistory, limit: 60)
            let desk = try await deskRepository.overlayInventory(in: .deskResident, limit: 60)
            let countedAt = Date()
            let smartCounts: [ClipboardSmartGroup: Int]
            if summary.totalCount > 0 {
                let allClipboard = try await repository.query(AssetQuery(scope: .clipboardHistory))
                guard generation == inventoryGeneration, repository === self.repository, !Task.isCancelled else { return }
                smartCounts = await Self.computeSmartGroupCounts(allClipboard, now: countedAt)
            } else {
                smartCounts = [:]
            }
            guard generation == inventoryGeneration, repository === self.repository, !Task.isCancelled else { return }

            totalClipboardCount = summary.totalCount
            pinnedClipboardCount = summary.pinnedCount
            allCountsByKind = summary.countsByKind
            smartGroupCounts = smartCounts
            smartGroupCountsDay = countedAt
            availableSourceApps = sources
            availableTags = tags
            suppressFilterReload = true
            if let activeSource = selectedSourceBundleID, !sources.contains(where: { $0.bundleID == activeSource }) {
                selectedSourceBundleID = nil
            }
            if let activeTag = selectedTag,
               !tags.contains(where: { $0.caseInsensitiveCompare(activeTag) == .orderedSame }) {
                selectedTag = nil
            }
            suppressFilterReload = false

            self.recentClipboard = recentClipboard
            deskItems = desk
            publishSearchCatalog(clipboard: recentClipboard, desk: desk)
            historyReloadTask?.cancel()
            historyReloadTask = nil
            await reloadHistory()
        } catch {
            guard generation == inventoryGeneration, repository === self.repository, !Task.isCancelled else { return }
            lastErrorSummary = LogRedactor.redact(error.localizedDescription)
        }
    }

    private func reloadHistory() async {
        historyGeneration &+= 1
        let generation = historyGeneration
        let repository = self.repository
        let masked = mistEnabled
        let group = masked ? nil : selectedSmartGroup
        let tag = masked ? nil : selectedTag
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = searchMode
        let reversed = isSortReversed
        let limit = historyLimit
        do {
            let assets = try await repository.query(AssetQuery(
                scope: .clipboardHistory,
                kind: selectedKind,
                sourceBundleID: masked ? nil : selectedSourceBundleID,
                pinnedOnly: pinnedOnly,
                limit: !reversed && query.isEmpty && group == nil && tag == nil ? limit + 1 : nil
            ))
            guard generation == historyGeneration, repository === self.repository, !Task.isCancelled else { return }
            let matches = await Self.filterSearchAssets(assets, query: query, mode: mode, masked: masked, group: group, tag: tag)
            guard generation == historyGeneration, repository === self.repository, !Task.isCancelled else { return }
            hasMoreHistory = matches.count > limit
            if reversed {
                // Keep pinned items anchored even when slicing oldest-first pagination windows.
                let pinned = matches.filter(\.isPinned)
                let unpinned = matches.filter { !$0.isPinned }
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

    nonisolated private static func computeSmartGroupCounts(
        _ assets: [WeaveAsset],
        now: Date
    ) async -> [ClipboardSmartGroup: Int] {
        let worker = Task.detached(priority: .userInitiated) {
            ClipboardSmartGroupClassifier.counts(for: assets, now: now)
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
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

    func searchRetainedAssets(
        in scope: RetentionScope,
        query: String,
        masked: Bool
    ) async -> [WeaveAsset] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, mistEnabled == masked else { return [] }
        let repository = scope == .deskResident ? deskRepository : self.repository
        guard let assets = try? await repository.query(AssetQuery(scope: scope)), !Task.isCancelled else { return [] }
        let matches = await Self.filterSearchAssets(assets, query: trimmed, masked: masked)
        guard !Task.isCancelled, mistEnabled == masked,
              repository === (scope == .deskResident ? deskRepository : self.repository) else { return [] }
        return matches
    }

    func searchIslandAssets(_ query: String, masked: Bool, includesClipboard: Bool) async -> [IslandSearchHit] {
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

    private func writeBack(
        _ asset: WeaveAsset,
        plainTextOnly: Bool,
        canWrite: @MainActor () -> Bool,
        onWritten: @MainActor () -> Void = {}
    ) async throws(PasteboardBroker.WriteFailure) -> Int {
        let source = repository(for: asset)
        var blobData: Data?
        if case .managedBlob(let blobID, let ext) = asset.payloadLocation,
           !(plainTextOnly && asset.readableText != nil) {
            blobData = try? await source.readManagedBlob(id: blobID, fileExtension: ext)
        }
        let written = try broker.writeValidatedAsset(
            asset,
            blobData: blobData,
            plainTextOnly: plainTextOnly,
            currentHostOnly: true,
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

    private struct PasteRequest {
        let direct: DirectPasteService.Request
        let boardVersion: Int
    }

    private func preparePasteRequest(yieldFocus: Bool, allowDirectPaste: Bool = true) -> PasteRequest {
        PasteRequest(
            direct: directPasteService.preparePaste(
                enabled: allowDirectPaste && settings.clipboardAutoPasteEnabled, yieldFocus: yieldFocus
            ),
            boardVersion: broker.board.changeCount
        )
    }

    private func ownsUnchangedPasteboard(_ request: PasteRequest) -> Bool {
        directPasteService.isCurrent(request.direct) && broker.board.changeCount == request.boardVersion
    }

    /// Copies the selected asset and optionally pastes it to the application captured at invocation.
    @discardableResult
    public func pasteOrCopy(
        _ asset: WeaveAsset,
        plainTextOnly: Bool? = nil,
        yieldFocus: Bool = false,
        allowDirectPaste: Bool = true
    ) async -> DirectPasteOutcome {
        let request = preparePasteRequest(yieldFocus: yieldFocus, allowDirectPaste: allowDirectPaste)
        return await pasteOrCopy(asset, plainTextOnly: plainTextOnly, request: request)
    }

    private func pasteOrCopy(
        _ asset: WeaveAsset,
        plainTextOnly: Bool?,
        request: PasteRequest,
        queuedID: UUID? = nil
    ) async -> DirectPasteOutcome {
        let written: Int
        let asPlainText = asset.usesPlainTextForClipboardCopy(
            defaultPreference: settings.clipboardPrefersPlainText,
            override: plainTextOnly
        )
        do {
            written = try await writeBack(asset, plainTextOnly: asPlainText, canWrite: {
                self.ownsUnchangedPasteboard(request) && (queuedID == nil || self.pasteQueue.peekNext == queuedID)
            }, onWritten: {
                if queuedID != nil {
                    self.pasteQueue.popNext()
                    self.publishQueueState()
                }
            })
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
        return outcome
    }

    private func performDirectPaste(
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

    func pasteOrCopyByID(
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

    // MARK: - Local Offline Image OCR (`CLP-06`)

    /// Runs on-device Apple Vision OCR on a copied image, persists indexed OCR text for search,
    /// and optionally copies recognized text straight to the pasteboard.
    @discardableResult
    public func extractTextFromImage(_ asset: WeaveAsset, copyToPasteboard: Bool = true) async -> String? {
        await extractTextFromImage(asset, copyToPasteboard: copyToPasteboard, automatic: false)
    }

    private func extractTextFromImage(_ asset: WeaveAsset, copyToPasteboard: Bool, automatic: Bool) async -> String? {
        guard asset.kind == .image, let ocrService else { return nil }
        if let cached = asset.ocrText, !cached.isEmpty {
            if copyToPasteboard { _ = copyText(cached) }
            return cached
        }
        // Coalesce duplicate manual + automatic OCR requests for the same image asset (`MT-06`).
        let repo = repository(for: asset)
        let key = StoredAssetKey(repository: repo, assetID: asset.id)
        if let existingTask = inFlightOCRTasks[key] {
            if !automatic && existingTask.isCancelled {
                _ = await existingTask.value
                guard !Task.isCancelled else { return nil }
                return await extractTextFromImage(asset, copyToPasteboard: copyToPasteboard, automatic: false)
            }
            if !automatic { automaticOCRKeys.remove(key) }
            let recognized = await existingTask.value
            if let recognized, !recognized.isEmpty, copyToPasteboard {
                _ = copyText(recognized)
            }
            return recognized
        }
        guard case .managedBlob(let blobID, let ext) = asset.payloadLocation else { return nil }
        ocrInFlightIDs.insert(asset.id)
        let task = Task<String?, Never> { @MainActor [weak self] in
            defer {
                if let self {
                    self.inFlightOCRTasks.removeValue(forKey: key)
                    self.automaticOCRKeys.remove(key)
                    self.ocrInFlightIDs = Set(self.inFlightOCRTasks.keys.map(\.assetID))
                }
            }
            do {
                let blobData = try await repo.readManagedBlob(id: blobID, fileExtension: ext)
                guard let source = CGImageSourceCreateWithData(blobData as CFData, nil),
                      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    return nil
                }
                let recognized = try await ocrService.recognizeText(
                    in: cgImage,
                    languages: ["zh-Hans", "zh-Hant", "en-US"]
                )
                let cleaned = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !Task.isCancelled, !cleaned.isEmpty else { return nil }
                _ = try? await repo.updateImageOCRText(id: asset.id, ocrText: cleaned)
                await self?.reload()
                return cleaned
            } catch {
                return nil
            }
        }
        inFlightOCRTasks[key] = task
        if automatic { automaticOCRKeys.insert(key) }
        let result = await task.value
        if let result, !result.isEmpty, copyToPasteboard {
            _ = copyText(result)
        }
        return result
    }

    private func enqueueBackgroundOCR(for asset: WeaveAsset) {
        let key = StoredAssetKey(repository: repository(for: asset), assetID: asset.id)
        guard autoOCRImages, settings.clipboardAutoOCRImagesEnabled, ocrService != nil,
              !pendingOCRQueue.contains(where: { $0.id == asset.id }),
              inFlightOCRTasks[key] == nil else {
            return
        }
        pendingOCRQueue.append(asset)
        guard ocrWorkerTask == nil else { return }
        ocrWorkerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, !self.pendingOCRQueue.isEmpty {
                let next = self.pendingOCRQueue.removeFirst()
                _ = await self.extractTextFromImage(next, copyToPasteboard: false, automatic: true)
                // Gentle throttle to avoid hogging CPU during bursts of copied images.
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
            if !Task.isCancelled { self?.ocrWorkerTask = nil }
        }
    }

    private func cancelAutomaticOCR() {
        pendingOCRQueue.removeAll()
        ocrWorkerTask?.cancel()
        ocrWorkerTask = nil
        for key in automaticOCRKeys { inFlightOCRTasks[key]?.cancel() }
        automaticOCRKeys.removeAll()
    }

    // MARK: - Inline Text Editing, Snippets & Transformations (`CLP-08`, `CLP-09`)

    /// Manually creates a reusable text snippet (pinned by default so rolling retention keeps it).
    @discardableResult
    public func createSnippet(text: String, pinned: Bool = true) async -> WeaveAsset? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let data = Data(text.utf8)
        let fingerprint = ParsedPasteboardPayload.computeFingerprint(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: data
        )
        let now = Date()
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText(text),
            plainText: text,
            contentFingerprint: fingerprint,
            sourceBundleID: Bundle.main.bundleIdentifier,
            isPinned: pinned,
            sourceAvailability: .available,
            byteCount: Int64(data.count),
            createdAt: now,
            updatedAt: now
        )
        do {
            let saved = try await repository.upsert(
                asset,
                title: asset.defaultDisplayTitle,
                searchText: asset.defaultSearchableText
            )
            if pinned && !saved.isPinned {
                _ = try? await repository.setPinned(id: saved.id, pinned: true)
            }
            await reload()
            return items.first { $0.id == saved.id } ?? saved
        } catch {
            lastErrorSummary = String(describing: error)
            return nil
        }
    }

    /// Updates a text item in place (with 1-step undo backup) or saves edited text as a new clipboard item.
    @discardableResult
    public func updateTextAsset(
        _ asset: WeaveAsset,
        newText: String,
        saveAsNew: Bool = false
    ) async -> WeaveAsset? {
        guard !newText.isEmpty else { return nil }
        if saveAsNew {
            return await createSnippet(text: newText, pinned: asset.isPinned)
        }
        let previousText = asset.readableText
        let data = Data(newText.utf8)
        let fingerprint = ParsedPasteboardPayload.computeFingerprint(
            kind: asset.kind == .link ? .link : .text,
            contentType: asset.kind == .link ? "public.url" : "public.utf8-plain-text",
            data: data
        )
        do {
            let repo = repository(for: asset)
            let updated = try await repo.updateTextContent(
                id: asset.id,
                newText: newText,
                newFingerprint: fingerprint
            )
            if let previousText, let updated {
                if updated.id == asset.id {
                    lastTextEditBackup = (assetID: updated.id, kind: asset.kind, previousText: previousText, repository: repo)
                    canUndoLastTextEdit = true
                } else {
                    lastTextEditBackup = nil
                    canUndoLastTextEdit = false
                }
            }
            await reload()
            return updated
        } catch {
            lastErrorSummary = String(describing: error)
            return nil
        }
    }

    @discardableResult
    public func undoLastTextEdit() async -> Bool {
        guard let backup = lastTextEditBackup else { return false }
        lastTextEditBackup = nil
        canUndoLastTextEdit = false
        let data = Data(backup.previousText.utf8)
        let isLink = backup.kind == .link
        let fingerprint = ParsedPasteboardPayload.computeFingerprint(
            kind: isLink ? .link : .text,
            contentType: isLink ? "public.url" : "public.utf8-plain-text",
            data: data
        )
        let restored = try? await backup.repository.updateTextContent(
            id: backup.assetID,
            newText: backup.previousText,
            newFingerprint: fingerprint
        )
        await reload()
        return restored != nil
    }

    /// Runs an offline text transformation and either copies the result or replaces the item in place (`CLP-09`).
    @discardableResult
    public func applyTransform(
        _ kind: TextTransformKind,
        to asset: WeaveAsset,
        replaceInPlace: Bool = false
    ) async -> String? {
        guard let sourceText = asset.readableText,
              let transformed = AssetContextDetector.transform(sourceText, using: kind),
              !transformed.isEmpty else {
            return nil
        }
        if replaceInPlace {
            _ = await updateTextAsset(asset, newText: transformed, saveAsNew: false)
        }
        _ = copyText(transformed)
        return transformed
    }

    // MARK: - Sequential Paste Queue (`CLP-18`)

    public func togglePasteQueue() {
        pasteQueue.toggleActive()
        publishQueueState()
    }

    public func setPasteQueueActive(_ active: Bool) {
        pasteQueue.setActive(active)
        publishQueueState()
    }

    public func setPasteQueueMode(_ mode: PasteQueueMode) {
        pasteQueue.mode = mode
        publishQueueState()
    }

    public func enqueueToPasteQueue(_ assetIDs: [UUID]) {
        guard !assetIDs.isEmpty else { return }
        pasteQueue.setActive(true)
        pasteQueue.enqueueBatch(assetIDs)
        publishQueueState()
    }

    public func skipNextInPasteQueue() {
        _ = pasteQueue.skipNext()
        publishQueueState()
    }

    public func removeFromPasteQueue(_ assetID: UUID) {
        pasteQueue.remove(assetID)
        publishQueueState()
    }

    public func clearPasteQueue() {
        pasteQueue.clear()
        publishQueueState()
    }

    /// Pops the next queued item (`FIFO`/`LIFO`) and writes or directly pastes it (`⌃⇧V`, `CLP-18`).
    /// Works seamlessly even when Accessibility permission is absent (falls back to pasteboard copy without blocking).
    @discardableResult
    public func popAndPasteNextFromQueue(yieldFocus: Bool = true) async -> DirectPasteOutcome? {
        let request = preparePasteRequest(yieldFocus: yieldFocus)
        while let nextID = pasteQueue.peekNext {
            let source = repository
            let item: WeaveAsset?
            do {
                item = try await source.asset(id: nextID, in: .clipboardHistory)
            } catch {
                return .copyFailed
            }
            guard source === repository, ownsUnchangedPasteboard(request), pasteQueue.peekNext == nextID else {
                return nil
            }
            if let item {
                return await pasteOrCopy(item, plainTextOnly: nil, request: request, queuedID: nextID)
            }
            // Remove only a known missing record. A busy or superseded request keeps the queue intact.
            pasteQueue.popNext()
            publishQueueState()
        }
        return nil
    }

    private func publishQueueState() {
        onQueueChanged?(pasteQueue)
        if pasteQueue.isActive || !pasteQueue.isEmpty {
            let fmt = localize("clipboard.wing.queue")
            let label = fmt == "clipboard.wing.queue"
                ? "Queue \(pasteQueue.count)"
                : String(format: fmt, pasteQueue.count)
            onQueueWingClaimChanged?(
                IslandWingClaim(
                    id: "clipboard.queue",
                    pluginID: "builtin.clipboard.queue",
                    side: .right,
                    priority: .ambient,
                    label: label,
                    symbolName: "queue",
                    submittedAt: ProcessInfo.processInfo.systemUptime
                )
            )
        } else {
            onQueueWingClaimChanged?(nil)
        }
    }

    // MARK: - Multi-Select Batch Merge & Bulk Operations (`CLP-19`)

    @discardableResult
    public func mergeAndCopy(
        _ assets: [WeaveAsset],
        separator: String,
        yieldFocus: Bool = false,
        allowDirectPaste: Bool = true
    ) async -> DirectPasteOutcome? {
        guard let merged = ClipboardBatchMerger.mergeText(from: assets, separator: separator) else {
            return nil
        }
        let request = preparePasteRequest(yieldFocus: yieldFocus, allowDirectPaste: allowDirectPaste)
        guard copyText(merged) else { return .copyFailed }
        let outcome = await performDirectPaste(request.direct, writtenChangeCount: broker.board.changeCount)
        lastDirectPasteOutcome = outcome
        return outcome
    }

    public func promoteBatchToDesk(_ ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        let source = repository
        var savedCount = 0
        for id in ids {
            do {
                if try await saveToDesk(id: id, source: source) != nil { savedCount += 1 }
            } catch {
                lastErrorSummary = LogRedactor.redact(error.localizedDescription)
            }
        }
        await reload()
        if savedCount > 0 { onDeliberateCollect?("\(savedCount)") }
    }

    public func removeBatch(_ ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        var knownRemovedBlobIDs: Set<UUID> = []
        for item in (items + recentClipboard + deskItems) where ids.contains(item.id) {
            if let blobID = item.payloadLocation.ownedBlobID {
                knownRemovedBlobIDs.insert(blobID)
            }
        }
        var deletedAssets: [WeaveAsset] = []
        do {
            deletedAssets = try await repository.remove(ids: ids, from: .clipboardHistory)
        } catch {
            lastErrorSummary = LogRedactor.redact(error.localizedDescription)
        }
        for id in ids {
            thumbnails.removeValue(forKey: id)
            imageMetadata.removeValue(forKey: id)
            pasteQueue.remove(id)
        }
        if let backup = lastTextEditBackup, backup.repository === repository, ids.contains(backup.assetID) {
            lastTextEditBackup = nil
            canUndoLastTextEdit = false
        }
        var stagedIDsToPurge = ids
        let removedBlobIDs = knownRemovedBlobIDs.union(deletedAssets.compactMap { $0.payloadLocation.ownedBlobID })
        stagedIDsToPurge.formUnion(removedBlobIDs)
        quickLookController.purgeStagedFiles(matchingIDs: stagedIDsToPurge)
        if !removedBlobIDs.isEmpty {
            try? await ClipboardDragProviderFactory.clearStagedFiles(
                removingBlobIDs: removedBlobIDs,
                stagingDirectory: dragStagingDirectory
            )
        }
        if !deletedAssets.isEmpty {
            await thumbnailService?.removeThumbnails(for: deletedAssets)
        }
        publishQueueState()
        await reload()
    }

    private func purgeStagedAndThumbnails(for removedAssets: [WeaveAsset]) async {
        guard !removedAssets.isEmpty else { return }
        let removedIDs = Set(removedAssets.map(\.id))
        let removedBlobIDs = Set(removedAssets.compactMap { $0.payloadLocation.ownedBlobID })
        for id in removedIDs {
            thumbnails.removeValue(forKey: id)
            imageMetadata.removeValue(forKey: id)
            pasteQueue.remove(id)
        }
        quickLookController.purgeStagedFiles(matchingIDs: removedIDs.union(removedBlobIDs))
        if !removedBlobIDs.isEmpty {
            try? await ClipboardDragProviderFactory.clearStagedFiles(
                removingBlobIDs: removedBlobIDs,
                stagingDirectory: dragStagingDirectory
            )
        }
        await thumbnailService?.removeThumbnails(for: removedAssets)
    }

    // MARK: - Custom Alias & Tags (`CLP-20`)

    @discardableResult
    public func updateAssetMetadata(
        _ asset: WeaveAsset,
        customAlias: String?,
        tags: [String]
    ) async -> WeaveAsset? {
        let updated = try? await repository(for: asset).updateMetadata(
            id: asset.id,
            customAlias: customAlias,
            tags: tags
        )
        await reload()
        return updated
    }

    public func addTag(_ tag: String, to asset: WeaveAsset) async {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var next = asset.tags
        next.append(trimmed)
        _ = await updateAssetMetadata(asset, customAlias: asset.customAlias, tags: next)
    }

    public func removeTag(_ tag: String, from asset: WeaveAsset) async {
        let next = asset.tags.filter { $0.caseInsensitiveCompare(tag) != .orderedSame }
        _ = await updateAssetMetadata(asset, customAlias: asset.customAlias, tags: next)
    }

    // MARK: - System Screenshot File Ingestion (`CLP-24`)

    private static let systemScreenshotBundleID = "com.apple.screencaptureui"

    func invalidateScreenshotCapture() {
        screenshotGeneration &+= 1
        for task in screenshotTasks.values { task.cancel() }
    }

    func screenshotCaptureTicket() -> UInt64? {
        guard broker.allowsPassiveCapture,
              settings.watchSystemScreenshotsEnabled,
              settings.captureImagesEnabled,
              !broker.excludedBundleIDs.contains(Self.systemScreenshotBundleID) else { return nil }
        return screenshotGeneration
    }

    /// Non-destructively ingests a newly saved macOS screenshot file into managed storage (deduplicated via SHA-256).
    /// Never modifies or deletes the user's original screenshot file.
    @discardableResult
    public func ingestScreenshotFile(_ url: URL) async -> WeaveAsset? {
        guard let ticket = screenshotCaptureTicket() else { return nil }
        return await ingestScreenshotFile(url, ticket: ticket)
    }

    func ingestScreenshotFile(_ url: URL, ticket: UInt64) async -> WeaveAsset? {
        guard !Task.isCancelled, screenshotCaptureTicket() == ticket,
              SystemScreenshotWatcher.isLikelyScreenshotFilename(url.lastPathComponent) else {
            return nil
        }

        let requestID = UUID()
        let repository = self.repository
        let maximumBytes = min(settings.clipboardMaxSinglePayloadBytes, Int64(repository.blobStore.maxPayloadBytes))
        let task = Task { @MainActor [weak self] () -> WeaveAsset? in
            guard let data = await SystemScreenshotWatcher.readScreenshot(at: url, maximumBytes: maximumBytes),
                  !Task.isCancelled,
                  let self,
                  self.screenshotCaptureTicket() == ticket else { return nil }

            let ext = url.pathExtension.lowercased()
            let digest = ManagedBlobStore.sha256Hex(of: data)
            let draft = SQLiteAssetRepository.ManagedAssetDraft(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: repository.mode == .memoryOnly ? [.clipboardHistory] : [.deskResident, .clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: ext),
                    contentFingerprint: "capture-png:\(digest)",
                    sourceBundleID: Self.systemScreenshotBundleID,
                    byteCount: Int64(data.count)
                ),
                title: url.lastPathComponent,
                searchText: "\(url.lastPathComponent) screenshot capture \(ext)",
                blobData: data
            )
            do {
                let saved = try await repository.publishManagedAssets([draft]).first
                guard let saved, !Task.isCancelled, self.screenshotCaptureTicket() == ticket else { return nil }
                await self.reload()
                if self.autoOCRImages && saved.ocrText == nil && !Task.isCancelled {
                    self.enqueueBackgroundOCR(for: saved)
                }
                return saved
            } catch is CancellationError {
                return nil
            } catch {
                self.lastErrorSummary = LogRedactor.redact(error.localizedDescription)
                return nil
            }
        }
        screenshotTasks[requestID] = task
        defer { screenshotTasks.removeValue(forKey: requestID) }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: - Drag-Out & Native QuickLook (`CLP-10`)

    public func makeDragItemProvider(for asset: WeaveAsset) -> NSItemProvider {
        guard !isClearingHistory else { return NSItemProvider() }
        return ClipboardDragProviderFactory.makeItemProvider(
            for: asset, repository: repository(for: asset), stagingDirectory: dragStagingDirectory
        )
    }

    @discardableResult
    public func previewWithQuickLook(_ asset: WeaveAsset) async -> Bool {
        guard !isClearingHistory else { return false }
        return await quickLookController.toggle(asset: asset, repository: repository(for: asset))
    }

    /// Writes transformed text (e.g. formatted JSON or SwiftUI color snippet) through the isolated pasteboard broker.
    @discardableResult
    public func copyText(_ text: String) -> Bool {
        let ephemeral = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText(text),
            contentFingerprint: "ephemeral-copy"
        )
        return broker.writeBack(asset: ephemeral, blobData: nil, currentHostOnly: true)
    }

    public func togglePin(_ asset: WeaveAsset) async {
        _ = try? await repository(for: asset).setPinned(id: asset.id, pinned: !asset.isPinned)
        await reload()
    }

    public func promoteToDesk(_ asset: WeaveAsset, summaryTitle: String? = nil) async {
        do {
            guard let saved = try await saveToDesk(id: asset.id, source: repository(for: asset)) else { return }
            await reload()
            onDeliberateCollect?(summaryTitle ?? saved.defaultDisplayTitle)
        } catch {
            lastErrorSummary = LogRedactor.redact(error.localizedDescription)
        }
    }

    private func saveToDesk(id: UUID, source: SQLiteAssetRepository) async throws -> WeaveAsset? {
        let desk = deskRepository
        if source === desk {
            return try await desk.promoteToDesk(id: id)
        }
        guard let asset = try await source.asset(id: id, in: .clipboardHistory) else { return nil }

        let payloadLocation: PayloadStorageLocation
        let blobData: Data?
        if case .managedBlob(let blobID, let ext) = asset.payloadLocation {
            blobData = try await source.readManagedBlob(id: blobID, fileExtension: ext)
            payloadLocation = .managedBlob(blobID: UUID(), fileExtension: ext)
        } else {
            blobData = nil
            payloadLocation = asset.payloadLocation
        }
        let occupied = try await desk.asset(id: id)
        let targetID = occupied.map { $0.contentFingerprint == asset.contentFingerprint ? id : UUID() } ?? id
        let promoted = WeaveAsset(
            id: targetID,
            kind: asset.kind,
            scopes: [.deskResident],
            payloadLocation: payloadLocation,
            plainText: asset.plainText,
            contentFingerprint: asset.contentFingerprint,
            sourceBundleID: asset.sourceBundleID,
            isPinned: asset.isPinned,
            sourceAvailability: asset.sourceAvailability,
            byteCount: asset.byteCount,
            createdAt: asset.createdAt,
            updatedAt: Date(),
            customAlias: asset.customAlias,
            tags: asset.tags
        )
        let draft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: promoted,
            title: promoted.preferredDisplayTitle,
            searchText: promoted.defaultSearchableText,
            blobData: blobData
        )
        return try await desk.publishManagedAssets([draft]).first
    }

    public func remove(_ asset: WeaveAsset) async {
        await removeBatch([asset.id])
    }

    var hasSavedClipboardHistoryStore: Bool {
        guard isMemoryOnly, let stableDeskRepository else { return false }
        if case .persistent = stableDeskRepository.mode { return true }
        return false
    }

    func clipboardHistoryCount(matching filter: ClipboardHistoryRemoval, savedHistory: Bool = false) async -> Int? {
        guard let source = clipboardHistoryRepository(savedHistory: savedHistory) else { return nil }
        return try? await source.clipboardHistoryCount(matching: filter)
    }

    func retentionRemovalCount(for next: UserSettings, savedHistory: Bool = false) async -> Int? {
        guard let source = clipboardHistoryRepository(savedHistory: savedHistory) else { return nil }
        let count = try? await source.clipboardRetentionRemovalCount(settings: next)
        if !savedHistory, source !== repository { return nil }
        return count
    }

    private func clipboardHistoryRepository(savedHistory: Bool) -> SQLiteAssetRepository? {
        if !savedHistory { return repository }
        return hasSavedClipboardHistoryStore ? stableDeskRepository : nil
    }

    func clearClipboardHistory(matching filter: ClipboardHistoryRemoval, savedHistory: Bool = false) async {
        guard filter != .all || savedHistory else {
            await clearClipboardHistory()
            return
        }
        guard !isClearingHistory, let source = clipboardHistoryRepository(savedHistory: savedHistory) else { return }
        isClearingHistory = true
        historyClearFailed = false
        defer { isClearingHistory = false }

        if source === repository {
            for harvest in passiveHarvests.values { harvest.cancel() }
            invalidateScreenshotCapture()
            broker.suppressCurrent()
        }
        do {
            if filter == .all {
                try await source.clearClipboardHistory()
                let survivors = try await source.query(AssetQuery())
                _ = await thumbnailService?.reconcileOrphanedThumbnails(keeping: survivors)
            } else {
                let removed = try await source.removeClipboardHistory(matching: filter)
                if source === repository {
                    for id in removed.affectedIDs { pasteQueue.remove(id) }
                    if let backup = lastTextEditBackup,
                       backup.repository === source,
                       removed.affectedIDs.contains(backup.assetID) {
                        lastTextEditBackup = nil
                        canUndoLastTextEdit = false
                    }
                    publishQueueState()
                    await purgeStagedAndThumbnails(for: removed.deletedAssets)
                } else {
                    await thumbnailService?.removeThumbnails(for: removed.deletedAssets)
                }
                if !removed.affectedIDs.isEmpty {
                    try await source.compactClipboardHistoryAfterRemoval()
                }
            }
        } catch {
            recordHistoryClearError(error)
        }
        if source === repository { broker.suppressCurrent() }
        await reload()
    }

    public func clearClipboardHistory() async {
        guard !isClearingHistory else { return }
        isClearingHistory = true
        defer { isClearingHistory = false }
        let history = repository
        let desk = deskRepository
        historyClearFailed = false
        for harvest in passiveHarvests.values { harvest.cancel() }
        invalidateScreenshotCapture()
        broker.suppressCurrent()
        thumbnails.removeAll()
        imageMetadata.removeAll()
        lastTextEditBackup = nil
        canUndoLastTextEdit = false
        clearPasteQueue()

        do {
            try quickLookController.purgeStagedFiles()
        } catch {
            recordHistoryClearError(error)
        }
        do {
            let deskAssets = try await desk.query(AssetQuery(scope: .deskResident))
            let deskBlobs = Set(deskAssets.compactMap { $0.payloadLocation.ownedBlobID })
            try await ClipboardDragProviderFactory.clearStagedFiles(
                preservingBlobIDs: deskBlobs, stagingDirectory: dragStagingDirectory
            )
        } catch {
            recordHistoryClearError(error)
        }
        do {
            try await history.clearClipboardHistory()
        } catch {
            recordHistoryClearError(error)
        }
        if let survivors = try? await desk.query(AssetQuery()) {
            _ = await thumbnailService?.reconcileOrphanedThumbnails(keeping: survivors)
        }
        broker.suppressCurrent()
        await reload()
    }

    private func recordHistoryClearError(_ error: any Error) {
        historyClearFailed = true
        lastErrorSummary = LogRedactor.redact(error.localizedDescription)
    }

    public func pause(duration: TimeInterval?) {
        broker.pause(duration: duration)
    }

    public func resume() {
        broker.resume()
    }

    public func refreshCaptureState() {
        broker.refreshCaptureState()
        if let countedDay = smartGroupCountsDay, !Calendar.current.isDateInToday(countedDay) {
            Task { [weak self] in
                await self?.reload()
            }
        }
    }

    @discardableResult
    public func requestInitialSystemAccess() -> ClipboardCaptureState {
        broker.requestInitialSystemAccess()
    }

    public func skipNextCopy() {
        broker.skipNextCopy()
    }

    public func cancelSkippingNextCopy() {
        broker.cancelSkippingNextCopy()
    }

    func applyExcludedClipboardApplications(_ bundleIDs: Set<String>) {
        settings.excludedClipboardBundleIDs = bundleIDs
        broker.excludedBundleIDs = bundleIDs
    }

    public func openSystemSettingsForClipboardAccess() {
        if let paneURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard"),
           NSWorkspace.shared.open(paneURL) {
            return
        }
        guard let settingsURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "com.apple.systempreferences"
        ) else { return }
        NSWorkspace.shared.open(settingsURL)
    }

    private func syncCaptureState(_ next: ClipboardCaptureState) {
        let wasPaused = isPaused
        captureState = next
        if isPaused && !wasPaused {
            publishPausedWingClaim()
        } else if wasPaused && !isPaused {
            onWingClaimChanged?(nil)
        }
    }

    /// Re-emits localized wing claims and Island search timestamps after an in-app language switch.
    public func refreshLocalizedOutputs() {
        if isPaused {
            publishPausedWingClaim()
        }
        if pasteQueue.isActive || !pasteQueue.isEmpty {
            publishQueueState()
        }
        publishSearchCatalog(clipboard: recentClipboard, desk: deskItems)
    }

    private func publishPausedWingClaim() {
        let localizedPaused = localize("clipboard.wing.paused")
        let label = localizedPaused == "clipboard.wing.paused" ? "Paused" : localizedPaused
        onWingClaimChanged?(
            IslandWingClaim(
                id: "clipboard.paused",
                pluginID: ClipboardPlugin.pluginID,
                side: .left,
                priority: .ambient,
                label: label,
                symbolName: "pause",
                submittedAt: ProcessInfo.processInfo.systemUptime
            )
        )
    }

    public func setMistEnabled(_ enabled: Bool) {
        let changed = mistEnabled != enabled
        mistEnabled = enabled
        quickLookController.setMistEnabled(enabled)
        if !enabled {
            if changed { scheduleHistoryReload() }
            return
        }
        let hadActiveFilter = !searchQuery.isEmpty
            || selectedTag != nil
            || selectedSourceBundleID != nil
            || selectedSmartGroup != nil
        if hadActiveFilter {
            suppressFilterReload = true
            searchQuery = ""
            selectedTag = nil
            selectedSourceBundleID = nil
            selectedSmartGroup = nil
            suppressFilterReload = false
            // Drop any previously narrowed hit rows synchronously so no single-row existence
            // oracle persists even for a single frame while `reload()` restores the masked list.
            items = []
            hasMoreHistory = false
        }
        if hadActiveFilter || changed {
            scheduleHistoryReload()
        }
    }

    /// Applies updated persisted `UserSettings` (retention limits, excluded apps, persistence toggle,
    /// capture policy, sensitive regex rules, and ephemeral auto-burn).
    public func applySettings(_ next: UserSettings) async {
        if settings.clipboardAutoOCRImagesEnabled && !next.clipboardAutoOCRImagesEnabled {
            cancelAutomaticOCR()
        }
        if settings.watchSystemScreenshotsEnabled != next.watchSystemScreenshotsEnabled
            || settings.captureImagesEnabled != next.captureImagesEnabled
            || settings.clipboardMaxSinglePayloadBytes != next.clipboardMaxSinglePayloadBytes
            || settings.excludedClipboardBundleIDs != next.excludedClipboardBundleIDs
            || settings.clipboardPersistenceEnabled != next.clipboardPersistenceEnabled {
            invalidateScreenshotCapture()
        }
        settings = next
        broker.excludedBundleIDs = next.excludedClipboardBundleIDs
        broker.capturePolicy = next.capturePolicy
        broker.preservesBrowserHTML = next.clipboardPreservesBrowserHTML
        broker.sensitiveFilter = SensitiveContentFilter(
            isEnabled: next.sensitiveRegexFilterEnabled,
            customPatterns: next.customSensitiveRegexPatterns
        )
        if next.clipboardPersistenceEnabled == isMemoryOnly {
            await setMemoryOnly(!next.clipboardPersistenceEnabled)
        }
        if let evicted = try? await repository.enforceRetentionReturningRemoved(settings: next), !evicted.isEmpty {
            await purgeStagedAndThumbnails(for: evicted)
        }
        syncEphemeralBurnTimer()
        await reload()
    }

    private func syncEphemeralBurnTimer() {
        ephemeralBurnTimer?.invalidate()
        ephemeralBurnTimer = nil
        guard broker.isRunning, let minutes = settings.ephemeralBurnMinutes, minutes > 0 else {
            return
        }
        let timer = Timer(timeInterval: 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { @MainActor in
                    let evicted = (try? await self.repository.enforceRetentionReturningRemoved(settings: self.settings)) ?? []
                    if !evicted.isEmpty {
                        await self.purgeStagedAndThumbnails(for: evicted)
                        await self.reload()
                    }
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        ephemeralBurnTimer = timer
    }

    public func setMemoryOnly(_ enabled: Bool) async {
        guard enabled != isMemoryOnly else { return }
        do {
            let newRepo: SQLiteAssetRepository
            if enabled {
                newRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
            } else if let stableDeskRepository, case .persistent = stableDeskRepository.mode {
                newRepo = stableDeskRepository
            } else {
                guard let dbURL = persistentDatabaseURL, let blobsURL = persistentBlobsURL else { return }
                let newBlobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
                newRepo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: newBlobStore)
            }

            let oldRepo = repository
            invalidateScreenshotCapture()
            broker.suppressCurrent()
            pendingOCRQueue.removeAll { !$0.scopes.contains(.deskResident) && !$0.scopes.contains(.captureHistory) }
            for (key, task) in inFlightOCRTasks where key.repositoryID == ObjectIdentifier(oldRepo) {
                task.cancel()
            }
            if enabled {
                quickLookController.cleanUpStagedFiles()
                try? await ClipboardDragProviderFactory.clearStagedFiles(
                    stagingDirectory: dragStagingDirectory
                )
            }
            repository = newRepo
            isMemoryOnly = enabled
            settings.clipboardPersistenceEnabled = !enabled
            items.removeAll()
            recentClipboard.removeAll()
            availableSourceApps.removeAll()
            availableTags.removeAll()
            allCountsByKind.removeAll()
            totalClipboardCount = 0
            pinnedClipboardCount = 0
            thumbnails.removeAll()
            imageMetadata.removeAll()
            lastTextEditBackup = nil
            canUndoLastTextEdit = false
            clearPasteQueue()
            onRepositoryChanged?(newRepo)
            if oldRepo !== stableDeskRepository {
                await oldRepo.close()
            }
            await reload()
        } catch {
            lastErrorSummary = String(describing: error)
        }
    }

    public static func formattedByteCount(_ byteCount: Int64) -> String {
        if byteCount < 1024 { return "\(byteCount) B" }
        if byteCount < 1024 * 1024 { return String(format: "%.1f KB", Double(byteCount) / 1024.0) }
        return String(format: "%.1f MB", Double(byteCount) / (1024.0 * 1024.0))
    }

    public static func relativeTimeLabel(
        for date: Date,
        now: Date = Date(),
        localize: ((String) -> String)? = nil
    ) -> String {
        let delta = max(0, Int(now.timeIntervalSince(date)))
        let resolve: (String, String) -> String = { key, fallback in
            guard let localize else { return fallback }
            let translated = localize(key)
            return translated == key ? fallback : translated
        }
        if delta < 60 { return resolve("time.relative.now", "Just now") }
        if delta < 3600 { return String(format: resolve("time.relative.minutes", "%dm ago"), delta / 60) }
        if delta < 86400 { return String(format: resolve("time.relative.hours", "%dh ago"), delta / 3600) }
        return String(format: resolve("time.relative.days", "%dd ago"), delta / 86400)
    }

    public static func sourceAppDisplayName(forBundleID bundleID: String?, fallback: String) -> String {
        SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: fallback).displayName
    }

    public static func sourceAppIcon(forBundleID bundleID: String?, fallbackName: String = "") -> NSImage? {
        SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: fallbackName).icon
    }

    private func publishSearchCatalog(clipboard: [WeaveAsset], desk: [WeaveAsset]) {
        let now = Date()
        // Reserve capacity for both groups even when one outnumbers the search catalog.
        func searchCandidates(_ assets: [WeaveAsset]) -> [WeaveAsset] {
            let loose = assets.filter { !$0.isPinned }
            let pinned = assets.filter(\.isPinned)
            let looseCount = min(loose.count, max(20, 40 - pinned.count))
            return Array(pinned.prefix(40 - looseCount)) + loose.prefix(looseCount)
        }
        let clipboardHits = searchCandidates(clipboard).map { asset in
            IslandSearchItem(
                id: asset.id.uuidString,
                group: .clipboard,
                title: asset.defaultDisplayTitle,
                body: asset.defaultSearchableText,
                kindLabel: asset.kind.rawValue,
                timeLabel: Self.relativeTimeLabel(for: asset.updatedAt, now: now, localize: localize)
            )
        }
        let deskHits = searchCandidates(desk).map { asset in
            IslandSearchItem(
                id: asset.id.uuidString,
                group: .desk,
                title: asset.defaultDisplayTitle,
                body: asset.defaultSearchableText,
                kindLabel: asset.kind.rawValue,
                timeLabel: Self.relativeTimeLabel(for: asset.updatedAt, now: now, localize: localize)
            )
        }
        onSearchCatalogUpdated?(clipboardHits + deskHits)
    }
}
