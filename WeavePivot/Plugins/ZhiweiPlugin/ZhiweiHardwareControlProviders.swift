import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import WeaveDisplayBrightnessBridge
import WeavePluginKit

// MARK: - Phase 3 Provider Protocols (Opt-In Finder Copy, Brightness/Backlight Bridge & Hardware HUD Takeover)

public protocol ZhiweiFinderCopyProviding: Sendable {
    func currentEntries() -> [ZhiweiDownloadEntry]
    func startObserving(onChange: @escaping @Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)
    func stopObserving()
}

public protocol ZhiweiBrightnessProviding: Sendable {
    var canControlDisplay: Bool { get }
    var canControlKeyboardBacklight: Bool { get }
    func currentSnapshot() -> ZhiweiBrightnessSnapshot
    func startObserving(onChange: @escaping @Sendable (ZhiweiBrightnessSnapshot) -> Void)
    func stopObserving()
    @discardableResult
    func setDisplayBrightness(_ value: Double) -> ZhiweiBrightnessSnapshot
    @discardableResult
    func setKeyboardBacklight(_ value: Double) -> ZhiweiBrightnessSnapshot
    @discardableResult
    func toggleKeyboardBacklight() -> ZhiweiBrightnessSnapshot
}

public protocol ZhiweiHardwareVolumeKeyIntercepting: Sendable {
    var isTapActive: Bool { get }
    @discardableResult
    func startIntercepting(
        shouldConsume: @escaping @Sendable (ZhiweiHardwareVolumeKeyCommand) -> Bool,
        onCommand: @escaping @Sendable (ZhiweiHardwareVolumeKeyCommand) -> Void
    ) -> Bool
    func stopIntercepting()
}

public extension ZhiweiHardwareVolumeKeyIntercepting {
    @discardableResult
    func startIntercepting(onCommand: @escaping @Sendable (ZhiweiHardwareVolumeKeyCommand) -> Void) -> Bool {
        startIntercepting(shouldConsume: { _ in true }, onCommand: onCommand)
    }
}

// MARK: - 12. Live Opt-In Finder Cross-Directory Copy Progress Provider (~/Desktop & ~/Documents NSProgress)

/// Observes macOS Finder file copy / move / AirDrop / Archive Utility `NSProgress` streams in `~/Desktop`
/// and `~/Documents` using 100% public `Progress.addSubscriber(forFileURL:)` (zero polling, default OFF).
public final class LiveFinderCopyProgressProvider: @unchecked Sendable, ZhiweiFinderCopyProviding {
    private final class TrackedCopy: @unchecked Sendable {
        let key: String
        let startedAt: Date
        var lastTimestamp: Date
        var lastBytes: Int64
        var observation: ZhiweiProgressObservation
        var kvoTokens: [NSKeyValueObservation] = []

        init(key: String, initial: ZhiweiProgressObservation, now: Date) {
            self.key = key
            self.startedAt = now
            self.lastTimestamp = now
            self.lastBytes = initial.bytesCompleted ?? 0
            self.observation = initial
        }

        func invalidate() {
            kvoTokens.forEach { $0.invalidate() }
            kvoTokens.removeAll()
        }
    }

