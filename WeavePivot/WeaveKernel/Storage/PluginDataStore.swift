import CryptoKit
import Darwin
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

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
    public static let maxFilesPerPlugin = 64
    public static let maxTotalBytesPerPlugin = 32 * 1024 * 1024

    public nonisolated let mode: Mode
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
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-_")
        let lowered = pluginID.lowercased()
        let cleaned = String(lowered.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let base = trimmed.isEmpty ? "plugin" : trimmed
        // Preserve canonical lowercase IDs verbatim for 100% backward compatibility with existing
        // PluginData, Keychain services, installed bundles, and catalog files; append a deterministic
        // SHA-256 suffix whenever lossy sanitization or case folding occurred to prevent APFS collisions.
        if base == pluginID {
            return base
        }
        let digest = SHA256.hash(data: Data(pluginID.utf8))
        let suffix = digest.prefix(4).map { String(format: "%02x", $0) }.joined()
        return "\(base)-\(suffix)"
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
            do {
                return try POSIXAtomicFileStore.readRegularFile(
                    fileName: filename,
                    inDirectory: pluginDir,
                    maxBytes: Int64(Self.maxSingleFileBytes)
                )
            } catch POSIXAtomicFileStoreError.fileNotFound {
                throw PluginDataStoreError.fileNotFound(filename)
            } catch POSIXAtomicFileStoreError.symlinkOrNonRegularFile {
                throw PluginDataStoreError.symlinkRejected(filename)
            } catch POSIXAtomicFileStoreError.fileTooLarge(let size) {
                throw PluginDataStoreError.fileTooLarge(Int(size))
            } catch POSIXAtomicFileStoreError.directoryOwnershipMismatch {
                throw PluginDataStoreError.ioFailure(EPERM)
            } catch POSIXAtomicFileStoreError.posix(let err) {
                throw PluginDataStoreError.ioFailure(err)
            }
        }
    }

    public func writeFile(_ data: Data, pluginID: String, relativePath: String) throws {
        let filename = try Self.validatedRelativeFilename(relativePath)
        guard data.count <= Self.maxSingleFileBytes else {
            throw PluginDataStoreError.fileTooLarge(data.count)
        }
        switch mode {
        case .ephemeral:
            var existing = memoryFiles[pluginID] ?? [:]
            let isNewFile = existing[filename] == nil
            if isNewFile && existing.count >= Self.maxFilesPerPlugin {
                throw PluginDataStoreError.fileTooLarge(existing.count + 1)
            }
            let currentBytes = existing.values.reduce(0) { $0 + $1.count } - (existing[filename]?.count ?? 0)
            let projectedBytes = currentBytes + data.count
            guard projectedBytes <= Self.maxTotalBytesPerPlugin else {
                throw PluginDataStoreError.fileTooLarge(projectedBytes)
            }
            existing[filename] = data
            memoryFiles[pluginID] = existing

        case .persistent(let rootURL):
            try FileManager.default.createDirectory(
                at: rootURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let pluginDir = rootURL.appendingPathComponent(Self.sanitizedDirectoryName(for: pluginID), isDirectory: true)
            if FileManager.default.fileExists(atPath: pluginDir.path),
               let entries = try? FileManager.default.contentsOfDirectory(
                at: pluginDir,
                includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
               ) {
                var fileCount = 0
                var totalBytes = 0
                var replacingExisting = false
                for entry in entries {
                    let values = try? entry.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                    guard values?.isRegularFile == true else { continue }
                    if entry.lastPathComponent == filename {
                        replacingExisting = true
                    } else {
                        fileCount += 1
                        totalBytes += values?.fileSize ?? 0
                    }
                }
                if !replacingExisting && fileCount >= Self.maxFilesPerPlugin {
                    throw PluginDataStoreError.fileTooLarge(fileCount + 1)
                }
                if totalBytes + data.count > Self.maxTotalBytesPerPlugin {
                    throw PluginDataStoreError.fileTooLarge(totalBytes + data.count)
                }
            }
            do {
                try POSIXAtomicFileStore.writeAtomic(data, fileName: filename, inDirectory: pluginDir)
            } catch POSIXAtomicFileStoreError.symlinkOrNonRegularFile {
                throw PluginDataStoreError.symlinkRejected(filename)
            } catch POSIXAtomicFileStoreError.directoryOwnershipMismatch {
                throw PluginDataStoreError.ioFailure(EPERM)
            } catch POSIXAtomicFileStoreError.posix(let err) {
                throw PluginDataStoreError.ioFailure(err)
            }
        }
    }

    public func deleteFile(pluginID: String, relativePath: String) throws {
        let filename = try Self.validatedRelativeFilename(relativePath)
        switch mode {
        case .ephemeral:
            memoryFiles[pluginID]?.removeValue(forKey: filename)

        case .persistent(let rootURL):
            let pluginDir = rootURL.appendingPathComponent(Self.sanitizedDirectoryName(for: pluginID), isDirectory: true)
            do {
                try POSIXAtomicFileStore.deleteRegularFile(fileName: filename, inDirectory: pluginDir)
            } catch POSIXAtomicFileStoreError.symlinkOrNonRegularFile {
                throw PluginDataStoreError.symlinkRejected(filename)
            } catch POSIXAtomicFileStoreError.posix(let err) {
                throw PluginDataStoreError.ioFailure(err)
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
