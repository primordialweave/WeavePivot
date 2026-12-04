import Darwin
import Foundation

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

private enum JSCWorkerProcessError: Error, LocalizedError {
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
    }

    private let pluginID: String
    private let eventHandler: @Sendable (JSCWorkerEvent) -> Void
    private var process: Process?
    private var inputHandle: FileHandle?
    private var outputHandle: FileHandle?
    private var pending: [String: PendingRequest] = [:]
    private var outputBuffer = Data()

    init(pluginID: String, eventHandler: @escaping @Sendable (JSCWorkerEvent) -> Void) {
        self.pluginID = pluginID
        self.eventHandler = eventHandler
    }

    func request(command: String, payload: Data, timeoutSeconds: TimeInterval) async throws -> String? {
        let requestID = UUID().uuidString
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                do {
                    try ensureWorkerIsRunning()
                    guard let inputHandle else { throw JSCWorkerProcessError.workerExited }
                    pending[requestID] = PendingRequest(command: command, continuation: continuation)

                    var message = try JSONSerialization.jsonObject(with: payload) as? [String: Any] ?? [:]
                    message["id"] = requestID
                    message["command"] = command
                    var encoded = try JSONSerialization.data(withJSONObject: message, options: [.sortedKeys])
                    encoded.append(0x0A)
                    inputHandle.write(encoded)

                    Task { [weak self] in
                        try? await Task.sleep(for: .seconds(timeoutSeconds))
                        await self?.expireRequest(requestID, timeoutSeconds: timeoutSeconds)
                    }
                } catch {
                    continuation.resume(throwing: error)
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
        guard process == nil else { return }
        guard let executableURL = Self.workerExecutableURL() else {
            throw JSCWorkerProcessError.executableUnavailable(Bundle.main.bundleURL.path)
        }
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw JSCWorkerProcessError.executableUnavailable(executableURL.path)
        }

        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let worker = Process()
        worker.executableURL = executableURL
        worker.arguments = []
        worker.standardInput = inputPipe
        worker.standardOutput = outputPipe
        worker.standardError = FileHandle.nullDevice

        do {
            try worker.run()
        } catch {
            throw JSCWorkerProcessError.launchFailed(error.localizedDescription)
        }

        process = worker
        inputHandle = inputPipe.fileHandleForWriting
        outputHandle = outputPipe.fileHandleForReading
        let reader = WorkerOutputReader(handle: outputPipe.fileHandleForReading)
        Task.detached { [weak self] in
            while true {
                let data = reader.handle.availableData
                guard !data.isEmpty else { break }
                await self?.receiveOutput(data)
            }
            await self?.workerClosedOutput()
        }
    }

    private func receiveOutput(_ data: Data) {
        outputBuffer.append(data)
        let newline = Data([0x0A])
        while let boundary = outputBuffer.range(of: newline) {
            let line = outputBuffer.subdata(in: outputBuffer.startIndex..<boundary.lowerBound)
            outputBuffer.removeSubrange(outputBuffer.startIndex..<boundary.upperBound)
            guard let message = try? JSONDecoder().decode(JSCWorkerWireMessage.self, from: line) else { continue }

            if let event = message.workerEvent {
                eventHandler(event)
                continue
            }
            guard let id = message.id, let request = pending.removeValue(forKey: id) else { continue }
            if message.success == true {
                request.continuation.resume(returning: message.resultJSON)
            } else {
                request.continuation.resume(
                    throwing: JSCWorkerProcessError.workerError(message.error ?? "JavaScript plugin request failed.")
                )
            }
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
            request.continuation.resume(throwing: error)
        }

        if let process, process.isRunning {
            process.terminate()
            _ = Darwin.kill(process.processIdentifier, SIGKILL)
        }
        try? inputHandle?.close()
        try? outputHandle?.close()
        process = nil
        inputHandle = nil
        outputHandle = nil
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
