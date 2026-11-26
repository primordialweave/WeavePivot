import AppKit
import Foundation
import Observation

/// Unified state store coordinating local SQLite FTS5 persistence, memory-only mode switching,
/// pasteboard capture, Mist Shield redaction, and Desk promotion for `ClipboardPlugin`.
@MainActor
@Observable
public final class ClipboardStore {
    public private(set) var repository: SQLiteAssetRepository
    public private(set) var broker: PasteboardBroker
    public private(set) var settings: UserSettings
    public private(set) var items: [WeaveAsset] = []
    public private(set) var deskItems: [WeaveAsset] = []
    public private(set) var allCountsByKind: [AssetKind: Int] = [:]
    public private(set) var totalClipboardCount: Int = 0
    public private(set) var pinnedClipboardCount: Int = 0

    public var selectedKind: AssetKind? = nil {
        didSet {
            guard selectedKind != oldValue else { return }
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

    public private(set) var isPaused = false
    public private(set) var isMemoryOnly: Bool
    public private(set) var mistEnabled = false
    public private(set) var lastErrorSummary: String?
    public private(set) var thumbnails: [UUID: NSImage] = [:]

    @ObservationIgnored public let persistentDatabaseURL: URL?
    @ObservationIgnored public let persistentBlobsURL: URL?
    @ObservationIgnored public let thumbnailService: ThumbnailService?
    @ObservationIgnored private var thumbnailLoadsInFlight: Set<UUID> = []
    @ObservationIgnored public var onSearchCatalogUpdated: (@MainActor ([IslandSearchItem]) -> Void)?
    @ObservationIgnored public var onWingClaimChanged: (@MainActor (IslandWingClaim?) -> Void)?
    @ObservationIgnored public var onDeliberateCollect: (@MainActor (String) -> Void)?
    @ObservationIgnored public var onRepositoryChanged: (@MainActor (SQLiteAssetRepository) -> Void)?

    public init(
        repository: SQLiteAssetRepository,
        broker: PasteboardBroker,
        settings: UserSettings = .defaults,
        persistentDatabaseURL: URL? = nil,
        persistentBlobsURL: URL? = nil,
        thumbnailService: ThumbnailService? = nil
    ) {
        self.repository = repository
        self.broker = broker
        self.settings = settings
        self.persistentDatabaseURL = persistentDatabaseURL
        self.persistentBlobsURL = persistentBlobsURL
        self.thumbnailService = thumbnailService
        self.isMemoryOnly = (repository.mode == .memoryOnly)
    }

    public static func makeDefault(
        memoryOnly: Bool,
        board: NSPasteboard = .general,
        settings: UserSettings = .defaults,
        thumbnailService: ThumbnailService? = nil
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
            thumbnailService: thumbnailService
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
    }

    public func stopMonitoring() {
        broker.stop()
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
            await reload()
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

            let trimmedSearch = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let filtered = try await repository.query(
                AssetQuery(
                    scope: .clipboardHistory,
                    kind: selectedKind,
                    searchText: trimmedSearch.isEmpty ? nil : trimmedSearch,
                    pinnedOnly: pinnedOnly,
                    limit: 500
                )
            )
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
    public func copyBack(_ asset: WeaveAsset) async -> Bool {
        var blobData: Data?
        if case .managedBlob(let blobID, let ext) = asset.payloadLocation {
            blobData = try? await repository.readManagedBlob(id: blobID, fileExtension: ext)
        }
        return broker.writeBack(asset: asset, blobData: blobData, currentHostOnly: true)
    }

    @discardableResult
    public func copyBackByID(_ rawID: String) async -> Bool {
        guard let uuid = UUID(uuidString: rawID),
              let target = (items + deskItems).first(where: { $0.id == uuid }) else {
            return false
        }
        return await copyBack(target)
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
        onWingClaimChanged?(
            IslandWingClaim(
                id: "clipboard.paused",
                pluginID: ClipboardPlugin.pluginID,
                side: .left,
                priority: .ambient,
                label: "Paused",
                symbolName: "pause.circle",
                submittedAt: ProcessInfo.processInfo.systemUptime
            )
        )
    }

    public func resume() {
        broker.resume()
        isPaused = false
        onWingClaimChanged?(nil)
    }

    public func setMistEnabled(_ enabled: Bool) {
        mistEnabled = enabled
    }

    /// Applies updated persisted `UserSettings` (retention limits, excluded apps, persistence toggle).
    public func applySettings(_ next: UserSettings) async {
        settings = next
        broker.excludedBundleIDs = next.excludedClipboardBundleIDs
        if next.clipboardPersistenceEnabled == isMemoryOnly {
            await setMemoryOnly(!next.clipboardPersistenceEnabled)
        }
        _ = try? await repository.enforceRetention(settings: next)
        await reload()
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

    public static func relativeTimeLabel(for date: Date, now: Date = Date()) -> String {
        let delta = max(0, Int(now.timeIntervalSince(date)))
        if delta < 60 { return "now" }
        if delta < 3600 { return "\(delta / 60)m" }
        if delta < 86400 { return "\(delta / 3600)h" }
        return "\(delta / 86400)d"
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
                timeLabel: Self.relativeTimeLabel(for: asset.updatedAt, now: now)
            )
        }
        let deskHits = desk.prefix(40).map { asset in
            IslandSearchItem(
                id: asset.id.uuidString,
                group: .desk,
                title: asset.defaultDisplayTitle,
                body: asset.defaultSearchableText,
                kindLabel: asset.kind.rawValue,
                timeLabel: Self.relativeTimeLabel(for: asset.updatedAt, now: now)
            )
        }
        onSearchCatalogUpdated?(clipboardHits + deskHits)
    }
}
