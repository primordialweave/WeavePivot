import AppKit
import CoreBluetooth
import Darwin
import Foundation
import WeaveBluetoothHeadsetBridge
import WeavePluginKit

// MARK: - ADR-036 Bluetooth Headset Provider Protocol

public protocol ZhiweiBluetoothHeadsetProviding: Sendable {
    var isEnhancedBridgeAuthorized: Bool { get }
    func currentHeadsets() -> [ZhiweiBluetoothHeadsetTelemetry]
    func requestRefresh(allowEnhancedBridge: Bool)
    func startObserving(
        enhancedMode: Bool,
        requestAuthorizationIfNeeded: Bool,
        onHeadsetsChanged: @escaping @Sendable ([ZhiweiBluetoothHeadsetTelemetry], Bool) -> Void,
        onProximityCard: @escaping @Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void
    )
    func stopObserving()
    @discardableResult
    func setListeningMode(_ mode: JadeHeadsetListeningMode, forAddress address: String) -> Bool
}

public extension ZhiweiBluetoothHeadsetProviding {
    func startObserving(
        enhancedMode: Bool,
        onHeadsetsChanged: @escaping @Sendable ([ZhiweiBluetoothHeadsetTelemetry], Bool) -> Void,
        onProximityCard: @escaping @Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void
    ) {
        startObserving(
            enhancedMode: enhancedMode,
            requestAuthorizationIfNeeded: false,
            onHeadsetsChanged: onHeadsetsChanged,
            onProximityCard: onProximityCard
        )
    }
}

// MARK: - Live Dual-Tier Bluetooth Headset Provider (IOBluetooth Bridge + CoreBluetooth Continuity + Zero-TCC SPBluetoothDataType)

/// Combines:
/// 1. Isolated ObjC `WeaveBluetoothHeadsetBridge` (`IOBluetoothDevice`: 1% L/R/Case battery, exact model PID, in-ear, ANC mode)
/// 2. Public `CoreBluetooth` (`CBCentralManager` Apple Continuity `0x004C / 0x07`: event-triggered short burst scan for charging ⚡ flags & lid-open proximity card)
/// 3. Zero-TCC fallback (`system_profiler SPBluetoothDataType -json`, ~51 ms bounded on-demand when Bluetooth TCC is off/denied)
/// Zero idle polling (`0%` CPU and zero `bluetoothd` wakeups once each bounded BLE burst window completes).
public final class LiveBluetoothHeadsetProvider: NSObject, @unchecked Sendable, ZhiweiBluetoothHeadsetProviding, CBCentralManagerDelegate {
    private struct CentralBox: @unchecked Sendable {
        let manager: CBCentralManager
    }

    public static let defaultBLEBurstScanDuration: TimeInterval = 8.0
    public static let defaultSystemProfilerTimeout: TimeInterval = 4.0

    private let lock = NSLock()
    private let bleQueue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.ble", qos: .utility)
    private let refreshQueue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.spbt", qos: .utility)
    private let bleBurstScanDuration: TimeInterval
    private let systemProfilerTimeout: TimeInterval

    private var centralManager: CBCentralManager?
    private var connectionToken: AnyObject?
    private var wakeObserver: NSObjectProtocol?
    private var bleStopScanWorkItem: DispatchWorkItem?
    private var enhancedMode = false
    private var isObserving = false
    private var isRefreshInFlight = false

    private var cachedHeadsets: [ZhiweiBluetoothHeadsetTelemetry] = []
    private var latestBLEFrames: [UInt16: ZhiweiContinuityHeadsetFrame] = [:]
    private var lastProximityEmitAt: [UInt16: Date] = [:]
    private var lastLidStateByProduct: [UInt16: (isOpen: Bool, counter: UInt8)] = [:]

    private var onHeadsetsChanged: (@Sendable ([ZhiweiBluetoothHeadsetTelemetry], Bool) -> Void)?
    private var onProximityCard: (@Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void)?

    public override init() {
        self.bleBurstScanDuration = Self.defaultBLEBurstScanDuration
        self.systemProfilerTimeout = Self.defaultSystemProfilerTimeout
        super.init()
    }

    public init(
        bleBurstScanDuration: TimeInterval,
        systemProfilerTimeout: TimeInterval = LiveBluetoothHeadsetProvider.defaultSystemProfilerTimeout
    ) {
        self.bleBurstScanDuration = max(0.5, bleBurstScanDuration)
        self.systemProfilerTimeout = max(0.2, systemProfilerTimeout)
        super.init()
    }

