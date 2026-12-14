import CoreBluetooth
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
        onHeadsetsChanged: @escaping @Sendable ([ZhiweiBluetoothHeadsetTelemetry]) -> Void,
        onProximityCard: @escaping @Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void
    )
    func stopObserving()
    @discardableResult
    func setListeningMode(_ mode: JadeHeadsetListeningMode, forAddress address: String) -> Bool
}

// MARK: - Live Dual-Tier Bluetooth Headset Provider (IOBluetooth Bridge + CoreBluetooth Continuity + Zero-TCC SPBluetoothDataType)

/// Combines:
/// 1. Isolated ObjC `WeaveBluetoothHeadsetBridge` (`IOBluetoothDevice`: 1% L/R/Case battery, exact model PID, in-ear, ANC mode)
/// 2. Public `CoreBluetooth` (`CBCentralManager` Apple Continuity `0x004C / 0x07`: real-time charging ⚡ flags & lid-open proximity card)
/// 3. Zero-TCC fallback (`system_profiler SPBluetoothDataType -json`, ~51 ms on-demand when Bluetooth TCC is off/denied)
/// Zero idle polling (`0%` CPU when no BLE proximity advertisement or connection event arrives).
public final class LiveBluetoothHeadsetProvider: NSObject, @unchecked Sendable, ZhiweiBluetoothHeadsetProviding, CBCentralManagerDelegate {
    private struct CentralBox: @unchecked Sendable {
        let manager: CBCentralManager
    }

    private let lock = NSLock()
    private let bleQueue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.ble", qos: .utility)
    private let refreshQueue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.spbt", qos: .utility)

    private var centralManager: CBCentralManager?
    private var connectionToken: AnyObject?
    private var enhancedMode = false
    private var isObserving = false
    private var isRefreshInFlight = false

    private var cachedHeadsets: [ZhiweiBluetoothHeadsetTelemetry] = []
    private var latestBLEFrames: [UInt16: ZhiweiContinuityHeadsetFrame] = [:]
    private var lastProximityEmitAt: [UInt16: Date] = [:]
    private var lastLidStateByProduct: [UInt16: (isOpen: Bool, counter: UInt8)] = [:]

    private var onHeadsetsChanged: (@Sendable ([ZhiweiBluetoothHeadsetTelemetry]) -> Void)?
    private var onProximityCard: (@Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void)?

