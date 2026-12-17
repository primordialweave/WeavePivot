import AppKit
import Foundation
import ImageIO
import Observation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveMediaUI

/// Unified state store coordinating local SQLite FTS5 persistence, memory-only mode switching,
/// pasteboard capture, Mist Shield redaction, offline Vision OCR, snippet editing, text transforms,
/// drag/QuickLook handoff, optional Accessibility direct paste, and Desk promotion for `ClipboardPlugin`.
@MainActor
@Observable
public final class ClipboardStore {
    struct StoredAssetKey: Hashable {
        let repositoryID: ObjectIdentifier
        let assetID: UUID

        init(repository: SQLiteAssetRepository, assetID: UUID) {
            self.repositoryID = ObjectIdentifier(repository)
            self.assetID = assetID
        }
    }

    public internal(set) var repository: SQLiteAssetRepository
    public var deskRepository: SQLiteAssetRepository { stableDeskRepository ?? repository }
    public internal(set) var broker: PasteboardBroker
    public internal(set) var settings: UserSettings
    public internal(set) var items: [WeaveAsset] = [] {
        didSet {
            itemsCacheGeneration &+= 1
            itemsVersion = itemsCacheGeneration
        }
    }
    /// Monotonic counter incremented whenever `items` changes, enabling O(1) `.onChange` observation.
    public internal(set) var itemsVersion: UInt64 = 0
    @ObservationIgnored private var itemsCacheGeneration: UInt64 = 0
    @ObservationIgnored private var cachedDisplayKey: (generation: UInt64, reversed: Bool)?
    @ObservationIgnored private var cachedDisplayedItemsStorage: [WeaveAsset] = []
    @ObservationIgnored private var cachedDisplayedIndexByIDStorage: [UUID: Int] = [:]
    @ObservationIgnored private var cachedTimelineKey: (generation: UInt64, reversed: Bool, day: Date)?
    @ObservationIgnored private var cachedTimelineBucketsStorage: [ClipboardTimelineBucket] = []

    /// Cached sort-adjusted history items so hover/selection changes never re-filter or re-reverse `items`.
    public var displayedItems: [WeaveAsset] {
        ensureDisplayedItemsCache()
        return cachedDisplayedItemsStorage
    }

    /// Cached O(1) index lookup by asset ID for `displayedItems`.
    public var displayedIndexByID: [UUID: Int] {
        ensureDisplayedItemsCache()
        return cachedDisplayedIndexByIDStorage
    }

    /// Cached timeline buckets for `displayedItems`, invalidated automatically on item/sort/day change.
    public var displayedTimelineBuckets: [ClipboardTimelineBucket] {
        let day = Calendar.current.startOfDay(for: Date())
        let key = (itemsCacheGeneration, isSortReversed, day)
        if let existing = cachedTimelineKey,
           existing.generation == key.0,
           existing.reversed == key.1,
           existing.day == key.2 {
            return cachedTimelineBucketsStorage
        }
        ensureDisplayedItemsCache()
        cachedTimelineBucketsStorage = ClipboardTimelineGrouper.group(
            cachedDisplayedItemsStorage,
            oldestFirst: isSortReversed
        )
        cachedTimelineKey = key
        return cachedTimelineBucketsStorage
    }

    private func ensureDisplayedItemsCache() {
        let key = (itemsCacheGeneration, isSortReversed)
        if let existing = cachedDisplayKey,
           existing.generation == key.0,
           existing.reversed == key.1 {
            return
        }
        let ordered: [WeaveAsset]
        if isSortReversed {
            let pinned = items.filter(\.isPinnedInClipboard)
            let unpinned = items.filter { !$0.isPinnedInClipboard }
            ordered = Array(pinned.reversed()) + Array(unpinned.reversed())
        } else {
            ordered = items
        }
        cachedDisplayedItemsStorage = ordered
        var map: [UUID: Int] = [:]
        map.reserveCapacity(ordered.count)
        for (idx, asset) in ordered.enumerated() {
            map[asset.id] = idx
        }
        cachedDisplayedIndexByIDStorage = map
        cachedDisplayKey = key
    }
    var hasMoreHistory = false
    public internal(set) var recentClipboard: [WeaveAsset] = []
    public internal(set) var deskItems: [WeaveAsset] = []
    public internal(set) var allCountsByKind: [AssetKind: Int] = [:]
    public internal(set) var smartGroupCounts: [ClipboardSmartGroup: Int] = [:]
    public internal(set) var boardCounts: [UUID: Int] = [:]
    public internal(set) var availableSourceApps: [SourceAppCount] = []
    public internal(set) var availableTagCounts: [AssetTagCount] = []
    public internal(set) var availableTags: [String] = []
    public internal(set) var totalClipboardCount: Int = 0
    public internal(set) var pinnedClipboardCount: Int = 0
    public internal(set) var pasteQueue = ClipboardPasteQueue()

