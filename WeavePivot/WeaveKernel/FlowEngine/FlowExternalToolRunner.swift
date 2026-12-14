import Darwin
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - Default-OFF Controlled CLI / Local MCP Stdio Extension Track (`FLOW-P3-04`, `ADR-023`)

public enum FlowExternalToolMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case cliPipe
    case mcpStdio

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .cliPipe: "flow.external.mode.cliPipe"
        case .mcpStdio: "flow.external.mode.mcpStdio"
        }
    }
}

public struct FlowApprovedExternalCommand: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: UUID
    public var label: String
    public var executablePath: String
    public var defaultArguments: [String]
    public var mode: FlowExternalToolMode
    public var defaultToolName: String?
    public var maxTimeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        label: String,
        executablePath: String,
        defaultArguments: [String] = [],
        mode: FlowExternalToolMode = .cliPipe,
        defaultToolName: String? = nil,
        maxTimeoutSeconds: Double = 15.0
    ) {
        self.id = id
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.executablePath = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        self.defaultArguments = defaultArguments
        self.mode = mode
        let cleanTool = defaultToolName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.defaultToolName = (cleanTool?.isEmpty == false) ? cleanTool : nil
        self.maxTimeoutSeconds = max(2.0, min(60.0, maxTimeoutSeconds))
    }
}

/// Strictly default-OFF policy for external CLI / local stdio MCP commands (`FLOW-P3-04`).
/// Stored locally in `workflows.json` on the current Mac and NEVER exported into `.weaveflow` recipes.
public struct FlowExternalExtensionPolicy: Codable, Sendable, Equatable {
    public static let disabledDefault = FlowExternalExtensionPolicy(isEnabled: false, approvedCommands: [])

    public var isEnabled: Bool
    public var approvedCommands: [FlowApprovedExternalCommand]

    public init(isEnabled: Bool = false, approvedCommands: [FlowApprovedExternalCommand] = []) {
        self.isEnabled = isEnabled
        self.approvedCommands = approvedCommands
    }

    public func command(id: UUID?) -> FlowApprovedExternalCommand? {
        guard let id else { return nil }
        return approvedCommands.first(where: { $0.id == id })
    }
}

public enum FlowExternalToolError: Error, LocalizedError, Equatable, Sendable {
    case featureDisabled
    case blockedByMistShield
    case blockedBySafeMode
    case commandNotApproved
    case unsafeExecutablePath(String)
    case executableNotFoundOrNotExecutable
    case invalidMCPToolName
    case nonZeroExit(code: Int32, stderrPreview: String)
    case outputLimitExceeded(maxBytes: Int)
    case invalidMCPResponse
    case timedOut(seconds: Double)

    public var errorDescription: String? {
        switch self {
        case .featureDisabled:
            "External CLI / MCP extensions are disabled."
        case .blockedByMistShield:
            "External CLI / MCP extensions are blocked while Mist Shield is active."
        case .blockedBySafeMode:
            "External CLI / MCP extensions are blocked in Safe Mode."
        case .commandNotApproved:
            "Selected command is missing from the local approved allowlist."
        case .unsafeExecutablePath(let reason):
            "Executable rejected by path safety guard: \(reason)."
        case .executableNotFoundOrNotExecutable:
            "Executable does not exist or is not a regular executable binary."
        case .invalidMCPToolName:
            "MCP stdio invocation requires a valid non-empty tool name."
        case .nonZeroExit(let code, let stderrPreview):
            stderrPreview.isEmpty
                ? "Process exited with status \(code)."
                : "Process exited with status \(code): \(stderrPreview)"
        case .outputLimitExceeded(let maxBytes):
            "External process exceeded the \(maxBytes / (1024 * 1024)) MB output cap."
        case .invalidMCPResponse:
            "Local stdio MCP server returned an invalid or error JSON-RPC 2.0 response."
        case .timedOut(let seconds):
            "External command timed out after \(Int(seconds))s and was terminated."
        }
    }
}

