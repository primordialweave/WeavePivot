import AppKit
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

/// Adaptive sampling policy (ADR-016) driving both hover wake (ISL-02) and top-edge drag magnet (SIG-05).
public enum PointerSamplingPolicy {
    public static let idleInterval: TimeInterval = 1.0 / 8.0
    public static let activeInterval: TimeInterval = 1.0 / 60.0

    public static func interval(
        nearTopEdge: Bool,
        islandVisible: Bool,
        primaryButtonDown: Bool,
        dragChangedDuringPress: Bool = false
    ) -> TimeInterval {
        (nearTopEdge || islandVisible || (primaryButtonDown && dragChangedDuringPress))
            ? activeInterval
            : idleInterval
    }
}

/// Snapshot of pointer position, mouse-down bit, and drag pasteboard generation counter.
/// Never reads pasteboard contents and requires zero TCC permissions.
public struct PointerSnapshot: Sendable, Equatable {
    public let time: TimeInterval
    public let location: CGPoint
    public let primaryButtonDown: Bool
    public let dragPasteboardChangeCount: Int

    public init(
        time: TimeInterval,
        location: CGPoint,
        primaryButtonDown: Bool,
        dragPasteboardChangeCount: Int
    ) {
        self.time = time
        self.location = location
        self.primaryButtonDown = primaryButtonDown
        self.dragPasteboardChangeCount = dragPasteboardChangeCount
    }
}

/// Unified main-thread pointer capability broker shared by hover wake and top-edge drag magnet.
/// Starts zero timers until `start(handler:)` is invoked and tears down cleanly on screen sleep or `stop()`.
@MainActor
public final class PointerSampler {
    private let dragPasteboard: NSPasteboard
    private var timer: Timer?
    private var currentInterval: TimeInterval = 0
    private var isStarted = false
    private var displayAsleep = false
    private var nearTopEdge = false
    private var islandVisible = false
    private var lastPrimaryButtonDown = false
    private var pressBaselineDragChangeCount: Int?
    private var dragChangedDuringPress = false
    private var lastDragPasteboardChangeCount: Int = 0
    private var lastSampledLocation: CGPoint?
    private var stationaryIdleTicks: Int = 0
    private var isTimerSuspendedForIdle = false
    private var globalWakeMonitor: Any?
    private var localWakeMonitor: Any?
    private var onSample: (@MainActor (PointerSnapshot) -> Void)?
    private var workspaceObservers: [NSObjectProtocol] = []

    public init(dragPasteboard: NSPasteboard = NSPasteboard(name: .drag)) {
        self.dragPasteboard = dragPasteboard
    }

    isolated deinit {
        stop()
    }

