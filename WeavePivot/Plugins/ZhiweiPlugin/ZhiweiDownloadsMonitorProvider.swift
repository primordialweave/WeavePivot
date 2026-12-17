import AppKit
import Darwin
import Foundation
import WeavePluginKit

// MARK: - 4. Live Public Downloads Monitor Provider (Read-Only Non-Destructive)

public final class LiveDownloadsMonitorProvider: @unchecked Sendable, ZhiweiDownloadProviding {
    private static let stalledPartialCutoffSeconds: TimeInterval = 10.0
    private static let recentProgressHandoffWindowSeconds: TimeInterval = 5.0
    private static let freshQuarantineMaxAgeSeconds: TimeInterval = 30.0
    private static let quarantineTokenRetentionSeconds: TimeInterval = 120.0
    private static let baselineQuarantineLookbackSeconds: TimeInterval = 60.0
    private static let maxUnbackedQuarantineBurstCount: Int = 3
    private static let quarantineAttributeName = "com.apple.quarantine"

    private struct FileIdentity: Hashable, Sendable {
        let dev: Int32
        let ino: UInt64
    }

    private struct TrackedPartial {
        let partialName: String
        let finalFileName: String
        let browserLabel: String
        let fileID: FileIdentity?
        let lastBytes: Int64
        let lastSampleAt: Date
        let lastProgressAt: Date
    }

    private struct RecentlyEndedProgress {
        let id: String
        let fileName: String
        let rawFileName: String
        let fileURL: URL?
        let browserLabel: String?
        let endedAt: Date
    }

    private struct RegularFileSnapshot {
        let name: String
        let url: URL
        let fileID: FileIdentity?
        let isDirectory: Bool
        let isPackage: Bool
        let size: Int64
        let modDate: Date
    }

    private final class TrackedNSProgress: @unchecked Sendable {
        let key: String
        let progress: Progress
        var observations: [NSKeyValueObservation] = []
        var observation: ZhiweiProgressObservation
        var lastSampleBytes: Int64
        var lastSampleAt: Date
        var lastEmitAt: Date

        init(key: String, progress: Progress, initialObservation: ZhiweiProgressObservation, now: Date) {
            self.key = key
            self.progress = progress
            self.observation = initialObservation
            self.lastSampleBytes = initialObservation.bytesCompleted ?? 0
            self.lastSampleAt = now
            self.lastEmitAt = .distantPast
        }
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.downloads", qos: .utility)
    private let downloadsURL: URL
    private var source: DispatchSourceFileSystemObject?
    private var progressSubscriber: Any?
    private var activeProgressBoxes: [ObjectIdentifier: TrackedNSProgress] = [:]
    private var recentEndedProgress: [RecentlyEndedProgress] = []
    private var activePulseTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var trackedPartials: [String: TrackedPartial] = [:]
    private var knownRegularFiles: Set<String> = []
    private var knownRegularFileIDs: Set<FileIdentity> = []
    private var knownQuarantineTokens: [String: Date] = [:]
    private var hasBaselineScan = false
    private var fsActiveEntries: [ZhiweiDownloadEntry] = []
    private var activeEntries: [ZhiweiDownloadEntry] = []
    private var completedEntries: [ZhiweiDownloadEntry] = []
    private var onChange: (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?
    private var isObserving = false
    private var isScreenAsleep = false
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    public init(
        downloadsURL: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    ) {
        self.downloadsURL = downloadsURL
    }

    deinit {
        stopObserving()
    }

    public func currentEntries() -> [ZhiweiDownloadEntry] {
        retryObservingIfNeeded()
        return lock.withLock { activeEntries + completedEntries }
    }

    public func startObserving(onChange: @escaping @Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void) {
        stopObserving()
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let sleepObs = workspaceCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.handleScreenSleepStateChanged(asleep: true)
        }
        let wakeObs = workspaceCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.handleScreenSleepStateChanged(asleep: false)
        }
        lock.withLock {
            self.onChange = onChange
            self.isObserving = true
            self.isScreenAsleep = false
            self.sleepObserver = sleepObs
            self.wakeObserver = wakeObs
            self.hasBaselineScan = false
            self.knownRegularFiles.removeAll()
            self.knownRegularFileIDs.removeAll()
            self.knownQuarantineTokens.removeAll()
            self.recentEndedProgress.removeAll()
            self.trackedPartials.removeAll()
            self.fsActiveEntries.removeAll()
        }
        attachProgressSubscriberIfNeeded()
        attachDirectorySourceIfNeeded(notifyCompletionOnInitialScan: false)
    }

