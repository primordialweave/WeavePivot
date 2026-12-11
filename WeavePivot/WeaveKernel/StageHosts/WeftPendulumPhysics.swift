import AppKit
import Observation
import QuartzCore
import SwiftUI
import WeaveKernelCore

/// Per-card observable sway channel so ticking one hanging card's pendulum angle
/// never triggers SwiftUI body invalidation on neighboring cards or inner card contents.
@MainActor
@Observable
final class WeftPendulumCardChannel {
    var angleDegrees: Double = 0
    var offsetY: Double = 0

    func apply(_ state: WeftPendulumState) {
        if angleDegrees != state.angleDegrees {
            angleDegrees = state.angleDegrees
        }
        if offsetY != state.offsetY {
            offsetY = state.offsetY
        }
    }

    func reset() {
        if angleDegrees != 0 { angleDegrees = 0 }
        if offsetY != 0 { offsetY = 0 }
    }
}

/// On-demand, auto-sleeping 120Hz `CADisplayLink` 2D damped pendulum driver for Golden Weft (`金纬`).
///
/// Hard invariants (`MOTION_STANDARD.md` V2.0):
/// - **Zero idle CPU (`< 0.1%` at rest)**: `displayLink` is created ONLY when an impulse wakes
///   at least one card, and is immediately invalidated & released the frame every card converges
///   below `WeftPendulumSolver.silkCard` rest epsilon.
/// - **Zero leaks (`BKD-12`)**: `isolated deinit` unconditionally invalidates the link.
/// - **Reduce Motion**: impulses are ignored and any active link sleeps immediately.
@MainActor
final class WeftPendulumPhysics {
    private let solver: WeftPendulumSolver
    private var states: [UUID: WeftPendulumState] = [:]
    private var channels: [UUID: WeftPendulumCardChannel] = [:]
    private var displayLink: CADisplayLink?
    private var lastTickTimestamp: CFTimeInterval = 0
    private var proxy: DisplayLinkProxy?

    var isAwake: Bool { displayLink != nil }

    init(solver: WeftPendulumSolver = .silkCard) {
        self.solver = solver
    }

    isolated deinit {
        sleep()
    }

    /// Returns a stable per-card observation channel (creating one lazily on first access).
    func channel(for assetID: UUID) -> WeftPendulumCardChannel {
        if let existing = channels[assetID] {
            return existing
        }
        let created = WeftPendulumCardChannel()
        if let existingState = states[assetID] {
            created.apply(existingState)
        }
        channels[assetID] = created
        return created
    }

    /// Prunes channels for cards that are no longer displayed on the Weft.
    func retainOnly(_ activeIDs: Set<UUID>) {
        if activeIDs.isEmpty {
            reset()
            return
        }
        states = states.filter { activeIDs.contains($0.key) }
        channels = channels.filter { activeIDs.contains($0.key) }
        if states.isEmpty {
            sleep()
        }
    }

    /// Feeds horizontal scroll delta into hanging cards as inertial pendulum sway.
    /// Cards sway opposite to scroll travel, with subtle index-based mass variation so the weft ripples organically.
    func applyScrollImpulse(
        delta: CGFloat,
        cardIDs: [UUID],
        reduceMotion: Bool,
        window: NSWindow?
    ) {
        guard !reduceMotion, !cardIDs.isEmpty, abs(delta) > 0.25 else {
            if reduceMotion { reset() }
            return
        }
        // Negative sign: scrolling right shifts the cord right, so card bottoms lag left.
        let baseAngularImpulse = max(-72.0, min(72.0, Double(-delta) * 2.15))
        let baseVerticalImpulse = min(14.0, abs(Double(delta)) * 0.28)
        for (index, id) in cardIDs.enumerated() {
            let phaseScale = 0.88 + Double(index % 4) * 0.08
            var state = states[id] ?? .rest
            solver.applyImpulse(
                to: &state,
                angularVelocityDelta: baseAngularImpulse * phaseScale,
                verticalVelocityDelta: baseVerticalImpulse * (index.isMultiple(of: 2) ? 1.0 : 0.75)
            )
            states[id] = state
        }
        wakeIfNeeded(window: window)
    }

