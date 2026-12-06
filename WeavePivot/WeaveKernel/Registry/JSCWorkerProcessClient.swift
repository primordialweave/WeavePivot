import Darwin
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

struct JSCWorkerRequestTimeoutError: Error, Sendable {
    let seconds: TimeInterval
}

struct JSCWorkerEvent: Codable, Sendable {
    let event: String
    let level: String?
    let message: String?
    let tone: String?
    let id: String?
    let side: String?
    let priority: Int?
    let label: String?
    let symbol: String?
    let key: String?
    let valueJSON: String?
    let path: String?
    let text: String?
}

private struct JSCWorkerWireMessage: Decodable {
    let id: String?
    let event: String?
    let hostCall: String?
    let callID: String?
    let payloadJSON: String?
    let success: Bool?
    let resultJSON: String?
    let error: String?
    let level: String?
    let message: String?
    let tone: String?
    let side: String?
    let priority: Int?
    let label: String?
    let symbol: String?
    let key: String?
    let valueJSON: String?
    let path: String?
    let text: String?

    var workerEvent: JSCWorkerEvent? {
        guard let event else { return nil }
        return JSCWorkerEvent(
            event: event,
            level: level,
            message: message,
            tone: tone,
            id: id,
            side: side,
            priority: priority,
            label: label,
            symbol: symbol,
            key: key,
            valueJSON: valueJSON,
            path: path,
            text: text
        )
    }
}

enum JSCWorkerProcessError: Error, LocalizedError, Sendable {
    case executableUnavailable(String)
    case launchFailed(String)
    case requestTimedOut(String, TimeInterval)
    case workerExited
    case workerError(String)

    var errorDescription: String? {
        switch self {
        case .executableUnavailable(let path):
            "The isolated JavaScript worker executable is missing from the application bundle. Searched from \(path)."
        case .launchFailed(let reason):
            "The isolated JavaScript worker could not start: \(reason)"
        case .requestTimedOut(let command, let seconds):
            "JavaScript plugin command '\(command)' exceeded \(seconds) seconds."
        case .workerExited:
            "The isolated JavaScript worker exited before replying."
        case .workerError(let message):
            message
        }
    }
}

