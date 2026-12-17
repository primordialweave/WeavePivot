import AppKit
import Carbon
import CoreGraphics
import Darwin
import DiskArbitration
import Foundation
import WeavePluginKit

// MARK: - Phase 2 Completion Provider Protocols (Zero-Side-Effect Testability)

public protocol ZhiweiInputProviding: Sendable {
    func currentSnapshot() -> ZhiweiInputSnapshot
    func startObserving(onChange: @escaping @Sendable (ZhiweiInputSnapshot) -> Void)
    func stopObserving()
}

public protocol ZhiweiExternalVolumeProviding: Sendable {
    func currentVolumes() -> [ZhiweiExternalVolumeEntry]
    func startObserving(onChange: @escaping @Sendable ([ZhiweiExternalVolumeEntry]) -> Void)
    func stopObserving()
}

public protocol ZhiweiAgentHookProviding: Sendable {
    var hooksDirectoryPath: String { get }
    var isSocketListening: Bool { get }
    func currentEntries() -> [ZhiweiAgentHookEntry]
    func startObserving(onChange: @escaping @Sendable ([ZhiweiAgentHookEntry]) -> Void)
    func startObserving(
        acceptsApprovals: Bool,
        onSnapshotChange: @escaping @Sendable ([ZhiweiAgentHookEntry]) -> Void,
        onEvent: @escaping @Sendable (ZhiweiAgentHookEvent) -> Void,
        onApprovalCancelled: @escaping @Sendable (String) -> Void,
        onFrontmostAppActivated: @escaping @Sendable (String?) -> Void
    )
    func stopObserving()
    func clearAllEntries() -> [ZhiweiAgentHookEntry]
    @discardableResult
    func respondToApproval(requestID: String, decision: ZhiweiAgentApprovalDecision) -> Bool
    func hookInstallStatus() -> ZhiweiAgentHookInstallStatus
    @discardableResult
    func installHook(target: ZhiweiAgentHookTarget, includeInlineApproval: Bool) throws -> ZhiweiAgentHookInstallStatus
    @discardableResult
    func uninstallHook(target: ZhiweiAgentHookTarget) throws -> ZhiweiAgentHookInstallStatus
}

public extension ZhiweiAgentHookProviding {
    var isSocketListening: Bool { false }

    func startObserving(
        acceptsApprovals: Bool,
        onSnapshotChange: @escaping @Sendable ([ZhiweiAgentHookEntry]) -> Void,
        onEvent: @escaping @Sendable (ZhiweiAgentHookEvent) -> Void,
        onApprovalCancelled: @escaping @Sendable (String) -> Void,
        onFrontmostAppActivated: @escaping @Sendable (String?) -> Void
    ) {
        _ = (acceptsApprovals, onEvent, onApprovalCancelled, onFrontmostAppActivated)
        startObserving(onChange: onSnapshotChange)
    }

    @discardableResult
    func respondToApproval(requestID: String, decision: ZhiweiAgentApprovalDecision) -> Bool {
        _ = (requestID, decision)
        return false
    }

    func hookInstallStatus() -> ZhiweiAgentHookInstallStatus {
        ZhiweiAgentHookInstallStatus(bridgeScriptPath: hooksDirectoryPath)
    }

    @discardableResult
    func installHook(target: ZhiweiAgentHookTarget, includeInlineApproval: Bool) throws -> ZhiweiAgentHookInstallStatus {
        _ = (target, includeInlineApproval)
        return hookInstallStatus()
    }

    @discardableResult
    func uninstallHook(target: ZhiweiAgentHookTarget) throws -> ZhiweiAgentHookInstallStatus {
        _ = target
        return hookInstallStatus()
    }
}

public protocol ZhiweiScreenShareProviding: Sendable {
    func currentSnapshot() -> ZhiweiScreenShareSnapshot
    func startObserving(onChange: @escaping @Sendable (ZhiweiScreenShareSnapshot) -> Void)
    func stopObserving()
}

// MARK: - 8. Live Public Input Source (Carbon TIS) & Caps Lock Provider (Zero TCC, 0% Idle CPU)

public final class LiveInputAndCapsLockProvider: @unchecked Sendable, ZhiweiInputProviding {
    private let lock = NSLock()
    private var observationGeneration: UInt64 = 0
    private var tisObserver: NSObjectProtocol?
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var latestSnapshot = ZhiweiInputSnapshot()
    private var onChange: (@Sendable (ZhiweiInputSnapshot) -> Void)?

