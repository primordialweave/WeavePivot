import AudioToolbox
import CoreAudio
import CoreGraphics
import CoreMediaIO
import Darwin
import Foundation
import IOKit
import IOKit.ps
import Network
import WeavePluginKit

// MARK: - Provider Protocols (Zero-Side-Effect Testability)

public protocol ZhiweiPowerProviding: Sendable {
    func currentSnapshot() -> ZhiweiPowerSnapshot
    func startObserving(onChange: @escaping @Sendable (ZhiweiPowerSnapshot) -> Void)
    func stopObserving()
}

public protocol ZhiweiAudioProviding: Sendable {
    func currentSnapshot() -> ZhiweiAudioSnapshot
    func startObserving(onChange: @escaping @Sendable (ZhiweiAudioSnapshot) -> Void)
    func stopObserving()
    @discardableResult func setOutputVolume(_ volume: Double) -> ZhiweiAudioSnapshot
    @discardableResult func toggleOutputMute() -> ZhiweiAudioSnapshot
    @discardableResult func toggleMicrophoneMute() -> ZhiweiAudioSnapshot
    @discardableResult func selectOutputDevice(id: String) -> ZhiweiAudioSnapshot
}

public protocol ZhiweiCameraProviding: Sendable {
    func currentSnapshot() -> ZhiweiCameraSnapshot
    func startObserving(onChange: @escaping @Sendable (ZhiweiCameraSnapshot) -> Void)
    func stopObserving()
}

public protocol ZhiweiDownloadProviding: Sendable {
    func currentEntries() -> [ZhiweiDownloadEntry]
    func startObserving(onChange: @escaping @Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)
    func stopObserving()
    func clearCompleted() -> [ZhiweiDownloadEntry]
}

public protocol ZhiweiPeripheralBatteryProviding: Sendable {
    func currentEntries() -> [ZhiweiPeripheralBatteryEntry]
    func startObserving(onChange: @escaping @Sendable ([ZhiweiPeripheralBatteryEntry]) -> Void)
    func stopObserving()
}

public protocol ZhiweiNetworkProviding: Sendable {
    func currentSnapshot() -> ZhiweiNetworkSnapshot
    func startObserving(onChange: @escaping @Sendable (ZhiweiNetworkSnapshot) -> Void)
    func stopObserving()
}

public protocol ZhiweiDisplayProviding: Sendable {
    func currentSnapshot() -> ZhiweiDisplaySnapshot
    func startObserving(onChange: @escaping @Sendable (ZhiweiDisplaySnapshot) -> Void)
    func stopObserving()
}

// MARK: - 1. Live Public IOKit Power Provider

public final class LiveIOKitPowerProvider: @unchecked Sendable, ZhiweiPowerProviding {
    private let lock = NSLock()
    private var runLoopSource: CFRunLoopSource?
    private var lowPowerObserver: NSObjectProtocol?
    private var onChange: (@Sendable (ZhiweiPowerSnapshot) -> Void)?

    public init() {}

    deinit {
        stopObserving()
    }

    public func currentSnapshot() -> ZhiweiPowerSnapshot {
        Self.readPowerSnapshot()
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiPowerSnapshot) -> Void) {
        stopObserving()
        let observer = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.emitCurrent()
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let provider = Unmanaged<LiveIOKitPowerProvider>.fromOpaque(ctx).takeUnretainedValue()
            provider.emitCurrent()
        }, context)?.takeRetainedValue()

        lock.withLock {
            self.onChange = onChange
            self.lowPowerObserver = observer
            self.runLoopSource = source
        }
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    public func stopObserving() {
        let (source, observer): (CFRunLoopSource?, NSObjectProtocol?) = lock.withLock {
            let s = runLoopSource
            let o = lowPowerObserver
            runLoopSource = nil
            lowPowerObserver = nil
            onChange = nil
            return (s, o)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
        }
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func emitCurrent() {
        let handler = lock.withLock { onChange }
        guard let handler else { return }
        handler(Self.readPowerSnapshot())
    }

    private static func readPowerSnapshot() -> ZhiweiPowerSnapshot {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return ZhiweiPowerSnapshot(
                hasBattery: false,
                percentage: nil,
                isCharging: false,
                isPluggedIn: true,
                isLowPowerMode: lowPower,
                timeRemainingMinutes: nil
            )
        }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey as String] as? String
            guard type == (kIOPSInternalBatteryType as String) else { continue }
            let currentCap = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0
            let maxCap = max(1, desc[kIOPSMaxCapacityKey as String] as? Int ?? 100)
            let pct = min(100, max(0, Int((Double(currentCap) / Double(maxCap) * 100.0).rounded())))
            let powerSourceState = desc[kIOPSPowerSourceStateKey as String] as? String
            let isPluggedIn = powerSourceState == (kIOPSACPowerValue as String)
            let isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let timeToCharge = desc[kIOPSTimeToFullChargeKey as String] as? Int
            let timeToEmpty = desc[kIOPSTimeToEmptyKey as String] as? Int
            let remaining: Int? = if isCharging {
                (timeToCharge ?? -1) > 0 ? timeToCharge : nil
            } else if !isPluggedIn {
                (timeToEmpty ?? -1) > 0 ? timeToEmpty : nil
            } else {
                nil
            }
            return ZhiweiPowerSnapshot(
                hasBattery: true,
                percentage: pct,
                isCharging: isCharging,
                isPluggedIn: isPluggedIn,
                isLowPowerMode: lowPower,
                timeRemainingMinutes: remaining
            )
        }

        return ZhiweiPowerSnapshot(
            hasBattery: false,
            percentage: nil,
            isCharging: false,
            isPluggedIn: true,
            isLowPowerMode: lowPower,
            timeRemainingMinutes: nil
        )
    }
}

