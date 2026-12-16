import Darwin
import Foundation
import os
import WeavePluginKit

/// Local private `AF_UNIX` stream socket server for real-time AI Coding Agent events and bidirectional
/// Claude Code `PermissionRequest` inline approval (`ADR-038`).
///
/// Security & engineering invariants:
/// - 100% local domain socket (`AF_UNIX`), zero TCP/UDP listening ports, zero outbound networking (`BKD-04`).
/// - Socket file permissions locked to `0600` and peer credentials verified via `getpeereid` (`euid == getuid()`).
/// - `SO_NOSIGPIPE` set on every accepted client FD; `0%` idle CPU via kernel `DispatchSourceRead`.
/// - Deterministic resource cleanup in primary `deinit` (`BKD-12`): closes all pending approval clients cleanly
///   so Claude Code falls back to terminal prompt and never hangs on toggle-off or app exit.
public final class ZhiweiAgentUnixSocketServer: @unchecked Sendable {
    private static let logger = Logger(subsystem: "com.willxue.pw.weavepivot", category: "ZhiweiAgentSocket")
    private static let maxPayloadBytes = 65_536
    private static let maxSunPathUTF8Bytes = 96

    private final class PendingApprovalClient: @unchecked Sendable {
        let requestID: String
        let fd: Int32
        let eofSource: DispatchSourceRead
        let timeoutWork: DispatchWorkItem
        private let lock = NSLock()
        private var closed = false

        init(requestID: String, fd: Int32, eofSource: DispatchSourceRead, timeoutWork: DispatchWorkItem) {
            self.requestID = requestID
            self.fd = fd
            self.eofSource = eofSource
            self.timeoutWork = timeoutWork
        }

        deinit {
            if claimForClose() {
                timeoutWork.cancel()
                eofSource.cancel()
            }
        }

        func claimForClose() -> Bool {
            lock.withLock {
                if closed { return false }
                closed = true
                return true
            }
        }
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.agentsocket", qos: .userInitiated)
    private let hooksDirectoryURL: URL
    private let preferredSocketPath: String
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var pendingApprovals: [String: PendingApprovalClient] = [:]
    private var acceptsApprovals = true
    private var onEvent: (@Sendable (ZhiweiAgentHookEvent) -> Void)?
    private var onApprovalCancelled: (@Sendable (String) -> Void)?
    private var activeSocketPath: String?

    public var socketPath: String {
        lock.withLock { activeSocketPath ?? preferredSocketPath }
    }

    public var isListening: Bool {
        lock.withLock { listenFD >= 0 && acceptSource != nil }
    }

    public init(hooksDirectoryURL: URL, socketPathOverride: String? = nil) {
        self.hooksDirectoryURL = hooksDirectoryURL
        if let override = socketPathOverride {
            self.preferredSocketPath = override
        } else {
            let candidate = hooksDirectoryURL.appendingPathComponent("agent.sock").path
            if candidate.utf8.count <= Self.maxSunPathUTF8Bytes {
                self.preferredSocketPath = candidate
            } else {
                self.preferredSocketPath = "/tmp/wp-agent-\(getuid()).sock"
            }
        }
    }

    deinit {
        stop()
    }

    @discardableResult
    public func start(
        acceptsApprovals: Bool = true,
        onEvent: @escaping @Sendable (ZhiweiAgentHookEvent) -> Void,
        onApprovalCancelled: @escaping @Sendable (String) -> Void
    ) -> Bool {
        stop()
        try? FileManager.default.createDirectory(at: hooksDirectoryURL, withIntermediateDirectories: true)

        let path = preferredSocketPath
        guard path.utf8.count <= Self.maxSunPathUTF8Bytes else {
            Self.logger.error("Agent socket path exceeds sun_path limit")
            return false
        }

        // Only unlink an existing path if it is genuinely a socket (never touch regular files or symlinks).
        var st = stat()
        if lstat(path, &st) == 0 {
            if (st.st_mode & S_IFMT) == S_IFSOCK {
                _ = unlink(path)
            } else {
                Self.logger.error("Refusing to unlink non-socket path at agent socket location")
                return false
            }
        }

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            Self.logger.error("Failed to create AF_UNIX socket errno=\(errno, privacy: .public)")
            return false
        }

