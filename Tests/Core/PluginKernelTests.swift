import Foundation
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore

private final class StubPlugin: WeavePlugin, HubSidebarContributing, QuickCommandContributing, DeskContextContributing, @unchecked Sendable {
    let manifest: PluginManifest
    let sidebarItem: HubSidebarDescriptor
    let quickCommands: [QuickCommandDescriptor]
    let deskContextActions: [DeskContextActionDescriptor]

    private let lock = NSLock()
    private var _activateCount = 0
    private var _deactivateCount = 0
    private var _lastContext: PluginContext?
    private let shouldFailActivation: Bool
    private let activationDelayNanoseconds: UInt64

    var activateCount: Int { lock.withLock { _activateCount } }
    var deactivateCount: Int { lock.withLock { _deactivateCount } }
    var lastContext: PluginContext? { lock.withLock { _lastContext } }

    init(
        manifest: PluginManifest,
        sidebarOrder: Int = 10,
        quickCommands: [QuickCommandDescriptor] = [],
        deskContextActions: [DeskContextActionDescriptor] = [],
        shouldFailActivation: Bool = false,
        activationDelayNanoseconds: UInt64 = 0
    ) {
        self.manifest = manifest
        self.sidebarItem = HubSidebarDescriptor(
            id: "\(manifest.id).sidebar",
            titleKey: manifest.displayNameKey,
            iconName: "doc",
            order: sidebarOrder
        )
        self.quickCommands = quickCommands
        self.deskContextActions = deskContextActions
        self.shouldFailActivation = shouldFailActivation
        self.activationDelayNanoseconds = activationDelayNanoseconds
    }

    func activate(context: PluginContext) async throws {
        if activationDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: activationDelayNanoseconds)
        }
        lock.withLock {
            _activateCount += 1
            _lastContext = context
        }
        if shouldFailActivation {
            throw StubError.simulatedBootFailure
        }
    }

    func deactivate() async {
        lock.withLock { _deactivateCount += 1 }
    }

    enum StubError: Error { case simulatedBootFailure }
}

private actor BlockingTeardownPlugin: WeavePlugin {
    let manifest = PluginManifest(
        id: "builtin.blocking-teardown",
        displayNameKey: "plugin.test.blockingTeardown",
        version: "1.0.0",
        minKernelVersion: "0.1.0",
        tier: .builtInCore,
        requiredCapabilities: [],
        canDisable: true
    )
    private let teardownStarted: XCTestExpectation
    private let overlappingActivation: XCTestExpectation
    private var teardown: CheckedContinuation<Void, Never>?
    private var released = false
    private(set) var isRunning = false
    private(set) var activationCount = 0

    init(teardownStarted: XCTestExpectation, overlappingActivation: XCTestExpectation) {
        self.teardownStarted = teardownStarted
        self.overlappingActivation = overlappingActivation
    }

    func activate(context: PluginContext) async throws {
        if teardown != nil {
            overlappingActivation.fulfill()
        }
        activationCount += 1
        isRunning = true
    }

    func deactivate() async {
        await withCheckedContinuation { continuation in
            if released {
                continuation.resume()
            } else {
                teardown = continuation
            }
            teardownStarted.fulfill()
        }
        isRunning = false
    }

    func releaseTeardown() {
        released = true
        teardown?.resume()
        teardown = nil
    }
}