    private func handleScreenSleepStateChanged(asleep: Bool) {
        let shouldRescan: Bool = lock.withLock {
            isScreenAsleep = asleep
            if asleep {
                activePulseTask?.cancel()
                activePulseTask = nil
                return false
            }
            return isObserving && !trackedPartials.isEmpty
        }
        if shouldRescan {
            scheduleScan()
        }
    }

    private func retryObservingIfNeeded() {
        let (needsFS, needsProgress) = lock.withLock { (isObserving && source == nil, isObserving && progressSubscriber == nil) }
        if needsProgress {
            attachProgressSubscriberIfNeeded()
        }
        if needsFS {
            attachDirectorySourceIfNeeded(notifyCompletionOnInitialScan: false)
        }
    }

    private func attachProgressSubscriberIfNeeded() {
        let alreadyAttached = lock.withLock { !isObserving || progressSubscriber != nil }
        guard !alreadyAttached else { return }
        let subscriber = Progress.addSubscriber(forFileURL: downloadsURL) { [weak self] progress in
            guard let self else { return nil }
            let opKind = progress.fileOperationKind ?? (progress.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind)
            let fileURL = progress.fileURL ?? (progress.userInfo[.fileURLKey] as? URL)
            guard ZhiweiDownloadParser.shouldTrackProgressOperation(kind: opKind, fileURL: fileURL) else {
                return nil
            }
            let boxID = ObjectIdentifier(progress)
            let now = Date()
            let initialObs = Self.buildProgressObservation(for: progress, key: String(UInt(bitPattern: boxID)), previous: nil, now: now)
            let box = TrackedNSProgress(
                key: String(UInt(bitPattern: boxID)),
                progress: progress,
                initialObservation: initialObs,
                now: now
            )
            let fractionObs = progress.observe(\.fractionCompleted, options: [.new]) { [weak self, weak box] prog, _ in
                guard let self, let box else { return }
                self.handleProgressUpdate(boxID: boxID, box: box, progress: prog)
            }
            let completedObs = progress.observe(\.completedUnitCount, options: [.new]) { [weak self, weak box] prog, _ in
                guard let self, let box else { return }
                self.handleProgressUpdate(boxID: boxID, box: box, progress: prog)
            }
            let totalObs = progress.observe(\.totalUnitCount, options: [.new]) { [weak self, weak box] prog, _ in
                guard let self, let box else { return }
                self.handleProgressUpdate(boxID: boxID, box: box, progress: prog)
            }
            let fileURLObs = progress.observe(\.fileURL, options: [.new]) { [weak self, weak box] prog, _ in
                guard let self, let box else { return }
                self.handleProgressUpdate(boxID: boxID, box: box, progress: prog, forceEmit: true)
            }
            box.observations = [fractionObs, completedObs, totalObs, fileURLObs]

            let shouldEmit: Bool = self.lock.withLock {
                guard self.isObserving else { return false }
                self.activeProgressBoxes[boxID] = box
                return true
            }
            if shouldEmit {
                self.recomputeMergedEntriesAndNotify(newlyCompleted: nil)
            } else {
                box.observations.forEach { $0.invalidate() }
                box.observations.removeAll()
                return nil
            }

            return { [weak self] in
                guard let self else { return }
                let endedAt = Date()
                let removed: TrackedNSProgress? = self.lock.withLock {
                    let removedBox = self.activeProgressBoxes.removeValue(forKey: boxID)
                    if let removedBox, !removedBox.progress.isCancelled {
                        let obs = removedBox.observation
                        let rawName = obs.fileURL?.lastPathComponent ?? obs.fileName
                        let partialMatch = ZhiweiDownloadParser.classifyPartialFileName(rawName)
                        let cleanName = partialMatch?.finalFileName ?? rawName
                        if !cleanName.isEmpty {
                            let inferredBrowser = obs.operationLabel ?? partialMatch?.browserLabel
                            self.recentEndedProgress.append(
                                RecentlyEndedProgress(
                                    id: removedBox.key,
                                    fileName: cleanName,
                                    rawFileName: rawName,
                                    fileURL: obs.fileURL,
                                    browserLabel: inferredBrowser,
                                    endedAt: endedAt
                                )
                            )
                        }
                        self.recentEndedProgress.removeAll {
                            endedAt.timeIntervalSince($0.endedAt) > Self.recentProgressHandoffWindowSeconds
                        }
                    }
                    return removedBox
                }
                removed?.observations.forEach { $0.invalidate() }
                removed?.observations.removeAll()
                self.recomputeMergedEntriesAndNotify(newlyCompleted: nil)
                self.scheduleScan()
            }
        }
        let installed: Bool = lock.withLock {
            guard isObserving, progressSubscriber == nil else { return false }
            progressSubscriber = subscriber
            return true
        }
        if !installed {
            Progress.removeSubscriber(subscriber)
        }
    }