    public init() {}

    deinit {
        stopObserving()
    }

    public func currentSnapshot() -> ZhiweiInputSnapshot {
        let caps = Self.currentCapsLockState()
        let (sourceID, name) = Self.readInputSourceOnCurrentThreadIfMain()
        let snap = ZhiweiInputSnapshot(sourceID: sourceID, localizedName: name, isCapsLockOn: caps)
        lock.withLock {
            if !sourceID.isEmpty {
                latestSnapshot = snap
            }
        }
        return lock.withLock { latestSnapshot }
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiInputSnapshot) -> Void) {
        stopObserving()
        let generation: UInt64 = lock.withLock {
            self.observationGeneration &+= 1
            self.onChange = onChange
            return self.observationGeneration
        }

        let observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshFromMainThread()
        }

        let keepObserver: Bool = lock.withLock {
            guard self.observationGeneration == generation else { return false }
            self.tisObserver = observer
            return true
        }
        if !keepObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let stillActive = self.lock.withLock { self.observationGeneration == generation }
            guard stillActive else { return }

            let globalMon = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.handleFlagsChanged(event.modifierFlags.contains(.capsLock))
            }
            let localMon = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.handleFlagsChanged(event.modifierFlags.contains(.capsLock))
                return event
            }
            let keep: Bool = self.lock.withLock {
                guard self.observationGeneration == generation else { return false }
                self.globalFlagsMonitor = globalMon
                self.localFlagsMonitor = localMon
                return true
            }
            if !keep {
                if let globalMon { NSEvent.removeMonitor(globalMon) }
                if let localMon { NSEvent.removeMonitor(localMon) }
            } else {
                self.refreshFromMainThread(emitToHandler: false)
            }
        }
    }

    private struct MonitorTokenBox: @unchecked Sendable {
        let globalMonitor: Any?
        let localMonitor: Any?
    }

    public func stopObserving() {
        let (observer, globalMon, localMon): (NSObjectProtocol?, Any?, Any?) = lock.withLock {
            observationGeneration &+= 1
            let o = tisObserver
            let g = globalFlagsMonitor
            let l = localFlagsMonitor
            tisObserver = nil
            globalFlagsMonitor = nil
            localFlagsMonitor = nil
            onChange = nil
            return (o, g, l)
        }
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        guard globalMon != nil || localMon != nil else { return }
        if Thread.isMainThread {
            if let globalMon { NSEvent.removeMonitor(globalMon) }
            if let localMon { NSEvent.removeMonitor(localMon) }
        } else {
            let box = MonitorTokenBox(globalMonitor: globalMon, localMonitor: localMon)
            DispatchQueue.main.async {
                if let globalMon = box.globalMonitor { NSEvent.removeMonitor(globalMon) }
                if let localMon = box.localMonitor { NSEvent.removeMonitor(localMon) }
            }
        }
    }

    private func refreshFromMainThread(emitToHandler: Bool = true) {
        let (sourceID, name) = Self.readInputSourceOnCurrentThreadIfMain()
        guard !sourceID.isEmpty else { return }
        let caps = Self.currentCapsLockState()
        let next = ZhiweiInputSnapshot(sourceID: sourceID, localizedName: name, isCapsLockOn: caps)
        let handler: (@Sendable (ZhiweiInputSnapshot) -> Void)? = lock.withLock {
            let changed = latestSnapshot != next
            latestSnapshot = next
            return (emitToHandler && changed) ? onChange : nil
        }
        handler?(next)
    }

    private func handleFlagsChanged(_ capsOn: Bool) {
        let (next, handler): (ZhiweiInputSnapshot?, (@Sendable (ZhiweiInputSnapshot) -> Void)?) = lock.withLock {
            guard latestSnapshot.isCapsLockOn != capsOn else { return (nil, nil) }
            let updated = ZhiweiInputSnapshot(
                sourceID: latestSnapshot.sourceID,
                localizedName: latestSnapshot.localizedName,
                shortBadge: latestSnapshot.shortBadge,
                isCapsLockOn: capsOn
            )
            latestSnapshot = updated
            return (updated, onChange)
        }
        if let next {
            handler?(next)
        }
    }

    private static func currentCapsLockState() -> Bool {
        CGEventSource.flagsState(.hidSystemState).contains(.maskAlphaShift)
    }

    private static func readInputSourceOnCurrentThreadIfMain() -> (String, String) {
        guard Thread.isMainThread,
              let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return ("", "")
        }
        let idStr: String = if let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) {
            Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
        } else {
            ""
        }
        let nameStr: String = if let raw = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) {
            Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
        } else {
            ""
        }
        return (idStr, nameStr)
    }
}

