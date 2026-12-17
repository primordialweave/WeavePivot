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

public enum ClipboardHistoryRemoval: Equatable, Sendable {
    case all
    case unpinned
    case since(Date)
    case source(String)

    public func includes(_ asset: WeaveAsset) -> Bool {
        switch self {
        case .all: true
        case .unpinned: !asset.isPinned(in: .clipboardHistory)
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

    static let sqliteTransientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    final class ConnectionBox: @unchecked Sendable {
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

    static let compactionQueue = DispatchQueue(
        label: "com.willxue.pw.weavepivot.sqlite.compaction",
        qos: .utility
    )

    public static let currentSchemaVersion: Int32 = 9

    public nonisolated let mode: Mode
    public nonisolated let blobStore: ManagedBlobStore
    let connection: ConnectionBox
    var managedPublishesInFlight = 0
    var inFlightWriteCount = 0
    var writeDrainWaiters: [CheckedContinuation<Void, Never>] = []
    var writeGateHookForTesting: (@Sendable () async -> Void)?
    var onMergeMigrationAttempt: (@Sendable (Int) async throws -> Void)?
    var mergeAttemptCount = 0
    var blobReconciliation: Task<Int, Error>?
    var clipboardBlobsPendingRemoval: [UUID: String] = [:]
    var isCompacting = false
    var compactionWaiters: [CheckedContinuation<Void, Never>] = []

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

    public enum OpenStage: Sendable, Equatable {
        case beforeOpen
        case afterOpenBeforeSchema
        case beforeMigrate
        case afterMigrate
    }

    public struct OpenHooks: Sendable {
        /// Synchronous hook invoked directly on the `.utility` worker thread (safe for `Thread.isMainThread` assertions).
        public var onWorkerStage: (@Sendable (OpenStage) -> Void)?
        /// Optional async gate awaited between stages inside the detached task for deterministic cancellation/race tests.
        public var onStageGate: (@Sendable (OpenStage) async throws -> Void)?
        /// Optional synchronous failure/inspection hook invoked inside the atomic schema migration transaction before COMMIT.
        public var beforeMigrationCommit: (@Sendable () throws -> Void)?
        /// Optional async hook invoked on each `mergeMigrationRecords` attempt for deterministic retry/race tests.
        public var onMergeMigrationAttempt: (@Sendable (Int) async throws -> Void)?

        public init(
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
            Self.hardenDatabasePermissions(for: mode)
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

    public static func openAsync(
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
                Self.hardenDatabasePermissions(for: mode)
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
            var leafDirInfo = stat()
            if lstat(dir.path, &leafDirInfo) == 0 {
                guard (leafDirInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
                    throw SQLiteRepositoryError.openFailed(SQLITE_CANTOPEN, "Database directory must not be a symbolic link")
                }
            } else if errno != ENOENT {
                throw SQLiteRepositoryError.openFailed(SQLITE_CANTOPEN, "Unable to inspect database directory")
            }
            try FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            guard let resolvedDirectory = realpath(dir.path, nil) else {
                throw SQLiteRepositoryError.openFailed(SQLITE_CANTOPEN, "Unable to resolve database directory")
            }
            defer { free(resolvedDirectory) }
            let resolvedDirString = String(cString: resolvedDirectory)
            guard Self.hardenPrivateDirectory(atPath: resolvedDirString) else {
                throw SQLiteRepositoryError.openFailed(SQLITE_CANTOPEN, "Database directory ownership or permission check failed")
            }
            let resolvedPath = resolvedDirString + "/" + databaseURL.lastPathComponent
            for candidate in [resolvedPath, resolvedPath + "-wal", resolvedPath + "-shm"] {
                var fileInfo = stat()
                if lstat(candidate, &fileInfo) == 0 {
                    guard (fileInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
                        throw SQLiteRepositoryError.openFailed(SQLITE_CANTOPEN, "Database path must not be a symbolic link")
                    }
                } else if errno != ENOENT {
                    throw SQLiteRepositoryError.openFailed(SQLITE_CANTOPEN, "Unable to inspect database path")
                }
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
        Self.hardenDatabasePermissions(for: mode)
        return ConnectionBox(pointer: handle)
    }

    private nonisolated static func hardenPrivateDirectory(atPath path: String) -> Bool {
        let dirFD = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard dirFD >= 0 else { return false }
        defer { Darwin.close(dirFD) }
        var info = stat()
        guard Darwin.fstat(dirFD, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              info.st_uid == Darwin.geteuid() else {
            return false
        }
        return Darwin.fchmod(dirFD, mode_t(0o700)) == 0
    }

    private nonisolated static func hardenDatabasePermissions(for mode: Mode) {
        guard case .persistent(let databaseURL) = mode, databaseURL.isFileURL else { return }
        let dir = databaseURL.deletingLastPathComponent()
        var leafDirInfo = stat()
        guard lstat(dir.path, &leafDirInfo) == 0,
              (leafDirInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
            return
        }
        guard let resolvedDirectoryPtr = realpath(dir.path, nil) else { return }
        defer { free(resolvedDirectoryPtr) }
        let resolvedDirectory = String(cString: resolvedDirectoryPtr)
        guard Self.hardenPrivateDirectory(atPath: resolvedDirectory) else { return }
        let basePath = resolvedDirectory + "/" + databaseURL.lastPathComponent
        let currentUID = Darwin.geteuid()
        for candidate in [basePath, basePath + "-wal", basePath + "-shm"] {
            let fd = Darwin.open(candidate, O_RDONLY | O_NOFOLLOW)
            guard fd >= 0 else { continue }
            defer { Darwin.close(fd) }
            var info = stat()
            guard Darwin.fstat(fd, &info) == 0,
                  (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
                  info.st_uid == currentUID else {
                continue
            }
            _ = Darwin.fchmod(fd, mode_t(0o600))
        }
    }

    private nonisolated static func configureAndCreateSchema(on box: ConnectionBox, persistent: Bool) throws {
        try box.withPointer { db in
            guard let db else { throw SQLiteRepositoryError.closed }
            if persistent { _ = try Self.checkedSchemaVersion(on: db) }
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
        if let repo = WeaveBoundaryDiagnostics.run(
            domain: .sqlite,
            operation: "repository.openMemoryFallback",
            { try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore) }
        ) {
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

    func withTrackedWrite<T>(_ operation: () async throws -> T) async rethrows -> T {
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

    func discardStagedBlobs(_ blobs: [UUID: String]) async {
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

    // MARK: - Private SQLite Helpers

    func openHandle() async throws -> OpaquePointer {
        while isCompacting {
            await withCheckedContinuation { continuation in
                compactionWaiters.append(continuation)
            }
        }
        guard let db = connection.pointer else { throw SQLiteRepositoryError.closed }
        return db
    }

    func execute(_ sql: String, on db: OpaquePointer) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        let msg = errMsg.map { String(cString: $0) } ?? ""
        sqlite3_free(errMsg)
        if rc != SQLITE_OK {
            throw SQLiteRepositoryError.executionFailed(rc, msg)
        }
    }

    func rollbackTransaction(on db: OpaquePointer, operation: String) {
        WeaveBoundaryDiagnostics.run(domain: .sqlite, operation: operation) {
            try execute("ROLLBACK;", on: db)
        }
    }

    func prepare(_ sql: String, on db: OpaquePointer) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else {
            throw SQLiteRepositoryError.prepareFailed(rc, Self.lastErrorMessage(db))
        }
        return stmt
    }

    func stepDone(_ stmt: OpaquePointer, on db: OpaquePointer) throws {
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            throw SQLiteRepositoryError.executionFailed(rc, Self.lastErrorMessage(db))
        }
    }

    func bindText(_ value: String, at index: Int32, in stmt: OpaquePointer) {
        let byteCount = UInt64(value.utf8.count)
        _ = value.withCString { ptr in
            sqlite3_bind_text64(stmt, index, ptr, byteCount, Self.sqliteTransientDestructor, UInt8(SQLITE_UTF8))
        }
    }

    func bindOptionalText(_ value: String?, at index: Int32, in stmt: OpaquePointer) {
        if let value {
            bindText(value, at: index, in: stmt)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    func bindBlob(_ data: Data, at index: Int32, in stmt: OpaquePointer) {
        if data.isEmpty {
            sqlite3_bind_zeroblob(stmt, index, 0)
        } else {
            _ = data.withUnsafeBytes { raw in
                sqlite3_bind_blob(stmt, index, raw.baseAddress, Int32(raw.count), Self.sqliteTransientDestructor)
            }
        }
    }

    func bindInt64(_ value: Int64, at index: Int32, in stmt: OpaquePointer) {
        sqlite3_bind_int64(stmt, index, value)
    }

    func bindDouble(_ value: Double, at index: Int32, in stmt: OpaquePointer) {
        sqlite3_bind_double(stmt, index, value)
    }

    static func columnText(at index: Int32, in stmt: OpaquePointer) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        let count = Int(sqlite3_column_bytes(stmt, index))
        return String(decoding: UnsafeBufferPointer(start: ptr, count: count), as: UTF8.self)
    }

    static func columnBlob(at index: Int32, in stmt: OpaquePointer) -> Data? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, index))
        guard count > 0, let bytes = sqlite3_column_blob(stmt, index) else { return Data() }
        return Data(bytes: bytes, count: count)
    }

    static func lastErrorMessage(_ db: OpaquePointer) -> String {
        sqlite3_errmsg(db).map { String(cString: $0) } ?? "SQLite error"
    }

    static func scopeBit(for scope: RetentionScope) -> Int {
        switch scope {
        case .clipboardHistory: 1 << 0
        case .deskResident: 1 << 1
        case .captureHistory: 1 << 2
        }
    }

    static func encodeScopes(_ scopes: Set<RetentionScope>) -> Int {
        scopes.reduce(0) { $0 | scopeBit(for: $1) }
    }

    static func decodeScopes(_ mask: Int) -> Set<RetentionScope> {
        var result = Set<RetentionScope>()
        if (mask & scopeBit(for: .clipboardHistory)) != 0 { result.insert(.clipboardHistory) }
        if (mask & scopeBit(for: .deskResident)) != 0 { result.insert(.deskResident) }
        if (mask & scopeBit(for: .captureHistory)) != 0 { result.insert(.captureHistory) }
        return result
    }

    static func escapeLike(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    static func isPureASCIITokenQuery(_ query: String) -> Bool {
        var sawAlnum = false
        for scalar in query.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            guard scalar.isASCII && CharacterSet.alphanumerics.contains(scalar) else { return false }
            sawAlnum = true
        }
        return sawAlnum
    }

    static func isPureTokenOrWhitespaceQuery(_ query: String) -> Bool {
        var sawAlnum = false
        for scalar in query.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            guard CharacterSet.alphanumerics.contains(scalar) else { return false }
            sawAlnum = true
        }
        return sawAlnum
    }

    static func buildFTSMatchExpression(for query: String) -> String? {
        let tokens = query
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        return tokens.map { "\"\($0)\"*" }.joined(separator: " AND ")
    }
}
