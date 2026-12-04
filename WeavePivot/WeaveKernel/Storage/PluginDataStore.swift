import Darwin
import Foundation

public enum PluginDataStoreError: Error, Equatable, Sendable {
    case invalidRelativePath(String)
    case fileTooLarge(Int)
    case symlinkRejected(String)
    case fileNotFound(String)
    case ioFailure(Int32)
}

/// Isolated per-plugin managed data directory (`~/Library/Application Support/WeavePivot/PluginData/<pluginID>/`).
/// Uses POSIX Directory FD + `O_NOFOLLOW` + atomic rename (`0o700` dir / `0o600` file), strictly rejecting
/// path traversal and symlinks while guaranteeing uninstall cleanup never touches external user files (`ADR-006`).
public actor PluginDataStore {
    public enum Mode: Sendable, Equatable {
        case persistent(rootDirectoryURL: URL)
        case ephemeral
    }

    public static let maxSingleFileBytes = 4 * 1024 * 1024

    public let mode: Mode
    private var memoryFiles: [String: [String: Data]] = [:]

    public init(mode: Mode) {
        self.mode = mode
    }

    public static func defaultRootDirectoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport
            .appendingPathComponent("WeavePivot", isDirectory: true)
            .appendingPathComponent("PluginData", isDirectory: true)
    }

    public static func sanitizedDirectoryName(for pluginID: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        let cleaned = String(pluginID.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return trimmed.isEmpty ? "plugin" : trimmed
    }

    public static func validatedRelativeFilename(_ relativePath: String) throws -> String {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"),
              !trimmed.hasPrefix("."),
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains(".."),
              !trimmed.contains("\0") else {
            throw PluginDataStoreError.invalidRelativePath(relativePath)
        }
        return trimmed
    }

    public func readFile(pluginID: String, relativePath: String) throws -> Data {
        let filename = try Self.validatedRelativeFilename(relativePath)
        switch mode {
        case .ephemeral:
            guard let data = memoryFiles[pluginID]?[filename] else {
                throw PluginDataStoreError.fileNotFound(filename)
            }
            return data

        case .persistent(let rootURL):
            let pluginDir = rootURL.appendingPathComponent(Self.sanitizedDirectoryName(for: pluginID), isDirectory: true)
            let dirFD = Darwin.open(pluginDir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard dirFD >= 0 else {
                let err = errno
                if err == ENOENT { throw PluginDataStoreError.fileNotFound(filename) }
                if err == ELOOP { throw PluginDataStoreError.symlinkRejected(pluginDir.lastPathComponent) }
                throw PluginDataStoreError.ioFailure(err)
            }
            defer { Darwin.close(dirFD) }

            let fd = openat(dirFD, filename, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else {
                let err = errno
                if err == ENOENT { throw PluginDataStoreError.fileNotFound(filename) }
                if err == ELOOP { throw PluginDataStoreError.symlinkRejected(filename) }
                throw PluginDataStoreError.ioFailure(err)
            }
            defer { Darwin.close(fd) }

            var st = stat()
            guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
                throw PluginDataStoreError.symlinkRejected(filename)
            }
            if st.st_size > Self.maxSingleFileBytes {
                throw PluginDataStoreError.fileTooLarge(Int(st.st_size))
            }

            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 16_384)
            while true {
                let count = Darwin.read(fd, &buffer, buffer.count)
                if count < 0 && errno == EINTR { continue }
                if count < 0 { throw PluginDataStoreError.ioFailure(errno) }
                if count == 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
            return data
        }
    }

    public func writeFile(_ data: Data, pluginID: String, relativePath: String) throws {
        let filename = try Self.validatedRelativeFilename(relativePath)
        guard data.count <= Self.maxSingleFileBytes else {
            throw PluginDataStoreError.fileTooLarge(data.count)
        }
        switch mode {
        case .ephemeral:
            memoryFiles[pluginID, default: [:]][filename] = data

        case .persistent(let rootURL):
            try FileManager.default.createDirectory(
                at: rootURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let pluginDir = rootURL.appendingPathComponent(Self.sanitizedDirectoryName(for: pluginID), isDirectory: true)
            try FileManager.default.createDirectory(
                at: pluginDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )

            let dirFD = Darwin.open(pluginDir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard dirFD >= 0 else {
                let err = errno
                if err == ELOOP { throw PluginDataStoreError.symlinkRejected(pluginDir.lastPathComponent) }
                throw PluginDataStoreError.ioFailure(err)
            }
            defer { Darwin.close(dirFD) }

            var dirStat = stat()
            guard fstat(dirFD, &dirStat) == 0,
                  (dirStat.st_mode & S_IFMT) == S_IFDIR,
                  dirStat.st_uid == geteuid() else {
                throw PluginDataStoreError.ioFailure(EPERM)
            }
            if (dirStat.st_mode & 0o077) != 0 {
                _ = fchmod(dirFD, mode_t(0o700))
            }

            var existingStat = stat()
            if fstatat(dirFD, filename, &existingStat, AT_SYMLINK_NOFOLLOW) == 0 {
                guard (existingStat.st_mode & S_IFMT) == S_IFREG else {
                    throw PluginDataStoreError.symlinkRejected(filename)
                }
            }

            let tempName = ".\(filename).\(UUID().uuidString).tmp"
            let tempFD = openat(dirFD, tempName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
            guard tempFD >= 0 else {
                throw PluginDataStoreError.ioFailure(errno)
            }
            var renamed = false
            defer {
                Darwin.close(tempFD)
                if !renamed { _ = unlinkat(dirFD, tempName, 0) }
            }

            if !data.isEmpty {
                try data.withUnsafeBytes { rawBuffer in
                    guard let base = rawBuffer.baseAddress else { return }
                    var offset = 0
                    while offset < rawBuffer.count {
                        let count = Darwin.write(tempFD, base.advanced(by: offset), rawBuffer.count - offset)
                        if count < 0 && errno == EINTR { continue }
                        guard count > 0 else {
                            throw PluginDataStoreError.ioFailure(errno == 0 ? EIO : errno)
                        }
                        offset += count
                    }
                }
            }
            guard fsync(tempFD) == 0 else { throw PluginDataStoreError.ioFailure(errno) }
            guard renameat(dirFD, tempName, dirFD, filename) == 0 else { throw PluginDataStoreError.ioFailure(errno) }
            renamed = true
            _ = fsync(dirFD)
        }
    }

    public func deleteFile(pluginID: String, relativePath: String) throws {
        let filename = try Self.validatedRelativeFilename(relativePath)
        switch mode {
        case .ephemeral:
            memoryFiles[pluginID]?.removeValue(forKey: filename)

        case .persistent(let rootURL):
            let pluginDir = rootURL.appendingPathComponent(Self.sanitizedDirectoryName(for: pluginID), isDirectory: true)
            let dirFD = Darwin.open(pluginDir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard dirFD >= 0 else {
                if errno == ENOENT { return }
                throw PluginDataStoreError.ioFailure(errno)
            }
            defer { Darwin.close(dirFD) }

            var st = stat()
            if fstatat(dirFD, filename, &st, AT_SYMLINK_NOFOLLOW) == 0 {
                guard (st.st_mode & S_IFMT) == S_IFREG else {
                    throw PluginDataStoreError.symlinkRejected(filename)
                }
                if unlinkat(dirFD, filename, 0) != 0 && errno != ENOENT {
                    throw PluginDataStoreError.ioFailure(errno)
                }
            }
        }
    }

    public func listFiles(pluginID: String) throws -> [String] {
        switch mode {
        case .ephemeral:
            return Array((memoryFiles[pluginID] ?? [:]).keys).sorted()

        case .persistent(let rootURL):
            let pluginDir = rootURL.appendingPathComponent(Self.sanitizedDirectoryName(for: pluginID), isDirectory: true)
            guard FileManager.default.fileExists(atPath: pluginDir.path) else { return [] }
            let entries = try FileManager.default.contentsOfDirectory(atPath: pluginDir.path)
            return entries.filter { !$0.hasPrefix(".") }.sorted()
        }
    }

    /// Removes only regular files inside this plugin's own managed directory; never follows symlinks.
    public func removeAllData(for pluginID: String) throws {
        memoryFiles.removeValue(forKey: pluginID)
        guard case .persistent(let rootURL) = mode else { return }
        let dirName = Self.sanitizedDirectoryName(for: pluginID)
        let rootFD = Darwin.open(rootURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard rootFD >= 0 else { return }
        defer { Darwin.close(rootFD) }

        let dirFD = openat(rootFD, dirName, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else { return }
        defer { Darwin.close(dirFD) }

        let pluginDir = rootURL.appendingPathComponent(dirName, isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: pluginDir.path)) ?? []
        for name in names {
            var st = stat()
            if fstatat(dirFD, name, &st, AT_SYMLINK_NOFOLLOW) == 0, (st.st_mode & S_IFMT) == S_IFREG {
                _ = unlinkat(dirFD, name, 0)
            }
        }
        _ = unlinkat(rootFD, dirName, AT_REMOVEDIR)
    }

    /// Creates a capability-scoped `PluginDataDirectoryBroker` bound to `pluginID`.
    public nonisolated func broker(for pluginID: String) -> any PluginDataDirectoryBroker {
        ScopedPluginDataDirectoryBroker(pluginID: pluginID, store: self)
    }
}

private struct ScopedPluginDataDirectoryBroker: PluginDataDirectoryBroker {
    let pluginID: String
    let store: PluginDataStore

    func readFile(relativePath: String) async throws -> Data {
        try await store.readFile(pluginID: pluginID, relativePath: relativePath)
    }

    func writeFile(_ data: Data, relativePath: String) async throws {
        try await store.writeFile(data, pluginID: pluginID, relativePath: relativePath)
    }

    func deleteFile(relativePath: String) async throws {
        try await store.deleteFile(pluginID: pluginID, relativePath: relativePath)
    }

    func listFiles() async throws -> [String] {
        try await store.listFiles(pluginID: pluginID)
    }

    func removeAllData() async throws {
        try await store.removeAllData(for: pluginID)
    }
}
