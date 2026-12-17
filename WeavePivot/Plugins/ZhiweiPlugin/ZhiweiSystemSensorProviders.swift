import CoreGraphics
import Foundation
import IOKit
import Network
import WeavePluginKit

// MARK: - 5. Live Public IOKit Wireless Peripheral Battery Provider (Phase 2, Zero TCC, 0% Idle CPU)

public final class LiveIOKitPeripheralBatteryProvider: @unchecked Sendable, ZhiweiPeripheralBatteryProviding {
    private final class CallbackBox: @unchecked Sendable {
        private let lock = NSLock()
        private weak var target: LiveIOKitPeripheralBatteryProvider?

        init(_ target: LiveIOKitPeripheralBatteryProvider) {
            self.target = target
        }

        func currentTarget() -> LiveIOKitPeripheralBatteryProvider? {
            lock.withLock { target }
        }

        func invalidate() {
            lock.withLock { target = nil }
        }
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.iokit.battery", qos: .utility)
    private var notificationPort: IONotificationPortRef?
    private var matchedIterator: io_iterator_t = 0
    private var terminatedIterator: io_iterator_t = 0
    private var callbackBox: CallbackBox?
    private var onChange: (@Sendable ([ZhiweiPeripheralBatteryEntry]) -> Void)?

    public init() {}

    deinit {
        stopObserving()
    }

    public func currentEntries() -> [ZhiweiPeripheralBatteryEntry] {
        Self.scanPeripheralBatteries()
    }

    public func startObserving(onChange: @escaping @Sendable ([ZhiweiPeripheralBatteryEntry]) -> Void) {
        stopObserving()
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            lock.withLock { self.onChange = onChange }
            return
        }
        let box = CallbackBox(self)
        let context = Unmanaged.passUnretained(box).toOpaque()
        lock.withLock {
            self.onChange = onChange
            self.notificationPort = port
            self.callbackBox = box
        }
        IONotificationPortSetDispatchQueue(port, queue)

        var matchedIter: io_iterator_t = 0
        var terminatedIter: io_iterator_t = 0

        let callback: IOServiceMatchingCallback = { refcon, iterator in
            LiveIOKitPeripheralBatteryProvider.drainIterator(iterator)
            guard let refcon else { return }
            let box = Unmanaged<CallbackBox>.fromOpaque(refcon).takeUnretainedValue()
            box.currentTarget()?.emitCurrent()
        }

        if let matchDict = IOServiceMatching("AppleDeviceManagementHIDEventService") {
            let status = IOServiceAddMatchingNotification(port, kIOMatchedNotification, matchDict, callback, context, &matchedIter)
            if status == KERN_SUCCESS {
                Self.drainIterator(matchedIter)
            }
        }
        if let termDict = IOServiceMatching("AppleDeviceManagementHIDEventService") {
            let status = IOServiceAddMatchingNotification(port, kIOTerminatedNotification, termDict, callback, context, &terminatedIter)
            if status == KERN_SUCCESS {
                Self.drainIterator(terminatedIter)
            }
        }

        let stillActive: Bool = lock.withLock {
            guard self.callbackBox === box else { return false }
            self.matchedIterator = matchedIter
            self.terminatedIterator = terminatedIter
            return true
        }
        if !stillActive {
            if matchedIter != 0 { IOObjectRelease(matchedIter) }
            if terminatedIter != 0 { IOObjectRelease(terminatedIter) }
        }
    }

    public func stopObserving() {
        let (port, matched, terminated, existingBox): (IONotificationPortRef?, io_iterator_t, io_iterator_t, CallbackBox?) = lock.withLock {
            let p = notificationPort
            let m = matchedIterator
            let t = terminatedIterator
            let b = callbackBox
            notificationPort = nil
            matchedIterator = 0
            terminatedIterator = 0
            callbackBox = nil
            onChange = nil
            return (p, m, t, b)
        }
        existingBox?.invalidate()
        if matched != 0 { IOObjectRelease(matched) }
        if terminated != 0 { IOObjectRelease(terminated) }
        if let port { IONotificationPortDestroy(port) }
        if let existingBox {
            // Keep `existingBox` alive until any already-enqueued IOKit callback on serial `queue` drains.
            queue.async { _ = existingBox }
        }
    }

    private func emitCurrent() {
        let handler = lock.withLock { onChange }
        guard let handler else { return }
        handler(Self.scanPeripheralBatteries())
    }

    private static func drainIterator(_ iterator: io_iterator_t) {
        guard iterator != 0 else { return }
        var obj = IOIteratorNext(iterator)
        while obj != 0 {
            IOObjectRelease(obj)
            obj = IOIteratorNext(iterator)
        }
    }

