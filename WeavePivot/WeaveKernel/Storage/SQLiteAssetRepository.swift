import Foundation
import Darwin
import os
import SQLite3
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public struct SourceAppCount: Sendable, Equatable, Identifiable {
    public let bundleID: String
    public let count: Int
    public var id: String { bundleID }

    public init(bundleID: String, count: Int) {
        self.bundleID = bundleID
        self.count = count
    }
}

public struct AssetScopeSummary: Sendable, Equatable {
    public let totalCount: Int
    public let pinnedCount: Int
    public let countsByKind: [AssetKind: Int]

    public init(totalCount: Int, pinnedCount: Int, countsByKind: [AssetKind: Int]) {
        self.totalCount = totalCount
        self.pinnedCount = pinnedCount
        self.countsByKind = countsByKind
    }
}

/// Aggregated smart-group counts computed in SQL without deserializing full asset rows (`CLP-P0-02`).
public struct AssetSmartGroupCounts: Sendable, Equatable {
    public let today: Int
    public let code: Int
    public let color: Int
    public let link: Int
    public let email: Int

    public init(today: Int = 0, code: Int = 0, color: Int = 0, link: Int = 0, email: Int = 0) {
        self.today = today
        self.code = code
        self.color = color
        self.link = link
        self.email = email
    }
}

/// Non-destructive capture project metadata linking a rendered asset blob back to its pristine original blob
/// and structured layer document JSON (`CAP-P0-03`).
public struct CaptureProjectRecord: Sendable, Equatable {
    public let assetID: UUID
    public let currentBlobID: UUID
    public let currentBlobExtension: String
    public let originalBlobID: UUID
    public let originalBlobExtension: String
    public let projectJSON: String?

    public var hasNonDestructiveEdits: Bool {
        projectJSON != nil && !(projectJSON?.isEmpty ?? true)
    }

    public init(
        assetID: UUID,
        currentBlobID: UUID,
        currentBlobExtension: String,
        originalBlobID: UUID,
        originalBlobExtension: String,
        projectJSON: String?
    ) {
        self.assetID = assetID
        self.currentBlobID = currentBlobID
        self.currentBlobExtension = currentBlobExtension
        self.originalBlobID = originalBlobID
        self.originalBlobExtension = originalBlobExtension
        self.projectJSON = projectJSON
    }
}

enum ClipboardHistoryRemoval: Equatable, Sendable {
    case all
    case unpinned
    case since(Date)
    case source(String)

    func includes(_ asset: WeaveAsset) -> Bool {
        switch self {
        case .all: true
        case .unpinned: !asset.isPinned
        case .since(let cutoff): asset.updatedAt >= cutoff
        case .source(let id): asset.sourceBundleID == id
        }
    }
}

public enum SQLiteRepositoryError: Error, Equatable, Sendable {
    case openFailed(Int32, String)
    case prepareFailed(Int32, String)
    case executionFailed(Int32, String)
    case closed
    case corruptRecord(String)
}

private let sqliteTransientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public typealias StorageMode = SQLiteAssetRepository.Mode

