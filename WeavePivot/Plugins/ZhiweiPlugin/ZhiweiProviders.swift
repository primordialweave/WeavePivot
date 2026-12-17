import AppKit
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
    private final class CallbackBox: @unchecked Sendable {
        private let lock = NSLock()
        private weak var owner: LiveIOKitPowerProvider?

        init(owner: LiveIOKitPowerProvider) {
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
    private var runLoopSource: CFRunLoopSource?
    private var callbackBox: CallbackBox?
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
        let box = CallbackBox(owner: self)
        let retainedContext = Unmanaged.passRetained(box).toOpaque()
        let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let box = Unmanaged<CallbackBox>.fromOpaque(ctx).takeUnretainedValue()
            box.invoke()
        }, retainedContext)?.takeRetainedValue()

        if source == nil {
            Unmanaged<CallbackBox>.fromOpaque(retainedContext).release()
        }

        lock.withLock {
            self.onChange = onChange
            self.lowPowerObserver = observer
            self.runLoopSource = source
            self.callbackBox = source != nil ? box : nil
        }
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    public func stopObserving() {
        let (source, box, observer): (CFRunLoopSource?, CallbackBox?, NSObjectProtocol?) = lock.withLock {
            let s = runLoopSource
            let b = callbackBox
            let o = lowPowerObserver
            runLoopSource = nil
            callbackBox = nil
            lowPowerObserver = nil
            onChange = nil
            return (s, b, o)
        }
        box?.invalidate()
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        if source != nil || box != nil {
            nonisolated(unsafe) let sourceToRemove = source
            let teardown: @Sendable () -> Void = {
                if let sourceToRemove {
                    CFRunLoopRemoveSource(CFRunLoopGetMain(), sourceToRemove, .commonModes)
                    CFRunLoopSourceInvalidate(sourceToRemove)
                }
                if let box {
                    Unmanaged.passUnretained(box).release()
                }
            }
            if Thread.isMainThread {
                teardown()
            } else {
                DispatchQueue.main.async(execute: teardown)
            }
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
