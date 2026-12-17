import Darwin
import Foundation

/// Status snapshot for managed one-click AI Coding Agent Hook integrations (`ADR-038`).
public struct ZhiweiAgentHookInstallStatus: Sendable, Equatable {
    public let claudeCodeInstalled: Bool
    public let codexCLIInstalled: Bool
    public let claudeConfigExists: Bool
    public let codexConfigExists: Bool
    public let bridgeScriptPath: String

    public init(
        claudeCodeInstalled: Bool = false,
        codexCLIInstalled: Bool = false,
        claudeConfigExists: Bool = false,
        codexConfigExists: Bool = false,
        bridgeScriptPath: String = ""
    ) {
        self.claudeCodeInstalled = claudeCodeInstalled
        self.codexCLIInstalled = codexCLIInstalled
        self.claudeConfigExists = claudeConfigExists
        self.codexConfigExists = codexConfigExists
        self.bridgeScriptPath = bridgeScriptPath
    }
}

/// Non-destructive, backup-first, marker-tagged one-click Hook manager for Claude Code & Codex CLI (`ADR-038`).
///
/// Guarantees:
/// - Never alters or deletes any user/third-party hook entries (e.g. `rtk`, `rex`, `SkyComputerUseClient`, `oh-my-codex`).
/// - Creates one-time `.weavepivot.bak` backups before first modification and writes target configs atomically.
/// - Generates a zero-dependency `/usr/bin/perl` (`IO::Socket::UNIX` + `JSON::PP`) bridge script that exits `0`
///   cleanly in `<15ms` when WeavePivot is closed or paused (never hangs or blocks an AI Agent).
public struct ZhiweiAgentHookInstaller: Sendable {
    public static let bridgeMarker = "weavepivot-agent-bridge"
    public static let bridgeFileName = "weavepivot-agent-bridge"
    public static let codexPreviousNotifyFileName = "codex-previous-notify.json"

    public let hooksDirectoryURL: URL
    public let claudeSettingsURL: URL
    public let codexConfigURL: URL

    public var bridgeScriptURL: URL {
        hooksDirectoryURL.appendingPathComponent(Self.bridgeFileName)
    }

    public var codexPreviousNotifyURL: URL {
        hooksDirectoryURL.appendingPathComponent(Self.codexPreviousNotifyFileName)
    }

    public init(
        hooksDirectoryURL: URL? = nil,
        claudeSettingsURL: URL? = nil,
        codexConfigURL: URL? = nil
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let hooksDirectoryURL {
            self.hooksDirectoryURL = hooksDirectoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? home.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.hooksDirectoryURL = appSupport
                .appendingPathComponent("WeavePivot", isDirectory: true)
                .appendingPathComponent("agent-hooks", isDirectory: true)
        }
        self.claudeSettingsURL = claudeSettingsURL
            ?? home.appendingPathComponent(".claude/settings.json")
        self.codexConfigURL = codexConfigURL
            ?? home.appendingPathComponent(".codex/config.toml")
    }

    public func currentStatus() -> ZhiweiAgentHookInstallStatus {
        let fm = FileManager.default
        let claudeExists = fm.fileExists(atPath: claudeSettingsURL.path)
        let codexExists = fm.fileExists(atPath: codexConfigURL.path)

        let claudeInstalled: Bool = {
            guard claudeExists,
                  let data = try? Data(contentsOf: claudeSettingsURL),
                  let text = String(data: data, encoding: .utf8) else {
                return false
            }
            return text.contains(Self.bridgeMarker)
        }()

        let codexInstalled: Bool = {
            guard codexExists,
                  let data = try? Data(contentsOf: codexConfigURL),
                  let text = String(data: data, encoding: .utf8) else {
                return false
            }
            return text.contains(Self.bridgeMarker)
        }()

        return ZhiweiAgentHookInstallStatus(
            claudeCodeInstalled: claudeInstalled,
            codexCLIInstalled: codexInstalled,
            claudeConfigExists: claudeExists,
            codexConfigExists: codexExists,
            bridgeScriptPath: bridgeScriptURL.path
        )
    }