    private static func scanPeripheralBatteries() -> [ZhiweiPeripheralBatteryEntry] {
        var entriesByID: [String: ZhiweiPeripheralBatteryEntry] = [:]
        for serviceName in ["AppleDeviceManagementHIDEventService", "IOHIDDevice"] {
            guard let matching = IOServiceMatching(serviceName) else { continue }
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(iterator) }
            var service = IOIteratorNext(iterator)
            var index = 0
            while service != 0 {
                defer {
                    IOObjectRelease(service)
                    service = IOIteratorNext(iterator)
                    index += 1
                }
                var unmanagedProps: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(service, &unmanagedProps, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = unmanagedProps?.takeRetainedValue() as? [String: Any],
                      let parsed = ZhiweiPeripheralBatteryParser.parse(properties: dict, fallbackID: "\(serviceName)-\(index)") else {
                    continue
                }
                if let existing = entriesByID[parsed.id] {
                    // Prefer entry with richer per-bud breakdown or non-generic product name.
                    let existingScore = (existing.leftPercent != nil ? 2 : 0) + (existing.name == "Bluetooth Device" ? 0 : 1)
                    let parsedScore = (parsed.leftPercent != nil ? 2 : 0) + (parsed.name == "Bluetooth Device" ? 0 : 1)
                    if parsedScore > existingScore {
                        entriesByID[parsed.id] = parsed
                    }
                } else {
                    entriesByID[parsed.id] = parsed
                }
            }
        }
        return entriesByID.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

// MARK: - 6. Live Public Network / VPN Path Provider (Phase 2, Zero Outbound Traffic, Zero TCC)

public final class LiveNetworkPathProvider: @unchecked Sendable, ZhiweiNetworkProviding {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.network", qos: .utility)
    private var monitor: NWPathMonitor?
    private var latestSnapshot = ZhiweiNetworkSnapshot()
    private var onChange: (@Sendable (ZhiweiNetworkSnapshot) -> Void)?

    public init() {}

    deinit {
        stopObserving()
    }

    public func currentSnapshot() -> ZhiweiNetworkSnapshot {
        lock.withLock { latestSnapshot }
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiNetworkSnapshot) -> Void) {
        stopObserving()
        let pathMonitor = NWPathMonitor()
        lock.withLock {
            self.onChange = onChange
            self.monitor = pathMonitor
        }
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let snapshot = Self.snapshot(from: path)
            let handler: (@Sendable (ZhiweiNetworkSnapshot) -> Void)? = self.lock.withLock {
                self.latestSnapshot = snapshot
                return self.onChange
            }
            handler?(snapshot)
        }
        pathMonitor.start(queue: queue)
    }

    public func stopObserving() {
        let existing: NWPathMonitor? = lock.withLock {
            let m = monitor
            monitor = nil
            onChange = nil
            return m
        }
        existing?.cancel()
    }

    private static func snapshot(from path: NWPath) -> ZhiweiNetworkSnapshot {
        let isSatisfied = path.status == .satisfied
        let usesWiFi = path.usesInterfaceType(.wifi)
        let usesWired = path.usesInterfaceType(.wiredEthernet)
        let usesCellular = path.usesInterfaceType(.cellular)
        let primaryName = path.availableInterfaces.first?.name
        let vpnFromPath = path.availableInterfaces.contains { iface in
            iface.type == .other && ZhiweiNetworkClassifier.isTunnelInterfaceName(iface.name)
        }
        let vpnActive = isSatisfied && (vpnFromPath || Self.hasActiveTunnelInterface())
        return ZhiweiNetworkClassifier.classify(
            isSatisfied: isSatisfied,
            usesWiFi: usesWiFi,
            usesWired: usesWired,
            usesCellular: usesCellular,
            isExpensive: path.isExpensive,
            isVPNActive: vpnActive,
            primaryInterfaceName: primaryName
        )
    }

    private static func hasActiveTunnelInterface() -> Bool {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return false }
        defer { freeifaddrs(first) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            let isUpAndRunning = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0 && (flags & IFF_POINTOPOINT) != 0
            guard isUpAndRunning, let cName = current.pointee.ifa_name else { continue }
            let name = String(cString: cName)
            guard ZhiweiNetworkClassifier.isTunnelInterfaceName(name),
                  let addr = current.pointee.ifa_addr else { continue }
            let family = Int32(addr.pointee.sa_family)
            if family == AF_INET {
                // Non-link-local IPv4 address assigned to a point-to-point tunnel interface indicates active VPN.
                var sin = sockaddr_in()
                memcpy(&sin, addr, MemoryLayout<sockaddr_in>.size)
                let ip = UInt32(bigEndian: sin.sin_addr.s_addr)
                let firstOctet = (ip >> 24) & 0xFF
                let secondOctet = (ip >> 16) & 0xFF
                if !(firstOctet == 169 && secondOctet == 254) && ip != 0 {
                    return true
                }
            }
        }
        return false
    }
}

