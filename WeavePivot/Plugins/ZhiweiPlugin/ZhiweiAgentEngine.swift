import Foundation
import WeavePluginKit

/// Supported first-class AI Coding Agent CLI targets for managed one-click Hook install/uninstall (`ADR-038`).
public enum ZhiweiAgentHookTarget: String, Codable, Sendable, Equatable, CaseIterable {
    case claudeCode
    case codexCLI
}

/// Interactive tool approval verdict returned over the local `AF_UNIX` bridge socket (`ADR-038`).
public enum ZhiweiAgentApprovalDecision: String, Codable, Sendable, Equatable {
    case allow
    case deny

    /// Encodes the official Claude Code `PermissionRequest` hook JSON response line.
    public func claudeHookResponseLine(denyReason: String = "Denied from WeavePivot Island") -> Data {
        var decisionDict: [String: Any] = ["behavior": rawValue]
        if self == .deny {
            decisionDict["message"] = denyReason
        }
        let payload: [String: Any] = [
            "hookSpecificOutput": [
                "hookEventName": "PermissionRequest",
                "decision": decisionDict,
            ]
        ]
        if let json = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
           var text = String(data: json, encoding: .utf8) {
            text.append("\n")
            return Data(text.utf8)
        }
        return Data("{\"hookSpecificOutput\":{\"hookEventName\":\"PermissionRequest\",\"decision\":{\"behavior\":\"\(rawValue)\"}}}\n".utf8)
    }
}

/// Normalized local AI Coding Agent lifecycle event parsed from either `AF_UNIX` socket JSON or atomic file drop (`ADR-038`).
public struct ZhiweiAgentHookEvent: Sendable, Equatable {
    public let eventID: String?
    public let sessionID: String
    public let agentName: String
    public let hookEventName: String?
    public let phase: JadeLivePulseAgentPhase
    public let riskLevel: JadeAgentToolRiskLevel
    public let toolName: String?
    public let detailPreview: String?
    public let projectName: String?
    public let terminalBundleID: String?
    public let terminalName: String?
    public let approvalRequestID: String?
    public let durationSeconds: TimeInterval?
    public let progress: Double?
    public let stopHookActive: Bool
    public let isSubagent: Bool
    public let isSessionEnd: Bool
    public let isTurnStart: Bool
    public let timestamp: Date

    public init(
        eventID: String? = nil,
        sessionID: String,
        agentName: String,
        hookEventName: String? = nil,
        phase: JadeLivePulseAgentPhase,
        riskLevel: JadeAgentToolRiskLevel = .unknown,
        toolName: String? = nil,
        detailPreview: String? = nil,
        projectName: String? = nil,
        terminalBundleID: String? = nil,
        terminalName: String? = nil,
        approvalRequestID: String? = nil,
        durationSeconds: TimeInterval? = nil,
        progress: Double? = nil,
        stopHookActive: Bool = false,
        isSubagent: Bool = false,
        isSessionEnd: Bool = false,
        isTurnStart: Bool = false,
        timestamp: Date = Date()
    ) {
        self.eventID = eventID
        self.sessionID = sessionID
        self.agentName = agentName
        self.hookEventName = hookEventName
        self.phase = phase
        self.riskLevel = riskLevel
        self.toolName = toolName
        self.detailPreview = detailPreview
        self.projectName = projectName
        self.terminalBundleID = terminalBundleID
        self.terminalName = terminalName
        self.approvalRequestID = approvalRequestID
        self.durationSeconds = durationSeconds
        self.progress = progress.map { min(1.0, max(0.0, $0)) }
        self.stopHookActive = stopHookActive
        self.isSubagent = isSubagent
        self.isSessionEnd = isSessionEnd
        self.isTurnStart = isTurnStart
        self.timestamp = timestamp
    }

    /// True when this hook payload is background subagent churn or a re-entrant `stop_hook_active` loop.
    public var shouldIgnoreAsNoise: Bool {
        isSubagent || stopHookActive
    }
}