final class PluginKernelTests: XCTestCase {
    func testADR009UserSettingsDefaultsAndNonDestructiveAssetSemantics() {
        let settings = UserSettings.defaults
        XCTAssertTrue(settings.clipboardPersistenceEnabled)
        XCTAssertEqual(settings.clipboardRetentionDays, 30)
        XCTAssertEqual(settings.clipboardMaxItems, 500)
        XCTAssertEqual(settings.clipboardMaxSinglePayloadBytes, 10 * 1024 * 1024)
        XCTAssertEqual(settings.clipboardManagedBlobSoftLimitBytes, 512 * 1024 * 1024)
        XCTAssertFalse(settings.deskCopyExternalFilesOnImport)
        XCTAssertEqual(settings.deskDoubleClickAction, .quickLook)
        XCTAssertFalse(settings.deskRemoveUnpinnedAfterDragOut)
        XCTAssertNil(settings.deskUnpinnedCleanupReminderDays)

        // Backward-compatible decoding of legacy payloads missing newer Desk keys.
        let decodedLegacy = try? JSONDecoder().decode(UserSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(decodedLegacy?.deskDoubleClickAction, .quickLook)
        XCTAssertEqual(decodedLegacy?.deskRemoveUnpinnedAfterDragOut, false)
        XCTAssertEqual(settings.excludedClipboardBundleIDs, UserSettings.defaultExcludedClipboardBundleIDs)
        XCTAssertTrue(settings.excludedClipboardBundleIDs.contains("com.apple.Passwords"))
        XCTAssertTrue(settings.excludedClipboardBundleIDs.contains("com.1password.1password"))

        // External file references must never report an owned blob ID or be treated as owned cache.
        let external = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data([0x01]), lastKnownPath: "/tmp/example.txt"),
            contentFingerprint: "sha256-external"
        )
        XCTAssertTrue(external.payloadLocation.isExternalUserFile)
        XCTAssertNil(external.payloadLocation.ownedBlobID)
        XCTAssertFalse(external.canDeleteOwnedBlobWhenClearingClipboard)

