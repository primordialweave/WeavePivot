import AppKit
import CryptoKit
import Foundation
import ImageIO
import Observation

/// Unified state store coordinating local SQLite FTS5 persistence, memory-only mode switching,
/// pasteboard capture, Mist Shield redaction, offline Vision OCR, snippet editing, text transforms,
/// drag/QuickLook handoff, optional Accessibility direct paste, and Desk promotion for `ClipboardPlugin`.
@MainActor
@Observable
public final class ClipboardStore {
    public private(set) var repository: SQLiteAssetRepository
    public private(set) var broker: PasteboardBroker
    public private(set) var settings: UserSettings
    public private(set) var items: [WeaveAsset] = []
    public private(set) var deskItems: [WeaveAsset] = []
    public private(set) var allCountsByKind: [AssetKind: Int] = [:]
    public private(set) var availableSourceApps: [SourceAppCount] = []
    public private(set) var availableTags: [String] = []
    public private(set) var totalClipboardCount: Int = 0
    public private(set) var pinnedClipboardCount: Int = 0
    public private(set) var pasteQueue = ClipboardPasteQueue()

    public var selectedKind: AssetKind? = nil {
        didSet {
            guard selectedKind != oldValue else { return }
            Task { await reload() }
        }
    }
    public var selectedSourceBundleID: String? = nil {
        didSet {
            guard selectedSourceBundleID != oldValue else { return }
            Task { await reload() }
        }
    }
    public var selectedSmartGroup: ClipboardSmartGroup? = nil {
        didSet {
            guard selectedSmartGroup != oldValue else { return }
            Task { await reload() }
        }
    }
    public var selectedTag: String? = nil {
        didSet {
            guard selectedTag != oldValue else { return }
            Task { await reload() }
        }
    }
    public var pinnedOnly: Bool = false {
        didSet {
            guard pinnedOnly != oldValue else { return }
            Task { await reload() }
        }
    }
    public var searchQuery: String = "" {
        didSet {
            guard searchQuery != oldValue else { return }
            Task { await reload() }
        }
    }
    public var searchMode: ClipboardSearchMode = .standard {
        didSet {
            guard searchMode != oldValue else { return }
            Task { await reload() }
        }
    }

    public var isSearchRegexValid: Bool {
        searchMode != .regex || ClipboardAdvancedMatcher.isValidRegex(searchQuery)
    }

    public private(set) var isPaused = false
    public private(set) var isMemoryOnly: Bool
    public private(set) var mistEnabled = false
    public private(set) var lastErrorSummary: String?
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
    @ObservationIgnored private let localize: @MainActor (String) -> String
    @ObservationIgnored private var thumbnailLoadsInFlight: Set<UUID> = []
    @ObservationIgnored private var metadataLoadsInFlight: Set<UUID> = []
    @ObservationIgnored private var pendingOCRQueue: [WeaveAsset] = []
    @ObservationIgnored private var ocrWorkerTask: Task<Void, Never>?
    @ObservationIgnored private var lastTextEditBackup: (assetID: UUID, previousText: String)?
    @ObservationIgnored private var ephemeralBurnTimer: Timer?
    @ObservationIgnored public var onSearchCatalogUpdated: (@MainActor ([IslandSearchItem]) -> Void)?
    @ObservationIgnored public var onWingClaimChanged: (@MainActor (IslandWingClaim?) -> Void)?
    @ObservationIgnored public var onQueueWingClaimChanged: (@MainActor (IslandWingClaim?) -> Void)?
    @ObservationIgnored public var onQueueChanged: (@MainActor (ClipboardPasteQueue) -> Void)?
    @ObservationIgnored public var onDeliberateCollect: (@MainActor (String) -> Void)?
    @ObservationIgnored public var onRepositoryChanged: (@MainActor (SQLiteAssetRepository) -> Void)?

    public init(
        repository: SQLiteAssetRepository,
        broker: PasteboardBroker,
        settings: UserSettings = .defaults,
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
        self.settings = settings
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
        self.broker.sensitiveFilter = SensitiveContentFilter(
            isEnabled: settings.sensitiveRegexFilterEnabled,
            customPatterns: settings.customSensitiveRegexPatterns
        )
    }