    private func handleProgressUpdate(
        boxID: ObjectIdentifier,
        box: TrackedNSProgress,
        progress: Progress,
        forceEmit: Bool = false
    ) {
        let now = Date()
        let shouldNotify: Bool = lock.withLock {
            guard isObserving, activeProgressBoxes[boxID] === box else { return false }
            let prevObs = box.observation
            let updated = Self.buildProgressObservation(for: progress, key: box.key, previous: box, now: now)
            box.observation = updated
            if let bytes = updated.bytesCompleted {
                box.lastSampleBytes = bytes
                box.lastSampleAt = now
            }
            let elapsed = now.timeIntervalSince(box.lastEmitAt)
            let fractionDelta = abs((updated.fractionCompleted ?? 0) - (prevObs.fractionCompleted ?? 0))
            let nameChanged = updated.fileName != prevObs.fileName
            let finishedEdge = (updated.fractionCompleted ?? 0) >= 0.999 && (prevObs.fractionCompleted ?? 0) < 0.999
            guard forceEmit || nameChanged || finishedEdge || elapsed >= 0.12 || fractionDelta >= 0.04 else {
                return false
            }
            box.lastEmitAt = now
            return true
        }
        if shouldNotify {
            recomputeMergedEntriesAndNotify(newlyCompleted: nil)
        }
    }

    private static func buildProgressObservation(
        for progress: Progress,
        key: String,
        previous: TrackedNSProgress?,
        now: Date
    ) -> ZhiweiProgressObservation {
        let fileURL = progress.fileURL ?? (progress.userInfo[.fileURLKey] as? URL)
        let rawName = fileURL?.lastPathComponent ?? ""
        let opKind = progress.fileOperationKind ?? (progress.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind)
        let operationLabel: String? = switch opKind {
        case .receiving: "AirDrop"
        default: nil
        }

        let rawTotal = progress.totalUnitCount
        let rawCompleted = progress.completedUnitCount
        // Distinguish real byte counts (>= 1024) from abstract percentage scales (e.g. 0...100).
        let usesByteUnits = rawTotal >= 1024 || rawCompleted >= 1024
        let bytesCompleted: Int64? = usesByteUnits ? max(0, rawCompleted) : nil
        let bytesTotal: Int64? = (usesByteUnits && rawTotal > 0) ? rawTotal : nil

        let fraction: Double? = {
            if rawTotal > 0 {
                return min(1.0, max(0.0, Double(rawCompleted) / Double(rawTotal)))
            }
            if !progress.isIndeterminate {
                let f = progress.fractionCompleted
                if f.isFinite && f >= 0 {
                    return min(1.0, max(0.0, f))
                }
            }
            return nil
        }()

        var rate: Double? = (progress.throughput ?? (progress.userInfo[.throughputKey] as? Int)).flatMap { $0 > 0 ? Double($0) : nil }
        if rate == nil, let bytesCompleted, let previous {
            let dt = now.timeIntervalSince(previous.lastSampleAt)
            let delta = bytesCompleted - previous.lastSampleBytes
            if dt >= 0.12 && delta > 0 {
                rate = Double(delta) / dt
            } else {
                rate = previous.observation.bytesPerSecond
            }
        }

        return ZhiweiProgressObservation(
            id: key,
            fileURL: fileURL,
            fileName: rawName,
            operationLabel: operationLabel,
            bytesCompleted: bytesCompleted,
            bytesTotal: bytesTotal,
            fractionCompleted: fraction,
            bytesPerSecond: rate
        )
    }

