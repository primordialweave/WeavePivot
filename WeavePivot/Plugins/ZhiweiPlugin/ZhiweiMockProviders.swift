import Foundation
import WeavePluginKit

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