/// Pure, forgiving JSON parser & terminal/risk classifier for local AI Coding Agent hooks (`ADR-038`).
public enum ZhiweiAgentHookEventParser {
    public static func parse(
        data: Data,
        fileName: String? = nil,
        receivedAt: Date = Date()
    ) -> ZhiweiAgentHookEvent? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return parseDictionary(obj, fileName: fileName, receivedAt: receivedAt)
    }

    public static func parseDictionary(
        _ obj: [String: Any],
        fileName: String? = nil,
        receivedAt: Date = Date()
    ) -> ZhiweiAgentHookEvent? {
        let stem = fileName.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? ""
        let rawSessionID = (obj["session_id"] as? String)
            ?? (obj["thread-id"] as? String)
            ?? (obj["thread_id"] as? String)
            ?? (obj["id"] as? String)
            ?? stem
        let trimmedSession = rawSessionID.trimmingCharacters(in: .whitespacesAndNewlines)
        let sessionID = trimmedSession.isEmpty ? (stem.isEmpty ? "default-session" : stem) : trimmedSession

        let hookEvent = (obj["hook_event_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hookLower = hookEvent?.lowercased() ?? ""

        let isSubagent = hookLower == "subagentstop"
            || hookLower == "subagentstart"
            || (obj["is_subagent"] as? Bool == true)
        let stopHookActive = (obj["stop_hook_active"] as? Bool == true)
            || ((obj["stop_hook_active"] as? NSNumber)?.boolValue == true)
        let isSessionEnd = hookLower == "sessionend"
            || ((obj["state"] as? String)?.lowercased() == "session_end")
        let isTurnStart = hookLower == "userpromptsubmit"
            || hookLower == "sessionstart"
            || ((obj["state"] as? String)?.lowercased() == "started")

        let rawAgent = (obj["agent"] as? String)
            ?? (obj["agent_name"] as? String)
            ?? inferAgentName(from: obj, fileNameStem: stem)
        let agentName = sanitizeShort(rawAgent, maxLength: 20) ?? "Agent"

        let toolName = sanitizeShort((obj["tool"] as? String) ?? (obj["tool_name"] as? String), maxLength: 28)
        let phase = resolvePhase(from: obj, hookLower: hookLower, hasToolName: toolName != nil)
        let riskLevel = classifyRisk(toolName: toolName, toolInput: obj["tool_input"] as? [String: Any])

        let cwd = (obj["cwd"] as? String)
            ?? (obj["workspace"] as? String)
            ?? (obj["project_dir"] as? String)
        let projectName = sanitizeShort(
            (obj["project"] as? String) ?? extractProjectName(fromCWD: cwd),
            maxLength: 28
        )

        let detailPreview = extractDetailPreview(from: obj, toolName: toolName)
        let (terminalBundleID, terminalName) = resolveTerminalIdentity(from: obj)

        let rawEventID = (obj["event_id"] as? String) ?? (obj["turn_id"] as? String)
        let eventID = sanitizeShort(rawEventID, maxLength: 64)

        let rawRequestID = (obj["request_id"] as? String) ?? (obj["approval_request_id"] as? String)
        let approvalRequestID: String? = if let req = sanitizeShort(rawRequestID, maxLength: 64),
                                            (obj["expect_decision"] as? Bool == true) || hookLower == "permissionrequest" {
            req
        } else {
            nil
        }

        let durationSeconds: TimeInterval? = if let d = obj["duration_seconds"] as? Double {
            max(0, d)
        } else if let n = obj["duration_seconds"] as? NSNumber {
            max(0, n.doubleValue)
        } else if let ms = obj["duration_ms"] as? NSNumber {
            max(0, ms.doubleValue / 1000.0)
        } else {
            nil
        }

        let progress: Double? = if let p = obj["progress"] as? Double {
            min(1.0, max(0.0, p))
        } else if let n = obj["progress"] as? NSNumber {
            min(1.0, max(0.0, n.doubleValue))
        } else {
            nil
        }

        let timestamp: Date = if let ts = obj["timestamp"] as? Double, ts > 1_000_000_000 {
            Date(timeIntervalSince1970: ts)
        } else if let n = obj["timestamp"] as? NSNumber, n.doubleValue > 1_000_000_000 {
            Date(timeIntervalSince1970: n.doubleValue)
        } else {
            receivedAt
        }

        return ZhiweiAgentHookEvent(
            eventID: eventID,
            sessionID: sessionID,
            agentName: agentName,
            hookEventName: hookEvent,
            phase: phase,
            riskLevel: riskLevel,
            toolName: toolName,
            detailPreview: detailPreview,
            projectName: projectName,
            terminalBundleID: terminalBundleID,
            terminalName: terminalName,
            approvalRequestID: approvalRequestID,
            durationSeconds: durationSeconds,
            progress: progress,
            stopHookActive: stopHookActive,
            isSubagent: isSubagent,
            isSessionEnd: isSessionEnd,
            isTurnStart: isTurnStart,
            timestamp: timestamp
        )
    }

    public static func classifyRisk(toolName: String?, toolInput: [String: Any]? = nil) -> JadeAgentToolRiskLevel {
        guard let raw = toolName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .unknown
        }
        let lower = raw.lowercased()
        let readOnlyTools: Set<String> = [
            "read", "glob", "grep", "ls", "list", "find", "view", "view_file",
            "websearch", "webfetch", "read_file", "search", "notebookread", "todoread", "tasklist", "taskget",
        ]
        if readOnlyTools.contains(lower) || lower.hasPrefix("read_") || lower.hasPrefix("list_") || lower.hasPrefix("get_") {
            return .readOnly
        }
        let editTools: Set<String> = [
            "edit", "write", "multiedit", "notebookedit", "patch", "apply_patch",
            "write_file", "edit_file", "str_replace", "replace_file_content",
        ]
        if editTools.contains(lower) || lower.hasPrefix("edit_") || lower.hasPrefix("write_") {
            return .edit
        }
        if lower == "bash" || lower == "shell" || lower == "terminal" || lower == "execute"
            || lower == "run_command" || lower.hasPrefix("mcp__") || lower.contains("exec") {
            return .command
        }
        if let input = toolInput, input["command"] is String {
            return .command
        }
        if let input = toolInput, input["file_path"] is String || input["path"] is String {
            return .edit
        }
        return .unknown
    }

    public static func resolveTerminalIdentity(from obj: [String: Any]) -> (bundleID: String?, displayName: String?) {
        let explicitBundle = sanitizeShort(
            (obj["terminal_bundle_id"] as? String) ?? (obj["bundle_id"] as? String),
            maxLength: 80
        )
        let termProgram = sanitizeShort(
            (obj["term_program"] as? String) ?? (obj["terminal_name"] as? String),
            maxLength: 40
        )

        if let explicitBundle, !explicitBundle.isEmpty {
            return (explicitBundle, displayNameForBundleID(explicitBundle) ?? termProgram ?? shortAppName(fromBundleID: explicitBundle))
        }
        if let tp = termProgram?.lowercased() {
            switch tp {
            case "rex", "rex.app":
                return ("com.superlogical.rex", "Rex")
            case "ghostty":
                return ("com.mitchellh.ghostty", "Ghostty")
            case "iterm.app", "iterm2", "iterm":
                return ("com.googlecode.iterm2", "iTerm2")
            case "apple_terminal", "terminal":
                return ("com.apple.Terminal", "Terminal")
            case "warpterminal", "warp":
                return ("dev.warp.Warp-Stable", "Warp")
            case "cursor":
                return ("com.todesktop.230313mzl4w4u92", "Cursor")
            case "vscode", "code":
                return ("com.microsoft.VSCode", "VS Code")
            case "zed":
                return ("dev.zed.Zed", "Zed")
            case "wezterm":
                return ("com.github.wez.wezterm", "WezTerm")
            case "alacritty":
                return ("org.alacritty", "Alacritty")
            case "kitty":
                return ("net.kovidgoyal.kitty", "kitty")
            case "claude", "claude desktop":
                return ("com.anthropic.claudefordesktop", "Claude")
            case "codex":
                return ("com.openai.chat", "Codex")
            default:
                return (nil, termProgram)
            }
        }
        return (nil, nil)
    }

    public static func displayNameForBundleID(_ bundleID: String) -> String? {
        switch bundleID.lowercased() {
        case "com.superlogical.rex": return "Rex"
        case "com.mitchellh.ghostty": return "Ghostty"
        case "com.googlecode.iterm2": return "iTerm2"
        case "com.apple.terminal": return "Terminal"
        case "dev.warp.warp-stable": return "Warp"
        case "com.todesktop.230313mzl4w4u92": return "Cursor"
        case "com.microsoft.vscode": return "VS Code"
        case "dev.zed.zed": return "Zed"
        case "com.github.wez.wezterm": return "WezTerm"
        case "org.alacritty": return "Alacritty"
        case "net.kovidgoyal.kitty": return "kitty"
        case "com.anthropic.claudefordesktop": return "Claude"
        case "com.openai.chat": return "Codex"
        case "com.apple.dt.xcode": return "Xcode"
        default: return nil
        }
    }

    private static func shortAppName(fromBundleID bundleID: String) -> String? {
        let last = bundleID.split(separator: ".").last.map(String.init)
        guard let last, !last.isEmpty else { return nil }
        return last.prefix(1).uppercased() + last.dropFirst()
    }

    private static func inferAgentName(from obj: [String: Any], fileNameStem: String) -> String {
        if obj["hook_event_name"] != nil { return "Claude" }
        if let type = obj["type"] as? String, type.lowercased().contains("agent-turn") { return "Codex" }
        let lower = fileNameStem.lowercased()
        if lower.contains("claude") { return "Claude" }
        if lower.contains("codex") { return "Codex" }
        if lower.contains("gemini") || lower.contains("antigravity") { return "Gemini" }
        if lower.contains("opencode") { return "OpenCode" }
        return fileNameStem.isEmpty ? "Agent" : fileNameStem
    }

    private static func resolvePhase(from obj: [String: Any], hookLower: String, hasToolName: Bool) -> JadeLivePulseAgentPhase {
        if let rawState = (obj["state"] as? String)?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
            switch rawState {
            case "thinking", "running", "working", "busy", "started":
                return hasToolName ? .tool : .thinking
            case "tool", "executing":
                return .tool
            case "waiting", "waiting_approval", "approval", "permission", "needs_input", "attention":
                return .waitingApproval
            case "done", "completed", "complete", "finished", "success":
                return .done
            case "error", "failed", "failure":
                return .error
            case "idle", "stopped", "clear", "session_end":
                return .idle
            default:
                break
            }
        }
        if !hookLower.isEmpty {
            switch hookLower {
            case "pretooluse":
                return .tool
            case "posttooluse", "userpromptsubmit":
                return .thinking
            case "sessionstart":
                return .idle
            case "notification", "permissionrequest":
                return .waitingApproval
            case "stop":
                return .done
            case "subagentstop", "subagentstart", "sessionend":
                return .idle
            case "posttoolusefailure":
                return .error
            default:
                return hasToolName ? .tool : .thinking
            }
        }
        if let codexType = (obj["type"] as? String)?.lowercased() {
            if codexType.contains("complete") || codexType.contains("done") {
                return .done
            }
            if codexType.contains("approval") || codexType.contains("permission") {
                return .waitingApproval
            }
            if codexType.contains("error") || codexType.contains("fail") {
                return .error
            }
        }
        return hasToolName ? .tool : .thinking
    }

    private static func extractProjectName(fromCWD cwd: String?) -> String? {
        guard let cwd else { return nil }
        let trimmed = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let last = URL(fileURLWithPath: trimmed).lastPathComponent
        guard !last.isEmpty, last != "/" else { return nil }
        return last
    }

    private static func extractDetailPreview(from obj: [String: Any], toolName: String?) -> String? {
        if let preview = sanitizeShort(obj["command_preview"] as? String, maxLength: 72) {
            return preview
        }
        if let input = obj["tool_input"] as? [String: Any] {
            if let cmd = sanitizeShort(input["command"] as? String, maxLength: 72) {
                return cmd
            }
            if let filePath = (input["file_path"] as? String) ?? (input["path"] as? String) {
                let url = URL(fileURLWithPath: filePath)
                let base = url.lastPathComponent
                if let clean = sanitizeShort(base, maxLength: 52) {
                    return toolName.map { "\($0) · \(clean)" } ?? clean
                }
            }
            if let pattern = sanitizeShort((input["pattern"] as? String) ?? (input["query"] as? String), maxLength: 56) {
                return toolName.map { "\($0) · \(pattern)" } ?? pattern
            }
            if let desc = sanitizeShort(input["description"] as? String, maxLength: 64) {
                return desc
            }
        }
        let rawSummary = (obj["summary"] as? String)
            ?? (obj["message"] as? String)
            ?? (obj["last-assistant-message"] as? String)
            ?? (obj["error"] as? String)
        return sanitizeShort(rawSummary, maxLength: 68)
    }

    private static func sanitizeShort(_ raw: String?, maxLength: Int) -> String? {
        guard let raw else { return nil }
        var scalars: [Unicode.Scalar] = []
        scalars.reserveCapacity(min(raw.unicodeScalars.count, maxLength + 4))
        var lastWasSpace = false
        for scalar in raw.unicodeScalars {
            if scalar == "\r" || scalar == "\n" || scalar == "\t" || scalar == " " {
                if !lastWasSpace && !scalars.isEmpty {
                    scalars.append(" ")
                    lastWasSpace = true
                }
            } else {
                scalars.append(scalar)
                lastWasSpace = false
            }
        }
        while scalars.last == " " {
            scalars.removeLast()
        }
        guard !scalars.isEmpty else { return nil }
        let cleaned = String(String.UnicodeScalarView(scalars))
        if cleaned.count <= maxLength { return cleaned }
        return String(cleaned.prefix(maxLength - 1)) + "…"
    }
}

