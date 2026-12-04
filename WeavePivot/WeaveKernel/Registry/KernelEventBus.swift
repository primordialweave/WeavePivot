import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Typed microkernel event bus broadcasting finite `KernelEvent` cases via `AsyncStream` (`PLUGIN_ARCHITECTURE.md §9`).
/// Zero AppKit / SwiftUI dependency; cleans up terminated observers automatically.
public actor KernelEventBus: PluginEventSubscribing {
    private var continuations: [UUID: AsyncStream<KernelEvent>.Continuation] = [:]
    private var recentEvents: [KernelEvent] = []
    private let maxRecentCount = 32

    public init() {}

    deinit {
        for continuation in continuations.values {
            continuation.finish()
        }
    }

    public func publish(_ event: KernelEvent) {
        recentEvents.append(event)
        if recentEvents.count > maxRecentCount {
            recentEvents.removeFirst(recentEvents.count - maxRecentCount)
        }
        for continuation in continuations.values {
            continuation.yield(event)
        }
    }

    public nonisolated func events() -> AsyncStream<KernelEvent> {
        AsyncStream { continuation in
            let id = UUID()
            Task {
                await self.addObserver(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                Task {
                    await self.removeObserver(id: id)
                }
            }
        }
    }

    public func observerCount() -> Int {
        continuations.count
    }

    public func recentHistory() -> [KernelEvent] {
        recentEvents
    }

    private func addObserver(id: UUID, continuation: AsyncStream<KernelEvent>.Continuation) {
        continuations[id] = continuation
    }

    private func removeObserver(id: UUID) {
        continuations.removeValue(forKey: id)
    }
}
