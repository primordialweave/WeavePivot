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
    typealias RenameExclusiveHandler = @Sendable (Int32, UnsafePointer<CChar>, Int32, UnsafePointer<CChar>) -> Int32

    @discardableResult
    public static func publish(
        in directory: URL,
        stem: String,
        fileExtension: String,
        suffixSeparator: String,
        stage: (URL) throws -> Void
    ) throws -> URL {
        try publish(
            in: directory,
            stem: stem,
            fileExtension: fileExtension,
            suffixSeparator: suffixSeparator,
            renameExclusive: { fromFD, fromName, toFD, toName in
                renameatx_np(fromFD, fromName, toFD, toName, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
            },
            stage: stage
        )
    }

    @discardableResult
    static func publish(
        in directory: URL,
        stem: String,
        fileExtension: String,
        suffixSeparator: String,
        renameExclusive: RenameExclusiveHandler,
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
        // Resolve symlinks in the user-chosen parent directory without modifying directory permissions,
        // while keeping O_DIRECTORY | O_NOFOLLOW on the resolved path so it cannot swap mid-operation.
        let resolvedDirectory = directory.resolvingSymlinksInPath().standardizedFileURL
        let directoryFD = try openDirectory(resolvedDirectory)
        defer { close(directoryFD) }

        let fileManager = FileManager.default
        let stagingDirectory: URL
        if let replacement = try? fileManager.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: resolvedDirectory,
            create: true
        ) {
            stagingDirectory = replacement
        } else {
            let fallback = fileManager.temporaryDirectory.appendingPathComponent(
                "WeavePivot-Export-\(UUID().uuidString)",
                isDirectory: true
            )
            try fileManager.createDirectory(at: fallback, withIntermediateDirectories: true)
            stagingDirectory = fallback
        }
        defer { try? fileManager.removeItem(at: stagingDirectory) }

        let resolvedStaging = stagingDirectory.resolvingSymlinksInPath().standardizedFileURL
        let stagingFD = try openDirectory(resolvedStaging)
        defer { close(stagingFD) }
        let stagedName = "payload"
        try stage(resolvedStaging.appendingPathComponent(stagedName))

        var name = originalName
        var index = 2
        while true {
            try Task.checkCancellation()
            let status = renameExclusive(stagingFD, stagedName, directoryFD, name)
            if status == 0 {
                return directory.appendingPathComponent(name)
            }
            if status == EEXIST {
                name = "\(stem)\(suffixSeparator)\(index)\(extensionSuffix)"
                index += 1
                continue
            }
            if status == ENOTSUP || status == EOPNOTSUPP || status == EXDEV {
                let publishedName = try publishFallback(
                    stagedName: stagedName,
                    from: stagingFD,
                    to: directoryFD,
                    stem: stem,
                    extensionSuffix: extensionSuffix,
                    suffixSeparator: suffixSeparator,
                    startingIndex: index - 1
                )
                return directory.appendingPathComponent(publishedName)
            }
            throw posixError(status)
        }
    }

    private static func publishFallback(
        stagedName: String,
        from stagingFD: Int32,
        to directoryFD: Int32,
        stem: String,
        extensionSuffix: String,
        suffixSeparator: String,
        startingIndex: Int
    ) throws -> String {
        var stagedInfo = stat()
        guard fstatat(stagingFD, stagedName, &stagedInfo, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw posixError(errno)
        }

        let mode = stagedInfo.st_mode & S_IFMT
        var index = max(1, startingIndex)
        while true {
            try Task.checkCancellation()
            let candidate = index == 1
                ? (stem + extensionSuffix)
                : "\(stem)\(suffixSeparator)\(index)\(extensionSuffix)"
            if mode == S_IFREG {
                let dstFD = openat(
                    directoryFD,
                    candidate,
                    O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,
                    0o644
                )
                if dstFD < 0 {
                    let status = errno
                    guard status == EEXIST else { throw posixError(status) }
                    index += 1
                    continue
                }
                do {
                    try copyRegularFile(fromDirFD: stagingFD, name: stagedName, toFD: dstFD)
                    close(dstFD)
                    return candidate
                } catch {
                    close(dstFD)
                    unlinkat(directoryFD, candidate, 0)
                    throw error
                }
            } else if mode == S_IFDIR {
                if mkdirat(directoryFD, candidate, 0o755) != 0 {
                    let status = errno
                    guard status == EEXIST else { throw posixError(status) }
                    index += 1
                    continue
                }
                do {
                    try copyDirectoryContents(fromParentFD: stagingFD, sourceName: stagedName, toParentFD: directoryFD, destName: candidate)
                    return candidate
                } catch {
                    removeDirectoryTree(in: directoryFD, name: candidate)
                    throw error
                }
            } else {
                throw POSIXError(.EINVAL)
            }
        }
    }

    private static func copyRegularFile(fromDirFD stagingFD: Int32, name: String, toFD dstFD: Int32) throws {
        let srcFD = openat(stagingFD, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard srcFD >= 0 else { throw posixError(errno) }
        defer { close(srcFD) }

        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            try Task.checkCancellation()
            let (readCount, readErrno) = buffer.withUnsafeMutableBytes { ptr -> (Int, Int32) in
                guard let base = ptr.baseAddress else { return (-1, EINVAL) }
                while true {
                    let n = read(srcFD, base, ptr.count)
                    if n < 0 {
                        let status = errno
                        if status == EINTR { continue }
                        return (-1, status)
                    }
                    return (n, 0)
                }
            }
            if readCount == 0 { break }
            guard readCount > 0 else { throw posixError(readErrno) }

            var writtenTotal = 0
            while writtenTotal < readCount {
                try Task.checkCancellation()
                let (wrote, writeErrno) = buffer.withUnsafeBytes { ptr -> (Int, Int32) in
                    guard let base = ptr.baseAddress else { return (-1, EINVAL) }
                    while true {
                        let n = write(dstFD, base.advanced(by: writtenTotal), readCount - writtenTotal)
                        if n < 0 {
                            let status = errno
                            if status == EINTR { continue }
                            return (-1, status)
                        }
                        return (n, 0)
                    }
                }
                guard wrote > 0 else { throw posixError(writeErrno != 0 ? writeErrno : EIO) }
                writtenTotal += wrote
            }
        }
    }

    private static func copyDirectoryContents(
        fromParentFD srcParentFD: Int32,
        sourceName: String,
        toParentFD dstParentFD: Int32,
        destName: String
    ) throws {
        let srcFD = openat(srcParentFD, sourceName, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard srcFD >= 0 else { throw posixError(errno) }
        let dupFD = dup(srcFD)
        guard dupFD >= 0, let dir = fdopendir(dupFD) else {
            let status = errno
            if dupFD >= 0 { close(dupFD) }
            close(srcFD)
            throw posixError(status)
        }
        defer {
            closedir(dir)
            close(srcFD)
        }

        let dstFD = openat(dstParentFD, destName, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dstFD >= 0 else { throw posixError(errno) }
        defer { close(dstFD) }

        while let entryPtr = readdir(dir) {
            try Task.checkCancellation()
            var entry = entryPtr.pointee
            let entryName = withUnsafePointer(to: &entry.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) {
                    String(cString: $0)
                }
            }
            if entryName == "." || entryName == ".." { continue }

            var info = stat()
            guard fstatat(srcFD, entryName, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                throw posixError(errno)
            }
            let type = info.st_mode & S_IFMT
            if type == S_IFDIR {
                guard mkdirat(dstFD, entryName, 0o755) == 0 else { throw posixError(errno) }
                try copyDirectoryContents(fromParentFD: srcFD, sourceName: entryName, toParentFD: dstFD, destName: entryName)
            } else if type == S_IFREG {
                let childFD = openat(dstFD, entryName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
                guard childFD >= 0 else { throw posixError(errno) }
                do {
                    try copyRegularFile(fromDirFD: srcFD, name: entryName, toFD: childFD)
                    close(childFD)
                } catch {
                    close(childFD)
                    unlinkat(dstFD, entryName, 0)
                    throw error
                }
            } else {
                throw POSIXError(.EINVAL)
            }
        }
    }

    private static func removeDirectoryTree(in parentFD: Int32, name: String) {
        let dirFD = openat(parentFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if dirFD >= 0 {
            let dupFD = dup(dirFD)
            if dupFD >= 0, let dir = fdopendir(dupFD) {
                while let entryPtr = readdir(dir) {
                    var entry = entryPtr.pointee
                    let entryName = withUnsafePointer(to: &entry.d_name) {
                        $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) {
                            String(cString: $0)
                        }
                    }
                    if entryName == "." || entryName == ".." { continue }
                    var info = stat()
                    if fstatat(dirFD, entryName, &info, AT_SYMLINK_NOFOLLOW) == 0,
                       (info.st_mode & S_IFMT) == S_IFDIR {
                        removeDirectoryTree(in: dirFD, name: entryName)
                    } else {
                        unlinkat(dirFD, entryName, 0)
                    }
                }
                closedir(dir)
            } else if dupFD >= 0 {
                close(dupFD)
            }
            close(dirFD)
        }
        unlinkat(parentFD, name, AT_REMOVEDIR)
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

/// Redacts local user home paths, URL credentials/queries, secrets, and oversized raw payloads from diagnostic strings (`TC-SEC-01/02`).
public enum LogRedactor {
    public static let redactedHomeToken = "<REDACTED_HOME>"
    public static let redactedPathToken = "<REDACTED_PATH>"
    public static let redactedQueryToken = "<REDACTED_QUERY>"
    public static let redactedSecretToken = "<REDACTED_SECRET>"
    public static let redactedEmailToken = "<REDACTED_EMAIL>"
    public static let redactedFileToken = "<REDACTED_FILE>"
    public static let maxDiagnosticLength = 160

    private static func compileRegex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        do {
            return try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            assertionFailure("Invalid LogRedactor regex pattern: \(error)")
            return nil
        }
    }

    private static let fileExtensionPattern =
        #"(?i:pdf|png|jpe?g|heic|webp|gif|tiff?|bmp|svg|mp4|mov|mkv|avi|m4a|mp3|wav|txt|md|rtf|docx?|xlsx?|pptx?|csv|json|xml|ya?ml|zip|tar|gz|7z|rar|dmg|pkg|key|pages|numbers|sqlite3?|db|pem|p12|env|appex|weaveplugin|weaveflow)"#
    private static let pathTokenCoreClass = #"[^\s/\\"'<>“”‘’()\[\]{}:;,?!.]"#
    private static let atomicPathTokenPattern =
        "(?:\\.?\(pathTokenCoreClass)++(?:(?:(?<=[\\p{L}\\p{N}])['’](?=[\\p{L}])|\\.(?=\(pathTokenCoreClass)))\(pathTokenCoreClass)++)*+)"
    private static let nonFileTokenPattern =
        "(?:\(atomicPathTokenPattern)(?<!\\.\(fileExtensionPattern)))"
    private static let spacedDirSegmentPattern =
        "(?:(?:\(nonFileTokenPattern) ){0,5}+\(atomicPathTokenPattern)/)"
    private static let titleOrCJKContinuationPattern =
        "(?: [\\p{Lu}\\p{Lo}][^\\s/\\\\\"'<>“”‘’()\\[\\]{}:;,?!.]*+)"
    private static let spacedFinalSegmentPattern =
        "(?:(?:\(nonFileTokenPattern) ){0,6}+\(atomicPathTokenPattern)(?<=\\.\(fileExtensionPattern))(?![\\p{L}\\p{N}_-])|\(nonFileTokenPattern)\(titleOrCJKContinuationPattern){0,3}+|\(atomicPathTokenPattern))"
    private static let spacedPathTailPattern =
        "(?:\(spacedDirSegmentPattern)++\(spacedFinalSegmentPattern)?|\(spacedFinalSegmentPattern))"

    private static let pemFullBlockRegex = compileRegex(
        #"-----BEGIN [A-Z0-9 ]++-----(?:[^-]++|-(?!----(?:BEGIN|END) [A-Z0-9 ]++-----))*+-----END [A-Z0-9 ]++-----"#
    )
    // Header values must stop at the next PEM marker, including one embedded after
    // an unspaced value ("X:z-----BEGIN ..."). Possessive quantifiers alone do not
    // prevent O(N²) suffix rescans from successive BEGIN candidates. The disjoint
    // value branches cannot cross BEGIN/END, so each candidate scans only its own
    // interval; rejecting the whole header also preserves the next diagnostic prefix.
    private static let pemTruncatedBlockRegex = compileRegex(
        #"-----BEGIN [A-Z0-9 ]++-----(?:[ \t]*+\r?\n(?:[A-Za-z0-9-]++:[ \t]*+(?![ \t\r\n])(?:[^-\r\n]++|-(?!----(?:BEGIN|END) ))++\r?\n)*+(?:[ \t]*+\r?\n)?+[ \t]*+(?:[A-Za-z0-9+/=]{8,}+[ \t]*+(?=\r?\n|$)(?:[ \t]*+\r?\n[ \t]*+(?:[A-Za-z0-9+/=]{8,}+|[A-Za-z0-9+/]++={1,2})[ \t]*+(?=\r?\n|$))*+|[A-Za-z0-9+/=]{16,}+(?:[ \t]++[A-Za-z0-9+/=]{16,}+)*+)|[ \t]++[A-Za-z0-9+/=]{16,}+(?:[ \t]++[A-Za-z0-9+/=]{16,}+)*+)"#
    )
    private static let pemBoundaryRegex = compileRegex(#"-----(?:BEGIN|END) [A-Z0-9 ]++-----"#)

    private static let quotedFileHomeRegex = compileRegex(#"(["“])(?i:file://)(?:/private)?/Users/[^"“”]++(["”])"#)
    private static let quotedFileURLRegex = compileRegex(#"(["“])(?i:file://)[^"“”]++(["”])"#)
    private static let fileHomeRegex = compileRegex("(?i:file://)(?:/private)?/Users/\(spacedPathTailPattern)")
    private static let fileURLRegex = compileRegex("(?i:file://)/?\(spacedPathTailPattern)")

    private static let quotedHomeRegex = compileRegex(#"(["“])(?:/private)?/Users/[^"“”]++(["”])"#)
    private static let quotedSystemPathRegex = compileRegex(#"(["“])/(?:private/(?:var|tmp)|var|tmp|Volumes|Library|Applications)/[^"“”]++(["”])"#)

    private static let urlUserInfoRegex = compileRegex(#"(?<![A-Za-z0-9+.-])([A-Za-z][A-Za-z0-9+.-]*+://)[^\s/@"'<>]++@"#)
    private static let urlQueryRegex = compileRegex(#"(?<![A-Za-z0-9+.-])([A-Za-z][A-Za-z0-9+.-]*+://(?:[^\s\?#"'<>:]++|:(?!//))++)\?[^\s#"'<>]++(?:#[^\s"'<>]*+)?+"#)
    private static let urlFragmentRegex = compileRegex(#"(?<![A-Za-z0-9+.-])([A-Za-z][A-Za-z0-9+.-]*+://(?:[^\s\?#"'<>:]++|:(?!//))++)#[^\s"'<>]++"#)
    private static let standaloneQueryRegex = compileRegex(#"\?[A-Za-z0-9_%.-]++=[^\s"'<>]++"#)

    private static let unquotedHomeRegex = compileRegex("(?:/private)?/Users/\(spacedPathTailPattern)")
    private static let tildeHomeRegex = compileRegex("(?<![\\p{L}\\p{N}])~/\(spacedPathTailPattern)")
    private static let unquotedSystemPathRegex = compileRegex("/(?:private/(?:var|tmp)|var|tmp|Volumes|Library|Applications)/\(spacedPathTailPattern)")
    private static let multiSegmentPosixPathRegex = compileRegex("(?<![\\p{L}\\p{N}:/])/\(spacedDirSegmentPattern)++\(spacedFinalSegmentPattern)?")
    private static let relativeMultiSegmentPathRegex = compileRegex(
        "(?<![^\\s\\\\\"'<>“”‘’()\\[\\]{},;?!]|[\\p{L}\\p{N}]['’])" +
        "(?!\\d++/\\d++/\\d++(?![/\\p{L}\\p{N}]))" +
        "\(atomicPathTokenPattern)/" +
        "(?:" +
          "(?:\(atomicPathTokenPattern)/)++" +
          "(?:(?:\(nonFileTokenPattern) ){0,4}+\(atomicPathTokenPattern)(?<=\\.\(fileExtensionPattern))(?![\\p{L}\\p{N}_-])|\(atomicPathTokenPattern))?" +
        "|" +
          "(?:\(nonFileTokenPattern) ){0,4}+\(atomicPathTokenPattern)(?<=\\.\(fileExtensionPattern))(?![\\p{L}\\p{N}_-])" +
        ")"
    )

    private static let bearerTokenRegex = compileRegex(#"\bBearer\s++[A-Za-z0-9._~+/=-]{6,}+"#, options: [.caseInsensitive])
    private static let keyValueSecretRegex = compileRegex(
        #"\b(authorization|token|access_token|refresh_token|api[_-]?key|secret|password|passwd|pwd|cookie|session[_-]?id)\s*+[:=]\s*+[^\s,;\"'<>]++"#,
        options: [.caseInsensitive]
    )
    private static let knownSecretTokenRegex = compileRegex(
        #"\b(?:sk-[A-Za-z0-9_-]{6,}|(?:sk|pk|rk|whsec)_(?:live|test)_[A-Za-z0-9_-]{6,}|whsec_[A-Za-z0-9_-]{12,}|gh[pousr]_[A-Za-z0-9]{10,}|github_pat_[A-Za-z0-9_]{10,}|glpat-[A-Za-z0-9_-]{10,}|(?:AKIA|ASIA)[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{16,}|xox[baprs]-[A-Za-z0-9-]{8,}|eyJ[A-Za-z0-9_-]{6,}+\.[A-Za-z0-9_-]{6,}+(?:\.[A-Za-z0-9_-]*+)?+)\b"#
    )
    private static let emailRegex = compileRegex(#"(?<![A-Za-z0-9._%+-])[A-Za-z0-9._%+-]++@[A-Za-z0-9.-]+\.[A-Za-z]{2,}+"#)

    private static let singleQuotedFilenameRegex = compileRegex(
        "(?<![\\p{L}\\p{N}])'(?:[^'\\r\\n.]++|\\.(?!\(fileExtensionPattern)'(?![\\p{L}\\p{N}]))|(?<=[\\p{L}\\p{N}])'(?=[\\p{L}]))++\\.\(fileExtensionPattern)'(?![\\p{L}\\p{N}])"
    )
    private static let curlySingleQuotedFilenameRegex = compileRegex(
        "(?<![\\p{L}\\p{N}])‘(?:[^‘’\\r\\n.]++|\\.(?!\(fileExtensionPattern)’(?![\\p{L}\\p{N}]))|(?<=[\\p{L}\\p{N}])’(?=[\\p{L}]))++\\.\(fileExtensionPattern)’(?![\\p{L}\\p{N}])"
    )
    private static let doubleQuotedFilenameRegex = compileRegex(
        "\"(?:[^\"\\r\\n.]++|\\.(?!\(fileExtensionPattern)\"))++\\.\(fileExtensionPattern)\""
    )
    private static let bareFilenameRegex = compileRegex(
        "(?<![\\p{L}\\p{N}_./-])(?:\\.?[\\p{L}\\p{N}_-]++(?:\\.[\\p{L}\\p{N}_-]++)++(?<=\\.\(fileExtensionPattern))|\\.env)(?![\\p{L}\\p{N}_-])"
    )

    private static let doubleQuotedPayloadRegex = compileRegex(#""[^"]++""#)
    private static let singleQuotedPayloadRegex = compileRegex(#"(?<![\p{L}\p{N}])'(?:[^'\r\n]++|(?<=[\p{L}\p{N}])'(?=[\p{L}]))++'(?![\p{L}\p{N}])"#)
    private static let curlySingleQuotedPayloadRegex = compileRegex(#"(?<![\p{L}\p{N}])‘(?:[^‘’\r\n]++|(?<=[\p{L}\p{N}])’(?=[\p{L}]))++’(?![\p{L}\p{N}])"#)
    private static let backtickPayloadRegex = compileRegex(#"`[^`]++`"#)
    private static let cardNumberRegex = compileRegex(#"\b\d{4}[-\s]?\d{4}[-\s]?\d{4}[-\s]?\d{4}\b"#)

    private static let preservedCurlyRedactionTokens: Set<String> = [
        redactedHomeToken,
        redactedPathToken,
        redactedQueryToken,
        redactedSecretToken,
        redactedEmailToken,
        redactedFileToken,
        "<REDACTED>",
        "<REDACTED_KEY>",
        "<REDACTED_NUMBER>",
    ]

    private static func withUTF8Bytes<R>(_ text: String, _ body: (UnsafeBufferPointer<UInt8>) -> R) -> R {
        if let result = text.utf8.withContiguousStorageIfAvailable(body) {
            return result
        }
        var copy = text
        return copy.withUTF8(body)
    }

    private static func utf8ContainsByte(_ text: String, _ byte: UInt8) -> Bool {
        withUTF8Bytes(text) { buf in
            guard let base = buf.baseAddress, !buf.isEmpty else { return false }
            return memchr(base, Int32(byte), buf.count) != nil
        }
    }

    private static func utf8Contains(_ haystack: String, _ needle: StaticString) -> Bool {
        let needleLen = needle.utf8CodeUnitCount
        guard needleLen > 0 else { return true }
        return withUTF8Bytes(haystack) { buf in
            guard let base = buf.baseAddress, buf.count >= needleLen else { return false }
            return memmem(base, buf.count, needle.utf8Start, needleLen) != nil
        }
    }

    private static func utf8HasAtLeastTwo(_ text: String, _ byte: UInt8) -> Bool {
        withUTF8Bytes(text) { buf in
            guard let base = buf.baseAddress, buf.count >= 2 else { return false }
            guard let first = memchr(base, Int32(byte), buf.count) else { return false }
            let firstIdx = base.distance(to: first.assumingMemoryBound(to: UInt8.self))
            let remaining = buf.count - firstIdx - 1
            guard remaining > 0 else { return false }
            return memchr(base.advanced(by: firstIdx + 1), Int32(byte), remaining) != nil
        }
    }

    private static func utf8ContainsCaseInsensitiveBearer(_ text: String) -> Bool {
        withUTF8Bytes(text) { buf in
            guard let base = buf.baseAddress, buf.count >= 6 else { return false }
            let limit = buf.count - 6
            var i = 0
            while i <= limit {
                if (base[i] | 0x20) == 0x62,
                   (base[i + 1] | 0x20) == 0x65,
                   (base[i + 2] | 0x20) == 0x61,
                   (base[i + 3] | 0x20) == 0x72,
                   (base[i + 4] | 0x20) == 0x65,
                   (base[i + 5] | 0x20) == 0x72 {
                    return true
                }
                i += 1
            }
            return false
        }
    }

    private static func utf8ContainsASCIILetter(_ text: String) -> Bool {
        withUTF8Bytes(text) { buf in
            guard let base = buf.baseAddress else { return false }
            for i in 0..<buf.count {
                let b = base[i]
                if (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) { return true }
            }
            return false
        }
    }

    private static func utf8ContainsDigitOrNonASCII(_ text: String) -> Bool {
        withUTF8Bytes(text) { buf in
            guard let base = buf.baseAddress else { return false }
            for i in 0..<buf.count {
                let b = base[i]
                if (b >= 0x30 && b <= 0x39) || b >= 0x80 { return true }
            }
            return false
        }
    }

    private static func containsSystemPathRoot(_ text: String) -> Bool {
        utf8Contains(text, "/var/")
            || utf8Contains(text, "/tmp/")
            || utf8Contains(text, "/Volumes/")
            || utf8Contains(text, "/Library/")
            || utf8Contains(text, "/Applications/")
    }

    private static func containsKnownSecretTrigger(_ text: String) -> Bool {
        if utf8ContainsByte(text, 0x2D) || utf8ContainsByte(text, 0x5F) { return true }
        return utf8Contains(text, "AKIA")
            || utf8Contains(text, "ASIA")
            || utf8Contains(text, "AIza")
            || utf8Contains(text, "eyJ")
    }

    private static func foldControlWhitespace(_ text: String) -> String {
        guard utf8ContainsByte(text, 0x0A) || utf8ContainsByte(text, 0x0D) || utf8ContainsByte(text, 0x09) else {
            return text
        }
        var bytes = Array(text.utf8)
        for i in bytes.indices {
            let b = bytes[i]
            if b == 0x0D || b == 0x0A || b == 0x09 {
                bytes[i] = 0x20
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func isClausePunctuation(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x2C, 0x2E, 0x3B, 0x3A, 0x21, 0x3F, 0x29, 0x5D, 0x7D, 0x3E, 0x27, 0x22:
            return true
        default:
            return false
        }
    }

    private static func redactBalancedCurlyDoubleQuotes(in text: String) -> String {
        guard utf8Contains(text, "“") else { return text }
        let openQuote: Unicode.Scalar = "\u{201C}"
        let closeQuote: Unicode.Scalar = "\u{201D}"
        let scalars = Array(text.unicodeScalars)
        let count = scalars.count
        var output = String.UnicodeScalarView()
        output.reserveCapacity(count)
        var i = 0
        while i < count {
            if scalars[i] == openQuote {
                var depth = 1
                var j = i + 1
                while j < count && depth > 0 {
                    if scalars[j] == openQuote {
                        depth += 1
                    } else if scalars[j] == closeQuote {
                        if depth == 1, j + 1 < count {
                            let next = scalars[j + 1]
                            let isClauseBoundary = next.properties.isWhitespace || isClausePunctuation(next)
                            if !isClauseBoundary {
                                var k = j + 1
                                var foundLaterClose = false
                                while k < count {
                                    if scalars[k] == openQuote { break }
                                    if scalars[k] == closeQuote {
                                        foundLaterClose = true
                                        break
                                    }
                                    k += 1
                                }
                                if foundLaterClose {
                                    j += 1
                                    continue
                                }
                            }
                        }
                        depth -= 1
                    }
                    j += 1
                }
                let innerEnd = depth == 0 ? max(i + 1, j - 1) : j
                if depth == 0, innerEnd > i + 1, innerEnd - (i + 1) <= 24 {
                    let inner = String(String.UnicodeScalarView(scalars[(i + 1)..<innerEnd]))
                    if preservedCurlyRedactionTokens.contains(inner) {
                        output.append(openQuote)
                        output.append(contentsOf: scalars[(i + 1)..<innerEnd])
                        output.append(closeQuote)
                        i = j
                        continue
                    }
                }
                output.append(contentsOf: "“<REDACTED>”".unicodeScalars)
                i = j
            } else {
                output.append(scalars[i])
                i += 1
            }
        }
        return String(output)
    }

    private static func replace(_ regex: NSRegularExpression?, in text: String, with template: String) -> String {
        guard let regex, !text.isEmpty else { return text }
        let range = NSRange(location: 0, length: text.utf16.count)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    private static func truncate(_ text: String) -> String {
        if text.count > maxDiagnosticLength {
            return String(text.prefix(maxDiagnosticLength)) + "…"
        }
        return text
    }

    public static func redactUnbounded(_ raw: String) -> String {
        var sanitized = raw
        if utf8Contains(sanitized, "-----") {
            if utf8Contains(sanitized, "-----BEGIN ") {
                if utf8Contains(sanitized, "-----END ") {
                    sanitized = replace(pemFullBlockRegex, in: sanitized, with: "<REDACTED_KEY>")
                }
                if utf8Contains(sanitized, "-----BEGIN ") {
                    sanitized = replace(pemTruncatedBlockRegex, in: sanitized, with: "<REDACTED_KEY>")
                }
            }
            if utf8Contains(sanitized, "-----") {
                sanitized = replace(pemBoundaryRegex, in: sanitized, with: "<REDACTED_KEY>")
            }
        }

        sanitized = foldControlWhitespace(sanitized)

        let hasASCIIQuote = utf8ContainsByte(sanitized, 0x22)
        let hasDoubleOrCurlyPair =
            (hasASCIIQuote || utf8Contains(sanitized, "“"))
            && (hasASCIIQuote || utf8Contains(sanitized, "”"))

        if utf8Contains(sanitized, "://") {
            if hasDoubleOrCurlyPair {
                if utf8Contains(sanitized, "/Users/") {
                    sanitized = replace(quotedFileHomeRegex, in: sanitized, with: "$1\(redactedHomeToken)$2")
                }
                if utf8Contains(sanitized, "://") {
                    sanitized = replace(quotedFileURLRegex, in: sanitized, with: "$1\(redactedPathToken)$2")
                }
            }
            if utf8Contains(sanitized, "://") {
                if utf8Contains(sanitized, "/Users/") {
                    sanitized = replace(fileHomeRegex, in: sanitized, with: redactedHomeToken)
                }
                if utf8Contains(sanitized, "://") {
                    sanitized = replace(fileURLRegex, in: sanitized, with: redactedPathToken)
                }
            }
        }

        if hasDoubleOrCurlyPair {
            if utf8Contains(sanitized, "/Users/") {
                sanitized = replace(quotedHomeRegex, in: sanitized, with: "$1\(redactedHomeToken)$2")
            }
            if containsSystemPathRoot(sanitized) {
                sanitized = replace(quotedSystemPathRegex, in: sanitized, with: "$1\(redactedPathToken)$2")
            }
        }

        if utf8Contains(sanitized, "://") {
            if utf8ContainsByte(sanitized, 0x40) {
                sanitized = replace(urlUserInfoRegex, in: sanitized, with: "$1<REDACTED_CRED>@")
            }
            if utf8ContainsByte(sanitized, 0x3F) {
                sanitized = replace(urlQueryRegex, in: sanitized, with: "$1?\(redactedQueryToken)")
            }
            if utf8ContainsByte(sanitized, 0x23) {
                sanitized = replace(urlFragmentRegex, in: sanitized, with: "$1#<REDACTED_FRAGMENT>")
            }
        }
        if utf8ContainsByte(sanitized, 0x3F) && utf8ContainsByte(sanitized, 0x3D) {
            sanitized = replace(standaloneQueryRegex, in: sanitized, with: "?\(redactedQueryToken)")
        }

        if utf8ContainsByte(sanitized, 0x2F) {
            if utf8Contains(sanitized, "/Users/") {
                sanitized = replace(unquotedHomeRegex, in: sanitized, with: redactedHomeToken)
            }
            if utf8Contains(sanitized, "~/") {
                sanitized = replace(tildeHomeRegex, in: sanitized, with: redactedHomeToken)
            }
            if utf8ContainsByte(sanitized, 0x2F) {
                if containsSystemPathRoot(sanitized) {
                    sanitized = replace(unquotedSystemPathRegex, in: sanitized, with: redactedPathToken)
                }
                if utf8HasAtLeastTwo(sanitized, 0x2F) {
                    sanitized = replace(multiSegmentPosixPathRegex, in: sanitized, with: redactedPathToken)
                }
                if utf8ContainsByte(sanitized, 0x2F) {
                    sanitized = replace(relativeMultiSegmentPathRegex, in: sanitized, with: redactedPathToken)
                }
            }
        }

        if utf8ContainsCaseInsensitiveBearer(sanitized) {
            sanitized = replace(bearerTokenRegex, in: sanitized, with: "Bearer \(redactedSecretToken)")
        }
        if (utf8ContainsByte(sanitized, 0x3A) || utf8ContainsByte(sanitized, 0x3D)) && utf8ContainsASCIILetter(sanitized) {
            sanitized = replace(keyValueSecretRegex, in: sanitized, with: "$1=\(redactedSecretToken)")
        }
        if containsKnownSecretTrigger(sanitized) {
            sanitized = replace(knownSecretTokenRegex, in: sanitized, with: redactedSecretToken)
        }
        if utf8ContainsByte(sanitized, 0x40) && utf8ContainsByte(sanitized, 0x2E) {
            sanitized = replace(emailRegex, in: sanitized, with: redactedEmailToken)
        }

        sanitized = redactBalancedCurlyDoubleQuotes(in: sanitized)
        if utf8ContainsByte(sanitized, 0x2E) {
            if utf8ContainsByte(sanitized, 0x27) {
                sanitized = replace(singleQuotedFilenameRegex, in: sanitized, with: "'\(redactedFileToken)'")
            }
            if utf8Contains(sanitized, "‘") && utf8Contains(sanitized, "’") {
                sanitized = replace(curlySingleQuotedFilenameRegex, in: sanitized, with: "‘\(redactedFileToken)’")
            }
            if utf8ContainsByte(sanitized, 0x22) {
                sanitized = replace(doubleQuotedFilenameRegex, in: sanitized, with: "\"\(redactedFileToken)\"")
            }
            sanitized = replace(bareFilenameRegex, in: sanitized, with: redactedFileToken)
        }

        return sanitized.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func redact(_ raw: String) -> String {
        truncate(redactUnbounded(raw))
    }

    /// Extra-strict sanitization for boundary diagnostic summaries: removes quoted payloads,
    /// curly-quoted Foundation filenames (while preserving English contractions), bare filenames, and card-like numbers.
    public static func redactBoundarySummary(_ raw: String) -> String {
        var sanitized = redactUnbounded(raw)
        if utf8ContainsByte(sanitized, 0x22) {
            sanitized = replace(doubleQuotedPayloadRegex, in: sanitized, with: "\"<REDACTED>\"")
        }
        if utf8ContainsByte(sanitized, 0x27) {
            sanitized = replace(singleQuotedPayloadRegex, in: sanitized, with: "'<REDACTED>'")
        }
        if utf8Contains(sanitized, "‘") && utf8Contains(sanitized, "’") {
            sanitized = replace(curlySingleQuotedPayloadRegex, in: sanitized, with: "‘<REDACTED>’")
        }
        if utf8ContainsByte(sanitized, 0x60) {
            sanitized = replace(backtickPayloadRegex, in: sanitized, with: "`<REDACTED>`")
        }
        if utf8ContainsDigitOrNonASCII(sanitized) {
            sanitized = replace(cardNumberRegex, in: sanitized, with: "<REDACTED_NUMBER>")
        }
        return truncate(sanitized.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
