import CryptoKit
import Darwin
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public enum ManagedBlobStoreError: Error, Equatable, Sendable {
    case invalidRoot
    case notOwned
    case unsafeFile
    case sizeLimitExceeded
    case missingBlob
    case corruptBlob
    case posix(Int32)
}

/// POSIX-hardened owned binary blob pool (ADR-006, ADR-009, ADR-020).
/// Strictly isolates WeavePivot-managed binary payloads (`<UUID>.<ext>`) via open directory
/// descriptors + `O_NOFOLLOW` + atomic `renameat` and supports zero-disk `.memoryOnly` mode.
public actor ManagedBlobStore {
    public enum Mode: Sendable, Equatable {
        case persistent(rootURL: URL)
        case memoryOnly
    }

    struct OwnershipLease: Sendable {
        fileprivate let descriptor: Int32

        func release() {
            Darwin.close(descriptor)
        }
    }

    private struct MemoryBlob {
        let filename: String
        let data: Data
        let digest: String
    }

    public nonisolated let mode: Mode
    public nonisolated let maxPayloadBytes: Int
    private var directoryFD: Int32 = -1
    private var memoryBlobs: [UUID: MemoryBlob] = [:]

    public init(
        mode: Mode,
        maxPayloadBytes: Int = Int(UserSettings.defaultManagedBlobSoftLimitBytes)
    ) throws {
        guard maxPayloadBytes > 0 else {
            throw ManagedBlobStoreError.sizeLimitExceeded
        }
        self.mode = mode
        self.maxPayloadBytes = maxPayloadBytes
        if case .persistent(let rootURL) = mode {
            self.directoryFD = try Self.openOwnedRoot(rootURL)
        }
    }

    /// Non-throwing initializer for pure in-memory fallback storage.
    public init(memoryOnlyWithMaxPayloadBytes maxPayloadBytes: Int = Int(UserSettings.defaultManagedBlobSoftLimitBytes)) {
        self.mode = .memoryOnly
        self.maxPayloadBytes = max(1, maxPayloadBytes)
    }

    /// Asynchronously opens a `ManagedBlobStore` off the caller's actor (such as `@MainActor`)
    /// inside a `.utility` detached task with cooperative cancellation propagation.
    public static func openAsync(
        mode: Mode,
        maxPayloadBytes: Int = Int(UserSettings.defaultManagedBlobSoftLimitBytes)
    ) async throws -> ManagedBlobStore {
        try Task.checkCancellation()
        let worker = Task.detached(priority: .utility) { () throws -> ManagedBlobStore in
            try Task.checkCancellation()
            return try ManagedBlobStore(mode: mode, maxPayloadBytes: maxPayloadBytes)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    deinit {
        if directoryFD >= 0 {
            Darwin.close(directoryFD)
        }
    }

    public static func sanitizeExtension(_ raw: String) -> String {
        let lower = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let filtered = String(lower.unicodeScalars.filter { scalar in
            (scalar.value >= 97 && scalar.value <= 122) || (scalar.value >= 48 && scalar.value <= 57)
        }.prefix(8))
        return filtered.isEmpty ? "bin" : filtered
    }

    public static func blobFilename(id: UUID, fileExtension: String) -> String {
        "\(id.uuidString).\(sanitizeExtension(fileExtension))"
    }

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Locks this Blob directory across repository instances and processes. Use a separate open
    /// file description for each acquisition so two tasks sharing the same actor still contend.
    func acquireOwnershipLease() async throws -> OwnershipLease? {
        guard case .persistent = mode else { return nil }
        guard directoryFD >= 0 else { throw ManagedBlobStoreError.invalidRoot }
        let descriptor = openat(directoryFD, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw ManagedBlobStoreError.posix(errno) }
        var acquired = false
        defer {
            if !acquired { Darwin.close(descriptor) }
        }

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(10)
        while true {
            try Task.checkCancellation()
            if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
                acquired = true
                return OwnershipLease(descriptor: descriptor)
            }
            switch errno {
            case EINTR:
                continue
            case EWOULDBLOCK:
                let now = clock.now
                guard now < deadline else { throw ManagedBlobStoreError.posix(ETIMEDOUT) }
                try await clock.sleep(until: min(deadline, now + .milliseconds(25)))
            default:
                throw ManagedBlobStoreError.posix(errno)
            }
        }
    }

    public func writeBlob(id: UUID, data: Data, fileExtension: String) throws -> String {
        guard data.count <= maxPayloadBytes else {
            throw ManagedBlobStoreError.sizeLimitExceeded
        }
        let filename = Self.blobFilename(id: id, fileExtension: fileExtension)
        let digest = Self.sha256Hex(of: data)

        switch mode {
        case .memoryOnly:
            memoryBlobs[id] = MemoryBlob(filename: filename, data: data, digest: digest)
            return digest
        case .persistent:
            guard directoryFD >= 0 else { throw ManagedBlobStoreError.invalidRoot }
            try Self.writeAtomic(data, name: filename, directoryFD: directoryFD)
            return digest
        }
    }

    public func readBlob(id: UUID, fileExtension: String) throws -> Data {
        let filename = Self.blobFilename(id: id, fileExtension: fileExtension)
        switch mode {
        case .memoryOnly:
            guard let entry = memoryBlobs[id], entry.filename == filename else {
                throw ManagedBlobStoreError.missingBlob
            }
            return entry.data
        case .persistent:
            guard directoryFD >= 0 else { throw ManagedBlobStoreError.invalidRoot }
            return try Self.readRegularFile(name: filename, directoryFD: directoryFD, limit: maxPayloadBytes)
        }
    }

    public func deleteBlob(id: UUID, fileExtension: String) throws {
        let filename = Self.blobFilename(id: id, fileExtension: fileExtension)
        switch mode {
        case .memoryOnly:
            memoryBlobs.removeValue(forKey: id)
        case .persistent:
            guard directoryFD >= 0 else { throw ManagedBlobStoreError.invalidRoot }
            var info = stat()
            if fstatat(directoryFD, filename, &info, AT_SYMLINK_NOFOLLOW) != 0 {
                if errno == ENOENT { return }
                throw ManagedBlobStoreError.posix(errno)
            }
            try Self.requireRegularFile(filename, directoryFD: directoryFD)
            guard unlinkat(directoryFD, filename, 0) == 0 else {
                throw ManagedBlobStoreError.posix(errno)
            }
        }
    }

    /// Returns the POSIX-verified file URL for an existing persistent managed blob, or `nil` in `.memoryOnly` mode.
    public func existingBlobURL(id: UUID, fileExtension: String) -> URL? {
        guard case .persistent(let rootURL) = mode, directoryFD >= 0 else { return nil }
        let filename = Self.blobFilename(id: id, fileExtension: fileExtension)
        guard (try? Self.requireRegularFile(filename, directoryFD: directoryFD)) != nil else {
            return nil
        }
        return rootURL.appendingPathComponent(filename)
    }

    public func clearAll() throws {
        switch mode {
        case .memoryOnly:
            memoryBlobs.removeAll()
        case .persistent:
            guard directoryFD >= 0 else { throw ManagedBlobStoreError.invalidRoot }
            var firstError: (any Error)?
            for name in try Self.listEntries(directoryFD) {
                guard Self.parseGeneratedName(name) != nil else {
                    if firstError == nil { firstError = ManagedBlobStoreError.notOwned }
                    continue
                }
                do {
                    try Self.requireRegularFile(name, directoryFD: directoryFD)
                    guard unlinkat(directoryFD, name, 0) == 0 else {
                        throw ManagedBlobStoreError.posix(errno)
                    }
                } catch {
                    if firstError == nil { firstError = error }
                }
            }
            if let firstError {
                throw firstError
            }
        }
    }

    /// Reclaims any `.pending` temp files or `<UUID>.<ext>` blobs not in `validIDs`.
    public func reconcileOrphanedBlobs(keeping validIDs: Set<UUID>) throws -> Int {
        switch mode {
        case .memoryOnly:
            let before = memoryBlobs.count
            memoryBlobs = memoryBlobs.filter { validIDs.contains($0.key) }
            return before - memoryBlobs.count
        case .persistent:
            guard directoryFD >= 0 else { throw ManagedBlobStoreError.invalidRoot }
            var removed = 0
            for name in try Self.listEntries(directoryFD) {
                guard let (uuid, isPending) = Self.parseGeneratedName(name) else { continue }
                if isPending || !validIDs.contains(uuid) {
                    try Self.requireRegularFile(name, directoryFD: directoryFD)
                    guard unlinkat(directoryFD, name, 0) == 0 else {
                        throw ManagedBlobStoreError.posix(errno)
                    }
                    removed += 1
                }
            }
            return removed
        }
    }

    public func totalManagedBytes() throws -> Int64 {
        switch mode {
        case .memoryOnly:
            return memoryBlobs.values.reduce(0) { $0 + Int64($1.data.count) }
        case .persistent:
            guard directoryFD >= 0 else { throw ManagedBlobStoreError.invalidRoot }
            var total: Int64 = 0
            for name in try Self.listEntries(directoryFD) {
                guard Self.parseGeneratedName(name) != nil else { continue }
                var info = stat()
                guard fstatat(directoryFD, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
                guard (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
                      info.st_nlink == 1,
                      info.st_uid == getuid() else {
                    continue
                }
                total += Int64(max(0, info.st_size))
            }
            return total
        }
    }

    // MARK: - POSIX Helpers

    private static func openOwnedRoot(_ root: URL) throws -> Int32 {
        guard root.isFileURL else { throw ManagedBlobStoreError.invalidRoot }
        let fileManager = FileManager.default
        var info = stat()
        if lstat(root.path, &info) != 0 {
            guard errno == ENOENT else { throw ManagedBlobStoreError.invalidRoot }
            try fileManager.createDirectory(
                at: root,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw ManagedBlobStoreError.invalidRoot }
        guard fstat(fd, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              info.st_uid == getuid() else {
            Darwin.close(fd)
            throw ManagedBlobStoreError.invalidRoot
        }
        if (info.st_mode & 0o077) != 0 {
            guard fchmod(fd, mode_t(0o700)) == 0,
                  fstat(fd, &info) == 0,
                  (info.st_mode & 0o077) == 0 else {
                Darwin.close(fd)
                throw ManagedBlobStoreError.invalidRoot
            }
        }
        return fd
    }

    private static func listEntries(_ directoryFD: Int32) throws -> [String] {
        let fd = openat(directoryFD, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw ManagedBlobStoreError.posix(errno) }
        guard let stream = fdopendir(fd) else {
            Darwin.close(fd)
            throw ManagedBlobStoreError.posix(errno)
        }
        defer { closedir(stream) }

        var names: [String] = []
        errno = 0
        while let entry = readdir(stream) {
            let name = withUnsafePointer(to: entry.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { cStr in
                    String(cString: cStr)
                }
            }
            if name != "." && name != ".." {
                names.append(name)
            }
        }
        guard errno == 0 else { throw ManagedBlobStoreError.posix(errno) }
        return names.sorted()
    }

    private static func parseGeneratedName(_ name: String) -> (uuid: UUID, isPending: Bool)? {
        if name.hasPrefix(".pending."), name.hasSuffix(".tmp") {
            let inner = String(name.dropFirst(".pending.".count).dropLast(".tmp".count))
            let parts = inner.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 3 else { return nil }
            let stem = String(parts[0])
            let ext = String(parts[1])
            let nonce = String(parts[2])
            guard let uuid = UUID(uuidString: stem), uuid.uuidString == stem,
                  ext == sanitizeExtension(ext),
                  let nonceUUID = UUID(uuidString: nonce), nonceUUID.uuidString == nonce else {
                return nil
            }
            return (uuid, true)
        }
        let components = name.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard components.count == 2 else { return nil }
        let stem = String(components[0])
        let ext = String(components[1])
        guard let uuid = UUID(uuidString: stem), uuid.uuidString == stem else { return nil }
        if ext == "pending" {
            return (uuid, true)
        }
        guard ext == sanitizeExtension(ext) else { return nil }
        return (uuid, false)
    }

    private static func requireRegularFile(_ name: String, directoryFD: Int32) throws {
        var info = stat()
        guard fstatat(directoryFD, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw ManagedBlobStoreError.posix(errno)
        }
        guard (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_nlink == 1,
              info.st_uid == getuid() else {
            throw ManagedBlobStoreError.unsafeFile
        }
    }

    private static func readRegularFile(name: String, directoryFD: Int32, limit: Int) throws -> Data {
        var info = stat()
        if fstatat(directoryFD, name, &info, AT_SYMLINK_NOFOLLOW) != 0 {
            if errno == ENOENT { throw ManagedBlobStoreError.missingBlob }
            throw ManagedBlobStoreError.posix(errno)
        }
        try requireRegularFile(name, directoryFD: directoryFD)
        let fd = openat(directoryFD, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw ManagedBlobStoreError.posix(errno) }
        defer { Darwin.close(fd) }

        guard fstat(fd, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_nlink == 1,
              info.st_uid == getuid(),
              info.st_size >= 0,
              info.st_size <= limit else {
            throw ManagedBlobStoreError.unsafeFile
        }

        var data = Data(count: Int(info.st_size))
        if !data.isEmpty {
            try data.withUnsafeMutableBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return }
                var offset = 0
                while offset < rawBuffer.count {
                    let count = Darwin.read(fd, base.advanced(by: offset), rawBuffer.count - offset)
                    if count < 0 && errno == EINTR { continue }
                    guard count > 0 else { throw ManagedBlobStoreError.corruptBlob }
                    offset += count
                }
            }
        }
        return data
    }

    private static func writeAtomic(_ bytes: Data, name: String, directoryFD: Int32) throws {
        do {
            try POSIXAtomicFileStore.writeAtomic(
                bytes,
                fileName: name,
                directoryFD: directoryFD,
                filePermissions: mode_t(0o600),
                tempPrefix: ".pending."
            )
        } catch POSIXAtomicFileStoreError.symlinkOrNonRegularFile {
            throw ManagedBlobStoreError.unsafeFile
        } catch POSIXAtomicFileStoreError.posix(let err) {
            throw ManagedBlobStoreError.posix(err)
        }
    }
}
