import AppKit
import CoreAudio
import Darwin
import Foundation

/// Active audio-producing macOS application discovered via macOS 14.2+/26 public CoreAudio Process Object APIs.
/// Uses zero private frameworks (`MediaRemote.framework` forbidden) and zero background polling timers.
public struct CoreAudioActiveSource: Codable, Sendable, Equatable, Hashable {
    public let pid: Int32
    public let bundleID: String
    public let appName: String
    public let appPath: String?
    public let isOutputRunning: Bool

    public init(
        pid: Int32,
        bundleID: String,
        appName: String,
        appPath: String? = nil,
        isOutputRunning: Bool = true
    ) {
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.appPath = appPath
        self.isOutputRunning = isOutputRunning
    }
}

/// Pure, unit-testable path & helper-process attribution helpers for CoreAudio client processes.
public enum CoreAudioProcessResolver {
    private static let ignoredBundleIDs: Set<String> = [
        "com.apple.audio.coreaudiod",
        "com.apple.coreaudiod",
        "com.apple.AirPlayXPCHelper",
        "com.apple.controlcenter",
        "com.apple.systemuiserver",
        "com.apple.notificationcenterui",
        "com.apple.Siri",
        "com.apple.siri.embeddedspeech",
        "com.apple.soundanalysisd",
        "com.apple.VoiceOver",
        "com.apple.loginwindow",
        "com.apple.WindowServer",
        "com.primordialweave.WeavePivot",
        "com.primordialweave.weavepivot"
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

    public static func shouldIgnore(bundleID: String) -> Bool {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        if ignoredBundleIDs.contains(trimmed) { return true }
        if let selfID = Bundle.main.bundleIdentifier, trimmed == selfID {
            return true
        }
        return false
    }

    /// Resolves a CoreAudio process PID + raw bundle ID into a user-facing `CoreAudioActiveSource`.
    public static func resolveSource(pid: pid_t, rawBundleID: String, isOutputRunning: Bool) -> CoreAudioActiveSource? {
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

        guard !shouldIgnore(bundleID: resolvedBundleID) else { return nil }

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
            isOutputRunning: isOutputRunning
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

/// Event-driven public CoreAudio process monitor (macOS 14.2+/26).
/// Watches `kAudioHardwarePropertyProcessObjectList` and `kAudioHardwarePropertyDefaultOutputDevice` on the system object,
/// `kAudioDevicePropertyDeviceIsRunningSomewhere` on the active default output device, and BOTH
/// `kAudioProcessPropertyIsRunning` + `kAudioProcessPropertyIsRunningOutput` on each process object,
/// coalescing rapid audio graph transitions with zero idle polling timers (`MOT-03`, `BKD-12`).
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
    private var lastReportedSources: [CoreAudioActiveSource] = []

    public init() {}

    deinit {
        stop()
    }

    /// Synchronously inspects all macOS audio client processes currently producing audio output.
    public static func activeOutputSources() -> [CoreAudioActiveSource] {
        let processObjects = currentProcessObjectIDs()
        var byBundleID: [String: CoreAudioActiveSource] = [:]
        var orderedBundleIDs: [String] = []

        for objectID in processObjects {
            guard isProcessOutputRunning(objectID) else { continue }
            guard let pid = processPID(objectID) else { continue }
            let rawBundle = processBundleID(objectID) ?? ""
            guard let source = CoreAudioProcessResolver.resolveSource(
                pid: pid,
                rawBundleID: rawBundle,
                isOutputRunning: true
            ) else { continue }

            if byBundleID[source.bundleID] == nil {
                byBundleID[source.bundleID] = source
                orderedBundleIDs.append(source.bundleID)
            }
        }

        return orderedBundleIDs.compactMap { byBundleID[$0] }
    }

    public func start(onChange: @escaping @Sendable ([CoreAudioActiveSource]) -> Void) {
        lock.withLock {
            changeHandler = onChange
            guard !isStarted else { return }
            isStarted = true
        }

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
            pendingTask
        ): (
            AudioObjectPropertyListenerBlock?,
            AudioObjectPropertyListenerBlock?,
            AudioDeviceID,
            AudioObjectPropertyListenerBlock?,
            [AudioObjectID: AudioObjectPropertyListenerBlock],
            [AudioObjectID: AudioObjectPropertyListenerBlock],
            Task<Void, Never>?
        ) = lock.withLock {
            let result = (
                systemListBlock,
                defaultDeviceBlock,
                observedOutputDeviceID,
                outputDeviceRunningBlock,
                processRunningBlocks,
                processOutputRunningBlocks,
                coalesceTask
            )
            systemListBlock = nil
            defaultDeviceBlock = nil
            observedOutputDeviceID = kAudioObjectUnknown
            outputDeviceRunningBlock = nil
            processRunningBlocks = [:]
            processOutputRunningBlocks = [:]
            coalesceTask = nil
            changeHandler = nil
            isStarted = false
            return result
        }

        pendingTask?.cancel()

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
                let handler: (@Sendable ([CoreAudioActiveSource]) -> Void)? = self.lock.withLock {
                    guard self.isStarted else { return nil }
                    if self.lastReportedSources == sources {
                        return nil
                    }
                    self.lastReportedSources = sources
                    return self.changeHandler
                }
                handler?(sources)
            }
        }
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