/// Owns one killable worker process and serializes newline-delimited JSON requests to it.
actor JSCWorkerProcessClient {
    private typealias PendingContinuation = CheckedContinuation<String?, any Error>

    private struct PendingRequest {
        let command: String
        let continuation: PendingContinuation
        let timeoutTask: Task<Void, Never>
    }

    typealias HostCallHandler = @Sendable (String, String?) async -> Result<String?, any Error>

    private static let ignoreSIGPIPEOnce: Void = {
        _ = Darwin.signal(SIGPIPE, SIG_IGN)
    }()

    private static let maxOutputBufferBytes = 16 * 1024 * 1024
    private static let maxStderrRingBytes = 16 * 1024
    private static let maxConcurrentHostCalls = 8

    private let pluginID: String
    private let eventHandler: @Sendable (JSCWorkerEvent) -> Void
    private let hostCallHandler: HostCallHandler?
    private var process: Process?
    private var inputHandle: FileHandle?
    private var outputHandle: FileHandle?
    private var stderrHandle: FileHandle?
    private var pending: [String: PendingRequest] = [:]
    private var outputBuffer = Data()
    private var stderrRingBuffer = Data()
    private var activeHostCalls = 0

    init(
        pluginID: String,
        eventHandler: @escaping @Sendable (JSCWorkerEvent) -> Void,
        hostCallHandler: HostCallHandler? = nil
    ) {
        self.pluginID = pluginID
        self.eventHandler = eventHandler
        self.hostCallHandler = hostCallHandler
    }

    deinit {
        if let process, process.isRunning {
            process.terminate()
            let pid = process.processIdentifier
            if pid > 0 {
                _ = Darwin.kill(pid, SIGKILL)
            }
        }
        Self.closeHandle(inputHandle, operation: "worker.deinitCloseStdin")
        Self.closeHandle(outputHandle, operation: "worker.deinitCloseStdout")
        Self.closeHandle(stderrHandle, operation: "worker.deinitCloseStderr")
    }

    private static func closeHandle(_ handle: FileHandle?, operation: String) {
        guard let handle else { return }
        WeaveBoundaryDiagnostics.run(domain: .jsc, operation: operation) {
            try handle.close()
        }
    }

    func recentStderrDiagnostic() -> String {
        String(decoding: stderrRingBuffer, as: UTF8.self)
    }

    func request(command: String, payload: Data, timeoutSeconds: TimeInterval) async throws -> String? {
        let requestID = UUID().uuidString
        var message = try JSONSerialization.jsonObject(with: payload) as? [String: Any] ?? [:]
        message["id"] = requestID
        message["command"] = command
        var encoded = try JSONSerialization.data(withJSONObject: message, options: [.sortedKeys])
        encoded.append(0x0A)

        try ensureWorkerIsRunning()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard let inputHandle else {
                    continuation.resume(throwing: JSCWorkerProcessError.workerExited)
                    return
                }
                let timeoutTask = Task { [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(timeoutSeconds))
                    } catch {
                        return
                    }
                    guard !Task.isCancelled else { return }
                    await self?.expireRequest(requestID, timeoutSeconds: timeoutSeconds)
                }
                pending[requestID] = PendingRequest(
                    command: command,
                    continuation: continuation,
                    timeoutTask: timeoutTask
                )
                do {
                    // Use throwing `write(contentsOf:)` instead of legacy `write(_:)` which raises an uncatchable Obj-C NSException on broken pipe (`P0-2`).
                    try inputHandle.write(contentsOf: encoded)
                } catch {
                    if let removed = pending.removeValue(forKey: requestID) {
                        removed.timeoutTask.cancel()
                        removed.continuation.resume(throwing: error)
                    }
                    terminateWorker(error: error)
                }
            }
        } onCancel: {
            Task { await self.cancelWorker() }
        }
    }

    func terminate() {
        terminateWorker(error: JSCWorkerProcessError.workerExited)
    }

    private func ensureWorkerIsRunning() throws {
        _ = Self.ignoreSIGPIPEOnce
        guard process == nil else { return }
        guard let executableURL = Self.workerExecutableURL() else {
            throw JSCWorkerProcessError.executableUnavailable(Bundle.main.bundleURL.path)
        }
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw JSCWorkerProcessError.executableUnavailable(executableURL.path)
        }

        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let stderrPipe = Pipe()
        let worker = Process()
        worker.executableURL = executableURL
        worker.arguments = []
        worker.standardInput = inputPipe
        worker.standardOutput = outputPipe
        worker.standardError = stderrPipe

        do {
            try worker.run()
        } catch {
            Self.closeHandle(inputPipe.fileHandleForReading, operation: "worker.launchCleanupStdinRead")
            Self.closeHandle(inputPipe.fileHandleForWriting, operation: "worker.launchCleanupStdinWrite")
            Self.closeHandle(outputPipe.fileHandleForReading, operation: "worker.launchCleanupStdoutRead")
            Self.closeHandle(outputPipe.fileHandleForWriting, operation: "worker.launchCleanupStdoutWrite")
            Self.closeHandle(stderrPipe.fileHandleForReading, operation: "worker.launchCleanupStderrRead")
            Self.closeHandle(stderrPipe.fileHandleForWriting, operation: "worker.launchCleanupStderrWrite")
            throw JSCWorkerProcessError.launchFailed(error.localizedDescription)
        }

        Self.closeHandle(inputPipe.fileHandleForReading, operation: "worker.parentCloseStdinRead")
        Self.closeHandle(outputPipe.fileHandleForWriting, operation: "worker.parentCloseStdoutWrite")
        Self.closeHandle(stderrPipe.fileHandleForWriting, operation: "worker.parentCloseStderrWrite")

        process = worker
        inputHandle = inputPipe.fileHandleForWriting
        outputHandle = outputPipe.fileHandleForReading
        stderrHandle = stderrPipe.fileHandleForReading

        let stdoutReader = WorkerOutputReader(handle: outputPipe.fileHandleForReading)
        Task.detached { [weak self] in
            while true {
                let data = stdoutReader.handle.availableData
                guard !data.isEmpty else { break }
                await self?.receiveOutput(data)
            }
            await self?.workerClosedOutput()
        }

        let stderrReader = WorkerOutputReader(handle: stderrPipe.fileHandleForReading)
        Task.detached { [weak self] in
            while true {
                let data = stderrReader.handle.availableData
                guard !data.isEmpty else { break }
                await self?.receiveStderr(data)
            }
        }
    }

    private func receiveStderr(_ data: Data) {
        stderrRingBuffer.append(data)
        if stderrRingBuffer.count > Self.maxStderrRingBytes {
            stderrRingBuffer.removeFirst(stderrRingBuffer.count - Self.maxStderrRingBytes)
        }
    }

    private func receiveOutput(_ data: Data) {
        if outputBuffer.count + data.count > Self.maxOutputBufferBytes {
            terminateWorker(error: JSCWorkerProcessError.workerError("Worker output exceeded 16 MB safety limit."))
            return
        }
        outputBuffer.append(data)
        let newline = Data([0x0A])
        while let boundary = outputBuffer.range(of: newline) {
            let line = outputBuffer.subdata(in: outputBuffer.startIndex..<boundary.lowerBound)
            outputBuffer.removeSubrange(outputBuffer.startIndex..<boundary.upperBound)
            guard let message = WeaveBoundaryDiagnostics.run(
                domain: .jsc,
                operation: "worker.decodeWireMessage",
                { try JSONDecoder().decode(JSCWorkerWireMessage.self, from: line) }
            ) else { continue }

            if let hostCall = message.hostCall, let callID = message.callID {
                guard activeHostCalls < Self.maxConcurrentHostCalls else {
                    sendHostReply(
                        callID: callID,
                        result: .failure(JSCWorkerProcessError.workerError("Too many concurrent host calls."))
                    )
                    continue
                }
                activeHostCalls += 1
                let handler = hostCallHandler
                let payloadJSON = message.payloadJSON
                Task { [weak self] in
                    let reply: Result<String?, any Error>
                    if let handler {
                        reply = await handler(hostCall, payloadJSON)
                    } else {
                        reply = .failure(JSCWorkerProcessError.workerError("Host call '\(hostCall)' is unavailable."))
                    }
                    await self?.finishHostCall(callID: callID, result: reply)
                }
                continue
            }

            if let event = message.workerEvent {
                eventHandler(event)
                continue
            }
            guard let id = message.id, let request = pending.removeValue(forKey: id) else { continue }
            request.timeoutTask.cancel()
            if message.success == true {
                request.continuation.resume(returning: message.resultJSON)
            } else {
                request.continuation.resume(
                    throwing: JSCWorkerProcessError.workerError(message.error ?? "JavaScript plugin request failed.")
                )
            }
        }
    }

    private func finishHostCall(callID: String, result: Result<String?, any Error>) {
        activeHostCalls = max(0, activeHostCalls - 1)
        sendHostReply(callID: callID, result: result)
    }

    private func sendHostReply(callID: String, result: Result<String?, any Error>) {
        guard let inputHandle else { return }
        var payload: [String: Any] = ["hostReply": callID]
        switch result {
        case .success(let resultJSON):
            payload["success"] = true
            payload["resultJSON"] = resultJSON as Any? ?? NSNull()
        case .failure(let error):
            payload["success"] = false
            payload["error"] = error.localizedDescription
        }
        guard var encoded = WeaveBoundaryDiagnostics.run(
            domain: .jsc,
            operation: "worker.encodeHostReply",
            { try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) }
        ) else { return }
        encoded.append(0x0A)
        WeaveBoundaryDiagnostics.run(domain: .jsc, operation: "worker.writeHostReply") {
            try inputHandle.write(contentsOf: encoded)
        }
    }

    private func workerClosedOutput() {
        guard process != nil else { return }
        terminateWorker(error: JSCWorkerProcessError.workerExited)
    }

    private func expireRequest(_ id: String, timeoutSeconds: TimeInterval) {
        guard pending[id] != nil else { return }
        terminateWorker(error: JSCWorkerRequestTimeoutError(seconds: timeoutSeconds))
    }

    private func cancelWorker() {
        terminateWorker(error: CancellationError())
    }

    private func terminateWorker(error: any Error) {
        let outstanding = pending.values
        pending.removeAll()
        for request in outstanding {
            request.timeoutTask.cancel()
            request.continuation.resume(throwing: error)
        }

        if let process, process.isRunning {
            process.terminate()
            let pid = process.processIdentifier
            if pid > 0 {
                _ = Darwin.kill(pid, SIGKILL)
            }
        }
        Self.closeHandle(inputHandle, operation: "worker.terminateCloseStdin")
        Self.closeHandle(outputHandle, operation: "worker.terminateCloseStdout")
        Self.closeHandle(stderrHandle, operation: "worker.terminateCloseStderr")
        process = nil
        inputHandle = nil
        outputHandle = nil
        stderrHandle = nil
        activeHostCalls = 0
        outputBuffer.removeAll(keepingCapacity: false)
    }

    private static func workerExecutableURL() -> URL? {
        let bundles = Bundle.allBundles + Bundle.allFrameworks
        var appCandidates = [Bundle.main.bundleURL]

        for bundle in bundles {
            var candidate = bundle.bundleURL.standardizedFileURL
            while candidate.path != "/" {
                if candidate.pathExtension == "app" {
                    appCandidates.append(candidate)
                }
                candidate.deleteLastPathComponent()
            }

            if bundle.bundleURL.pathExtension == "xctest" {
                let productsDirectory = bundle.bundleURL.deletingLastPathComponent()
                appCandidates.append(productsDirectory.appendingPathComponent("WeavePivot.app", isDirectory: true))
            }
        }

        for appBundle in appCandidates where appBundle.pathExtension == "app" {
            let executable = appBundle.appendingPathComponent("Contents/MacOS/WeaveJSCWorker", isDirectory: false)
            if FileManager.default.isExecutableFile(atPath: executable.path) {
                return executable
            }
        }
        return nil
    }
}

private final class WorkerOutputReader: @unchecked Sendable {
    let handle: FileHandle
    init(handle: FileHandle) { self.handle = handle }
}
