import Darwin
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public enum POSIXAtomicFileStoreError: Error, Equatable, Sendable {
    case symlinkOrNonRegularFile
    case directoryOwnershipMismatch
    case fileTooLarge(Int64)
    case fileNotFound
    case posix(Int32)

    public var nsError: NSError {
        switch self {
        case .symlinkOrNonRegularFile:
            NSError(domain: NSPOSIXErrorDomain, code: Int(ELOOP))
        case .directoryOwnershipMismatch:
            NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))
        case .fileTooLarge:
            NSError(domain: NSPOSIXErrorDomain, code: Int(EFBIG))
        case .fileNotFound:
            NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))
        case .posix(let code):
            NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
    }
}

/// Unified symlink-safe, `0o700`/`0o600`, fsync'd POSIX atomic file persistence helper (`ADR-006`).
/// Eliminates duplicated `openat` / `O_NOFOLLOW` / `renameat` boilerplate across `SettingsStore`,
/// `PluginSettingsStore`, `PluginDataStore`, `ManagedBlobStore`, and `WorkflowStore`.
public enum POSIXAtomicFileStore {
    /// Atomically replaces `fileName` inside `directoryURL` with `data` using `0o700` dir / `0o600` file,
    /// verifying directory ownership and rejecting symlinks or special files at every step.
    public static func writeAtomic(
        _ data: Data,
        to fileURL: URL,
        directoryPermissions: Int = 0o700,
        filePermissions: mode_t = 0o600,
        tempPrefix: String = "."
    ) throws {
        let dir = fileURL.deletingLastPathComponent()
        let fileName = fileURL.lastPathComponent
        try writeAtomic(
            data,
            fileName: fileName,
            inDirectory: dir,
            directoryPermissions: directoryPermissions,
            filePermissions: filePermissions,
            tempPrefix: tempPrefix
        )
    }