// MARK: - 9. Live Public DiskArbitration External Volume Provider (Zero TCC, 0% Idle CPU)

public final class LiveDiskArbitrationVolumeProvider: @unchecked Sendable, ZhiweiExternalVolumeProviding {
    private final class CallbackBox: @unchecked Sendable {
        private let lock = NSLock()
        private weak var target: LiveDiskArbitrationVolumeProvider?

        init(_ target: LiveDiskArbitrationVolumeProvider) {
            self.target = target
        }

        func currentTarget() -> LiveDiskArbitrationVolumeProvider? {
            lock.withLock { target }
        }

        func invalidate() {
            lock.withLock { target = nil }
        }
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.diskarb", qos: .utility)
    private var session: DASession?
    private var callbackBox: CallbackBox?
    private var onChange: (@Sendable ([ZhiweiExternalVolumeEntry]) -> Void)?

    public init() {}

    deinit {
        stopObserving()
    }

    public func currentVolumes() -> [ZhiweiExternalVolumeEntry] {
        Self.scanExternalVolumes()
    }

    public func startObserving(onChange: @escaping @Sendable ([ZhiweiExternalVolumeEntry]) -> Void) {
        stopObserving()
        guard let daSession = DASessionCreate(kCFAllocatorDefault) else {
            lock.withLock { self.onChange = onChange }
            return
        }
        let box = CallbackBox(self)
        let context = Unmanaged.passUnretained(box).toOpaque()
        lock.withLock {
            self.onChange = onChange
            self.session = daSession
            self.callbackBox = box
        }
        DASessionSetDispatchQueue(daSession, queue)
        DARegisterDiskAppearedCallback(daSession, nil, Self.diskCallback, context)
        DARegisterDiskDisappearedCallback(daSession, nil, Self.diskCallback, context)
        DARegisterDiskDescriptionChangedCallback(daSession, nil, nil, Self.diskDescChangedCallback, context)
    }

    public func stopObserving() {
        let (existing, existingBox): (DASession?, CallbackBox?) = lock.withLock {
            let s = session
            let b = callbackBox
            session = nil
            callbackBox = nil
            onChange = nil
            return (s, b)
        }
        existingBox?.invalidate()
        if let existing, let existingBox {
            let context = Unmanaged.passUnretained(existingBox).toOpaque()
            DAUnregisterCallback(existing, unsafeBitCast(Self.diskCallback, to: UnsafeMutableRawPointer.self), context)
            DAUnregisterCallback(existing, unsafeBitCast(Self.diskDescChangedCallback, to: UnsafeMutableRawPointer.self), context)
            DASessionSetDispatchQueue(existing, nil)
        } else if let existing {
            DASessionSetDispatchQueue(existing, nil)
        }
        if let existingBox {
            // Keep `existingBox` alive until any already-enqueued DiskArbitration callback on serial `queue` drains.
            queue.async { _ = existingBox }
        }
    }

    private static let diskCallback: DADiskAppearedCallback = { _, context in
        guard let context else { return }
        let box = Unmanaged<CallbackBox>.fromOpaque(context).takeUnretainedValue()
        box.currentTarget()?.emitCurrent()
    }

    private static let diskDescChangedCallback: DADiskDescriptionChangedCallback = { _, _, context in
        guard let context else { return }
        let box = Unmanaged<CallbackBox>.fromOpaque(context).takeUnretainedValue()
        box.currentTarget()?.emitCurrent()
    }

    private func emitCurrent() {
        let handler = lock.withLock { onChange }
        guard let handler else { return }
        handler(Self.scanExternalVolumes())
    }

