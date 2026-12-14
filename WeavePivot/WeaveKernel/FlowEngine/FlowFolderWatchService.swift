import CoreServices
import Darwin
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

/// Batch trigger emitted when an authorized watched directory receives settled matching files (`FLOW-P2-04`).
public struct FlowFolderWatchEvent: Sendable, Equatable {
    public let ruleID: UUID
    public let workflowID: UUID
    public let triggerMode: FlowFolderWatchTriggerMode
    public let folderName: String
    public let fileURLs: [URL]

    public init(
        ruleID: UUID,
        workflowID: UUID,
        triggerMode: FlowFolderWatchTriggerMode,
        folderName: String,
        fileURLs: [URL]
    ) {
        self.ruleID = ruleID
        self.workflowID = workflowID
        self.triggerMode = triggerMode
        self.folderName = folderName
        self.fileURLs = fileURLs
    }
}

private final class FolderWatchStreamContextBox: @unchecked Sendable {
    let ruleID: UUID
    let onRawPaths: @Sendable ([String]) -> Void

    init(ruleID: UUID, onRawPaths: @escaping @Sendable ([String]) -> Void) {
        self.ruleID = ruleID
        self.onRawPaths = onRawPaths
    }
}

private func flowFolderWatchRetainContext(_ info: UnsafeRawPointer?) -> UnsafeRawPointer? {
    guard let info else { return nil }
    _ = Unmanaged<FolderWatchStreamContextBox>.fromOpaque(info).retain()
    return info
}

private func flowFolderWatchReleaseContext(_ info: UnsafeRawPointer?) {
    guard let info else { return }
    Unmanaged<FolderWatchStreamContextBox>.fromOpaque(info).release()
}

private func flowFolderWatchFSEventsCallback(
    _ streamRef: ConstFSEventStreamRef,
    _ clientCallBackInfo: UnsafeMutableRawPointer?,
    _ numEvents: Int,
    _ eventPaths: UnsafeMutableRawPointer,
    _ eventFlags: UnsafePointer<FSEventStreamEventFlags>,
    _ eventIds: UnsafePointer<FSEventStreamEventId>
) {
    _ = streamRef
    _ = eventIds
    guard let clientCallBackInfo, numEvents > 0 else { return }
    let box = Unmanaged<FolderWatchStreamContextBox>.fromOpaque(clientCallBackInfo).takeUnretainedValue()
    guard let cfArray = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as? [String] else {
        return
    }
    var candidatePaths: [String] = []
    candidatePaths.reserveCapacity(min(numEvents, cfArray.count))
    let relevantMask = FSEventStreamEventFlags(
        kFSEventStreamEventFlagItemCreated
            | kFSEventStreamEventFlagItemRenamed
            | kFSEventStreamEventFlagItemModified
    )
    for idx in 0..<min(numEvents, cfArray.count) {
        let flags = eventFlags[idx]
        if (flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir)) != 0 { continue }
        if (flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsSymlink)) != 0 { continue }
        if (flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemRemoved)) != 0 { continue }
        if (flags & relevantMask) != 0 || (flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsFile)) != 0 {
            candidatePaths.append(cfArray[idx])
        }
    }
    if !candidatePaths.isEmpty {
        box.onRawPaths(candidatePaths)
    }
}

/// Zero-polling `FSEvents` watcher strictly monitoring user-authorized directories (`FLOW-P2-04`).
/// - 0% idle CPU, zero `Timer` polling; starts zero streams when no enabled rules exist.
/// - Strictly read-only on external files; never deletes or modifies user originals.
/// - Suppresses self-export loops via a short-TTL canonical path ledger.
/// - Declares primary `isolated deinit` cleaning up every `FSEventStreamRef` (`BKD-12`).
@MainActor
public final class FlowFolderWatchService {
    private static let selfExportSuppressionTTL: TimeInterval = 15.0
    private static let debounceNanoseconds: UInt64 = 250_000_000
    private static let settleIntervalNanoseconds: UInt64 = 120_000_000

    private struct ActiveWatchHandle {
        let rule: FlowFolderWatchRule
        let canonicalDirectoryPath: String
        let stream: FSEventStreamRef
        var knownFileSignatures: [String: String]
        var pendingCandidatePaths: Set<String>
        var debounceTask: Task<Void, Never>?
    }

    public private(set) var isPaused: Bool = false
    public var activeWatchCount: Int { activeHandles.count }
    public var onTrigger: (@MainActor (FlowFolderWatchEvent) -> Void)?