    public override init() {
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

    public func startObserving(
        enhancedMode: Bool,
        onHeadsetsChanged: @escaping @Sendable ([ZhiweiBluetoothHeadsetTelemetry]) -> Void,
        onProximityCard: @escaping @Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void
    ) {
        stopObserving()
        let auth = CBManager.authorization
        let canUseEnhanced = enhancedMode && auth != .denied && auth != .restricted

        lock.withLock {
            self.enhancedMode = canUseEnhanced
            self.isObserving = true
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

        requestRefresh(allowEnhancedBridge: canUseEnhanced)
    }

    public func stopObserving() {
        let (mgr, token): (CBCentralManager?, AnyObject?) = lock.withLock {
            let m = centralManager
            let t = connectionToken
            centralManager = nil
            connectionToken = nil
            isObserving = false
            enhancedMode = false
            onHeadsetsChanged = nil
            onProximityCard = nil
            return (m, t)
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
                rawHeadsets = records.map { rec in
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
                        vendorID: rec.vendorID == 0 ? nil : rec.vendorID,
                        productID: rec.productID == 0 ? nil : rec.productID,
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

            // Zero-TCC fallback (or supplement when IOBluetooth returned empty): on-demand `system_profiler` (~51 ms).
            if rawHeadsets.isEmpty {
                rawHeadsets = Self.readSystemProfilerHeadsets()
            }

            let now = Date()
            let (enriched, callback): ([ZhiweiBluetoothHeadsetTelemetry], (@Sendable ([ZhiweiBluetoothHeadsetTelemetry]) -> Void)?) = self.lock.withLock {
                let merged = rawHeadsets.map { hs -> ZhiweiBluetoothHeadsetTelemetry in
                    let frame = hs.productID.flatMap { self.latestBLEFrames[$0] }
                        ?? self.latestBLEFrames.values.first(where: { $0.modelInfo.silhouette == hs.silhouette })
                    return ZhiweiHeadsetStateReconciler.enrich(headset: hs, with: frame, now: now)
                }
                let changed = merged != self.cachedHeadsets
                self.cachedHeadsets = merged
                return (merged, (self.isObserving && changed) ? self.onHeadsetsChanged : nil)
            }
            callback?(enriched)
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
            if !central.isScanning {
                central.scanForPeripherals(
                    withServices: nil,
                    options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
                )
            }
            // Now that Bluetooth permission is granted, also attach IOBluetooth connect listener if not yet attached.
            let needsToken = lock.withLock { connectionToken == nil && isObserving }
            if needsToken && CBManager.authorization == .allowedAlways && WeaveBluetoothHeadsetBridge.isRuntimeSupported() {
                let token = WeaveBluetoothHeadsetBridge.startObservingConnections { [weak self] in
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
            requestRefresh(allowEnhancedBridge: true)
        } else if central.state == .unauthorized || central.state == .unsupported {
            // Seamlessly degrade to zero-TCC mode without nagging.
            requestRefresh(allowEnhancedBridge: false)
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
            (@Sendable ([ZhiweiBluetoothHeadsetTelemetry]) -> Void)?,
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
            headsetsCB(updatedHeadsets)
        }
        if let proximityTelemetry, let proximityCB {
            proximityCB(proximityTelemetry)
        }
    }

    // MARK: - Zero-TCC System Profiler Snapshot (~51 ms, On-Demand Only)

    private static func readSystemProfilerHeadsets() -> [ZhiweiBluetoothHeadsetTelemetry] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return []
        }
        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0, !data.isEmpty else { return [] }
        return ZhiweiSystemProfilerBluetoothParser.parseConnectedHeadsets(jsonData: data)
    }
}

// MARK: - Deterministic Mock Provider for Unit Tests & Smoke Harness

public final class MockZhiweiBluetoothHeadsetProvider: @unchecked Sendable, ZhiweiBluetoothHeadsetProviding {
    private let lock = NSLock()
    private var headsetsValue: [ZhiweiBluetoothHeadsetTelemetry]
    private var onChanged: (@Sendable ([ZhiweiBluetoothHeadsetTelemetry]) -> Void)?
    private var onProximity: (@Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void)?
    public var isEnhancedBridgeAuthorized = true
    public private(set) var isObserving = false
    public private(set) var enhancedModeActive = false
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
        onHeadsetsChanged: @escaping @Sendable ([ZhiweiBluetoothHeadsetTelemetry]) -> Void,
        onProximityCard: @escaping @Sendable (ZhiweiBluetoothHeadsetTelemetry) -> Void
    ) {
        lock.withLock {
            self.onChanged = onHeadsetsChanged
            self.onProximity = onProximityCard
            self.isObserving = true
            self.enhancedModeActive = enhancedMode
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
        let cb: (@Sendable ([ZhiweiBluetoothHeadsetTelemetry]) -> Void)? = lock.withLock {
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
        cb?(currentHeadsets())
        return true
    }

    public func emitHeadsets(_ next: [ZhiweiBluetoothHeadsetTelemetry]) {
        let cb = lock.withLock { () -> (@Sendable ([ZhiweiBluetoothHeadsetTelemetry]) -> Void)? in
            headsetsValue = next
            return onChanged
        }
        cb?(next)
    }

    public func emitProximity(_ record: ZhiweiBluetoothHeadsetTelemetry) {
        let cb = lock.withLock { onProximity }
        cb?(record)
    }
}