    private static func scanExternalVolumes() -> [ZhiweiExternalVolumeEntry] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsInternalKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey,
            .volumeIsLocalKey,
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }
        var results: [ZhiweiExternalVolumeEntry] = []
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let path = url.standardizedFileURL.path
            let isInternal = values.volumeIsInternal
            let isRemovable = values.volumeIsRemovable ?? false
            let isEjectable = values.volumeIsEjectable ?? false
            let isNetwork = !(values.volumeIsLocal ?? true)
            guard ZhiweiExternalVolumeClassifier.isEligibleExternalVolume(
                mountPath: path,
                isInternal: isInternal,
                isRemovable: isRemovable,
                isEjectable: isEjectable,
                isNetwork: isNetwork
            ) else {
                continue
            }
            let name = (values.volumeName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? url.lastPathComponent
            results.append(
                ZhiweiExternalVolumeEntry(
                    id: path,
                    name: name,
                    mountURL: url.standardizedFileURL,
                    isEjectable: isEjectable || isRemovable
                )
            )
        }
        return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

// MARK: - 10. Live Local AI Coding Agent Hook Provider (AF_UNIX Socket + O_EVTONLY Atomic Drop, Zero Network Ports, 0% Idle CPU)

public final class LiveAgentHookProvider: @unchecked Sendable, ZhiweiAgentHookProviding {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.agenthooks", qos: .utility)
    private let directoryURL: URL
    private let installer: ZhiweiAgentHookInstaller
    private let socketServer: ZhiweiAgentUnixSocketServer
    private var fd: Int32 = -1
    private var source: DispatchSourceFileSystemObject?
    private var pendingDebounce: DispatchWorkItem?
    private var appActivateObserver: NSObjectProtocol?
    private var onChange: (@Sendable ([ZhiweiAgentHookEntry]) -> Void)?
    private var onEvent: (@Sendable (ZhiweiAgentHookEvent) -> Void)?
    private var onApprovalCancelled: (@Sendable (String) -> Void)?
    private var onFrontmostAppActivated: (@Sendable (String?) -> Void)?

    public var hooksDirectoryPath: String { directoryURL.path }

    public var isSocketListening: Bool { socketServer.isListening }

    public init(
        directoryURL: URL? = nil,
        claudeSettingsURL: URL? = nil,
        codexConfigURL: URL? = nil,
        socketPathOverride: String? = nil
    ) {
        let resolvedDir: URL
        if let directoryURL {
            resolvedDir = directoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            resolvedDir = appSupport
                .appendingPathComponent("WeavePivot", isDirectory: true)
                .appendingPathComponent("agent-hooks", isDirectory: true)
        }
        self.directoryURL = resolvedDir
        self.installer = ZhiweiAgentHookInstaller(
            hooksDirectoryURL: resolvedDir,
            claudeSettingsURL: claudeSettingsURL,
            codexConfigURL: codexConfigURL
        )
        self.socketServer = ZhiweiAgentUnixSocketServer(
            hooksDirectoryURL: resolvedDir,
            socketPathOverride: socketPathOverride
        )
    }

    deinit {
        stopObserving()
    }

    public func currentEntries() -> [ZhiweiAgentHookEntry] {
        Self.scanDirectory(directoryURL)
    }

    public func startObserving(onChange: @escaping @Sendable ([ZhiweiAgentHookEntry]) -> Void) {
        startObserving(
            acceptsApprovals: true,
            onSnapshotChange: onChange,
            onEvent: { _ in },
            onApprovalCancelled: { _ in },
            onFrontmostAppActivated: { _ in }
        )
    }

    public func startObserving(
        acceptsApprovals: Bool,
        onSnapshotChange: @escaping @Sendable ([ZhiweiAgentHookEntry]) -> Void,
        onEvent: @escaping @Sendable (ZhiweiAgentHookEvent) -> Void,
        onApprovalCancelled: @escaping @Sendable (String) -> Void,
        onFrontmostAppActivated: @escaping @Sendable (String?) -> Void
    ) {
        stopObserving()
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        lock.withLock {
            self.onChange = onSnapshotChange
            self.onEvent = onEvent
            self.onApprovalCancelled = onApprovalCancelled
            self.onFrontmostAppActivated = onFrontmostAppActivated
        }

        // The local notification channel remains active when inline decisions are off.
        _ = socketServer.start(
            acceptsApprovals: acceptsApprovals,
            onEvent: { [weak self] event in
                let cb = self?.lock.withLock { self?.onEvent }
                cb?(event)
            },
            onApprovalCancelled: { [weak self] reqID in
                let cb = self?.lock.withLock { self?.onApprovalCancelled }
                cb?(reqID)
            }
        )

        let activateObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            let cb = self?.lock.withLock { self?.onFrontmostAppActivated }
            cb?(bundleID)
        }
        lock.withLock {
            self.appActivateObserver = activateObs
        }