    deinit {
        stopObserving()
    }

    public var isEnhancedBridgeAuthorized: Bool {
        CBManager.authorization == .allowedAlways
    }

    public func currentHeadsets() -> [ZhiweiBluetoothHeadsetTelemetry] {
        lock.withLock { cachedHeadsets }
    }

    /// Returns whether CoreBluetooth (`CBCentralManager`) may be instantiated without triggering
    /// an unsolicited macOS Bluetooth permission popup during cold launch.
    public static func shouldInstantiateCentralManager(
        enhancedMode: Bool,
        authorization: CBManagerAuthorization,
        requestAuthorizationIfNeeded: Bool
    ) -> Bool {
        guard enhancedMode else { return false }
        switch authorization {
        case .allowedAlways:
            return true
        case .notDetermined:
            return requestAuthorizationIfNeeded
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    public func startObserving(
        enhancedMode: Bool,
        requestAuthorizationIfNeeded: Bool,
        onHeadsetsChanged: @escaping @Sendable ([ZhiweiBluetoothHeadsetTelemetry], Bool) -> Void,
        onProximityCard: @escaping @Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void
    ) {
        stopObserving()
        let auth = CBManager.authorization
        let canUseEnhanced = Self.shouldInstantiateCentralManager(
            enhancedMode: enhancedMode,
            authorization: auth,
            requestAuthorizationIfNeeded: requestAuthorizationIfNeeded
        )

        let wakeObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            let useEnhanced = self.lock.withLock { self.isObserving && self.enhancedMode }
            if useEnhanced {
                self.scheduleBLEBurstScan()
            }
            self.requestRefreshInternal(allowEnhancedBridge: useEnhanced, isInitialBaseline: false)
        }

        lock.withLock {
            self.enhancedMode = canUseEnhanced
            self.isObserving = true
            self.wakeObserver = wakeObs
            self.onHeadsetsChanged = onHeadsetsChanged
            self.onProximityCard = onProximityCard
        }

        if canUseEnhanced {
            let mgr = CBCentralManager(
                delegate: self,
                queue: bleQueue,
                options: [CBCentralManagerOptionShowPowerAlertKey: false]
            )
            let token: AnyObject? = if auth == .allowedAlways && WeaveBluetoothHeadsetBridge.isRuntimeSupported() {
                WeaveBluetoothHeadsetBridge.startObservingConnections { [weak self] in
                    self?.scheduleBLEBurstScan()
                    self?.requestRefresh(allowEnhancedBridge: true)
                } as AnyObject?
            } else {
                nil
            }
            let keep: Bool = lock.withLock {
                guard isObserving else { return false }
                self.centralManager = mgr
                self.connectionToken = token
                return true
            }
            if !keep {
                mgr.stopScan()
                mgr.delegate = nil
                WeaveBluetoothHeadsetBridge.stopObservingConnections(token)
                return
            }
        }

        requestRefreshInternal(allowEnhancedBridge: canUseEnhanced, isInitialBaseline: true)
    }

    public func stopObserving() {
        let (mgr, token, wakeObs, stopWork): (CBCentralManager?, AnyObject?, NSObjectProtocol?, DispatchWorkItem?) = lock.withLock {
            let m = centralManager
            let t = connectionToken
            let w = wakeObserver
            let s = bleStopScanWorkItem
            centralManager = nil
            connectionToken = nil
            wakeObserver = nil
            bleStopScanWorkItem = nil
            isObserving = false
            enhancedMode = false
            onHeadsetsChanged = nil
            onProximityCard = nil
            return (m, t, w, s)
        }
        stopWork?.cancel()
        if let wakeObs {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObs)
        }
        if let mgr {
            let box = CentralBox(manager: mgr)
            bleQueue.async {
                if box.manager.isScanning {
                    box.manager.stopScan()
                }
                box.manager.delegate = nil
            }
        }
        WeaveBluetoothHeadsetBridge.stopObservingConnections(token)
    }

    public func requestRefresh(allowEnhancedBridge: Bool) {
        if allowEnhancedBridge {
            scheduleBLEBurstScan()
        }
        requestRefreshInternal(allowEnhancedBridge: allowEnhancedBridge, isInitialBaseline: false)
    }

