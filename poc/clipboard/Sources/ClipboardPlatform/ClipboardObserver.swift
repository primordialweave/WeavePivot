import ClipboardDomain
import Foundation

public struct ClipboardCounters: Sendable {
    public fileprivate(set) var polls = 0
    public fileprivate(set) var changeCountReads = 0
    public fileprivate(set) var payloadReadCalls = 0
    public fileprivate(set) var changeJumpObservations = 0
    public fileprivate(set) var rejected = 0
    public fileprivate(set) var inserted = 0
}

public struct PollBackoff: Sendable {
    public let minimum: Double
    public let maximum: Double
    public private(set) var interval: Double

    public init(minimum: Double, maximum: Double) {
        precondition(minimum > 0 && minimum.isFinite && maximum.isFinite && maximum >= minimum)
        self.minimum = minimum
        self.maximum = maximum
        interval = minimum
    }

    public mutating func update(changed: Bool) {
        interval = changed ? minimum : min(maximum, interval * 2)
    }
}

@MainActor
public final class ClipboardObserver {
    public private(set) var history: ClipHistory
    public private(set) var counters = ClipboardCounters()
    public private(set) var backoff: PollBackoff
    public private(set) var issues: [ClipReadIssue] = []
    public private(set) var running = false
    private let reader: any ClipReading
    private var lastCount: Int
    private var timer: Task<Void, Never>?

    public init(reader: any ClipReading, history: ClipHistory,
                minimumInterval: Double, maximumInterval: Double) {
        self.reader = reader
        self.history = history
        backoff = PollBackoff(minimum: minimumInterval, maximum: maximumInterval)
        lastCount = reader.changeCount // Baseline existing content without reading its payload.
    }

    public func setExcludedApplications(_ values: Set<String>) {
        history.excludedApplications = values
    }

    public func poll() {
        guard !history.paused else { return }
        counters.polls += 1
        counters.changeCountReads += 1
        let count = reader.changeCount
        let changed = count != lastCount
        backoff.update(changed: changed)
        guard changed else { return }
        if count > lastCount && count - lastCount > 1 { counters.changeJumpObservations += 1 }
        lastCount = count
        // A change-count jump is not an exact count of lost clipboard items.
        switch reader.provenance {
        case .verifiedApplication(let source) where history.excludedApplications.contains(source):
            counters.rejected += 1
            return
        case .unknown where history.unknownSourcePolicy == .reject:
            counters.rejected += 1
            return
        default: break
        }
        counters.payloadReadCalls += 1
        for result in reader.readPayloads() {
            switch result {
            case .skipped(let issue):
                issues.append(issue)
                if issues.count > 32 { issues.removeFirst(issues.count - 32) }
                counters.rejected += 1
            case .payload(let payload):
                switch history.insert(payload) {
                case .inserted: counters.inserted += 1
                case .deduplicated: break
                case .rejected: counters.rejected += 1
                }
            }
        }
    }

    public func pause() {
        stop()
        history.setPaused(true)
    }

    public func resume() {
        history.setPaused(false)
        suppressCurrent()
        start()
    }

    public func clear() {
        history.clear()
        issues.removeAll()
        suppressCurrent() // Do not re-collect the current clip after Clear.
    }

    public func suppressCurrent() {
        lastCount = reader.changeCount
        backoff.update(changed: true)
    }

    public func start() {
        guard !running, !history.paused else { return }
        running = true
        timer = Task { [weak self] in
            while !Task.isCancelled {
                guard self?.running == true, let interval = self?.backoff.interval else { return }
                // Only the numeric interval survives the suspension, not self.
                do { try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000)) }
                catch { return }
                guard !Task.isCancelled, self?.running == true else { return }
                self?.poll()
            }
        }
    }

    deinit { timer?.cancel() }

    public func stop() {
        running = false
        timer?.cancel()
        timer = nil
    }
}