        let rawFD = open(directoryURL.path, O_EVTONLY)
        guard rawFD >= 0 else {
            return
        }
        let fsSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: rawFD,
            eventMask: [.write, .rename, .delete, .extend, .attrib],
            queue: queue
        )
        fsSource.setEventHandler { [weak self] in
            self?.scheduleScan()
        }
        fsSource.setCancelHandler {
            close(rawFD)
        }
        lock.withLock {
            self.fd = rawFD
            self.source = fsSource
        }
        fsSource.resume()
    }

    public func stopObserving() {
        socketServer.stop()
        let (existingSource, debounce, activateObs): (DispatchSourceFileSystemObject?, DispatchWorkItem?, NSObjectProtocol?) = lock.withLock {
            let s = source
            let d = pendingDebounce
            let obs = appActivateObserver
            source = nil
            pendingDebounce = nil
            appActivateObserver = nil
            fd = -1
            onChange = nil
            onEvent = nil
            onApprovalCancelled = nil
            onFrontmostAppActivated = nil
            return (s, d, obs)
        }
        if let activateObs {
            NSWorkspace.shared.notificationCenter.removeObserver(activateObs)
        }
        debounce?.cancel()
        existingSource?.cancel()
    }

    public func clearAllEntries() -> [ZhiweiAgentHookEntry] {
        if let files = try? FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil) {
            for file in files
                where file.pathExtension.lowercased() == "json"
                && file.lastPathComponent != ZhiweiAgentHookInstaller.codexPreviousNotifyFileName
            {
                try? FileManager.default.removeItem(at: file)
            }
        }
        let handler = lock.withLock { onChange }
        handler?([])
        return []
    }

    @discardableResult
    public func respondToApproval(requestID: String, decision: ZhiweiAgentApprovalDecision) -> Bool {
        socketServer.respondToApproval(requestID: requestID, decision: decision)
    }

    public func hookInstallStatus() -> ZhiweiAgentHookInstallStatus {
        installer.currentStatus()
    }

    @discardableResult
    public func installHook(target: ZhiweiAgentHookTarget, includeInlineApproval: Bool) throws -> ZhiweiAgentHookInstallStatus {
        switch target {
        case .claudeCode:
            try installer.installClaudeCode(includeInlineApproval: includeInlineApproval)
        case .codexCLI:
            try installer.installCodexCLI()
        }
        return installer.currentStatus()
    }

    @discardableResult
    public func uninstallHook(target: ZhiweiAgentHookTarget) throws -> ZhiweiAgentHookInstallStatus {
        switch target {
        case .claudeCode:
            try installer.uninstallClaudeCode()
        case .codexCLI:
            try installer.uninstallCodexCLI()
        }
        return installer.currentStatus()
    }

    private func scheduleScan() {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let entries = Self.scanDirectory(self.directoryURL)
            let handler = self.lock.withLock { self.onChange }
            handler?(entries)
        }
        lock.withLock {
            pendingDebounce?.cancel()
            pendingDebounce = work
        }
        queue.asyncAfter(deadline: .now() + .milliseconds(80), execute: work)
    }

    private static func scanDirectory(_ directoryURL: URL) -> [ZhiweiAgentHookEntry] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey, .fileSizeKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let now = Date()
        var parsed: [ZhiweiAgentHookEntry] = []
        for url in urls
            where url.pathExtension.lowercased() == "json"
            && url.lastPathComponent != ZhiweiAgentHookInstaller.codexPreviousNotifyFileName
        {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  let size = values.fileSize,
                  size > 0, size <= 131_072,
                  let data = try? Data(contentsOf: url) else {
                continue
            }
            let modified = values.contentModificationDate ?? now
            if let entry = ZhiweiAgentHookParser.parse(
                data: data,
                fileName: url.lastPathComponent,
                modifiedAt: modified,
                now: now
            ) {
                parsed.append(entry)
            }
        }
        return parsed.sorted { $0.updatedAt > $1.updatedAt }
    }
}

// MARK: - 11. Live Public Screen-Sharing / Mirroring Provider (Zero Screen-Recording TCC, 0% Idle CPU)

