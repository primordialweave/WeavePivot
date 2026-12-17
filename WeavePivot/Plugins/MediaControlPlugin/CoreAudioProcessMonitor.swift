import AppKit
import CoreAudio
import Darwin
import Foundation

/// Active audio-producing macOS application discovered via macOS 14.2+/26 public CoreAudio Process Object APIs.
/// Uses public CoreAudio process APIs only (zero private frameworks inside this monitor, zero background polling timers);
/// optional rich track metadata & playback controls live in the isolated on-demand `WeaveMediaRemoteBridge` adapter (`ADR-032`).
public struct CoreAudioActiveSource: Codable, Sendable, Equatable, Hashable {
    public let pid: Int32
    public let bundleID: String
    public let appName: String
    public let appPath: String?
    public let isOutputRunning: Bool
    public let isInputRunning: Bool

    public init(
        pid: Int32,
        bundleID: String,
        appName: String,
        appPath: String? = nil,
        isOutputRunning: Bool = true,
        isInputRunning: Bool = false
    ) {
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.appPath = appPath
        self.isOutputRunning = isOutputRunning
        self.isInputRunning = isInputRunning
    }
}

/// Pure, unit-testable path & helper-process attribution helpers for CoreAudio client processes.
public enum CoreAudioProcessResolver {
    /// System daemons and OS UI feedback processes whose audio output is alert/notification/UI
    /// feedback rather than user media playback. Matched case-insensitively.
    private static let ignoredBundleIDsLowercased: Set<String> = [
        "systemsoundserverd",
        "com.apple.systemsoundserverd",
        "com.apple.audio.systemsoundserverd",
        "com.apple.audio.coreaudiod",
        "com.apple.coreaudiod",
        "coreaudiod",
        "audiomxd",
        "com.apple.audiomxd",
        "com.apple.corespeech",
        "corespeechd",
        "corespeechd_system",
        "com.apple.powerchime",
        "com.apple.airplayxpchelper",
        "airplayxpchelper",
        "com.apple.controlcenter",
        "com.apple.systemuiserver",
        "com.apple.notificationcenterui",
        "com.apple.notificationcenter",
        "com.apple.usernoted",
        "usernoted",
        "com.apple.siri",
        "com.apple.siri.embeddedspeech",
        "com.apple.sirittsd",
        "sirittsd",
        "com.apple.speech.speechsynthesisd",
        "speechsynthesisd",
        "com.apple.soundanalysisd",
        "soundanalysisd",
        "com.apple.accessibility.heard",
        "heard",
        "com.apple.voiceover",
        "com.apple.universalaccessd",
        "com.apple.loginwindow",
        "com.apple.windowserver",
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.spotlight",
        "com.apple.screencaptureui",
        "com.apple.avconferenced",
        "avconferenced",
        "com.apple.callservicesd",
        "callservicesd",
        "com.apple.facetime",
        "com.apple.imagent",
        "com.primordialweave.weavepivot"
    ]

    /// Sealed macOS system locations hosting OS alert/feedback/speech daemons (never user media players;
    /// Apple media apps like Safari, Music, TV, Podcasts, and QuickTime live in `/System/Applications/`).
    private static let ignoredExecutablePrefixes: [String] = [
        "/usr/sbin/",
        "/usr/libexec/",
        "/System/Library/PrivateFrameworks/CoreSpeech.framework/",
        "/System/Library/CoreServices/"
    ]

    private static let ignoredExecutableNamesLowercased: Set<String> = [
        "systemsoundserverd",
        "audiomxd",
        "coreaudiod",
        "corespeechd",
        "corespeechd_system",
        "usernoted",
        "sirittsd",
        "speechsynthesisd",
        "heard",
        "soundanalysisd",
        "avconferenced",
        "callservicesd",
        "airplayxpchelper",
        "imagent",
        "powerchime"
    ]

