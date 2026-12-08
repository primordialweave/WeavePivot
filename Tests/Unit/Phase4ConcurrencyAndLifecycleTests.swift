import AppKit
import Foundation
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveArchiveConvertPlugin
@testable import WeaveCapturePlugin

final class Phase4ConcurrencyAndLifecycleTests: XCTestCase {
    private func makeTempDirectory(label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-phase4-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - 1. P2-8: Race-Free AsyncStream Subscription & Cancellation (`KernelEventBus`, `TaskEngine`)

    func testKernelEventBusImmediateCancellationHasZeroObserverLeak() async {
        let bus = KernelEventBus()

        // Rapidly subscribe and cancel immediately from multiple tasks while publishing concurrently.
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for index in 0..<150 {
                    await bus.publish(
                        .pluginStateChanged(pluginID: "test.publisher.\(index)", isActive: index.isMultiple(of: 2))
                    )
                }
            }
            for _ in 0..<250 {
                group.addTask {
                    let stream = bus.events()
                    let consumer = Task {
                        for await _ in stream {
                            break
                        }
                    }
                    consumer.cancel()
                    await consumer.value
                }
            }
        }

        for _ in 0..<20 {
            if await bus.observerCount() == 0 { break }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        let remaining = await bus.observerCount()
        XCTAssertEqual(remaining, 0, "Immediate AsyncStream cancellation must never leak KernelEventBus observers")
    }

