import Foundation
import WeavePluginKit

/// Pure deterministic state machine for `知微` Timers, Stopwatch & Pomodoro (`ADR-034`).
/// Completely UI-free and clock-injectable for instant unit testing.
public struct ZhiweiTimerStateMachine: Sendable, Equatable {
    public private(set) var mode: JadeLivePulseTimerMode
    public private(set) var isRunning: Bool
    public private(set) var isFinished: Bool
    public private(set) var presetMinutes: Int
    public private(set) var pomodoroWorkMinutes: Int
    public private(set) var pomodoroBreakMinutes: Int
    public private(set) var isBreakPhase: Bool
    public private(set) var completedCycles: Int
    public private(set) var remainingSeconds: Int
    public private(set) var elapsedSeconds: Int

    public init(
        mode: JadeLivePulseTimerMode = .pomodoro,
        pomodoroWorkMinutes: Int = 25,
        pomodoroBreakMinutes: Int = 5
    ) {
        let safeWork = max(1, pomodoroWorkMinutes)
        let safeBreak = max(1, pomodoroBreakMinutes)
        self.mode = mode
        self.isRunning = false
        self.isFinished = false
        self.presetMinutes = safeWork
        self.pomodoroWorkMinutes = safeWork
        self.pomodoroBreakMinutes = safeBreak
        self.isBreakPhase = false
        self.completedCycles = 0
        self.remainingSeconds = safeWork * 60
        self.elapsedSeconds = 0
    }

    public var totalTargetSeconds: Int {
        switch mode {
        case .pomodoro:
            return (isBreakPhase ? pomodoroBreakMinutes : pomodoroWorkMinutes) * 60
        case .timer:
            return presetMinutes * 60
        case .stopwatch:
            return 0
        }
    }

    public var progress: Double {
        switch mode {
        case .pomodoro, .timer:
            let total = max(1, totalTargetSeconds)
            let done = total - min(total, max(0, remainingSeconds))
            return min(1.0, max(0.0, Double(done) / Double(total)))
        case .stopwatch:
            // Smooth 60-second lap sweep for visual feedback.
            return Double(elapsedSeconds % 60) / 60.0
        }
    }

    public var displayText: String {
        switch mode {
        case .pomodoro, .timer:
            return ZhiweiFormatters.formatClock(seconds: remainingSeconds)
        case .stopwatch:
            return ZhiweiFormatters.formatClock(seconds: elapsedSeconds)
        }
    }

    public func toDeckState() -> JadeLivePulseTimerState {
        JadeLivePulseTimerState(
            mode: mode,
            isRunning: isRunning,
            isFinished: isFinished,
            displayText: displayText,
            progress: progress,
            presetMinutes: mode == .pomodoro ? pomodoroWorkMinutes : presetMinutes,
            isBreakPhase: isBreakPhase,
            completedCycles: completedCycles
        )
    }

    public mutating func updatePomodoroDurations(workMinutes: Int, breakMinutes: Int) {
        let safeWork = max(1, workMinutes)
        let safeBreak = max(1, breakMinutes)
        pomodoroWorkMinutes = safeWork
        pomodoroBreakMinutes = safeBreak
        if mode == .pomodoro && !isRunning && !isFinished {
            presetMinutes = safeWork
            remainingSeconds = (isBreakPhase ? safeBreak : safeWork) * 60
        }
    }

    public mutating func selectMode(_ next: JadeLivePulseTimerMode) {
        guard mode != next else { return }
        mode = next
        isRunning = false
        isFinished = false
        isBreakPhase = false
        switch next {
        case .pomodoro:
            presetMinutes = pomodoroWorkMinutes
            remainingSeconds = pomodoroWorkMinutes * 60
            elapsedSeconds = 0
        case .timer:
            if ![5, 15, 25, 45].contains(presetMinutes) {
                presetMinutes = 15
            }
            remainingSeconds = presetMinutes * 60
            elapsedSeconds = 0
        case .stopwatch:
            remainingSeconds = 0
            elapsedSeconds = 0
        }
    }

    public mutating func selectPreset(minutes: Int) {
        let clamped = min(180, max(1, minutes))
        presetMinutes = clamped
        isRunning = false
        isFinished = false
        switch mode {
        case .pomodoro:
            pomodoroWorkMinutes = clamped
            isBreakPhase = false
            remainingSeconds = clamped * 60
        case .timer:
            remainingSeconds = clamped * 60
        case .stopwatch:
            mode = .timer
            remainingSeconds = clamped * 60
            elapsedSeconds = 0
        }
    }

    public mutating func toggleRun() {
        if isFinished {
            isFinished = false
            switch mode {
            case .pomodoro:
                remainingSeconds = (isBreakPhase ? pomodoroBreakMinutes : pomodoroWorkMinutes) * 60
            case .timer:
                remainingSeconds = presetMinutes * 60
            case .stopwatch:
                elapsedSeconds = 0
            }
            isRunning = true
            return
        }
        if !isRunning && mode != .stopwatch && remainingSeconds <= 0 {
            remainingSeconds = max(60, totalTargetSeconds)
        }
        isRunning.toggle()
    }

    public mutating func reset() {
        isRunning = false
        isFinished = false
        switch mode {
        case .pomodoro:
            isBreakPhase = false
            remainingSeconds = pomodoroWorkMinutes * 60
            elapsedSeconds = 0
        case .timer:
            remainingSeconds = presetMinutes * 60
            elapsedSeconds = 0
        case .stopwatch:
            remainingSeconds = 0
            elapsedSeconds = 0
        }
    }