// MARK: - 2. Live Public CoreAudio Provider (Volume + Output Routing + Mic In-Use & Mute)

public final class LiveCoreAudioProvider: @unchecked Sendable, ZhiweiAudioProviding {
    private struct ListenerRegistration {
        let objectID: AudioObjectID
        var address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.coreaudio", qos: .utility)
    private var listeners: [ListenerRegistration] = []
    private var onChange: (@Sendable (ZhiweiAudioSnapshot) -> Void)?
    private var isObserving = false

    public init() {}

    deinit {
        stopObserving()
    }

    public func currentSnapshot() -> ZhiweiAudioSnapshot {
        Self.readAudioSnapshot()
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiAudioSnapshot) -> Void) {
        stopObserving()
        lock.withLock {
            self.onChange = onChange
            self.isObserving = true
        }
        rebuildListeners()
    }

    public func stopObserving() {
        let removed: [ListenerRegistration] = lock.withLock {
            isObserving = false
            onChange = nil
            let copy = listeners
            listeners.removeAll()
            return copy
        }
        for var entry in removed {
            AudioObjectRemovePropertyListenerBlock(entry.objectID, &entry.address, queue, entry.block)
        }
    }

    @discardableResult
    public func setOutputVolume(_ volume: Double) -> ZhiweiAudioSnapshot {
        let clamped = Float32(min(1.0, max(0.0, volume)))
        let deviceID = Self.defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice)
        if deviceID != kAudioObjectUnknown {
            var value = clamped
            let size = UInt32(MemoryLayout<Float32>.size)
            var virtualAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectHasProperty(deviceID, &virtualAddr) {
                _ = AudioObjectSetPropertyData(deviceID, &virtualAddr, 0, nil, size, &value)
            } else {
                for element in [UInt32(kAudioObjectPropertyElementMain), 1, 2] {
                    var scalarAddr = AudioObjectPropertyAddress(
                        mSelector: kAudioDevicePropertyVolumeScalar,
                        mScope: kAudioDevicePropertyScopeOutput,
                        mElement: element
                    )
                    if AudioObjectHasProperty(deviceID, &scalarAddr) {
                        _ = AudioObjectSetPropertyData(deviceID, &scalarAddr, 0, nil, size, &value)
                    }
                }
            }
            if clamped > 0.001 {
                Self.setMute(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput, muted: false)
            }
        }
        let snap = Self.readAudioSnapshot()
        emit(snap)
        return snap
    }

    @discardableResult
    public func toggleOutputMute() -> ZhiweiAudioSnapshot {
        let deviceID = Self.defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice)
        if deviceID != kAudioObjectUnknown {
            let currentlyMuted = Self.isMuted(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)
            Self.setMute(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput, muted: !currentlyMuted)
        }
        let snap = Self.readAudioSnapshot()
        emit(snap)
        return snap
    }

    @discardableResult
    public func toggleMicrophoneMute() -> ZhiweiAudioSnapshot {
        let deviceID = Self.defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice)
        if deviceID != kAudioObjectUnknown {
            let currentlyMuted = Self.isMuted(deviceID: deviceID, scope: kAudioDevicePropertyScopeInput)
            Self.setMute(deviceID: deviceID, scope: kAudioDevicePropertyScopeInput, muted: !currentlyMuted)
        }
        let snap = Self.readAudioSnapshot()
        emit(snap)
        return snap
    }

    @discardableResult
    public func selectOutputDevice(id: String) -> ZhiweiAudioSnapshot {
        if let rawID = UInt32(id), rawID != kAudioObjectUnknown {
            var target = AudioDeviceID(rawID)
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectSetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                0,
                nil,
                UInt32(MemoryLayout<AudioDeviceID>.size),
                &target
            )
            if lock.withLock({ isObserving }) {
                rebuildListeners()
            }
        }
        let snap = Self.readAudioSnapshot()
        emit(snap)
        return snap
    }

    private func rebuildListeners() {
        let old: [ListenerRegistration] = lock.withLock {
            let copy = listeners
            listeners.removeAll()
            return copy
        }
        for var entry in old {
            AudioObjectRemovePropertyListenerBlock(entry.objectID, &entry.address, queue, entry.block)
        }
        guard lock.withLock({ isObserving }) else { return }

        var fresh: [ListenerRegistration] = []

        func add(
            objectID: AudioObjectID,
            selector: AudioObjectPropertySelector,
            scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
            element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain,
            rebuildsTree: Bool = false
        ) {
            var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
            guard AudioObjectHasProperty(objectID, &addr) else { return }
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                guard let self else { return }
                if rebuildsTree {
                    self.rebuildListeners()
                }
                self.emit(Self.readAudioSnapshot())
            }
            if AudioObjectAddPropertyListenerBlock(objectID, &addr, queue, block) == noErr {
                fresh.append(ListenerRegistration(objectID: objectID, address: addr, block: block))
            }
        }

        let sysID = AudioObjectID(kAudioObjectSystemObject)
        add(objectID: sysID, selector: kAudioHardwarePropertyDevices, rebuildsTree: true)
        add(objectID: sysID, selector: kAudioHardwarePropertyDefaultOutputDevice, rebuildsTree: true)
        add(objectID: sysID, selector: kAudioHardwarePropertyDefaultInputDevice, rebuildsTree: true)

        let defaultOut = Self.defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice)
        if defaultOut != kAudioObjectUnknown {
            add(objectID: defaultOut, selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
            for element in [UInt32(kAudioObjectPropertyElementMain), 1, 2] {
                add(objectID: defaultOut, selector: kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: element)
                add(objectID: defaultOut, selector: kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput, element: element)
            }
        }

        let defaultIn = Self.defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice)
        if defaultIn != kAudioObjectUnknown {
            for element in [UInt32(kAudioObjectPropertyElementMain), 1, 2] {
                add(objectID: defaultIn, selector: kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeInput, element: element)
            }
        }

        for deviceID in Self.allDeviceIDs() where Self.hasStreams(deviceID: deviceID, scope: kAudioDevicePropertyScopeInput) {
            add(objectID: deviceID, selector: kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal)
        }

        let stillObserving: Bool = lock.withLock {
            guard isObserving else { return false }
            listeners = fresh
            return true
        }
        if !stillObserving {
            for var entry in fresh {
                AudioObjectRemovePropertyListenerBlock(entry.objectID, &entry.address, queue, entry.block)
            }
        }
    }

    private func emit(_ snapshot: ZhiweiAudioSnapshot) {
        let handler = lock.withLock { onChange }
        handler?(snapshot)
    }

    private static func readAudioSnapshot() -> ZhiweiAudioSnapshot {
        let defaultOut = defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice)
        let defaultIn = defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice)
        let devices = allDeviceIDs()

        let outputDevices: [JadeLivePulseAudioDevice] = devices.compactMap { devID in
            guard hasStreams(deviceID: devID, scope: kAudioDevicePropertyScopeOutput),
                  let name = deviceName(deviceID: devID), !name.isEmpty else {
                return nil
            }
            return JadeLivePulseAudioDevice(
                id: String(devID),
                name: name,
                isDefault: devID == defaultOut,
                transport: deviceTransport(deviceID: devID)
            )
        }

        let outputName = (defaultOut != kAudioObjectUnknown ? deviceName(deviceID: defaultOut) : nil)
            ?? outputDevices.first?.name
            ?? ""
        let outputVolume = defaultOut != kAudioObjectUnknown ? readOutputVolume(deviceID: defaultOut) : 0.5
        let outputMuted = defaultOut != kAudioObjectUnknown ? isMuted(deviceID: defaultOut, scope: kAudioDevicePropertyScopeOutput) : false
        let micMuted = defaultIn != kAudioObjectUnknown ? isMuted(deviceID: defaultIn, scope: kAudioDevicePropertyScopeInput) : false

        var micRunning = false
        for devID in devices where hasStreams(deviceID: devID, scope: kAudioDevicePropertyScopeInput) {
            if isDeviceRunningSomewhere(deviceID: devID) {
                micRunning = true
                break
            }
        }

        return ZhiweiAudioSnapshot(
            outputVolume: outputVolume,
            isOutputMuted: outputMuted,
            defaultOutputDeviceID: defaultOut != kAudioObjectUnknown ? String(defaultOut) : "",
            defaultOutputDeviceName: outputName,
            outputDevices: outputDevices,
            isMicrophoneInUse: micRunning,
            isMicrophoneMuted: micMuted
        )
    }

    private static func defaultDeviceID(selector: AudioObjectPropertySelector) -> AudioDeviceID {
        var devID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID)
        return status == noErr ? devID : AudioDeviceID(kAudioObjectUnknown)
    }

    private static func deviceTransport(deviceID: AudioDeviceID) -> JadeLivePulseAudioTransport {
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &transport) == noErr else {
            return .other
        }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn:
            return .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return .bluetooth
        case kAudioDeviceTransportTypeAirPlay:
            return .airPlay
        case kAudioDeviceTransportTypeUSB:
            return .usb
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return .hdmi
        default:
            return .other
        }
    }

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var devices = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize, &devices) == noErr else {
            return []
        }
        return devices
    }

    private static func hasStreams(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr else { return false }
        return size > 0
    }

    private static func deviceName(deviceID: AudioDeviceID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var nameRef: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &nameRef) == noErr else {
            return nil
        }
        return nameRef?.takeRetainedValue() as String?
    }

    private static func readOutputVolume(deviceID: AudioDeviceID) -> Double {
        var volume: Float32 = 0.5
        var size = UInt32(MemoryLayout<Float32>.size)
        var virtualAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddr),
           AudioObjectGetPropertyData(deviceID, &virtualAddr, 0, nil, &size, &volume) == noErr {
            return Double(min(1, max(0, volume)))
        }
        for element in [UInt32(kAudioObjectPropertyElementMain), 1, 2] {
            var scalarAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &scalarAddr),
               AudioObjectGetPropertyData(deviceID, &scalarAddr, 0, nil, &size, &volume) == noErr {
                return Double(min(1, max(0, volume)))
            }
        }
        return 0.5
    }

    private static func isMuted(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        for element in [UInt32(kAudioObjectPropertyElementMain), 1] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr {
                return muted != 0
            }
        }
        return false
    }

    private static func setMute(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope, muted: Bool) {
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var didSet = false
        for element in [UInt32(kAudioObjectPropertyElementMain), 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &value) == noErr {
                didSet = true
                if element == kAudioObjectPropertyElementMain { break }
            }
        }
        _ = didSet
    }

    private static func isDeviceRunningSomewhere(deviceID: AudioDeviceID) -> Bool {
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr),
              AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &running) == noErr else {
            return false
        }
        return running != 0
    }
}

