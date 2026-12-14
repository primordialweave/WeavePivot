import AppKit
import Observation
import QuartzCore
import WeavePluginKit
import WeaveKernelCore

struct WeftWheelFrame {
    private(set) var offset: CGFloat
    private(set) var angularImpulse = 0.0
    private(set) var verticalImpulse = 0.0

    init(offset: CGFloat) {
        self.offset = offset
    }

    mutating func move(to target: CGFloat, reduceMotion: Bool) {
        let delta = Double(target - offset)
        offset = target
        guard !reduceMotion, abs(delta) > 0.25 else { return }

        // Apply each event's clamp before accumulating. Direction changes cancel horizontal sway
        // while the vertical feedback of each event still carries through to the frame.
        angularImpulse += max(-72, min(72, -delta * 2.15))
        verticalImpulse += min(14, abs(delta) * 0.28)
    }

    mutating func clearImpulse() {
        angularImpulse = 0
        verticalImpulse = 0
    }
}

@MainActor
@Observable
final class WeftScrollPosition {
    private(set) var offset: CGFloat = 0
    private(set) var windowStep = 0

    func set(_ newOffset: CGFloat, spacing: CGFloat) {
        guard let step = Int(exactly: (newOffset / spacing).rounded(.down)), step >= 0 else { return }
        if windowStep != step { windowStep = step }
        if offset != newOffset { offset = newOffset }
    }
}

/// Per-card observable sway channel so ticking one hanging card's pendulum angle
/// never triggers SwiftUI body invalidation on neighboring cards or inner card contents.
@MainActor
@Observable
final class WeftPendulumCardChannel {
    private var state: WeftPendulumState = .rest

    var angleDegrees: Double { state.angleDegrees }
    var offsetY: Double { state.offsetY }

    func apply(_ newState: WeftPendulumState) {
        if angleDegrees != newState.angleDegrees || offsetY != newState.offsetY {
            state = newState
        }
    }

    func reset() {
        apply(.rest)
    }
}

/// Per-card observable free-fall channel so 120 Hz gravity/tumble updates mutate ONLY the
/// falling card's GPU transform and opacity without touching hanging cards on the cord.
@MainActor
@Observable
final class WeftFreeFallCardChannel {
    private var state: WeftFreeFallState

    var offsetX: Double { state.offsetX }
    var offsetY: Double { state.offsetY }
    var angleDegrees: Double { state.angleDegrees }
    var scale: Double { state.scale }
    var opacity: Double { state.opacity }
    var claspReleaseProgress: Double { state.claspReleaseProgress }

    init(initialState: WeftFreeFallState = WeftFreeFallState()) {
        self.state = initialState
    }

    func apply(_ newState: WeftFreeFallState) {
        if state != newState {
            state = newState
        }
    }
}

/// Frozen release geometry for a Golden Weft card detaching into free-fall (`takeDown`).
public struct WeftFreeFallCardSnapshot: Identifiable {
    public let id: UUID
    public let asset: WeaveAsset
    public let startX: CGFloat
    public let ropeY: CGFloat
    public let cardWidth: CGFloat
    public let sizePreset: WeaveWeftSize
    public let wasSelected: Bool
    let channel: WeftFreeFallCardChannel
}

/// On-demand, auto-sleeping 120Hz `CADisplayLink` 2D damped pendulum + free-fall driver for Golden Weft (`金纬`).
///
/// Hard invariants (`MOTION_STANDARD.md` V2.0):
/// - **Zero idle CPU (`< 0.1%` at rest)**: `displayLink` is created ONLY when an impulse or free-fall
///   wakes at least one card, and is immediately invalidated & released the frame every card converges
///   below `WeftPendulumSolver.silkCard` rest epsilon and all falling cards complete.
/// - **Zero leaks (`BKD-12`)**: `isolated deinit` unconditionally invalidates the link.
/// - **Reduce Motion**: pendulum impulses are ignored; free-falls degrade to a short opacity-only fade.
@MainActor
final class WeftPendulumPhysics {
    private let solver: WeftPendulumSolver
    private let freeFallSolver: WeftFreeFallSolver
    private var states: [UUID: WeftPendulumState] = [:]
    private var channels: [UUID: WeftPendulumCardChannel] = [:]
    private var freeFallStates: [UUID: WeftFreeFallState] = [:]
    private var freeFallChannels: [UUID: WeftFreeFallCardChannel] = [:]
    private var pendingScrollFrame: (@MainActor () -> Void)?
    private var displayLink: CADisplayLink?
    private var lastTickTimestamp: CFTimeInterval = 0
    private var proxy: DisplayLinkProxy?

    var onFreeFallCompleted: (@MainActor ([UUID]) -> Void)?

    var isAwake: Bool { displayLink != nil }
    var hasActiveFreeFalls: Bool { !freeFallStates.isEmpty }

    init(
        solver: WeftPendulumSolver = .silkCard,
        freeFallSolver: WeftFreeFallSolver = .silkCard
    ) {
        self.solver = solver
        self.freeFallSolver = freeFallSolver
    }

    isolated deinit {
        sleep()
    }

    /// Snapshots the live pendulum state for `assetID` so a detaching card preserves $C^1$ angle & velocity.
    func snapshotState(for assetID: UUID) -> WeftPendulumState {
        states[assetID] ?? .rest
    }