    /// Arms a short, bounded BLE Continuity scan window on `bleQueue` and guarantees `stopScan()`
    /// once `bleBurstScanDuration` elapses so idle sessions incur zero `bluetoothd` wakeups.
    private func scheduleBLEBurstScan() {
        let duration = bleBurstScanDuration
        bleQueue.async { [weak self] in
            guard let self else { return }
            let central: CBCentralManager? = self.lock.withLock {
                guard self.isObserving, self.enhancedMode else { return nil }
                return self.centralManager
            }
            guard let central, central.state == .poweredOn else { return }
            if !central.isScanning {
                central.scanForPeripherals(
                    withServices: nil,
                    options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
                )
            }
            let stopWork = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let activeCentral = self.lock.withLock { self.centralManager }
                if let activeCentral, activeCentral.isScanning {
                    activeCentral.stopScan()
                }
            }
            self.lock.withLock {
                self.bleStopScanWorkItem?.cancel()
                self.bleStopScanWorkItem = stopWork
            }
            self.bleQueue.asyncAfter(deadline: .now() + duration, execute: stopWork)
        }
    }

    private func requestRefreshInternal(allowEnhancedBridge: Bool, isInitialBaseline: Bool) {
        let shouldStart: Bool = lock.withLock {
            guard !isRefreshInFlight else { return false }
            isRefreshInFlight = true
            return true
        }
        guard shouldStart else { return }

        refreshQueue.async { [weak self] in
            guard let self else { return }
            defer {
                self.lock.withLock { self.isRefreshInFlight = false }
            }

            let useBridge = allowEnhancedBridge
                && CBManager.authorization == .allowedAlways
                && WeaveBluetoothHeadsetBridge.isRuntimeSupported()

            var rawHeadsets: [ZhiweiBluetoothHeadsetTelemetry] = []
            if useBridge {
                let records = WeaveBluetoothHeadsetBridge.connectedHeadsets()
                rawHeadsets = records.compactMap { rec in
                    let vid = rec.vendorID == 0 ? nil : rec.vendorID
                    let pid = rec.productID == 0 ? nil : rec.productID
                    if ZhiweiHeadsetModelCatalog.isNonAudioHIDPeripheral(vendorID: vid, productID: pid, name: rec.name) {
                        return nil
                    }
                    let left = rec.batteryLeft >= 0 ? Int(rec.batteryLeft) : nil
                    let right = rec.batteryRight >= 0 ? Int(rec.batteryRight) : nil
                    let box = rec.batteryCase >= 0 ? Int(rec.batteryCase) : nil
                    let single: Int? = if left == nil && right == nil {
                        rec.batterySingle >= 0
                            ? Int(rec.batterySingle)
                            : (rec.batteryCombined >= 0 ? Int(rec.batteryCombined) : nil)
                    } else {
                        nil
                    }
                    let id = rec.address.isEmpty ? "bt:\(rec.name.lowercased())" : "bt:\(rec.address.lowercased())"
                    return ZhiweiBluetoothHeadsetTelemetry(
                        id: id,
                        address: rec.address.isEmpty ? nil : rec.address,
                        name: rec.name,
                        vendorID: vid,
                        productID: pid,
                        isConnected: rec.isConnected,
                        singlePercent: single,
                        leftPercent: left,
                        rightPercent: right,
                        casePercent: box,
                        isLeftInEar: rec.hasInEarInfo ? rec.primaryInEar : nil,
                        isRightInEar: rec.hasInEarInfo ? rec.secondaryInEar : nil,
                        supportsANC: rec.supportsANC,
                        listeningMode: JadeHeadsetListeningMode(rawValue: Int(rec.listeningMode))
                    )
                }
            }

            // Zero-TCC fallback (or supplement when IOBluetooth returned empty): bounded on-demand `system_profiler` (~51 ms).
            if rawHeadsets.isEmpty {
                rawHeadsets = Self.readSystemProfilerHeadsets(timeoutSeconds: self.systemProfilerTimeout)
            }

            let now = Date()
            let (enriched, callback): ([ZhiweiBluetoothHeadsetTelemetry], (@Sendable ([ZhiweiBluetoothHeadsetTelemetry], Bool) -> Void)?) = self.lock.withLock {
                let merged = rawHeadsets.map { hs -> ZhiweiBluetoothHeadsetTelemetry in
                    let frame = hs.productID.flatMap { self.latestBLEFrames[$0] }
                        ?? self.latestBLEFrames.values.first(where: { $0.modelInfo.silhouette == hs.silhouette })
                    return ZhiweiHeadsetStateReconciler.enrich(headset: hs, with: frame, now: now)
                }
                let changed = merged != self.cachedHeadsets
                self.cachedHeadsets = merged
                return (merged, (self.isObserving && (changed || isInitialBaseline)) ? self.onHeadsetsChanged : nil)
            }
            callback?(enriched, isInitialBaseline)
        }
    }

    @discardableResult
    public func setListeningMode(_ mode: JadeHeadsetListeningMode, forAddress address: String) -> Bool {
        guard CBManager.authorization == .allowedAlways,
              WeaveBluetoothHeadsetBridge.isRuntimeSupported() else {
            return false
        }
        let ok = WeaveBluetoothHeadsetBridge.setListeningMode(UInt8(mode.rawValue), forAddress: address)
        if ok {
            requestRefresh(allowEnhancedBridge: true)
        }
        return ok
    }

    // MARK: - CBCentralManagerDelegate (Public CoreBluetooth Continuity Scanner)

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let shouldScan = lock.withLock { isObserving && enhancedMode }
        guard shouldScan else { return }
        if central.state == .poweredOn {
            scheduleBLEBurstScan()
            // Now that Bluetooth permission is granted, also attach IOBluetooth connect listener if not yet attached.
            let needsToken = lock.withLock { connectionToken == nil && isObserving }
            if needsToken && CBManager.authorization == .allowedAlways && WeaveBluetoothHeadsetBridge.isRuntimeSupported() {
                let token = WeaveBluetoothHeadsetBridge.startObservingConnections { [weak self] in
                    self?.scheduleBLEBurstScan()
                    self?.requestRefresh(allowEnhancedBridge: true)
                } as AnyObject?
                let keep: Bool = lock.withLock {
                    guard isObserving else { return false }
                    connectionToken = token
                    return true
                }
                if !keep {
                    WeaveBluetoothHeadsetBridge.stopObservingConnections(token)
                }
            }
            requestRefreshInternal(allowEnhancedBridge: true, isInitialBaseline: true)
        } else if central.state == .unauthorized || central.state == .unsupported {
            // Seamlessly degrade to zero-TCC mode without nagging.
            requestRefreshInternal(allowEnhancedBridge: false, isInitialBaseline: true)
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        _ = central
        _ = peripheral
        let rssiValue = RSSI.intValue
        // Ignore unknown RSSI (127) and far-away devices (`< -72 dBm`).
        guard rssiValue < 0, rssiValue >= -72,
              let mfg = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data else {
            return
        }
        let now = Date()
        guard let frame = ZhiweiAppleContinuityBLEParser.parse(manufacturerData: mfg, rssi: rssiValue, now: now) else {
            return
        }

        let (updatedHeadsets, headsetsCB, proximityTelemetry, proximityCB): (
            [ZhiweiBluetoothHeadsetTelemetry]?,
            (@Sendable ([ZhiweiBluetoothHeadsetTelemetry], Bool) -> Void)?,
            ZhiweiBluetoothHeadsetTelemetry?,
            (@Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void)?
        ) = lock.withLock {
            guard isObserving else { return (nil, nil, nil, nil) }
            latestBLEFrames[frame.productID] = frame

            // 1. Live-enrich any already connected headset with fresh charging ⚡ flags & missing case battery.
            var didEnrichConnected = false
            var matchedConnected: ZhiweiBluetoothHeadsetTelemetry?
            for idx in cachedHeadsets.indices {
                let existing = cachedHeadsets[idx]
                let enriched = ZhiweiHeadsetStateReconciler.enrich(headset: existing, with: frame, now: now)
                if enriched != existing {
                    cachedHeadsets[idx] = enriched
                    didEnrichConnected = true
                }
                if existing.productID == frame.productID || existing.silhouette == frame.modelInfo.silhouette {
                    matchedConnected = cachedHeadsets[idx]
                }
            }

            // 2. Proximity lid-open trigger (strong close-range RSSI >= -64 dBm + fresh lid-open edge or counter step).
            let prevLid = lastLidStateByProduct[frame.productID]
            lastLidStateByProduct[frame.productID] = (frame.isLidOpen, frame.lidOpenCounter)

            let lidOpenedEdge = frame.isLidOpen && (prevLid == nil || prevLid?.isOpen == false || prevLid?.counter != frame.lidOpenCounter)
            let lastEmit = lastProximityEmitAt[frame.productID]
            let cooldownElapsed = lastEmit.map { now.timeIntervalSince($0) >= 18.0 } ?? true

            var proxRecord: ZhiweiBluetoothHeadsetTelemetry?
            if frame.isLidOpen && rssiValue >= -64 && (lidOpenedEdge || cooldownElapsed) {
                lastProximityEmitAt[frame.productID] = now
                if let connected = matchedConnected {
                    proxRecord = ZhiweiBluetoothHeadsetTelemetry(
                        id: connected.id,
                        address: connected.address,
                        name: connected.name,
                        vendorID: connected.vendorID ?? ZhiweiHeadsetModelCatalog.appleVendorID,
                        productID: connected.productID ?? frame.productID,
                        modelName: connected.modelName,
                        silhouette: connected.silhouette,
                        isConnected: true,
                        singlePercent: connected.singlePercent ?? frame.singlePercent,
                        leftPercent: connected.leftPercent ?? frame.leftPercent,
                        rightPercent: connected.rightPercent ?? frame.rightPercent,
                        casePercent: connected.casePercent ?? frame.casePercent,
                        isSingleCharging: connected.isSingleCharging || frame.isSingleCharging,
                        isLeftCharging: connected.isLeftCharging || frame.isLeftCharging,
                        isRightCharging: connected.isRightCharging || frame.isRightCharging,
                        isCaseCharging: connected.isCaseCharging || frame.isCaseCharging,
                        isLeftInEar: connected.isLeftInEar ?? frame.isLeftInEar,
                        isRightInEar: connected.isRightInEar ?? frame.isRightInEar,
                        supportsANC: connected.supportsANC,
                        listeningMode: connected.listeningMode,
                        isProximityLidOpen: true,
                        updatedAt: now
                    )
                } else {
                    proxRecord = ZhiweiBluetoothHeadsetTelemetry(
                        id: "ble:\(frame.productID)",
                        address: nil,
                        name: frame.modelInfo.modelName,
                        vendorID: ZhiweiHeadsetModelCatalog.appleVendorID,
                        productID: frame.productID,
                        modelName: frame.modelInfo.modelName,
                        silhouette: frame.modelInfo.silhouette,
                        isConnected: false,
                        singlePercent: frame.singlePercent,
                        leftPercent: frame.leftPercent,
                        rightPercent: frame.rightPercent,
                        casePercent: frame.casePercent,
                        isSingleCharging: frame.isSingleCharging,
                        isLeftCharging: frame.isLeftCharging,
                        isRightCharging: frame.isRightCharging,
                        isCaseCharging: frame.isCaseCharging,
                        isLeftInEar: frame.isLeftInEar,
                        isRightInEar: frame.isRightInEar,
                        supportsANC: false,
                        listeningMode: nil,
                        isProximityLidOpen: true,
                        updatedAt: now
                    )
                }
            }

            return (
                didEnrichConnected ? cachedHeadsets : nil,
                didEnrichConnected ? onHeadsetsChanged : nil,
                proxRecord,
                proxRecord != nil ? onProximityCard : nil
            )
        }

        if let updatedHeadsets, let headsetsCB {
            headsetsCB(updatedHeadsets, false)
        }
        if let proximityTelemetry, let proximityCB {
            proximityCB(proximityTelemetry)
        }
    }

    // MARK: - Zero-TCC System Profiler Snapshot (~51 ms, Bounded On-Demand Only)

    private final class TimeoutFlagBox: @unchecked Sendable {
        private let lock = NSLock()
        private var timedOut = false

        func markTimedOut() {
            lock.withLock { timedOut = true }
        }

        var isTimedOut: Bool {
            lock.withLock { timedOut }
        }
    }

    public static func runBoundedProcess(
        executableURL: URL,
        arguments: [String],
        timeoutSeconds: TimeInterval
    ) -> Data? {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            try? pipe.fileHandleForReading.close()
            try? pipe.fileHandleForWriting.close()
            return nil
        }
        try? pipe.fileHandleForWriting.close()

        let flag = TimeoutFlagBox()
        let boundedTimeout = max(0.05, timeoutSeconds)
        let watchdog = DispatchWorkItem {
            flag.markTimedOut()
            guard process.isRunning else { return }
            process.terminate()
            let pid = process.processIdentifier
            if pid > 0 {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(150)) {
                    if process.isRunning {
                        _ = Darwin.kill(pid, SIGKILL)
                    }
                }
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + boundedTimeout, execute: watchdog)
        defer {
            watchdog.cancel()
            try? pipe.fileHandleForReading.close()
        }

        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        guard !flag.isTimedOut, process.terminationStatus == 0, !data.isEmpty else {
            return nil
        }
        return data
    }

    private static func readSystemProfilerHeadsets(timeoutSeconds: TimeInterval) -> [ZhiweiBluetoothHeadsetTelemetry] {
        guard let data = runBoundedProcess(
            executableURL: URL(fileURLWithPath: "/usr/sbin/system_profiler"),
            arguments: ["SPBluetoothDataType", "-json"],
            timeoutSeconds: timeoutSeconds
        ) else {
            return []
        }
        return ZhiweiSystemProfilerBluetoothParser.parseConnectedHeadsets(jsonData: data)
    }
}

