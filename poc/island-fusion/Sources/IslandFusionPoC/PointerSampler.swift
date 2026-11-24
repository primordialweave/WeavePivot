import AppKit
import FusionDomain

/// Reads the pointer on a timer. An accessory app gets no reliable hover events,
/// and the panel ignores the mouse most of the time.
@MainActor
final class PointerSampler {
    var layout: () -> IslandLayout? = { nil }
    var context: () -> IslandContext = { IslandContext() }
    var onInteractive: (Bool) -> Void = { _ in }
    var onEvent: (IslandEvent) -> Void = { _ in }
    var displayAsleep = false { didSet { reschedule() } }
    /// Cost probes pin the rate so both ends of the schedule can be measured.
    var probeInterval: TimeInterval? { didSet { reschedule() } }

    private var timer: Timer?
    private(set) var currentInterval: TimeInterval?
    private(set) var tickCount = 0
    private var lastLocation = CGPoint(x: -1, y: -1)
    private var lastMovement: TimeInterval = 0
    private var wakeSince: TimeInterval?
    private var outsideSince: TimeInterval?
    private var running = false

    func start() {
        running = true
        lastMovement = ProcessInfo.processInfo.systemUptime
        reschedule()
    }

    func stop() {
        running = false
        timer?.invalidate()
        timer = nil
        currentInterval = nil
    }

    private func tick() {
        tickCount += 1
        process(location: NSEvent.mouseLocation, now: ProcessInfo.processInfo.systemUptime)
        reschedule()
    }

    /// Also the injection point for automated checks.
    func process(location: CGPoint, now: TimeInterval) {
        if location != lastLocation {
            lastLocation = location
            lastMovement = now
        }
        guard let layout = layout() else { return }
        let context = context()
        let zone = layout.zone(at: location)
        onInteractive(zone == .island)
        switch context.state {
        case .dormant:
            outsideSince = nil
            guard zone == .wake else { wakeSince = nil; return }
            if let since = wakeSince {
                if now - since >= Motion.hoverWake {
                    wakeSince = nil
                    onEvent(.hoverElapsed)
                }
            } else {
                wakeSince = now
            }
        case .awake, .compact, .expanded:
            wakeSince = nil
            guard !context.keyboardActive, !layout.closeRect.contains(location) else { outsideSince = nil; return }
            if let since = outsideSince {
                if now - since >= Motion.leaveGrace {
                    outsideSince = nil
                    onEvent(.pointerLeft)
                }
            } else {
                outsideSince = now
            }
        case .result, .error:
            wakeSince = nil
            outsideSince = nil
        }
    }

    private func reschedule() {
        guard running else { return }
        var near = false
        if let layout = layout() {
            near = layout.canvasFrame.insetBy(dx: -160, dy: -80).contains(lastLocation)
        }
        let now = ProcessInfo.processInfo.systemUptime
        let wanted = probeInterval ?? PointerSamplingPolicy.interval(
            sinceMovement: now - lastMovement, nearTopEdge: near,
            islandOpen: context().state != .dormant, displayAsleep: displayAsleep)
        guard wanted != currentInterval else { return }
        timer?.invalidate()
        timer = nil
        currentInterval = wanted
        guard let wanted else { return }
        let next = Timer(timeInterval: wanted, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        next.tolerance = wanted * 0.2
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }
}
