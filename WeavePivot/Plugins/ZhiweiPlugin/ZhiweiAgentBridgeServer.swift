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
    private static let maxConcurrentClientReads = 16
    private static let maxPendingApprovals = 16
    private static let maxClientReadDeadlineSeconds: TimeInterval = 1.5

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
    private let clientReadQueue = DispatchQueue(
        label: "com.willxue.pw.weavepivot.zhiwei.agentsocket.readers",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let hooksDirectoryURL: URL
    private let preferredSocketPath: String
    private let usesSocketPathOverride: Bool
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var pendingApprovals: [String: PendingApprovalClient] = [:]
    private var activeClientReads = 0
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
            self.usesSocketPathOverride = true
        } else {
            self.preferredSocketPath = Self.resolvePreferredSocketPath(hooksDirectoryURL: hooksDirectoryURL)
            self.usesSocketPathOverride = false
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
        guard Self.ensurePrivateDirectory(at: hooksDirectoryURL) else {
            Self.logger.error("Refusing to use insecure hooks directory for agent socket")
            return false
        }

        let path = preferredSocketPath
        guard path.utf8.count <= Self.maxSunPathUTF8Bytes else {
            Self.logger.error("Agent socket path exceeds sun_path limit")
            return false
        }

        let socketDirURL = URL(fileURLWithPath: path).deletingLastPathComponent()
        if !usesSocketPathOverride {
            guard Self.ensurePrivateDirectory(at: socketDirURL) else {
                Self.logger.error("Refusing to bind agent socket in insecure parent directory")
                return false
            }
        }

        // Only unlink an existing path if it is genuinely a socket owned by the current user
        // (never touch regular files, symlinks, or another user's socket).
        var st = stat()
        if lstat(path, &st) == 0 {
            if (st.st_mode & S_IFMT) == S_IFSOCK && st.st_uid == getuid() {
                _ = unlink(path)
            } else {
                Self.logger.error("Refusing to unlink non-socket or foreign path at agent socket location")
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
        guard Darwin.chmod(path, mode_t(0o600)) == 0 else {
            Self.logger.error("Failed to lock AF_UNIX socket permissions errno=\(errno, privacy: .public)")
            Darwin.close(fd)
            _ = unlink(path)
            return false
        }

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

        writeSocketPathPointer(path)
        lock.withLock {
            self.listenFD = fd
            self.acceptSource = source
            self.acceptsApprovals = acceptsApprovals
            self.onEvent = onEvent
            self.onApprovalCancelled = onApprovalCancelled
            self.activeSocketPath = path
            // Resume while holding `lock` so a concurrent `stop()` can never cancel a suspended source.
            source.resume()
        }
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

            let canSpawnReader: Bool = lock.withLock {
                guard acceptSource != nil, activeClientReads < Self.maxConcurrentClientReads else {
                    return false
                }
                activeClientReads += 1
                return true
            }
            guard canSpawnReader else {
                Darwin.close(clientFD)
                continue
            }

            clientReadQueue.async { [weak self] in
                guard let self else {
                    Darwin.close(clientFD)
                    return
                }
                defer {
                    self.lock.withLock {
                        self.activeClientReads = max(0, self.activeClientReads - 1)
                    }
                }
                self.handleClientConnection(clientFD)
            }
        }
    }

    private func handleClientConnection(_ clientFD: Int32) {
        // Keep the socket non-blocking and enforce a strict wall-clock deadline with `poll()` so a
        // slow-loris client dripping bytes cannot tie up a reader thread beyond `maxClientReadDeadlineSeconds`.
        let curFlags = fcntl(clientFD, F_GETFL, 0)
        if curFlags >= 0 && (curFlags & O_NONBLOCK) == 0 {
            _ = fcntl(clientFD, F_SETFL, curFlags | O_NONBLOCK)
        }

        guard let lineData = Self.readJSONLine(
            from: clientFD,
            maxBytes: Self.maxPayloadBytes,
            totalTimeoutSeconds: Self.maxClientReadDeadlineSeconds
        ),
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
            guard registerPendingApprovalClient(fd: clientFD, requestID: requestID) else {
                return
            }
        } else {
            Darwin.close(clientFD)
        }

        let handler = lock.withLock { onEvent }
        handler?(event)
    }

    @discardableResult
    private func registerPendingApprovalClient(fd: Int32, requestID: String) -> Bool {
        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        let timeoutWork = DispatchWorkItem { [weak self] in
            self?.cancelPendingApproval(requestID: requestID, notifyDelegate: true)
        }

        // Create and resume `eofSource` atomically under `lock` only while the server is active.
        // Never cancel or release a suspended `DispatchSource` (libdispatch traps with EXC_BAD_INSTRUCTION).
        // Also enforce a hard concurrency cap and reject colliding in-flight `requestID`s so a second
        // client cannot exhaust FDs or hijack/displace an existing pending approval.
        let installed: Bool = lock.withLock {
            guard acceptSource != nil,
                  pendingApprovals.count < Self.maxPendingApprovals,
                  pendingApprovals[requestID] == nil else {
                return false
            }
            let eofSource = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            let client = PendingApprovalClient(
                requestID: requestID,
                fd: fd,
                eofSource: eofSource,
                timeoutWork: timeoutWork
            )
            eofSource.setEventHandler { [weak self] in
                var drainBuffer = [UInt8](repeating: 0, count: 256)
                while true {
                    let n = Darwin.recv(fd, &drainBuffer, drainBuffer.count, 0)
                    if n > 0 {
                        // Drain any stray trailing bytes after the request line so the read source
                        // never level-spins on unread data.
                        continue
                    } else if n == 0 {
                        self?.cancelPendingApproval(requestID: requestID, notifyDelegate: true)
                        break
                    } else if errno == EINTR {
                        continue
                    } else if errno == EAGAIN || errno == EWOULDBLOCK {
                        break
                    } else {
                        self?.cancelPendingApproval(requestID: requestID, notifyDelegate: true)
                        break
                    }
                }
            }
            eofSource.setCancelHandler {
                Darwin.close(fd)
            }
            pendingApprovals[requestID] = client
            eofSource.resume()
            return true
        }

        guard installed else {
            Darwin.close(fd)
            return false
        }
        queue.asyncAfter(deadline: .now() + .seconds(118), execute: timeoutWork)
        return true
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
        let tmpURL = hooksDirectoryURL.appendingPathComponent(".socket-path.\(UUID().uuidString).tmp")
        guard let data = "\(socketPath)\n".data(using: .utf8) else { return }
        let fd = Darwin.open(tmpURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { return }
        var wroteAll = false
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var offset = 0
            while offset < rawBuf.count {
                let n = Darwin.write(fd, base.advanced(by: offset), rawBuf.count - offset)
                if n > 0 {
                    offset += n
                } else if n < 0 && errno == EINTR {
                    continue
                } else {
                    return
                }
            }
            wroteAll = true
        }
        _ = Darwin.fchmod(fd, mode_t(0o600))
        _ = Darwin.close(fd)
        if wroteAll {
            if Darwin.rename(tmpURL.path, pointerURL.path) != 0 {
                _ = Darwin.unlink(tmpURL.path)
            }
        } else {
            _ = Darwin.unlink(tmpURL.path)
        }
    }

    private func removeSocketPathPointer() {
        let pointerURL = hooksDirectoryURL.appendingPathComponent("socket-path.txt")
        _ = Darwin.unlink(pointerURL.path)
    }

    private static func resolvePreferredSocketPath(hooksDirectoryURL: URL) -> String {
        let primary = hooksDirectoryURL.appendingPathComponent("agent.sock").path
        if primary.utf8.count <= Self.maxSunPathUTF8Bytes {
            return primary
        }
        let fallbackDirName = WeaveRuntimeEnvironment.agentSocketFallbackDirectoryName()
        if let darwinTemp = darwinUserTempDirectoryURL() {
            let scoped = darwinTemp
                .appendingPathComponent(fallbackDirName, isDirectory: true)
                .appendingPathComponent("s.sock")
                .path
            if scoped.utf8.count <= Self.maxSunPathUTF8Bytes {
                return scoped
            }
        }
        // Final fallback still lives inside a dedicated 0700 per-user subdirectory, never directly in `/tmp`.
        return "/tmp/\(fallbackDirName)-\(getuid())/s.sock"
    }

    private static func darwinUserTempDirectoryURL() -> URL? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let len = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard len > 1, len <= buffer.count else { return nil }
        let raw = buffer.withUnsafeBufferPointer { ptr -> String in
            guard let base = ptr.baseAddress else { return "" }
            return String(cString: base)
        }
        guard !raw.isEmpty else { return nil }
        return URL(fileURLWithPath: raw, isDirectory: true)
    }

    private static func ensurePrivateDirectory(at url: URL) -> Bool {
        let path = url.path
        var st = stat()
        if lstat(path, &st) != 0 {
            do {
                try FileManager.default.createDirectory(
                    at: url,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch {
                return false
            }
        }
        let dirFD = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard dirFD >= 0 else { return false }
        defer { Darwin.close(dirFD) }

        guard fstat(dirFD, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFDIR,
              st.st_uid == geteuid() else {
            return false
        }
        if (st.st_mode & 0o077) != 0 {
            guard Darwin.fchmod(dirFD, mode_t(0o700)) == 0,
                  fstat(dirFD, &st) == 0,
                  (st.st_mode & S_IFMT) == S_IFDIR,
                  st.st_uid == geteuid(),
                  (st.st_mode & 0o077) == 0 else {
                return false
            }
        }
        return true
    }

    static func readJSONLine(
        from fd: Int32,
        maxBytes: Int,
        totalTimeoutSeconds: TimeInterval
    ) -> Data? {
        guard maxBytes > 0 else { return nil }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        let deadlineNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            &+ UInt64(max(0.05, totalTimeoutSeconds) * 1_000_000_000)

        while data.count <= maxBytes {
            let nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            guard nowNs < deadlineNs else { return nil }
            let remainingMs = Int32(min(Int64(Int32.max), max(1, Int64((deadlineNs - nowNs) / 1_000_000))))

            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = Darwin.poll(&pfd, 1, remainingMs)
            if ready == 0 {
                return nil
            }
            if ready < 0 {
                if errno == EINTR { continue }
                return nil
            }

            // Read up to `(maxBytes + 1) - data.count` so an oversized line without `\n` is
            // explicitly detected and rejected rather than returned truncated at `maxBytes`.
            let remaining = min(buffer.count, (maxBytes + 1) - data.count)
            let count = Darwin.read(fd, &buffer, remaining)
            if count > 0 {
                if let nlIdx = buffer[0..<count].firstIndex(of: 0x0A) {
                    let lineLength = data.count + nlIdx
                    guard lineLength > 0, lineLength <= maxBytes else { return nil }
                    data.append(contentsOf: buffer[0..<nlIdx])
                    return data
                }
                data.append(contentsOf: buffer[0..<count])
                if data.count > maxBytes {
                    return nil
                }
            } else if count == 0 {
                return (data.isEmpty || data.count > maxBytes) ? nil : data
            } else if errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK {
                continue
            } else {
                return nil
            }
        }
        return nil
    }

    static func writeAll(
        _ data: Data,
        to fd: Int32,
        totalTimeoutSeconds: TimeInterval = 1.0
    ) -> Bool {
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return false }
            let deadlineNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                &+ UInt64(max(0.05, totalTimeoutSeconds) * 1_000_000_000)
            var offset = 0
            while offset < rawBuf.count {
                let written = Darwin.send(fd, base.advanced(by: offset), rawBuf.count - offset, 0)
                if written > 0 {
                    offset += written
                } else if written < 0 && errno == EINTR {
                    continue
                } else if written < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) {
                    let nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                    guard nowNs < deadlineNs else { return false }
                    let remainingMs = Int32(min(Int64(Int32.max), max(1, Int64((deadlineNs - nowNs) / 1_000_000))))
                    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    let ready = Darwin.poll(&pfd, 1, remainingMs)
                    if ready < 0 && errno == EINTR {
                        continue
                    }
                    if ready <= 0 || (pfd.revents & Int16(POLLERR | POLLHUP | POLLNVAL)) != 0 {
                        return false
                    }
                } else {
                    return false
                }
            }
            return true
        }
    }
}