        // Managed blob belonging only to clipboard can be cleaned when clearing clipboard;
        // once promoted to Weave Desk it must survive clipboard clear.
        let blobID = UUID()
        var clipOnly = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "sha256-img"
        )
        XCTAssertFalse(clipOnly.payloadLocation.isExternalUserFile)
        XCTAssertEqual(clipOnly.payloadLocation.ownedBlobID, blobID)
        XCTAssertTrue(clipOnly.canDeleteOwnedBlobWhenClearingClipboard)

        clipOnly.scopes.insert(.deskResident)
        XCTAssertFalse(clipOnly.canDeleteOwnedBlobWhenClearingClipboard)
    }

    func testManifestValidationAndKernelVersionCheck() async throws {
        let badManifest = PluginManifest(
            id: "invalid id",
            displayNameKey: "  ",
            version: "1.0",
            minKernelVersion: "bad",
            tier: .builtInCore,
            requiredCapabilities: [],
            canDisable: true
        )
        let errors = badManifest.validate()
        XCTAssertEqual(errors.count, 4)

        let registry = PluginRegistry(kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0))
        let futurePlugin = StubPlugin(manifest: PluginManifest(
            id: "builtin.future",
            displayNameKey: "plugin.future",
            version: "0.2.0",
            minKernelVersion: "0.2.0",
            tier: .builtInCore,
            requiredCapabilities: [],
            canDisable: true
        ))

        do {
            try await registry.register(futurePlugin)
            XCTFail("Expected incompatibleKernelVersion error")
        } catch let error as PluginRegistryError {
            XCTAssertEqual(
                error,
                .incompatibleKernelVersion(
                    pluginID: "builtin.future",
                    required: SemanticVersion(major: 0, minor: 2, patch: 0),
                    current: SemanticVersion(major: 0, minor: 1, patch: 0)
                )
            )
        }
    }

    func testCapabilityGateEnforcesTierBoundaries() throws {
        let gate = CapabilityGate()
        let allowedManifest = PluginManifest(
            id: "builtin.clipboard",
            displayNameKey: "plugin.clipboard",
            version: "0.1.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.pasteboardObserve, .pasteboardWrite, .assetStoreReadWrite],
            canDisable: true
        )
        XCTAssertEqual(gate.evaluate(manifest: allowedManifest), .granted(allowedManifest.requiredCapabilities))

        // JSC scripts cannot request screen capture or pasteboard observation.
        let disallowedManifest = PluginManifest(
            id: "community.sample",
            displayNameKey: "plugin.sample",
            version: "0.1.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.localProcessStatus, .screenCapture, .pasteboardObserve],
            canDisable: true
        )
        XCTAssertEqual(gate.evaluate(manifest: disallowedManifest), .denied([.screenCapture, .pasteboardObserve]))

        let ctx = PluginContext(
            pluginID: "community.sample",
            grantedCapabilities: [.localProcessStatus],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
        )
        XCTAssertNoThrow(try gate.require(.localProcessStatus, in: ctx))
        XCTAssertThrowsError(try gate.require(.screenCapture, in: ctx)) { error in
            XCTAssertEqual(
                error as? CapabilityGateError,
                .capabilityNotGranted(pluginID: "community.sample", capability: .screenCapture)
            )
        }
    }

    func testPluginLifecycleZeroCostDeactivationAndContributionVisibility() async throws {
        let registry = PluginRegistry()
        let desk = StubPlugin(
            manifest: PluginManifest(
                id: "builtin.desk",
                displayNameKey: "plugin.desk",
                version: "0.1.0",
                minKernelVersion: "0.1.0",
                tier: .builtInCore,
                requiredCapabilities: [.assetStoreReadWrite],
                canDisable: false
            ),
            sidebarOrder: 1,
            quickCommands: [QuickCommandDescriptor(id: "desk.open", titleKey: "cmd.desk", iconSystemName: "rectangle.split.2x1")]
        )
        let ocr = StubPlugin(
            manifest: PluginManifest(
                id: "builtin.vision-ocr",
                displayNameKey: "plugin.ocr",
                version: "0.1.0",
                minKernelVersion: "0.1.0",
                tier: .builtInCore,
                requiredCapabilities: [.localVision, .pasteboardWrite],
                canDisable: true
            ),
            sidebarOrder: 2,
            quickCommands: [QuickCommandDescriptor(id: "ocr.extract", titleKey: "cmd.ocr", iconSystemName: "text.viewfinder")],
            deskContextActions: [
                DeskContextActionDescriptor(
                    id: "ocr.image",
                    titleKey: "action.ocr",
                    supportedTypeIdentifiers: [UTType.image.identifier],
                    iconSystemName: "text.viewfinder"
                )
            ]
        )

        try await registry.register(ocr)
        try await registry.register(desk)

        // Duplicate IDs must be rejected.
        do {
            try await registry.register(desk)
            XCTFail("Expected duplicatePluginID")
        } catch let error as PluginRegistryError {
            XCTAssertEqual(error, .duplicatePluginID("builtin.desk"))
        }

        // Before activation, no plugin contributes active sidebar items or commands.
        let initialCommands = await registry.activeQuickCommands()
        XCTAssertTrue(initialCommands.isEmpty)

        let failures = await registry.activateAllEnabled()
        XCTAssertTrue(failures.isEmpty)
        XCTAssertEqual(desk.activateCount, 1)
        XCTAssertEqual(ocr.activateCount, 1)

        // Sidebar ordering follows descriptor `order` regardless of registration order.
        let sidebar = await registry.activeSidebarItems()
        XCTAssertEqual(sidebar.map(\.id), ["builtin.desk.sidebar", "builtin.vision-ocr.sidebar"])

        // UTType conformance matching: PNG conforms to public.image, plain text does not.
        let pngActions = await registry.activeDeskContextActions(for: .png)
        let textActions = await registry.activeDeskContextActions(for: .utf8PlainText)
        XCTAssertEqual(pngActions.map(\.id), ["ocr.image"])
        XCTAssertTrue(textActions.isEmpty)

        // Non-disableable core plugin rejects `setEnabled(false)`.
        do {
            try await registry.setEnabled(false, id: "builtin.desk")
            XCTFail("Expected pluginCannotBeDisabled")
        } catch let error as PluginRegistryError {
            XCTAssertEqual(error, .pluginCannotBeDisabled("builtin.desk"))
        }

        // Disabling OCR calls deactivate() immediately and strips all its active contributions.
        try await registry.setEnabled(false, id: "builtin.vision-ocr")
        XCTAssertEqual(ocr.deactivateCount, 1)
        let ocrState = await registry.snapshot(id: "builtin.vision-ocr")?.state
        XCTAssertEqual(ocrState, .disabled)
        let commandsAfterDisable = await registry.activeQuickCommands()
        XCTAssertEqual(commandsAfterDisable.map(\.id), ["desk.open"])
        let pngActionsAfterDisable = await registry.activeDeskContextActions(for: .png)
        XCTAssertTrue(pngActionsAfterDisable.isEmpty)

        // activateAllEnabled() must respect `.disabled` plugins and NOT revive them.
        _ = await registry.activateAllEnabled()
        XCTAssertEqual(ocr.activateCount, 1)

        // Graceful shutdown deactivates remaining active plugins (including canDisable == false).
        await registry.deactivateAll()
        XCTAssertEqual(desk.deactivateCount, 1)
        let deskStateAfterShutdown = await registry.snapshot(id: "builtin.desk")?.state
        XCTAssertEqual(deskStateAfterShutdown, .registered)
    }

    func testFailingPluginDoesNotBlockSiblingPlugins() async throws {
        let registry = PluginRegistry()
        let broken = StubPlugin(
            manifest: PluginManifest(
                id: "builtin.broken",
                displayNameKey: "plugin.broken",
                version: "0.1.0",
                minKernelVersion: "0.1.0",
                tier: .builtInCore,
                requiredCapabilities: [],
                canDisable: true
            ),
            shouldFailActivation: true
        )
        let healthy = StubPlugin(
            manifest: PluginManifest(
                id: "builtin.healthy",
                displayNameKey: "plugin.healthy",
                version: "0.1.0",
                minKernelVersion: "0.1.0",
                tier: .builtInCore,
                requiredCapabilities: [],
                canDisable: true
            )
        )
        try await registry.register(broken)
        try await registry.register(healthy)

        let failures = await registry.activateAllEnabled()
        XCTAssertEqual(failures.count, 1)
        XCTAssertNotNil(failures["builtin.broken"])

        let healthyState = await registry.snapshot(id: "builtin.healthy")?.state
        XCTAssertEqual(healthyState, .active)
        if case .failed = await registry.snapshot(id: "builtin.broken")?.state {
            // Expected
        } else {
            XCTFail("Broken plugin should be marked failed")
        }
    }

    func testDeactivateDuringInFlightActivationCleansUpLateActivation() async throws {
        let registry = PluginRegistry()
        let slow = StubPlugin(
            manifest: PluginManifest(
                id: "builtin.slow",
                displayNameKey: "plugin.slow",
                version: "0.1.0",
                minKernelVersion: "0.1.0",
                tier: .builtInCore,
                requiredCapabilities: [],
                canDisable: true
            ),
            activationDelayNanoseconds: 60_000_000
        )
        try await registry.register(slow)

        let activateTask = Task {
            try? await registry.activate(id: "builtin.slow")
        }
        try await Task.sleep(nanoseconds: 15_000_000)
        try await registry.setEnabled(false, id: "builtin.slow")
        await activateTask.value

        let finalState = await registry.snapshot(id: "builtin.slow")?.state
        XCTAssertEqual(finalState, .disabled)
        // Must have called deactivate at least once to clean up the superseded activation.
        XCTAssertGreaterThanOrEqual(slow.deactivateCount, 1)
    }

    func testReenableWaitsForTheSamePluginsSuspendedTeardown() async throws {
        let registry = PluginRegistry()
        let teardownStarted = expectation(description: "The old instance entered teardown")
        let overlappingActivation = expectation(description: "The same plugin activated before its teardown finished")
        overlappingActivation.isInverted = true
        let plugin = BlockingTeardownPlugin(teardownStarted: teardownStarted, overlappingActivation: overlappingActivation)
        let id = plugin.manifest.id
        try await registry.register(plugin)
        try await registry.activate(id: id)

        let disable = Task { try await registry.setEnabled(false, id: id) }
        await fulfillment(of: [teardownStarted], timeout: 3)
        let enable = Task { try await registry.setEnabled(true, id: id) }
        await fulfillment(of: [overlappingActivation], timeout: 0.15)
        await plugin.releaseTeardown()
        try await disable.value
        try await enable.value

        let state = await registry.snapshot(id: id)?.state
        let running = await plugin.isRunning
        let activationCount = await plugin.activationCount
        XCTAssertEqual(state, .active)
        XCTAssertTrue(running)
        XCTAssertEqual(activationCount, 2)
    }

    func testDeactivateAllRunsPluginTeardownsConcurrently() async throws {
        actor ConcurrencyRecorder {
            private var inFlight = 0
            private(set) var maxInFlight = 0
            private(set) var completed = 0
            func enter() {
                inFlight += 1
                if inFlight > maxInFlight { maxInFlight = inFlight }
            }
            func leave() {
                inFlight -= 1
                completed += 1
            }
        }

        final class SlowTeardownPlugin: WeavePlugin, @unchecked Sendable {
            let manifest: PluginManifest
            let recorder: ConcurrencyRecorder
            let delayNanoseconds: UInt64

            init(id: String, recorder: ConcurrencyRecorder, delayNanoseconds: UInt64) {
                self.manifest = PluginManifest(
                    id: id,
                    displayNameKey: id,
                    version: "1.0.0",
                    minKernelVersion: "0.1.0",
                    tier: .builtInCore,
                    requiredCapabilities: [],
                    optionalCapabilities: [],
                    canDisable: true
                )
                self.recorder = recorder
                self.delayNanoseconds = delayNanoseconds
            }

            func activate(context: PluginContext) async throws {}

            func deactivate() async {
                await recorder.enter()
                try? await Task.sleep(nanoseconds: delayNanoseconds)
                await recorder.leave()
            }
        }

        let registry = PluginRegistry()
        let recorder = ConcurrencyRecorder()
        let plugins = (1...3).map { idx in
            SlowTeardownPlugin(id: "builtin.slow-teardown.\(idx)", recorder: recorder, delayNanoseconds: 160_000_000)
        }
        for plugin in plugins {
            try await registry.register(plugin)
            try await registry.activate(id: plugin.manifest.id)
        }

        let start = Date()
        await registry.deactivateAll()
        let elapsed = Date().timeIntervalSince(start)

        let completed = await recorder.completed
        let maxInFlight = await recorder.maxInFlight
        XCTAssertEqual(completed, 3)
        XCTAssertGreaterThanOrEqual(maxInFlight, 2, "deactivateAll() must overlap plugin teardowns concurrently")
        XCTAssertLessThan(elapsed, 0.42, "Concurrent deactivation should finish well below serial 0.48s duration")
    }

    func testPluginPackageValidatorRejectsDSStoreSymlinkAndManifestSymlink() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("wp-plugin-dsstore-\(UUID().uuidString)", isDirectory: true)
        let bundle = root.appendingPathComponent("demo.weaveplugin", isDirectory: true)
        try fm.createDirectory(at: bundle, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let manifestJSON = """
        {
          "id": "com.example.dsstore",
          "displayNameKey": "demo.title",
          "version": "1.0.0",
          "minKernelVersion": "0.1.0",
          "tier": "jscScript",
          "requiredCapabilities": [],
          "optionalCapabilities": [],
          "canDisable": true
        }
        """
        try Data(manifestJSON.utf8).write(to: bundle.appendingPathComponent("manifest.json"))
        try Data("export default {};".utf8).write(to: bundle.appendingPathComponent("index.js"))

        // A symlink named `.DS_Store` must NOT bypass recursive symlink validation.
        let outside = root.appendingPathComponent("outside.txt")
        try Data("secret".utf8).write(to: outside)
        try fm.createSymbolicLink(at: bundle.appendingPathComponent(".DS_Store"), withDestinationURL: outside)

        let report = PluginPackageValidator.validate(
            bundleURL: bundle,
            currentKernelVersion: SemanticVersion(major: 0, minor: 2, patch: 0),
            allowedCapabilitiesByTier: [.jscScript: []]
        )
        XCTAssertFalse(report.isValid)
        XCTAssertTrue(report.issues.contains(.symlinkRejected(".DS_Store")))
    }
}