    /// Dedicated audio/video players whose CoreAudio output always represents intentional media playback
    /// (bypassing the transient notification-sound sustain gate for zero-latency responsiveness).
    private static let dedicatedMediaPlayerBundleIDsLowercased: Set<String> = [
        "com.apple.music",
        "com.spotify.client",
        "com.netease.163music",
        "com.tencent.qqmusicmac",
        "org.videolan.vlc",
        "com.coppertino.vox",
        "com.swinsian.swinsian",
        "com.apple.tv",
        "com.colliderli.iina",
        "com.apple.podcasts",
        "com.apple.quicktimeplayerx",
        "com.firecore.infuse",
        "com.kugou.mac",
        "com.kuwo.mac",
        "com.luna.music",
        "sh.cider.electron",
        "com.ciderapp.cider",
        "com.tidal.desktop",
        "com.qobuz.desktop",
        "tv.plex.plexamp",
        "com.audirvana.audirvana-studio",
        "com.audirvana.audirvana-origin",
        "com.roon.roon",
        "com.elmedia.elmediaplayer",
        "com.cocoable.movist.pro",
        "com.foobar2000.mac"
    ]

    /// Walks helper app paths (e.g. `/Applications/Google Chrome.app/Contents/Frameworks/.../Google Chrome Helper (Renderer).app/...`)
    /// back to the outermost owning `.app` bundle path.
    public static func outermostAppBundlePath(from executableOrBundlePath: String) -> String? {
        guard !executableOrBundlePath.isEmpty else { return nil }
        let parts = executableOrBundlePath.split(separator: "/", omittingEmptySubsequences: false)
        var built = ""
        for part in parts {
            if part.isEmpty { continue }
            built += "/\(part)"
            if part.hasSuffix(".app") {
                return built
            }
        }
        return nil
    }

    /// Maps helper bundle identifiers (such as `com.apple.WebKit.GPU` or `com.google.Chrome.helper`)
    /// to their user-facing host app bundle identifier when no outermost `.app` path resolves it.
    public static func normalizedBundleID(_ rawBundleID: String) -> String {
        let lower = rawBundleID.lowercased()
        if lower.hasPrefix("com.apple.webkit") {
            return "com.apple.Safari"
        }
        if lower.hasPrefix("com.google.chrome.helper") {
            return "com.google.Chrome"
        }
        if lower.hasPrefix("com.citrolabs.ego.helper") {
            return "com.citrolabs.ego.lite"
        }
        if lower.hasPrefix("company.thebrowser.browser.helper") {
            return "company.thebrowser.Browser"
        }
        if lower.hasPrefix("com.microsoft.edgemac.helper") {
            return "com.microsoft.edgemac"
        }
        if lower.hasPrefix("com.brave.browser.helper") {
            return "com.brave.Browser"
        }
        if lower.hasPrefix("com.netease.163music") {
            return "com.netease.163music"
        }
        if lower.hasPrefix("com.tencent.qqmusicmac") {
            return "com.tencent.QQMusicMac"
        }
        return rawBundleID
    }

    public static func shouldIgnore(bundleID: String, executablePath: String? = nil) -> Bool {
        if let execPath = executablePath?.trimmingCharacters(in: .whitespacesAndNewlines), !execPath.isEmpty {
            if ignoredExecutablePrefixes.contains(where: { execPath.hasPrefix($0) }) {
                return true
            }
            let binaryName = URL(fileURLWithPath: execPath).lastPathComponent.lowercased()
            if ignoredExecutableNamesLowercased.contains(binaryName) {
                return true
            }
        }
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let lower = trimmed.lowercased()
        if ignoredBundleIDsLowercased.contains(lower) { return true }
        if let selfID = Bundle.main.bundleIdentifier?.lowercased(), lower == selfID {
            return true
        }
        return false
    }

