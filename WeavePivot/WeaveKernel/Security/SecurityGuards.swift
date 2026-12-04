import Darwin
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public enum PathSafetyError: Error, Equatable, Sendable {
    case notFileURL
    case emptyPath
    case symbolicLinkDisallowed
    case cyclicOrUnresolvableSymlink
    case escapesAllowedRoot
}

/// File URL and symlink validation guards (`DATA-01`, `TC-SEC-01/02`).
public enum PathSafetyGuard {
    /// Validates incoming local file URLs before referencing or indexing them.
    /// Rejects non-file URLs, empty paths, cyclic/broken symlinks, and optional root-boundary escapes.
    public static func validateIncomingFileURL(
        _ url: URL,
        allowedRoot: URL? = nil,
        rejectSymlinks: Bool = false
    ) -> Result<URL, PathSafetyError> {
        guard url.isFileURL else {
            return .failure(.notFileURL)
        }
        let rawPath = url.path
        guard !rawPath.isEmpty else {
            return .failure(.emptyPath)
        }

        var info = stat()
        if lstat(rawPath, &info) == 0 {
            let isSymlink = (info.st_mode & S_IFMT) == S_IFLNK
            if isSymlink && rejectSymlinks {
                return .failure(.symbolicLinkDisallowed)
            }
            if isSymlink {
                var targetInfo = stat()
                if stat(rawPath, &targetInfo) != 0 {
                    // Catches broken links and ELOOP symlink cycles cleanly.
                    return .failure(.cyclicOrUnresolvableSymlink)
                }
            }
        }

        let canonical = url.standardizedFileURL.resolvingSymlinksInPath()
        if let allowedRoot {
            let canonicalRoot = allowedRoot.standardizedFileURL.resolvingSymlinksInPath()
            let rootPath = canonicalRoot.path.hasSuffix("/") ? canonicalRoot.path : canonicalRoot.path + "/"
            if canonical.path != canonicalRoot.path && !canonical.path.hasPrefix(rootPath) {
                return .failure(.escapesAllowedRoot)
            }
        }
        return .success(canonical)
    }
}

/// Publishes one complete file or directory without replacing an existing destination entry.
public enum NonOverwritingExport {
    @discardableResult
    public static func publish(
        in directory: URL,
        stem: String,
        fileExtension: String,
        suffixSeparator: String,
        stage: (URL) throws -> Void
    ) throws -> URL {
        guard directory.isFileURL else { throw PathSafetyError.notFileURL }
        let extensionSuffix = fileExtension.isEmpty ? "" : ".\(fileExtension)"
        let originalName = stem + extensionSuffix
        guard !originalName.isEmpty, originalName != ".", originalName != "..",
              !originalName.utf8.contains(0), !originalName.contains("/") else {
            throw POSIXError(.EINVAL)
        }

        try Task.checkCancellation()
        let directoryFD = try openDirectory(directory)
        defer { close(directoryFD) }

        let fileManager = FileManager.default
        let stagingDirectory = try fileManager.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: directory,
            create: true
        )
        defer { try? fileManager.removeItem(at: stagingDirectory) }
        let stagingFD = try openDirectory(stagingDirectory)
        defer { close(stagingFD) }
        let stagedName = "payload"
        try stage(stagingDirectory.appendingPathComponent(stagedName))

        var name = originalName
        var index = 2
        while true {
            try Task.checkCancellation()
            if renameatx_np(stagingFD, stagedName, directoryFD, name, UInt32(RENAME_EXCL)) == 0 {
                return directory.appendingPathComponent(name)
            }
            let status = errno
            guard status == EEXIST else { throw posixError(status) }
            name = "\(stem)\(suffixSeparator)\(index)\(extensionSuffix)"
            index += 1
        }
    }

    private static func openDirectory(_ url: URL) throws -> Int32 {
        try url.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw POSIXError(.EINVAL) }
            let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw posixError(errno) }
            return fd
        }
    }

    private static func posixError(_ status: Int32) -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: status) ?? .EIO)
    }
}

/// Redacts local user home paths and oversized raw payloads from diagnostic strings (`TC-SEC-01/02`).
public enum LogRedactor {
    public static let redactedHomeToken = "<REDACTED_HOME>"
    public static let maxDiagnosticLength = 160

    public static func redact(_ raw: String) -> String {
        var sanitized = raw
        if let regex = try? NSRegularExpression(pattern: #"/Users/[^/\s\)\]"']+"#, options: []) {
            let range = NSRange(sanitized.startIndex..<sanitized.endIndex, in: sanitized)
            sanitized = regex.stringByReplacingMatches(in: sanitized, options: [], range: range, withTemplate: redactedHomeToken)
        }
        sanitized = sanitized
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if sanitized.count > maxDiagnosticLength {
            return String(sanitized.prefix(maxDiagnosticLength)) + "…"
        }
        return sanitized
    }
}