    private let streamQueue = DispatchQueue(label: "com.primordialweave.weavepivot.flow.folderwatch", qos: .utility)
    private var configuredRules: [FlowFolderWatchRule] = []
    private var activeHandles: [UUID: ActiveWatchHandle] = [:]
    private var suppressedExportsByPath: [String: TimeInterval] = [:]

    public init() {}

    isolated deinit {
        stopAllStreams()
    }

    /// Records paths published by WeavePivot's own export step so watched folders never self-trigger.
    public func recordInternalExports(_ urls: [URL]) {
        let now = ProcessInfo.processInfo.systemUptime
        pruneExpiredSuppressions(now: now)
        let expiry = now + Self.selfExportSuppressionTTL
        for url in urls {
            let canonical = url.resolvingSymlinksInPath().standardizedFileURL.path
            suppressedExportsByPath[canonical] = expiry
            suppressedExportsByPath[url.standardizedFileURL.path] = expiry
        }
    }

    /// Updates configured rules and reconciles active `FSEventStream`s cleanly.
    public func updateRules(_ rules: [FlowFolderWatchRule]) {
        configuredRules = rules
        reconcileStreams()
    }

    /// Pauses or resumes folder watching (e.g. Mist Shield, Safe Mode, or FlowPlugin disabled).
    public func setPaused(_ paused: Bool) {
        guard isPaused != paused else { return }
        isPaused = paused
        reconcileStreams()
    }

    /// Tears down all active `FSEventStream` instances immediately.
    public func stopAll() {
        configuredRules = []
        stopAllStreams()
    }

    /// Deterministic test hook for verifying filtering, self-export loop suppression, and trigger emission.
    public func processCandidatePaths(_ paths: [String], forRuleID ruleID: UUID) async {
        await flushCandidates(paths: paths, forRuleID: ruleID, skipSettleDelay: true)
    }

    private func reconcileStreams() {
        stopAllStreams()
        guard !isPaused else { return }
        for rule in configuredRules where rule.isEnabled {
            startStream(for: rule)
        }
    }