    private let lock = NSLock()
    private let watchedDirectories: [URL]
    private var subscribers: [Any] = []
    private var trackedCopies: [ObjectIdentifier: TrackedCopy] = [:]
    private var activeEntries: [ZhiweiDownloadEntry] = []
    private var onChange: (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?
    private var isObserving = false

    public init(directories: [URL]? = nil) {
        if let directories {
            self.watchedDirectories = directories
        } else {
            let fm = FileManager.default
            let desktop = fm.urls(for: .desktopDirectory, in: .userDomainMask).first
            let documents = fm.urls(for: .documentDirectory, in: .userDomainMask).first
            self.watchedDirectories = [desktop, documents].compactMap { $0 }
        }
    }

    deinit {
        stopObserving()
    }

    public func currentEntries() -> [ZhiweiDownloadEntry] {
        lock.withLock { activeEntries }
    }

    public func startObserving(onChange: @escaping @Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void) {
        stopObserving()
        lock.withLock {
            self.onChange = onChange
            self.isObserving = true
        }
        var created: [Any] = []
        for dirURL in watchedDirectories {
            let sub = Progress.addSubscriber(forFileURL: dirURL) { [weak self] progress in
                guard let self else { return nil }
                let boxID = ObjectIdentifier(progress)
                let now = Date()
                let initial = Self.buildObservation(progress: progress, key: String(UInt(bitPattern: boxID)), previous: nil, now: now)
                let box = TrackedCopy(key: String(UInt(bitPattern: boxID)), initial: initial, now: now)
                let t1 = progress.observe(\.fractionCompleted, options: [.new]) { [weak self, weak box] prog, _ in
                    guard let self, let box else { return }
                    self.updateCopy(boxID: boxID, box: box, progress: prog)
                }
                let t2 = progress.observe(\.completedUnitCount, options: [.new]) { [weak self, weak box] prog, _ in
                    guard let self, let box else { return }
                    self.updateCopy(boxID: boxID, box: box, progress: prog)
                }
                box.kvoTokens = [t1, t2]
                self.registerCopy(boxID: boxID, box: box)
                return { [weak self] in
                    self?.finishCopy(boxID: boxID)
                }
            }
            created.append(sub)
        }
        let keep: Bool = lock.withLock {
            guard isObserving else { return false }
            subscribers = created
            return true
        }
        if !keep {
            created.forEach { Progress.removeSubscriber($0) }
        }
    }

    public func stopObserving() {
        let (subs, boxes): ([Any], [TrackedCopy]) = lock.withLock {
            let s = subscribers
            let b = Array(trackedCopies.values)
            subscribers.removeAll()
            trackedCopies.removeAll()
            activeEntries.removeAll()
            onChange = nil
            isObserving = false
            return (s, b)
        }
        boxes.forEach { $0.invalidate() }
        subs.forEach { Progress.removeSubscriber($0) }
    }

    private func registerCopy(boxID: ObjectIdentifier, box: TrackedCopy) {
        let (entries, handler): ([ZhiweiDownloadEntry], (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?) = lock.withLock {
            guard isObserving else { return ([], nil) }
            trackedCopies[boxID] = box
            activeEntries = buildEntriesLocked()
            return (activeEntries, onChange)
        }
        handler?(entries, nil)
    }

    private func updateCopy(boxID: ObjectIdentifier, box: TrackedCopy, progress: Progress) {
        let now = Date()
        let (entries, handler): ([ZhiweiDownloadEntry], (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?) = lock.withLock {
            guard isObserving, trackedCopies[boxID] === box else { return ([], nil) }
            box.observation = Self.buildObservation(progress: progress, key: box.key, previous: box, now: now)
            activeEntries = buildEntriesLocked()
            return (activeEntries, onChange)
        }
        handler?(entries, nil)
    }

    private func finishCopy(boxID: ObjectIdentifier) {
        let (entries, completed, handler): ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?, (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?) = lock.withLock {
            guard let box = trackedCopies.removeValue(forKey: boxID) else {
                return (activeEntries, nil, nil)
            }
            box.invalidate()
            activeEntries = buildEntriesLocked()
            var finished: ZhiweiDownloadEntry?
            if let url = box.observation.fileURL, FileManager.default.fileExists(atPath: url.path) {
                let bytes = box.observation.bytesTotal ?? box.observation.bytesCompleted ?? 0
                finished = ZhiweiDownloadEntry(
                    id: "finder:\(box.key)",
                    fileName: box.observation.fileName,
                    browserLabel: "Finder",
                    bytesCompleted: bytes,
                    bytesTotal: bytes > 0 ? bytes : nil,
                    fractionOverride: 1.0,
                    bytesPerSecond: nil,
                    isCompleted: true,
                    targetURL: url,
                    updatedAt: Date()
                )
            }
            return (activeEntries, finished, onChange)
        }
        handler?(entries, completed)
    }

    private func buildEntriesLocked() -> [ZhiweiDownloadEntry] {
        trackedCopies.values.map { box in
            let obs = box.observation
            return ZhiweiDownloadEntry(
                id: "finder:\(box.key)",
                fileName: obs.fileName,
                browserLabel: "Finder",
                bytesCompleted: obs.bytesCompleted ?? 0,
                bytesTotal: obs.bytesTotal,
                fractionOverride: obs.fractionCompleted,
                bytesPerSecond: obs.bytesPerSecond,
                isCompleted: false,
                targetURL: obs.fileURL,
                updatedAt: box.lastTimestamp
            )
        }.sorted { $0.fileName.localizedCaseInsensitiveCompare($1.fileName) == .orderedAscending }
    }

    private static func buildObservation(
        progress: Progress,
        key: String,
        previous: TrackedCopy?,
        now: Date
    ) -> ZhiweiProgressObservation {
        let info = progress.userInfo
        let url = (info[.fileURLKey] as? URL)?.standardizedFileURL
        let fileName = url?.lastPathComponent ?? "Finder"
        let completedBytes: Int64? = (info[.fileCompletedCountKey] as? NSNumber)?.int64Value
            ?? (progress.completedUnitCount > 0 ? progress.completedUnitCount : nil)
        let totalBytes: Int64? = (info[.fileTotalCountKey] as? NSNumber)?.int64Value
            ?? (progress.totalUnitCount > 0 ? progress.totalUnitCount : nil)
        let fraction: Double? = if progress.totalUnitCount > 0 {
            min(1.0, max(0.0, progress.fractionCompleted))
        } else if let c = completedBytes, let t = totalBytes, t > 0 {
            min(1.0, max(0.0, Double(c) / Double(t)))
        } else {
            nil
        }
        var speed: Double? = (info[.throughputKey] as? NSNumber)?.doubleValue
        if speed == nil, let prev = previous, let curr = completedBytes {
            let dt = now.timeIntervalSince(prev.lastTimestamp)
            if dt >= 0.25 && curr > prev.lastBytes {
                speed = Double(curr - prev.lastBytes) / dt
                prev.lastTimestamp = now
                prev.lastBytes = curr
            }
        }
        return ZhiweiProgressObservation(
            id: key,
            fileURL: url,
            fileName: fileName,
            operationLabel: "Finder",
            bytesCompleted: completedBytes,
            bytesTotal: totalBytes,
            fractionCompleted: fraction,
            bytesPerSecond: speed
        )
    }
}

// MARK: - 13. Live Opt-In Hardware Auxiliary Key HUD Interceptor (CGEventTap + CoreAudio + ADR-035 Bridge, Default OFF)

/// Intercepts macOS hardware Volume, Display Brightness & Keyboard Backlight keys (`NX_SYSDEFINED`) via public
/// `CGEvent.tapCreate` when Accessibility permission is granted and the user explicitly enables native HUD replacement.
/// Consumes only events for which `shouldConsume(cmd)` returns `true` (passing unsupported external monitor keys straight through).
public final class LiveHardwareVolumeKeyInterceptor: @unchecked Sendable, ZhiweiHardwareVolumeKeyIntercepting {
    private final class CallbackBox: @unchecked Sendable {
        private let lock = NSLock()
        private weak var target: LiveHardwareVolumeKeyInterceptor?

        init(_ target: LiveHardwareVolumeKeyInterceptor) {
            self.target = target
        }

        func currentTarget() -> LiveHardwareVolumeKeyInterceptor? {
            lock.withLock { target }
        }

        func invalidate() {
            lock.withLock { target = nil }
        }
    }

    private let lock = NSLock()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var callbackBox: CallbackBox?
    private var shouldConsume: (@Sendable (ZhiweiHardwareVolumeKeyCommand) -> Bool)?
    private var onCommand: (@Sendable (ZhiweiHardwareVolumeKeyCommand) -> Void)?

    public var isTapActive: Bool {
        lock.withLock { eventTap != nil }
    }

    public init() {}

    deinit {
        stopIntercepting()
    }

    @discardableResult
    public func startIntercepting(
        shouldConsume: @escaping @Sendable (ZhiweiHardwareVolumeKeyCommand) -> Bool,
        onCommand: @escaping @Sendable (ZhiweiHardwareVolumeKeyCommand) -> Void
    ) -> Bool {
        stopIntercepting()
        guard AXIsProcessTrusted() else { return false }

        // `CGEventType(rawValue: 14)` == `NX_SYSDEFINED` (volume / brightness / illumination auxiliary control keys).
        let sysDefinedMask: CGEventMask = 1 << 14
        let box = CallbackBox(self)
        let context = Unmanaged.passUnretained(box).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: sysDefinedMask,
            callback: Self.tapCallback,
            userInfo: context
        ) else {
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }

        lock.withLock {
            self.shouldConsume = shouldConsume
            self.onCommand = onCommand
            self.eventTap = tap
            self.runLoopSource = source
            self.callbackBox = box
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    public func stopIntercepting() {
        let (tap, source, existingBox): (CFMachPort?, CFRunLoopSource?, CallbackBox?) = lock.withLock {
            let t = eventTap
            let s = runLoopSource
            let b = callbackBox
            eventTap = nil
            runLoopSource = nil
            callbackBox = nil
            shouldConsume = nil
            onCommand = nil
            return (t, s, b)
        }
        existingBox?.invalidate()
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
        }
        if let existingBox {
            // Keep `existingBox` alive through the current main-RunLoop turn in case a tap callback is in flight.
            DispatchQueue.main.async { _ = existingBox }
        }
    }

    private static let tapCallback: CGEventTapCallBack = { _, type, cgEvent, userInfo in
        guard let userInfo,
              let interceptor = Unmanaged<CallbackBox>.fromOpaque(userInfo).takeUnretainedValue().currentTarget() else {
            return Unmanaged.passUnretained(cgEvent)
        }

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = interceptor.lock.withLock({ interceptor.eventTap }) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(cgEvent)
        }

        guard type.rawValue == 14,
              let nsEvent = NSEvent(cgEvent: cgEvent),
              nsEvent.type == .systemDefined else {
            return Unmanaged.passUnretained(cgEvent)
        }

        let flags = cgEvent.flags
        guard let cmd = ZhiweiHardwareMediaKeyDecoder.decode(
            subtype: nsEvent.subtype.rawValue,
            data1: nsEvent.data1,
            isOptionHeld: flags.contains(.maskAlternate),
            isShiftHeld: flags.contains(.maskShift)
        ) else {
            return Unmanaged.passUnretained(cgEvent)
        }

        let (predicate, handler) = interceptor.lock.withLock { (interceptor.shouldConsume, interceptor.onCommand) }
        guard let handler, (predicate?(cmd) ?? true) else {
            return Unmanaged.passUnretained(cgEvent)
        }
        DispatchQueue.main.async {
            handler(cmd)
        }
        // Consuming the event prevents macOS ControlCenter / OSDUIHelper from showing the native HUD.
        return nil
    }
}

// MARK: - 14. Live Display Brightness & Keyboard Backlight Provider (Isolated ObjC Bridge, ADR-035)

/// Reads, writes, and observes built-in display brightness and Mac keyboard backlight through the isolated
/// direct-distribution Objective-C bridge `WeaveDisplayBrightnessBridge` (fail-closed, zero polling, zero Swift private APIs).
public final class LiveDisplayBrightnessProvider: @unchecked Sendable, ZhiweiBrightnessProviding {
    private let lock = NSLock()
    private var displayToken: AnyObject?
    private var keyboardToken: AnyObject?
    private var onChange: (@Sendable (ZhiweiBrightnessSnapshot) -> Void)?
    private var lastNonZeroKeyboardBacklight: Double = 0.5
    private var isObserving = false

    public init() {}

    deinit {
        stopObserving()
    }

    public var canControlDisplay: Bool {
        WeaveDisplayBrightnessBridge.canControlDisplayBrightness(CGMainDisplayID())
    }

    public var canControlKeyboardBacklight: Bool {
        WeaveDisplayBrightnessBridge.canControlKeyboardBacklight()
    }

    public func currentSnapshot() -> ZhiweiBrightnessSnapshot {
        let displayID = CGMainDisplayID()
        let canDisplay = WeaveDisplayBrightnessBridge.canControlDisplayBrightness(displayID)
        let rawDisplay = canDisplay ? WeaveDisplayBrightnessBridge.displayBrightness(forDisplay: displayID) : -1.0
        let displayVal: Double? = rawDisplay >= 0 ? min(1.0, max(0.0, Double(rawDisplay))) : nil

        let canKB = WeaveDisplayBrightnessBridge.canControlKeyboardBacklight()
        let rawKB = canKB ? WeaveDisplayBrightnessBridge.keyboardBacklightBrightness() : -1.0
        let kbVal: Double? = rawKB >= 0 ? min(1.0, max(0.0, Double(rawKB))) : nil
        if let kbVal, kbVal >= 0.02 {
            lock.withLock { lastNonZeroKeyboardBacklight = kbVal }
        }
        return ZhiweiBrightnessSnapshot(
            displayBrightness: displayVal,
            canControlDisplay: canDisplay,
            keyboardBacklight: kbVal,
            canControlKeyboardBacklight: canKB
        )
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiBrightnessSnapshot) -> Void) {
        stopObserving()
        lock.withLock {
            self.onChange = onChange
            self.isObserving = true
        }
        let displayID = CGMainDisplayID()
        let dToken: AnyObject? = WeaveDisplayBrightnessBridge.startObservingDisplayBrightness(forDisplay: displayID) { [weak self] normalized in
            self?.emitUpdated(displayOverride: Double(normalized), keyboardOverride: nil)
        } as AnyObject?
        let kToken: AnyObject? = WeaveDisplayBrightnessBridge.startObservingKeyboardBacklight { [weak self] normalized in
            self?.emitUpdated(displayOverride: nil, keyboardOverride: Double(normalized))
        } as AnyObject?
        let keep: Bool = lock.withLock {
            guard isObserving else { return false }
            displayToken = dToken
            keyboardToken = kToken
            return true
        }
        if !keep {
            WeaveDisplayBrightnessBridge.stopObservingDisplayBrightness(dToken)
            WeaveDisplayBrightnessBridge.stopObservingKeyboardBacklight(kToken)
        }
    }

    public func stopObserving() {
        let (dToken, kToken): (AnyObject?, AnyObject?) = lock.withLock {
            let d = displayToken
            let k = keyboardToken
            displayToken = nil
            keyboardToken = nil
            onChange = nil
            isObserving = false
            return (d, k)
        }
        WeaveDisplayBrightnessBridge.stopObservingDisplayBrightness(dToken)
        WeaveDisplayBrightnessBridge.stopObservingKeyboardBacklight(kToken)
    }

    @discardableResult
    public func setDisplayBrightness(_ value: Double) -> ZhiweiBrightnessSnapshot {
        let clamped = Float(min(1.0, max(0.0, value)))
        let displayID = CGMainDisplayID()
        let ok = WeaveDisplayBrightnessBridge.setDisplayBrightness(clamped, forDisplay: displayID)
        let base = currentSnapshot()
        if ok {
            return ZhiweiBrightnessSnapshot(
                displayBrightness: Double(clamped),
                canControlDisplay: base.canControlDisplay,
                keyboardBacklight: base.keyboardBacklight,
                canControlKeyboardBacklight: base.canControlKeyboardBacklight
            )
        }
        return base
    }

    @discardableResult
    public func setKeyboardBacklight(_ value: Double) -> ZhiweiBrightnessSnapshot {
        let clamped = Float(min(1.0, max(0.0, value)))
        if clamped >= 0.02 {
            lock.withLock { lastNonZeroKeyboardBacklight = Double(clamped) }
        }
        let ok = WeaveDisplayBrightnessBridge.setKeyboardBacklightBrightness(clamped)
        let base = currentSnapshot()
        if ok {
            return ZhiweiBrightnessSnapshot(
                displayBrightness: base.displayBrightness,
                canControlDisplay: base.canControlDisplay,
                keyboardBacklight: Double(clamped),
                canControlKeyboardBacklight: base.canControlKeyboardBacklight
            )
        }
        return base
    }

    @discardableResult
    public func toggleKeyboardBacklight() -> ZhiweiBrightnessSnapshot {
        let current = currentSnapshot()
        let level = current.keyboardBacklight ?? 0.0
        if level > 0.01 {
            lock.withLock { lastNonZeroKeyboardBacklight = level }
            return setKeyboardBacklight(0.0)
        }
        let restore = lock.withLock { max(0.25, lastNonZeroKeyboardBacklight) }
        return setKeyboardBacklight(restore)
    }

    private func emitUpdated(displayOverride: Double?, keyboardOverride: Double?) {
        let handler = lock.withLock { isObserving ? onChange : nil }
        guard let handler else { return }
        let base = currentSnapshot()
        let merged = ZhiweiBrightnessSnapshot(
            displayBrightness: displayOverride.map { min(1.0, max(0.0, $0)) } ?? base.displayBrightness,
            canControlDisplay: base.canControlDisplay,
            keyboardBacklight: keyboardOverride.map { min(1.0, max(0.0, $0)) } ?? base.keyboardBacklight,
            canControlKeyboardBacklight: base.canControlKeyboardBacklight
        )
        if let kb = merged.keyboardBacklight, kb >= 0.02 {
            lock.withLock { lastNonZeroKeyboardBacklight = kb }
        }
        handler(merged)
    }
}

// MARK: - Phase 3 Deterministic Mock Providers

public final class MockZhiweiBrightnessProvider: @unchecked Sendable, ZhiweiBrightnessProviding {
    private let lock = NSLock()
    private var snapshotValue: ZhiweiBrightnessSnapshot
    private var handler: (@Sendable (ZhiweiBrightnessSnapshot) -> Void)?
    private var lastNonZeroKB: Double = 0.5
    public private(set) var isObserving = false

