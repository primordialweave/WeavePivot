import Darwin
import Foundation
import WeavePluginKit

/// Decoded snapshot emitted by the isolated direct-distribution MediaRemote bridge (`ADR-032`).
public struct MediaRemoteBridgeSnapshot: Sendable, Equatable {
    public let hasInfo: Bool
    public let isPlaying: Bool
    public let bundleIdentifier: String
    public let appName: String
    public let title: String
    public let artist: String
    public let album: String
    public let duration: Double?
    public let elapsedTime: Double?
    public let playbackRate: Double?
    public let timestampEpoch: Double?
    public let emittedAtEpoch: Double?
    public let artworkByteCount: Int
    public let artworkHash: String?
    public let artworkBase64: String?

    public init(
        hasInfo: Bool,
        isPlaying: Bool,
        bundleIdentifier: String = "",
        appName: String = "",
        title: String = "",
        artist: String = "",
        album: String = "",
        duration: Double? = nil,
        elapsedTime: Double? = nil,
        playbackRate: Double? = nil,
        timestampEpoch: Double? = nil,
        emittedAtEpoch: Double? = nil,
        artworkByteCount: Int = 0,
        artworkHash: String? = nil,
        artworkBase64: String? = nil
    ) {
        self.hasInfo = hasInfo
        self.isPlaying = isPlaying
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.elapsedTime = elapsedTime
        self.playbackRate = playbackRate
        self.timestampEpoch = timestampEpoch
        self.emittedAtEpoch = emittedAtEpoch
        self.artworkByteCount = artworkByteCount
        self.artworkHash = artworkHash
        self.artworkBase64 = artworkBase64
    }

    /// Short finite audio clips (`< 3.0s`) from non-dedicated media apps (browsers, IM/Electron clients)
    /// are typically notification pings or UI sound effects rather than music/video playback.
    public var isLikelyTransientSoundEffect: Bool {
        guard let duration, duration.isFinite, duration > 0, duration < 3.0 else {
            return false
        }
        return !CoreAudioProcessResolver.isDedicatedMediaPlayer(bundleID: bundleIdentifier)
    }

    public var hasUsableTrackMetadata: Bool {
        guard hasInfo, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        if !bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           CoreAudioProcessResolver.shouldIgnore(bundleID: bundleIdentifier) {
            return false
        }
        return !isLikelyTransientSoundEffect
    }

    /// Computes live elapsed playback time at `now` using MediaRemote's `elapsed + (now - timestamp) * rate` clock,
    /// clamped to `[0, duration]` so waveform progress and `MM:SS` match macOS Control Center accurately.
    /// When `assumingPlaying` is `true` (for example CoreAudio confirms active output while MediaRemote transiently
    /// reports `isPlaying == false`), extrapolation continues at the active rate (defaulting to `1.0`) rather than
    /// snapping the lyric clock backward to a stale track-start `elapsedTime`.
    public func liveElapsedSeconds(at now: Date = Date(), assumingPlaying: Bool = false) -> Double? {
        guard let baseElapsed = elapsedTime, baseElapsed.isFinite, baseElapsed >= 0 else {
            return nil
        }
        var current = baseElapsed
        let effectivelyPlaying = isPlaying || assumingPlaying
        let rate: Double
        if let playbackRate, playbackRate > 0 {
            rate = playbackRate
        } else if effectivelyPlaying {
            rate = (isPlaying && playbackRate == 0) ? 0.0 : 1.0
        } else {
            rate = 0.0
        }
        if effectivelyPlaying, rate > 0 {
            if let anchor = timestampEpoch ?? emittedAtEpoch, anchor.isFinite {
                let delta = max(0, now.timeIntervalSince1970 - anchor)
                current += delta * rate
            }
        }
        if let duration, duration.isFinite, duration > 0 {
            current = min(current, duration)
        }
        return max(0, current)
    }