public final class LiveScreenShareProvider: @unchecked Sendable, ZhiweiScreenShareProviding {
    private final class CallbackBox: @unchecked Sendable {
        private let lock = NSLock()
        private weak var target: LiveScreenShareProvider?

        init(_ target: LiveScreenShareProvider) {
            self.target = target
        }

        func currentTarget() -> LiveScreenShareProvider? {
            lock.withLock { target }
        }

        func invalidate() {
            lock.withLock { target = nil }
        }
    }

    private static let sharingBundleIDs: Set<String> = [
        "com.apple.ScreenSharingAgent",
        "com.apple.screensharing.agent",
        "com.apple.RemoteDesktopAgent",
    ]

    private let lock = NSLock()
    private var callbackBox: CallbackBox?
    private var launchObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?
    private var onChange: (@Sendable (ZhiweiScreenShareSnapshot) -> Void)?

    public init() {}

    deinit {
        stopObserving()
    }

    public func currentSnapshot() -> ZhiweiScreenShareSnapshot {
        Self.readSnapshot()
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiScreenShareSnapshot) -> Void) {
        stopObserving()
        let box = CallbackBox(self)
        let context = Unmanaged.passUnretained(box).toOpaque()
        let cgStatus = CGDisplayRegisterReconfigurationCallback(Self.displayReconfigCallback, context)
        let center = NSWorkspace.shared.notificationCenter
        let launchObs = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil) { [weak self] _ in
            self?.emitCurrent()
        }
        let termObs = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: nil) { [weak self] _ in
            self?.emitCurrent()
        }
        lock.withLock {
            self.onChange = onChange
            self.callbackBox = (cgStatus == .success) ? box : nil
            self.launchObserver = launchObs
            self.terminateObserver = termObs
        }
    }

    public func stopObserving() {
        let (existingBox, launchObs, termObs): (CallbackBox?, NSObjectProtocol?, NSObjectProtocol?) = lock.withLock {
            let b = callbackBox
            let l = launchObserver
            let t = terminateObserver
            callbackBox = nil
            launchObserver = nil
            terminateObserver = nil
            onChange = nil
            return (b, l, t)
        }
        existingBox?.invalidate()
        if let existingBox {
            let context = Unmanaged.passUnretained(existingBox).toOpaque()
            CGDisplayRemoveReconfigurationCallback(Self.displayReconfigCallback, context)
            // Keep `existingBox` alive through the current main-RunLoop turn in case a callback is in flight.
            DispatchQueue.main.async { _ = existingBox }
        }
        let center = NSWorkspace.shared.notificationCenter
        if let launchObs { center.removeObserver(launchObs) }
        if let termObs { center.removeObserver(termObs) }
    }

    private static let displayReconfigCallback: CGDisplayReconfigurationCallBack = { _, flags, userInfo in
        guard !flags.contains(.beginConfigurationFlag), let userInfo else { return }
        let box = Unmanaged<CallbackBox>.fromOpaque(userInfo).takeUnretainedValue()
        box.currentTarget()?.emitCurrent()
    }

    private func emitCurrent() {
        let handler = lock.withLock { onChange }
        guard let handler else { return }
        handler(Self.readSnapshot())
    }

    private static func readSnapshot() -> ZhiweiScreenShareSnapshot {
        var displayCount: UInt32 = 0
        var mirrored = false
        if CGGetOnlineDisplayList(0, nil, &displayCount) == .success, displayCount > 0 {
            var ids = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
            if CGGetOnlineDisplayList(displayCount, &ids, &displayCount) == .success {
                mirrored = ids.prefix(Int(displayCount)).contains { displayID in
                    CGDisplayIsInMirrorSet(displayID) != 0 || CGDisplayMirrorsDisplay(displayID) != kCGNullDirectDisplay
                }
            }
        }
        let agentRunning = NSWorkspace.shared.runningApplications.contains { app in
            guard let bid = app.bundleIdentifier else { return false }
            return sharingBundleIDs.contains(bid)
        }
        return ZhiweiScreenShareSnapshot(
            isDisplayMirrored: mirrored,
            isSharingAgentRunning: agentRunning
        )
    }
}

// MARK: - Deterministic Mock Providers for Unit & Smoke Tests