    public static func makeDefault(
        memoryOnly: Bool,
        board: NSPasteboard = .general,
        settings: UserSettings = .defaults,
        thumbnailService: ThumbnailService? = nil,
        ocrService: (any TextRecognizing)? = AppleVisionOCRService(),
        autoOCRImages: Bool = false,
        directPasteService: DirectPasteService = DirectPasteService(),
        quickLookController: ClipboardQuickLookController = .shared,
        localize: @escaping @MainActor (String) -> String = { $0 }
    ) throws -> ClipboardStore {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let baseDir = appSupport.appendingPathComponent("WeavePivot", isDirectory: true)
        let dbURL = baseDir.appendingPathComponent("Database", isDirectory: true)
            .appendingPathComponent("weavepivot.sqlite")
        let blobsURL = baseDir.appendingPathComponent("ManagedBlobs", isDirectory: true)

        let effectiveMemoryOnly = memoryOnly || !settings.clipboardPersistenceEnabled
        let blobStore = try ManagedBlobStore(
            mode: effectiveMemoryOnly ? .memoryOnly : .persistent(rootURL: blobsURL)
        )
        let repo = try SQLiteAssetRepository(
            mode: effectiveMemoryOnly ? .memoryOnly : .persistent(databaseURL: dbURL),
            blobStore: blobStore
        )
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
            persistentDatabaseURL: dbURL,
            persistentBlobsURL: blobsURL,
            thumbnailService: thumbnailService,
            ocrService: ocrService,
            autoOCRImages: autoOCRImages,
            directPasteService: directPasteService,
            quickLookController: quickLookController,
            localize: localize
        )
    }

    public func ensureThumbnail(for asset: WeaveAsset) {
        guard asset.kind == .image,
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
            if let data, let image = NSImage(data: data) {
                self.thumbnails[asset.id] = image
            }
        }
    }

    public func startMonitoring() {
        broker.start { [weak self] payloads, sourceBundleID in
            guard let self else { return }
            Task {
                for payload in payloads {
                    await self.ingest(payload: payload, sourceBundleID: sourceBundleID)
                }
            }
        }
        syncEphemeralBurnTimer()
    }

    public func ensureImageMetadata(for asset: WeaveAsset) {
        guard asset.kind == .image,
              imageMetadata[asset.id] == nil,
              !metadataLoadsInFlight.contains(asset.id),
              case .managedBlob(let blobID, let ext) = asset.payloadLocation else {
            return
        }
        metadataLoadsInFlight.insert(asset.id)
        let repo = repository
        Task { @MainActor [weak self] in
            let data = try? await repo.readManagedBlob(id: blobID, fileExtension: ext)
            guard let self else { return }
            self.metadataLoadsInFlight.remove(asset.id)
            if let data, let meta = AssetContextDetector.imageMetadata(from: data, fileExtension: ext) {
                self.imageMetadata[asset.id] = meta
            }
        }
    }

    public func stopMonitoring() {
        broker.stop()
        ephemeralBurnTimer?.invalidate()
        ephemeralBurnTimer = nil
        ocrWorkerTask?.cancel()
        ocrWorkerTask = nil
        pendingOCRQueue.removeAll()
        ocrInFlightIDs.removeAll()
        quickLookController.cleanUpStagedFiles()
    }

    @discardableResult
    public func ingest(payload: ParsedPasteboardPayload, sourceBundleID: String?) async -> WeaveAsset? {
        do {
            let assetID = UUID()
            let location: PayloadStorageLocation
            if payload.kind == .image || payload.contentType == "public.rtf" || payload.contentType == "public.html" {
                let blobID = UUID()
                _ = try await repository.storeManagedBlob(
                    id: blobID,
                    data: payload.data,
                    fileExtension: payload.fileExtension
                )
                location = .managedBlob(blobID: blobID, fileExtension: payload.fileExtension)
            } else if payload.kind == .file {
                location = .externalReference(bookmarkData: Data(), lastKnownPath: payload.searchableText)
            } else {
                location = .inlineText(payload.searchableText)
            }

            let now = Date()
            let asset = WeaveAsset(
                id: assetID,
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
            let saved = try await repository.upsert(
                asset,
                title: asset.defaultDisplayTitle,
                searchText: payload.searchableText
            )
            _ = try await repository.enforceRetention(settings: settings, now: now)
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
        for url in urls where url.isFileURL {
            let bookmark = (try? url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )) ?? Data()
            let path = url.path
            let fingerprint = ParsedPasteboardPayload.computeFingerprint(
                kind: .file,
                contentType: "public.file-url",
                data: Data(path.utf8)
            )
            let now = Date()
            let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            let asset = WeaveAsset(
                kind: .file,
                scopes: [.deskResident],
                payloadLocation: .externalReference(bookmarkData: bookmark, lastKnownPath: path),
                contentFingerprint: fingerprint,
                isPinned: false,
                sourceAvailability: FileManager.default.fileExists(atPath: path) ? .available : .missingExternalFile,
                byteCount: max(0, fileSize),
                createdAt: now,
                updatedAt: now
            )
            _ = try? await repository.upsert(
                asset,
                title: url.lastPathComponent,
                searchText: path
            )
        }
        await reload()
    }

    public func reload() async {
        do {
            let summary = try await repository.summaryCounts(scope: .clipboardHistory)
            totalClipboardCount = summary.totalCount
            pinnedClipboardCount = summary.pinnedCount
            allCountsByKind = summary.countsByKind
            availableSourceApps = (try? await repository.distinctSourceBundleIDs(scope: .clipboardHistory, limit: 8)) ?? []
            if let selectedSource = selectedSourceBundleID,
               !availableSourceApps.contains(where: { $0.bundleID == selectedSource }) {
                selectedSourceBundleID = nil
            }
            availableTags = (try? await repository.distinctTags(scope: .clipboardHistory, limit: 24)) ?? []
            if let activeTag = selectedTag,
               !availableTags.contains(where: { $0.caseInsensitiveCompare(activeTag) == .orderedSame }) {
                selectedTag = nil
            }

            let trimmedSearch = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let useLocalAdvancedFilter = searchMode == .regex
                || selectedSmartGroup != nil
                || selectedTag != nil
                || !trimmedSearch.isEmpty

            var filtered = try await repository.query(
                AssetQuery(
                    scope: .clipboardHistory,
                    kind: selectedKind,
                    searchText: useLocalAdvancedFilter ? nil : (trimmedSearch.isEmpty ? nil : trimmedSearch),
                    sourceBundleID: selectedSourceBundleID,
                    pinnedOnly: pinnedOnly,
                    limit: 500
                )
            )
            if let group = selectedSmartGroup {
                let now = Date()
                filtered = filtered.filter { ClipboardSmartGroupClassifier.matches($0, group: group, now: now) }
            }
            if let activeTag = selectedTag {
                filtered = filtered.filter { asset in
                    asset.tags.contains { $0.caseInsensitiveCompare(activeTag) == .orderedSame }
                }
            }
            if !trimmedSearch.isEmpty {
                filtered = filtered.filter { asset in
                    ClipboardAdvancedMatcher.matches(
                        asset: asset,
                        query: trimmedSearch,
                        mode: searchMode,
                        mistEnabled: mistEnabled
                    )
                }
            }
            items = filtered

            let recentClipboard = try await repository.query(AssetQuery(scope: .clipboardHistory, limit: 60))
            let desk = try await repository.query(AssetQuery(scope: .deskResident, limit: 60))
            deskItems = desk
            publishSearchCatalog(clipboard: recentClipboard, desk: desk)
        } catch {
            lastErrorSummary = String(describing: error)
        }
    }

    @discardableResult
    public func copyBack(_ asset: WeaveAsset, plainTextOnly: Bool = false) async -> Bool {
        var blobData: Data?
        if case .managedBlob(let blobID, let ext) = asset.payloadLocation,
           !(plainTextOnly && asset.readableText != nil) {
            blobData = try? await repository.readManagedBlob(id: blobID, fileExtension: ext)
        }
        return broker.writeBack(
            asset: asset,
            blobData: blobData,
            plainTextOnly: plainTextOnly,
            currentHostOnly: true
        )
    }

    @discardableResult
    public func copyBackByID(_ rawID: String, plainTextOnly: Bool = false) async -> Bool {
        guard let uuid = UUID(uuidString: rawID),
              let target = (items + deskItems).first(where: { $0.id == uuid }) else {
            return false
        }
        return await copyBack(target, plainTextOnly: plainTextOnly)
    }

    /// Copies the asset back to the system pasteboard and optionally triggers Accessibility-gated direct paste (`CLP-11`).
    @discardableResult
    public func pasteOrCopy(
        _ asset: WeaveAsset,
        plainTextOnly: Bool = false,
        yieldFocus: Bool = false
    ) async -> DirectPasteOutcome {
        guard await copyBack(asset, plainTextOnly: plainTextOnly) else {
            lastDirectPasteOutcome = .copiedOnly
            return .copiedOnly
        }
        let outcome = await directPasteService.performPasteIfEnabled(
            enabled: settings.clipboardAutoPasteEnabled,
            yieldFocus: yieldFocus
        )
        lastDirectPasteOutcome = outcome
        return outcome
    }

    @discardableResult
    public func pasteOrCopyByID(
        _ rawID: String,
        plainTextOnly: Bool = false,
        yieldFocus: Bool = false
    ) async -> DirectPasteOutcome {
        guard let uuid = UUID(uuidString: rawID),
              let target = (items + deskItems).first(where: { $0.id == uuid }) else {
            return .copiedOnly
        }
        return await pasteOrCopy(target, plainTextOnly: plainTextOnly, yieldFocus: yieldFocus)
    }

    // MARK: - Local Offline Image OCR (`CLP-06`)

    /// Runs on-device Apple Vision OCR on a copied image, persists indexed OCR text for search,
    /// and optionally copies recognized text straight to the pasteboard.
    @discardableResult
    public func extractTextFromImage(_ asset: WeaveAsset, copyToPasteboard: Bool = true) async -> String? {
        guard asset.kind == .image, let ocrService else { return nil }
        if let cached = asset.ocrText, !cached.isEmpty {
            if copyToPasteboard { _ = copyText(cached) }
            return cached
        }
        guard case .managedBlob(let blobID, let ext) = asset.payloadLocation else { return nil }
        ocrInFlightIDs.insert(asset.id)
        defer { ocrInFlightIDs.remove(asset.id) }

        do {
            let blobData = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
            guard let source = CGImageSourceCreateWithData(blobData as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                return nil
            }
            let recognized = try await ocrService.recognizeText(
                in: cgImage,
                languages: ["zh-Hans", "zh-Hant", "en-US"]
            )
            let cleaned = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { return nil }
            _ = try? await repository.updateImageOCRText(id: asset.id, ocrText: cleaned)
            if copyToPasteboard {
                _ = copyText(cleaned)
            }
            await reload()
            return cleaned
        } catch {
            return nil
        }
    }

    private func enqueueBackgroundOCR(for asset: WeaveAsset) {
        guard ocrService != nil,
              !pendingOCRQueue.contains(where: { $0.id == asset.id }),
              !ocrInFlightIDs.contains(asset.id) else {
            return
        }
        pendingOCRQueue.append(asset)
        guard ocrWorkerTask == nil else { return }
        ocrWorkerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, !self.pendingOCRQueue.isEmpty {
                let next = self.pendingOCRQueue.removeFirst()
                _ = await self.extractTextFromImage(next, copyToPasteboard: false)
                // Gentle throttle to avoid hogging CPU during bursts of copied images.
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
            self?.ocrWorkerTask = nil
        }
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
            let updated = try await repository.updateTextContent(
                id: asset.id,
                newText: newText,
                newFingerprint: fingerprint
            )
            if let previousText, let updated {
                lastTextEditBackup = (assetID: updated.id, previousText: previousText)
                canUndoLastTextEdit = true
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
        let fingerprint = ParsedPasteboardPayload.computeFingerprint(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: data
        )
        let restored = try? await repository.updateTextContent(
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
        while let nextID = pasteQueue.popNext() {
            publishQueueState()
            if let asset = (items + deskItems).first(where: { $0.id == nextID }) {
                return await pasteOrCopy(asset, plainTextOnly: false, yieldFocus: yieldFocus)
            }
            if let all = try? await repository.query(AssetQuery(limit: 500)),
               let asset = all.first(where: { $0.id == nextID }) {
                return await pasteOrCopy(asset, plainTextOnly: false, yieldFocus: yieldFocus)
            }
        }
        publishQueueState()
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
                    symbolName: "list.number",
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
        yieldFocus: Bool = false
    ) async -> DirectPasteOutcome? {
        guard let merged = ClipboardBatchMerger.mergeText(from: assets, separator: separator) else {
            return nil
        }
        guard copyText(merged) else { return .copiedOnly }
        let outcome = await directPasteService.performPasteIfEnabled(
            enabled: settings.clipboardAutoPasteEnabled,
            yieldFocus: yieldFocus
        )
        lastDirectPasteOutcome = outcome
        return outcome
    }

    public func promoteBatchToDesk(_ ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        for id in ids {
            _ = try? await repository.promoteToDesk(id: id)
        }
        await reload()
        onDeliberateCollect?("\(ids.count)")
    }

    public func removeBatch(_ ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        for id in ids {
            thumbnails.removeValue(forKey: id)
            pasteQueue.remove(id)
        }
        try? await repository.remove(ids: ids)
        publishQueueState()
        await reload()
    }

    // MARK: - Custom Alias & Tags (`CLP-20`)

    @discardableResult
    public func updateAssetMetadata(
        _ asset: WeaveAsset,
        customAlias: String?,
        tags: [String]
    ) async -> WeaveAsset? {
        let updated = try? await repository.updateMetadata(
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

    /// Non-destructively ingests a newly saved macOS screenshot file into managed storage (deduplicated via SHA-256).
    /// Never modifies or deletes the user's original screenshot file.
    @discardableResult
    public func ingestScreenshotFile(_ url: URL) async -> WeaveAsset? {
        guard url.isFileURL,
              let data = try? Data(contentsOf: url),
              !data.isEmpty,
              Int64(data.count) <= settings.clipboardMaxSinglePayloadBytes else {
            return nil
        }
        let ext = url.pathExtension.lowercased().isEmpty ? "png" : url.pathExtension.lowercased()
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let fingerprint = "capture-png:\(digest)"
        let blobID = UUID()
        do {
            _ = try await repository.storeManagedBlob(id: blobID, data: data, fileExtension: ext)
            let now = Date()
            let asset = WeaveAsset(
                kind: .image,
                scopes: [.deskResident, .clipboardHistory],
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: ext),
                contentFingerprint: fingerprint,
                sourceBundleID: "com.apple.screencaptureui",
                isPinned: false,
                sourceAvailability: .available,
                byteCount: Int64(data.count),
                createdAt: now,
                updatedAt: now
            )
            let saved = try await repository.upsert(
                asset,
                title: url.lastPathComponent,
                searchText: "\(url.lastPathComponent) screenshot capture \(ext)"
            )
            await reload()
            if autoOCRImages && saved.ocrText == nil {
                enqueueBackgroundOCR(for: saved)
            }
            return saved
        } catch {
            lastErrorSummary = String(describing: error)
            return nil
        }
    }

    // MARK: - Drag-Out & Native QuickLook (`CLP-10`)

    public func makeDragItemProvider(for asset: WeaveAsset) -> NSItemProvider {
        ClipboardDragProviderFactory.makeItemProvider(for: asset, repository: repository)
    }

    @discardableResult
    public func previewWithQuickLook(_ asset: WeaveAsset) async -> Bool {
        await quickLookController.toggle(asset: asset, repository: repository)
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
        _ = try? await repository.setPinned(id: asset.id, pinned: !asset.isPinned)
        await reload()
    }

    public func promoteToDesk(_ asset: WeaveAsset, summaryTitle: String? = nil) async {
        _ = try? await repository.promoteToDesk(id: asset.id)
        await reload()
        onDeliberateCollect?(summaryTitle ?? asset.defaultDisplayTitle)
    }

    public func remove(_ asset: WeaveAsset) async {
        thumbnails.removeValue(forKey: asset.id)
        try? await repository.remove(ids: [asset.id])
        if !asset.scopes.contains(.deskResident) {
            await thumbnailService?.removeThumbnails(for: [asset])
        }
        await reload()
    }

    public func clearClipboardHistory() async {
        thumbnails.removeAll()
        try? await repository.clearClipboardHistory()
        let survivingDesk = (try? await repository.query(AssetQuery(scope: .deskResident))) ?? []
        _ = await thumbnailService?.reconcileOrphanedThumbnails(keeping: survivingDesk)
        broker.suppressCurrent()
        await reload()
    }

    public func pause(duration: TimeInterval?) {
        broker.pause(duration: duration)
        isPaused = true
        publishPausedWingClaim()
    }

    public func resume() {
        broker.resume()
        isPaused = false
        onWingClaimChanged?(nil)
    }

    /// Re-emits localized wing claims and Island search timestamps after an in-app language switch.
    public func refreshLocalizedOutputs() {
        if isPaused {
            publishPausedWingClaim()
        }
        if pasteQueue.isActive || !pasteQueue.isEmpty {
            publishQueueState()
        }
        publishSearchCatalog(clipboard: items, desk: deskItems)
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
                symbolName: "pause.circle",
                submittedAt: ProcessInfo.processInfo.systemUptime
            )
        )
    }

    public func setMistEnabled(_ enabled: Bool) {
        mistEnabled = enabled
    }

    /// Applies updated persisted `UserSettings` (retention limits, excluded apps, persistence toggle,
    /// capture policy, sensitive regex rules, and ephemeral auto-burn).
    public func applySettings(_ next: UserSettings) async {
        settings = next
        broker.excludedBundleIDs = next.excludedClipboardBundleIDs
        broker.capturePolicy = next.capturePolicy
        broker.sensitiveFilter = SensitiveContentFilter(
            isEnabled: next.sensitiveRegexFilterEnabled,
            customPatterns: next.customSensitiveRegexPatterns
        )
        if next.clipboardPersistenceEnabled == isMemoryOnly {
            await setMemoryOnly(!next.clipboardPersistenceEnabled)
        }
        _ = try? await repository.enforceRetention(settings: next)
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
                    let evicted = (try? await self.repository.enforceRetention(settings: self.settings)) ?? 0
                    if evicted > 0 {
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
            let newBlobStore: ManagedBlobStore
            let newRepo: SQLiteAssetRepository
            if enabled {
                newBlobStore = try ManagedBlobStore(mode: .memoryOnly)
                newRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: newBlobStore)
            } else {
                guard let dbURL = persistentDatabaseURL, let blobsURL = persistentBlobsURL else { return }
                newBlobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsURL))
                newRepo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: newBlobStore)
            }

            let oldRepo = repository
            repository = newRepo
            isMemoryOnly = enabled
            settings.clipboardPersistenceEnabled = !enabled
            onRepositoryChanged?(newRepo)
            await oldRepo.close()
            _ = try? await repository.reconcileOrphanedBlobs()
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
        let clipboardHits = clipboard.prefix(40).map { asset in
            IslandSearchItem(
                id: asset.id.uuidString,
                group: .clipboard,
                title: asset.defaultDisplayTitle,
                body: asset.defaultSearchableText,
                kindLabel: asset.kind.rawValue,
                timeLabel: Self.relativeTimeLabel(for: asset.updatedAt, now: now, localize: localize)
            )
        }
        let deskHits = desk.prefix(40).map { asset in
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
