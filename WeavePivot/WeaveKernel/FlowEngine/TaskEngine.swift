import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

/// Pure kernel execution engine managing queued, running, and completed task records.
public actor TaskEngine: TaskExecuting {
    public typealias TaskWork = @Sendable (UUID, @escaping @Sendable (Double) async -> Void) async throws -> [UUID]

    private static let maxRetainedTerminalRecords = 200

    private var recordsByID: [UUID: TaskRecord] = [:]
    private var recordOrder: [UUID] = []
    private var runningHandles: [UUID: Task<Void, Never>] = [:]
    private var continuations: [UUID: AsyncStream<[TaskRecord]>.Continuation] = [:]

    public init() {}

    deinit {
        for handle in runningHandles.values {
            handle.cancel()
        }
        for continuation in continuations.values {
            continuation.finish()
        }
    }

    /// Submits a metadata-only task record in the queued state and broadcasts updates.
    public func submit(_ request: TaskSubmission) async -> UUID {
        let now = Date()
        let record = TaskRecord(
            kind: request.kind,
            pluginID: request.pluginID,
            titleKey: request.titleKey,
            titleFallback: request.titleFallback,
            feedbackPolicy: request.feedbackPolicy,
            inputAssetIDs: request.inputAssetIDs,
            state: .queued,
            progress: 0.0,
            isCancellable: request.isCancellable,
            createdAt: now,
            updatedAt: now
        )
        insertRecord(record)
        broadcast()
        return record.id
    }

    /// Submits and executes an asynchronous work item under task tracking and cancellation support.
    @discardableResult
    public func run(
        _ request: TaskSubmission,
        work: @escaping TaskWork
    ) async -> UUID {
        let now = Date()
        let record = TaskRecord(
            kind: request.kind,
            pluginID: request.pluginID,
            titleKey: request.titleKey,
            titleFallback: request.titleFallback,
            feedbackPolicy: request.feedbackPolicy,
            inputAssetIDs: request.inputAssetIDs,
            state: .running,
            progress: 0.0,
            isCancellable: request.isCancellable,
            createdAt: now,
            updatedAt: now
        )
        insertRecord(record)
        broadcast()

        let taskID = record.id
        let handle = Task { [weak self] in
            guard let self else { return }
            do {
                let outputIDs = try await work(taskID) { fraction in
                    await self.updateProgress(id: taskID, progress: fraction)
                }
                if Task.isCancelled {
                    await self.finishCancelled(id: taskID)
                } else {
                    await self.finishSucceeded(id: taskID, outputAssetIDs: outputIDs)
                }
            } catch is CancellationError {
                await self.finishCancelled(id: taskID)
            } catch {
                if Task.isCancelled {
                    await self.finishCancelled(id: taskID)
                } else {
                    await self.finishFailed(id: taskID, errorSummary: error.localizedDescription)
                }
            }
        }
        runningHandles[taskID] = handle
        return taskID
    }

    /// Cancels an active or queued task if cancellable.
    /// Keeps the running handle until the underlying task finishes cleanup so `awaitCompletion(id:)`
    /// waits for cooperative teardown instead of returning early.
    public func cancel(id: UUID) async {
        guard let existing = recordsByID[id], !existing.state.isTerminal, existing.isCancellable else {
            return
        }
        runningHandles[id]?.cancel()
        var updated = existing
        updated.state = .cancelled
        updated.updatedAt = Date()
        recordsByID[id] = updated
        if runningHandles[id] == nil {
            pruneCompletedRecords()
        }
        broadcast()
    }

    /// Returns a live stream of ordered task snapshots starting with the current state.
    public nonisolated func snapshots() -> AsyncStream<[TaskRecord]> {
        AsyncStream { continuation in
            let observerID = UUID()
            Task {
                await self.registerObserver(id: observerID, continuation: continuation)
            }
            continuation.onTermination = { _ in
                Task {
                    await self.removeObserver(id: observerID)
                }
            }
        }
    }

    public func currentSnapshots() async -> [TaskRecord] {
        orderedRecords()
    }

    public func record(id: UUID) async -> TaskRecord? {
        recordsByID[id]
    }

    public func activeCount() async -> Int {
        recordsByID.values.filter { !$0.state.isTerminal }.count
    }

    public func awaitCompletion(id: UUID) async {
        await runningHandles[id]?.value
    }

    private func registerObserver(id: UUID, continuation: AsyncStream<[TaskRecord]>.Continuation) {
        continuations[id] = continuation
        continuation.yield(orderedRecords())
    }

    private func removeObserver(id: UUID) {
        continuations.removeValue(forKey: id)
    }

    private func insertRecord(_ record: TaskRecord) {
        recordsByID[record.id] = record
        recordOrder.insert(record.id, at: 0)
    }

    private func updateProgress(id: UUID, progress: Double) {
        guard var existing = recordsByID[id], existing.state == .running else { return }
        existing.progress = min(max(progress, 0.0), 1.0)
        existing.updatedAt = Date()
        recordsByID[id] = existing
        broadcast()
    }

    private func finishSucceeded(id: UUID, outputAssetIDs: [UUID]) {
        runningHandles.removeValue(forKey: id)
        guard var existing = recordsByID[id], !existing.state.isTerminal else {
            pruneCompletedRecords()
            return
        }
        existing.state = .succeeded
        existing.progress = 1.0
        existing.outputAssetIDs = outputAssetIDs
        existing.updatedAt = Date()
        recordsByID[id] = existing
        pruneCompletedRecords()
        broadcast()
    }

    private func finishFailed(id: UUID, errorSummary: String) {
        runningHandles.removeValue(forKey: id)
        guard var existing = recordsByID[id], !existing.state.isTerminal else {
            pruneCompletedRecords()
            return
        }
        existing.state = .failed
        existing.errorSummary = errorSummary
        existing.updatedAt = Date()
        recordsByID[id] = existing
        pruneCompletedRecords()
        broadcast()
    }

    private func finishCancelled(id: UUID) {
        runningHandles.removeValue(forKey: id)
        guard var existing = recordsByID[id], !existing.state.isTerminal else {
            pruneCompletedRecords()
            return
        }
        existing.state = .cancelled
        existing.updatedAt = Date()
        recordsByID[id] = existing
        pruneCompletedRecords()
        broadcast()
    }

    private func pruneCompletedRecords() {
        var terminalCount = 0
        var retained: [UUID] = []
        retained.reserveCapacity(recordOrder.count)
        for id in recordOrder {
            guard let record = recordsByID[id] else { continue }
            if record.state.isTerminal && runningHandles[id] == nil {
                terminalCount += 1
                if terminalCount > Self.maxRetainedTerminalRecords {
                    recordsByID.removeValue(forKey: id)
                    continue
                }
            }
            retained.append(id)
        }
        recordOrder = retained
    }

    private func orderedRecords() -> [TaskRecord] {
        recordOrder.compactMap { recordsByID[$0] }
    }

    private func broadcast() {
        let snapshot = orderedRecords()
        for continuation in continuations.values {
            continuation.yield(snapshot)
        }
    }
}