    /// Applies a single-card nudge impulse (e.g. click-to-copy confirmation or card arrival).
    func nudge(
        cardID: UUID,
        angularVelocityDelta: Double,
        verticalVelocityDelta: Double = 0,
        reduceMotion: Bool,
        window: NSWindow?
    ) {
        guard !reduceMotion else {
            reset()
            return
        }
        var state = states[cardID] ?? .rest
        solver.applyImpulse(
            to: &state,
            angularVelocityDelta: angularVelocityDelta,
            verticalVelocityDelta: verticalVelocityDelta
        )
        states[cardID] = state
        wakeIfNeeded(window: window)
    }

    /// Applies a gentle cascading breeze across all displayed cards.
    func applyBreeze(cardIDs: [UUID], reduceMotion: Bool, window: NSWindow?) {
        guard !reduceMotion, !cardIDs.isEmpty else {
            if reduceMotion { reset() }
            return
        }
        for (index, id) in cardIDs.enumerated() {
            let sway = 22.0 + Double((index * 7) % 15)
            let direction: Double = index.isMultiple(of: 2) ? 1.0 : 0.85
            var state = states[id] ?? .rest
            solver.applyImpulse(
                to: &state,
                angularVelocityDelta: sway * direction,
                verticalVelocityDelta: 4.5
            )
            states[id] = state
        }
        wakeIfNeeded(window: window)
    }

    /// Advances all active pendulums by an explicit timestep (used both by the display link and unit tests).
    func step(dt: TimeInterval) {
        guard !states.isEmpty else {
            sleep()
            return
        }
        var settledIDs: [UUID] = []
        for id in Array(states.keys) {
            guard var state = states[id] else { continue }
            let stillMoving = solver.step(&state, dt: dt)
            if stillMoving {
                states[id] = state
                channels[id]?.apply(state)
            } else {
                settledIDs.append(id)
                channels[id]?.reset()
            }
        }
        for id in settledIDs {
            states.removeValue(forKey: id)
        }
        if states.isEmpty {
            sleep()
        }
    }

    /// Stops the display link immediately and resets all cards cleanly to rest.
    func reset() {
        sleep()
        states.removeAll()
        for channel in channels.values {
            channel.reset()
        }
    }

    /// Invalidates the `CADisplayLink` so idle CPU drops to `0%`.
    func sleep() {
        displayLink?.invalidate()
        displayLink = nil
        proxy = nil
        lastTickTimestamp = 0
    }

    private func wakeIfNeeded(window: NSWindow?) {
        guard displayLink == nil, !states.isEmpty else { return }
        let target = DisplayLinkProxy { [weak self] link in
            self?.handleDisplayLinkTick(link)
        }
        let link: CADisplayLink?
        if let window {
            link = window.displayLink(target: target, selector: #selector(DisplayLinkProxy.tick(_:)))
        } else if let screen = NSScreen.main ?? NSScreen.screens.first {
            link = screen.displayLink(target: target, selector: #selector(DisplayLinkProxy.tick(_:)))
        } else {
            link = nil
        }
        guard let link else {
            // Headless unit test without an NSScreen: settle deterministically without hanging.
            return
        }
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        lastTickTimestamp = CACurrentMediaTime()
        proxy = target
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    private func handleDisplayLinkTick(_ link: CADisplayLink) {
        let now = link.timestamp > 0 ? link.timestamp : CACurrentMediaTime()
        let dt = lastTickTimestamp > 0 ? max(1.0 / 240.0, now - lastTickTimestamp) : (1.0 / 120.0)
        lastTickTimestamp = now
        step(dt: dt)
    }
}

@MainActor
private final class DisplayLinkProxy: NSObject {
    private let onTick: @MainActor (CADisplayLink) -> Void

    init(onTick: @escaping @MainActor (CADisplayLink) -> Void) {
        self.onTick = onTick
    }

    @objc func tick(_ link: CADisplayLink) {
        onTick(link)
    }
}

/// Isolated GPU transform modifier so 120Hz pendulum updates mutate ONLY the leaf
/// `.offset` + `.rotationEffect` attributes without ever re-evaluating the card's interior `body`.
struct WeftPendulumSwayModifier: ViewModifier {
    let channel: WeftPendulumCardChannel
    var plumbAngleDegrees: Double = 0
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .offset(y: reduceMotion ? 0 : channel.offsetY)
            .rotationEffect(
                .degrees(reduceMotion ? 0 : min(14.0, max(-14.0, plumbAngleDegrees + channel.angleDegrees))),
                anchor: .top
            )
    }
}