/// Stateless, zero-network, shell-free direct subprocess runner for allowlisted local binaries and stdio MCP servers.
/// Never invokes `/bin/sh -c`, validates non-symlink executables via `PathSafetyGuard`, strips ambient shell secrets,
/// enforces a 4 MB output cap, and guarantees child process termination on timeout or cancellation (`FLOW-P3-04`).
public enum FlowExternalToolRunner {
    public static let maxOutputBytes = 4 * 1024 * 1024
    private static let sanitizedEnvironment: [String: String] = [
        "PATH": "/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin",
        "LANG": "en_US.UTF-8",
        "LC_ALL": "en_US.UTF-8",
        "NO_COLOR": "1"
    ]

    public static func validateExecutablePath(_ rawPath: String) -> Result<URL, FlowExternalToolError> {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.hasPrefix("/"), !trimmed.contains("\0") else {
            return .failure(.unsafeExecutablePath("absolutePathRequired"))
        }
        let url = URL(fileURLWithPath: trimmed)
        switch PathSafetyGuard.validateIncomingFileURL(url, rejectSymlinks: true) {
        case .failure(let err):
            return .failure(.unsafeExecutablePath(String(describing: err)))
        case .success(let canonical):
            var info = stat()
            guard stat(canonical.path, &info) == 0,
                  (info.st_mode & S_IFMT) == S_IFREG,
                  FileManager.default.isExecutableFile(atPath: canonical.path) else {
                return .failure(.executableNotFoundOrNotExecutable)
            }
            return .success(canonical)
        }
    }

    public static func execute(
        command: FlowApprovedExternalCommand,
        policy: FlowExternalExtensionPolicy,
        mistShieldActive: Bool,
        safeModeActive: Bool,
        inputText: String,
        inputStem: String,
        toolNameOverride: String? = nil,
        extraArguments: [String] = [],
        timeoutSeconds: Double = 15.0
    ) async throws -> String {
        guard policy.isEnabled else {
            throw FlowExternalToolError.featureDisabled
        }
        guard !mistShieldActive else {
            throw FlowExternalToolError.blockedByMistShield
        }
        guard !safeModeActive else {
            throw FlowExternalToolError.blockedBySafeMode
        }
        guard let approved = policy.approvedCommands.first(where: { $0.id == command.id }),
              approved.executablePath == command.executablePath,
              approved.mode == command.mode else {
            throw FlowExternalToolError.commandNotApproved
        }

        let executableURL: URL
        switch validateExecutablePath(approved.executablePath) {
        case .success(let valid):
            executableURL = valid
        case .failure(let error):
            throw error
        }

        let resolvedToolName = [toolNameOverride, approved.defaultToolName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        if approved.mode == .mcpStdio {
            guard let resolvedToolName, resolvedToolName.count <= 128 else {
                throw FlowExternalToolError.invalidMCPToolName
            }
        }

        let effectiveTimeout = max(1.0, min(approved.maxTimeoutSeconds, timeoutSeconds))
        let stdinPayload: Data
        switch approved.mode {
        case .cliPipe:
            stdinPayload = Data(inputText.utf8)
        case .mcpStdio:
            stdinPayload = try encodeMCPRoundTripInput(
                toolName: resolvedToolName ?? "",
                inputText: inputText,
                inputStem: inputStem,
                extraArguments: extraArguments
            )
        }

        let fullArguments = approved.defaultArguments + (approved.mode == .cliPipe ? extraArguments : [])
        let rawProcessResult = try await runBoundedSubprocess(
            executableURL: executableURL,
            arguments: fullArguments,
            stdinData: stdinPayload,
            timeoutSeconds: effectiveTimeout
        )

        if rawProcessResult.outputLimitExceeded {
            throw FlowExternalToolError.outputLimitExceeded(maxBytes: maxOutputBytes)
        }

        let stderrText = LogRedactor.redact(
            String(decoding: rawProcessResult.stderrData.prefix(1_024), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        )
        if rawProcessResult.terminationStatus != 0 {
            throw FlowExternalToolError.nonZeroExit(code: rawProcessResult.terminationStatus, stderrPreview: stderrText)
        }

        switch approved.mode {
        case .cliPipe:
            return String(decoding: rawProcessResult.stdoutData, as: UTF8.self)
        case .mcpStdio:
            return try decodeMCPToolCallOutput(from: rawProcessResult.stdoutData)
        }
    }

    // MARK: - Direct Process Execution & Guaranteed Termination

    private struct ProcessOutput: Sendable {
        let terminationStatus: Int32
        let stdoutData: Data
        let stderrData: Data
        let outputLimitExceeded: Bool
    }

    private final class SubprocessCoordinator: @unchecked Sendable {
        private let lock = NSLock()
        private var terminated = false
        private weak var process: Process?

        func attach(_ process: Process) {
            lock.withLock {
                self.process = process
                if terminated {
                    Self.forceTerminate(process)
                }
            }
        }

        func cancelAndTerminate() {
            let proc = lock.withLock { () -> Process? in
                terminated = true
                return process
            }
            if let proc {
                Self.forceTerminate(proc)
            }
        }

        var wasCancelled: Bool {
            lock.withLock { terminated }
        }

        private static func forceTerminate(_ process: Process) {
            guard process.isRunning else { return }
            let pid = process.processIdentifier
            process.terminate()
            if pid > 0 {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(150)) {
                    if process.isRunning {
                        kill(pid, SIGKILL)
                    }
                }
            }
        }
    }

    private final class BoundedStreamBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var buffer = Data()
        private(set) var didExceedCap = false
        private let cap: Int

        init(cap: Int) {
            self.cap = cap
        }

        @discardableResult
        func append(_ chunk: Data) -> Bool {
            guard !chunk.isEmpty else { return true }
            return lock.withLock {
                if didExceedCap { return false }
                if buffer.count + chunk.count > cap {
                    let allowed = max(0, cap - buffer.count)
                    if allowed > 0 {
                        buffer.append(chunk.prefix(allowed))
                    }
                    didExceedCap = true
                    return false
                }
                buffer.append(chunk)
                return true
            }
        }

        func snapshot() -> (data: Data, exceeded: Bool) {
            lock.withLock { (buffer, didExceedCap) }
        }
    }