    public init(snapshot: ZhiweiBrightnessSnapshot = ZhiweiBrightnessSnapshot()) {
        self.snapshotValue = snapshot
        if let kb = snapshot.keyboardBacklight, kb >= 0.02 {
            self.lastNonZeroKB = kb
        }
    }

    public var canControlDisplay: Bool { lock.withLock { snapshotValue.canControlDisplay } }
    public var canControlKeyboardBacklight: Bool { lock.withLock { snapshotValue.canControlKeyboardBacklight } }
    public func currentSnapshot() -> ZhiweiBrightnessSnapshot { lock.withLock { snapshotValue } }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiBrightnessSnapshot) -> Void) {
        lock.withLock { handler = onChange; isObserving = true }
    }

    public func stopObserving() {
        lock.withLock { handler = nil; isObserving = false }
    }

    @discardableResult
    public func setDisplayBrightness(_ value: Double) -> ZhiweiBrightnessSnapshot {
        lock.withLock {
            guard snapshotValue.canControlDisplay else { return snapshotValue }
            snapshotValue = ZhiweiBrightnessSnapshot(
                displayBrightness: value,
                canControlDisplay: snapshotValue.canControlDisplay,
                keyboardBacklight: snapshotValue.keyboardBacklight,
                canControlKeyboardBacklight: snapshotValue.canControlKeyboardBacklight
            )
            return snapshotValue
        }
    }

    @discardableResult
    public func setKeyboardBacklight(_ value: Double) -> ZhiweiBrightnessSnapshot {
        lock.withLock {
            guard snapshotValue.canControlKeyboardBacklight else { return snapshotValue }
            let clamped = min(1.0, max(0.0, value))
            if clamped >= 0.02 { lastNonZeroKB = clamped }
            snapshotValue = ZhiweiBrightnessSnapshot(
                displayBrightness: snapshotValue.displayBrightness,
                canControlDisplay: snapshotValue.canControlDisplay,
                keyboardBacklight: clamped,
                canControlKeyboardBacklight: snapshotValue.canControlKeyboardBacklight
            )
            return snapshotValue
        }
    }

    @discardableResult
    public func toggleKeyboardBacklight() -> ZhiweiBrightnessSnapshot {
        let current = lock.withLock { snapshotValue.keyboardBacklight ?? 0.0 }
        if current > 0.01 {
            lock.withLock { lastNonZeroKB = current }
            return setKeyboardBacklight(0.0)
        }
        let restore = lock.withLock { max(0.25, lastNonZeroKB) }
        return setKeyboardBacklight(restore)
    }

    public func emit(_ next: ZhiweiBrightnessSnapshot) {
        let cb = lock.withLock { () -> (@Sendable (ZhiweiBrightnessSnapshot) -> Void)? in
            snapshotValue = next
            if let kb = next.keyboardBacklight, kb >= 0.02 { lastNonZeroKB = kb }
            return handler
        }
        cb?(next)
    }
}