// MARK: - Deterministic Mock Provider for Unit Tests & Smoke Harness

public final class MockZhiweiBluetoothHeadsetProvider: @unchecked Sendable, ZhiweiBluetoothHeadsetProviding {
    private let lock = NSLock()
    private var headsetsValue: [ZhiweiBluetoothHeadsetTelemetry]
    private var onChanged: (@Sendable ([ZhiweiBluetoothHeadsetTelemetry], Bool) -> Void)?
    private var onProximity: (@Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void)?
    public var isEnhancedBridgeAuthorized = true
    public private(set) var isObserving = false
    public private(set) var enhancedModeActive = false
    public private(set) var lastRequestedAuthorizationIfNeeded = false
    public private(set) var startCount = 0
    public private(set) var lastSetListeningMode: (mode: JadeHeadsetListeningMode, address: String)?

    public init(headsets: [ZhiweiBluetoothHeadsetTelemetry] = []) {
        self.headsetsValue = headsets
    }

    public func currentHeadsets() -> [ZhiweiBluetoothHeadsetTelemetry] {
        lock.withLock { headsetsValue }
    }

    public func requestRefresh(allowEnhancedBridge: Bool) {
        _ = allowEnhancedBridge
    }

    public func startObserving(
        enhancedMode: Bool,
        requestAuthorizationIfNeeded: Bool,
        onHeadsetsChanged: @escaping @Sendable ([ZhiweiBluetoothHeadsetTelemetry], Bool) -> Void,
        onProximityCard: @escaping @Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void
    ) {
        lock.withLock {
            self.onChanged = onHeadsetsChanged
            self.onProximity = onProximityCard
            self.isObserving = true
            self.enhancedModeActive = enhancedMode
            self.lastRequestedAuthorizationIfNeeded = requestAuthorizationIfNeeded
            self.startCount += 1
        }
    }