    private func recomputeMergedEntriesAndNotify(newlyCompleted: ZhiweiDownloadEntry?) {
        let now = Date()
        let (combined, handler, changed): ([ZhiweiDownloadEntry], (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?, Bool) = lock.withLock {
            let oldCombined = activeEntries + completedEntries
            let progressObs = activeProgressBoxes.values.map(\.observation)
            activeEntries = ZhiweiDownloadParser.mergeActiveEntries(
                filesystemEntries: fsActiveEntries,
                progressObservations: progressObs,
                downloadsDirectoryURL: downloadsURL,
                now: now
            )
            let all = activeEntries + completedEntries
            return (all, onChange, all != oldCombined || newlyCompleted != nil)
        }
        if changed {
            handler?(combined, newlyCompleted)
        }
    }

    private func attachDirectorySourceIfNeeded(notifyCompletionOnInitialScan: Bool) {
        let fd = Darwin.open(downloadsURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let dirSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend, .delete],
            queue: queue
        )
        dirSource.setEventHandler { [weak self] in
            self?.scheduleScan()
        }
        dirSource.setCancelHandler {
            Darwin.close(fd)
        }
        let installed: Bool = lock.withLock {
            guard isObserving, source == nil else { return false }
            self.source = dirSource
            return true
        }
        guard installed else {
            dirSource.cancel()
            return
        }
        dirSource.resume()
        scanDirectory(notifyCompletion: notifyCompletionOnInitialScan)
    }

    public func stopObserving() {
        let (dirSource, subscriber, progressBoxes, pulse, debounce, sleepObs, wakeObs): (
            DispatchSourceFileSystemObject?,
            Any?,
            [TrackedNSProgress],
            Task<Void, Never>?,
            Task<Void, Never>?,
            NSObjectProtocol?,
            NSObjectProtocol?
        ) = lock.withLock {
            isObserving = false
            isScreenAsleep = false
            onChange = nil
            hasBaselineScan = false
            knownRegularFiles.removeAll()
            knownRegularFileIDs.removeAll()
            knownQuarantineTokens.removeAll()
            recentEndedProgress.removeAll()
            trackedPartials.removeAll()
            fsActiveEntries.removeAll()
            let s = source
            let sub = progressSubscriber
            let boxes = Array(activeProgressBoxes.values)
            let p = activePulseTask
            let d = debounceTask
            let sObs = sleepObserver
            let wObs = wakeObserver
            source = nil
            progressSubscriber = nil
            activeProgressBoxes.removeAll()
            activePulseTask = nil
            debounceTask = nil
            sleepObserver = nil
            wakeObserver = nil
            return (s, sub, boxes, p, d, sObs, wObs)
        }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        if let sleepObs { workspaceCenter.removeObserver(sleepObs) }
        if let wakeObs { workspaceCenter.removeObserver(wakeObs) }
        pulse?.cancel()
        debounce?.cancel()
        dirSource?.cancel()
        for box in progressBoxes {
            box.observations.forEach { $0.invalidate() }
            box.observations.removeAll()
        }
        if let subscriber {
            Progress.removeSubscriber(subscriber)
        }
    }