    /// Decodes a single NDJSON line emitted by `WeaveMediaRemoteBridge.m`.
    /// Returns `nil` for non-snapshot messages (`ack`, `error`) or malformed lines.
    public static func decode(jsonLine data: Data) -> MediaRemoteBridgeSnapshot? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["type"] as? String) == "snapshot",
              (obj["ok"] as? Bool) == true else {
            return nil
        }
        let hasInfo = (obj["hasInfo"] as? Bool) ?? ((obj["hasInfo"] as? NSNumber)?.boolValue ?? false)
        let isPlaying = (obj["isPlaying"] as? Bool) ?? ((obj["isPlaying"] as? NSNumber)?.boolValue ?? false)
        let bundleID = (obj["bundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let appName = (obj["appName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let artist = (obj["artist"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let album = (obj["album"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let duration: Double? = ((obj["duration"] as? NSNumber)?.doubleValue).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let elapsedTime: Double? = ((obj["elapsedTime"] as? NSNumber)?.doubleValue).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let playbackRate: Double? = ((obj["playbackRate"] as? NSNumber)?.doubleValue).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let timestampEpoch: Double? = ((obj["timestampEpoch"] as? NSNumber)?.doubleValue).flatMap { $0.isFinite ? $0 : nil }
        let emittedAtEpoch: Double? = ((obj["emittedAtEpoch"] as? NSNumber)?.doubleValue).flatMap { $0.isFinite ? $0 : nil }
        let artworkByteCount = (obj["artworkByteCount"] as? NSNumber)?.intValue ?? 0
        let artworkHash = (obj["artworkHash"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let artworkBase64 = (obj["artworkBase64"] as? String).flatMap { $0.isEmpty ? nil : $0 }

        return MediaRemoteBridgeSnapshot(
            hasInfo: hasInfo,
            isPlaying: isPlaying,
            bundleIdentifier: bundleID,
            appName: appName,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            elapsedTime: elapsedTime,
            playbackRate: playbackRate,
            timestampEpoch: timestampEpoch,
            emittedAtEpoch: emittedAtEpoch,
            artworkByteCount: artworkByteCount,
            artworkHash: artworkHash,
            artworkBase64: artworkBase64
        )
    }

    static func isErrorLine(_ data: Data) -> Bool {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return (obj["type"] as? String) == "error"
    }
}

/// Protocol seam so `SystemMediaControlProvider` can be tested deterministically without launching `/usr/bin/perl`.
public protocol MediaRemoteBridgeServing: Sendable {
    func setSnapshotHandler(_ handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?) async
    func ensureActive() async -> Bool
    func latestSnapshot(requestIfCold: Bool) async -> MediaRemoteBridgeSnapshot?
    func sendTransport(_ command: MediaTransportCommand) async -> Bool
    func seek(toSeconds seconds: Double) async -> Bool
    func setPlaybackMode(_ mode: JadeMediaPlaybackMode) async -> Bool
    func scheduleIdleTeardown(afterSeconds: TimeInterval) async
    func cancelIdleTeardown() async
    func stop() async
    func invalidateCachedSnapshot(forBundleIdentifier bundleIdentifier: String) async
    func requestSnapshotRefresh() async
}

public extension MediaRemoteBridgeServing {
    func setPlaybackMode(_ mode: JadeMediaPlaybackMode) async -> Bool { false }
    func invalidateCachedSnapshot(forBundleIdentifier bundleIdentifier: String) async {}
    func requestSnapshotRefresh() async {}
}

/// Thread-safe NDJSON byte line splitter used from `FileHandle.readabilityHandler` without touching `String` newline scans.
private final class NDJSONLineBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()

    func appendAndExtractLines(_ chunk: Data) -> [Data] {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(chunk)
        var lines: [Data] = []
        let newline: UInt8 = 0x0A
        while let idx = buffer.firstIndex(of: newline) {
            let line = buffer.prefix(upTo: idx)
            if !line.isEmpty {
                lines.append(Data(line))
            }
            buffer.removeSubrange(...idx)
        }
        // Guard against unbounded growth on malformed output (> 8 MiB single line).
        if buffer.count > 8 * 1024 * 1024 {
            buffer.removeAll(keepingCapacity: false)
        }
        return lines
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        buffer.removeAll(keepingCapacity: false)
    }
}

/// Event-driven, zero-idle-overhead client for `Contents/Frameworks/libWeaveMediaRemoteBridge.dylib` (`ADR-032`).
///
/// Lifecycle invariants:
/// - **Idle = 0% CPU / 0 MB RAM**: helper process is ONLY spawned while audio is playing or on user transport/seek.
/// - **Graceful teardown**: automatically shuts down after `15s` of silence, on `stop()`, and in `isolated deinit`.
/// - **Circuit breaker**: 3 unexpected exits within 60s pause the bridge for 5 minutes and fall back to public APIs.
public actor MediaRemoteBridgeClient: MediaRemoteBridgeServing {
    /// Minimal allowlisted environment for the `/usr/bin/perl` MediaRemote bridge subprocess (`P2-2`).
    /// Strips `PERL5OPT`, `PERL5LIB`, `PERLLIB`, `PERL5DB`, `DYLD_*`, and unrelated inherited variables.
    nonisolated static func sanitizedChildEnvironment(
        from base: [String: String]
    ) -> [String: String] {
        let allowedKeys = ["HOME", "TMPDIR", "USER", "LOGNAME", "LANG", "LC_ALL", "LC_CTYPE"]
        var env: [String: String] = [
            "PATH": "/usr/bin:/bin",
            "WP_MR_ACTION": "stream"
        ]
        for key in allowedKeys {
            if let value = base[key], !value.isEmpty {
                env[key] = value
            }
        }
        return env
    }

    private static let perlExecutablePath = "/usr/bin/perl"
    private static let perlBootstrapScript = """
    use strict;
    use DynaLoader;
    my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or die "dl_load_file failed";
    my $sym = DynaLoader::dl_find_symbol($lib, "wp_mr_perl_entry") or die "dl_find_symbol failed";
    DynaLoader::dl_install_xsub("main::_wp_mr_entry", $sym, $ARGV[0]);
    _wp_mr_entry();
    """

    private let dylibPathResolver: @Sendable () -> String?
    private let idleGraceSecondsDefault: TimeInterval

    private struct SnapshotWaiter {
        let id: UUID
        let continuation: CheckedContinuation<MediaRemoteBridgeSnapshot?, Never>
        var timeoutTask: Task<Void, Never>?
    }

    private var process: Process?
    private var stdinPipe: Pipe?
    private var stdoutPipe: Pipe?
    private var stdoutLineContinuation: AsyncStream<Data>.Continuation?
    private var stdoutConsumerTask: Task<Void, Never>?
    private let lineBuffer = NDJSONLineBuffer()

    private var snapshotHandler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?
    private var cachedSnapshot: MediaRemoteBridgeSnapshot?
    private var cachedArtworkByHash: [String: String] = [:]
    private var pendingFirstSnapshotWaiters: [SnapshotWaiter] = []

    private var idleTeardownTask: Task<Void, Never>?
    private var isStoppingIntentionally: Bool = false

    // Circuit breaker state (max 3 unexpected failures within 60s -> 5 min cooldown).
    private var recentFailureTimestamps: [Date] = []
    private var circuitBreakerOpenUntil: Date?

    public init(
        dylibPathResolver: @escaping @Sendable () -> String? = { MediaRemoteBridgeClient.defaultDylibPath() },
        idleGraceSecondsDefault: TimeInterval = 15.0
    ) {
        self.dylibPathResolver = dylibPathResolver
        self.idleGraceSecondsDefault = idleGraceSecondsDefault
    }

    isolated deinit {
        idleTeardownTask?.cancel()
        idleTeardownTask = nil
        terminateProcessSync()
    }

    public static func defaultDylibPath() -> String? {
        guard FileManager.default.isExecutableFile(atPath: perlExecutablePath) else {
            return nil
        }
        if let frameworksURL = Bundle.main.privateFrameworksURL {
            let candidate = frameworksURL.appendingPathComponent("libWeaveMediaRemoteBridge.dylib").path
            if FileManager.default.isReadableFile(atPath: candidate) {
                return candidate
            }
        }
        let bundleCandidate = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Frameworks/libWeaveMediaRemoteBridge.dylib")
            .path
        if FileManager.default.isReadableFile(atPath: bundleCandidate) {
            return bundleCandidate
        }
        return nil
    }

    public func setSnapshotHandler(_ handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?) async {
        snapshotHandler = handler
    }

    public func ensureActive() async -> Bool {
        idleTeardownTask?.cancel()
        idleTeardownTask = nil
        if let proc = process, proc.isRunning {
            return true
        }
        return startStreamProcess()
    }

    public func latestSnapshot(requestIfCold: Bool) async -> MediaRemoteBridgeSnapshot? {
        if let proc = process, proc.isRunning {
            if let cachedSnapshot {
                return cachedSnapshot
            }
            return await waitForInitialSnapshot(timeoutMilliseconds: 750)
        }
        guard requestIfCold else {
            // Once the stream process has torn down, never serve a stale `isPlaying == true` snapshot.
            if let cachedSnapshot, !cachedSnapshot.isPlaying {
                return cachedSnapshot
            }
            return nil
        }
        guard startStreamProcess() else {
            return nil
        }
        return await waitForInitialSnapshot(timeoutMilliseconds: 900)
    }

    public func sendTransport(_ command: MediaTransportCommand) async -> Bool {
        let wireLine: String = switch command {
        case .playPause: "send toggle\n"
        case .nextTrack: "send next\n"
        case .previousTrack: "send previous\n"
        case .refresh: "get\n"
        }
        guard await ensureActive() else {
            return false
        }
        let written = writeStdin(wireLine)
        if !written {
            return false
        }
        // If playback is paused/silent, ensure we still cleanly tear down after grace period.
        if cachedSnapshot?.isPlaying != true {
            await scheduleIdleTeardown(afterSeconds: idleGraceSecondsDefault)
        }
        return true
    }

    public func seek(toSeconds seconds: Double) async -> Bool {
        guard seconds.isFinite else { return false }
        let clamped = max(0, seconds)
        guard await ensureActive() else {
            return false
        }
        return writeStdin(String(format: "seek %.3f\n", clamped))
    }

    public func setPlaybackMode(_ mode: JadeMediaPlaybackMode) async -> Bool {
        guard await ensureActive() else {
            return false
        }
        let written = writeStdin("setmode \(mode.rawValue)\n")
        if !written {
            return false
        }
        if cachedSnapshot?.isPlaying != true {
            await scheduleIdleTeardown(afterSeconds: idleGraceSecondsDefault)
        }
        return true
    }

    public func scheduleIdleTeardown(afterSeconds: TimeInterval) async {
        idleTeardownTask?.cancel()
        let delay = max(1.0, afterSeconds)
        idleTeardownTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
            guard !Task.isCancelled, let self else { return }
            await self.teardownIfIdle()
        }
    }

    public func cancelIdleTeardown() async {
        idleTeardownTask?.cancel()
        idleTeardownTask = nil
    }

    public func stop() async {
        idleTeardownTask?.cancel()
        idleTeardownTask = nil
        cachedSnapshot = nil
        terminateProcessSync()
        resumeAllWaiters(with: nil)
    }

    public func invalidateCachedSnapshot(forBundleIdentifier bundleIdentifier: String) async {
        let trimmed = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cached = cachedSnapshot {
            let cachedBID = cached.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            let matches = trimmed.isEmpty
                || cachedBID.isEmpty
                || cachedBID == trimmed
                || CoreAudioProcessResolver.normalizedBundleID(cachedBID) == CoreAudioProcessResolver.normalizedBundleID(trimmed)
            if matches {
                cachedSnapshot = nil
            }
        }
    }

    public func requestSnapshotRefresh() async {
        if let proc = process, proc.isRunning {
            _ = writeStdin("get\n")
        }
    }

    // MARK: - Internal Process Management

    private func teardownIfIdle() {
        idleTeardownTask = nil
        guard cachedSnapshot?.isPlaying != true else { return }
        terminateProcessSync()
    }

    private func isCircuitBreakerOpen(now: Date = Date()) -> Bool {
        if let until = circuitBreakerOpenUntil {
            if now < until {
                return true
            }
            circuitBreakerOpenUntil = nil
            recentFailureTimestamps.removeAll()
        }
        return false
    }

    private func recordUnexpectedFailure(now: Date = Date()) {
        recentFailureTimestamps = recentFailureTimestamps.filter { now.timeIntervalSince($0) <= 60 }
        recentFailureTimestamps.append(now)
        if recentFailureTimestamps.count >= 3 {
            circuitBreakerOpenUntil = now.addingTimeInterval(300)
        }
    }

    private func startStreamProcess() -> Bool {
        guard !isCircuitBreakerOpen() else { return false }
        guard let dylibPath = dylibPathResolver(), !dylibPath.isEmpty else {
            return false
        }
        guard FileManager.default.isExecutableFile(atPath: Self.perlExecutablePath),
              FileManager.default.isReadableFile(atPath: dylibPath) else {
            return false
        }

        terminateProcessSync()
        isStoppingIntentionally = false
        lineBuffer.reset()

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: Self.perlExecutablePath)
        proc.arguments = ["-MDynaLoader", "-e", Self.perlBootstrapScript, dylibPath]

        proc.environment = Self.sanitizedChildEnvironment(from: ProcessInfo.processInfo.environment)

        let inPipe = Pipe()
        let outPipe = Pipe()
        // Prevent SIGPIPE from terminating the host app if the child process exits before a write completes.
        _ = fcntl(inPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        let (lineStream, lineContinuation) = AsyncStream<Data>.makeStream()
        let consumerTask = Task { [weak self] in
            for await line in lineStream {
                guard !Task.isCancelled, let self else { break }
                await self.handleStdoutLine(line, from: proc)
            }
        }

        let buffer = lineBuffer
        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                lineContinuation.finish()
                return
            }
            let lines = buffer.appendAndExtractLines(chunk)
            for line in lines {
                lineContinuation.yield(line)
            }
        }

        proc.terminationHandler = { [weak self] terminated in
            let status = terminated.terminationStatus
            Task {
                await self?.handleProcessTerminated(exitStatus: status, exitedProcess: terminated)
            }
        }

        do {
            try proc.run()
            self.process = proc
            self.stdinPipe = inPipe
            self.stdoutPipe = outPipe
            self.stdoutLineContinuation = lineContinuation
            self.stdoutConsumerTask = consumerTask
            return true
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            lineContinuation.finish()
            consumerTask.cancel()
            recordUnexpectedFailure()
            return false
        }
    }

    private func writeStdin(_ commandLine: String) -> Bool {
        guard let proc = process, proc.isRunning,
              let handle = stdinPipe?.fileHandleForWriting,
              let data = commandLine.data(using: .utf8) else {
            return false
        }
        do {
            try handle.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }

    private func handleStdoutLine(_ lineData: Data, from sourceProcess: Process) {
        guard process === sourceProcess else { return }
        if MediaRemoteBridgeSnapshot.isErrorLine(lineData) {
            recordUnexpectedFailure()
            resumeAllWaiters(with: nil)
            return
        }
        guard let decoded = MediaRemoteBridgeSnapshot.decode(jsonLine: lineData) else {
            return
        }

        // Preserve deduplicated artwork Base64 across subsequent notifications for the same artwork hash.
        var hydrated = decoded
        if let hash = decoded.artworkHash {
            if let b64 = decoded.artworkBase64, !b64.isEmpty {
                if cachedArtworkByHash.count > 12 {
                    cachedArtworkByHash.removeAll()
                }
                cachedArtworkByHash[hash] = b64
            } else if let cachedB64 = cachedArtworkByHash[hash] {
                hydrated = MediaRemoteBridgeSnapshot(
                    hasInfo: decoded.hasInfo,
                    isPlaying: decoded.isPlaying,
                    bundleIdentifier: decoded.bundleIdentifier,
                    appName: decoded.appName,
                    title: decoded.title,
                    artist: decoded.artist,
                    album: decoded.album,
                    duration: decoded.duration,
                    elapsedTime: decoded.elapsedTime,
                    playbackRate: decoded.playbackRate,
                    timestampEpoch: decoded.timestampEpoch,
                    emittedAtEpoch: decoded.emittedAtEpoch,
                    artworkByteCount: decoded.artworkByteCount,
                    artworkHash: hash,
                    artworkBase64: cachedB64
                )
            }
        }

        cachedSnapshot = hydrated
        if hydrated.hasInfo {
            recentFailureTimestamps.removeAll()
        }
        resumeAllWaiters(with: hydrated)
        snapshotHandler?(hydrated)
    }

    private func handleProcessTerminated(exitStatus: Int32, exitedProcess: Process) {
        guard process === exitedProcess else { return }
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stdoutLineContinuation?.finish()
        stdoutLineContinuation = nil
        stdoutConsumerTask?.cancel()
        stdoutConsumerTask = nil
        process = nil
        stdinPipe = nil
        stdoutPipe = nil
        if !isStoppingIntentionally && exitStatus != 0 {
            recordUnexpectedFailure()
        }
        resumeAllWaiters(with: cachedSnapshot)
    }

    private func waitForInitialSnapshot(timeoutMilliseconds: Int) async -> MediaRemoteBridgeSnapshot? {
        if let cachedSnapshot {
            return cachedSnapshot
        }
        let waiterID = UUID()
        return await withCheckedContinuation { continuation in
            let timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(timeoutMilliseconds))
                guard !Task.isCancelled else { return }
                await self?.resumeWaiter(id: waiterID, with: nil)
            }
            pendingFirstSnapshotWaiters.append(
                SnapshotWaiter(id: waiterID, continuation: continuation, timeoutTask: timeoutTask)
            )
        }
    }

    private func resumeWaiter(id: UUID, with snapshot: MediaRemoteBridgeSnapshot?) {
        guard let index = pendingFirstSnapshotWaiters.firstIndex(where: { $0.id == id }) else {
            return
        }
        let waiter = pendingFirstSnapshotWaiters.remove(at: index)
        waiter.timeoutTask?.cancel()
        waiter.continuation.resume(returning: snapshot ?? cachedSnapshot)
    }

    private func resumeAllWaiters(with snapshot: MediaRemoteBridgeSnapshot?) {
        guard !pendingFirstSnapshotWaiters.isEmpty else { return }
        let waiters = pendingFirstSnapshotWaiters
        pendingFirstSnapshotWaiters.removeAll()
        for waiter in waiters {
            waiter.timeoutTask?.cancel()
            waiter.continuation.resume(returning: snapshot ?? cachedSnapshot)
        }
    }

    private func terminateProcessSync() {
        isStoppingIntentionally = true
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stdoutLineContinuation?.finish()
        stdoutLineContinuation = nil
        stdoutConsumerTask?.cancel()
        stdoutConsumerTask = nil
        if let inHandle = stdinPipe?.fileHandleForWriting {
            if let quitData = "quit\n".data(using: .utf8) {
                try? inHandle.write(contentsOf: quitData)
            }
            try? inHandle.close()
        }
        if let outHandle = stdoutPipe?.fileHandleForReading {
            try? outHandle.close()
        }
        if let proc = process, proc.isRunning {
            proc.terminate()
        }
        process = nil
        stdinPipe = nil
        stdoutPipe = nil
        lineBuffer.reset()
    }
}