/// Pure, zero-UI multi-session AI Coding Agent state machine with 4-layer anti-spam gating (`ADR-038`):
/// 1. Toggle/reset clear (`clearAll()`) with zero residual state
/// 2. Noise filtering (`SubagentStop`, `stop_hook_active`, `(sessionID, eventID)` idempotent dedup, `SessionEnd` removal)
/// 3. Frontmost terminal suppression + short-turn silence (`< 5s` without tool execution)
/// 4. Auto-clear on terminal focus return + 30s completion decay
public struct ZhiweiAgentSessionEngine: Sendable {
    public struct Reaction: Sendable, Equatable {
        public let entries: [ZhiweiAgentHookEntry]
        public let pulseEntry: ZhiweiAgentHookEntry?
        public let shouldDismissAgentPulses: Bool

        public init(
            entries: [ZhiweiAgentHookEntry],
            pulseEntry: ZhiweiAgentHookEntry? = nil,
            shouldDismissAgentPulses: Bool = false
        ) {
            self.entries = entries
            self.pulseEntry = pulseEntry
            self.shouldDismissAgentPulses = shouldDismissAgentPulses
        }
    }

    private struct SessionRecord: Sendable {
        var id: String
        var agentName: String
        var projectName: String?
        var phase: JadeLivePulseAgentPhase
        var riskLevel: JadeAgentToolRiskLevel
        var toolName: String?
        var summary: String?
        var terminalBundleID: String?
        var terminalName: String?
        var pendingApprovalRequestID: String?
        var progress: Double?
        var turnStartedAt: Date?
        var hasRunToolInTurn: Bool
        var lastDurationSeconds: TimeInterval?
        var lastEventID: String?
        var lastEmittedDoneEventID: String?
        var isSocketBacked: Bool
        var updatedAt: Date
        var completedAt: Date?