// MARK: - 3. Live Public CoreMediaIO Camera Provider

public final class LiveCoreMediaIOCameraProvider: @unchecked Sendable, ZhiweiCameraProviding {
    private struct ListenerRegistration {
        let objectID: CMIOObjectID
        var address: CMIOObjectPropertyAddress
        let block: CMIOObjectPropertyListenerBlock
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.coremediaio", qos: .utility)
    private var listeners: [ListenerRegistration] = []
    private var onChange: (@Sendable (ZhiweiCameraSnapshot) -> Void)?
    private var isObserving = false

    public init() {}

    deinit {
        stopObserving()
    }

    public func currentSnapshot() -> ZhiweiCameraSnapshot {
        Self.readCameraSnapshot()
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiCameraSnapshot) -> Void) {
        stopObserving()
        lock.withLock {
            self.onChange = onChange
            self.isObserving = true
        }
        rebuildListeners()
    }

    public func stopObserving() {
        let removed: [ListenerRegistration] = lock.withLock {
            isObserving = false
            onChange = nil
            let copy = listeners
            listeners.removeAll()
            return copy
        }
        for var entry in removed {
            CMIOObjectRemovePropertyListenerBlock(entry.objectID, &entry.address, queue, entry.block)
        }
    }

    private func rebuildListeners() {
        let old: [ListenerRegistration] = lock.withLock {
            let copy = listeners
            listeners.removeAll()
            return copy
        }
        for var entry in old {
            CMIOObjectRemovePropertyListenerBlock(entry.objectID, &entry.address, queue, entry.block)
        }
        guard lock.withLock({ isObserving }) else { return }

        var fresh: [ListenerRegistration] = []

        func add(objectID: CMIOObjectID, selector: CMIOObjectPropertySelector, rebuildsTree: Bool) {
            var addr = CMIOObjectPropertyAddress(
                mSelector: selector,
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            guard CMIOObjectHasProperty(objectID, &addr) else { return }
            let block: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
                guard let self else { return }
                if rebuildsTree {
                    self.rebuildListeners()
                }
                self.emit(Self.readCameraSnapshot())
            }
            if CMIOObjectAddPropertyListenerBlock(objectID, &addr, queue, block) == noErr {
                fresh.append(ListenerRegistration(objectID: objectID, address: addr, block: block))
            }
        }

        add(
            objectID: CMIOObjectID(kCMIOObjectSystemObject),
            selector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            rebuildsTree: true
        )
        for deviceID in Self.allCameraDeviceIDs() {
            add(
                objectID: deviceID,
                selector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                rebuildsTree: false
            )
        }

        let stillObserving: Bool = lock.withLock {
            guard isObserving else { return false }
            listeners = fresh
            return true
        }
        if !stillObserving {
            for var entry in fresh {
                CMIOObjectRemovePropertyListenerBlock(entry.objectID, &entry.address, queue, entry.block)
            }
        }
    }