    @discardableResult
    public func ensureBridgeScriptInstalled() throws -> URL {
        try FileManager.default.createDirectory(
            at: hooksDirectoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let dirFD = Darwin.open(hooksDirectoryURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard dirFD >= 0 else {
            throw CocoaError(.fileWriteNoPermission)
        }
        defer { Darwin.close(dirFD) }
        var dirStat = stat()
        guard Darwin.fstat(dirFD, &dirStat) == 0,
              (dirStat.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              dirStat.st_uid == Darwin.geteuid(),
              Darwin.fchmod(dirFD, mode_t(0o700)) == 0 else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let scriptContent = Self.bridgeScriptSource(hooksDirectoryPath: hooksDirectoryURL.path)
        try writeTextAtomically(scriptContent, to: bridgeScriptURL, permissions: 0o700)
        return bridgeScriptURL
    }

    // MARK: - Claude Code (~/.claude/settings.json)

    public func installClaudeCode(includeInlineApproval: Bool = true) throws {
        let scriptURL = try ensureBridgeScriptInstalled()
        try FileManager.default.createDirectory(
            at: claudeSettingsURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var root: [String: Any] = [:]
        if Self.pathExistsOrIsSymlink(claudeSettingsURL) {
            let existingData = try Self.readRegularFileData(at: claudeSettingsURL)
            try createOneTimeBackupIfNeeded(for: claudeSettingsURL, data: existingData)
            if !existingData.isEmpty {
                guard let parsed = try JSONSerialization.jsonObject(with: existingData) as? [String: Any] else {
                    throw CocoaError(.propertyListReadCorrupt)
                }
                root = parsed
            }
        }

        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        let quotedBridge = Self.shellSingleQuote(scriptURL.path)
        let observeCommand = "\(quotedBridge) --agent claude"
        let approveCommand = "\(quotedBridge) --agent claude --approve"

        let observeEvents = [
            "SessionStart",
            "UserPromptSubmit",
            "PreToolUse",
            "PostToolUse",
            "Notification",
            "Stop",
            "SessionEnd",
        ]

        // Remove any legacy WeavePivot entries from all hook buckets first (including SubagentStop if previously added).
        for key in Array(hooks.keys) {
            if let existingGroups = hooks[key] as? [[String: Any]] {
                let cleaned = Self.stripWeavePivotEntries(from: existingGroups)
                if cleaned.isEmpty {
                    hooks.removeValue(forKey: key)
                } else {
                    hooks[key] = cleaned
                }
            }
        }

        for eventName in observeEvents {
            var groups = (hooks[eventName] as? [[String: Any]]) ?? []
            groups.append([
                "hooks": [
                    [
                        "type": "command",
                        "command": observeCommand,
                        "timeout": 5,
                    ]
                ]
            ])
            hooks[eventName] = groups
        }

        if includeInlineApproval {
            var permGroups = (hooks["PermissionRequest"] as? [[String: Any]]) ?? []
            permGroups.append([
                "hooks": [
                    [
                        "type": "command",
                        "command": approveCommand,
                        "timeout": 120,
                    ]
                ]
            ])
            hooks["PermissionRequest"] = permGroups
        }

        root["hooks"] = hooks
        try writeJSONObjectAtomically(root, to: claudeSettingsURL)
    }

    public func uninstallClaudeCode() throws {
        guard Self.pathExistsOrIsSymlink(claudeSettingsURL) else { return }
        let existingData = try Self.readRegularFileData(at: claudeSettingsURL)
        guard var root = try JSONSerialization.jsonObject(with: existingData) as? [String: Any] else {
            return
        }
        guard var hooks = root["hooks"] as? [String: Any] else {
            return
        }
        for key in Array(hooks.keys) {
            if let existingGroups = hooks[key] as? [[String: Any]] {
                let cleaned = Self.stripWeavePivotEntries(from: existingGroups)
                if cleaned.isEmpty {
                    hooks.removeValue(forKey: key)
                } else {
                    hooks[key] = cleaned
                }
            }
        }
        if hooks.isEmpty {
            root.removeValue(forKey: "hooks")
        } else {
            root["hooks"] = hooks
        }
        try writeJSONObjectAtomically(root, to: claudeSettingsURL)
    }

    // MARK: - Codex CLI (~/.codex/config.toml)

    public func installCodexCLI() throws {
        try updateCodexNotification(install: true)
    }

    public func uninstallCodexCLI() throws {
        try updateCodexNotification(install: false)
    }

    private func managedNotification(chained: Bool) -> String {
        var args = [bridgeScriptURL.path, "--agent", "codex"]
        if chained { args += ["--chain-codex-file", codexPreviousNotifyURL.path] }
        let encoded = args.map { "\"\(Self.escapeTOMLString($0))\"" }.joined(separator: ", ")
        return "notify = [ \(encoded) ] # \(Self.bridgeMarker)"
    }

    private func updateCodexNotification(install: Bool) throws {
        let fm = FileManager.default
        let exists = Self.pathExistsOrIsSymlink(codexConfigURL)
        guard exists || install else { return }
        let data = exists ? try Self.readRegularFileData(at: codexConfigURL) : Data()
        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        let newline = text.range(of: "\r\n") == nil ? "\n" : "\r\n"
        let managedLines: Set<String> = [
            managedNotification(chained: true),
            managedNotification(chained: false)
        ]
        let assignment = try Self.notifyAssignment(
            in: text,
            managedLinesForUninstall: install ? nil : managedLines
        )
        let original = assignment.map { String(text[$0.range]) }
        let chained = original == managedNotification(chained: true)
        let managed = chained || original == managedNotification(chained: false)
        var replacement = ""
        if managed {
            if chained {
                let saved = try Self.readRegularFileData(at: codexPreviousNotifyURL)
                guard let object = try JSONSerialization.jsonObject(with: saved) as? [String: Any],
                      let line = object["originalLine"] as? String,
                      let parsed = try Self.notifyAssignment(in: line),
                      parsed.range == line.startIndex..<line.endIndex,
                      parsed.argv == object["argv"] as? [String] else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                replacement = line
            }
            if install {
                try ensureBridgeScriptInstalled()
                return
            }
        } else {
            guard install else { return } // A user edit supersedes our managed entry.
            guard assignment?.argv.first != bridgeScriptURL.path else { throw CocoaError(.fileReadCorruptFile) }
            replacement = managedNotification(chained: assignment != nil)
        }

        if exists { try createOneTimeBackupIfNeeded(for: codexConfigURL, data: data) }
        if install {
            try fm.createDirectory(at: codexConfigURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try ensureBridgeScriptInstalled()
            if let original, let assignment {
                try writeJSONObjectAtomically(["originalLine": original, "argv": assignment.argv], to: codexPreviousNotifyURL)
            }
        }
        var output = text
        if let assignment {
            var end = assignment.range.upperBound
            if replacement.isEmpty, end < text.endIndex, text[end].isNewline { end = text.index(after: end) }
            output.replaceSubrange(assignment.range.lowerBound..<end, with: replacement)
        } else {
            output = replacement + newline + text
        }
        if exists {
            guard try Self.readRegularFileData(at: codexConfigURL) == data else { throw CocoaError(.fileWriteUnknown) }
        } else if Self.pathExistsOrIsSymlink(codexConfigURL) {
            throw CocoaError(.fileWriteFileExists)
        }
        try writeTextAtomically(output, to: codexConfigURL)
        if !install && chained { try fm.removeItem(at: codexPreviousNotifyURL) }
    }

    /// Recognize only an unambiguous top-level notify string array. Never rewrite a partial value.
    private static func notifyAssignment(
        in text: String,
        managedLinesForUninstall: Set<String>? = nil
    ) throws -> (range: Range<String.Index>, argv: [String])? {
        let invalid = CocoaError(.fileReadCorruptFile)
        var cursor = text.startIndex
        var found: (range: Range<String.Index>, argv: [String])?
        var activeMultilineDelimiter: String?
        while cursor < text.endIndex {
            let start = cursor
            let end = text[start...].firstIndex(where: \.isNewline) ?? text.endIndex
            let rawLine = text[start..<end]
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            cursor = end == text.endIndex ? end : text.index(after: end)

            if let delimiter = activeMultilineDelimiter {
                // Only reached in uninstall mode when skipping a top-level multiline string literal.
                if Self.closesMultilineString(in: rawLine, delimiter: delimiter) {
                    activeMultilineDelimiter = nil
                }
                continue
            }

            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("[") {
                break
            }
            if let opening = Self.firstMultilineDelimiter(in: rawLine) {
                guard let managedLinesForUninstall else {
                    // Fail closed during installation so a bounded parser never edits multiline string contents.
                    throw invalid
                }
                if let existing = found, managedLinesForUninstall.contains(String(text[existing.range])) {
                    break
                }
                if !Self.closesMultilineString(in: rawLine[opening.afterOpen...], delimiter: opening.delimiter) {
                    activeMultilineDelimiter = opening.delimiter
                }
                continue
            }
            guard let eq = rawLine.firstIndex(of: "=") else { continue }
            let key = rawLine[..<eq].trimmingCharacters(in: .whitespaces)
            guard ["notify", "'notify'", "\"notify\""].contains(key) else {
                if key.hasPrefix("notify.") || key.contains("\\") {
                    if managedLinesForUninstall != nil { continue }
                    throw invalid
                }
                continue
            }
            guard found == nil else { throw invalid }
            var input = text[text.index(after: eq)...]
            func skipTrivia() {
                while let c = input.first {
                    if c.isWhitespace { input.removeFirst() }
                    else if c == "#" { input = input.drop(while: { !$0.isNewline }) }
                    else { break }
                }
            }
            skipTrivia()
            guard input.popFirst() == "[" else { throw invalid }
            var argv: [String] = []
            while true {
                skipTrivia()
                if input.first == "]" { input.removeFirst(); break }
                let mark = input.startIndex
                guard let quote = input.popFirst(), quote == "'" || quote == "\"" else { throw invalid }
                while let c = input.first, c != quote {
                    guard !c.isNewline else { throw invalid }
                    input.removeFirst()
                    if quote == "\"", c == "\\" { guard input.popFirst() != nil else { throw invalid } }
                }
                guard input.popFirst() == quote else { throw invalid }
                let token = text[mark..<input.startIndex]
                if quote == "'" { argv.append(String(token.dropFirst().dropLast())) }
                else { argv.append(try JSONDecoder().decode(String.self, from: Data(token.utf8))) }
                skipTrivia()
                if input.first == "]" { continue }
                guard input.popFirst() == "," else { throw invalid }
            }
            let tail = input.prefix(while: { !$0.isNewline })
            let comment = tail.trimmingCharacters(in: .whitespaces)
            guard !argv.isEmpty, comment.isEmpty || comment.hasPrefix("#") else { throw invalid }
            found = (start..<tail.endIndex, argv)
            cursor = tail.endIndex
        }
        return found
    }

    /// Scans a TOML line outside single-line strings and `#` comments for a multiline string opener (`"""` or `'''`).
    private static func firstMultilineDelimiter(
        in line: Substring
    ) -> (delimiter: String, afterOpen: Substring.Index)? {
        let doubleDelim = "\"\"\""
        let singleDelim = String(repeating: "'", count: 3)
        var idx = line.startIndex
        while idx < line.endIndex {
            let ch = line[idx]
            if ch == "#" {
                return nil
            }
            if ch == "\"" {
                if line[idx...].hasPrefix(doubleDelim) {
                    let after = line.index(idx, offsetBy: 3)
                    return (doubleDelim, after)
                }
                // Advance past a single-line basic string, respecting backslash escapes.
                idx = line.index(after: idx)
                while idx < line.endIndex {
                    let inner = line[idx]
                    idx = line.index(after: idx)
                    if inner == "\\" {
                        if idx < line.endIndex { idx = line.index(after: idx) }
                    } else if inner == "\"" {
                        break
                    }
                }
                continue
            }
            if ch == "'" {
                if line[idx...].hasPrefix(singleDelim) {
                    let after = line.index(idx, offsetBy: 3)
                    return (singleDelim, after)
                }
                // Advance past a single-line literal string (no escapes in TOML literal strings).
                idx = line.index(after: idx)
                while idx < line.endIndex {
                    let inner = line[idx]
                    idx = line.index(after: idx)
                    if inner == "'" { break }
                }
                continue
            }
            idx = line.index(after: idx)
        }
        return nil
    }

    private static func closesMultilineString(in slice: Substring, delimiter: String) -> Bool {
        if delimiter == String(repeating: "'", count: 3) {
            return slice.range(of: delimiter) != nil
        }
        // Basic multiline string: ignore escaped quotes (`\"`).
        var idx = slice.startIndex
        var consecutiveQuotes = 0
        while idx < slice.endIndex {
            let ch = slice[idx]
            if ch == "\\" {
                consecutiveQuotes = 0
                idx = slice.index(after: idx)
                if idx < slice.endIndex { idx = slice.index(after: idx) }
                continue
            }
            if ch == "\"" {
                consecutiveQuotes += 1
                if consecutiveQuotes >= 3 { return true }
            } else {
                consecutiveQuotes = 0
            }
            idx = slice.index(after: idx)
        }
        return false
    }

    // MARK: - Helpers

    private static func stripWeavePivotEntries(from groups: [[String: Any]]) -> [[String: Any]] {
        var keptGroups: [[String: Any]] = []
        for var group in groups {
            if let hookList = group["hooks"] as? [[String: Any]] {
                let keptHooks = hookList.filter { item in
                    guard let cmd = item["command"] as? String else { return true }
                    return !cmd.contains(Self.bridgeMarker)
                }
                if !keptHooks.isEmpty {
                    group["hooks"] = keptHooks
                    keptGroups.append(group)
                }
            } else if let cmd = group["command"] as? String, cmd.contains(Self.bridgeMarker) {
                continue
            } else {
                keptGroups.append(group)
            }
        }
        return keptGroups
    }

    private func createOneTimeBackupIfNeeded(for targetURL: URL, data: Data) throws {
        let backupURL = URL(fileURLWithPath: targetURL.path + ".weavepivot.bak")
        do {
            try Self.writeFileExclusively(data, to: backupURL, permissions: 0o600)
        } catch let error as POSIXError where error.code == .EEXIST {
            return
        }
    }

    private func writeJSONObjectAtomically(_ obj: [String: Any], to url: URL, permissions: mode_t = 0o600) throws {
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
        try writeTextAtomically(String(decoding: data, as: UTF8.self), to: url, permissions: permissions)
    }

    private func writeTextAtomically(_ text: String, to url: URL, permissions: mode_t = 0o600) throws {
        try Self.rejectSymlink(at: url)
        let tmpURL = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        try Self.writeFileExclusively(Data(text.utf8), to: tmpURL, permissions: permissions)
        defer { _ = Darwin.unlink(tmpURL.path) }
        guard Darwin.rename(tmpURL.path, url.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func pathExistsOrIsSymlink(_ url: URL) -> Bool {
        var st = stat()
        return Darwin.lstat(url.path, &st) == 0
    }

    private static func rejectSymlink(at url: URL) throws {
        var st = stat()
        if Darwin.lstat(url.path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK {
            throw POSIXError(.ELOOP)
        }
    }

    private static func readRegularFileData(at url: URL) throws -> Data {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { _ = Darwin.close(fd) }
        var st = stat()
        guard Darwin.fstat(fd, &st) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            throw POSIXError(.EINVAL)
        }
        var result = Data()
        if st.st_size > 0 && st.st_size <= 16 * 1024 * 1024 {
            result.reserveCapacity(Int(st.st_size))
        }
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let n = buffer.withUnsafeMutableBytes { ptr in
                Darwin.read(fd, ptr.baseAddress, ptr.count)
            }
            if n > 0 {
                result.append(buffer, count: n)
            } else if n == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
        return result
    }

    private static func writeFileExclusively(_ data: Data, to url: URL, permissions: mode_t) throws {
        let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, permissions)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        var closed = false
        do {
            if !data.isEmpty {
                try data.withUnsafeBytes { raw in
                    guard let base = raw.baseAddress else { return }
                    var written = 0
                    while written < raw.count {
                        let n = Darwin.write(fd, base.advanced(by: written), raw.count - written)
                        if n > 0 {
                            written += n
                        } else if n < 0 && errno == EINTR {
                            continue
                        } else {
                            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                        }
                    }
                }
            }
            guard Darwin.fchmod(fd, permissions) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            let closeRC = Darwin.close(fd)
            closed = true
            guard closeRC == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            if !closed { _ = Darwin.close(fd) }
            _ = Darwin.unlink(url.path)
            throw error
        }
    }

    private static func shellSingleQuote(_ path: String) -> String {
        let escaped = path.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }

    static func escapeTOMLString(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 0x5C: out.append("\\\\")
            case 0x22: out.append("\\\"")
            case 0x08: out.append("\\b")
            case 0x09: out.append("\\t")
            case 0x0A: out.append("\\n")
            case 0x0C: out.append("\\f")
            case 0x0D: out.append("\\r")
            case 0x00...0x1F, 0x7F:
                out.append(String(format: "\\u%04X", scalar.value))
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// Zero-dependency `/usr/bin/perl` local bridge script (`IO::Socket::UNIX` + `JSON::PP`, base macOS).
    public static func bridgeScriptSource(hooksDirectoryPath: String) -> String {
        let escapedDir = hooksDirectoryPath
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        return """
        #!/usr/bin/perl
        # WeavePivot 知微 — Managed Local AI Coding Agent Bridge (AF_UNIX, Zero Network Ports, ADR-038)
        use strict;
        use warnings;
        use File::Basename qw(dirname);
        use IO::Socket::UNIX;
        use JSON::PP qw(decode_json encode_json);
        use Time::HiRes qw(time);
        $SIG{PIPE} = 'IGNORE';

        my $hooks_dir = '\(escapedDir)';
        my $agent = '';
        my $approve = 0;
        my $chain_codex_file = '';
        my @positional = ();

        my $i = 0;
        while ($i <= $#ARGV) {
            my $arg = $ARGV[$i];
            if ($arg eq '--agent' && $i + 1 <= $#ARGV) {
                $agent = $ARGV[++$i];
            } elsif ($arg eq '--approve') {
                $approve = 1;
            } elsif ($arg eq '--chain-codex-file' && $i + 1 <= $#ARGV) {
                $chain_codex_file = $ARGV[++$i];
            } else {
                push @positional, $arg;
            }
            $i++;
        }

        my $raw = '';
        if ($agent eq 'codex' && @positional) {
            $raw = $positional[-1];
        } else {
            local $/ = undef;
            $raw = <STDIN> // '';
        }

        my $payload = {};
        if (length($raw) > 0) {
            eval {
                my $decoded = decode_json($raw);
                $payload = $decoded if ref($decoded) eq 'HASH';
            };
        }

        if ($agent ne '' && !defined $payload->{agent}) {
            if ($agent eq 'claude') { $payload->{agent} = 'Claude'; }
            elsif ($agent eq 'codex') { $payload->{agent} = 'Codex'; }
            elsif ($agent eq 'gemini') { $payload->{agent} = 'Gemini'; }
            elsif ($agent eq 'opencode') { $payload->{agent} = 'OpenCode'; }
            else { $payload->{agent} = $agent; }
        }

        my $now = time();
        $payload->{timestamp} //= $now;
        $payload->{event_id} //= sprintf('wp-%.3f-%d-%04d', $now, $$, int(rand(10000)));
        if (defined $ENV{__CFBundleIdentifier} && length($ENV{__CFBundleIdentifier}) > 0) {
            $payload->{terminal_bundle_id} //= $ENV{__CFBundleIdentifier};
        } elsif (defined $ENV{REX_SESSION_ID} || defined $ENV{REX_PANE_ID}) {
            $payload->{terminal_bundle_id} //= 'com.superlogical.rex';
            $payload->{term_program} //= 'Rex';
        }
        if (defined $ENV{TERM_PROGRAM} && length($ENV{TERM_PROGRAM}) > 0) {
            $payload->{term_program} //= $ENV{TERM_PROGRAM};
        } elsif (defined $ENV{LC_TERMINAL} && length($ENV{LC_TERMINAL}) > 0) {
            $payload->{term_program} //= $ENV{LC_TERMINAL};
        }
        if ($approve) {
            $payload->{expect_decision} = JSON::PP::true;
            $payload->{request_id} //= sprintf('req-%.3f-%d-%04d', $now, $$, int(rand(10000)));
        }

        my $sock_path = "$hooks_dir/agent.sock";
        my $ptr_file = "$hooks_dir/socket-path.txt";
        my @pst = lstat($ptr_file);
        if (@pst && -f _ && $pst[4] == $< && (($pst[2] & 0077) == 0)) {
            if (open(my $pf, '<', $ptr_file)) {
                my $line = <$pf>;
                close($pf);
                if (defined $line) {
                    $line =~ s/[\\r\\n]+$//;
                    $sock_path = $line if length($line) > 0;
                }
            }
        }

        my $sock_dir = dirname($sock_path);
        my @dst = lstat($sock_dir);
        my $dir_safe = (@dst && -d _ && $dst[4] == $< && (($dst[2] & 0077) == 0)) ? 1 : 0;
        my @sst = lstat($sock_path);
        my $sock_safe = (@sst && -S _ && $sst[4] == $< && (($sst[2] & 0077) == 0)) ? 1 : 0;

        if ($dir_safe && $sock_safe) {
            my $sock = IO::Socket::UNIX->new(
                Type    => SOCK_STREAM(),
                Peer    => $sock_path,
                Timeout => 1.5,
            );
            if ($sock) {
                # Verify peer kernel credentials via macOS SOL_LOCAL (0) / LOCAL_PEERCRED (0x001).
                my $cred = getsockopt($sock, 0, 0x001);
                my $peer_ok = 0;
                if (defined $cred && length($cred) >= 8) {
                    my ($cr_ver, $cr_uid) = unpack('L L', $cred);
                    $peer_ok = ($cr_ver == 0 && $cr_uid == $<) ? 1 : 0;
                }
                if ($peer_ok) {
                    my $encoded = eval { encode_json($payload) } // '{}';
                    print $sock "$encoded\\n";
                    $sock->flush();
                    if ($approve) {
                        my $resp = <$sock>;
                        if (defined $resp && length($resp) > 0) {
                            print STDOUT $resp;
                        }
                    }
                }
                close($sock);
            }
        }

        if ($chain_codex_file ne '') {
            my @lst = lstat($chain_codex_file);
            if (@lst && -f _ && $lst[4] == $< && ($lst[2] & 0077) == 0) {
                if (open(my $cf, '<', $chain_codex_file)) {
                    my @fst = stat($cf);
                    if (@fst && $fst[0] == $lst[0] && $fst[1] == $lst[1] && -f _ && $fst[4] == $< && ($fst[2] & 0077) == 0) {
                        local $/ = undef;
                        my $ctext = <$cf> // '';
                        close($cf);
                        my $cobj = eval { decode_json($ctext) };
                        if (ref($cobj) eq 'HASH' && ref($cobj->{argv}) eq 'ARRAY' && @{$cobj->{argv}}) {
                            my @argv = @{$cobj->{argv}};
                            my $valid = (defined $argv[0] && !ref($argv[0]) && length($argv[0]) > 0);
                            for my $a (@argv) {
                                $valid = 0 if !defined($a) || ref($a);
                            }
                            if ($valid) {
                                my @cmd = (@argv, @positional);
                                exec { $cmd[0] } @cmd;
                            }
                        }
                    } else {
                        close($cf);
                    }
                }
            }
        }

        exit 0;
        """
    }
}