        func toEntry() -> ZhiweiAgentHookEntry {
            ZhiweiAgentHookEntry(
                id: id,
                agentName: agentName,
                projectName: projectName,
                phase: phase,
                riskLevel: riskLevel,
                toolName: toolName,
                summary: summary,
                durationSeconds: lastDurationSeconds,
                terminalBundleID: terminalBundleID,
                terminalName: terminalName,
                pendingApprovalRequestID: pendingApprovalRequestID,
                eventID: lastEventID,
                progress: progress,
                updatedAt: updatedAt
            )
        }
    }

    public static let minimumShortTurnDurationSeconds: TimeInterval = 5.0
    public static let doneDecaySeconds: TimeInterval = 30.0
    public static let errorDecaySeconds: TimeInterval = 45.0
    public static let activeStaleSeconds: TimeInterval = 600.0
    public static let approvalTimeoutSeconds: TimeInterval = 120.0

    private var sessions: [String: SessionRecord] = [:]
    private var processedEventKeys: [String: Date] = [:]

    public init() {}

    public var currentEntries: [ZhiweiAgentHookEntry] {
        sortedEntries()
    }

    public mutating func seedBaseline(_ entries: [ZhiweiAgentHookEntry], now: Date = Date()) {
        sessions.removeAll()
        processedEventKeys.removeAll()
        for entry in entries where entry.phase != .idle {
            sessions[entry.id] = SessionRecord(
                id: entry.id,
                agentName: entry.agentName,
                projectName: entry.projectName,
                phase: entry.phase,
                riskLevel: entry.riskLevel,
                toolName: entry.toolName,
                summary: entry.summary,
                terminalBundleID: entry.terminalBundleID,
                terminalName: entry.terminalName,
                pendingApprovalRequestID: entry.pendingApprovalRequestID,
                progress: entry.progress,
                turnStartedAt: entry.phase.isActiveWork ? entry.updatedAt : nil,
                hasRunToolInTurn: entry.phase == .tool,
                lastDurationSeconds: entry.durationSeconds,
                lastEventID: entry.eventID,
                lastEmittedDoneEventID: entry.phase == .done ? (entry.eventID ?? "baseline:\(entry.id)") : nil,
                isSocketBacked: false,
                updatedAt: entry.updatedAt,
                completedAt: (entry.phase == .done || entry.phase == .error) ? entry.updatedAt : nil
            )
        }
        pruneExpiredInPlace(now: now)
    }