    private func emit(_ snapshot: ZhiweiCameraSnapshot) {
        let handler = lock.withLock { onChange }
        handler?(snapshot)
    }

    private static func readCameraSnapshot() -> ZhiweiCameraSnapshot {
        let devices = allCameraDeviceIDs()
        var active = 0
        for devID in devices where isRunningSomewhere(deviceID: devID) {
            active += 1
        }
        return ZhiweiCameraSnapshot(isCameraInUse: active > 0, activeDeviceCount: active)
    }

    private static func allCameraDeviceIDs() -> [CMIODeviceID] {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, dataSize, &used, &devices) == noErr else {
            return []
        }
        return devices
    }

    private static func isRunningSomewhere(deviceID: CMIODeviceID) -> Bool {
        var running: UInt32 = 0
        var used: UInt32 = 0
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        guard CMIOObjectHasProperty(deviceID, &addr),
              CMIOObjectGetPropertyData(deviceID, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running) == noErr else {
            return false
        }
        return running != 0
    }
}

// MARK: - 4. Live Public Downloads Monitor Provider (Read-Only Non-Destructive)

public final class LiveDownloadsMonitorProvider: @unchecked Sendable, ZhiweiDownloadProviding {
    private struct TrackedPartial {
        let partialName: String
        let finalFileName: String
        let browserLabel: String
        let lastBytes: Int64
        let lastSampleAt: Date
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
    private var activePulseTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var trackedPartials: [String: TrackedPartial] = [:]
    private var knownRegularFiles: Set<String> = []
    private var hasBaselineScan = false
    private var fsActiveEntries: [ZhiweiDownloadEntry] = []
    private var activeEntries: [ZhiweiDownloadEntry] = []
    private var completedEntries: [ZhiweiDownloadEntry] = []
    private var onChange: (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?
    private var isObserving = false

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
        lock.withLock {
            self.onChange = onChange
            self.isObserving = true
            self.hasBaselineScan = false
            self.knownRegularFiles.removeAll()
            self.trackedPartials.removeAll()
            self.fsActiveEntries.removeAll()
        }
        attachProgressSubscriberIfNeeded()
        attachDirectorySourceIfNeeded(notifyCompletionOnInitialScan: false)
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
                let removed: TrackedNSProgress? = self.lock.withLock {
                    self.activeProgressBoxes.removeValue(forKey: boxID)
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
        case .copying: "Finder"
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
        let (dirSource, subscriber, progressBoxes, pulse, debounce): (
            DispatchSourceFileSystemObject?,
            Any?,
            [TrackedNSProgress],
            Task<Void, Never>?,
            Task<Void, Never>?
        ) = lock.withLock {
            isObserving = false
            onChange = nil
            hasBaselineScan = false
            knownRegularFiles.removeAll()
            trackedPartials.removeAll()
            fsActiveEntries.removeAll()
            let s = source
            let sub = progressSubscriber
            let boxes = Array(activeProgressBoxes.values)
            let p = activePulseTask
            let d = debounceTask
            source = nil
            progressSubscriber = nil
            activeProgressBoxes.removeAll()
            activePulseTask = nil
            debounceTask = nil
            return (s, sub, boxes, p, d)
        }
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
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let now = Date()
        var currentPartialNames = Set<String>()
        var currentPartialFinalNames = Set<String>()
        var regularFiles: [String: URL] = [:]
        var nextActive: [ZhiweiDownloadEntry] = []
        let (previousPartials, previousKnownRegular, didBaseline) = lock.withLock {
            (trackedPartials, knownRegularFiles, hasBaselineScan)
        }
        var updatedPartials: [String: TrackedPartial] = [:]

        for url in urls {
            let name = url.lastPathComponent
            if name == ".DS_Store" || name == ".localized" { continue }
            guard let match = ZhiweiDownloadParser.classifyPartialFileName(name) else {
                regularFiles[name] = url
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
            if let prev = previousPartials[name] {
                let dt = now.timeIntervalSince(prev.lastSampleAt)
                let delta = bytesCompleted - prev.lastBytes
                if dt >= 0.12 && delta > 0 {
                    rate = Double(delta) / dt
                }
            }

            updatedPartials[name] = TrackedPartial(
                partialName: name,
                finalFileName: displayName,
                browserLabel: match.browserLabel,
                lastBytes: bytesCompleted,
                lastSampleAt: now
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
        let stableRegularNames = Set(regularFiles.keys.filter { !currentPartialFinalNames.contains($0) })

        if notifyCompletion && didBaseline {
            var matchedNames = Set<String>()
            var disappearedFallbackBrowser: String? = nil

            // Pass 1: Direct partial-to-final match (Safari `.download`, Firefox `.part`, named `.crdownload`).
            for (partialName, prev) in previousPartials where !currentPartialNames.contains(partialName) {
                if let candidateURL = regularFiles[prev.finalFileName],
                   !currentPartialFinalNames.contains(prev.finalFileName) {
                    let values = try? candidateURL.resourceValues(forKeys: [.fileSizeKey])
                    let finalSize = Int64(values?.fileSize ?? Int(prev.lastBytes))
                    let completed = ZhiweiDownloadEntry(
                        id: "done:\(prev.finalFileName):\(Int(now.timeIntervalSince1970 * 1000))",
                        fileName: prev.finalFileName,
                        browserLabel: prev.browserLabel,
                        bytesCompleted: max(finalSize, prev.lastBytes),
                        bytesTotal: max(finalSize, prev.lastBytes),
                        bytesPerSecond: nil,
                        isCompleted: true,
                        targetURL: candidateURL,
                        updatedAt: now
                    )
                    matchedNames.insert(prev.finalFileName)
                    newCompletions.append(completed)
                } else {
                    disappearedFallbackBrowser = disappearedFallbackBrowser ?? prev.browserLabel
                }
            }

            // Pass 2: Newly appeared regular files (catches Chromium `Unconfirmed *.crdownload` renames & fast <50ms downloads).
            var newlyAppearedCandidates: [(name: String, url: URL, size: Int64, modDate: Date)] = []
            for name in stableRegularNames where !previousKnownRegular.contains(name) && !matchedNames.contains(name) {
                guard let url = regularFiles[name] else { continue }
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey])
                let isDir = values?.isDirectory ?? false
                let size = Int64(values?.fileSize ?? 0)
                if !isDir && size == 0 { continue }
                newlyAppearedCandidates.append((name, url, size, values?.contentModificationDate ?? now))
            }
            newlyAppearedCandidates.sort { $0.modDate > $1.modDate }
            for item in newlyAppearedCandidates {
                let completed = ZhiweiDownloadEntry(
                    id: "done:\(item.name):\(Int(now.timeIntervalSince1970 * 1000))",
                    fileName: item.name,
                    browserLabel: disappearedFallbackBrowser,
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

        let (combined, handler, changed): ([ZhiweiDownloadEntry], (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?, Bool) = lock.withLock {
            let oldCombined = activeEntries + completedEntries
            trackedPartials = updatedPartials
            knownRegularFiles = stableRegularNames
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
            if fsActiveEntries.isEmpty {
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
                let stillActive = self.lock.withLock { self.isObserving && !self.trackedPartials.isEmpty }
                guard stillActive else { break }
                self.scanDirectory(notifyCompletion: true)
            }
        }
    }
}

// MARK: - Deterministic Mock Providers (Unit Tests & `--smoke`)

public final class MockZhiweiPowerProvider: @unchecked Sendable, ZhiweiPowerProviding {
    private let lock = NSLock()
    private var snapshotValue: ZhiweiPowerSnapshot
    private var handler: (@Sendable (ZhiweiPowerSnapshot) -> Void)?
    public private(set) var isObserving = false

    public init(snapshot: ZhiweiPowerSnapshot = ZhiweiPowerSnapshot(hasBattery: true, percentage: 86, isCharging: true, isPluggedIn: true, isLowPowerMode: false, timeRemainingMinutes: 35)) {
        self.snapshotValue = snapshot
    }

    public func currentSnapshot() -> ZhiweiPowerSnapshot {
        lock.withLock { snapshotValue }
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiPowerSnapshot) -> Void) {
        lock.withLock {
            handler = onChange
            isObserving = true
        }
    }

    public func stopObserving() {
        lock.withLock {
            handler = nil
            isObserving = false
        }
    }

    public func emit(_ next: ZhiweiPowerSnapshot) {
        let cb = lock.withLock { () -> (@Sendable (ZhiweiPowerSnapshot) -> Void)? in
            snapshotValue = next
            return handler
        }
        cb?(next)
    }
}

public final class MockZhiweiAudioProvider: @unchecked Sendable, ZhiweiAudioProviding {
    private let lock = NSLock()
    private var snapshotValue: ZhiweiAudioSnapshot
    private var handler: (@Sendable (ZhiweiAudioSnapshot) -> Void)?
    public private(set) var isObserving = false

    public init(snapshot: ZhiweiAudioSnapshot = ZhiweiAudioSnapshot(
        outputVolume: 0.68,
        isOutputMuted: false,
        defaultOutputDeviceID: "macbook-speakers",
        defaultOutputDeviceName: "MacBook Pro Speakers",
        outputDevices: [
            JadeLivePulseAudioDevice(id: "macbook-speakers", name: "MacBook Pro Speakers", isDefault: true),
            JadeLivePulseAudioDevice(id: "airpods-pro", name: "AirPods Pro", isDefault: false)
        ],
        isMicrophoneInUse: false,
        isMicrophoneMuted: false
    )) {
        self.snapshotValue = snapshot
    }

    public func currentSnapshot() -> ZhiweiAudioSnapshot {
        lock.withLock { snapshotValue }
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiAudioSnapshot) -> Void) {
        lock.withLock {
            handler = onChange
            isObserving = true
        }
    }

    public func stopObserving() {
        lock.withLock {
            handler = nil
            isObserving = false
        }
    }

    public func emit(_ next: ZhiweiAudioSnapshot) {
        let cb = lock.withLock { () -> (@Sendable (ZhiweiAudioSnapshot) -> Void)? in
            snapshotValue = next
            return handler
        }
        cb?(next)
    }

    @discardableResult
    public func setOutputVolume(_ volume: Double) -> ZhiweiAudioSnapshot {
        let clamped = min(1.0, max(0.0, volume))
        let (next, cb): (ZhiweiAudioSnapshot, (@Sendable (ZhiweiAudioSnapshot) -> Void)?) = lock.withLock {
            let cur = snapshotValue
            let updated = ZhiweiAudioSnapshot(
                outputVolume: clamped,
                isOutputMuted: clamped <= 0.001 ? cur.isOutputMuted : false,
                defaultOutputDeviceID: cur.defaultOutputDeviceID,
                defaultOutputDeviceName: cur.defaultOutputDeviceName,
                outputDevices: cur.outputDevices,
                isMicrophoneInUse: cur.isMicrophoneInUse,
                isMicrophoneMuted: cur.isMicrophoneMuted
            )
            snapshotValue = updated
            return (updated, handler)
        }
        cb?(next)
        return next
    }

    @discardableResult
    public func toggleOutputMute() -> ZhiweiAudioSnapshot {
        let (next, cb): (ZhiweiAudioSnapshot, (@Sendable (ZhiweiAudioSnapshot) -> Void)?) = lock.withLock {
            let cur = snapshotValue
            let updated = ZhiweiAudioSnapshot(
                outputVolume: cur.outputVolume,
                isOutputMuted: !cur.isOutputMuted,
                defaultOutputDeviceID: cur.defaultOutputDeviceID,
                defaultOutputDeviceName: cur.defaultOutputDeviceName,
                outputDevices: cur.outputDevices,
                isMicrophoneInUse: cur.isMicrophoneInUse,
                isMicrophoneMuted: cur.isMicrophoneMuted
            )
            snapshotValue = updated
            return (updated, handler)
        }
        cb?(next)
        return next
    }

    @discardableResult
    public func toggleMicrophoneMute() -> ZhiweiAudioSnapshot {
        let (next, cb): (ZhiweiAudioSnapshot, (@Sendable (ZhiweiAudioSnapshot) -> Void)?) = lock.withLock {
            let cur = snapshotValue
            let updated = ZhiweiAudioSnapshot(
                outputVolume: cur.outputVolume,
                isOutputMuted: cur.isOutputMuted,
                defaultOutputDeviceID: cur.defaultOutputDeviceID,
                defaultOutputDeviceName: cur.defaultOutputDeviceName,
                outputDevices: cur.outputDevices,
                isMicrophoneInUse: cur.isMicrophoneInUse,
                isMicrophoneMuted: !cur.isMicrophoneMuted
            )
            snapshotValue = updated
            return (updated, handler)
        }
        cb?(next)
        return next
    }

    @discardableResult
    public func selectOutputDevice(id: String) -> ZhiweiAudioSnapshot {
        let (next, cb): (ZhiweiAudioSnapshot, (@Sendable (ZhiweiAudioSnapshot) -> Void)?) = lock.withLock {
            let cur = snapshotValue
            let mapped = cur.outputDevices.map {
                JadeLivePulseAudioDevice(id: $0.id, name: $0.name, isDefault: $0.id == id)
            }
            let selectedName = mapped.first(where: { $0.isDefault })?.name ?? cur.defaultOutputDeviceName
            let updated = ZhiweiAudioSnapshot(
                outputVolume: cur.outputVolume,
                isOutputMuted: cur.isOutputMuted,
                defaultOutputDeviceID: id,
                defaultOutputDeviceName: selectedName,
                outputDevices: mapped,
                isMicrophoneInUse: cur.isMicrophoneInUse,
                isMicrophoneMuted: cur.isMicrophoneMuted
            )
            snapshotValue = updated
            return (updated, handler)
        }
        cb?(next)
        return next
    }
}

public final class MockZhiweiCameraProvider: @unchecked Sendable, ZhiweiCameraProviding {
    private let lock = NSLock()
    private var snapshotValue: ZhiweiCameraSnapshot
    private var handler: (@Sendable (ZhiweiCameraSnapshot) -> Void)?
    public private(set) var isObserving = false

    public init(snapshot: ZhiweiCameraSnapshot = ZhiweiCameraSnapshot()) {
        self.snapshotValue = snapshot
    }

    public func currentSnapshot() -> ZhiweiCameraSnapshot {
        lock.withLock { snapshotValue }
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiCameraSnapshot) -> Void) {
        lock.withLock {
            handler = onChange
            isObserving = true
        }
    }

    public func stopObserving() {
        lock.withLock {
            handler = nil
            isObserving = false
        }
    }

    public func emit(_ next: ZhiweiCameraSnapshot) {
        let cb = lock.withLock { () -> (@Sendable (ZhiweiCameraSnapshot) -> Void)? in
            snapshotValue = next
            return handler
        }
        cb?(next)
    }
}

public final class MockZhiweiDownloadProvider: @unchecked Sendable, ZhiweiDownloadProviding {
    private let lock = NSLock()
    private var entriesValue: [ZhiweiDownloadEntry]
    private var handler: (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?
    public private(set) var isObserving = false

    public init(entries: [ZhiweiDownloadEntry] = []) {
        self.entriesValue = entries
    }

    public func currentEntries() -> [ZhiweiDownloadEntry] {
        lock.withLock { entriesValue }
    }

    public func startObserving(onChange: @escaping @Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void) {
        lock.withLock {
            handler = onChange
            isObserving = true
        }
    }

    public func stopObserving() {
        lock.withLock {
            handler = nil
            isObserving = false
        }
    }

    public func emit(_ next: [ZhiweiDownloadEntry], newlyCompleted: ZhiweiDownloadEntry? = nil) {
        let cb = lock.withLock { () -> (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)? in
            entriesValue = next
            return handler
        }
        cb?(next, newlyCompleted)
    }

    public func clearCompleted() -> [ZhiweiDownloadEntry] {
        let (next, cb): ([ZhiweiDownloadEntry], (@Sendable ([ZhiweiDownloadEntry], ZhiweiDownloadEntry?) -> Void)?) = lock.withLock {
            entriesValue.removeAll(where: \.isCompleted)
            return (entriesValue, handler)
        }
        cb?(next, nil)
        return next
    }
}

// MARK: - 5. Live Public IOKit Wireless Peripheral Battery Provider (Phase 2, Zero TCC, 0% Idle CPU)

public final class LiveIOKitPeripheralBatteryProvider: @unchecked Sendable, ZhiweiPeripheralBatteryProviding {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.willxue.pw.weavepivot.zhiwei.iokit.battery", qos: .utility)
    private var notificationPort: IONotificationPortRef?
    private var matchedIterator: io_iterator_t = 0
    private var terminatedIterator: io_iterator_t = 0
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
        IONotificationPortSetDispatchQueue(port, queue)

        var matchedIter: io_iterator_t = 0
        var terminatedIter: io_iterator_t = 0
        let context = Unmanaged.passUnretained(self).toOpaque()

        let callback: IOServiceMatchingCallback = { refcon, iterator in
            LiveIOKitPeripheralBatteryProvider.drainIterator(iterator)
            guard let refcon else { return }
            let provider = Unmanaged<LiveIOKitPeripheralBatteryProvider>.fromOpaque(refcon).takeUnretainedValue()
            provider.emitCurrent()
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

        lock.withLock {
            self.onChange = onChange
            self.notificationPort = port
            self.matchedIterator = matchedIter
            self.terminatedIterator = terminatedIter
        }
    }

    public func stopObserving() {
        let (port, matched, terminated): (IONotificationPortRef?, io_iterator_t, io_iterator_t) = lock.withLock {
            let p = notificationPort
            let m = matchedIterator
            let t = terminatedIterator
            notificationPort = nil
            matchedIterator = 0
            terminatedIterator = 0
            onChange = nil
            return (p, m, t)
        }
        if matched != 0 { IOObjectRelease(matched) }
        if terminated != 0 { IOObjectRelease(terminated) }
        if let port { IONotificationPortDestroy(port) }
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
    private let lock = NSLock()
    private var isRegistered = false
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
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = CGDisplayRegisterReconfigurationCallback(Self.reconfigurationCallback, context)
        lock.withLock {
            self.onChange = onChange
            self.isRegistered = (status == .success)
        }
    }

    public func stopObserving() {
        let shouldRemove: Bool = lock.withLock {
            let was = isRegistered
            isRegistered = false
            onChange = nil
            return was
        }
        if shouldRemove {
            let context = Unmanaged.passUnretained(self).toOpaque()
            CGDisplayRemoveReconfigurationCallback(Self.reconfigurationCallback, context)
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
        let provider = Unmanaged<LiveDisplayConfigProvider>.fromOpaque(userInfo).takeUnretainedValue()
        provider.emitCurrent()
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

// MARK: - Phase 2 Mock Providers for Deterministic Unit Tests

public final class MockZhiweiPeripheralBatteryProvider: @unchecked Sendable, ZhiweiPeripheralBatteryProviding {
    private let lock = NSLock()
    private var entriesValue: [ZhiweiPeripheralBatteryEntry]
    private var handler: (@Sendable ([ZhiweiPeripheralBatteryEntry]) -> Void)?
    public private(set) var isObserving = false

    public init(entries: [ZhiweiPeripheralBatteryEntry] = []) {
        self.entriesValue = entries
    }

    public func currentEntries() -> [ZhiweiPeripheralBatteryEntry] {
        lock.withLock { entriesValue }
    }

    public func startObserving(onChange: @escaping @Sendable ([ZhiweiPeripheralBatteryEntry]) -> Void) {
        lock.withLock {
            handler = onChange
            isObserving = true
        }
    }

    public func stopObserving() {
        lock.withLock {
            handler = nil
            isObserving = false
        }
    }

    public func emit(_ next: [ZhiweiPeripheralBatteryEntry]) {
        let cb = lock.withLock { () -> (@Sendable ([ZhiweiPeripheralBatteryEntry]) -> Void)? in
            entriesValue = next
            return handler
        }
        cb?(next)
    }
}

public final class MockZhiweiNetworkProvider: @unchecked Sendable, ZhiweiNetworkProviding {
    private let lock = NSLock()
    private var snapshotValue: ZhiweiNetworkSnapshot
    private var handler: (@Sendable (ZhiweiNetworkSnapshot) -> Void)?
    public private(set) var isObserving = false

    public init(snapshot: ZhiweiNetworkSnapshot = ZhiweiNetworkSnapshot()) {
        self.snapshotValue = snapshot
    }

    public func currentSnapshot() -> ZhiweiNetworkSnapshot {
        lock.withLock { snapshotValue }
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiNetworkSnapshot) -> Void) {
        lock.withLock {
            handler = onChange
            isObserving = true
        }
    }

    public func stopObserving() {
        lock.withLock {
            handler = nil
            isObserving = false
        }
    }

    public func emit(_ next: ZhiweiNetworkSnapshot) {
        let cb = lock.withLock { () -> (@Sendable (ZhiweiNetworkSnapshot) -> Void)? in
            snapshotValue = next
            return handler
        }
        cb?(next)
    }
}

public final class MockZhiweiDisplayProvider: @unchecked Sendable, ZhiweiDisplayProviding {
    private let lock = NSLock()
    private var snapshotValue: ZhiweiDisplaySnapshot
    private var handler: (@Sendable (ZhiweiDisplaySnapshot) -> Void)?
    public private(set) var isObserving = false

    public init(snapshot: ZhiweiDisplaySnapshot = ZhiweiDisplaySnapshot()) {
        self.snapshotValue = snapshot
    }

    public func currentSnapshot() -> ZhiweiDisplaySnapshot {
        lock.withLock { snapshotValue }
    }

    public func startObserving(onChange: @escaping @Sendable (ZhiweiDisplaySnapshot) -> Void) {
        lock.withLock {
            handler = onChange
            isObserving = true
        }
    }

    public func stopObserving() {
        lock.withLock {
            handler = nil
            isObserving = false
        }
    }

    public func emit(_ next: ZhiweiDisplaySnapshot) {
        let cb = lock.withLock { () -> (@Sendable (ZhiweiDisplaySnapshot) -> Void)? in
            snapshotValue = next
            return handler
        }
        cb?(next)
    }
}