    public func start(handler: @escaping @MainActor (PointerSnapshot) -> Void) {
        stop()
        isStarted = true
        displayAsleep = false
        onSample = handler

        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.screensDidSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.setDisplayAsleep(true)
                }
            }
        )
        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.screensDidWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.setDisplayAsleep(false)
                }
            }
        )

        rescheduleIfNeeded()
    }

    public func notePrimaryMouseDown(dragPasteboardChangeCount: Int? = nil) {
        stationaryIdleTicks = 0
        isTimerSuspendedForIdle = false
        removeIdleWakeMonitors()
        lastPrimaryButtonDown = true
        let count = dragPasteboardChangeCount ?? dragPasteboard.changeCount
        lastDragPasteboardChangeCount = count
        if pressBaselineDragChangeCount == nil {
            pressBaselineDragChangeCount = count
            dragChangedDuringPress = false
        } else if count != pressBaselineDragChangeCount {
            dragChangedDuringPress = true
        }
        rescheduleIfNeeded()
    }

    public func updateActivity(
        nearTopEdge: Bool,
        islandVisible: Bool,
        primaryButtonDown: Bool,
        dragChangedDuringPress: Bool? = nil
    ) {
        self.nearTopEdge = nearTopEdge
        self.islandVisible = islandVisible
        self.lastPrimaryButtonDown = primaryButtonDown
        if nearTopEdge || islandVisible || primaryButtonDown {
            stationaryIdleTicks = 0
            isTimerSuspendedForIdle = false
            removeIdleWakeMonitors()
        }
        if !primaryButtonDown {
            self.pressBaselineDragChangeCount = nil
            self.dragChangedDuringPress = false
        } else if let dragChangedDuringPress {
            self.dragChangedDuringPress = dragChangedDuringPress
        }
        rescheduleIfNeeded()
    }

    public func stop() {
        isStarted = false
        pressBaselineDragChangeCount = nil
        dragChangedDuringPress = false
        lastPrimaryButtonDown = false
        lastSampledLocation = nil
        stationaryIdleTicks = 0
        isTimerSuspendedForIdle = false
        removeIdleWakeMonitors()
        timer?.invalidate()
        timer = nil
        currentInterval = 0
        onSample = nil
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }

    private func setDisplayAsleep(_ asleep: Bool) {
        displayAsleep = asleep
        if asleep {
            removeIdleWakeMonitors()
        } else {
            stationaryIdleTicks = 0
            isTimerSuspendedForIdle = false
        }
        rescheduleIfNeeded()
    }

    private func installIdleWakeMonitors() {
        guard globalWakeMonitor == nil, localWakeMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged]
        globalWakeMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.wakeFromIdleSuspend()
            }
        }
        localWakeMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.wakeFromIdleSuspend()
            return event
        }
    }

    private func removeIdleWakeMonitors() {
        if let monitor = globalWakeMonitor {
            NSEvent.removeMonitor(monitor)
            globalWakeMonitor = nil
        }
        if let monitor = localWakeMonitor {
            NSEvent.removeMonitor(monitor)
            localWakeMonitor = nil
        }
    }

    private func wakeFromIdleSuspend() {
        guard isStarted, !displayAsleep, isTimerSuspendedForIdle else { return }
        isTimerSuspendedForIdle = false
        stationaryIdleTicks = 0
        removeIdleWakeMonitors()
        emitSample()
    }

    private func rescheduleIfNeeded() {
        guard isStarted, !displayAsleep else {
            removeIdleWakeMonitors()
            timer?.invalidate()
            timer = nil
            currentInterval = 0
            return
        }

        if isTimerSuspendedForIdle {
            timer?.invalidate()
            timer = nil
            currentInterval = 0
            installIdleWakeMonitors()
            return
        }

        let wanted = PointerSamplingPolicy.interval(
            nearTopEdge: nearTopEdge,
            islandVisible: islandVisible,
            primaryButtonDown: lastPrimaryButtonDown,
            dragChangedDuringPress: dragChangedDuringPress
        )
        guard wanted != currentInterval else { return }

        currentInterval = wanted
        timer?.invalidate()
        let next = Timer(timeInterval: wanted, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.emitSample()
            }
        }
        next.tolerance = wanted * 0.2
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func emitSample() {
        let down = (NSEvent.pressedMouseButtons & 1) != 0
        // Skip pasteboardd Mach IPC completely when no primary mouse drag is in progress.
        let dragCount: Int
        if down {
            dragCount = dragPasteboard.changeCount
            lastDragPasteboardChangeCount = dragCount
            if let baseline = pressBaselineDragChangeCount {
                if dragCount != baseline {
                    dragChangedDuringPress = true
                }
            } else {
                pressBaselineDragChangeCount = dragCount
                dragChangedDuringPress = false
            }
        } else {
            dragCount = lastDragPasteboardChangeCount
            pressBaselineDragChangeCount = nil
            dragChangedDuringPress = false
        }
        lastPrimaryButtonDown = down
        let location = NSEvent.mouseLocation
        let snapshot = PointerSnapshot(
            time: ProcessInfo.processInfo.systemUptime,
            location: location,
            primaryButtonDown: down,
            dragPasteboardChangeCount: dragCount
        )
        onSample?(snapshot)

        // When dormant, away from the top edge, and stationary for 2 idle ticks (~0.25s),
        // suspend the polling timer (0 Hz idle CPU) and wake immediately on the next pointer event.
        if !nearTopEdge && !islandVisible && !down {
            if let previous = lastSampledLocation,
               abs(previous.x - location.x) < 0.5,
               abs(previous.y - location.y) < 0.5 {
                stationaryIdleTicks += 1
                if stationaryIdleTicks >= 2 {
                    isTimerSuspendedForIdle = true
                }
            } else {
                stationaryIdleTicks = 0
                isTimerSuspendedForIdle = false
            }
        } else {
            stationaryIdleTicks = 0
            isTimerSuspendedForIdle = false
        }
        lastSampledLocation = location
        rescheduleIfNeeded()
    }
}