    public mutating func ingest(
        event: ZhiweiAgentHookEvent,
        frontmostBundleID: String?,
        suppressWhenFrontmost: Bool,
        isSocketBacked: Bool = true,
        now: Date = Date()
    ) -> Reaction {
        pruneExpiredInPlace(now: now)

        // Gate 2a: Ignore subagent churn & re-entrant stop hooks
        if event.shouldIgnoreAsNoise {
            return Reaction(entries: sortedEntries())
        }

        // Gate 2b: Clean session removal on SessionEnd
        if event.isSessionEnd {
            let removed = sessions.removeValue(forKey: event.sessionID)
            let dismiss = removed?.pendingApprovalRequestID != nil
                || removed?.phase == .waitingApproval
                || removed?.phase == .done
            return Reaction(entries: sortedEntries(), pulseEntry: nil, shouldDismissAgentPulses: dismiss)
        }

        // Gate 2c: Idempotent deduplication by (sessionID, eventID)
        if let eventID = event.eventID, !eventID.isEmpty {
            let dedupKey = "\(event.sessionID)::\(eventID)"
            if processedEventKeys[dedupKey] != nil {
                return Reaction(entries: sortedEntries())
            }
            processedEventKeys[dedupKey] = now
        }

        let existing = sessions[event.sessionID]
        let prevPhase = existing?.phase

        // SessionStart merely seeds metadata without popping anything or marking active work
        if event.phase == .idle {
            if let existing {
                var updated = existing
                updated.projectName = event.projectName ?? existing.projectName
                updated.terminalBundleID = event.terminalBundleID ?? existing.terminalBundleID
                updated.terminalName = event.terminalName ?? existing.terminalName
                updated.updatedAt = now
                sessions[event.sessionID] = updated
            }
            return Reaction(entries: sortedEntries())
        }

        let resolvedBundleID = event.terminalBundleID ?? existing?.terminalBundleID
        let resolvedTerminalName = event.terminalName ?? existing?.terminalName
        let resolvedProjectName = event.projectName ?? existing?.projectName
        let isFrontmostSameTerminal = suppressWhenFrontmost
            && Self.bundleIDsMatch(frontmostBundleID, resolvedBundleID)

        var turnStart = existing?.turnStartedAt
        var hasRunTool = existing?.hasRunToolInTurn ?? false
        if event.isTurnStart || prevPhase == .done || prevPhase == .error || prevPhase == nil {
            if event.phase == .thinking || event.phase == .tool {
                turnStart = event.timestamp
                hasRunTool = (event.phase == .tool)
            }
        }
        if event.phase == .tool {
            hasRunTool = true
        }

        var computedDuration: TimeInterval? = event.durationSeconds
        if computedDuration == nil, event.phase == .done || event.phase == .error, let start = turnStart {
            computedDuration = max(0, now.timeIntervalSince(start))
        }

        // Gate 3: Frontmost suppression & short-turn silence on `.done`
        if event.phase == .done {
            let isShortTrivialTurn: Bool = if let start = turnStart, !hasRunTool {
                now.timeIntervalSince(start) < Self.minimumShortTurnDurationSeconds
            } else {
                false
            }
            if isFrontmostSameTerminal || isShortTrivialTurn {
                // User is already staring at the terminal or it was a <5s trivial reply:
                // silently clear active work with zero popup spam.
                let hadWaiting = existing?.phase == .waitingApproval
                sessions.removeValue(forKey: event.sessionID)
                return Reaction(entries: sortedEntries(), pulseEntry: nil, shouldDismissAgentPulses: hadWaiting)
            }
        }

        var record = SessionRecord(
            id: event.sessionID,
            agentName: event.agentName,
            projectName: resolvedProjectName,
            phase: event.phase,
            riskLevel: event.riskLevel != .unknown ? event.riskLevel : (existing?.riskLevel ?? .unknown),
            toolName: event.toolName ?? (event.phase == .done ? existing?.toolName : nil),
            summary: event.detailPreview ?? existing?.summary,
            terminalBundleID: resolvedBundleID,
            terminalName: resolvedTerminalName,
            pendingApprovalRequestID: event.phase == .waitingApproval ? event.approvalRequestID : nil,
            progress: event.progress,
            turnStartedAt: (event.phase == .done || event.phase == .error) ? nil : turnStart,
            hasRunToolInTurn: (event.phase == .done || event.phase == .error) ? false : hasRunTool,
            lastDurationSeconds: computedDuration,
            lastEventID: event.eventID ?? existing?.lastEventID,
            lastEmittedDoneEventID: existing?.lastEmittedDoneEventID,
            isSocketBacked: isSocketBacked || (existing?.isSocketBacked ?? false),
            updatedAt: now,
            completedAt: (event.phase == .done || event.phase == .error) ? now : nil
        )

        var pulseToEmit: ZhiweiAgentHookEntry?
        var shouldDismiss = false

        switch event.phase {
        case .waitingApproval:
            // Suppress popup only if user is already focused in that exact terminal AND it's not a new interactive approval
            let shouldSuppressBanner = isFrontmostSameTerminal && (event.approvalRequestID == nil)
            let isNewTransition = prevPhase != .waitingApproval
                || (event.approvalRequestID != nil && event.approvalRequestID != existing?.pendingApprovalRequestID)
            if isNewTransition && !shouldSuppressBanner {
                pulseToEmit = record.toEntry()
            }
        case .done:
            let doneSignature = event.eventID ?? "\(event.sessionID)::\(Int(event.timestamp.timeIntervalSince1970))"
            if prevPhase != .done && record.lastEmittedDoneEventID != doneSignature {
                record.lastEmittedDoneEventID = doneSignature
                pulseToEmit = record.toEntry()
            }
        case .error:
            if prevPhase != .error && !isFrontmostSameTerminal {
                pulseToEmit = record.toEntry()
            }
        case .thinking, .tool:
            // Returning to work clears any prior waitingApproval popup
            if prevPhase == .waitingApproval {
                shouldDismiss = true
            }
        case .idle:
            break
        }

        sessions[event.sessionID] = record
        return Reaction(
            entries: sortedEntries(),
            pulseEntry: pulseToEmit,
            shouldDismissAgentPulses: shouldDismiss
        )
    }