    public static func isDedicatedMediaPlayer(bundleID: String) -> Bool {
        let normalized = normalizedBundleID(bundleID).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return false }
        return dedicatedMediaPlayerBundleIDsLowercased.contains(normalized)
    }

    /// Duplex input+output streams from non-player apps (Zoom, Teams, Slack huddles, browser meetings)
    /// represent active calls rather than music playback; microphone live status is owned by Zhiwei.
    public static func shouldFilterAsCommunicationCall(_ source: CoreAudioActiveSource) -> Bool {
        source.isInputRunning && !isDedicatedMediaPlayer(bundleID: source.bundleID)
    }

    /// Resolves a CoreAudio process PID + raw bundle ID into a user-facing `CoreAudioActiveSource`.
    public static func resolveSource(
        pid: pid_t,
        rawBundleID: String,
        isOutputRunning: Bool,
        isInputRunning: Bool = false
    ) -> CoreAudioActiveSource? {
        let execPath = executablePath(for: pid)
        var resolvedAppPath = execPath.flatMap { outermostAppBundlePath(from: $0) }
        var resolvedBundleID = normalizedBundleID(rawBundleID)
        var resolvedName: String?

        if let appPath = resolvedAppPath, let bundle = Bundle(path: appPath) {
            if let bid = bundle.bundleIdentifier, !bid.isEmpty {
                resolvedBundleID = bid
            }
            resolvedName = (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
                ?? (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
                ?? (bundle.localizedInfoDictionary?["CFBundleName"] as? String)
                ?? (bundle.infoDictionary?["CFBundleName"] as? String)
        }

        if let runningApp = NSRunningApplication(processIdentifier: pid) {
            if resolvedBundleID.isEmpty, let bid = runningApp.bundleIdentifier {
                resolvedBundleID = normalizedBundleID(bid)
            }
            if resolvedAppPath == nil, let url = runningApp.bundleURL {
                resolvedAppPath = outermostAppBundlePath(from: url.path) ?? url.path
            }
            if resolvedName == nil {
                resolvedName = runningApp.localizedName
            }
        }

        // If a helper PID resolved to a parent bundle ID (e.g. WebKit.GPU -> Safari, CEF/Chrome/ego Helper -> host app),
        // prefer the running parent GUI app's PID & bundle metadata so AX/window queries target the real app, not a windowless helper.
        var resolvedPID = pid
        if !resolvedBundleID.isEmpty {
            let matchingApps = NSRunningApplication.runningApplications(withBundleIdentifier: resolvedBundleID)
            let parent = matchingApps.first(where: { $0.activationPolicy == .regular }) ?? matchingApps.first
            if let parent {
                if parent.processIdentifier > 0 {
                    resolvedPID = parent.processIdentifier
                }
                if resolvedAppPath == nil {
                    resolvedAppPath = parent.bundleURL?.path
                }
                if resolvedName == nil {
                    resolvedName = parent.localizedName
                }
            }
        }

        guard !shouldIgnore(bundleID: resolvedBundleID, executablePath: execPath) else { return nil }

        let fallbackName: String = {
            if let path = resolvedAppPath {
                return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            }
            return resolvedBundleID.split(separator: ".").last.map(String.init) ?? resolvedBundleID
        }()

        let displayName = (resolvedName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? fallbackName

        return CoreAudioActiveSource(
            pid: Int32(resolvedPID),
            bundleID: resolvedBundleID,
            appName: displayName,
            appPath: resolvedAppPath,
            isOutputRunning: isOutputRunning,
            isInputRunning: isInputRunning
        )
    }

    private static func executablePath(for pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        let bufferSize = Int(MAXPATHLEN) * 4
        var buffer = [CChar](repeating: 0, count: bufferSize)
        let length = proc_pidpath(pid, &buffer, UInt32(bufferSize))
        guard length > 0 else { return nil }
        let bytes = buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// Pure, deterministic sustained-output gate for CoreAudio fallback sources.
/// Dedicated media players (Apple Music, Spotify, NetEase, QQ Music, IINA, VLC, etc.) pass
/// immediately (`0s`), while general apps (browsers, IM/chat clients, IDEs) must maintain
/// continuous audio output for `minimumSustainedDuration` (`1.8s` by default — absorbing both
/// short `0.2–1.0s` notification chimes and macOS HAL's `~0.5–0.8s` output tail hold).
public struct CoreAudioPlaybackStabilityFilter: Sendable {
    public static let defaultMinimumSustainedDuration: TimeInterval = 1.8

    public struct Evaluation: Sendable, Equatable {
        public let confirmedSources: [CoreAudioActiveSource]
        /// Seconds remaining until the earliest pending source matures, or `nil` when nothing is pending.
        public let nextCheckDelay: TimeInterval?

        public init(confirmedSources: [CoreAudioActiveSource], nextCheckDelay: TimeInterval?) {
            self.confirmedSources = confirmedSources
            self.nextCheckDelay = nextCheckDelay
        }
    }

    public let minimumSustainedDuration: TimeInterval
    private var firstSeenByBundleID: [String: TimeInterval] = [:]

    public init(minimumSustainedDuration: TimeInterval = defaultMinimumSustainedDuration) {
        self.minimumSustainedDuration = max(0, minimumSustainedDuration)
    }

    public mutating func evaluate(
        rawSources: [CoreAudioActiveSource],
        at now: TimeInterval
    ) -> Evaluation {
        let eligible = rawSources.filter { source in
            source.isOutputRunning
                && !CoreAudioProcessResolver.shouldIgnore(bundleID: source.bundleID)
                && !CoreAudioProcessResolver.shouldFilterAsCommunicationCall(source)
        }

        let activeBundleIDs = Set(eligible.map(\.bundleID))
        firstSeenByBundleID = firstSeenByBundleID.filter { activeBundleIDs.contains($0.key) }

        var confirmed: [CoreAudioActiveSource] = []
        var minRemaining: TimeInterval?

        for source in eligible {
            if CoreAudioProcessResolver.isDedicatedMediaPlayer(bundleID: source.bundleID)
                || minimumSustainedDuration <= 0 {
                confirmed.append(source)
                continue
            }

            let firstSeen = firstSeenByBundleID[source.bundleID] ?? now
            firstSeenByBundleID[source.bundleID] = firstSeen
            let elapsed = max(0, now - firstSeen)
            if elapsed >= minimumSustainedDuration {
                confirmed.append(source)
            } else {
                let remaining = minimumSustainedDuration - elapsed
                minRemaining = minRemaining.map { min($0, remaining) } ?? remaining
            }
        }

        return Evaluation(confirmedSources: confirmed, nextCheckDelay: minRemaining)
    }

    public mutating func reset() {
        firstSeenByBundleID.removeAll()
    }
}

/// Event-driven public CoreAudio process monitor (macOS 14.2+/26).
/// Watches `kAudioHardwarePropertyProcessObjectList` and `kAudioHardwarePropertyDefaultOutputDevice` on the system object,
/// `kAudioDevicePropertyDeviceIsRunningSomewhere` on the active default output device, and BOTH
/// `kAudioProcessPropertyIsRunning` + `kAudioProcessPropertyIsRunningOutput` on each process object,
/// coalescing rapid audio graph transitions and suppressing transient alert/notification chimes
/// with zero idle polling timers (`MOT-03`, `BKD-12`).
public final class CoreAudioProcessMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private let listenerQueue = DispatchQueue(label: "com.primordialweave.media.coreaudio", qos: .utility)

    private var isStarted = false
    private var changeHandler: (@Sendable ([CoreAudioActiveSource]) -> Void)?
    private var systemListBlock: AudioObjectPropertyListenerBlock?
    private var defaultDeviceBlock: AudioObjectPropertyListenerBlock?
    private var observedOutputDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var outputDeviceRunningBlock: AudioObjectPropertyListenerBlock?
    private var processRunningBlocks: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var processOutputRunningBlocks: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var coalesceTask: Task<Void, Never>?
    private var promotionTask: Task<Void, Never>?
    private var stabilityFilter = CoreAudioPlaybackStabilityFilter()
    private var lastReportedSources: [CoreAudioActiveSource] = []

    public init() {}

    deinit {
        stop()
    }

    public var isMonitoring: Bool {
        lock.withLock { isStarted }
    }

    /// Returns the stability-confirmed active output sources currently observed by this monitor.
    public func currentConfirmedOutputSources() -> [CoreAudioActiveSource] {
        lock.withLock { lastReportedSources }
    }

    /// Synchronously inspects all macOS audio client processes currently producing audio output,
    /// excluding OS alert/speech daemons and duplex voice/video communication calls.
    public static func activeOutputSources() -> [CoreAudioActiveSource] {
        let processObjects = currentProcessObjectIDs()
        var inputRunningBundleIDs: Set<String> = []

        for objectID in processObjects {
            guard isProcessInputRunning(objectID) else { continue }
            guard let pid = processPID(objectID) else { continue }
            let rawBundle = processBundleID(objectID) ?? ""
            if let resolved = CoreAudioProcessResolver.resolveSource(
                pid: pid,
                rawBundleID: rawBundle,
                isOutputRunning: false,
                isInputRunning: true
            ) {
                inputRunningBundleIDs.insert(resolved.bundleID)
            }
        }

        var byBundleID: [String: CoreAudioActiveSource] = [:]
        var orderedBundleIDs: [String] = []

        for objectID in processObjects {
            guard isProcessOutputRunning(objectID) else { continue }
            guard let pid = processPID(objectID) else { continue }
            let rawBundle = processBundleID(objectID) ?? ""
            let processHasInput = isProcessInputRunning(objectID)
            guard let candidate = CoreAudioProcessResolver.resolveSource(
                pid: pid,
                rawBundleID: rawBundle,
                isOutputRunning: true,
                isInputRunning: processHasInput
            ) else { continue }

            let mergedInput = candidate.isInputRunning || inputRunningBundleIDs.contains(candidate.bundleID)
            let source = mergedInput == candidate.isInputRunning
                ? candidate
                : CoreAudioActiveSource(
                    pid: candidate.pid,
                    bundleID: candidate.bundleID,
                    appName: candidate.appName,
                    appPath: candidate.appPath,
                    isOutputRunning: candidate.isOutputRunning,
                    isInputRunning: mergedInput
                )

            guard !CoreAudioProcessResolver.shouldFilterAsCommunicationCall(source) else { continue }

            if byBundleID[source.bundleID] == nil {
                byBundleID[source.bundleID] = source
                orderedBundleIDs.append(source.bundleID)
            }
        }

        return orderedBundleIDs.compactMap { byBundleID[$0] }
    }

    public func start(onChange: @escaping @Sendable ([CoreAudioActiveSource]) -> Void) {
        let initialRaw = Self.activeOutputSources()
        let now = ProcessInfo.processInfo.systemUptime
        let shouldStart: Bool = lock.withLock {
            changeHandler = onChange
            guard !isStarted else { return false }
            isStarted = true
            stabilityFilter.reset()
            let eval = stabilityFilter.evaluate(rawSources: initialRaw, at: now)
            lastReportedSources = eval.confirmedSources
            return true
        }
        guard shouldStart else { return }

        var listAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let listBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.handleProcessListChanged()
        }

        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &listAddress,
            listenerQueue,
            listBlock
        )
        if status == noErr {
            lock.withLock { systemListBlock = listBlock }
        }

        var defaultDevAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let devBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshDefaultOutputDeviceListener()
            self?.scheduleCoalescedEmit()
        }
        if AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultDevAddress,
            listenerQueue,
            devBlock
        ) == noErr {
            lock.withLock { defaultDeviceBlock = devBlock }
        }

        refreshDefaultOutputDeviceListener()
        refreshProcessListeners()
        scheduleCoalescedEmit()
    }

    public func stop() {
        let (
            sysBlock,
            defDevBlock,
            outDevID,
            outDevBlock,
            runningBlocks,
            outputBlocks,
            pendingTask,
            pendingPromotionTask
        ): (
            AudioObjectPropertyListenerBlock?,
            AudioObjectPropertyListenerBlock?,
            AudioDeviceID,
            AudioObjectPropertyListenerBlock?,
            [AudioObjectID: AudioObjectPropertyListenerBlock],
            [AudioObjectID: AudioObjectPropertyListenerBlock],
            Task<Void, Never>?,
            Task<Void, Never>?
        ) = lock.withLock {
            let result = (
                systemListBlock,
                defaultDeviceBlock,
                observedOutputDeviceID,
                outputDeviceRunningBlock,
                processRunningBlocks,
                processOutputRunningBlocks,
                coalesceTask,
                promotionTask
            )
            systemListBlock = nil
            defaultDeviceBlock = nil
            observedOutputDeviceID = kAudioObjectUnknown
            outputDeviceRunningBlock = nil
            processRunningBlocks = [:]
            processOutputRunningBlocks = [:]
            coalesceTask = nil
            promotionTask = nil
            stabilityFilter.reset()
            lastReportedSources = []
            changeHandler = nil
            isStarted = false
            return result
        }

        pendingTask?.cancel()
        pendingPromotionTask?.cancel()

        if let sysBlock {
            var listAddress = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &listAddress,
                listenerQueue,
                sysBlock
            )
        }

        if let defDevBlock {
            var defaultDevAddress = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &defaultDevAddress,
                listenerQueue,
                defDevBlock
            )
        }

        if outDevID != kAudioObjectUnknown, let outDevBlock {
            var devRunAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(outDevID, &devRunAddress, listenerQueue, outDevBlock)
        }

        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunning,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        for (objectID, block) in runningBlocks {
            AudioObjectRemovePropertyListenerBlock(objectID, &runningAddress, listenerQueue, block)
        }

        var outputAddress = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        for (objectID, block) in outputBlocks {
            AudioObjectRemovePropertyListenerBlock(objectID, &outputAddress, listenerQueue, block)
        }
    }

    private func handleProcessListChanged() {
        refreshProcessListeners()
        scheduleCoalescedEmit()
    }

    private func refreshDefaultOutputDeviceListener() {
        let nextDeviceID = Self.defaultOutputDeviceID()
        let previous: (AudioDeviceID, AudioObjectPropertyListenerBlock?)? = lock.withLock {
            guard isStarted else { return nil }
            guard observedOutputDeviceID != nextDeviceID else { return nil }
            let old = (observedOutputDeviceID, outputDeviceRunningBlock)
            observedOutputDeviceID = kAudioObjectUnknown
            outputDeviceRunningBlock = nil
            return old
        }

        var devRunAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if let (oldID, oldBlock) = previous, oldID != kAudioObjectUnknown, let oldBlock {
            AudioObjectRemovePropertyListenerBlock(oldID, &devRunAddress, listenerQueue, oldBlock)
        }

        guard nextDeviceID != kAudioObjectUnknown else { return }
        let needsInstall = lock.withLock { isStarted && observedOutputDeviceID != nextDeviceID }
        guard needsInstall else { return }

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshProcessListeners()
            self?.scheduleCoalescedEmit()
        }
        if AudioObjectAddPropertyListenerBlock(nextDeviceID, &devRunAddress, listenerQueue, block) == noErr {
            let installed = lock.withLock { () -> Bool in
                guard isStarted else { return false }
                observedOutputDeviceID = nextDeviceID
                outputDeviceRunningBlock = block
                return true
            }
            if !installed {
                AudioObjectRemovePropertyListenerBlock(nextDeviceID, &devRunAddress, listenerQueue, block)
            }
        }
    }

    private func refreshProcessListeners() {
        let activeIDs = Set(Self.currentProcessObjectIDs())
        let (trackedRunning, trackedOutput): (Set<AudioObjectID>, Set<AudioObjectID>) = lock.withLock {
            guard isStarted else { return ([], []) }
            return (Set(processRunningBlocks.keys), Set(processOutputRunningBlocks.keys))
        }

        let removedRunning = trackedRunning.subtracting(activeIDs)
        let addedRunning = activeIDs.subtracting(trackedRunning)
        let removedOutput = trackedOutput.subtracting(activeIDs)
        let addedOutput = activeIDs.subtracting(trackedOutput)

        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunning,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var outputAddress = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        for objectID in removedRunning {
            if let oldBlock = lock.withLock({ processRunningBlocks.removeValue(forKey: objectID) }) {
                AudioObjectRemovePropertyListenerBlock(objectID, &runningAddress, listenerQueue, oldBlock)
            }
        }
        for objectID in removedOutput {
            if let oldBlock = lock.withLock({ processOutputRunningBlocks.removeValue(forKey: objectID) }) {
                AudioObjectRemovePropertyListenerBlock(objectID, &outputAddress, listenerQueue, oldBlock)
            }
        }

        for objectID in addedRunning {
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.scheduleCoalescedEmit()
            }
            if AudioObjectAddPropertyListenerBlock(objectID, &runningAddress, listenerQueue, block) == noErr {
                let stored = lock.withLock { () -> Bool in
                    guard isStarted else { return false }
                    processRunningBlocks[objectID] = block
                    return true
                }
                if !stored {
                    AudioObjectRemovePropertyListenerBlock(objectID, &runningAddress, listenerQueue, block)
                }
            }
        }

        for objectID in addedOutput {
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.scheduleCoalescedEmit()
            }
            if AudioObjectAddPropertyListenerBlock(objectID, &outputAddress, listenerQueue, block) == noErr {
                let stored = lock.withLock { () -> Bool in
                    guard isStarted else { return false }
                    processOutputRunningBlocks[objectID] = block
                    return true
                }
                if !stored {
                    AudioObjectRemovePropertyListenerBlock(objectID, &outputAddress, listenerQueue, block)
                }
            }
        }
    }

    private func scheduleCoalescedEmit() {
        lock.withLock {
            guard isStarted else { return }
            coalesceTask?.cancel()
            promotionTask?.cancel()
            promotionTask = nil
            coalesceTask = Task.detached(priority: .utility) { [weak self] in
                try? await Task.sleep(for: .milliseconds(65))
                guard !Task.isCancelled, let self else { return }
                var sources = Self.activeOutputSources()
                // Chromium/CEF players (NetEase, Chrome, ego lite) can wake the output device a beat
                // before `kAudioProcessPropertyIsRunningOutput` flips to 1; perform one bounded follow-up read.
                if sources.isEmpty && Self.isDefaultOutputDeviceRunningSomewhere() {
                    try? await Task.sleep(for: .milliseconds(260))
                    guard !Task.isCancelled else { return }
                    self.refreshProcessListeners()
                    sources = Self.activeOutputSources()
                }
                self.applyEvaluatedRawSources(sources)
            }
        }
    }

    private func applyEvaluatedRawSources(_ rawSources: [CoreAudioActiveSource]) {
        let now = ProcessInfo.processInfo.systemUptime
        let outcome: (handler: (@Sendable ([CoreAudioActiveSource]) -> Void)?, confirmed: [CoreAudioActiveSource]) = lock.withLock {
            guard isStarted else { return (nil, []) }
            let evaluation = stabilityFilter.evaluate(rawSources: rawSources, at: now)
            promotionTask?.cancel()
            promotionTask = nil

            if let delay = evaluation.nextCheckDelay {
                let waitMilliseconds = max(60, Int64((delay * 1000.0).rounded(.up)) + 40)
                promotionTask = Task.detached(priority: .utility) { [weak self] in
                    try? await Task.sleep(for: .milliseconds(waitMilliseconds))
                    guard !Task.isCancelled, let self else { return }
                    let refreshed = Self.activeOutputSources()
                    self.applyEvaluatedRawSources(refreshed)
                }
            }

            if lastReportedSources == evaluation.confirmedSources {
                return (nil, evaluation.confirmedSources)
            }
            lastReportedSources = evaluation.confirmedSources
            return (changeHandler, evaluation.confirmedSources)
        }
        outcome.handler?(outcome.confirmed)
    }

    // MARK: - CoreAudio Property Queries

    private static func defaultOutputDeviceID() -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID: AudioDeviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        ) == noErr else {
            return kAudioObjectUnknown
        }
        return deviceID
    }

    private static func isDefaultOutputDeviceRunningSomewhere() -> Bool {
        let deviceID = defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return false }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &running) == noErr else {
            return false
        }
        return running != 0
    }

    private static func currentProcessObjectIDs() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        ) == noErr, dataSize > 0 else {
            return []
        }

        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize,
            &ids
        ) == noErr else {
            return []
        }
        return ids
    }

    private static func isProcessOutputRunning(_ objectID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr else {
            return false
        }
        return value != 0
    }

    private static func isProcessInputRunning(_ objectID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr else {
            return false
        }
        return value != 0
    }

    private static func processPID(_ objectID: AudioObjectID) -> pid_t? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &pid) == noErr, pid > 0 else {
            return nil
        }
        return pid
    }

    private static func processBundleID(_ objectID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfString: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &cfString) == noErr,
              let resolved = cfString?.takeRetainedValue() as String? else {
            return nil
        }
        return resolved
    }
}