    /// Advances the timer by `deltaSeconds` (typically 1 second).
    /// Returns `true` when a countdown or Pomodoro phase completes on this step.
    @discardableResult
    public mutating func advance(by deltaSeconds: Int = 1) -> Bool {
        guard isRunning, deltaSeconds > 0 else { return false }
        switch mode {
        case .stopwatch:
            elapsedSeconds += deltaSeconds
            return false
        case .timer:
            remainingSeconds = max(0, remainingSeconds - deltaSeconds)
            if remainingSeconds == 0 {
                isRunning = false
                isFinished = true
                return true
            }
            return false
        case .pomodoro:
            remainingSeconds = max(0, remainingSeconds - deltaSeconds)
            if remainingSeconds == 0 {
                isRunning = false
                isFinished = true
                if isBreakPhase {
                    isBreakPhase = false
                    remainingSeconds = pomodoroWorkMinutes * 60
                } else {
                    completedCycles += 1
                    isBreakPhase = true
                    remainingSeconds = pomodoroBreakMinutes * 60
                }
                return true
            }
            return false
        }
    }
}

/// Zero-idle-CPU runtime driving `ZhiweiTimerStateMachine` using a cancellable Swift `Task`
/// (`MOT-03` compliant, zero `Timer.scheduledTimer` / `TimelineView`).
public final class ZhiweiTimerController: @unchecked Sendable {
    private let lock = NSLock()
    private var machine: ZhiweiTimerStateMachine
    private var tickTask: Task<Void, Never>?
    private var generation: UInt64 = 0
    private var onStateChanged: (@Sendable (JadeLivePulseTimerState, Bool) -> Void)?

    public init(
        pomodoroWorkMinutes: Int = 25,
        pomodoroBreakMinutes: Int = 5
    ) {
        self.machine = ZhiweiTimerStateMachine(
            mode: .pomodoro,
            pomodoroWorkMinutes: pomodoroWorkMinutes,
            pomodoroBreakMinutes: pomodoroBreakMinutes
        )
    }

    deinit {
        stop()
    }

    public func setObserver(_ observer: (@Sendable (JadeLivePulseTimerState, Bool) -> Void)?) {
        lock.withLock {
            onStateChanged = observer
        }
    }

    public func snapshot() -> JadeLivePulseTimerState {
        lock.withLock { machine.toDeckState() }
    }

    public func updateDurations(workMinutes: Int, breakMinutes: Int) {
        let state: JadeLivePulseTimerState = lock.withLock {
            machine.updatePomodoroDurations(workMinutes: workMinutes, breakMinutes: breakMinutes)
            return machine.toDeckState()
        }
        notify(state: state, didFinish: false)
    }

    public func selectMode(_ mode: JadeLivePulseTimerMode) -> JadeLivePulseTimerState {
        let state: JadeLivePulseTimerState = lock.withLock {
            cancelTickLocked()
            machine.selectMode(mode)
            return machine.toDeckState()
        }
        notify(state: state, didFinish: false)
        return state
    }

    public func selectPreset(minutes: Int) -> JadeLivePulseTimerState {
        let state: JadeLivePulseTimerState = lock.withLock {
            cancelTickLocked()
            machine.selectPreset(minutes: minutes)
            return machine.toDeckState()
        }
        notify(state: state, didFinish: false)
        return state
    }

    @discardableResult
    public func toggleRun() -> JadeLivePulseTimerState {
        let (state, shouldRun): (JadeLivePulseTimerState, Bool) = lock.withLock {
            machine.toggleRun()
            let running = machine.isRunning
            if running {
                startTickLocked()
            } else {
                cancelTickLocked()
            }
            return (machine.toDeckState(), running)
        }
        _ = shouldRun
        notify(state: state, didFinish: false)
        return state
    }

    @discardableResult
    public func reset() -> JadeLivePulseTimerState {
        let state: JadeLivePulseTimerState = lock.withLock {
            cancelTickLocked()
            machine.reset()
            return machine.toDeckState()
        }
        notify(state: state, didFinish: false)
        return state
    }

    public func stop() {
        lock.withLock {
            cancelTickLocked()
            if machine.isRunning {
                machine.toggleRun()
            }
        }
    }

    private func startTickLocked() {
        cancelTickLocked()
        generation &+= 1
        let activeGen = generation
        tickTask = Task.detached(priority: .utility) { [weak self] in
            let clock = ContinuousClock()
            var nextTick = clock.now.advanced(by: .seconds(1))
            while !Task.isCancelled {
                do {
                    try await clock.sleep(until: nextTick, tolerance: .milliseconds(40))
                } catch {
                    break
                }
                guard let self, !Task.isCancelled else { break }
                let step = self.performTickIfCurrent(generation: activeGen)
                guard step.keepGoing else { break }
                self.notify(state: step.state, didFinish: step.didFinish)
                nextTick = nextTick.advanced(by: .seconds(1))
            }
        }
    }

    private func performTickIfCurrent(generation expected: UInt64) -> (keepGoing: Bool, state: JadeLivePulseTimerState, didFinish: Bool) {
        lock.withLock {
            guard generation == expected, machine.isRunning else {
                return (false, machine.toDeckState(), false)
            }
            let finished = machine.advance(by: 1)
            let snap = machine.toDeckState()
            if !machine.isRunning {
                cancelTickLocked()
            }
            return (true, snap, finished)
        }
    }

    private func cancelTickLocked() {
        generation &+= 1
        tickTask?.cancel()
        tickTask = nil
    }

    private func notify(state: JadeLivePulseTimerState, didFinish: Bool) {
        let observer = lock.withLock { onStateChanged }
        observer?(state, didFinish)
    }
}