    /// Reconciles snapshot arrays emitted by atomic file-drop watchers or deterministic unit-test mocks.
    public mutating func syncSnapshotEntries(
        _ incoming: [ZhiweiAgentHookEntry],
        frontmostBundleID: String?,
        suppressWhenFrontmost: Bool,
        now: Date = Date()
    ) -> Reaction {
        pruneExpiredInPlace(now: now)
        // Guard against transient empty reads when another process replaces files
        let incomingIDs = Set(incoming.map(\.id))
        var emittedPulse: ZhiweiAgentHookEntry?
        var shouldDismiss = false

        for entry in incoming where entry.phase != .idle {
            let existing = sessions[entry.id]
            // Avoid re-triggering identical snapshot records (same phase + same updatedAt/eventID)
            if let existing,
               existing.phase == entry.phase,
               existing.pendingApprovalRequestID == entry.pendingApprovalRequestID,
               (entry.eventID == nil || existing.lastEventID == entry.eventID),
               abs(existing.updatedAt.timeIntervalSince(entry.updatedAt)) < 0.001 {
                continue
            }
            let synthEvent = ZhiweiAgentHookEvent(
                eventID: entry.eventID,
                sessionID: entry.id,
                agentName: entry.agentName,
                phase: entry.phase,
                riskLevel: entry.riskLevel,
                toolName: entry.toolName,
                detailPreview: entry.summary,
                projectName: entry.projectName,
                terminalBundleID: entry.terminalBundleID,
                terminalName: entry.terminalName,
                approvalRequestID: entry.pendingApprovalRequestID,
                durationSeconds: entry.durationSeconds,
                progress: entry.progress,
                timestamp: entry.updatedAt
            )
            let reaction = ingest(
                event: synthEvent,
                frontmostBundleID: frontmostBundleID,
                suppressWhenFrontmost: suppressWhenFrontmost,
                isSocketBacked: false,
                now: now
            )
            if let pulse = reaction.pulseEntry, emittedPulse == nil || pulse.phase == .waitingApproval {
                emittedPulse = pulse
            }
            if reaction.shouldDismissAgentPulses {
                shouldDismiss = true
            }
        }

        // Only remove file-backed sessions that disappeared from disk snapshots; keep live AF_UNIX
        // socket-backed sessions and pending interactive approvals intact across `agent-hooks/` scans.
        for (id, rec) in sessions where !incomingIDs.contains(id) && !rec.isSocketBacked && rec.pendingApprovalRequestID == nil {
            if rec.phase != .done {
                sessions.removeValue(forKey: id)
            }
        }

        return Reaction(
            entries: sortedEntries(),
            pulseEntry: emittedPulse,
            shouldDismissAgentPulses: shouldDismiss
        )
    }