public final class MockZhiweiInputProvider: @unchecked Sendable, ZhiweiInputProviding {
    private let lock = NSLock()
    private var snapshotValue: ZhiweiInputSnapshot
    private var handler: (@Sendable (ZhiweiInputSnapshot) -> Void)?
    public private(set) var isObserving = false

    public init(snapshot: ZhiweiInputSnapshot = ZhiweiInputSnapshot(sourceID: "com.apple.keylayout.ABC", localizedName: "ABC")) {
        self.snapshotValue = snapshot
    }

    public func currentSnapshot() -> ZhiweiInputSnapshot { lock.withLock { snapshotValue } }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiInputSnapshot) -> Void) {
        lock.withLock { handler = onChange; isObserving = true }
    }

    public func stopObserving() {
        lock.withLock { handler = nil; isObserving = false }
    }

    public func emit(_ next: ZhiweiInputSnapshot) {
        let cb = lock.withLock { () -> (@Sendable (ZhiweiInputSnapshot) -> Void)? in
            snapshotValue = next
            return handler
        }
        cb?(next)
    }
}

public final class MockZhiweiExternalVolumeProvider: @unchecked Sendable, ZhiweiExternalVolumeProviding {
    private let lock = NSLock()
    private var volumesValue: [ZhiweiExternalVolumeEntry]
    private var handler: (@Sendable ([ZhiweiExternalVolumeEntry]) -> Void)?
    public private(set) var isObserving = false

    public init(volumes: [ZhiweiExternalVolumeEntry] = []) {
        self.volumesValue = volumes
    }

    public func currentVolumes() -> [ZhiweiExternalVolumeEntry] { lock.withLock { volumesValue } }

    public func startObserving(onChange: @escaping @Sendable ([ZhiweiExternalVolumeEntry]) -> Void) {
        lock.withLock { handler = onChange; isObserving = true }
    }

    public func stopObserving() {
        lock.withLock { handler = nil; isObserving = false }
    }

    public func emit(_ next: [ZhiweiExternalVolumeEntry]) {
        let cb = lock.withLock { () -> (@Sendable ([ZhiweiExternalVolumeEntry]) -> Void)? in
            volumesValue = next
            return handler
        }
        cb?(next)
    }
}

public final class MockZhiweiAgentHookProvider: @unchecked Sendable, ZhiweiAgentHookProviding {
    private let lock = NSLock()
    private var entriesValue: [ZhiweiAgentHookEntry]
    private var handler: (@Sendable ([ZhiweiAgentHookEntry]) -> Void)?
    private var eventHandler: (@Sendable (ZhiweiAgentHookEvent) -> Void)?
    private var approvalCancelledHandler: (@Sendable (String) -> Void)?
    private var appActivatedHandler: (@Sendable (String?) -> Void)?
    private var socketActive = false
    private var installStatusValue: ZhiweiAgentHookInstallStatus
    public private(set) var isObserving = false
    public private(set) var recordedDecisions: [(requestID: String, decision: ZhiweiAgentApprovalDecision)] = []
    public let hooksDirectoryPath: String

    public var isSocketListening: Bool {
        lock.withLock { socketActive }
    }

    public init(entries: [ZhiweiAgentHookEntry] = [], hooksDirectoryPath: String = "/tmp/weavepivot-agent-hooks") {
        self.entriesValue = entries
        self.hooksDirectoryPath = hooksDirectoryPath
        self.installStatusValue = ZhiweiAgentHookInstallStatus(
            claudeCodeInstalled: false,
            codexCLIInstalled: false,
            claudeConfigExists: true,
            codexConfigExists: true,
            bridgeScriptPath: "\(hooksDirectoryPath)/weavepivot-agent-bridge"
        )
    }

    public func currentEntries() -> [ZhiweiAgentHookEntry] { lock.withLock { entriesValue } }

    public func startObserving(onChange: @escaping @Sendable ([ZhiweiAgentHookEntry]) -> Void) {
        lock.withLock {
            handler = onChange
            isObserving = true
            socketActive = true
        }
    }

    public func startObserving(
        acceptsApprovals: Bool,
        onSnapshotChange: @escaping @Sendable ([ZhiweiAgentHookEntry]) -> Void,
        onEvent: @escaping @Sendable (ZhiweiAgentHookEvent) -> Void,
        onApprovalCancelled: @escaping @Sendable (String) -> Void,
        onFrontmostAppActivated: @escaping @Sendable (String?) -> Void
    ) {
        lock.withLock {
            handler = onSnapshotChange
            eventHandler = onEvent
            approvalCancelledHandler = onApprovalCancelled
            appActivatedHandler = onFrontmostAppActivated
            isObserving = true
            socketActive = true
        }
    }