    public func clearCompleted() -> [ZhiweiDownloadEntry] {
        let (entries, handler): ([ZhiweiDownloadEntry], (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?) = lock.withLock {
            completedEntries.removeAll()
            return (activeEntries, onChange)
        }
        handler?(entries, nil)
        return entries
    }

    private func scheduleScan() {
        lock.withLock {
            debounceTask?.cancel()
            debounceTask = Task.detached(priority: .utility) { [weak self] in
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled else { return }
                self.scanDirectory(notifyCompletion: true)
            }
        }
    }

    private func scanDirectory(notifyCompletion: Bool) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: downloadsURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey, .isPackageKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let now = Date()
        var currentPartialNames = Set<String>()
        var currentPartialFinalNames = Set<String>()
        var regularFiles: [String: RegularFileSnapshot] = [:]
        var regularFilesByID: [FileIdentity: RegularFileSnapshot] = [:]
        var nextActive: [ZhiweiDownloadEntry] = []
        let (previousPartials, previousKnownRegular, previousKnownFileIDs, previousQuarantineTokens, activeProgressTargetNames, activeEndedProgress, didBaseline) = lock.withLock {
            let validEnded = recentEndedProgress.filter {
                now.timeIntervalSince($0.endedAt) <= Self.recentProgressHandoffWindowSeconds
            }
            let validTokens = knownQuarantineTokens.filter {
                now.timeIntervalSince($0.value) <= Self.quarantineTokenRetentionSeconds
            }
            var inFlightProgressNames = Set<String>()
            for box in activeProgressBoxes.values {
                let rawName = box.observation.fileURL?.lastPathComponent ?? box.observation.fileName
                if !rawName.isEmpty {
                    inFlightProgressNames.insert(rawName)
                    if let partial = ZhiweiDownloadParser.classifyPartialFileName(rawName) {
                        inFlightProgressNames.insert(partial.finalFileName)
                    }
                }
            }
            return (trackedPartials, knownRegularFiles, knownRegularFileIDs, validTokens, inFlightProgressNames, validEnded, hasBaselineScan)
        }
        var updatedPartials: [String: TrackedPartial] = [:]
        var newlyObservedQuarantineTokens: [String: Date] = [:]
        var consumedEndedProgressIDs = Set<String>()

        for url in urls {
            let name = url.lastPathComponent
            if name == ".DS_Store" || name == ".localized" { continue }
            let fileID = Self.fileIdentity(for: url)
            guard let match = ZhiweiDownloadParser.classifyPartialFileName(name) else {
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey, .isPackageKey])
                let snapshot = RegularFileSnapshot(
                    name: name,
                    url: url,
                    fileID: fileID,
                    isDirectory: values?.isDirectory ?? false,
                    isPackage: values?.isPackage ?? false,
                    size: Int64(values?.fileSize ?? 0),
                    modDate: values?.contentModificationDate ?? now
                )
                regularFiles[name] = snapshot
                if let fileID {
                    regularFilesByID[fileID] = snapshot
                }
                continue
            }
            currentPartialNames.insert(name)

            var displayName = match.finalFileName
            var bytesCompleted: Int64 = 0
            var bytesTotal: Int64? = nil

            if match.isSafariBundle {
                let plistURL = url.appendingPathComponent("Info.plist")
                if let plistData = try? Data(contentsOf: plistURL),
                   let parsed = ZhiweiDownloadParser.parseSafariDownloadPlist(data: plistData, fallbackFileName: match.finalFileName) {
                    displayName = parsed.fileName
                    bytesCompleted = parsed.bytesCompleted
                    bytesTotal = parsed.bytesTotal
                }
                if bytesCompleted == 0 {
                    bytesCompleted = Self.safariBundleInnerPayloadBytes(at: url)
                }
            } else {
                let values = try? url.resourceValues(forKeys: [.fileSizeKey])
                bytesCompleted = Int64(values?.fileSize ?? 0)
            }

            currentPartialFinalNames.insert(displayName)
            currentPartialFinalNames.insert(match.finalFileName)

            var rate: Double? = nil
            let lastProgressAt: Date
            if let prev = previousPartials[name] {
                let dt = now.timeIntervalSince(prev.lastSampleAt)
                let delta = bytesCompleted - prev.lastBytes
                if dt >= 0.12 && delta > 0 {
                    rate = Double(delta) / dt
                }
                lastProgressAt = (bytesCompleted != prev.lastBytes) ? now : prev.lastProgressAt
            } else {
                lastProgressAt = now
            }

