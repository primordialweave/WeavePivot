import AppKit
import Foundation
import IOKit.ps

/// Zero-polling, event-driven system observer for 敛星 (`WeaveMenuBarPlugin`) Phase 2 smart triggers:
/// - Display topology changes via `NSApplication.didChangeScreenParametersNotification` (`MB-P2-01`)
/// - AC / Battery / Low-Power transitions via public `IOKit.ps` (`IOPSNotificationCreateRunLoopSource`)
///   and `Notification.Name.NSProcessInfoPowerStateDidChange` (`MB-P2-03`)
///
/// Deduplicates events so redundant OS notifications never cause engine flicker, and tears down
/// every observer and `CFRunLoopSource` deterministically in `stop()` and `isolated deinit` (`BKD-12`).
@MainActor
final class MenuBarTriggerMonitor {
    private let displayReader: @MainActor () -> MenuBarDisplayEnvironment
    private let powerReader: @MainActor () -> MenuBarPowerSourceState
    private let onDisplayEnvironmentChanged: @MainActor (MenuBarDisplayEnvironment) -> Void
    private let onPowerStateChanged: @MainActor (MenuBarPowerSourceState) -> Void

    private(set) var currentDisplayEnvironment: MenuBarDisplayEnvironment
    private(set) var currentPowerState: MenuBarPowerSourceState

    private var screenObserver: NSObjectProtocol?
    private var lowPowerObserver: NSObjectProtocol?
    private var powerRunLoopSource: CFRunLoopSource?
    private var isStarted: Bool = false

    init(
        displayReader: @escaping @MainActor () -> MenuBarDisplayEnvironment = {
            MenuBarTriggerMonitor.readLiveDisplayEnvironment()
        },
        powerReader: @escaping @MainActor () -> MenuBarPowerSourceState = {
            MenuBarTriggerMonitor.readLivePowerState()
        },
        onDisplayEnvironmentChanged: @escaping @MainActor (MenuBarDisplayEnvironment) -> Void,
        onPowerStateChanged: @escaping @MainActor (MenuBarPowerSourceState) -> Void
    ) {
        self.displayReader = displayReader
        self.powerReader = powerReader
        self.onDisplayEnvironmentChanged = onDisplayEnvironmentChanged
        self.onPowerStateChanged = onPowerStateChanged
        self.currentDisplayEnvironment = displayReader()
        self.currentPowerState = powerReader()
    }

    isolated deinit {
        stop()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        currentDisplayEnvironment = displayReader()
        currentPowerState = powerReader()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.evaluateDisplayEnvironment(notifyIfChanged: true)
            }
        }

        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.evaluatePowerState(notifyIfChanged: true)
            }
        }

        let context = Unmanaged.passUnretained(self).toOpaque()
        if let unmanagedSource = IOPSNotificationCreateRunLoopSource(menuBarPowerSourceCallback, context) {
            let source = unmanagedSource.takeRetainedValue()
            powerRunLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    func stop() {
        if let source = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
            powerRunLoopSource = nil
        }
        if let token = screenObserver {
            NotificationCenter.default.removeObserver(token)
            screenObserver = nil
        }
        if let token = lowPowerObserver {
            NotificationCenter.default.removeObserver(token)
            lowPowerObserver = nil
        }
        isStarted = false
    }

    func evaluateDisplayEnvironment(notifyIfChanged: Bool) {
        let next = displayReader()
        guard next != currentDisplayEnvironment else { return }
        currentDisplayEnvironment = next
        if notifyIfChanged {
            onDisplayEnvironmentChanged(next)
        }
    }

    func evaluatePowerState(notifyIfChanged: Bool) {
        let next = powerReader()
        guard next != currentPowerState else { return }
        currentPowerState = next
        if notifyIfChanged {
            onPowerStateChanged(next)
        }
    }

    // MARK: - Live System Readers (100% Public API)

    static func readLiveDisplayEnvironment() -> MenuBarDisplayEnvironment {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            return .notchCompact
        }
        let hasNotch = screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
        return MenuBarDisplayEnvironment.classify(
            hasPhysicalNotch: hasNotch,
            screenWidthPoints: Double(screen.frame.width)
        )
    }

    static func readLivePowerState() -> MenuBarPowerSourceState {
        let isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return MenuBarProfileEngine.classifyPowerState(
                isOnBattery: false,
                batteryPercentage: nil,
                isLowPowerModeEnabled: isLowPower
            )
        }

        let providingType = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String?
        let isOnBattery = providingType == kIOPSBatteryPowerValue

        var percentage: Int? = nil
        if isOnBattery,
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                      let current = info[kIOPSCurrentCapacityKey] as? Int,
                      let maxCap = info[kIOPSMaxCapacityKey] as? Int,
                      maxCap > 0 else {
                    continue
                }
                percentage = Int((Double(current) / Double(maxCap)) * 100.0)
                break
            }
        }

        return MenuBarProfileEngine.classifyPowerState(
            isOnBattery: isOnBattery,
            batteryPercentage: percentage,
            isLowPowerModeEnabled: isLowPower
        )
    }
}

private func menuBarPowerSourceCallback(_ rawContext: UnsafeMutableRawPointer?) {
    guard let rawContext else { return }
    let monitor = Unmanaged<MenuBarTriggerMonitor>.fromOpaque(rawContext).takeUnretainedValue()
    MainActor.assumeIsolated {
        monitor.evaluatePowerState(notifyIfChanged: true)
    }
}