    public func stopObserving() {
        lock.withLock {
            handler = nil
            eventHandler = nil
            approvalCancelledHandler = nil
            appActivatedHandler = nil
            isObserving = false
            socketActive = false
        }
    }

    public func clearAllEntries() -> [ZhiweiAgentHookEntry] {
        let cb = lock.withLock { () -> (@Sendable ([ZhiweiAgentHookEntry]) -> Void)? in
            entriesValue = []
            return handler
        }
        cb?([])
        return []
    }

    @discardableResult
    public func respondToApproval(requestID: String, decision: ZhiweiAgentApprovalDecision) -> Bool {
        lock.withLock {
            recordedDecisions.append((requestID, decision))
        }
        return true
    }

    public func hookInstallStatus() -> ZhiweiAgentHookInstallStatus {
        lock.withLock { installStatusValue }
    }

    @discardableResult
    public func installHook(target: ZhiweiAgentHookTarget, includeInlineApproval: Bool) throws -> ZhiweiAgentHookInstallStatus {
        _ = includeInlineApproval
        return lock.withLock {
            let cur = installStatusValue
            installStatusValue = ZhiweiAgentHookInstallStatus(
                claudeCodeInstalled: target == .claudeCode ? true : cur.claudeCodeInstalled,
                codexCLIInstalled: target == .codexCLI ? true : cur.codexCLIInstalled,
                claudeConfigExists: cur.claudeConfigExists,
                codexConfigExists: cur.codexConfigExists,
                bridgeScriptPath: cur.bridgeScriptPath
            )
            return installStatusValue
        }
    }

    @discardableResult
    public func uninstallHook(target: ZhiweiAgentHookTarget) throws -> ZhiweiAgentHookInstallStatus {
        return lock.withLock {
            let cur = installStatusValue
            installStatusValue = ZhiweiAgentHookInstallStatus(
                claudeCodeInstalled: target == .claudeCode ? false : cur.claudeCodeInstalled,
                codexCLIInstalled: target == .codexCLI ? false : cur.codexCLIInstalled,
                claudeConfigExists: cur.claudeConfigExists,
                codexConfigExists: cur.codexConfigExists,
                bridgeScriptPath: cur.bridgeScriptPath
            )
            return installStatusValue
        }
    }

    public func emit(_ next: [ZhiweiAgentHookEntry]) {
        let cb = lock.withLock { () -> (@Sendable ([ZhiweiAgentHookEntry]) -> Void)? in
            entriesValue = next
            return handler
        }
        cb?(next)
    }

    public func emitEvent(_ event: ZhiweiAgentHookEvent) {
        let cb = lock.withLock { eventHandler }
        cb?(event)
    }

    public func simulateApprovalCancelled(requestID: String) {
        let cb = lock.withLock { approvalCancelledHandler }
        cb?(requestID)
    }

    public func simulateAppActivated(bundleID: String?) {
        let cb = lock.withLock { appActivatedHandler }
        cb?(bundleID)
    }
}

public final class MockZhiweiScreenShareProvider: @unchecked Sendable, ZhiweiScreenShareProviding {
    private let lock = NSLock()
    private var snapshotValue: ZhiweiScreenShareSnapshot
    private var handler: (@Sendable (ZhiweiScreenShareSnapshot) -> Void)?
    public private(set) var isObserving = false

    public init(snapshot: ZhiweiScreenShareSnapshot = ZhiweiScreenShareSnapshot()) {
        self.snapshotValue = snapshot
    }

    public func currentSnapshot() -> ZhiweiScreenShareSnapshot { lock.withLock { snapshotValue } }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiScreenShareSnapshot) -> Void) {
        lock.withLock { handler = onChange; isObserving = true }
    }

    public func stopObserving() {
        lock.withLock { handler = nil; isObserving = false }
    }

    public func emit(_ next: ZhiweiScreenShareSnapshot) {
        let cb = lock.withLock { () -> (@Sendable (ZhiweiScreenShareSnapshot) -> Void)? in
            snapshotValue = next
            return handler
        }
        cb?(next)
    }
}