    /// Launches a 120 Hz free-fall simulation for a detached card on the shared auto-sleeping display link.
    func startFreeFall(
        assetID: UUID,
        plumbAngleDegrees: Double,
        seedSign: Double,
        dropDistance: Double,
        reduceMotion: Bool,
        window: NSWindow?
    ) -> WeftFreeFallCardChannel {
        let pendulum = states.removeValue(forKey: assetID) ?? .rest
        channels[assetID]?.reset()
        let initial = freeFallSolver.makeInitialState(
            from: pendulum,
            plumbAngleDegrees: plumbAngleDegrees,
            seedSign: seedSign,
            dropDistance: dropDistance,
            reduceMotion: reduceMotion
        )
        let channel = WeftFreeFallCardChannel(initialState: initial)
        freeFallStates[assetID] = initial
        freeFallChannels[assetID] = channel
        wakeIfNeeded(window: window)
        return channel
    }

    /// Cancels any in-flight free-fall matching `ids` (e.g. instant `⌘Z` undo mid-fall).
    func cancelFreeFalls(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            freeFallStates.removeValue(forKey: id)
            freeFallChannels.removeValue(forKey: id)
        }
        sleepIfIdle()
    }

    /// Clears all in-flight free-fall simulations immediately (e.g. panel dismiss / shutdown).
    func clearFreeFalls() {
        freeFallStates.removeAll()
        freeFallChannels.removeAll()
        sleepIfIdle()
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
            resetMotion()
            channels.removeAll()
            return
        }
        states = states.filter { activeIDs.contains($0.key) }
        channels = channels.filter { activeIDs.contains($0.key) }
        sleepIfIdle()
    }

    /// Precise wheel events and their native momentum can arrive faster than a frame.
    /// Drain the latest target on the same display link that already advances the pendulums.
    func scheduleScrollFrame(in window: NSWindow, update: @escaping @MainActor () -> Void) {
        pendingScrollFrame = update
        wakeIfNeeded(window: window)
        if displayLink == nil { commitScrollFrame() }
    }

    func cancelScrollFrame() {
        pendingScrollFrame = nil
        sleepIfIdle()
    }

    /// Feeds horizontal scroll delta into hanging cards as inertial pendulum sway.
    /// Cards sway opposite to scroll travel, with subtle index-based mass variation so the weft ripples organically.
    func applyScrollImpulse(
        _ frame: WeftWheelFrame,
        cardIDs: [(index: Int, id: UUID)],
        window: NSWindow?
    ) {
        guard !cardIDs.isEmpty, frame.verticalImpulse > 0 else { return }
        let nearbyIDs = Set(cardIDs.map(\.id))
        for id in Array(states.keys) where !nearbyIDs.contains(id) {
            states.removeValue(forKey: id)
            channels[id]?.reset()
        }
        for (index, id) in cardIDs {
            let phaseScale = 0.88 + Double(index % 4) * 0.08
            var state = states[id] ?? .rest
            solver.applyImpulse(
                to: &state,
                angularVelocityDelta: frame.angularImpulse * phaseScale,
                verticalVelocityDelta: frame.verticalImpulse * (index.isMultiple(of: 2) ? 1.0 : 0.75)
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
            resetMotion()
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

    /// Applies a gentle cascading breeze across the cards near the viewport.
    func applyBreeze(cardIDs: [(index: Int, id: UUID)], window: NSWindow?) {
        guard !cardIDs.isEmpty else { return }
        for (index, id) in cardIDs {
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

    /// Advances all active pendulums and free-fall cards by an explicit timestep (used both by the display link and unit tests).
    func step(dt: TimeInterval) {
        commitScrollFrame()
        if !states.isEmpty {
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
        }

        if !freeFallStates.isEmpty {
            var completedIDs: [UUID] = []
            for id in Array(freeFallStates.keys) {
                guard var state = freeFallStates[id] else { continue }
                let stillFalling = freeFallSolver.step(&state, dt: dt)
                freeFallChannels[id]?.apply(state)
                if stillFalling {
                    freeFallStates[id] = state
                } else {
                    completedIDs.append(id)
                }
            }
            if !completedIDs.isEmpty {
                for id in completedIDs {
                    freeFallStates.removeValue(forKey: id)
                    freeFallChannels.removeValue(forKey: id)
                }
                onFreeFallCompleted?(completedIDs)
            }
        }
        sleepIfIdle()
    }

    /// Stops the display link immediately and resets all cards cleanly to rest.
    func reset() {
        pendingScrollFrame = nil
        freeFallStates.removeAll()
        freeFallChannels.removeAll()
        resetMotion()
    }

    func resetMotion() {
        states.removeAll()
        for channel in channels.values {
            channel.reset()
        }
        sleepIfIdle()
    }

    /// Invalidates the `CADisplayLink` so idle CPU drops to `0%`.
    func sleep() {
        displayLink?.invalidate()
        displayLink = nil
        proxy = nil
        lastTickTimestamp = 0
    }

    private func wakeIfNeeded(window: NSWindow?) {
        guard displayLink == nil, pendingScrollFrame != nil || !states.isEmpty || !freeFallStates.isEmpty else { return }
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

    private func commitScrollFrame() {
        let update = pendingScrollFrame
        pendingScrollFrame = nil
        update?()
    }

    private func sleepIfIdle() {
        if pendingScrollFrame == nil && states.isEmpty && freeFallStates.isEmpty { sleep() }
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