    private static func runBoundedSubprocess(
        executableURL: URL,
        arguments: [String],
        stdinData: Data,
        timeoutSeconds: Double
    ) async throws -> ProcessOutput {
        let coordinator = SubprocessCoordinator()
        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: ProcessOutput.self) { group in
                group.addTask {
                    try await invokeDirectProcess(
                        executableURL: executableURL,
                        arguments: arguments,
                        stdinData: stdinData,
                        coordinator: coordinator
                    )
                }
                group.addTask {
                    let nanos = UInt64(max(0.5, timeoutSeconds) * 1_000_000_000)
                    try await Task.sleep(nanoseconds: nanos)
                    coordinator.cancelAndTerminate()
                    throw FlowExternalToolError.timedOut(seconds: timeoutSeconds)
                }
                guard let first = try await group.next() else {
                    throw CancellationError()
                }
                group.cancelAll()
                return first
            }
        } onCancel: {
            coordinator.cancelAndTerminate()
        }
    }

    private static func invokeDirectProcess(
        executableURL: URL,
        arguments: [String],
        stdinData: Data,
        coordinator: SubprocessCoordinator
    ) async throws -> ProcessOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executableURL
                process.arguments = arguments
                process.environment = sanitizedEnvironment
                process.currentDirectoryURL = FileManager.default.temporaryDirectory

                let stdinPipe = Pipe()
                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardInput = stdinPipe
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let stdoutBuffer = BoundedStreamBuffer(cap: maxOutputBytes)
                let stderrBuffer = BoundedStreamBuffer(cap: 64 * 1024)
                let ioGroup = DispatchGroup()

                _ = fcntl(stdinPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

                do {
                    try process.run()
                    coordinator.attach(process)
                } catch {
                    try? stdinPipe.fileHandleForWriting.close()
                    try? stdoutPipe.fileHandleForReading.close()
                    try? stderrPipe.fileHandleForReading.close()
                    continuation.resume(throwing: FlowExternalToolError.executableNotFoundOrNotExecutable)
                    return
                }

                // Drain stdout and stderr on dedicated blocking reader loops before `waitUntilExit()` so
                // large outputs never deadlock on pipe buffers and never race `readToEnd()`.
                ioGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    defer { ioGroup.leave() }
                    let handle = stdoutPipe.fileHandleForReading
                    while let chunk = try? handle.read(upToCount: 65_536), !chunk.isEmpty {
                        if !stdoutBuffer.append(chunk) {
                            coordinator.cancelAndTerminate()
                            break
                        }
                    }
                    try? handle.close()
                }

                ioGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    defer { ioGroup.leave() }
                    let handle = stderrPipe.fileHandleForReading
                    while let chunk = try? handle.read(upToCount: 16_384), !chunk.isEmpty {
                        if !stderrBuffer.append(chunk) {
                            break
                        }
                    }
                    try? handle.close()
                }

                ioGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    defer { ioGroup.leave() }
                    if !stdinData.isEmpty {
                        try? stdinPipe.fileHandleForWriting.write(contentsOf: stdinData)
                    }
                    try? stdinPipe.fileHandleForWriting.close()
                }

                process.waitUntilExit()
                ioGroup.wait()

                if coordinator.wasCancelled && !stdoutBuffer.snapshot().exceeded {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                let outSnap = stdoutBuffer.snapshot()
                let errSnap = stderrBuffer.snapshot()
                continuation.resume(
                    returning: ProcessOutput(
                        terminationStatus: process.terminationStatus,
                        stdoutData: outSnap.data,
                        stderrData: errSnap.data,
                        outputLimitExceeded: outSnap.exceeded
                    )
                )
            }
        }
    }

    // MARK: - Local MCP Stdio JSON-RPC 2.0 Framing

    private static func encodeMCPRoundTripInput(
        toolName: String,
        inputText: String,
        inputStem: String,
        extraArguments: [String]
    ) throws -> Data {
        let initialize: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": [
                "protocolVersion": "2024-11-05",
                "capabilities": [String: Any](),
                "clientInfo": ["name": "WeavePivot", "version": "1.0"]
            ]
        ]
        let initializedNote: [String: Any] = [
            "jsonrpc": "2.0",
            "method": "notifications/initialized"
        ]
        let toolArgs: [String: Any] = [
            "input": inputText,
            "stem": inputStem,
            "arguments": extraArguments
        ]
        let callReq: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 2,
            "method": "tools/call",
            "params": [
                "name": toolName,
                "arguments": toolArgs
            ]
        ]

        var combined = Data()
        for msg in [initialize, initializedNote, callReq] {
            let line = try JSONSerialization.data(withJSONObject: msg, options: [.sortedKeys])
            combined.append(line)
            combined.append(0x0A)
        }
        return combined
    }

    private static func decodeMCPToolCallOutput(from stdoutData: Data) throws -> String {
        // Split strictly on LF bytes (`0x0A`) so we never trigger BKD-11 newline literal checks.
        let lineChunks = stdoutData.split(separator: 0x0A, omittingEmptySubsequences: true)
        for chunk in lineChunks {
            guard let jsonObj = try? JSONSerialization.jsonObject(with: Data(chunk)) as? [String: Any] else {
                continue
            }
            let responseID = (jsonObj["id"] as? Int) ?? (jsonObj["id"] as? NSNumber)?.intValue
            guard responseID == 2 else { continue }
            if jsonObj["error"] != nil {
                throw FlowExternalToolError.invalidMCPResponse
            }
            guard let result = jsonObj["result"] as? [String: Any] else {
                throw FlowExternalToolError.invalidMCPResponse
            }
            if (result["isError"] as? Bool) == true {
                throw FlowExternalToolError.invalidMCPResponse
            }
            if let contentItems = result["content"] as? [[String: Any]] {
                let textParts = contentItems.compactMap { item -> String? in
                    item["text"] as? String
                }
                if !textParts.isEmpty {
                    return textParts.joined(separator: "\n")
                }
            }
            if let structured = result["structuredContent"] ?? result as Any?,
               let encoded = try? JSONSerialization.data(withJSONObject: structured, options: [.prettyPrinted, .sortedKeys]) {
                return String(decoding: encoded, as: UTF8.self)
            }
            return "{}"
        }
        throw FlowExternalToolError.invalidMCPResponse
    }
}