    /// User-defined Pinboards sorted by `sortOrder` (`CLP-P1-01`).
    public var pinboards: [ClipboardPinboard] {
        settings.clipboardPinboards.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public var selectedBoardID: UUID? = nil {
        didSet {
            if selectedBoardID != oldValue { scheduleHistoryReload() }
        }
    }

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
    /// When true (and Mist Shield is off), automatically filters history to the most recent external frontmost app (`CLP-P1-08`).
    public var followFrontmostApp: Bool = false {
        didSet {
            if followFrontmostApp != oldValue { scheduleHistoryReload() }
        }
    }
    public internal(set) var activeExternalBundleID: String? = nil

    public var effectiveSourceBundleID: String? {
        guard !mistEnabled else { return nil }
        if followFrontmostApp {
            return activeExternalBundleID
        }
        return selectedSourceBundleID
    }
    public var selectedSmartGroup: ClipboardSmartGroup? = nil {
        didSet {
            if selectedSmartGroup != oldValue { scheduleHistoryReload() }
        }
    }
    /// Ordered multi-select tag filters evaluated with case-insensitive AND semantics (`CLP-20`).
    public var selectedTags: [String] = [] {
        didSet {
            let normalized = WeaveAsset.normalizedTags(selectedTags)
            if normalized != selectedTags {
                selectedTags = normalized
                return
            }
            if selectedTags != oldValue { scheduleHistoryReload() }
        }
    }

    /// Single-tag convenience bridge backed by `selectedTags` for backward compatibility.
    public var selectedTag: String? {
        get { selectedTags.first }
        set {
            if let value = newValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                selectedTags = [value]
            } else {
                selectedTags = []
            }
        }
    }