    public static func writeAtomic(
        _ data: Data,
        fileName: String,
        inDirectory directoryURL: URL,
        directoryPermissions: Int = 0o700,
        filePermissions: mode_t = 0o600,
        tempPrefix: String = "."
    ) throws {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: directoryPermissions]
        )

        let dirFD = Darwin.open(directoryURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else {
            let err = errno
            if err == ELOOP { throw POSIXAtomicFileStoreError.symlinkOrNonRegularFile }
            throw POSIXAtomicFileStoreError.posix(err)
        }
        defer { Darwin.close(dirFD) }

        var dirStat = stat()
        guard fstat(dirFD, &dirStat) == 0,
              (dirStat.st_mode & S_IFMT) == S_IFDIR,
              dirStat.st_uid == geteuid() else {
            throw POSIXAtomicFileStoreError.directoryOwnershipMismatch
        }
        if (dirStat.st_mode & 0o077) != 0 {
            _ = fchmod(dirFD, mode_t(directoryPermissions))
        }

        try writeAtomic(
            data,
            fileName: fileName,
            directoryFD: dirFD,
            filePermissions: filePermissions,
            tempPrefix: tempPrefix
        )
    }

    /// Low-level variant operating directly on an already-validated directory FD (e.g., `ManagedBlobStore`).
    public static func writeAtomic(
        _ data: Data,
        fileName: String,
        directoryFD dirFD: Int32,
        filePermissions: mode_t = 0o600,
        tempPrefix: String = "."
    ) throws {
        var existingStat = stat()
        if fstatat(dirFD, fileName, &existingStat, AT_SYMLINK_NOFOLLOW) == 0 {
            guard (existingStat.st_mode & S_IFMT) == S_IFREG else {
                throw POSIXAtomicFileStoreError.symlinkOrNonRegularFile
            }
        } else if errno != ENOENT {
            throw POSIXAtomicFileStoreError.posix(errno)
        }

        let tempName = "\(tempPrefix)\(fileName).\(UUID().uuidString).tmp"
        let tempFD = openat(
            dirFD,
            tempName,
            O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,
            filePermissions
        )
        guard tempFD >= 0 else {
            throw POSIXAtomicFileStoreError.posix(errno)
        }
        var renamed = false
        defer {
            Darwin.close(tempFD)
            if !renamed {
                _ = unlinkat(dirFD, tempName, 0)
            }
        }

        if !data.isEmpty {
            try data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return }
                var offset = 0
                while offset < rawBuffer.count {
                    let count = Darwin.write(tempFD, base.advanced(by: offset), rawBuffer.count - offset)
                    if count < 0 && errno == EINTR { continue }
                    guard count > 0 else {
                        throw POSIXAtomicFileStoreError.posix(errno == 0 ? EIO : errno)
                    }
                    offset += count
                }
            }
        }
        guard fsync(tempFD) == 0 else {
            throw POSIXAtomicFileStoreError.posix(errno)
        }
        guard renameat(dirFD, tempName, dirFD, fileName) == 0 else {
            throw POSIXAtomicFileStoreError.posix(errno)
        }
        renamed = true
        if fsync(dirFD) != 0 && errno != EINVAL && errno != ENOTSUP {
            throw POSIXAtomicFileStoreError.posix(errno)
        }
    }

    /// Reads a regular file via `O_NOFOLLOW` + `fstat` without following symlinks, enforcing `maxBytes`.
    public static func readRegularFile(at fileURL: URL, maxBytes: Int64) throws -> Data {
        let fd = Darwin.open(fileURL.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            let err = errno
            if err == ENOENT { throw POSIXAtomicFileStoreError.fileNotFound }
            if err == ELOOP { throw POSIXAtomicFileStoreError.symlinkOrNonRegularFile }
            throw POSIXAtomicFileStoreError.posix(err)
        }
        defer { Darwin.close(fd) }
        return try readRegularFD(fd, maxBytes: maxBytes)
    }

    public static func readRegularFile(
        fileName: String,
        inDirectory directoryURL: URL,
        maxBytes: Int64
    ) throws -> Data {
        let dirFD = Darwin.open(directoryURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else {
            let err = errno
            if err == ENOENT { throw POSIXAtomicFileStoreError.fileNotFound }
            if err == ELOOP { throw POSIXAtomicFileStoreError.symlinkOrNonRegularFile }
            throw POSIXAtomicFileStoreError.posix(err)
        }
        defer { Darwin.close(dirFD) }

        let fd = openat(dirFD, fileName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            let err = errno
            if err == ENOENT { throw POSIXAtomicFileStoreError.fileNotFound }
            if err == ELOOP { throw POSIXAtomicFileStoreError.symlinkOrNonRegularFile }
            throw POSIXAtomicFileStoreError.posix(err)
        }
        defer { Darwin.close(fd) }
        return try readRegularFD(fd, maxBytes: maxBytes)
    }

    /// Safely renames a corrupt regular file to a `0o600` timestamped backup sibling without following symlinks.
    public static func preserveCorruptBackup(at fileURL: URL) -> URL? {
        let dir = fileURL.deletingLastPathComponent()
        let dirFD = Darwin.open(dir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else { return nil }
        defer { Darwin.close(dirFD) }

        let fileName = fileURL.lastPathComponent
        var st = stat()
        guard fstatat(dirFD, fileName, &st, AT_SYMLINK_NOFOLLOW) == 0,
              (st.st_mode & S_IFMT) == S_IFREG else {
            return nil
        }

        let timestamp = Int(Date().timeIntervalSince1970)
        let stem = fileURL.deletingPathExtension().lastPathComponent
        let ext = fileURL.pathExtension.isEmpty ? "json" : fileURL.pathExtension
        let backupName = "\(stem).corrupt.\(timestamp).\(UUID().uuidString.prefix(8)).\(ext)"
        guard renameat(dirFD, fileName, dirFD, backupName) == 0 else {
            return nil
        }
        let backupFD = openat(dirFD, backupName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        if backupFD >= 0 {
            _ = fchmod(backupFD, mode_t(0o600))
            Darwin.close(backupFD)
        }
        return dir.appendingPathComponent(backupName)
    }

    /// Unlinks a regular file inside `directoryURL` via `O_NOFOLLOW`, rejecting symlinks.
    public static func deleteRegularFile(fileName: String, inDirectory directoryURL: URL) throws {
        let dirFD = Darwin.open(directoryURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else {
            if errno == ENOENT { return }
            if errno == ELOOP { throw POSIXAtomicFileStoreError.symlinkOrNonRegularFile }
            throw POSIXAtomicFileStoreError.posix(errno)
        }
        defer { Darwin.close(dirFD) }

        var st = stat()
        if fstatat(dirFD, fileName, &st, AT_SYMLINK_NOFOLLOW) == 0 {
            guard (st.st_mode & S_IFMT) == S_IFREG else {
                throw POSIXAtomicFileStoreError.symlinkOrNonRegularFile
            }
            if unlinkat(dirFD, fileName, 0) != 0 && errno != ENOENT {
                throw POSIXAtomicFileStoreError.posix(errno)
            }
        }
    }

    private static func readRegularFD(_ fd: Int32, maxBytes: Int64) throws -> Data {
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            throw POSIXAtomicFileStoreError.symlinkOrNonRegularFile
        }
        if st.st_size > maxBytes {
            throw POSIXAtomicFileStoreError.fileTooLarge(st.st_size)
        }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            if count < 0 { throw POSIXAtomicFileStoreError.posix(errno) }
            if count == 0 { break }
            if Int64(data.count + count) > maxBytes {
                throw POSIXAtomicFileStoreError.fileTooLarge(Int64(data.count + count))
            }
            data.append(contentsOf: buffer.prefix(count))
        }
        return data
    }
}