    /// Resolves a pending interactive `AF_UNIX` approval request (clicked on Island OR answered in terminal -> EOF).
    public mutating func resolveApproval(
        requestID: String,
        decision: ZhiweiAgentApprovalDecision?,
        now: Date = Date()
    ) -> Reaction {
        pruneExpiredInPlace(now: now)
        guard let matchedID = sessions.first(where: { $0.value.pendingApprovalRequestID == requestID })?.key,
              var record = sessions[matchedID] else {
            return Reaction(entries: sortedEntries(), pulseEntry: nil, shouldDismissAgentPulses: false)
        }
        record.pendingApprovalRequestID = nil
        record.updatedAt = now
        switch decision {
        case .allow:
            record.phase = .tool
            sessions[matchedID] = record
        case .deny:
            record.phase = .thinking
            sessions[matchedID] = record
        case nil:
            // Peer closed socket (user responded directly in terminal): resume working state
            record.phase = .thinking
            sessions[matchedID] = record
        }
        return Reaction(entries: sortedEntries(), pulseEntry: nil, shouldDismissAgentPulses: true)
    }

    /// Gate 4: When user focuses a terminal/IDE, instantly clear `.done`/`.error` entries for that app.
    public mutating func handleFrontmostAppActivated(bundleID: String?, now: Date = Date()) -> Reaction {
        pruneExpiredInPlace(now: now)
        guard let bundleID, !bundleID.isEmpty else {
            return Reaction(entries: sortedEntries())
        }
        var removedAnyFinished = false
        for (id, rec) in sessions {
            if (rec.phase == .done || rec.phase == .error),
               Self.bundleIDsMatch(bundleID, rec.terminalBundleID) {
                sessions.removeValue(forKey: id)
                removedAnyFinished = true
            }
        }
        return Reaction(
            entries: sortedEntries(),
            pulseEntry: nil,
            shouldDismissAgentPulses: removedAnyFinished
        )
    }

