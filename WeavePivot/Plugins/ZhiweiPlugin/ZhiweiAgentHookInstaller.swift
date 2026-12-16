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
        try FileManager.default.createDirectory(at: hooksDirectoryURL, withIntermediateDirectories: true)
        let scriptContent = Self.bridgeScriptSource(hooksDirectoryPath: hooksDirectoryURL.path)
        try writeTextAtomically(scriptContent, to: bridgeScriptURL, permissions: 0o755)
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
        if FileManager.default.fileExists(atPath: claudeSettingsURL.path) {
            let existingData = try Data(contentsOf: claudeSettingsURL)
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
        guard FileManager.default.fileExists(atPath: claudeSettingsURL.path) else { return }
        let existingData = try Data(contentsOf: claudeSettingsURL)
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
        let exists = fm.fileExists(atPath: codexConfigURL.path)
        guard exists || install else { return }
        let data = exists ? try Data(contentsOf: codexConfigURL) : Data()
        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        let newline = text.range(of: "\r\n") == nil ? "\n" : "\r\n"
        let assignment = try Self.notifyAssignment(in: text)
        let original = assignment.map { String(text[$0.range]) }
        let chained = original == managedNotification(chained: true)
        let managed = chained || original == managedNotification(chained: false)
        var replacement = ""
        if managed {
            if chained {
                let saved = try Data(contentsOf: codexPreviousNotifyURL)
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
            guard try Data(contentsOf: codexConfigURL) == data else { throw CocoaError(.fileWriteUnknown) }
        } else if fm.fileExists(atPath: codexConfigURL.path) {
            throw CocoaError(.fileWriteFileExists)
        }
        try writeTextAtomically(output, to: codexConfigURL)
        if !install && chained { try fm.removeItem(at: codexPreviousNotifyURL) }
    }

    /// Recognize only an unambiguous top-level notify string array. Never rewrite a partial value.
    private static func notifyAssignment(in text: String) throws -> (range: Range<String.Index>, argv: [String])? {
        let invalid = CocoaError(.fileReadCorruptFile)
        // This bounded parser cannot distinguish assignments embedded inside TOML multiline
        // strings. Fail closed so installation never edits string contents as live settings.
        guard !text.contains("\"\"\"") && !text.contains("'''") else { throw invalid }
        var cursor = text.startIndex
        var found: (range: Range<String.Index>, argv: [String])?
        while cursor < text.endIndex {
            let start = cursor
            let end = text[start...].firstIndex(where: \.isNewline) ?? text.endIndex
            let line = text[start..<end].trimmingCharacters(in: .whitespaces)
            cursor = end == text.endIndex ? end : text.index(after: end)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("[") {
                break
            }
            guard !line.contains("\"\"\""), !line.contains(String(repeating: "'", count: 3)) else { throw invalid }
            guard let eq = text[start..<end].firstIndex(of: "=") else { continue }
            let key = text[start..<eq].trimmingCharacters(in: .whitespaces)
            guard ["notify", "'notify'", "\"notify\""].contains(key) else {
                if key.hasPrefix("notify.") || key.contains("\\") { throw invalid }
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
        guard !FileManager.default.fileExists(atPath: backupURL.path) else { return }
        try data.write(to: backupURL, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupURL.path)
    }

    private func writeJSONObjectAtomically(_ obj: [String: Any], to url: URL, permissions: mode_t = 0o600) throws {
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
        try writeTextAtomically(String(decoding: data, as: UTF8.self), to: url, permissions: permissions)
    }

    private func writeTextAtomically(_ text: String, to url: URL, permissions: mode_t = 0o600) throws {
        let tmpURL = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        try Data(text.utf8).write(to: tmpURL, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: tmpURL) }
        guard Darwin.chmod(tmpURL.path, permissions) == 0, Darwin.rename(tmpURL.path, url.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func shellSingleQuote(_ path: String) -> String {
        let escaped = path.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }

    private static func escapeTOMLString(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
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
        if (open(my $pf, '<', $ptr_file)) {
            my $line = <$pf>;
            close($pf);
            if (defined $line) {
                $line =~ s/[\\r\\n]+$//;
                $sock_path = $line if length($line) > 0;
            }
        }

        if (-S $sock_path) {
            my $sock = IO::Socket::UNIX->new(
                Type    => SOCK_STREAM(),
                Peer    => $sock_path,
                Timeout => 1.5,
            );
            if ($sock) {
                my $encoded = eval { encode_json($payload) } // '{}';
                print $sock "$encoded\\n";
                $sock->flush();
                if ($approve) {
                    my $resp = <$sock>;
                    if (defined $resp && length($resp) > 0) {
                        print STDOUT $resp;
                    }
                }
                close($sock);
            }
        }

        if ($chain_codex_file ne '' && -r $chain_codex_file) {
            if (open(my $cf, '<', $chain_codex_file)) {
                local $/ = undef;
                my $ctext = <$cf> // '';
                close($cf);
                my $cobj = eval { decode_json($ctext) };
                if (ref($cobj) eq 'HASH' && ref($cobj->{argv}) eq 'ARRAY' && @{$cobj->{argv}}) {
                    my @cmd = (@{$cobj->{argv}}, @positional);
                    exec(@cmd);
                }
            }
        }

        exit 0;
        """
    }
}