    public func isTagSelected(_ tag: String) -> Bool {
        selectedTags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    public func toggleTagFilter(_ tag: String) {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isTagSelected(trimmed) {
            selectedTags.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        } else {
            selectedTags = WeaveAsset.normalizedTags(selectedTags + [trimmed])
        }
    }

    public func removeSelectedTag(_ tag: String) {
        selectedTags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    public func clearSelectedTags() {
        selectedTags = []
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
    public var viewMode: CollectionViewMode = .list {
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

    public internal(set) var captureState: ClipboardCaptureState = .inactive
    public internal(set) var isSkipNextCopyArmed = false
    public var isPaused: Bool {
        if case .paused = captureState { return true }
        return false
    }
    public internal(set) var isMemoryOnly: Bool
    public internal(set) var mistEnabled = false
    public internal(set) var lastErrorSummary: String?
    public internal(set) var historyClearFailed = false
    public internal(set) var missingExternalAssetIDs: Set<UUID> = []
    public var missingExternalCount: Int { missingExternalAssetIDs.count }
    public internal(set) var isCheckingMissingReferences = false
    public internal(set) var isCleaningMissingReferences = false
    @ObservationIgnored var missingScanGeneration: UInt64 = 0
    @ObservationIgnored var lastMissingScanAt: Date = .distantPast
    @ObservationIgnored var isClearingHistory = false
    @ObservationIgnored var smartGroupCountsDay: Date?
    @ObservationIgnored var passiveHarvests: [UUID: Task<Void, Never>] = [:]
    public internal(set) var lastDirectPasteOutcome: DirectPasteOutcome?
    public internal(set) var thumbnails: [UUID: NSImage] = [:]
    public internal(set) var filePathThumbnails: [String: NSImage] = [:]
    public internal(set) var imageMetadata: [UUID: ImageMetadata] = [:]
    public internal(set) var ocrInFlightIDs: Set<UUID> = []
    public internal(set) var canUndoLastTextEdit = false
    public internal(set) var canUndoLastDelete = false
    public internal(set) var lastDeletedCount = 0
    public internal(set) var activeNLSearchPlan: ClipboardNLSearchPlan? = nil
    public internal(set) var activeSmartSuggestionAssetID: UUID? = nil
    public internal(set) var activeSmartSuggestion: ClipboardSmartSuggestion? = nil
    public internal(set) var isGeneratingSmartSuggestion = false

    struct TextEditUndoEntry {
        let assetID: UUID
        let kind: AssetKind
        let previousText: String
        let repository: SQLiteAssetRepository
    }

    struct DeletedAssetSnapshot {
        let asset: WeaveAsset
        let blobData: Data?
    }

    struct DeletedClipboardBatch {
        let entries: [DeletedAssetSnapshot]
        let repository: SQLiteAssetRepository
    }

    static let maxTextEditUndoDepth = 20
    static let maxDeleteUndoSnapshotBytes: Int64 = 10 * 1024 * 1024
    static let maxUniversalHandoffBytes: Int64 = 2 * 1024 * 1024

    @ObservationIgnored public let persistentDatabaseURL: URL?
    @ObservationIgnored public let persistentBlobsURL: URL?
    @ObservationIgnored public let thumbnailService: ThumbnailService?
    @ObservationIgnored public let directPasteService: DirectPasteService
    @ObservationIgnored public let quickLookController: ClipboardQuickLookController
    @ObservationIgnored public let ocrService: (any TextRecognizing)?
    @ObservationIgnored public let intelligenceService: any ClipboardIntelligenceProviding
    @ObservationIgnored public let autoOCRImages: Bool
    @ObservationIgnored var stableDeskRepository: SQLiteAssetRepository?
    @ObservationIgnored var storageSwitchGeneration: UInt64 = 0
    @ObservationIgnored var storageModeEpoch: UInt64 = 0
    @ObservationIgnored public var targetMemoryOnly: Bool
    @ObservationIgnored var isAwaitingPersistentBootstrap: Bool = false
    @ObservationIgnored var pendingBootstrapClipboardClears: [PendingBootstrapClipboardClear] = []
    @ObservationIgnored public var clipboardClearGeneration: UInt64 = 0
    @ObservationIgnored var bootstrapClearTrackingDepth: Int = 0
    @ObservationIgnored var trackedPostAttachBootstrapClears: [BootstrapClipboardClearEvent] = []
    @ObservationIgnored var activeStorageSwitchTask: Task<Void, Never>?

    public enum PendingBootstrapClipboardClear: Sendable, Equatable {
        case all(clearedAt: Date)
        case filtered(ClipboardHistoryRemoval, clearedAt: Date)

        /// Returns `true` iff this clear removes `.clipboardHistory` from `asset`.
        /// - `.all(clearedAt:)`: removes all clipboard items timestamped at or before `clearedAt`.
        /// - `.filtered(filter, clearedAt:)`: removes only clipboard items matching `filter` at or before `clearedAt`.
        public func excludesClipboardAsset(_ asset: WeaveAsset) -> Bool {
            guard asset.updatedAt <= clearedAt else { return false }
            switch self {
            case .all:
                return true
            case .filtered(let filter, _):
                return filter.includes(asset)
            }
        }

        public var clearedAt: Date {
            switch self {
            case .all(let date), .filtered(_, let date):
                return date
            }
        }
    }

    struct BootstrapClipboardClearEvent: Sendable, Equatable {
        let generation: UInt64
        let clear: PendingBootstrapClipboardClear
    }
    @ObservationIgnored var storageOpenHooks: SQLiteAssetRepository.OpenHooks? = nil
    @ObservationIgnored public var onStorageDegraded: (@MainActor (String) -> Void)?
    @ObservationIgnored var activeRepositoryWrites: [ObjectIdentifier: Int] = [:]
    @ObservationIgnored var repositoryWriteDrainWaiters: [ObjectIdentifier: [CheckedContinuation<Void, Never>]] = [:]
    @ObservationIgnored public let dragStagingDirectory: URL
    @ObservationIgnored let localize: @MainActor (String) -> String
    @ObservationIgnored var thumbnailLoadsInFlight: Set<StoredAssetKey> = []
    @ObservationIgnored var filePathThumbnailLoadsInFlight: Set<String> = []
    @ObservationIgnored var metadataLoadsInFlight: Set<StoredAssetKey> = []
    @ObservationIgnored var pendingOCRQueue: [WeaveAsset] = []
    @ObservationIgnored var ocrWorkerTask: Task<Void, Never>?
    @ObservationIgnored var inFlightOCRTasks: [StoredAssetKey: (token: UUID, scopes: Set<RetentionScope>, task: Task<Result<ImageVisionAnalysis, ClipboardImageAnalysisError>, Never>)] = [:]
    @ObservationIgnored var automaticOCRKeys: Set<StoredAssetKey> = []
    @ObservationIgnored var textEditUndoStack: [TextEditUndoEntry] = []
    @ObservationIgnored var deletedAssetUndoStack: [DeletedClipboardBatch] = []
    @ObservationIgnored var ephemeralBurnTask: Task<Void, Never>?
    @ObservationIgnored var ephemeralBurnGeneration: UInt64 = 0
    @ObservationIgnored var screenshotGeneration: UInt64 = 0
    @ObservationIgnored var screenshotTasks: [UUID: Task<WeaveAsset?, Never>] = [:]
    @ObservationIgnored public var onSearchCatalogUpdated: (@MainActor ([IslandSearchItem]) -> Void)?
    @ObservationIgnored public var onThumbnailLoaded: (@MainActor (UUID) -> Void)?
    @ObservationIgnored public var onWingClaimChanged: (@MainActor (IslandWingClaim?) -> Void)?
    @ObservationIgnored public var onQueueWingClaimChanged: (@MainActor (IslandWingClaim?) -> Void)?
    @ObservationIgnored public var onQueueChanged: (@MainActor (ClipboardPasteQueue) -> Void)?
    @ObservationIgnored public var onDeliberateCollect: (@MainActor (String) -> Void)?
    @ObservationIgnored public var onPassiveCaptureChanged: (@MainActor () -> Void)?
    @ObservationIgnored public var onRepositoryChanged: (@MainActor (SQLiteAssetRepository) -> Void)?
    @ObservationIgnored public var onViewPreferencesChanged: (@MainActor (CollectionViewMode, Bool) -> Void)?
    @ObservationIgnored public var onPinboardsChanged: (@MainActor ([ClipboardPinboard]) -> Void)?
    @ObservationIgnored public var onPasteQueueAfterKeyChanged: (@MainActor (PasteQueueAfterKey) -> Void)?
    @ObservationIgnored public var onTriggerAutomationWorkflow: (@MainActor (UUID, UUID) -> Void)?
    @ObservationIgnored public var targetBundleIDProvider: @MainActor (pid_t?) -> String? = { pid in
        guard let pid, pid > 0 else { return nil }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }
    @ObservationIgnored var isApplyingAutomationRule = false
    @ObservationIgnored var suppressViewPreferenceCallback = false
    @ObservationIgnored var suppressFilterReload = false
    static let prefersPlainTextDidChangeNotification = Notification.Name(
        "com.primordialweave.WeavePivot.clipboardPrefersPlainTextDidChange"
    )
    static let requestPrefersPlainTextSyncNotification = Notification.Name(
        "com.primordialweave.WeavePivot.requestClipboardPrefersPlainTextSync"
    )

    @ObservationIgnored var plainTextPreferenceRequestObserver: NSObjectProtocol?
    @ObservationIgnored var inventoryGeneration: UInt64 = 0
    @ObservationIgnored var historyGeneration: UInt64 = 0
    @ObservationIgnored var historyReloadTask: Task<Void, Never>?
    @ObservationIgnored var historyLimit = 200

    public func applyPersistedViewPreferences(viewMode: CollectionViewMode, isSortReversed: Bool) {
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
        intelligenceService: any ClipboardIntelligenceProviding = ClipboardOnDeviceIntelligenceService.shared,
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
        self.intelligenceService = intelligenceService
        self.autoOCRImages = autoOCRImages
        self.directPasteService = directPasteService
        self.quickLookController = quickLookController
        self.localize = localize
        self.isMemoryOnly = (repository.mode == .memoryOnly)
        self.targetMemoryOnly = (repository.mode == .memoryOnly)
        self.pasteQueue.afterPasteKey = settings.clipboardPasteQueueAfterKey
        self.broker.maxPayloadBytes = max(1, Int(settings.clipboardMaxSinglePayloadBytes))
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
        if broker.board.name == .general {
            publishPrefersPlainTextPreference()
            plainTextPreferenceRequestObserver = NotificationCenter.default.addObserver(
                forName: Self.requestPrefersPlainTextSyncNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.publishPrefersPlainTextPreference()
                }
            }
        }
    }

    func publishPrefersPlainTextPreference() {
        guard broker.board.name == .general else { return }
        NotificationCenter.default.post(
            name: Self.prefersPlainTextDidChangeNotification,
            object: nil,
            userInfo: ["prefersPlainText": settings.clipboardPrefersPlainText]
        )
    }

    isolated deinit {
        if let plainTextPreferenceRequestObserver {
            NotificationCenter.default.removeObserver(plainTextPreferenceRequestObserver)
        }
        activeStorageSwitchTask?.cancel()
        activeStorageSwitchTask = nil
        broker.onCaptureStateChanged = nil
        broker.onSkipNextCopyChanged = nil
        broker.onCaptureInvalidated = nil
        broker.stop()
        ephemeralBurnTask?.cancel()
        historyReloadTask?.cancel()
        ocrWorkerTask?.cancel()
        for flight in inFlightOCRTasks.values { flight.task.cancel() }
        for harvest in passiveHarvests.values { harvest.cancel() }
        for task in screenshotTasks.values { task.cancel() }
        screenshotTasks.removeAll()
    }

    /// Creates an in-memory bootstrap store synchronously without opening any persistent SQLite file
    /// or `ManagedBlobStore` directory on `@MainActor` (`Q-P1-11`).
    public static func makeBootstrap(
        wantsPersistentClipboard: Bool,
        allowPersistentUpgrade: Bool,
        persistentDatabaseURL: URL?,
        persistentBlobsURL: URL?,
        board: NSPasteboard = .general,
        settings: UserSettings = .defaults,
        thumbnailService: ThumbnailService? = nil,
        ocrService: (any TextRecognizing)? = AppleVisionOCRService(),
        autoOCRImages: Bool = false,
        directPasteService: DirectPasteService = DirectPasteService(),
        quickLookController: ClipboardQuickLookController = .shared,
        openHooks: SQLiteAssetRepository.OpenHooks? = nil,
        localize: @escaping @MainActor (String) -> String = { $0 }
    ) -> ClipboardStore {
        let maxBytes = max(1, Int(UserSettings.defaultManagedBlobSoftLimitBytes))
        let bootstrapDeskRepo = SQLiteAssetRepository.makeMemoryFallback(
            blobStore: ManagedBlobStore(memoryOnlyWithMaxPayloadBytes: maxBytes)
        )
        let broker = PasteboardBroker(
            board: board,
            maxPayloadBytes: max(1, Int(settings.clipboardMaxSinglePayloadBytes))
        )
        broker.excludedBundleIDs = settings.excludedClipboardBundleIDs

        var effectiveSettings = settings
        if !allowPersistentUpgrade {
            effectiveSettings.clipboardPersistenceEnabled = false
            return ClipboardStore(
                repository: bootstrapDeskRepo,
                broker: broker,
                settings: effectiveSettings,
                deskRepository: bootstrapDeskRepo,
                persistentDatabaseURL: nil,
                persistentBlobsURL: nil,
                thumbnailService: thumbnailService,
                ocrService: ocrService,
                autoOCRImages: autoOCRImages,
                directPasteService: directPasteService,
                quickLookController: quickLookController,
                localize: localize
            )
        }

        let clipRepo: SQLiteAssetRepository
        if wantsPersistentClipboard {
            clipRepo = bootstrapDeskRepo
        } else {
            clipRepo = SQLiteAssetRepository.makeMemoryFallback(
                blobStore: ManagedBlobStore(memoryOnlyWithMaxPayloadBytes: maxBytes)
            )
        }
        effectiveSettings.clipboardPersistenceEnabled = wantsPersistentClipboard
        let store = ClipboardStore(
            repository: clipRepo,
            broker: broker,
            settings: effectiveSettings,
            deskRepository: bootstrapDeskRepo,
            persistentDatabaseURL: persistentDatabaseURL,
            persistentBlobsURL: persistentBlobsURL,
            thumbnailService: thumbnailService,
            ocrService: ocrService,
            autoOCRImages: autoOCRImages,
            directPasteService: directPasteService,
            quickLookController: quickLookController,
            localize: localize
        )
        store.isMemoryOnly = !wantsPersistentClipboard
        store.targetMemoryOnly = !wantsPersistentClipboard
        store.isAwaitingPersistentBootstrap = true
        store.storageOpenHooks = openHooks
        return store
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

    public static func defaultStorageURLs() -> (database: URL, blobs: URL) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let baseDir = appSupport.appendingPathComponent("WeavePivot", isDirectory: true)
        let dbURL = baseDir.appendingPathComponent("Database", isDirectory: true)
            .appendingPathComponent("weavepivot.sqlite")
        let blobsURL = baseDir.appendingPathComponent("ManagedBlobs", isDirectory: true)
        return (dbURL, blobsURL)
    }

    public func repository(for asset: WeaveAsset) -> SQLiteAssetRepository {
        (asset.scopes.contains(.deskResident) || asset.scopes.contains(.captureHistory)) ? deskRepository : repository
    }

    public func isInDesk(_ asset: WeaveAsset) -> Bool {
        if asset.scopes.contains(.deskResident) {
            return true
        }
        if repository !== deskRepository {
            return deskItems.contains { $0.id == asset.id || $0.contentFingerprint == asset.contentFingerprint }
        }
        return false
    }

    public func lookupAsset(id: UUID, preferredScope: RetentionScope? = nil) async -> WeaveAsset? {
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

    static let maxCachedThumbnails = 200
    static let maxCachedFilePathThumbnails = 180
    static let maxCachedImageMetadata = 200

    func pruneInMemoryCaches() {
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
        if !filePathThumbnails.isEmpty {
            let livePaths = Set(
                (items + recentClipboard + deskItems)
                    .filter(\.isMultiFileBundle)
                    .flatMap(\.allExternalFilePaths)
            )
            filePathThumbnails = filePathThumbnails.filter { livePaths.contains($0.key) }
            if filePathThumbnails.count > Self.maxCachedFilePathThumbnails {
                var keepPaths: Set<String> = []
                outer: for asset in (recentClipboard + deskItems + items) where asset.isMultiFileBundle {
                    for path in asset.allExternalFilePaths where filePathThumbnails[path] != nil {
                        keepPaths.insert(path)
                        if keepPaths.count >= Self.maxCachedFilePathThumbnails { break outer }
                    }
                }
                filePathThumbnails = filePathThumbnails.filter { keepPaths.contains($0.key) }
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
        sourceBundleID: String?,
        filename: String? = nil
    ) async -> WeaveAsset? {
        guard !imageData.isEmpty else { return nil }
        let ext = ManagedBlobStore.sanitizeExtension(fileExtension)
        let digest = ManagedBlobStore.sha256Hex(of: imageData)
        let now = Date()
        let title = filename ?? "\(pixelWidth) × \(pixelHeight) \(ext.uppercased())"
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
            updatedAt: now,
            customAlias: filename
        )
        let draft = SQLiteAssetRepository.ManagedAssetDraft(
            asset: asset,
            title: title,
            searchText: "\(title) screenshot capture \(ext)",
            blobData: imageData
        )
        let targetRepo = repository
        let writeToken = beginRepositoryWrite(on: targetRepo)
        let saved: WeaveAsset?
        do {
            saved = try await targetRepo.publishManagedAssets([draft]).first
        } catch {
            endRepositoryWrite(writeToken)
            return nil
        }
        endRepositoryWrite(writeToken)
        guard let saved else { return nil }
        await reload()
        return saved
    }

    /// Mirrors a completed recording into the separate in-memory clipboard repository.
    public func recordCapturedRecordingInMemory(_ recording: WeaveAsset, data: Data) async -> WeaveAsset? {
        guard isMemoryOnly, !data.isEmpty,
              case .managedBlob(_, let ext) = recording.payloadLocation else { return nil }
        var item = recording
        item.scopes = [.clipboardHistory]
        item.payloadLocation = .managedBlob(blobID: UUID(), fileExtension: ext)
        let title = recording.preferredDisplayTitle
        let targetRepo = repository
        let writeToken = beginRepositoryWrite(on: targetRepo)
        defer { endRepositoryWrite(writeToken) }
        return try? await targetRepo.publishManagedAssets([
            .init(asset: item, title: title, searchText: title, blobData: data)
        ]).first
    }

    public func ensureThumbnail(for asset: WeaveAsset) {
        guard !mistEnabled else { return }
        if asset.isMultiFileBundle {
            ensureBundleThumbnails(for: asset, limit: 3)
        }
        let repo = repository(for: asset)
        let key = StoredAssetKey(repository: repo, assetID: asset.id)
        guard ThumbnailService.supportsThumbnail(for: asset),
              let thumbnailService,
              thumbnails[asset.id] == nil,
              thumbnailLoadsInFlight.insert(key).inserted else {
            return
        }
        Task { @MainActor [weak self] in
            let decoded = await thumbnailService.decodedThumbnailCGImage(for: asset, repository: repo)
            guard let self else { return }
            self.thumbnailLoadsInFlight.remove(key)
            guard !self.mistEnabled, self.repository(for: asset) === repo else { return }
            if let decoded {
                self.thumbnails[asset.id] = Self.makeDecodedThumbnailImage(decoded)
                if self.thumbnails.count > Self.maxCachedThumbnails {
                    self.pruneInMemoryCaches()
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

    /// Asynchronously populates downsampled real content previews for individual files inside a multi-file bundle.
    /// Strictly disabled while Mist Shield is active so zero file pixels decode under privacy masking.
    public func ensureBundleThumbnails(for asset: WeaveAsset, limit: Int = 3) {
        guard !mistEnabled,
              asset.isMultiFileBundle,
              let thumbnailService else {
            return
        }
        let paths = Array(asset.allExternalFilePaths.prefix(max(1, limit)))
        let repo = repository(for: asset)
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
                guard !self.mistEnabled, self.repository(for: asset) === repo else { return }
                if let decoded {
                    self.filePathThumbnails[path] = Self.makeDecodedThumbnailImage(decoded)
                    if self.filePathThumbnails.count > Self.maxCachedFilePathThumbnails {
                        self.pruneInMemoryCaches()
                    }
                    self.onThumbnailLoaded?(asset.id)
                }
            }
        }
    }

    /// Opens macOS native `QLPreviewPanel` for a multi-file bundle starting at `fileIndex`.
    @discardableResult
    public func previewBundleFileWithQuickLook(_ asset: WeaveAsset, fileIndex: Int) -> Bool {
        guard !mistEnabled, asset.isMultiFileBundle else { return false }
        return quickLookController.present(
            filePaths: asset.allExternalFilePaths,
            initialIndex: fileIndex,
            assetID: asset.id
        )
    }

    public func startMonitoring() {
        broker.start { [weak self] payloads, sourceBundleID in
            self?.enqueueHistoryCapture(payloads, sourceBundleID: sourceBundleID)
        }
        if isPaused { publishPausedWingClaim() }
        syncEphemeralBurnTimer()
    }

    func enqueueHistoryCapture(
        _ payloads: [ParsedPasteboardPayload],
        sourceBundleID: String?,
        isRecognizedText: Bool = false
    ) {
        guard !isClearingHistory else { return }
        let id = UUID()
        let generation = broker.captureGeneration
        let modeEpoch = storageModeEpoch
        let expectedMemoryOnly = isMemoryOnly
        let writeToken = beginRepositoryWrite(on: self.repository)
        passiveHarvests[id] = Task { [weak self] in
            guard let self else { return }
            defer {
                self.passiveHarvests.removeValue(forKey: id)
                self.endRepositoryWrite(writeToken)
            }
            for payload in payloads {
                guard !Task.isCancelled,
                      !self.isClearingHistory,
                      self.broker.captureGeneration == generation,
                      self.broker.allowsPassiveCapture,
                      self.storageModeEpoch == modeEpoch,
                      self.isMemoryOnly == expectedMemoryOnly,
                      !isRecognizedText || !self.mistEnabled else { return }
                await self.ingest(
                    payload: payload, sourceBundleID: sourceBundleID, evaluateAutomationRules: !isRecognizedText
                )
            }
        }
    }

    public func ensureImageMetadata(for asset: WeaveAsset) {
        guard !mistEnabled,
              asset.kind == .image,
              imageMetadata[asset.id] == nil,
              case .managedBlob(let blobID, let ext) = asset.payloadLocation else { return }

        let repo = repository(for: asset)
        let key = StoredAssetKey(repository: repo, assetID: asset.id)
        guard metadataLoadsInFlight.insert(key).inserted else { return }

        let clearGeneration = clipboardClearGeneration
        let modeEpoch = storageModeEpoch
        Task { @MainActor [weak self] in
            defer { self?.metadataLoadsInFlight.remove(key) }
            guard let data = try? await repo.readManagedBlob(id: blobID, fileExtension: ext),
                  self?.mistEnabled == false else { return }
            let metadata = await Task.detached(priority: .utility) {
                AssetContextDetector.imageMetadata(from: data, fileExtension: ext)
            }.value
            guard let self else { return }
            guard let metadata,
                  !self.mistEnabled,
                  self.clipboardClearGeneration == clearGeneration,
                  self.storageModeEpoch == modeEpoch,
                  self.repository(for: asset) === repo else { return }
            self.imageMetadata[asset.id] = metadata
            if self.imageMetadata.count > Self.maxCachedImageMetadata {
                self.pruneInMemoryCaches()
            }
        }
    }

    public func stopMonitoring() {
        cancelPendingStorageSwitches()
        broker.stop()
        for harvest in passiveHarvests.values { harvest.cancel() }
        ephemeralBurnGeneration &+= 1
        ephemeralBurnTask?.cancel()
        ephemeralBurnTask = nil
        cancelAutomaticOCR()
        for flight in inFlightOCRTasks.values {
            flight.task.cancel()
        }
        inFlightOCRTasks.removeAll()
        ocrInFlightIDs.removeAll()
        clearUndoStacks()
        clearSmartSuggestion()
        activeNLSearchPlan = nil
        quickLookController.cleanUpStagedFiles()
    }

    @discardableResult
    public func ingest(
        payload: ParsedPasteboardPayload,
        sourceBundleID: String?,
        evaluateAutomationRules: Bool = true
    ) async -> WeaveAsset? {
        let repository = self.repository
        do {
            let location: PayloadStorageLocation
            let blobData: Data?
            let effectiveByteCount: Int64
            let bundledPaths = payload.bundledFilePaths
            if payload.kind == .image || payload.contentType == "public.rtf" || payload.contentType == "public.html" {
                location = .managedBlob(blobID: UUID(), fileExtension: payload.fileExtension)
                blobData = payload.data
                effectiveByteCount = Int64(payload.data.count)
            } else if payload.kind == .file {
                let primaryPath = bundledPaths.first ?? payload.searchableText
                location = .externalReference(bookmarkData: Data(), lastKnownPath: primaryPath)
                blobData = nil
                if bundledPaths.count > 1 {
                    let fm = FileManager.default
                    var sum: Int64 = 0
                    for path in bundledPaths.prefix(32) {
                        if let attrs = try? fm.attributesOfItem(atPath: path),
                           let size = attrs[.size] as? NSNumber {
                            sum += max(0, size.int64Value)
                        }
                    }
                    effectiveByteCount = sum > 0 ? sum : Int64(payload.data.count)
                } else if let attrs = try? FileManager.default.attributesOfItem(atPath: primaryPath),
                          let size = attrs[.size] as? NSNumber,
                          size.int64Value > 0 {
                    effectiveByteCount = size.int64Value
                } else {
                    effectiveByteCount = Int64(payload.data.count)
                }
            } else {
                location = .inlineText(payload.searchableText)
                blobData = nil
                effectiveByteCount = Int64(payload.data.count)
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
                byteCount: effectiveByteCount,
                createdAt: now,
                updatedAt: now,
                bundledFilePaths: bundledPaths
            )
            let draft = SQLiteAssetRepository.ManagedAssetDraft(
                asset: asset,
                title: asset.defaultDisplayTitle,
                searchText: asset.defaultSearchableText,
                blobData: blobData
            )
            let startModeEpoch = storageModeEpoch
            let finalAsset: WeaveAsset
            do {
                let writeToken = beginRepositoryWrite(on: repository)
                defer { endRepositoryWrite(writeToken) }
                guard let saved = try await repository.publishManagedAssets([draft]).first else { return nil }
                if self.repository !== repository {
                    // Preserve result during same-mode bootstrap hot-swap so caller/queue knows write committed to `oldDeskRepo`.
                    return self.storageModeEpoch == startModeEpoch ? saved : nil
                }
                let evicted = try await repository.enforceRetentionReturningRemoved(settings: settings, now: now)
                if !evicted.isEmpty {
                    await purgeStagedAndThumbnails(for: evicted)
                }
                guard self.repository === repository else {
                    return self.storageModeEpoch == startModeEpoch ? saved : nil
                }
                if pasteQueue.isActive {
                    pasteQueue.recordCapturedIfActive(saved.id)
                    publishQueueState()
                }
                if evaluateAutomationRules,
                   settings.clipboardAutomationRulesEnabled,
                   !settings.clipboardAutomationRules.isEmpty,
                   !mistEnabled,
                   !isApplyingAutomationRule {
                    finalAsset = await applyAutomationRules(to: saved, in: repository)
                } else {
                    finalAsset = saved
                }
            }
            await reload()
            if autoOCRImages && finalAsset.kind == .image && finalAsset.ocrText == nil && finalAsset.detectedQRPayloads.isEmpty {
                enqueueBackgroundOCR(for: finalAsset)
            }
            return finalAsset
        } catch {
            lastErrorSummary = LogRedactor.redact(String(describing: error))
            return nil
        }
    }

    public func collectDroppedFiles(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        let fm = FileManager.default
        let targetRepo = deskRepository
        let writeToken = beginRepositoryWrite(on: targetRepo)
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
            let kind = ExternalAssetHelpers.inferKind(for: standardized)
            let fingerprint = ExternalAssetHelpers.pathFingerprint(path)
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
            _ = try? await targetRepo.upsert(
                asset,
                title: standardized.lastPathComponent,
                searchText: path
            )
        }
        endRepositoryWrite(writeToken)
        await reload()
    }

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

    public var hasPendingStorageOperation: Bool {
        activeStorageSwitchTask != nil
    }

    /// Deterministically awaits completion of any in-flight storage-mode switch.
    public func waitUntilStorageReady() async {
        while let task = activeStorageSwitchTask {
            await task.value
        }
    }

    public func cancelPendingStorageSwitches() {
        storageSwitchGeneration &+= 1
        activeStorageSwitchTask?.cancel()
        activeStorageSwitchTask = nil
    }

}