    public mutating func pruneExpired(now: Date = Date()) -> Reaction {
        let beforeCount = sessions.count
        let hadWaiting = sessions.values.contains { $0.phase == .waitingApproval }
        pruneExpiredInPlace(now: now)
        let hasWaitingNow = sessions.values.contains { $0.phase == .waitingApproval }
        return Reaction(
            entries: sortedEntries(),
            pulseEntry: nil,
            shouldDismissAgentPulses: (beforeCount != sessions.count) && (hadWaiting && !hasWaitingNow)
        )
    }

    public mutating func clearCompleted() -> Reaction {
        var removed = false
        for (id, rec) in sessions where rec.phase == .done || rec.phase == .error {
            sessions.removeValue(forKey: id)
            removed = true
        }
        return Reaction(entries: sortedEntries(), pulseEntry: nil, shouldDismissAgentPulses: removed)
    }

    public mutating func clearAll() -> Reaction {
        sessions.removeAll()
        processedEventKeys.removeAll()
        return Reaction(entries: [], pulseEntry: nil, shouldDismissAgentPulses: true)
    }

    public func session(forID id: String) -> ZhiweiAgentHookEntry? {
        sessions[id]?.toEntry()
    }

    private mutating func pruneExpiredInPlace(now: Date) {
        for (id, rec) in sessions {
            let age = now.timeIntervalSince(rec.updatedAt)
            switch rec.phase {
            case .done:
                if age > Self.doneDecaySeconds {
                    sessions.removeValue(forKey: id)
                }
            case .error:
                if age > Self.errorDecaySeconds {
                    sessions.removeValue(forKey: id)
                }
            case .waitingApproval:
                if age > Self.approvalTimeoutSeconds {
                    sessions.removeValue(forKey: id)
                }
            case .thinking, .tool:
                if age > Self.activeStaleSeconds {
                    sessions.removeValue(forKey: id)
                }
            case .idle:
                sessions.removeValue(forKey: id)
            }
        }
        // Keep dedup cache bounded (10 minute TTL)
        for (key, ts) in processedEventKeys where now.timeIntervalSince(ts) > 600 {
            processedEventKeys.removeValue(forKey: key)
        }
    }

    private func sortedEntries() -> [ZhiweiAgentHookEntry] {
        sessions.values
            .map { $0.toEntry() }
            .sorted { lhs, rhs in
                let lp = Self.sortRank(lhs.phase)
                let rp = Self.sortRank(rhs.phase)
                if lp != rp { return lp > rp }
                return lhs.updatedAt > rhs.updatedAt
            }
    }

    private static func sortRank(_ phase: JadeLivePulseAgentPhase) -> Int {
        switch phase {
        case .waitingApproval: 5
        case .tool: 4
        case .thinking: 3
        case .error: 2
        case .done: 1
        case .idle: 0
        }
    }

    public static func bundleIDsMatch(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let l = lhs?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !l.isEmpty,
              let r = rhs?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !r.isEmpty else {
            return false
        }
        return l == r
    }
}