/// Public HID system media key poster (`NX_KEYTYPE_PLAY/NEXT/PREVIOUS`) used as universal public-API
/// transport fallback (`ADR-032`) when neither AppleScript nor the isolated MediaRemote bridge is available.
public enum UniversalMediaKeyPoster {
    public enum Key: Int32, Sendable {
        case playPause = 16  // NX_KEYTYPE_PLAY
        case next = 17       // NX_KEYTYPE_NEXT
        case previous = 18   // NX_KEYTYPE_PREVIOUS
    }

    @discardableResult
    public static func post(_ key: Key) -> Bool {
        let downPosted = postKeyEvent(keyCode: key.rawValue, isDown: true)
        let upPosted = postKeyEvent(keyCode: key.rawValue, isDown: false)
        return downPosted && upPosted
    }

    private static func postKeyEvent(keyCode: Int32, isDown: Bool) -> Bool {
        let stateFlag = isDown ? 0x0A : 0x0B
        let modifierFlags = NSEvent.ModifierFlags(rawValue: UInt(stateFlag << 8))
        let data1 = (Int(keyCode) << 16) | (stateFlag << 8)
        guard let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: modifierFlags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        ), let cgEvent = event.cgEvent else {
            return false
        }
        cgEvent.post(tap: .cghidEventTap)
        return true
    }
}