    private func startStream(for rule: FlowFolderWatchRule) {
        let resolvedURL: URL? = {
            if let bookmark = rule.bookmarkData, !bookmark.isEmpty {
                var stale = false
                if let url = try? URL(
                    resolvingBookmarkData: bookmark,
                    options: [.withoutUI, .withoutMounting],
                    relativeTo: nil,
                    bookmarkDataIsStale: &stale
                ) {
                    return url
                }
            }
            guard !rule.directoryPath.isEmpty else { return nil }
            return URL(fileURLWithPath: rule.directoryPath, isDirectory: true)
        }()

        guard let targetURL = resolvedURL,
              case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(targetURL, rejectSymlinks: true) else {
            return
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: safeURL.path, isDirectory: &isDir), isDir.boolValue else {
            return
        }

        let canonicalDir = safeURL.resolvingSymlinksInPath().standardizedFileURL.path
        let baseline = Self.snapshotDirectorySignatures(at: safeURL)
        let ruleID = rule.id

        let contextBox = FolderWatchStreamContextBox(ruleID: ruleID) { [weak self] paths in
            Task { @MainActor [weak self] in
                self?.enqueueRawPaths(paths, forRuleID: ruleID)
            }
        }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(contextBox).toOpaque(),
            retain: flowFolderWatchRetainContext,
            release: flowFolderWatchReleaseContext,
            copyDescription: nil
        )

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagNoDefer
        )
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            flowFolderWatchFSEventsCallback,
            &context,
            [canonicalDir] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.20,
            flags
        ) else {
            return
        }

        FSEventStreamSetDispatchQueue(stream, streamQueue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return
        }

        activeHandles[ruleID] = ActiveWatchHandle(
            rule: rule,
            canonicalDirectoryPath: canonicalDir,
            stream: stream,
            knownFileSignatures: baseline,
            pendingCandidatePaths: [],
            debounceTask: nil
        )
    }

    private func stopAllStreams() {
        let handles = Array(activeHandles.values)
        activeHandles.removeAll()
        for handle in handles {
            handle.debounceTask?.cancel()
            FSEventStreamStop(handle.stream)
            FSEventStreamInvalidate(handle.stream)
            FSEventStreamRelease(handle.stream)
        }
    }

    private func enqueueRawPaths(_ paths: [String], forRuleID ruleID: UUID) {
        guard !isPaused, var handle = activeHandles[ruleID] else { return }
        for path in paths {
            handle.pendingCandidatePaths.insert(path)
        }
        handle.debounceTask?.cancel()
        handle.debounceTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            } catch {
                return
            }
            guard let self, var current = self.activeHandles[ruleID] else { return }
            let batch = Array(current.pendingCandidatePaths)
            current.pendingCandidatePaths.removeAll()
            current.debounceTask = nil
            self.activeHandles[ruleID] = current
            await self.flushCandidates(paths: batch, forRuleID: ruleID, skipSettleDelay: false)
        }
        activeHandles[ruleID] = handle
    }

    private func flushCandidates(paths: [String], forRuleID ruleID: UUID, skipSettleDelay: Bool) async {
        guard !isPaused, let handle = activeHandles[ruleID] else { return }
        let now = ProcessInfo.processInfo.systemUptime
        pruneExpiredSuppressions(now: now)

        let rule = handle.rule
        let canonicalDirPrefix = handle.canonicalDirectoryPath.hasSuffix("/")
            ? handle.canonicalDirectoryPath
            : handle.canonicalDirectoryPath + "/"
        let knownSignatures = handle.knownFileSignatures
        let suppressedSet = Set(suppressedExportsByPath.keys)

        let settled = await Task.detached(priority: .utility) { () -> [(url: URL, canonicalPath: String, signature: String)] in
            var candidates: [(url: URL, canonicalPath: String, initialSig: String)] = []
            for rawPath in paths.sorted() {
                if Task.isCancelled { return [] }
                let rawURL = URL(fileURLWithPath: rawPath)
                guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(rawURL, rejectSymlinks: true) else {
                    continue
                }
                let canonical = safeURL.resolvingSymlinksInPath().standardizedFileURL.path
                guard canonical.hasPrefix(canonicalDirPrefix) else { continue }
                // Only watch top-level files directly inside the authorized directory to prevent deep recursive storms.
                let relative = String(canonical.dropFirst(canonicalDirPrefix.count))
                guard !relative.isEmpty, !relative.contains("/") else { continue }
                if suppressedSet.contains(canonical) || suppressedSet.contains(rawURL.standardizedFileURL.path) {
                    continue
                }
                guard rule.matches(fileURL: safeURL) else { continue }
                guard let sig = Self.regularFileSignature(atPath: canonical) else { continue }
                if knownSignatures[canonical] == sig { continue }
                candidates.append((safeURL, canonical, sig))
            }

            guard !candidates.isEmpty else { return [] }
            if !skipSettleDelay {
                try? await Task.sleep(nanoseconds: Self.settleIntervalNanoseconds)
            }
            if Task.isCancelled { return [] }

            var ready: [(url: URL, canonicalPath: String, signature: String)] = []
            for entry in candidates {
                guard let confirmedSig = Self.regularFileSignature(atPath: entry.canonicalPath),
                      confirmedSig == entry.initialSig else {
                    continue
                }
                ready.append((entry.url, entry.canonicalPath, confirmedSig))
            }
            return ready
        }.value

        guard !isPaused, !settled.isEmpty, var updatedHandle = activeHandles[ruleID] else { return }
        var emitURLs: [URL] = []
        for entry in settled {
            if updatedHandle.knownFileSignatures[entry.canonicalPath] != entry.signature {
                updatedHandle.knownFileSignatures[entry.canonicalPath] = entry.signature
                emitURLs.append(entry.url)
            }
        }
        activeHandles[ruleID] = updatedHandle
        guard !emitURLs.isEmpty else { return }

        let event = FlowFolderWatchEvent(
            ruleID: rule.id,
            workflowID: rule.workflowID,
            triggerMode: rule.triggerMode,
            folderName: rule.displayFolderName,
            fileURLs: emitURLs
        )
        onTrigger?(event)
    }

    private func pruneExpiredSuppressions(now: TimeInterval) {
        suppressedExportsByPath = suppressedExportsByPath.filter { $0.value > now }
    }

    private nonisolated static func snapshotDirectorySignatures(at directoryURL: URL) -> [String: String] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        ) else {
            return [:]
        }
        var map: [String: String] = [:]
        for url in entries {
            let canonical = url.resolvingSymlinksInPath().standardizedFileURL.path
            if let sig = regularFileSignature(atPath: canonical) {
                map[canonical] = sig
            }
        }
        return map
    }

    private nonisolated static func regularFileSignature(atPath path: String) -> String? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        guard (st.st_mode & S_IFMT) == S_IFREG, st.st_size > 0 else { return nil }
        return "\(st.st_size):\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)"
    }
}