        var noSigPipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.initializeMemory(as: UInt8.self, repeating: 0)
            for (i, byte) in pathBytes.enumerated() where i < buf.count - 1 {
                buf[i] = byte
            }
        }
        let pathOffset = MemoryLayout<sockaddr_un>.offset(of: \.sun_path) ?? 2
        let addrLen = socklen_t(pathOffset + pathBytes.count + 1)
        addr.sun_len = UInt8(min(Int(UInt8.max), Int(addrLen)))

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, addrLen)
            }
        }
        guard bindResult == 0 else {
            Self.logger.error("Failed to bind AF_UNIX socket errno=\(errno, privacy: .public)")
            Darwin.close(fd)
            return false
        }
        _ = Darwin.chmod(path, mode_t(0o600))

        guard Darwin.listen(fd, 16) == 0 else {
            Self.logger.error("Failed to listen on AF_UNIX socket errno=\(errno, privacy: .public)")
            Darwin.close(fd)
            _ = unlink(path)
            return false
        }

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptPendingConnections()
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }

        lock.withLock {
            self.listenFD = fd
            self.acceptSource = source
            self.acceptsApprovals = acceptsApprovals
            self.onEvent = onEvent
            self.onApprovalCancelled = onApprovalCancelled
            self.activeSocketPath = path
        }
        writeSocketPathPointer(path)
        source.resume()
        return true
    }

    public func stop() {
        let (source, pending, pathToRemove): (DispatchSourceRead?, [PendingApprovalClient], String?) = lock.withLock {
            let s = acceptSource
            let clients = Array(pendingApprovals.values)
            let p = activeSocketPath
            acceptSource = nil
            listenFD = -1
            pendingApprovals.removeAll()
            onEvent = nil
            onApprovalCancelled = nil
            activeSocketPath = nil
            return (s, clients, p)
        }
        source?.cancel()
        for client in pending {
            closePendingClientGracefully(client)
        }
        removeSocketPathPointer()
        if let pathToRemove {
            var st = stat()
            if lstat(pathToRemove, &st) == 0 && (st.st_mode & S_IFMT) == S_IFSOCK {
                _ = unlink(pathToRemove)
            }
        }
    }

    /// Writes an interactive approval verdict (`allow` / `deny`) to the waiting hook client and closes the connection.
    @discardableResult
    public func respondToApproval(
        requestID: String,
        decision: ZhiweiAgentApprovalDecision,
        denyReason: String = "Denied from WeavePivot Island"
    ) -> Bool {
        let client: PendingApprovalClient? = lock.withLock {
            pendingApprovals.removeValue(forKey: requestID)
        }
        guard let client, client.claimForClose() else {
            return false
        }
        client.timeoutWork.cancel()
        let responseData = decision.claudeHookResponseLine(denyReason: denyReason)
        let wrote = Self.writeAll(responseData, to: client.fd)
        client.eofSource.cancel()
        return wrote
    }

    private func acceptPendingConnections() {
        let serverFD = lock.withLock { listenFD }
        guard serverFD >= 0 else { return }

        while true {
            var clientAddr = sockaddr_un()
            var addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.accept(serverFD, sockPtr, &addrLen)
                }
            }
            if clientFD < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK {
                    break
                }
                break
            }

            var noSigPipe: Int32 = 1
            _ = setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

            // Enforce same-user local peer authentication (`euid == getuid()`).
            var peerUID: uid_t = 0
            var peerGID: gid_t = 0
            guard getpeereid(clientFD, &peerUID, &peerGID) == 0, peerUID == getuid() else {
                Darwin.close(clientFD)
                continue
            }

            handleClientConnection(clientFD)
        }
    }

    private func handleClientConnection(_ clientFD: Int32) {
        // On BSD/macOS, `accept()` inherits `O_NONBLOCK` from the listening socket; clear it explicitly
        // before performing the bounded `SO_RCVTIMEO` line read so clients never race with immediate `EAGAIN`.
        let curFlags = fcntl(clientFD, F_GETFL, 0)
        if curFlags >= 0 && (curFlags & O_NONBLOCK) != 0 {
            _ = fcntl(clientFD, F_SETFL, curFlags & ~O_NONBLOCK)
        }
        // Bound blocking read to 1.5s so a stalled client cannot block the utility queue.
        var tv = timeval(tv_sec: 1, tv_usec: 500_000)
        _ = setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        guard let lineData = Self.readJSONLine(from: clientFD, maxBytes: Self.maxPayloadBytes),
              let rawObj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
            Darwin.close(clientFD)
            return
        }

        let expectDecision = (rawObj["expect_decision"] as? Bool == true)
            || ((rawObj["hook_event_name"] as? String)?.lowercased() == "permissionrequest"
                && (rawObj["expect_decision"] as? Bool ?? false))

        var mutableObj = rawObj
        var assignedRequestID: String?
        if expectDecision {
            guard lock.withLock({ acceptsApprovals }) else {
                // EOF returns the approval prompt to the originating terminal.
                Darwin.close(clientFD)
                return
            }
            let reqID = ((rawObj["request_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? UUID().uuidString
            mutableObj["request_id"] = reqID
            mutableObj["expect_decision"] = true
            assignedRequestID = reqID
        }

        guard let event = ZhiweiAgentHookEventParser.parseDictionary(mutableObj, fileName: nil, receivedAt: Date()) else {
            Darwin.close(clientFD)
            return
        }

        if let requestID = assignedRequestID, !event.shouldIgnoreAsNoise {
            registerPendingApprovalClient(fd: clientFD, requestID: requestID)
        } else {
            Darwin.close(clientFD)
        }

        let handler = lock.withLock { onEvent }
        handler?(event)
    }

    private func registerPendingApprovalClient(fd: Int32, requestID: String) {
        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }
        let eofSource = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let timeoutWork = DispatchWorkItem { [weak self] in
            self?.cancelPendingApproval(requestID: requestID, notifyDelegate: true)
        }
        let client = PendingApprovalClient(
            requestID: requestID,
            fd: fd,
            eofSource: eofSource,
            timeoutWork: timeoutWork
        )
        eofSource.setEventHandler { [weak self] in
            var probe: UInt8 = 0
            let n = Darwin.recv(fd, &probe, 1, MSG_PEEK)
            if n == 0 || (n < 0 && errno != EAGAIN && errno != EWOULDBLOCK) {
                self?.cancelPendingApproval(requestID: requestID, notifyDelegate: true)
            }
        }
        eofSource.setCancelHandler {
            Darwin.close(fd)
        }

        let installed: Bool = lock.withLock {
            guard acceptSource != nil else { return false }
            pendingApprovals[requestID] = client
            return true
        }
        guard installed else {
            closePendingClientGracefully(client)
            return
        }
        eofSource.resume()
        queue.asyncAfter(deadline: .now() + .seconds(118), execute: timeoutWork)
    }

    private func cancelPendingApproval(requestID: String, notifyDelegate: Bool) {
        let (client, callback): (PendingApprovalClient?, (@Sendable (String) -> Void)?) = lock.withLock {
            let removed = pendingApprovals.removeValue(forKey: requestID)
            return (removed, onApprovalCancelled)
        }
        guard let client else { return }
        closePendingClientGracefully(client)
        if notifyDelegate {
            callback?(requestID)
        }
    }

    private func closePendingClientGracefully(_ client: PendingApprovalClient) {
        guard client.claimForClose() else { return }
        client.timeoutWork.cancel()
        client.eofSource.cancel()
    }

    private func writeSocketPathPointer(_ socketPath: String) {
        let pointerURL = hooksDirectoryURL.appendingPathComponent("socket-path.txt")
        let tmpURL = hooksDirectoryURL.appendingPathComponent(".socket-path.tmp")
        if let data = "\(socketPath)\n".data(using: .utf8) {
            try? data.write(to: tmpURL, options: [])
            _ = Darwin.chmod(tmpURL.path, mode_t(0o600))
            _ = Darwin.rename(tmpURL.path, pointerURL.path)
        }
    }

    private func removeSocketPathPointer() {
        let pointerURL = hooksDirectoryURL.appendingPathComponent("socket-path.txt")
        _ = Darwin.unlink(pointerURL.path)
    }

    private static func readJSONLine(from fd: Int32, maxBytes: Int) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while data.count < maxBytes {
            let remaining = min(buffer.count, maxBytes - data.count)
            let count = Darwin.read(fd, &buffer, remaining)
            if count > 0 {
                if let nlIdx = buffer[0..<count].firstIndex(of: 0x0A) {
                    data.append(contentsOf: buffer[0..<nlIdx])
                    return data.isEmpty ? nil : data
                }
                data.append(contentsOf: buffer[0..<count])
            } else if count == 0 {
                return data.isEmpty ? nil : data
            } else if errno == EINTR {
                continue
            } else {
                return data.isEmpty ? nil : data
            }
        }
        return data.isEmpty ? nil : data
    }

    private static func writeAll(_ data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return false }
            var offset = 0
            while offset < rawBuf.count {
                let written = Darwin.send(fd, base.advanced(by: offset), rawBuf.count - offset, 0)
                if written > 0 {
                    offset += written
                } else if written < 0 && errno == EINTR {
                    continue
                } else {
                    return false
                }
            }
            return true
        }
    }
}
