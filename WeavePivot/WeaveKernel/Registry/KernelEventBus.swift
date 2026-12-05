import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Thread-safe synchronous observer registry preventing the AsyncStream
/// `onTermination`-before-`Task { addObserver }` leak race (`P2-8`).
private final class KernelEventObserverBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [UUID: AsyncStream<KernelEvent>.Continuation] = [:]

    func register(id: UUID, continuation: AsyncStream<KernelEvent>.Continuation) {
        lock.withLock {
            continuations[id] = continuation
        }
    }

    func remove(id: UUID) {
        lock.withLock {
            _ = continuations.removeValue(forKey: id)
        }
    }

    func broadcast(_ event: KernelEvent) {
        let snapshot = lock.withLock { Array(continuations.values) }
        for continuation in snapshot {
            continuation.yield(event)
        }
    }

    var count: Int {
        lock.withLock { continuations.count }
    }

    func finishAll() {
        let snapshot = lock.withLock {
            let values = Array(continuations.values)
            continuations.removeAll()
            return values
        }
        for continuation in snapshot {
            continuation.finish()
        }
    }
}

/// Typed microkernel event bus broadcasting finite `KernelEvent` cases via `AsyncStream` (`PLUGIN_ARCHITECTURE.md §9`).
/// Zero AppKit / SwiftUI dependency; registers & cleans up observers synchronously so immediate
/// cancellation or immediate publishing can neither drop events nor leak continuations (`P2-8`).
public actor KernelEventBus: PluginEventSubscribing {
    private let observerBox = KernelEventObserverBox()
    private var recentEvents: [KernelEvent] = []
    private let maxRecentCount = 32

    public init() {}

    deinit {
        observerBox.finishAll()
    }

    public func publish(_ event: KernelEvent) {
        recentEvents.append(event)
        if recentEvents.count > maxRecentCount {
            recentEvents.removeFirst(recentEvents.count - maxRecentCount)
        }
        observerBox.broadcast(event)
    }

    public nonisolated func events() -> AsyncStream<KernelEvent> {
        let box = observerBox
        return AsyncStream { continuation in
            let id = UUID()
            box.register(id: id, continuation: continuation)
            continuation.onTermination = { _ in
                box.remove(id: id)
            }
        }
    }

    public func observerCount() -> Int {
        observerBox.count
    }

    public func recentHistory() -> [KernelEvent] {
        recentEvents
    }
}