// MARK: - 7. Live Public CoreGraphics External Display Provider (Phase 2, Zero TCC)

public final class LiveDisplayConfigProvider: @unchecked Sendable, ZhiweiDisplayProviding {
    private final class CallbackBox: @unchecked Sendable {
        private let lock = NSLock()
        private weak var owner: LiveDisplayConfigProvider?

        init(owner: LiveDisplayConfigProvider) {
            self.owner = owner
        }

        func invalidate() {
            lock.withLock { owner = nil }
        }

        func invoke() {
            let target = lock.withLock { owner }
            target?.emitCurrent()
        }
    }

    private let lock = NSLock()
    private var observationGeneration: UInt64 = 0
    private var callbackBox: CallbackBox?
    private var onChange: (@Sendable (ZhiweiDisplaySnapshot) -> Void)?

    public init() {}

    deinit {
        stopObserving()
    }

    public func currentSnapshot() -> ZhiweiDisplaySnapshot {
        Self.readDisplaySnapshot()
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiDisplaySnapshot) -> Void) {
        stopObserving()
        let generation: UInt64 = lock.withLock {
            self.observationGeneration &+= 1
            self.onChange = onChange
            return self.observationGeneration
        }
        let box = CallbackBox(owner: self)
        let retainedContext = Unmanaged.passRetained(box).toOpaque()
        let status = CGDisplayRegisterReconfigurationCallback(Self.reconfigurationCallback, retainedContext)
        guard status == .success else {
            Unmanaged<CallbackBox>.fromOpaque(retainedContext).release()
            return
        }
        let installed: Bool = lock.withLock {
            guard self.observationGeneration == generation else { return false }
            self.callbackBox = box
            return true
        }
        if !installed {
            teardownCallbackBox(box)
        }
    }

    public func stopObserving() {
        let box: CallbackBox? = lock.withLock {
            observationGeneration &+= 1
            let b = callbackBox
            callbackBox = nil
            onChange = nil
            return b
        }
        guard let box else { return }
        teardownCallbackBox(box)
    }

    private func teardownCallbackBox(_ box: CallbackBox) {
        box.invalidate()
        let teardown: @Sendable () -> Void = {
            let context = Unmanaged.passUnretained(box).toOpaque()
            CGDisplayRemoveReconfigurationCallback(Self.reconfigurationCallback, context)
            Unmanaged.passUnretained(box).release()
        }
        if Thread.isMainThread {
            teardown()
        } else {
            DispatchQueue.main.async(execute: teardown)
        }
    }

    private static let reconfigurationCallback: CGDisplayReconfigurationCallBack = { _, flags, userInfo in
        guard !flags.contains(.beginConfigurationFlag),
              let userInfo else { return }
        let relevant = flags.contains(.addFlag)
            || flags.contains(.removeFlag)
            || flags.contains(.enabledFlag)
            || flags.contains(.disabledFlag)
            || flags.contains(.setMainFlag)
        guard relevant else { return }
        let box = Unmanaged<CallbackBox>.fromOpaque(userInfo).takeUnretainedValue()
        box.invoke()
    }

    private func emitCurrent() {
        let handler = lock.withLock { onChange }
        guard let handler else { return }
        handler(Self.readDisplaySnapshot())
    }

    private static func readDisplaySnapshot() -> ZhiweiDisplaySnapshot {
        var displayCount: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return ZhiweiDisplaySnapshot()
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetOnlineDisplayList(displayCount, &ids, &displayCount) == .success else {
            return ZhiweiDisplaySnapshot()
        }
        let entries: [ZhiweiDisplayEntry] = ids.prefix(Int(displayCount)).map { displayID in
            let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
            let mode = CGDisplayCopyDisplayMode(displayID)
            let width = mode?.pixelWidth ?? Int(CGDisplayPixelsWide(displayID))
            let height = mode?.pixelHeight ?? Int(CGDisplayPixelsHigh(displayID))
            let hz: Int? = if let rate = mode?.refreshRate, rate >= 1.0 {
                Int(rate.rounded())
            } else {
                nil
            }
            return ZhiweiDisplayEntry(
                id: displayID,
                isBuiltIn: isBuiltIn,
                pixelWidth: width,
                pixelHeight: height,
                refreshRateHz: hz
            )
        }
        return ZhiweiDisplaySnapshot(displays: entries)
    }
}