    func testTaskEngineImmediateCancellationHasZeroObserverLeak() async {
        let engine = TaskEngine()

        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for index in 0..<40 {
                    _ = await engine.run(
                        TaskSubmission(
                            kind: "capture",
                            pluginID: "test.phase4",
                            titleKey: "task.phase4",
                            titleFallback: "Phase4Task-\(index)"
                        )
                    ) { _, _ in [] }
                }
            }
            for _ in 0..<250 {
                group.addTask {
                    let stream = engine.snapshots()
                    let consumer = Task {
                        for await _ in stream {
                            break
                        }
                    }
                    consumer.cancel()
                    await consumer.value
                }
            }
        }

        for _ in 0..<20 {
            if await engine.observerCount() == 0 { break }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        let remaining = await engine.observerCount()
        XCTAssertEqual(remaining, 0, "Immediate AsyncStream cancellation must never leak TaskEngine observers")
    }

    // MARK: - 2. P2-10: Non-Blocking Activation Timeout & Concurrent Bounded Live-Wing Queries

    private final class UncooperativeSlowActivatePlugin: WeavePlugin, @unchecked Sendable {
        let manifest: PluginManifest
        let semaphore = DispatchSemaphore(value: 0)

        init(id: String) {
            self.manifest = PluginManifest(
                id: id,
                displayNameKey: "plugin.test.slow",
                summaryKey: "plugin.test.slow",
                iconName: "plugins",
                category: .utilities,
                version: "1.0.0",
                minKernelVersion: "0.1.0",
                tier: .builtInCore,
                requiredCapabilities: [],
                optionalCapabilities: [],
                activationEvents: [.onLaunch],
                canDisable: true
            )
        }

        func activate(context: PluginContext) async throws {
            // Deliberately ignores Swift cooperative cancellation (simulates hung plugin).
            let sem = semaphore
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                DispatchQueue.global(qos: .utility).async {
                    _ = sem.wait(timeout: .now() + 2.5)
                    cont.resume()
                }
            }
        }

        func deactivate() async {}
    }

    func testPluginRegistryActivationTimeoutReturnsPromptlyForUncooperativePlugin() async throws {
        let registry = PluginRegistry(activationTimeoutSeconds: 0.08)
        let hungPlugin = UncooperativeSlowActivatePlugin(id: "com.test.phase4.hung-activate")
        defer { hungPlugin.semaphore.signal() }

        try await registry.register(hungPlugin)

        let start = CFAbsoluteTimeGetCurrent()
        do {
            try await registry.activate(id: hungPlugin.manifest.id)
            XCTFail("Expected activationTimedOut for uncooperative plugin")
        } catch let error as PluginRegistryError {
            guard case .activationTimedOut(let pid, _) = error else {
                XCTFail("Unexpected PluginRegistryError: \(error)")
                return
            }
            XCTAssertEqual(pid, hungPlugin.manifest.id)
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        XCTAssertLessThan(
            elapsed,
            0.9,
            "Activation timeout must not block waiting for an uncooperative plugin (elapsed: \(elapsed)s)"
        )
    }

    private actor LiveWingQueryRendezvous {
        private let stream = AsyncStream<Void>.makeStream()
        private var firstQueryStarted = false

        func waitForBothQueries() async {
            if firstQueryStarted {
                stream.continuation.finish()
            } else {
                firstQueryStarted = true
                for await _ in stream.stream {}
            }
        }
    }

    private final class LiveWingTestPlugin: IslandWidgetContributing, @unchecked Sendable {
        let manifest: PluginManifest
        let islandWidgets: [IslandWidgetDescriptor]
        let delaySeconds: TimeInterval
        let snapshotLabel: String
        let semaphore: DispatchSemaphore?
        let rendezvous: LiveWingQueryRendezvous?

        init(
            id: String,
            widgetID: String,
            delaySeconds: TimeInterval = 0,
            label: String,
            uncooperative: Bool = false,
            rendezvous: LiveWingQueryRendezvous? = nil
        ) {
            self.manifest = PluginManifest(
                id: id,
                displayNameKey: "plugin.test.wing",
                summaryKey: "plugin.test.wing",
                iconName: "plugins",
                category: .utilities,
                version: "1.0.0",
                minKernelVersion: "0.1.0",
                tier: .builtInCore,
                requiredCapabilities: [],
                optionalCapabilities: [],
                activationEvents: [.onLaunch],
                canDisable: true
            )
            self.islandWidgets = [
                IslandWidgetDescriptor(
                    id: widgetID,
                    pluginID: id,
                    displayNameKey: "plugin.test.wing",
                    supportsDormantLiveWing: true
                )
            ]
            self.delaySeconds = delaySeconds
            self.snapshotLabel = label
            self.semaphore = uncooperative ? DispatchSemaphore(value: 0) : nil
            self.rendezvous = rendezvous
        }

        func activate(context: PluginContext) async throws {}
        func deactivate() async {}

        func renderIslandWidget(
            widgetID: String,
            size: IslandWidgetSize,
            isCompartment: Bool,
            fieldValues: [String: PluginSettingValue]
        ) async -> JadeDeclarativeViewSnapshot {
            JadeDeclarativeViewSnapshot(title: snapshotLabel, nodes: [])
        }

        func islandLiveWingSnapshot(widgetID: String) async -> IslandWidgetLiveWingSnapshot? {
            if let rendezvous {
                await rendezvous.waitForBothQueries()
            } else if let sem = semaphore {
                let wait = delaySeconds
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global(qos: .utility).async {
                        _ = sem.wait(timeout: .now() + wait)
                        cont.resume()
                    }
                }
            }
            return IslandWidgetLiveWingSnapshot(
                widgetID: widgetID,
                iconName: "plugins",
                leftLabel: snapshotLabel
            )
        }
    }

    func testPluginRegistryLiveWingQueriesRunConcurrentlyAndIsolateStalledWidget() async throws {
        let registry = PluginRegistry()
        let rendezvous = LiveWingQueryRendezvous()
        let fastA = LiveWingTestPlugin(
            id: "com.test.phase4.wing-fast-a",
            widgetID: "wing.fast.a",
            label: "FastA",
            rendezvous: rendezvous
        )
        let fastB = LiveWingTestPlugin(
            id: "com.test.phase4.wing-fast-b",
            widgetID: "wing.fast.b",
            label: "FastB",
            rendezvous: rendezvous
        )
        let stalled = LiveWingTestPlugin(
            id: "com.test.phase4.wing-stalled",
            widgetID: "wing.stalled",
            delaySeconds: 2.0,
            label: "Stalled",
            uncooperative: true
        )
        defer { stalled.semaphore?.signal() }

        try await registry.register(fastA)
        try await registry.register(fastB)
        try await registry.register(stalled)
        try await registry.activate(id: fastA.manifest.id)
        try await registry.activate(id: fastB.manifest.id)
        try await registry.activate(id: stalled.manifest.id)

        let start = CFAbsoluteTimeGetCurrent()
        let results = await registry.activeIslandLiveWingSnapshots(perWidgetTimeoutSeconds: 0.5)
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        XCTAssertLessThan(
            elapsed,
            1.5,
            "Bounded concurrent live-wing fan-out must isolate stalled plugins (elapsed: \(elapsed)s)"
        )
        let labels = Set(results.compactMap(\.snapshot.leftLabel))
        XCTAssertEqual(labels, ["FastA", "FastB"])
    }

    // MARK: - 3. P2-10: Off-Pool SQLite VACUUM & WAL Compaction Safety

    func testSQLiteAssetRepositoryOffPoolCompactionIsThreadSafeUnderConcurrentReads() async throws {
        let dir = try makeTempDirectory(label: "sqlite-vacuum")
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("weavepivot.sqlite")
        let blobDir = dir.appendingPathComponent("blobs", isDirectory: true)
        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobDir))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)

        let now = Date()
        var drafts: [SQLiteAssetRepository.ManagedAssetDraft] = []
        for idx in 0..<24 {
            let text = "Phase 4 compaction payload #\(idx) " + String(repeating: "x", count: 256)
            let data = Data(text.utf8)
            let asset = WeaveAsset(
                id: UUID(),
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "txt"),
                contentFingerprint: "phase4-fp-\(idx)-\(UUID().uuidString)",
                sourceBundleID: "com.test.phase4",
                isPinned: idx < 4,
                sourceAvailability: .available,
                byteCount: Int64(data.count),
                createdAt: now.addingTimeInterval(TimeInterval(idx)),
                updatedAt: now.addingTimeInterval(TimeInterval(idx))
            )
            drafts.append(SQLiteAssetRepository.ManagedAssetDraft(asset: asset, title: "Item \(idx)", searchText: text, blobData: data))
        }
        _ = try await repo.publishManagedAssets(drafts)

        // Trigger off-pool VACUUM + WAL checkpoint concurrently with read queries.
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await repo.clearClipboardHistory()
            }
            group.addTask {
                try await repo.compactClipboardHistoryAfterRemoval()
            }
            for _ in 0..<6 {
                group.addTask {
                    _ = try await repo.query(AssetQuery(scope: .clipboardHistory))
                }
            }
            try await group.waitForAll()
        }

        let afterClear = try await repo.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertEqual(afterClear.count, 0)
    }

    // MARK: - 4. P2-8: Ordered FIFO Plugin Network Auth Mutations (`ApplicationController`)

    @MainActor
    func testApplicationControllerNetworkAuthMutationsStayStrictlyFIFO() async {
        let controller = ApplicationController(automated: true)
        let pluginID = "com.test.phase4.net-fifo"
        let allowOneHost = PluginNetworkAuthorization(
            isEnabled: true,
            approvedDomains: ["api.example.com"]
        )

        // Rapidly interleave authorize → revoke cycles; the final revoke must ALWAYS win.
        for _ in 0..<20 {
            controller.updatePluginNetworkAuthorization(allowOneHost, for: pluginID)
            controller.revokeAllPluginNetworkAuthorizations()
        }
        await controller.awaitPendingPluginNetworkAuthSync()

        let finalAuth = await controller.pluginNetworkGateway.authorization(for: pluginID)
        XCTAssertEqual(
            finalAuth,
            .defaultOffline,
            "Serial FIFO network auth queue must guarantee final revoke is never overwritten by earlier enable"
        )
        XCTAssertEqual(controller.pluginNetworkAuthorization(for: pluginID), .defaultOffline)
    }

    // MARK: - 5. P2-18: Multi-Screen `displayPolicy` Pointer Retargeting Guard

    func testIslandStageHostPointerDisplayRetargetingRespectsDisplayPolicy() {
        XCTAssertTrue(
            IslandStageHost.allowsPointerDisplayRetargeting(policy: .followActivePointer, isLivePreviewActive: false)
        )
        XCTAssertFalse(
            IslandStageHost.allowsPointerDisplayRetargeting(policy: .followActivePointer, isLivePreviewActive: true),
            "Live settings preview must lock screen retargeting"
        )
        XCTAssertFalse(
            IslandStageHost.allowsPointerDisplayRetargeting(policy: .builtInNotchOnly, isLivePreviewActive: false)
        )
        XCTAssertFalse(
            IslandStageHost.allowsPointerDisplayRetargeting(policy: .primaryDisplayOnly, isLivePreviewActive: false)
        )
    }

    // MARK: - 6. P2-8 & P2-19: Thread-Safe `CapturePlugin` / `ArchiveConvertPlugin` Activation State

    func testCaptureAndArchiveConvertPluginsConcurrentIsActivatedReadsAreRaceFree() async throws {
        let blobStore = ManagedBlobStore(memoryOnlyWithMaxPayloadBytes: 1_048_576)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let taskEngine = TaskEngine()

        let capturePlugin = await MainActor.run {
            let noOp = NoOpAutomatedCaptureBroker()
            let coord = CaptureCoordinator(
                repository: repo,
                taskEngine: taskEngine,
                permissionProvider: noOp,
                capturer: noOp,
                pasteboardWriter: { _, _ in }
            )
            return CapturePlugin(coordinator: coord)
        }
        let archivePlugin = await MainActor.run {
            let store = ArchiveConvertStore(repository: repo, taskEngine: taskEngine, persistsFavorites: false)
            return ArchiveConvertPlugin(store: store)
        }

        let kernelVersion = SemanticVersion(major: 0, minor: 1, patch: 0)
        let captureContext = PluginContext(
            pluginID: capturePlugin.manifest.id,
            grantedCapabilities: capturePlugin.manifest.requiredCapabilities,
            kernelVersion: kernelVersion,
            services: nil
        )
        let archiveContext = PluginContext(
            pluginID: archivePlugin.manifest.id,
            grantedCapabilities: archivePlugin.manifest.requiredCapabilities,
            kernelVersion: kernelVersion,
            services: nil
        )

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for _ in 0..<25 {
                    try await capturePlugin.activate(context: captureContext)
                    await capturePlugin.deactivate()
                }
            }
            group.addTask {
                for _ in 0..<25 {
                    try await archivePlugin.activate(context: archiveContext)
                    await archivePlugin.deactivate()
                }
            }
            for _ in 0..<6 {
                group.addTask {
                    for _ in 0..<200 {
                        _ = capturePlugin.isActivated
                        _ = archivePlugin.isActivated
                    }
                }
            }
            try await group.waitForAll()
        }

        XCTAssertFalse(capturePlugin.isActivated)
        XCTAssertFalse(archivePlugin.isActivated)
    }
}