            updatedPartials[name] = TrackedPartial(
                partialName: name,
                finalFileName: displayName,
                browserLabel: match.browserLabel,
                fileID: fileID,
                lastBytes: bytesCompleted,
                lastSampleAt: now,
                lastProgressAt: lastProgressAt
            )

            nextActive.append(
                ZhiweiDownloadEntry(
                    id: "active:\(name)",
                    fileName: displayName,
                    browserLabel: match.browserLabel,
                    bytesCompleted: bytesCompleted,
                    bytesTotal: bytesTotal,
                    bytesPerSecond: rate,
                    isCompleted: false,
                    targetURL: url,
                    updatedAt: now
                )
            )
        }

        var newlyCompleted: ZhiweiDownloadEntry? = nil
        var newCompletions: [ZhiweiDownloadEntry] = []
        var matchedNames = Set<String>()
        var matchedFileIDs = Set<FileIdentity>()
        let excludedInFlightNames = currentPartialFinalNames.union(activeProgressTargetNames)
        let stableRegularSnapshots = regularFiles.values.filter { !excludedInFlightNames.contains($0.name) }

        if !didBaseline {
            // Seed quarantine dedup tokens only for recently modified items (avoids O(N) xattr reads on old files).
            for item in stableRegularSnapshots where now.timeIntervalSince(item.modDate) <= Self.baselineQuarantineLookbackSeconds {
                if let qInfo = Self.readQuarantineInfo(for: item.url) {
                    newlyObservedQuarantineTokens[qInfo.dedupToken] = now
                }
            }
        } else if notifyCompletion {
            var unmatchedDisappearedPartials: [TrackedPartial] = []

            // Pass 1: Disappearing partial-to-final match — exact inode first (handles Chromium `Unconfirmed *.crdownload`
            // atomic renames even under concurrent downloads), then exact final-name match (Safari `.download` / Firefox `.part`).
            for (partialName, prev) in previousPartials where !currentPartialNames.contains(partialName) {
                let matchedCandidate: RegularFileSnapshot? = {
                    if let prevID = prev.fileID,
                       let byID = regularFilesByID[prevID],
                       !currentPartialFinalNames.contains(byID.name),
                       !matchedNames.contains(byID.name) {
                        return byID
                    }
                    if let byName = regularFiles[prev.finalFileName],
                       !currentPartialFinalNames.contains(byName.name),
                       !matchedNames.contains(byName.name) {
                        return byName
                    }
                    return nil
                }()

                if let candidate = matchedCandidate {
                    let finalSize = max(candidate.size, prev.lastBytes)
                    let completed = ZhiweiDownloadEntry(
                        id: "done:\(candidate.name):\(Int(now.timeIntervalSince1970 * 1000))",
                        fileName: candidate.name,
                        browserLabel: prev.browserLabel,
                        bytesCompleted: finalSize,
                        bytesTotal: finalSize > 0 ? finalSize : nil,
                        bytesPerSecond: nil,
                        isCompleted: true,
                        targetURL: candidate.url,
                        updatedAt: now
                    )
                    matchedNames.insert(candidate.name)
                    if let fid = candidate.fileID {
                        matchedFileIDs.insert(fid)
                    }
                    newCompletions.append(completed)
                    if let qInfo = Self.readQuarantineInfo(for: candidate.url) {
                        newlyObservedQuarantineTokens[qInfo.dedupToken] = now
                    }
                } else {
                    unmatchedDisappearedPartials.append(prev)
                }
            }

            // Pass 2: Newly appeared regular files — requires explicit download provenance so local Finder operations
            // (renaming, creating folders, duplicating, extracting archives, moving/restoring files) stay silent.
            var newRegularCandidates: [RegularFileSnapshot] = []
            for item in stableRegularSnapshots {
                guard !previousKnownRegular.contains(item.name),
                      !matchedNames.contains(item.name) else {
                    continue
                }
                // Same-directory rename preserves inode -> never a new download.
                if let fid = item.fileID, previousKnownFileIDs.contains(fid) {
                    continue
                }
                // Ordinary folders (New Folder, unzipped directories) are never browser downloads; packages (.app) may pass.
                if item.isDirectory && !item.isPackage {
                    continue
                }
                if !item.isDirectory && item.size == 0 {
                    continue
                }
                newRegularCandidates.append(item)
            }
            newRegularCandidates.sort { $0.modDate > $1.modDate }

            var candidateQuarantine: [String: ZhiweiDownloadParser.QuarantineInfo] = [:]
            var batchTokenCounts: [String: Int] = [:]
            for item in newRegularCandidates {
                if let qInfo = Self.readQuarantineInfo(for: item.url) {
                    candidateQuarantine[item.name] = qInfo
                    batchTokenCounts[qInfo.dedupToken, default: 0] += 1
                    newlyObservedQuarantineTokens[qInfo.dedupToken] = now
                }
            }

            let allowPartialFallback = !unmatchedDisappearedPartials.isEmpty
                && newRegularCandidates.count <= unmatchedDisappearedPartials.count
            var partialFallbackCursor = 0

            for item in newRegularCandidates {
                var provenanceBrowser: String? = nil
                var hasProvenance = false

                // Provenance A: Disappeared partial fallback (browser finalized via copy+unlink with new inode).
                if allowPartialFallback && partialFallbackCursor < unmatchedDisappearedPartials.count {
                    provenanceBrowser = unmatchedDisappearedPartials[partialFallbackCursor].browserLabel
                    partialFallbackCursor += 1
                    hasProvenance = true
                }

                // Provenance B: Matching recently ended `.downloading` / `.receiving` NSProgress (e.g. AirDrop / fast Chrome).
                if !hasProvenance,
                   let matchedProgress = activeEndedProgress.first(where: { prog in
                       guard !consumedEndedProgressIDs.contains(prog.id) else { return false }
                       return prog.fileName == item.name
                           || prog.rawFileName == item.name
                           || prog.fileURL?.standardizedFileURL == item.url.standardizedFileURL
                   }) {
                    consumedEndedProgressIDs.insert(matchedProgress.id)
                    let qLabel = candidateQuarantine[item.name].flatMap {
                        ZhiweiDownloadParser.normalizeQuarantineAgentLabel($0.agentName)
                    }
                    provenanceBrowser = matchedProgress.browserLabel ?? qLabel
                    hasProvenance = true
                }

                // Provenance C: Fresh `com.apple.quarantine` xattr with unseen dedup token (catches <50ms instant downloads).
                if !hasProvenance,
                   newRegularCandidates.count <= Self.maxUnbackedQuarantineBurstCount,
                   let qInfo = candidateQuarantine[item.name],
                   ZhiweiDownloadParser.isFreshDownloadQuarantine(
                       qInfo,
                       now: now,
                       maxAgeSeconds: Self.freshQuarantineMaxAgeSeconds
                   ),
                   previousQuarantineTokens[qInfo.dedupToken] == nil,
                   (batchTokenCounts[qInfo.dedupToken] ?? 0) == 1 {
                    provenanceBrowser = ZhiweiDownloadParser.normalizeQuarantineAgentLabel(qInfo.agentName)
                    hasProvenance = true
                }

                guard hasProvenance else { continue }
                let completed = ZhiweiDownloadEntry(
                    id: "done:\(item.name):\(Int(now.timeIntervalSince1970 * 1000))",
                    fileName: item.name,
                    browserLabel: provenanceBrowser,
                    bytesCompleted: item.size,
                    bytesTotal: item.size > 0 ? item.size : nil,
                    bytesPerSecond: nil,
                    isCompleted: true,
                    targetURL: item.url,
                    updatedAt: now
                )
                newCompletions.append(completed)
            }
            newlyCompleted = newCompletions.first
        }

        nextActive.sort { $0.fileName.localizedCaseInsensitiveCompare($1.fileName) == .orderedAscending }
        let stableRegularNames = Set(stableRegularSnapshots.map(\.name)).union(matchedNames)
        let stableRegularFileIDs = Set(stableRegularSnapshots.compactMap(\.fileID)).union(matchedFileIDs)

        let (combined, handler, changed): ([ZhiweiDownloadEntry], (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?, Bool) = lock.withLock {
            let oldCombined = activeEntries + completedEntries
            trackedPartials = updatedPartials
            knownRegularFiles = stableRegularNames
            knownRegularFileIDs = stableRegularFileIDs
            knownQuarantineTokens = knownQuarantineTokens.filter {
                now.timeIntervalSince($0.value) <= Self.quarantineTokenRetentionSeconds
            }
            for (token, seenAt) in newlyObservedQuarantineTokens {
                knownQuarantineTokens[token] = seenAt
            }
            recentEndedProgress.removeAll {
                consumedEndedProgressIDs.contains($0.id)
                    || now.timeIntervalSince($0.endedAt) > Self.recentProgressHandoffWindowSeconds
            }
            hasBaselineScan = true
            fsActiveEntries = nextActive
            let progressObs = activeProgressBoxes.values.map(\.observation)
            activeEntries = ZhiweiDownloadParser.mergeActiveEntries(
                filesystemEntries: fsActiveEntries,
                progressObservations: progressObs,
                downloadsDirectoryURL: downloadsURL,
                now: now
            )
            if !newCompletions.isEmpty {
                let existingNames = Set(newCompletions.map(\.fileName))
                completedEntries.removeAll { existingNames.contains($0.fileName) }
                completedEntries.insert(contentsOf: newCompletions, at: 0)
                if completedEntries.count > 5 {
                    completedEntries = Array(completedEntries.prefix(5))
                }
            }
            let hasProgressingPartial = updatedPartials.values.contains {
                now.timeIntervalSince($0.lastProgressAt) < Self.stalledPartialCutoffSeconds
            }
            if fsActiveEntries.isEmpty || !hasProgressingPartial || isScreenAsleep {
                activePulseTask?.cancel()
                activePulseTask = nil
            } else if activePulseTask == nil && isObserving {
                startActiveDownloadRefreshLocked()
            }
            let all = activeEntries + completedEntries
            return (all, onChange, all != oldCombined || newlyCompleted != nil)
        }

        if changed {
            handler?(combined, newlyCompleted)
        }
    }

    private static func fileIdentity(for url: URL) -> FileIdentity? {
        var st = stat()
        guard Darwin.lstat(url.path, &st) == 0 else { return nil }
        return FileIdentity(dev: st.st_dev, ino: st.st_ino)
    }

    private static func readQuarantineInfo(for url: URL) -> ZhiweiDownloadParser.QuarantineInfo? {
        guard let raw = readExtendedAttributeString(named: quarantineAttributeName, at: url) else {
            return nil
        }
        return ZhiweiDownloadParser.parseQuarantineAttribute(raw)
    }

    private static func readExtendedAttributeString(named name: String, at url: URL, maxLength: Int = 2048) -> String? {
        let path = url.path
        let size = Darwin.getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0, size <= maxLength else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        let readCount = Darwin.getxattr(path, name, &buffer, size, 0, XATTR_NOFOLLOW)
        guard readCount > 0 else { return nil }
        var count = readCount
        while count > 0, buffer[count - 1] == 0 {
            count -= 1
        }
        guard count > 0 else { return nil }
        return String(decoding: buffer[0..<count], as: UTF8.self)
    }

    private static func safariBundleInnerPayloadBytes(at bundleURL: URL) -> Int64 {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: bundleURL,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for child in children where child.lastPathComponent != "Info.plist" {
            let size = (try? child.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(max(0, size))
        }
        return total
    }

    private func startActiveDownloadRefreshLocked() {
        activePulseTask?.cancel()
        activePulseTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(350))
                guard let self, !Task.isCancelled else { break }
                let now = Date()
                let stillActive = self.lock.withLock {
                    self.isObserving
                        && !self.isScreenAsleep
                        && self.trackedPartials.values.contains {
                            now.timeIntervalSince($0.lastProgressAt) < Self.stalledPartialCutoffSeconds
                        }
                }
                guard stillActive else { break }
                self.scanDirectory(notifyCompletion: true)
            }
        }
    }
}