/// Native macOS `libsqlite3` + FTS5 local storage repository (ADR-020).
/// Supports `.persistent` (WAL + Foreign Keys) and zero-disk `.memoryOnly` (`:memory:`),
/// while coordinating with `ManagedBlobStore` and never touching external user files.
public actor SQLiteAssetRepository: AssetRepository {
    public enum Mode: Sendable, Equatable {
        case persistent(databaseURL: URL)
        case memoryOnly
    }

    public typealias StorageMode = Mode

    private final class ConnectionBox: @unchecked Sendable {
        private let lock = NSRecursiveLock()
        private var _pointer: OpaquePointer?

        var pointer: OpaquePointer? {
            get { lock.withLock { _pointer } }
            set { lock.withLock { _pointer = newValue } }
        }

        init(pointer: OpaquePointer?) {
            self._pointer = pointer
        }

        func withPointer<T>(_ body: (OpaquePointer?) throws -> T) rethrows -> T {
            try lock.withLock {
                try body(_pointer)
            }
        }

        func close() {
            lock.withLock {
                if let ptr = _pointer {
                    sqlite3_close_v2(ptr)
                    _pointer = nil
                }
            }
        }

        deinit {
            close()
        }
    }

    private static let compactionQueue = DispatchQueue(
        label: "com.willxue.pw.weavepivot.sqlite.compaction",
        qos: .utility
    )

    public static let currentSchemaVersion: Int32 = 7

    public nonisolated let mode: Mode
    public nonisolated let blobStore: ManagedBlobStore
    private let connection: ConnectionBox
    private var managedPublishesInFlight = 0
    private var inFlightWriteCount = 0
    private var writeDrainWaiters: [CheckedContinuation<Void, Never>] = []
    private var writeGateHookForTesting: (@Sendable () async -> Void)?
    private var onMergeMigrationAttempt: (@Sendable (Int) async throws -> Void)?
    private var mergeAttemptCount = 0
    private var blobReconciliation: Task<Int, Error>?
    private var clipboardBlobsPendingRemoval: [UUID: String] = [:]
    private var isCompacting = false
    private var compactionWaiters: [CheckedContinuation<Void, Never>] = []

    public struct ManagedAssetDraft: Sendable {
        public let asset: WeaveAsset
        public let title: String
        public let searchText: String
        public let blobData: Data?

        public init(asset: WeaveAsset, title: String, searchText: String, blobData: Data?) {
            self.asset = asset
            self.title = title
            self.searchText = searchText
            self.blobData = blobData
        }
    }

    public struct MigrationRecord: Sendable {
        public let asset: WeaveAsset
        public let title: String
        public let searchText: String
        public let blobData: Data?
        public let originalBlobData: Data?
        public let originalBlobExtension: String?
        public let captureProjectJSON: String?

        public init(
            asset: WeaveAsset,
            title: String,
            searchText: String,
            blobData: Data?,
            originalBlobData: Data? = nil,
            originalBlobExtension: String? = nil,
            captureProjectJSON: String? = nil
        ) {
            self.asset = asset
            self.title = title
            self.searchText = searchText
            self.blobData = blobData
            self.originalBlobData = originalBlobData
            self.originalBlobExtension = originalBlobExtension
            self.captureProjectJSON = captureProjectJSON
        }
    }

    enum OpenStage: Sendable, Equatable {
        case beforeOpen
        case afterOpenBeforeSchema
        case beforeMigrate
        case afterMigrate
    }

    struct OpenHooks: Sendable {
        /// Synchronous hook invoked directly on the `.utility` worker thread (safe for `Thread.isMainThread` assertions).
        var onWorkerStage: (@Sendable (OpenStage) -> Void)?
        /// Optional async gate awaited between stages inside the detached task for deterministic cancellation/race tests.
        var onStageGate: (@Sendable (OpenStage) async throws -> Void)?
        /// Optional synchronous failure/inspection hook invoked inside the atomic schema migration transaction before COMMIT.
        var beforeMigrationCommit: (@Sendable () throws -> Void)?
        /// Optional async hook invoked on each `mergeMigrationRecords` attempt for deterministic retry/race tests.
        var onMergeMigrationAttempt: (@Sendable (Int) async throws -> Void)?

        init(
            onWorkerStage: (@Sendable (OpenStage) -> Void)? = nil,
            onStageGate: (@Sendable (OpenStage) async throws -> Void)? = nil,
            beforeMigrationCommit: (@Sendable () throws -> Void)? = nil,
            onMergeMigrationAttempt: (@Sendable (Int) async throws -> Void)? = nil
        ) {
            self.onWorkerStage = onWorkerStage
            self.onStageGate = onStageGate
            self.beforeMigrationCommit = beforeMigrationCommit
            self.onMergeMigrationAttempt = onMergeMigrationAttempt
        }
    }

    /// Synchronous repository initializer intended for unit tests and lightweight `.memoryOnly` stores.
    /// Production persistent cold-start open and storage-mode switches must use `openAsync(mode:blobStore:)`.
    public init(mode: Mode, blobStore: ManagedBlobStore) throws {
        self.mode = mode
        self.blobStore = blobStore
        let handleBox = try Self.openRawConnection(mode: mode)
        do {
            try Self.configureAndCreateSchema(on: handleBox, persistent: mode != .memoryOnly)
            try Self.migrateSchemaChecked(on: handleBox)
        } catch {
            handleBox.close()
            throw error
        }
        self.connection = handleBox
    }

    private init(
        mode: Mode,
        blobStore: ManagedBlobStore,
        connection: ConnectionBox,
        onMergeMigrationAttempt: (@Sendable (Int) async throws -> Void)? = nil
    ) {
        self.mode = mode
        self.blobStore = blobStore
        self.connection = connection
        self.onMergeMigrationAttempt = onMergeMigrationAttempt
    }

    private init(closedMemoryFallback blobStore: ManagedBlobStore) {
        self.mode = .memoryOnly
        self.blobStore = blobStore
        self.connection = ConnectionBox(pointer: nil)
    }

    /// Asynchronously opens SQLite, runs WAL recovery, creates schema, and applies pending migrations (v1..v7)
    /// inside a `.utility` detached task off `@MainActor`. Cancelling the caller safely closes the SQLite handle
    /// and throws `CancellationError` without leaking file descriptors or WAL locks (`Q-P1-11`).
    public static func openAsync(
        mode: StorageMode,
        blobStore: ManagedBlobStore
    ) async throws -> SQLiteAssetRepository {
        try await openAsync(mode: mode, blobStore: blobStore, hooks: nil)
    }

    static func openAsync(
        mode: StorageMode,
        blobStore: ManagedBlobStore,
        hooks: OpenHooks?
    ) async throws -> SQLiteAssetRepository {
        try Task.checkCancellation()
        let beforeMigrationCommit = hooks?.beforeMigrationCommit
        let onMergeAttempt = hooks?.onMergeMigrationAttempt
        let worker = Task.detached(priority: .utility) { () throws -> SQLiteAssetRepository in
            try Task.checkCancellation()
            hooks?.onWorkerStage?(.beforeOpen)
            if let gate = hooks?.onStageGate {
                try await gate(.beforeOpen)
            }
            try Task.checkCancellation()

            let handleBox = try Self.openRawConnection(mode: mode)
            do {
                try Task.checkCancellation()
                hooks?.onWorkerStage?(.afterOpenBeforeSchema)
                if let gate = hooks?.onStageGate {
                    try await gate(.afterOpenBeforeSchema)
                }
                try Task.checkCancellation()

                try Self.configureAndCreateSchema(on: handleBox, persistent: mode != .memoryOnly)
                try Task.checkCancellation()

                hooks?.onWorkerStage?(.beforeMigrate)
                if let gate = hooks?.onStageGate {
                    try await gate(.beforeMigrate)
                }
                try Task.checkCancellation()

                try Self.migrateSchemaChecked(on: handleBox, beforeCommit: beforeMigrationCommit)
                try Task.checkCancellation()

                hooks?.onWorkerStage?(.afterMigrate)
                if let gate = hooks?.onStageGate {
                    try await gate(.afterMigrate)
                }
                try Task.checkCancellation()

                return SQLiteAssetRepository(
                    mode: mode,
                    blobStore: blobStore,
                    connection: handleBox,
                    onMergeMigrationAttempt: onMergeAttempt
                )
            } catch {
                handleBox.close()
                throw error
            }
        }
        let repository = try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
        if Task.isCancelled {
            await repository.close()
            throw CancellationError()
        }
        return repository
    }

    private nonisolated static func openRawConnection(mode: Mode) throws -> ConnectionBox {
        var handle: OpaquePointer?
        let path: String
        switch mode {
        case .memoryOnly:
            path = ":memory:"
        case .persistent(let databaseURL):
            guard databaseURL.isFileURL else {
                throw SQLiteRepositoryError.openFailed(SQLITE_MISUSE, "Database URL must be a file URL")
            }
            let dir = databaseURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            guard let resolvedDirectory = realpath(dir.path, nil) else {
                throw SQLiteRepositoryError.openFailed(SQLITE_CANTOPEN, "Unable to resolve database directory")
            }
            defer { free(resolvedDirectory) }
            let resolvedPath = String(cString: resolvedDirectory) + "/" + databaseURL.lastPathComponent
            var databaseInfo = stat()
            if lstat(resolvedPath, &databaseInfo) == 0 {
                guard (databaseInfo.st_mode & mode_t(S_IFMT)) != mode_t(S_IFLNK) else {
                    throw SQLiteRepositoryError.openFailed(SQLITE_CANTOPEN, "Database path must not be a symbolic link")
                }
            } else if errno != ENOENT {
                throw SQLiteRepositoryError.openFailed(SQLITE_CANTOPEN, "Unable to inspect database path")
            }
            path = resolvedPath
        }

        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX | SQLITE_OPEN_NOFOLLOW
        let status = sqlite3_open_v2(path, &handle, flags, nil)
        guard status == SQLITE_OK, let handle else {
            let msg = handle.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "sqlite3_open_v2 failed"
            if let handle { sqlite3_close_v2(handle) }
            throw SQLiteRepositoryError.openFailed(status, msg)
        }
        return ConnectionBox(pointer: handle)
    }

    private nonisolated static func configureAndCreateSchema(on box: ConnectionBox, persistent: Bool) throws {
        try box.withPointer { db in
            guard let db else { throw SQLiteRepositoryError.closed }
            try Self.configurePragmas(on: db, persistent: persistent)
            try Self.createSchema(on: db)
        }
    }

    private nonisolated static func migrateSchemaChecked(
        on box: ConnectionBox,
        beforeCommit: (@Sendable () throws -> Void)? = nil
    ) throws {
        try box.withPointer { db in
            guard let db else { throw SQLiteRepositoryError.closed }
            try Self.migrateSchemaIfNeeded(on: db, beforeCommit: beforeCommit)
        }
    }

    /// Creates an in-memory repository without force-unwrapping; if SQLite `:memory:` open fails under extreme
    /// resource exhaustion, returns a safely closed in-memory repository that surfaces `SQLiteRepositoryError.closed`.
    public static func makeMemoryFallback(
        blobStore: ManagedBlobStore = ManagedBlobStore(memoryOnlyWithMaxPayloadBytes: Int(UserSettings.defaultManagedBlobSoftLimitBytes))
    ) -> SQLiteAssetRepository {
        if let repo = try? SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore) {
            return repo
        }
        return SQLiteAssetRepository(closedMemoryFallback: blobStore)
    }

    func setWriteGateForTesting(_ hook: (@Sendable () async -> Void)?) {
        writeGateHookForTesting = hook
    }

    func setOnMergeMigrationAttemptForTesting(_ hook: (@Sendable (Int) async throws -> Void)?) {
        onMergeMigrationAttempt = hook
    }

    private func withTrackedWrite<T>(_ operation: () async throws -> T) async rethrows -> T {
        inFlightWriteCount += 1
        defer {
            inFlightWriteCount -= 1
            if inFlightWriteCount == 0 && !writeDrainWaiters.isEmpty {
                let waiters = writeDrainWaiters
                writeDrainWaiters.removeAll()
                for waiter in waiters {
                    waiter.resume()
                }
            }
        }
        if inFlightWriteCount == 1, let hook = writeGateHookForTesting {
            await hook()
        }
        return try await operation()
    }

    /// Deterministically awaits completion of all in-flight mutating operations and compaction on this repository.
    public func drainInFlightWrites() async {
        while inFlightWriteCount > 0 || isCompacting {
            if inFlightWriteCount > 0 {
                await withCheckedContinuation { continuation in
                    writeDrainWaiters.append(continuation)
                }
            } else if isCompacting {
                await withCheckedContinuation { continuation in
                    compactionWaiters.append(continuation)
                }
            }
        }
    }

    public func close() async {
        await drainInFlightWrites()
        connection.close()
    }

    public func storeManagedBlob(id: UUID, data: Data, fileExtension: String) async throws -> String {
        try await withTrackedWrite {
            try await blobStore.writeBlob(id: id, data: data, fileExtension: fileExtension)
        }
    }

    public func readManagedBlob(id: UUID, fileExtension: String) async throws -> Data {
        try await blobStore.readBlob(id: id, fileExtension: fileExtension)
    }

    /// Returns a POSIX-verified on-disk URL for a persistent managed blob (always `nil` in `.memoryOnly` mode).
    public func managedBlobURL(id: UUID, fileExtension: String) async -> URL? {
        await blobStore.existingBlobURL(id: id, fileExtension: fileExtension)
    }

    @discardableResult
    public func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset {
        try await upsert(asset, title: asset.defaultDisplayTitle, searchText: asset.defaultSearchableText)
    }

    @discardableResult
    public func upsert(
        _ asset: WeaveAsset,
        title: String,
        searchText: String
    ) async throws -> WeaveAsset {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stored = try upsertInTransaction(asset, title: title, searchText: searchText, on: db)
                try execute("COMMIT;", on: db)
                return stored
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    /// Publishes staged assets and their managed payloads in one SQLite transaction.
    /// No existing row or payload is removed if preparing or publishing the batch fails.
    public func publishManagedAssets(_ drafts: [ManagedAssetDraft]) async throws -> [WeaveAsset] {
        guard !drafts.isEmpty else { return [] }
        return try await withTrackedWrite {
            managedPublishesInFlight += 1
            defer { managedPublishesInFlight -= 1 }
            if let blobReconciliation {
                _ = try await blobReconciliation.value
            }
            let ownership = drafts.contains { $0.asset.payloadLocation.ownedBlobID != nil }
                ? try await blobStore.acquireOwnershipLease()
                : nil
            defer { ownership?.release() }

            var stagedBlobs: [UUID: String] = [:]
            let stored: [WeaveAsset]
            do {
                for draft in drafts {
                    try Task.checkCancellation()
                    if case .managedBlob(let id, let ext) = draft.asset.payloadLocation {
                        guard let bytes = draft.blobData else {
                            throw SQLiteRepositoryError.corruptRecord("Missing managed payload")
                        }
                        _ = try await storeManagedBlob(id: id, data: bytes, fileExtension: ext)
                        stagedBlobs[id] = ext
                    }
                }
                try Task.checkCancellation()
                let db = try await openHandle()
                try execute("BEGIN IMMEDIATE;", on: db)
                do {
                    stored = try drafts.map {
                        try upsertInTransaction($0.asset, title: $0.title, searchText: $0.searchText, on: db)
                    }
                    try execute("COMMIT;", on: db)
                } catch {
                    try? execute("ROLLBACK;", on: db)
                    throw error
                }
            } catch {
                await discardStagedBlobs(stagedBlobs)
                throw error
            }
            for asset in stored {
                if case .managedBlob(let id, _) = asset.payloadLocation {
                    stagedBlobs.removeValue(forKey: id)
                }
            }
            await discardStagedBlobs(stagedBlobs)
            return stored
        }
    }

    /// Exports rows matching `scopes` (or all rows if `scopes == nil`) along with owned managed blob payloads.
    /// External file references are preserved purely by bookmark/path metadata and never opened or mutated.
    public func exportMigrationRecords(matchingScopes scopes: Set<RetentionScope>? = nil) async throws -> [MigrationRecord] {
        struct RawRow {
            let asset: WeaveAsset
            let title: String
            let searchText: String
            let captureProjectJSON: String?
            let originalBlobID: UUID?
            let originalBlobExtension: String?
        }

        let db = try await openHandle()
        let sql = """
            SELECT id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, board_ids_json,
                   title, search_text, capture_project_json, original_blob_id, original_blob_ext
            FROM assets
            ORDER BY created_at ASC, updated_at ASC, id ASC;
            """
        var rows: [RawRow] = []
        do {
            let stmt = try prepare(sql, on: db)
            defer { sqlite3_finalize(stmt) }
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_ROW {
                    var asset = try Self.decodeAsset(from: stmt)
                    if let scopes {
                        let filtered = asset.scopes.intersection(scopes)
                        guard !filtered.isEmpty else { continue }
                        asset.scopes = filtered
                    }
                    let title = Self.columnText(at: 21, in: stmt) ?? asset.defaultDisplayTitle
                    let searchText = Self.columnText(at: 22, in: stmt) ?? asset.defaultSearchableText
                    let projectJSON = Self.columnText(at: 23, in: stmt)
                    let origBlobID = Self.columnText(at: 24, in: stmt).flatMap(UUID.init(uuidString:))
                    let origBlobExt = Self.columnText(at: 25, in: stmt)
                    rows.append(RawRow(
                        asset: asset,
                        title: title,
                        searchText: searchText,
                        captureProjectJSON: projectJSON,
                        originalBlobID: origBlobID,
                        originalBlobExtension: origBlobExt
                    ))
                } else if rc == SQLITE_DONE {
                    break
                } else {
                    throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
                }
            }
        }

        var records: [MigrationRecord] = []
        records.reserveCapacity(rows.count)
        for row in rows {
            try Task.checkCancellation()
            var blobData: Data? = nil
            var originalBlobData: Data? = nil
            var originalBlobExt = row.originalBlobExtension
            if case .managedBlob(let blobID, let ext) = row.asset.payloadLocation {
                guard let loaded = try? await blobStore.readBlob(id: blobID, fileExtension: ext) else {
                    continue
                }
                blobData = loaded
                if let origID = row.originalBlobID, origID != blobID {
                    let resolvedOrigExt = ManagedBlobStore.sanitizeExtension(row.originalBlobExtension ?? ext)
                    if let origLoaded = try? await blobStore.readBlob(id: origID, fileExtension: resolvedOrigExt) {
                        originalBlobData = origLoaded
                        originalBlobExt = resolvedOrigExt
                    }
                }
            }
            records.append(MigrationRecord(
                asset: row.asset,
                title: row.title,
                searchText: row.searchText,
                blobData: blobData,
                originalBlobData: originalBlobData,
                originalBlobExtension: originalBlobExt,
                captureProjectJSON: row.captureProjectJSON
            ))
        }
        return records
    }

    /// Atomically merges early in-memory records into this repository with fingerprint deduplication,
    /// scope unioning, and owned managed blob migration without ever touching external user files.
    @discardableResult
    public func mergeMigrationRecords(
        _ records: [MigrationRecord],
        overrideMutableFieldsForIDs: Set<UUID> = []
    ) async throws -> Int {
        guard !records.isEmpty else { return 0 }
        return try await withTrackedWrite {
            mergeAttemptCount += 1
            if let hook = onMergeMigrationAttempt {
                try await hook(mergeAttemptCount)
            }
            managedPublishesInFlight += 1
            defer { managedPublishesInFlight -= 1 }
            if let blobReconciliation {
                _ = try await blobReconciliation.value
            }
            let hasManagedBlobs = records.contains { record in
                record.asset.payloadLocation.ownedBlobID != nil || record.originalBlobData != nil
            }
            let ownership = hasManagedBlobs ? try await blobStore.acquireOwnershipLease() : nil
            defer { ownership?.release() }

            struct PreparedMerge {
                let asset: WeaveAsset
                let title: String
                let searchText: String
                let newPrimaryBlob: (id: UUID, ext: String)?
                let newOriginalBlob: (id: UUID, ext: String)?
                let captureProjectJSON: String?
            }

            var stagedBlobs: [UUID: String] = [:]
            var postCommitBlobsToDelete: [UUID: String] = [:]
            var prepared: [PreparedMerge] = []
            prepared.reserveCapacity(records.count)
            var mergedCount = 0

            do {
                for record in records {
                    try Task.checkCancellation()
                    var asset = record.asset
                    var primaryBlob: (id: UUID, ext: String)? = nil
                    var originalBlob: (id: UUID, ext: String)? = nil

                    if case .managedBlob(_, let ext) = asset.payloadLocation {
                        guard let bytes = record.blobData else {
                            throw SQLiteRepositoryError.corruptRecord("Missing managed payload during migration")
                        }
                        let sanitizedExt = ManagedBlobStore.sanitizeExtension(ext)
                        let newBlobID = UUID()
                        _ = try await storeManagedBlob(id: newBlobID, data: bytes, fileExtension: sanitizedExt)
                        stagedBlobs[newBlobID] = sanitizedExt
                        asset.payloadLocation = .managedBlob(blobID: newBlobID, fileExtension: sanitizedExt)
                        primaryBlob = (newBlobID, sanitizedExt)
                    }

                    if let origBytes = record.originalBlobData {
                        let fallbackExt: String = {
                            if case .managedBlob(_, let ext) = asset.payloadLocation { return ext }
                            return "png"
                        }()
                        let origExt = ManagedBlobStore.sanitizeExtension(record.originalBlobExtension ?? fallbackExt)
                        let newOrigID = UUID()
                        _ = try await storeManagedBlob(id: newOrigID, data: origBytes, fileExtension: origExt)
                        stagedBlobs[newOrigID] = origExt
                        originalBlob = (newOrigID, origExt)
                    }

                    prepared.append(PreparedMerge(
                        asset: asset,
                        title: record.title,
                        searchText: record.searchText,
                        newPrimaryBlob: primaryBlob,
                        newOriginalBlob: originalBlob,
                        captureProjectJSON: record.captureProjectJSON
                    ))
                }

                try Task.checkCancellation()
                let db = try await openHandle()
                try execute("BEGIN IMMEDIATE;", on: db)
                do {
                    for item in prepared {
                        let existingBeforeUpsert = try fetchByFingerprint(item.asset.contentFingerprint, on: db)
                            ?? (try fetchByID(item.asset.id, on: db))
                        let existingProjectBeforeUpsert = try existingBeforeUpsert.flatMap {
                            try fetchCaptureProjectRow(id: $0.id, on: db)
                        }
                        let previousPrimaryBlob: (UUID, String)? = {
                            if case .managedBlob(let oldID, let oldExt) = existingBeforeUpsert?.payloadLocation {
                                return (oldID, oldExt)
                            }
                            return nil
                        }()

                        let stored = try upsertInTransaction(
                            item.asset,
                            title: item.title,
                            searchText: item.searchText,
                            overrideMutableFields: overrideMutableFieldsForIDs.contains(item.asset.id),
                            on: db
                        )
                        mergedCount += 1

                        if let primary = item.newPrimaryBlob,
                           stored.payloadLocation.ownedBlobID == primary.id {
                            stagedBlobs.removeValue(forKey: primary.id)
                        }
                        if let (prevID, prevExt) = previousPrimaryBlob,
                           stored.payloadLocation.ownedBlobID != prevID,
                           prevID != existingProjectBeforeUpsert?.originalBlobID {
                            postCommitBlobsToDelete[prevID] = prevExt
                        }

                        let cleanedIncomingJSON = item.captureProjectJSON?.trimmingCharacters(in: .whitespacesAndNewlines)
                        let normalizedIncomingJSON = (cleanedIncomingJSON?.isEmpty == false) ? cleanedIncomingJSON : nil
                        let incomingHasEdits = normalizedIncomingJSON != nil
                        let existingHasEdits = existingProjectBeforeUpsert?.hasNonDestructiveEdits ?? false
                        let incomingIsNewer = item.asset.updatedAt > (existingBeforeUpsert?.updatedAt ?? .distantPast)
                        let shouldReplaceWithIncomingEdits = incomingHasEdits && (!existingHasEdits || incomingIsNewer)
                        let shouldRevertExistingEdits = !incomingHasEdits
                            && overrideMutableFieldsForIDs.contains(item.asset.id)
                            && existingHasEdits
                            && incomingIsNewer
                            && existingBeforeUpsert?.id == item.asset.id

                        if shouldRevertExistingEdits, let existingProject = existingProjectBeforeUpsert {
                            let targetBlobID = item.newPrimaryBlob?.id ?? existingProject.originalBlobID
                            let targetBlobExt = item.newPrimaryBlob?.ext ?? existingProject.originalBlobExtension
                            let stmt = try prepare(
                                """
                                UPDATE assets
                                SET blob_id = ?,
                                    blob_ext = ?,
                                    byte_count = ?,
                                    capture_project_json = NULL
                                WHERE id = ?;
                                """,
                                on: db
                            )
                            defer { sqlite3_finalize(stmt) }
                            bindText(targetBlobID.uuidString, at: 1, in: stmt)
                            bindText(targetBlobExt, at: 2, in: stmt)
                            bindInt64(item.asset.byteCount, at: 3, in: stmt)
                            bindText(stored.id.uuidString, at: 4, in: stmt)
                            try stepDone(stmt, on: db)
                            if let primary = item.newPrimaryBlob, targetBlobID == primary.id {
                                stagedBlobs.removeValue(forKey: primary.id)
                            }
                            if existingProject.currentBlobID != existingProject.originalBlobID,
                               existingProject.currentBlobID != targetBlobID {
                                postCommitBlobsToDelete[existingProject.currentBlobID] = existingProject.currentBlobExtension
                            }
                        } else if normalizedIncomingJSON != nil || item.newOriginalBlob != nil {
                            let existingHasOriginalColumn: Bool = try {
                                let checkStmt = try prepare("SELECT original_blob_id FROM assets WHERE id = ? LIMIT 1;", on: db)
                                defer { sqlite3_finalize(checkStmt) }
                                bindText(stored.id.uuidString, at: 1, in: checkStmt)
                                if sqlite3_step(checkStmt) == SQLITE_ROW {
                                    return Self.columnText(at: 0, in: checkStmt) != nil
                                }
                                return false
                            }()

                            if shouldReplaceWithIncomingEdits,
                               let primary = item.newPrimaryBlob,
                               stored.payloadLocation.ownedBlobID != primary.id {
                                let resolvedOrigID: UUID? = existingHasOriginalColumn
                                    ? nil
                                    : (existingHasEdits
                                        ? (item.newOriginalBlob?.id ?? primary.id)
                                        : (existingProjectBeforeUpsert?.currentBlobID ?? item.newOriginalBlob?.id ?? primary.id))
                                let resolvedOrigExt: String? = existingHasOriginalColumn
                                    ? nil
                                    : (existingHasEdits
                                        ? (item.newOriginalBlob?.ext ?? primary.ext)
                                        : (existingProjectBeforeUpsert?.currentBlobExtension ?? item.newOriginalBlob?.ext ?? primary.ext))
                                let stmt = try prepare(
                                    """
                                    UPDATE assets
                                    SET blob_id = ?,
                                        blob_ext = ?,
                                        byte_count = ?,
                                        original_blob_id = COALESCE(original_blob_id, ?),
                                        original_blob_ext = COALESCE(original_blob_ext, ?),
                                        capture_project_json = ?
                                    WHERE id = ?;
                                    """,
                                    on: db
                                )
                                defer { sqlite3_finalize(stmt) }
                                bindText(primary.id.uuidString, at: 1, in: stmt)
                                bindText(primary.ext, at: 2, in: stmt)
                                bindInt64(item.asset.byteCount, at: 3, in: stmt)
                                bindOptionalText(resolvedOrigID?.uuidString, at: 4, in: stmt)
                                bindOptionalText(resolvedOrigExt, at: 5, in: stmt)
                                bindOptionalText(normalizedIncomingJSON, at: 6, in: stmt)
                                bindText(stored.id.uuidString, at: 7, in: stmt)
                                try stepDone(stmt, on: db)
                                stagedBlobs.removeValue(forKey: primary.id)
                                if let newOrig = item.newOriginalBlob, resolvedOrigID == newOrig.id {
                                    stagedBlobs.removeValue(forKey: newOrig.id)
                                }
                                if let prior = existingProjectBeforeUpsert,
                                   prior.currentBlobID != prior.originalBlobID,
                                   prior.currentBlobID != resolvedOrigID {
                                    postCommitBlobsToDelete[prior.currentBlobID] = prior.currentBlobExtension
                                }
                            } else if existingProjectBeforeUpsert == nil || !existingHasEdits || shouldReplaceWithIncomingEdits {
                                let resolvedOrigID: UUID? = existingHasOriginalColumn
                                    ? nil
                                    : (item.newOriginalBlob?.id ?? stored.payloadLocation.ownedBlobID)
                                let resolvedOrigExt: String? = existingHasOriginalColumn
                                    ? nil
                                    : (item.newOriginalBlob?.ext ?? {
                                        if case .managedBlob(_, let ext) = stored.payloadLocation { return ext }
                                        return nil
                                    }())
                                let stmt = try prepare(
                                    """
                                    UPDATE assets
                                    SET original_blob_id = COALESCE(original_blob_id, ?),
                                        original_blob_ext = COALESCE(original_blob_ext, ?),
                                        capture_project_json = ?
                                    WHERE id = ?;
                                    """,
                                    on: db
                                )
                                defer { sqlite3_finalize(stmt) }
                                bindOptionalText(resolvedOrigID?.uuidString, at: 1, in: stmt)
                                bindOptionalText(resolvedOrigExt, at: 2, in: stmt)
                                if shouldReplaceWithIncomingEdits {
                                    bindOptionalText(normalizedIncomingJSON, at: 3, in: stmt)
                                } else {
                                    bindOptionalText(existingProjectBeforeUpsert?.projectJSON ?? normalizedIncomingJSON, at: 3, in: stmt)
                                }
                                bindText(stored.id.uuidString, at: 4, in: stmt)
                                try stepDone(stmt, on: db)
                                if let newOrig = item.newOriginalBlob, resolvedOrigID == newOrig.id {
                                    stagedBlobs.removeValue(forKey: newOrig.id)
                                }
                                if shouldReplaceWithIncomingEdits,
                                   let prior = existingProjectBeforeUpsert,
                                   prior.currentBlobID != prior.originalBlobID,
                                   prior.currentBlobID != stored.payloadLocation.ownedBlobID {
                                    postCommitBlobsToDelete[prior.currentBlobID] = prior.currentBlobExtension
                                }
                            }
                        }
                    }
                    try execute("COMMIT;", on: db)
                } catch {
                    try? execute("ROLLBACK;", on: db)
                    throw error
                }
            } catch {
                await discardStagedBlobs(stagedBlobs)
                throw error
            }

            await discardStagedBlobs(stagedBlobs)
            await discardStagedBlobs(postCommitBlobsToDelete)
            return mergedCount
        }
    }

    private func discardStagedBlobs(_ blobs: [UUID: String]) async {
        for (id, ext) in blobs {
            do {
                try await blobStore.deleteBlob(id: id, fileExtension: ext)
            } catch {
                // The next orphan reconciliation can retry; never log the payload or its path.
                Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                    .error("Could not clean a staged managed payload")
            }
        }
    }

    private func upsertInTransaction(
        _ asset: WeaveAsset,
        title: String,
        searchText: String,
        overrideMutableFields: Bool = false,
        on db: OpaquePointer
    ) throws -> WeaveAsset {
        if let existing = try fetchByFingerprint(asset.contentFingerprint, on: db) {
            let storedTitle = try fetchStoredTitle(id: existing.id, on: db)
            var merged = existing
            merged.scopes.formUnion(asset.scopes)
            merged.updatedAt = max(existing.updatedAt, asset.updatedAt)
            if overrideMutableFields && existing.id == asset.id {
                merged.isPinned = asset.isPinned
                merged.customAlias = asset.customAlias
                merged.tags = WeaveAsset.normalizedTags(asset.tags)
                merged.boardIDs = WeaveAsset.normalizedBoardIDs(asset.boardIDs)
                merged.detectedQRPayloads = WeaveAsset.normalizedQRPayloads(asset.detectedQRPayloads)
                merged.plainText = asset.plainText
            } else {
                merged.isPinned = merged.isPinned || asset.isPinned
                if let incomingPlain = asset.plainText, !incomingPlain.isEmpty {
                    merged.plainText = incomingPlain
                }
                if let incomingAlias = asset.customAlias, !incomingAlias.isEmpty {
                    merged.customAlias = incomingAlias
                }
                if !asset.tags.isEmpty {
                    merged.tags = WeaveAsset.normalizedTags(merged.tags + asset.tags)
                }
                if !asset.detectedQRPayloads.isEmpty {
                    merged.detectedQRPayloads = WeaveAsset.normalizedQRPayloads(merged.detectedQRPayloads + asset.detectedQRPayloads)
                }
                if !asset.boardIDs.isEmpty {
                    merged.boardIDs = WeaveAsset.normalizedBoardIDs(merged.boardIDs + asset.boardIDs)
                }
            }
            if asset.sourceBundleID != nil { merged.sourceBundleID = asset.sourceBundleID }
            if !asset.bundledFilePaths.isEmpty {
                merged.bundledFilePaths = asset.bundledFilePaths
            }
            let mergedMask = Self.encodeScopes(merged.scopes)
            let persistedInlineText: String? = {
                switch merged.payloadLocation {
                case .inlineText(let text): return text
                case .managedBlob: return merged.plainText
                case .externalReference: return nil
                }
            }()
            let preservedTitle = Self.preservedDescriptiveTitle(storedTitle: storedTitle, asset: existing)
                ?? Self.preservedDescriptiveTitle(storedTitle: title, asset: merged)
            let (effectiveTitle, effectiveSearchText) = Self.indexedFields(
                for: merged,
                fallbackTitle: preservedTitle ?? title,
                supplementalSearchText: [preservedTitle, searchText].compactMap { $0 }.joined(separator: "\n")
            )
            let smartGroupMask = AssetSmartGroupMask.compute(for: merged)
            let pinyinSearch = Self.computePinyinSearch(title: effectiveTitle, searchText: effectiveSearchText)

            let updateSQL = """
                UPDATE assets
                SET scopes_mask = ?, source_bundle_id = ?, is_pinned = ?, updated_at = ?, title = ?, search_text = ?, inline_text = ?, custom_alias = ?, tags_json = ?, bundled_file_paths_json = ?, qr_payloads_json = ?, smart_group_mask = ?, pinyin_search = ?, board_ids_json = ?
                WHERE id = ?;
                """
            let stmt = try prepare(updateSQL, on: db)
            defer { sqlite3_finalize(stmt) }
            bindInt64(Int64(mergedMask), at: 1, in: stmt)
            bindOptionalText(merged.sourceBundleID, at: 2, in: stmt)
            bindInt64(merged.isPinned ? 1 : 0, at: 3, in: stmt)
            bindDouble(merged.updatedAt.timeIntervalSince1970, at: 4, in: stmt)
            bindText(effectiveTitle, at: 5, in: stmt)
            bindText(effectiveSearchText, at: 6, in: stmt)
            bindOptionalText(persistedInlineText, at: 7, in: stmt)
            bindOptionalText(merged.customAlias, at: 8, in: stmt)
            bindOptionalText(Self.encodeTagsJSON(merged.tags), at: 9, in: stmt)
            bindOptionalText(Self.encodeStringListJSON(merged.bundledFilePaths), at: 10, in: stmt)
            bindOptionalText(Self.encodeStringListJSON(merged.detectedQRPayloads), at: 11, in: stmt)
            bindInt64(Int64(smartGroupMask), at: 12, in: stmt)
            bindOptionalText(pinyinSearch, at: 13, in: stmt)
            bindOptionalText(Self.encodeUUIDListJSON(merged.boardIDs), at: 14, in: stmt)
            bindText(merged.id.uuidString, at: 15, in: stmt)
            try stepDone(stmt, on: db)

            try upsertFTSEntry(id: merged.id, title: effectiveTitle, searchText: effectiveSearchText, pinyinSearch: pinyinSearch, on: db)
            return merged
        }

        if let existingByID = try fetchByID(asset.id, on: db) {
            let incomingIsNewerOrEqual = asset.updatedAt >= existingByID.updatedAt
            var merged = incomingIsNewerOrEqual ? asset : existingByID
            merged.scopes = existingByID.scopes.union(asset.scopes)
            if !incomingIsNewerOrEqual {
                if !overrideMutableFields {
                    merged.isPinned = existingByID.isPinned || asset.isPinned
                    merged.tags = WeaveAsset.normalizedTags(existingByID.tags + asset.tags)
                    merged.detectedQRPayloads = WeaveAsset.normalizedQRPayloads(existingByID.detectedQRPayloads + asset.detectedQRPayloads)
                    merged.boardIDs = WeaveAsset.normalizedBoardIDs(existingByID.boardIDs + asset.boardIDs)
                }
                let mask = Self.encodeScopes(merged.scopes)
                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET scopes_mask = ?, is_pinned = ?, tags_json = ?, qr_payloads_json = ?, board_ids_json = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindInt64(Int64(mask), at: 1, in: stmt)
                bindInt64(merged.isPinned ? 1 : 0, at: 2, in: stmt)
                bindOptionalText(Self.encodeTagsJSON(merged.tags), at: 3, in: stmt)
                bindOptionalText(Self.encodeStringListJSON(merged.detectedQRPayloads), at: 4, in: stmt)
                bindOptionalText(Self.encodeUUIDListJSON(merged.boardIDs), at: 5, in: stmt)
                bindText(merged.id.uuidString, at: 6, in: stmt)
                try stepDone(stmt, on: db)
                return merged
            }

            if !overrideMutableFields {
                merged.isPinned = existingByID.isPinned || asset.isPinned
                merged.tags = WeaveAsset.normalizedTags(existingByID.tags + asset.tags)
                merged.detectedQRPayloads = WeaveAsset.normalizedQRPayloads(existingByID.detectedQRPayloads + asset.detectedQRPayloads)
                merged.boardIDs = WeaveAsset.normalizedBoardIDs(existingByID.boardIDs + asset.boardIDs)
                if merged.customAlias == nil { merged.customAlias = existingByID.customAlias }
            }
            let (effectiveTitle, effectiveSearchText) = Self.indexedFields(for: merged, fallbackTitle: title, supplementalSearchText: searchText)
            let smartGroupMask = AssetSmartGroupMask.compute(for: merged)
            let pinyinSearch = Self.computePinyinSearch(title: effectiveTitle, searchText: effectiveSearchText)
            let updateSQL = """
                UPDATE assets
                SET kind = ?, scopes_mask = ?, storage_kind = ?, inline_text = ?, blob_id = ?, blob_ext = ?,
                    bookmark_data = ?, last_known_path = ?, title = ?, search_text = ?, content_fingerprint = ?,
                    source_bundle_id = ?, is_pinned = ?, source_availability = ?, byte_count = ?, updated_at = ?,
                    custom_alias = ?, tags_json = ?, bundled_file_paths_json = ?, qr_payloads_json = ?,
                    smart_group_mask = ?, pinyin_search = ?, board_ids_json = ?
                WHERE id = ?;
                """
            let stmt = try prepare(updateSQL, on: db)
            defer { sqlite3_finalize(stmt) }
            bindText(merged.kind.rawValue, at: 1, in: stmt)
            bindInt64(Int64(Self.encodeScopes(merged.scopes)), at: 2, in: stmt)
            switch merged.payloadLocation {
            case .inlineText(let text):
                bindText("inline", at: 3, in: stmt)
                bindText(text, at: 4, in: stmt)
                sqlite3_bind_null(stmt, 5)
                sqlite3_bind_null(stmt, 6)
                sqlite3_bind_null(stmt, 7)
                sqlite3_bind_null(stmt, 8)
            case .managedBlob(let blobID, let ext):
                bindText("blob", at: 3, in: stmt)
                bindOptionalText(merged.plainText, at: 4, in: stmt)
                bindText(blobID.uuidString, at: 5, in: stmt)
                bindText(ext, at: 6, in: stmt)
                sqlite3_bind_null(stmt, 7)
                sqlite3_bind_null(stmt, 8)
            case .externalReference(let bookmark, let lastPath):
                bindText("external", at: 3, in: stmt)
                sqlite3_bind_null(stmt, 4)
                sqlite3_bind_null(stmt, 5)
                sqlite3_bind_null(stmt, 6)
                bindBlob(bookmark, at: 7, in: stmt)
                bindText(lastPath, at: 8, in: stmt)
            }
            bindText(effectiveTitle, at: 9, in: stmt)
            bindText(effectiveSearchText, at: 10, in: stmt)
            bindText(merged.contentFingerprint, at: 11, in: stmt)
            bindOptionalText(merged.sourceBundleID, at: 12, in: stmt)
            bindInt64(merged.isPinned ? 1 : 0, at: 13, in: stmt)
            bindText(merged.sourceAvailability.rawValue, at: 14, in: stmt)
            bindInt64(merged.byteCount, at: 15, in: stmt)
            bindDouble(merged.updatedAt.timeIntervalSince1970, at: 16, in: stmt)
            bindOptionalText(merged.customAlias, at: 17, in: stmt)
            bindOptionalText(Self.encodeTagsJSON(merged.tags), at: 18, in: stmt)
            bindOptionalText(Self.encodeStringListJSON(merged.bundledFilePaths), at: 19, in: stmt)
            bindOptionalText(Self.encodeStringListJSON(merged.detectedQRPayloads), at: 20, in: stmt)
            bindInt64(Int64(smartGroupMask), at: 21, in: stmt)
            bindOptionalText(pinyinSearch, at: 22, in: stmt)
            bindOptionalText(Self.encodeUUIDListJSON(merged.boardIDs), at: 23, in: stmt)
            bindText(merged.id.uuidString, at: 24, in: stmt)
            try stepDone(stmt, on: db)
            try upsertFTSEntry(id: merged.id, title: effectiveTitle, searchText: effectiveSearchText, pinyinSearch: pinyinSearch, on: db)
            return merged
        }

        let smartGroupMask = AssetSmartGroupMask.compute(for: asset)
        let pinyinSearch = Self.computePinyinSearch(title: title, searchText: searchText)

        let insertSQL = """
            INSERT INTO assets (
                id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                bookmark_data, last_known_path, title, search_text, content_fingerprint,
                source_bundle_id, is_pinned, source_availability, byte_count, created_at, updated_at,
                custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, smart_group_mask, pinyin_search, board_ids_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
        let stmt = try prepare(insertSQL, on: db)
        defer { sqlite3_finalize(stmt) }

        bindText(asset.id.uuidString, at: 1, in: stmt)
        bindText(asset.kind.rawValue, at: 2, in: stmt)
        bindInt64(Int64(Self.encodeScopes(asset.scopes)), at: 3, in: stmt)
        switch asset.payloadLocation {
        case .inlineText(let text):
            bindText("inline", at: 4, in: stmt)
            bindText(text, at: 5, in: stmt)
            sqlite3_bind_null(stmt, 6)
            sqlite3_bind_null(stmt, 7)
            sqlite3_bind_null(stmt, 8)
            sqlite3_bind_null(stmt, 9)
        case .managedBlob(let blobID, let ext):
            bindText("blob", at: 4, in: stmt)
            bindOptionalText(asset.plainText, at: 5, in: stmt)
            bindText(blobID.uuidString, at: 6, in: stmt)
            bindText(ext, at: 7, in: stmt)
            sqlite3_bind_null(stmt, 8)
            sqlite3_bind_null(stmt, 9)
        case .externalReference(let bookmark, let lastPath):
            bindText("external", at: 4, in: stmt)
            sqlite3_bind_null(stmt, 5)
            sqlite3_bind_null(stmt, 6)
            sqlite3_bind_null(stmt, 7)
            bindBlob(bookmark, at: 8, in: stmt)
            bindText(lastPath, at: 9, in: stmt)
        }
        bindText(title, at: 10, in: stmt)
        bindText(searchText, at: 11, in: stmt)
        bindText(asset.contentFingerprint, at: 12, in: stmt)
        bindOptionalText(asset.sourceBundleID, at: 13, in: stmt)
        bindInt64(asset.isPinned ? 1 : 0, at: 14, in: stmt)
        bindText(asset.sourceAvailability.rawValue, at: 15, in: stmt)
        bindInt64(asset.byteCount, at: 16, in: stmt)
        bindDouble(asset.createdAt.timeIntervalSince1970, at: 17, in: stmt)
        bindDouble(asset.updatedAt.timeIntervalSince1970, at: 18, in: stmt)
        bindOptionalText(asset.customAlias, at: 19, in: stmt)
        bindOptionalText(Self.encodeTagsJSON(asset.tags), at: 20, in: stmt)
        bindOptionalText(Self.encodeStringListJSON(asset.bundledFilePaths), at: 21, in: stmt)
        bindOptionalText(Self.encodeStringListJSON(asset.detectedQRPayloads), at: 22, in: stmt)
        bindInt64(Int64(smartGroupMask), at: 23, in: stmt)
        bindOptionalText(pinyinSearch, at: 24, in: stmt)
        bindOptionalText(Self.encodeUUIDListJSON(asset.boardIDs), at: 25, in: stmt)
        try stepDone(stmt, on: db)

        try upsertFTSEntry(id: asset.id, title: title, searchText: searchText, pinyinSearch: pinyinSearch, on: db)
        return asset
    }

    public func asset(id: UUID, in scope: RetentionScope? = nil) async throws -> WeaveAsset? {
        let db = try await openHandle()
        guard let asset = try fetchByID(id, on: db),
              scope.map(asset.scopes.contains) ?? true else {
            return nil
        }
        return asset
    }

    public func asset(contentFingerprint: String) async throws -> WeaveAsset? {
        let db = try await openHandle()
        return try fetchByFingerprint(contentFingerprint, on: db)
    }

    public func query(_ filter: AssetQuery) async throws -> [WeaveAsset] {
        try await query(filter, excludingPinned: false)
    }

    func overlayInventory(in scope: RetentionScope, limit: Int) async throws -> [WeaveAsset] {
        let loose = try await query(AssetQuery(scope: scope, limit: limit), excludingPinned: true)
        let pinned = try await query(AssetQuery(scope: scope, pinnedOnly: true, limit: limit), excludingPinned: false)
        return loose + pinned
    }

    private func query(_ filter: AssetQuery, excludingPinned: Bool) async throws -> [WeaveAsset] {
        let db = try await openHandle()
        var clauses: [String] = []
        enum BindValue {
            case text(String)
            case int(Int64)
            case double(Double)
        }
        var bindings: [BindValue] = []

        if let scope = filter.scope {
            let bit = Self.scopeBit(for: scope)
            clauses.append("(a.scopes_mask & ?) != 0")
            bindings.append(.int(Int64(bit)))
        }
        if let kind = filter.kind {
            clauses.append("a.kind = ?")
            bindings.append(.text(kind.rawValue))
        }
        if let sourceBundleID = filter.sourceBundleID, !sourceBundleID.isEmpty {
            clauses.append("a.source_bundle_id = ?")
            bindings.append(.text(sourceBundleID))
        }
        if filter.pinnedOnly {
            clauses.append("a.is_pinned = 1")
        } else if excludingPinned {
            clauses.append("a.is_pinned = 0")
        }
        if let prefix = filter.contentFingerprintPrefix {
            clauses.append("instr(a.content_fingerprint, ?) = 1")
            bindings.append(.text(prefix))
        }
        if let smartBit = filter.smartGroupBit, smartBit != 0 {
            clauses.append("(a.smart_group_mask & ?) != 0")
            bindings.append(.int(Int64(smartBit)))
        }
        if let updatedSince = filter.updatedSince {
            clauses.append("a.updated_at >= ?")
            bindings.append(.double(updatedSince.timeIntervalSince1970))
        }
        if let tag = filter.tag?.trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty {
            clauses.append("a.tags_json IS NOT NULL AND EXISTS (SELECT 1 FROM json_each(a.tags_json) WHERE LOWER(value) = LOWER(?))")
            bindings.append(.text(tag))
        }
        if let boardID = filter.boardID {
            clauses.append("a.board_ids_json IS NOT NULL AND EXISTS (SELECT 1 FROM json_each(a.board_ids_json) WHERE LOWER(value) = LOWER(?))")
            bindings.append(.text(boardID.uuidString))
        }

        let trimmedQuery = filter.searchText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedQuery.isEmpty {
            let escapedLike = "%" + Self.escapeLike(trimmedQuery) + "%"
            if Self.isPureASCIITokenQuery(trimmedQuery),
               let ftsQuery = Self.buildFTSMatchExpression(for: trimmedQuery) {
                clauses.append("a.id IN (SELECT asset_id FROM assets_fts WHERE assets_fts MATCH ?)")
                bindings.append(.text(ftsQuery))
            } else if Self.isPureTokenOrWhitespaceQuery(trimmedQuery),
                      let ftsQuery = Self.buildFTSMatchExpression(for: trimmedQuery) {
                clauses.append(
                    """
                    (a.id IN (SELECT asset_id FROM assets_fts WHERE assets_fts MATCH ?)
                     OR LOWER(a.title) LIKE LOWER(?) ESCAPE '\\'
                     OR LOWER(a.search_text) LIKE LOWER(?) ESCAPE '\\')
                    """
                )
                bindings.append(.text(ftsQuery))
                bindings.append(.text(escapedLike))
                bindings.append(.text(escapedLike))
            } else {
                clauses.append(
                    """
                    (LOWER(a.title) LIKE LOWER(?) ESCAPE '\\'
                     OR LOWER(a.search_text) LIKE LOWER(?) ESCAPE '\\'
                     OR (a.pinyin_search IS NOT NULL AND LOWER(a.pinyin_search) LIKE LOWER(?) ESCAPE '\\')
                     OR (a.source_bundle_id IS NOT NULL AND LOWER(a.source_bundle_id) LIKE LOWER(?) ESCAPE '\\'))
                    """
                )
                bindings.append(.text(escapedLike))
                bindings.append(.text(escapedLike))
                bindings.append(.text(escapedLike))
                bindings.append(.text(escapedLike))
            }
        }

        let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        let limitClause = filter.limit.map { _ in "LIMIT ?" } ?? ""
        let sql = """
            SELECT a.id, a.kind, a.scopes_mask, a.storage_kind, a.inline_text, a.blob_id, a.blob_ext,
                   a.bookmark_data, a.last_known_path, a.content_fingerprint, a.source_bundle_id,
                   a.is_pinned, a.source_availability, a.byte_count, a.created_at, a.updated_at,
                   a.custom_alias, a.tags_json, a.bundled_file_paths_json, a.qr_payloads_json, a.board_ids_json
            FROM assets a
            \(whereClause)
            ORDER BY a.is_pinned DESC, a.updated_at DESC, a.id
            \(limitClause);
            """

        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }

        var paramIndex: Int32 = 1
        for value in bindings {
            switch value {
            case .text(let s): bindText(s, at: paramIndex, in: stmt)
            case .int(let n): bindInt64(n, at: paramIndex, in: stmt)
            case .double(let d): bindDouble(d, at: paramIndex, in: stmt)
            }
            paramIndex += 1
        }
        if let limit = filter.limit {
            bindInt64(Int64(max(0, limit)), at: paramIndex, in: stmt)
        }

        var results: [WeaveAsset] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                results.append(try Self.decodeAsset(from: stmt))
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return results
    }

    /// Updates `updated_at` on an existing asset to bump it to the top of recency (`CLP-P0-03`).
    @discardableResult
    public func touchUpdatedAt(id: UUID, now: Date = Date()) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare("UPDATE assets SET updated_at = ? WHERE id = ?;", on: db)
                defer { sqlite3_finalize(stmt) }
                bindDouble(now.timeIntervalSince1970, at: 1, in: stmt)
                bindText(id.uuidString, at: 2, in: stmt)
                try stepDone(stmt, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    public func setPinned(id: UUID, pinned: Bool) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare("UPDATE assets SET is_pinned = ? WHERE id = ?;", on: db)
                defer { sqlite3_finalize(stmt) }
                bindInt64(pinned ? 1 : 0, at: 1, in: stmt)
                bindText(id.uuidString, at: 2, in: stmt)
                try stepDone(stmt, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    public func promoteToDesk(id: UUID) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let deskBit = Int64(Self.scopeBit(for: .deskResident))
                let stmt = try prepare(
                    "UPDATE assets SET scopes_mask = (scopes_mask | ?), updated_at = ? WHERE id = ?;",
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindInt64(deskBit, at: 1, in: stmt)
                bindDouble(Date().timeIntervalSince1970, at: 2, in: stmt)
                bindText(id.uuidString, at: 3, in: stmt)
                try stepDone(stmt, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    /// Updates only `source_availability` on an existing asset (e.g. marking missing external files cleanly).
    @discardableResult
    public func updateSourceAvailability(id: UUID, availability: SourceAvailability) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare(
                    "UPDATE assets SET source_availability = ?, updated_at = ? WHERE id = ?;",
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindText(availability.rawValue, at: 1, in: stmt)
                bindDouble(Date().timeIntervalSince1970, at: 2, in: stmt)
                bindText(id.uuidString, at: 3, in: stmt)
                try stepDone(stmt, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    /// Rebinds a relocated external file bookmark and last-known path while preserving the asset ID and Desk scopes.
    @discardableResult
    public func updateExternalReference(
        id: UUID,
        bookmarkData: Data,
        lastKnownPath: String,
        availability: SourceAvailability = .available
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                guard var existing = try fetchByID(id, on: db) else {
                    try execute("COMMIT;", on: db)
                    return nil
                }
                existing.payloadLocation = .externalReference(bookmarkData: bookmarkData, lastKnownPath: lastKnownPath)
                existing.plainText = nil
                existing.sourceAvailability = availability
                let (title, searchText) = Self.indexedFields(for: existing)
                let smartGroupMask = AssetSmartGroupMask.compute(for: existing)
                let pinyinSearch = Self.computePinyinSearch(title: title, searchText: searchText)
                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET storage_kind = 'external',
                        inline_text = NULL,
                        blob_id = NULL,
                        blob_ext = NULL,
                        bookmark_data = ?,
                        last_known_path = ?,
                        title = ?,
                        search_text = ?,
                        smart_group_mask = ?,
                        pinyin_search = ?,
                        source_availability = ?,
                        updated_at = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindBlob(bookmarkData, at: 1, in: stmt)
                bindText(lastKnownPath, at: 2, in: stmt)
                bindText(title, at: 3, in: stmt)
                bindText(searchText, at: 4, in: stmt)
                bindInt64(Int64(smartGroupMask), at: 5, in: stmt)
                bindOptionalText(pinyinSearch, at: 6, in: stmt)
                bindText(availability.rawValue, at: 7, in: stmt)
                bindDouble(Date().timeIntervalSince1970, at: 8, in: stmt)
                bindText(id.uuidString, at: 9, in: stmt)
                try stepDone(stmt, on: db)
                try upsertFTSEntry(id: id, title: title, searchText: searchText, pinyinSearch: pinyinSearch, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    public func remove(ids: Set<UUID>) async throws {
        _ = try await removeAssets(ids: ids, from: nil)
    }

    /// Removes one ownership scope and returns the assets that had no other scope left.
    public func remove(ids: Set<UUID>, from scope: RetentionScope) async throws -> [WeaveAsset] {
        try await removeAssets(ids: ids, from: scope)
    }

    private func removeAssets(
        ids: Set<UUID>,
        from scope: RetentionScope?,
        matching shouldRemove: (WeaveAsset) -> Bool = { _ in true }
    ) async throws -> [WeaveAsset] {
        guard !ids.isEmpty else { return [] }
        return try await withTrackedWrite {
            let db = try await openHandle()
            var deleted: [WeaveAsset] = []
            var deletedOriginalBlobs: [(UUID, String)] = []

            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                for id in ids {
                    guard let asset = try fetchByID(id, on: db), shouldRemove(asset) else { continue }
                    if let scope {
                        guard asset.scopes.contains(scope) else { continue }
                        let remainingScopes = asset.scopes.subtracting([scope])
                        if !remainingScopes.isEmpty {
                            let update = try prepare("UPDATE assets SET scopes_mask = ? WHERE id = ?;", on: db)
                            defer { sqlite3_finalize(update) }
                            bindInt64(Int64(Self.encodeScopes(remainingScopes)), at: 1, in: update)
                            bindText(id.uuidString, at: 2, in: update)
                            try stepDone(update, on: db)
                            continue
                        }
                    }

                    if let project = try fetchCaptureProjectRow(id: id, on: db),
                       project.originalBlobID != project.currentBlobID {
                        deletedOriginalBlobs.append((project.originalBlobID, project.originalBlobExtension))
                    }

                    let delFTS = try prepare("DELETE FROM assets_fts WHERE asset_id = ?;", on: db)
                    defer { sqlite3_finalize(delFTS) }
                    bindText(id.uuidString, at: 1, in: delFTS)
                    try stepDone(delFTS, on: db)

                    let delAsset = try prepare("DELETE FROM assets WHERE id = ?;", on: db)
                    defer { sqlite3_finalize(delAsset) }
                    bindText(id.uuidString, at: 1, in: delAsset)
                    try stepDone(delAsset, on: db)
                    deleted.append(asset)
                }
                try execute("COMMIT;", on: db)
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }

            // Delete ONLY owned managed blobs (rendered + distinct original capture blob); external user files are never touched (ADR-009).
            for asset in deleted {
                if case .managedBlob(let blobID, let ext) = asset.payloadLocation {
                    clipboardBlobsPendingRemoval[blobID] = ext
                }
            }
            for (origBlobID, origExt) in deletedOriginalBlobs {
                clipboardBlobsPendingRemoval[origBlobID] = origExt
            }
            var firstBlobError: (any Error)?
            for (blobID, ext) in clipboardBlobsPendingRemoval {
                do {
                    try await blobStore.deleteBlob(id: blobID, fileExtension: ext)
                    clipboardBlobsPendingRemoval.removeValue(forKey: blobID)
                } catch {
                    if firstBlobError == nil { firstBlobError = error }
                }
            }
            if let firstBlobError {
                throw firstBlobError
            }
            return deleted
        }
    }

    func clipboardHistoryCount(matching filter: ClipboardHistoryRemoval) async throws -> Int {
        if filter == .all { return try await summaryCounts(scope: .clipboardHistory).totalCount }
        return try await clipboardHistoryAssets(matching: filter).count
    }

    func removeClipboardHistory(
        matching filter: ClipboardHistoryRemoval
    ) async throws -> (affectedIDs: Set<UUID>, deletedAssets: [WeaveAsset]) {
        precondition(filter != .all, "Use full-history clearing for the all-records scope.")
        return try await withTrackedWrite {
            let assets = try await clipboardHistoryAssets(matching: filter)
            let ids = Set(assets.map(\.id))
            let deleted = try await removeAssets(ids: ids, from: .clipboardHistory, matching: filter.includes)
            return (ids, deleted)
        }
    }

    func compactClipboardHistoryAfterRemoval() async throws {
        guard case .persistent = mode else { return }
        try await withTrackedWrite {
            try await compactClipboardHistoryAsync()
        }
    }

    private func clipboardHistoryAssets(matching filter: ClipboardHistoryRemoval) async throws -> [WeaveAsset] {
        let sourceID: String? = if case .source(let id) = filter { id } else { nil }
        let assets = try await query(AssetQuery(scope: .clipboardHistory, sourceBundleID: sourceID), excludingPinned: false)
        return assets.filter(filter.includes)
    }

    public func clearClipboardHistory() async throws {
        try await withTrackedWrite {
            let db = try await openHandle()
            let clipboardBit = Self.scopeBit(for: .clipboardHistory)
            let preservedMask = Self.scopeBit(for: .deskResident) | Self.scopeBit(for: .captureHistory)
            var blobsToDelete: [(UUID, String)] = []

            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let collectSQL = """
                    SELECT id, blob_id, blob_ext, original_blob_id, original_blob_ext
                    FROM assets
                    WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) = 0 AND storage_kind = 'blob';
                    """
                let collectStmt = try prepare(collectSQL, on: db)
                defer { sqlite3_finalize(collectStmt) }
                bindInt64(Int64(clipboardBit), at: 1, in: collectStmt)
                bindInt64(Int64(preservedMask), at: 2, in: collectStmt)
                while true {
                    let rc = sqlite3_step(collectStmt)
                    if rc == SQLITE_ROW {
                        let primaryUUID = Self.columnText(at: 1, in: collectStmt).flatMap(UUID.init(uuidString:))
                        if let blobUUID = primaryUUID {
                            let ext = Self.columnText(at: 2, in: collectStmt) ?? "bin"
                            blobsToDelete.append((blobUUID, ext))
                        }
                        if let origStr = Self.columnText(at: 3, in: collectStmt),
                           let origUUID = UUID(uuidString: origStr),
                           origUUID != primaryUUID {
                            let origExt = Self.columnText(at: 4, in: collectStmt) ?? "png"
                            blobsToDelete.append((origUUID, origExt))
                        }
                    } else if rc == SQLITE_DONE {
                        break
                    } else {
                        throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
                    }
                }

                // Preserve items also retained in Weave Desk or Recent Captures by removing only the clipboard bit.
                let stripStmt = try prepare(
                    "UPDATE assets SET scopes_mask = (scopes_mask & ?) WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) != 0;",
                    on: db
                )
                defer { sqlite3_finalize(stripStmt) }
                bindInt64(Int64(~clipboardBit), at: 1, in: stripStmt)
                bindInt64(Int64(clipboardBit), at: 2, in: stripStmt)
                bindInt64(Int64(preservedMask), at: 3, in: stripStmt)
                try stepDone(stripStmt, on: db)

                // Delete FTS + asset rows belonging exclusively to clipboardHistory.
                let deleteFTSStmt = try prepare(
                    "DELETE FROM assets_fts WHERE asset_id IN (SELECT id FROM assets WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) = 0);",
                    on: db
                )
                defer { sqlite3_finalize(deleteFTSStmt) }
                bindInt64(Int64(clipboardBit), at: 1, in: deleteFTSStmt)
                bindInt64(Int64(preservedMask), at: 2, in: deleteFTSStmt)
                try stepDone(deleteFTSStmt, on: db)

                let deleteStmt = try prepare(
                    "DELETE FROM assets WHERE (scopes_mask & ?) != 0 AND (scopes_mask & ?) = 0;",
                    on: db
                )
                defer { sqlite3_finalize(deleteStmt) }
                bindInt64(Int64(clipboardBit), at: 1, in: deleteStmt)
                bindInt64(Int64(preservedMask), at: 2, in: deleteStmt)
                try stepDone(deleteStmt, on: db)

                try execute("INSERT INTO assets_fts(assets_fts) VALUES('optimize');", on: db)
                try execute("COMMIT;", on: db)
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }

            for (blobID, ext) in blobsToDelete {
                clipboardBlobsPendingRemoval[blobID] = ext
            }
            var failure: (any Error)?
            if case .persistent = mode {
                do {
                    try await compactClipboardHistoryAsync()
                } catch {
                    failure = error
                }
            }
            for (id, ext) in clipboardBlobsPendingRemoval {
                do {
                    try await blobStore.deleteBlob(id: id, fileExtension: ext)
                    clipboardBlobsPendingRemoval.removeValue(forKey: id)
                } catch {
                    if failure == nil { failure = error }
                }
            }
            if let failure { throw failure }
        }
    }

    /// Runs `VACUUM` + WAL truncation off Swift's cooperative thread pool on a dedicated `.utility`
    /// serial GCD queue while serializing concurrent compaction attempts and holding `ConnectionBox`'s
    /// lock so `close()` can never race the C handle (`P2-10`).
    private func compactClipboardHistoryAsync() async throws {
        while isCompacting {
            await withCheckedContinuation { continuation in
                compactionWaiters.append(continuation)
            }
        }
        isCompacting = true
        defer {
            isCompacting = false
            let waiters = compactionWaiters
            compactionWaiters.removeAll()
            for waiter in waiters {
                waiter.resume()
            }
        }

        let box = connection
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            Self.compactionQueue.async {
                do {
                    try box.withPointer { db in
                        guard let db else { throw SQLiteRepositoryError.closed }
                        try Self.compactClipboardHistoryRaw(on: db)
                    }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private nonisolated static func compactClipboardHistoryRaw(on db: OpaquePointer) throws {
        // Rebuild live pages after FTS compaction, then remove older WAL frames.
        try executeStatic("VACUUM;", on: db)
        var logFrames: Int32 = -1
        var checkpointedFrames: Int32 = -1
        let status = sqlite3_wal_checkpoint_v2(
            db,
            nil,
            SQLITE_CHECKPOINT_TRUNCATE,
            &logFrames,
            &checkpointedFrames
        )
        guard status == SQLITE_OK else {
            throw SQLiteRepositoryError.executionFailed(status, Self.lastErrorMessage(db))
        }
        guard logFrames == checkpointedFrames && (logFrames == 0 || logFrames == -1) else {
            throw SQLiteRepositoryError.executionFailed(
                SQLITE_BUSY,
                "Incomplete WAL truncation (\(checkpointedFrames)/\(logFrames))"
            )
        }
    }

    private nonisolated static func executeStatic(_ sql: String, on db: OpaquePointer) throws {
        var errmsg: UnsafeMutablePointer<CChar>?
        let status = sqlite3_exec(db, sql, nil, nil, &errmsg)
        if status != SQLITE_OK {
            let msg = errmsg.map { String(cString: $0) } ?? Self.lastErrorMessage(db)
            sqlite3_free(errmsg)
            throw SQLiteRepositoryError.executionFailed(status, msg)
        }
    }

    /// Enforces ADR-009 rolling retention caps (age days, optional short-lived ephemeral burn, max item count,
    /// soft blob limit) exclusively on unpinned clipboard-only items (`CLP-23`).
    @discardableResult
    public func enforceRetention(settings: UserSettings, now: Date = Date()) async throws -> Int {
        try await enforceRetentionReturningRemoved(settings: settings, now: now).count
    }

    /// Enforces ADR-009 rolling retention caps and returns removed assets so callers can purge temporary staging files.
    public func enforceRetentionReturningRemoved(settings: UserSettings, now: Date = Date()) async throws -> [WeaveAsset] {
        try await withTrackedWrite {
            let candidates = try await clipboardRetentionCandidates(settings: settings, now: now)
            return try await removeAssets(ids: Set(candidates.keys), from: .clipboardHistory) { asset in
                !asset.isPinned && asset.boardIDs.isEmpty && asset.scopes == [.clipboardHistory] && candidates[asset.id] == asset.updatedAt
            }
        }
    }

    /// Returns the earliest `updatedAt` among unpinned, unboarded clipboard-history-only items, or `nil` when none exist.
    public func earliestUnpinnedClipboardDate() async throws -> Date? {
        let db = try await openHandle()
        let statement = try prepare(
            """
            SELECT MIN(updated_at)
            FROM assets
            WHERE scopes_mask = ? AND is_pinned = 0 AND (board_ids_json IS NULL OR board_ids_json = '[]');
            """,
            on: db
        )
        defer { sqlite3_finalize(statement) }
        bindInt64(Int64(Self.scopeBit(for: .clipboardHistory)), at: 1, in: statement)
        let result = sqlite3_step(statement)
        guard result == SQLITE_ROW else {
            if result == SQLITE_DONE { return nil }
            throw SQLiteRepositoryError.executionFailed(result, Self.lastErrorMessage(db))
        }
        guard sqlite3_column_type(statement, 0) != SQLITE_NULL else {
            return nil
        }
        return Date(timeIntervalSince1970: sqlite3_column_double(statement, 0))
    }

    func clipboardRetentionRemovalCount(settings: UserSettings, now: Date = Date()) async throws -> Int {
        try await clipboardRetentionCandidates(settings: settings, now: now).count
    }

    private func clipboardRetentionCandidates(settings: UserSettings, now: Date) async throws -> [UUID: Date] {
        var cutoff: TimeInterval? = settings.clipboardRetentionDays > 0
            ? now.addingTimeInterval(-Double(settings.clipboardRetentionDays) * 86_400).timeIntervalSince1970
            : nil
        if let burnMinutes = settings.ephemeralBurnMinutes, burnMinutes > 0 {
            let burnCutoff = now.addingTimeInterval(-Double(burnMinutes) * 60.0).timeIntervalSince1970
            cutoff = cutoff.map { max($0, burnCutoff) } ?? burnCutoff
        }
        let entries = try await clipboardRetentionEntries()
        let unpinned = entries.filter { !$0.isPinned }
        var candidatesToEvict: [UUID: Date] = [:]
        if let cutoff {
            for item in unpinned where item.updatedAt.timeIntervalSince1970 < cutoff {
                candidatesToEvict[item.id] = item.updatedAt
            }
        }

        let remainingByRecency = unpinned.filter { candidatesToEvict[$0.id] == nil }
        if settings.clipboardMaxItems > 0 {
            for overflow in remainingByRecency.dropFirst(settings.clipboardMaxItems) {
                candidatesToEvict[overflow.id] = overflow.updatedAt
            }
        }

        // A shared Desk payload remains on disk after history removal, so it belongs to Desk capacity.
        var runningBlobBytes: Int64 = 0
        for entry in entries where candidatesToEvict[entry.id] == nil {
            runningBlobBytes += min(Int64.max - runningBlobBytes, entry.blobBytes)
        }
        for candidate in remainingByRecency.reversed()
            where candidatesToEvict[candidate.id] == nil && candidate.blobBytes > 0 {
            guard runningBlobBytes > settings.clipboardManagedBlobSoftLimitBytes else { break }
            candidatesToEvict[candidate.id] = candidate.updatedAt
            runningBlobBytes = max(0, runningBlobBytes - candidate.blobBytes)
        }

        return candidatesToEvict
    }

    private struct ClipboardRetentionEntry {
        let id: UUID
        let updatedAt: Date
        let isPinned: Bool
        let blobBytes: Int64
    }

    private func clipboardRetentionEntries() async throws -> [ClipboardRetentionEntry] {
        let db = try await openHandle()
        let statement = try prepare(
            """
            SELECT id, updated_at,
                   CASE WHEN is_pinned != 0 OR (board_ids_json IS NOT NULL AND board_ids_json != '[]') THEN 1 ELSE 0 END,
                   CASE WHEN storage_kind = 'blob' THEN byte_count ELSE 0 END
            FROM assets
            WHERE scopes_mask = ?
            ORDER BY updated_at DESC, id;
            """,
            on: db
        )
        defer { sqlite3_finalize(statement) }
        bindInt64(Int64(Self.scopeBit(for: .clipboardHistory)), at: 1, in: statement)

        var entries: [ClipboardRetentionEntry] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { return entries }
            guard result == SQLITE_ROW else {
                throw SQLiteRepositoryError.executionFailed(result, Self.lastErrorMessage(db))
            }
            guard let id = Self.columnText(at: 0, in: statement).flatMap(UUID.init(uuidString:)) else {
                throw SQLiteRepositoryError.corruptRecord("Invalid asset ID in clipboard retention")
            }
            entries.append(ClipboardRetentionEntry(
                id: id,
                updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                isPinned: sqlite3_column_int(statement, 2) != 0,
                blobBytes: max(0, sqlite3_column_int64(statement, 3))
            ))
        }
    }

    /// Reads `PRAGMA user_version` for schema migration & diagnostic inspection (`DATA-01`).
    public func schemaVersion() async throws -> Int32 {
        let db = try await openHandle()
        let stmt = try prepare("PRAGMA user_version;", on: db)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), Self.lastErrorMessage(db))
        }
        return Int32(sqlite3_column_int(stmt, 0))
    }

    /// Aggregates top recorded source application bundle IDs for filtering (`CLP-05`).
    public func distinctSourceBundleIDs(scope: RetentionScope, limit: Int = 12) async throws -> [SourceAppCount] {
        let db = try await openHandle()
        let sql = """
            SELECT source_bundle_id, COUNT(*) AS item_count
            FROM assets
            WHERE (scopes_mask & ?) != 0 AND source_bundle_id IS NOT NULL AND source_bundle_id != ''
            GROUP BY source_bundle_id
            ORDER BY item_count DESC, MAX(updated_at) DESC
            LIMIT ?;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 1, in: stmt)
        bindInt64(Int64(max(1, limit)), at: 2, in: stmt)

        var results: [SourceAppCount] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                if let bundleID = Self.columnText(at: 0, in: stmt), !bundleID.isEmpty {
                    results.append(SourceAppCount(bundleID: bundleID, count: Int(sqlite3_column_int64(stmt, 1))))
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return results
    }

    /// Indexes locally recognized Vision OCR text on an image asset for full-text search & quick copy (`CLP-06`).
    @discardableResult
    public func updateImageOCRText(id: UUID, ocrText: String) async throws -> WeaveAsset? {
        try await updateImageVisionIntelligence(id: id, ocrText: ocrText, qrPayloads: nil)
    }

    /// Atomically persists Vision OCR text and decoded QR/barcode payloads on an image asset and refreshes `assets_fts` (`CLP-06`, `CLP-P0-04`).
    @discardableResult
    public func updateImageVisionIntelligence(
        id: UUID,
        ocrText: String?,
        qrPayloads: [String]?
    ) async throws -> WeaveAsset? {
        let cleanedOCR = ocrText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedQR = qrPayloads.map(WeaveAsset.normalizedQRPayloads)
        let hasOCR = cleanedOCR?.isEmpty == false
        let hasQR = normalizedQR?.isEmpty == false
        guard hasOCR || hasQR else { return nil }

        return try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                guard var existing = try fetchByID(id, on: db), existing.kind == .image else {
                    try execute("COMMIT;", on: db)
                    return nil
                }
                let storedTitle = try fetchStoredTitle(id: id, on: db)
                let preservedTitle = Self.preservedDescriptiveTitle(storedTitle: storedTitle, asset: existing)
                if let cleanedOCR, !cleanedOCR.isEmpty {
                    existing.plainText = cleanedOCR
                }
                if let normalizedQR, !normalizedQR.isEmpty {
                    existing.detectedQRPayloads = WeaveAsset.normalizedQRPayloads(existing.detectedQRPayloads + normalizedQR)
                }
                let (title, searchText) = Self.indexedFields(
                    for: existing,
                    fallbackTitle: preservedTitle,
                    supplementalSearchText: preservedTitle
                )
                let smartGroupMask = AssetSmartGroupMask.compute(for: existing)
                let pinyinSearch = Self.computePinyinSearch(title: title, searchText: searchText)

                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET inline_text = ?, qr_payloads_json = ?, title = ?, search_text = ?, smart_group_mask = ?, pinyin_search = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindOptionalText(existing.plainText, at: 1, in: stmt)
                bindOptionalText(Self.encodeStringListJSON(existing.detectedQRPayloads), at: 2, in: stmt)
                bindText(title, at: 3, in: stmt)
                bindText(searchText, at: 4, in: stmt)
                bindInt64(Int64(smartGroupMask), at: 5, in: stmt)
                bindOptionalText(pinyinSearch, at: 6, in: stmt)
                bindText(id.uuidString, at: 7, in: stmt)
                try stepDone(stmt, on: db)

                try upsertFTSEntry(id: id, title: title, searchText: searchText, pinyinSearch: pinyinSearch, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    /// Updates a text asset in place to edited inline text while synchronizing FTS5 index & fingerprint (`CLP-08`).
    @discardableResult
    public func updateTextContent(
        id: UUID,
        newText: String,
        newFingerprint: String,
        now: Date = Date()
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            var oldBlobToDelete: (UUID, String)?

            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                guard let existing = try fetchByID(id, on: db) else {
                    try execute("COMMIT;", on: db)
                    return nil
                }
                // If another record already holds the exact target fingerprint, bump & merge into it cleanly.
                if var collision = try fetchByFingerprint(newFingerprint, on: db), collision.id != id {
                    collision.scopes = collision.scopes.union(existing.scopes)
                    collision.isPinned = collision.isPinned || existing.isPinned
                    if (collision.customAlias?.isEmpty ?? true), let alias = existing.customAlias, !alias.isEmpty {
                        collision.customAlias = alias
                    }
                    collision.tags = WeaveAsset.normalizedTags(collision.tags + existing.tags)
                    collision.updatedAt = now
                    let (mergedTitle, mergedSearchText) = Self.indexedFields(for: collision)
                    let mergedSmartMask = AssetSmartGroupMask.compute(for: collision)
                    let mergedPinyin = Self.computePinyinSearch(title: mergedTitle, searchText: mergedSearchText)

                    do {
                        let stmt = try prepare(
                            """
                            UPDATE assets
                            SET scopes_mask = ?, is_pinned = ?, updated_at = ?,
                                custom_alias = ?, tags_json = ?, title = ?, search_text = ?,
                                smart_group_mask = ?, pinyin_search = ?
                            WHERE id = ?;
                            """,
                            on: db
                        )
                        defer { sqlite3_finalize(stmt) }
                        bindInt64(Int64(Self.encodeScopes(collision.scopes)), at: 1, in: stmt)
                        bindInt64(collision.isPinned ? 1 : 0, at: 2, in: stmt)
                        bindDouble(now.timeIntervalSince1970, at: 3, in: stmt)
                        bindOptionalText(collision.customAlias, at: 4, in: stmt)
                        bindOptionalText(Self.encodeTagsJSON(collision.tags), at: 5, in: stmt)
                        bindText(mergedTitle, at: 6, in: stmt)
                        bindText(mergedSearchText, at: 7, in: stmt)
                        bindInt64(Int64(mergedSmartMask), at: 8, in: stmt)
                        bindOptionalText(mergedPinyin, at: 9, in: stmt)
                        bindText(collision.id.uuidString, at: 10, in: stmt)
                        try stepDone(stmt, on: db)
                    }
                    try upsertFTSEntry(id: collision.id, title: mergedTitle, searchText: mergedSearchText, pinyinSearch: mergedPinyin, on: db)

                    if case .managedBlob(let blobID, let ext) = existing.payloadLocation {
                        oldBlobToDelete = (blobID, ext)
                    }
                    do {
                        let delFTS = try prepare("DELETE FROM assets_fts WHERE asset_id = ?;", on: db)
                        defer { sqlite3_finalize(delFTS) }
                        bindText(id.uuidString, at: 1, in: delFTS)
                        try stepDone(delFTS, on: db)
                    }
                    do {
                        let delRow = try prepare("DELETE FROM assets WHERE id = ?;", on: db)
                        defer { sqlite3_finalize(delRow) }
                        bindText(id.uuidString, at: 1, in: delRow)
                        try stepDone(delRow, on: db)
                    }

                    let resolved = try fetchByID(collision.id, on: db)
                    try execute("COMMIT;", on: db)
                    if let (blobID, ext) = oldBlobToDelete {
                        clipboardBlobsPendingRemoval[blobID] = ext
                        do {
                            try await blobStore.deleteBlob(id: blobID, fileExtension: ext)
                            clipboardBlobsPendingRemoval.removeValue(forKey: blobID)
                        } catch {
                            // Retained in `clipboardBlobsPendingRemoval` for retry on next delete/reconcile pass.
                        }
                    }
                    return resolved
                }

                if case .managedBlob(let blobID, let ext) = existing.payloadLocation {
                    oldBlobToDelete = (blobID, ext)
                }
                let updatedAsset = WeaveAsset(
                    id: existing.id,
                    kind: existing.kind == .link ? .link : .text,
                    scopes: existing.scopes,
                    payloadLocation: .inlineText(newText),
                    plainText: nil,
                    contentFingerprint: newFingerprint,
                    sourceBundleID: existing.sourceBundleID,
                    isPinned: existing.isPinned,
                    sourceAvailability: .available,
                    byteCount: Int64(newText.utf8.count),
                    createdAt: existing.createdAt,
                    updatedAt: now,
                    customAlias: existing.customAlias,
                    tags: existing.tags
                )
                let (title, searchText) = Self.indexedFields(for: updatedAsset)
                let smartGroupMask = AssetSmartGroupMask.compute(for: updatedAsset)
                let pinyinSearch = Self.computePinyinSearch(title: title, searchText: searchText)

                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET storage_kind = 'inline',
                        inline_text = ?,
                        blob_id = NULL,
                        blob_ext = NULL,
                        title = ?,
                        search_text = ?,
                        smart_group_mask = ?,
                        pinyin_search = ?,
                        content_fingerprint = ?,
                        byte_count = ?,
                        updated_at = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindText(newText, at: 1, in: stmt)
                bindText(title, at: 2, in: stmt)
                bindText(searchText, at: 3, in: stmt)
                bindInt64(Int64(smartGroupMask), at: 4, in: stmt)
                bindOptionalText(pinyinSearch, at: 5, in: stmt)
                bindText(newFingerprint, at: 6, in: stmt)
                bindInt64(updatedAsset.byteCount, at: 7, in: stmt)
                bindDouble(now.timeIntervalSince1970, at: 8, in: stmt)
                bindText(id.uuidString, at: 9, in: stmt)
                try stepDone(stmt, on: db)

                try upsertFTSEntry(id: id, title: title, searchText: searchText, pinyinSearch: pinyinSearch, on: db)
                let reloaded = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                if let (blobID, ext) = oldBlobToDelete {
                    clipboardBlobsPendingRemoval[blobID] = ext
                    do {
                        try await blobStore.deleteBlob(id: blobID, fileExtension: ext)
                        clipboardBlobsPendingRemoval.removeValue(forKey: blobID)
                    } catch {
                        // Retained in `clipboardBlobsPendingRemoval` for retry on next delete/reconcile pass.
                    }
                }
                return reloaded
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    /// Updates user-assigned alias and custom tags on an existing asset and synchronizes `assets_fts` (`CLP-20`).
    @discardableResult
    public func updateMetadata(
        id: UUID,
        customAlias: String?,
        tags: [String]
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                guard var existing = try fetchByID(id, on: db) else {
                    try execute("ROLLBACK;", on: db)
                    return nil
                }
                let storedTitle = try fetchStoredTitle(id: id, on: db)
                let preservedTitle = Self.preservedDescriptiveTitle(storedTitle: storedTitle, asset: existing)
                let trimmedAlias = customAlias?.trimmingCharacters(in: .whitespacesAndNewlines)
                existing.customAlias = (trimmedAlias?.isEmpty == false) ? trimmedAlias : nil
                existing.tags = WeaveAsset.normalizedTags(tags)

                let (title, searchText) = Self.indexedFields(
                    for: existing,
                    fallbackTitle: preservedTitle,
                    supplementalSearchText: preservedTitle
                )
                let pinyinSearch = Self.computePinyinSearch(title: title, searchText: searchText)
                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET custom_alias = ?, tags_json = ?, title = ?, search_text = ?, pinyin_search = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindOptionalText(existing.customAlias, at: 1, in: stmt)
                bindOptionalText(Self.encodeTagsJSON(existing.tags), at: 2, in: stmt)
                bindText(title, at: 3, in: stmt)
                bindText(searchText, at: 4, in: stmt)
                bindOptionalText(pinyinSearch, at: 5, in: stmt)
                bindText(id.uuidString, at: 6, in: stmt)
                try stepDone(stmt, on: db)

                try upsertFTSEntry(id: id, title: title, searchText: searchText, pinyinSearch: pinyinSearch, on: db)
                let reloaded = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return reloaded
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    /// Updates Pinboard memberships for an existing asset (`CLP-P1-01`).
    @discardableResult
    public func updateBoardMembership(id: UUID, boardIDs: [UUID]) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            let db = try await openHandle()
            let normalized = WeaveAsset.normalizedBoardIDs(boardIDs)
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare("UPDATE assets SET board_ids_json = ? WHERE id = ?;", on: db)
                defer { sqlite3_finalize(stmt) }
                bindOptionalText(Self.encodeUUIDListJSON(normalized), at: 1, in: stmt)
                bindText(id.uuidString, at: 2, in: stmt)
                try stepDone(stmt, on: db)
                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                return updated
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    /// Removes references to a deleted Pinboard from all assets without deleting the assets themselves (`CLP-P1-01`).
    public func removeBoardReferences(boardID: UUID) async throws {
        try await withTrackedWrite {
            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let selectStmt = try prepare(
                    """
                    SELECT id, board_ids_json FROM assets
                    WHERE board_ids_json IS NOT NULL
                      AND EXISTS (SELECT 1 FROM json_each(board_ids_json) WHERE LOWER(value) = LOWER(?));
                    """,
                    on: db
                )
                defer { sqlite3_finalize(selectStmt) }
                bindText(boardID.uuidString, at: 1, in: selectStmt)
                var updates: [(String, [UUID])] = []
                while true {
                    let rc = sqlite3_step(selectStmt)
                    if rc == SQLITE_ROW {
                        if let assetID = Self.columnText(at: 0, in: selectStmt) {
                            let remaining = Self.decodeUUIDListJSON(Self.columnText(at: 1, in: selectStmt)).filter { $0 != boardID }
                            updates.append((assetID, remaining))
                        }
                    } else if rc == SQLITE_DONE {
                        break
                    } else {
                        throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
                    }
                }
                if !updates.isEmpty {
                    let updateStmt = try prepare("UPDATE assets SET board_ids_json = ? WHERE id = ?;", on: db)
                    defer { sqlite3_finalize(updateStmt) }
                    for (assetID, remaining) in updates {
                        sqlite3_reset(updateStmt)
                        sqlite3_clear_bindings(updateStmt)
                        bindOptionalText(Self.encodeUUIDListJSON(remaining), at: 1, in: updateStmt)
                        bindText(assetID, at: 2, in: updateStmt)
                        try stepDone(updateStmt, on: db)
                    }
                }
                try execute("COMMIT;", on: db)
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    /// Aggregates per-Pinboard item counts via SQL `json_each` without decoding asset payloads (`CLP-P1-01`).
    public func boardCounts(scope: RetentionScope) async throws -> [UUID: Int] {
        let db = try await openHandle()
        let sql = """
            SELECT j.value, COUNT(*)
            FROM assets a, json_each(a.board_ids_json) j
            WHERE (a.scopes_mask & ?) != 0 AND a.board_ids_json IS NOT NULL
            GROUP BY j.value;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 1, in: stmt)

        var counts: [UUID: Int] = [:]
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                if let raw = Self.columnText(at: 0, in: stmt), let id = UUID(uuidString: raw) {
                    counts[id, default: 0] += Int(sqlite3_column_int64(stmt, 1))
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return counts
    }

    /// Returns distinct custom tags currently attached to assets in `scope`, sorted by frequency (`CLP-20`).
    public func distinctTags(scope: RetentionScope, limit: Int = 24) async throws -> [String] {
        let db = try await openHandle()
        let sql = "SELECT tags_json FROM assets WHERE (scopes_mask & ?) != 0 AND tags_json IS NOT NULL;"
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 1, in: stmt)

        var counts: [String: (label: String, count: Int)] = [:]
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                if let raw = Self.columnText(at: 0, in: stmt) {
                    for tag in Self.decodeTagsJSON(raw) {
                        let key = tag.lowercased()
                        if var entry = counts[key] {
                            entry.count += 1
                            counts[key] = entry
                        } else {
                            counts[key] = (label: tag, count: 1)
                        }
                    }
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return counts.values
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
            }
            .prefix(max(0, limit))
            .map(\.label)
    }

    /// Aggregates per-kind and pinned counts via SQL `GROUP BY` without decoding payloads.
    public func summaryCounts(scope: RetentionScope) async throws -> AssetScopeSummary {
        let db = try await openHandle()
        let sql = "SELECT kind, is_pinned, COUNT(*) FROM assets WHERE (scopes_mask & ?) != 0 GROUP BY kind, is_pinned;"
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 1, in: stmt)

        var total = 0
        var pinned = 0
        var byKind: [AssetKind: Int] = [:]
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                let count = Int(sqlite3_column_int64(stmt, 2))
                total += count
                if sqlite3_column_int64(stmt, 1) != 0 {
                    pinned += count
                }
                if let rawKind = Self.columnText(at: 0, in: stmt),
                   let kind = AssetKind(rawValue: rawKind) {
                    byKind[kind, default: 0] += count
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return AssetScopeSummary(totalCount: total, pinnedCount: pinned, countsByKind: byKind)
    }

    /// Aggregates smart-group counts (`today`, `code`, `color`, `link`, `email`) in a single SQL pass
    /// without decoding asset payloads (`CLP-P0-02`).
    public func smartGroupCounts(
        scope: RetentionScope,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async throws -> AssetSmartGroupCounts {
        let db = try await openHandle()
        let startOfToday = calendar.startOfDay(for: now).timeIntervalSince1970
        let endOfToday = (calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            ?? calendar.startOfDay(for: now).addingTimeInterval(86_400)).timeIntervalSince1970
        let sql = """
            SELECT
                COALESCE(SUM(CASE WHEN updated_at >= ? AND updated_at < ? THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN (smart_group_mask & ?) != 0 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN (smart_group_mask & ?) != 0 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN (smart_group_mask & ?) != 0 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN (smart_group_mask & ?) != 0 THEN 1 ELSE 0 END), 0)
            FROM assets
            WHERE (scopes_mask & ?) != 0;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindDouble(startOfToday, at: 1, in: stmt)
        bindDouble(endOfToday, at: 2, in: stmt)
        bindInt64(Int64(AssetSmartGroupMask.code), at: 3, in: stmt)
        bindInt64(Int64(AssetSmartGroupMask.color), at: 4, in: stmt)
        bindInt64(Int64(AssetSmartGroupMask.link), at: 5, in: stmt)
        bindInt64(Int64(AssetSmartGroupMask.email), at: 6, in: stmt)
        bindInt64(Int64(Self.scopeBit(for: scope)), at: 7, in: stmt)

        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), Self.lastErrorMessage(db))
        }
        return AssetSmartGroupCounts(
            today: Int(sqlite3_column_int64(stmt, 0)),
            code: Int(sqlite3_column_int64(stmt, 1)),
            color: Int(sqlite3_column_int64(stmt, 2)),
            link: Int(sqlite3_column_int64(stmt, 3)),
            email: Int(sqlite3_column_int64(stmt, 4))
        )
    }

    /// Runs `PRAGMA quick_check(1)` + FTS5 drift check and transactionally rebuilds `assets_fts` if out of sync.
    /// Returns `true` if FTS5 index healing was performed.
    @discardableResult
    public func verifyAndHealIndex() async throws -> Bool {
        try await withTrackedWrite {
            let db = try await openHandle()
            let checkStmt = try prepare("PRAGMA quick_check(1);", on: db)
            defer { sqlite3_finalize(checkStmt) }
            if sqlite3_step(checkStmt) == SQLITE_ROW {
                let status = Self.columnText(at: 0, in: checkStmt) ?? ""
                guard status.lowercased() == "ok" else {
                    throw SQLiteRepositoryError.corruptRecord("quick_check failed: \(status)")
                }
            }

            let assetCount = try scalarCount("SELECT COUNT(*) FROM assets;", on: db)
            let ftsCount = try scalarCount("SELECT COUNT(*) FROM assets_fts;", on: db)
            var integrityOK = (assetCount == ftsCount)
            if integrityOK {
                do {
                    try execute("INSERT INTO assets_fts(assets_fts) VALUES('integrity-check');", on: db)
                } catch {
                    integrityOK = false
                }
            }
            guard !integrityOK else { return false }

            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                try execute("DELETE FROM assets_fts;", on: db)
                try execute(
                    """
                    INSERT INTO assets_fts(asset_id, title, search_text)
                    SELECT id, title,
                           CASE WHEN pinyin_search IS NOT NULL AND pinyin_search != ''
                                THEN search_text || char(10) || pinyin_search
                                ELSE search_text END
                    FROM assets;
                    """,
                    on: db
                )
                try execute("COMMIT;", on: db)
                return true
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    private func scalarCount(_ sql: String, on db: OpaquePointer) throws -> Int64 {
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), Self.lastErrorMessage(db))
        }
        return sqlite3_column_int64(stmt, 0)
    }

    public func reconcileOrphanedBlobs() async throws -> Int {
        try await withTrackedWrite {
            if let blobReconciliation { return try await blobReconciliation.value }
            if blobStore.mode == .memoryOnly && managedPublishesInFlight > 0 { return 0 }
            let reconciliation = Task {
                let ownership = try await blobStore.acquireOwnershipLease()
                defer { ownership?.release() }
                let validBlobIDs = try await referencedBlobIDs()
                return try await blobStore.reconcileOrphanedBlobs(keeping: validBlobIDs)
            }
            blobReconciliation = reconciliation
            defer { blobReconciliation = nil }
            return try await reconciliation.value
        }
    }

    /// Fetches non-destructive capture project metadata for a managed image asset (`CAP-P0-03`).
    public func fetchCaptureProject(id: UUID) async throws -> CaptureProjectRecord? {
        let db = try await openHandle()
        return try fetchCaptureProjectRow(id: id, on: db)
    }

    /// Saves a non-destructive capture edit: preserves the original pristine capture blob, stages and commits
    /// a newly rendered output blob for downstream consumers (Desk / Weft / Copy / Drag), persists `projectJSON`,
    /// and reclaims any superseded intermediate rendered blob (`CAP-P0-03`).
    @discardableResult
    public func saveCaptureProjectEdit(
        id: UUID,
        renderedBlobData: Data,
        renderedExtension: String,
        projectJSON: String?,
        now: Date = Date()
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            managedPublishesInFlight += 1
            defer { managedPublishesInFlight -= 1 }
            if let blobReconciliation {
                _ = try await blobReconciliation.value
            }
            let ownership = try await blobStore.acquireOwnershipLease()
            defer { ownership?.release() }

            let sanitizedExt = ManagedBlobStore.sanitizeExtension(renderedExtension)
            let newBlobID = UUID()
            _ = try await storeManagedBlob(id: newBlobID, data: renderedBlobData, fileExtension: sanitizedExt)

            var supersededIntermediateBlob: (UUID, String)?
            let db = try await openHandle()
            do {
                try execute("BEGIN IMMEDIATE;", on: db)
                do {
                    guard let project = try fetchCaptureProjectRow(id: id, on: db) else {
                        try execute("ROLLBACK;", on: db)
                        await discardStagedBlobs([newBlobID: sanitizedExt])
                        return nil
                    }

                    let preservedOriginalID = project.originalBlobID
                    let preservedOriginalExt = project.originalBlobExtension
                    if project.currentBlobID != preservedOriginalID {
                        supersededIntermediateBlob = (project.currentBlobID, project.currentBlobExtension)
                    }

                    let stmt = try prepare(
                        """
                        UPDATE assets
                        SET blob_id = ?,
                            blob_ext = ?,
                            original_blob_id = ?,
                            original_blob_ext = ?,
                            capture_project_json = ?,
                            byte_count = ?,
                            updated_at = ?
                        WHERE id = ?;
                        """,
                        on: db
                    )
                    defer { sqlite3_finalize(stmt) }
                    bindText(newBlobID.uuidString, at: 1, in: stmt)
                    bindText(sanitizedExt, at: 2, in: stmt)
                    bindText(preservedOriginalID.uuidString, at: 3, in: stmt)
                    bindText(preservedOriginalExt, at: 4, in: stmt)
                    let cleanedJSON = projectJSON?.trimmingCharacters(in: .whitespacesAndNewlines)
                    bindOptionalText((cleanedJSON?.isEmpty == false) ? cleanedJSON : nil, at: 5, in: stmt)
                    bindInt64(Int64(renderedBlobData.count), at: 6, in: stmt)
                    bindDouble(now.timeIntervalSince1970, at: 7, in: stmt)
                    bindText(id.uuidString, at: 8, in: stmt)
                    try stepDone(stmt, on: db)

                    let updated = try fetchByID(id, on: db)
                    try execute("COMMIT;", on: db)
                    if let (oldID, oldExt) = supersededIntermediateBlob {
                        try? await blobStore.deleteBlob(id: oldID, fileExtension: oldExt)
                    }
                    return updated
                } catch {
                    try? execute("ROLLBACK;", on: db)
                    throw error
                }
            } catch {
                await discardStagedBlobs([newBlobID: sanitizedExt])
                throw error
            }
        }
    }

    /// Reverts a non-destructively edited capture back to its pristine original blob and clears `capture_project_json` (`CAP-P0-03`).
    @discardableResult
    public func revertCaptureProjectToOriginal(
        id: UUID,
        now: Date = Date()
    ) async throws -> WeaveAsset? {
        try await withTrackedWrite {
            managedPublishesInFlight += 1
            defer { managedPublishesInFlight -= 1 }
            if let blobReconciliation {
                _ = try await blobReconciliation.value
            }
            let ownership = try await blobStore.acquireOwnershipLease()
            defer { ownership?.release() }

            let readDB = try await openHandle()
            guard let project = try fetchCaptureProjectRow(id: id, on: readDB) else {
                return nil
            }
            let originalData = try await readManagedBlob(
                id: project.originalBlobID,
                fileExtension: project.originalBlobExtension
            )
            let intermediateToDelete: (UUID, String)? =
                (project.currentBlobID != project.originalBlobID)
                    ? (project.currentBlobID, project.currentBlobExtension)
                    : nil

            let db = try await openHandle()
            try execute("BEGIN IMMEDIATE;", on: db)
            do {
                let stmt = try prepare(
                    """
                    UPDATE assets
                    SET blob_id = ?,
                        blob_ext = ?,
                        capture_project_json = NULL,
                        byte_count = ?,
                        updated_at = ?
                    WHERE id = ?;
                    """,
                    on: db
                )
                defer { sqlite3_finalize(stmt) }
                bindText(project.originalBlobID.uuidString, at: 1, in: stmt)
                bindText(project.originalBlobExtension, at: 2, in: stmt)
                bindInt64(Int64(originalData.count), at: 3, in: stmt)
                bindDouble(now.timeIntervalSince1970, at: 4, in: stmt)
                bindText(id.uuidString, at: 5, in: stmt)
                try stepDone(stmt, on: db)

                let updated = try fetchByID(id, on: db)
                try execute("COMMIT;", on: db)
                if let (oldID, oldExt) = intermediateToDelete {
                    try? await blobStore.deleteBlob(id: oldID, fileExtension: oldExt)
                }
                return updated
            } catch {
                try? execute("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    private func fetchCaptureProjectRow(id: UUID, on db: OpaquePointer) throws -> CaptureProjectRecord? {
        let sql = """
            SELECT blob_id, blob_ext, original_blob_id, original_blob_ext, capture_project_json
            FROM assets
            WHERE id = ? AND storage_kind = 'blob'
            LIMIT 1;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(id.uuidString, at: 1, in: stmt)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_DONE { return nil }
        guard rc == SQLITE_ROW else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
        guard let currentBlobStr = Self.columnText(at: 0, in: stmt),
              let currentBlobID = UUID(uuidString: currentBlobStr) else {
            return nil
        }
        let currentExt = Self.columnText(at: 1, in: stmt) ?? "png"
        let origBlobID = Self.columnText(at: 2, in: stmt).flatMap(UUID.init(uuidString:)) ?? currentBlobID
        let origExt = Self.columnText(at: 3, in: stmt) ?? currentExt
        let projectJSON = Self.columnText(at: 4, in: stmt)
        return CaptureProjectRecord(
            assetID: id,
            currentBlobID: currentBlobID,
            currentBlobExtension: currentExt,
            originalBlobID: origBlobID,
            originalBlobExtension: origExt,
            projectJSON: projectJSON
        )
    }

    /// Take the snapshot while holding the same directory lease as the staged publisher.
    private func referencedBlobIDs() async throws -> Set<UUID> {
        let db = try await openHandle()
        var validBlobIDs = Set<UUID>()
        let stmt = try prepare(
            "SELECT blob_id, original_blob_id FROM assets WHERE blob_id IS NOT NULL OR original_blob_id IS NOT NULL;",
            on: db
        )
        defer { sqlite3_finalize(stmt) }
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                if let raw = Self.columnText(at: 0, in: stmt), let uuid = UUID(uuidString: raw) {
                    validBlobIDs.insert(uuid)
                }
                if let rawOrig = Self.columnText(at: 1, in: stmt), let uuid = UUID(uuidString: rawOrig) {
                    validBlobIDs.insert(uuid)
                }
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
            }
        }
        return validBlobIDs
    }

    // MARK: - Private SQLite Helpers

    private func openHandle() async throws -> OpaquePointer {
        while isCompacting {
            await withCheckedContinuation { continuation in
                compactionWaiters.append(continuation)
            }
        }
        guard let db = connection.pointer else { throw SQLiteRepositoryError.closed }
        return db
    }

    private static func configurePragmas(on db: OpaquePointer, persistent: Bool) throws {
        var pragmas = [
            "PRAGMA foreign_keys = ON;",
            "PRAGMA busy_timeout = 5000;"
        ]
        if persistent {
            pragmas.insert("PRAGMA journal_mode = WAL;", at: 0)
            pragmas.insert("PRAGMA synchronous = NORMAL;", at: 1)
        }
        for sql in pragmas {
            var errMsg: UnsafeMutablePointer<CChar>?
            let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
            let msg = errMsg.map { String(cString: $0) } ?? ""
            sqlite3_free(errMsg)
            if rc != SQLITE_OK {
                throw SQLiteRepositoryError.executionFailed(rc, msg)
            }
        }
    }

    private static func createSchema(on db: OpaquePointer) throws {
        let sql = """
            CREATE TABLE IF NOT EXISTS assets (
                id TEXT PRIMARY KEY,
                kind TEXT NOT NULL,
                scopes_mask INTEGER NOT NULL,
                storage_kind TEXT NOT NULL,
                inline_text TEXT,
                blob_id TEXT,
                blob_ext TEXT,
                bookmark_data BLOB,
                last_known_path TEXT,
                title TEXT NOT NULL,
                search_text TEXT NOT NULL,
                content_fingerprint TEXT NOT NULL UNIQUE,
                source_bundle_id TEXT,
                is_pinned INTEGER NOT NULL,
                source_availability TEXT NOT NULL,
                byte_count INTEGER NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                custom_alias TEXT,
                tags_json TEXT,
                capture_project_json TEXT,
                original_blob_id TEXT,
                original_blob_ext TEXT,
                bundled_file_paths_json TEXT,
                qr_payloads_json TEXT,
                smart_group_mask INTEGER NOT NULL DEFAULT 0,
                pinyin_search TEXT,
                board_ids_json TEXT
            );
            CREATE INDEX IF NOT EXISTS idx_assets_order ON assets(is_pinned DESC, updated_at DESC);
            CREATE INDEX IF NOT EXISTS idx_assets_kind_order ON assets(kind, is_pinned DESC, updated_at DESC);
            CREATE VIRTUAL TABLE IF NOT EXISTS assets_fts USING fts5(
                asset_id UNINDEXED,
                title,
                search_text,
                tokenize = 'unicode61'
            );
            """
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        let msg = errMsg.map { String(cString: $0) } ?? ""
        sqlite3_free(errMsg)
        if rc != SQLITE_OK {
            throw SQLiteRepositoryError.executionFailed(rc, msg)
        }
    }

    private static func migrateSchemaIfNeeded(
        on db: OpaquePointer,
        beforeCommit: (@Sendable () throws -> Void)? = nil
    ) throws {
        let version: Int32 = try {
            var s: OpaquePointer?
            let rc = sqlite3_prepare_v2(db, "PRAGMA user_version;", -1, &s, nil)
            guard rc == SQLITE_OK, let s else {
                throw SQLiteRepositoryError.prepareFailed(rc, lastErrorMessage(db))
            }
            defer { sqlite3_finalize(s) }
            return sqlite3_step(s) == SQLITE_ROW ? Int32(sqlite3_column_int(s, 0)) : 0
        }()
        try Task.checkCancellation()
        guard version < currentSchemaVersion else { return }

        try execStatic("BEGIN IMMEDIATE;", on: db)
        do {
            if version < 2 {
                // Smooth v1 -> v2 migration (`CLP-20`): add custom_alias and tags_json if missing.
                let existingColumns = try tableColumnNames("assets", on: db)
                if !existingColumns.contains("custom_alias") {
                    try execStatic("ALTER TABLE assets ADD COLUMN custom_alias TEXT;", on: db)
                }
                if !existingColumns.contains("tags_json") {
                    try execStatic("ALTER TABLE assets ADD COLUMN tags_json TEXT;", on: db)
                }
            }
            if version < 3 {
                // Smooth v2 -> v3 migration (`CAP-P0-03`): add non-destructive capture project columns if missing.
                let existingColumns = try tableColumnNames("assets", on: db)
                if !existingColumns.contains("capture_project_json") {
                    try execStatic("ALTER TABLE assets ADD COLUMN capture_project_json TEXT;", on: db)
                }
                if !existingColumns.contains("original_blob_id") {
                    try execStatic("ALTER TABLE assets ADD COLUMN original_blob_id TEXT;", on: db)
                }
                if !existingColumns.contains("original_blob_ext") {
                    try execStatic("ALTER TABLE assets ADD COLUMN original_blob_ext TEXT;", on: db)
                }
            }
            if version < 4 {
                // Smooth v3 -> v4 migration (`CLP-P0-01/02/04`): add multi-file bundle, QR payloads,
                // smart-group bitmask, and Pinyin index columns, then backfill existing rows once.
                let existingColumns = try tableColumnNames("assets", on: db)
                if !existingColumns.contains("bundled_file_paths_json") {
                    try execStatic("ALTER TABLE assets ADD COLUMN bundled_file_paths_json TEXT;", on: db)
                }
                if !existingColumns.contains("qr_payloads_json") {
                    try execStatic("ALTER TABLE assets ADD COLUMN qr_payloads_json TEXT;", on: db)
                }
                if !existingColumns.contains("smart_group_mask") {
                    try execStatic("ALTER TABLE assets ADD COLUMN smart_group_mask INTEGER NOT NULL DEFAULT 0;", on: db)
                }
                if !existingColumns.contains("pinyin_search") {
                    try execStatic("ALTER TABLE assets ADD COLUMN pinyin_search TEXT;", on: db)
                }
                try execStatic(
                    "CREATE INDEX IF NOT EXISTS idx_assets_scope_smart ON assets(scopes_mask, smart_group_mask, updated_at DESC);",
                    on: db
                )
                try backfillV4SmartGroupAndPinyinIndex(on: db)
            }
            if version < 5 {
                // Smooth v4 -> v5 migration (`CLP-P1-01`): add custom Pinboard membership column if missing.
                let existingColumns = try tableColumnNames("assets", on: db)
                if !existingColumns.contains("board_ids_json") {
                    try execStatic("ALTER TABLE assets ADD COLUMN board_ids_json TEXT;", on: db)
                }
            }
            if (4..<7).contains(version) {
                try backfillCodeGroup(on: db, includeHTMLText: version < 6)
            }
            try beforeCommit?()
            try execStatic("PRAGMA user_version = \(currentSchemaVersion);", on: db)
            try execStatic("COMMIT;", on: db)
        } catch {
            try? execStatic("ROLLBACK;", on: db)
            throw error
        }
    }

    // v6 added HTML text and initial source file matching. v7 extends the source file registry.
    private static func backfillCodeGroup(on db: OpaquePointer, includeHTMLText: Bool) throws {
        let codeBit = AssetSmartGroupMask.code
        let textCandidate = includeHTMLText
            ? "OR (kind = 'text' AND storage_kind IN ('inline', 'blob') AND inline_text IS NOT NULL)"
            : ""
        var candidates: OpaquePointer?
        let selectSQL = """
            SELECT id, kind, inline_text, last_known_path, bundled_file_paths_json
            FROM assets
            WHERE (smart_group_mask & \(codeBit)) = 0
              AND ((kind = 'file' AND storage_kind = 'external')
                   \(textCandidate));
            """
        let selectResult = sqlite3_prepare_v2(db, selectSQL, -1, &candidates, nil)
        guard selectResult == SQLITE_OK, let candidates else {
            throw SQLiteRepositoryError.prepareFailed(selectResult, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(candidates) }

        var matchedIDs: [String] = []
        var result = sqlite3_step(candidates)
        while result == SQLITE_ROW {
            try Task.checkCancellation()
            if let id = columnText(at: 0, in: candidates) {
                let matches: Bool
                if columnText(at: 1, in: candidates) == AssetKind.file.rawValue {
                    let paths = WeaveAsset.normalizedOrderedPaths(decodeStringListJSON(columnText(at: 4, in: candidates)))
                    let path = columnText(at: 3, in: candidates) ?? ""
                    matches = paths.count <= 1 && SourceCodeLanguage.infer(fromPath: path) != nil
                } else {
                    matches = AssetSmartGroupMask.looksLikeHTMLSource(columnText(at: 2, in: candidates) ?? "")
                }
                if matches { matchedIDs.append(id) }
            }
            result = sqlite3_step(candidates)
        }
        guard result == SQLITE_DONE else {
            throw SQLiteRepositoryError.executionFailed(result, lastErrorMessage(db))
        }

        var update: OpaquePointer?
        let updateSQL = "UPDATE assets SET smart_group_mask = smart_group_mask | \(codeBit) WHERE id = ?;"
        let updateResult = sqlite3_prepare_v2(db, updateSQL, -1, &update, nil)
        guard updateResult == SQLITE_OK, let update else {
            throw SQLiteRepositoryError.prepareFailed(updateResult, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(update) }
        for id in matchedIDs {
            try Task.checkCancellation()
            sqlite3_reset(update)
            let bindResult = id.withCString { sqlite3_bind_text(update, 1, $0, -1, sqliteTransientDestructor) }
            guard bindResult == SQLITE_OK else {
                throw SQLiteRepositoryError.executionFailed(bindResult, lastErrorMessage(db))
            }
            let step = sqlite3_step(update)
            guard step == SQLITE_DONE else {
                throw SQLiteRepositoryError.executionFailed(step, lastErrorMessage(db))
            }
        }
    }

    private static func backfillV4SmartGroupAndPinyinIndex(on db: OpaquePointer) throws {
        var selectStmt: OpaquePointer?
        let selectSQL = """
            SELECT id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, NULL AS board_ids_json, title, search_text
            FROM assets;
            """
        let rc = sqlite3_prepare_v2(db, selectSQL, -1, &selectStmt, nil)
        guard rc == SQLITE_OK, let selectStmt else {
            throw SQLiteRepositoryError.prepareFailed(rc, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(selectStmt) }

        struct RowUpdate {
            let id: String
            let title: String
            let searchText: String
            let smartMask: Int
            let pinyin: String?
        }
        var updates: [RowUpdate] = []
        while true {
            try Task.checkCancellation()
            let step = sqlite3_step(selectStmt)
            if step == SQLITE_ROW {
                let asset = try decodeAsset(from: selectStmt)
                let title = columnText(at: 21, in: selectStmt) ?? asset.preferredDisplayTitle
                let searchText = columnText(at: 22, in: selectStmt) ?? asset.defaultSearchableText
                let mask = AssetSmartGroupMask.compute(for: asset)
                let pinyin = computePinyinSearch(title: title, searchText: searchText)
                updates.append(RowUpdate(
                    id: asset.id.uuidString,
                    title: title,
                    searchText: searchText,
                    smartMask: mask,
                    pinyin: pinyin
                ))
            } else if step == SQLITE_DONE {
                break
            } else {
                throw SQLiteRepositoryError.executionFailed(step, lastErrorMessage(db))
            }
        }
        guard !updates.isEmpty else { return }

        var updateStmt: OpaquePointer?
        let uRC = sqlite3_prepare_v2(
            db,
            "UPDATE assets SET smart_group_mask = ?, pinyin_search = ? WHERE id = ?;",
            -1,
            &updateStmt,
            nil
        )
        guard uRC == SQLITE_OK, let updateStmt else {
            throw SQLiteRepositoryError.prepareFailed(uRC, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(updateStmt) }

        var delFTS: OpaquePointer?
        let dRC = sqlite3_prepare_v2(db, "DELETE FROM assets_fts WHERE asset_id = ?;", -1, &delFTS, nil)
        guard dRC == SQLITE_OK, let delFTS else {
            throw SQLiteRepositoryError.prepareFailed(dRC, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(delFTS) }

        var insFTS: OpaquePointer?
        let iRC = sqlite3_prepare_v2(db, "INSERT INTO assets_fts (asset_id, title, search_text) VALUES (?, ?, ?);", -1, &insFTS, nil)
        guard iRC == SQLITE_OK, let insFTS else {
            throw SQLiteRepositoryError.prepareFailed(iRC, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(insFTS) }

        for row in updates {
            try Task.checkCancellation()
            sqlite3_reset(updateStmt)
            sqlite3_clear_bindings(updateStmt)
            sqlite3_bind_int64(updateStmt, 1, Int64(row.smartMask))
            if let pinyin = row.pinyin {
                _ = pinyin.withCString { ptr in
                    sqlite3_bind_text64(updateStmt, 2, ptr, UInt64(pinyin.utf8.count), sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
            } else {
                sqlite3_bind_null(updateStmt, 2)
            }
            _ = row.id.withCString { ptr in
                sqlite3_bind_text64(updateStmt, 3, ptr, UInt64(row.id.utf8.count), sqliteTransientDestructor, UInt8(SQLITE_UTF8))
            }
            guard sqlite3_step(updateStmt) == SQLITE_DONE else {
                throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), lastErrorMessage(db))
            }

            if let pinyin = row.pinyin, !pinyin.isEmpty {
                sqlite3_reset(delFTS)
                sqlite3_clear_bindings(delFTS)
                _ = row.id.withCString { ptr in
                    sqlite3_bind_text64(delFTS, 1, ptr, UInt64(row.id.utf8.count), sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
                guard sqlite3_step(delFTS) == SQLITE_DONE else {
                    throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), lastErrorMessage(db))
                }

                let combinedSearch = "\(row.searchText)\n\(pinyin)"
                sqlite3_reset(insFTS)
                sqlite3_clear_bindings(insFTS)
                _ = row.id.withCString { ptr in
                    sqlite3_bind_text64(insFTS, 1, ptr, UInt64(row.id.utf8.count), sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
                _ = row.title.withCString { ptr in
                    sqlite3_bind_text64(insFTS, 2, ptr, UInt64(row.title.utf8.count), sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
                _ = combinedSearch.withCString { ptr in
                    sqlite3_bind_text64(insFTS, 3, ptr, UInt64(combinedSearch.utf8.count), sqliteTransientDestructor, UInt8(SQLITE_UTF8))
                }
                guard sqlite3_step(insFTS) == SQLITE_DONE else {
                    throw SQLiteRepositoryError.executionFailed(sqlite3_errcode(db), lastErrorMessage(db))
                }
            }
        }
    }

    private static func execStatic(_ sql: String, on db: OpaquePointer) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        let msg = errMsg.map { String(cString: $0) } ?? ""
        sqlite3_free(errMsg)
        if rc != SQLITE_OK {
            throw SQLiteRepositoryError.executionFailed(rc, msg)
        }
    }

    private static func tableColumnNames(_ table: String, on db: OpaquePointer) throws -> Set<String> {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, "PRAGMA table_info(\(table));", -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else {
            throw SQLiteRepositoryError.prepareFailed(rc, lastErrorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        var names = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let name = columnText(at: 1, in: stmt) {
                names.insert(name)
            }
        }
        return names
    }

    private func fetchStoredTitle(id: UUID, on db: OpaquePointer) throws -> String? {
        let stmt = try prepare("SELECT title FROM assets WHERE id = ? LIMIT 1;", on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(id.uuidString, at: 1, in: stmt)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW {
            return Self.columnText(at: 0, in: stmt)
        } else if rc == SQLITE_DONE {
            return nil
        } else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
    }

    private static func preservedDescriptiveTitle(storedTitle: String?, asset: WeaveAsset) -> String? {
        guard let candidate = storedTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !candidate.isEmpty else {
            return nil
        }
        if let alias = asset.customAlias?.trimmingCharacters(in: .whitespacesAndNewlines),
           !alias.isEmpty,
           candidate == alias {
            return nil
        }
        if candidate == asset.defaultDisplayTitle {
            return nil
        }
        return candidate
    }

    private static func indexedFields(
        for asset: WeaveAsset,
        fallbackTitle: String? = nil,
        supplementalSearchText: String? = nil
    ) -> (title: String, searchText: String) {
        let effectiveTitle: String
        if let alias = asset.customAlias, !alias.isEmpty {
            effectiveTitle = alias
        } else if let fallbackTitle, !fallbackTitle.isEmpty {
            effectiveTitle = fallbackTitle
        } else {
            effectiveTitle = asset.defaultDisplayTitle
        }

        let baseSearch = asset.defaultSearchableText
        var extraParts: [String] = []
        if let supplemental = supplementalSearchText {
            for line in supplemental.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty,
                      !baseSearch.localizedCaseInsensitiveContains(trimmed),
                      !extraParts.contains(where: { $0.localizedCaseInsensitiveContains(trimmed) }) else {
                    continue
                }
                extraParts.append(trimmed)
            }
        }
        if !extraParts.isEmpty {
            return (effectiveTitle, ([baseSearch] + extraParts).joined(separator: "\n"))
        }
        return (effectiveTitle, baseSearch)
    }

    private static func computePinyinSearch(title: String, searchText: String) -> String? {
        let combined = title.isEmpty ? searchText : "\(title)\n\(searchText)"
        return AssetPinyinIndex.searchString(for: combined)
    }

    private func upsertFTSEntry(
        id: UUID,
        title: String,
        searchText: String,
        pinyinSearch: String? = nil,
        on db: OpaquePointer
    ) throws {
        let del = try prepare("DELETE FROM assets_fts WHERE asset_id = ?;", on: db)
        defer { sqlite3_finalize(del) }
        bindText(id.uuidString, at: 1, in: del)
        try stepDone(del, on: db)

        let ftsBody: String
        if let pinyinSearch, !pinyinSearch.isEmpty {
            ftsBody = "\(searchText)\n\(pinyinSearch)"
        } else {
            ftsBody = searchText
        }

        let ins = try prepare("INSERT INTO assets_fts (asset_id, title, search_text) VALUES (?, ?, ?);", on: db)
        defer { sqlite3_finalize(ins) }
        bindText(id.uuidString, at: 1, in: ins)
        bindText(title, at: 2, in: ins)
        bindText(ftsBody, at: 3, in: ins)
        try stepDone(ins, on: db)
    }

    private func fetchByID(_ id: UUID, on db: OpaquePointer) throws -> WeaveAsset? {
        let sql = """
            SELECT id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, board_ids_json
            FROM assets WHERE id = ? LIMIT 1;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(id.uuidString, at: 1, in: stmt)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW {
            return try Self.decodeAsset(from: stmt)
        } else if rc == SQLITE_DONE {
            return nil
        } else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
    }

    private func fetchByFingerprint(_ fingerprint: String, on db: OpaquePointer) throws -> WeaveAsset? {
        let sql = """
            SELECT id, kind, scopes_mask, storage_kind, inline_text, blob_id, blob_ext,
                   bookmark_data, last_known_path, content_fingerprint, source_bundle_id,
                   is_pinned, source_availability, byte_count, created_at, updated_at,
                   custom_alias, tags_json, bundled_file_paths_json, qr_payloads_json, board_ids_json
            FROM assets WHERE content_fingerprint = ? LIMIT 1;
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bindText(fingerprint, at: 1, in: stmt)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW {
            return try Self.decodeAsset(from: stmt)
        } else if rc == SQLITE_DONE {
            return nil
        } else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
    }

    private static func decodeAsset(from stmt: OpaquePointer) throws -> WeaveAsset {
        guard let idStr = columnText(at: 0, in: stmt),
              let id = UUID(uuidString: idStr),
              let kindRaw = columnText(at: 1, in: stmt),
              let kind = AssetKind(rawValue: kindRaw),
              let storageKind = columnText(at: 3, in: stmt),
              let fingerprint = columnText(at: 9, in: stmt),
              let availRaw = columnText(at: 12, in: stmt),
              let availability = SourceAvailability(rawValue: availRaw) else {
            throw SQLiteRepositoryError.corruptRecord("Missing required columns")
        }

        let scopesMask = Int(sqlite3_column_int64(stmt, 2))
        let scopes = decodeScopes(scopesMask)

        let payload: PayloadStorageLocation
        var companionPlainText: String? = nil
        switch storageKind {
        case "inline":
            payload = .inlineText(columnText(at: 4, in: stmt) ?? "")
        case "blob":
            guard let blobStr = columnText(at: 5, in: stmt),
                  let blobID = UUID(uuidString: blobStr) else {
                throw SQLiteRepositoryError.corruptRecord("Invalid blob_id")
            }
            companionPlainText = columnText(at: 4, in: stmt)
            payload = .managedBlob(blobID: blobID, fileExtension: columnText(at: 6, in: stmt) ?? "bin")
        case "external":
            let bookmark = columnBlob(at: 7, in: stmt) ?? Data()
            let lastPath = columnText(at: 8, in: stmt) ?? ""
            payload = .externalReference(bookmarkData: bookmark, lastKnownPath: lastPath)
        default:
            throw SQLiteRepositoryError.corruptRecord("Unknown storage_kind \(storageKind)")
        }

        let customAlias = columnText(at: 16, in: stmt)
        let tags = decodeTagsJSON(columnText(at: 17, in: stmt))
        let bundledFilePaths = decodeStringListJSON(columnText(at: 18, in: stmt))
        let detectedQRPayloads = decodeStringListJSON(columnText(at: 19, in: stmt))
        let boardIDs = decodeUUIDListJSON(columnText(at: 20, in: stmt))

        return WeaveAsset(
            id: id,
            kind: kind,
            scopes: scopes,
            payloadLocation: payload,
            plainText: companionPlainText,
            contentFingerprint: fingerprint,
            sourceBundleID: columnText(at: 10, in: stmt),
            isPinned: sqlite3_column_int64(stmt, 11) != 0,
            sourceAvailability: availability,
            byteCount: sqlite3_column_int64(stmt, 13),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 14)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 15)),
            customAlias: customAlias,
            tags: tags,
            bundledFilePaths: bundledFilePaths,
            detectedQRPayloads: detectedQRPayloads,
            boardIDs: boardIDs
        )
    }

    private static func encodeUUIDListJSON(_ values: [UUID]) -> String? {
        let normalized = WeaveAsset.normalizedBoardIDs(values)
        guard !normalized.isEmpty else { return nil }
        return encodeStringListJSON(normalized.map(\.uuidString))
    }

    private static func decodeUUIDListJSON(_ raw: String?) -> [UUID] {
        WeaveAsset.normalizedBoardIDs(decodeStringListJSON(raw).compactMap(UUID.init(uuidString:)))
    }

    private static func encodeStringListJSON(_ values: [String]) -> String? {
        guard !values.isEmpty,
              let data = try? JSONEncoder().encode(values),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }

    private static func decodeStringListJSON(_ raw: String?) -> [String] {
        guard let raw, let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return decoded
    }

    private static func encodeTagsJSON(_ tags: [String]) -> String? {
        let cleaned = WeaveAsset.normalizedTags(tags)
        guard !cleaned.isEmpty,
              let data = try? JSONEncoder().encode(cleaned),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }

    private static func decodeTagsJSON(_ raw: String?) -> [String] {
        guard let raw, let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return WeaveAsset.normalizedTags(decoded)
    }

    private func execute(_ sql: String, on db: OpaquePointer) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        let msg = errMsg.map { String(cString: $0) } ?? ""
        sqlite3_free(errMsg)
        if rc != SQLITE_OK {
            throw SQLiteRepositoryError.executionFailed(rc, msg)
        }
    }

    private func prepare(_ sql: String, on db: OpaquePointer) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else {
            throw SQLiteRepositoryError.prepareFailed(rc, Self.lastErrorMessage(db))
        }
        return stmt
    }

    private func stepDone(_ stmt: OpaquePointer, on db: OpaquePointer) throws {
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
    }

    private func bindText(_ value: String, at index: Int32, in stmt: OpaquePointer) {
        let byteCount = UInt64(value.utf8.count)
        _ = value.withCString { ptr in
            sqlite3_bind_text64(stmt, index, ptr, byteCount, sqliteTransientDestructor, UInt8(SQLITE_UTF8))
        }
    }

    private func bindOptionalText(_ value: String?, at index: Int32, in stmt: OpaquePointer) {
        if let value {
            bindText(value, at: index, in: stmt)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindBlob(_ data: Data, at index: Int32, in stmt: OpaquePointer) {
        if data.isEmpty {
            sqlite3_bind_zeroblob(stmt, index, 0)
        } else {
            _ = data.withUnsafeBytes { raw in
                sqlite3_bind_blob(stmt, index, raw.baseAddress, Int32(raw.count), sqliteTransientDestructor)
            }
        }
    }

    private func bindInt64(_ value: Int64, at index: Int32, in stmt: OpaquePointer) {
        sqlite3_bind_int64(stmt, index, value)
    }

    private func bindDouble(_ value: Double, at index: Int32, in stmt: OpaquePointer) {
        sqlite3_bind_double(stmt, index, value)
    }

    private static func columnText(at index: Int32, in stmt: OpaquePointer) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        let count = Int(sqlite3_column_bytes(stmt, index))
        return String(decoding: UnsafeBufferPointer(start: ptr, count: count), as: UTF8.self)
    }

    private static func columnBlob(at index: Int32, in stmt: OpaquePointer) -> Data? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, index))
        guard count > 0, let bytes = sqlite3_column_blob(stmt, index) else { return Data() }
        return Data(bytes: bytes, count: count)
    }

    private static func lastErrorMessage(_ db: OpaquePointer) -> String {
        sqlite3_errmsg(db).map { String(cString: $0) } ?? "SQLite error"
    }

    private static func scopeBit(for scope: RetentionScope) -> Int {
        switch scope {
        case .clipboardHistory: 1 << 0
        case .deskResident: 1 << 1
        case .captureHistory: 1 << 2
        }
    }

    private static func encodeScopes(_ scopes: Set<RetentionScope>) -> Int {
        scopes.reduce(0) { $0 | scopeBit(for: $1) }
    }

    private static func decodeScopes(_ mask: Int) -> Set<RetentionScope> {
        var result = Set<RetentionScope>()
        if (mask & scopeBit(for: .clipboardHistory)) != 0 { result.insert(.clipboardHistory) }
        if (mask & scopeBit(for: .deskResident)) != 0 { result.insert(.deskResident) }
        if (mask & scopeBit(for: .captureHistory)) != 0 { result.insert(.captureHistory) }
        return result
    }

    private static func escapeLike(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private static func isPureASCIITokenQuery(_ query: String) -> Bool {
        var sawAlnum = false
        for scalar in query.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            guard scalar.isASCII && CharacterSet.alphanumerics.contains(scalar) else { return false }
            sawAlnum = true
        }
        return sawAlnum
    }

    private static func isPureTokenOrWhitespaceQuery(_ query: String) -> Bool {
        var sawAlnum = false
        for scalar in query.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            guard CharacterSet.alphanumerics.contains(scalar) else { return false }
            sawAlnum = true
        }
        return sawAlnum
    }

    private static func buildFTSMatchExpression(for query: String) -> String? {
        let tokens = query
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        return tokens.map { "\"\($0)\"*" }.joined(separator: " AND ")
    }
}