    public func stopObserving() {
        lock.withLock {
            self.onChanged = nil
            self.onProximity = nil
            self.isObserving = false
            self.enhancedModeActive = false
        }
    }

    @discardableResult
    public func setListeningMode(_ mode: JadeHeadsetListeningMode, forAddress address: String) -> Bool {
        let cb: (@Sendable ([ZhiweiBluetoothHeadsetTelemetry], Bool) -> Void)? = lock.withLock {
            lastSetListeningMode = (mode, address)
            headsetsValue = headsetsValue.map { hs in
                guard hs.address == address else { return hs }
                return ZhiweiBluetoothHeadsetTelemetry(
                    id: hs.id,
                    address: hs.address,
                    name: hs.name,
                    vendorID: hs.vendorID,
                    productID: hs.productID,
                    modelName: hs.modelName,
                    silhouette: hs.silhouette,
                    isConnected: hs.isConnected,
                    singlePercent: hs.singlePercent,
                    leftPercent: hs.leftPercent,
                    rightPercent: hs.rightPercent,
                    casePercent: hs.casePercent,
                    isSingleCharging: hs.isSingleCharging,
                    isLeftCharging: hs.isLeftCharging,
                    isRightCharging: hs.isRightCharging,
                    isCaseCharging: hs.isCaseCharging,
                    isLeftInEar: hs.isLeftInEar,
                    isRightInEar: hs.isRightInEar,
                    supportsANC: hs.supportsANC,
                    listeningMode: mode,
                    isProximityLidOpen: hs.isProximityLidOpen,
                    updatedAt: Date()
                )
            }
            return onChanged
        }
        cb?(currentHeadsets(), false)
        return true
    }

    public func emitHeadsets(_ next: [ZhiweiBluetoothHeadsetTelemetry], isInitialBaseline: Bool = false) {
        let cb = lock.withLock { () -> (@Sendable ([ZhiweiBluetoothHeadsetTelemetry], Bool) -> Void)? in
            headsetsValue = next
            return onChanged
        }
        cb?(next, isInitialBaseline)
    }

    public func emitProximity(_ record: ZhiweiBluetoothHeadsetTelemetry) {
        let cb = lock.withLock { onProximity }
        cb?(record)
    }
}