public final class MockZhiweiFinderCopyProvider: @unchecked Sendable, ZhiweiFinderCopyProviding {
    private let lock = NSLock()
    private var entriesValue: [ZhiweiDownloadEntry]
    private var handler: (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?
    public private(set) var isObserving = false

    public init(entries: [ZhiweiDownloadEntry] = []) {
        self.entriesValue = entries
    }

    public func currentEntries() -> [ZhiweiDownloadEntry] { lock.withLock { entriesValue } }

    public func startObserving(onChange: @escaping @Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void) {
        lock.withLock { handler = onChange; isObserving = true }
    }

    public func stopObserving() {
        lock.withLock { handler = nil; isObserving = false }
    }

    public func emit(_ next: [ZhiweiDownloadEntry], newlyCompleted: ZhiweiDownloadEntry? = nil) {
        let cb = lock.withLock { () -> (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)? in
            entriesValue = next
            return handler
        }
        cb?(next, newlyCompleted)
    }
}

public final class MockZhiweiHardwareVolumeKeyInterceptor: @unchecked Sendable, ZhiweiHardwareVolumeKeyIntercepting {
    private let lock = NSLock()
    private var predicate: (@Sendable (ZhiweiHardwareVolumeKeyCommand) -> Bool)?
    private var handler: (@Sendable (ZhiweiHardwareVolumeKeyCommand) -> Void)?
    public var allowStart: Bool
    public private(set) var isTapActive = false

    public init(allowStart: Bool = true) {
        self.allowStart = allowStart
    }

    @discardableResult
    public func startIntercepting(
        shouldConsume: @escaping @Sendable (ZhiweiHardwareVolumeKeyCommand) -> Bool,
        onCommand: @escaping @Sendable (ZhiweiHardwareVolumeKeyCommand) -> Void
    ) -> Bool {
        lock.withLock {
            guard allowStart else {
                isTapActive = false
                predicate = nil
                handler = nil
                return false
            }
            predicate = shouldConsume
            handler = onCommand
            isTapActive = true
            return true
        }
    }

    public func stopIntercepting() {
        lock.withLock {
            predicate = nil
            handler = nil
            isTapActive = false
        }
    }

    @discardableResult
    public func simulate(_ command: ZhiweiHardwareVolumeKeyCommand) -> Bool {
        let (check, cb) = lock.withLock { (predicate, handler) }
        guard let cb, (check?(command) ?? true) else { return false }
        cb(command)
        return true
    }
}
