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
        primaryButtonDown: Bool
    ) -> TimeInterval {
        (nearTopEdge || islandVisible || primaryButtonDown) ? activeInterval : idleInterval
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

    public func updateActivity(nearTopEdge: Bool, islandVisible: Bool, primaryButtonDown: Bool) {
        self.nearTopEdge = nearTopEdge
        self.islandVisible = islandVisible
        self.lastPrimaryButtonDown = primaryButtonDown
        rescheduleIfNeeded()
    }

    public func stop() {
        isStarted = false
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
        rescheduleIfNeeded()
    }

    private func rescheduleIfNeeded() {
        guard isStarted, !displayAsleep else {
            timer?.invalidate()
            timer = nil
            currentInterval = 0
            return
        }

        let wanted = PointerSamplingPolicy.interval(
            nearTopEdge: nearTopEdge,
            islandVisible: islandVisible,
            primaryButtonDown: lastPrimaryButtonDown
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
        lastPrimaryButtonDown = down
        let snapshot = PointerSnapshot(
            time: ProcessInfo.processInfo.systemUptime,
            location: NSEvent.mouseLocation,
            primaryButtonDown: down,
            dragPasteboardChangeCount: dragPasteboard.changeCount
        )
        onSample?(snapshot)
        rescheduleIfNeeded()
    }
}
